#!/usr/bin/env bash
# v6.9.6 防重复发包链闸门（新增功能时防止同一业务出现两套独立发包链）
#
# 规则：
#   1. 全量统计 antforest/AntForestManager.m 与 PortEntry.m 中的 RPC 发包点
#      （含 operationType 字面量与 V781 afV781Enqueue682 入队）。
#   2. 每个 operationType 的发包点数不得超过下方 ALLOWED 白名单上限；
#      超出即失败并打印全部行号。确属不同业务域/不同参数时，必须显式在
#      ALLOWED 中调高上限并注明业务区分理由，否则不予通过。
#   3. 三条硬禁令（历史反复踩坑点，不得回归）：
#      - collectManurePot 只允许 1 处发包（芭芭农场批量链）
#      - com.alipay.antfarm.sleep 只允许 1 处发包且仅在 PortEntry.m 极简链，V781 不得再发
#      - collectDailyFoodMaterial 两入口必须共用 afTryClaimKitchenDailyFood696 当日去重
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
python3 - "$ROOT" <<'PY'
import re, sys, os, collections
root = sys.argv[1]
files = [os.path.join(root, 'antforest/AntForestManager.m'), os.path.join(root, 'PortEntry.m')]
pat = re.compile(r'(?:operationType\\":\\"|afV781Enqueue682:@")(com\.alipay\.[A-Za-z0-9_.]+)')

hits = collections.defaultdict(list)
for f in files:
    for i, line in enumerate(open(f, encoding='utf-8'), 1):
        for m in pat.finditer(line):
            hits[m.group(1)].append((os.path.basename(f), i))

# 允许同一 operationType 多处发包的上限（均为已核实的不同业务域/不同参数；无一为同业务双链）
ALLOWED = {
    'com.alipay.antieptask.listTaskopengreen': 10,
    'com.alipay.antiep.finishTask': 6,
    'com.alipay.antiep.receiveTaskAward': 6,
    'com.alipay.antieptask.receiveTaskAwardopengreen': 6,
    'com.alipay.antfarm.doFarmTask': 4,
    'com.alipay.antfarm.listFarmTask': 4,
    'com.alipay.antfarm.receiveFarmTaskAward': 4,
    'com.alipay.charitygamecenter.queryOptionalPlay': 4,
    'com.alipay.antfarm.queryLoveCabin': 3,
    'com.alipay.antieptask.finishTaskopengreen': 3,
    'com.alipay.antieptask.receiveTaskAwardantfarm': 3,
    'com.alipay.antieptask.receiveTaskAwardantorchard': 3,
    'com.alipay.antorchard.noticeGame': 3,
    'com.alipay.charitygamecenter.drawGameCenterAward': 3,
    'com.alipay.antfarm.collectDailyFoodMaterial': 2,
    'com.alipay.antfarm.enterFarm': 2,
    'com.alipay.antfarm.enterKitchen': 2,
    'com.alipay.antfarm.initFarmGame': 2,
    'com.alipay.antfarm.orchardListTask': 2,
    'com.alipay.antfarm.syncAnimalStatus': 2,
    'com.alipay.antiep.sign': 2,
    'com.alipay.antiepdrawprod.batchDrawantorchard': 2,
    'com.alipay.antiepdrawprod.drawantorchard': 2,
    'com.alipay.antiepdrawprod.enterDrawActivityantorchard': 2,
    'com.alipay.antiepdrawprod.enterDrawActivityopengreen': 2,
    'com.alipay.antieptask.applyTaskopengreen': 2,
    'com.alipay.antieptask.listTaskantorchard': 2,
    'com.alipay.charitygamecenter.queryGameList': 2,
    'com.alipay.gamecenteruprod.biz.rpc.v3.submitUserAction': 2,
    'com.alipay.gamecenteruprod.biz.rpc.v3.submitUserPlayDurationAction': 2,
}

bad = 0
print(f'  [7.52] 扫描发包点：{len(hits)} 个 operationType / {sum(len(v) for v in hits.values())} 处')
for op, pts in sorted(hits.items(), key=lambda x: (-len(x[1]), x[0])):
    limit = ALLOWED.get(op, 1)
    if len(pts) > limit:
        bad += 1
        print(f'  ❌ 新增重复发包点 {op}：{len(pts)} 处 > 上限 {limit}，位置 {pts}')
        print('     若确属不同业务域/不同参数，请在 tests/check_dup_rpc.sh 的 ALLOWED 中显式登记并注明理由。')

# 硬禁令 1：肥料罐只保留芭芭农场批量链
manure = hits.get('com.alipay.antfarm.collectManurePot', [])
if len(manure) != 1 or manure[0][0] != 'AntForestManager.m':
    bad += 1
    print(f'  ❌ collectManurePot 不得出现逐罐/批量双链，当前 {manure}')

# 硬禁令 2：小鸡入睡只保留极简链（PortEntry.m），V781 不得重复发包
sleep = hits.get('com.alipay.antfarm.sleep', [])
if len(sleep) != 1 or sleep[0][0] != 'PortEntry.m':
    bad += 1
    print(f'  ❌ com.alipay.antfarm.sleep 只允许极简链唯一发包，当前 {sleep}')
wake = hits.get('com.alipay.antfarm.wakeUp', [])
if wake:
    bad += 1
    print(f'  ❌ V781 叫醒链不得回归（与新极简睡觉链重复），当前 {wake}')

# 硬禁令 3：厨房每日食材双入口共享当日去重
mg_lines = open(os.path.join(root, 'antforest/AntForestManager.m'), encoding='utf-8').read().splitlines()
for fn, ln in hits.get('com.alipay.antfarm.collectDailyFoodMaterial', []):
    window = '\n'.join(mg_lines[max(0, ln - 13):ln + 2])
    if 'afTryClaimKitchenDailyFood696' not in window:
        bad += 1
        print(f'  ❌ collectDailyFoodMaterial 在 {fn}:{ln} 缺少共享当日去重 afTryClaimKitchenDailyFood696')

if bad == 0:
    print('  ✅ 防重复发包链闸门通过（无未登记的新增重复 op，三条硬禁令均满足）')
sys.exit(1 if bad else 0)
PY
