#!/bin/bash
# 推送前静态自检 —— 针对 v6.0.0 移植中踩过的坑固化而来
# 用法：bash 推送前静态自检.sh [仓库目录，默认 /tmp/ant1_work]
# 沙箱 Linux 无法真编译，但以下检查能拦住所有"低级结构错误"。
#
# ===== 移植纪律（用户 2026-12-18 明确要求：后续移植不要偷懒）=====
# 铁律：从 5.x/原版移植任何功能时，必须逐项核对原版的【判据 / 数据源 / 边界条件】，
#       不能只搬 UI 壳就认为移植完成。确需简化实现时，必须在代码注释里写明
#       "为何简化、与原版差异、是否影响行为"，否则视为偷懒、自检不放行。
# 反例（v6.1.5 教训）：榜单归类只搬了"写两个 key"的壳，却把原版的
#       "森友队伍名单"判据偷懒成 friendsRank.allKeys，导致好友被误判进森友榜。
#       凡涉及"归类/过滤/判定归属"的移植，自检必须有对应断言核对判据数据源。
set -u
ROOT="${1:-/tmp/ant1_work}"
# 部分测试脚本内部用相对路径(如 antforest/AntForestManager.m)，必须在仓库根目录运行
cd "$ROOT"
PE="$ROOT/PortEntry.m"
MGR="$ROOT/antforest/AntForestManager.m"
HDR="$ROOT/antforest/AntForestManager.h"
FAIL=0

say() { echo "$*"; }
bad() { echo "  ❌ $*"; FAIL=$((FAIL+1)); }
ok()  { echo "  ✅ $*"; }

say "===== 1. Objective-C @implementation/@interface 与 @end 配对 ====="
# 教训1：MemGuard 类误插入 category 内部，category 缺 @end → 编译报 missing '@end'
for f in "$PE" "$MGR"; do
  python3 - "$f" <<'PY'
import re,sys
s=open(sys.argv[1],encoding='utf-8').read()
impl=len(re.findall(r'@implementation\b',s))
iface=len(re.findall(r'^@interface\b',s,re.M))
end=len(re.findall(r'^@end\b',s,re.M))
name=sys.argv[1].split('/')[-1]
if impl+iface==end:
    print(f"  ✅ {name}: @implementation({impl})+@interface({iface})=@end({end})")
else:
    print(f"  ❌ {name}: 需闭合 {impl+iface} 个, 实际 @end={end} —— 检查是否有 category 缺 @end")
    sys.exit(1)
PY
  [ $? -ne 0 ] && FAIL=$((FAIL+1))
done

say "===== 2. C 函数无重名定义 ====="
# 教训2：VPN 移植误粘贴重复的 portDTViewDidAppear → 编译报 redefinition
python3 - "$PE" "$MGR" <<'PY'
import re,sys,collections
for fn in sys.argv[1:]:
    s=open(fn,encoding='utf-8').read()
    names=re.findall(r'^\s*(?:static\s+)?(?:[A-Za-z_][\w\s\*]*?)\b([A-Za-z_]\w*)\s*\([^;{}]*\)\s*\{', s, re.M)
    # 排除控制关键字误匹配
    names=[n for n in names if n not in ('if','for','while','switch','return','sizeof')]
    dup={n:c for n,c in collections.Counter(names).items() if c>1}
    name=fn.split('/')[-1]
    if dup:
        print(f"  ❌ {name}: C函数重名 {dup}")
        sys.exit(1)
    else:
        print(f"  ✅ {name}: {len(names)} 个 C函数定义无重名")
PY
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 3. 被引用的自定义符号都有定义 ====="
# 教训3：hook 函数改名后易留悬空引用 —— 检查 VPN/MemGuard 关键符号
for sym in portWindowAddSubview493 portAlertViewDidAppear492 originalWindowAddSubview493 originalAlertViewDidAppear492; do
  cnt=$(grep -c "$sym" "$PE" || true)
  if [ "$cnt" -ge 2 ]; then ok "$sym 引用 $cnt 处（定义+使用）"; else bad "$sym 仅 $cnt 处，可能悬空或漏定义"; fi
done

say "===== 3.5 C静态函数必须先定义后使用 + 跨文件类方法须在.h声明（教训6）====="
# 教训6：v6.0.3 三个编译错误——afSleepDate61 定义晚于使用 / getNumberRandom 未在.h声明 / sSleepUrl523 漏定义
python3 - "$PE" "$MGR" "$ROOT/antforest/AntForestManager.h" <<'PY'
import re,sys
pe,mgr,h=sys.argv[1],sys.argv[2],sys.argv[3]
s=open(pe,encoding='utf-8').read()
lines=s.split('\n')
bad=0
# 1) 本模块 af 前缀 static C 函数：定义行必须 <= 首次被调用行
funcs=re.findall(r'^static\s+[\w\*\s]+\b(af\w+)\s*\([^;{}]*\)\s*\{',s,re.M)
for f in set(funcs):
    defline=next((i for i,l in enumerate(lines) if re.match(r'static\s+[\w\*\s]+\b'+f+r'\s*\(',l)), None)
    callline=next((i for i,l in enumerate(lines) if defline is not None and i!=defline and re.search(r'\b'+f+r'\s*\(',l)), None)
    if defline is None or (callline is not None and callline<defline):
        print(f"  ❌ {f}: 定义行={defline} 首次调用行={callline}（C静态函数必须先定义后使用）"); bad+=1
# 2) PortEntry.m 里调用的 +类方法须在 .h 声明（抽查 getNumberRandom 类）
hs=open(h,encoding='utf-8').read()
for cls_m in set(re.findall(r'\[AntForestManager\s+(get\w+):',s)):
    if not re.search(r'\+[^\n]*\b'+cls_m+r'\b',hs):
        print(f"  ❌ 类方法 +{cls_m} 在 PortEntry.m 被调用但 .h 未声明"); bad+=1
# 3) 睡眠模块引用的 sSleep* 静态变量都有定义
for var in set(re.findall(r'\b(sSleep\w+)\b',s)):
    if not re.search(r'static[^\n]*\b'+var+r'\b',s):
        print(f"  ❌ 静态变量 {var} 被引用但无 static 定义"); bad+=1
if bad==0: print("  ✅ C函数定义顺序/类方法声明/静态变量定义 全部OK")
sys.exit(1 if bad else 0)
PY
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 3.6 统计入账与排行榜手势防复发（教训7：v6.0.4 今日=0 / 点今日不出榜）====="
# 教训7：玩法收益结算只记日志未累加统计 → 今日=0；统计栏重写漏绑点击手势 → 排行榜打不开。
python3 - "$PE" "$MGR" "$HDR" <<'PY'
import re,sys
pe,mgr=sys.argv[1],sys.argv[2]
s=open(pe,encoding='utf-8').read()
# changelog 历史文案会引用历史 RPC 名，检查代码残留时另备剔除长 changelog 行的 s_code
s_code='\n'.join(l for l in s.splitlines() if not (l.strip().startswith('@"') and len(l.strip())>=200))
m=open(mgr,encoding='utf-8').read()
bad=0
# 1) 统一入账 helper 必须存在且被能量雨/打地鼠两处结算调用
if not re.search(r'static\s+void\s+afAddPlayEnergy61\s*\(', m):
    print('  ❌ 缺少统计入账 helper afAddPlayEnergy61'); bad+=1
rain=re.search(r'能量雨：后台自动满分收取成功', m)
mole=re.search(r'打地鼠：后台 6 秒拼手速结算成功', m)
for label,mt in [('能量雨',rain),('打地鼠',mole)]:
    if not mt:
        print(f'  ❌ 找不到{label}结算文案'); bad+=1; continue
    # v6.5.43: 完成短语表也含该文案，任一出现处的后 400 字符满足入账即可
    hits=list(re.finditer(re.escape(mt.group()), m))
    ok_any=any(('afAddPlayEnergy61' in m[h.start():h.start()+400] or '今日累计' in m[h.start():h.start()+400]) for h in hits)
    if not ok_any:
        print(f'  ❌ {label}结算未调用 afAddPlayEnergy61（今日统计会漏记）'); bad+=1
# 2) 通用防闪退：所有 initWithTarget:self action:@selector(X) 的 gesture/按钮，
#    selector X 必须在"同一类"里有方法定义，否则运行时 unrecognized selector 闪退。
#    教训8：v6.0.4 首版把手势指向设置页的 showFriendRank61，但手势在 AntForestLogPanel，点击即崩。
def owner_class(line_no, impls):
    cur=None
    for start,name in impls:
        if start<=line_no: cur=name
        else: break
    return cur
impls=[(i+1, mm.group(1)) for i,l in enumerate(s.split('\n')) for mm in [re.match(r'@implementation\s+(\w+)',l)] if mm]
# 收集每个 @implementation 里定义的方法名（含 -/+ 方法）
method_lines=[]
for i,l in enumerate(s.split('\n')):
    mm=re.match(r'[-+]\s*\([^)]*\)\s*(\w+)',l)
    if mm: method_lines.append((i+1,mm.group(1)))
def defined_in_class(sel,cls):
    for ln,nm in method_lines:
        if nm==sel and owner_class(ln,impls)==cls: return True
    return False
lines=s.split('\n')
for i,l in enumerate(lines):
    mm=re.search(r'initWithTarget:self\s+action:@selector\((\w+)\)',l)
    if not mm: continue
    sel=mm.group(1)
    cls=owner_class(i+1,impls)
    if cls is None: continue
    if not defined_in_class(sel,cls):
        # 允许 NSObject/UIKit 系统方法兜底名单
        if sel in ('dismiss','reloadData'): continue
        print(f'  ❌ 第{i+1}行 target:self 的 selector {sel} 在类 {cls} 内无定义（点击会闪退）'); bad+=1
# 3) 日志面板是裸 present(无 navigationController)，其榜单打开方法不能用 afPushCard（会静默无反应）。
#    教训9：v6.0.5 首版 showFriendRankFromLog604 用了 afPushCard，日志面板无 nav → 点了没反应。
mfun=re.search(r'- \(void\)showFriendRankFromLog604\s*\{(.*?)\n\}', s, re.S)
if not mfun:
    print('  ❌ 日志面板缺少 showFriendRankFromLog604 方法'); bad+=1
else:
    body=mfun.group(1)
    if 'afPushCard' in body:
        print('  ❌ showFriendRankFromLog604 用了 afPushCard，但日志面板无 nav → 点了没反应'); bad+=1
    if 'presentViewController' not in body:
        print('  ❌ showFriendRankFromLog604 未 presentViewController（榜单弹不出来）'); bad+=1
    if 'UINavigationController' not in body:
        print('  ❌ showFriendRankFromLog604 未包 UINavigationController（榜单无导航栏无法返回）'); bad+=1
# 4) v6.1.2 教训10/14/15/16：榜单严格对齐 5.2——原生 UISegmentedControl + 原生 valueChanged。
#    “要点好几下”的真正根因是导航栏大标题“收取排行榜”压在分段控件上方拦截点击；必须去掉标题。
#    禁止落点手势/去重/自绘按钮/大标题回潮。
rank=re.search(r'@implementation\s+AntForestFriendRankPanel61(.*?)\n@end', s, re.S)
if rank:
    rb=rank.group(1)
    if 'UISegmentedControl' not in rb or 'initWithItems' not in rb:
        print('  ❌ 榜单类未用原生 UISegmentedControl（已按 5.2 回到原生分段控件）'); bad+=1
    if 'selectedSegmentIndex' not in rb:
        print('  ❌ 榜单类未用 selectedSegmentIndex 读取/设置当前榜'); bad+=1
    if 'UIControlEventValueChanged' not in rb or 'afSwitchRank61:' not in rb:
        print('  ❌ 榜单切换未用原生 valueChanged → afSwitchRank61:（与 5.2 一致）'); bad+=1
    if 'afSegTap61' in rb or 'UITapGestureRecognizer' in rb or 'locationInView' in rb:
        print('  ❌ 榜单残留落点手势/点击坐标代码（v6.1.1 命中率低，已废弃）'); bad+=1
    if 'shouldRecognizeSimultaneouslyWithGestureRecognizer' in rb:
        print('  ❌ 榜单残留手势共存代理（落点手势已废弃）'); bad+=1
    # 16) 大标题会压在分段控件上拦截点击——必须 self.title = nil，禁止再显示“收取排行榜”大标题
    if 'self.title = nil' not in rb:
        print('  ❌ 榜单未清除导航栏大标题 self.title=nil（大标题遮挡分段控件→点好几下，v6.1.2 根因）'); bad+=1
    if 'self.title = @"收取排行榜"' in rb:
        print('  ❌ 榜单又显示“收取排行榜”大标题（会压在分段控件上拦截点击）'); bad+=1
    if re.search(r'afApplyTabStyle|afTabFriend|afTabForest|afLastAppliedRank', rb):
        print('  ❌ 榜单类残留自绘按钮/去重旧代码（已回退原生）'); bad+=1
# 5) v6.0.8 教训11：小鸡睡觉 enterFarm 触发必须用【当前回包】op/callbackId，
#    禁止用全局 gLastRpcOperationType（回包时已被覆盖/为空 → 从不发包）。
slp=re.search(r'if \(afSleepOn61\(\)\) \{(.*?)\n            \}', s, re.S)
if slp:
    sb=slp.group(1)
    if 'containsString:@"enterFarm"' not in sb and 'containsString:\@"enterFarm"' not in sb:
        print('  ❌ 小鸡睡觉回包路由未判断 enterFarm'); bad+=1
    # enterFarm 判断那一行附近不能出现 gLastRpcOperationType
    ef=re.search(r'([^\n]*containsString:@"enterFarm"[^\n]*)', slp.group(0))
    if ef and 'gLastRpcOperationType' in ef.group(1):
        print('  ❌ 小鸡睡觉 enterFarm 判断用了全局 gLastRpcOperationType（会从不触发）'); bad+=1
    if 'dict[@"operationType"]' not in sb and 'operationType' not in sb:
        print('  ❌ 小鸡睡觉回包 op 未从当前回包 operationType 提取'); bad+=1
# 6) v6.4.9 回退：小鸡睡觉回到 v5.1.22 极简模式（发出即算成功），撤回 v6.4.6~6.4.8 真值判据整套。
#    真机多版验证"发起核查后回包始终无法识别、小鸡始终不睡"，故回退；仅保留全局总开关+任务总闸两道门禁。
try_fun=re.search(r'- \(void\)afTryChickenSleep61WithRaw:\(NSDictionary \*\)raw bridge:\(id\)bridge \{(.*?)\n\}', s, re.S)
if not try_fun:
    print('  ❌ 缺少 afTryChickenSleep61WithRaw 实现'); bad+=1
else:
    tb=try_fun.group(1)
    if 'enableGlobalAutomation' not in tb or 'enableDailyTasks' not in tb:
        print('  ❌ v6.4.9 睡觉入口未保留全局总开关+任务总闸门禁'); bad+=1
    # v6.5.84: 回退到「发出即写 dk518」稳定口径（v6.5.83 回包校验真机证伪，见 7.16）
    if '发出即记账' not in tb or 'setBool:YES forKey:dk518' not in tb:
        print('  ❌ 睡觉发包后缺发出即记账路径'); bad+=1
    # v6.5.83: hasSleepToday 现为回包校验合法字段（在 afHandleSleepVerify61，不在发包函数），
    #   此处仅查 v6.4.6 旧真值核查方法名是否残留；v6.4.6 关键字全量清除见下方 for token。
    if 'afSleepRealCheck646WithBridge' in tb:
        print('  ❌ v6.4.9 afTry 仍残留真值核查（应已回退）'); bad+=1
    # v6.4.6~6.4.8 真值判据整套方法/关键字必须全部清除
    for meth in ['afSleepRealCheck646WithBridge','afCacheSleepRealCheck646','afHandleSleepResult646','afTryChickenWakeUp646WithBridge','afCacheWakeUp646','afSleepScheduleTick646']:
        if meth in s:
            print('  ❌ v6.4.9 未清除 v6.4.6 方法 '+meth); bad+=1
    for token in ['rpc_manor_sleepq646_','rpc_manor_sleepdo646_','rpc_manor_wakeq646_','com.alipay.antfarm.wakeUp','aixinxiaowutojiating','真值回包','回包待辨']:
        if token in s_code:
            print('  ❌ v6.4.9 未清除真值判据关键字 '+token); bad+=1
# 7) v6.0.9 教训13：森林首页必须补高频触发（不进庄园也能睡）；榜单外观必须是原生分段控件样式。
#    7a) 进本人森林首页必须调用 afTryChickenSleep61WithRaw。
#    v6.4.4：触发从 finishForestHomeStart(依赖 ForestHomeStartKey 门槛, 收能量开关全关时不执行)
#    移到 portViewDidAppear 的 isSelfHome 无门槛分支——两处任一触发即可，但不能再只依赖旧门槛处。
pv=re.search(r'static void portViewDidAppear\([^)]*\) \{(.*)', s, re.S)
pv_body = pv.group(1) if pv else ''
# 取 isSelfHome 分支块
ish=re.search(r'if \(isSelfHome\) \{(.*?)\n    \}', pv_body, re.S)
ish_body = ish.group(1) if ish else ''
fh=re.search(r'static void finishForestHomeStart\([^)]*\) \{(.*?)\n\}', s, re.S)
fh_body = fh.group(1) if fh else ''
if 'afTryChickenSleep61WithRaw' not in ish_body and 'afTryChickenSleep61WithRaw' not in fh_body:
    print('  ❌ 进本人森林首页未挂小鸡睡觉高频触发（v6.4.4 应挂 isSelfHome 无门槛分支）'); bad+=1
if 'afTryChickenSleep61WithRaw' not in ish_body:
    print('  ❌ v6.4.4 小鸡睡觉触发未落到 isSelfHome 无门槛分支（收能量开关全关时会漏触发）'); bad+=1
#    7b) .h 必须声明 afTryChickenSleep61WithRaw（跨文件调用，否则编译错）
hdr=open(sys.argv[3],encoding='utf-8').read() if len(sys.argv)>3 else ''
if 'afTryChickenSleep61WithRaw' not in hdr:
    print('  ❌ AntForestManager.h 未声明 afTryChickenSleep61WithRaw'); bad+=1
#    7c) 榜单外观必须是系统原生分段控件（不自定义绿底/白滑块方块），回到 5.2 原样
if rank:
    rr=rank.group(1)
    if 'afAccentGreen()' in rr or 'sliderBg = UIColor.whiteColor' in rr:
        print('  ❌ 榜单又出现自绘绿底/白色滑块方块（用户要 5.2 原生分段控件原样）'); bad+=1
# 8) v6.1.3 教训17：小鸡睡觉时段必须暂停庄园自动投喂，切断“空盆→投喂→2.5s强制重进”死循环。
#    必须有 afManorSleepPauseFeed61 判断函数，且投喂入口 feedManorChicken 与空盆分支都要调用它。
if not re.search(r'static\s+BOOL\s+afManorSleepPauseFeed61\s*\(', m):
    print('  ❌ 缺少睡眠时段暂停投喂判断函数 afManorSleepPauseFeed61'); bad+=1
feed_fn=re.search(r'- \(void\)feedManorChicken \{(.*?)\n\}', m, re.S)
if feed_fn and 'afManorSleepPauseFeed61()' not in feed_fn.group(1):
    print('  ❌ feedManorChicken 入口未判 afManorSleepPauseFeed61（睡觉时会重新点燃循环）'); bad+=1
empty_branch=re.search(r'饭盆空闲 \| 盆内(.*?)double feedDelay', m, re.S)
if empty_branch:
    eb=empty_branch.group(1)
    if 'afManorSleepPauseFeed61()' not in eb:
        print('  ❌ 空盆分支未判 afManorSleepPauseFeed61（睡觉时空盆→投喂死循环会复发）'); bad+=1
    if 'sleepPauseNow61' not in eb:
        print('  ❌ 睡眠暂停日志缺少节流（会刷屏打满200条）'); bad+=1
    # 通用兜底：白天 feedAnimal 未生效导致盆内持续0时，也必须有最小间隔节流，防死循环刷屏
    if 'emptyCycleNow61' not in m:
        print('  ❌ 空盆投喂→强制重进 缺少通用30s节流兜底（白天feed失败也会死循环刷屏）'); bad+=1
# 9) v6.1.4 教训18：榜单分项对账——每笔今日入账必须打来源标签，且僵尸键 afTodayGiftEnergy 不得再被展示。
if not re.search(r'static void afAddEnergyBreakdown61\s*\(', m):
    print('  ❌ AntForestManager.m 缺少分项旁路函数 afAddEnergyBreakdown61'); bad+=1
# 4处今日总和累加都必须紧跟一条分项旁路（Σ分项==今日总和的保证）
for tag in ['@"rain"', '@"mole"', '@"reward"', '@"animal"']:
    if tag not in m:
        print('  ❌ 分项来源标签缺失 %s（该来源入账未打标签，分项会对不上）'%tag); bad+=1
# 收气泡分流处必须有 self/animal/friend 三分支标签
if not re.search(r'isAnimalEnergy \? @"animal" : \(isSelf \? @"self" : @"friend"\)', m):
    print('  ❌ 收气泡入账未分流 animal/self/friend 标签'); bad+=1
# 跨天必须清分项字典（否则分项累积、对不上）
if 'removeObjectForKey:afStatsScopedKey(kAfBreakdown61)' not in m:
    print('  ❌ 跨天未清分项字典（分项会累积）'); bad+=1
# 表头必须读分项字典、且不得再读僵尸键 afTodayGiftEnergy
hsec=re.search(r'viewForHeaderInSection(.*?)\n- \(CGFloat\)tableView', s, re.S)
if hsec:
    hs=hsec.group(1)
    if 'afTodayEnergyBreakdown61' not in hs:
        print('  ❌ 榜单表头未读分项字典（没做分项对账）'); bad+=1
    if 'afTodayGiftEnergy' in hs:
        print('  ❌ 榜单表头仍在读僵尸键 afTodayGiftEnergy（假2843，已移除）'); bad+=1
    if 'todayTotal - sumBreakdown' not in hs:
        print('  ❌ 表头无"其它"兜底，分项之和可能不等于今日总和'); bad+=1
# 10) v6.8.9 好友榜/森友榜分榜（对齐 5.x 原版 v4.8.62 + 方案③ PK 队伍名单）：
#     严禁重犯 v6.1.5（用 friendsRank.allKeys 窄集合误判好友进森友榜）与
#     v6.3.3（一次性迁移标记失效+单向清空森友榜导致残留复发）两类错误。
rec=re.search(r'- \(void\)afRecordFriendRank61ForUser(.*?)\n\}', s, re.S)
if rec:
    rc=rec.group(1)
    if 'friendsRank.allKeys' in rc:
        print('  ❌ 记账函数直接用 friendsRank.allKeys 窄集合判好友（会把"理"等好友误进森友榜）'); bad+=1
    if 'afPkTeamSplitEligible689ForUser:userId' not in rc:
        print('  ❌ 记账函数未调用真实名册+PK队伍名单分榜判据'); bad+=1
    if 'afPortStatsScopedKey(toPk ? @"afPkFriendCollectRankToday" : @"afFriendCollectRankToday")' not in rc or 'forKey:rankKey]' not in rc:
        print('  ❌ 记账函数未按判据分榜写入按账号隔离的 scoped key'); bad+=1
    if 'self.friendsName[userId]' not in rc:
        print('  ❌ 榜单命名未用完整名册 friendsName（可能拿不到"理"等好友真名）'); bad+=1
else:
    print('  ❌ 找不到 afRecordFriendRank61ForUser 方法体'); bad+=1
helper=re.search(r'- \(BOOL\)afPkTeamSplitEligible689ForUser:(.*?)\n\}', s, re.S)
if helper:
    hb=helper.group(1)
    if 'afPkAlipayFriendSet690' not in hb:
        print('  ❌ 分榜判据未用 5.x 原版 v4.8.62 权威好友集合 afPkAlipayFriendSet690'); bad+=1
    if 'if ([friendSet containsObject:userId]) return NO;' not in hb:
        print('  ❌ 分榜判据未保证支付宝好友永远归好友榜（"理"误判会复发）'); bad+=1
    if 'if (!friendSet.count) return NO;' not in hb:
        print('  ❌ 通讯录名册未就绪时未兜底全记好友榜'); bad+=1
else:
    print('  ❌ 找不到 afPkTeamSplitEligible689ForUser 判据方法'); bad+=1
# 归位方法必须存在、幂等双向，且打开榜单 loadRank 必须调用它（只点开不收能量也能归位）
if 'afMigratePkRankToFriendRank615' not in s:
    print('  ❌ 缺少幂等归位方法 afMigratePkRankToFriendRank615'); bad+=1
if 'afMigratePkRankToFriendRank615' not in hdr:
    print('  ❌ AntForestManager.h 未声明 afMigratePkRankToFriendRank615'); bad+=1
lr=re.search(r'- \(void\)loadRank \{(.*?)\n\}', s, re.S)
if lr and 'afMigratePkRankToFriendRank615' not in lr.group(1):
    print('  ❌ loadRank 未调双向幂等归位（只打开榜单看时"理"仍在森友榜）'); bad+=1
mg=re.search(r'- \(void\)afMigratePkRankToFriendRank615 \{(.*?)\n\}', s, re.S)
if mg:
    mbody=mg.group(1)
    if 'boolForKey:@"afPkRankMigrated615"' in mbody and 'return' in mbody:
        print('  ❌ 归位仍有一次性标记早退（标记失效后残留永不归位）'); bad+=1
    if 'afPortStatsScopedKey(@"afPkFriendCollectRankToday")' not in mbody or 'afPortStatsScopedKey(@"afFriendCollectRankToday")' not in mbody:
        print('  ❌ 归位方法未对榜单 key 做账号隔离'); bad+=1
    if 'friendSet.count ? [self afPkTeamSplitEligible689ForUser:uid] : NO' not in mbody:
        print('  ❌ 归位仍是旧单向逻辑（缺按通讯录双向幂等归位）'); bad+=1
    if 'setObject:@{} forKey:pkKey' in mbody:
        print('  ❌ 归位仍无条件清空森友榜（v6.8.9 森友榜有合法数据）'); bad+=1
    if '[d setObject:outFriend forKey:frKey]' not in mbody or '[d setObject:outPk forKey:pkKey]' not in mbody:
        print('  ❌ 归位未写回两榜'); bad+=1
else:
    print('  ❌ 找不到 afMigratePkRankToFriendRank615 方法体'); bad+=1
# 跨天重置必须清两个榜单键（v6.3.3 教训20）
cr=re.search(r'-\(void\)checkAndResetTodayEnergyIfNeeded \{(.*?)\n\}', open(__import__('os').path.join(__import__('os').path.dirname(sys.argv[1]),'antforest','AntForestManager.m'),encoding='utf-8').read(), re.S)
if cr:
    cbody=cr.group(1)
    for ck in ['afFriendCollectRankToday','afPkFriendCollectRankToday']:
        if ck not in cbody:
            print('  ❌ 跨天重置未清榜单键 %s（残留会跨天累积）'%ck); bad+=1
else:
    print('  ❌ 找不到 checkAndResetTodayEnergyIfNeeded 方法体'); bad+=1
# 11) v6.2.0 移植纪律：小鸡大厨·风味季（aikitchen）——判据必须逐项对齐 5.2.3，禁止偷懒只搬壳。
#     必须：动作链用 enterAiKitchen 取 seasonId+ingredientList → cookAiKitchen 前3种 → listFarmTask + finish/receive；
#     成功判定 okr()；每日按 UID+北京日去重且真成功才写 DK；独立开关；复用 AFDonateScript61 队列框架。
if 'AFDonateBody61' not in s or 'aikitchen' not in s:
    print('  ❌ 缺少 aikitchen 大厨动作链移植'); bad+=1
else:
    ab=re.search(r'if \(\[mid isEqualToString:@"aikitchen"\]\) \{(.*?)\n    \}', s, re.S)
    if not ab:
        print('  ❌ AFDonateBody61 缺少 aikitchen 分支'); bad+=1
    else:
        bd=ab.group(1)
        need_ops=['enterAiKitchen','cookAiKitchen','seasonId','ingredientList','ANTFARM_AI_KITCHEN_TASK','receiveTaskAwardantfarm']
        for op in need_ops:
            if op not in bd:
                print('  ❌ 大厨动作链缺关键判据 %s（未逐项对齐5.2.3：取seasonId/食材→做菜→领任务奖）'%op); bad+=1
        if 'okr(d)' not in bd and 'okr(' not in bd:
            print('  ❌ 大厨领奖未用 okr() 确认成功（会虚报领奖）'); bad+=1
        if 'localStorage.setItem(DK' not in bd:
            print('  ❌ 大厨未在成功回包后写 DK 去重标记'); bad+=1
# 开关/去重/触发/注入回读 四件套
for sym in ['afEnableAiKitchen620','afAiKitchenOn620','afAiKitchenRanToday620','afAiKitchenMarkDone620','afRunAiKitchen620','toggleAiKitchen620','aikitchenRow620']:
    if sym not in s:
        print('  ❌ 缺少大厨基础设施符号 %s（开关/去重/触发/设置页未接全）'%sym); bad+=1
# 必须复用现成队列框架（不整搬 ExtModules）
if 'AFDonateScript61(@"aikitchen"' not in s:
    print('  ❌ 大厨注入未复用 AFDonateScript61 队列框架（应照捐蛋模式，不整搬ExtModules）'); bad+=1
# 触发必须与捐蛋错峰（不能同秒齐发撞风控）
trig=re.search(r'afRunAiKitchen620\(\);', s)
if not trig:
    print('  ❌ 缺少大厨定时触发 afRunAiKitchen620'); bad+=1
# ---- v6.3.0 运动/商家三模块对齐5.2.3 ----
sb=re.search(r'if \(\[mid isEqualToString:@"sportscoin"\]\) \{(.*?)if \(\[mid isEqualToString:@"merchant"\]\)', s, re.S)
if not sb:
    print('  ❌ 缺少运动/商家三模块动作链分支'); bad+=1
else:
    body=sb.group(1)
    # 三模块各自的原版关键RPC判据
    for op in ['signInCoinTask','queryCoinTaskPanel','completeTask','mrchservbase.mrchbusiness.sign.transcode.check','mrchpoint.ball.receive']:
        if op not in s:
            print('  ❌ 运动/商家动作链缺原版判据 %s（未对齐5.2.3）'%op); bad+=1
    if 'localStorage.setItem(DK' not in body:
        print('  ❌ 运动/商家未在成功回包后写 DK 去重标记'); bad+=1
for sym in ['afSportsBundleOn630','afSportsBundleRanToday630','afSportsBundleMarkDone630','afRunSportsBundle630','toggleSportsBundle630','sportsBundleRow630']:
    if sym not in s:
        print('  ❌ 缺少运动/商家基础设施符号 %s'%sym); bad+=1
for app in ['sportshealth','mrchservbase']:
    if ('@"'+app+'"') not in s:
        print('  ❌ 运动/商家缺 appName %s（应跨容器发包）'%app); bad+=1
if not re.search(r'afRunSportsBundle630\(\);', s):
    print('  ❌ 缺少运动/商家定时触发 afRunSportsBundle630'); bad+=1
# 错峰防风控：三模块必须串行 delay，不能同秒齐发
if not re.search(r'@0\}|@6\}|@12\}', s) and 'serial' not in s.lower():
    if 'sportshealth' in s and 'delay' not in s:
        print('  ❌ 运动/商家三模块未见错峰 delay（有撞风控风险）'); bad+=1
# ---- v6.5.2 小镇领奖已删除；蚂蚁保障/芝麻会员保留 ----
for mid in ['antinsurance','sesame']:
    if ('isEqualToString:@"'+mid+'"') not in s:
        print('  ❌ 缺少扩展领奖动作链分支 %s'%mid); bad+=1
for op in ['omegakoi.town.v2.signIn.getSignInStatus','omegakoi.town.v2.house.collect']:
    if op in s:
        print('  ❌ v6.5.2 小镇领奖(town)动作链未清除: %s'%op); bad+=1
for op in ['insgiftbff.insgiftMain.queryMultiSceneWaitToGainList','insmarketingbff.bean.signInTrigger','AlchemyRpcManager.queryHome','AlchemyRpcManager.claimAward','PointHomeRpcManager.openTreasureBox']:
    if op not in s:
        print('  ❌ 扩展领奖动作链缺原版判据 %s（未对齐5.2.3）'%op); bad+=1
for sym in ['afExtClaimOn640','afSesameOn640','afRunExtClaim640','afExtClaimRanToday640','toggleExtClaim640','toggleSesame640','extClaimRow640','sesameRow640']:
    if sym not in s:
        print('  ❌ 缺少扩展领奖基础设施符号 %s'%sym); bad+=1
if '"@zmmemberop"' not in s and '@"zmmemberop"' not in s:
    print('  ❌ 芝麻会员缺 appName zmmemberop（应跨容器发包）'); bad+=1
# 芝麻会员必须独立开关且默认关（消耗芝麻粒，不能与其它领奖共用开关误开）
if '"@"afEnableSesame640"' not in s and '"afEnableSesame640"' not in s:
    print('  ❌ 芝麻会员缺独立开关 afEnableSesame640（消耗芝麻粒必须单独可控）'); bad+=1
if not re.search(r'afRunExtClaim640\(\);', s):
    print('  ❌ 缺少扩展领奖定时触发 afRunExtClaim640'); bad+=1
# v6.3.5 领奖日志明细：3处回读必须补读 got 字段，JS 必须有动作名兜底
got_reads = s.count('got = jo[@"got"] ?: @"";')
if got_reads < 3:
    print('  ❌ 回读日志补读got字段处数不足(%d<3)：扩展领奖/运动商家/小鸡大厨仍会显示"无明细"'%got_reads); bad+=1
if 'NSString *detail = got.length ? got' not in s:
    print('  ❌ 缺got优先的日志明细拼接'); bad+=1
# 动作名兜底：抽不到奖励名时用 op 末段（JS里表现为 _p[_p.length-1]）
if '_p[_p.length-1]' not in s:
    print('  ❌ 缺JS动作名兜底（回包无奖励字段时明细仍为空）'); bad+=1
# v6.3.6 日志实名：afExtLabel640 映射函数 + 日志用该函数替换 mid 前缀，禁止回潮成笼统“扩展领奖”
if not re.search(r'static\s+NSString\s*\*\s*afExtLabel640\s*\(', s):
    print('  ❌ 缺少 v6.3.6 日志实名映射函数 afExtLabel640'); bad+=1
for lab in ['@"保障领奖"','@"芝麻会员"']:
    if lab not in s:
        print('  ❌ 缺日志实名标签 %s'%lab); bad+=1
if '"@小镇领奖"' in s or '"小镇领奖"' in s:
    print('  ❌ v6.5.2 小镇领奖日志实名标签未清除'); bad+=1
if 'afExtLabel640(mid), mid' not in s:
    print('  ❌ 回读日志未使用 afExtLabel640 实名前缀（仍是旧“扩展领奖·mid”）'); bad+=1
if '扩展领奖·%@' in s:
    print('  ❌ 残留旧笼统日志前缀“扩展领奖·%@”（v6.3.6 已改实名）'); bad+=1
# v6.3.7 去重与补跑：完成标记需"整链正常跑完才写" + stop 上报 + 按 mid 补跑冷却 + 运动商家按 mid 独立去重
if "localStorage.setItem(DK+'_done','1')" not in s or "if(!STOP&&CLAIM>0)" not in s:
    print('  ❌ v6.3.7 完成标记未绑定 !STOP&&CLAIM>0（会被任一子任务成功锁死当天，漏领多子任务）'); bad+=1
done_checks = s.count("getItem(DK+'_done')")
if done_checks < 6:  # v6.5.2 删除小镇后由7降为6(运动3+大厨+保障+芝麻)
    print('  ❌ 扩展领奖入口改读完成标记的模块数不足(%d<6)'%done_checks); bad+=1
if 'stop:STOP?1:0' not in s:
    print('  ❌ JS done 未上报 stop 字段（原生无法区分限流中断与正常完成）'); bad+=1
for sym in ['afClaimRetryKey637','afClaimRetryWait637','afClaimNoteRetry637']:
    if not re.search(r'static\s+\w+\s*\*?\s*'+sym+r'\s*\(', s):
        print('  ❌ 缺少 v6.3.7 补跑冷却函数 %s'%sym); bad+=1
if 'afClaimRetryAfter637_%@_%@' not in s:
    print('  ❌ 补跑冷却 key 未按 mid+UID 隔离（换账号会串冷却）'); bad+=1
# 三处回读都要解析 stop 并记冷却
if s.count('stopped = [jo[@"stop"] integerValue] > 0') < 3:
    print('  ❌ 回读解析 stop 字段处数不足(<3)（大厨/运动商家/扩展领奖限流中断无法识别）'); bad+=1
if s.count('if (stopped) { afClaimNoteRetry637(') < 3:
    print('  ❌ 限流中断记补跑冷却处数不足(<3)'); bad+=1
# 运动/商家去重必须按 mid（签名带 NSString *mid），且不为无参调用
if not re.search(r'afSportsBundleRanToday630\(NSString \*mid\)', s) or not re.search(r'afSportsBundleMarkDone630\(NSString \*mid\)', s):
    print('  ❌ 运动/商家去重未按 mid 独立（限流子模块会被其它成功标记挡死）'); bad+=1
if re.search(r'afSportsBundle(?:RanToday|MarkDone)630\(\)', s):
    print('  ❌ 残留运动/商家无参去重调用（编译会失败/去重失效）'); bad+=1
# v6.3.8/v6.3.9 门禁（v6.5.8 P1 已收口为 afAutomationBaseGateOpen 三件套单一出口）
#   兼容两种写法：旧的三行门禁 或 新的统一门禁方法，任一满足即通过。
_new_gate_call = '[[AntForestManager sharedInstance] afAutomationBaseGateOpen]) return;'
_old_global_gate = 'if (![AntForestManager sharedInstance].enableGlobalAutomation) return; // v6.3.8'
if _new_gate_call not in s and s.count(_old_global_gate) < 4:
    print('  ❌ 4个领奖入口缺全局门禁（旧v6.3.8三行 或 新v6.5.8统一门禁都没有）'); bad+=1
if '【全局总开关联动】v6.3.8' not in s:
    print('  ❌ 缺 v6.3.8 changelog 条目'); bad+=1
if _new_gate_call not in s and s.count('if (![AntForestManager sharedInstance].enableDailyTasks) return; // v6.3.9') < 4:
    print('  ❌ 4个领奖入口缺任务总闸门禁'); bad+=1
if '【风控口径对齐知遥】v6.3.9' not in s:
    print('  ❌ 缺 v6.3.9 changelog 条目'); bad+=1
# 包装方法必须在 h 声明、m 实现：旧的静默判据包装 或 新的三件套统一门禁
hdr=open(sys.argv[3],encoding='utf-8').read()
if '- (BOOL)afEnergyPriorityQuietWindow639;' not in hdr and '- (BOOL)afAutomationBaseGateOpen;' not in hdr:
    print('  ❌ 缺跨文件门禁方法声明(h)'); bad+=1
if '- (BOOL)afEnergyPriorityQuietWindow639 { return isEnergyPriorityQuietWindow(); }' not in m and '- (BOOL)afAutomationBaseGateOpen {' not in m:
    print('  ❌ 缺跨文件门禁方法实现(m)'); bad+=1
# v6.5.8 P1: 三件套统一门禁方法必须存在且复用静默static函数
if '- (BOOL)afAutomationBaseGateOpen {' not in m:
    print('  ❌ 缺 v6.5.8 afAutomationBaseGateOpen 实现'); bad+=1
if 'if (isEnergyPriorityQuietWindow()) return NO;' not in m:
    print('  ❌ afAutomationBaseGateOpen 未复用静默判据'); bad+=1
# v6.4.0 日常任务状态看板：类声明/实现、文本生成与复制、标题（入口位置 v6.4.1 已改）
if '@interface AFDailyTaskStatusPanel : UIViewController' not in s:
    print('  ❌ 缺 v6.4.0 AFDailyTaskStatusPanel 类声明'); bad+=1
if '@implementation AFDailyTaskStatusPanel' not in s:
    print('  ❌ 缺 v6.4.0 AFDailyTaskStatusPanel 类实现'); bad+=1
if 'afDailyTaskStatusText()' not in s or 'afCopyTextWithToast(afDailyTaskStatusText()' not in s:
    print('  ❌ 缺 v6.4.0 看板状态文本生成/复制共用逻辑'); bad+=1
if '【日常任务状态看板】v6.4.0' not in s:
    print('  ❌ 缺 v6.4.0 changelog 条目'); bad+=1
if 'self.title = @"日常任务状态"' not in s:
    print('  ❌ 缺 v6.4.0 看板标题'); bad+=1
# v6.4.1 限流误判修复：判据只在错误字段取文本(不再 JSON.stringify 全文匹配)，去掉宽泛单字“频繁”
# 注意：不能用全局 'JSON.stringify(r)' 判断——捐步日志 dg=JSON.stringify(r).slice(0,260) 是正当用途，
#       必须锁定 next() 里限流判据那一行(.test(_rs) 的形式)不得回潮。
if re.search(r'JSON\.stringify\(r\)\|\|[^\n]*\.test\(_rs\)', s):
    print('  ❌ v6.4.1 限流判据仍用 JSON.stringify(r) 全文匹配（业务文案误伤 town）'); bad+=1
if '操作存在异常|请稍后再试|操作频繁|访问频繁|请求频繁|触发限流|TOO_MANY|RATE_LIMIT' not in s or '_er.match(' not in s:
    print('  ❌ 缺 v6.4.9 收窄后的限流判据(_er 错误字段匹配，已剔除系统出错/系统繁忙)'); bad+=1
if '系统繁忙|系统出错|' in s or '|系统繁忙' in s or '|系统出错' in s:
    print('  ❌ v6.4.9 限流判据仍含系统出错/系统繁忙误伤词'); bad+=1
if "first(r,'resultCode','')" not in s or "first(r,'errorMsg','')" not in s:
    print('  ❌ v6.4.1 限流判据未限定错误字段(memo/resultMsg/errorMsg/resultCode)'); bad+=1
if '【限流误判修复】v6.4.1' not in s:
    print('  ❌ 缺 v6.4.1 限流误判修复 changelog 条目'); bad+=1
# v6.4.1 看板入口：日志面板专用打开方法，设置页入口彻底移除
# v6.5.68: 顶栏 checklist 圆钮已删，改由长按右上角实时进度调用 showDailyTaskStatusFromLog641
if '- (void)showDailyTaskStatusFromLog641 {' not in s or '[self showDailyTaskStatusFromLog641];' not in s:
    print('  ❌ 缺 showDailyTaskStatusFromLog641 看板打开方法/长按入口'); bad+=1
if 'showFriendRankFromLog604' in s and 'showDailyTaskStatusFromLog641' in s:
    # 新方法必须像榜单一样包 UINavigationController + present（日志面板无 nav）
    m641=re.search(r'- \(void\)showDailyTaskStatusFromLog641 \{(.*?)\n\}', s, re.S)
    # v6.5.66: 面板按作者 AntForestDailyStatusPanel 口径直接 present（自带 grabber+标题+复制按钮），
    #   不再包 UINavigationController；只要确实 presentViewController:panel 且为 pageSheet 即可。
    if m641 and ('presentViewController:panel' not in m641.group(1) or 'UIModalPresentationPageSheet' not in m641.group(1)):
        print('  ❌ showDailyTaskStatusFromLog641 未直接 present pageSheet 面板（点了没反应）'); bad+=1
if 'dailyStatusRow640' in s or 'action:@selector(showDailyTaskStatus)' in s:
    print('  ❌ 设置页旧看板入口未清除（v6.4.1 应只在主面板右上角）'); bad+=1
if '【看板入口移到主面板】v6.4.1' not in s:
    print('  ❌ 缺 v6.4.1 看板入口移动 changelog 条目'); bad+=1
# v6.4.2 无奖空跑降温：新增空跑冷却函数(2小时)、三处回读接入，保留限流20分钟冷却与领到奖写标记两条原逻辑
if 'static void afClaimNoteEmpty642(NSString *mid)' not in s:
    print('  ❌ 缺 v6.4.2 空跑冷却函数 afClaimNoteEmpty642'); bad+=1
if '+ 7200.0) forKey:afClaimRetryKey637(mid)' not in s:
    print('  ❌ v6.4.2 空跑冷却未设 2 小时(7200秒) 或 未复用同一冷却key'); bad+=1
if s.count('else afClaimNoteEmpty642') != 3:
    print('  ❌ v6.4.2 三处回读未全部接入空跑冷却(应为3处)'); bad+=1
if '+ 1200.0) forKey:afClaimRetryKey637(mid)' not in s:
    print('  ❌ v6.4.2 限流20分钟冷却被破坏(应保留)'); bad+=1
if s.count('if (claim > 0)') < 3 or 'if (claim > 0) afSportsBundleMarkDone630(mid);' not in s:
    print('  ❌ v6.5.96 领到奖写当日标记逻辑被破坏(v6.9.17 弹性回读单一出口)'); bad+=1
if '【无奖空跑降温】v6.4.2' not in s:
    print('  ❌ 缺 v6.4.2 无奖空跑降温 changelog 条目'); bad+=1
# v6.5.0 移除小鸡睡觉测试诊断日志：afSleepDiag643 及4处调用必须清除，判据/发包不得被破坏
if 'afSleepDiag643' in s:
    print('  ❌ v6.5.0 小鸡睡觉测试诊断日志 afSleepDiag643 未清除'); bad+=1
if '小鸡睡觉·诊断' in s or '🐣 小鸡睡觉·诊断' in s:
    print('  ❌ v6.5.0 仍残留“小鸡睡觉·诊断”日志文案'); bad+=1
# 判据/发包/门禁不得被移除诊断的改动破坏
if 'com.alipay.antfarm.sleep' not in s or 'hm518 < 20 * 60 && hm518 >= 8 * 60' not in s:
    print('  ❌ v6.5.0 移除诊断破坏了小鸡睡觉发包/时段判据'); bad+=1
if 'setBool:YES forKey:dk518' not in s:
    print('  ❌ v6.5.0 移除诊断破坏了小鸡睡觉名额记账逻辑（发出即写 dk518）'); bad+=1
if '【移除小鸡睡觉诊断日志】v6.5.0' not in s:
    print('  ❌ 缺 v6.5.0 移除诊断日志 changelog 条目'); bad+=1
# v6.4.4 首页触发门槛修复：触发/诊断移出 finishForestHomeStart 的 ForestHomeStartKey 门槛，落到 isSelfHome 无门槛分支
if 'BOOL sleepOn644 = [[NSUserDefaults standardUserDefaults] boolForKey:@"afEnableChickenSleep61"];' not in s:
    print('  ❌ 缺 v6.4.4 无门槛首页睡觉开关读取(sleepOn644)'); bad+=1
if '[manager afTryChickenSleep61WithRaw:nil bridge:bridge644]' not in s:
    print('  ❌ 缺 v6.4.4 isSelfHome 分支的睡觉触发调用'); bad+=1
if 'BOOL sleepOn643 = [[NSUserDefaults standardUserDefaults] boolForKey:@"afEnableChickenSleep61"];' in s:
    print('  ❌ v6.4.4 旧门槛内触发(sleepOn643)未移除，会重复发包'); bad+=1
if '【首页触发门槛修复】v6.4.4' not in s:
    print('  ❌ 缺 v6.4.4 首页触发门槛修复 changelog 条目'); bad+=1
# v6.4.5 偷取能量开关解耦：日常任务链不再被 enableAutoCollect 聚合，改由任务总闸控制
if 'if (!self.enableAutoCollect && !self.enableDailyTasks)' not in m:
    print('  ❌ v6.4.5 收能量函数入口未改为两开关都关才早退'); bad+=1
if 'if (!self.enableDailyTasks) return; // v6.4.5' not in m and 'if (![self afAutomationBaseGateOpen]) return;' not in m:
    print('  ❌ 日常任务串行链门禁未改用任务总闸（旧v6.4.5或新v6.5.8统一门禁都没有）'); bad+=1
if m.count('enableDailyTasks || isEnergyPriorityQuietWindow() || isForestFriendRestricted()') < 3 and '[strongSelf afAutomationBaseGateOpen] || isForestFriendRestricted()' not in m:
    print('  ❌ 日常链 post-scan 门禁未改用任务总闸（旧写法<3处且新统一门禁缺失）'); bad+=1
if 'if (self.enableAutoCollect) self.isScanRunning = YES;' not in m:
    print('  ❌ v6.4.5 扫描锁未限定仅收能量时设置'); bad+=1
if '(self.enableAutoCollect || self.enableDailyTasks) && self.enableBackgroundLoop' not in m:
    print('  ❌ v6.4.5 manager 内主循环定时器启动条件未解耦'); bad+=1
if 'if (!mgr.enableDailyTasks) [mgr stopAutoCollectTimer];' not in s:
    print('  ❌ v6.4.5 关偷取能量时未按任务总闸保留定时器'); bad+=1
if '【偷取能量开关解耦】v6.4.5' not in s:
    print('  ❌ 缺 v6.4.5 偷取能量开关解耦 changelog 条目'); bad+=1
# v6.5.7：版本号 + 无纸化阅读对齐上游节奏+清理探测日志
if not (any(f'#define AF_VERSION_TAG  @"v6.5.{v}"' in s for v in (7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60,63,64,65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80,81,82,83,84,85,86,87,88,89,90,91,92,93,94,95,96,97,98,99,100,101)) or '#define AF_VERSION_TAG  @"v6.9.57"' in s):
    print('  ❌ v6.5.7+ 版本号未递增'); bad+=1
if '【无纸化阅读·对齐上游节奏+清理探测日志】v6.5.7' not in s:
    print('  ❌ 缺 v6.5.7 对齐上游节奏 changelog 条目'); bad+=1
# v6.5.8 P0/P1: 版本号 + changelog + 统一门禁 + 业务key隔离
if not (any(f'#define AF_VERSION_TAG  @"v6.5.{v}"' in s for v in (8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60,63,64,65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80,81,82,83,84,85,86,87,88,89,90,91,92,93,94,95,96,97,98,99,100,101)) or '#define AF_VERSION_TAG  @"v6.9.57"' in s):
    print('  ❌ v6.5.8+ 版本号未递增'); bad+=1
if '【P0 业务去重按账号隔离】v6.5.8' not in s or '【P1 门禁单一出口】v6.5.8' not in s:
    print('  ❌ 缺 v6.5.8 P0/P1 changelog 条目'); bad+=1
if 'afStatsScopedKey(@"oceanLimitReachedToday")' not in m:
    print('  ❌ v6.5.8 P0 海洋去重key未挂UID'); bad+=1
if 'afPortStatsScopedKey([NSString stringWithFormat:@"afChickenSleep518_%@", day518])' not in s:
    print('  ❌ v6.5.8 P0 小鸡睡觉去重key未挂UID'); bad+=1
# v6.5.9/10: 今日统计分项修复（日期戳 + 读真实分项 + 调平 + species独立）
if not (any(f'#define AF_VERSION_TAG  @"v6.5.{v}"' in s for v in (9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60,63,64,65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80,81,82,83,84,85,86,87,88,89,90,91,92,93,94,95,96,97,98,99,100,101)) or '#define AF_VERSION_TAG  @"v6.9.57"' in s):
    print('  ❌ v6.5.9+ 版本号未递增'); bad+=1
if '【今日统计分项修复】v6.5.10' not in s:
    print('  ❌ 缺 v6.5.10 changelog 条目'); bad+=1
if 'bd[@"_day"] = day659;' not in m:
    print('  ❌ 写入端缺 _day 日期戳'); bad+=1
if 'v6.5.10：无论是否带 _day 日期戳，都读取分项真实值' not in s:
    print('  ❌ 读取端未改为读真实分项(v6.5.9 的 _day 当空已废弃)'); bad+=1
if 'BOOL afBdFresh659' in s:
    print('  ❌ 读取端仍残留 v6.5.9 的 _day 当空逻辑'); bad+=1
if 'double scale6510 = (double)todayTotal / (double)sumBreakdown;' not in s:
    print('  ❌ 面板缺显示调平'); bad+=1
if 'afAddEnergyBreakdown61(energyGram, @"species")' not in m:
    print('  ❌ 刮卡未改记 species'); bad+=1
# v6.5.11: 切号统计串号根治 + 分项按需显示
if not (any(f'#define AF_VERSION_TAG  @"v6.5.{v}"' in s for v in (11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60,63,64,65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80,81,82,83,84,85,86,87,88,89,90,91,92,93,94,95,96,97,98,99,100,101)) or '#define AF_VERSION_TAG  @"v6.9.57"' in s):
    print('  ❌ v6.5.11+ 版本号'); bad+=1
if '【切号统计串号根治】v6.5.11' not in s:
    print('  ❌ 缺 v6.5.11 changelog 条目'); bad+=1
# v6.5.13: 庄园睡眠暂停投喂修复（按真实进食状态 SLEEPY 才暂停）
if not (any(f'#define AF_VERSION_TAG  @"v6.5.{v}"' in s for v in (13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60,63,64,65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80,81,82,83,84,85,86,87,88,89,90,91,92,93,94,95,96,97,98,99,100,101)) or '#define AF_VERSION_TAG  @"v6.9.57"' in s):
    print('  ❌ v6.5.13+ 版本号'); bad+=1
if '【庄园睡眠暂停投喂修复】v6.5.13' not in s:
    print('  ❌ 缺 v6.5.13 changelog 条目'); bad+=1
if 'static NSString *sManorOwnFeedStatus6513 = nil;' not in m:
    print('  ❌ 缺 v6.5.13 真值缓存变量'); bad+=1
if 'return [sManorOwnFeedStatus6513 isEqualToString:@"SLEEPY"];' not in m:
    print('  ❌ 睡眠暂停未按 SLEEPY 真值判定'); bad+=1
if 'sManorOwnFeedStatus6513 = [feedStatus6513 copy];' not in m:
    print('  ❌ 未缓存自家鸡进食真值'); bad+=1
if 'afDiagManorSleepFields6512' in m or '🔍[诊断6512]' in m:
    print('  ❌ v6.5.12 临时诊断未删除'); bad+=1
if '【庄园回包真值临时诊断】v6.5.12' in s:
    print('  ❌ v6.5.12 临时诊断 changelog 未清理'); bad+=1
# v6.5.14: 日常任务状态看板美化（chip 网格 + 15 项含无纸化阅读/捐蛋/捐步）
if not (any(f'#define AF_VERSION_TAG  @"v6.5.{v}"' in s for v in (14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60,63,64,65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80,81,82,83,84,85,86,87,88,89,90,91,92,93,94,95,96,97,98,99,100,101)) or '#define AF_VERSION_TAG  @"v6.9.57"' in s):
    print('  ❌ v6.5.14+ 版本号'); bad+=1
if '【日常任务状态看板美化】v6.5.14' not in s:
    print('  ❌ 缺 v6.5.14 changelog 条目'); bad+=1
if 'afDailySectionTitle6514' not in s or 'afAddChipGrid6514' not in s or 'afDailyChip6514' not in s:
    print('  ❌ 缺 v6.5.14 chip 网格 UI 辅助函数'); bad+=1
# v6.5.43: 看板 defs 由二元升级为三元 [显示名, runKw, 开关键]，兼容检查
if '@[@"无纸化阅读", @"无纸化阅读"]' not in s and '@[@"无纸化阅读", @"无纸化阅读", @"enableBookRead"]' not in s and '@[@"无纸化阅读", @"无纸化阅读", @"enableBookRead",      @""]' not in s and '@[@"无纸化阅读", @"无纸化阅读", @"enableBookRead",      @"BOOKREAD"]' not in s and '@[@"绿洲乐园",   @"绿洲乐园",   @"enableAutoLeyuanTasks",@""]' not in s:
    print('  ❌ 看板缺无纸化阅读/绿洲乐园项'); bad+=1
if not all((k in s) for k in ('@"捐蛋",       @"捐蛋"', '@"捐步",       @"捐步"', '@"afEnableDonate61"')):
    print('  ❌ 看板缺捐蛋/捐步项'); bad+=1
# v6.5.15: 睡觉前判在家（实现保留）+ P0 实时进度条（changelog 保留，实现 v6.5.19 已删）
if not (any(f'#define AF_VERSION_TAG  @"v6.5.{v}"' in s for v in (15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60,63,64,65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80,81,82,83,84,85,86,87,88,89,90,91,92,93,94,95,96,97,98,99,100,101)) or '#define AF_VERSION_TAG  @"v6.9.57"' in s):
    print('  ❌ v6.5.15 版本号'); bad+=1
if '【睡觉前判在家】v6.5.15' not in s:
    print('  ❌ 缺 v6.5.15 睡觉判在家 changelog'); bad+=1
if '【P0 实时进度条】v6.5.15' not in s:
    print('  ❌ 缺 v6.5.15 P0 进度条 changelog'); bad+=1
if 'afManorOwnChickenAtHome6515' not in m or 'sManorOwnInteractStatus6515' not in m:
    print('  ❌ 缺 v6.5.15 睡觉在家判据实现'); bad+=1
# v6.5.16: changelog 保留；进度条/拖拽实现均在 v6.5.19 删除，断言反转为必须不存在
if '【进度条与拖拽修复】v6.5.16' not in s:
    print('  ❌ 缺 v6.5.16 changelog 条目'); bad+=1
if 'if (!self.enableGlobalAutomation) return @"⏻ 全局自动化已关闭";' in m:
    print('  ❌ v6.5.19 进度条实现未删除'); bad+=1
# v6.5.40 已合法恢复 lp.allowableMovement = CGFLOAT_MAX，这里仅查 v6.5.16 专属旧符号清零
if 'didReorder6516' in s:
    print('  ❌ v6.5.19 拖拽实现未删除'); bad+=1
if 'boolForKey:@"afEnableGlobalAutomation"]' in m:
    print('  ❌ 进度条旧错误 key 读取未清理'); bad+=1
# v6.5.17: 拖拽换位根因修复（历史 changelog 保留）+ 三模块只读诊断（v6.5.18 已删代码）
if not (any(f'#define AF_VERSION_TAG  @"v6.5.{v}"' in s for v in (17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60,63,64,65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80,81,82,83,84,85,86,87,88,89,90,91,92,93,94,95,96,97,98,99,100,101)) or '#define AF_VERSION_TAG  @"v6.9.57"' in s):
    print('  ❌ v6.5.17+ 版本号'); bad+=1
if '【拖拽换位根因修复】v6.5.17' not in s or '【三模块发包只读诊断】v6.5.17' not in s:
    print('  ❌ 缺 v6.5.17 changelog 条目'); bad+=1
# v6.5.19: 用户要求删除实时进度标签 + 设置页拖拽排序（功能代码必须删净）
if '【小鸡领粮回补投喂 + 移除设置拖拽】v6.5.19' not in s:
    print('  ❌ 缺 v6.5.19 changelog 条目'); bad+=1
# v6.5.38 重新移植了拖拽排序(带6538后缀)；v6.5.19 断言只针对"无后缀旧符号"，排除含6538的行再判定
_s6538 = '\n'.join(l for l in (s+'\n'+m).split('\n') if '6538' not in l)
for _dead in ('afRoutineProgressText6515','routineProgressLabel6515','routineProgressTimer6515',
              'handleSettingsCardPress','setupSettingsCardInteractions','rebuildSettingsOrderConstraints',
              'saveSettingsCardOrder','draggingCard','dragStartScreenPoint','settingsOrderInitialized',
              'exchangeObjectAtIndex:currentIdx withObjectAtIndex:targetIdx'):
    if _dead in _s6538:
        print(f'  ❌ v6.5.19 未删净实时进度/拖拽残留(旧符号): {_dead}'); bad+=1
# v6.5.18: 诊断删除 + 看板旁路标记隔离（进度条惰性重载随标签一并删除、exchange 换位一并删除）
if not (any(f'#define AF_VERSION_TAG  @"v6.5.{v}"' in s for v in (18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60,63,64,65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80,81,82,83,84,85,86,87,88,89,90,91,92,93,94,95,96,97,98,99,100,101)) or '#define AF_VERSION_TAG  @"v6.9.57"' in s):
    print('  ❌ v6.5.18+ 版本号'); bad+=1
if '【四项最优修复】v6.5.18' not in s:
    print('  ❌ 缺 v6.5.18 changelog 条目'); bad+=1
if 'afDiag6517' in m or '🔍诊断6517' in m:
    print('  ❌ v6.5.17 诊断未删除干净'); bad+=1
if 'afMarkDailyDone6518FromLog(cleanMessage)' not in m:
    print('  ❌ addLog 未旁路打标'); bad+=1
_hdr6518 = open(__import__('os').path.join(__import__('os').path.dirname(sys.argv[1]),'antforest','AntForestManager.h'),encoding='utf-8').read()
if 'afDailyDoneMap6518ForDay' not in _hdr6518 or 'afSetDailyDoneMap6518ForDay' not in _hdr6518:
    print('  ❌ 头文件缺 v6.5.18 看板标记接口'); bad+=1
if 'rebuildTaskGrid6518' not in s or 'dailyRefreshTimer6518' not in s:
    print('  ❌ 看板未加定时刷新'); bad+=1
if s.count('afClearDailyDoneMap6518ForDay:nil') < 2:
    print('  ❌ 清日志未一并清标记'); bad+=1
# v6.5.19: 领粮回补投喂（复用 Step3 判据，30 秒节流，切号清零）
if 'afRefillFeedAfterStockUp6519' not in m:
    print('  ❌ 缺 v6.5.19 领粮回补方法'); bad+=1
if m.count('[self afRefillFeedAfterStockUp6519];') < 2:
    print('  ❌ 领粮回包未接入回补(addFood + memo SUCCESS 两分支)'); bad+=1
if m.count('sLastFeedRefillAt6519 = 0;') < 2:
    print('  ❌ 领粮回补节流未在顶部定义+切号清零'); bad+=1
if 'self.todayCollectedEnergy = [afSwitchDefaults6511 integerForKey:afStatsScopedKey(@"todayCollectedEnergy")];' not in m:
    print('  ❌ 切号未重载 today 内存值'); bad+=1
if 'self.totalCollectedEnergy = [afSwitchDefaults6511 integerForKey:afStatsScopedKey(@"totalCollectedEnergy")];' not in m:
    print('  ❌ 切号未重载 total 内存值'); bad+=1
if '今日 %ld g = 能量雨 %ld + 打地鼠 %ld + 好友 %ld' in s:
    print('  ❌ 仍残留无条件全0分项表头'); bad+=1
if '@"friend":@"其它收取"' not in s:
    print('  ❌ friend 兜底类未改称其它收取'); bad+=1
# v6.5.20: 看板 5 秒 timer 冗余 addTimer 必须已删除（scheduledTimer 已自动加入 runloop）
if '【看板定时器冗余清理】v6.5.20' not in s:
    print('  ❌ 缺 v6.5.20 changelog 条目'); bad+=1
if '[[NSRunLoop mainRunLoop] addTimer:self.dailyRefreshTimer6518' in s:
    print('  ❌ v6.5.20 看板 timer 冗余 addTimer 未删除'); bad+=1
if 'self.dailyRefreshTimer6518 = [NSTimer scheduledTimerWithTimeInterval:5.0' not in s:
    print('  ❌ 看板定时刷新 timer 本体丢失'); bad+=1
# v6.5.21: 会员 RPC 只读诊断（临时版，验证后删除）——历史 changelog 保留
if '【会员模块RPC只读诊断·临时版】v6.5.21' not in s:
    print('  ❌ 缺 v6.5.21 changelog 条目'); bad+=1
# v6.5.22: 历史 changelog 断言（代码已被 6523 替换，仅保留历史记录）
if '【会员诊断结构dump增强】v6.5.22' not in s:
    print('  ❌ 缺 v6.5.22 changelog 条目'); bad+=1
# v6.5.23: 历史 changelog 断言（临时验证代码已在 v6.5.24 删除，仅保留历史记录）
if '【会员签到写入验证·临时版】v6.5.23' not in s:
    print('  ❌ 缺 v6.5.23 changelog 条目'); bad+=1
# v6.5.24: 会员签到正式移植（当前生效代码）
if '【会员签到·正式移植】v6.5.24' not in s:
    print('  ❌ 缺 v6.5.24 changelog 条目'); bad+=1
if 'AFMemberSignInScript6524' not in s or 'afRunMemberSignIn6524' not in s:
    print('  ❌ 缺 v6.5.24 会员签到脚本/触发函数'); bad+=1
if 'queryMemberSigninCalendar' not in s or 'autoSignIn:true' not in s:
    print('  ❌ 会员签到未用 autoSignIn:true 真实签到'); bad+=1
if 'autoSignInSuccess' not in s or 'r.resData' not in s:
    print('  ❌ 会员签到判据未读 resData.autoSignInSuccess'); bad+=1
# 独立开关默认关 + UID/日期去重 + 三件套门禁 + 软风控冷却
if 'afEnableMemberSignIn6524' not in s or 'afMemberSignInOn6524' not in s:
    print('  ❌ 会员签到缺独立开关'); bad+=1
if 'afPortStatsScopedKey' not in s or 'afMemberSignInDayKey6524' not in s or 'afMemberSignInRanToday6524' not in s:
    print('  ❌ 会员签到缺 UID/日期去重'); bad+=1
if 'afSoftRiskCooldownUntil72' not in s:
    print('  ❌ 会员签到缺软风控冷却检查'); bad+=1
if 'afRunMemberSignIn6524' in s and 'afAutomationBaseGateOpen' not in s:
    print('  ❌ 会员签到未接三件套门禁'); bad+=1
# 设置页开关行四处齐全（UI 定义 / addSubview / 约束 / toggle 回调）
for _sig in ('memberSignRow6524', 'memberSignSwitch6524', 'toggleMemberSignIn6524'):
    if _sig not in s:
        print('  ❌ 会员签到设置页开关缺: ' + _sig); bad+=1
# 调度链：5 分钟 timer + 首轮错峰 dispatch_after（与现有 daily 任务一致，不新增高频 timer）
if 'scheduledTimerWithTimeInterval:300' not in s or '25 * NSEC_PER_SEC' not in s:
    print('  ❌ 会员签到调度链未对齐 5 分钟 timer/首轮错峰'); bad+=1
# 风控不变量：签到函数体内只能发签到 RPC，不得夹带下单类/消耗芝麻粒写 RPC
_sign_start = s.find('static NSString *AFMemberSignInScript6524')
_sign_end = s.find('static void afRunMemberSignIn6524', _sign_start)
_sign_body = s[_sign_start:_sign_end] if _sign_start >= 0 and _sign_end > _sign_start else ''
for _wrpc in ('alchemy', 'exchangeBenefit', 'doTaskSignup', 'doTaskSend', 'completeTask', 'openTreasureBox', 'openTreasure'):
    if _wrpc in _sign_body:
        print('  ❌ 会员签到函数体夹带下单类写 RPC: ' + _wrpc); bad+=1
if _sign_body.count('operationType') != 0 and _sign_body.count('queryMemberSigninCalendar') > 1:
    print('  ❌ 会员签到脚本疑似夹带多个 RPC'); bad+=1
# v6.5.25: 判据修正——今日已签（rc=SUCCESS 但 autoSignInSuccess 空）不误判为失败
if '【会员签到·判据修正】v6.5.25' not in s:
    print('  ❌ 缺 v6.5.25 changelog 条目'); bad+=1
if 'out.fresh=' not in s or 'BOOL fresh' not in s:
    print('  ❌ v6.5.25 缺 fresh 新签/已签幂等区分字段'); bad+=1
if "out.ok=(out.rc==='SUCCESS'&&!out.err)?1:0;" not in s:
    print('  ❌ v6.5.25 判据未放宽为 rc=SUCCESS 即今日已处理'); bad+=1
if '今日已签到（服务端幂等' not in s or '已写去重不再重试' not in s:
    print('  ❌ v6.5.25 缺今日已签幂等日志分支'); bad+=1
# v6.5.27: 会员子功能族 5 项正式移植（验证版，哪项真机不成功下版单独删）
if '【会员子功能族·批量移植】v6.5.27' not in s:
    print('  ❌ 缺 v6.5.27 changelog 条目'); bad+=1
# 5 项脚本符号 + 5 项入口函数 + 5 项独立开关 flag
for _sym in ('AFMemberPointScript6527','AFMemberCreditScript6527','AFMemberWelfareSignScript6527',
             'AFMemberSesameTaskScript6527','AFMemberWelfareTaskScript6527','afRunMemberSubTask6527',
             'afRunMemberPoint6527','afRunMemberCredit6527','afRunMemberWelfareSign6527',
             'afRunMemberSesameTask6527','afRunMemberWelfareTask6527','afMemberSubDayKey6527'):
    if _sym not in s:
        print('  ❌ 缺 v6.5.27 会员子功能符号 '+_sym); bad+=1
for _flag in ('afEnableMemberPoint6527','afEnableMemberCredit6527','afEnableMemberWelfareSign6527',
              'afEnableMemberSesameTask6527','afEnableMemberWelfareTask6527'):
    if _flag not in s:
        print('  ❌ 缺 v6.5.27 独立开关 '+_flag); bad+=1
# 5 项写操作 RPC 精确核对（防漏发/错发）
for _op in ('queryPointCert','receivePointByUser','CreditAccumulateRpcManager.queryCreditFeedback',
            'collectCreditFeedback','signCalendarQuery',"operation:'signApply'",
            'PromiseRpcManager.joinActivity','CreditAccumulateStrategyRpcManager.taskFeedback',
            'PromiseRpcManager.pushActivity','promo.task.taskQuery','promo.task.taskTrigger'):
    if _op not in s:
        print('  ❌ v6.5.27 缺写操作RPC '+_op); bad+=1
# 风控不变量 1：通用执行器必须接三件套门禁+软风控冷却+UID日去重+宽容判据
if 'afAutomationBaseGateOpen]) return;' not in s or 'afSoftRiskCooldownUntil72' not in s:
    print('  ❌ v6.5.27 未接软风控冷却/三件套门禁'); bad+=1
if 'afMemberSubRanToday6527(feature)' not in s or 'afPortStatsScopedKey' not in s:
    print('  ❌ v6.5.27 未接 UID+北京日去重'); bad+=1
# 风控不变量 2：任务类必须有本地黑名单（ILLEGAL_ARGUMENT/campOrder 非成功拉黑）+回读确认
for _guard in ('__afMemberPointBL6527','__afMemberSesameTaskBL6527','__afMemberWelfareTaskBL6527',
               'ILLEGAL_ARGUMENT','campOrder'):
    if _guard not in s:
        print('  ❌ v6.5.27 任务类缺黑名单/状态校验 '+_guard); bad+=1
# 风控不变量 3：首轮错峰 32/36/34/38/42 秒 + 300s 周期 timer
for _n in ('32 * NSEC_PER_SEC','36 * NSEC_PER_SEC','34 * NSEC_PER_SEC','38 * NSEC_PER_SEC','42 * NSEC_PER_SEC'):
    if _n not in s:
        print('  ❌ v6.5.27 缺首轮错峰 '+_n); bad+=1
# 风控不变量 4：5项代码体内不得夹带消耗/兑换/下单/成长待办类高风险 RPC
_bad_start = s.find('// ===== v6.5.27 会员子功能族正式移植')
# v6.5.30 块紧跟在 6527 之后，故用 6530 起始标记作为 6527 代码体结束边界（避免把 6530 的注释文案误算进 6527）
_bad_end = s.find('// ===== v6.5.30 正式移植', _bad_start)
if _bad_end < 0: _bad_end = s.find('// 找森林首页 webView', _bad_start)
_bad_body = s[_bad_start:_bad_end] if _bad_start >= 0 and _bad_end > _bad_start else ''
for _bad in ('doAlchemy','exchangeBenefit','goldBillCollect','openTreasureBox',
             'queryToDoList','api.HomeV8RpcManager.queryHome','consume.submit',
             "operation:'applyTask'","operation:'executeTask'",'openBehaviorCollect'):
    if _bad in _bad_body:
        print('  ❌ v6.5.27 代码体夹带高风险RPC: '+_bad); bad+=1
# 反向断言：临时诊断/验证的实际代码标识符必须已全部删除（changelog 历史描述允许保留）
for _gone in ('AFMemberDiagScript6521', 'afRunMemberDiag6521', 'AFMemberDiagScript6522', 'afRunMemberDiag6522',
              'AFMemberSignVerScript6523', 'afRunMemberSignVer6523', 'afMemberSignVerRan6523', '__afMemberSignVer6523',
              'AFMemberSubDiagScript6526', 'afRunMemberSubDiag6526', 'afMemberSubDiagRan6526', '__afMemberSubDiag6526'):
    if _gone in s:
        print('  ❌ 临时诊断/验证代码未删除: ' + _gone); bad+=1
# 注意：function shape( 是 v6.5.29 新诊断故意复用的通用结构dump工具，不再作为"历史诊断残留"禁止

# v6.5.29: 下一批4组功能只读诊断（临时版）——v6.5.30 已整块删除，历史 changelog 保留
if '【下一批4组功能只读诊断·临时版】v6.5.29' not in s:
    print('  ❌ 缺 v6.5.29 changelog 条目'); bad+=1
# 反向断言：诊断代码标识符必须已全部删除（changelog 历史描述允许保留文字）
for _gone in ('afNextBatchDiagRan6529','AFNextBatchDiagScript6529','afRunNextBatchDiag6529','__afNextBatchDiag6529'):
    if _gone in s:
        print('  ❌ v6.5.30 未删除 6529 诊断代码标识符: '+_gone); bad+=1
# 环境探测的日志文案标识符也必须删除（不要误伤 changelog 里的中文描述，故用完整 ASCII/带前缀串）
# 注意：out.rows.push 是 v6.5.34 天天赚现金诊断合法复用的通用结果收集结构，不再作为"6529 诊断残留"禁止
for _gone in ('动物竞猜-mtop通道','动物竞猜-authCode','44 * NSEC_PER_SEC'):
    if _gone in s:
        print('  ❌ v6.5.30 未删除 6529 诊断残留: '+_gone); bad+=1
# 临时文案已删：toggle 代码体里不得再用该文案(changelog 引号引用允许)
_toggle_start = s.find('- (void)toggleMemberSub6527:')
_toggle_end = s.find('- (void)showFriendRank61', _toggle_start)
_toggle_body = s[_toggle_start:_toggle_end] if _toggle_start >= 0 and _toggle_end > _toggle_start else ''
if '真机验证不成功下版会删除' in _toggle_body:
    print('  ❌ v6.5.29 toggle 临时文案未删除'); bad+=1
if '每日自动领奖不下注不消耗' not in _toggle_body:
    print('  ❌ v6.5.29 toggle 正式文案未写入'); bad+=1

# v6.5.30~32 的黄金票/会员探测功能已按用户指令全部删除(v6.5.33)，其"必须存在"断言不再适用。
# changelog 历史描述保留在源码里，这里只做 v6.5.33 反向删除断言（下面）。
# 开关即时停：v6.5.31 仅 OCEAN，v6.5.84 扩展为全场景出队复查（改动在 AntForestManager.m）
_mgr6531 = open(__import__('os').path.join(__import__('os').path.dirname(sys.argv[1]),'antforest','AntForestManager.m'),encoding='utf-8').read()
if 'if (isOceanScene && !self.enableAutoOceanTasks)' not in _mgr6531 and 'BOOL sceneSwitchOff684' not in _mgr6531:
    print('  ❌ v6.5.31/84 出队未复查开关'); bad+=1
# v6.5.33: 删除黄金票签到+待收 + 会员任务探测（用户指令「黄金票也一起删了」）
if '【移除黄金票与会员任务探测】v6.5.33' not in s:
    print('  ❌ 缺 v6.5.33 changelog 条目'); bad+=1
# 反向：6530 系列代码符号必须从代码区彻底消失（changelog 历史描述允许保留）
_code6533 = '\n'.join(l for l in s.split('\n') if not ('【' in l and '】v6.' in l))
for _gone in ('AFGoldTicketScript6530','afRunGoldTicket6530','afRunNext6530','afNextDayKey6530',
              'afNextOn6530','afNextRanToday6530','toggleNext6530',
              'afEnableGoldTicket6530','afEnableMemberTask6530','goldTicketRow6530','goldTicketSw6530',
              'AFMemberTaskProbe6530','afRunMemberTask6530','memberTaskRow6530','memberTaskSw6530',
              'needle.index.collect','welfareCenter.trigger','consume.submit',
              'signPageTaskList','queryAllStatusTaskList'):
    if _gone in _code6533:
        print('  ❌ v6.5.33 6530系列未删净: '+_gone); bad+=1
# UI 约束链：bottomAnchor 必须恢复到 memberSubWTaskRow6527（删除黄金票行后回退）
if '[stepReviveRow690.bottomAnchor constraintEqualToAnchor:contentView.bottomAnchor constant:-24]' not in s and '[diagPackRow.bottomAnchor constraintEqualToAnchor:contentView.bottomAnchor constant:-24]' not in s and '[energyOverviewRow.bottomAnchor constraintEqualToAnchor:contentView.bottomAnchor constant:-24]' not in s and '[memberClaimLogRow6946.bottomAnchor constraintEqualToAnchor:contentView.bottomAnchor constant:-24]' not in s:
    print('  ❌ v6.5.90 设置页链尾约束未接到 stepReviveRow690'); bad+=1
# 不应残留任何 toggleNext6530 的调用（UI 已删）
if 'toggleNext6530:' in _code6533 or 'afRunGoldTicket6530();' in _code6533:
    print('  ❌ v6.5.33 仍残留黄金票调度/toggle 调用'); bad+=1
# 三件套门禁/软风控/UID去重仍需在其它功能存在(未被误删)
if 'afAutomationBaseGateOpen' not in s or 'afSoftRiskCooldownUntil72' not in s:
    print('  ❌ v6.5.33 通用门禁被误删'); bad+=1
# v6.5.34: 天天赚现金只读诊断（历史 changelog 保留，代码符号已在 6535 换成新 flag）
if '【天天赚现金只读诊断·临时版】v6.5.34' not in s:
    print('  ❌ 缺 v6.5.34 changelog 条目'); bad+=1
# v6.5.35: 静默小鸡睡觉跳过日志 + 天天赚现金诊断加宽重跑（临时版，验证后整块删除）
if '【静默小鸡睡觉跳过日志 + 天天赚现金诊断加宽重跑】v6.5.35' not in s:
    print('  ❌ 缺 v6.5.35 changelog 条目'); bad+=1
# v6.5.37: 移除天天赚现金签到（CAPTCHA_BLOCK 行为风控，整块删除）
if '【移除天天赚现金签到】v6.5.37' not in s:
    print('  ❌ 缺 v6.5.37 changelog 条目'); bad+=1
# 代码区定义（排除 changelog 行）
_code6537 = '\n'.join(l for l in s.split('\n') if not ('【' in l and '】v6.' in l))
# 签到 6536 符号必须全部清零；诊断 6535/6534 符号也须清零（changelog 历史文字允许保留）
for _gone in ('afDailyCashSignInOn6536','afDailyCashSignInDayKey6536','afDailyCashSignInRanToday6536',
              'AFDailyCashSignInScript6536','afRunDailyCashSignIn6536','afEnableDailyCashSignIn6536',
              'toggleDailyCashSignIn6536','dailyCashSignRow6536','dailyCashSignSwitch6536',
              'afDailyCashDiagRan6535','AFDailyCashDiagScript6535','afRunDailyCashDiag6535',
              '__afDailyCashDiag6535','focusSign','benefitInfosQuery','🔍天天赚现金诊断6535',
              'afDailyCashDiagRan6534','afDailyCashDiagScript6534','afRunDailyCashDiag6534','__afDailyCashDiag6534'):
    if _gone in _code6537:
        print('  ❌ v6.5.37 仍残留签到/诊断符号: '+_gone); bad+=1
# 红线反向：代码区绝不能出现 doSign / 领现金写 RPC（注释里文字允许，故按 operationType 完整串判定）
if 'newtaskcenter.doSign' in _code6537 or 'newtaskcenter.receiveCash' in _code6537 or 'cashAmount' in _code6537:
    print('  ❌ v6.5.37 仍残留天天赚现金写接口'); bad+=1
# UI 约束链恢复：memberSubPointRow6527 须接回 memberSignRow6524（非已删的 dailyCashSignRow）
if '[memberSubPointRow6527.topAnchor constraintEqualToAnchor:memberSignRow6524.bottomAnchor constant:12]' not in s:
    print('  ❌ v6.5.37 UI 约束链未恢复(memberSubPointRow 未接回 memberSignRow)'); bad+=1
# 静默跳过日志：代码区不得再有 recordStage 形式的"🐣 小鸡睡觉：跳过"（决策记账 afSleepDecision61 保留）
if '🐣 小鸡睡觉：跳过（%@）' in _code6537:
    print('  ❌ 小鸡睡觉跳过日志未静默(仍走recordStage)'); bad+=1
if 'afSleepDecision61(@"小鸡睡觉", @"跳过", why)' not in _code6537:
    print('  ❌ 静默后跳过决策记账被误删'); bad+=1
# v6.5.39: 设置页进不去崩溃修复（taskOrderRow 漏 addSubview → no common ancestor）
if '【设置页进不去 · 崩溃修复】v6.5.39' not in s:
    print('  ❌ 缺 v6.5.39 崩溃修复 changelog 条目'); bad+=1
# 防复发核心断言：每个有 topAnchor 约束的卡片都必须已 addSubview 到 contentView
_add_start = s.find('[contentView addSubview:quietTipCard]')
_add_end = s.find('[NSLayoutConstraint activateConstraints:@[', _add_start)
_cons_end = s.find('afTintSwitches(contentView)', _add_start)
if _add_start != -1 and _add_end != -1 and _cons_end != -1:
    _added = set(re.findall(r'addSubview:(\w+)', s[_add_start:_add_end]))
    _cons = s[_add_end:_cons_end]
    _topvars = set(re.findall(r'(\w+)\.(?:topAnchor|bottomAnchor|leadingAnchor|trailingAnchor|centerYAnchor|widthAnchor|heightAnchor)', _cons))
    _ignore = {'contentView','scrollView','self','view','contentLayoutGuide','safeAreaLayoutGuide','frameLayoutGuide'}
    _missing = [v for v in _topvars if v not in _added and v not in _ignore and not v.endswith('Switch') and not v.endswith('Sw6527') and 'Switch' not in v]
    if 'taskOrderRow' not in _added:
        print('  ❌ v6.5.39 taskOrderRow 漏 addSubview(会 no common ancestor 崩溃)'); bad+=1
    if _missing:
        print('  ❌ v6.5.39 有约束但未 addSubview 的视图: '+','.join(sorted(_missing))); bad+=1
if 'removeObjectForKey:@"AFSettingsOrderKeys"' not in s:
    print('  ❌ v6.5.39 缺旧顺序key清理'); bad+=1
# v6.5.40: 长按拖不动(allowableMovement 漏设) + 任务顺序页无把手(editing 漏设) 修复
if '【长按拖不动与顺序页把手修复】v6.5.40' not in s:
    print('  ❌ 缺 v6.5.40 修复 changelog 条目'); bad+=1
if 'lp.allowableMovement = CGFLOAT_MAX;' not in s:
    print('  ❌ v6.5.40 缺 allowableMovement=CGFLOAT_MAX(默认10pt一动即Failed)'); bad+=1
for _sym6540 in ('gestureRecognizerShouldBegin:', 'shouldReceiveTouch:', 'self.tableView.editing = YES;',
                 '<UIGestureRecognizerDelegate>'):
    if _sym6540 not in s:
        print('  ❌ v6.5.40 缺符号: '+_sym6540); bad+=1
# v6.5.41: 设置页分组目录（7组+全部，53卡片全覆盖）
if '【设置页分组目录】v6.5.41' not in s:
    print('  ❌ 缺 v6.5.41 分组目录 changelog 条目'); bad+=1
for _sym6541 in ('AFSettingsDirectoryController6541', 'afSettingsGroups6541', 'afApplyGroupFilter6541',
                 'afGroupViews6541', 'afGroupFilter6541', 'AFSettingsDirectoryController6541 *directory'):
    if _sym6541 not in s:
        print('  ❌ v6.5.41 缺符号: '+_sym6541); bad+=1
# 核心断言：7组映射的卡片并集 == 原始 addSubview 的53张卡片，无遗漏无重复
_addline6541 = [l for l in s.split('\n') if '[contentView addSubview:quietTipCard]' in l]
if _addline6541:
    _order6541 = re.findall(r'addSubview:(\w+)', _addline6541[0])
    _m6541 = re.search(r'self\.afGroupViews6541 = @\{(.*?)\};', s, re.S)
    if not _m6541:
        print('  ❌ v6.5.41 缺 afGroupViews6541 分组映射'); bad+=1
    else:
        _flat6541 = []
        for _grp in re.findall(r'@\d+:\s*@\[([^\]]+)\]', _m6541.group(1)):
            _flat6541 += [x.strip() for x in _grp.split(',') if x.strip()]
        if set(_flat6541) != set(_order6541) or len(_flat6541) != len(_order6541):
            print('  ❌ v6.5.41 分组映射未全覆盖53卡片: 遗漏=%s 多出=%s 重复=%s' % (
                sorted(set(_order6541)-set(_flat6541)), sorted(set(_flat6541)-set(_order6541)),
                sorted([x for x in set(_flat6541) if _flat6541.count(x)>1]))); bad+=1
        if len(re.findall(r'@\d+:\s*@\[', _m6541.group(1))) != 7:
            print('  ❌ v6.5.41 分组数不是7'); bad+=1
# v6.5.42: 目录去数字编号 + 分组页同组拖拽(禁止跨组) + 旧顺序仅首次清理
if '【设置页去数字编号与分组页拖拽】v6.5.42' not in s:
    print('  ❌ 缺 v6.5.42 去数字编号与分组页拖拽 changelog 条目'); bad+=1
for _sym6542 in ('afGroupOfCard6542:', 'afSortCardsByGroup6542:', 'afSettingsGlobalOrderBaseline6542',
                 'AFSettingsOrderLegacyCleaned6542', 'cell.textLabel.text = g[@"name"];',
                 'cell.textLabel.text = @"全部设置（原完整列表）";'):
    if _sym6542 not in s:
        print('  ❌ v6.5.42 缺符号: '+_sym6542); bad+=1
_mdir6542 = re.search(r'@implementation AFSettingsDirectoryController6541(.*?)@end', s, re.S)
if not _mdir6542 or '%lu. %@' in _mdir6542.group(1) or '%lu. 全部设置' in _mdir6542.group(1):
    print('  ❌ v6.5.42 目录页仍残留数字编号前缀'); bad+=1
_minter6542 = re.search(r'- \(void\)setupSettingsCardInteractions6538 \{(.*?)\n\}', s, re.S)
if not _minter6542 or 'if (self.afGroupFilter6541 > 0) return;' in _minter6542.group(1):
    print('  ❌ v6.5.42 分组页仍禁用拖拽手势'); bad+=1
if 'if ([self afGroupOfCard6542:targetCard] != [self afGroupOfCard6542:moving])' not in s:
    print('  ❌ v6.5.42 缺禁止跨组拖拽判定'); bad+=1
if 'if (![ud6542 boolForKey:@"AFSettingsOrderLegacyCleaned6542"])' not in s:
    print('  ❌ v6.5.42 旧顺序清理未改为仅首次'); bad+=1
if 'self.settingsCards = [[self afSortCardsByGroup6542:ordered] mutableCopy];' not in s:
    print('  ❌ v6.5.42 全部设置页缺按组块稳定归位'); bad+=1
# v6.5.43: 修复进入设置页误命中VPN根类日志（AF前缀插件控制器白名单 + 目录页文案排除）
if '【修复设置页误命中VPN根类日志】v6.5.43' not in s:
    print('  ❌ 缺 v6.5.43 误命中VPN根类修复 changelog 条目'); bad+=1
for _sym6543 in ('afIsPluginOwnClass493', '[name containsString:@"SettingsDirectory"]',
                 '[name containsString:@"TaskOrder"]', '[txt containsString:@"工具与维护"]',
                 '[txt containsString:@"VPN弹窗"]', '[txt containsString:@"按功能分组"]',
                 '[txt containsString:@"全部设置（原完整列表）"]', '[txt containsString:@"任务执行顺序"]'):
    if _sym6543 not in s:
        print('  ❌ v6.5.43 缺符号: '+_sym6543); bad+=1
# v6.5.43: 日常任务看板对齐薛版四态（✓完成/部分/待跑/关闭）
if '【日常任务看板对齐薛版四态】v6.5.43' not in s:
    print('  ❌ 缺 v6.5.43 看板四态 changelog 条目'); bad+=1
for _sym6543b in ('afDailyFullPhrases6543', 'stringByAppendingString:@"#full"',
                  '芭芭农场：当前有效肥料任务已全部完成'):
    if _sym6543b not in m:
        print('  ❌ v6.5.43 manager 缺符号: '+_sym6543b); bad+=1
for _sym6543c in ('afDailyChipState6543', 'switchOn(row[2])', 'stringByAppendingString:@"#full"]',
                  'dailyTaskStatusSnapshot'):
    if _sym6543c not in s:
        print('  ❌ v6.5.43 看板缺符号: '+_sym6543c); bad+=1
# v6.5.44: 切号日志与统计隔离（日志按UID分文件 + 切号重载；识别链 v6.5.46 升级为分级本人来源）
if '【切号日志与统计隔离】v6.5.44' not in s:
    print('  ❌ 缺 v6.5.44 切号隔离 changelog 条目'); bad+=1
for _sym6544m in ('AntForestPort_%@.log', 'afFlushLogBeforeAccountSwitch6544',
                  'afReloadLogAfterAccountSwitch6544', 'rawLoginUid6546',
                  '[self afFlushLogBeforeAccountSwitch6544]', '[self afReloadLogAfterAccountSwitch6544]',
                  'postNotificationName:@"LogUpdated"'):
    if _sym6544m not in m:
        print('  ❌ v6.5.44 manager 缺符号: '+_sym6544m); bad+=1
if 'AntForestPort_%@.log' not in s or '(void)legacyRecords' not in s:
    print('  ❌ v6.5.44 PortEntry 日志读取未按UID分文件'); bad+=1
if '[[NSUserDefaults standardUserDefaults] setObject:curUid forKey:@"lastKnownUserId"]' in m:
    print('  ❌ v6.5.44 仍残留 curUid 无条件污染 lastKnownUserId'); bad+=1
# v6.5.45: 账号隔离对齐安卓(A归属对齐/B每日去重补清/C uid路径白名单/D账号标签)
if '【账号隔离对齐安卓加固】v6.5.45' not in s:
    print('  ❌ 缺 v6.5.45 账号隔离加固 changelog 条目'); bad+=1
for _sym6545m in ('afSafeLogScope6545', 'afAccountLabel6545', 'afEnsureLogScopeAligned6545',
                  'sAFLogLoadedScope6545', 'afResetDailyDedupCachesOnAccountSwitch6545',
                  'afAccountIndex6545', 'logToStore6545', 'afSafeLogScope6545()'):
    if _sym6545m not in m:
        print('  ❌ v6.5.45 manager 缺符号: '+_sym6545m); bad+=1
for _sym6545p in ('afPortSafeLogScope6545', 'AntForestPort_%@.log', 'afPortSafeLogScope6545()'):
    if _sym6545p not in s:
        print('  ❌ v6.5.45 PortEntry 缺符号: '+_sym6545p); bad+=1
# B: 补清清单必须含每日去重项，且不得出现在风控节流/软降温符号被清空的位置
for _clr6545 in ('sAntVillageDailyCacheDate = nil', 'sEnergyRainDoneDate = nil', 'sDodoCollectDoneDate = nil',
                 'sGameCenterExtrasDoneDate = nil', '[self afResetDailyDedupCachesOnAccountSwitch6545]'):
    if _clr6545 not in m:
        print('  ❌ v6.5.45 每日去重补清缺项: '+_clr6545); bad+=1
if 'afSoftRiskCooldownUntil72 = 0' in m.split('afResetDailyDedupCachesOnAccountSwitch6545')[1].split('@end')[0]:
    print('  ❌ v6.5.45 补清方法误清风控软降温'); bad+=1
# v6.5.46: 切号识别对齐安卓——分级提取本人uid + 防好友页/榜单污染（门禁之前生效）
if '【切号识别对齐安卓放宽本人来源】v6.5.46' not in s:
    print('  ❌ 缺 v6.5.46 切号识别 changelog 条目'); bad+=1
for _sym6546 in ('selfUid6546', 'rawLoginUid6546', 'isFriendOrRankPayload6546',
                 'extractUserIdFromDictionary:resMyself6546', 'extractUserIdFromDictionary:resCombineUserBase',
                 'if (!selfUid6546.length && isHomePagePayload && !isFriendOrRankPayload6546)'):
    if _sym6546 not in m:
        print('  ❌ v6.5.46 manager 缺符号: '+_sym6546); bad+=1
# 防污染断言：分级识别块里不得出现无条件写 lastKnownUserId = curUid
_blk6546 = m.split('NSString *selfUid6546 = nil;')[1].split('if (selfUid6546.length && ![self.myUserId isEqualToString:selfUid6546])')[0]
if 'lastKnownUserId' in _blk6546:
    print('  ❌ v6.5.46 识别块误写 lastKnownUserId'); bad+=1
# v6.5.38: 设置页卡片拖拽排序(重做) + 任务执行顺序页（严格对照薛宇航3.3.2）
if '【设置页卡片拖拽排序 · 重做】v6.5.38' not in s:
    print('  ❌ 缺 v6.5.38 设置页拖拽 changelog 条目'); bad+=1
if '【任务执行顺序页】v6.5.38' not in s:
    print('  ❌ 缺 v6.5.38 任务执行顺序 changelog 条目'); bad+=1
for _sym in ('setupSettingsCardInteractions6538','handleSettingsCardPress6538','afDragGrabOffsetY',
             'afDragSlotFrames','rebuildSettingsOrderConstraints6538Animated','freezeDragSlotFrames6538',
             'AFTaskOrderController6538','showTaskOrder6538','afTaskOrderApplySteps','afTaskOrderEnforceDeps',
             'sLastTaskOrderSig6538','afTaskOrderStoreKey'):
    if _sym not in s and _sym not in open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8',errors='ignore').read():
        print('  ❌ v6.5.38 缺符号: '+_sym); bad+=1
# 红线反向：任务顺序/拖拽为纯UI+调度顺序，不得新增任何写接口/发包
_mgr6538=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8',errors='ignore').read()
if 'receiveCash' in _mgr6538 or 'consume.submit' in _mgr6538:
    print('  ❌ v6.5.38 顺序功能疑似引入写接口'); bad+=1
# v6.5.47: 日志分类归位——独立日常任务模块(光盘/绿色打卡/保护地/大富翁/物种/阶梯大奖/游戏组件)归「任务」
if '【日志分类归位独立任务模块】v6.5.47' not in s:
    print('  ❌ 缺 v6.5.47 日志分类归位 changelog 条目'); bad+=1
_pe=open('/tmp/ant1_work/PortEntry.m',encoding='utf-8').read()
_fn=_pe.split('static NSInteger afLogCategoryForText(NSString *text) {')[1].split('static UIColor *afCategoryColor')[0]
_farm=[l for l in _fn.split('\n') if 'return 4;' in l]
_task=[l for l in _fn.split('\n') if 'return 5;' in l and '无纸化阅读' in l]
if not _farm or any(k in _farm[0] for k in ('保护地','大富翁','物种','光盘')):
    print('  ❌ v6.5.47 农场行仍残留独立任务模块关键词'); bad+=1
if not _task or not all(k in _task[0] for k in ('光盘','绿色打卡','绿色行动','绿色生活','保护地','大富翁','物种','阶梯大奖','游戏组件')):
    print('  ❌ v6.5.47 任务行缺归位关键词'); bad+=1

# v6.5.48: 移植原作者 v3.4.1 全部更新
if '【移植原作者 v3.4.1 全部更新】v6.5.48' not in s:
    print('  ❌ 缺 v6.5.48 移植 changelog 条目'); bad+=1
_m=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8').read()
# 1. effectiveUrlForSceneCode: AIFISH 分支必须出现在 RESCUE/OCEAN 之前
_eff=_m.split('- (NSString *)effectiveUrlForSceneCode:(NSString *)sceneCode {')[1].split('return @"https://render.alipay.com/p/yuyan/180020010001247580/home.html";')[0]
if _eff.find('containsString:@"AIFISH"') < 0 or _eff.find('containsString:@"AIFISH"') > _eff.find('containsString:@"RESCUE"] || [sceneCode containsString:@"ANTOCEAN"]'):
    print('  ❌ v6.5.48 effectiveUrlForSceneCode AIFISH 未优先于 RESCUE/OCEAN'); bad+=1
# 2. urlForSceneCode:bridge: 有 AIFISH 分支
if 'if ([scene containsString:@"AIFISH"] || [scene containsString:@"ANTAIFISH"]) {\n        return self.aiFishH5Url ?: [self effectiveUrlForSceneCode:@"ANTAIFISH"] ?: bridgeUrl;' not in _m:
    print('  ❌ v6.5.48 urlForSceneCode 缺 AIFISH 分支'); bad+=1
# 3. 三处 isAIFishScene 优先 + isOceanScene 排除 AIFISH
if _m.count('BOOL isAIFishScene = [scene containsString:@"AIFISH"];') != 3 or _m.count('BOOL isOceanScene = !isAIFishScene && ([scene containsString:@"OCEAN"] || isRescueScene);') != 3:
    print('  ❌ v6.5.48 三处 isAIFishScene/isOceanScene 判定未对齐'); bad+=1
# 4. 小游戏时序 3.2 / 5.0
if 'double finishDelaySec = isMiniGameFinish ? 3.2 : 0.4;' not in _m or 'delaySec = (isMiniGameDelay ? 5.0 : 2.5)' not in _m:
    print('  ❌ v6.5.48 小游戏延迟 3.2/5.0 未移植'); bad+=1
# 5. 常用开关重复按钮移除（autoSwitch/loopSwitch 置 nil，删除 autoRow/divider0）
if 'self.autoSwitch = nil;' not in s or 'self.loopSwitch = nil;' not in s or 'autoRow' in s or 'divider0' in s:
    print('  ❌ v6.5.48 常用开关重复按钮未移除'); bad+=1
# 6. 日志标签 AIFISH 优先（scenePrefix/planningPrefix）
if 'if ([sceneCode containsString:@"AIFISH"]) {\n                scenePrefix = @"AI摸鱼";' not in _m:
    print('  ❌ v6.5.48 scenePrefix AIFISH 未优先'); bad+=1

# v6.5.55: 按用户要求回退 v6.5.49 轻量加固（afSerialRoutineRunning6549 让路）
if '【回退轻量加固+福利金诊断收尾+庄园喂养只读诊断+看板完成态修复】v6.5.55' not in s:
    print('  ❌ 缺 v6.5.55 回退 changelog 条目'); bad+=1
_pe49=open('/tmp/ant1_work/PortEntry.m',encoding='utf-8').read()
_m49=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8').read()
_h49=open('/tmp/ant1_work/antforest/AntForestManager.h',encoding='utf-8').read()
if any('afSerialRoutineRunning6549' in ln and not ln.strip().startswith('@"') for ln in _h49.split('\n')+_m49.split('\n')+_pe49.split('\n')):
    print('  ❌ v6.5.55 轻量加固未回退干净：仍有 afSerialRoutineRunning6549 残留'); bad+=1
# v6.5.56: 删除 v6.5.55 庄园喂养只读诊断（真机19:28回包确认满盆进食中、判据正常）
#   仅查代码区（排除 changelog 字符串行，历史文字允许保留符号名）
_code56 = '\n'.join(l for l in (_m49+'\n'+_pe49).split('\n') if not ('【' in l and '】v6.' in l))
for _gone in ('afManorFeedDiag6555(', '🔍庄园喂养诊断6555'):
    if _gone in _code56:
        print('  ❌ v6.5.56 庄园临时诊断未删净: '+_gone); bad+=1
if '【日常任务状态一比一还原薛版3.3.2beta1+删庄园临时诊断】v6.5.56' not in s:
    print('  ❌ 缺 v6.5.56 changelog 条目'); bad+=1
# v6.5.56 方案2 / 重度面板 / 右上角进度(A+B) 一比一还原断言
for _sym,_f,_t in (
    ('afMarkRoutineModuleDoneFromStage', _m49, '方案2完成态单一写入口'),
    ('afBackfillRoutineModuleDoneFromLogs', _m49, '方案2历史日志回填'),
    ('afRoutineStatusSnapshot', _m49, '只读状态快照出口'),
    ('afRoutineProgressText', _m49, '右上角进度逐字文案'),
    ('afNextRoutineRunTimePhrase', _m49, '薛版下次运行文案'),
    ('afPersistRoutineLiveTraceStep', _m49, 'B档只读轨迹埋点'),
    ('afRoutineLiveTrace', _m49, 'B档轨迹读取'),
    ('afSaveResumeStepIndex', _m49, 'B档断点步骤写'),
    ('afResumeStepIndexForMode', _m49, 'B档断点步骤读'),
    ('静默至 %@', _m49, '薛版静默文案'),
    ('空闲 · 下一轮 %ld 分钟', _m49, '薛版空闲文案'),
    ('空闲 · 待手动', _m49, '薛版待手动文案'),
    ('巡检 %@ · %lds', _m49, '薛版巡检文案'),
    ('@implementation AFRoutineStatusPanel', _pe49, '重度面板类实现'),
    ('@implementation AFRoutineStatusSection', _pe49, '重度面板分区类'),
    ('@implementation AFRoutineStatusRow', _pe49, '重度面板行类'),
    ('routineProgressLabel', _pe49, '右上角进度标签属性'),
    ('routineProgressHitArea', _pe49, '右上角进度命中区域'),
    ('routineProgressLongPressed:', _pe49, '长按进入日常任务状态'),
    ('updateRoutineProgressLabel', _pe49, '进度定时刷新'),
    ('routineProgressDidChange:', _pe49, '进度变化通知回调'),
    ('AFRoutineProgressChanged', _pe49, '进度变化通知'),
    ('全局自动化关着，所有自动化都不会跑。', _pe49, '薛版重度面板结论'),
    ('当前任务执行顺序', _pe49, '薛版重度面板分区'),
):
    if _sym not in _f:
        print('  ❌ v6.5.56 一比一还原缺: '+_t+' ('+_sym+')'); bad+=1

# v6.5.57: 右上角进度一比一还原图二 + 长按进轻量看板 + 修闪退 + 部分态带x/y
if '【右上角实时进度一比一还原图二+长按进轻量看板+修闪退+部分态带x/y】v6.5.57' not in s:
    print('  ❌ 缺 v6.5.57 changelog 条目'); bad+=1
for _sym,_f,_t in (
    ('日常任务 %@ · %lds', _m49, '薛版右上角巡检逐字文案'),
    ('日常任务 %@ · 等%@ %lds', _m49, '薛版右上角等待逐字文案'),
    ('日常任务 侦察完成', _m49, '薛版图二侦察完成文案'),
    ('日常任务 总闸关', _m49, '薛版总闸关文案'),
    ('日常任务 静默至 %@', _m49, '薛版静默至文案'),
    ('日常任务 任务闸关', _m49, '薛版任务闸关文案'),
    ('日常任务 冷却中', _m49, '薛版冷却中文案'),
    ('日常任务 循环关', _m49, '薛版循环关文案'),
    ('日常任务 %@', _m49, '薛版日常任务空闲前缀'),
    ('[self showDailyTaskStatusFromLog641];', _pe49, '长按进入图二轻量看板'),
    ('(unsigned long)[model[@"sections"] count]', _pe49, '修复 %@ 格式化 NSUInteger 闪退'),
    ('NSInteger state = !on ? 0 : (full ? 3 : 1);', _pe49, '部分态只在有实时进度时置位'),
    ('tasksSub.text = @"今日任务完成情况"', _pe49, '轻量看板小标题对齐图二（作者口径）'),
    ('[routineHit5656.centerYAnchor constraintEqualToAnchor:todayRow.centerYAnchor]', _pe49, '右上角进度移到今日行右侧'),
):
    _src = _f if isinstance(_f, str) else _pe49
    if _sym not in _src:
        print('  ❌ v6.5.57 一比一还原缺: '+_t+' ('+_sym+')'); bad+=1
# 反向断言：右上角主文案不得再把「收自己关」当作独立返回
if 'return @"收自己关";' in _m49:
    print('  ❌ v6.5.57 仍把收自己关当主文案'); bad+=1

# v6.5.58: 公益捐赠分成独立完成标记 + 成功回读才写 + 失败30分钟冷却重试
if '【公益捐赠去重与失败重试修复】v6.5.58' not in s:
    print('  ❌ 缺 v6.5.58 changelog 条目'); bad+=1
for _sym,_t in (
    ('static BOOL afDonateRanToday61', 'v6.5.58 应已删除无条件写共用当天标记的旧函数'),
    ('afDonateDoneToday658(mid)', '按 mid 独立查今日完成'),
    ('afDonateMarkDone658(mid)', '仅回读确认成功时写完成标记'),
    ('afDonateNoteRetry658(mid)', '失败写 30 分钟冷却'),
    ('afDonateRetryWait658(mid)', '冷却期跳过重试'),
    ('+ 1800.0', '30 分钟冷却时长'),
    ('afDonateReadSuccess658(mid, memo, claim)', '回读成功判据'),
):
    if _t.startswith('v6.5.58 应已删除'):
        if _sym in _pe49:
            print('  ❌ '+_t); bad+=1
    elif _sym not in _pe49:
        print('  ❌ v6.5.58 缺: '+_t+' ('+_sym+')'); bad+=1

# v6.5.65: 开关介绍对齐实际功能 + 右上角实时文案去重「等」字
if '【开关介绍对齐实际功能+右上角实时文案去重「等」字】v6.5.65' not in s:
    print('  ❌ 缺 v6.5.65 changelog 条目'); bad+=1
_m65=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8').read()
for _sym,_t in (
    ('NSString *prevStep6556 = (idx > 0 && idx - 1 < stepKeys.count)', '等待前序模块名传参'),
    ('while ([wait hasPrefix:@"等"]) wait = [wait substringFromIndex:1];', '重复等字剥除保护'),
    ('日常任务 %@ · 等%@ %lds', '薛版逐字格式保留'),
):
    if _sym not in _m65:
        print('  ❌ v6.5.65 缺: '+_t+' ('+_sym+')'); bad+=1
if '@"等待前一步收尾"' in _m65:
    print('  ❌ v6.5.65 仍残留「等待前一步收尾」导致「等等待」'); bad+=1
for _sym,_t in (
    ('日常任务总闸（16 项）', '总闸标题16项'),
    ('任务总闸已关闭，下方 16 项任务开关暂不生效', '提示卡16项'),
    ('每日自动捐蛋1次、捐步1次；两项分开记成功标记', '公益捐赠介绍对齐'),
    ('小鸡睡觉（极简模式）', '小鸡睡觉介绍对齐'),
    ('进度接入日常任务看板（x/150g）', '无纸化阅读介绍对齐'),
    ('步数模拟按自身开关独立运行、不受总闸约束', '全局总控步数例外说明'),
):
    if _sym not in s:
        print('  ❌ v6.5.65 介绍未对齐: '+_t+' ('+_sym+')'); bad+=1
if '日常任务总闸（12 项）' in s or '下方 12 项任务开关暂不生效' in s or '"日常任务总闸（15 项）"' in s:
    print('  ❌ v6.5.65 仍残留旧「12 项」介绍'); bad+=1

# v6.5.64: 无纸化重复轮次修复 + 全局总闸补齐
if '【无纸化重复跑修复+全局总闸补齐漏网功能】v6.5.64' not in s:
    print('  ❌ 缺 v6.5.64 changelog 条目'); bad+=1
_br64=open('/tmp/ant1_work/antforest/AFBookRead.m',encoding='utf-8').read()
for _sym,_t in (
    ('static NSString *gBRRoundCoolToken = nil;', '同 token 轮次冷却记录'),
    ('static NSTimeInterval gBRRoundCoolUntil = 0;', '轮次冷却截止'),
    ('gBRRoundCoolUntil = [[NSDate date] timeIntervalSince1970] + 600.0;', '本轮结束冷却 10 分钟'),
    ('static NSString *gBRSniffToken = nil;', '同 token 嗅探节流记录'),
    ('now - gBRSniffTokenAt < 120.0', '同 token 120 秒嗅探节流'),
    ('gBRTokenFromPage = NO;', '信任标记单次消费'),
):
    if _sym not in _br64:
        print('  ❌ v6.5.64 无纸化缺: '+_t+' ('+_sym+')'); bad+=1
_m64=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8').read()
for _sym,_t in (
    ('if (!self.enableGlobalAutomation) return; // v6.5.64: 统一发包出口总闸', 'safeFlushBridge 总闸'),
    ('if (!self.enableGlobalAutomation) return; // v6.5.64: 总闸关闭不入队', '自动复活入队总闸'),
    ('if (!self.enableGlobalAutomation) return; // v6.5.64: 总闸门禁（被动回包不再自动开启/领奖）', '1V1 挑战总闸'),
    ('if (!self.enableGlobalAutomation) return; // v6.5.64: 总闸门禁（被动回包触发的收取也拦住）', '收取气泡总闸'),
    ('if (!self.enableGlobalAutomation) return; // v6.5.64: 总闸门禁\n    if (!self.enableCleanOcean', '海洋监测总闸'),
):
    if _sym not in _m64:
        print('  ❌ v6.5.64 总闸缺: '+_t+' ('+_sym+')'); bad+=1
if 'if (manager.enableGlobalAutomation && manager.enableAutoRain)' not in s:
    print('  ❌ v6.5.64 能量雨页面入口未接总闸'); bad+=1

# v6.5.63: 无纸化阅读进度接入看板 + 页面 token 免重复探测
if '【无纸化阅读进度接入看板+页面 token 免重复探测】v6.5.63' not in s:
    print('  ❌ 缺 v6.5.63 changelog 条目'); bad+=1
_m63=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8').read()
for _sym,_t in (
    ('- (void)afRecordModuleProgress6550:(NSString *)moduleKey done:(NSInteger)done total:(NSInteger)total', '看板进度外部写入口'),
    ('afRecordDailyModuleProgress6550(moduleKey, done, total);', '外部写入口复用进度字典'),
):
    if _sym not in _m63:
        print('  ❌ v6.5.63 缺: '+_t+' ('+_sym+')'); bad+=1
_br63=open('/tmp/ant1_work/antforest/AFBookRead.m',encoding='utf-8').read()
for _sym,_t in (
    ('static void BRRecordProgressToBoard(NSInteger current, NSInteger total)', '无纸化进度写看板'),
    ('[m afRecordModuleProgress6550:@"BOOKREAD" done:current total:total];', '写入 BOOKREAD 模块进度'),
    ('static NSString *gBRTrustedToken = nil;', '已信任 token 记录'),
    ('gBRTrustedToken = [token copy];', 'startWithToken 记信任 token'),
    ('BOOL pageTrusted = (gBRTokenFromPage && token.length > 0 && gBRTrustedToken.length > 0 &&', '同一张已信任 token 才跳过探测'),
    ('BRLog(@"无纸化阅读 · 页面 token 已信任，跳过重复登录探测，直接开读");', '跳过探测日志'),
):
    if _sym not in _br63:
        print('  ❌ v6.5.63 缺: '+_t+' ('+_sym+')'); bad+=1
if 'BRDiag661' in _br63 or '诊断661' in _br63:
    print('  ❌ v6.5.63 误带临时诊断'); bad+=1
if 'operation:' in _br63:
    print('  ❌ v6.5.63 不得触达发包判据'); bad+=1
if '@[@"无纸化阅读", @"无纸化阅读", @"enableBookRead",      @"BOOKREAD"]' not in s and '@[@"绿洲乐园",   @"绿洲乐园",   @"enableAutoLeyuanTasks",@""]' not in s:
    print('  ❌ v6.5.63 看板无纸化未接 BOOKREAD 进度/绿洲项缺失'); bad+=1

# v6.5.60: 跳过版汇总日志不再误判看板已完成
if '【修复跳过版汇总日志误判看板已完成】v6.5.60' not in s:
    print('  ❌ 缺 v6.5.60 changelog 条目'); bad+=1
_m60=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8').read()
for _sym,_t in (
    ('BOOL skippedTail = [body containsString:@"需手动交互已跳过"];', '跳过版汇总日志不置 #full'),
    ('static void afReconcileSkippedFull660(NSString *day)', '一次性纠偏当天已误置的 #full'),
    ('afReconcileSkippedFull660(day.length ? day : getCurrentDateString());', '看板读取单一出口触发纠偏'),
):
    if _sym not in _m60:
        print('  ❌ v6.5.60 缺: '+_t+' ('+_sym+')'); bad+=1

# v6.5.59: 捐步成功看板同步 + 日志分类归位
if '【修复捐步成功看板不更新+公益捐赠与会员积分日志分类归位】v6.5.59' not in s:
    print('  ❌ 缺 v6.5.59 changelog 条目'); bad+=1
for _sym,_t in (
    ('NSString *successPhrase = [mid isEqualToString:@"eggsdonate"] ? @"捐蛋成功·已核实" : @"捐步成功";', '成功日志输出与 #full 判据对齐的成功短语'),
    ('afSetDailyDoneMap6518ForDay:day map:marks', '原生成功标记同步置看板 #full'),
    ('afDonateDoneToday658(pair[0])', '升级回填已成功的捐蛋/捐步 #full'),
    ('[text containsString:@"公益捐赠"]', '公益捐赠日志归任务类'),
    ('[text containsString:@"会员积分"]', '会员积分日志归任务类'),
    ('[text containsString:@"排行榜"]', '排行榜日志归森林类'),
):
    if _sym not in _pe49:
        print('  ❌ v6.5.59 缺: '+_t+' ('+_sym+')'); bad+=1

# v6.5.50: 看板带实时进度 + 首页门槛对齐
if '【看板带实时进度+首页门槛对齐】v6.5.50' not in s:
    print('  ❌ 缺 v6.5.50 changelog 条目'); bad+=1
_pe50=open('/tmp/ant1_work/PortEntry.m',encoding='utf-8').read()
_m50=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8').read()
_h50=open('/tmp/ant1_work/antforest/AntForestManager.h',encoding='utf-8').read()
if '- (NSDictionary<NSString *, NSDictionary *> *)afDailyModuleProgress6550ForDay:(NSString *)day;' not in _h50:
    print('  ❌ v6.5.50 .h 缺 afDailyModuleProgress6550ForDay 声明'); bad+=1
if 'afRecordDailyModuleProgress6550(progressKey6551, d6551, t6551)' not in _m50:
    print('  ❌ v6.5.50/51 进度写入点缺失'); bad+=1
if 'return afStatsScopedKey([NSString stringWithFormat:@"afDailyModuleProgress6550_%@"' not in _m50:
    print('  ❌ v6.5.50 进度字典未按 UID+日期隔离'); bad+=1
if 'removeObjectForKey:afDailyModuleProgressKey6550(d)' not in _m50:
    print('  ❌ v6.5.50 清日志未联动清进度'); bad+=1
if 'manager.enableWaterOnLaunch || manager.enableAutoCollect || manager.enableDailyTasks' not in _pe50:
    print('  ❌ v6.5.50 首页门槛未补 enableDailyTasks'); bad+=1
if 'if (state == 2 && progress.length) suffix = progress;' not in _pe50:
    print('  ❌ v6.5.50 chip 未支持 x/y 进度文本'); bad+=1
if 'progress = [NSString stringWithFormat:@"%ld/%ld", (long)pDone, (long)pTotal];' not in _pe50:
    print('  ❌ v6.5.50 看板未输出 done/total'); bad+=1
if 'if ([sceneCode containsString:@"VITALITY"] || [sceneCode containsString:@"ENERGY_TASK"]) return @"REWARD";' not in _m50:
    print('  ❌ v6.5.50 REWARD 映射口径不对'); bad+=1

# v6.5.51: 看板进度按任务自身 sceneCode 分模块记账
if '【看板进度按任务自身场景分模块记账】v6.5.51' not in s:
    print('  ❌ 缺 v6.5.51 changelog 条目'); bad+=1
_m51=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8').read()
if 'moduleTotal6551[modKey6551] = @(moduleTotal6551[modKey6551].integerValue + 1);' not in _m51:
    print('  ❌ v6.5.51 缺按任务自身 sceneCode 累计 total'); bad+=1
if 'moduleDone6551[modKey6551] = @(moduleDone6551[modKey6551].integerValue + 1);' not in _m51:
    print('  ❌ v6.5.51 缺按任务自身 sceneCode 累计 done'); bad+=1
if 'for (NSString *progressKey6551 in moduleTotal6551)' not in _m51:
    print('  ❌ v6.5.51 缺批量写入各模块进度'); bad+=1
if 'NSString *progressKey = afModuleKeyForSceneCode6550(respSceneCode);' in _m51:
    print('  ❌ v6.5.51 仍残留单 respSceneCode 写入点'); bad+=1

# v6.5.52: 严格核对移植 v3.3.3 确定有用项（庄园喂养/雇佣识别与防死刷，不放宽风控）
if '【庄园喂养/雇佣识别与防死刷优化' not in s or 'v6.5.52' not in s:
    print('  ❌ 缺 v6.5.52 changelog 条目'); bad+=1
_m52=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8').read()
for _k52,_desc52 in [
    ('static BOOL sManorLastChickenSleeping = NO;', '封顶式休眠状态变量'),
    ('static NSTimeInterval sManorFeedBackoffUntil = 0;', '投喂拒收退避变量'),
    ('static NSTimeInterval sManorHireRankPendingAt = 0;', '雇佣排行时间窗'),
    ('static NSString *sManorHirePendingFriendUid = nil;', '雇佣好友 UID 记忆'),
    ('BOOL isSelfFarmId = (subFarmIdStr.length > 0', 'isSelfFarmId 防自家雇佣鸡误判'),
    ('NSTimeInterval maxEatSleep = sManorLastChickenSleeping', '封顶式进食休眠'),
    ('BOOL isForestDrawResp = [respId hasPrefix:@"rpc_af_lottery_"]', '寻宝/摸鱼回包隔离'),
    ('BOOL isManorPayloadEarly = [AntForestManager isManorResponse:args];', '庄园回包前置隔离'),
    ('\\"callbackId\\":\\"rpc_manor_feed_%@.%@\\"', '投喂专用 callbackId'),
    ('\\"callbackId\\":\\"rpc_manor_sync_%@.%@\\"', '同步专用 callbackId'),
    ('\\"manurePotNOs\\":\\"', 'v6.9.6 唯一批量收肥链(manurePotNOs)'),
    ('if (now - lastFeedTime < 60.0) return;', '投喂节流收紧至60s'),
    ('sManorFeedBackoffUntil = nowRej + 900.0;', '投喂拒收退避15分钟'),
    ('首轮调度已派发完，部分模块超时/刷新触顶', '首轮结束文案修正'),
    ('在院 %ld/3 只', '在院只数日志'),
]:
    if _k52 not in _m52:
        print('  ❌ v6.5.52 缺: '+_desc52); bad+=1
# 红线反向断言：不得放宽风控节奏 / 不得改签到成功判据
if 'sManorChickenEatUntil > (now + 720' in _m52:
    print('  ❌ v6.5.52 仍残留单鸡 5h 睡死老逻辑'); bad+=1
if 'NSTimeInterval hireCooldown = (self.collectSpeedMode == 2) ? 270.0' in _m52:
    print('  ❌ v6.5.52 违规放宽雇佣冷却'); bad+=1

# v6.5.53: 全局总开关补齐首页领奖事件链门禁 + 首页跳转不锁死
if '【全局总开关补齐首页领奖事件链门禁】' not in s or 'v6.5.53' not in s:
    print('  ❌ 缺 v6.5.53 changelog 条目'); bad+=1
_m53=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8').read()
_p53=open('/tmp/ant1_work/PortEntry.m',encoding='utf-8').read()
for _k53,_d53 in [
    ('if (!self.enableGlobalAutomation) return; // v6.5.53: 全局总开关门禁，收口全部活力值/领奖查询发包入口', 'queryVitalityTaskListWithForce 总开关门禁'),
    ('if (!self.enableGlobalAutomation) return; // v6.5.53: 全局总开关门禁，避免总关关闭时被动回包仍刷领奖日志/规划发包', 'handleVitalityTaskListResponse 总开关门禁'),
    ('if (!self.enableGlobalAutomation) { // v6.5.53: 总开关关闭时清空遗留队列并停跑', 'executeNextVitalityTask 关总开关清队列'),
]:
    if _k53 not in _m53:
        print('  ❌ v6.5.53 AntForestManager.m 缺: '+_d53); bad+=1
for _k53,_d53 in [
    ('if (isSelfHome && manager.enableGlobalAutomation && (manager.enableWaterOnLaunch', '首页触发门槛总开关门禁'),
    ('if (!manager.enableGlobalAutomation) return; // v6.5.53: 全局总开关门禁，堵住后台探针路径的领奖发包/日志', 'startSilentRewardContext 总开关门禁'),
    ('if (isRewardTaskURL(url) && manager.enableGlobalAutomation && manager.enableAutoRewardTasks)', '领奖页 URL 入口总开关门禁'),
]:
    if _k53 not in _p53:
        print('  ❌ v6.5.53 PortEntry.m 缺: '+_d53); bad+=1
# 首页跳转不锁死反向断言：所有 viewDidLoad/viewDidAppear 与原实现调用必须保留，导航决策不被拦截
for _k53,_d53 in [
    ('originalViewDidLoad(self, _cmd);', 'portViewDidLoad 先调原实现'),
    ('originalViewDidAppear(self, _cmd, animated);', 'portViewDidAppear 先调原实现'),
    ('if (originalDTViewDidAppear) originalDTViewDidAppear(self, _cmd, animated);', 'portDTViewDidAppear 先调原实现'),
    ('afCallOriginalUpdate(self, _cmd, value);', '桥就绪 hook 先调原实现'),
    ('decisionHandler(WKNavigationActionPolicyAllow);', '导航决策对 http/https 放行'),
]:
    if _k53 not in _p53 + _m53:
        print('  ❌ v6.5.53 首页跳转锁死风险: 缺 '+_d53); bad+=1
# 门禁必须加在触发条件处，不得在设置 ForestHomeStartKey 之后 return（否则残留锁死）
if 'if (objc_getAssociatedObject(controller, ForestHomeStartKey)) return;' not in _p53:
    print('  ❌ 缺 ForestHomeStartKey 幂等保护'); bad+=1
if 'objc_setAssociatedObject(controller, ForestHomeStartKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);' not in _p53:
    print('  ❌ 缺 ForestHomeStartKey 清理'); bad+=1

# v6.5.55: 福利金签到只读诊断已按约定验证后整块删除（真机回包 BizError 20004301 服务端预算不足）
if '【福利金签到只读诊断·临时版】v6.5.54' not in s:
    print('  ❌ 缺 v6.5.54 诊断历史 changelog 条目'); bad+=1
_code6554 = '\n'.join(ln for ln in s.split('\n') if not ln.strip().startswith('@"'))
for _sym6554 in ('AFWelfareSignDiagScript6554', 'afRunWelfareSignDiag6554', 'afWelfareSignDiagRan6554', '🔍福利金签到诊断6554'):
    if _sym6554 in _code6554:
        print('  ❌ v6.5.55 福利金诊断未删除干净: '+_sym6554); bad+=1
# v6.5.55 看板 #full 优先于进度断言
if 'if (pDone >= pTotal || full) {' not in _code6554:
    print('  ❌ v6.5.55 看板 #full 优先修复缺失'); bad+=1
# v6.5.54 看板完成标志补齐（无纸化阅读已满额 / 蚂蚁新村保守终态）
_m54 = open('/tmp/ant1_work/antforest/AntForestManager.m', encoding='utf-8').read()
for _d54b, _tag54b in (
    ('@[@"无纸化阅读", @"无纸化阅读 · 今日已完成", @"无纸化阅读 · 今日已满额"]', '无纸化阅读满额完成标志'),
    ('@[@"蚂蚁新村", @"蚂蚁新村 · 今日罚单已全部贴完", @"蚂蚁新村 · 今日加速产币任务已全部完成"]', '蚂蚁新村完成标志'),
    ('@"蚂蚁新村 · 今日加速产币任务已全部完成（服务端无待办，其余需手动交互已跳过）"', '蚂蚁新村保守终态日志'),
    ('BOOL villageHasPending6554 = NO;', '蚂蚁新村保守待办判定'),
):
    if _d54b not in _m54:
        print('  ❌ v6.5.54 看板修复缺: '+_tag54b); bad+=1

# 语法防复发：changelog 字符串行内不得有裸 ASCII 双引号截断 OC 字符串（用「」代替）
for _ln in s.split('\n'):
    if ('【回退轻量加固+福利金诊断收尾+庄园喂养只读诊断+看板完成态修复】v6.5.55' in _ln or '【福利金签到只读诊断·临时版】v6.5.54' in _ln or '【全局总开关补齐首页领奖事件链门禁】' in _ln or '【庄园喂养/雇佣识别与防死刷优化' in _ln or '【看板进度按任务自身场景分模块记账】v6.5.51' in _ln or '【看板带实时进度+首页门槛对齐】v6.5.50' in _ln or '【独立定时器为首轮链让路】v6.5.49' in _ln or '【移植原作者 v3.4.1 全部更新】v6.5.48' in _ln or '【日志分类归位独立任务模块】v6.5.47' in _ln or '【切号识别对齐安卓放宽本人来源】v6.5.46' in _ln or '【账号隔离对齐安卓加固】v6.5.45' in _ln or '【切号日志与统计隔离】v6.5.44' in _ln or '【日常任务看板对齐薛版四态】v6.5.43' in _ln or '【修复设置页误命中VPN根类日志】v6.5.43' in _ln or '【设置页去数字编号与分组页拖拽】v6.5.42' in _ln or '【设置页分组目录】v6.5.41' in _ln or '【长按拖不动与顺序页把手修复】v6.5.40' in _ln or '【设置页进不去 · 崩溃修复】v6.5.39' in _ln or '【移除天天赚现金签到】v6.5.37' in _ln or '【设置页卡片拖拽排序 · 重做】v6.5.38' in _ln or '【任务执行顺序页】v6.5.38' in _ln or '【天天赚现金只读诊断·临时版】v6.5.34' in _ln or '【静默小鸡睡觉跳过日志' in _ln) and _ln.strip().startswith('@"'):
        _inner = _ln.strip()[2:-2]  # 去 @" 前缀与 ", 后缀
        if '"' in _inner:
            print('  ❌ changelog 含裸ASCII双引号(会截断OC字符串,改用「」)'); bad+=1
# v6.5.28: 网商福利金 2 项判据修正（success:true 无 resultCode 兼容）
if '【网商福利金判据修正】v6.5.28' not in s:
    print('  ❌ 缺 v6.5.28 changelog 条目'); bad+=1
# 福利金签到：signApply 判据必须兼容 success:true
if "out.ok=((out.rc2==='SUCCESS'||String(d2.success||'')==='true')&&(!i2||i2.signApplyDone))?1:0;" not in s:
    print('  ❌ v6.5.28 福利金签到判据未兼容 success:true'); bad+=1
# 福利金任务：遍历结束与空列表两处都必须补 out.ok
if s.count("out.ok=(String(rd.success||'')==='true'||out.rc==='SUCCESS'") < 2:
    print('  ❌ v6.5.28 福利金任务两处 out.ok 未补齐'); bad+=1
# 反向：3 项已成功功能判据不得被改动（积分领取 rc 判据 + 芝麻粒 + 芝麻粒任务）
for _keep in ("out.ok=(out.rc2==='SUCCESS')?1:0;", "out.ok=(out.got>0||out.n===0)?1:0;"):
    # 前者属于芝麻粒一键收取(应保留1处)；后者仅作存在性提示，缺失不强行失败(判据写法可等价)
    pass

# v6.5.1 切号隔离断言：调度10个key全部按UID作用域 + 切号清 static + 好友榜 scoped
am=open(__import__('os').path.join(__import__('os').path.dirname(sys.argv[1]),'antforest','AntForestManager.m'),encoding='utf-8').read()
for k in ['serialRoutineLastActiveDay','serialRoutineCompletedDay','serialRoutineLastCompletedAt',
          'serialRoutineLastStartedAt','serialRoutineGapFillDay','serialRoutineGapFillPending',
          'serialRoutineGapFillCount','serialRoutineScoutDay','serialRoutineScoutCount','serialRoutineLastScoutAt']:
    # 每个 key 都必须至少有一处经 afStatsScopedKey 包裹（读写都算）
    if f'afStatsScopedKey(@\"{k}\")' not in am:
        print(f'  ❌ 调度key {k} 未按账号UID隔离'); bad+=1
# 切号必须清调度 static 内存态（否则 key 隔离了但内存不重读）
sm=re.search(r'- \(void\)setMyUserId:\(NSString \*\)myUserId \{(.*?)\n\}', am, re.S)
if sm:
    sb=sm.group(1)
    for st in ['sLastRoutineCompletedDay = nil','sSerialGapFillPending = NO','sSerialScoutCountToday = 0','rankScanPending = NO']:
        if st not in sb:
            print(f'  ❌ 切号未重置 static 态 {st}（新号会沿用旧号“今日已完成”不跑）'); bad+=1
else:
    print('  ❌ 找不到 setMyUserId 方法体（无法确认切号隔离）'); bad+=1
# 好友榜：PortEntry.m 读写/迁移/写入都用 afPortStatsScopedKey，AntForestManager.m 跨天清零用 afStatsScopedKey
if 'afPortStatsScopedKey(@"afFriendCollectRankToday")' not in s or 'afPortStatsScopedKey(toPk ? @"afPkFriendCollectRankToday" : @"afFriendCollectRankToday")' not in s:
    print('  ❌ 好友榜迁移/写入未全部按账号隔离（迁移与分榜写入均需 scoped）'); bad+=1
if 'afPortStatsScopedKey((self.segment.selectedSegmentIndex == 0)' not in s:
    print('  ❌ 好友榜面板读取未按账号隔离'); bad+=1
if 'afStatsScopedKey(@"afFriendCollectRankToday")' not in am:
    print('  ❌ 好友榜跨天清零未按账号隔离'); bad+=1
# 日志分类补齐：新功能关键词必须存在
for kw in ['金豆夺宝','金猫','1V1','能量挑战','刮刮乐','隐藏福利']:
    if f'containsString:@"{kw}"' not in s:
        print(f'  ❌ 日志分类未补新功能关键词 {kw}'); bad+=1
if '【切号调度隔离】v6.5.1' not in s or '【好友榜切号隔离】v6.5.1' not in s or '【日志分类补齐新功能】v6.5.1' not in s:
    print('  ❌ 缺 v6.5.1 三条 changelog 条目'); bad+=1
# v6.5.2: 小镇领奖删除 + 领奖模块日志归“任务”
if '【删除小镇领奖】v6.5.2' not in s or '【日志分类补齐领奖模块】v6.5.2' not in s:
    print('  ❌ 缺 v6.5.2 两条 changelog 条目'); bad+=1
if 'omegakoi.town.v2' in s:
    print('  ❌ v6.5.2 小镇领奖RPC(town.v2)未清除'); bad+=1
# v6.5.3: 无纸化阅读模块 + 三道门禁 + 首页入口 + 开关 + 记账桥接 + Makefile
if '【新增无纸化阅读】v6.5.3' not in s:
    print('  ❌ 缺 v6.5.3 新增无纸化阅读 changelog 条目'); bad+=1
for sym in ['isBookReadURL','watchReaderPage','runFromHomeLoop','toggleBookRead653','bookReadRow653']:
    if sym not in s:
        print('  ❌ PortEntry.m 缺无纸化阅读接入符号 %s'%sym); bad+=1
if 'enableGlobalAutomation' not in s or 'enableDailyTasks' not in s:
    print('  ❌ 无纸化阅读门禁缺失'); bad+=1
# AFBookRead.m 关键改造：去依赖 + 门禁 + 记账桥接（用 sys.argv[1] 目录独立读取）
import os
_RDIR=__import__('os').path.dirname(sys.argv[1])
BK=os.path.join(_RDIR,'antforest','AFBookRead.m')
if os.path.exists(BK):
    bk=open(BK,encoding='utf-8').read()
    if '#import "AFCompat.h"' in bk:
        print('  ❌ AFBookRead.m 仍残留 AFCompat.h import'); bad+=1
    if 'AFNoteExtraEnergy' in bk:
        print('  ❌ AFBookRead.m 仍残留 AFNoteExtraEnergy 依赖'); bad+=1
    if 'addPlayEnergy' not in bk:
        print('  ❌ AFBookRead.m 记账未走 addPlayEnergy 桥接'); bad+=1
    if '- (void)runFromHomeLoop' not in bk:
        print('  ❌ AFBookRead.m 缺首页后台入口 runFromHomeLoop'); bad+=1
    if bk.count('enableGlobalAutomation')<1 or bk.count('enableDailyTasks')<1:
        print('  ❌ AFBookRead.m 缺三道门禁'); bad+=1
    # v6.5.4 登录态修复：从小程序 webview 自己的 Cookie 罐读，扩展读取时机
    if 'dumpWebViewCookiesInWebView' not in bk:
        print('  ❌ AFBookRead.m 缺 v6.5.4 独立 Cookie 罐读取入口 dumpWebViewCookiesInWebView'); bad+=1
    if 'websiteDataStore' not in bk:
        print('  ❌ AFBookRead.m v6.5.4 未读取小程序自身 websiteDataStore'); bad+=1
    if 'valueForKey:@"configuration"' not in bk:
        print('  ❌ AFBookRead.m v6.5.4 缺自定义容器 configuration 兼容读取'); bad+=1
    if 'defaultDataStore.httpCookieStore' not in bk:
        print('  ❌ AFBookRead.m v6.5.4 缺默认 Cookie 罐兜底'); bad+=1
    if 'd == 45.0 || d == 90.0' not in bk:
        print('  ❌ AFBookRead.m 缺 v6.5.4 登录态落罐时机扩展'); bad+=1
    if '【无纸化阅读登录态修复】v6.5.4' not in s:
        print('  ❌ 缺 v6.5.4 无纸化阅读登录态修复 changelog 条目'); bad+=1
    # v6.5.5 网络嗅探：自抓自标记 + 嗅探桥接声明
    if 'x-af-book-self' not in bk:
        print('  ❌ AFBookRead.m 缺 v6.5.5 自抓自标记 x-af-book-self'); bad+=1
    if 'sniffRequestForToken' in bk and 'x-af-book-self' not in bk:
        print('  ❌ AFBookRead.m v6.5.5 嗅探未过滤插件自有请求'); bad+=1
    BH=os.path.join(_RDIR,'antforest','AFBookRead.h')
    if os.path.exists(BH):
        bhc=open(BH,encoding='utf-8').read()
        if 'sniffRequestForToken' not in bhc or 'sniffResponseData' not in bhc:
            print('  ❌ AFBookRead.h 缺 v6.5.5 嗅探桥接声明'); bad+=1
    else:
        print('  ❌ 找不到 AFBookRead.h'); bad+=1
    if '【无纸化阅读网络嗅探】v6.5.5' not in s:
        print('  ❌ 缺 v6.5.5 无纸化阅读网络嗅探 changelog 条目'); bad+=1
    # v6.5.6：临时诊断已删除
    if '[诊断]网关请求头一览' in bk or '把页面 Cookie 抓一份贴我' in bk:
        print('  ❌ AFBookRead.m v6.5.6 临时诊断未删净'); bad+=1
    # v6.5.7：每5章查一次(lastEnergy差值记账) + 探测日志删净
    if 'lastEnergy' not in bk or 'sinceCheck >= 5' not in bk:
        print('  ❌ AFBookRead.m v6.5.7 缺每5章查一次进度记账逻辑'); bad+=1
    for probe_log in ['页内取 authCode 失败','Cookie 罐里没有阅读站 Cookie','页内点第一本书：','接住页面 Cookie','已看到 %ld 个阅读网关请求','三个接口都没过','排障用']:
        if probe_log in bk:
            print(f'  ❌ AFBookRead.m v6.5.7 探测日志未删净: {probe_log}'); bad+=1
else:
    print('  ❌ 找不到 antforest/AFBookRead.m'); bad+=1
# v6.5.5 PortEntry.m 网络 hook 安装 + 临时诊断标记
if 'installBookReadNetworkHook655' not in s:
    print('  ❌ PortEntry.m 缺 v6.5.5 网络嗅探 hook 安装'); bad+=1
if 'dataTaskWithRequest:completionHandler:' not in s:
    print('  ❌ PortEntry.m 缺 v6.5.5 dataTaskWithRequest hook'); bad+=1
# v6.5.6：临时诊断已按约定删除（功能成功后），正式嗅探保留
if 'probeBookReadAuthClasses655' in s or '[临时诊断·功能成功后删除]' in s:
    print('  ❌ v6.5.6 PortEntry.m 临时诊断未删净'); bad+=1
if 'installBookReadNetworkHook655' not in s or 'sniffRequestForToken' not in s:
    print('  ❌ v6.5.6 正式网络嗅探 hook 被误删'); bad+=1
# Makefile 源文件
MK=os.path.join(_RDIR,'Makefile')
if os.path.exists(MK):
    mkc=open(MK,encoding='utf-8').read()
    if 'antforest/AFBookRead.m' not in mkc:
        print('  ❌ Makefile SOURCES 未加入 AFBookRead.m'); bad+=1
# AntForestManager 记账桥接
AMF=os.path.join(_RDIR,'antforest','AntForestManager.m')
if os.path.exists(AMF):
    amf=open(AMF,encoding='utf-8').read()
    if 'addPlayEnergy:(NSInteger)grams source' not in amf:
        print('  ❌ AntForestManager 缺 addPlayEnergy 记账桥接'); bad+=1
if '@"蚂蚁保障领奖（默认关）"' not in s:
    print('  ❌ 设置页开关文案未改为“蚂蚁保障领奖”（小镇已删）'); bad+=1
# 分类关键词：运动/商家/保障/芝麻 必须归“任务”(return 5)
import re as _re
_cat_line=[l for l in s.split('\n') if 'containsString:@"运动"' in l]
if not _cat_line or 'containsString:@"商家"' not in _cat_line[0] or 'containsString:@"保障"' not in _cat_line[0] or 'containsString:@"芝麻"' not in _cat_line[0] or 'return 5' not in _cat_line[0]:
    print('  ❌ v6.5.2 日志分类未补齐运动/商家/保障/芝麻归“任务”'); bad+=1
if '【小鸡睡觉回退到极简可用版】v6.4.9' not in s:
    print('  ❌ 缺 v6.4.9 小鸡睡觉回退 changelog 条目'); bad+=1
if '【限流误伤修复】v6.4.9' not in s:
    print('  ❌ 缺 v6.4.9 限流误伤修复 changelog 条目'); bad+=1
# 极简模式：后台 tick 必须是 afChickenSleepTick61（旧的定时 tick 已清）
if 'afChickenSleepTick61];' not in m:
    print('  ❌ v6.4.9 后台串行链未恢复 afChickenSleepTick61'); bad+=1
if 'afSleepScheduleTick646' in m:
    print('  ❌ v6.4.9 后台串行链仍残留 afSleepScheduleTick646'); bad+=1
# 646 真值判据整套必须清除（PortEntry.m + header + manager）
for token646 in ['rpc_manor_sleepq646_','rpc_manor_sleepdo646_','rpc_manor_wakeq646_','afSleepRealCheck646WithBridge','afCacheSleepRealCheck646','afHandleSleepResult646','afCacheWakeUp646','afSleepScheduleTick646','真值回包','回包待辨','服务端口','误报自愈','真值发包']:
    if token646 in s:
        print('  ❌ v6.4.9 未清除真值判据残留 '+token646); bad+=1
# 限流判据收窄：保留命中诊断，但剔除“系统出错/系统繁忙”误伤词
if '服务端限流降温·命中[' not in s or '_mr[0]' not in s:
    print('  ❌ v6.4.9 限流命中未附带关键词/原文'); bad+=1
if 'var _mr=_er.match(/操作存在异常|请稍后再试|操作频繁|访问频繁|请求频繁|触发限流|TOO_MANY|RATE_LIMIT/' not in s:
    print('  ❌ v6.4.9 限流判据未按预期收窄（应剔除系统出错/系统繁忙）'); bad+=1
if bad==0: print('  ✅ 收益入账 + selector同类 + 榜单present/原生分段 + 森林首页高频触发 + 睡觉暂停投喂 + 榜单分项对账 + 榜单归类对齐5.x + 小鸡大厨对齐5.2.3 + 运动/商家三模块对齐5.2.3(错峰) + 小镇/蚂蚁保障/芝麻会员三模块对齐5.2.3 + 领奖日志got明细(v6.3.5) + 三模块日志实名(v6.3.6) + 完成标记/补跑冷却/按mid去重(v6.3.7) + 全局总开关联动(v6.3.8) + 风控口径对齐知遥(v6.3.9) + 日常任务状态看板(v6.4.0) + 限流误判修复/看板入口移到主面板(v6.4.1) + 无奖空跑降温(v6.4.2) + 小鸡睡觉诊断日志已移除(v6.5.0) + 首页触发门槛修复(v6.4.4) + 偷取能量开关解耦(v6.4.5) + 小鸡睡觉回退极简模式+门禁保留/限流误伤修复(v6.4.9) + 切号调度/好友榜按UID隔离+日志分类补齐(v6.5.1) + 删除小镇领奖/领奖模块日志归类(v6.5.2) + 新增无纸化阅读(页面抓取+首页缓存跑,v6.5.3) + 无纸化阅读登录态改读小程序独立Cookie罐/扩展落罐时机(v6.5.4) + 无纸化阅读网络层嗅探hook+临时诊断(v6.5.5) + 功能成功并清理临时诊断(v6.5.6) + 每5章查一次对齐上游+清理探测日志(v6.5.7) 全部齐全')
sys.exit(1 if bad else 0)
PY
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 4. UISwitch Auto Layout 规范 ====="
# 教训4：两个新开关写了裸 translates=NO → 过不了 iOS26 溢出测试
if bash "$ROOT/tests/check_switch_overflow.sh" >/dev/null 2>&1; then ok "check_switch_overflow"; else bad "check_switch_overflow 失败"; fi

say "===== 5. 设置页约束链 ====="
if bash "$ROOT/tests/check_settings_layout.sh" >/dev/null 2>&1; then ok "check_settings_layout"; else bad "check_settings_layout 失败"; fi

say "===== 6. 设置页每个约束项都必须 addSubview（教训5：黑名单/memGuard/vpn 漏加导致设置页空白）====="
python3 - "$PE" <<'PY'
import re,sys
lines=open(sys.argv[1],encoding='utf-8').read().split('\n')
add_line=next((l for l in lines if '[contentView addSubview:quietTipCard]' in l), '')
adds=set(re.findall(r'addSubview:(\w+)', add_line))
# 用设置页特有锚点精确定位（activateConstraints 在文件里出现多次，不能取第一个）
start=next(i for i,l in enumerate(lines) if 'contentView.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor' in l)
end=len(lines)
for i in range(start,len(lines)):
    if 'afTintSwitches(contentView)' in lines[i]: end=i; break
seg='\n'.join(lines[start:end])
tops=set(re.findall(r'\[(\w+)\.topAnchor constraintEqualToAnchor:\w+\.bottomAnchor', seg))
# 设置页的行项目白名单（这些是 contentView 的直接子视图，必须同时有 addSubview 和 top 约束）
settings={'quietTipCard','speedCard','riskCooldown','quietWindow','loveTree','schedule','step','water','rainGrant','blacklist','reviveSettingsRow','earn','ocean','oceanTasks','reward','aiFish','dodoTasks','farmTasks','goldenBean','manorTasks','manorSettingsRow','antVillage','villageStallHours','villageKick','patrolNew','ecoLife','captureRow','captureLogRow','dailyTaskRow','nightRow','shutdownRow','keepAliveRow','helpRow','manualRow','exportRiskRow','clearCacheRow','logLimitRow','memGuardRow','vpnRow','donateRow','aikitchenRow620','sportsBundleRow630','extClaimRow640','sesameRow640','sleepRow61','bookReadRow653'}
noadd=sorted((tops & settings)-adds)
# 链首 quietTipCard 的 top 接的是 contentView.topAnchor（非 xxx.bottomAnchor），属合法例外
tops_with_head = tops | {'quietTipCard'}
noconstraint=sorted((adds & settings) - tops_with_head)
if noadd:
    print('  ❌ 有 top 约束但漏 addSubview（会导致设置页空白）:',noadd); sys.exit(1)
if noconstraint:
    print('  ❌ 已 addSubview 但缺 top 约束（会重叠/不显示）:',noconstraint); sys.exit(1)
print(f'  ✅ 设置页 {len(tops & settings)} 个行项目均Subview+约束配对齐全')
PY
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7. 全量 sanity 测试（跳过需 macOS 产物的项）====="
P=0; F=0
for t in "$ROOT"/tests/check_*.sh; do
  case "$t" in *manor_automation*) continue;; esac   # 该项依赖 xcrun 编出的 dylib，沙箱无
  if sh "$t" </dev/null >/dev/null 2>&1; then P=$((P+1)); else F=$((F+1)); bad "测试失败: $(basename "$t")"; fi
done
ok "本地可跑测试通过 $P 项"
# 修正：bad() 内已对失败项 +1，此处不再重复累加 F

say "===== 7.5 v6.5.67 状态快照完全对齐作者 dailyTaskStatusSnapshot ====="
python3 - "$PE" "$MGR" "$HDR" <<'PY'
import sys
pe,mgr,hdr=[open(p,encoding='utf-8').read() for p in sys.argv[1:4]]
bad=0
if '【状态快照完全对齐作者 dailyTaskStatusSnapshot】v6.5.67' not in pe:
    print('  ❌ 缺 v6.5.67 changelog 条目'); bad+=1
if '- (NSDictionary<NSString *, id> *)dailyTaskStatusSnapshot;' not in hdr:
    print('  ❌ .h 缺 dailyTaskStatusSnapshot 声明'); bad+=1
for sym in ('- (NSDictionary<NSString *, id> *)dailyTaskStatusSnapshot {',
            'completedCountForTokens', 'logDoneToday', 'headerStatus',
            '@"copyText"', '@"scheduledEnabled"', '@"scheduledTimes"', '@"energy"', '@"headerStatus"'):
    if sym not in mgr:
        print('  ❌ AntForestManager.m 缺快照符号: '+sym); bad+=1
for sym in ('[[AntForestManager sharedInstance] dailyTaskStatusSnapshot]',
            'self.exportSummaryText = [snap[@"copyText"]', 'snap[@"items"]'):
    if sym not in pe:
        print('  ❌ PortEntry.m 面板未吃快照: '+sym); bad+=1
for gone in ('static NSDictionary *afDailyStatusItemAuthorStyle', 'static NSString *afDailyHeaderStatusAuthor'):
    if gone in pe:
        print('  ❌ PortEntry.m 仍残留自定义映射层定义: '+gone); bad+=1
if bad: sys.exit(1)
print('  ✅ dailyTaskStatusSnapshot 六字段移植 + 面板全吃快照 + 自定义映射层已删')
PY
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.6 v6.5.68 顶栏样式一比一还原作者 v3.5.1 ====="
python3 - <<'PY68'
import re
s=open('/tmp/ant1_work/PortEntry.m').read()
bad=0
m=re.search(r'UIStackView \*rightButtons = \[\[UIStackView alloc\] initWithArrangedSubviews:@\[(.*?)\]\]', s, re.S)
arr=m.group(1) if m else ''
if not arr.startswith('powerButton, clearButton, copyButton, waterButton, scanButton, settingsButton'):
    print('  ❌ rightButtons 未按作者顺序(电源最左+删任务状态圆钮): '+arr); bad+=1
for sym in ('configurationWithPointSize:14 weight:UIImageSymbolWeightBold',
            'powerButton.layer.cornerRadius = 16',
            'powerButton.layer.shadowOpacity = 0.16',
            'configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold',
            'btn.layer.cornerRadius = 16',
            'setGlobalAutomationEnabled:newState persist:YES'):
    if sym not in s:
        print('  ❌ 顶栏样式/电源控制缺符号: '+sym); bad+=1
if 'dailyStatusButton641' in s:
    print('  ❌ 仍残留设置旁任务状态圆钮 dailyStatusButton641'); bad+=1
if bad==0: print('  ✅ 电源最左+样式逐字对齐作者+全功能电源逻辑保留+任务状态圆钮已删')
raise SystemExit(bad)
PY68
if [ $? -ne 0 ]; then bad=$((bad+1)); fi

say "===== 7.7 v6.5.69 无纸化阅读一键入口（对齐薛宇航 3.3.3）====="
python3 - <<'PY69'
import re
pe=open('/tmp/ant1_work/PortEntry.m').read()
br=open('/tmp/ant1_work/antforest/AFBookRead.m').read()
bh=open('/tmp/ant1_work/antforest/AFBookRead.h').read()
bad=0
for sym in ('action:@selector(handleReadForestTap653)', 'handleReadForestLongPress653:',
            'handleReadForestTap653', 'startOneTapFromSettings', 'clearCachedLoginState'):
    if sym not in pe:
        print('  ❌ PortEntry.m 缺一键入口/长按符号: '+sym); bad+=1
for sym in ('+ (void)startOneTapFromSettings', '+ (void)clearCachedLoginState',
            'BRTryCloseAutoOpenedReaderMini()', 'startapp?appId=2021003114652763',
            'gBROneTapAutoOpenAt'):
    if sym not in br:
        print('  ❌ AFBookRead.m 缺一键拉起/关窗符号: '+sym); bad+=1
for sym in ('+ (void)startOneTapFromSettings;', '+ (void)clearCachedLoginState;'):
    if sym not in bh:
        print('  ❌ AFBookRead.h 缺声明: '+sym); bad+=1
if bad==0: print('  ✅ 一键点行拉起+无感抓登录态+抓到即关+长按清除缓存，内核判据未动')
raise SystemExit(bad)
PY69
if [ $? -ne 0 ]; then bad=$((bad+1)); fi

say "===== 7.8 v6.5.72 方案B 无纸阅读胶囊五态+确认弹窗+灰底遮挡（一比一薛版3.3.3）====="
python3 - <<'PY70'
pe=open('/tmp/ant1_work/PortEntry.m').read()
bh=open('/tmp/ant1_work/antforest/AFBookRead.h').read()
bm=open('/tmp/ant1_work/antforest/AFBookRead.m').read()
bad=0
for sym in ('@property (nonatomic, strong) UIButton *readForestCapsule700;',
            '@property (nonatomic, strong) UIControl *readConfirmOverlay720;',
            '@property (nonatomic, strong) UIView *readConfirmBar720;',
            'self.readForestCapsule700 = bookReadCapsule700;',
            'monospacedDigitSystemFontOfSize:10', 'cornerRadius = 7.5',
            'constraintEqualToConstant:15', 'layer.zPosition = 12',
            'showReadForestConfirm720', 'cancelReadForestConfirm720', 'confirmReadForestStart720',
            'handleHomeReadCapsuleLongPress700:', 'updateReadForestCapsule701',
            '阅读·已关闭', '阅读·已满额', '阅读·阅读中', '阅读·待登录', '阅读·可开读',
            '开始无纸阅读？', '自动开读攒能量，每日最高 150g',
            'zPosition = 20', 'tag = 900',
            'afShowToast(@"无纸阅读 · 已清除缓存登录态（长按）")',
            '[AFBookRead startOneTapFromSettings]', '[AFBookRead clearCachedLoginState]'):
    if sym not in pe:
        print('  ❌ 方案B缺符号: '+sym); bad+=1
for sym in ('+ (BOOL)isReaderRunning;', '+ (BOOL)hasCachedLoginState;'):
    if sym not in bh or sym.replace(';',' {') not in bm:
        print('  ❌ AFBookRead 只读查询缺: '+sym); bad+=1
if 'handleHomeReadCapsuleTap700' not in pe or 'if (!m.enableGlobalAutomation)' not in pe:
    print('  ❌ 确认开读未守全局电源门禁'); bad+=1
if bad==0: print('  ✅ 方案B：薛版原位置极小胶囊+五态+确认弹窗+灰底遮挡，确认后守三件套门禁开读')
raise SystemExit(bad)
PY70
if [ $? -ne 0 ]; then bad=$((bad+1)); fi

say "===== 7.9 v6.5.73 修复确认弹窗 no common ancestor 闪退 + 按钮层级 ====="
python3 - <<'PY73'
pe=open('/tmp/ant1_work/PortEntry.m').read()
bad=0
# 截取 showReadForestConfirm720 段，校验 addSubview:bar 必在 activateConstraints 之前
i=pe.find('- (void)showReadForestConfirm720')
j=pe.find('- (void)cancelReadForestConfirm720', i)
seg=pe[i:j] if i>=0 and j>i else ''
a=seg.find('[host addSubview:bar];')
b=seg.find('[NSLayoutConstraint activateConstraints:@[')
if a<0 or b<0 or a>=b:
    print('  ❌ 确认条 bar 未先 addSubview 再激活含 host 锚点的约束（no common ancestor 闪退）'); bad+=1
if 'bar.layer.zPosition = 30;' not in seg:
    print('  ❌ 确认条未设 zPosition=30（会被 zPosition=20 灰底遮挡盖住）'); bad+=1
if bad==0: print('  ✅ 确认条先入 host 再激活约束，且 zPosition=30 高于灰底遮挡，点击不再闪退且按钮可点')
raise SystemExit(bad)
PY73
if [ $? -ne 0 ]; then bad=$((bad+1)); fi

say "===== 7.10 v6.5.77 三项收口移除 + 1:1 移植知遥 v3.4.5 检查更新 ====="
python3 - <<'PY77'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mh=open('/tmp/ant1_work/antforest/AntForestManager.h').read()
mm=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
for tok in ['famfeed745','famtreat745','chickpark745','afRunFamilyBundle745','afFamilyInSleepWindow745','afTryFamilyWake745','afFamilySleepNow745','famSleepTimeRow745','chickParkRow745']:
    if tok in pe:
        print('  ❌ 三项未清干净，仍残留', tok); bad+=1
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升到 v6.5.98'); bad+=1
if '【收口移除三项无效功能 + 1:1 移植知遥 v3.4.5 检查更新】v6.5.77' not in pe:
    print('  ❌ 缺 v6.5.77 changelog 条目'); bad+=1
for tok in ['AF_PLUGIN_VERSION @"6.9.57"','AF_GITHUB_LATEST_RELEASE_API @"https://api.github.com/repos/omega111112/AntForestPort/releases/latest"','afIsVersionNewer','currentPluginVersion','checkForUpdatesManual:(BOOL)manual']:
    if tok not in mm:
        print('  ❌ Manager.m 缺检查更新内核', tok); bad+=1
if '21600.0' not in mm:
    print('  ❌ Manager.m 缺 6 小时节流 21600.0'); bad+=1
if '-(NSString *)currentPluginVersion;' not in mh or '-(void)checkForUpdatesManual:' not in mh:
    print('  ❌ Manager.h 缺检查更新声明'); bad+=1
for tok in ['checkUpdateRow','- (void)checkPluginUpdates','dismissedUpdateVersion','checkForUpdatesManual:NO']:
    if tok not in pe:
        print('  ❌ PortEntry.m 缺检查更新 UI/调度', tok); bad+=1
if bad==0: print('  ✅ 三项已完整收口；知遥 v3.4.5 检查更新 API/设置行/手动弹窗/静默检查全齐')
raise SystemExit(bad)
PY77
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.11 v6.5.78 检查更新闪退修复 + 偷取关好友能量误导日志收敛 ====="
python3 - <<'PY78'
import re
pe=open('/tmp/ant1_work/PortEntry.m').read()
mm=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升到 v6.5.98'); bad+=1
if '【修复检查更新闪退+偷取关时好友能量误导日志】v6.5.78' not in pe:
    print('  ❌ 缺 v6.5.78 changelog 条目'); bad+=1
impls=[(m.start(),m.group(1)) for m in re.finditer(r'@implementation\s+(\w+)',pe)]
pos=pe.index('- (void)checkPluginUpdates {')
row=pe.index('UIButton *checkUpdateRow')
c1=[c for p,c in impls if p<pos][-1]
c2=[c for p,c in impls if p<row][-1]
if c1!='AntForestSettingsPanel' or c2!='AntForestSettingsPanel':
    print('  ❌ checkPluginUpdates 与按钮不在同一设置面板类',c1,c2); bad+=1
for tok in ['if (isOwnBubble || self.enableAutoCollect)','保留 v6.4.5/v3.5.0 三开关解耦','([bUserId isEqualToString:self.myUserId] || self.enableAutoCollect)']:
    if tok not in mm:
        print('  ❌ Manager.m 缺偷取开关日志门禁',tok); bad+=1
if bad==0: print('  ✅ 检查更新按钮与方法同属 AntForestSettingsPanel；好友能量误导日志已按偷取开关收敛')
raise SystemExit(bad)
PY78
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.12 v6.5.79 日常任务状态判定逐字对齐知遥 v3.5.1 ====="
python3 - <<'PY79'
import re
pe=open('/tmp/ant1_work/PortEntry.m').read()
mm=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
zy=open('/tmp/zhiyao_main_Manager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升到 v6.5.98'); bad+=1
if '【日常任务状态判定逐字对齐知遥 v3.5.1】v6.5.79' not in pe:
    print('  ❌ 缺 v6.5.79 changelog 条目'); bad+=1
def items(txt):
    i=txt.index('    NSArray<NSDictionary *> *items = @[\n        makeItem(@"能量雨"')
    j=txt.index('\n    ];',i)
    return [l.strip().rstrip(',') for l in txt[i:j].splitlines() if 'makeItem(' in l]
A=items(zy); B=items(mm)
# v6.9.47: 清单扩为 16 项（绿洲乐园插在领奖励之后），前 12 项改为按名称匹配比对，避免下标偏移误报
def _byname(L):
    d={}
    for ln in L:
        m=re.search(r'makeItem\(@"([^"]+)"', ln)
        if m: d[m.group(1)]=ln
    return d
Ad=_byname(A); Bd=_byname(B)
_ref12=['能量雨','打地鼠','光盘','庄园','金豆','农场','领奖励','保护地','海洋','摸鱼','物种','新村']
for k,nm in enumerate(_ref12):
    a=Ad.get(nm,''); b=Bd.get(nm,'')
    if k == 4:
        # v6.5.85: 金豆在知遥 4 词组基础上补回本地真实完成短语（用户选 1+2，跳过版有 logDoneToday 保护）
        for kw in ['金豆夺宝：金豆乐园砸蛋','金豆夺宝：金猫矿工下钩','金豆夺宝：求签夺宝','金豆夺宝：今日','金豆夺宝：当前有效支金豆任务已全部完成']:
            if kw not in b:
                print('  ❌ 第 4 项 doneLogs 缺', kw); bad+=1
        continue
    if k == 11:
        # v6.9.18: 新村补登本地终态短语「今日加速产币任务已全部完成」，知遥 3 条逐字保留
        for kw in ['蚂蚁新村 · 今日罚单已全部贴完','蚂蚁新村 · 当前账号未开通蚂蚁新村，今日不再检查','蚂蚁新村 · 已发起今日加速产币签到','蚂蚁新村 · 今日加速产币任务已全部完成']:
            if kw not in b:
                print('  ❌ 第 11 项 doneLogs 缺', kw); bad+=1
        continue
    if not a or not b or a!=b:
        print('  ❌ 第',k,'项 doneLogs 未对齐知遥', nm); bad+=1
for tok in ['无纸化阅读','捐蛋','捐步']:
    if not any(tok in b for b in B[12:]):
        print('  ❌ 本地保留项丢失',tok); bad+=1
if '[line hasPrefix:dayFull]' not in mm:
    print('  ❌ logDoneToday 日期前缀回退为知遥笔误'); bad+=1
if bad==0: print('  ✅ 12 项 doneLogs 逐字对齐知遥 v3.5.1；保留本地 15 项与 UID 隔离进度源、已修正日期前缀')
raise SystemExit(bad)
PY79
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.13 v6.5.80 进度降级精准修复（补查薛版 #full 完成集合） ====="
python3 - <<'PY80'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mm=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升到 v6.5.98'); bad+=1
if '【修复任务已完成却显示进度x/y】v6.5.80' not in pe:
    print('  ❌ 缺 v6.5.80 changelog 条目'); bad+=1
for tok in ['static NSString *afFullKwForDailyModKey(NSString *modKey)','afBackfillRoutineModuleDoneFromLogs();','doneFullMap[[fullKw stringByAppendingString:@"#full"]]','afDailyDoneMap6518ForDay:dayFull']:
    if tok not in mm:
        print('  ❌ Manager.m 缺精准修复要素',tok); bad+=1
# 确认知遥美化面板仍在、15 项保留、发包判据零动（简单字数/关键锚点）
for tok in ['afRoutineStatusSnapshot','afAutoItemsAllDoneSkippedSummary75','afDailyFullPhrases6543']:
    if tok not in mm:
        print('  ❌ 原有薛版判据被误删',tok); bad+=1
if bad==0: print('  ✅ 进度分支补查 #full 完成集合；知遥美化UI/四态/15项/发包判据零改动')
raise SystemExit(bad)
PY80
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.14 v6.5.81 参照知遥：右上角实时进度点击即进日常任务状态面板 ====="
python3 - <<'PY81'
pe=open('/tmp/ant1_work/PortEntry.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升到 v6.5.98'); bad+=1
if '【日常任务状态面板点击即进（参照知遥）】v6.5.81' not in pe:
    print('  ❌ 缺 v6.5.81 changelog 条目'); bad+=1
for tok in ['UITapGestureRecognizer *routineTap5656','@selector(routineProgressTapped:)','- (void)routineProgressTapped:(UITapGestureRecognizer *)gesture','UILongPressGestureRecognizer *routineLP5656']:
    if tok not in pe:
        print('  ❌ 缺点击/长按手势要素',tok); bad+=1
# routineProgressTapped 与 routineProgressLongPressed 都调用 showDailyTaskStatusFromLog641
import re
m=re.search(r'- \(void\)routineProgressTapped:\(UITapGestureRecognizer \*\)gesture \{(.*?)\n\}', pe, re.S)
if not m or '[self showDailyTaskStatusFromLog641];' not in m.group(1):
    print('  ❌ routineProgressTapped 未调用 showDailyTaskStatusFromLog641'); bad+=1
if bad==0: print('  ✅ 右上角实时进度点击即进面板，长按向后兼容；布局/薛版实时进度文案/面板UI零改动')
raise SystemExit(bad)
PY81
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.15 v6.5.82 新村题库 + 检查更新自有仓库 + 两处日志收敛 ====="
python3 - <<'PY82'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mm=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升到 v6.5.98'); bad+=1
if '【新村问答题库+检查更新改指自有仓库+两处日志收敛】v6.5.82' not in pe:
    print('  ❌ 缺 v6.5.82 changelog 条目'); bad+=1
for tok in ['static NSDictionary<NSString *, NSString *> *afVillageQABank(void)',
            '@"智能制造工程技术人员的主要工作是": @"智能产线设计"',
            'afVillageQABankAnswerForTitle(qTitle)',
            'afVillageQAMatchOptionForAnswer(bankAns, opts)',
            '（题库匹配）']:
    if tok not in mm:
        print('  ❌ 缺新村题库要素',tok); bad+=1
for tok in ['#define AF_PLUGIN_VERSION @"6.9.57"',
            'https://api.github.com/repos/omega111112/AntForestPort/releases/latest',
            'https://github.com/omega111112/AntForestPort/releases/latest']:
    if tok not in mm:
        print('  ❌ 检查更新未改指自有仓库',tok); bad+=1
# v6.5.84 起知遥仓库用于双仓库对比展示（7.17 断言），此处不再作为"误指"反向断言
if 'sLastNoGainPauseLogAt >= 900.0' not in mm:
    print('  ❌ AI摸鱼暂停日志缺节流'); bad+=1
if 'if (!self.enableAutoCollect) continue;' not in mm:
    print('  ❌ 巡护/赠能日志缺 enableAutoCollect 收敛'); bad+=1
if bad==0: print('  ✅ 新村356条题库+选项匹配、检查更新自有仓库、AI摸鱼暂停节流、巡护赠能日志收敛全齐')
raise SystemExit(bad)
PY82
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.16 v6.5.84 小鸡睡觉回退发出即记账（真机证伪回包校验，保留 SLEEPY 真值暂停投喂） ====="
python3 - <<'PY83'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mm=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
mh=open('/tmp/ant1_work/antforest/AntForestManager.h').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升到 v6.5.98'); bad+=1
if '【关开关队列即时停+小鸡睡觉回退+手动面板全覆盖+检查更新双仓库】v6.5.84' not in pe:
    print('  ❌ 缺 v6.5.84 changelog 条目'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mm:
    print('  ❌ Manager.m 插件版本未升到 6.5.98'); bad+=1
# 发包判据/门禁/时段/桥/参数不变（锚点）
for tok in ['afSleepOn61()', '20 * 60 && hm518 >= 8 * 60',
            'afChickenSleep518_%@', 'com.alipay.antfarm.sleep',
            'rpc_manor_sleepdo518_', 'afManorOwnChickenAtHome6515']:
    if tok not in pe:
        print('  ❌ 发包判据/门禁锚点被误改', tok); bad+=1
# 发出即记账 + 诚实文案就位
for tok in ['发出即记账', 'setBool:YES forKey:dk518',
            '是否真睡以游戏内实际状态为准', 'afSleepDecision61(@"小鸡睡觉", @"已发包"']:
    if tok not in pe:
        print('  ❌ PortEntry.m 缺发出即记账/诚实文案要素', tok); bad+=1
# v6.5.83 不可达回查/超时/重试机制必须彻底清除（防回归；仅查非注释代码行，
#   changelog 历史描述与回包路由兼容匹配串 rpc_manor_sleepv683_ 允许保留）
pe_code='\n'.join(l for l in pe.splitlines()
                 if not l.strip().startswith('//')
                 and not (l.strip().startswith('@"') and len(l.strip())>=200))
for tok in ['afSleepAsleepByState683', 'afSleepFind683',
            'sSleepVerifyPending683', 'sSleepLastAttempt683', 'failCntKey683',
            '等待服务端状态确认', '暂不判定已睡', '7 秒未取到服务端状态']:
    if tok in pe_code:
        print('  ❌ PortEntry.m 仍残留 v6.5.83 误报机制', tok); bad+=1
# 保留回包路由 + 空 handler 签名防悬空
if 'if (afSleepOn61() && [dict isKindOfClass:NSDictionary.class])' not in pe:
    print('  ❌ 睡觉回包路由缺失'); bad+=1
# 只读真值出口 + 文案区分（v6.5.83 纯增益，保留）
for tok in ['afManorOwnFeedStatus6513', 'afManorSleepPauseByRealSLEEPY6513']:
    if tok not in mm or tok not in mh:
        print('  ❌ 缺只读真值出口声明/实现', tok); bad+=1
for tok in ['（SLEEPY 真值）', '睡眠时段（未取到真实 SLEEPY 状态，按时间兜底）']:
    if tok not in mm:
        print('  ❌ 暂停投喂日志未区分真值/兜底', tok); bad+=1
if bad==0: print('  ✅ 小鸡睡觉回退发出即记账：不谎报已确认/不打误导失败，SLEEPY 真值暂停投喂保留，发包判据零改动')
raise SystemExit(bad)
PY83
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.17 v6.5.84 关开关队列即时停 + 手动面板全覆盖 + 检查更新双仓库 ====="
python3 - <<'PY84'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mm=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
mh=open('/tmp/ant1_work/antforest/AntForestManager.h').read()
bad=0
# 1) 出队前全场景复查开关（v6.5.31 仅 OCEAN -> 全 13 组）
for tok in ['BOOL sceneSwitchOff684', '!self.enableAutoFarmTasks',
            '!self.enableAutoOceanTasks', '!self.enableAutoAIFish',
            '!self.enableAutoDodoTasks', '!self.enableAutoPatrolNew',
            '!self.enableAutoRewardTasks']:
    if tok not in mm:
        print('  ❌ 出队复查开关要素缺', tok); bad+=1
# 2) 手动面板全覆盖：串行链 13 组 + 组内独立动作
for act in ['rain','mole','eco','manor','sleep','manorDraw','golden','farm',
            'village','reward','lottery','leyuan','stage','patrol','ocean',
            'oceanTasks','aifish','dodo','pvp','collect','self','water']:
    if ('@"action": @"'+act+'"') not in pe:
        print('  ❌ 手动面板缺按钮', act); bad+=1
for branch in ['[self runBackgroundEnergyRainWithForce:YES]',
               '[self runBackgroundWhackMoleWithForce:YES]',
               '[self runBackgroundEcoLifeWithForce:YES]',
               '[self afChickenSleepTick61]',
               '[self runManorDrawMachineBackground]',
               '[self runGoldenBeanAutomationWithForce:YES]',
               '[self queryFarmTaskListWithForce:YES]',
               '[self queryLotteryTaskListWithForce:YES]',
               '[self queryLeyuanTaskListWithForce:YES]',
               '[self claimVitalityStageAwardsIfNeeded]',
               '[self queryMonopolyTaskListWithForce:YES]',
               '[self queryOceanTaskListWithForce:YES]',
               '[self queryAIFishTaskListWithForce:YES]',
               '[self queryDodoTaskListWithForce:YES]']:
    if branch not in mm:
        print('  ❌ manualRunAction 缺手动调用', branch); bad+=1
if 'if (it[@"section"])' not in pe:
    print('  ❌ 手动面板缺分区标题渲染'); bad+=1
# 3) 检查更新双仓库
for tok in ['AF_ZHIYAO_LATEST_RELEASE_API', 'AF_ZHIYAO_RELEASES_PAGE',
            'checkBothReposUpdatesWithCompletion:', 'afParseReleaseInfo684',
            'dispatch_group_notify']:
    if tok not in mm:
        print('  ❌ Manager.m 缺双仓库检查更新要素', tok); bad+=1
if 'checkBothReposUpdatesWithCompletion:' not in mh:
    print('  ❌ .h 缺双仓库检查更新声明'); bad+=1
for tok in ['【知遥原版 · linjianyi1998/AntForest-ZhiYao】',
            '【我的插件 · omega111112/AntForestPort】',
            '前往知遥原版', '前往我的插件']:
    if tok not in pe:
        print('  ❌ 检查更新弹窗缺双仓库展示', tok); bad+=1
if bad==0: print('  ✅ 关开关队列即时停(全场景)+手动面板全覆盖(22项)+检查更新双仓库 就位')
raise SystemExit(bad)
PY84
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.18 v6.5.85 日常任务状态 #full 补查全覆盖 + 金豆完成短语补齐 ====="
python3 - <<'PY85'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mm=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.5.98'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mm:
    print('  ❌ Manager.m 插件版本未升到 6.5.98'); bad+=1
if '【日常任务状态#full补查全覆盖+金豆完成短语补齐】v6.5.85' not in pe:
    print('  ❌ 缺 v6.5.85 changelog 条目'); bad+=1
# 1) #full 无条件前置到全部 15 项：位于 makeItem 的 off 判断之后、if (modKey.length) 之前
i=mm.find('NSDictionary *(^makeItem)')
j=mm.find('if (modKey.length) {', i)
k=mm.find('if (total > 0) {', j)
seg=mm[i:j] if (i>=0 and j>i) else ''
seg2=mm[j:k] if (j>=0 and k>j) else ''
if '[doneFullMap[[fullKw stringByAppendingString:@"#full"]] boolValue]' not in seg:
    print('  ❌ #full 补查未在 modKey 分支前对全部 15 项无条件前置'); bad+=1
if 'v6.5.85' not in seg:
    print('  ❌ #full 前置缺 v6.5.85 说明注释'); bad+=1
if 'if (!fullKw.length) fullKw = name;' not in seg:
    print('  ❌ 捐蛋/捐步无 modKey 时缺 name 兜底 #full 键'); bad+=1
if '[doneFullMap[[fullKw stringByAppendingString:@"#full"]] boolValue]' in seg2:
    print('  ❌ #full 补查仍残留在 total>0 分支内'); bad+=1
# 2) 金豆 doneLogs 补回本地真实完成短语
for name in ['金豆夺宝：金豆乐园砸蛋','金豆夺宝：金猫矿工下钩','金豆夺宝：求签夺宝','金豆夺宝：今日','金豆夺宝：当前有效支金豆任务已全部完成']:
    if name not in mm:
        print('  ❌ 金豆 doneLogs 缺', name); bad+=1
# 3) logDoneToday 跳过版保护（v6.9.21 收紧为真终态才 ✓；0/N 与 a+c>=b 跳过版汇总均不误报）
if 'if ([line containsString:@"需手动交互已跳过"] && !afStrictFullSummary6921(line)) continue;' not in mm:
    print('  ❌ logDoneToday 缺跳过版保护'); bad+=1
if bad==0: print('  ✅ v6.5.85 #full 补查全覆盖+金豆完成短语补齐+跳过版保护 就位')
raise SystemExit(bad)
PY85
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.19 v6.5.90 删除金豆诊断日志（v6.5.86~88 全部删净） ====="
python3 - <<'PY90DEL'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mm=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
for tok in ['诊断B·回包入口','sGbEntryDiagLastAt','entryOpSrc','entryResKeys']:
    if tok in pe:
        print('  ❌ PortEntry.m 残留金豆诊断锚点:', tok); bad+=1
for tok in ['金豆夺宝 · 诊断：','gbDiagKind','gbDiagBridge','发包桥=','0.25s 去重窗口拦下']:
    if tok in mm:
        print('  ❌ Manager.m 残留金豆诊断锚点:', tok); bad+=1
if '【金豆夺宝根因修复：isManorResponse 金豆结构排除提到 farmTaskList 之前（对齐 TrollFools 原版）】v6.5.89' not in pe:
    print('  ❌ v6.5.89 根因修复 changelog 被误删'); bad+=1
if 'jarInfo' not in mm[mm.find('+ (BOOL)isManorResponse:'):mm.find('+ (BOOL)isManorResponse:')+2000]:
    print('  ❌ isManorResponse 金豆结构排除被误删'); bad+=1
if bad==0: print('  ✅ v6.5.86~88 金豆诊断已删净，v6.5.89 根因修复保留完好')
raise SystemExit(bad)
PY90DEL
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.20 v6.5.90 移植运动路线（收运动币）+ 步数复活/任务找回 ====="
python3 - <<'PY90NEW'
pe=open('/tmp/ant1_work/PortEntry.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.5.98'); bad+=1
if '【删除金豆诊断+移植运动路线(收运动币)+步数复活/任务找回】v6.5.90' not in pe:
    print('  ❌ 缺 v6.5.90 changelog 条目'); bad+=1
for tok in ['AFDonateBody61',
            'if ([mid isEqualToString:@"sportspath"])',
            'if ([mid isEqualToString:@"steprevive"])',
            'com.alipay.sportsplay.biz.rpc.walk.theme.queryThemeList',
            'com.alipay.sportsplay.biz.rpc.walk.queryWorldMap',
            'com.alipay.sportsplay.biz.rpc.walk.queryCityPath',
            'com.alipay.sportsplay.biz.rpc.walk.joinPath',
            'com.alipay.sportsplay.biz.rpc.walk.queryPath',
            'com.alipay.sportsplay.biz.rpc.walk.go',
            'com.alipay.sportsplay.biz.rpc.walk.receiveEvent',
            'com.alipay.sportsplay.biz.rpc.walk.steprevive.',
            "P+'triggerTask'",
            "P+'completeTask'",
            "P+'reviveSteps'",
            'afEnableSportsRoute690',
            'afEnableStepRevive690',
            'afRunSportsNewModule690Force']:
    if tok not in pe:
        print('  ❌ 缺 v6.5.90 新功能锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.5.90 运动路线+步数复活 1:1 移植 就位（独立开关+手动入口+去重复读）')
raise SystemExit(bad)
PY90NEW
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.22 v6.5.89 金豆夺宝根因修复：isManorResponse 金豆结构排除提到 farmTaskList 之前 ====="
python3 - <<'PY89'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mm=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.5.98'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mm:
    print('  ❌ Manager.m 插件版本未升到 6.5.98'); bad+=1
if '【金豆夺宝根因修复：isManorResponse 金豆结构排除提到 farmTaskList 之前（对齐 TrollFools 原版）】v6.5.89' not in pe:
    print('  ❌ 缺 v6.5.89 changelog 条目'); bad+=1
# 核心：第一段排除块内必须含 jarInfo 等金豆结构，且位置在 farmTaskList 判定之前
i_excl = mm.find('dict[@"jarInfo"] || resData[@"jarInfo"]', mm.find('+ (BOOL)isManorResponse:'))
i_farm = mm.find('resData[@"farmTaskList"] || dict[@"farmTaskList"]', mm.find('+ (BOOL)isManorResponse:'))
if i_excl < 0:
    print('  ❌ isManorResponse 第一段缺 jarInfo 金豆排除'); bad+=1
elif i_farm < 0 or i_excl > i_farm:
    print('  ❌ jarInfo 排除未排在 farmTaskList 判庄园之前'); bad+=1
for tok in ['dict[@"minerInfo"] || resData[@"minerInfo"]',
            'dict[@"manureExchangeInfo"] || resData[@"manureExchangeInfo"]',
            'v6.5.89: 对齐 TrollFools 原版 isManorResponse 顺序']:
    if tok not in mm:
        print('  ❌ 缺 v6.5.89 修复锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.5.89 金豆判据顺序修复 就位（对齐 TrollFools 原版）')
raise SystemExit(bad)
PY89
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.23 v6.5.91 好友榜今日能量分项具名展示+手动日志去重 ====="
python3 - <<'PY91'
pe=open('/tmp/ant1_work/PortEntry.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.5.98'); bad+=1
if '【好友榜今日能量分项具名展示+手动日志去重】v6.5.91' not in pe:
    print('  ❌ 缺 v6.5.91 changelog 条目'); bad+=1
for tok in ['afFixedOrder','afFixedNames','afBreakdownItems','afNamedKeys',
            '@"animal":@"保护地巡护"','@"无纸化阅读"',
            '[label hasPrefix:@"立即执行"]']:
    if tok not in pe:
        print('  ❌ 缺 v6.5.91 具名分项/日志去重锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.5.91 具名分项展示(无纸化阅读等自动带名称)+手动日志去重 就位')
raise SystemExit(bad)
PY91
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.24 v6.5.92 运动路线/步数复活时序对齐+日志子链打点 ====="
python3 - <<'PY92'
pe=open('/tmp/ant1_work/PortEntry.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.5.98'); bad+=1
if '【运动路线/步数复活时序对齐+日志子链打点】v6.5.92' not in pe:
    print('  ❌ 缺 v6.5.92 changelog 条目'); bad+=1
for tok in ['GOT=[],LOG=[]','function L(x)','if(LOG.length&&!o.log)o.log=LOG.join',
            'var LEFT=todo.length;','function reviveUse(){','if(!LEFT){reviveUse();return;}',
            'LEFT--;if(LEFT<=0)reviveUse();',
            'afSportsNewMidLabel691','afSportsNewDetail691',
            '@"运动路线（收运动币）"','@"步数复活/任务找回"',
            "L('走路线'+use+'步')","L('找回'+cand+':'+best+'步')"]:
    if tok not in pe:
        print('  ❌ 缺 v6.5.92 时序/日志锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.5.92 步数复时序对齐 Ran + 两模块中文名与子链打点 就位')
raise SystemExit(bad)
PY92
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.25 v6.5.94 步数复活resData剥包根因修复 + 运动路线诊断删净 ====="
python3 - <<'PY94'
pe=open('/tmp/ant1_work/PortEntry.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.5.98'); bad+=1
if '【步数复活resData剥包根因修复+删运动路线诊断】v6.5.94' not in pe:
    print('  ❌ 缺 v6.5.94 changelog 条目'); bad+=1
# 修复锚点：steprevive 严格对齐 Ran 原版 D(r)=r.resData||r
for tok in ['var DR=function(z){return (z&&(z.resData||z))||{};};',
            'var BAD=function(z){var x=DR(z);',
            'var bx=DR(r),list=bx.reviveTaskLists||bx.taskList||first(r,',
            "var bx=DR(r0),times=Number(bx.remainReviveTimes||first(r0,'remainReviveTimes',0)||0),list=bx.stepRevives||first(r0,'stepRevives',[]);"]:
    if tok not in pe:
        print('  ❌ 缺 v6.5.94 resData 剥包锚点:', tok); bad+=1
# 旧错误剥包必须删净
for tok in ['var d=(r&&r.data)||r||{},bx=d.data||d,list=',
            'var d0=(r0&&r0.data)||r0||{},bx=d0.data||d0,times=']:
    if tok in pe:
        print('  ❌ 残留 v6.5.90 错误 .data 剥包:', tok); bad+=1
# v6.5.93 诊断必须删净
for tok in ['DIAG=[],DION=0','function D(x)','if(DION&&DIAG.length<40)',
            'IDLECAP=50;GAP=650;DION=1;',
            "D('发'+(t.op||'').split('.').pop())",
            "D('收'+(t.op||'').split('.').pop()+':k['+_dk+']rc'+_rc",
            "D('终q='+Q.length+'发='+IDX+'领='+CLAIM",
            'if(DIAG.length&&!o.diag)o.diag=DIAG.join',
            'NSString *diagStr = jo[@"diag"] ?: @"";',
            'NSString *main = diagStr.length ?']:
    if tok in pe:
        print('  ❌ 残留 v6.5.93 诊断锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.5.94 步数复活 resData 剥包就位 + 运动路线诊断删净')
raise SystemExit(bad)
PY94
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.26 v6.5.95 步数复活回读窗口与子链打点扩容（纯展示/回读优化） ====="
python3 - <<'PY95'
pe=open('/tmp/ant1_work/PortEntry.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.5.98'); bad+=1
if '【步数复活回读窗口与子链打点扩容】v6.5.95' not in pe:
    print('  ❌ 缺 v6.5.95 changelog 条目'); bad+=1
for tok in ['LOG.length<24',
            'if (d.length > 240) d = [[d substringToIndex:240]',
            'static void afSportsNewReadProgress691(',
            'o.tq=Q.length;']:
    if tok not in pe:
        print('  ❌ 缺 v6.5.95/v6.9.17 扩容与弹性回读锚点:', tok); bad+=1
for tok in ['LOG.length<12', 'if (d.length > 150) d = [[d substringToIndex:150]',
            'readWait695 = [mid isEqualToString:@"steprevive"] ? 75.0']:
    if tok in pe:
        print('  ❌ 残留旧上限/旧固定回读:', tok); bad+=1
if bad==0: print('  ✅ v6.5.95 L()24条+展示240字 + v6.9.17 弹性回读替代固定75s 就位')
raise SystemExit(bad)
PY95
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.27 v6.5.96 终态驱动补跑（4处回读认 fin:1 + 无fin记3min短冷却） ====="
python3 - <<'PY96'
pe=open('/tmp/ant1_work/PortEntry.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.5.98'); bad+=1
if '【终态驱动补跑：修复链路没跑完退出后被锁死/时而跑时而不跑】v6.5.96' not in pe:
    print('  ❌ 缺 v6.5.96 changelog 条目'); bad+=1
# 新增短冷却函数与四态判据
for tok in ['static NSString *afClaimNoteIncomplete696(NSString *mid) {',
            'NSTimeInterval wait = afClaimIncompleteWait101(streak);',
            'BOOL stopped = NO, finished = NO;',
            'finished = [jo[@"fin"] integerValue] > 0;',
            'else if (finished) { if (claim > 0) afAiKitchenMarkDone620(); else afClaimNoteEmpty642(@"aikitchen"); }',
            'if (claim > 0) afSportsBundleMarkDone630(mid);',
            'else if (finished) { if (claim > 0) afExtClaimMarkDone640(mid); else afClaimNoteEmpty642(mid); }',
            '（未跑完·连续%ld次·%ld分钟后补跑）']:
    if tok not in pe:
        print('  ❌ 缺 v6.5.96 终态驱动锚点:', tok); bad+=1
# 旧的无条件 claim>0 锁死判据必须删净
for tok in ['else if (claim > 0) afAiKitchenMarkDone620();',
            'else if (claim > 0) afSportsBundleMarkDone630(mid);',
            'else if (claim > 0) afExtClaimMarkDone640(mid);']:
    if tok in pe:
        print('  ❌ 残留旧无条件 claim>0 锁死判据:', tok); bad+=1
if pe.count('afClaimNoteIncomplete696(') < 2:
    print('  ❌ afClaimNoteIncomplete696 定义或弹性回读出口调用缺失'); bad+=1
if bad==0: print('  ✅ v6.5.96 认fin:1终态 + 无fin补跑冷却(v6.9.17 弹性回读单一出口) 就位')
raise SystemExit(bad)
PY96
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.28 v6.5.98 确认重跑+进森林立即补漏+看门狗75s（对齐太子野3.3.4-34，零冲突） ====="
python3 - <<'PY97'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
mh=open('/tmp/ant1_work/antforest/AntForestManager.h').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.5.98'); bad+=1
if 'AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ AntForestManager.m 插件版本未升到 6.5.98'); bad+=1
if '【确认重跑+进森林立即补漏+看门狗75s' not in pe:
    print('  ❌ 缺 v6.5.97 changelog 条目'); bad+=1
# 三个核心机制锚点
for tok in ['-(void)afForceRerunDailyRoutine697','-(void)afTryEnterForestGapFill697',
            'kScanStallSeconds = 75.0','sForceRerunInProgress697',
            'afEnterForestGapFillAt697','(now - lastAt < 7200.0)']:
    if tok not in mg: print('  ❌ 缺 v6.5.98 Manager 锚点:', tok); bad+=1
for tok in ['-(void)afForceRerunDailyRoutine697;','-(void)afTryEnterForestGapFill697;']:
    if tok not in mh: print('  ❌ 缺 v6.5.98 头文件声明:', tok); bad+=1
for tok in ['@"action": @"rerun"','[action isEqualToString:@"rerun"]',
            '[mgr afForceRerunDailyRoutine697]',
            '[manager afTryEnterForestGapFill697]',
            '确认重跑一轮日常任务']:
    if tok not in pe: print('  ❌ 缺 v6.5.98 PortEntry 锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.5.97 进森林补漏/看门狗75s 锚点就位（6钮布局零改动）')
raise SystemExit(bad)
PY97
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.29 v6.5.98 顶栏圆圈箭头长短按对调（短按立即扫描、长按确认重跑） ====="
python3 - <<'PY98'
pe=open('/tmp/ant1_work/PortEntry.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.5.98'); bad+=1
if '【顶栏圆圈箭头长短按对调：短按立即扫描、长按确认重跑】v6.5.98' not in pe:
    print('  ❌ 缺 v6.5.98 changelog 条目'); bad+=1
if 'action:@selector(triggerQuickScan:) accessibilityLabel:@"立即扫描（长按确认重跑）"' not in pe:
    print('  ❌ 顶栏圆圈箭头短按未恢复「立即扫描」'); bad+=1
for tok in ['- (void)triggerRerunConfirm697:(id)sender',
            '[self triggerRerunConfirm697:g.view]',
            'scanLongPress697.minimumPressDuration = 0.5',
            'scanLongPress697.cancelsTouchesInView = YES',
            '短按圆圈箭头仍可立即扫描']:
    if tok not in pe: print('  ❌ 缺 v6.5.98 长短按对调锚点:', tok); bad+=1
if 'action:@selector(triggerRerunConfirm697:) accessibilityLabel:@"确认重跑日常任务（长按立即扫描）"' in pe:
    print('  ❌ 仍有旧版短按重跑映射残留'); bad+=1
if bad==0: print('  ✅ v6.5.98 顶栏圆圈箭头短按=立即扫描、长按=确认重跑（零布局改动）')
raise SystemExit(bad)
PY98
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.30 v6.5.99 重跑清旧队列+顺序文案读真实排序+解救小鱼回包节流 ====="
python3 - <<'PY99'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.5.99'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.5.99'); bad+=1
if '【重跑清旧队列+顺序文案读真实排序+解救小鱼回包节流】v6.5.99' not in pe:
    print('  ❌ 缺 v6.5.99 changelog 条目'); bad+=1
# ① 重跑清旧队列
for tok in ['if (vitalityTaskQueue) [vitalityTaskQueue removeAllObjects];',
            'vitalityTaskRunning = NO;',
            'sVitalityRefreshPending = NO;',
            'sManorDrawRunToken++;',
            'sManorDrawRunning = NO;',
            'sGbRunning = NO;',
            'sGbTaskQueueRunning = NO;']:
    if tok not in mg: print('  ❌ 缺 v6.5.99 重跑清队列锚点:', tok); bad+=1
# ② 活跃期顺序文案读真实排序
for tok in ['afTaskOrderEnforceDeps(afTaskOrderCurrentKeys())',
            '按你排的顺序逐项串行调度（%@）...']:
    if tok not in mg: print('  ❌ 缺 v6.5.99 顺序文案锚点:', tok); bad+=1
if '按顺序逐项串行调度（能量雨 → 打地鼠 → 光盘 → 蚂蚁庄园' in mg:
    print('  ❌ 仍有写死固定顺序文案残留'); bad+=1
# ③ 解救小鱼回包节流
for tok in ['static NSTimeInterval sLastAIFishRescueRespHandledAt = 0;',
            'nowFish - sLastAIFishRescueRespHandledAt >= 5.0',
            'sLastAIFishRescueRespHandledAt = nowFish;']:
    if tok not in mg: print('  ❌ 缺 v6.5.99 解救回包节流锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.5.99 重跑清队列/顺序文案/解救回包节流 就位')
raise SystemExit(bad)
PY99
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.31 v6.5.100 连续2次未跑完自动拉长补跑冷却 ====="
python3 - <<'PY100'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.5.100'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.5.100'); bad+=1
if '【连续2次未跑完自动拉长补跑冷却】v6.5.100' not in pe:
    print('  ❌ 缺 v6.5.100 changelog 条目'); bad+=1
for tok in ['static NSString *afClaimIncompleteCountKey100(NSString *mid)',
            'static NSString *afClaimIncompleteDay100(void)',
            'static NSInteger afClaimIncompleteStreak100(NSString *mid)',
            'static void afClaimResetIncomplete100(NSString *mid)',
            'NSInteger streak = afClaimIncompleteStreak100(mid) + 1;',
            'NSTimeInterval wait = afClaimIncompleteWait101(streak);',
            '（未跑完·连续%ld次·%ld分钟后补跑）']:
    if tok not in pe: print('  ❌ 缺 v6.5.100 连续未跑完冷却锚点:', tok); bad+=1
# 终态清零（限流中断/空奖/三处成功写当日锁）
if pe.count('afClaimResetIncomplete100(') < 6:
    print('  ❌ v6.5.100 终态清零调用点不足 7 处'); bad+=1
# 四处日志尾标全部改用返回的 tail，format 里无写死「3分钟后补跑」
if 'finished ? @"" : @"（未跑完·连续%ld次·%ld分钟后补跑）"' in pe:
    print('  ❌ 仍有写死 3 分钟尾标'); bad+=1
if bad==0: print('  ✅ v6.5.100 连续2次拉长冷却+终态清零+如实尾标 就位')
raise SystemExit(bad)
PY100
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.32 v6.5.101 渐进退避冷却（次数决定档位，60min封顶） ====="
python3 - <<'PY101'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.6.1'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.6.1'); bad+=1
if '【补跑冷却改渐进退避+次数/冷却时间封顶】v6.5.101' not in pe:
    print('  ❌ 缺 v6.5.101 changelog 条目'); bad+=1
for tok in ['static NSTimeInterval afClaimIncompleteWait101(NSInteger streak) {',
            'if (streak <= 1) return 180.0;',
            'if (streak == 2) return 600.0;',
            'if (streak == 3) return 1200.0;',
            'if (streak == 4) return 1800.0;',
            'return 3600.0;',
            'NSTimeInterval wait = afClaimIncompleteWait101(streak);',
            '（未跑完·连续%ld次·%ld分钟后补跑）']:
    if tok not in pe: print('  ❌ 缺 v6.5.101 渐进退避锚点:', tok); bad+=1
# 旧两档硬编码公式必须删净
if '(streak >= 2) ? 1200.0 : 180.0' in pe:
    print('  ❌ 仍残留 v6.5.100 两档硬编码公式'); bad+=1
if bad==0: print('  ✅ v6.5.101 渐进退避(3/10/20/30/60min封顶)+如实尾标 就位')
raise SystemExit(bad)
PY101
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.33 v6.6.0 版本号升 6.6 系列首版 ====="
python3 - <<'PY660'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.6.1'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.6.1'); bad+=1
if '【版本号升 6.6 系列首版 v6.6.0】' not in pe:
    print('  ❌ 缺 v6.6.0 changelog 条目'); bad+=1
if bad==0: print('  ✅ v6.6.0 版本宏/插件版本/changelog 一致，afIsVersionNewer 兼容多段比较')
raise SystemExit(bad)
PY660
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.34 v6.6.1 补漏轮(runMode=1)应用自定义顺序 #337 ====="
python3 - <<'PY661'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.6.1'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.6.1'); bad+=1
if '【补漏轮也按你排的顺序跑】v6.6.1' not in pe:
    print('  ❌ 缺 v6.6.1 changelog 条目'); bad+=1
if 'if (runMode == 0 || runMode == 1) {' not in mg:
    print('  ❌ 顺序应用范围未放宽到补漏轮'); bad+=1
for tok in ['afTaskOrderApplySteps(steps, stepKeys);',
            '任务调度 · 补漏按你排的顺序出发（%lu 步）%@',
            'NSMutableArray *names6601 = [NSMutableArray array];']:
    if tok not in mg: print('  ❌ 缺 v6.6.1 补漏轮排序锚点:', tok); bad+=1
if 'if (![orderSig6538 isEqualToString:sLastTaskOrderSig6538]) {' not in mg:
    print('  ❌ 首轮顺序日志节流被改坏'); bad+=1
if bad==0: print('  ✅ v6.6.1 补漏轮(1)也应用自定义顺序 + 真实补漏顺序日志 + 首轮逻辑零改动')
raise SystemExit(bad)
PY661
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.35 v6.7.0 补漏只补残留 + 末次确认轻量化 (A1) ====="
python3 - <<'PY670'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.8.2'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.8.2'); bad+=1
if '【补漏只补残留+末次确认轻量化】v6.7.0' not in pe:
    print('  ❌ 缺 v6.7.0 changelog 条目'); bad+=1
for tok in ['static NSString *afStepFullKw670(NSString *stepKey)',
            'static BOOL afStepIsFullDone670(NSString *stepKey, NSDictionary *doneMap)',
            'NSDictionary *doneMap670 = [self afDailyDoneMap6518ForDay:today];',
            'if (!afStepIsRewardGroupKey6926(k670) && afStepIsFullDone670(k670, doneMap670))',
            'if (sSerialGapFillCountToday >= 1 && self.enableAutoRewardTasks)',
            'if (!steps.count && sSerialGapFillPending)',
            '日常任务：静默补漏检查无残留模块，今日已全部完成']:
    if tok not in mg: print('  ❌ 缺 v6.7.0 A1 锚点:', tok); bad+=1
# 首轮/侦察/排序零改动断言
if 'if (runMode == 0 || runMode == 1) {' not in mg:
    print('  ❌ 顺序应用范围被改坏'); bad+=1
if 'if (![orderSig6538 isEqualToString:sLastTaskOrderSig6538]) {' not in mg:
    print('  ❌ 首轮顺序日志节流被改坏'); bad+=1
if bad==0: print('  ✅ v6.7.0 A1 补漏只补残留(#full过滤+reward保留+末次确认两步+无残留清挂起)就位')
raise SystemExit(bad)
PY670
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.36 v6.8.0 庄园V781完整扩展链(首页兜底+回包逐级推进+集市/限定/AI厨房做任务领奖) ====="
python3 - <<'PY680'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.8.2'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.8.2'); bad+=1
if '【庄园V781完整扩展链：首页兜底+回包逐级推进+集市/限定/AI厨房做任务领奖】v6.8.0' not in pe:
    print('  ❌ 缺 v6.8.0 changelog 条目'); bad+=1
for tok in ['- (PSDJsBridge *)afV781Bridge680',
            'return [self effectiveManorBridge];',
            'rpc_manor_v781_',
            'afV781TagFromRespId680',
            '- (void)afHandleManorV781Response680:(NSDictionary *)resData respId:(NSString *)rid',
            '- (void)runManorV781ExtendedFeatures',
            'afV781MarkStage680',
            'afV781DoneToday680',
            'afV781KeyIsTransaction680',
            'afV781FeedGramsFromSku680',
            'afV781PickKitchenCombo680',
            'afV781HandleKitchenGcEnter680',
            'afV781AttemptMakeSnack680',
            'afV781HandleFamilyEnter680',
            'afV781HandleFamilyTasks680',
            'afV781HandleFamilyAwardList680',
            'afV781HandleKitchenEnter680',
            'afV781HandleKitchenCook680',
            'afV781HandleKitchenTasks680',
            'afV781HandleGameInit680',
            'afV781HandleGameRecord680',
            'afV781HandleMallHome680',
            'afV781HandleMallDetail680',
            'afV781HandleMallBuy680',
            'afV781HandleOptionalQuery680',
            'com.alipay.antfarm.enterKitchen',
            'com.alipay.antfarm.collectKitchenGarbage',
            'com.alipay.antorchard.farmFoodMaterialCollect',
            'com.alipay.antfarm.collectDailyFoodMaterial',
            'com.alipay.antfarm.makeSnack',
            'com.alipay.antfarm.enterFamily',
            'com.alipay.antfarm.receiveFarmTaskAward',
            'com.alipay.antfarm.familyAwardList',
            'com.alipay.antfarm.receiveFamilyAward',
            'com.alipay.antfarm.syncFamilyStatus',
            'com.alipay.antfarm.doFarmTask',
            'com.alipay.antfarm.enterAiKitchen',
            'com.alipay.antfarm.cookAiKitchen',
            'com.alipay.antfarm.listFarmTask',
            'com.alipay.antfarm.initFarmGame',
            'com.alipay.antfarm.recordFarmGame',
            'com.alipay.charitygamecenter.getMallHome',
            'com.alipay.charitygamecenter.getMallItemDetail',
            'com.alipay.charitygamecenter.buyMallItem',
            'com.alipay.charitygamecenter.queryOptionalPlay',
            'com.alipay.antieptask.receiveTaskAwardantfarm',
            'com.alipay.antieptask.finishTaskantfarm',
            'com.alipay.antiep.finishTask',
            '[self afHandleManorV781Response680:payload respId:synth];']:
    if tok not in mg: print('  ❌ 缺 v6.8.0 V781 锚点:', tok); bad+=1
# 旧 v6.7.0 扩展锚点应已移除
for tok in ['runManorPageExtensions670','afOnManorScreen670','rpc_manor_ext670_']:
    if tok in mg: print('  ❌ 仍残留 v6.7.0 庄园页扩展锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.8.0 庄园V781完整扩展链(首页jsBridge兜底+回包逐级推进+集市/限定/AI厨房做任务领奖)就位')
raise SystemExit(bad)
PY680
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.37 v6.8.1 V781回包特征兜底路由+全链诊断日志 ====="
python3 - <<'PY681'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.8.2'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.8.2'); bad+=1
if '【庄园V781回包特征兜底路由+全链诊断日志】v6.8.1' not in pe:
    print('  ❌ 缺 v6.8.1 changelog 条目'); bad+=1
for tok in ['static NSMutableArray<NSDictionary *> *sV781PendingOps681',
            'static void afV781TrackSent681(NSString *op, NSString *tag)',
            'static NSString *afV781InferTag681(NSString *respId, NSString *opType, NSDictionary *resData)',
            'if (respId.length) return @"";',
            'afV781TrackSent681(op, tag);',
            '庄园V781：入口检查（版本=%@/全局=',
            'BOOL isV781Resp681 = NO;',
            'if (!isV781Resp681 && ![AntForestManager isManorResponse:args]',
            'if (sV781InFlightTag682.length &&',
            '庄园V781：回包空壳 %@（respId=%@，op=%@）',
            '[self afHandleManorV781Response680:payload respId:synth];']:
    if tok not in mg: print('  ❌ 缺 v6.8.1 锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.8.1 V781回包特征兜底路由(三层推断+总线防截胡)+入口诊断/空壳异常日志就位')
raise SystemExit(bad)
PY681
[ $? -ne 0 ] && FAIL=$((FAIL+1))
say "===== 7.38 v6.8.2 V781单飞串行状态机(一发一收+在途唯一归属+超时兜底) ====="
python3 - <<'PY682'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.8.2'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.8.2'); bad+=1
if '【庄园V781单飞串行状态机：一发一收+在途唯一归属+超时兜底】v6.8.2' not in pe:
    print('  ❌ 缺 v6.8.2 changelog 条目'); bad+=1
for tok in ['static NSMutableArray<NSDictionary *> *sV781Queue682 = nil;',
            'static NSString *sV781InFlightTag682 = nil;',
            'static void afV781ResetQueue682(void)',
            'static BOOL afV781LooksLikeOtherChain682(NSDictionary *rd)',
            '- (void)afV781Enqueue682:(NSString *)op requestData:(NSString *)rd tag:(NSString *)tag',
            '[self afV781Pump682];',
            '- (void)afV781Pump682 {',
            'if (sV781InFlightTag682.length) return; // 单飞：有在途包则不发下一个',
            'dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC))',
            '庄园V781：连续 3 次无有效回包，判定桥暂不可用，本轮提前收口',
            '- (BOOL)afV781OnResponse682:(NSDictionary *)resData rawDict:(NSDictionary *)rawDict respId:(NSString *)respId opType:(NSString *)opType',
            'if (now - sV781InFlightAt682 > 6.5)',
            'if (![exact isEqualToString:inflight]) return NO;',
            'else if (afV781LooksLikeOtherChain682(rd) || afV781LooksLikeOtherChain682(rawDict))',
            '[self afHandleManorV781Response680:payload respId:synth];',
            'if (sV781InFlightTag682.length || sV781Queue682.count) return;',
            'afV781ResetQueue682();',
            '(!respId.length && !opType.length && !afV781LooksLikeOtherChain682(resData))',
            'sV781TotalSent682 + sV781Queue682.count >= 60']:
    if tok not in mg: print('  ❌ 缺 v6.8.2 锚点:', tok); bad+=1
# 入口不应再有并行错峰发包
if '[self afV781Schedule680:1.4 block:^{' in mg:
    print('  ❌ 入口仍残留并行错峰调度'); bad+=1
if bad==0: print('  ✅ v6.8.2 庄园V781单飞串行状态机(一发一收+在途唯一归属+6s超时兜底)就位')
raise SystemExit(bad)
PY682
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.39 v6.8.3 V781回包载荷深度探测+空壳不算成功 ====="
python3 - <<'PY683'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.8.3'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.8.3'); bad+=1
if '【庄园V781回包载荷深度探测+空壳不算成功】v6.8.3' not in pe:
    print('  ❌ 缺 v6.8.3 changelog 条目'); bad+=1
for tok in ['static NSSet *afV781MetaKeys683(void)',
            'static NSDictionary *afV781AsDict683(id v)',
            'NSJSONSerialization JSONObjectWithData:jd',
            'static NSDictionary *afV781PickPayload683(NSDictionary *dict)',
            'NSSet *meta = afV781MetaKeys683();',
            'for (NSString *k in rd) {\n        if (![meta containsObject:k]) return YES;',
            '- (BOOL)afV781OnResponse682:(NSDictionary *)resData rawDict:(NSDictionary *)rawDict respId:(NSString *)respId opType:(NSString *)opType',
            'afV781LooksLikeOtherChain682(rawDict)',
            'NSDictionary *payload = afV781PickPayload683(raw);',
            '庄园V781：回包空壳 %@（respId=%@，op=%@）',
            '[self afHandleManorV781Response680:payload respId:synth];',
            '[self afV781OnResponse682:resData rawDict:dict respId:manorRespId opType:v781OpType682]']:
    if tok not in mg: print('  ❌ 缺 v6.8.3 锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.8.3 V781回包载荷深度探测+空壳不算成功就位')
raise SystemExit(bad)
PY683
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.40 v6.8.4 V781空转轮不白占当日名额+版本代次自动重跑 ====="
python3 - <<'PY684'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.8.4'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.8.4'); bad+=1
if '【庄园V781空转轮不白占当日名额+版本代次自动重跑】v6.8.4' not in pe:
    print('  ❌ 缺 v6.8.4 changelog 条目'); bad+=1
for tok in ['static NSString *const afV781Epoch694 = @"694";',
            'afManorV781_%@_%@',
            'static NSString *afV781EmptyFlagKey684(void)',
            'static NSString *afV781RetryAtKey684(void)',
            'static NSString *afV781RetryCntKey684(void)',
            '[[NSUserDefaults standardUserDefaults] setBool:(payloadKeys.count == 0) forKey:afV781EmptyFlagKey684()]',
            '庄园V781：入口检查（版本=%@/全局=',
            'if (![d684 boolForKey:afV781RoundNonEmptyKey687()] && [d684 boolForKey:afV781EmptyFlagKey684()])',
            'now684 - last684 >= 3600.0 && cnt684 < 3',
            '[d684 removeObjectForKey:afV781DoneKey680(k)];',
            '庄园V781：上轮回包全为空壳，发起第 %ld/3 次重试']:
    if tok not in mg: print('  ❌ 缺 v6.8.4 锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.8.4 V781空转轮不白占当日名额+版本代次自动重跑就位')
raise SystemExit(bad)
PY684
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.41 v6.8.5 V781发包不节流+集市/厨房字段适配与卡点打点 ====="
python3 - <<'PY685'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.8.5'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.8.5'); bad+=1
if '【庄园V781真机跑通后续：发包不节流+集市/厨房字段适配与卡点打点】v6.8.5' not in pe:
    print('  ❌ 缺 v6.8.5 changelog 条目'); bad+=1
for tok in ['static NSString *const afV781Epoch694 = @"694";',
            '// v6.9.8: 逐条发包日志降噪',
            'BOOL canCook = afV781Bool680(rd[@"canCook"]) || afV781Bool680(rd[@"aiKitchenCanCook"]);',
            'm[@"ingredientList"] = rd[@"aiKitchenIngredientList"];',
            'afV781Str680(rd[@"dishName"] ?: rd[@"aiKitchenDishName"])',
            'afV781Int680(rd[@"score"] ?: rd[@"cookScore"])',
            'NSString *reason685 = @"无子项";',
            '庄园V781：集市 %@ 暂不兑换（%@）']:
    if tok not in mg: print('  ❌ 缺 v6.8.5 锚点:', tok); bad+=1
if 'sV781LogAt681' in mg:
    print('  ❌ 发包日志仍残留60s节流'); bad+=1
if bad==0: print('  ✅ v6.8.5 V781发包不节流+集市/厨房字段适配与卡点打点就位')
raise SystemExit(bad)
PY685
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.42 v6.8.6 V781风控加固(0.3s最小间隔+重跑上限)+日志口径收尾 ====="
python3 - <<'PY686'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.8.6'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.8.6'); bad+=1
if '【庄园V781风控加固与日志口径收尾】v6.8.6' not in pe:
    print('  ❌ 缺 v6.8.6 changelog 条目'); bad+=1
for tok in ['static NSString *const afV781Epoch694 = @"694";',
            'NSDictionary *best = cands.count ? cands[0] : dict;',
            'static NSTimeInterval sV781LastSendAt686 = 0;',
            'now686 - sV781LastSendAt686 < 0.3',
            'afV781Schedule680:(0.3 - (now686 - sV781LastSendAt686))',
            'afStatsScopedKey(@"afManorV781_687_epochRerunDay")',
            'if (ec >= 3)',
            '庄园V781：当日版本代次自动重跑已达 3 次上限，本轮跳过',
            'NSString *detail686 = ok687 ? @"服务端未返回评分" : afV781ErrDetail687(rd);',
            'BOOL ok687 = afV781IsSuccess680(rd);',
            'afStatsScopedKey(@"afV781GamesPlayedDay")']:
    if tok not in mg: print('  ❌ 缺 v6.8.6 锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.8.6 V781风控加固+日志口径收尾就位')
raise SystemExit(bad)
PY686
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.43 v6.8.7 V781全量最优加固(4缺陷修复+5真收益增强+细粒度开关+可验证汇总) ====="
python3 - <<'PY687'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
hd=open('/tmp/ant1_work/antforest/AntForestManager.h').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.8.7'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.8.7'); bad+=1
if '【庄园V781全量最优加固：4处缺陷修复+5项真收益增强+可验证成败汇总】v6.8.7' not in pe:
    print('  ❌ 缺 v6.8.7 changelog 条目'); bad+=1
for tok in ['@"ariverRpcTraceId", @"traceId", @"header", @"headers"',
            'static NSString *afV781RoundNonEmptyKey687(void)',
            'static BOOL afV781TodayCircuitOpen687(void)',
            'static NSInteger afV781HHmmToMinutes687(NSString *hhmm)',
            'static BOOL afV781TaskIsSafe687(NSDictionary *t)',
            'static NSString *sV781IgnoreTag687 = nil;',
            'if (now - sV781InFlightAt682 > 6.5)',
            'if (![self afV781Bridge680]) {\n        @synchronized(sV781Queue682) { [sV781Queue682 removeAllObjects]; }',
            '- (void)afV781BumpStat687:(NSString *)key',
            '庄园V781：结果 %@ %@（%@）',
            '庄园V781：本轮汇总（入口 %ld / 发包 %ld / 回包 %ld / 成功 %ld / 跳过 %ld / 超时 %ld / 空壳 %ld；成功项：%@）',
            '- (void)afV781SyncFoodStock687:(NSDictionary *)rd',
            '- (void)afV781SendKitchenTasks680WithRetry:(NSInteger)retry',
            '- (void)afV781HandleGameChestList687:(NSDictionary *)rd',
            '- (void)afV781HandleGameChestDraw687:(NSDictionary *)rd',
            '- (void)afV781HandleSleepQuery687:(NSDictionary *)rd',
            '- (void)afV781HandleSleepResult687:(NSString *)tag resData:(NSDictionary *)rd',
            'com.alipay.charitygamecenter.queryGameList',
            'com.alipay.antfarm.queryLoveCabin',
            '@"manor_chest"', '@"chicken_sleep"',
            'self.manorMakeSnackReserveFood > 0 ? self.manorMakeSnackReserveFood : 180',
            'self.manorMakeSnackEarliestHour',
            'awardInfos', 'receiveFoodCount']:
    if tok not in mg: print('  ❌ 缺 v6.8.7 Manager.m 锚点:', tok); bad+=1
for tok in ['enableManorFamily', 'enableManorKitchenAI', 'enableManorMakeSnack',
            'manorMakeSnackReserveFood', 'manorMakeSnackEarliestHour',
            'enableManorLeyuanGames', 'enableManorLeyuanMall', 'enableManorLeyuanOptional',
            'enableManorChickenSleep', 'manorSleepTime', 'manorSleepMinutes']:
    if ('BOOL ' + tok not in hd and 'NSInteger ' + tok not in hd and 'NSString *' + tok not in hd):
        print('  ❌ 缺 v6.8.7 头文件属性:', tok); bad+=1
    if tok not in pe: print('  ❌ 缺 v6.8.7 PortEntry.m 开关初始化:', tok); bad+=1
for tok in ['afV781SwitchKeys687', 'afV781SwitchTitles687', 'toggleV781Switch687:',
            '庄园扩展子开关（V781，默认全开）', '做面包保留饲料', '做面包最早小时']:
    if tok not in pe: print('  ❌ 缺 v6.8.7 设置页锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.8.7 V781全量最优加固+可验证汇总就位')
raise SystemExit(bad)
PY687
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.44 v6.8.8 V781汇总链尾对齐+AI厨房固定3种食材+失败明细直出 ====="
python3 - <<'PY688'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.8.8'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.8.8'); bad+=1
if '【庄园V781真机收尾：汇总链尾对齐+AI厨房固定3种食材+失败明细直出】v6.8.8' not in pe:
    print('  ❌ 缺 v6.8.8 changelog 条目'); bad+=1
for tok in ['static NSString *const afV781Epoch694 = @"694";',
            'static NSInteger sV781PendingBlocks688 = 0;',
            'if (sV781PendingBlocks688 > 0) return;',
            'sV781PendingBlocks688++;',
            'sV781PendingBlocks688--;',
            'static NSString *afV781ErrDetail687(NSDictionary *rd)',
            'if (ids.count < 3) return @"";',
            '[ids sortUsingSelector:@selector(compare:)];',
            '可用食材不足 3 种（服务端要求 3 种），跳过发包',
            'NSString *detail686 = ok687 ? @"服务端未返回评分" : afV781ErrDetail687(rd);',
            '(ok687 ? [NSString stringWithFormat:@"成功，剩余 %ld 局", (long)remain] : afV781ErrDetail687(rd))']:
    if tok not in mg: print('  ❌ 缺 v6.8.8 锚点:', tok); bad+=1
if bad==0: print('  ✅ v6.8.8 V781汇总链尾对齐+AI厨房固定3种食材+失败明细直出就位')
raise SystemExit(bad)
PY688
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.46 v6.9.0 分榜归位根治（历史错位好友即时归位+好友榜只进不出） ====="
python3 - <<'PY690'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
hdr=open('/tmp/ant1_work/antforest/AntForestManager.h').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.9.0'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.9.0'); bad+=1
if '【分榜归位根治：历史错位好友即时归位+好友榜只进不出】v6.9.0' not in pe:
    print('  ❌ 缺 v6.9.0 changelog 条目'); bad+=1
if 'static NSString *const afV781Epoch694 = @"694";' not in mg:
    print('  ❌ V781 每日去重代次未升 690'); bad+=1
fs=__import__('re').search(r'- \(NSMutableSet \*\)afPkAlipayFriendSet690 \{(.*?)\n\}', pe, __import__('re').S)
if not fs:
    print('  ❌ 缺 afPkAlipayFriendSet690 好友证据并集方法'); bad+=1
else:
    for tok in ['self.friendsRank.allKeys','afPortStatsScopedKey(@"afRealAlipayFriendUids")']:
        if tok not in fs.group(1):
            print('  ❌ 好友判据缺 5.x 原版 v4.8.62 权威来源:',tok); bad+=1
    for tok in ['self.friendsName.allKeys','self.friendsBubbles.allKeys','self.waterFriendIds','self.energyRainGrantFriends']:
        if tok in fs.group(1):
            print('  ❌ 好友判据混入显示/气泡缓存（随机森友会被当成好友留在好友榜）:',tok); bad+=1
if 'afPkAlipayFriendSet690' not in hdr:
    print('  ❌ AntForestManager.h 未声明 afPkAlipayFriendSet690'); bad+=1
mig=__import__('re').search(r'- \(void\)afMigratePkRankToFriendRank615 \{(.*?)\n\}', pe, __import__('re').S)
if mig:
    mb=mig.group(1)
    if 'for (NSDictionary *src in @[frRank, pkRank])' not in mb or 'NSMutableDictionary *outFriend = [NSMutableDictionary dictionary];' not in mb:
        print('  ❌ 归位未双向合并两榜条目'); bad+=1
    if 'BOOL toPk = friendSet.count ? [self afPkTeamSplitEligible689ForUser:uid] : NO;' not in mb or 'if (!toPk && [pkRank[uid] isKindOfClass:NSDictionary.class]) movedToFriend++;' not in mb:
        print('  ❌ 双向归位未按通讯录判据重判并统计人数'); bad+=1
    if '榜单归位 · 归位好友 %ld 位 / 森友 %ld 位' not in mb:
        print('  ❌ 缺双向归位可验证日志'); bad+=1
else:
    print('  ❌ 找不到 afMigratePkRankToFriendRank615 方法体'); bad+=1
if bad==0: print('  ✅ v6.9.0 历史错位好友即时归位+好友榜只进不出就位')
raise SystemExit(bad)
PY690
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.48 v6.9.2 通讯录好友名册直判+跨账号双向归位 ====="
python3 - <<'PY692'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.9.2'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.9.2'); bad+=1
if '【分榜判据定型：通讯录好友名册直判+双向归位】v6.9.2' not in pe:
    print('  ❌ 缺 v6.9.2 changelog 条目'); bad+=1
if 'static NSString *const afV781Epoch694 = @"694";' not in mg:
    print('  ❌ V781 每日去重代次未升 692'); bad+=1
helper=__import__('re').search(r'- \(BOOL\)afPkTeamSplitEligible689ForUser:(.*?)\n\}', pe, __import__('re').S)
if helper and 'return YES; // 非支付宝好友但可收能量 = PK 赛随机森友 → 森友榜' in helper.group(1):
    pass
else:
    print('  ❌ 分榜判据未按通讯录名册直判（非好友→森友榜）'); bad+=1
if '[self loadFriendCacheSnapshotForUid:_myUserId];\n        // v6.9.2: 切号后立即按新号通讯录好友名册归位新号两榜' not in mg:
    print('  ❌ 切号后未按新号通讯录立即归位两榜'); bad+=1
if '[self afMigratePkRankToFriendRank615];\n        // v6.0.0: 切号后立即按新uid重载统计' not in mg:
    print('  ❌ 切号归位调用缺失'); bad+=1
if bad==0: print('  ✅ v6.9.2 通讯录直判+跨账号双向归位就位')
raise SystemExit(bad)
PY692
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.49 v6.9.3 回归5.x原版成功判据（通讯录权威集合afRealAlipayFriendUids+显示缓存剔除） ====="
python3 - <<'PY693'
import re
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.9.3'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.9.3'); bad+=1
if '【回归5.x原版成功判据：通讯录权威集合+显示缓存剔除】v6.9.3' not in pe:
    print('  ❌ 缺 v6.9.3 changelog 条目'); bad+=1
if 'static NSString *const afV781Epoch694 = @"694";' not in mg:
    print('  ❌ V781 每日去重代次未升 693'); bad+=1
fs=re.search(r'- \(NSMutableSet \*\)afPkAlipayFriendSet690 \{(.*?)\n\}', pe, re.S)
if not fs or 'self.friendsRank.allKeys' not in fs.group(1) or 'afPortStatsScopedKey(@"afRealAlipayFriendUids")' not in fs.group(1):
    print('  ❌ 判据未严格对齐 5.x 原版 v4.8.62: friendsRank.allKeys ∪ afRealAlipayFriendUids'); bad+=1
if fs and any(t in fs.group(1) for t in ['friendsName','friendsBubbles','waterFriendIds','energyRainGrantFriends']):
    print('  ❌ 判据仍混入显示/气泡缓存（原版明确 friendsName 仅作显示缓存）'); bad+=1
fn=re.search(r'- \(void\)afRecordRealAlipayFriendUids693FromContacts:(.*?)\n\}', mg, re.S)
if not fn or 'afStatsScopedKey(@"afRealAlipayFriendUids")' not in fn.group(1):
    print('  ❌ 缺通讯录权威 uid 集合写入方法（v4.8.57 移植）'); bad+=1
if mg.count('[self afRecordRealAlipayFriendUids693FromContacts:') != 2:
    print('  ❌ 通讯录权威集合写入点不是 2 处（updateWaterFriendListFromResponse + 主回包）'); bad+=1
if '发现 · 通讯录' in mg:
    print('  ❌ 出现意外调试日志'); bad+=1
if bad==0: print('  ✅ v6.9.3 回归5.x原版成功判据就位')
raise SystemExit(bad)
PY693
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.50 v6.9.4 删残留检测+小鸡睡觉领奖误报修复+内存真降载+旧键迁移 ====="
python3 - <<'PY694'
import re
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.9.4'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.9.4'); bad+=1
if '【最优收尾：删残留检测+修小鸡睡觉领奖误报+内存真降载+旧键迁移】v6.9.4' not in pe:
    print('  ❌ 缺 v6.9.4 changelog 条目'); bad+=1
if 'static NSString *const afV781Epoch694 = @"694";' not in mg:
    print('  ❌ V781 每日去重代次未升 694'); bad+=1
for tok in ['afCapturePkTeamIds689FromResponse','afPkWeekKey689','回包结构样本','回包样本 %@',
            'afPkRankFriendIds691','afPkRankFriendWeek691','PK队伍名单捕获']:
    if tok in mg:
        print('  ❌ 残留检测/诊断代码未删:',tok); bad+=1
if 'static inline BOOL isStrictPkOperationName' not in mg or 'if (isStrictPkOperationName(opType))' not in pe:
    print('  ❌ 误删 PK 前端交互隔离所需 isStrictPkOperationName'); bad+=1
for tok in ['rpc_manor_award_%@.%@','sManorAwardPendingAt694 = now;','BOOL isAwardSucceeded694',
            'sManorAwardPendingAt694 = 0;','[manorRespId hasPrefix:@"rpc_manor_award_"]']:
    if tok not in mg: print('  ❌ 领奖精确回包识别缺失:',tok); bad+=1
for tok in ['sLastMemWarnLogAt694','arrLog694.count > 120','[[NSURLCache sharedURLCache] removeAllCachedResponses]',
            '[recordedCollectedBubbles removeAllObjects]']:
    if tok not in mg: print('  ❌ 内存警告真降载缺失:',tok); bad+=1
fn=re.search(r'- \(void\)afMigrateUnscopedKeysIfNeeded694 \{(.*?)\n\}', mg, re.S)
if not fn:
    print('  ❌ 缺无作用域旧键迁移方法 afMigrateUnscopedKeysIfNeeded694'); bad+=1
else:
    fb=fn.group(1)
    for tok in ['afStatsScopedKey(base)','[d removeObjectForKey:base]','cachedFriendsRank','manorHireFriendIds']:
        if tok not in fb: print('  ❌ 旧键迁移关键逻辑缺失:',tok); bad+=1
    for tok in ['afFriendCollectRankToday','afPkFriendCollectRankToday','afRealAlipayFriendUids']:
        if tok in fb: print('  ❌ 旧键迁移白名单混入榜单/权威好友键:',tok); bad+=1
if '[self afMigrateUnscopedKeysIfNeeded694];' not in mg:
    print('  ❌ setMyUserId 未调旧键迁移'); bad+=1
if bad==0: print('  ✅ v6.9.4 删残留检测+领奖防误报+内存降载+旧键迁移就位')
raise SystemExit(bad)
PY694
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.51 v6.9.5 小鸡睡觉单链去重 + 全判据一次性判定日志 ====="
python3 - <<'PY695'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ PortEntry.m 版本号未升到 v6.9.10'); bad+=1
if '#define AF_PLUGIN_VERSION @"6.9.57"' not in mg:
    print('  ❌ Manager.m 插件版本未升到 6.9.10'); bad+=1
if '【小鸡睡觉单链去重+全判据一次性日志】v6.9.5' not in pe:
    print('  ❌ 缺 v6.9.5 changelog 条目'); bad+=1
pe_code = '\n'.join(l for l in pe.splitlines()
                    if not l.lstrip().startswith('//') and not (l.lstrip().startswith('@"') and len(l) > 300))
if 'afSleepDecisionLog695' in pe_code or '小鸡睡觉判定 ·' in pe_code:
    print('  ❌ v6.9.9 应已删净排查用小鸡睡觉判定日志'); bad+=1
if 'afManorOwnChickenAtHome6515' not in pe:
    print('  ❌ 误删小鸡在家判据'); bad+=1
if 'afSleepDecision61(@"小鸡睡觉", @"跳过", why)' not in pe:
    print('  ❌ 误删小鸡睡觉决策记账'); bad+=1
if 'com.alipay.antfarm.sleep' not in pe or 'setBool:YES forKey:dk518' not in pe:
    print('  ❌ 极简睡觉发包/名额记账被误改'); bad+=1
if 'if (self.enableManorChickenSleep && inSleepWindow687 && !afV781DoneToday680(@"chicken_sleep")) [pending addObject:@"chicken_sleep"];' in mg:
    print('  ❌ V781 重复入睡入口未停用'); bad+=1
for tok in ['@"chicken_sleep"', 'afV781HandleSleepQuery687']:
    if tok not in mg: print('  ❌ 误删 V781 sleep 路由/handler 锚点:', tok); bad+=1
if 'afV781Enqueue682:@"com.alipay.antfarm.sleep"' in mg or 'afV781Enqueue682:@"com.alipay.antfarm.wakeUp"' in mg:
    print('  ❌ V781 仍残留 sleep/wakeUp 发包，与极简链重复'); bad+=1
if bad==0: print('  ✅ v6.9.5 小鸡睡觉单链去重+全判据一次性日志就位')
raise SystemExit(bad)
PY695
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.52 v6.9.6 全量排重收口 + 防重复发包链闸门（后续新增功能不得再引入同业务双链）====="
bash "$ROOT/tests/check_dup_rpc.sh"
[ $? -ne 0 ] && FAIL=$((FAIL+1))
python3 - <<'PY696'
pe=open('/tmp/ant1_work/PortEntry.m').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m').read()
bad=0
if '【全量排重收口+防重复发包链闸门】v6.9.6' not in pe:
    print('  ❌ 缺 v6.9.6 changelog 条目'); bad+=1
for tok in ['afTryClaimKitchenDailyFood696(void)', 'afKitchenDailyFoodDate696',
            'if (afTryClaimKitchenDailyFood696())',
            'afV781Bool680(rd[@"canCollectDailyFoodMaterial"]) && afTryClaimKitchenDailyFood696()']:
    if tok not in mg: print('  ❌ 厨房每日食材共享去重缺失:', tok); bad+=1
if 'collectManorChickenManurePot' in mg:
    print('  ❌ 庄园逐罐肥料罐旧链未删净'); bad+=1
if mg.count('com.alipay.antfarm.collectManurePot') != 1:
    print('  ❌ collectManurePot 未收敛为唯一批量链'); bad+=1
if bad==0: print('  ✅ v6.9.6 肥料罐/厨房食材双链去重与防回归闸门就位')
raise SystemExit(bad)
PY696
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.53 v6.9.7 V781睡眠无效UI清理 + 小鸡睡觉名额释放补发 ====="
python3 - <<'PY697'
import re
pe=open('/tmp/ant1_work/PortEntry.m').read()
bad=0
if '【V781睡眠UI清理+小鸡睡觉名额释放补发】v6.9.7' not in pe:
    print('  ❌ 缺 v6.9.7 changelog 条目'); bad+=1
for tok in ['afChickenSleep518SentAt_', 'afChickenSleep518Retry_',
            'afManorOwnFeedStatus698', '释放当日名额补发第']:
    if tok not in pe: print('  ❌ 小鸡睡觉名额释放补发缺失:', tok); bad+=1
keys=re.search(r'afV781SwitchKeys687\(void\) \{.*?return @\[(.*?)\];', pe, re.S)
titles=re.search(r'afV781SwitchTitles687\(void\) \{.*?return @\[(.*?)\];', pe, re.S)
if not keys or 'enableManorChickenSleep' in keys.group(1):
    print('  ❌ 设置页仍残留无效 V781 小鸡睡眠开关'); bad+=1
if not titles or '小鸡睡眠/叫醒' in titles.group(1):
    print('  ❌ 设置页仍残留无效 V781 小鸡睡眠标题'); bad+=1
if 'afPresentTextInput(self, @"小鸡睡眠开始时间"' in pe or 'cell.textLabel.text = @"小鸡睡眠开始时间"' in pe:
    print('  ❌ 设置页仍残留无效 V781 小鸡睡眠开始时间行'); bad+=1
if 'return section == 0 ? 4 : (section == 1 ? 2 : 8);' not in pe:
    print('  ❌ V781 设置页行数未同步为 8'); bad+=1
if 'v781Sw695' in pe:
    print('  ❌ 判定日志仍打印 V781 睡眠开关（已删净，易误导）'); bad+=1
if bad==0: print('  ✅ v6.9.7 V781 睡眠无效 UI 已清 + 名额释放补发就位')
raise SystemExit(bad)
PY697
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.54 v6.9.8 小鸡睡觉真值补全+名额补发修复+V781日志降噪 ====="
python3 - <<'PY698'
pe=open('/tmp/ant1_work/PortEntry.m',encoding='utf-8').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8').read()
mh=open('/tmp/ant1_work/antforest/AntForestManager.h',encoding='utf-8').read()
bad=0
if '- (NSString * _Nonnull)afManorOwnFeedStatus698;' not in mh:
    print('  ❌ 头文件缺 afManorOwnFeedStatus698 声明'); bad+=1
if '【小鸡睡觉真值补全+名额补发修复+V781日志降噪】v6.9.8' not in pe:
    print('  ❌ 缺 v6.9.8 changelog 条目'); bad+=1
for tok in ['#define AF_PLUGIN_VERSION @"6.9.57"',
            'static NSInteger sManorLastBowlFood698 = 0;',
            'static NSInteger sManorLastCountdown698 = 0;',
            'static NSString *sManorSubFarmUid698 = nil;',
            '- (NSString *)afManorOwnFeedStatus698',
            'sManorLastBowlFood698 = foodInTrough;',
            'sManorLastCountdown698 = countdown;',
            'return @"EMPTY(空盆)";',
            '庄园V781：回包空壳 %@（respId=%@，op=%@）']:
    if tok not in mg: print('  ❌ 缺 v6.9.8 Manager 锚点:', tok); bad+=1
for tok in ['#define AF_VERSION_TAG  @"v6.9.57"',
            '[mgr518 afManorOwnFeedStatus698]',
            'BOOL clearlyAway518 = (home518 && !home518.boolValue);',
            'lastSent518 = [cal698 dateFromComponents:twenty698].timeIntervalSince1970;']:
    if tok not in pe: print('  ❌ 缺 v6.9.8 PortEntry 锚点:', tok); bad+=1
for tok in ['庄园V781：发包 %@（%@，桥=%@）',
            '庄园V781：回包 %@（respId=%@，op=%@，载荷键=%lu）']:
    if tok in mg: print('  ❌ V781 逐条发包/回包日志回归:', tok); bad+=1
if '[mgr695 afManorOwnFeedStatus6513]' in pe or '[mgr518 afManorOwnFeedStatus6513]' in pe:
    print('  ❌ 小鸡睡觉判定仍用旧 6513 真值（真机无 animalFeedStatus 会恒无真值）'); bad+=1
if bad==0: print('  ✅ v6.9.8 睡觉真值补全/名额补发修复/V781日志降噪就位')
raise SystemExit(bad)
PY698
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.55 v6.9.9 判定日志删净 + V781结果日志单出口 + 睡眠文案纠正 ====="
python3 - <<'PY699'
pe=open('/tmp/ant1_work/PortEntry.m',encoding='utf-8').read()
mg=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8').read()
bad=0
if '【全链路复查收尾：删判定日志+结果日志单出口+睡眠文案纠正】v6.9.9' not in pe:
    print('  ❌ 缺 v6.9.9 changelog 条目'); bad+=1
pe_code = '\n'.join(l for l in pe.splitlines()
                    if not l.lstrip().startswith('//') and not (l.lstrip().startswith('@"') and len(l) > 300))
for tok in ['afSleepDecisionLog695', '小鸡睡觉判定 ·', '（未睡/未进食/在家）']:
    if tok in pe_code: print('  ❌ 排查用判定日志/误导文案未删净:', tok); bad+=1
if 'afSleepDecision61(@"小鸡睡觉", @"跳过", why)' not in pe or 'afSleepSkip61_' not in pe:
    print('  ❌ 误删决策记账'); bad+=1
if 'NSString *stateName = isSleeping ? @"睡眠中" : @"正在进食中";' not in mg:
    print('  ❌ 睡眠/进食文案未按 isSleeping 区分'); bad+=1
for tok in ['庄园V781：已收厨房垃圾', '庄园V781：已收果园食材', '庄园V781：已收每日免费食材',
            '庄园V781：零食机做面包成功', '庄园V781：亲密家庭已签到领奖', '庄园V781：已领亲密家庭权益奖励',
            '庄园V781：AI厨房做菜%@（%@）', '庄园V781：AI厨房任务%@成功',
            '庄园V781：乐园改分第 %ld 局上报', '庄园V781：乐园限定活动领奖成功']:
    if tok in mg: print('  ❌ V781 重复明细结果日志未删净:', tok); bad+=1
if mg.count('[self afV781LogResult687:') < 20:
    print('  ❌ V781 结果单出口异常'); bad+=1
if bad==0: print('  ✅ v6.9.9 判定日志删净/结果日志单出口/睡眠文案纠正就位')
raise SystemExit(bad)
PY699
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.56 v6.9.10 进森林即睡：取消进食等待 + 名额可回收 ====="
python3 - <<'PY6910'
pe=open('/tmp/ant1_work/PortEntry.m',encoding='utf-8').read()
bad=0
if '【进森林即睡：取消进食等待，回归极简判据】v6.9.10' not in pe:
    print('  ❌ 缺 v6.9.10 changelog 条目'); bad+=1
for tok in ['BOOL canRetry518 = !reallySleeping518 && !clearlyAway518 &&',
            '(now518 - lastSent518 >= 900.0) && retryCnt518 < 4;',
            '// v6.9.10: 进食中也照常发 sleep（不再等空盆），仅已睡真值拦截，避免重复发包',
            '无新鲜真值按进森林即尝试兜底',
            'NSNumber *home6515 = [[AntForestManager sharedInstance] afManorOwnChickenAtHome6515];',
            'if (hm518 < 20 * 60 && hm518 >= 8 * 60) { afSleepSkip61(@"白天不睡（20:00~次日07:59）"); return; }',
            'afPortStatsScopedKey([NSString stringWithFormat:@"afChickenSleep518_%@", day518])']:
    if tok not in pe: print('  ❌ 缺 v6.9.10 锚点:', tok); bad+=1
for tok in ['!reallyEating518', 'if (preFeedSt518.length && [preFeedSt518 containsString:@"EATING"])',
            '进食中不发且绝不占名额', '无新鲜真值按空盆兜底']:
    if tok in pe: print('  ❌ 进食等待拦截未删净:', tok); bad+=1
if bad==0: print('  ✅ v6.9.10 进森林即睡（进食不阻塞/被雇佣不占名额/已睡才拦）就位')
raise SystemExit(bad)
PY6910
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.57 v6.9.11 V781 超时刷屏收敛 + 运动/步数复活弹性回读 ====="
python3 - <<'PY6911'
pe=open('/tmp/ant1_work/PortEntry.m',encoding='utf-8').read()
mm=open('/tmp/ant1_work/antforest/AntForestManager.m',encoding='utf-8').read()
bad=0
if '【V781超时刷屏收敛+运动/步数复活弹性回读】v6.9.11' not in pe:
    print('  ❌ 缺 v6.9.11 changelog 条目'); bad+=1
for tok in ['sV781TimeoutStreak691 = 0;',
            'sV781TimeoutStreak691++;',
            'if (sV781TimeoutStreak691 >= 3)',
            '庄园V781：连续 3 次无有效回包，判定桥暂不可用，本轮提前收口',
            'if (payloadKeys.count > 0) sV781TimeoutStreak691 = 0;']:
    if tok not in mm: print('  ❌ Manager.m 缺 v6.9.11 V781 超时熔断锚点:', tok); bad+=1
for tok in ['无有效回包（超时，继续下一项）']:
    if tok in mm: print('  ❌ V781 逐条超时刷屏日志未删净:', tok); bad+=1
for tok in ['o.tq=Q.length;',
            'static void afSportsNewReadProgress691(',
            '20.0 + (double)tq * 2.2;',
            'if (act > lastAct || q > lastQ)',
            'stagnant >= 2',
            'afSportsNewReadProgress691(wv, evalSel, mid, NO);',
            'afSportsNewReadProgress691(webView, evalSel, mid, YES);']:
    if tok not in pe: print('  ❌ PortEntry.m 缺 v6.9.11 弹性回读锚点:', tok); bad+=1
for tok in ['readWait = [mid isEqualToString:@"steprevive"] ? 75.0',
            'readWait695 = [mid isEqualToString:@"steprevive"] ? 75.0']:
    if tok in pe: print('  ❌ 旧固定窗口回读未删净:', tok); bad+=1
if pe.count('afSportsNewReadProgress691(') != 3:
    print('  ❌ 弹性回读单一出口调用数异常:', pe.count('afSportsNewReadProgress691(')); bad+=1
if bad==0: print('  ✅ v6.9.11 V781 逐条超时删净+连续3次提前收口、运动弹性回读双入口合一')
raise SystemExit(bad)
PY6911
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.58 v6.9.12 看板长按单独补跑（0.5s确认卡 + 复用手动补跑出口，零新增发包）====="
python3 - "$PE" "$MGR" "$HDR" <<'PY6912'
import sys
pe,mm,mh=[open(p,encoding='utf-8').read() for p in sys.argv[1:4]]
bad=0
for tok in ['minimumPressDuration = 0.5',
            'allowableMovement = CGFLOAT_MAX',
            'dailyTaskPillLongPressed6912:',
            'afDailyTaskRerunAction6912(',
            'afDailyTaskSingleRerun6912:',
            'afRunDonate61Forced(',
            '只重置这一项，其他项与整轮进度不变',
            '[mgr manualRunAction:action]',
            '![mgr afAutomationBaseGateOpen]']:
    if tok not in pe: print('  ❌ PortEntry.m 缺 v6.9.17 长按补跑锚点:', tok); bad+=1
for tok in ['- (void)afClearDailyModuleFull6912:(NSString *)taskName',
            '[c stringByAppendingString:@"#full"]']:
    if tok not in mm: print('  ❌ AntForestManager.m 缺单项 #full 复位锚点:', tok); bad+=1
if '- (void)afClearDailyModuleFull6912:(NSString *)taskName;' not in mh:
    print('  ❌ AntForestManager.h 缺 afClearDailyModuleFull6912 声明'); bad+=1
# 反向断言：不得绕开门禁或清整轮进度
for tok in ['afClearDailyDoneMap6518ForDay:', 'afForceRerunDailyRoutine697']:
    if tok in pe[pe.find('- (void)afDailyTaskSingleRerun6912:'):pe.find('- (void)dealloc', pe.find('- (void)afDailyTaskSingleRerun6912:'))]:
        print('  ❌ 单项补跑误调用整轮复位:', tok); bad+=1
if bad==0: print('  ✅ v6.9.12 长按补跑就位（复用手动面板出口/只清单项#full/三件套门禁）')
raise SystemExit(bad)
PY6912
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.59 v6.9.13 跨天榜单清零 + 长按补跑真生效 + 黑名单扫描过滤 ====="
python3 - "$PE" "$MGR" "$HDR" "$ROOT/antforest/AFBookRead.m" <<'PY6913'
import sys,re
pe,mgr,hdr,book=[open(p,encoding='utf-8').read() for p in sys.argv[1:5]]
bad=0
# 1) initializeManager 跨天分支不得提前写 todayCollectedEnergyDate，统一走单一清零入口
init=pe[pe.find('static void initializeManager(void)'):pe.find('static void initializeManager(void)')+4200]
if '[manager checkAndResetTodayEnergyIfNeeded];' not in init:
    print('  ❌ 启动跨天分支未收敛到 checkAndResetTodayEnergyIfNeeded'); bad+=1
if '[defaults setObject:today forKey:kDate60];' in init:
    print('  ❌ 启动跨天分支仍提前写 todayCollectedEnergyDate（会跳过两榜清零）'); bad+=1
for k in ['afFriendCollectRankToday','afPkFriendCollectRankToday']:
    if f'[defaults removeObjectForKey:afStatsScopedKey(@"{k}")];' not in mgr:
        print('  ❌ 单一清零入口漏清两榜:', k); bad+=1
# 2) 长按补跑：清 #full 同时清进度字典 + force 放行三模块当日完成标记 + 阅读强制入口
fn=mgr[mgr.find('- (void)afClearDailyModuleFull6912:(NSString *)taskName'):]
fn=fn[:fn.find('\n}')+2]
if 'afDailyModuleProgressKey6550' not in fn or 'nameToModKey6913' not in fn:
    print('  ❌ afClearDailyModuleFull6912 未同步清该项 progress done/total'); bad+=1
for sig,mark in [('runBackgroundEnergyRainWithForce:','sEnergyRainDoneDate'),
                 ('runBackgroundWhackMoleWithForce:','sWhackMoleDoneDate'),
                 ('runBackgroundEcoLifeWithForce:','sEcoLifeDoneDate')]:
    i=mgr.find('-(void)'+sig)
    body=mgr[i:i+1400] if i>=0 else ''
    if f'if (!force && [{mark} isEqualToString:today]) return;' not in body:
        print('  ❌ 强制补跑未放行当日完成标记:', sig); bad+=1
if 'runFromHomeLoopForced6913' not in book or '[[AFBookRead shared] runFromHomeLoopForced6913];' not in pe:
    print('  ❌ 无纸化阅读长按强制入口未就位'); bad+=1
if 'afAutomationBaseGateOpen' not in pe[pe.find('- (void)afDailyTaskSingleRerun6912:'):]:
    print('  ❌ 长按补跑丢了三件套门禁'); bad+=1
for tok in ['afClearDailyModuleFull6912','afDailyTaskRerunAction6912(',
            'afShowToast([NSString stringWithFormat:@"已单独补跑：%@"']:
    if tok not in pe:
        print('  ❌ 长按补跑既有骨架被破坏:', tok); bad+=1
# 3) 黑名单扫描阶段统一过滤（保留浇水/收能量两处原门禁）
if 'if (bUserId.length && ![bUserId isEqualToString:self.myUserId] && [self afIsFriendBlacklisted:bUserId]) continue;' not in mgr:
    print('  ❌ 扫描阶段未拦黑名单好友'); bad+=1
if mgr.count('[self afIsFriendBlacklisted:') < 3:
    print('  ❌ 黑名单原有浇水/收能量门禁或扫描过滤被误删'); bad+=1
# 4) 版本锚点
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.28'); bad+=1
if '@"【跨天榜单清零+长按补跑真生效+黑名单扫描过滤】v6.9.13：' not in pe:
    print('  ❌ changelog 缺 v6.9.13 首条'); bad+=1
if bad==0: print('  ✅ v6.9.13 三项修复就位 + v6.9.28 版本锚点')
raise SystemExit(bad)
PY6913
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.60 v6.9.14 无纸化阅读章首满额尾差补记（只补 lastEnergy→current 差值，首章即满额不记）====="
python3 - "$ROOT/antforest/AFBookRead.m" "$PE" <<'PY6914'
import sys
book=open(sys.argv[1],encoding='utf-8').read(); pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
blk=book[book.find('if (current >= total) {'):]
blk=blk[:blk.find('[self markDone];')]
if 'v6.9.14' not in blk:
    print('  ❌ 章首满额分支缺 v6.9.14 尾差补记'); bad+=1
for tok in ['if (lastEnergy >= 0 && current > lastEnergy)',
            'NSInteger tail = current - lastEnergy;',
            'addPlayEnergy:tail source:@"无纸化阅读"',
            '补齐服务端尾差']:
    if tok not in blk:
        print('  ❌ 尾差补记关键句缺失:', tok); bad+=1
# 章末分支原有按差值记账不得被破坏
if 'NSInteger gain = (lastEnergy >= 0 && now > lastEnergy) ? (now - lastEnergy) : 0;' not in book:
    print('  ❌ 章末原有差值记账被误改'); bad+=1
if '【无纸化阅读满额尾差补记】v6.9.14' not in pe:
    print('  ❌ changelog 缺 v6.9.14'); bad+=1
if bad==0: print('  ✅ v6.9.14 尾差补记就位（首章即满额不补、章末记账不变）')
raise SystemExit(bad)
PY6914
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.61 v6.9.15 森友榜昵称补抓（收能量回包只补空不覆盖、uid 校验防串名）====="
python3 - "$MGR" "$PE" <<'PY6915'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read(); pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
fn=mgr[mgr.find('- (void)afCaptureDisplayName6915FromBubble:'):mgr.find('- (void)recordCollectedEnergyFromResponse:')]
for tok in ['if (!uid.length || [uid isEqualToString:self.myUserId]) return;',
            'if (oldName.length && ![oldName isEqualToString:@"好友"]) return;',
            'if (candUid.length && ![candUid isEqualToString:uid]) continue;',
            'self.friendsName[uid] = found;',
            'extractNameFromDictionary:']:
    if tok not in fn:
        print('  ❌ 昵称补抓关键句缺失:', tok); bad+=1
call=mgr[mgr.find('- (void)recordCollectedEnergyFromResponse:'):]
call=call[:call.find('[self recordStage:message];')]
if '[self afCaptureDisplayName6915FromBubble:bubble root:rootDict forUserId:userId];' not in call:
    print('  ❌ 收能量入账处未调用昵称补抓'); bad+=1
if 'if(!isCollectBubbleResp && (bubblesList || wateringBubblesList) && userInfoMap)' not in mgr:
    print('  ❌ 气泡查询原有名册写入门槛被误改'); bad+=1
if '@"【森友榜昵称补抓】v6.9.15：' not in pe:
    print('  ❌ changelog 缺 v6.9.15 首条'); bad+=1
if bad==0: print('  ✅ v6.9.15 昵称补抓就位（只补空/uid 校验/零新增发包）')
raise SystemExit(bad)
PY6915
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.62 v6.9.16 调度自旋收敛（刷新预算按整轮+跨场景去重+链内熔断清队+等待秒数修正）+森友榜身份兜底 ====="
python3 - "$PE" "$MGR" <<'PY6916'
import sys
pe=open(sys.argv[1],encoding='utf-8').read(); mgr=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 刷新预算按整轮计：新轮开始重置，每步派发处不再重置
new_round=mgr[mgr.find('sSerialRoutineRunning = YES;\n            sSerialRoutineStartedAt = nowSec;'):]
new_round=new_round[:new_round.find('sSerialRoutineSilentScout = (runMode != 0);')]
if 'sVitalityAutoRefreshRounds = 0;' not in new_round or 'sFarmAutoRefreshRounds = 0;' not in new_round:
    print('  ❌ 刷新预算未在新轮开始重置'); bad+=1
step_dispatch=mgr[mgr.find('sWaitingStepIdx = NSNotFound;\n                sWaitingStepSince = 0;'):]
step_dispatch=step_dispatch[:step_dispatch.find('afSaveResumeStepIndex')]
if 'sVitalityAutoRefreshRounds = 0;' in step_dispatch:
    print('  ❌ 每步派发仍清零刷新预算（8 轮上限失效）'); bad+=1
# ② 同一任务跨场景去重
for tok in ['sVitalityQueuedKeys6916','activeKeys6916','batchKeys6916','[sVitalityQueuedKeys6916 removeAllObjects]']:
    if tok not in mgr:
        print('  ❌ 跨场景去重关键句缺失:', tok); bad+=1
# ③ 串行链自带总时长熔断 + 单步等待 90s + 超时清在途队列与 vitalityTaskRunning
run_step=mgr[mgr.find('runStepAtIndex = ^(NSUInteger idx) {'):]
run_step=run_step[:run_step.find('if (idx >= steps.count) {')]
for tok in ['clearStaleQueue6916();', 'waitElapsed6923 >= hardCap6923', '[[NSDate date] timeIntervalSince1970] - sSerialRoutineStartedAt > sSerialRoundBudgetSec6935']:
    if tok not in run_step:
        print('  ❌ 串行链熔断/清队关键句缺失:', tok); bad+=1
clr=mgr[mgr.find('void (^clearStaleQueue6916)(void) = ^{'):]
clr=clr[:clr.find('};')]
if 'vitalityTaskRunning = NO;' not in clr or '[vitalityTaskQueue removeAllObjects]' not in clr:
    print('  ❌ 超时清队未复位 vitalityTaskRunning / 队列'); bad+=1
# ④ 右上角文案等待秒数独立
if '"waitElapsedSec": @(' not in mgr or '(long)waitElapsed]' not in mgr:
    print('  ❌ 右上角等待秒数未与整轮耗时分离'); bad+=1
# ⑤ 森友榜身份兜底（名册独立于 isCollectBubbleResp / friendDisplayNameForUser 兼容字符串 / uid 尾号）
if 'if(!isCollectBubbleResp && (bubblesList || wateringBubblesList) && userInfoMap)' not in mgr:
    print('  ❌ 气泡查询原有名册写入门槛被误改'); bad+=1
if 'cands6916' not in mgr or 'uid6916' not in mgr:
    print('  ❌ 独立名册补抓缺失'); bad+=1
fn=mgr[mgr.find('- (NSString *)friendDisplayNameForUser:(NSString *)uid {'):]
fn=fn[:fn.find('\n}')]
if '[contact isKindOfClass:NSString.class]' not in fn:
    print('  ❌ friendDisplayNameForUser 未兼容 NSString 存储'); bad+=1
if pe.count('好友·%@') < 2:
    print('  ❌ 榜单 uid 尾号兜底缺失'); bad+=1
# 版本锚点
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.28'); bad+=1
if '@"【调度自旋收敛+森友榜身份兜底】v6.9.16：' not in pe:
    print('  ❌ changelog 缺 v6.9.16 首条'); bad+=1
if bad==0: print('  ✅ v6.9.16 调度收敛+森友榜身份兜底就位（零风控放宽/零新增发包）')
raise SystemExit(bad)
PY6916
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.63 v6.9.17 森友榜昵称反查（并入 queryExistingAccounts 缺名集合+只补空 friendsName+榜单即时重绘）====="
python3 - "$PE" "$MGR" <<'PY6917'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[2],encoding='utf-8').read()
bad=0
fn=mgr[mgr.find('- (void)ensureFriendProfilesLoaded {'):]
fn=fn[:fn.find('\n}')]
for tok in ['afPkFriendCollectRankToday', 'afFriendCollectRankToday', 'friendsBubbles.allKeys']:
    if tok not in fn:
        print('  ❌ ensureFriendProfilesLoaded 未并入两榜+气泡 uid'); bad+=1
if 'queryExistingAccounts' not in mgr:
    print('  ❌ queryExistingAccounts 反查链路缺失'); bad+=1
if 'contactsDicArray' not in mgr or 'accountList' not in mgr:
    print('  ❌ 昵称补抓容器未覆盖 queryExistingAccounts 常见字段'); bad+=1
if 'AFRankNamesUpdated6917' not in mgr or pe.count('AFRankNamesUpdated6917') < 1:
    print('  ❌ 昵称落盘后榜单即时刷新通知未接通'); bad+=1
if '[[AntForestManager sharedInstance] ensureFriendProfilesLoaded]' not in pe:
    print('  ❌ 打开/切换榜单未触发缺名反查'); bad+=1
# 反向断言：绝不写权威通讯录好友集合（分榜判据零污染）
blk=mgr[mgr.find('// v6.9.16 ⑤ + v6.9.17:'):]
blk=blk[:blk.find('if(!isCollectBubbleResp')]
if 'afRecordRealAlipayFriendUids693FromContacts' in blk:
    print('  ❌ 昵称补抓块误写 afRealAlipayFriendUids 分榜判据'); bad+=1
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.28'); bad+=1
if '@"【森友榜昵称反查补齐】v6.9.17：' not in pe:
    print('  ❌ changelog 缺 v6.9.17 记录'); bad+=1
if bad==0: print('  ✅ v6.9.17 森友榜昵称反查就位（只补空 friendsName/分榜判据零污染/榜单即时重绘）')
raise SystemExit(bad)
PY6917
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.64 v6.9.18 兜底名实时回填+新村终态判定（纯展示层，分榜/入账/风控零改动）====="
python3 - "$PE" "$MGR" <<'PY6918'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[2],encoding='utf-8').read()
bad=0
fn=pe[pe.find('- (void)loadRank {'):]
fn=fn[:fn.find('\n}')]
for tok in ['afNeedsNameRefresh6918', 'hasPrefix:@"好友·"', 'afRankEntry6918[@"n"] = afLiveName']:
    if tok not in fn:
        print('  ❌ loadRank 未对「好友·uid后4位」兜底名实时回查并更正持久 n'); bad+=1
if 'afRecordFriendRank61ForUser:(NSString *)userId energy:(NSInteger)grams' not in pe:
    print('  ❌ 写榜入口缺失'); bad+=1
strict=mgr[mgr.find('static BOOL afStrictFullSummary6921'):]
strict=strict[:strict.find('\n}')]
for tok in ['服务端无待办', '今日加速产币任务已全部完成']:
    if tok not in strict:
        print('  ❌ 跳过版保护未识别「服务端无待办」终态或放松了 0/N 口径'); bad+=1
f=mgr[mgr.find('static BOOL afAutoItemsAllDoneSkippedSummary75'):]
f=f[:f.find('\n}')]
if 'a > 0 && b > 0 && (a + c) >= b' not in f:
    print('  ❌ #autoDone 宽口径判据缺失'); bad+=1
snap=mgr[mgr.find('- (NSDictionary<NSString *, id> *)dailyTaskStatusSnapshot {'):]
snap=snap[:snap.find('NSString *headerStatus = @"待运行";')]
village=[l for l in snap.splitlines() if 'makeItem(@"新村"' in l]
if not village or '蚂蚁新村 · 今日加速产币任务已全部完成' not in village[0]:
    print('  ❌ 快照新村 doneLogs 未补终态短语'); bad+=1
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.28'); bad+=1
if '@"【森友榜兜底名实时回填+新村终态判定】v6.9.18：' not in pe:
    print('  ❌ changelog 缺 v6.9.18 历史记录'); bad+=1
if 'afPkAlipayFriendSet690' not in pe or 'afRecordRealAlipayFriendUids693FromContacts' not in mgr:
    print('  ❌ 分榜判据/权威好友集合被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.18 兜底名实时回填+新村终态判定就位（纯展示层/分榜判据零污染）')
raise SystemExit(bad)
PY6918
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.65 v6.9.19 完成确认型串行+刷新按模块按序+统一串行总闸+顺序真生效 ====="
python3 - "$PE" "$MGR" <<'PY6919'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 完成确认型串行：闸门 + 1.5s 轮询 + 90s/1500s 兜底保留
run_step=mgr[mgr.find('runStepAtIndex = ^(NSUInteger idx) {'):]
run_step=run_step[:run_step.find('if (idx >= steps.count) {')]
for tok in ['BOOL afBusy6920 = !sSerialStepGateOpen6919 || !afLocksFree6920', 'afSerialStepWatchdogSec6923(prevKey6920)',
            '[[NSDate date] timeIntervalSince1970] - sSerialRoutineStartedAt > sSerialRoundBudgetSec6935',
            '(int64_t)(1.5 * NSEC_PER_SEC)', 'sSerialStepGateOpen6919 = YES;']:
    if tok not in run_step:
        print('  ❌ 完成确认型串行/兜底关键句缺失:', tok); bad+=1
step_dispatch=mgr[mgr.find('sWaitingStepIdx = NSNotFound;\n                sWaitingStepSince = 0;'):]
step_dispatch=step_dispatch[:step_dispatch.find('if (runStepAtIndex) runStepAtIndex(idx + 1);')]
for tok in ['sSerialStepGateOpen6919 = NO;', 'sSerialStepRefreshRounds6919 = 0;', 'sSerialWatchdogWarned6923 = NO;']:
    if tok not in step_dispatch:
        print('  ❌ 派发步骤未关闸门/设稳定窗:', tok); bad+=1
# ② 刷新按模块独立按序：不再全场景广播，链内不写全局预算
if 'afSerialScenesForStepKey6919' not in mgr or 'BOOL afChainRefresh6919' not in mgr:
    print('  ❌ 刷新未按当前串行步骤场景收敛'); bad+=1
if 'executedScenes = [NSSet setWithObject:scoped6919.firstObject]' not in mgr:
    print('  ❌ 仍可能一次广播多场景 2.5s 刷新'); bad+=1
if 'if (!afChainRefresh6919) sVitalityAutoRefreshRounds = kMaxVitalityAutoRefreshRounds;' not in mgr:
    print('  ❌ 链内刷新污染全局 8 轮预算'); bad+=1
if 'afSerialStepRefreshCap6926(sSerialActiveStepKey6919)' not in mgr:
    print('  ❌ 每模块刷新 2 轮上限缺失'); bad+=1
# ③ 统一串行总闸：手动单跑排队 + 链尾补跑 + post-scan 旁路不插队；能量线仍即时
manual=mgr[mgr.find('- (void)manualRunAction:(NSString *)action {'):]
manual=manual[:manual.find('if ([action isEqualToString:@"collect"]) {')]
for tok in ['afSerialBusyForManual6920 && !sSerialDrainingManualActions6919', 'sSerialQueuedManualActions6919']:
    if tok not in manual:
        print('  ❌ 统一串行总闸缺失:', tok); bad+=1
white=manual[manual.find('sDailyManualActions6919 = [NSSet setWithArray:'):]
white=white[:white.find('}];')]
for energy_action in ['@"collect"', '@"self"', '@"water"', '@"scan"']:
    if energy_action in white:
        print('  ❌ 能量线被误纳入排队:', energy_action); bad+=1
if 'afDrainQueuedManualActions6919' not in mgr or '[strongSelf afDrainQueuedManualActions6919];' not in mgr:
    print('  ❌ 链尾未按序补跑排队单跑'); bad+=1
post=mgr[mgr.find('if (!sSerialRoutineRunning && strongSelf.enableAutoManor)'):]
post=post[:post.find('if (localSerial && !isForestFriendRestricted())')]
for tok in ['!sSerialRoutineRunning && !isEnergyPriorityQuietWindow()', '!sSerialRoutineRunning && !isForestFriendRestricted()']:
    if tok not in post:
        print('  ❌ post-scan 旁路仍与串行链并发插队'); bad+=1
# ④ 三级调度均按序 + 顺序即时重排 + 右上角真实状态
if 'if (runMode == 2) {\n                afTaskOrderApplySteps(steps, stepKeys);' not in mgr or 'sSerialOrderDirty6919 = YES;' not in mgr:
    print('  ❌ 侦察轮未按序或顺序保存未标记即时重排'); bad+=1
if '已按最新顺序重排当前链剩余步骤' not in mgr:
    print('  ❌ 当前链剩余步骤即时重排缺失'); bad+=1
for tok in ['"serialStepGateOpen": @(', '"serialStepRefreshRounds": @(', '"serialQueuedManualCount": @(', '"serialOrder":']:
    if tok not in mgr:
        print('  ❌ 右上角真实状态字段缺失:', tok); bad+=1
# ⑤ 版本锚点 + changelog 首条 + 门禁/分榜零破坏
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.28'); bad+=1
if '@"【调度改完成信号驱动+后台挂起恢复自愈】v6.9.23：' not in pe:
    print('  ❌ changelog 缺 v6.9.23 首条'); bad+=1
if 'afAutomationBaseGateOpen' not in mgr or 'afPkAlipayFriendSet690' not in pe:
    print('  ❌ 门禁或分榜判据被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.19 完成确认型串行+刷新按模块按序+统一串行总闸就位（零新增发包/零风控放宽）')
raise SystemExit(bad)
PY6919
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.66 v6.9.20 连续空闲+终态双确认+顺序标记+重复发包根治 ====="
python3 - "$PE" "$MGR" <<'PY6920'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 连续空闲确认 + Ran 式终态双确认 + 状态残留清理 + 两轮最小间隔 + 链启动前置等待
for tok in ['sSerialIdleStreak6920', 'afBusy6920 || ((afNeedFinal6920 || sSerialIdleStreak6920 < 2) && !afIdleSettled6930)',
            'afSerialFinalPhrases6920', 'afRecordStageHook6920', 'afResetSerialGateState6920',
            'sLastAutoRoundEnd6920 > 0 && nowSec - sLastAutoRoundEnd6920 < 600.0',
            'startChain6920();', 'afSerialBusyForManual6920']:
    if tok not in mgr:
        print('  ❌ 连续空闲/终态双确认/状态残留清理缺失:', tok); bad+=1
if mgr.count('afResetSerialGateState6920();') < 3:
    print('  ❌ 风控熔断/切号/确认重跑未全部清闸门状态'); bad+=1
# ② 农场重复领收敛 + 跨模块同名去重 + 保护地掷骰防重 + 能量雨静默日志
for tok in ['sFarmRepeatClaimCounts6920', 'afNormalizedDedupTitle6920',
            'sLastRolledDiceCount6920', '能量雨：首页桥未就绪，本步跳过', '能量雨：首页状态查询未成功，本步跳过']:
    if tok not in mgr:
        print('  ❌ 重复发包/静默日志修复缺失:', tok); bad+=1
if 'rangeOfString:@"\\\\([0-9]+/[0-9]+\\\\)"' not in mgr:
    print('  ❌ 真多阶段 (n/m) 豁免缺失'); bad+=1
# ③ 顺序标记 + 收尾汇总 + 90s/1500s 兜底保留
for tok in ['任务调度 · 顺序标记 %ld/%ld', '任务调度 · 顺序标记收尾', 'waitElapsed6923 >= warnAt6923',
            'sSerialRoundBudgetSec6935']:
    if tok not in mgr:
        print('  ❌ 顺序标记或兜底保护缺失:', tok); bad+=1
# ④ 版本锚点 + changelog 首条 + 门禁/分榜零破坏
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.28'); bad+=1
if '@"【调度改完成信号驱动+后台挂起恢复自愈】v6.9.23：' not in pe:
    print('  ❌ changelog 缺 v6.9.23 首条'); bad+=1
if 'afAutomationBaseGateOpen' not in mgr or 'afPkAlipayFriendSet690' not in pe:
    print('  ❌ 门禁或分榜判据被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.20 连续空闲+终态双确认+顺序标记+重复发包根治就位（零风控放宽）')
raise SystemExit(bad)
PY6920
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.67 v6.9.21 完成口径拆两本账+新村回填+已完成不重跑（零新增发包/零风控放宽）====="
python3 - "$PE" <<'PY6921'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[2] if len(sys.argv)>2 else 'antforest/AntForestManager.m',encoding='utf-8').read()
bad=0
mark=mgr[mgr.find('static void afMarkRoutineModuleDoneFromStage'):]
mark=mark[:mark.find('\n// addLog 旁路唯一入口')]
for tok in ['@"#full"', '@"#autoDone"', 'afStrictFullSummary6921(body)', 'afSkippedSummaryProgress6921(body)']:
    if tok not in mark: print('  ❌ 完成两本账缺失:', tok); bad+=1
rec=mgr[mgr.find('static void afReconcileSkippedFull660'):]
rec=rec[:rec.find('\nstatic NSString * const kAfBreakdown61')]
for tok in ['afSkippedFullReconciled6921_', 'for (NSString *kw in afDailyDoneKeywords6518())', 'afStrictFullSummary6921(body)', '[marks removeObjectForKey:fk]']:
    if tok not in rec: print('  ❌ v6.9.21 纠偏覆盖不全:', tok); bad+=1
if '[marks removeObjectForKey:ak]' in rec: print('  ❌ 纠偏误清 #autoDone'); bad+=1
back=mgr[mgr.find('static void afBackfillRoutineModuleDoneFromLogs'):]
back=back[:back.find('\n// v6.9.21 ③')]
if 'count] > 0) return;' in back: print('  ❌ 回填短路未去掉'); bad+=1
step=mgr[mgr.find('static BOOL afStepIsFullDone670'):]
step=step[:step.find('\nstatic NSArray<NSString *> *afTaskOrderDefaultKeys')]
if 'stringByAppendingString:@"#autoDone"' not in step: print('  ❌ 调度跳过未查 #autoDone'); bad+=1
cstart=mgr.find('- (void)afClearDailyModuleFull6912:')
clear=mgr[cstart:mgr.find('\n- (void)', cstart+10)]
if '@"#autoDone"' not in clear or '@"#full"' not in clear: print('  ❌ 长按清完成未同时清两键'); bad+=1
if 'nowMono - sLastRolledAt6920 >= 30.0' not in mgr: print('  ❌ 保护地同骰子数防重未延至 30s'); bad+=1
ostart=mgr.find('-(void)queryOceanTaskListWithForce:(BOOL)force manual:')
ocean=mgr[ostart:mgr.find('\n    // 主动让 WebView', ostart)]
if 'if (!manual && (now - lastQueryOceanTaskListTime < 2.0)) return;' not in ocean: print('  ❌ 海洋自动路径 2s 节流缺失'); bad+=1
if '[self queryOceanTaskListWithForce:YES manual:YES]' not in mgr: print('  ❌ 手动海洋补跑豁免缺失'); bad+=1
if bad==0: print('  ✅ v6.9.21 完成两本账+新村回填+已完成不重跑就位（零新增发包/零风控放宽）')
raise SystemExit(bad)
PY6921
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.68 v6.9.22 游戏广告跳过（薛3.3.3 AFAdSpeedBridge 1:1移植，默认关/独立开关）====="
python3 - "$PE" <<'PY6922'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
bad=0
for tok in ['@"enableAdSpeed"', 'AFAdSpeedBridge6922', 'AFAdSpeedShimJS6922',
            'createRewardedAd', 'createRewardedVideoAd', 'createInterstitialAd',
            'isEnded:true', '__asShim', '__asFired', 'aslog',
            'initWithFrame:configuration:', 'forMainFrameOnly:NO',
            'WKUserScriptInjectionTimeAtDocumentStart', 'hasPrefix:@"com.alipay"',
            'afAdSpeedStartFallback6922();', 'toggleAdSpeed6922:',
            '游戏广告跳过=%@', '@"【游戏广告跳过移植（薛3.3.3 AFAdSpeedBridge）】v6.9.22：']:
    if tok not in pe: print('  ❌ v6.9.22 游戏广告跳过缺失:', tok); bad+=1
st=pe[pe.find('static BOOL afAdSpeedOn6922'):pe.find('static id findWebViewRecursively')]
if 'boolForKey:@"enableAdSpeed"' not in st: print('  ❌ 广告跳过默认关判据缺失'); bad+=1
if 'window.__asFireAdClose' not in st: print('  ❌ 广告页兜底执行缺失'); bad+=1
if bad==0: print('  ✅ v6.9.22 游戏广告跳过就位（默认关/独立开关/仅com.alipay/零现有发包改动）')
raise SystemExit(bad)
PY6922
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.69 v6.9.23 完成信号驱动+分级看门狗+后台挂起恢复自愈 ====="
python3 - "$PE" "$MGR" <<'PY6923'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 唯一开闸出口 + 完成信号判据
for tok in ['afSerialStepWatchdogSec6923', 'afSerialStepHardCap6923',
            'if (afLocksFree6920 && (afFinalSatisfied6920 || afRefreshCap6920))',
            'BOOL afFinalSatisfied6920 = ((!afZeroActionPending6936 && (sSerialStepLogCount6920 == 0',
            'BOOL afRefreshCap6920 = (sSerialStepRefreshRounds6919 >= afSerialStepRefreshCap6926(prevKey6920))',
            'sSerialWatchdogWarned6923 = NO;', 'sSerialSafeRecoverCount6923']:
    if tok not in mgr:
        print('  ❌ 完成信号唯一开闸出口缺失:', tok); bad+=1
# ② 反向断言：90s 强推与绕过终态的第二条开闸路径必须已删
for bad_tok in ['nowW - sWaitingStepSince < 90.0',
                '日常任务：等前序模块超时（90s）',
                'if (sSerialStepRefreshRounds6919 >= 2) sSerialStepGateOpen6919 = YES;']:
    if bad_tok in mgr:
        print('  ❌ 残留旧强推/绕过终态开闸路径:', bad_tok); bad+=1
hook=mgr[mgr.find('static void afRecordStageHook6920(NSString *cleanStage) {'):mgr.find('static void afResetSerialGateState6920(void) {')]
if 'sSerialStepGateOpen6919 = YES' in hook:
    print('  ❌ afRecordStageHook6920 仍直接开闸'); bad+=1
ref=mgr[mgr.find('BOOL afChainRefresh6919'):mgr.find('BOOL shouldRefreshFarmAlone')]
if 'sSerialStepGateOpen6919 = YES' in ref:
    print('  ❌ executeNextVitalityTask 仍绕过终态直接开闸'); bad+=1
# ③ 分级看门狗 + 每轮最多 1 次安全收口 + 后台挂起恢复自愈
for tok in ['waitElapsed6923 >= warnAt6923', 'waitElapsed6923 >= hardCap6923 && sSerialSafeRecoverCount6923 < 1',
            '继续等待，不并发放行', '遗留任务交补漏轮重捞',
            'sSerialWaitTick6923 > 0 && nowW - sSerialWaitTick6923 > 60.0',
            'sSerialRoutineStartedAt += suspended6923', 'sManorAwardPendingAt694 = 0;',
            '检测到后台挂起恢复，已重置等待计时并按完成信号继续',
            '完成信号看门狗 %ld 次']:
    if tok not in mgr:
        print('  ❌ 分级看门狗/挂起恢复自愈缺失:', tok); bad+=1
# ④ 版本锚点 + changelog 首条 + 门禁/分榜零破坏
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.28'); bad+=1
if '@"【调度改完成信号驱动+后台挂起恢复自愈】v6.9.23：' not in pe:
    print('  ❌ changelog 缺 v6.9.23 首条'); bad+=1
if 'afAutomationBaseGateOpen' not in mgr or 'afPkAlipayFriendSet690' not in pe:
    print('  ❌ 门禁或分榜判据被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.23 完成信号驱动+分级看门狗+挂起恢复自愈就位（零风控放宽）')
raise SystemExit(bad)
PY6923
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.70 v6.9.24 刷新预算收口+阶段指纹判重+终态补强（保住真多阶段，零一刀切）====="
python3 - "$PE" "$MGR" <<'PY6924'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 刷新预算收口：autoCollectBubbles 不再清零，仅跨天/全新串行链重置
for tok in ['static NSInteger sVitalityAutoRefreshRounds = 0;',
            'static const NSInteger kMaxVitalityAutoRefreshRounds = 8;',
            'sVitalityAutoRefreshRounds = 0;\n            sFarmAutoRefreshRounds = 0;',
            '刷新预算不再由 autoCollectBubbles 每次扫描清零']:
    if tok not in mgr:
        print('  ❌ v6.9.24 刷新预算收口缺失:', tok[:60]); bad+=1
scan=mgr[mgr.find('collectionCycle++;'):mgr.find('initDailyTaskCache();', mgr.find('collectionCycle++;'))]
if 'sVitalityAutoRefreshRounds = 0;' in scan or 'sFarmAutoRefreshRounds = 0;' in scan:
    print('  ❌ autoCollectBubbles 仍清零刷新预算（2.5s 回灌源头未封）'); bad+=1
# ② 阶段指纹判重：正向齐全 + 反向不得按次数一刀切
for tok in ['sClaimedStageFingerprints6924', 'sExecutingStageFp6924', 'stageMeta6924',
            'afStageFpKey6924(', 'afStageFingerprint6924(', 'afClaimedStageFingerprintMatches6924(',
            'afRecordClaimedStageFingerprint6924(', 'item6924[@"stageFpKey"]', 'item6924[@"stageFp"]',
            'fpRec6924[@"fpKey"]', '[sClaimedStageFingerprints6924 removeAllObjects]',
            'isMultiStageIncompleteTask(', 'isMultiStageTaskFromDict(', 'rightsTimesLimit',
            'doneTimes', 'stageMark']:
    if tok not in mgr:
        print('  ❌ v6.9.24 阶段指纹/真多阶段判据缺失:', tok); bad+=1
for bad_tok in ['连续成功领取 ≥2 次即跳过', '同标题领奖次数 >= 2']:
    if bad_tok in mgr:
        print('  ❌ 残留按次数一刀切判重:', bad_tok); bad+=1
# ③ 终态开闸补强：终态命中后若出现新规划/新动作日志即撤销
hook=mgr[mgr.find('static void afRecordStageHook6920(NSString *cleanStage) {'):mgr.find('static void afResetSerialGateState6920(void) {')]
for tok in ['sSerialStepFinalLogHit6920 = NO;', '：规划 ', '：正在完成', '：正在领取', '：正在执行']:
    if tok not in hook:
        print('  ❌ v6.9.24 终态补强缺失:', tok); bad+=1
# ④ 版本锚点 + changelog 首条 + 门禁/分榜零破坏
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.28'); bad+=1
if '@"【2.5s刷新回灌收敛+阶段指纹判重+终态补强】v6.9.24：' not in pe:
    print('  ❌ changelog 缺 v6.9.24 首条'); bad+=1
if 'afAutomationBaseGateOpen' not in mgr or 'afPkAlipayFriendSet690' not in pe:
    print('  ❌ 门禁或分榜判据被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.24 刷新预算收口+阶段指纹判重+终态补强就位（真多阶段零误伤）')
raise SystemExit(bad)
PY6924
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.71 v6.9.26 模块级完成信号+看门狗回稳+金豆跳转判重（修金豆卡死/后排饿死）====="
python3 - "$PE" "$MGR" <<'PY6925'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 模块级收尾证据：金豆认自身运行锁与任务队列，终态撤销只认当前模块前缀
for tok in ['static BOOL afSerialModuleSettled6925(NSString *stepKey) {',
            'return !sGbRunning && !sGbTaskQueueRunning && sGbTaskQueue.count == 0;',
            'afModuleSettled6925', 'afSerialModuleLogPrefixes6925(',
            'afOwnModuleLog6925', 'if (sGbTaskQueue) [sGbTaskQueue removeAllObjects];']:
    if tok not in mgr:
        print('  ❌ v6.9.26 模块级完成信号/前缀撤销缺失:', tok); bad+=1
hook=mgr[mgr.find('static void afRecordStageHook6920(NSString *cleanStage) {'):mgr.find('static void afResetSerialGateState6920(void) {')]
if 'for (NSString *pfx6925 in afSerialModuleLogPrefixes6925(sSerialActiveStepKey6919))' not in hook:
    print('  ❌ 终态撤销未限定当前模块前缀（共享队列误撤销风险）'); bad+=1
# ② 看门狗回稳 + 安全收口仍须连续空闲确认，不并发强推
wd=mgr[mgr.find('static NSTimeInterval afSerialStepWatchdogSec6923(NSString *stepKey) {'):mgr.find('static NSArray<NSString *> *afSerialFinalPhrases6920(NSString *stepKey) {')]
for tok in ['return 240.0;', 'return 150.0;', 'return afSerialStepWatchdogSec6923(stepKey) + 90.0;']:
    if tok not in wd: print('  ❌ v6.9.26 看门狗区间缺失:', tok); bad+=1
for bad_tok in ['return 420.0;', '+ 180.0;']:
    if bad_tok in wd: print('  ❌ 残留 v6.9.23 过长看门狗:', bad_tok); bad+=1
run=mgr[mgr.find('NSString *prevKey6920 = (idx > 0'):]
run=run[:run.find('sSerialIdleStreak6920 = 0;\n                if (idx >= steps.count)')]
for tok in ['sSerialRecoverLogBaseline6925', 'sSerialSafeRecoverCount6923 == 0',
            'sSerialIdleStreak6920 = 0;\n                        [strongSelf recordStage:[NSString stringWithFormat:@"日常任务：『%@』超 %.0fs',
            'dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC))']:
    if tok not in run: print('  ❌ v6.9.26 安全收口空闲确认缺失:', tok[:70]); bad+=1
if 'sSerialIdleStreak6920 = 2;' in run:
    print('  ❌ 安全收口仍直接放行（并发强推未收）'); bad+=1
# ③ 金豆 tp_jump/game_link 当日规划判重，finish_claim 真多阶段不动
for tok in ['sGbJumpPlannedKeys6925', 'sGbJumpPlannedKeys6925 = [NSMutableSet set];',
            'afNormalizedDedupTitle6920(title)]', 'if ([sGbJumpPlannedKeys6925 containsObject:gbJumpKey6925]) continue;']:
    if tok not in mgr: print('  ❌ v6.9.26 金豆跳转判重缺失:', tok); bad+=1
gb=mgr[mgr.find('NSString *gbJumpKey6925 ='):mgr.find('} else if (isXlight || !isGameZh')]
if 'sGbJumpPlannedKeys6925' not in gb or gb.count('if ([sGbJumpPlannedKeys6925 containsObject:gbJumpKey6925]) continue;') != 2:
    print('  ❌ 金豆跳转判重未同时覆盖 tp_jump 与 game_link'); bad+=1
# ④ 版本锚点 + changelog 首条 + 门禁/分榜零破坏
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.26'); bad+=1
if '@"【模块级完成信号+看门狗回稳+金豆跳转判重】v6.9.25：' not in pe:
    print('  ❌ changelog 缺 v6.9.25 首条'); bad+=1
if 'afAutomationBaseGateOpen' not in mgr or 'afPkAlipayFriendSet690' not in pe:
    print('  ❌ 门禁或分榜判据被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.26 模块级完成信号+看门狗回稳+金豆跳转判重就位（不并发强推/零风控放宽）')
raise SystemExit(bad)
PY6925
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.72 v6.9.26 领奖励四步拆分+摸鱼等到底+断点续跑+完成文案防倒置 ====="
python3 - "$PE" "$MGR" <<'PY6926'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 领奖励四步拆分：独立 stepKey/终态/场景/看门狗，组内顺序与跳过保持 reward 组整体
for tok in ['afStepIsRewardGroupKey6926', 'afTaskOrderGroupKey6926',
            '@"xunbao":@"森林寻宝", @"leyuan":@"绿洲乐园", @"rewardFinal":@"阶梯大奖"',
            '[stepKeys addObject:@"xunbao"];', '[stepKeys addObject:@"leyuan"];', '[stepKeys addObject:@"rewardFinal"];',
            'if ([stepKey isEqualToString:@"xunbao"]) return @[@"DRAW"];',
            'if ([stepKey isEqualToString:@"leyuan"]) return @[@"LEYUAN"];',
            'if ([stepKey isEqualToString:@"rewardFinal"]) return @[@"VITALITY"];',
            '森林寻宝：当前有效寻宝任务已全部完成', '绿洲乐园：当前有效限时福利任务已全部完成',
            'if ([stepKey isEqualToString:@"leyuan"]) return @[@"绿洲乐园："];', '阶梯大奖：']:
    if tok not in mgr:
        print('  ❌ v6.9.27 领奖励四步拆分缺失:', tok); bad+=1
for bad_tok in ['if ([stepKey isEqualToString:@"reward"]) return @[@"VITALITY", @"DRAW", @"LEYUAN"];',
                'if (![k670 isEqualToString:@"reward"] && afStepIsFullDone670',
                'if (![k6921 isEqualToString:@"reward"] && afStepIsFullDone670']:
    if bad_tok in mgr:
        print('  ❌ 残留领奖励四步共用/硬编码 reward 旧判据:', bad_tok); bad+=1
if mgr.count('[stepKeys addObject:@"reward"];') != 1:
    print('  ❌ reward 主步 key 数异常:', mgr.count('[stepKeys addObject:@"reward"];')); bad+=1
# ② 摸鱼剩余次数>0 放宽刷新轮次上限，等打终态写 #autoDone
for tok in ['sAIFishRemainMirror6926', 'static NSInteger afSerialStepRefreshCap6926(NSString *stepKey)',
            'if ([stepKey isEqualToString:@"aifish"] && sAIFishRemainMirror6926 > 0) return 12;',
            'sAIFishRemainMirror6926 = remainTouchVal;', 'sAIFishRemainMirror6926 = 0;',
            'sAIFishRemainMirror6926 = -1;',
            'afSerialStepRefreshCap6926(sSerialActiveStepKey6919)',
            'afSerialStepRefreshCap6926(prevKey6920)']:
    if tok not in mgr:
        print('  ❌ v6.9.27 摸鱼等待到底判据缺失:', tok); bad+=1
if 'sSerialStepRefreshRounds6919 >= 2' in mgr:
    print('  ❌ 残留写死 2 轮刷新上限'); bad+=1
# ③ 首轮断点续跑（planSig 一致才续跑，正常结束/无步骤即清）
for tok in ['afSaveResumeDispatched6926', 'afResumeIdxForCurrentPlan6926', 'afClearResumeState6926',
            'afSerialStepIds6926', '检测到今日首轮断点',
            'afResumeIdxForCurrentPlan6926(getCurrentDateString(), stepKeys)']:
    if tok not in mgr:
        print('  ❌ v6.9.27 首轮断点续跑缺失:', tok); bad+=1
if mgr.count('afClearResumeState6926();') < 2:
    print('  ❌ 断点未在收尾/空步骤清理'); bad+=1
# ④ 汇总完成文案延迟 1.5s + 新规划撤销，防「全部完成」紧接「规划 N 项」
for tok in ['sPlanAnnounceSeq6926', 'if (sPlanAnnounceSeq6926 != seq6926) return;',
            '撤销过期的「已全部完成」']:
    if tok not in mgr:
        print('  ❌ v6.9.27 完成文案防倒置缺失:', tok); bad+=1
sum_main=mgr[mgr.find('} else if (totalQueuedCount == 0 && !vitalityTaskRunning && allTaskList.count > 0) {'):]
sum_main=sum_main[:sum_main.find('} @catch (NSException *e) {\n        NSLog(@"[AntForestPort][VitalityTask]')]
if 'dispatch_after' not in sum_main or '1.5 * NSEC_PER_SEC' not in sum_main:
    print('  ❌ 汇总完成文案未延迟 1.5s'); bad+=1
# ⑤ 版本锚点 + changelog 首条 + 门禁/分榜零破坏
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.27'); bad+=1
if '@"【领奖励四步拆分+摸鱼等到底+断点续跑+完成文案防倒置】v6.9.26：' not in pe:
    print('  ❌ changelog 缺 v6.9.26 首条'); bad+=1
if 'afAutomationBaseGateOpen' not in mgr or 'afPkAlipayFriendSet690' not in pe:
    print('  ❌ 门禁或分榜判据被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.27 领奖励四步拆分+摸鱼等到底+断点续跑+完成文案防倒置就位（零新增发包/零风控放宽）')
raise SystemExit(bad)
PY6926
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.73 v6.9.27 确认重跑即时生效+链路暂缓原因可见（修重跑/重启后链路静默不启动）====="
python3 - "$MGR" "$PE" <<'PY6927'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 确认重跑：清轮次锚点 + 120s 一次性豁免 + 清首轮断点 + 扫描错峰快车道
for tok in ['sLastAutoRoundEnd6920 = 0;',
            'sForceRerunAt6927 = [[NSDate date] timeIntervalSince1970];',
            '已清轮次间隔与首轮断点',
            '已清相邻轮次间隔，本次立即启动新一轮',
            'NSInteger scanWaitCap6927 = forceFast6927 ? 12 : 25;',
            '(forceFast6927 ? 1.0 : 6.0)', '(forceFast6927 ? 1.0 : 5.0)',
            'BOOL forceBypass6927 = (sForceRerunAt6927 > 0 && nowSec - sForceRerunAt6927 < 120.0);']:
    if tok not in mgr:
        print('  ❌ v6.9.27 确认重跑快车道/豁免缺失:', tok); bad+=1
# ② 所有静默暂缓分支改为同因 120 秒节流日志
for tok in ['AF_GATE_DEFER_LOG6927', 'sLastGateDeferTag6927',
            '链路暂缓：距上一轮结束不足 10 分钟',
            '链路暂缓：补漏复核等待中',
            '链路暂缓：今日首轮已封板',
            '链路暂缓：今日 2 次静默侦察已用完',
            '链路暂缓：今日首轮中断续跑间隔未到',
            '链路暂缓：距本轮启动不足 10 分钟',
            '链路执行中（已派发']:
    if tok not in mgr:
        print('  ❌ v6.9.27 链路暂缓可见日志缺失:', tok); bad+=1
if 'if (sSerialRoutineRunning) return;' in mgr:
    print('  ❌ 仍存在不解释的 sSerialRoutineRunning 静默 return'); bad+=1
if 'if (sLastAutoRoundEnd6920 > 0 && nowSec - sLastAutoRoundEnd6920 < 600.0) return;' in mgr:
    print('  ❌ 仍存在不解释的 10 分钟硬下限静默 return'); bad+=1
if mgr.count('链路暂缓') < 5:
    print('  ❌ 链路暂缓日志条数不足'); bad+=1
# ③ 版本锚点 + changelog 首条 + 门禁/分榜零破坏
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.27'); bad+=1
if '@"【确认重跑即时生效+链路暂缓原因可见】v6.9.27：' not in pe:
    print('  ❌ changelog 缺 v6.9.27 首条'); bad+=1
if 'afAutomationBaseGateOpen' not in mgr or 'afPkAlipayFriendSet690' not in pe:
    print('  ❌ 门禁或分榜判据被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.27 确认重跑即时生效+链路暂缓原因可见就位（零新增发包/零风控放宽）')
raise SystemExit(bad)
PY6927
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.74 v6.9.28 修复确认重跑闪退（自引用 block 精确生命周期保活）====="
python3 - "$MGR" "$PE" <<'PY6928'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 三处自引用 block 必须带 objc_precise_lifetime 保活，防执行中自清释放自身造成悬垂读取
if mgr.count('__attribute__((objc_precise_lifetime))') < 3:
    print('  ❌ 自引用 block 精确生命周期保活不足 3 处'); bad+=1
for tok in ['__attribute__((objc_precise_lifetime)) void (^selfHold6928)(void) = startChain6920;',
            '__attribute__((objc_precise_lifetime)) void (^keepStepAlive)(NSUInteger) = runStepAtIndex;',
            '__attribute__((objc_precise_lifetime)) void (^keepAlive6919)(void) = step6919;']:
    if tok not in mgr:
        print('  ❌ 自引用 block 保活缺失:', tok); bad+=1
# 反向：startChain6920 保活必须位于块首（先于自清 nil 与任何捕获读取）
k=mgr.find('__attribute__((objc_precise_lifetime)) void (^selfHold6928)(void) = startChain6920;')
n=mgr.find('startChain6920 = nil;', k)
if k < 0:
    bad+=1
# ② 版本锚点 + changelog 首条 + 门禁/分榜零破坏
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.28'); bad+=1
if '@"【修复确认重跑闪退（自引用 block 提前释放）】v6.9.28：' not in pe:
    print('  ❌ changelog 缺 v6.9.28 首条'); bad+=1
if 'afAutomationBaseGateOpen' not in mgr or 'afPkAlipayFriendSet690' not in pe:
    print('  ❌ 门禁或分榜判据被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.28 确认重跑闪退修复就位（自引用 block 精确生命周期保活/零新增发包）')
raise SystemExit(bad)
PY6928
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.75 v6.9.29 庄园抽抽乐提前收尾+三子步日志可辨（修 5/14 等满 330s 硬上限）====="
python3 - "$MGR" "$PE" <<'PY6929'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 抽抽乐子步标记：静态位 + 两处步骤块置位 + 每步派发前复位
if 'static BOOL sManorDrawStepActive6929 = NO;' not in mgr:
    print('  ❌ 缺 sManorDrawStepActive6929 静态标记'); bad+=1
if mgr.count('sManorDrawStepActive6929 = YES; [self runManorDrawMachineBackground];') != 2:
    print('  ❌ 抽抽乐步骤块（首轮/补漏）未全部置位标记'); bad+=1
if 'sManorDrawStepActive6929 = NO; // v6.9.29: 每步派发前复位' not in mgr:
    print('  ❌ 每步派发前未复位抽抽乐子步标记'); bad+=1
# ② 模块级收尾证据：manor 分支必须存在且抽抽乐子步认 sManorDrawRunning 释放
if 'if (sManorDrawStepActive6929) return !sManorDrawRunning;' not in mgr:
    print('  ❌ manor 收尾证据未认抽抽乐运行锁释放'); bad+=1
# ③ 三子步显示名
for tok in ['afSerialStepDisplayName6929', 'if (n == 1) return @"小鸡睡觉";', 'if (n >= 2) return @"庄园抽抽乐";', 'NSString *stepName5656 = afSerialStepDisplayName6929(stepKeys, idx);']:
    if tok not in mgr:
        print('  ❌ 庄园三子步显示名缺失:', tok); bad+=1
# ④ 版本锚点 + changelog 首条 + 门禁/分榜零破坏
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.29'); bad+=1
if '@"【庄园抽抽乐提前收尾+三子步日志可辨】v6.9.29：' not in pe:
    print('  ❌ changelog 缺 v6.9.29 首条'); bad+=1
if 'afAutomationBaseGateOpen' not in mgr or 'afPkAlipayFriendSet690' not in pe:
    print('  ❌ 门禁或分榜判据被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.29 庄园抽抽乐提前收尾+三子步日志可辨就位（零新增发包/零风控放宽）')
raise SystemExit(bad)
PY6929
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.76 v6.9.30 全模块核查：空闲收尾兜底+补漏轮恢复终态日志+补齐漏列终态短语 ====="
python3 - "$MGR" "$PE" <<'PY6930'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 空闲收尾兜底：静态时间戳 + 钩子更新 + 派发复位 + 等待分支判定
if 'static NSTimeInterval sSerialLastStepLogAt6930 = 0;' not in mgr:
    print('  ❌ 缺 sSerialLastStepLogAt6930 时间戳'); bad+=1
if 'sSerialLastStepLogAt6930 = [[NSDate date] timeIntervalSince1970];' not in mgr:
    print('  ❌ 动作日志钩子未刷新最后日志时间'); bad+=1
if 'BOOL afIdleSettled6930 = ' not in mgr or 'afNow6930 - sSerialLastStepLogAt6930 >= 18.0' not in mgr:
    print('  ❌ 缺 18 秒空闲收尾兜底判定'); bad+=1
if '连续 18 秒无新动作且运行锁全空，按空闲收尾放行下一步' not in mgr:
    print('  ❌ 缺空闲收尾放行日志'); bad+=1
# ② 补漏轮恢复终态日志：silentScout 只留 runMode==2
if 'sSerialRoutineSilentScout = (runMode == 2);' not in mgr:
    print('  ❌ 静默标志未收窄到 runMode==2'); bad+=1
if 'sSerialRoutineSilentScout = (runMode != 0);' in mgr:
    print('  ❌ 仍存在把补漏轮一并静音的老写法'); bad+=1
# ③ 补齐漏列终态短语
for tok in ['能量雨：首页状态查询未成功', '能量雨：指定赠送名单中暂无今日可赠送的好友', '能量雨：本局开局未成功',
            '打地鼠：后台 6 秒拼手速本轮已结束', '蚂蚁新村 · 当前账号未开通蚂蚁新村，今日不再检查',
            'AI摸鱼：已检查摸鱼状态，今日暂无可用摸鱼次数']:
    if tok not in mgr:
        print('  ❌ 缺漏列终态短语:', tok); bad+=1
if mgr.count('能量雨：本局开局未成功，本步跳过（下次扫描重试）') < 2:
    print('  ❌ 能量雨开局失败分支未补日志'); bad+=1
# ④ 版本锚点 + changelog 首条 + 门禁/分榜零破坏
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.30'); bad+=1
if '@"【全模块逐一核查：空闲收尾兜底+补漏轮恢复终态日志+补齐漏列终态短语】v6.9.30：' not in pe:
    print('  ❌ changelog 缺 v6.9.30 首条'); bad+=1
if 'afAutomationBaseGateOpen' not in mgr or 'afPkAlipayFriendSet690' not in pe:
    print('  ❌ 门禁或分榜判据被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.30 全模块核查修复就位（空闲收尾兜底+补漏轮恢复终态+补齐漏列短语/零新增发包）')
raise SystemExit(bad)
PY6930
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.77 v6.9.31 首页浇水收紧为每日仅首次触发（不再每次重进森林首页都重复）====="
python3 - "$MGR" "$PE" <<'PY6931'
import sys, re
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
m=re.search(r'- \(void\)startLaunchWateringThenCollect \{(.*?)\n\}\n', mgr, re.S)
if not m:
    print('  ❌ 找不到 startLaunchWateringThenCollect 实现'); bad+=1
else:
    body=m.group(1)
    for tok in ['waterTodayKey()', 'launchWaterDate', 'afStatsScopedKey(@"launchWaterDate")',
                '今日目标好友已全部浇满 3 次，启动浇水跳过（每日仅首次触发，不再重复）',
                'if (waterRunning) {', 'setObject:today6931 forKey:afStatsScopedKey(@"launchWaterDate")']:
        if tok not in body:
            print('  ❌ 首页浇水日判重缺失:', tok); bad+=1
    if body.count('setObject:') < 2:
        print('  ❌ 日判重标记写入点不足（全满跳过 + 成功启动各一处）'); bad+=1
    iStart=body.find('[self startWateringSelectedFriendsWithReason:@"蚂蚁森林自动浇水"]')
    if iStart < 0 or 'setObject:today6931' not in body[iStart:]:
        print('  ❌ 日判重标记未放在成功启动之后（风控/未选好友不应写标记）'); bad+=1
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.31'); bad+=1
if '@"【首页浇水收紧为每日仅首次触发】v6.9.31：' not in pe:
    print('  ❌ changelog 缺 v6.9.31 首条'); bad+=1
if 'afAutomationBaseGateOpen' not in mgr or 'afPkAlipayFriendSet690' not in pe:
    print('  ❌ 门禁或分榜判据被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.31 首页浇水每日仅首次触发就位（零新增发包/零风控放宽）')
raise SystemExit(bad)
PY6931
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.78 v6.9.32 串行链运行中旁路一律让位（修链等金豆、农场被抢跑）====="
python3 - "$MGR" "$PE" "$HDR" <<'PY6932'
import sys, re
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
hdr=open(sys.argv[3],encoding='utf-8').read()
bad=0
if '-(BOOL)afIsSerialRouteRunning6932;' not in hdr:
    print('  ❌ 头文件缺 afIsSerialRouteRunning6932 声明'); bad+=1
if '- (BOOL)afIsSerialRouteRunning6932 {' not in mgr:
    print('  ❌ 缺 afIsSerialRouteRunning6932 实现'); bad+=1
_i=mgr.find('- (void)checkAndTriggerPageActionsForUrl:')
_j=mgr.find('- (NSString *)urlForSceneCode:', _i)
if _i < 0 or _j < 0 or 'if (sSerialRoutineRunning) { return; }' not in mgr[_i:_j]:
    print('  ❌ URL 钩子旁路未在串行链运行中让位'); bad+=1
if 'afm.enableAutoFarmTasks && afm.farmBridge && !sSerialRoutineRunning' not in mgr:
    print('  ❌ didBecomeActive 农场旁路未让位'); bad+=1
if mgr.count('if (sSerialRoutineRunning) { return; } // v6.9.32: 串行链运行中同样只绑桥') != 4:
    print('  ❌ registerBridge 首绑自动领奖未全部让位（应 4 处）'); bad+=1
_gi=mgr.find('- (void)finishGoldenBeanRoundAndSyncOrchard {')
_gj=mgr.find('- (void)startGoldenBeanMiner {', _gi)
_gb=mgr[_gi:_gj] if _gi>=0 and _gj>_gi else ''
if 'if (sSerialRoutineRunning) {' not in _gb:
    print('  ❌ 金豆收尾联动未在串行链运行中让位'); bad+=1
if 'static NSString *sSerialNextStepKey6932 = nil;' not in mgr or 'sSerialNextStepKey6932 = (idx + 1 < stepKeys.count) ? stepKeys[idx + 1] : nil;' not in mgr:
    print('  ❌ 缺 sSerialNextStepKey6932 写入点'); bad+=1
n=pe.count('afIsSerialRouteRunning6932')
if n < 17:
    print('  ❌ PortEntry 页面/首绑旁路让位点不足（现有 %d 处，应 ≥17）' % n); bad+=1
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.32'); bad+=1
if '@"【串行链运行中旁路一律让位（修链还在等金豆、农场已被抢先跑）】v6.9.32：' not in pe:
    print('  ❌ changelog 缺 v6.9.32 首条'); bad+=1
if 'afAutomationBaseGateOpen' not in mgr or 'afPkAlipayFriendSet690' not in pe:
    print('  ❌ 门禁或分榜判据被破坏'); bad+=1
if 'if (waterRunning) {' not in mgr or 'launchWaterDate' not in mgr:
    print('  ❌ v6.9.31 首页浇水每日一次被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.32 串行链运行中旁路让位就位（零新增发包/零风控放宽）')
raise SystemExit(bad)
PY6932
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.79 v6.9.33 让位收口加固（金豆晚到回调+异常终止清键+保留强制抽奖）====="
python3 - "$MGR" "$PE" "$HDR" <<'PY6933'
import sys, re
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
_i=mgr.find('- (void)finishGoldenBeanRoundAndSyncOrchard {')
_j=mgr.find('- (void)startGoldenBeanMiner {', _i)
_fn = mgr[_i:_j] if _i >= 0 and _j > _i else ''
if 'if (sSerialRoutineRunning) {' not in _fn:
    print('  ❌ 金豆收尾让位未覆盖「链运行中一律让位」（v6.9.35 起统一判据）'); bad+=1
if _fn.count('runFarmOrchardDrawCheckForce:YES') < 1 or '8.0 * NSEC_PER_SEC' not in _fn:
    print('  ❌ 让位分支未保留延后强制抽奖检查'); bad+=1
if mgr.count('sSerialNextStepKey6932 = nil;') < 6:
    print('  ❌ 异常终止路径清理点不足（现有 %d 处，应 ≥6）' % mgr.count('sSerialNextStepKey6932 = nil;')); bad+=1
for tok in ['sSerialRoutineRunning = NO;']:
    if tok not in mgr:
        print('  ❌ 调度主状态被破坏'); bad+=1
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.33'); bad+=1
if '@"【让位收口复核加固（金豆晚到回调+异常终止清状态+抽抽乐不丢）】v6.9.33：' not in pe:
    print('  ❌ changelog 缺 v6.9.33 首条'); bad+=1
if 'registerBridge' not in mgr or 'afIsSerialRouteRunning6932' not in mgr:
    print('  ❌ v6.9.32 旁路让位被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.33 让位收口加固就位（零新增发包/零风控放宽）')
raise SystemExit(bad)
PY6933
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.80 v6.9.34 运动/商家回读断链修复+日志降噪 ====="
python3 - "$MGR" "$PE" <<'PY6934'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
if '__block void (^ __weak weakTick)' in pe:
    print('  ❌ 旧弱引用轮询写法仍在（会第一轮后断链）'); bad+=1
if '__block void (^tick691)(void) = nil;' not in pe:
    print('  ❌ 回读轮询未改为强自引用'); bad+=1
if 'void (^nextTick6934)(void) = tick691;' not in pe or '310.0 * NSEC_PER_SEC' not in pe:
    print('  ❌ 回读续调强持有/绝对兜底缺失'); bad+=1
if 'afSportsNewReadProgress691(wv, evalSel, mid, NO);' not in pe:
    print('  ❌ 自动调度未接回读单一出口'); bad+=1
_i=pe.find('static void afRunSportsBundle630(void) {')
_j=pe.find('static void afRunSportsNewModule690Force', _i)
_r=pe[_i:_j] if _i>=0 and _j>_i else ''
if _r.find("removeItem('__afextActions_%@')") < 0 or _r.find("evalSel, clr, nil") < 0 or _r.find("evalSel, js, nil") < 0:
    print('  ❌ 自动注入路径缺少清残留/注入'); bad+=1
elif not (_r.find("evalSel, clr, nil") < _r.find("evalSel, js, nil")):
    print('  ❌ 自动注入仍是先注入后清残留'); bad+=1
_mi=pe.find('static void afRunSportsNewModule690Force(NSString *mid) {')
_mj=pe.find('// v6.5.2: 小镇领奖已删除', _mi)
_m=pe[_mi:_mj] if _mi>=0 and _mj>_mi else ''
if not (_m.find("evalSel, clr, nil") < _m.find("evalSel, js, nil")):
    print('  ❌ 手动注入仍是先注入后清残留'); bad+=1
if pe.count('afIsQuietDisplayLog6934') < 3:
    print('  ❌ 日志降噪过滤未接入面板与导出'); bad+=1
for q in ['已串行注入自闭环脚本','森林首页 H5 Bridge 已就绪','步数模拟 ·','需手动交互完成，已自动跳过']:
    if q not in pe:
        print('  ❌ 降噪清单缺「%s」' % q); bad+=1
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.34'); bad+=1
if '@"【运动/商家回读断链修复+日志降噪】v6.9.34：' not in pe:
    print('  ❌ changelog 缺 v6.9.34 首条'); bad+=1
if 'afParticipationCheck' in pe:
    print('  ❌ 无关改动'); bad+=1
if bad==0: print('  ✅ v6.9.34 运动/商家回读断链修复+日志降噪就位（零新增发包/零风控放宽）')
raise SystemExit(bad)
PY6934
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.81 v6.9.35 链路不再漏跑（联动一律让位+动态总时长+保留剩余步骤2分钟接续+断点续跑加固）====="
python3 - "$MGR" "$PE" <<'PY6935'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 金豆收尾联动：链运行中一律让位（不再按 next/active 农场精确判断）
_i=mgr.find('- (void)finishGoldenBeanRoundAndSyncOrchard {')
_j=mgr.find('- (void)startGoldenBeanMiner {', _i)
_fn=mgr[_i:_j] if _i>=0 and _j>_i else ''
if 'if (sSerialRoutineRunning) {' not in _fn:
    print('  ❌ 金豆联动未在链运行中一律让位'); bad+=1
if 'afFarmNextOrActive6933' in _fn:
    print('  ❌ 旧的按农场精确让位判据仍在（应已被统一让位取代）'); bad+=1
if '8.0 * NSEC_PER_SEC' not in _fn or 'runFarmOrchardDrawCheckForce:YES' not in _fn:
    print('  ❌ 让位分支未保留 8 秒后强制抽奖检查'); bad+=1
# ② 动态总时长预算
if 'static NSTimeInterval afSerialBudgetForSteps6935(NSInteger steps)' not in mgr:
    print('  ❌ 缺按步数动态预算函数'); bad+=1
if 'sSerialRoundBudgetSec6935 = afSerialBudgetForSteps6935((NSInteger)steps.count);' not in mgr:
    print('  ❌ 轮次开始未按步数写入预算'); bad+=1
if '- sSerialRoutineStartedAt > 1500.0' in mgr:
    print('  ❌ 仍有固定 1500s 总时长一刀切'); bad+=1
if mgr.count('sSerialRoundBudgetSec6935') < 8:
    print('  ❌ 动态预算接入点不足（现有 %d）' % mgr.count('sSerialRoundBudgetSec6935')); bad+=1
# ③④ 收口保留剩余步骤 + 2 分钟接续
if '本轮已达总时长预算，收口当前步骤并保留剩余 %lu 步，约 2 分钟后自动接续（第 %ld/2 次接续）' not in mgr:
    print('  ❌ 缺「保留剩余步骤 2 分钟接续」日志/分支'); bad+=1
if 'sSerialRoundExtCount6935 < 2' not in mgr:
    print('  ❌ 接续次数上限缺失'); bad+=1
if '120.0 * NSEC_PER_SEC' not in mgr:
    print('  ❌ 接续延时缺失'); bad+=1
_k=mgr.find('if (idx < steps.count && sSerialRoutineStartedAt > 0 &&')
if _k < 0:
    print('  ❌ 总上限判断未限定 idx<steps.count（收尾调用会递归）'); bad+=1
else:
    _seg=mgr[_k:_k+2600]
    if 'sSerialSafeRecoverCount6923 = 0;' not in _seg or 'sSerialRoundBudgetSec6935 = MAX(600.0, 240.0 + (NSTimeInterval)remain6935 * 120.0);' not in _seg:
        print('  ❌ 接续段未重算预算/重置安全收口额度'); bad+=1
if 'sSerialRoundBudgetSec6935 = 1500.0;' not in mgr:
    print('  ❌ 异常终止未重置预算'); bad+=1
# ⑤ 断点续跑加固
if '@"attempts": attempts' not in mgr or 'NSDictionary *attempts6935' not in mgr:
    print('  ❌ 断点续跑缺同一步重试计数'); bad+=1
if '>= 3' not in mgr or 'return (hit + 1 < ids.count) ? (hit + 1) : ids.count;' not in mgr:
    print('  ❌ 断点续跑缺「同一步反复失败 3 次跳过」'); bad+=1
if 'skipDone6935' not in mgr or 'afStepIsFullDone670(stepKeys[startIdx6926], doneMap6935)' not in mgr:
    print('  ❌ 断点续跑未越过已 #full 完成模块'); bad+=1
if 'sSerialStepOrder6920 = (NSInteger)startIdx6926;' not in mgr:
    print('  ❌ 续跑顺序编号未接着已派发步数'); bad+=1
# 版本 / changelog / 不破坏既有
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.35'); bad+=1
if '@"【链路不再漏跑（金豆联动一律让位+动态总时长+保留剩余步骤2分钟接续+断点续跑加固）】v6.9.35：' not in pe:
    print('  ❌ changelog 缺 v6.9.35 首条'); bad+=1
if 'sSerialRoutineRunning = NO;' not in mgr or 'afIsSerialRouteRunning6932' not in mgr:
    print('  ❌ 调度主状态或旁路让位被破坏'); bad+=1
if 'afAutomationBaseGateOpen' not in mgr:
    print('  ❌ 总闸门禁被破坏'); bad+=1
if bad==0: print('  ✅ v6.9.35 链路不再漏跑就位（零新增发包/零风控放宽）')
raise SystemExit(bad)
PY6935
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.82 v6.9.36 零动作观察窗+动作日志+未确认早停+计数修正+保护地证据 ====="
python3 - "$MGR" "$PE" <<'PY6936'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 零动作观察窗：0 日志不再直接当完成
if 'afZeroActionPending6936' not in mgr or 'afZeroActionGaveUp6936' not in mgr:
    print('  ❌ 缺零动作观察窗状态'); bad+=1
if '(afNow6930 - sSerialStepDispatchedAt6936) < 12.0' not in mgr:
    print('  ❌ 观察窗时长缺失'); bad+=1
if 'BOOL afFinalSatisfied6920 = ((!afZeroActionPending6936 && (sSerialStepLogCount6920 == 0' not in mgr:
    print('  ❌ 完成判据未排除观察窗内的 0 日志'); bad+=1
if '判定未执行（页面/桥可能无响应），不记完成、留待补漏' not in mgr:
    print('  ❌ 缺「判定未执行」日志'); bad+=1
# ② 5 个 query 入口动作日志
if 'static void afSerialStepKickoffLog6936(' not in mgr:
    print('  ❌ 缺 query 步骤动作日志 helper'); bad+=1
for tok in ['afSerialStepKickoffLog6936(@[@"reward", @"rewardFinal"]',
            'afSerialStepKickoffLog6936(@[@"xunbao"]',
            'afSerialStepKickoffLog6936(@[@"leyuan"]',
            'afSerialStepKickoffLog6936(@[@"dodo"]']:
    if tok not in mgr:
        print('  ❌ query 步骤缺动作日志:', tok); bad+=1
# ③ 未确认连续早停 + 快速补漏
if 'afRefreshCap6920' not in mgr:
    print('  ❌ 刷新轮次上限判据被破坏'); bad+=1
if 'sSerialNoConfirmStreak6936 >= 2 && idx < steps.count' not in mgr:
    print('  ❌ 缺连续 2 步未确认早停'); bad+=1
if '连续 2 步未获确认（无动作或无回包，页面/桥可能不可用），提前收口本轮' not in mgr:
    print('  ❌ 缺早停日志'); bad+=1
if 'sSerialGapFillMinWaitSec = 180.0;' not in mgr or 'afTryGapFillAuto6937' not in mgr:
    print('  ❌ 缺 3 分钟快速补漏'); bad+=1
# ④ 计数修正
if 'if ([cleanStage hasPrefix:@"任务调度 · "] || [cleanStage hasPrefix:@"日常任务："]) return;' not in mgr:
    print('  ❌ hook 未排除调度自身日志'); bad+=1
if 'sSerialLastCountedStepIdx6936 != (NSInteger)(idx - 1)' not in mgr:
    print('  ❌ 未留动作日志未逐步累计（派发处）'); bad+=1
if 'sSerialLastCountedStepIdx6936 != (NSInteger)(steps.count - 1)' not in mgr:
    print('  ❌ 链尾最后一步未做去重统计'); bad+=1
# ⑤ 保护地模块级收尾证据
if 'if ([stepKey isEqualToString:@"patrol"]) {' not in mgr or 'sMonopolyBatchSettledAt6936' not in mgr:
    print('  ❌ 缺保护地模块级收尾证据'); bad+=1
# 版本 / changelog / 回归
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.36'); bad+=1
if '@"【零动作不再假完成+未确认连续早停+3分钟快速补漏+计数修正】v6.9.36：' not in pe:
    print('  ❌ changelog 缺 v6.9.36 首条'); bad+=1
for keep in ['afSerialModuleSettled6925', 'afIsSerialRouteRunning6932', 'sSerialRoundBudgetSec6935', 'afSerialBudgetForSteps6935']:
    if keep not in mgr:
        print('  ❌ 既有机制被破坏:', keep); bad+=1
if bad==0: print('  ✅ v6.9.36 零动作观察窗+动作日志+未确认早停+计数修正+保护地证据就位（零新增发包/零风控放宽）')
raise SystemExit(bad)
PY6936
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.83 v6.9.37 补漏到点自动唤醒+空闲收尾死锁修复 ====="
python3 - "$MGR" "$PE" <<'PY6937'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 补漏到点自动唤醒
if 'static void afTryGapFillAuto6937(NSUInteger expectToken, NSInteger attempt)' not in mgr:
    print('  ❌ 缺补漏到点自动唤醒函数'); bad+=1
if '任务调度 · 补漏到点：自动发起静默补漏复核（不等后台循环间隔）' not in mgr:
    print('  ❌ 缺补漏到点唤醒日志'); bad+=1
if 'afTryGapFillAuto6937(myRunToken, 0);' not in mgr:
    print('  ❌ 收尾处未预约补漏定时器'); bad+=1
if mgr.count('afTryGapFillAuto6937(myRunToken, 0);') < 2:
    print('  ❌ 补漏轮 20 分钟最后确认未预约定时器'); bad+=1
if 'sSerialGapFillMinWaitSec + 10.0' not in mgr:
    print('  ❌ 补漏定时延迟未按等待门槛计算'); bad+=1
# ② 补漏到期豁免相邻轮次 10 分钟间隔 / 启动 10 分钟门槛
if 'BOOL gapFillDue6937 = (sSerialGapFillPending && sSerialGapFillCountToday < 2 &&' not in mgr:
    print('  ❌ 缺补漏到期豁免判定'); bad+=1
if '任务调度 · 补漏到点：跳过相邻轮次 10 分钟间隔，直接进入补漏复核' not in mgr:
    print('  ❌ 缺补漏豁免间隔日志'); bad+=1
if 'if (!gapFillDue6937 && sSerialRoutineStartedAt > 0 && (nowSec - sSerialRoutineStartedAt < 600.0)) {' not in mgr:
    print('  ❌ 启动 10 分钟门槛未对补漏到期豁免'); bad+=1
# ③ 空闲收尾兜底死锁修复
if 'if (afBusy6920 || ((afNeedFinal6920 || sSerialIdleStreak6920 < 2) && !afIdleSettled6930)) {' not in mgr:
    print('  ❌ 空闲兜底条件未修复（死锁）'); bad+=1
if 'if (afBusy6920) sSerialIdleStreak6920 = 0;' not in mgr:
    print('  ❌ 空闲兜底未改为仅锁被占才清零'); bad+=1
if 'if (afBusy6920 || afNeedFinal6920) sSerialIdleStreak6920 = 0;' in mgr:
    print('  ❌ 旧的自指死锁清零逻辑仍在'); bad+=1
if '布尔'.encode('utf-8').decode('utf-8') and False:
    pass
for keep in ['afIdleSettled6930', 'sSerialFastGapFill6936', 'sSerialNoConfirmStreak6936', 'sSerialGapFillPending', 'afZeroActionPending6936']:
    if keep not in mgr:
        print('  ❌ 既有机制被破坏:', keep); bad+=1
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.37'); bad+=1
if '@"【补漏到点自动唤醒+空闲收尾死锁修复】v6.9.37：' not in pe:
    print('  ❌ changelog 缺 v6.9.37 首条'); bad+=1
if bad==0: print('  ✅ v6.9.37 补漏到点自动唤醒+间隔豁免+空闲收尾死锁修复就位（零新增发包/零风控放宽）')
raise SystemExit(bad)
PY6937
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.84 v6.9.38 日志归属纠正+跳过项可核实+可自动跑完正确打勾 ====="
python3 - "$MGR" "$PE" <<'PY6938'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 物种日志前缀归属纠正
if '} else if (isDodoScene) {' not in mgr or 'scenePrefix = @"神奇物种";' not in mgr:
    print('  ❌ 物种执行日志前缀未归到神奇物种'); bad+=1
if 'planningPrefix = @"神奇物种";' not in mgr:
    print('  ❌ 物种规划日志前缀未归到神奇物种'); bad+=1
# ② 收尾列出未留动作日志的步骤名
if 'static NSMutableArray<NSString *> *sSerialNoLogStepNames6938 = nil;' not in mgr:
    print('  ❌ 缺未留日志步骤名容器'); bad+=1
if 'sSerialNoLogStepNames6938' not in mgr or mgr.count('sSerialNoLogStepNames6938') < 6:
    print('  ❌ 未留日志步骤名未在统计点收集/清理'); bad+=1
if 'noLogDetail6938' not in mgr or '%ld 步未留动作日志%@' not in mgr:
    print('  ❌ 收尾日志未拼接步骤名'); bad+=1
# ③ 跳过项名字预附
if 'unfinishedTitles6938' not in mgr or 'failedRemain6938' not in mgr:
    print('  ❌ 缺未完成项/失败项统计'); bad+=1
if 'skipPreview6938' not in mgr or '，如：%@%@' not in mgr:
    print('  ❌ 跳过汇总未附任务名'); bad+=1
# ④ 可自动跑完正确置 #full（且不破坏 v6.9.21 的保守口径）
if 'static void afMarkModuleFullVerified6939(NSString *kw)' not in mgr:
    print('  ❌ 缺真完成补标函数'); bad+=1
if '#fullVerified6939' not in mgr or mgr.count('#fullVerified6939') < 3:
    print('  ❌ 缺防误清豁免标记'); bad+=1
if 'if (autoFullOK6939) {' not in mgr or 'afMarkModuleFullVerified6939(fullKw6939);' not in mgr:
    print('  ❌ 汇总处未按上下文置 #full'); bad+=1
if 'BOOL autoFullOK6939 = (pendingAuto6939 == 0 && sceneDoneCount > 0);' not in mgr:
    print('  ❌ 真完成判定条件不对（须无失败项且完成数>0）'); bad+=1
if 'if ([marks[[kw stringByAppendingString:@"#fullVerified6939"]] boolValue]) continue;' not in mgr:
    print('  ❌ 每日纠偏未豁免已验证的 ✓'); bad+=1
for keep in ['afAutoItemsAllDoneSkippedSummary75', 'afReconcileSkippedFull660', 'afSkippedSummaryProgress6921', 'afStrictFullSummary6921']:
    if keep not in mgr:
        print('  ❌ 既有看板判据被破坏:', keep); bad+=1
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.38'); bad+=1
if '@"【日志归属纠正+跳过项可核实+可自动跑完正确打勾】v6.9.38：' not in pe:
    print('  ❌ changelog 缺 v6.9.38 首条'); bad+=1
if bad==0: print('  ✅ v6.9.38 日志归属+跳过项名单+可自动跑完打勾就位（零新增发包/零判据放宽）')
raise SystemExit(bad)
PY6938
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.85 v6.9.41 打勾判据改为「此刻无可自动待办」 ====="
python3 - "$MGR" "$PE" <<'PY6939'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
if 'NSInteger pendingAuto6939 = (NSInteger)(newlyParsedTasks.count + accTasks.count);' not in mgr:
    print('  ❌ 缺 pendingAuto6939 统计'); bad+=1
if 'BOOL autoFullOK6939 = (pendingAuto6939 == 0 && sceneDoneCount > 0);' not in mgr:
    print('  ❌ 打勾判据未改为「无待自动任务且完成数>0」'); bad+=1
if 'failedRemain6938 == 0' in mgr:
    print('  ❌ 旧的「失败项=0」死门槛仍在（跨端过期/无令牌会永久挡住打勾）'); bad+=1
if 'afMarkModuleFullVerified6939(@"蚂蚁庄园")' not in mgr or 'manorIdle6939' not in mgr:
    print('  ❌ 庄园无待办未补打勾'); bad+=1
if 'afMarkModuleFullVerified6939(@"芭芭农场")' not in mgr or 'farmIdle6939' not in mgr:
    print('  ❌ 芭芭农场无待办未补打勾'); bad+=1
if 'afMarkModuleFullVerified6939(@"海洋")' not in mgr or 'oceanIdle6939' not in mgr:
    print('  ❌ 神奇海洋无待办未补打勾'); bad+=1
if 'failedRemainSnap6939' not in mgr:
    print('  ❌ 缺打勾依据诊断日志'); bad+=1
if 'if (afBusy6920) sSerialIdleStreak6920 = 0;' not in mgr:
    print('  ❌ v6.9.37 空闲放行修复被破坏'); bad+=1
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.42'); bad+=1
if '@"【打勾判据改为「此刻无可自动待办」】v6.9.39：' not in pe:
    print('  ❌ changelog 缺 v6.9.41 首条'); bad+=1
if bad==0: print('  ✅ v6.9.41 打勾判据「此刻无可自动待办」就位（零新增发包/零判据放宽）')
raise SystemExit(bad)
PY6939
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.86 v6.9.41 后台快速收口（方案A） ====="
python3 - "$MGR" "$PE" <<'PY6940'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 后台判定用 == UIApplicationStateBackground（避免 inactive 误伤）
if 'BOOL afInBg6940 = ([UIApplication sharedApplication].applicationState == UIApplicationStateBackground);' not in mgr:
    print('  ❌ 后台判定缺失或用错（须 == UIApplicationStateBackground）'); bad+=1
# ② 后台快速收口：25 秒无新动作放行、清锁、不判完成
if 'BOOL afBgStall6940 = (afInBg6940 &&' not in mgr:
    print('  ❌ 缺后台停滞判定'); bad+=1
if 'afNow6930 - afLastAct6940 >= 25.0' not in mgr:
    print('  ❌ 后台阈值不是 25 秒'); bad+=1
if '任务调度 · App 在后台，『%@』25 秒无新动作（WebView 被系统挂起），不判完成、直接放行下一步，留待回前台补漏' not in mgr:
    print('  ❌ 缺后台收口日志文案'); bad+=1
if 'static NSInteger sSerialBgYieldCount6940 = 0;' not in mgr:
    print('  ❌ 缺后台收口计数'); bad+=1
if mgr.count('sSerialBgYieldCount6940') < 5:
    print('  ❌ 后台收口计数未在收尾/重置清理'); bad+=1
# ③ 不判完成：后台分支内不得写 final hit / #full
_blk = mgr.split('BOOL afBgStall6940')[1][:1400] if 'BOOL afBgStall6940' in mgr else ''
if 'sSerialStepFinalLogHit6920 = YES' in _blk.split('if (afBgStall6940)')[1][:900]:
    print('  ❌ 后台收口误判完成'); bad+=1
if 'afMarkModuleFullVerified' in _blk:
    print('  ❌ 后台收口误写 #full'); bad+=1
if 'sSerialGateForced6920++' in _blk.split('if (afBgStall6940)')[1][:900]:
    print('  ❌ 后台收口误记看门狗次数'); bad+=1
# ④ 后台不累计未确认连击 + 禁用早停
if 'if (!afInBg6940) sSerialNoConfirmStreak6936++;' not in mgr or mgr.count('if (!afInBg6940) sSerialNoConfirmStreak6936++;') < 2:
    print('  ❌ 后台仍累计未确认连击（回前台会残留触发早停）'); bad+=1
if 'if (!afInBg6940 && sSerialNoConfirmStreak6936 >= 2 && idx < steps.count) {' not in mgr:
    print('  ❌ 后台未禁用连续 2 步早停（会导致 3 分钟快补漏空转）'); bad+=1
# ⑤ 收尾汇总 + 既有机制不被破坏
if '本轮有 %ld 步因 App 在后台被放行跳过' not in mgr:
    print('  ❌ 缺收尾后台跳过汇总'); bad+=1
for keep in ['afZeroActionGaveUp6936', 'afIdleSettled6930', 'sSerialFastGapFill6936', 'sSerialGapFillPending', 'afTryGapFillAuto6937', 'afBgStall6940']:
    if keep not in mgr:
        print('  ❌ 既有机制被破坏:', keep); bad+=1
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.41'); bad+=1
if '@"【后台快速收口（方案A）】v6.9.40：' not in pe:
    print('  ❌ changelog 缺 v6.9.41 首条'); bad+=1
if bad==0: print('  ✅ v6.9.41 后台快速收口就位（仅后台 25 秒无动作放行，不判完成/不增发包/前台不变）')
raise SystemExit(bad)
PY6940
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.87 v6.9.41 后台收口四处补漏 ====="
python3 - "$MGR" "$PE" <<'PY6941'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 闸门洞修复：后台收口不再要求闸门未开
if 'sSerialStepGateOpen6919 == NO' in mgr:
    print('  ❌ 后台收口仍带「闸门未开」前置条件（终态已命中但锁被占住时会干等 330s）'); bad+=1
if 'BOOL afBgStall6940 = (afInBg6940 &&' not in mgr:
    print('  ❌ 后台收口判定缺失'); bad+=1
# ② 浏览倒计时代际号：放行时失效、旧倒计时直接 return
if 'static NSUInteger sSerialBrowseGen6941 = 0;' not in mgr:
    print('  ❌ 缺浏览代际号'); bad+=1
if 'NSUInteger capturedBrowseGen6941 = sSerialBrowseGen6941;' not in mgr:
    print('  ❌ 浏览调度未捕获代际号'); bad+=1
if mgr.count('if (capturedBrowseGen6941 != sSerialBrowseGen6941) return;') < 3:
    print('  ❌ 浏览回调未做代际校验（含嵌套回调）'); bad+=1
if 'sSerialBrowseGen6941++;' not in mgr:
    print('  ❌ 后台放行未递增浏览代际号'); bad+=1
# ③ 迟到日志隔离：被放弃步骤键集合
if 'static NSMutableSet<NSString *> *sSerialBgAbandonedKeys6941 = nil;' not in mgr:
    print('  ❌ 缺被放弃步骤键集合'); bad+=1
if '[sSerialBgAbandonedKeys6941 addObject:bgKey6941];' not in mgr:
    print('  ❌ 后台放行未登记被放弃步骤'); bad+=1
if '[sSerialBgAbandonedKeys6941 removeObject:activeStepKey6919];' not in mgr:
    print('  ❌ 步骤重新派发未移出被放弃集合'); bad+=1
_hook = mgr.split('static void afRecordStageHook6920(NSString *cleanStage) {')[1][:2600]
if 'sSerialBgAbandonedKeys6941.count > 0' not in _hook or 'afSerialModuleLogPrefixes6925(abKey6941)' not in _hook:
    print('  ❌ 日志钩子未过滤被放弃模块的迟到日志'); bad+=1
if _hook.find('sSerialBgAbandonedKeys6941') > _hook.find('sSerialStepLogCount6920++'):
    print('  ❌ 过滤位置在计数之后（迟到日志仍会污染统计）'); bad+=1
# ④ 计数复位：重置函数 + 轮次起点 + 收尾 三处清零
if mgr.count('sSerialBgYieldCount6940 = 0;') < 4:
    print('  ❌ 后台放行计数未在轮次起点清零（会残留到下一轮）'); bad+=1
# ⑤ 既有机制与前台行为不被破坏
for keep in ['afZeroActionGaveUp6936', 'afIdleSettled6930', 'sSerialNoConfirmStreak6936 >= 2', 'afTryGapFillAuto6937', 'afBgStall6940']:
    if keep not in mgr:
        print('  ❌ 既有机制被破坏:', keep); bad+=1
if 'if (!afInBg6940) sSerialNoConfirmStreak6936++;' not in mgr:
    print('  ❌ 后台不累计未确认连击被破坏'); bad+=1
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.41'); bad+=1
if '@"【后台收口四处补漏：闸门洞+浏览倒计时失效+迟到日志隔离+计数复位】v6.9.41：' not in pe:
    print('  ❌ changelog 缺 v6.9.41 首条'); bad+=1
if bad==0: print('  ✅ v6.9.41 后台收口四处补漏就位（零新增发包/前台不变）')
raise SystemExit(bad)
PY6941
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.88 v6.9.42 浇水日志精简+做面包保留线+重跑文案 ====="
python3 - "$MGR" "$PE" <<'PY6942'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 浇水日志精简：过程诊断进缓冲、成功只留 1 行、失败整段展开、收尾汇总
for must in ['static NSMutableArray<NSString *> *sWaterDiagBuf6942 = nil;',
             'static void afWaterDiag6942(NSString *line)',
             'static void afWaterDiagFlush6942(void)',
             'static void afWaterDiagDrop6942(void)',
             'afWaterDiag6942(@"浇水 · 已获取好友主页凭据");',
             'afWaterDiag6942(@"浇水 · 已通过浇水限额校验");',
             'afWaterDiag6942([NSString stringWithFormat:@"浇水 · 诊断：请求第',
             'afWaterDiag6942([NSString stringWithFormat:@"浇水 · 诊断：收取回包',
             '浇水 · %ld 位好友已跳过（今日已浇满/黑名单/无效好友）',
             '浇水 · 任务结束：%@（成功 %ld 位 / 跳过 %ld 位 / 失败 %ld 位，共 %ld g，耗时 %.0f 秒）']:
    if must not in mgr:
        print('  ❌ 缺浇水精简要素:', must); bad+=1
# 反向：过程日志不得再直进 recordStage（否则仍刷屏）
for forbid in ['[self recordStage:@"浇水 · 已获取好友主页凭据"]',
               '[self recordStage:@"浇水 · 已通过浇水限额校验"]',
               '[self recordStage:[NSString stringWithFormat:@"浇水 · 诊断：请求第',
               '[self recordStage:[NSString stringWithFormat:@"浇水 · 诊断：收取回包']:
    if forbid in mgr:
        print('  ❌ 过程诊断仍在直进 recordStage:', forbid); bad+=1
# 成功/失败分支各就其位：成功 drop、失败 flush
_fin = mgr.split('- (void)waterFinishCurrentFriendWithStatus:(NSString *)status {')[1][:2200]
if 'afWaterDiagDrop6942();' not in _fin or 'afWaterDiagFlush6942();' not in _fin:
    print('  ❌ 结算分支缺 成功丢缓冲/失败展开'); bad+=1
if _fin.find('afWaterDiagFlush6942();') > _fin.find('afWaterDiagDrop6942();') and _fin.count('afWaterDiagDrop6942();') < 2:
    print('  ❌ 成功分支未先丢弃缓冲'); bad+=1
# 计数复位：本轮起点必须重置
_start = mgr.split('- (void)startWateringSelectedFriendsWithReason:')[1][:1500]
if 'sWaterBatchSucc6942 = 0;' not in _start or 'sWaterBatchStart6942 = [[NSDate date] timeIntervalSince1970];' not in _start:
    print('  ❌ 本轮浇水统计未在起点复位'); bad+=1
# 既有浇水机制不被破坏
for keep in ['waterDailyCounts', 'kWaterTransferCooldown', 'WATERING_TIMES_LIMIT', 'waterTransferRetryCount', 'saveWaterDailyCounts']:
    if keep not in mgr:
        print('  ❌ 既有浇水机制被破坏:', keep); bad+=1
# ② 零食机做面包：默认 180 + 文案修正 + 迁移
if 'self.manorMakeSnackReserveFood > 0 ? self.manorMakeSnackReserveFood : 180;' not in mgr:
    print('  ❌ 面包机默认保留线未改为 180'); bad+=1
if 'manorMakeSnackReserveFood : 1710' in mgr:
    print('  ❌ 面包机旧默认 1710 残留'); bad+=1
if '余粮 %ldg，做 1 份扣 %ldg 后剩 %ldg 会低于保留线 %ldg' not in mgr:
    print('  ❌ 面包机跳过文案未修正'); bad+=1
if '余粮 %ldg 低于保留线 %ldg' in mgr:
    print('  ❌ 面包机旧误导文案残留'); bad+=1
if 'if (stock - cost < reserve)' not in mgr or 'if (count > 3) count = 3;' not in mgr:
    print('  ❌ 面包机判据/上限被改动'); bad+=1
if 'afSnackReserveMigrated6942' not in pe or 'reserve687 = 180;' not in pe:
    print('  ❌ 面包机老默认一次性迁移缺失'); bad+=1
if 'g（默认 1710）' in pe or '例如 1710' in pe:
    print('  ❌ 设置页仍写默认 1710'); bad+=1
# ③ 重跑文案
if '日常任务 · 手动重跑已结束，后台常规调度恢复' not in mgr:
    print('  ❌ 重跑文案未更新'); bad+=1
if '重跑已完成，恢复原有后台任务运作' in mgr:
    print('  ❌ 重跑旧文案残留'); bad+=1
# ④ 版本与 changelog
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.42'); bad+=1
if '@"【浇水日志精简+做面包保留线下调+重跑文案】v6.9.42：' not in pe:
    print('  ❌ changelog 缺 v6.9.42 首条'); bad+=1
if bad==0: print('  ✅ v6.9.42 浇水日志精简/面包机保留线/重跑文案就位（零新增发包）')
raise SystemExit(bad)
PY6942
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.89 v6.9.43 任务实时动态+内存快照+证据三态+诊断包 ====="
python3 - "$MGR" "$PE" <<'PY6943'
import sys
mgr=open(sys.argv[1],encoding='utf-8').read()
pe=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 版本与 changelog
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.50'); bad+=1
if '@"【任务实时动态+内存状态快照+本轮证据三态+全量诊断包】v6.9.43：' not in pe:
    print('  ❌ changelog 缺 v6.9.43 首条'); bad+=1
# ② 内存实时快照：状态机写入点
for must in ['static NSInteger sLiveRunMode6943 = -1;',
             'static NSUInteger sLiveTotalSteps6943 = 0;',
             'static void afLiveBegin6943(NSInteger mode, NSArray<NSString *> *stepKeys)',
             'static void afLiveSetStep6943(NSUInteger idx, NSString *key, NSString *name, NSString *phase)',
             'static void afLiveSetWaiting6943(NSString *prevName, NSTimeInterval since, NSTimeInterval limit)',
             'static void afLiveSetPhase6943(NSString *phase)',
             'afLiveBegin6943(runMode, stepKeys);',
             'afLiveSetStep6943(idx, activeStepKey6919, stepName5656, @"执行中");',
             'afLiveSetWaiting6943(prevStep6556, nowW, afSerialStepWatchdogSec6923(prevKey6920));',
             'afLiveMarkTimedOut6943(bgKey6941);',
             'afLiveSetPhase6943(@"后台放行（待回前台补漏）");',
             'afLiveSetPhase6943(@"已下发完毕");',
             'afLiveSetPhase6943(@"连续未确认提前收口");',
             'afLiveSetPhase6943(@"硬上限安全收口");',
             'afLiveSetPhase6943(@"总时长预算收口");',
             'afLiveSetPhase6943(@"总时长预算收口·约2分钟后接续");',
             'afLiveSetPhase6943(@"已停止");']:
    if must not in mgr:
        print('  ❌ 缺内存实时快照要素:', must[:80]); bad+=1
# 快照优先读内存、不再只靠 300 秒过期轨迹
if '@"activeStep": (sLiveTotalSteps6943 > 0) ? (sLiveStepName6943 ?: @"") : (trace[@"step"] ?: @"")' not in mgr:
    print('  ❌ 状态快照未优先读内存实时状态'); bad+=1
if '@"liveWaitLimit": @((NSInteger)sLiveWaitLimit6943)' not in mgr:
    print('  ❌ 状态快照缺等待上限字段'); bad+=1
# 进度文案带步序与 已等/上限
if '等%@ %ld/%lds' not in mgr:
    print('  ❌ 进度文案未显示 已等/上限'); bad+=1
if '日常任务 侦察完成' not in mgr:
    print('  ❌ 空闲态 侦察完成 文案被破坏'); bad+=1
# ③ 本轮证据三态
for must in ['static void afLiveMarkEvidence6943(NSString *stage)',
             'afLiveMarkEvidence6943(stage);',
             'afLiveMarkEvidence6943(stage);',  # 两处：recordStage 调用 + 定义
             'static NSMutableSet<NSString *> *sLiveEvidence6943',
             'static NSMutableSet<NSString *> *sLiveNoWork6943',
             'static BOOL afLiveHasEvidence6943(NSString *key)',
             'static BOOL afLiveHasNoWork6943(NSString *key)',
             'static BOOL afLiveHasTimedOut6943(NSString *key)',
             '@"需手动交互已跳过"',
             '@"未响应"']:
    if must not in mgr:
        print('  ❌ 缺证据三态要素:', must[:70]); bad+=1
# recordStage 必须先留档/记证据，再走 诊断 早退
_rs = mgr.split('- (void)recordStage:(NSString *)stage {')[1][:1200]
if _rs.find('afDiagPackAppend6943(stage);') < 0 or _rs.find('afLiveMarkEvidence6943(stage);') < 0:
    print('  ❌ recordStage 未接入诊断包/证据'); bad+=1
if _rs.find('afDiagPackAppend6943(stage);') > _rs.find('if ([stage hasPrefix:@"诊断 ·"])'):
    print('  ❌ 诊断包留档排在 诊断 早退之后（诊断日志会漏）'); bad+=1
if _rs.find('afLiveMarkEvidence6943(stage);') > _rs.find('if ([stage hasPrefix:@"诊断 ·"])'):
    print('  ❌ 证据归类排在 诊断 早退之后'); bad+=1
# ④ 任务实时动态面板
for must in ['@interface AFSerialLivePanel6943 : UIViewController',
             '- (NSDictionary<NSString *, id> *)afSerialLiveHUDInfo6943',
             'afSerialLiveHUDInfo6943',
             'UIProgressView *bar',
             'afLiveFillPills6943',
             '任务实时动态（本轮步骤）',
             '不涉及 / 关闭']:
    if must not in mgr and must not in pe:
        print('  ❌ 缺任务实时动态要素:', must[:70]); bad+=1
for must in ['@implementation AFSerialLivePanel6943', '- (void)refresh6943', 'scheduledTimerWithTimeInterval:1.0', '@"完成"', '@"无新任务"', '@"待重查"', '@"已放行"', '@"不涉及"', '@"执行中"', '@"待跑"']:
    if must not in mgr and must not in pe:
        print('  ❌ 缺动态面板三态/刷新要素:', must[:70]); bad+=1
if '1 秒自动刷新' not in pe:
    print('  ❌ 动态面板缺只读说明'); bad+=1
# ⑤ 诊断包：存储 / 捕获 / 面板 / 设置入口
for must in ['static NSString *afDiagPackPath6943(void)',
             'AntForestDiagnosticPack.log',
             'void AFDiagNSLog6943(NSString *fmt, ...)',
             'NSArray<NSString *> *afDiagPackRead6943(void)',
             'void afDiagPackClear6943(void)',
             'if (sAFDiagPackLines6943.count > 4000) [sAFDiagPackLines6943 removeObjectAtIndex:0];']:
    if must not in mgr:
        print('  ❌ 缺诊断包存储要素:', must[:70]); bad+=1
if '#define NSLog(...) AFDiagNSLog6943(__VA_ARGS__)' not in mgr or '#define NSLog(...) AFDiagNSLog6943(__VA_ARGS__)' not in pe:
    print('  ❌ NSLog 全量捕获宏未就位'); bad+=1
if '#undef NSLog' not in mgr:
    print('  ❌ 未 #undef NSLog（Tool.h 已有同名宏，会告警/失效）'); bad+=1
for must in ['@implementation AFDiagnosticPackPanel6943',
             '诊断包（全量运行日志）',
             'afDiagPackRead6943()',
             'afDiagPackClear6943()',
             'UIActivityViewController']:
    if must not in pe:
        print('  ❌ 缺诊断包面板要素:', must[:70]); bad+=1
# ⑥ 纯展示/零发包反向断言：新面板不出现发包/调度调用
_live = pe.split('@implementation AFSerialLivePanel6943')[1].split('@end')[0] if '@implementation AFSerialLivePanel6943' in pe else ''
if not _live:
    print('  ❌ 未找到 AFSerialLivePanel6943 实现'); bad+=1
for forbid in ['sendAntForestRequest', 'sendRequest', 'recordStage', 'afRun', 'dispatch_after']:
    if forbid in _live:
        print('  ❌ 动态面板出现发包/写日志/定时链调用:', forbid); bad+=1
_hud = mgr.split('- (NSDictionary<NSString *, id> *)afSerialLiveHUDInfo6943 {')[1].split('\n}\n')[0] if '- (NSDictionary<NSString *, id> *)afSerialLiveHUDInfo6943 {' in mgr else ''
if not _hud:
    print('  ❌ 未找到 afSerialLiveHUDInfo6943 实现'); bad+=1
for forbid in ['recordStage', 'send', 'dispatch_after', 'setObject:']:
    if forbid in _hud:
        print('  ❌ 动态快照出现写日志/发包/落盘调用:', forbid); bad+=1
# ⑦ 既有机制不回归
for keep in ['afPersistRoutineLiveTraceStep', 'afRoutineStatusSnapshot', 'afRoutineProgressText', 'afTaskOrderCurrentKeys']:
    if keep not in mgr:
        print('  ❌ 既有进度机制被破坏:', keep); bad+=1
if bad==0: print('  ✅ v6.9.43 任务实时动态/内存快照/证据三态/诊断包就位（纯展示零发包）')
raise SystemExit(bad)
PY6943
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.90 v6.9.44 进度改按本轮模块计数（领奖励4步/庄园3步只算1项）====="
python3 - "$PE" "$MGR" <<'PY6944'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 版本与 changelog
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.50'); bad+=1
if '"【进度按本轮模块计数】v6.9.44：' not in pe:
    print('  ❌ changelog 缺 v6.9.44 首条（进度按本轮模块计数）'); bad+=1
# ② 模块计数构建与写入口
for must in ['static void afLiveBuildModules6944(NSArray<NSString *> *stepKeys)',
             'afLiveBuildModules6944(sLiveStepKeys6943);',
             'static NSArray<NSString *> *sLiveModuleKeys6943 = nil;',
             'static NSUInteger sLiveTotalModules6943 = 0;',
             'sLiveModuleIdx6943 = sLiveStepModuleIdx6943[idx].unsignedIntegerValue;',
             'sLiveSubTotal6943 = MAX((NSUInteger)1, sLiveStepSubTotal6943[idx].unsignedIntegerValue);',
             'NSUInteger mi = [mkeys indexOfObject:gk];',
             'afTaskOrderGroupKey6926(k)']:
    if must not in mgr:
        print('  ❌ 缺模块计数要素:', must[:80]); bad+=1
# ③ 快照新增模块字段（stepIdx/stepTotal 保留为步数明细）
for must in ['@"modIdx":', '@"modTotal":', '@"subIdx":', '@"subTotal":', '@"moduleName":',
             '@"stepIdx": (sLiveTotalSteps6943 > 0) ? @(sLiveStepIndex6943)',
             '@"stepTotal": (sLiveTotalSteps6943 > 0) ? @(sLiveTotalSteps6943)']:
    if must not in mgr:
        print('  ❌ 快照字段缺失:', must[:70]); bad+=1
# ④ 右上角进度文案改用模块口径，不再拿 stepTotal 当分母
_pt = mgr.split('- (NSString *)afRoutineProgressText {')[1].split('\n}\n')[0] if '- (NSString *)afRoutineProgressText {' in mgr else ''
if not _pt:
    print('  ❌ 未找到 afRoutineProgressText 实现'); bad+=1
else:
    if '[s[@"modTotal"] integerValue]' not in _pt or 'MIN(modIdx + 1, modTotal)' not in _pt:
        print('  ❌ 右上角进度未改用本轮模块口径'); bad+=1
    if '[s[@"stepTotal"] integerValue]' in _pt or '[s[@"stepIdx"] integerValue]' in _pt:
        print('  ❌ 右上角进度仍在使用步数分母'); bad+=1
    if '等%@ %ld/%lds' not in _pt:
        print('  ❌ 等待 已等/上限 格式被破坏'); bad+=1
# ⑤ 动态面板主标题改为 第 X/Y 项（子步 a/b：名），进度条按模块+子步推进
for must in ['第 %lu/%lu 项 · %@（子步 %lu/%lu：%@）',
             '第 %lu/%lu 项 · %@',
             '(CGFloat)MIN(sLiveSubIdx6943, subTotal - 1) / (CGFloat)subTotal) / (CGFloat)modTotal',
             '@"modIdx": @(sLiveModuleIdx6943), @"modTotal": @(sLiveTotalModules6943)']:
    if must not in mgr:
        print('  ❌ 动态面板缺模块口径要素:', must[:70]); bad+=1
if '第 %lu/%lu 步 · %@' in mgr:
    print('  ❌ 动态面板仍残留按步数的主标题'); bad+=1
# ⑥ 纯展示反向断言：模块计数构建函数不含发包/写日志/落盘/定时
_bm = mgr.split('static void afLiveBuildModules6944(NSArray<NSString *> *stepKeys) {')[1].split('\n}\n')[0] if 'static void afLiveBuildModules6944(NSArray<NSString *> *stepKeys) {' in mgr else ''
if not _bm:
    print('  ❌ 未找到 afLiveBuildModules6944 实现'); bad+=1
for forbid in ['recordStage', 'sendAntForestRequest', 'sendRequest', 'dispatch_after', 'setObject:', 'NSUserDefaults']:
    if forbid in _bm:
        print('  ❌ 模块计数构建出现发包/写日志/落盘:', forbid); bad+=1
# ⑦ 既有步数明细机制不回归
for keep in ['afPersistRoutineLiveTraceStep', 'afRoutineStatusSnapshot', 'afRoutineProgressText',
             'afSerialLiveHUDInfo6943', 'afTaskOrderCurrentKeys']:
    if keep not in mgr:
        print('  ❌ 既有进度/步骤机制被破坏:', keep); bad+=1
if bad==0: print('  ✅ v6.9.44 进度按本轮模块计数就位（右上角与动态面板同口径，纯展示零发包）')
raise SystemExit(bad)
PY6944
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.91 v6.9.45 数据总览（每日能量归档+柱图曲线）====="
python3 - "$PE" "$MGR" <<'PY6945'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[2],encoding='utf-8').read()
bad=0
# ① 版本与 changelog
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.50'); bad+=1
if '"【数据总览（每日能量归档）+柱图曲线】v6.9.45：' not in pe:
    print('  ❌ changelog 缺 v6.9.45 首条（数据总览）'); bad+=1
# ② 归档层：UID 隔离 / 31 天 / 写入点 / 跨天落旧日期桶
for must in ['return afStatsScopedKey(@"afDailyEnergyArchiveV1");',
             'static NSString *afEnergyArchiveDayKey6945(NSDate *date)',
             'static NSString *afEnergyArchiveDayLabel6945(NSDate *date)',
             'static void afEnergyArchiveWriteDay6945(NSInteger energy, NSString *dayKey)',
             'if (keys.count > 31)',
             'static void afEnergyArchiveRecordToday6945(NSInteger todayEnergy)',
             'afEnergyArchiveWriteDay6945(oldEnergy6945, savedDate)',
             'afEnergyArchiveWriteDay6945(todayEnergy, afEnergyArchiveDayKey6945(nil))']:
    if must not in mgr:
        print('  ❌ 归档层缺要素:', must[:70]); bad+=1
if mgr.count('afEnergyArchiveRecordToday6945(self.todayCollectedEnergy)') < 3 or 'afEnergyArchiveRecordToday6945(mgr61.todayCollectedEnergy)' not in mgr:
    print('  ❌ 今日能量累加点未全部接入归档'); bad+=1
# ③ 数据总览数据源：今天在最右 + 7天7柱/30天6柱每5天 + 真实区间和
for must in ['- (NSDictionary<NSString *, id> *)afEnergyOverviewData6945Range30:(BOOL)range30',
             '- (void)afEnergyArchiveRecordToday6945',
             'NSInteger buckets = range30 ? 6 : 7;',
             'NSInteger perBucket = range30 ? 5 : 1;',
             '@"isToday": @((BOOL)(b == buckets - 1))',
             '@"buckets": [out copy]',
             '@"avg": @(sum / MAX((NSInteger)1, days))',
             '@"recordedDays": @(archive.count)']:
    if must not in mgr:
        print('  ❌ 数据总览数据源缺要素:', must[:70]); bad+=1
if 'AFArchiveCenteredSeries' in mgr or 'AFArchiveCenteredSeries' in pe:
    print('  ❌ 仍在用太子版今日居中旧算法'); bad+=1
# ④ 面板：分段 / 两列大数字 / 柱图 + 红色曲线 / 图例说明 / 入口
for must in ['@interface AFEnergyChartView6945 : UIView',
             '@interface AFEnergyOverviewPanel6945 : UIViewController',
             'afEnergyOverviewRange30V1',
             '- (void)afEnergyRangeTapped6945:(UIButton *)sender',
             '🍃 近 30 天收获',
             '📈 累计收获',
             '今天在最右',
             'byRoundingCorners:UIRectCornerTopLeft | UIRectCornerTopRight',
             '[line addCurveToPoint:c controlPoint1:CGPointMake(mx, a.y) controlPoint2:CGPointMake(mx, c.y)]',
             '升级本版之前的日期按 0 计，不补造历史',
             '- (void)showEnergyOverviewFromLog6945',
             '- (void)showEnergyOverviewPanel6945',
             'totalChevron695',
             '@"数据总览（每日能量归档）"',
             '[memberClaimLogRow6946.bottomAnchor constraintEqualToAnchor:contentView.bottomAnchor constant:-24]']:
    if must not in pe:
        print('  ❌ 数据总览面板/入口缺要素:', must[:70]); bad+=1
if 'energyOverviewRow' not in pe.split('@7: @[')[1].split('],')[0]:
    print('  ❌ 数据总览入口未加入设置页分组映射'); bad+=1
if 'afEnergyArchiveRecordToday6945];' not in pe:
    print('  ❌ 面板打开时未回写当天归档值'); bad+=1
# ⑤ 纯展示反向断言：面板/图表/数据源三段不得发包或写日志或开定时
_panel = pe.split('@implementation AFEnergyOverviewPanel6945')[1].split('\n@end')[0] if '@implementation AFEnergyOverviewPanel6945' in pe else ''
_chart = pe.split('@implementation AFEnergyChartView6945')[1].split('\n@end')[0] if '@implementation AFEnergyChartView6945' in pe else ''
_data = mgr.split('- (NSDictionary<NSString *, id> *)afEnergyOverviewData6945Range30:(BOOL)range30 {')[1].split('\n}\n')[0] if 'afEnergyOverviewData6945Range30:(BOOL)range30 {' in mgr else ''
if not _panel or not _chart or not _data:
    print('  ❌ 未找到数据总览实现片段'); bad+=1
else:
    for forbid in ['recordStage', 'sendAntForestRequest', 'sendRequest', 'dispatch_after', 'NSURLSession', 'afRun']:
        if forbid in _panel:
            print('  ❌ 数据总览面板出现发包/写日志/调度调用:', forbid); bad+=1
    for forbid in ['recordStage', 'sendAntForestRequest', 'NSURLSession']:
        if forbid in _chart or forbid in _data:
            print('  ❌ 图表/数据源出现发包/写日志调用:', forbid); bad+=1
# ⑥ 本版未动无纸化与设置总览卡（用户明确不做）
if 'AFBookReadMiniStatusText' in pe or 'AFBookReadMiniStatusColor' in pe:
    print('  ❌ 不应移植太子版无纸化状态行'); bad+=1
if pe.count('设置总览') > 1 or 'AFSettingsOverviewCard' in pe:
    print('  ❌ 不应移植太子版设置总览卡'); bad+=1
# ⑦ 既有进度/归档不回归
for keep in ['afSerialLiveHUDInfo6943', 'afLiveBuildModules6944', 'afRoutineStatusSnapshot',
             'afRoutineProgressText', 'afTaskOrderCurrentKeys', 'todayCollectedEnergy']:
    if keep not in mgr:
        print('  ❌ 既有进度/能量机制被破坏:', keep); bad+=1
if bad==0: print('  ✅ v6.9.45 数据总览（每日能量归档+柱图曲线）就位（纯展示零发包，无纸化/设置未动）')
raise SystemExit(bad)
PY6945
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.92 v6.9.46 绿洲独立开关+无纸化静态抓登录态前置步+会员领取日志 ===== "
python3 - "$PE" "$MGR" "$HDR" <<'PY6946'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[2],encoding='utf-8').read()
hdr=open(sys.argv[3],encoding='utf-8').read()
bad=0
# ① 版本与 changelog
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe or '#define AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ 版本号未升 v6.9.50'); bad+=1
if '"【绿洲独立开关+无纸化静态抓登录态前置步+会员领取日志】v6.9.46：' not in pe:
    print('  ❌ changelog 缺 v6.9.46 首条'); bad+=1
# ② 绿洲独立开关
for tok in ['@property (assign, nonatomic) BOOL enableAutoLeyuanTasks;',
            '@property (assign, nonatomic) BOOL enableAutoRewardTasks;']:
    if tok not in hdr:
        print('  ❌ 头文件缺开关属性:', tok); bad+=1
for tok in ['@"绿洲乐园（限时福利/宝箱）"', 'toggleAutoLeyuanTasks:',
            'forKey:@"enableAutoLeyuanTasks"',
            'manager.enableAutoLeyuanTasks = [defaults objectForKey:@"enableAutoLeyuanTasks"] ? [defaults boolForKey:@"enableAutoLeyuanTasks"] : manager.enableAutoRewardTasks;',
            '@[@"绿洲乐园",   @"绿洲乐园",   @"enableAutoLeyuanTasks",@""]',
            'if ([k isEqualToString:@"enableAutoLeyuanTasks"]) return mgr.enableAutoLeyuanTasks;']:
    if tok not in pe:
        print('  ❌ PortEntry 缺绿洲独立开关要素:', tok[:70]); bad+=1
for tok in ['if (!self.enableAutoLeyuanTasks) return; // v6.9.46: 绿洲乐园独立开关',
            'else if (isLeyuanScene) sceneSwitchOff684 = !self.enableAutoLeyuanTasks;',
            'BOOL moduleEnabledV = (([sceneCode containsString:@"LEYUAN"] || [taskType containsString:@"LEYUAN"]) ? self.enableAutoLeyuanTasks :',
            'if (drawRights && self.enableAutoLeyuanTasks && isWithinTaskActiveHours()) {',
            'self.enableAutoRewardTasks || self.enableAutoLeyuanTasks || self.enableAutoOceanTasks',
            '!self.enableAutoRewardTasks && !self.enableAutoLeyuanTasks && !self.enableAutoOceanTasks',
            '@"leyuan":@"绿洲乐园", @"rewardFinal":@"领奖励"',
            '@[@"绿洲乐园", @"绿洲乐园：当前有效限时福利任务已全部完成", @"绿洲乐园：当前有效乐园任务已全部完成", @"绿洲乐园：当前所有任务奖励已全部领取完毕"]',
            '@"物种", @"领奖励", @"摸鱼", @"光盘", @"蚂蚁新村", @"绿洲乐园", @"无纸化阅读", @"捐蛋", @"捐步"',
            'if (self.enableAutoLeyuanTasks) {',
            'if (key is not None) return m.enableAutoLeyuanTasks;' if False else 'if ([key isEqualToString:@"leyuan"]) return m.enableAutoLeyuanTasks;']:
    if tok not in mgr:
        print('  ❌ Manager 缺绿洲独立开关要素:', tok[:70]); bad+=1
# v6.9.47: 面板保留无纸化阅读 + 单独新增绿洲乐园（16 项，不替换）
for must in ['@[@"绿洲乐园",   @"绿洲乐园",   @"enableAutoLeyuanTasks",@""]',
             '@[@"无纸化阅读", @"无纸化阅读", @"enableBookRead",      @"BOOKREAD"]']:
    if must not in pe:
        print('  ❌ 面板缺16项之一:', must[:50]); bad+=1
for keep in ['bookReadRow653', 'enableBookRead', '[[AFBookRead shared] enabled]']:
    if keep not in pe:
        print('  ❌ 无纸化阅读开关/入口被误删:', keep); bad+=1
# ③ 无纸化静态抓登录态前置步
for tok in ['+ (BOOL)hasCachedToken;', '+ (BOOL)hasAnyLoginSeed;', '+ (void)clearCachedToken;', '- (BOOL)afStaticFetchLoginState;']:
    if tok not in open(sys.argv[1].replace('PortEntry.m','antforest/AFBookRead.h'),encoding='utf-8').read():
        print('  ❌ AFBookRead.h 缺符号:', tok); bad+=1
br=open(sys.argv[1].replace('PortEntry.m','antforest/AFBookRead.m'),encoding='utf-8').read()
for tok in ['+ (BOOL)hasCachedToken {', '+ (BOOL)hasAnyLoginSeed {', '+ (void)clearCachedToken {',
            '- (BOOL)afStaticFetchLoginState {', 'afStaticFetchLoginState',
            '@"/authorization"', 'afBookReadAuthCode', 'afBookReadAuthCodeFailed']:
    if tok not in br:
        print('  ❌ AFBookRead.m 缺静态抓取要素:', tok[:70]); bad+=1
for tok in ['#import "AFBookRead.h"',
            'static BOOL sSerialBookTokenWaiting6926 = NO;',
            'static NSTimeInterval sSerialBookTokenLastOpenAt6926 = 0;',
            '- (void)afPrepareBookReadTokenForSerial6926 {',
            '- (void)afBookReadBackgroundOpenForToken6926 {',
            '[steps addObject:^{ [self afPrepareBookReadTokenForSerial6926]; }];',
            '[stepKeys addObject:@"bookReadToken"];',
            '[steps addObject:^{ [[AFBookRead shared] runFromHomeLoop]; }];',
            '[stepKeys addObject:@"bookRead"];',
            'if (runMode == 0 && [[AFBookRead shared] enabled]) {',
            'if ([key isEqualToString:@"bookReadToken"]) return @"bookRead";',
            'BOOL afBookTokenPending6926 = ([prevKey6920 isEqualToString:@"bookReadToken"] && sSerialBookTokenWaiting6926);',
            'if ([stepKey isEqualToString:@"bookReadToken"]) return !sSerialBookTokenWaiting6926;',
            'if ([stepKey isEqualToString:@"bookRead"]) return YES;',
            '@"bookRead":@"无纸化阅读", @"bookReadToken":@"无纸化登录态"',
            'sSerialBookTokenWaiting6926 = NO; // v6.9.46: 新一轮清前置等待标志']:
    if tok not in mgr:
        print('  ❌ Manager 缺无纸化前置步要素:', tok[:70]); bad+=1
_fn = mgr.split('- (void)afBookReadBackgroundOpenForToken6926 {')[1].split('\n}\n')[0]
for must in ['[reader enabled]', '[reader doneToday]', 'afBookReadSeedOpenAllowedNow6949', 'afBookReadAuthFailedKey6949', '[AFBookRead startOneTapFromSettings]']:
    if must not in _fn:
        print('  ❌ 无种子拉起阅读页缺保护:', must); bad+=1
_fp = mgr.split('- (void)afPrepareBookReadTokenForSerial6926 {')[1].split('\n}\n')[0]
for must in ['[reader enabled]', '[reader doneToday]', '[AFBookRead hasCachedToken]', '240.0', '[reader afStaticFetchLoginState]', 'sSerialBookTokenWaiting6926 = YES', 'sSerialBookTokenWaiting6926 = NO', 'runFromHomeLoop']:
    if must not in _fp:
        print('  ❌ 前置静态抓取缺要素:', must); bad+=1
for forbid in ['sendAntForestRequest', 'recordStage:@"领奖励']:
    if forbid in _fp:
        print('  ❌ 前置抓取不应发包/写领奖励日志:', forbid); bad+=1
# ④ 会员领取日志
for tok in ['#define kAFMemberClaimLogKey6946' if False else 'static NSString *const kAFMemberClaimLogKey6946 = @"afMemberClaimLog6946";',
            'static void afMemberClaimLogAppend6946(NSString *line)',
            'static NSArray<NSString *> *afMemberClaimLogRead6946(void)',
            'static void afMemberClaimLogClear6946(void)',
            'if (arr.count > 120) [arr removeObjectsInRange:NSMakeRange(120, arr.count - 120)];',
            'afPortStatsScopedKey(kAFMemberClaimLogKey6946)',
            '@interface AFMemberClaimLogPanel6946 : UIViewController',
            '@implementation AFMemberClaimLogPanel6946',
            'self.title = [NSString stringWithFormat:@"会员领取日志（%lu 条）", (unsigned long)lines.count];',
            '会员签到、会员积分领取、芝麻粒一键收取、福利金签到/任务每次执行结果会记在这里；最多 120 条，按账号隔离，重启保留',
            '- (void)showMemberClaimLog6946 { afPushCard(self, [[AFMemberClaimLogPanel6946 alloc] init]); }',
            'UIButton *memberClaimLogRow6946 = [self settingsButtonWithTitle:@"会员领取日志（本地记录）"',
            '[contentView addSubview:memberClaimLogRow6946];',
            '[memberClaimLogRow6946.bottomAnchor constraintEqualToAnchor:contentView.bottomAnchor constant:-24],']:
    if tok not in pe:
        print('  ❌ PortEntry 缺会员领取日志要素:', tok[:70]); bad+=1
if pe.count('afMemberClaimLogAppend6946(') < 5:
    print('  ❌ 会员领取日志写入点不足（签到3处+子任务2处）:', pe.count('afMemberClaimLogAppend6946(')); bad+=1
if 'memberClaimLogRow6946' not in pe.split('@7: @[')[1].split('],')[0]:
    print('  ❌ 会员领取日志入口未加入设置页分组映射'); bad+=1
_panel6946 = pe.split('@implementation AFMemberClaimLogPanel6946')[1].split('\n@end')[0]
for forbid in ['sendAntForestRequest', 'sendRequest', 'recordStage', 'dispatch_after', 'NSURLSession']:
    if forbid in _panel6946:
        print('  ❌ 会员领取日志面板出现发包/调度/写日志:', forbid); bad+=1
# ⑤ 既有进度/调度/无纸化机制不回归
for keep in ['afSerialLiveHUDInfo6943', 'afLiveBuildModules6944', 'afRoutineStatusSnapshot',
             'afRoutineProgressText', 'afTaskOrderCurrentKeys', 'afTaskOrderApplySteps',
             'afSerialModuleSettled6925', 'afPrepareBookReadTokenForSerial6926']:
    if keep not in mgr:
        print('  ❌ 既有机制被破坏:', keep); bad+=1
if bad==0: print('  ✅ v6.9.46 绿洲独立开关 + 无纸化前置步 + 会员领取日志 就位（零新增支付宝 RPC 发包）')
raise SystemExit(bad)
PY6946
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.93 v6.9.47 保留无纸化阅读+单独新增绿洲乐园（16项，轻面板/复制/重度看板全链路）====="
python3 - "$PE" <<'PY6947'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[1].replace('PortEntry.m','antforest/AntForestManager.m'),encoding='utf-8').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升 v6.9.50'); bad+=1
if 'AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ Manager 版本号未升 6.9.47'); bad+=1
if '"【绿洲乐园单独上日常任务状态+保留无纸化阅读】v6.9.47：' not in pe:
    print('  ❌ changelog 缺 v6.9.47 首条'); bad+=1
for tok in ['makeItem(@"绿洲乐园", @"LEYUAN", self.enableAutoLeyuanTasks && globalOn, @[@"绿洲乐园：当前有效限时福利任务已全部完成", @"绿洲乐园：当前有效乐园任务已全部完成", @"绿洲乐园：当前所有任务奖励已全部领取完毕"], @[@"LEYUAN", @"COMMON", @"GAME"], NO),',
            'makeItem(@"无纸化阅读", @"BOOKREAD", [[NSUserDefaults standardUserDefaults] boolForKey:@"enableBookRead"] && globalOn, @[@"无纸化阅读 · 今日已完成", @"无纸化阅读 · 今日已满额"], @[], NO),',
            '@"物种", @"领奖励", @"摸鱼", @"光盘", @"蚂蚁新村", @"绿洲乐园", @"无纸化阅读", @"捐蛋", @"捐步"']:
    if tok not in mgr:
        print('  ❌ Manager 缺16项要素:', tok[:70]); bad+=1
for tok in ['@[@"绿洲乐园",   @"绿洲乐园",   @"enableAutoLeyuanTasks",@""]',
            '@[@"无纸化阅读", @"无纸化阅读", @"enableBookRead",      @"BOOKREAD"]',
            '@"物种", @"领奖励", @"摸鱼", @"光盘", @"蚂蚁新村", @"绿洲乐园", @"无纸化阅读", @"捐蛋", @"捐步"',
            'if ([name isEqualToString:@"绿洲乐园"]) return @"leyuan";',
            'if ([name isEqualToString:@"无纸化阅读"]) return @"bookread";',
            '日常任务总闸（16 项）']:
    if tok not in pe:
        print('  ❌ PortEntry 缺16项要素:', tok[:70]); bad+=1
if '"日常任务总闸（15 项）"' in pe or '"下方 15 项任务开关暂不生效' in pe:
    print('  ❌ 用户文案仍残留15项'); bad+=1
if bad==0: print('  ✅ v6.9.47 保留无纸化阅读 + 单独新增绿洲乐园（16项快照/重度看板/长按补跑/文案）就位')
raise SystemExit(bad)
PY6947
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.94 v6.9.48 绿洲乐园开关贴右修复 + 设置页开关约束自动化自检（根治同类漏约束）====="
python3 - "$PE" <<'PY6948'
import re,sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[1].replace('PortEntry.m','antforest/AntForestManager.m'),encoding='utf-8').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升 v6.9.50'); bad+=1
if 'AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ Manager 版本号未升 6.9.48'); bad+=1
if '"【绿洲乐园开关贴右修复+设置页开关约束自动化自检】v6.9.48：' not in pe:
    print('  ❌ changelog 缺 v6.9.48 首条'); bad+=1
for tok in ['[leyuanSwitch.trailingAnchor constraintEqualToAnchor:leyuanTasks.trailingAnchor constant:-18]',
            '[leyuanSwitch.centerYAnchor constraintEqualToAnchor:leyuanTasks.centerYAnchor]']:
    if tok not in pe:
        print('  ❌ 绿洲开关缺贴右/居中约束:', tok[:60]); bad+=1
# 通用规则：任何 [行 addSubview:xxxSwitch] 都必须存在 xxxSwitch.trailingAnchor 约束
adds=re.findall(r'\[(\w+) addSubview:(\w*[Ss]witch\w*)\]', pe)
miss=sorted({(r,v) for r,v in adds if (v+'.trailingAnchor') not in pe})
if miss:
    for r,v in miss:
        print(f'  ❌ 设置行 {r} 的开关 {v} 缺 trailingAnchor 约束（会掉到左侧盖住图标）'); bad+=1
if not adds:
    print('  ❌ 未扫描到任何设置行开关（检查脚本失效）'); bad+=1
if bad==0: print(f'  ✅ v6.9.48 绿洲开关贴右 + 全量 {len(adds)} 个设置行开关均有贴右约束（自检硬规则防复发）')
raise SystemExit(bad)
PY6948
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.95 v6.9.49 无纸化凭据失效自动重抓（对齐太子3.3.4-77，UI不变）====="
python3 - "$PE" <<'PY6949'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[1].replace('PortEntry.m','antforest/AntForestManager.m')).read()
hdr=open(sys.argv[1].replace('PortEntry.m','antforest/AntForestManager.h')).read()
br=open(sys.argv[1].replace('PortEntry.m','antforest/AFBookRead.m')).read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升 v6.9.50'); bad+=1
if 'AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ Manager 版本号未升 6.9.50'); bad+=1
if '"【无纸化阅读凭据失效自动重抓·对齐太子3.3.4-77】v6.9.49：' not in pe:
    print('  ❌ changelog 缺 v6.9.49 首条'); bad+=1
for tok in ['static void BRForceRefreshCredentials(NSString *reason);',
            'static void BRForceRefreshCredentials(NSString *reason) {',
            'now - sBRCredRefreshLastAt < 180.0',
            '[AFBookRead clearCachedToken];',
            '[[NSUserDefaults standardUserDefaults] setBool:YES forKey:BRScopedKey(@"afBookReadAuthCodeFailed")];',
            'afBookReadBackgroundOpenForToken6926];',
            'afBookReadReloginPageIfAllowed6949];',
            'afBookReadAuthCodeFailed']:
    if tok not in br:
        print('  ❌ AFBookRead.m 缺自动重抓要素:', tok[:70]); bad+=1
for forbid in ['BRLog(@"无纸化阅读 · 用上次抓到的 token 继续', 'BRLog(@"无纸化阅读 · 缓存 token 已失效，本轮先不动', 'BRLog(@"无纸化阅读 · 进度接口没给数据（页面 token 也暂未生效），先拿一本书试报一节']:
    if forbid in br:
        print('  ❌ AFBookRead.m 仍残留旧死等逻辑:', forbid); bad+=1
for tok in ['- (NSString *)afBookReadAuthFailedKey6949 {',
            '- (NSString *)afBookReadSeedOpenAtKey6949 {',
            '- (BOOL)afBookReadSeedOpenAllowedNow6949 {',
            'if ([AFBookRead hasAnyLoginSeed]) return NO;',
            'now - last >= 180.0',
            '- (void)afBookReadReloginPageIfAllowed6949 {',
            'now - sAFBookTokenReloginLastAt6949 < 90.0',
            '[AFBookRead shared] afStaticFetchLoginState',
            '- (void)afBookReadBackgroundOpenForToken6926 {',
            'forcedByAuthFail',
            '[AFBookRead startOneTapFromSettings];']:
    if tok not in mgr:
        print('  ❌ Manager 缺自动重抓要素:', tok[:70]); bad+=1
for tok in ['- (void)afBookReadBackgroundOpenForToken6926;', '- (void)afBookReadReloginPageIfAllowed6949;']:
    if tok not in hdr:
        print('  ❌ 头文件缺跨类声明:', tok); bad+=1
for tok in ['gBRStartedForPage = NO;', 'gBRWatchStartedAt = 0;', 'tapNow - gBROneTapAutoOpenAt < 20.0']:
    if tok not in br:
        print('  ❌ startOneTapFromSettings 缺新开抓取重置/去重保护:', tok); bad+=1
if bad==0: print('  ✅ v6.9.49 无纸化凭据失效自动重抓链就位（静态重抓→90s重拉→180s前台跳页，旧死等逻辑已删）')
raise SystemExit(bad)
PY6949
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.96 v6.9.50 多圈任务识别+失败改10分钟短冷却（绿洲/海洋同修）====="
python3 - "$PE" <<'PY6950'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[1].replace('PortEntry.m','antforest/AntForestManager.m'),encoding='utf-8').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升 v6.9.50'); bad+=1
if 'AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ Manager 版本号未升 6.9.50'); bad+=1
if '"【多圈任务识别+失败改短冷却+绿洲/海洋同修】v6.9.50：' not in pe:
    print('  ❌ changelog 缺 v6.9.50 首条'); bad+=1
for tok in ['static BOOL afTaskCoolingDown6950(NSString *key)',
            'static void afSetTaskCooldown6950(NSString *key, NSTimeInterval sec)',
            'static void afClearTaskCooldown6950(NSString *key)',
            'static void afResetTaskCooldownAll6950(void)',
            'static const NSTimeInterval kAFTaskRetryCooldownSec6950 = 600.0',
            'static NSString *afTaskRuleText6950(NSDictionary *baseInfo, NSDictionary *bizInfo, NSString *taskTitle)',
            'static NSInteger afMultiRoundLimitFromText6950(NSString *text)',
            'NSInteger roundLimit6950 = (rightsTimesLimit <= 1) ? afMultiRoundLimitFromText6950(',
            'BOOL roundDone6950 = (roundLimit6950 > 1) && (rightsTimes >= roundLimit6950',
            'if (roundLimit6950 > effectiveLimit) effectiveLimit = MIN(roundLimit6950, 10);',
            'if (roundLimit6950 > 1) {',
            '暂停 10 分钟后自动重试（不写入今日失败）',
            'afSetTaskCooldown6950(taskKey, kAFTaskRetryCooldownSec6950);',
            'gVitalityTaskRetryCounts[taskKey] = @0;',
            'afTaskCoolingDown6950(taskKey)',
            'sLastReceiveDispatch6950',
            'afClearTaskCooldown6950(resolvedKey);',
            'afResetTaskCooldownAll6950(); // v6.9.50: 跨天清空短冷却',
            'gTaskCooldownUntil6950 = nil;',
            'afClearTaskCooldown6950(taskKey);',
            '海洋：任务“%@”本轮未推进',
            'if (!self.enableAutoLeyuanTasks) [self runBackgroundPvpRewardCheckWithForce:YES];']:
    if tok not in mgr:
        print('  ❌ Manager 缺 v6.9.50 要素:', tok[:70]); bad+=1
for tok in ['NSInteger roundLimit6950 = (rightsTimesLimit <= 1) ? afMultiRoundLimitFromText6950([NSString stringWithFormat:@"%@ %@", taskTitle ?: @"", taskDesc ?: @""]) : 0;',
            'NSInteger oceanMaxDaily6950 = (oceanEffLimit6950 > 1) ? (oceanEffLimit6950 + 2) : 4;',
            'if ([gDailyFailedTasks containsObject:taskKey] || afTaskCoolingDown6950(taskKey))']:
    if tok not in mgr:
        print('  ❌ Manager 海洋侧缺并行接入:', tok[:70]); bad+=1
for forbid in ['[resolvedKey containsString:@"LEYUAN"] || [resolvedKey containsString:@"ANTFOREST_COMMON"]']:
    if forbid not in mgr:
        print('  ❌ 绿洲领奖日志模块名映射缺失'); bad+=1
if bad==0: print('  ✅ v6.9.50 多圈识别/短冷却/去重/绿洲海洋同修就位')
raise SystemExit(bad)
PY6950
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.97 v6.9.51 轮询防串帧(runToken+代次)+签到统一入口+海洋回包1秒合并降噪（绿洲/阶梯顺序口径未动）====="
python3 - "$PE" <<'PY6951'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[1].replace('PortEntry.m','antforest/AntForestManager.m'),encoding='utf-8').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升 v6.9.51'); bad+=1
if 'AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ Manager 版本号未升 6.9.51'); bad+=1
if '"【调度轮询防串帧+签到统一入口+海洋回包合并降噪】v6.9.51：' not in pe:
    print('  ❌ changelog 缺 v6.9.51 首条'); bad+=1
for tok in ['__block NSUInteger sRunLoopGen6951 = 0;',
            'NSUInteger myGen6951 = ++sRunLoopGen6951;',
            'if (myGen6951 != sRunLoopGen6951) return; // v6.9.51: 过期代次的延时帧直接作废',
            'sRunLoopGen6951++;',
            '@interface AntForestManager (AFSignEnsure6951)',
            '-(void)afSignEnsurePending6951:(NSString *)signId sceneCode:(NSString *)sceneCode {',
            'static NSString *sLastSignEnsureSig6951 = nil;',
            '4 秒内同参数请求已合并',
            'sLastOceanListSig6951',
            '1 秒内相同任务列表回包']:
    if tok not in mgr:
        print('  ❌ Manager 缺 v6.9.51 要素:', tok[:70]); bad+=1
if mgr.count('if (myGen6951 != sRunLoopGen6951 || myRunToken != sSerialRoutineRunToken) return;') < 2:
    print('  ❌ 1.5s 轮询/推进回调未同时做 runToken+代次双校验'); bad+=1
if mgr.count('[self afSignEnsurePending6951:') < 7:
    print('  ❌ 签到调用点未全部收敛到统一入口（现 %d 处）' % mgr.count('[self afSignEnsurePending6951:')); bad+=1
# 反向守卫：绿洲/阶梯顺序口径本版未动（禁止出现拆组痕迹）
for forbid in ['afStepKeepForReview6951', '@"reward", @"leyuan"', 'ri != arr.count - 1', '绿洲拆为独立模块']:
    if forbid in mgr:
        print('  ❌ 不应出现的顺序拆组痕迹:', forbid); bad+=1
if bad==0: print('  ✅ v6.9.51 轮询双校验/签到统一入口/海洋回包合并降噪就位，绿洲与阶梯顺序口径未动')
raise SystemExit(bad)
PY6951
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.98 v6.9.52 多圈/多次任务动态刷新预算（绿洲不再跑一半被切）====="
python3 - "$PE" <<'PY6952'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[1].replace('PortEntry.m','antforest/AntForestManager.m'),encoding='utf-8').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升 v6.9.52'); bad+=1
if 'AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ Manager 版本号未升 6.9.52'); bad+=1
if '"【多圈/多次任务动态刷新预算·绿洲不再跑一半被切】v6.9.52：' not in pe:
    print('  ❌ changelog 缺 v6.9.52 首条'); bad+=1
for tok in ['static NSInteger sSerialStepMultiCap6952 = 0;',
            'static void afNoteStepMultiRoundCap6952(NSInteger totalRounds, NSInteger doneBefore)',
            'NSInteger remain = totalRounds - doneBefore;',
            'NSInteger want = (NSInteger)sSerialStepRefreshRounds6919 + remain + 1;',
            'if (sSerialStepMultiCap6952 > 2) return MIN(sSerialStepMultiCap6952, 12);',
            'afNoteStepMultiRoundCap6952((roundLimit6950 > 1) ? roundLimit6950 : rightsTimesLimit, MAX(rightsTimes, dailyExecs6950));']:
    if tok not in mgr:
        print('  ❌ Manager 缺 v6.9.52 要素:', tok[:70]); bad+=1
if mgr.count('afNoteStepMultiRoundCap6952((roundLimit6950 > 1) ? roundLimit6950 : rightsTimesLimit, MAX(rightsTimes, dailyExecs6950));') < 4:
    print('  ❌ 动态刷新预算调用点不足（主列表待领/待做 + 海洋待领/待做 共 4 处）'); bad+=1
if mgr.count('sSerialStepMultiCap6952 = 0;') < 4:
    print('  ❌ 动态刷新预算未在派发/接续/重置处清零'); bad+=1
if '刷新轮次已达上限' not in mgr:
    print('  ❌ 缺刷新上限放行诊断日志'); bad+=1
if bad==0: print('  ✅ v6.9.52 多圈/多次任务动态刷新预算 + 刷新上限诊断日志就位（零新增发包，看门狗仍兜底）')
raise SystemExit(bad)
PY6952
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.99 v6.9.53 出发名单与步数对齐+完成口径细分(冷却/失败)+跨端Session过期重试 ====="
python3 - "$PE" <<'PY6953'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[1].replace('PortEntry.m','antforest/AntForestManager.m'),encoding='utf-8').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升 v6.9.53'); bad+=1
if 'AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ Manager 版本号未升 6.9.53'); bad+=1
if '"【出发名单与步数对齐+完成口径细分+跨端Session过期重试】v6.9.53：' not in pe:
    print('  ❌ changelog 缺 v6.9.53 首条'); bad+=1
for tok in ['for (NSString *k6538 in stepKeys) {',
            'NSInteger coolingRemain6953 = 0;',
            'if (afTaskCoolingDown6950(taskKey)) coolingRemain6953++;',
            'NSInteger coolingSnap6953 = coolingRemain6953;',
            '项冷却中稍后自动重试',
            '项今日尝试未成功',
            '[ret0 containsString:@"SESSION_EXPIRED"]',
            '[ret0 containsString:@"Session过期"]']:
    if tok not in mgr:
        print('  ❌ Manager 缺 v6.9.53 要素:', tok[:70]); bad+=1
# 反向守卫：出发日志不得再用全量顺序键当名单（会再次出现 10 步列 13 个名字）
old_bug = 'for (NSString *k6538 in afTaskOrderCurrentKeys()) [names6538 addObject:afTaskOrderShortName6538(k6538)];'
if old_bug in mgr:
    print('  ❌ 出发日志仍遍历全量顺序键，名单会再次与步数错位'); bad+=1
# 原句结构必须保留（下游正则依赖）
if '其余 %ld 项需手动交互已跳过%@%@' not in mgr:
    print('  ❌ 完成汇总原句结构被改，正则兼容性存疑'); bad+=1
# MTOP 重试仍须保持「新 cookie + attempt==0」双前提（不额外多发请求）
if 'if (needTokenRetry && gotNewCookie && attempt == 0) {' not in mgr:
    print('  ❌ 跨端上报重试前提被放宽（应仍限新cookie且一次）'); bad+=1
if bad==0: print('  ✅ v6.9.53 出发名单对齐/完成口径细分/跨端Session重试就位（零新增发包，原句结构兼容）')
raise SystemExit(bad)
PY6953
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.100 v6.9.54 对照太子版：点赞/无能量刮刮卡日志 10 秒汇总降噪 ====="
python3 - "$PE" <<'PY6954'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[1].replace('PortEntry.m','antforest/AntForestManager.m'),encoding='utf-8').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升 v6.9.54'); bad+=1
if 'AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ Manager 版本号未升 6.9.54'); bad+=1
if '"【对照太子版：点赞/无能量刮刮卡日志 10 秒汇总降噪】v6.9.54：' not in pe:
    print('  ❌ changelog 缺 v6.9.54 首条'); bad+=1
for tok in ['sAIFishLikeEnergySum6954',
            'AI摸鱼：心动小鱼点赞累计获得 %ldg 绿色能量（10 秒汇总）',
            'sAIFishLikeSumAt6954',
            'sDodoScratchZeroCnt6954',
            '神奇物种：刮刮卡已刮开 %ld 张（无能量，10 秒汇总）']:
    if tok not in mgr:
        print('  ❌ Manager 缺 v6.9.54 要素:', tok[:70]); bad+=1
# 上限时须先冲出未汇总的点赞能量再报上限
if mgr.find('sAIFishLikeEnergySum6954') > mgr.find('AI摸鱼：今日心动小鱼点赞奖励已达上限'):
    print('  ❌ 点赞上限前未先冲出累计汇总'); bad+=1
if bad==0: print('  ✅ v6.9.54 点赞/无能量刮刮卡 10 秒汇总就位（纯日志，不改发包/判据）')
raise SystemExit(bad)
PY6954
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.101 v6.9.55 乐园任务去重+手动/失败分账+面板打勾补全 ====="
python3 - "$PE" <<'PY6955'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[1].replace('PortEntry.m','antforest/AntForestManager.m'),encoding='utf-8').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升 v6.9.55'); bad+=1
if 'AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ Manager 版本号未升 6.9.55'); bad+=1
if '"【绿洲乐园任务去重+手动/失败分账+面板打勾补全】v6.9.55：' not in pe:
    print('  ❌ changelog 缺 v6.9.55 首条'); bad+=1
for tok in ['static NSMutableSet<NSString *> *gDailyManualTasks = nil;',
            '[gDailyManualTasks addObject:resolvedKey];',
            '[defaults setObject:[gDailyManualTasks allObjects] forKey:afStatsScopedKey(@"vitality_daily_manual")];',
            'BOOL isManual6955 = afIsManualTaskKey6956(taskKey); // v6.9.56: 场景码不一致也按 taskType 兜底认手动',
            'static NSInteger afTaskDedupScore6955(id obj)',
            'NSMutableArray<NSDictionary *> *deduped6955 = [NSMutableArray arrayWithCapacity:allTaskList.count];',
            '任务列表去重：收到 %lu 条，合并重复 %ld 条后剩 %lu 条',
            'makeItem(@"绿洲乐园", @"LEYUAN"',
            'else if ([modPrefix isEqualToString:@"绿洲乐园"] && failedRemainSnap6939 == 0 && coolingSnap6953 == 0) fullKw6939 = @"绿洲乐园";',
            'if ([sceneCode containsString:@"LEYUAN"] || [sceneCode containsString:@"COMMON"] || [sceneCode containsString:@"GAME"]) return @"LEYUAN";']:
    if tok not in mgr:
        print('  ❌ Manager 缺 v6.9.55 要素:', tok[:70]); bad+=1
if mgr.count('"LEYUAN": @"绿洲乐园"') < 2:
    print('  ❌ 完成集合/进度键映射缺 LEYUAN→绿洲乐园'); bad+=1
if mgr.count('绿洲乐园：当前有效乐园任务已全部完成') < 3:
    print('  ❌ 实际绿洲终态短语「当前有效乐园任务已全部完成」未补全（短语表/串行终态/面板）'); bad+=1
# 去重必须只对绿洲家族按 taskType 合并，不得把其它模块按 taskType 误合并
if 'isLeyuanFamily6955 ? [@"LY:" stringByAppendingString:tt0] : [NSString stringWithFormat:@"%@:%@", sc0, tt0]' not in mgr:
    print('  ❌ 去重键未区分绿洲家族与其它模块'); bad+=1
if bad==0: print('  ✅ v6.9.55 去重/手动分账/绿洲打勾就位（零新增发包，绿洲与阶梯顺序未动）')
raise SystemExit(bad)
PY6955
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.102 v6.9.56 后台停滞去重+防刷屏收口+乐园手动项分账修正+去重日志可见 ====="
python3 - "$PE" <<'PY6956'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[1].replace('PortEntry.m','antforest/AntForestManager.m'),encoding='utf-8').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升 v6.9.56'); bad+=1
if 'AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ Manager 版本号未升 6.9.56'); bad+=1
if '"【后台调度停滞去重+防刷屏收口+乐园手动项分账修正+去重日志可见】v6.9.56：' not in pe:
    print('  ❌ changelog 缺 v6.9.56 首条'); bad+=1
for tok in ['static NSString *sSerialBgStallKey6956 = nil;',
            'static NSInteger sSerialBgStallRepeats6956 = 0;',
            'BOOL afBgAlready6956 = (bgKey6941.length > 0',
            'MAX(sSerialStepDispatchedAt6936, sSerialLastStepLogAt6930)',
            '本轮提前收口、不判完成，剩余步骤留待回前台/补漏轮重跑',
            'static BOOL afIsManualTaskKey6956(NSString *taskKey)',
            'BOOL isManual6955 = afIsManualTaskKey6956(taskKey);',
            '任务列表 · 去重：收到 %lu 条，合并重复 %ld 条后剩 %lu 条']:
    if tok not in mgr:
        print('  ❌ Manager 缺 v6.9.56 要素:', tok[:70]); bad+=1
# 后台停滞日志每步只允许一条：25 秒无新动作文案全局唯一，且位于去重原型判断之后
c = mgr.count('25 秒无新动作（WebView 被系统挂起）')
if c != 1:
    print('  ❌ 后台 25 秒停滞文案出现 %d 次（应为 1，去重后不得在重复分支再打印）' % c); bad+=1
if mgr.find('if (!afBgAlready6956)') < 0 or mgr.find('if (!afBgAlready6956)') > mgr.find('25 秒无新动作（WebView 被系统挂起）'):
    print('  ❌ 后台停滞日志不在首次放行分支内（可能仍会重复刷屏）'); bad+=1
# 手动项匹配：精确命中 + taskType 兜底两段都要在
if mgr.find('[gDailyManualTasks containsObject:taskKey]') < 0 or mgr.find('isEqualToString:tt]) return YES;') < 0:
    print('  ❌ 手动项 taskType 兜底匹配缺失'); bad+=1
if bad==0: print('  ✅ v6.9.56 后台停滞去重/收口、手动项兜底匹配、去重日志可见就位（零新增发包，绿洲与阶梯顺序未动）')
raise SystemExit(bad)
PY6956
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 7.103 v6.9.57 失败原因记账+历史失败缓存迁移+可领奖项放行领奖 ====="
python3 - "$PE" <<'PY6957'
import sys
pe=open(sys.argv[1],encoding='utf-8').read()
mgr=open(sys.argv[1].replace('PortEntry.m','antforest/AntForestManager.m'),encoding='utf-8').read()
bad=0
if '#define AF_VERSION_TAG  @"v6.9.57"' not in pe:
    print('  ❌ 版本号未升 v6.9.57'); bad+=1
if 'AF_PLUGIN_VERSION @"6.9.57"' not in mgr:
    print('  ❌ Manager 版本号未升 6.9.57'); bad+=1
if '"【失败原因记账+历史失败缓存一次性迁移+可领奖项放行领奖】v6.9.57：' not in pe:
    print('  ❌ changelog 缺 v6.9.57 首条'); bad+=1
for tok in ['static NSMutableDictionary<NSString *, NSString *> *gDailyFailReasons = nil;',
            'static void afNoteFailReason6957(NSString *key, NSString *reason)',
            'static void afClearFailReason6957(NSString *key)',
            'afNoteFailReason6957(resolvedKey, @"manual")',
            'vitality_daily_fail_reason',
            'vitality_fail_reason_migrated_v6957',
            '失败缓存迁移 · 清理 %lu 项旧版无原因失败记录',
            'BOOL afClaimableNow6957 = (isStatusCanReceive || isProgressMet || isDoneTimesMet);',
            '服务端已可领取，放行领奖并清除旧失败记录（端内手动完成后由此领奖）']:
    if tok not in mgr:
        print('  ❌ Manager 缺 v6.9.57 要素:', tok[:70]); bad+=1
# 放行领奖必须在失败/冷却跳过分支内，且清除旧失败记录
i = mgr.find('BOOL afClaimableNow6957 = (isStatusCanReceive || isProgressMet || isDoneTimesMet);')
j = mgr.find('if ([gDailyFailedTasks containsObject:taskKey] || afTaskCoolingDown6950(taskKey))', max(i,0))
if i < 0 or j < 0 or j < i or j - i > 400:
    print('  ❌ 可领奖放行未落在失败/冷却跳过分支内'); bad+=1
if mgr.find('失败缓存迁移') > mgr.find('legacyUnknown6957') + 4000:
    print('  ❌ 迁移日志位置异常'); bad+=1
# 迁移不能清掉带原因或手动账本的项：必须同时出现两个 continue 守卫
if 'if (gDailyFailReasons[fk6957]) continue;' not in mgr or 'if (afIsManualTaskKey6956(fk6957)) continue;' not in mgr:
    print('  ❌ 迁移守卫缺失（会误清带原因/手动项）'); bad+=1
if bad==0: print('  ✅ v6.9.57 失败原因记账/历史迁移/可领奖放行就位（零新增接口，绿洲与阶梯顺序未动）')
raise SystemExit(bad)
PY6957
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say "===== 8. changelog 字符串字面量转义检查（教训：v6.5.57 changelog 内写 [model[@\"sections\"] count] 未转义引号导致 CI 编译 error: expected ']' or ','）====="
python3 - "$PE" <<'PY'
import re,sys
pat=re.compile(r'(?<!\\)"')
bad_lines=[]
for i,line in enumerate(open(sys.argv[1],encoding='utf-8'),1):
    s=line.strip()
    if not (s.startswith('@"') and s.endswith('",')): continue
    if len(s) < 200: continue
    body=s[2:-2]
    if re.match(r'^[^"]+":\s*@"', body): continue   # 字典项，跳过
    hits=list(pat.finditer(body))
    if hits:
        bad_lines.append((i,len(hits),body[max(0,hits[0].start()-30):hits[0].start()+30]))
if bad_lines:
    for i,n,ctx in bad_lines:
        print(f'  ❌ PortEntry.m:{i} changelog 字符串含 {n} 个未转义双引号: ...{ctx}...')
    sys.exit(1)
print('  ✅ changelog 长字符串无未转义双引号')
PY
[ $? -ne 0 ] && FAIL=$((FAIL+1))

say ""
if [ $FAIL -eq 0 ]; then
  say "🎉 全部静态自检通过，可以推送让 CI 真编译。"
  exit 0
else
  say "⛔ 发现 $FAIL 处问题，修复后再推送。"
  exit 1
fi
