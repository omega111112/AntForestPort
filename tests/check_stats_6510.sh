#!/bin/sh
# v6.5.10 专项自检：今日统计分项显示修复
#   读取端始终读真实分项(不再因缺 _day 当空) + 按今日总和调平 + species独立分类 + 写入端日期戳
set -eu
root="$(dirname "$0")/.."
entry="$root/PortEntry.m"
mgr="$root/antforest/AntForestManager.m"

fail() { echo "  ❌ $1"; exit 1; }

echo "[v6.5.10] 今日统计分项显示修复自检"

# 1) 版本与 changelog
grep -Fq '#define AF_VERSION_TAG  @"v6.5.10"' "$entry" || fail "版本号未升 v6.5.10"
grep -Fq '【今日统计分项修复】v6.5.10' "$entry" || fail "缺 v6.5.10 changelog"

# 2) 写入端：breakdown 日期戳自检（根治跨天残留）
grep -Fq -- 'NSString* getCurrentDateString(); // v6.5.9: 前向声明' "$mgr" || fail "缺 getCurrentDateString 前向声明"
grep -Fq 'NSString *day659 = getCurrentDateString();' "$mgr" || fail "写入端未取当日日期"
grep -Fq 'bd[@"_day"] = day659;' "$mgr" || fail "写入端未写 _day 日期戳"
grep -Fq 'if (![bd[@"_day"] isKindOfClass:NSString.class] || ![bd[@"_day"] isEqualToString:day659])' "$mgr" || fail "写入端缺非今日重建判断"

# 3) 刮卡能量改记 species（不再混进 reward/friend）
grep -Fq 'afAddEnergyBreakdown61(energyGram, @"species")' "$mgr" || fail "刮卡能量未改记 species"

# 4) 读取端：始终读真实分项(废弃 v6.5.9 的 _day 当空做法) + species + 调平
grep -Fq 'v6.5.10：无论是否带 _day 日期戳，都读取分项真实值' "$entry" || fail "读取端未改为读真实分项"
if grep -Fq 'BOOL afBdFresh659' "$entry"; then fail "读取端仍残留 v6.5.9 的 _day 当空逻辑"; fi
grep -Fq 'NSInteger species = [bd[@"species"] integerValue];' "$entry" || fail "读取端未读 species 真实分项"
grep -Fq 'if (todayTotal <= 0) { rain = mole = friendG = reward = animal = species = selfG = 0; }' "$entry" || fail "缺 today<=0 防御"
grep -Fq 'double scale6510 = (double)todayTotal / (double)sumBreakdown;' "$entry" || fail "缺按比例调平"
grep -Fq 'other = todayTotal - (rain + mole + friendG + reward + animal + species + selfG);' "$entry" || fail "缺舍入误差吸收"
grep -Fq '@" + 神奇物种 %ld"' "$entry" || fail "面板未显示神奇物种分项"

# 5) 关键不变量：todayCollectedEnergy 累加口径未动（防误改）
grep -Fq 'mgr61.todayCollectedEnergy += grams;' "$mgr" || fail "today 累加口径被改动"
grep -Fq 'self.todayCollectedEnergy += energy.integerValue;' "$mgr" || fail "气泡 today 累加口径被改动"

echo "  ✅ v6.5.10 今日统计分项显示修复自检全部通过"
