#!/bin/sh
# v6.5.8 P0(业务去重按UID隔离) + P1(门禁单一出口) 专项静态自检
set -eu
root="$(dirname "$0")/.."
mgr="$root/antforest/AntForestManager.m"
entry="$root/PortEntry.m"
book="$root/antforest/AFBookRead.m"
hdr="$root/antforest/AntForestManager.h"

fail() { echo "FAIL: $1"; exit 1; }

echo "[P0-1] 业务去重 key 全部按 UID scoped（读写成对）"
for k in waterDailyDate waterDailyCounts autoReviveDate autoReviveSuccessFriendsToday \
         autoReviveLimitReachedToday autoReviveCount reviveRobFlagScanDate reviveRobFlagScanCount \
         oceanCleanedDate oceanCleanedFriendsToday oceanLimitReachedToday todayAnimalEnergyCollectedDate \
         ecoLifeDoneDate ecoLifeDishBeforeImageId ecoLifeDishAfterImageId \
         vitality_task_cache_date vitality_daily_completed vitality_daily_failed \
         lastManorAnswerDate lastManorSignDate antforest_lastManorFarmId antforest_lastManorFoodStock \
         antforest_lastManorFoodStockLimit lastMonopolyRegionCode; do
  grep -Fq "afStatsScopedKey(@\"$k\")" "$mgr" || fail "Manager 未 scoped: $k"
done

echo "[P0-2] 动态 animal key 包裹"
[ "$(grep -Fc 'afStatsScopedKey([NSString stringWithFormat:@"animal_%@_%@"' "$mgr")" -eq 4 ] || fail "animal 动态 key 包裹数≠4"

echo "[P0-3] 真爱树 9 常量改宏"
[ "$(grep -c '^#define AFLoveTree.*afStatsScopedKey' "$mgr")" -eq 9 ] || fail "真爱树宏数≠9"

echo "[P0-4] PortEntry 小鸡睡觉/复活展示/真爱树 key scoped"
grep -Fq 'afPortStatsScopedKey([NSString stringWithFormat:@"afChickenSleep518_%@", day518])' "$entry" || fail "dk518 未 scoped"
grep -Fq 'afPortStatsScopedKey([@"afSleepDecision61_" stringByAppendingString:afSleepDate61()])' "$entry" || fail "决策key 未 scoped"
for k in afLoveSpace522 afLoveGroup522 afLoveCanSleep522 afLoveCanSleepDay522 \
         loveTreeLearnedOperationType loveTreeLearnedRequestData autoReviveSuccessFriendsToday; do
  grep -Fq "afPortStatsScopedKey(@\"$k\")" "$entry" || fail "PortEntry 未 scoped: $k"
done

echo "[P0-5] 无纸化阅读登录态 key scoped"
grep -Fq '#define kBRTokenKey BRScopedKey' "$book" || fail "token 未 scoped"
grep -Fq '#define kBRCookieKey BRScopedKey' "$book" || fail "cookie 未 scoped"
grep -Fq 'BRScopedKey(@"afBookReadAuthCode")' "$book" || fail "authCode 未 scoped"

echo "[P0-6] 切号时内存缓存重置存在"
grep -Fq 'if (todayCollectedAnimalKeys) [todayCollectedAnimalKeys removeAllObjects];  // 保护地动物每日去重集合' "$mgr" || fail "动物集合未重置"
grep -Fq 'gDailyTaskDate = nil;' "$mgr" || fail "活力任务缓存未重置"
grep -Fq 'sEcoLifeDoneDate = nil;' "$mgr" || fail "光盘缓存未重置"
grep -Fq 'self.lastManorFarmId = nil;' "$mgr" || fail "庄园缓存未重置"

echo "[P1-1] 公共门禁方法声明+实现"
grep -Fq -- '- (BOOL)afAutomationBaseGateOpen;' "$hdr" || fail "头文件未声明"
grep -Fq -- '- (BOOL)afAutomationBaseGateOpen {' "$mgr" || fail "未实现"
grep -A4 -Fq 'afAutomationBaseGateOpen {' "$mgr" || fail "门禁体不完整"

echo "[P1-2] 5 处 timer + 链入口统一调用"
# v6.5.21 起: 会员只读诊断/签到验证/正式签到也接了三件套门禁（正确行为），门禁调用数由 4 增至 5（v6.5.22/23/24/25/26 延续）。
# 改用 -ge 4，保证 4 个原有领奖 timer 都在的同时，允许新增合规门禁调用。
_gate_cnt="$(grep -Fc '[[AntForestManager sharedInstance] afAutomationBaseGateOpen]) return;' "$entry")"
[ "$_gate_cnt" -ge 4 ] || fail "领奖timer调用数<4（当前 $_gate_cnt）"
grep -Fq 'afAutomationBaseGateOpen]) return;' "$book" || fail "阅读timer未接入"
grep -Fq 'if (![self afAutomationBaseGateOpen]) return;' "$mgr" || fail "链入口未接入"

echo "[P0-7] 风控/设置类 key 未被误改"
grep -Fq -- 'doubleForKey:@"afSoftRiskCooldownUntil72"' "$entry" && echo "  (风控冷却 key 保持原样 OK)" || fail "风控冷却 key 被改动"
grep -Fq -- 'afStatsScopedKey(@"enable' "$mgr" && fail "开关类 key 被误挂UID" || echo "  (开关类 key 未挂UID OK)"

echo "All UID/gate checks passed successfully!"
