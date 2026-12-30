#!/bin/sh
# v6.5.11 专项自检：切号统计串号根治 + 分项按需显示
#   切号无条件重载 today/total 内存值 + 表头分项值>0才显示 + friend改称其它收取
#   保留 v6.5.9/6510 的日期戳/调平/species 结构断言
set -eu
root="$(dirname "$0")/.."
entry="$root/PortEntry.m"
mgr="$root/antforest/AntForestManager.m"

fail() { echo "  ❌ $1"; exit 1; }

echo "[v6.5.11] 切号统计串号根治 + 分项按需显示自检"

# 1) 版本与 changelog
grep -Eq '#define AF_VERSION_TAG  @"v6\.5\.(11|12|13|14|15|16|17|18|19|20|21|22|23|24|25|26|27|28|29|30|31|32|33|34|35|36|37|38|39|40|41|42|43|44|45|46|47|48|49|50|51|52|53|54|55|56|57|58|59|60|63|64|65|66|67|68|69|70|71|72|73|74|75|76|77|78|79|80|81|82|83|84|85|86|87|88|89|90|91|92|93|94|95|96|97|98|99|100|101)"' "$entry" || grep -Fq '#define AF_VERSION_TAG  @"v6.9.18"' "$entry" || fail "版本号未升 v6.5.11+"
grep -Fq '【切号统计串号根治】v6.5.11' "$entry" || fail "缺 v6.5.11 changelog"

# 2) 核心修复：切号分支无条件重载 today/total 内存值（scoped key）
grep -Fq 'NSUserDefaults *afSwitchDefaults6511 = NSUserDefaults.standardUserDefaults;' "$mgr" || fail "切号分支缺重载用的 defaults"
grep -Fq 'self.todayCollectedEnergy = [afSwitchDefaults6511 integerForKey:afStatsScopedKey(@"todayCollectedEnergy")];' "$mgr" || fail "切号未重载 today 内存值"
grep -Fq 'self.totalCollectedEnergy = [afSwitchDefaults6511 integerForKey:afStatsScopedKey(@"totalCollectedEnergy")];' "$mgr" || fail "切号未重载 total 内存值"
python3.11 - "$mgr" <<'PY' || fail "重载未在 checkAndResetTodayEnergyIfNeeded 之后"
import sys
s=open(sys.argv[1],encoding='utf-8').read()
a=s.find('[self checkAndResetTodayEnergyIfNeeded];')
b=s.find('self.todayCollectedEnergy = [afSwitchDefaults6511')
assert a>=0 and b>a, (a,b)
PY

# 3) 表头分项按需显示
grep -Fq 'NSMutableString *line2 = [NSMutableString stringWithFormat:@"今日 %ld g", (long)todayTotal];' "$entry" || fail "表头首行未改为动态拼接"
if grep -Fq '今日 %ld g = 能量雨 %ld + 打地鼠 %ld + 好友 %ld' "$entry"; then fail "仍残留无条件全0分项表头"; fi
grep -Fq '@"friend":@"其它收取"' "$entry" || fail "friend 兜底类未改称其它收取"
grep -Fq 'BOOL afHasTerm6511 = NO;' "$entry" || fail "缺按需显示标志位"
grep -Fq 'NSArray<NSString *> *afFixedOrder = @[@"rain", @"mole", @"friend", @"species", @"reward", @"animal", @"self"];' "$entry" || fail "固定分项顺序表缺失"
grep -Fq 'if (v <= 0) continue;' "$entry" || fail "分项缺 >0 按需判断"
grep -Fq 'for (NSString *k in afNamedKeys)' "$entry" || fail "缺具名来源遍历"

# 4) 保留结构
grep -Fq 'bd[@"_day"] = day659;' "$mgr" || fail "写入端 _day 日期戳丢失"
grep -Fq 'afAddEnergyBreakdown61(energyGram, @"species")' "$mgr" || fail "species 分类丢失"
grep -Fq 'double scale6510 = (double)todayTotal / (double)sumBreakdown;' "$entry" || fail "按比例调平丢失"

# 5) 关键不变量：累加口径未动
grep -Fq 'mgr61.todayCollectedEnergy += grams;' "$mgr" || fail "today 累加口径被改动"
grep -Fq 'self.todayCollectedEnergy += energy.integerValue;' "$mgr" || fail "气泡 today 累加口径被改动"
grep -Fq 'self.totalCollectedEnergy += energy.integerValue;' "$mgr" || fail "total 累加口径被改动"

echo "  ✅ v6.5.11 切号统计串号根治自检全部通过"
