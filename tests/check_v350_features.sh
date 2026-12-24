#!/bin/sh
set -eu
root="$(dirname "$0")/.."
entry="$root/PortEntry.m"
manager="$root/antforest/AntForestManager.m"
header="$root/antforest/AntForestManager.h"
makefile="$root/Makefile"

echo "[1/8] Checking global automation switch, task gate, quiet windows 3 and night throttle..."
grep -Fq '@property (assign, nonatomic) BOOL enableGlobalAutomation;' "$header"
grep -Fq '@property (assign, nonatomic) BOOL enableDailyTasks;' "$header"
grep -Fq '@property (assign, nonatomic) BOOL enableLateNightThrottle;' "$header"
grep -Fq 'setGlobalAutomationEnabled:(BOOL)enabled persist:(BOOL)persist' "$manager"
grep -Fq 'if (!taskGateMgr.enableGlobalAutomation) return NO;' "$manager"
grep -Fq 'if (!taskGateMgr.enableDailyTasks) return NO;' "$manager"
grep -Fq 'quietWindow3Start' "$header"
grep -Fq '@property (nonatomic, assign) BOOL enableQuietWindow1;' "$header"
grep -Fq '@property (nonatomic, assign) BOOL enableQuietWindow2;' "$header"
grep -Fq '@property (nonatomic, assign) BOOL enableQuietWindow3;' "$header"
grep -Fq 'isQuietSegmentEnabled' "$manager"
grep -Fq 'enableLateNightThrottle && isLateNightLowActivityWindow()' "$manager"
grep -Fq '任务总闸已关闭，下方 15 项任务开关暂不生效' "$entry"
grep -Fq 'toggleDailyTasks:' "$entry"
grep -Fq 'toggleLateNightThrottle:' "$entry"

echo "[2/8] Checking scheduled global shutdown + scheduled self-only collect..."
grep -Fq 'enableScheduledGlobalShutdown' "$header"
grep -Fq 'scheduledGlobalShutdownTime' "$header"
grep -Fq 'checkScheduledGlobalShutdown' "$manager"
grep -Fq 'AFScheduledGlobalShutdownFired' "$manager"
grep -Fq '定时收取（%@）：自动收取已关闭，按设置仅收取本人能量' "$manager"
grep -Fq 'scheduledGlobalShutdownStatusText' "$entry"

echo "[3/8] Checking four-column quick switches and global power button..."
grep -Fq 'buildQuickSwitchBar' "$entry"
grep -Fq 'quickTileWithTitle' "$entry"
grep -Fq 'onQuickTileLongPress:' "$entry"
grep -Fq '全局自动化总开关' "$entry"
grep -Fq 'toggleGlobalAutomation' "$entry"
grep -Fq 'onQuickSwitchChanged:' "$entry"
if grep -Fq 'buildBottomQuickBar' "$entry" || grep -Fq 'bottomBar' "$entry"; then
    echo "FAIL: duplicate bottom quick bar still present" >&2
    exit 1
fi

echo "[4/8] Checking settings top tip (drag reorder removed in v6.5.19, re-added in v6.5.38 with 6538 suffix)..."
# v6.5.19 删除旧符号；v6.5.38 重新移植带 6538 后缀的新符号。排除含 6538 的行再判旧符号必须不存在。
_entry_no6538=$(grep -v '6538' "$entry" || true)
if printf '%s' "$_entry_no6538" | grep -Fq 'setupSettingsCardInteractions' || printf '%s' "$_entry_no6538" | grep -Fq 'handleSettingsCardPress:' || \
   printf '%s' "$_entry_no6538" | grep -Fq 'rebuildSettingsOrderConstraintsAnimated' || \
   printf '%s' "$_entry_no6538" | grep -Fq 'showExplanationForSettingsCard'; then
    echo "FAIL: settings drag reorder old symbols still present (removed in v6.5.19)" >&2
    exit 1
fi
grep -Fq 'handleTopTipTapped' "$entry"

echo "[5/8] Checking log panel rewrite..."
grep -Fq 'onCategoryLongPress:' "$entry"
grep -Fq '已复制%@日志（%lu 条）' "$entry"
grep -Fq '日志保留上限' "$entry"
grep -Fq 'showClearCategorySheet' "$entry"
grep -Fq 'clearRunningLogsOnly' "$entry"
grep -Fq 'notifyActiveH5PageToRefresh' "$entry"
grep -Fq 'returnToLatestLogs' "$entry"
grep -Fq '返回最新 (%ld)' "$entry"
grep -Fq 'isNewHighlight' "$entry"
grep -Fq 'showLogRetentionPicker' "$entry"

echo "[6/8] Checking manor settings, revive settings, friend cache isolation, PVP auto-enable..."
grep -Fq '@property (assign, nonatomic) NSInteger manorHireCount;' "$header"
grep -Fq '@property (assign, nonatomic) NSInteger manorHireMode;' "$header"
grep -Fq '@property (assign, nonatomic) NSInteger manorHireMinFoodStock;' "$header"
grep -Fq 'AntForestManorSettingsPanel' "$entry"
grep -Fq '最低饲料存量门槛' "$entry"
grep -Fq '指定雇佣模式名单已探完' "$manager"
grep -Fq 'reviveStartTime' "$header"
grep -Fq 'reviveEndTime' "$header"
grep -Fq 'reviveDailyLimit' "$header"
grep -Fq 'AntForestReviveSettingsPanel' "$entry"
grep -Fq 'accountScopedDataForKey' "$manager"
grep -Fq 'setAccountScopedData' "$manager"
grep -Fq 'clearCurrentAccountFriendCache' "$manager"
grep -Fq '清空当前账号好友缓存' "$entry"
grep -Fq 'sendPvpAutoEnableIfNeeded' "$manager"
grep -Fq 'alipay.antforest.forest.h5.updateUserConfig' "$manager"
grep -Fq 'energyPvp' "$manager"

echo "[7/8] Checking risk export, manual panel, help panel, custom toast and card transition..."
grep -Fq 'riskCooldownExportText' "$manager"
grep -Fq '导出风控冷却信息' "$entry"
grep -Fq 'AntForestManualPanel' "$entry"
grep -Fq 'manualRunAction' "$manager"
grep -Fq 'AntForestHelpPanel' "$entry"
grep -Fq 'static void afShowToast' "$entry"
grep -Fq 'static void afPushCard' "$entry"
grep -Fq 'afPresentTimePicker' "$entry"

echo "[8/8] Checking changelog lists the new batch..."
grep -Fq '知遥版 v3.4.0 · 交互与调度增强（本次更新）' "$entry"
grep -Fq '【全局自动化总开关】' "$entry"
grep -Fq '【定时关闭全局自动化】' "$entry"
grep -Fq '【日常任务总闸】' "$entry"
grep -Fq '【三段静默时段】' "$entry"
grep -Fq '【夜间降频开关】' "$entry"
grep -Fq '【真后台保活增强】' "$entry"
grep -Fq '【四列快捷开关】' "$entry"
grep -Fq '【悬浮绿叶独立窗口】' "$entry"
grep -Fq '【日志面板重做】' "$entry"
grep -Fq '【蚂蚁庄园独立设置页】' "$entry"
grep -Fq '【自动复活独立设置页】' "$entry"
grep -Fq '【好友列表按账号隔离】' "$entry"
grep -Fq '【1V1 能量挑战自动开启】' "$entry"
grep -Fq '【风控冷却导出与定时仅收本人】' "$entry"
grep -Fq '【使用说明与手动操作】' "$entry"
grep -Fq '【自定义 Toast 与卡片转场】' "$entry"

echo "All v3.4.0 feature checks passed successfully!"
