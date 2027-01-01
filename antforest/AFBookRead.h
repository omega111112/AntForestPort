//
//  AFBookRead.h
//  AntForestPort (v6.5.3 移植)
//
//  无纸化阅读：直连第三方网关 m.zhangwenwh.com/api，上报阅读时长换森林绿色能量。
//  不走支付宝 RPC。登录态（Cookie/token）由阅读小程序页面抓取并缓存：
//  v6.5.4 起优先从小程序 webview 自己的 websiteDataStore Cookie 罐读取（HttpOnly 登录态在这里），
//  首页后台循环用缓存登录态直接跑；Cookie 失效时需再进一次阅读页刷新。
//

#import <Foundation/Foundation.h>

@interface AFBookRead : NSObject

+ (instancetype)shared;

// 独立开关（默认关，需真机验证），key = enableBookRead
- (BOOL)enabled;
- (void)setEnabled:(BOOL)enabled;
// 今日是否已完成（满额或已跑过），按北京日期
- (BOOL)doneToday;

// 页面抓取入口：进入阅读小程序页时调用，用页面 Cookie/localStorage/authCode 抓登录态
+ (void)watchReaderPage:(id)webView;
// 首页后台入口：用已缓存登录态直接跑一轮上报（无页面依赖）
- (void)runFromHomeLoop;
// v6.9.13: 看板长按单独补跑专用——跳过 doneToday，其他门禁/登录态/并发保护一致
- (void)runFromHomeLoopForced6913;

// v6.5.69 一键入口（对齐薛宇航 3.3.3 handleReadForestTap / startOneTapRead）：
//   设置页点「无纸阅读」一行时调用——判今日满额/执行中/有效登录令牌；
//   有令牌直接开读不重复打开小程序；无令牌主动拉起阅读小程序无感抓登录态，
//   抓到即自动关闭小程序并返回后台跑满 150g。复用既有 watchReaderPage 与网络嗅探内核，不改任何判据。
+ (void)startOneTapFromSettings;
// 长按清除已缓存登录令牌与今日满额标记（对齐薛版 handleReadForestLongPress）
+ (void)clearCachedLoginState;
// v6.5.72 方案B 胶囊五态只读查询（纯读取既有状态，不参与任何调度/发包判据）
+ (BOOL)isReaderRunning;
+ (BOOL)hasCachedLoginState;
// v6.9.46: 串行链静态抓登录态前置步支持（只读判定 + 静态换 token）
+ (BOOL)hasCachedToken;          // 是否已有可用缓存 token
+ (BOOL)hasAnyLoginSeed;         // 是否有任意登录种子（token / Cookie / 存档 authCode）
+ (void)clearCachedToken;        // 清失效缓存 token（不动今日完成标记）
- (BOOL)afStaticFetchLoginState; // 纯后台静态抓取：Cookie 有效沿用 / authCode 静态换 token（不跳页）

// v6.5.5 网络层嗅探桥接：由 NSURLSession hook 在网络请求发出前调用。
//   阅读小程序发往 m.zhangwenwh.com 的请求头里必带登录态(Cookie/token)，
//   这是 iOS 上没有上游系统级 authCode hook 时唯一可靠的抓点。方法内部自带门禁与去重。
+ (BOOL)sniffRequestForToken:(NSURLRequest *)req;
+ (BOOL)sniffResponseData:(NSData *)data url:(NSURL *)url response:(NSURLResponse *)resp;

@end
