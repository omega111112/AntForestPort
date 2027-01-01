//
//  AntForestManager.h
//  antforest
//
//  Created by walt-chenp.
//

#import <Foundation/Foundation.h>
#import <WebKit/WebKit.h>
#import "PSDJsBridge.h"

#ifndef ENABLE_PROBE_LOGS
#define ENABLE_PROBE_LOGS 0
#endif

NS_ASSUME_NONNULL_BEGIN

// v6.0.0 移植：内存守护类接口（实现在 AntForestManager.m 末尾）
@interface AFMemGuard511 : NSObject
+ (instancetype)shared;
- (void)startMonitoring;
- (BOOL)shouldSkipHeavy;
- (NSUInteger)cleanupCacheNow;
- (NSString *)statusText;
- (void)setMasterOn:(BOOL)on;
- (void)setDeepOn:(BOOL)on;
- (void)setLevel:(NSInteger)level;
- (BOOL)masterOn;
- (BOOL)deepOn;
- (NSInteger)level;
@end

@interface AntForestManager : NSObject <WKNavigationDelegate>

+(AntForestManager *)sharedInstance;
+ (NSString *)getNumberRandom:(int)count;
+ (NSLock*)sharedLock;
+ (NSString *)extractNameFromDictionary:(NSDictionary *)dict;
+ (NSString *)extractUserIdFromDictionary:(NSDictionary *)dict;
+ (nullable NSString *)extractAvatarURLFromDictionary:(NSDictionary *)dict;

@property(nonatomic,strong,nullable) PSDJsBridge* jsBridge;
// 领奖励/寻宝页专用桥接；若未独立打开则兜底复用森林首页桥接。
@property(nonatomic,strong,nullable) PSDJsBridge* rewardTaskBridge;
@property(nonatomic,copy) NSString* rewardTaskH5Url;
@property(nonatomic,copy,nullable) void (^bridgeProbeHandler)(void);
-(void)probeAndRestoreBridges;
@property(nonatomic,strong,nullable) WKWebView *silentBrowseWebView;
@property(nonatomic,strong) NSMutableDictionary *friendsBubbles; //存储的是未到时间的能量球
@property(nonatomic,strong) NSMutableDictionary *friendsName; //
@property(nonatomic,strong) NSMutableDictionary *friendsRank; //
@property(nonatomic,strong) NSMutableArray *logRecord;
@property(atomic) NSInteger totalCollectedEnergy; //总收集能量
@property(atomic) NSInteger todayCollectedEnergy;

@property (nonatomic, strong) NSTimer *autoCollectTimer; //后台任务定时器
@property(nonatomic, copy, nullable) NSString *lastCleanedOceanUserId;
@property (nonatomic, strong) NSTimer *scheduledCollectTimer;
@property (nonatomic, strong) NSTimer *scheduledWaterTimer;

@property (assign, nonatomic) BOOL enableAutoCollect; //允许自动收集则自动开启后台模式
@property (assign, nonatomic) NSInteger collectSpeedMode; // 收取节奏档位：0=安全防风控档（默认），1=均衡提速档，2=极速全速档
@property (assign, nonatomic) BOOL enableSelfCollect;
@property (assign, nonatomic) BOOL enableAutoRain;
@property (assign, nonatomic) BOOL enableAutoEarn;
@property (assign, nonatomic) BOOL enableAutoRevive;
@property (nonatomic, copy) NSString *reviveStartTime; // 自动复活生效开始时刻 HH:mm，默认 06:00
@property (nonatomic, copy) NSString *reviveEndTime;   // 自动复活生效结束时刻 HH:mm，默认 23:59
@property (assign, nonatomic) NSInteger reviveDailyLimit; // 自动复活每日上限，默认 6
@property (assign, nonatomic) BOOL enableBackgroundLoop;
// 全局自动化总开关（关闭后包括收取在内全部停止）
@property (assign, nonatomic) BOOL enableGlobalAutomation;
// 12 项日常任务总闸（关着时任务不发请求）
@property (assign, nonatomic) BOOL enableDailyTasks;
// 夜间降频（00:35~06:50 降低庄园巡检与森林扫描频率）
@property (assign, nonatomic) BOOL enableLateNightThrottle;
// 定时关闭全局自动化（默认 23:00，到点关闭全局开关并停真后台）
@property (assign, nonatomic) BOOL enableScheduledGlobalShutdown;
@property (nonatomic, copy) NSString *scheduledGlobalShutdownTime;
@property (nonatomic, strong, nullable) NSTimer *scheduledGlobalShutdownTimer;
// 日志保留条数上限
@property (assign, nonatomic) NSInteger logRetentionLimit;
@property (assign, nonatomic) BOOL enableScheduledCollect;
@property (nonatomic, strong) NSArray<NSString *> *scheduledTimes;
@property (assign, nonatomic) BOOL enableAutoWater;
@property (assign, nonatomic) BOOL enableWaterOnLaunch;
@property (assign, nonatomic) BOOL waterReminderEnabled;
@property (nonatomic) NSInteger waterEnergyId;
@property (nonatomic, strong) NSArray<NSString *> *waterFriendIds;
@property (nonatomic, strong) NSArray<NSString *> *waterScheduledTimes;
@property (nonatomic, strong) NSArray<NSString *> *energyRainGrantFriends; // 能量雨赠送好友名单（方式B：仅赠送已选好友）
@property (assign, nonatomic) BOOL enableManorHire; // 蚂蚁庄园自动雇佣好友小鸡独立开关（知遥版默认开启，用户自行决定）
@property (nonatomic, strong) NSArray<NSString *> *manorHireFriendIds; // 蚂蚁庄园手动指定雇佣好友名单（为空时自动从庄园好友榜雇佣）
@property (assign, nonatomic) NSInteger manorHireCount; // 雇佣小鸡数量上限（1-2，默认 2）
@property (assign, nonatomic) NSInteger manorHireMode; // 雇佣模式：0=名单优先（好友榜兜底） 1=仅指定名单 2=好友榜优先
@property (assign, nonatomic) NSInteger manorHireMinFoodStock; // 最低饲料存量门槛，0=不限制

// v6.8.7: 庄园 V781 扩展细粒度开关与参数（对齐薛 3.3.3(815)，默认全开，可在「蚂蚁庄园设置」单独关闭）
@property (assign, nonatomic) BOOL enableManorFamily; // 亲密家庭签到/任务/权益
@property (assign, nonatomic) BOOL enableManorKitchenAI; // AI 厨房做饭与任务领奖
@property (assign, nonatomic) BOOL enableManorMakeSnack; // 零食机做面包
@property (assign, nonatomic) NSInteger manorMakeSnackReserveFood; // 做面包保留饲料下限（v6.9.42 起默认 180g，对齐上游只留一顿保底）
@property (assign, nonatomic) NSInteger manorMakeSnackEarliestHour; // 做面包最早允许小时（0=不限）
@property (assign, nonatomic) BOOL enableManorLeyuanGames; // 小鸡乐园改分与游戏任务
@property (assign, nonatomic) BOOL enableManorLeyuanMall; // 乐园集市与庄园游戏中心宝箱
@property (assign, nonatomic) BOOL enableManorLeyuanOptional; // 乐园限定活动做任务与领奖
@property (assign, nonatomic) BOOL enableManorChickenSleep; // 小鸡睡眠/叫醒（仅在设定时段内）
@property (nonatomic, copy) NSString *manorSleepTime; // 小鸡睡眠开始时间 HH:mm（默认 22:00）
@property (assign, nonatomic) NSInteger manorSleepMinutes; // 睡眠时长分钟（默认 480）

@property (assign, nonatomic) BOOL enableCleanOcean; // 神奇海洋自动清理海域与找拼图
@property (assign, nonatomic) BOOL enableAutoOceanTasks; // 神奇海洋自动做任务与领拼图
@property (nonatomic, weak) id oceanBridge; // 神奇海洋 H5 Bridge
@property (nonatomic, copy) NSString *oceanH5Url; // 神奇海洋当前 URL
@property (nonatomic, weak) id aiFishBridge; // AI摸鱼 H5 Bridge
@property (nonatomic, copy) NSString *aiFishH5Url; // AI摸鱼当前 URL
@property (nonatomic, weak) id dodoBridge; // 神奇物种 H5 Bridge
@property (nonatomic, copy) NSString *dodoH5Url; // 神奇物种当前 URL
@property (nonatomic, weak) id farmBridge; // 芭芭农场 H5 Bridge
@property (nonatomic, copy) NSString *farmH5Url; // 芭芭农场当前 URL
@property (nonatomic, weak) id goldenBeanBridge; // 金豆夺宝 H5 Bridge
@property (nonatomic, copy) NSString *goldenBeanH5Url; // 金豆夺宝当前 URL
@property (nonatomic, weak) id monopolyBridge; // 新版保护地大富翁 H5 Bridge
@property (nonatomic, copy) NSString *monopolyH5Url; // 新版保护地当前 URL
@property (nonatomic) BOOL monopolyDrawerOpened; // 本次进入保护地是否已呼出过步数抽屉
@property (nonatomic, weak) id lotteryBridge; // 森林寻宝 H5 Bridge
@property (nonatomic, copy) NSString *lotteryH5Url; // 森林寻宝当前 URL
@property (assign, nonatomic) BOOL enableAutoPatrol; // 旧版保护地自动巡护与物种合成派遣
@property (assign, nonatomic) BOOL enableAutoPatrolNew; // 新版保护地大富翁自动掷骰子与任务
@property (assign, nonatomic) BOOL enableAutoRewardTasks; // 任务中心自动签到、做任务与领奖励
@property (assign, nonatomic) BOOL enableAutoLeyuanTasks; // v6.9.46: 绿洲乐园（限时福利/宝箱）独立开关，默认继承旧领奖励开关一次
@property (nonatomic, copy) NSString *rewardTaskStartTime; // 领奖励等日常任务每日开始时间，格式 HH:mm，默认 @"07:00"
@property (assign, nonatomic) BOOL enableAutoAIFish; // AI摸鱼自动任务与摸鱼次数
@property (assign, nonatomic) BOOL enableAutoDodoTasks; // 神奇物种自动做任务与领抽卡道具
@property (assign, nonatomic) BOOL enableAutoFarmTasks; // 芭芭农场做任务集肥料与小鸡肥料自动领取
@property (assign, nonatomic) BOOL enableAutoGoldenBean; // 金豆夺宝（零消耗自动攒支金豆并联动农场抽抽乐）
@property (assign, nonatomic) BOOL enableAutoManor; // 蚂蚁庄园全自动日常（签到、小课堂答题、领饲料、喂小鸡与收肥料）
@property (assign, nonatomic) BOOL enableAutoEcoLife; // 光盘行动与绿色生活打卡（森林首页后台纯 RPC）
@property (nonatomic, weak) id manorBridge; // 蚂蚁庄园 H5 Bridge
@property (nonatomic, copy) NSString *manorH5Url; // 蚂蚁庄园当前 URL
@property (nonatomic, copy) NSString *lastManorFarmId; // 庄园 ID
@property (nonatomic, copy) NSString *lastManorAnimalId; // 小鸡 ID
@property (nonatomic) BOOL isManorChickenEating; // 小鸡当前是否正在进食中
@property (nonatomic) NSInteger lastManorFoodStock; // 背包饲料存量
@property (nonatomic) NSInteger lastManorFoodStockLimit; // 背包饲料存量上限
@property (nonatomic, copy) NSString *lastManorManureCollectDate; // 最近一次收取小鸡肥料的日期
@property (nonatomic) BOOL manorTaskPanelOpened; // 是否已打开领饲料面板
@property (atomic, assign) BOOL isScanRunning; // 扫描进行中独占锁
@property (atomic, assign) NSTimeInterval lastScanStartTime; // 本轮扫描启动时间戳（用于超时熔断）
@property (assign, nonatomic) int failedTimes; //未成功收取能量的次数
@property(atomic) NSTimeInterval collectInterval; //takeLook时间间隔

@property (strong, nonatomic) NSString* myUserId; //我自己的ID
@property (nonatomic, copy) NSString *lastRpcOperationType; // 最近一次发起的 RPC operationType
@property (nonatomic, copy, nullable) NSString *lastSilentRankCallbackId; // 最近一次后台发起的静默排行榜 callbackId
@property (nonatomic, assign) NSInteger lastRankFetchedIndex; // 最近一次拉取的排行榜分页游标
@property (nonatomic, assign) NSTimeInterval lastSilentTaskTransitTimestamp; // 最近一次静默打开外链任务的时间戳
@property (nonatomic, assign) NSTimeInterval lastPkInteractionTime; // 最近一次用户交互PK榜的时间戳

-(BOOL)isAnimalEnergyCollectedTodayForCode:(NSString *)code name:(NSString *)name;
-(void)markAnimalEnergyCollectedTodayForCode:(NSString *)code name:(NSString *)name reason:(NSString *)reason;
-(void)checkAndResetTodayEnergyIfNeeded;
-(void)collectMaturedWaitingBubbles;
-(void)startAutoCollectTimerWithInterval:(NSTimeInterval)interval;
-(void)startScheduledCollectTimer;
-(void)startScheduledWaterTimer;
-(void)receiveAnimalPartnerEnergy;
-(void)queryUsingCreatureInfo;
-(void)collectMonopolyCreatureEnergyWithCode:(NSString *)creatureCode shortDay:(NSString *)shortDay energy:(NSInteger)energy name:(NSString *)name;
-(void)receiveAnimalEnergyWithPropId:(NSString *)propId propType:(NSString *)propType animalId:(NSString *)animalId;
-(void)receiveAnimalEnergyWithPropId:(NSString *)propId propType:(NSString *)propType animalId:(NSString *)animalId energy:(NSInteger)energy name:(NSString *)name isCollected:(BOOL)isCollected;
-(void)stopAutoCollectTimer;
-(void)setGlobalAutomationEnabled:(BOOL)enabled persist:(BOOL)persist;
-(void)startScheduledGlobalShutdownTimer;
-(void)checkScheduledGlobalShutdown;
-(NSString *)scheduledGlobalShutdownStatusText;
-(NSString *)scheduledShutdownTimeString;
-(void)runBackgroundPvpRewardCheckWithForce:(BOOL)force;
-(void)sendPvpAutoEnableIfNeeded:(NSDictionary *)resData pvpInfo:(NSDictionary *)pvpInfo curRec:(NSDictionary *)curRec;
-(NSString *)riskCooldownExportText;
// v6.5.77: 1:1 移植原作者 linjianyi1998/AntForest-ZhiYao v3.4.5 GitHub Releases 检查更新 API
-(NSString *)currentPluginVersion;
-(void)checkForUpdatesManual:(BOOL)manual completion:(nullable void (^)(BOOL hasUpdate, NSString * _Nullable latestVersion, NSString * _Nullable releaseNotes, NSString * _Nullable downloadUrl, NSString * _Nullable errorMessage))completion;
// v6.5.84: 同时查询知遥原版与本人插件两边 GitHub Releases 最新信息（纯展示/联网检查）
-(void)checkBothReposUpdatesWithCompletion:(nullable void (^)(NSDictionary * _Nullable mine, NSDictionary * _Nullable zhiyao))completion;
-(NSString *)scopedFriendCacheKeyForBaseKey:(NSString *)baseKey;
-(NSData *)accountScopedDataForKey:(NSString *)baseKey;
-(void)setAccountScopedData:(NSData *)data forKey:(NSString *)baseKey;
-(void)saveFriendCacheSnapshotForUid:(NSString *)uid;
-(void)loadFriendCacheSnapshotForUid:(NSString *)uid;
-(void)clearCurrentAccountFriendCache;
-(void)manualRunAction:(NSString *)action;

-(void)cleanFriendsOcean:(NSString*)uid;
-(void)cleanMyOcean;
-(void)cleanMyOceanThoroughly;
-(void)scanOceanForFriends:(NSArray<NSString *> *)friendIds;
-(void)runBackgroundEnergyRainWithForce:(BOOL)force;
-(void)runBackgroundWhackMoleWithForce:(BOOL)force;
-(void)runBackgroundEcoLifeWithForce:(BOOL)force;
-(void)handleEnergyRainRpcResponse:(id)args respId:(NSString *)respId;
-(void)handleWhackMoleRpcResponse:(id)args respId:(NSString *)respId;
-(void)handleEcoLifeRpcResponse:(id)args respId:(NSString *)respId;
-(void)runOceanBackgroundMonitor;
-(void)queryOceanFriendList;
-(void)queryAIFishTaskList;
-(void)queryAIFishTaskListWithForce:(BOOL)force;
-(void)queryDodoTaskList;
-(void)queryDodoTaskListWithForce:(BOOL)force;
-(void)queryLeyuanTaskList;
-(void)queryLeyuanTaskListWithForce:(BOOL)force;
-(void)handleFarmResponse:(NSDictionary *)dict;
-(void)queryFarmTaskList;
-(void)queryFarmTaskListWithForce:(BOOL)force;
-(void)collectFarmChickenManure;
-(void)signFarmDailyWithKey:(NSString *)signKey;
-(void)executeFarmScriptOnWebView:(NSString *)js;
-(void)openFarmTaskPanelOnWebView;
-(void)claimAllVisibleFarmRewardsOnWebView;
-(void)executeMonopolyScriptOnWebView:(NSString *)js;
-(void)openMonopolyTaskPanelOnWebView;
-(void)claimAllVisibleMonopolyRewardsOnWebView;
-(void)executeAIFishScriptOnWebView:(NSString *)js;
-(void)claimAllVisibleAIFishRewardsOnWebView;
-(void)executeRewardTaskScriptOnWebView:(NSString *)js;
-(void)claimAllVisibleRewardTaskRewardsOnWebView;
+(BOOL)isManorURL:(NSURL *)url;
+(BOOL)isManorResponse:(id)value;
-(void)handleManorResponse:(NSDictionary *)dict;
-(void)queryManorTaskList;
-(void)handleManorTaskList:(NSArray *)taskList;
-(void)finishManorTask:(NSString *)taskType sceneCode:(NSString *)sceneCode taskTitle:(NSString *)title;
-(void)receiveManorTaskAward:(NSString *)taskType sceneCode:(NSString *)sceneCode taskTitle:(NSString *)title awardName:(NSString *)awardName;
-(void)executeManorScriptOnWebView:(NSString *)js;
-(void)openManorTaskPanelOnWebView;
-(void)closeManorTaskPanelOnWebView;
-(void)enterManorFarm;
-(void)checkAndRunManorAutomations;
-(void)cancelManorHireScan; // 关闭“自动雇佣好友小鸡”时终止进行中的雇佣探测
-(void)performMaintenance:(BOOL)force; // 定期整理：落盘日志、清理过大的临时缓存
-(void)runManorBackgroundMonitor;
-(void)signManorDaily;
-(void)answerManorClassroomQuestion;
-(void)runManorTasks;
-(void)feedManorChicken;
-(void)collectManorChickenManure;

-(void)queryTotalRank;
-(void)queryRobFlag:(NSString*)uids;
-(void)queryAccount:(NSString*)uids;

-(void)takeLook;
-(void)queryFriendsBubbles:(NSString*)friendId;
-(void)safeFlushBridge:(id)bridge message:(NSString *)msg url:(NSString *)url;
-(void)queryMyBubbles;
-(void)collectBubbles:(NSString*)uid bubblesId:(NSString*)bids;
-(void)reviveEnergy:(NSString*)uid signId:(NSString*)signId; //貌似查询
-(void)autoCollectBubbles;
-(void)autoCollectBubblesWithRush:(BOOL)isRush;
// v6.5.97: 对齐太子野 3.3.4-34 —— 确认重跑一轮日常任务（重置今日完成/补漏/侦察状态，强制 runMode=0 全链）与进森林立即补漏（间隔防抖）
-(void)afForceRerunDailyRoutine697;
-(void)afTryEnterForestGapFill697;
// v6.9.32: 只读查询串行链是否在跑——供页面/系统事件旁路让位（纯调度守卫，不发包/不改判据/不改门禁）
-(BOOL)afIsSerialRouteRunning6932;
-(void)matchFriendIdAndBubbles:(id)args;
-(void)recordCollectedEnergyFromResponse:(id)args;
-(NSString*)getUserName:(NSString*)uid;
-(void)addLog:(NSString *)logMessage;
// v6.5.3: 统一玩法收益记账桥接（供 AFBookRead 等独立模块调用，口径与内部 afAddPlayEnergy61 一致）
-(void)addPlayEnergy:(NSInteger)grams source:(NSString *)source;
-(void)recordStage:(NSString *)stage;
-(void)recordProbeLog:(NSString *)log;
-(void)clearProbeLogs;
@property (nonatomic, readonly) NSArray<NSString *> *probeRecords;

// 任务中心：自动签到与领奖励
-(void)queryVitalityTaskList;
-(void)queryVitalityTaskListWithForce:(BOOL)force;
-(void)queryLotteryTaskList;
-(void)queryLotteryTaskListWithForce:(BOOL)force;
-(void)queryMonopolyTaskList;
-(void)queryMonopolyTaskListWithForce:(BOOL)force;
-(void)executeMonopolyScriptOnWebView:(NSString *)js;
-(nullable NSString *)effectiveUrlForBridge:(nullable id)bridge;
-(void)registerBridge:(id)bridge withUrl:(NSString *)url;
-(void)checkAndTriggerPageActionsForUrl:(NSString *)urlStr;
-(void)openMonopolyTaskPanelOnWebView;
-(void)queryFarmTaskList;
-(void)queryFarmTaskListWithForce:(BOOL)force;
-(void)runFarmSupportAgriCheck;
-(void)handleFarmSupportAgriResponse:(NSDictionary *)dict respId:(NSString *)respId;
-(void)runFarmOrchardDrawCheck;
-(void)runFarmOrchardDrawCheckForce:(BOOL)force;
-(void)runGoldenBeanAutomationWithForce:(BOOL)force;
-(BOOL)isForestRiskCooldownActive;
-(NSTimeInterval)forestRiskCooldownUntil;
-(NSString *)forestRiskCooldownStatusText;
-(void)clearForestRiskCooldownManually;
-(void)handleGoldenBeanResponse:(NSDictionary *)dict respId:(NSString *)respId;
-(void)handleFarmExtrasResponse:(NSDictionary *)dict respId:(NSString *)respId;
-(void)handleThirdPartyCallAppSchemaResponse:(NSDictionary *)dict respId:(NSString *)respId;
-(void)handleGameComponentPrizeResponse:(NSDictionary *)dict respId:(NSString *)respId;
-(void)triggerFarmTbTask:(NSString *)taskId plantType:(NSString *)plantType title:(NSString *)title;
-(void)triggerForestRiskCooldownWithReason:(NSString *)reason durationSeconds:(NSTimeInterval)duration;
-(void)handleVitalityTaskListResponse:(id)args;
-(void)signVitalityTask:(NSString *)signId;
-(void)signVitalityTask:(NSString *)signId sceneCode:(NSString *)sceneCode;
-(void)finishVitalityTask:(NSString *)taskType sceneCode:(NSString *)sceneCode taskTitle:(NSString *)title;
-(void)notifyActiveH5PageToRefresh;
-(void)receiveVitalityTaskAward:(NSString *)taskType sceneCode:(NSString *)sceneCode taskTitle:(NSString *)title awardName:(NSString *)awardName;

// 神奇海洋：任务与拼图领奖
-(void)queryOceanTaskList;
-(void)queryOceanTaskListWithForce:(BOOL)force;
-(void)handleOceanTaskListResponse:(id)args;
-(void)receiveOceanTaskAward:(NSString *)taskType sceneCode:(NSString *)sceneCode taskTitle:(NSString *)title awardName:(NSString *)awardName;
-(void)applyOceanTask:(NSString *)taskType sceneCode:(NSString *)sceneCode taskTitle:(NSString *)title;

// 好友浇水：仅由“好友浇水设置”手动或定时触发，与自动收取独立。
-(void)refreshWaterFriends;
-(void)startWateringSelectedFriendsWithReason:(NSString *)reason;
-(void)startLaunchWateringThenCollect;
-(void)handleWaterResponse:(id)args;
-(NSString *)waterDisplayNameForUser:(NSString *)uid;
-(NSString *)friendDisplayNameForUser:(NSString *)uid;
// v6.0.0 好友黑名单（来源 v5.2.3）
- (NSArray<NSString *> *)afFriendBlacklistKeywords;
- (void)afSetFriendBlacklistKeywords:(NSArray<NSString *> *)keywords;
- (NSArray<NSString *> *)afFriendBlacklistUids;
- (void)afSetFriendBlacklistUids:(NSArray<NSString *> *)uids;
- (BOOL)afIsFriendBlacklisted:(NSString *)uid;
-(nullable NSString *)avatarURLForUser:(NSString *)uid;
-(void)ensureFriendProfilesLoaded;
-(void)mergeContactInfo:(NSDictionary *)info forUserId:(NSString *)uid;
-(NSInteger)waterGrams;

// 自定义能量优先静默期（三段，HH:mm，留空表示停用该段，每段可独立开关）
@property (nonatomic, copy, nullable) NSString *quietWindow1Start;
@property (nonatomic, copy, nullable) NSString *quietWindow1End;
@property (nonatomic, copy, nullable) NSString *quietWindow2Start;
@property (nonatomic, copy, nullable) NSString *quietWindow2End;
@property (nonatomic, copy, nullable) NSString *quietWindow3Start;
@property (nonatomic, copy, nullable) NSString *quietWindow3End;
@property (nonatomic, assign) BOOL enableQuietWindow1;
@property (nonatomic, assign) BOOL enableQuietWindow2;
@property (nonatomic, assign) BOOL enableQuietWindow3;

// 真爱树每日自动攒能量与领奖
@property (nonatomic, assign) BOOL enableLoveTreeDonate;
@property (nonatomic, assign) BOOL enableLoveTreeAutoClaim;
@property (nonatomic, assign) BOOL loveTreeLearningMode;
@property (nonatomic, copy, nullable) NSString *loveTreeLearnedOperationType;
@property (nonatomic, copy, nullable) NSString *loveTreeLearnedRequestData;

// 蚂蚁新村（自动领木兰币、每日签到、加速产币、一键摆摊）
@property (nonatomic, assign) BOOL enableAutoAntVillage;
@property (nonatomic, assign) NSInteger antVillageStallHours; // 蚂蚁新村小摊摆满多少小时自动收摊重摆（2–6，默认 6）
@property (nonatomic, assign) BOOL enableAntVillageKickTimeout; // 是否自动请走自己家已超时的好友小摊（默认开启）
@property (nonatomic, weak, nullable) id villageBridge;

// v6.5.45 B: 切号时补齐清零每日去重内存态（实现在 AutomationControl 分类末尾）
- (void)afResetDailyDedupCachesOnAccountSwitch6545;
// v6.9.45: 每日能量归档 / 数据总览（纯本地读取，不发包、不改判据）
- (void)afEnergyArchiveRecordToday6945;
- (NSDictionary<NSString *, id> *)afEnergyOverviewData6945Range30:(BOOL)range30;

@end

// v6.9.49: 无纸化阅读凭据失效自动重抓（AFBookRead 跨类调用；实现在 AntForestManager.m 的 CustomSettings 分类）
@interface AntForestManager (AFBookReadCredentialRecovery6949)
- (void)afBookReadBackgroundOpenForToken6926;
- (void)afBookReadReloginPageIfAllowed6949;
@end

// v6.0.3 新增能力（实现在 PortEntry.m）
@interface AntForestManager (AF61Additions)
- (void)afRecordFriendRank61ForUser:(NSString *)userId energy:(NSInteger)grams isSelf:(BOOL)isSelf isAnimal:(BOOL)isAnimal;
- (void)afMigratePkRankToFriendRank615; // v6.8.9: 双向幂等归位（好友名册+PK队伍名单判据，打开榜单/收能量/捕获PK名单时调用）
- (NSMutableSet *)afPkAlipayFriendSet690; // v6.9.0: 支付宝好友权威证据并集（名册+气泡+浇水/能量雨好友）
- (void)afChickenSleepTick61;
- (void)afTryChickenSleep61WithRaw:(NSDictionary *)raw bridge:(id)bridge; // v6.0.9: 森林首页高频触发入口
@end

@interface AntForestManager (CustomSettings)
- (NSString *)quietWindowsDescription;
- (void)resetQuietWindowsToDefault;
- (BOOL)afEnergyPriorityQuietWindow639; // v6.3.9: 供 PortEntry 跨文件复用静默期判据（内部即 isEnergyPriorityQuietWindow）
- (BOOL)afAutomationBaseGateOpen; // v6.5.8 P1: 全局总开关+任务总闸+静默期三件套统一门禁，链与领奖timer单一出口
// v6.5.15: 自家小鸡是否在家（读回包缓存 animalInteractStatus，UID+5分钟时效）。
//   返回 nil=无有效真值(调用方按现状兜底发包) / @(YES)=HOME在家 / @(NO)=外出不在家。
- (NSNumber * _Nullable)afManorOwnChickenAtHome6515;
// v6.5.83: 自家小鸡真实进食状态(SLEEPY/HUNGRY/EATING)只读快照，UID+5分钟时效；
//   无新鲜真值返回空串。供小鸡睡觉回包校验判定「真睡着」，纯读缓存、不发包、不改判据。
- (NSString * _Nullable)afManorOwnFeedStatus6513;
// v6.9.8: 综合进食/睡眠真值（animalFeedStatus + 盆内余粮/倒计时 + 睡眠态），纯读已有 enterFarm 回包缓存；
//   返回 SLEEP / EATING(盆内Ng/倒计时MM:SS) / EMPTY(空盆) / @""（无新鲜真值），零新增发包。
- (NSString * _Nonnull)afManorOwnFeedStatus698;
// v6.5.83: 暂停投喂判据是否为「真值 SLEEPY」（非时间兜底），供日志文案区分，纯只读。
- (BOOL)afManorSleepPauseByRealSLEEPY6513;
// v6.5.18: 日常任务看板"已跑"标记（按 UID+日期隔离，旁路记账，不发包）。
- (NSDictionary<NSString *, NSNumber *> *)afDailyDoneMap6518ForDay:(NSString *)day;
- (NSDictionary<NSString *, NSDictionary *> *)afDailyModuleProgress6550ForDay:(NSString *)day; // v6.5.50: 日常任务模块实时进度(done/total)，按 UID+日期隔离、纯展示
// v6.5.63: 外部流程（无纸化阅读）写入看板模块进度（如 BOOKREAD 5/150），纯展示记账、按 UID+日期隔离、不发包
- (void)afRecordModuleProgress6550:(NSString *)moduleKey done:(NSInteger)done total:(NSInteger)total;
- (void)afSetDailyDoneMap6518ForDay:(NSString *)day map:(NSDictionary<NSString *, NSNumber *> *)map;
- (void)afClearDailyDoneMap6518ForDay:(NSString *)day;
// v6.5.56: 日常任务状态一比一还原薛宇航 3.3.2 beta1 —— 只读调度/轨迹/完成态单一出口，
//   供 AFRoutineStatusPanel 重度面板与右上角 routineProgressLabel 实时进度共用，纯展示不发包。
- (NSDictionary<NSString *, id> *)afRoutineStatusSnapshot;
// v6.5.67: 原作者 v3.4.2 dailyTaskStatusSnapshot 六字段只读快照（纯展示，不发包、不改判据）
- (NSDictionary<NSString *, id> *)dailyTaskStatusSnapshot;
// v6.9.12: 看板长按单独补跑——只清这一项的 #full 今日完成标记（纯展示记账）
- (void)afClearDailyModuleFull6912:(NSString *)taskName;
- (NSString *)afRoutineProgressText;
- (NSString *)afNextRoutineRunTimePhrase;
// v6.9.43: 任务实时动态（内存快照 + 本轮证据三态），1 秒刷新只读，纯展示不发包
- (NSDictionary<NSString *, id> *)afSerialLiveHUDInfo6943;
@end

// v6.5.38: 任务执行顺序（严格对照薛宇航3.3.2，纯调度顺序，不改任何发包判据/风控）。
@interface AntForestManager (TaskOrder6538)
+ (NSArray<NSString *> *)afTaskOrderKeys6538;          // 当前顺序(UID隔离,缺省为默认)
+ (NSArray<NSString *> *)afTaskOrderDefaults6538;      // 默认顺序
+ (void)afTaskOrderSave6538:(NSArray<NSString *> *)keys; // 保存顺序(下一轮生效)
+ (void)afTaskOrderReset6538;                          // 恢复默认
+ (NSString *)afTaskOrderName6538:(NSString *)key;     // key→中文短名
@end

@interface AntForestManager (AntVillage)
+ (BOOL)isVillageURL:(nullable NSURL *)url;
+ (BOOL)isVillageResponse:(nullable id)value;
- (void)runAntVillageAutomationWithForce:(BOOL)force;
- (void)handleVillageResponse:(nullable NSDictionary *)dict;
@end

@interface AntForestManager (LoveTreeDonate)
- (void)runLoveTreeOnForestEnter;
- (void)checkLoveTreeDailyDonate;
- (void)runLoveTreeCheckNow;
- (void)noteLoveTreeEntryInHomeResponse:(id)response;
- (void)learnLoveTreeRpcFromRequest:(NSString *)requestStr;
- (void)beginLoveTreeLearning;
- (void)beginLoveTreeClaimLearning;
- (void)clearLoveTreeLearnedRpc;
- (void)scheduleLoveTreeAutoClaim;
- (void)resetLoveTreeClaimRound;
- (void)replayLoveTreeLearnedRpc;
- (BOOL)tryReplayLoveTreeClaimLearnedRpcForToday:(NSString *)today;
- (void)markLoveTreeDoneWithReason:(NSString *)reason;
- (void)dumpLoveTreePageSnapshot;
- (NSString *)loveTreeStatusDescription;
@end

NSString *getCurrentDateTimeString(void);

static NSString *convertTimestampToDateString(long long timestamp) {
    // 将时间戳从毫秒转换为秒
    NSTimeInterval seconds = timestamp / 1000.0;
    
    // 创建 NSDate 对象
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:seconds];
    
    // 设置日期格式
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setDateFormat:@"yyyy-MM-dd HH:mm:ss"]; // 可根据需要调整格式
    
    // 转换为字符串
    NSString *dateString = [formatter stringFromDate:date];
    return dateString;
}

static void FileLog(NSString *format, ...) {
    //不用了就屏蔽掉
    //return;
//    // 获取应用的沙盒 Documents 目录路径
//    NSString *documentsDirectory = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
//    NSString *logFilePath = [documentsDirectory stringByAppendingPathComponent:@"alipay.txt"];
    
    // 获取应用的沙盒 Tmp 目录路径
    NSString *tmpDirectory = NSTemporaryDirectory();
    NSString *logFilePath = [tmpDirectory stringByAppendingPathComponent:@"alipay_log.txt"];
    
    // 获取当前时间
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
    NSString *timestamp = [formatter stringFromDate:[NSDate date]];
    
    // 使用可变参数构建日志内容
    va_list args;
    va_start(args, format);
    NSString *logMessage = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    
    // 格式化日志内容，添加时间戳
    NSString *logEntry = [NSString stringWithFormat:@"[%@] %@\n", timestamp, logMessage];
    
    // 将日志内容写入文件（追加方式）
    NSFileHandle *fileHandle = [NSFileHandle fileHandleForWritingAtPath:logFilePath];
    if (!fileHandle) {
        // 如果文件不存在，创建文件
        [[NSFileManager defaultManager] createFileAtPath:logFilePath contents:nil attributes:nil];
        fileHandle = [NSFileHandle fileHandleForWritingAtPath:logFilePath];
    }
    
    // 将文件指针移到文件末尾，以便追加内容
    [fileHandle seekToEndOfFile];
    [fileHandle writeData:[logEntry dataUsingEncoding:NSUTF8StringEncoding]];
    [fileHandle closeFile];
}

NS_ASSUME_NONNULL_END
