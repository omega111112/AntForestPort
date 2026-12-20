#!/bin/sh
# v6.5.9 专项自检：今日统计分项修复（日期戳根治残留 + 读取端校验 + 显示调平 + species独立分类）
set -eu
root="$(dirname "$0")/.."
entry="$root/PortEntry.m"
mgr="$root/antforest/AntForestManager.m"

fail() { echo "  ❌ $1"; exit 1; }

echo "[v6.5.9] 今日统计分项修复自检"

# 1) 版本与 changelog
grep -Fq '#define AF_VERSION_TAG  @"v6.5.9"' "$entry" || fail "版本号未升 v6.5.9"
grep -Fq '【今日统计分项修复】v6.5.9' "$entry" || fail "缺 v6.5.9 changelog"

# 2) 写入端：breakdown 字典带 _day 日期戳自检（根治残留）
grep -Fq -- 'NSString* getCurrentDateString(); // v6.5.9: 前向声明' "$mgr" || fail "缺 getCurrentDateString 前向声明"
grep -Fq 'NSString *day659 = getCurrentDateString();' "$mgr" || fail "写入端未取当日日期"
grep -Fq 'bd[@"_day"] = day659;' "$mgr" || fail "写入端未写 _day 日期戳"
grep -Fq 'if (![bd[@"_day"] isKindOfClass:NSString.class] || ![bd[@"_day"] isEqualToString:day659])' "$mgr" || fail "写入端缺非今日重建判断"

# 3) 刮卡能量改记 species（不再混进 reward/friend）
grep -Fq 'afAddEnergyBreakdown61(energyGram, @"species")' "$mgr" || fail "刮卡能量未改记 species"

# 4) 读取端：_day 校验 + 调平 + species 分项
grep -Fq 'BOOL afBdFresh659 = [afBdDay659 isKindOfClass:NSString.class] && [afBdDay659 isEqualToString:afBdToday659];' "$entry" || fail "读取端缺 _day 校验"
grep -Fq 'for (NSString *k659 in @[@"rain", @"mole", @"friend", @"reward", @"animal", @"species", @"self"])' "$entry" || fail "读取端分项缺 species"
grep -Fq 'NSInteger species = [b659[@"species"] integerValue];' "$entry" || fail "读取端未读 species"
grep -Fq 'if (todayTotal <= 0) { rain = mole = friendG = reward = animal = species = selfG = 0; }' "$entry" || fail "缺 today<=0 防御"
grep -Fq 'double scale659 = (double)todayTotal / (double)sumBreakdown;' "$entry" || fail "缺按比例调平"
grep -Fq 'other = todayTotal - (rain + mole + friendG + reward + animal + species + selfG);' "$entry" || fail "缺舍入误差吸收"
grep -Fq '@" + 神奇物种 %ld"' "$entry" || fail "面板未显示神奇物种分项"

# 5) 关键不变量：todayCollectedEnergy 累加口径未动（防误改）
grep -Fq 'mgr61.todayCollectedEnergy += grams;' "$mgr" || fail "today 累加口径被改动"
grep -Fq 'self.todayCollectedEnergy += energy.integerValue;' "$mgr" || fail "气泡 today 累加口径被改动"

echo "  ✅ v6.5.9 今日统计分项修复自检全部通过"
