//
//  AFBookRead.m
//  Ran v4.0
//

#import "AFBookRead.h"
#import "AntForestManager.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <WebKit/WebKit.h>

static void BRLog(NSString *text); // v6.5.62: 供 +shared 内切号通知回调调用的前向声明

static NSString *const kBRAppId   = @"2021003114652763";
static NSString *const kBRVersion = @"0.2.2410251510.53";
static NSString *const kBRHost    = @"https://m.zhangwenwh.com/api";
#define kBRTokenKey BRScopedKey(@"afBookReadToken") // v6.5.8 按UID隔离登录态
#define kBRDayKey BRScopedKey(@"afBookReadDay") // v6.5.8 按UID隔离登录态
#define kBRDoneKey BRScopedKey(@"afBookReadDone") // v6.5.8 按UID隔离登录态

// ── 多开/换号隔离 + 每本书的阅读进度 ────────────────────────────────
// 阅读网关只给“没读过能量”的章节算进度，重读老章节是 0 收益。
// 以前每次都从第一章开始读，连撞 4 节没涨就整轮停，既浪费又永远读不到新章节。
// 这里按「账号 + 书」记住读到哪一章，下次直接从那一章接着读。
static NSString *BRScopedSuffix(void) {
    NSString *uid = [AntForestManager sharedInstance].myUserId;
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";
    return uid.length ? uid : @"default";
}

static NSString *BRScopedKey(NSString *base) {
    return [NSString stringWithFormat:@"%@_%@", base, BRScopedSuffix()];
}

static NSDictionary *BRProgressMap(void) {
    NSDictionary *m = [[NSUserDefaults standardUserDefaults] dictionaryForKey:BRScopedKey(@"afBookProgress")];
    return [m isKindOfClass:NSDictionary.class] ? m : @{};
}

static NSString *BRProgressForBook(NSString *bookId) {
    if (!bookId.length) return nil;
    id v = BRProgressMap()[bookId];
    return [v isKindOfClass:NSString.class] ? v : nil;
}

static void BRSetProgress(NSString *bookId, NSString *chapterId) {
    if (!bookId.length) return;
    NSMutableDictionary *m = [BRProgressMap() mutableCopy] ?: [NSMutableDictionary dictionary];
    if (chapterId.length) m[bookId] = chapterId; else [m removeObjectForKey:bookId];
    [[NSUserDefaults standardUserDefaults] setObject:m forKey:BRScopedKey(@"afBookProgress")];
}

// 一次只允许一个阅读循环；同一页面重复触发不要叠罗汉
static BOOL gBRRunning = NO;
static NSTimeInterval gBRPageSeenAt = 0;
// 页面真实基址（从 webview 的 location.href 取）。小程序不同版本路径不同：
// 旧版是 https://<appid>.hybrid.alipay-eco.com/<appid>/<ver>/index.html，
// 现在抓到的是 https://<appid>.hybrid.alipay-eco.com/index.html —— referer 写错服务端就不认。
static NSString *gBRPageBase = nil;
// token 是不是“页面这次给的”（而不是缓存里翻出来的旧 token）
static BOOL gBRTokenFromPage = NO;
static NSTimeInterval gBRWatchStartedAt = 0;
static BOOL gBRStartedForPage = NO;
static NSInteger gBRAuthMissCount = 0;
static NSTimeInterval gBRAuthMissLoggedAt = 0;

@interface AFBookRead ()
- (BOOL)tokenValid:(NSString *)token;
- (void)saveToken:(NSString *)token;
- (NSString *)cachedToken;
- (void)runLoopWithAuthCode:(NSString *)authCode;
@end

@implementation AFBookRead

+ (instancetype)shared {
    static AFBookRead *s; static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [AFBookRead new];
        // v6.5.62: 切号/换号后重置阅读模块的跨号静态态与登录态缓存，
        //   避免旧号 gBRStartedForPage=YES 挡住新号启动、旧号 token/Cookie 与新号 JWT 混发。
        [[NSNotificationCenter defaultCenter] addObserver:s selector:@selector(afHandleAccountSwitch662) name:@"AFAccountChanged" object:nil];
    });
    return s;
}

// v6.5.62: 纯状态隔离——不改任何发包判据、成功判据、门禁、去重与风控。
//   通知发出时 _myUserId 已是新号，BRScopedKey 指向新号作用域，旧号缓存天然不串；
//   这里清掉进程内跨号 static，并清当前(新)号作用域可能残留的旧登录态，等页面重新抓新号登录态。
- (void)afHandleAccountSwitch662 {
    gBRStartedForPage = NO;
    gBRTokenFromPage = NO;
    gBRAuthMissCount = 0;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d removeObjectForKey:kBRTokenKey];
    [d removeObjectForKey:BRScopedKey(@"afBookReadCookie")];
    [d removeObjectForKey:BRScopedKey(@"afBookReadAuthCode")];
    [d removeObjectForKey:BRScopedKey(@"afBookProgress")];
    [d synchronize];
    BRLog(@"无纸化阅读 · 检测到账号切换，已重置启动标志与登录态缓存，等待新号页面重新抓登录态");
}

- (BOOL)enabled {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    id v = [d objectForKey:@"enableBookRead"];
    // v6.5.3 移植：默认关，需真机验证；设过就听用户的
    return v ? [v boolValue] : NO;
}

- (void)setEnabled:(BOOL)enabled {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:@"enableBookRead"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

static NSString *BRToday(void) {
    static NSDateFormatter *df; static dispatch_once_t once;
    dispatch_once(&once, ^{ df = [NSDateFormatter new]; df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; df.dateFormat = @"yyyy-MM-dd"; });
    return [df stringFromDate:[NSDate date]];
}

- (BOOL)doneToday {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    return [[d stringForKey:kBRDayKey] isEqualToString:BRToday()] && [d boolForKey:kBRDoneKey];
}

- (void)markDone {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:BRToday() forKey:kBRDayKey];
    [d setBool:YES forKey:kBRDoneKey];
    [d synchronize];
}

#pragma mark - authCode

// 小程序页里取 authCode：芝麻粒（Android）走的是 AuthCodeHelper.getAuthCode(APP_ID)，
// iOS 这边等价物是页内的 my.getAuthCode（小程序标准 API）。
// 老写法先判 AlipayJSBridge 再用 else 才轮到 my.*，而支付宝里 AlipayJSBridge 一定存在，
// 于是永远走不到 my.getAuthCode 那一支，回调也不报错 —— 日志里就是"根本没有 authCode"。
// 现在两路都发，谁先回用谁，并且把失败原因带回来。
+ (void)captureAuthCodeFromWebView:(id)webView completion:(void (^)(NSString *))completion {
    SEL evaluate = @selector(evaluateJavaScript:completionHandler:);
    if (!webView || ![webView respondsToSelector:evaluate]) { if (completion) completion(nil); return; }
    NSString *js = [NSString stringWithFormat:
        @"(function(){try{"
         "window.__afAuthCode='';window.__afAuthErr=[];"
         "function ok(v){if(v&&!window.__afAuthCode)window.__afAuthCode=String(v);}"
         "function err(t,m){try{window.__afAuthErr.push(t+':'+(m&&(m.errorMessage||m.error||m.errMsg)||'?'));}catch(e){}}"
         "if(window.my&&my.getAuthCode){"
         "try{my.getAuthCode({scopes:'auth_base',appId:'%@',success:function(r){ok(r&&r.authCode);},fail:function(m){err('my',m);}});}catch(e){err('my-throw',e);}"
         "}"
         "if(window.AlipayJSBridge&&AlipayJSBridge.call){"
         "try{AlipayJSBridge.call('getAuthCode',{appId:'%@',scopes:['auth_base']},function(r){ok(r&&r.authCode);});}catch(e){err('bridge',e);}"
         "}"
         "if(window.my&&my.call){"
         "try{my.call('getAuthCode',{appId:'%@',scopes:['auth_base']},function(r){ok(r&&r.authCode);});}catch(e){err('mycall',e);}"
         "}"
         "return 'asked';}catch(e){return 'err:'+e;}})()", kBRAppId, kBRAppId, kBRAppId];
    void (*run)(id, SEL, NSString *, void (^)(id, NSError *)) = (void *)objc_msgSend;
    run(webView, evaluate, js, ^(id result, NSError *error) {
        // 回调是异步的，2 秒后再读一次
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            void (*read)(id, SEL, NSString *, void (^)(id, NSError *)) = (void *)objc_msgSend;
            read(webView, evaluate, @"(window.__afAuthCode||'')+'|'+((window.__afAuthErr||[]).join(','))",
                 ^(id code, NSError *e2) {
                NSString *s = [code isKindOfClass:NSString.class] ? code : @"";
                NSArray *parts = [s componentsSeparatedByString:@"|"];
                NSString *code0 = parts.count ? parts[0] : @"";
                if (code0.length) { if (completion) completion(code0); return; }
                if (completion) completion(nil);
            });
        });
    });
}

#pragma mark - HTTP

static NSString *BRReferer(NSString *bookId, NSString *chapterId) {
    NSString *base = gBRPageBase.length ? gBRPageBase
        : [NSString stringWithFormat:@"https://%@.hybrid.alipay-eco.com/%@/%@/index.html", kBRAppId, kBRAppId, kBRVersion];
    if (bookId.length && chapterId.length) {
        int page = arc4random_uniform(20) + 1;
        return [NSString stringWithFormat:@"%@#moduleA/pages/chapter/index?__appxPageId=%d&bid=%@&cid=%@", base, page, bookId, chapterId];
    }
    if (bookId.length) {
        int page = arc4random_uniform(20) + 1;
        return [NSString stringWithFormat:@"%@#moduleA/pages/chapter/index?__appxPageId=%d&bid=%@", base, page, bookId];
    }
    return [base stringByAppendingString:@"#pages/index/index"];
}

static void BRLog(NSString *text) {
    if (!text.length) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[AntForestManager sharedInstance] recordStage:text];
    });
}

static NSString *BRUserAgent(void) {
    NSString *ver = @"12.12.16.6000"; // v6.5.3 移植：工程无 AFCompat，固定为当前库 UA 版本号
    UIScreen *s = UIScreen.mainScreen;
    CGFloat w = s.bounds.size.width;
    CGFloat scale = s.scale;
    return [NSString stringWithFormat:
            @"Mozilla/5.0 (iPhone; CPU iPhone OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) "
            @"MYWeb/1.11.126.260911211123 UWS/3.22.2.9999 UCBS/3.22.2.9999_220000000000 Mobile Safari/537.36 "
            @"NebulaSDK/1.8.100112 Nebula AlipayDefined(nt:WIFI,ws:%.0f|0|%.2f) AliApp(AP/%@) AlipayClient/%@ "
            @"Language/zh-Hans isConcaveScreen/true Region/CNAriver/%@ DTN/2.0",
            [[UIDevice currentDevice] systemVersion], w, scale, ver, ver, ver];
}

// 这个阅读网关（m.zhangwenwh.com）压根不用 Authorization，登录态全在 Cookie 里。
// 16:38 那份 fix160 日志里，章节请求 /book/chapter?chapter_id=2949100003、上报 /user/updateWel
// 全都发出去了，一个 Bearer 都没有，用户翻页翻得很正常 —— 说明"必须有 token"这个前提就是错的。
// 所以这里把页面 Cookie 存下来，自己的请求原样带上，不再等 token。
#define kBRCookieKey BRScopedKey(@"afBookReadCookie") // v6.5.8 按UID隔离登录态
// 芝麻粒每次请求都带 alipayminimark（AlipayMiniMarkHelper 取的），空着也能登，但带上更稳
static NSString *gBRMiniMark = nil;

static NSString *BRStoredCookie(void) {
    NSString *c = [[NSUserDefaults standardUserDefaults] stringForKey:kBRCookieKey];
    return c.length ? c : nil;
}

static void BRSetCookie(NSString *cookie) {
    if (!cookie.length) return;
    if ([cookie isEqualToString:BRStoredCookie() ?: @""]) return;
    [[NSUserDefaults standardUserDefaults] setObject:cookie forKey:kBRCookieKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

// 从系统 Cookie 罐里拼一份（WebView 的 Cookie 有时不在共享罐里，所以只做兜底）
static NSString *BRJarCookie(void) {
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSHTTPCookie *c in [NSHTTPCookieStorage sharedHTTPCookieStorage].cookies) {
        if (![c.domain containsString:@"zhangwenwh"]) continue;
        [pairs addObject:[NSString stringWithFormat:@"%@=%@", c.name, c.value]];
    }
    return pairs.count ? [pairs componentsJoinedByString:@"; "] : nil;
}

static NSString *BRCookieHeader(void) {
    NSString *c = BRStoredCookie();
    if (c.length) return c;
    return BRJarCookie();
}

static NSString *BRRequest(NSString *method, NSString *path, NSDictionary *body, NSString *token, NSString *referer) {
    NSURL *url = [NSURL URLWithString:[kBRHost stringByAppendingString:path]];
    if (!url) return nil;
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
                                                      cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                  timeoutInterval:20];
    req.HTTPMethod = method;
    [req setValue:@"application/json;charset=UTF-8" forHTTPHeaderField:@"content-type"];
    [req setValue:BRUserAgent() forHTTPHeaderField:@"user-agent"];
    [req setValue:referer ?: @"" forHTTPHeaderField:@"referer"];
    [req setValue:@"com.eg.android.AlipayGphone" forHTTPHeaderField:@"x-requested-with"];
    [req setValue:kBRAppId forHTTPHeaderField:@"x-mass-tappid"];
    [req setValue:@"ONLINE" forHTTPHeaderField:@"x-release-type"];
    [req setValue:@"zh-CN,zh;q=0.9,en-US;q=0.8" forHTTPHeaderField:@"accept-language"];
    // v6.5.5: 标记插件自有请求，网络 hook 嗅探时跳过，避免自抓自（递归/误判）
    [req setValue:@"1" forHTTPHeaderField:@"x-af-book-self"];
    NSString *mm = gBRMiniMark ?: @"";
    [req setValue:mm forHTTPHeaderField:@"alipayminimark"];
    if (token.length) [req setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"authorization"];
    NSString *ck = BRCookieHeader();
    if (ck.length) [req setValue:ck forHTTPHeaderField:@"cookie"];
    if ([method isEqualToString:@"POST"]) {
        NSData *d = [NSJSONSerialization dataWithJSONObject:body ?: @{} options:0 error:nil];
        req.HTTPBody = d ?: [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
    }

    __block NSData *out = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (data) out = data;
        dispatch_semaphore_signal(sem);
    }];
    [task resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(25 * NSEC_PER_SEC)));
    if (!out) return nil;
    return [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding];
}

static id BRJSON(NSString *text) {
    if (!text.length) return nil;
    NSData *d = [text dataUsingEncoding:NSUTF8StringEncoding];
    return d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
}

// v6.5.61 临时只读诊断（验证后删除）：把关键回包的 code/msg/进度与原文摘要打进导出日志。
// 只观测、不改任何发包判据、成功判据、门禁、风控与记账入口；每类最多 6 条，防止刷屏。
static void BRDiag661(NSString *tag, id respOrJson) {
    static NSMutableDictionary<NSString *, NSNumber *> *counts = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ counts = [NSMutableDictionary dictionary]; });
    NSInteger n = [counts[tag] integerValue];
    if (n >= 6) return;
    counts[tag] = @(n + 1);
    id jo = [respOrJson isKindOfClass:NSString.class] ? BRJSON((NSString *)respOrJson) : respOrJson;
    NSString *brief = [respOrJson isKindOfClass:NSString.class] ? (NSString *)respOrJson : @"";
    if (brief.length > 220) brief = [brief substringToIndex:220];
    if (!brief.length) brief = [respOrJson isKindOfClass:NSDictionary.class] ? @"<已解析data>" : @"<空回包/超时>";
    NSString *code = @"-", *msg = @"-", *prog = @"";
    if ([jo isKindOfClass:NSDictionary.class]) {
        id c = jo[@"code"] ?: jo[@"errcode"];
        if (c != nil) code = [NSString stringWithFormat:@"%@", c];
        id m = jo[@"msg"] ?: jo[@"message"] ?: jo[@"errmsg"];
        if (m != nil) msg = [NSString stringWithFormat:@"%@", m];
        NSDictionary *data = [jo[@"data"] isKindOfClass:NSDictionary.class] ? jo[@"data"] : nil;
        id cur = data[@"current"], tot = data[@"total"];
        if (cur != nil || tot != nil) prog = [NSString stringWithFormat:@" current=%@ total=%@", cur ?: @"?", tot ?: @"?"];
    }
    BRLog([NSString stringWithFormat:@"🔍[诊断661] %@ · code=%@ msg=%@%@ · raw=%@", tag, code, msg, prog, brief]);
}

#pragma mark - 主流程

- (void)startWithAuthCode:(NSString *)authCode {
    // v6.5.3 移植：接入三道门禁，与 12 项日常任务口径一致，不放宽风控
    AntForestManager *gateMgr = [AntForestManager sharedInstance];
    if (!gateMgr.enableGlobalAutomation) return;
    if (!gateMgr.enableDailyTasks) return;
    if (![self enabled]) return;
    if ([gateMgr respondsToSelector:@selector(afEnergyPriorityQuietWindow639)]) {
        BOOL quiet = ((BOOL (*)(id, SEL))objc_msgSend)(gateMgr, NSSelectorFromString(@"afEnergyPriorityQuietWindow639"));
        if (quiet) return;
    }
    if (self.doneToday) {
        [[AntForestManager sharedInstance] recordStage:@"无纸化阅读 · 今日已完成（满额或已跑过），不再执行"];
        return;
    }
    @synchronized (self) {
        if (gBRRunning) return;
        gBRRunning = YES;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @try {
            [self runLoopWithAuthCode:authCode];
        } @finally {
            @synchronized (self) { gBRRunning = NO; }
        }
    });
}

#pragma mark - 页面停留看门狗

// 点“一键跳转无纸化阅读”后，小程序要先把首页 API 跑完（实测 15~20 秒）才会带出登录态，
// 而 token 真正出现在请求头上，一般要等第一次打开章节。老的 0.6/5/15/35 秒四档明显不够，
// 日志里就是三次“已识别页面…开始取 token”之后彻底没下文。现在放宽到 3 分钟，并分两路取：
//   1) 每档在页面存储 / Cookie 里捞一遍能过 /authorization 的值；
//   2) 45 秒和 90 秒还没拿到，就在页内点开第一本书，逼它发一次带 Authorization 的章节请求。
+ (void)watchReaderPage:(id)webView {
    AntForestManager *gateMgr = [AntForestManager sharedInstance];
    if (!gateMgr.enableGlobalAutomation || !gateMgr.enableDailyTasks) return;
    if (![AFBookRead shared].enabled) return;
    // 今天已经满额/跑过就别再守着页面：以前满额后每进一次页面还会重新"取 token / 点第一本书"，
    // 既刷日志，也可能真把用户正在看的书点开。
    if ([AFBookRead shared].doneToday) return;
    // webView 还没拿到时不要占用这 180 秒的启动名额：
    // 串场会在 0/3/12/26 秒各调一次，第一次常常还是 nil（小程序壳还没换出 webview），
    // 老逻辑把名额占了，后面 12/26 秒真拿到 webview 也被挡掉，于是自动点书/取 token 一次都没跑。
    BOOL usable = webView && [webView respondsToSelector:@selector(evaluateJavaScript:completionHandler:)];
    if (!usable) {
        static NSTimeInterval sLastNilLog = 0;
        NSTimeInterval t0 = [NSDate date].timeIntervalSince1970;
        if (t0 - sLastNilLog > 20) {
            sLastNilLog = t0;
            BRLog(@"无纸化阅读 · 还没拿到阅读页 webview（小程序壳未就绪），稍后自动重试");
        }
        return;
    }
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    // 180 秒内重复进页面不再重启计时（以前 25 秒的门一过就重开一轮，等待窗口永远走不到终点）
    if (now - gBRWatchStartedAt < 180) return;
    gBRWatchStartedAt = now;
    gBRPageSeenAt = now;
    gBRStartedForPage = NO;
    // 记下页面真实地址，referer 跟它保持一致（小程序新版路径没有 <appid>/<ver> 两段）
    {
        SEL evaluate0 = @selector(evaluateJavaScript:completionHandler:);
        if ([webView respondsToSelector:evaluate0]) {
            void (*readHref)(id, SEL, NSString *, void (^)(id, NSError *)) = (void *)objc_msgSend;
            readHref(webView, evaluate0, @"location.href",
                     ^(id result, NSError *error) {
                NSString *href = [result isKindOfClass:NSString.class] ? result : nil;
                if (!href.length) return;
                NSString *noHash = [href componentsSeparatedByString:@"#"].firstObject ?: href;
                if (noHash.length && ![noHash isEqualToString:gBRPageBase ?: @""]) {
                    gBRPageBase = [noHash copy];
                }
            });
        }
    }

    NSArray<NSNumber *> *delays = @[@0.6, @5.0, @15.0, @30.0, @45.0, @60.0, @90.0, @120.0, @150.0, @175.0];
    for (NSNumber *num in delays) {
        double d = num.doubleValue;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(d * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (gBRStartedForPage || [AFBookRead shared].doneToday) return;
            if (d == 15.0 || d == 45.0 || d == 90.0) {
                [AFBookRead pokeFirstBook:webView];
            }
            [AFBookRead grabPageCookie:webView];
            // v6.5.4：独立 Cookie 罐要在页面跑完首页 API / 点开书之后才会写入阅读站登录态。
            // 老逻辑只在 0.6/5/15 秒读一次（那时还没有），后面再也不读。现在在 45/90 秒
            // （点过第一本书之后）再各读一次，给登录态落罐留出时间。
            if (d <= 16.0 || d == 45.0 || d == 90.0) {
                [AFBookRead dumpWebViewCookiesInWebView:webView completion:^(NSString *ck) {
                    if (!ck.length || gBRStartedForPage) return;
                    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                        BOOL ok = [[AFBookRead shared] cookieValid];
                        dispatch_async(dispatch_get_main_queue(), ^{
                            if (ok && !gBRStartedForPage) {
                                gBRStartedForPage = YES;
                                BRLog(@"无纸化阅读 · WebView Cookie 可用，开始自动阅读");
                                [[AFBookRead shared] startWithAuthCode:nil];
                            }
                        });
                    });
                }];
            }
            [AFBookRead scanTokenFromWebView:webView completion:^(NSString *token) {
                if (token.length) {
                    gBRStartedForPage = YES;
                    BRLog(@"无纸化阅读 · 页面本地存储里取到 token，开始自动阅读");
                    [AFBookRead.shared startWithToken:token];
                    return;
                }
                [AFBookRead captureAuthCodeFromWebView:webView completion:^(NSString *code) {
                    if (code.length) {
                        gBRStartedForPage = YES;
                        BRLog(@"无纸化阅读 · 取到 authCode，开始登录阅读网关");
                        [AFBookRead.shared startWithAuthCode:code];
                    } else if (d >= 29.0) {
                        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                            BOOL ok = [[AFBookRead shared] cookieValid];
                            dispatch_async(dispatch_get_main_queue(), ^{
                                if (ok && !gBRStartedForPage) {
                                    gBRStartedForPage = YES;
                                    BRLog(@"无纸化阅读 · 不用 token，Cookie 登录态已生效，开始自动阅读");
                                    [[AFBookRead shared] startWithAuthCode:nil];
                                }
                            });
                        });
                    }
                }];
            }];
        });
    }
}

// 小程序页是 WKWebView，document.cookie 看不到 HttpOnly 的那些，真正的登录态在
// WKWebsiteDataStore 的 httpCookieStore 里。
// v6.5.4 修复：支付宝小程序用的是它自己独立的 WKWebsiteDataStore（非 defaultDataStore），
// 之前读 defaultDataStore 只拿到支付宝主站的 Cookie，没有阅读站域名（日志里 384 个 Cookie
// 全都不是 zhangwenwh）。现在优先从传入 webview 自身的 configuration.websiteDataStore 读，
// 那里才有阅读站的 HttpOnly Cookie；读不到才退回 defaultDataStore。
+ (void)dumpWebViewCookiesInWebView:(id)webView completion:(void (^)(NSString *cookie))completion {
    if (@available(iOS 11.0, *)) {
        // 小程序容器可能是 WKWebView 的子类或自定义封装，用 respondsToSelector + KVC 兜底取 configuration，
        // 不写死 [webView configuration] 直接调用，避免自定义类没暴露属性时崩溃。
        WKHTTPCookieStore *store = nil;
        id cfgObj = nil;
        if ([webView respondsToSelector:@selector(configuration)]) {
            cfgObj = ((id (*)(id, SEL))objc_msgSend)(webView, @selector(configuration));
        }
        if (!cfgObj) {
            @try { cfgObj = [webView valueForKey:@"configuration"]; } @catch (__unused NSException *e) { cfgObj = nil; }
        }
        if (cfgObj && [cfgObj respondsToSelector:@selector(websiteDataStore)]) {
            id ds = ((id (*)(id, SEL))objc_msgSend)(cfgObj, @selector(websiteDataStore));
            if ([ds isKindOfClass:WKWebsiteDataStore.class] && [ds respondsToSelector:@selector(httpCookieStore)]) {
                store = ((id (*)(id, SEL))objc_msgSend)(ds, @selector(httpCookieStore));
            }
        }
        if (!store) store = WKWebsiteDataStore.defaultDataStore.httpCookieStore;
        [store getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
            NSMutableArray *pairs = [NSMutableArray array];
            for (NSHTTPCookie *c in cookies) {
                if ([c.domain containsString:@"zhangwenwh"] || [c.domain containsString:@"alipay-eco"]) {
                    [pairs addObject:[NSString stringWithFormat:@"%@=%@", c.name, c.value]];
                }
            }
            NSString *ck = pairs.count ? [pairs componentsJoinedByString:@"; "] : nil;
            if (ck.length) BRSetCookie(ck);
            if (completion) completion(ck);
        }];
    } else if (completion) {
        completion(nil);
    }
}

+ (void)grabPageCookie:(id)webView {
    SEL evaluate = @selector(evaluateJavaScript:completionHandler:);
    if (!webView || ![webView respondsToSelector:evaluate]) return;
    void (*run)(id, SEL, NSString *, void (^)(id, NSError *)) = (void *)objc_msgSend;
    run(webView, evaluate, @"(function(){try{return document.cookie||'';}catch(e){return '';}})()",
        ^(id result, NSError *error) {
            NSString *ck = [result isKindOfClass:NSString.class] ? result : @"";
            if (ck.length > 8 && [ck containsString:@"="]) {
                BRSetCookie(ck);
            }
        });
}

// 在页内点开第一本书，逼小程序发一次真正的章节请求（章节请求才会带 Authorization）
+ (void)pokeFirstBook:(id)webView {
    SEL evaluate = @selector(evaluateJavaScript:completionHandler:);
    if (!webView || ![webView respondsToSelector:evaluate]) return;
    NSString *js =
        @"(function(){try{"
         "var cands=document.querySelectorAll('[class*=book],[class*=item],[class*=cover]');"
         "var best=null;"
         "for(var i=0;i<cands.length;i++){var el=cands[i];var r=el.getBoundingClientRect();"
         "if(r.width<60||r.height<60)continue;if(r.top<0||r.top>window.innerHeight)continue;"
         "best=el;break;}"
         "if(!best)return 'nobook';"
         "try{best.click();}catch(e){var ev=document.createEvent('MouseEvents');ev.initEvent('click',true,true);best.dispatchEvent(ev);}"
         "return 'clicked';}catch(e){return 'err:'+e;}})()";
    void (*run)(id, SEL, NSString *, void (^)(id, NSError *)) = (void *)objc_msgSend;
    run(webView, evaluate, js, ^(__unused id result, __unused NSError *error) {});
}

- (void)startWithToken:(NSString *)token {
    if (!token.length) return;
    [self saveToken:token];
    gBRTokenFromPage = YES;
    [self startWithAuthCode:nil];
}

+ (void)scanTokenFromWebView:(id)webView completion:(void (^)(NSString *))completion {
    SEL evaluate = @selector(evaluateJavaScript:completionHandler:);
    if (!webView || ![webView respondsToSelector:evaluate]) { if (completion) completion(nil); return; }
    NSString *js =
        @"(function(){try{var out=[],seen={};"
         "function add(v,k){if(!v)return;v=String(v).trim();if(v.length<12||v.length>800)return;"
         "if(!/^[A-Za-z0-9._\\-:]+$/.test(v))return;if(seen[v])return;seen[v]=1;out.push(k+'='+v);}"
         "try{var ls=window.localStorage;if(ls){for(var i=0;i<ls.length;i++){var k=ls.key(i);add(ls.getItem(k),k);}}}catch(e){}"
         "try{var ss=window.sessionStorage;if(ss){for(var j=0;j<ss.length;j++){var k2=ss.key(j);add(ss.getItem(k2),'ss:'+k2);}}}catch(e){}"
         "try{var c=document.cookie||'';var ps=c.split(';');for(var n=0;n<ps.length;n++){var kv=ps[n].split('=');"
         "if(kv.length>1)add(kv.slice(1).join('='),'cookie:'+(kv[0]||'').trim());}}catch(e){}"
         "return out.slice(0,40).join('\\n');}catch(e){return '';}})()";
    void (*run)(id, SEL, NSString *, void (^)(id, NSError *)) = (void *)objc_msgSend;
    run(webView, evaluate, js, ^(id result, NSError *error) {
        NSString *dump = [result isKindOfClass:NSString.class] ? result : @"";
        NSMutableArray<NSDictionary *> *cands = [NSMutableArray array];
        for (NSString *line in [dump componentsSeparatedByString:@"\n"]) {
            NSRange eq = [line rangeOfString:@"="];
            if (eq.location == NSNotFound || eq.location + 1 >= line.length) continue;
            NSString *key = [line substringToIndex:eq.location];
            NSString *val = [line substringFromIndex:eq.location + 1];
            if (!val.length) continue;
            BOOL dup = NO;
            for (NSDictionary *c in cands) if ([c[@"v"] isEqualToString:val]) { dup = YES; break; }
            if (!dup) [cands addObject:@{@"k": key.lowercaseString ?: @"", @"v": val}];
        }
        // 名字像 token 的排前面
        [cands sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            BOOL ta = [a[@"k"] containsString:@"token"] || [a[@"k"] containsString:@"auth"];
            BOOL tb = [b[@"k"] containsString:@"token"] || [b[@"k"] containsString:@"auth"];
            if (ta == tb) return NSOrderedSame;
            return ta ? NSOrderedAscending : NSOrderedDescending;
        }];
        if (!cands.count) { if (completion) completion(nil); return; }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSString *hit = nil;
            NSInteger tried = 0;
            for (NSDictionary *c in cands) {
                if (tried++ >= 8) break;
                NSString *v = c[@"v"];
                if ([AFBookRead.shared tokenValid:v]) { hit = v; break; }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (hit.length) BRLog([NSString stringWithFormat:@"无纸化阅读 · 从页面存储取到可用 token（候选 %lu 个，试了 %ld 个）",
                                       (unsigned long)cands.count, (long)MIN(tried, 8)]);
                if (completion) completion(hit);
            });
        });
    });
}

// 小程序自建的头有时候带空格/不可见字符，valueForHTTPHeaderField: 会漏掉。
// 早期日志里 /api/authorization 明明有 Cookie 和 Authorization 两个头，
// 取值却全是 nil，就是栽在这里（头名带不可见字符导致精确匹配失败）。
static NSString *BRHeaderValue(NSURLRequest *req, NSString *name) {
    NSString *want = [name.lowercaseString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    for (NSString *k in req.allHTTPHeaderFields) {
        NSString *kk = [[k lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([kk isEqualToString:want]) return req.allHTTPHeaderFields[k];
    }
    return nil;
}

+ (BOOL)sniffRequestForToken:(NSURLRequest *)req {
    @try {
        NSString *host = req.URL.host.lowercaseString ?: @"";
        if (![host containsString:@"zhangwenwh"]) return NO;
        // v6.5.5: 插件自己发的请求带 x-af-book-self 标记，跳过，避免自抓自（递归/误判）
        if (BRHeaderValue(req, @"x-af-book-self").length) return NO;

        // 记住页面上正在读的书：书城接口抽风时用它接着读
        if ([req.URL.path containsString:@"/book/chapter"] || [req.URL.path containsString:@"/user/updateWel"]) {
            for (NSString *pair in [req.URL.query componentsSeparatedByString:@"&"]) {
                if ([pair hasPrefix:@"book_id="]) {
                    NSString *bid = [pair substringFromIndex:8];
                    if (bid.length) [[NSUserDefaults standardUserDefaults] setObject:bid forKey:BRScopedKey(@"afBookLastBook")];
                }
            }
        }

        NSString *mm = BRHeaderValue(req, @"alipayminimark");
        if (mm.length > 8 && ![mm isEqualToString:gBRMiniMark ?: @""]) {
            gBRMiniMark = [mm copy];
        }

        // 先看 Cookie：这个网关的登录态在这里，页面自己发的请求一定带着它
        NSString *ck = BRHeaderValue(req, @"cookie");
        if (ck.length > 8 && [ck containsString:@"="]) {
            NSString *oldCk = BRStoredCookie();
            if (![ck isEqualToString:oldCk ?: @""]) {
                BRSetCookie(ck);
                AFBookRead *self_ = [AFBookRead shared];
                if (!self_.doneToday && !gBRStartedForPage) {
                    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                        if ([self_ cookieValid]) {
                            BRLog(@"无纸化阅读 · Cookie 校验通过，直接开始自动阅读");
                            gBRStartedForPage = YES;
                            [self_ startWithAuthCode:nil];
                        }
                    });
                }
            }
        }

        // 不再只认 "Authorization: Bearer xxx"。有的版本走 x-token / token / 查询参数，
        // 只认 Bearer 会在换实例、换版本时静默失效（就是"点进去翻页了但插件没动"的那种）。
        NSMutableArray<NSString *> *raws = [NSMutableArray array];
        for (NSString *h in @[@"authorization", @"token", @"x-token", @"access-token", @"x-access-token", @"ali-token", @"x-auth-token", @"x-token-id"]) {
            NSString *v = BRHeaderValue(req, h);
            if (v.length) [raws addObject:v];
        }
        NSString *q = req.URL.query ?: @"";
        for (NSString *pair in [q componentsSeparatedByString:@"&"]) {
            if ([pair.lowercaseString hasPrefix:@"token="]) {
                [raws addObject:[pair substringFromIndex:6]];
            }
        }
        if (!raws.count) {
            // 阅读网关的请求已经出来了，但一个 token 头都没有：说明这个实例的登录态不在请求头里
            gBRAuthMissCount++;
            return NO;
        }

        NSString *token = [raws.firstObject copy];
        for (NSString *r in raws) {
            NSString *t = r;
            if ([t.lowercaseString hasPrefix:@"bearer "]) t = [t substringFromIndex:7];
            t = [t stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" \"\n\r\t'"]];
            if (t.length >= 12) { token = t; break; }
        }
        if (token.length < 12) return NO;
        static NSTimeInterval lastAt = 0;
        NSTimeInterval now = [NSDate date].timeIntervalSince1970;
        if (now - lastAt < 20) return NO;
        lastAt = now;
        AFBookRead *self_ = [AFBookRead shared];
        if (!self_.enabled) return NO;
        BRLog([NSString stringWithFormat:@"无纸化阅读 · 从页面请求头里发现 token（长度 %lu，开头 %@…）",
               (unsigned long)token.length, [token substringToIndex:MIN((NSUInteger)8, token.length)]]);
        // 页面自己带出来的 token 一般是活的 JWT：这种直接信，不再用探针否决。
        // 老逻辑死在"探针三个接口都不通"上，页面明明登录着也被判无效，只能干等。
        BOOL jwt = token.length > 60 && [[token componentsSeparatedByString:@"."] count] >= 3;
        // v6.5.62: 页面登录态指纹变化时给一次只读引导（纯展示，不发包、不改判据）。
        //   账号标签[账号N]只由支付宝森林回包的 loginUserBaseInfo.userId 驱动，
        //   换号/换软件后若没进森林首页，uid 识别不到就会停在旧账号标签。
        static NSString *sLastTokenFp662 = nil;
        NSString *fp662 = [token substringToIndex:MIN((NSUInteger)16, token.length)];
        BOOL fpChanged662 = jwt && ![fp662 isEqualToString:sLastTokenFp662];
        sLastTokenFp662 = fp662;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            if (jwt || [self_ tokenValid:token]) {
                [self_ saveToken:token];
                BRLog(jwt ? @"无纸化阅读 · 页面自带 token（JWT 形态），直接接管，不再等探针"
                          : @"无纸化阅读 · 请求头 token 校验通过，已接管（不用 authCode 了）");
                if (fpChanged662) {
                    BRLog(@"无纸化阅读 · 页面登录态已更新；若刚切换支付宝账号，请进一次蚂蚁森林首页停留几秒让插件识别新账号标签");
                }
                if (![self_ doneToday]) [self_ startWithToken:token];
            }
        });
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}

// 直接看网关回包：/api/authorization 之类会回 {code:2000,data:{token:"..."}}。
// 请求头里没有 Bearer 不代表服务端没给 token，之前一直只盯请求头，所以永远等不到。
+ (BOOL)sniffResponseData:(NSData *)data url:(NSURL *)url response:(NSURLResponse *)resp {
    @try {
        NSString *host = url.host.lowercaseString ?: @"";
        if (![host containsString:@"zhangwenwh"]) return NO;

        // Set-Cookie 也顺手收一份（阅读站若走 Cookie 会话，这里能拿到）
        if ([resp isKindOfClass:NSHTTPURLResponse.class]) {
            NSDictionary *hd = [(NSHTTPURLResponse *)resp allHeaderFields];
            for (NSString *k in hd) {
                if ([k.lowercaseString isEqualToString:@"set-cookie"]) {
                    NSString *v = [hd[k] description];
                    if (v.length > 8) {
                        NSArray *pairs = [v componentsSeparatedByString:@";"];
                        if (pairs.count) {
                            NSString *one = pairs[0];
                            NSString *old = BRStoredCookie();
                            NSString *cname = [one componentsSeparatedByString:@"="].firstObject ?: @"";
                            BOOL dup = cname.length && [old containsString:[cname stringByAppendingString:@"="]];
                            if (one.length && !dup) {
                                NSString *merged = old.length ? [old stringByAppendingFormat:@"; %@", one] : one;
                                BRSetCookie(merged);
                                BRLog([NSString stringWithFormat:@"无纸化阅读 · 收到 Set-Cookie：%@", [one componentsSeparatedByString:@"="].firstObject ?: @"?"]);
                            }
                        }
                    }
                }
            }
        }

        if (!data.length) return NO;
        id jo = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (!jo) return NO;

        __block NSString *found = nil;
        __block void (^walk)(id, NSInteger);
        walk = ^(id obj, NSInteger depth) {
            if (found || depth > 4) return;
            if ([obj isKindOfClass:NSDictionary.class]) {
                for (NSString *k in (NSDictionary *)obj) {
                    id v = ((NSDictionary *)obj)[k];
                    NSString *lk = k.lowercaseString;
                    if ([v isKindOfClass:NSString.class] && [lk containsString:@"token"] && [v length] > 20) { found = v; return; }
                    walk(v, depth + 1);
                }
            } else if ([obj isKindOfClass:NSArray.class]) {
                for (id v in (NSArray *)obj) walk(v, depth + 1);
            }
        };
        walk(jo, 0);
        if (!found.length) return NO;
        NSString *token = found;
        if ([token.lowercaseString hasPrefix:@"bearer "]) token = [token substringFromIndex:7];
        if (token.length < 20) return NO;
        if ([token isEqualToString:[[NSUserDefaults standardUserDefaults] stringForKey:kBRTokenKey]]) return NO;

        AFBookRead *me = [AFBookRead shared];
        BRLog([NSString stringWithFormat:@"无纸化阅读 · 从网关回包里拿到 token（长度 %lu，开头 %@…）",
               (unsigned long)token.length, [token substringToIndex:MIN((NSUInteger)8, token.length)]]);
        [me saveToken:token];
        if (!me.doneToday && !gBRStartedForPage) {
            gBRStartedForPage = YES;
            [me startWithToken:token];
        }
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}

- (NSString *)cachedToken {
    return [[NSUserDefaults standardUserDefaults] stringForKey:kBRTokenKey];
}

- (void)saveToken:(NSString *)token {
    [[NSUserDefaults standardUserDefaults] setObject:token ?: @"" forKey:kBRTokenKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (NSDictionary *)probeForestPro:(NSString *)token {
    NSString *resp = BRRequest(@"GET", @"/user/forestPro", nil, token, BRReferer(nil, nil));
    if (!resp.length) resp = BRRequest(@"GET", @"/user/forestPop", nil, token, BRReferer(nil, nil));
    id jo = BRJSON(resp);
    NSDictionary *data = [jo isKindOfClass:NSDictionary.class] && [jo[@"data"] isKindOfClass:NSDictionary.class] ? jo[@"data"] : nil;
    return data;
}

// 只靠 Cookie 探一下登录态：/user/info 能回 data.user_id 就算登录着
- (BOOL)cookieValid {
    if (!BRCookieHeader().length) return NO;
    NSString *ir = BRRequest(@"GET", @"/user/info", nil, nil, BRReferer(nil, nil));
    id ijo = BRJSON(ir);
    NSDictionary *info = [ijo isKindOfClass:NSDictionary.class] && [ijo[@"data"] isKindOfClass:NSDictionary.class] ? ijo[@"data"] : nil;
    if (info && (info[@"user_id"] || info[@"id"] || info[@"nick_name"])) return YES;
    NSString *pr = BRRequest(@"GET", @"/user/forestPro", nil, nil, BRReferer(nil, nil));
    id pjo = BRJSON(pr);
    NSDictionary *pro = [pjo isKindOfClass:NSDictionary.class] && [pjo[@"data"] isKindOfClass:NSDictionary.class] ? pjo[@"data"] : nil;
    if (pro && (pro[@"total"] != nil || pro[@"current"] != nil)) return YES;
    return NO;
}

- (BOOL)tokenValid:(NSString *)token {
    if (token.length < 12) return NO;
    if ([token.lowercaseString containsString:@"null"]) return NO;

    // 1) 老判定：POST /authorization 带 Bearer，部分版本回 data=="success"
    NSString *resp = BRRequest(@"POST", @"/authorization", @{}, token, BRReferer(nil, nil));
    id jo = BRJSON(resp);
    id data = [jo isKindOfClass:NSDictionary.class] ? jo[@"data"] : nil;
    if ([data isKindOfClass:NSString.class] && [data isEqualToString:@"success"]) return YES;
    if ([data isKindOfClass:NSDictionary.class] && (data[@"token"] || data[@"user_id"])) return YES;
    if ([data isKindOfClass:NSArray.class] && [data count] > 0) return YES;

    // 2) 真正要用的接口：/user/forestPro 能返回进度就说明 token 是活的
    NSDictionary *pro = [self probeForestPro:token];
    if (pro && (pro[@"total"] != nil || pro[@"current"] != nil)) return YES;

    // 3) 兜底：/user/info 能拿到账号信息也算有效
    NSString *ir = BRRequest(@"GET", @"/user/info", nil, token, BRReferer(nil, nil));
    id ijo = BRJSON(ir);
    NSDictionary *info = [ijo isKindOfClass:NSDictionary.class] && [ijo[@"data"] isKindOfClass:NSDictionary.class] ? ijo[@"data"] : nil;
    if (info && (info[@"user_id"] || info[@"id"] || info[@"nick_name"])) return YES;

    // 4) 再宽一档：只要任意一个用户接口回了 data 字典，就认为 token 是活的（读不到字段多半是接口版本变了）
    if (pro.count > 0 || info.count > 0) return YES;

    return NO;
}

- (void)runLoopWithAuthCode:(NSString *)authCode {
    AntForestManager *m = [AntForestManager sharedInstance];
    NSString *token = [self cachedToken];
    if (![self tokenValid:token]) {
        if ([self cookieValid]) {
            BRLog(@"无纸化阅读 · 这个网关不用 token，页面 Cookie 就是登录态，直接开读");
            token = nil;
        } else {
        if (!authCode.length) {
            authCode = [[NSUserDefaults standardUserDefaults] stringForKey:BRScopedKey(@"afBookReadAuthCode")];
        }
        if (!authCode.length) {
            // 页面其实一直在发 Bearer，只是这一轮还没轮到抓包回调；别再教用户"去打开一次小程序"
            NSString *seen = [[NSUserDefaults standardUserDefaults] stringForKey:kBRTokenKey];
            if (seen.length) {
                token = seen;
                gBRTokenFromPage = NO;   // 这是缓存里的旧 token，不是页面这次给的
                BRLog(@"无纸化阅读 · 用上次抓到的 token 继续（网关头里就是它）");
            } else {
                BRLog(@"无纸化阅读 · 还没有可用 token：等页面发出带 Authorization 的请求，抓到就自动开始（一般 2~5 秒）");
                return;
            }
        } else {
        BRLog(@"无纸化阅读 · 正在用 authCode 登录阅读网关…");
        NSString *resp = BRRequest(@"POST", @"/authorization",
                                   @{@"auth_code": authCode, @"app_id": kBRAppId, @"cid": @"7001"},
                                   nil, BRReferer(nil, nil));
        BRDiag661(@"authorization", resp);
        id jo = BRJSON(resp);
        NSInteger code = [jo isKindOfClass:NSDictionary.class] ? [jo[@"code"] integerValue] : -1;
        NSString *tk = [jo isKindOfClass:NSDictionary.class] ? ([jo[@"data"] isKindOfClass:NSDictionary.class] ? jo[@"data"][@"token"] : nil) : nil;
        if (code != 2000 || !tk.length) {
            NSString *msg = [jo isKindOfClass:NSDictionary.class] ? (jo[@"msg"] ?: @"") : @"";
            BRLog([NSString stringWithFormat:@"无纸化阅读 · 登录失败（code=%ld %@）", (long)code, msg]);
            return;
        }
        token = tk;
        [self saveToken:token];
        [[NSUserDefaults standardUserDefaults] setObject:authCode forKey:BRScopedKey(@"afBookReadAuthCode")];
        BRLog(@"无纸化阅读 · 登录成功，token 已缓存");
        }
        }
    }

    NSDictionary *pro0 = [self probeForestPro:token];
    BRDiag661(@"probeForestPro", pro0 ?: @"<nil>");
    if (!pro0) {
        if (!gBRTokenFromPage) {
            // 缓存里的 token 已经过期：这一轮一张书也别试（试了就是 0 收益 + 刷一串书名）。
            // 老老实实等页面发出带鉴权的请求，抓到新 token 会自己再来一遍。
            BRLog(@"无纸化阅读 · 缓存 token 已失效，本轮先不动：等页面重新登录（进首页或翻一页书都行），拿到新 token 立刻自动开跑");
            return;
        }
        BRLog(@"无纸化阅读 · 进度接口没给数据（页面 token 也暂未生效），先拿一本书试报一节；连章节都取不到会直接停");
    }

    NSInteger total = 150, current = 0, gained = 0, idxFail = 0, stall = 0, bookFail = 0;
    // v6.5.7 对齐上游每5章查一次进度：sinceCheck=距上次查询的上报章数；lastEnergy=上次结算的进度基线(-1表示未建立)
    NSInteger sinceCheck = 0, lastEnergy = -1;
    BOOL nearFull = NO, firstChapter = YES;
    NSMutableSet *tried = [NSMutableSet set];
    NSTimeInterval deadline = [[NSDate date] timeIntervalSince1970] + 45 * 60;
    NSInteger loops = 0;

    while ([[NSDate date] timeIntervalSince1970] < deadline && loops < 400) {
        loops++;
        // 跑到一半页面换了新 token（旧 token 401 时很常见），立刻改用新的，不要拿旧的一路撞墙
        NSString *liveToken = [[NSUserDefaults standardUserDefaults] stringForKey:kBRTokenKey];
        if (liveToken.length && ![liveToken isEqualToString:token ?: @""]) {
            token = liveToken;
            BRLog(@"无纸化阅读 · 途中拿到新 token，已切换到最新一张");
        }
        NSString *idx = BRRequest(@"GET", @"/index/index?type=1", nil, token, BRReferer(nil, nil));
        id jo = BRJSON(idx);
        BRDiag661(@"index/index", idx);
        if (![jo isKindOfClass:NSDictionary.class]) {
            idxFail++;
            if (idxFail >= 3) {
                BRLog(@"无纸化阅读 · 书城接口连续 3 次没响应（token 可能已失效），本轮停");
                break;
            }
            continue;
        }
        NSArray *blocks = [jo isKindOfClass:NSDictionary.class] && [jo[@"data"] isKindOfClass:NSArray.class] ? jo[@"data"] : nil;
        NSDictionary *book = nil;
        NSUInteger seenBooks = 0, freeBooks = 0, alreadyTry = 0;
        NSMutableArray *freeCandidates = [NSMutableArray array];
        NSString *lastBook = [[NSUserDefaults standardUserDefaults] stringForKey:BRScopedKey(@"afBookLastBook")];
        for (NSDictionary *blk in blocks) {
            NSArray *res = [blk isKindOfClass:NSDictionary.class] ? blk[@"block_resource"] : nil;
            if (![res isKindOfClass:NSArray.class]) continue;
            for (NSDictionary *b in res) {
                if (![b isKindOfClass:NSDictionary.class]) continue;
                seenBooks++;
                NSString *bid = [NSString stringWithFormat:@"%@", b[@"book_id"] ?: @""];
                if (!bid.length) continue;
                NSString *price = [NSString stringWithFormat:@"%@", b[@"price"] ?: @""];
                double pv = price.doubleValue;
                // 免费判定：价格 0 / 带 free，或服务端直接给了免费标记（isFree/charge/free 字段）
                // 只有“明确标价 > 0”才算收费书。书目里很多免费小说根本没有 price 字段（或为空串），
                // 以前按“必须有 price==0 才算免费”过滤，结果整架书都被当成不免费 → 永远退回上一本，
                // 于是天天读同一本，还可能正好是收费书。
                BOOL isPaid = (pv > 0) && ![price.lowercaseString containsString:@"free"];
                id freeFlag = b[@"isFree"];
                if ([freeFlag respondsToSelector:@selector(boolValue)] && [freeFlag boolValue]) isPaid = NO;
                if ([b[@"charge"] respondsToSelector:@selector(integerValue)] && [b[@"charge"] integerValue] > 0) isPaid = YES;
                if (!isPaid) freeBooks++;
                if ([tried containsObject:bid]) { alreadyTry++; continue; }
                if (isPaid) continue;   // 收费书一律不读
                [freeCandidates addObject:b];
            }
        }
        if (freeCandidates.count > 0) {
            // 每次随机挑一本，并且优先避开上一轮那本 —— 以前每次都从书架第一本免费书开始，天天读同一本。
            NSMutableArray *pool = [freeCandidates mutableCopy];
            if (pool.count > 1 && lastBook.length) {
                NSMutableArray *others = [NSMutableArray array];
                for (NSDictionary *b in pool) {
                    NSString *bid = [NSString stringWithFormat:@"%@", b[@"book_id"] ?: @""];
                    if (![bid isEqualToString:lastBook]) [others addObject:b];
                }
                if (others.count > 0) pool = others;
            }
            NSUInteger pick = (NSUInteger)arc4random_uniform((uint32_t)pool.count);
            book = pool[pick];
            if (freeCandidates.count > 1) {
                BRLog([NSString stringWithFormat:@"无纸化阅读 · 免费书 %lu 本，随机挑第 %lu 本：%@",
                       (unsigned long)freeCandidates.count, (unsigned long)(pick + 1), book[@"name"] ?: @"未命名"]);
            }
        }
        if (!book) {
            // 书城这次没给出“免费且没读过”的书（首页接口偶发空块，或整架都是收费书）。
            // 只有明确没有免费书时才退回上次那本（它至少已确认能读），绝不挑收费书。
            NSString *last = [[NSUserDefaults standardUserDefaults] stringForKey:BRScopedKey(@"afBookLastBook")];
            if (last.length && freeBooks == 0) {
                book = @{ @"book_id": last, @"name": @"（继续上次那本）" };
                BRLog([NSString stringWithFormat:@"无纸化阅读 · 书城这次没有免费书（%lu 块 / %lu 本），接着读上次的 %@", (unsigned long)blocks.count, (unsigned long)seenBooks, last]);
            } else {
                BRLog([NSString stringWithFormat:@"无纸化阅读 · 书城没给可用书（%lu 块 / %lu 本 / 免费 %lu / 已读 %lu），本轮结束", (unsigned long)blocks.count, (unsigned long)seenBooks, (unsigned long)freeBooks, (unsigned long)alreadyTry]);
                break;
            }
        }
        NSString *bookId = [NSString stringWithFormat:@"%@", book[@"book_id"] ?: @""];
        NSString *bookName = book[@"name"] ?: @"未命名";
        [tried addObject:bookId];
        [[NSUserDefaults standardUserDefaults] setObject:bookId forKey:BRScopedKey(@"afBookLastBook")];

        // 从上次读到的章节接着读（那之前的章节已经拿过能量，重读是 0 收益）
        NSString *resumeCid = BRProgressForBook(bookId);
        NSDictionary *chapter = nil;
        if (resumeCid.length) {
            NSString *rr = BRRequest(@"GET", [NSString stringWithFormat:@"/book/chapter?book_id=%@&chapter_id=%@", bookId, resumeCid], nil, token, BRReferer(bookId, resumeCid));
            BRDiag661(@"chapter_resume", rr);
            id rjo = BRJSON(rr);
            chapter = [rjo isKindOfClass:NSDictionary.class] && [rjo[@"data"] isKindOfClass:NSDictionary.class] ? rjo[@"data"] : nil;
            if (chapter) {
                BRLog([NSString stringWithFormat:@"无纸化阅读 ·《%@》从上次进度接着读（章节 %@）", bookName, resumeCid]);
            } else {
                BRLog([NSString stringWithFormat:@"无纸化阅读 ·《%@》记住的章节 %@ 取不到，回退到第一章", bookName, resumeCid]);
            }
        }
        if (!chapter) {
            NSString *chapterResp = BRRequest(@"GET", [NSString stringWithFormat:@"/book/chapter?book_id=%@", bookId], nil, token, BRReferer(bookId, nil));
            BRDiag661(@"chapter_first", chapterResp);
            id cjo = BRJSON(chapterResp);
            chapter = [cjo isKindOfClass:NSDictionary.class] && [cjo[@"data"] isKindOfClass:NSDictionary.class] ? cjo[@"data"] : nil;
        }
        if (!chapter) {
            // 章节接口连续取不到，多半是 token 已失效 / 网关拒绝；
            // 以前这里默默换下一本，一轮能把书城 50 多本全刷一遍，看起来“读了很多书”，其实 0 收益。
            bookFail++;
            BRLog([NSString stringWithFormat:@"无纸化阅读 ·《%@》取不到章节（连续第 %ld 本），先不换书继续试", bookName, (long)bookFail]);
            if (bookFail >= 3) {
                BRLog(@"无纸化阅读 · 连续 3 本书都取不到章节，token 很可能已失效，本轮停（重新进一次阅读小程序拿新 token 即可）");
                break;
            }
            continue;
        }
        bookFail = 0;

        while (chapter && [[NSDate date] timeIntervalSince1970] < deadline && loops < 400) {
            loops++;
            NSString *cid = [NSString stringWithFormat:@"%@", chapter[@"id"] ?: @""];
            NSString *nextId = [NSString stringWithFormat:@"%@", chapter[@"next_id"] ?: @""];
            NSString *cname = chapter[@"name"] ?: @"";
            if (!cid.length) break;

            // v6.5.7 对齐上游 ReadForestTask(CHECK_EVERY_CHAPTERS=5)：
            //   首章必查（确认满额/建立基线），之后平时每5章查一次，临近满额(剩≤8g)每章查，减少 forestPro 请求密度。
            //   能量按“本次查到的进度 - 上次基线进度”的差值记账，中间跳过的章节能量在下次查询时一次性补记，不丢。
            BOOL didCheck = firstChapter || nearFull || (sinceCheck >= 5);
            NSInteger chaptersCovered = sinceCheck + 1;  // 本次查询覆盖的章节数（首章=1）
            if (didCheck) {
                NSString *progResp = BRRequest(@"GET", @"/user/forestPro", nil, token, BRReferer(bookId, cid));
                BRDiag661(@"forestPro_before", progResp);
                id pjo = BRJSON(progResp);
                if ([pjo isKindOfClass:NSDictionary.class] && [pjo[@"data"] isKindOfClass:NSDictionary.class]) {
                    current = [pjo[@"data"][@"current"] integerValue];
                    total = [pjo[@"data"][@"total"] integerValue] ?: 150;
                }
                if (current >= total) {
                    BRLog([NSString stringWithFormat:@"无纸化阅读 · 今日已满额 %ld/%ld g（服务端已打满，无需再读）", (long)current, (long)total]);
                    [self markDone];
                    return;
                }
                if (lastEnergy < 0) lastEnergy = current;  // 建立首章结算基线
                firstChapter = NO;
                sinceCheck = 0;
                nearFull = (total - current <= 8);
            }

            NSInteger secs = 333 + arc4random_uniform(668);
            NSString *welResp = BRRequest(@"POST", @"/user/updateWel",
                      @{@"time": @(secs), @"chapter_id": @([cid longLongValue]), @"book_id": bookId},
                      token, BRReferer(bookId, cid));
            BRDiag661(@"updateWel", welResp);
            NSString *recentResp = BRRequest(@"POST", @"/book/set_read_recently",
                      @{@"book_id": bookId, @"chapter_id": cid, @"chapter_name": cname ?: @""},
                      token, BRReferer(bookId, cid));
            BRDiag661(@"set_read_recently", recentResp);
            [NSThread sleepForTimeInterval:1.1];

            // v6.5.7 对齐上游：只在查询章结算能量差。中间跳过的 4 章照常上报，
            //   其能量在本次查询时按 (now - lastEnergy) 差值一次性补记，总量不丢、记账入口不变。
            if (didCheck) {
                NSString *p2 = BRRequest(@"GET", @"/user/forestPro", nil, token, BRReferer(bookId, cid));
                BRDiag661(@"forestPro_after", p2);
                id pjo2 = BRJSON(p2);
                NSInteger now = current;
                if ([pjo2 isKindOfClass:NSDictionary.class] && [pjo2[@"data"] isKindOfClass:NSDictionary.class]) {
                    now = [pjo2[@"data"][@"current"] integerValue];
                    total = [pjo2[@"data"][@"total"] integerValue] ?: total;
                }
                NSInteger gain = (lastEnergy >= 0 && now > lastEnergy) ? (now - lastEnergy) : 0;
                if (gain > 0) {
                    stall = 0;
                    gained += gain;
                    BRLog([NSString stringWithFormat:@"无纸化阅读 ·《%@》近 %ld 章进度 %ld/%ld g（本次 +%ldg）",
                                    bookName, (long)chaptersCovered, (long)now, (long)total, (long)gain]);
                    [[AntForestManager sharedInstance] addPlayEnergy:gain source:@"无纸化阅读"]; // v6.5.3 移植：统一记账入口
                } else {
                    stall++;
                    if (stall >= 8) {
                        BRLog([NSString stringWithFormat:@"无纸化阅读 · 连续 %ld 次查询进度没涨（%ld/%ld g），可能是重读老章节或 token 被卡，本轮先停（下次从记住的章节接着读）", (long)stall, (long)now, (long)total]);
                        BRLog([NSString stringWithFormat:@"🔍[诊断661] stall上下文 · tokenLen=%lu fromPage=%d 书=%@ cid=%@ 上报时长=%ld秒 基线=%ld 当前=%ld",
                               (unsigned long)(token.length), (int)gBRTokenFromPage, bookName, cid, (long)secs, (long)lastEnergy, (long)now]);
                        return;
                    }
                }
                lastEnergy = now;
                current = now;
                nearFull = (total - current <= 8);
                if (current >= total) {
                    BRLog([NSString stringWithFormat:@"无纸化阅读 · 今日已满额 %ld/%ld g（服务端已打满，无需再读）", (long)current, (long)total]);
                    [self markDone];
                    return;
                }
            } else {
                sinceCheck++;   // 未查询的章节累加，满 5 章后下章开头触发查询
            }
            if (!nextId.length || [nextId isEqualToString:@"0"] || [nextId isEqualToString:cid]) {
                BRSetProgress(bookId, nil);   // 这本书读完了，下次换书时从第一章重新判断
                break;
            }
            BRSetProgress(bookId, nextId);    // 记住“下次从这一章接着读”

            NSString *nextResp = BRRequest(@"GET", [NSString stringWithFormat:@"/book/chapter?book_id=%@&chapter_id=%@", bookId, nextId], nil, token, BRReferer(bookId, nextId));
            id njo = BRJSON(nextResp);
            chapter = [njo isKindOfClass:NSDictionary.class] && [njo[@"data"] isKindOfClass:NSDictionary.class] ? njo[@"data"] : nil;
        }
    }

    BRLog([NSString stringWithFormat:@"无纸化阅读 · 本轮结束，进度 %ld/%ld g（新增 %ldg）", (long)current, (long)total, (long)gained]);
}

// v6.5.3 移植：首页后台循环入口——用已缓存的 Cookie/token 直接跑一轮上报。
//   不依赖任何页面 webview；没有缓存登录态时会打一条低频日志后返回，等进一次阅读页抓登录态。
- (void)runFromHomeLoop {
    if (![self enabled]) return;
    // v6.5.8 P1 门禁收口：接入三件套单一出口（全局+总闸+静默），静默期不再上报，风控口径收紧不放松。
    if (![[AntForestManager sharedInstance] afAutomationBaseGateOpen]) return;
    if ([self doneToday]) return;
    if (gBRRunning) return; // 页面流程正在跑，避免重复
    // 没有任何登录态：低频日志提示后返回（不进页面拿不到，符合 iOS 能力边界）
    NSString *cached = [self cachedToken];
    BOOL hasLogin = (cached.length > 0) || BRStoredCookie().length > 0 || BRJarCookie().length > 0;
    if (!hasLogin) {
        static NSTimeInterval sLastNoLoginLog = 0;
        NSTimeInterval now = [NSDate date].timeIntervalSince1970;
        if (now - sLastNoLoginLog > 1800) {
            sLastNoLoginLog = now;
            BRLog(@"无纸化阅读 · 首页定时检查：尚无登录态，进一次「无纸化阅读」小程序即可自动抓取，之后首页会一直自动跑");
        }
        return;
    }
    @synchronized (self) { if (gBRRunning) return; gBRRunning = YES; }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @try {
            [self runLoopWithAuthCode:nil];
        } @finally {
            @synchronized (self) { gBRRunning = NO; }
        }
    });
}

@end