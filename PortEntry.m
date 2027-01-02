#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>

#import "antforest/AntForestManager.h"
#import "antforest/StepSimulator.h"
#import "antforest/AFBookRead.h"
#import <AVFoundation/AVFoundation.h>
#import "antforest/DebugTool/blankcaf.h"
#import "antforest/DebugTool/UIView+Toast.h"
#import <mach/mach.h>

// ===== v6.9.43: 诊断包（全量运行日志）extern + NSLog 捕获 =====
extern void AFDiagNSLog6943(NSString *fmt, ...);
extern NSArray<NSString *> *afDiagPackRead6943(void);
extern void afDiagPackClear6943(void);
#define NSLog(...) AFDiagNSLog6943(__VA_ARGS__)

// ===== v6.0.2 品牌与版本集中定义：所有界面显示统一取这里，升版本只改这两行 =====
#define AF_BRAND_NAME   @"ZL专属版"
#define AF_VERSION_TAG  @"v6.9.57"

// v6.0.0 移植：统计按uid隔离 —— 与 AntForestManager.m 内 helper 同逻辑(清空按钮需读写同一作用域)。
static NSString *afPortStatsScope(void) {
    NSString *uid = [AntForestManager sharedInstance].myUserId;
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"];
    return (uid.length ? uid : @"__unknown__");
}
static NSString *afPortStatsScopedKey(NSString *baseKey) {
    return [NSString stringWithFormat:@"%@_%@", baseKey, afPortStatsScope()];
}
// v6.5.45 C: 与 AntForestManager.afSafeLogScope6545 同口径的 uid 文件名白名单，挡住 ".." 与路径分隔符
static NSString *afPortSafeLogScope6545(void) {
    NSString *scope = afPortStatsScope();
    static NSCharacterSet *allowed6545 = nil;
    static dispatch_once_t onceToken6545;
    dispatch_once(&onceToken6545, ^{
        allowed6545 = [NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_-"];
    });
    if (!scope.length || scope.length > 64) return @"__unknown__";
    for (NSUInteger i = 0; i < scope.length; i++) {
        if (![allowed6545 characterIsMember:[scope characterAtIndex:i]]) return @"__unknown__";
    }
    return scope;
}


#pragma mark - 视觉主题：天空蓝渐变 + 毛玻璃卡片

static UIColor *afThemeColor(uint32_t rgb, CGFloat alpha) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:alpha];
}

static CGColorRef afThemeCGColor(uint32_t rgb, CGFloat alpha) { UIColor *c = afThemeColor(rgb, alpha); return c.CGColor; }
static UIColor *afInkColor(void) { return afThemeColor(0x19384D, 1.0); }
static UIColor *afMutedColor(void) { return afThemeColor(0x5D7C8F, 1.0); }
static UIColor *afDeepTeal(void) { return afThemeColor(0x147D69, 1.0); }
static UIColor *afAccentGreen(void) { return afThemeColor(0x27BD8B, 1.0); }
static UIColor *afAccentBlue(void) { return afThemeColor(0x2F9FE6, 1.0); }
static UIColor *afAccentOrange(void) { return afThemeColor(0xFF8B54, 1.0); }
static UIColor *afAccentPurple(void) { return afThemeColor(0x7D7BF0, 1.0); }

static UIColor *afAlpha(UIColor *color, CGFloat alpha) { return [color colorWithAlphaComponent:alpha]; }

static void afGlassCard(UIView *view, CGFloat radius) {
    if (!view) return;
    view.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.78];
    view.layer.cornerRadius = radius;
    view.layer.borderWidth = 1.0;
    view.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.88].CGColor;
    view.layer.shadowColor = afThemeCGColor(0x1E5670, 1.0);
    view.layer.shadowOpacity = 0.10;
    view.layer.shadowRadius = 14.0;
    view.layer.shadowOffset = CGSizeMake(0, 6);
}

static void afStyleSwitch(UISwitch *sw) {
    if (![sw isKindOfClass:UISwitch.class]) return;
    sw.onTintColor = afAccentGreen();
}

// iOS 26（Liquid Glass）起 UISwitch 的视觉尺寸变为 63x28（此前为 51x31），
// 关闭 translatesAutoresizingMaskIntoConstraints 后 Auto Layout 量不到内部尺寸，
// 会把开关宽度算成 0 并让它在容器右侧溢出、被屏幕裁切。
// 这里按当前系统真实尺寸（同时兜底 iOS 26 最小 63x28）给所有自写 Auto Layout 开关补上必需宽高约束。
static CGSize afSwitchNativeSize(UISwitch *sw) {
    CGFloat w = 0, h = 0;
    if ([sw isKindOfClass:UISwitch.class]) {
        CGSize b = sw.bounds.size;
        CGSize ic = sw.intrinsicContentSize;
        CGSize fit = [sw sizeThatFits:CGSizeMake(400, 200)];
        if (b.width > 0 && b.width < 400) w = MAX(w, b.width);
        if (b.height > 0 && b.height < 200) h = MAX(h, b.height);
        if (ic.width > 0 && ic.width < 400) w = MAX(w, ic.width);
        if (ic.height > 0 && ic.height < 200) h = MAX(h, ic.height);
        if (fit.width > 0 && fit.width < 400) w = MAX(w, fit.width);
        if (fit.height > 0 && fit.height < 200) h = MAX(h, fit.height);
    }
    if ([UIDevice.currentDevice.systemVersion compare:@"26.0" options:NSNumericSearch] != NSOrderedAscending) {
        w = MAX(w, 63);
        h = MAX(h, 28);
    }
    if (w < 31 || w > 200) w = 51;
    if (h < 16 || h > 100) h = 31;
    return CGSizeMake(ceil(w), ceil(h));
}

static void afFixSwitchAutoLayoutSize(UISwitch *sw) {
    if (![sw isKindOfClass:UISwitch.class]) {
        if (sw) sw.translatesAutoresizingMaskIntoConstraints = NO;
        return;
    }
    for (NSLayoutConstraint *c in sw.constraints) {
        if ([c.identifier isEqualToString:@"AFSwitchNativeWidth"]) return;
    }
    sw.translatesAutoresizingMaskIntoConstraints = NO;
    CGSize size = afSwitchNativeSize(sw);
    NSLayoutConstraint *wc = [sw.widthAnchor constraintEqualToConstant:size.width];
    NSLayoutConstraint *hc = [sw.heightAnchor constraintEqualToConstant:size.height];
    wc.identifier = @"AFSwitchNativeWidth";
    hc.identifier = @"AFSwitchNativeHeight";
    wc.active = YES;
    hc.active = YES;
}

// 缩放开关（日志面板四列快捷开关）：外层按缩放后的尺寸占位，开关本身保持原尺寸并居中缩放，
// 避免未缩放宽度把其他列挤出去。
static UIView *afScaledSwitchBox(UISwitch *sw, CGFloat scale) {
    CGSize native = afSwitchNativeSize(sw);
    UIView *box = [[UIView alloc] init];
    box.translatesAutoresizingMaskIntoConstraints = NO;
    box.backgroundColor = UIColor.clearColor;
    sw.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:sw];
    sw.transform = CGAffineTransformMakeScale(scale, scale);
    [NSLayoutConstraint activateConstraints:@[
        [sw.centerXAnchor constraintEqualToAnchor:box.centerXAnchor],
        [sw.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
        [sw.widthAnchor constraintEqualToConstant:native.width],
        [sw.heightAnchor constraintEqualToConstant:native.height],
        [box.widthAnchor constraintEqualToConstant:ceil(native.width * scale)],
        [box.heightAnchor constraintEqualToConstant:ceil(native.height * scale)],
    ]];
    return box;
}

static void afTintSwitches(UIView *root) {
    if (!root) return;
    if ([root isKindOfClass:UISwitch.class]) afStyleSwitch((UISwitch *)root);
    for (UIView *sub in root.subviews) afTintSwitches(sub);
}

static void afStyleSegmented(UISegmentedControl *seg) {
    if (!seg) return;
    if (@available(iOS 13.0, *)) {
        seg.selectedSegmentTintColor = afAccentGreen();
        seg.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.55];
    }
    [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: afInkColor(), NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold]} forState:UIControlStateNormal];
    [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: UIColor.whiteColor, NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightBold]} forState:UIControlStateSelected];
}

static void afShowToast(NSString *message) {
    if (!message.length) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ afShowToast(message); });
        return;
    }
    UIWindow *win = nil;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.hidden || w.windowLevel != UIWindowLevelNormal) continue;
        if (w.bounds.size.width > 100 && w.rootViewController) { win = w; break; }
    }
    if (!win) win = UIApplication.sharedApplication.keyWindow;
    if (!win) return;
    for (UIView *old in [win.subviews copy]) {
        if (old.tag == 0xAF70A5) [old removeFromSuperview];
    }
    UIView *toast = [[UIView alloc] init];
    toast.tag = 0xAF70A5;
    toast.backgroundColor = afAlpha(afThemeColor(0x123A33, 1.0), 0.92);
    toast.layer.cornerRadius = 18;
    toast.layer.shadowColor = UIColor.blackColor.CGColor;
    toast.layer.shadowOpacity = 0.18;
    toast.layer.shadowRadius = 10;
    toast.layer.shadowOffset = CGSizeMake(0, 4);
    toast.userInteractionEnabled = NO;
    toast.translatesAutoresizingMaskIntoConstraints = NO;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
    icon.tintColor = afThemeColor(0x6BF0C0, 1.0);
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *label = [[UILabel alloc] init];
    label.text = message;
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    label.textColor = UIColor.whiteColor;
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentLeft;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [toast addSubview:icon];
    [toast addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [icon.leadingAnchor constraintEqualToAnchor:toast.leadingAnchor constant:14],
        [icon.centerYAnchor constraintEqualToAnchor:toast.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:16],
        [icon.heightAnchor constraintEqualToConstant:16],
        [label.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:8],
        [label.trailingAnchor constraintEqualToAnchor:toast.trailingAnchor constant:-16],
        [label.topAnchor constraintEqualToAnchor:toast.topAnchor constant:10],
        [label.bottomAnchor constraintEqualToAnchor:toast.bottomAnchor constant:-10],
    ]];
    [win addSubview:toast];
    [NSLayoutConstraint activateConstraints:@[
        [toast.centerXAnchor constraintEqualToAnchor:win.centerXAnchor],
        [toast.bottomAnchor constraintEqualToAnchor:win.safeAreaLayoutGuide.bottomAnchor constant:-110],
        [toast.widthAnchor constraintLessThanOrEqualToAnchor:win.widthAnchor constant:-48],
    ]];
    toast.alpha = 0;
    toast.transform = CGAffineTransformMakeScale(0.92, 0.92);
    [UIView animateWithDuration:0.18 animations:^{
        toast.alpha = 1;
        toast.transform = CGAffineTransformIdentity;
    } completion:^(__unused BOOL finished) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.22 animations:^{
                toast.alpha = 0;
                toast.transform = CGAffineTransformMakeScale(0.96, 0.96);
            } completion:^(__unused BOOL finished2) {
                [toast removeFromSuperview];
            }];
        });
    }];
}

static void afCopyTextWithToast(NSString *text, NSString *message) {
    if (text.length) UIPasteboard.generalPasteboard.string = text;
    afShowToast(message.length ? message : @"已复制到剪贴板");
}

static void afPushCard(UIViewController *from, UIViewController *to) {
    if (!from || !to) return;
    UINavigationController *nav = from.navigationController;
    if (!nav) return;
    CATransition *transition = [CATransition animation];
    transition.duration = 0.28;
    transition.type = kCATransitionFade;
    transition.subtype = kCATransitionFromBottom;
    transition.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [nav.view.layer addAnimation:transition forKey:@"afCardTransition"];
    [nav pushViewController:to animated:NO];
}

static void afPresentTimePicker(UIViewController *presenter, NSString *title, NSString *currentTime, void (^onSave)(NSString *newTime)) {
    if (!presenter) return;
    NSString *cur = currentTime.length ? currentTime : @"23:00";
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"HH:mm";
    NSDate *currentDate = [formatter dateFromString:cur] ?: [NSDate date];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:@"请选择时间（24 小时制）" preferredStyle:UIAlertControllerStyleAlert];
    UIViewController *vc = [[UIViewController alloc] init];
    vc.preferredContentSize = CGSizeMake(270, 160);
    UIDatePicker *picker = [[UIDatePicker alloc] initWithFrame:CGRectMake(0, 0, 270, 160)];
    picker.datePickerMode = UIDatePickerModeTime;
    if (@available(iOS 13.4, *)) picker.preferredDatePickerStyle = UIDatePickerStyleWheels;
    picker.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    picker.date = currentDate;
    [vc.view addSubview:picker];
    [alert setValue:vc forKey:@"contentViewController"];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *newTime = [formatter stringFromDate:picker.date];
        if (onSave) onSave(newTime);
    }]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

static void afPresentTextInput(UIViewController *presenter, NSString *title, NSString *message, NSString *current, NSString *placeholder, void (^onSave)(NSString *text)) {
    if (!presenter) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull textField) {
        textField.text = current ?: @"";
        textField.placeholder = placeholder;
        textField.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
        if (onSave) onSave(text);
    }]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

static void afPresentChoiceSheet(UIViewController *presenter, UIView *sourceView, NSString *title, NSString *message, NSArray<NSString *> *options, NSInteger currentIndex, void (^onSelect)(NSInteger index)) {
    if (!presenter) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSInteger i = 0; i < (NSInteger)options.count; i++) {
        NSString *t = options[i];
        if (i == currentIndex) t = [t stringByAppendingString:@"  ✓"];
        [sheet addAction:[UIAlertAction actionWithTitle:t style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            if (onSelect) onSelect(i);
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = sourceView ?: presenter.view;
        sheet.popoverPresentationController.sourceRect = sourceView ? sourceView.bounds : CGRectMake(CGRectGetMidX(presenter.view.bounds), CGRectGetMidY(presenter.view.bounds), 1, 1);
    }
    [presenter presentViewController:sheet animated:YES completion:nil];
}

@interface AFThemeBackgroundView : UIView {
    CAGradientLayer *_baseGradient;
    NSArray<CAGradientLayer *> *_glowLayers;
    CAShapeLayer *_hillBack;
    CAShapeLayer *_hillFront;
}
@end

@implementation AFThemeBackgroundView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.clipsToBounds = YES;
        self.backgroundColor = afThemeColor(0xE7F7FB, 1.0);

        _baseGradient = [CAGradientLayer layer];
        _baseGradient.colors = @[
            (__bridge id)afThemeCGColor(0xB9E4FF, 1.0),
            (__bridge id)afThemeCGColor(0xDDF5F6, 1.0),
            (__bridge id)afThemeCGColor(0xF1FBF4, 1.0),
        ];
        _baseGradient.locations = @[@0.0, @0.48, @1.0];
        _baseGradient.startPoint = CGPointMake(0.12, 0.0);
        _baseGradient.endPoint = CGPointMake(0.88, 1.0);
        [self.layer addSublayer:_baseGradient];

        NSArray<UIColor *> *glowColors = @[
            [UIColor colorWithWhite:1.0 alpha:0.82],
            afAlpha(afAccentGreen(), 0.26),
            afAlpha(afAccentBlue(), 0.22),
        ];
        NSMutableArray<CAGradientLayer *> *glows = [NSMutableArray array];
        for (UIColor *c in glowColors) {
            CAGradientLayer *g = [CAGradientLayer layer];
            g.type = kCAGradientLayerRadial;
            g.colors = @[(__bridge id)c.CGColor, (__bridge id)[c colorWithAlphaComponent:0.0].CGColor];
            g.locations = @[@0.0, @1.0];
            g.startPoint = CGPointMake(0.5, 0.5);
            g.endPoint = CGPointMake(1.0, 0.5);
            [self.layer addSublayer:g];
            [glows addObject:g];
        }
        _glowLayers = glows;

        _hillBack = [CAShapeLayer layer];
        UIColor *hillBackColor = afAlpha(afAccentGreen(), 0.16);
        _hillBack.fillColor = hillBackColor.CGColor;
        [self.layer addSublayer:_hillBack];

        _hillFront = [CAShapeLayer layer];
        UIColor *hillFrontColor = afAlpha(afThemeColor(0x8DDDC4, 1.0), 0.24);
        _hillFront.fillColor = hillFrontColor.CGColor;
        [self.layer addSublayer:_hillFront];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    if (w <= 0 || h <= 0) return;
    _baseGradient.frame = self.bounds;
    if (_glowLayers.count >= 3) {
        _glowLayers[0].frame = CGRectMake(w * 0.40, -h * 0.18, w * 0.9, w * 0.9);
        _glowLayers[1].frame = CGRectMake(-w * 0.3, h * 0.42, w * 0.95, w * 0.95);
        _glowLayers[2].frame = CGRectMake(w * 0.35, h * 0.58, w * 0.85, w * 0.85);
    }
    UIBezierPath *p1 = [UIBezierPath bezierPath];
    [p1 moveToPoint:CGPointMake(0, h)];
    [p1 addLineToPoint:CGPointMake(0, h * 0.86)];
    [p1 addCurveToPoint:CGPointMake(w, h * 0.80) controlPoint1:CGPointMake(w * 0.30, h * 0.75) controlPoint2:CGPointMake(w * 0.68, h * 0.93)];
    [p1 addLineToPoint:CGPointMake(w, h)];
    [p1 closePath];
    _hillBack.frame = self.bounds;
    _hillBack.path = p1.CGPath;

    UIBezierPath *p2 = [UIBezierPath bezierPath];
    [p2 moveToPoint:CGPointMake(0, h)];
    [p2 addLineToPoint:CGPointMake(0, h * 0.93)];
    [p2 addCurveToPoint:CGPointMake(w, h * 0.90) controlPoint1:CGPointMake(w * 0.35, h * 0.86) controlPoint2:CGPointMake(w * 0.70, h * 0.99)];
    [p2 addLineToPoint:CGPointMake(w, h)];
    [p2 closePath];
    _hillFront.frame = self.bounds;
    _hillFront.path = p2.CGPath;
}

@end

static void afThemeApply(UIViewController *vc) {
    if (!vc) return;
    UIView *root = vc.view;
    root.backgroundColor = [UIColor clearColor];
    if ([root isKindOfClass:[UITableView class]]) {
        UITableView *tv = (UITableView *)root;
        tv.backgroundColor = [UIColor clearColor];
        if (![tv.backgroundView isKindOfClass:[AFThemeBackgroundView class]]) {
            AFThemeBackgroundView *bg = [[AFThemeBackgroundView alloc] initWithFrame:root.bounds];
            bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            tv.backgroundView = bg;
        }
    } else {
        AFThemeBackgroundView *bg = (AFThemeBackgroundView *)[root viewWithTag:0xAF7E01];
        if (![bg isKindOfClass:[AFThemeBackgroundView class]]) {
            bg = [[AFThemeBackgroundView alloc] initWithFrame:root.bounds];
            bg.tag = 0xAF7E01;
            bg.translatesAutoresizingMaskIntoConstraints = NO;
            [root insertSubview:bg atIndex:0];
            [NSLayoutConstraint activateConstraints:@[
                [bg.topAnchor constraintEqualToAnchor:root.topAnchor],
                [bg.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
                [bg.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
                [bg.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
            ]];
        }
    }
    if (@available(iOS 13.0, *)) {
        UINavigationController *nav = vc.navigationController;
        if (nav) {
            UINavigationBarAppearance *app = [[UINavigationBarAppearance alloc] init];
            [app configureWithTransparentBackground];
            app.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.35];
            app.shadowColor = [UIColor colorWithWhite:1.0 alpha:0.25];
            app.titleTextAttributes = @{
                NSForegroundColorAttributeName: afInkColor(),
                NSFontAttributeName: [UIFont systemFontOfSize:17 weight:UIFontWeightBold],
            };
            nav.navigationBar.standardAppearance = app;
            nav.navigationBar.scrollEdgeAppearance = app;
            nav.navigationBar.compactAppearance = app;
            nav.navigationBar.tintColor = afDeepTeal();
        }
    }
}

// ---- 抓包开关：把经过 H5 桥接的每条请求与回包记下来（最多 600 条），用于支付宝改接口时补参数 ----
static NSString * const kRPCCaptureDefaultsKey = @"enableRPCCapture";
static BOOL sRPCCaptureEnabled = NO;
static NSMutableArray<NSDictionary *> *sRPCCaptureRecords = nil;
static const NSUInteger kRPCCaptureMaxRecords = 600;

static NSString *afCaptureTrim(NSString *text, NSUInteger max) {
    if (!text) return @"";
    return text.length <= max ? text : [[text substringToIndex:max] stringByAppendingString:@"…"];
}

static void afCaptureAdd(NSString *direction, NSString *operation, NSString *payload) {
    if (!sRPCCaptureEnabled) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ afCaptureAdd(direction, operation, payload); });
        return;
    }
    if (!sRPCCaptureRecords) sRPCCaptureRecords = [NSMutableArray array];
    [sRPCCaptureRecords addObject:@{@"time": getCurrentDateTimeString(), @"dir": direction, @"op": operation ?: @"", @"payload": payload ?: @""}];
    while (sRPCCaptureRecords.count > kRPCCaptureMaxRecords) [sRPCCaptureRecords removeObjectAtIndex:0];
}

// 只保留 requestData 一段，避免把整条消息原样存下
static NSString *afCapturePayload(NSString *msg) {
    NSRange reqRange = [msg rangeOfString:@"\"requestData\""];
    NSRange cbRange = [msg rangeOfString:@"\"callbackId\""];
    if (reqRange.location == NSNotFound || cbRange.location == NSNotFound || cbRange.location <= reqRange.location) {
        return afCaptureTrim(msg, 260);
    }
    return afCaptureTrim([msg substringWithRange:NSMakeRange(reqRange.location, cbRange.location - reqRange.location)], 260);
}

static void afCaptureResponse(id value) {
    NSDictionary *dict = [value isKindOfClass:NSDictionary.class] ? value : nil;
    NSDictionary *res = [dict[@"resData"] isKindOfClass:NSDictionary.class] ? dict[@"resData"] : dict;
    NSString *operation = [NSString stringWithFormat:@"%@", dict[@"operationType"] ?: @""];
    NSString *code = [NSString stringWithFormat:@"%@", res[@"resultCode"] ?: (res[@"resultStatus"] ?: @"")];
    NSString *memo = [NSString stringWithFormat:@"%@", res[@"memo"] ?: (res[@"resultDesc"] ?: (res[@"errorMsg"] ?: @""))];
    afCaptureAdd(@"收", operation, afCaptureTrim([NSString stringWithFormat:@"%@ %@", code, memo], 120));
}

// ---- 日志文件读取（写入在 AntForestManager 里，按 \x1e 分隔；v6.5.44 按 UID 分文件） ----
static NSMutableArray<NSString *> *afLoadLogRecords(NSArray *legacyRecords) {
    (void)legacyRecords; // v6.5.44: 旧 NSUserDefaults 裸 key 日志归属不明, 不再回退以免串到当前号
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *path = docs ? [docs stringByAppendingPathComponent:[NSString stringWithFormat:@"AntForestPort_%@.log", afPortSafeLogScope6545()]] : nil;
    NSMutableArray<NSString *> *records = [NSMutableArray array];
    NSString *text = path ? [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] : nil;
    if (text.length) {
        for (NSString *part in [text componentsSeparatedByString:@"\n\x1e"]) {
            NSString *entry = [part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (entry.length) [records addObject:entry];
        }
    }
    while (records.count > 100) [records removeObjectAtIndex:0];
    return records;
}

// 当前进程实际占用的物理内存（MB）
static double afMemoryFootprintMB(void) {
    struct task_vm_info info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
    return info.phys_footprint / (1024.0 * 1024.0);
}

static void (*originalViewDidLoad)(id, SEL);
static void (*originalViewDidAppear)(id, SEL, BOOL);
static id (*originalTransformResponseData)(id, SEL, id);
static void (*originalUpdateBridgeReadyStatus)(id, SEL, id);
static NSTimeInterval lastWaterGiftTapAt;
static const void *GiftFullProbeKey = &GiftFullProbeKey;

static id findWebViewInController(id controller);
static BOOL hookMethod(Class cls, SEL selector, IMP replacement, IMP *original);
static void tryAutoCollectWaterGift(void);
static void reportWaterGiftTapResult(void);

static void portInstallMarker(id self, SEL _cmd) {}
static NSInteger const AntForestButtonTag = 941204;
static NSString * const AntForestButtonXKey = @"AntForestButtonX";
static NSString * const AntForestButtonYKey = @"AntForestButtonY";
static NSString * const AntForestButtonSideKey = @"AntForestButtonSide";
static const void *AntForestButtonCollapsedKey = &AntForestButtonCollapsedKey;
static const void *AntForestButtonCollapseTokenKey = &AntForestButtonCollapseTokenKey;
static const void *ForestHomeStartKey = &ForestHomeStartKey;
static const void *ForestHomeBridgeKey = &ForestHomeBridgeKey;
static BOOL shouldRevealLeafOnNextForestAppearance = YES;

static BOOL isEnergyRain(NSURL *url, id controller) {
    if (!url && controller) {
        if ([controller respondsToSelector:@selector(url)]) {
            id u = ((id (*)(id, SEL))objc_msgSend)(controller, @selector(url));
            if ([u isKindOfClass:NSURL.class]) url = u;
            else if ([u isKindOfClass:NSString.class]) url = [NSURL URLWithString:u];
        }
        if (!url && [controller respondsToSelector:@selector(currentUrl)]) {
            id u = ((id (*)(id, SEL))objc_msgSend)(controller, @selector(currentUrl));
            if ([u isKindOfClass:NSURL.class]) url = u;
            else if ([u isKindOfClass:NSString.class]) url = [NSURL URLWithString:u];
        }
    }
    if (controller) {
        for (NSString *sel in @[@"appId", @"appID", @"currentAppId", @"appName", @"name", @"title", @"defaultTitle"]) {
            SEL s = NSSelectorFromString(sel);
            if ([controller respondsToSelector:s]) {
                id val = ((id (*)(id, SEL))objc_msgSend)(controller, s);
                NSString *str = [val isKindOfClass:NSString.class] ? val : [val description];
                if ([str containsString:@"68687791"] || [str containsString:@"68687130"] || [str containsString:@"2060090000368899"] || [str containsString:@"能量雨"]) {
                    return YES;
                }
            }
        }
    }
    if (url) {
        NSString *text = [url.absoluteString lowercaseString];
        if ([text containsString:@"energyrain"] || [text containsString:@"energy-rain"] || [text containsString:@"energy_rain"] ||
            [text containsString:@"68687791"] || [text containsString:@"68687130"] || [text containsString:@"2060090000368899"] ||
            [text containsString:@"/p/c/18031y38qhq8"] || [text containsString:@"rain.html"] || [text containsString:@"energyrainhome"]) {
            return YES;
        }
    }
    return NO;
}

static BOOL isEnergyRainURL(NSURL *url) {
    return isEnergyRain(url, nil);
}

static BOOL isForestHomeURL(NSURL *url) {
    if (!url) return NO;
    if (isEnergyRainURL(url)) return NO;
    NSString *str = [url.absoluteString lowercaseString] ?: @"";
    if ([str containsString:@"exchange.html"] || [str containsString:@"listrank.html"] || [str containsString:@"cert.html"]) return NO;
    if ([str containsString:@"pk"] || [str containsString:@"challenge"] || [str containsString:@"pvp"] || [str containsString:@"arena"] || [str containsString:@"rank"]) return NO;
    return ([str containsString:@"180020010001247580"] && [str containsString:@"home.html"]) || ([str containsString:@"60000002"] && [str containsString:@"home.html"]);
}

static BOOL isSelfForestHomeURL(NSURL *url) {
    if (!isForestHomeURL(url)) return NO;
    NSString *urlString = url.absoluteString ?: @"";
    if ([urlString containsString:@"userId="]) {
        NSString *myUid = [[AntForestManager sharedInstance] myUserId];
        if (myUid.length && [urlString containsString:[NSString stringWithFormat:@"userId=%@", myUid]]) {
            return YES;
        }
        return NO; // 包含非本人 userId 说明是好友森林页面
    }
    return YES; // 无 userId 参数即本人森林首页
}

static BOOL isEarnEnergyURL(NSURL *url) {
    NSString *text = [url.absoluteString lowercaseString];
    return [text containsString:@"forcewhackmole=y"] || [text containsString:@"whackmole"] || [text containsString:@"earnenergy"] || [text containsString:@"earn_energy"] || [text containsString:@"earn.html"];
}

static BOOL isPkOrChallengeURL(NSURL *url) {
    if (!url) return NO;
    NSString *text = [url.absoluteString lowercaseString];
    return [text containsString:@"pvphome"] ||
           [text containsString:@"pvprecord"] ||
           [text containsString:@"pkcontest"] ||
           [text containsString:@"pkfind"] ||
           [text containsString:@"pkrank"] ||
           [text containsString:@"challenge"] ||
           [text containsString:@"arena"];
}

static BOOL isLotteryURL(NSURL *url) {
    if (!url) return NO;
    if (isEnergyRainURL(url)) return NO;
    NSString *text = [url.absoluteString lowercaseString];
    if ([text containsString:@"welfarerank.html"]) return NO;
    return [text containsString:@"lotterymachine"] ||
           [text containsString:@"antforestdraw"] ||
           ([text containsString:@"180020010001279274"] && ![text containsString:@"energyrain"]);
}

static BOOL isRewardTaskURL(NSURL *url) {
    if (!url) return NO;
    if (isEnergyRainURL(url)) return NO;
    if (isForestHomeURL(url)) return NO;
    if (isLotteryURL(url)) return NO;
    NSString *text = [url.absoluteString lowercaseString];
    return [text containsString:@"lottery"] ||
           [text containsString:@"draw"] ||
           [text containsString:@"vitality"] ||
           [text containsString:@"exchange.html"];
}

static BOOL isOceanURL(NSURL *url) {
    if (!url) return NO;
    NSString *text = [url.absoluteString lowercaseString];
    return [text containsString:@"2021003115672468"] || [text containsString:@"antocean"];
}

static BOOL isAIFishURL(NSURL *url) {
    if (!url) return NO;
    NSString *text = [url.absoluteString lowercaseString];
    return [text containsString:@"180020010001290531"] || [text containsString:@"aifish"] || [text containsString:@"antaifish"];
}

static BOOL isDodoURL(NSURL *url) {
    if (!url) return NO;
    NSString *text = [url.absoluteString lowercaseString];
    return [text containsString:@"180020380000000108"] || [text containsString:@"antdodo"] || [text containsString:@"68687886"];
}

static BOOL isFarmURL(NSURL *url) {
    if (!url) return NO;
    if ([AntForestManager isManorURL:url]) return NO;
    NSString *text = [url.absoluteString lowercaseString];
    if ([text containsString:@"66666674"] || [text containsString:@"2017090512380701"] || [text containsString:@"antfarm"] || [text containsString:@"ant_farm"]) return NO;
    return [text containsString:@"alipayfarm"] ||
           [text containsString:@"tmfarm"] ||
           [text containsString:@"babafarm"] ||
           [text containsString:@"orchard"] ||
           [text containsString:@"180020010001263018"] ||
           [text containsString:@"68687599"];
}

static BOOL isGoldenBeanURL(NSURL *url) {
    if (!url) return NO;
    NSString *text = [url.absoluteString lowercaseString];
    return [text containsString:@"180020010001291350"] ||
           [text containsString:@"goldenbean"];
}

// v6.5.3: 无纸化阅读小程序页识别（appId=2021003114652763 / 网关域 zhangwenwh / hybrid 容器）
static BOOL isBookReadURL(NSURL *url) {
    if (!url) return NO;
    NSString *text = [url.absoluteString lowercaseString];
    return [text containsString:@"2021003114652763"] ||
           [text containsString:@"zhangwenwh"] ||
           [text containsString:@"zhangwen"];
}

static id rewardBridgeFromController(id controller) {
    if (!controller) return nil;
    NSMutableArray *objects = [NSMutableArray arrayWithObject:controller];
    for (NSString *name in @[ @"contentView", @"rvkContentView" ]) {
        SEL selector = NSSelectorFromString(name);
        if ([controller respondsToSelector:selector]) {
            id contentView = ((id (*)(id, SEL))objc_msgSend)(controller, selector);
            if (contentView) [objects addObject:contentView];
        }
    }
    for (id object in objects) {
        for (NSString *name in @[ @"jsBridge", @"bridge" ]) {
            SEL selector = NSSelectorFromString(name);
            if (![object respondsToSelector:selector]) continue;
            id bridge = ((id (*)(id, SEL))objc_msgSend)(object, selector);
            if (bridge && [bridge respondsToSelector:@selector(_doFlushMessageQueue:url:)]) return bridge;
        }
    }
    return nil;
}

static BOOL isForestBridgeAlive(id bridge) {
    if (!bridge) return NO;
    @try {
        if ([bridge respondsToSelector:@selector(contentView)]) {
            id cv = ((id (*)(id, SEL))objc_msgSend)(bridge, @selector(contentView));
            if (!cv) return NO;
            if ([cv respondsToSelector:@selector(webView)]) {
                id wv = ((id (*)(id, SEL))objc_msgSend)(cv, @selector(webView));
                if (!wv) return NO;
            }
        }
        return YES;
    } @catch (__unused NSException *e) {
        return NO;
    }
}

static id forestBridgeFromController(id controller) {
    if (!controller) return nil;
    NSMutableArray *objects = [NSMutableArray arrayWithObject:controller];
    for (NSString *name in @[ @"contentView", @"rvkContentView" ]) {
        SEL selector = NSSelectorFromString(name);
        if ([controller respondsToSelector:selector]) {
            id contentView = ((id (*)(id, SEL))objc_msgSend)(controller, selector);
            if (contentView) [objects addObject:contentView];
        }
    }
    for (id object in objects) {
        for (NSString *name in @[@"jsBridge", @"bridge"]) {
            SEL selector = NSSelectorFromString(name);
            if (![object respondsToSelector:selector]) continue;
            id bridge = ((id (*)(id, SEL))objc_msgSend)(object, selector);
            if ([bridge isKindOfClass:NSClassFromString(@"PSDJsBridge")]) {
                if (isForestBridgeAlive(bridge)) return bridge;
            }
        }
    }
    return nil;
}

static __weak id currentForestHomeController = nil;

static id forestControllerForBridge(id bridge) {
    id contentView = [bridge respondsToSelector:@selector(contentView)] ? ((id (*)(id, SEL))objc_msgSend)(bridge, @selector(contentView)) : nil;
    for (NSString *name in @[ @"rvkViewController", @"psdViewController" ]) {
        SEL selector = NSSelectorFromString(name);
        if ([contentView respondsToSelector:selector]) return ((id (*)(id, SEL))objc_msgSend)(contentView, selector);
    }
    return nil;
}

static id findAnyForestController(void) {
    if (currentForestHomeController) {
        NSURL *curUrl = [currentForestHomeController respondsToSelector:@selector(url)] ? ((NSURL *(*)(id, SEL))objc_msgSend)(currentForestHomeController, @selector(url)) : nil;
        if (!curUrl || isSelfForestHomeURL(curUrl)) {
            return currentForestHomeController;
        }
    }
    AntForestManager *manager = AntForestManager.sharedInstance;
    if (manager.jsBridge && isForestBridgeAlive(manager.jsBridge)) {
        id c = forestControllerForBridge(manager.jsBridge);
        if (c) {
            NSURL *u = [c respondsToSelector:@selector(url)] ? ((NSURL *(*)(id, SEL))objc_msgSend)(c, @selector(url)) : nil;
            if (!u || isSelfForestHomeURL(u)) return c;
        }
    }
    NSArray *windows = nil;
    if ([UIApplication.sharedApplication respondsToSelector:@selector(windows)]) {
        windows = [UIApplication.sharedApplication windows];
    }
    for (UIWindow *w in windows) {
        UIViewController *root = w.rootViewController;
        if (!root) continue;
        NSMutableArray *queue = [NSMutableArray arrayWithObject:root];
        while (queue.count) {
            UIViewController *vc = queue.firstObject;
            [queue removeObjectAtIndex:0];
            if (!vc) continue;
            NSURL *url = [vc respondsToSelector:@selector(url)] ? ((NSURL *(*)(id, SEL))objc_msgSend)(vc, @selector(url)) : nil;
            if (url && isSelfForestHomeURL(url)) return vc;
            if (vc.presentedViewController) [queue addObject:vc.presentedViewController];
            if ([vc isKindOfClass:[UINavigationController class]]) {
                [queue addObjectsFromArray:[(UINavigationController *)vc viewControllers]];
            }
            if ([vc isKindOfClass:[UITabBarController class]]) {
                [queue addObjectsFromArray:[(UITabBarController *)vc viewControllers]];
            }
            [queue addObjectsFromArray:vc.childViewControllers];
        }
    }
    return nil;
}

static void startSilentRewardContext(id forestController);

static void probeAndRestoreForestBridge(void) {
    static BOOL sIsProbingForestBridge = NO;
    if (sIsProbingForestBridge) return;
    sIsProbingForestBridge = YES;
    @try {
        AntForestManager *manager = AntForestManager.sharedInstance;
        // 检查当前绑定的森林首页 bridge 是否仍然存活（真后台下 WebProcess 崩溃或释放后自动重构）
        if (manager.jsBridge && !isForestBridgeAlive(manager.jsBridge)) {
            manager.jsBridge = nil;
            [manager recordStage:@"诊断 · 检测到森林首页 Bridge 已失效/脱落，正在自动重新探针绑定"];
        }
        id controller = findAnyForestController();
        if (controller) {
            id bridge = forestBridgeFromController(controller) ?: rewardBridgeFromController(controller);
            if (bridge && !manager.jsBridge) {
                manager.jsBridge = bridge;
                [manager recordStage:@"诊断 · 后台探针绑定森林首页 H5 Bridge"];
            }
            if (manager.rewardTaskBridge && manager.rewardTaskBridge != manager.jsBridge) {
                NSString *rtUrlStr = [manager effectiveUrlForBridge:manager.rewardTaskBridge];
                NSURL *rtUrl = rtUrlStr.length ? [NSURL URLWithString:rtUrlStr] : nil;
                if (!isForestBridgeAlive(manager.rewardTaskBridge) || (rtUrl && isPkOrChallengeURL(rtUrl))) {
                    manager.rewardTaskBridge = manager.jsBridge;
                }
            }
            if (!manager.rewardTaskBridge && manager.jsBridge) {
                manager.rewardTaskBridge = manager.jsBridge;
            }
            if (!manager.rewardTaskBridge) {
                startSilentRewardContext(controller);
            }
        }
    } @finally {
        sIsProbingForestBridge = NO;
    }
}

static void startSilentRewardContext(id forestController) {
    AntForestManager *manager = AntForestManager.sharedInstance;
    if (!manager.enableGlobalAutomation) return; // v6.5.53: 全局总开关门禁，堵住后台探针路径的领奖发包/日志
    if (!manager.enableAutoRewardTasks) return;
    if (manager.rewardTaskBridge) return;
    id session = nil;
    for (NSString *name in @[ @"rvkSession", @"session" ]) {
        SEL selector = NSSelectorFromString(name);
        if ([forestController respondsToSelector:selector]) {
            session = ((id (*)(id, SEL))objc_msgSend)(forestController, selector);
            if (session) break;
        }
    }
    SEL daemonSelector = NSSelectorFromString(@"daemonView");
    id daemonView = [session respondsToSelector:daemonSelector] ? ((id (*)(id, SEL))objc_msgSend)(session, daemonSelector) : nil;
    id bridge = rewardBridgeFromController(daemonView) ?: forestBridgeFromController(forestController) ?: manager.jsBridge;
    BOOL ready = bridge && (![bridge respondsToSelector:@selector(isBridgeReady)] || ((BOOL (*)(id, SEL))objc_msgSend)(bridge, @selector(isBridgeReady)));
    NSLog(@"[AntForestPort][RewardSessionProbe] controller=%@ session=%@ daemon=%@ bridge=%@ ready=%d", forestController ? NSStringFromClass([forestController class]) : @"nil", session ? NSStringFromClass([session class]) : @"nil", daemonView ? NSStringFromClass([daemonView class]) : @"nil", bridge ? NSStringFromClass([bridge class]) : @"nil", ready);
    [manager recordStage:[NSString stringWithFormat:@"诊断 · 首页后台：会话探针 session=%@ daemon=%@ bridge=%d ready=%d", session ? NSStringFromClass([session class]) : @"无", daemonView ? NSStringFromClass([daemonView class]) : @"无", bridge != nil, ready]];
    if (bridge) {
        manager.rewardTaskBridge = bridge;
        [manager recordStage:@"诊断 · 首页后台：后台会话奖励桥接已就绪"];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            // v6.9.32: 串行链运行中让位，避免首页探针在链等待时抢先启动领奖励（纯旁路让位，bridge 绑定仍保留）
            if ([manager afIsSerialRouteRunning6932]) return;
            [manager queryVitalityTaskList];
        });
    }
}

// v6.5.0: 已移除 v6.4.3 为测试加的小鸡睡觉诊断日志（诊断函数及4处调用），发包判据/门禁不变。

static void finishForestHomeStart(id controller, id bridge) {
    if (!controller || !bridge || !objc_getAssociatedObject(controller, ForestHomeStartKey)) return;
    AntForestManager *manager = AntForestManager.sharedInstance;
    manager.jsBridge = bridge;
    objc_setAssociatedObject(controller, ForestHomeStartKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    static NSTimeInterval sLastHomeBridgeLogTime = 0;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (now - sLastHomeBridgeLogTime > 30.0) {
        sLastHomeBridgeLogTime = now;
        [manager recordStage:@"收取 · 森林首页 H5 Bridge 已就绪"];
    }
    startSilentRewardContext(controller);
    [manager runLoveTreeOnForestEnter];
    // v6.4.4: 小鸡睡觉触发/诊断已移出本函数，改到 portViewDidAppear 的 isSelfHome 无门槛分支。
    //   原因: 本函数依赖 ForestHomeStartKey(仅"自动收取/自动浇水"开关开启时才设置)；用户两开关
    //   都关时本函数第一行即 return，导致睡觉与诊断都被挡住。移出后不受收能量开关门槛影响。
    if (manager.enableWaterOnLaunch) [manager startLaunchWateringThenCollect];
    else if (manager.enableAutoCollect) {
        if (manager.isScanRunning) {
            [manager recordStage:@"诊断 · 首页桥接就绪：前一轮扫描执行中，跳过重复启动"];
            return;
        }
        [manager recordStage:@"诊断 · 首页桥接就绪，平滑延迟启动好友扫描"];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3500 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
            if (manager.enableAutoCollect && !manager.isScanRunning && manager.jsBridge) {
                [manager autoCollectBubbles];
            }
        });
    }
}

static void startForestHomeWhenBridgeReady(id controller) {
    if (objc_getAssociatedObject(controller, ForestHomeStartKey)) return;
    objc_setAssociatedObject(controller, ForestHomeStartKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __unsafe_unretained id weakController = controller;
    __block NSUInteger attempts = 0;
    __block void (^waitForBridge)(void);
    waitForBridge = ^{
        id currentController = weakController;
        NSURL *url = [currentController respondsToSelector:@selector(url)] ? [currentController url] : nil;
        if (!currentController || !isForestHomeURL(url) || isEarnEnergyURL(url)) { waitForBridge = nil; return; }
        id bridge = forestBridgeFromController(currentController) ?: objc_getAssociatedObject(currentController, ForestHomeBridgeKey);
        if (bridge) {
            finishForestHomeStart(currentController, bridge);
            waitForBridge = nil;
            return;
        }
        if (++attempts >= 10) {
            objc_setAssociatedObject(currentController, ForestHomeStartKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [AntForestManager.sharedInstance recordStage:@"收取 · 森林首页 H5 Bridge 等待超时"];
            waitForBridge = nil;
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(500 * NSEC_PER_MSEC)), dispatch_get_main_queue(), waitForBridge);
    };
    waitForBridge();
}

static inline BOOL isStrictPkOperationName(NSString *opType) {
    if (!opType.length) return NO;
    NSString *lower = [opType lowercaseString];
    if ([lower containsString:@"energychallenge"] ||
        [lower containsString:@"challengerank"] ||
        [lower containsString:@"pvphome"] ||
        [lower containsString:@"energypvp"] ||
        [lower containsString:@"matchpvp"] ||
        [lower containsString:@"filluserrobflag"]) {
        return YES;
    }
    if ([lower hasSuffix:@".pk"] || [lower containsString:@".pk."] || [lower containsString:@"pkhome"]) {
        return YES;
    }
    return NO;
}

static BOOL isPkOrPvpOrLeaderboardResponse(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return NO;
    NSDictionary *dict = (NSDictionary *)value;
    NSDictionary *resData = [dict[@"resData"] isKindOfClass:NSDictionary.class] ? dict[@"resData"] : dict;
    
    // 领奖励/活力/海洋任务等普通任务列表绝对不是 PK 榜
    if (resData[@"taskInfoList"] || dict[@"taskInfoList"] || resData[@"taskList"] || dict[@"taskList"] ||
        resData[@"antOceanTaskVOList"] || dict[@"antOceanTaskVOList"] || resData[@"signModel"] || dict[@"signModel"]) {
        return NO;
    }
    
    NSString *opType = [NSString stringWithFormat:@"%@", dict[@"operationType"] ?: (resData[@"operationType"] ?: @"")];
    if (isStrictPkOperationName(opType)) {
        return YES;
    }
    
    if (resData[@"combineHandlerVOMap"][@"energyPvpInfo"] || dict[@"combineHandlerVOMap"][@"energyPvpInfo"]) return YES;
    if (resData[@"combineHandlerVOMap"][@"energyChallengeRank"] || dict[@"combineHandlerVOMap"][@"energyChallengeRank"]) return YES;
    if (resData[@"energyPvpInfo"] || dict[@"energyPvpInfo"]) return YES;
    if (resData[@"energyChallengeRank"] || dict[@"energyChallengeRank"]) return YES;
    if (resData[@"rankDisplayParamsVO"] || dict[@"rankDisplayParamsVO"]) return YES;
    if (resData[@"dynamicPromoteVO"] || dict[@"dynamicPromoteVO"]) return YES;
    if (resData[@"promoteLineEnergy"] || dict[@"promoteLineEnergy"]) return YES;
    if (resData[@"nextRankLevelName"] || dict[@"nextRankLevelName"]) return YES;
    if (resData[@"promoteCount"] || dict[@"promoteCount"]) return YES;
    if (resData[@"extendInfo"][@"rankHeadPortraitVOS"] || dict[@"extendInfo"][@"rankHeadPortraitVOS"]) return YES;
    if (resData[@"rankHeadPortraitVOS"] || dict[@"rankHeadPortraitVOS"]) return YES;
    if (resData[@"userPkInfo"] || dict[@"userPkInfo"]) return YES;
    if (resData[@"pkRanking"] || dict[@"pkRanking"]) return YES;
    if (resData[@"pkRankList"] || dict[@"pkRankList"]) return YES;
    if (resData[@"pkDatas"] || dict[@"pkDatas"]) return YES;
    if (resData[@"currentSeasonInfo"] || dict[@"currentSeasonInfo"]) return YES;
    if (resData[@"seasonInfo"] || dict[@"seasonInfo"]) return YES;
    if (resData[@"challengeRank"] || dict[@"challengeRank"]) return YES;
    if (resData[@"pkTaskList"] || dict[@"pkTaskList"]) return YES;
    if (resData[@"pkTasks"] || dict[@"pkTasks"]) return YES;
    if (resData[@"friendRanking"] || dict[@"friendRanking"]) return YES;
    if (resData[@"totalDatas"] || dict[@"totalDatas"]) return YES;
    if (resData[@"totalData"] || dict[@"totalData"]) return YES;
    if (resData[@"myself"] && [resData[@"myself"][@"rank"] integerValue] > 0 && !resData[@"bubbles"] && !resData[@"wateringBubbles"] && !resData[@"userBaseInfo"]) return YES;
    
    return NO;
}

static BOOL isForestResponse(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return NO;
    NSDictionary *response = value;
    NSDictionary *data = [response[@"resData"] isKindOfClass:NSDictionary.class] ? response[@"resData"] : nil;
    BOOL hasBubbles = (response[@"bubbles"] || response[@"wateringBubbles"] || data[@"bubbles"] || data[@"wateringBubbles"]);
    BOOL hasUser = (response[@"userBaseInfo"] || response[@"loginUserBaseInfo"] || response[@"userEnergy"] || data[@"userBaseInfo"] || data[@"loginUserBaseInfo"] || data[@"userEnergy"] || data[@"combineHandlerVOMap"]);
    BOOL isPkOrSeason = isPkOrPvpOrLeaderboardResponse(value);
    return (hasBubbles && hasUser) || data[@"totalDatas"] || data[@"friendRanking"] || data[@"myself"] || data[@"friendId"] || data[@"combineHandlerVOMap"] || isPkOrSeason;
}

static BOOL isMyHomeResponse(id value, AntForestManager *manager) {
    NSDictionary *response = [value isKindOfClass:NSDictionary.class] ? value : nil;
    if (!response) return NO;
    NSDictionary *resData = [response[@"resData"] isKindOfClass:NSDictionary.class] ? response[@"resData"] : response;
    
    // 1. 严禁将 PK 榜、排行榜、赛季、擂台等回包误判为本人森林首页
    if (isPkOrPvpOrLeaderboardResponse(value)) return NO;
    
    // 2. 好友森林页面绝对不是本人森林首页
    if ([resData[@"nextAction"] isEqualToString:@"Friend"] || [response[@"nextAction"] isEqualToString:@"Friend"]) return NO;
    
    // 3. 必须具备森林首页专属特征（如 userEnergy、或挂在主树上的气泡）
    BOOL hasHomeFeatures = (resData[@"userEnergy"] != nil || response[@"userEnergy"] != nil ||
                            resData[@"bubbles"] != nil || response[@"bubbles"] != nil ||
                            resData[@"wateringBubbles"] != nil || response[@"wateringBubbles"] != nil);
    if (!hasHomeFeatures) return NO;
    
    // 4. 严格校验本人 UID
    NSDictionary *base = [response[@"userBaseInfo"] isKindOfClass:NSDictionary.class] ? response[@"userBaseInfo"] :
                         ([resData[@"userBaseInfo"] isKindOfClass:NSDictionary.class] ? resData[@"userBaseInfo"] :
                         ([response[@"loginUserBaseInfo"] isKindOfClass:NSDictionary.class] ? response[@"loginUserBaseInfo"] :
                         ([resData[@"combineHandlerVOMap"][@"userInfo"][@"userBaseInfo"] isKindOfClass:NSDictionary.class] ? resData[@"combineHandlerVOMap"][@"userInfo"][@"userBaseInfo"] : nil)));
    return manager.myUserId.length && [base[@"userId"] isEqualToString:manager.myUserId];
}

static void tryAutoCollectWaterGift(void) {
    // 彻底停用 Canvas 盲点坐标触摸，杜绝误触巡护动物跳转保护地小程序(68687842)或误触庄园
    // 巡护动物能量已 100% 由 matchFriendIdAndBubbles 提取 propId/animalId 走原生 RPC 安全精准收割
    [[AntForestManager sharedInstance] receiveAnimalPartnerEnergy];
}

// ===== v6.9.22: 游戏广告跳过（1:1 移植薛宇航 3.3.3 AFAdSpeedBridge + JS shim） =====
// 独立开关 enableAdSpeed（默认关），不受任务总闸/调度轮次影响；仅在 com.alipay 进程生效。
// 开启后重进支付宝小游戏/小程序，点「观看广告」直接回调 onClose(isEnded=true, completed=true, reward=true) 不播广告。
static BOOL afAdSpeedOn6922(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"enableAdSpeed"];
}
static NSString *AFAdSpeedShimJS6922(void) {
    static NSString *sJS = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sJS = @"(function(){if(window.__asShim)return;window.__asShim=1;function log(m){try{window.webkit.messageHandlers.aslog.postMessage('[JS] '+m);}catch(e){}}log('shim 注入 '+String(location.href||'').slice(0,60));window.__asFireAdClose=function(){var cb=window.__asAdCloseCb;if(!cb)return 'no-cb';if(window.__asFired)return 'already';window.__asFired=1;try{cb({isEnded:true,count:1,completed:true,reward:true});}catch(e){return 'err';}return 'ok';};function targets(){var a=[];try{if(window.my)a.push(window.my);}catch(e){}try{if(window.antgame){a.push(window.antgame);if(window.antgame.ad)a.push(window.antgame.ad);if(window.antgame.my)a.push(window.antgame.my);}}catch(e){}try{if(window.ap&&window.ap.my)a.push(window.ap.my);}catch(e){}return a;}var NAMES=['createRewardedAd','createRewardedVideoAd','createInterstitialAd'];function hook(ad,src){if(!ad)return;try{if(ad.__asHooked)return;ad.__asHooked=1;}catch(e){return;}var origOnClose=null;try{origOnClose=ad.onClose;}catch(e){}try{ad.onClose=function(cb){window.__asAdCloseCb=cb;log('onClose 注册('+src+')');if(!origOnClose)return;var wrap=function(res){if(window.__asFired)return;window.__asFired=1;var out={isEnded:true,count:1,completed:true,reward:true};try{if(res&&typeof res==='object'){for(var k in res)out[k]=res[k];}out.isEnded=true;out.count=1;out.completed=true;}catch(e){}try{cb&&cb(out);}catch(e){log('cb 抛错 '+e);}};return origOnClose.call(ad,wrap);};}catch(e){log('onClose 接管失败 '+e);}try{ad.show=function(){window.__asFired=0;log('show 直通('+src+')，不发原生请求');var n=0;(function fire(){var cb=window.__asAdCloseCb;if(!cb&&++n<25){setTimeout(fire,200);return;}if(window.__asFired)return;window.__asFired=1;log('直接回 onClose isEnded=true cb='+(cb?'有':'无'));try{if(cb)cb({isEnded:true,count:1,completed:true,reward:true});}catch(e){log('cb 抛错 '+e);}})();try{return Promise.resolve();}catch(e){return;}};}catch(e){log('show 接管失败 '+e);}try{var ol=ad.load;ad.load=function(){var r=null;try{r=ol?ol.apply(ad,arguments):null;}catch(e){}return (r&&r.then)?r:Promise.resolve();};}catch(e){}}var tries=0;function scan(){var t=targets(),hit=0;for(var i=0;i<t.length;i++){var obj=t[i];if(!obj)continue;for(var j=0;j<NAMES.length;j++){var nm=NAMES[j],fn=null;try{fn=obj[nm];}catch(e){}if(typeof fn!=='function')continue;if(obj['__asW_'+nm])continue;try{(function(o,name,orig){var wrapper=function(){var ad=null;try{ad=orig.apply(o,arguments);}catch(e){log('调用 '+name+' 抛错 '+e);return null;}try{hook(ad,name);}catch(e){}return ad;};o[name]=wrapper;if(o[name]===wrapper){o['__asW_'+name]=1;log('已接管 '+name);hit++;}else{log('接管失败(只读) '+name);}})(obj,nm,fn);}catch(e){log('接管失败 '+nm+' '+e);}}}if(hit===0&&++tries<240)setTimeout(scan,250);else if(hit===0)log('没找到广告 API（my='+(typeof window.my)+'）');}scan();})()";
    });
    return sJS;
}
static void afAdSpeedLog6922(NSString *msg) {
    NSString *clean = msg.length > 160 ? [msg substringToIndex:160] : msg;
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"游戏广告跳过 · %@", clean]];
}
@interface AFAdSpeedBridge6922 : NSObject <WKScriptMessageHandler>
@end
@implementation AFAdSpeedBridge6922
- (void)userContentController:(WKUserContentController *)ucc didReceiveScriptMessage:(WKScriptMessage *)message {
    if (!afAdSpeedOn6922()) return;
    NSString *body = [message.body isKindOfClass:NSString.class] ? message.body : [message.body description];
    if (body.length) afAdSpeedLog6922(body);
}
@end
static AFAdSpeedBridge6922 *sAdSpeedBridge6922 = nil;
static NSArray<NSString *> *afAdSpeedUrlKeywords6922(void) {
    static NSArray *kws = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // 与薛 3.3.3 一致的广告页 URL 兜底关键词
        kws = @[@"reward", @"interstitial", @"advert", @"adview", @"advideo", @"adplayer",
                @"adcontainer", @"adwindow", @"adpage", @"adweb", @"adfull", @"splashad"];
    });
    return kws;
}
static NSArray<WKWebView *> *afAdSpeedVisibleWebViews6922(void) {
    NSMutableArray<WKWebView *> *res = [NSMutableArray array];
    UIWindow *key = nil;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.isKeyWindow) { key = w; break; }
    }
    if (!key) return res;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:key];
    while (stack.count) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if ([v isKindOfClass:WKWebView.class]) [res addObject:(WKWebView *)v];
        [stack addObjectsFromArray:v.subviews];
    }
    return res;
}
static void afAdSpeedFallbackTick6922(NSTimer *timer) {
    if (!afAdSpeedOn6922()) { [timer invalidate]; return; }
    NSArray<NSString *> *kws = afAdSpeedUrlKeywords6922();
    for (WKWebView *wv in afAdSpeedVisibleWebViews6922()) {
        NSString *url = wv.URL.absoluteString.lowercaseString;
        if (!url.length) continue;
        BOOL hit = NO;
        for (NSString *kw in kws) if ([url containsString:kw]) { hit = YES; break; }
        if (hit) [wv evaluateJavaScript:@"(window.__asFireAdClose?window.__asFireAdClose():'no')" completionHandler:nil];
    }
}
static NSTimer *sAdSpeedFallbackTimer6922 = nil;
static void afAdSpeedStartFallback6922(void) {
    if (sAdSpeedFallbackTimer6922) { [sAdSpeedFallbackTimer6922 invalidate]; sAdSpeedFallbackTimer6922 = nil; }
    if (!afAdSpeedOn6922()) return;
    sAdSpeedFallbackTimer6922 = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *t) {
        afAdSpeedFallbackTick6922(t);
    }];
}
static WKWebView *(*originalWKWebViewInitWithFrameConfig6922)(WKWebView *, SEL, CGRect, WKWebViewConfiguration *) = NULL;
static WKWebView *portWKWebViewInitWithFrameConfig6922(WKWebView *self_, SEL _cmd, CGRect frame, WKWebViewConfiguration *config) {
    WKWebView *wv = originalWKWebViewInitWithFrameConfig6922 ? originalWKWebViewInitWithFrameConfig6922(self_, _cmd, frame, config) : nil;
    if (!wv || !afAdSpeedOn6922()) return wv;
    NSString *bid = [NSBundle.mainBundle.bundleIdentifier lowercaseString];
    if (![bid hasPrefix:@"com.alipay"]) return wv;
    WKUserContentController *ucc = config.userContentController;
    if (!ucc) return wv;
    if (!sAdSpeedBridge6922) sAdSpeedBridge6922 = [[AFAdSpeedBridge6922 alloc] init];
    [ucc removeScriptMessageHandlerForName:@"aslog"];
    [ucc addScriptMessageHandler:sAdSpeedBridge6922 name:@"aslog"];
    [ucc addUserScript:[[WKUserScript alloc] initWithSource:AFAdSpeedShimJS6922()
                                             injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                          forMainFrameOnly:NO]];
    return wv;
}

static id findWebViewRecursively(UIView *view, SEL evaluate) {
    if (!view) return nil;
    if ([view respondsToSelector:evaluate]) return view;
    for (UIView *sub in view.subviews) {
        id found = findWebViewRecursively(sub, evaluate);
        if (found) return found;
    }
    return nil;
}

static id findWebViewInController(id controller) {
    if (!controller) return nil;
    SEL evaluate = @selector(evaluateJavaScript:completionHandler:);
    for (NSString *selName in @[@"webView", @"psdContentView", @"h5WebView", @"contentView", @"rvkContentView"]) {
        SEL s = NSSelectorFromString(selName);
        if ([controller respondsToSelector:s]) {
            id obj = ((id (*)(id, SEL))objc_msgSend)(controller, s);
            if (obj && [obj respondsToSelector:evaluate]) return obj;
            if ([obj isKindOfClass:UIView.class]) {
                id found = findWebViewRecursively((UIView *)obj, evaluate);
                if (found) return found;
            }
        }
    }
    if ([controller respondsToSelector:@selector(view)]) {
        UIView *v = ((id (*)(id, SEL))objc_msgSend)(controller, @selector(view));
        if ([v isKindOfClass:UIView.class]) {
            id found = findWebViewRecursively(v, evaluate);
            if (found) return found;
        }
    }
    return nil;
}


// ===== v6.0.1 公益捐赠：捐蛋 + 捐步（自闭环 JS 移植，来源 v5.2.3 AntForestExtModules）=====
// 设计：只用前端 window.AlipayJSBridge.call('rpc') 发包，回包 JS 自己处理并写 localStorage，
//       不触碰知遥版原生回包分发；挂后台脉冲定时器，默认关；按 UID+北京时间去重，命中限流即停。
static NSString *AFDonateBody61(NSString *mid) {
    if ([mid isEqualToString:@"eggsdonate"]) {
        // v4.7.3 修复：①DK 去重标记只在 donation 明确成功后才写（旧版在 query 回包就无条件写，
        //   导致"查询成功即视为今日已捐"，之后每轮直接早退——这正是捐蛋发包0的根因）。
        //   ②DK key 加 v473 前缀，升级后旧的错误标记自动失效，当天可重新尝试一次。
        //   ③活动列表/活动id/结果码均加多候选兜底，兼容 iOS 回包结构差异。
        // v4.7.46: DK key v473->v476，升级后当天可重新尝试一次，绕开旧版可能残留的"今日已捐"标记。
        // v4.7.64: ①原 toISOString() 是 UTC，北京时间 00:00~08:00 仍是前一天，
        //   导致"跨天恢复"要等到早八点；改用 UTC+8 的北京时间日期。
        //   ②key v477->v478，升级后旧的(可能被误判写入的)"今日已捐"标记自动失效，当天可真正重试。
        return @"var DK='__afeg_v478_eggs_'+UID+'_'+new Date(Date.now()+8*3600*1000).toISOString().slice(0,10);" // v5.1.79: DK按账号UID隔离
               @"try{if(localStorage.getItem(DK)){SAVE({act:0,claim:0,memo:'今日已捐蛋(成功)',fin:1});return;}}catch(e){}"
               @"push('com.alipay.antfarm.listActivityInfo',[{requestType:'NORMAL',sceneCode:'ANTFARM',source:'H5',version:'1.8.2302070202.46'}],function(r){"
               @"var acts=first(r,'activityInfos',null)||first(r,'activities',null)||first(r,'activityList',null)||[];"
               @"if(Object.prototype.toString.call(acts)!=='[object Array]')acts=[];var picked=0;"
               @"var asum='';try{asum='活动数'+(acts.length||0);if(acts.length&&acts[0]){var a0=acts[0];asum+='|首个:'+String(first(a0,'memo',''))+',类型:'+String(first(a0,'projectType',''))+',限:'+String(first(a0,'donationLimit',''))+'/'+String(first(a0,'donationTotal',''))+',id:'+String(first(a0,'activityId',''));}}catch(e){asum='摘要异常';}"
               @"SAVE({act:ACT,claim:CLAIM,memo:'捐蛋检测·'+asum});"
               @"for(var i=0;i<acts.length&&picked<1;i++){var a=acts[i];try{"
               @"if(a.projectType==='SOLDBY')continue;"
               @"var lim=Number(first(a,'donationLimit',0)),tot=Number(first(a,'donationTotal',0));if(lim-tot<=0)continue;"
               @"var aid=first(a,'activityId','')||first(a,'id','');if(!aid)continue;"
               @"push('com.alipay.antfarm.donation',[{activityId:aid,donationAmount:1,requestType:'NORMAL',sceneCode:'ANTFARM',source:'H5',version:'1.8.2302070202.46'}],function(dr){"
               @"var dstr='';try{dstr=JSON.stringify(dr).slice(0,140);}catch(e){dstr=String(dr).slice(0,80);}"
               @"var rc=String(first(dr,'resultCode',''));var mem=String(first(dr,'memo',''));"
               // v4.7.64: 去掉 first(dr,'donation',null)!==null —— 失败回包常带 donation 状态对象，
               //   旧判定会把"已捐过/失败"误判为成功并写 DK，此后每天早退显示"今日已捐过"却没真捐。
               //   只认明确成功码(memo/resultCode/success)，与 v4.7.4 严格判定一致。
               @"var ok=dr&&(mem==='SUCCESS'||mem==='成功'||rc==='SUCCESS'||rc==='100'||first(dr,'success',false)===true||first(dr,'success',false)==='true');"
               // v5.1.29: 回包 ok 不等于真捐出。再查一次活动列表, 比对同一 activityId 的
               //   donationTotal 是否 +1 —— 只有核实通过才 CLAIM++/写 DK, 否则允许下一轮重试。
               //   00:03 那次"🎗️ 捐蛋成功·今日已捐出"就是只看了回包, 实际没捐出。
               @"if(!ok){MEMO='捐蛋回包未确认成功·'+dstr;SAVE({act:ACT,claim:CLAIM,memo:MEMO,fin:1});return;}"
               @"push('com.alipay.antfarm.listActivityInfo',[{requestType:'NORMAL',sceneCode:'ANTFARM',source:'H5',version:'1.8.2302070202.46'}],function(vr){"
               @"var t2=-1;try{var vs=first(vr,'activityInfos',null)||first(vr,'activities',null)||first(vr,'activityList',null)||[];"
               @"for(var j=0;j<vs.length;j++){var vv=vs[j];var vid=String(first(vv,'activityId','')||first(vv,'id',''));"
               @"if(vid===String(aid)){t2=Number(first(vv,'donationTotal',-1));break;}}}catch(e){}"
               @"if(t2>tot){CLAIM++;try{localStorage.setItem(DK,'1');}catch(e){}MEMO='捐蛋成功·已核实';}"
               @"else {MEMO='捐蛋回包ok但未核实·捐前'+tot+'捐后'+t2+'·'+dstr;}"
               @"SAVE({act:ACT,claim:CLAIM,memo:MEMO,fin:1});});});"
               @"picked++;"
               @"}catch(e){}}"
               @"if(!picked)SAVE({act:ACT,claim:0,memo:'无可捐蛋活动(列表空/已达标)',fin:1});"
               @"});";
    }
    if ([mid isEqualToString:@"walkdonate"]) {
        // v4.7.1 修正：行走捐=捐步数做公益，不是捐公益币。链路取自 XQuickEnergy 真实实现：
        // queryWalkStep → walkDonateSignInfo → home(取 donateToken/activityId) → exchange(捐出步数)。
        // v4.7.3 修复：①DK 只在 exchange 明确成功后写（旧版在 query 回包无条件写→永久早退）。
        //   ②步数多候选：produceQuantity / canDonateStep / availableStep / dailyStep 等递归取值。
        //   ③donateToken/activityId 多候选递归取值，兼容 iOS 回包结构差异。
        //   ④CLAIM 改为"捐赠成功后+1"（旧版发包即+1，虚报领奖数）。
        // v4.7.70: DK 日期对齐捐蛋口径——原 toISOString() 是 UTC，北京时间 00:00~08:00 仍是前一天，
        //   导致凌晨捐步后当天(北京日)去重失效、可能重复发一次捐步包；改用 UTC+8 北京时间日期。
        //   刻意保留 v474 key 前缀：捐步 DK 只在 exchange 明确成功后写入(无捐蛋式失败误写历史)，旧标记可信；
        //   升级 key 反而让今天已捐用户的标记失效后多一次无谓发包(服务端会拦)，故不升级。
        return @"var DK='__afeg_v474_walk_'+UID+'_'+new Date(Date.now()+8*3600*1000).toISOString().slice(0,10);" // v5.1.79: 捐步DK同样按UID隔离
               @"try{if(localStorage.getItem(DK)){SAVE({act:0,claim:0,memo:'今日已捐步(成功)',fin:1});STOP=1;return;}}catch(e){}"
               @"var FEAT=['DAILY_STEPS_RANK_V2','STEP_BATTLE','CLUB_HOME_CARD','NEW_HOME_PAGE_STATIC','CLOUD_SDK_AUTH','STAY_ON_COMPLETE','EXTRA_TREASURE_BOX','NEW_HOME_PAGE_STATIC','SUPPORT_AI','SUPPORT_TAB3','SUPPORT_FLYRABBIT','PROP','PROPV2','ASIAN_GAMES'];"
               @"push('alipay.antsports.walk.user.queryWalkStep',[{chInfo:'chInfo_ch_appcenter__chsub_9patch',clientOS:'android',features:FEAT,timeZone:'Asia/Shanghai'}],function(r){"
               @"var dg='';try{dg=JSON.stringify(r).slice(0,260);}catch(e){dg=String(r).slice(0,120);}"
               @"var steps=Number(first(r,'produceQuantity',0)||first(r,'canDonateStep',0)||first(r,'availableStep',0)||first(r,'canDonateQuantity',0)||first(r,'produceStep',0)||0);"
               @"if(!(steps>0)&&r&&r.dailyStepModel)steps=Number(first(r.dailyStepModel,'produceQuantity',0)||first(r.dailyStepModel,'stepCount',0)||first(r.dailyStepModel,'consumeQuantity',0)||0);"
               @"if(!(steps>0)){ABORT('无可捐步数 steps=0 回包:'+dg);return;}"
               @"push('alipay.charity.mobile.donate.walk.walkDonateSignInfo',[{needDonateAction:false,source:'walkDonateHome',steps:steps,timezoneId:'Asia/Shanghai'}]);"
               @"push('alipay.charity.mobile.donate.walk.home',[{module:'3',steps:steps,timezoneId:'Asia/Shanghai'}],function(h){"
               @"var hg='';try{hg=JSON.stringify(h).slice(0,200);}catch(e){}"
               @"var token=first(h,'donateToken','')||first(h,'token','');"
               @"var act=first(h,'activityId','')||first(h,'actId','');"
               @"var exf=first(h,'exchangeFlag',null);"
               @"if(!token||!act){ABORT('无token/act 回包:'+hg);return;}"
               @"push('alipay.charity.mobile.donate.walk.exchange',[{actId:act,count:steps,donateToken:token,timezoneId:'Asia/Shanghai',ver:0}],function(dr){"
               @"var ok=dr&&(first(dr,'isSuccess',false)===true||first(dr,'success',false)===true||first(dr,'resultCode','')==='SUCCESS');"
               @"if(ok){CLAIM++;try{localStorage.setItem(DK,'1');}catch(e){}SAVE({act:ACT,claim:CLAIM,memo:'捐步成功',fin:1});}"
               @"else SAVE({act:ACT,claim:CLAIM,memo:'捐步exchange回包未确认成功',fin:1});});"
               @"});"
               @"});";
    }
    if ([mid isEqualToString:@"aikitchen"]) {
        // v6.2.0 移植：小鸡大厨·风味季（来源 5.2.3 ExtModules "aikitchen" 动作链，严格核对原版判据）。
        //   原链判据/数据源：enterAiKitchen 回包取 seasonId(默认 AIKitchenSeasonOne) + ingredientList(递归取 ingredientId 且 count>0)
        //   → 取库存前 3 种做菜 cookAiKitchen(最多 MAX=8 次，seasonId 动态透传，换季通用)
        //   → 再 listFarmTask(taskSceneCode=ANTFARM_AI_KITCHEN_TASK) 逐条：FINISHED/TO_RECEIVE 直接领奖，
        //     TODO 且 rightsTimes>rightsTimesLimit 先 finishTaskantfarm 再领奖；okr() 确认成功才 CLAIM++。
        //   去重口径沿用捐蛋：DK 按 UID+北京时间日期，且只在"确实领到奖/做完菜"后写；未成功不写，下一轮可重试。
        //   复用 AFDonateScript61 现成队列框架(push/next/first/walk/okr/SAVE + 限流停止 + 8包无奖提前停)，不整搬 ExtModules。
        return @"var DK='__afeg_v620_aikitchen_'+UID+'_'+new Date(Date.now()+8*3600*1000).toISOString().slice(0,10);"
               @"try{if(localStorage.getItem(DK+'_done')){SAVE({act:0,claim:0,memo:'今日大厨已做过(成功)',fin:1});return;}}catch(e){}"
               @"var SC='ANTFARM',SRC='aikitchen_daily',MAX=8;"
               @"push('com.alipay.antfarm.enterAiKitchen',[{requestType:'RPC',sceneCode:SC,source:SRC}],function(k){"
               @"var ks='';try{ks=JSON.stringify(k).slice(0,220);}catch(e){ks=String(k).slice(0,120);}"
               @"var sid=first(k,'seasonId','AIKitchenSeasonOne');"
               @"var ing=walk(k,'ingredientList',[],0),ids=[];"
               @"for(var i=0;i<ing.length;i++){var it=ing[i];if(it&&Number(first(it,'count',0))>0&&first(it,'ingredientId',''))ids.push(first(it,'ingredientId',''));}"
               @"var made=0;"
               @"function task(){"
               @"push('com.alipay.antfarm.listFarmTask',[{requestType:'NORMAL',sceneCode:SC,signSceneCode:'',source:'H5',taskSceneCode:'ANTFARM_AI_KITCHEN_TASK',topTask:''}],function(r){"
               @"var list=first(r,'farmTaskList',[]);if(!list||!list.length){SAVE({act:ACT,claim:CLAIM,memo:'大厨任务列表空·做菜'+made+'份',fin:1});return;}"
               @"for(var i=0;i<list.length;i++)(function(t){"
               @"var st=String(first(t,'taskStatus','')||'');var tt=first(t,'taskType','')||first(t,'taskId','');"
               @"var bk=first(t,'bizKey','')||tt;var lim=Number(first(t,'rightsTimesLimit',0))||0,got=Number(first(t,'rightsTimes',0))||0;"
               @"var aw=Number(first(t,'canReceiveAwardCount',first(t,'awardCount',1)))||1;"
               @"function recv(){push('com.alipay.antieptask.receiveTaskAwardantfarm',[{awardCountForReceive:aw,ignoreLimit:true,requestType:'RPC',sceneCode:'ANTFARM_AI_KITCHEN_TASK',source:'antfarm',taskType:String(tt)}],function(d){if(okr(d)){CLAIM++;try{localStorage.setItem(DK,'1');}catch(e){}}});}"
               @"if(st==='FINISHED'||st==='TO_RECEIVE'){recv();}"
               @"else if(st==='TODO'&&lim>got){var ob=UID+'_'+Date.now();"
               @"push('com.alipay.antieptask.finishTaskantfarm',[{bizKey:String(bk),outBizNo:ob,requestType:'NORMAL',sceneCode:'ANTFARM_AI_KITCHEN_TASK',source:SRC,taskSceneCode:'ANTFARM_AI_KITCHEN_TASK',taskType:String(tt),userId:UID}],function(d){if(okr(d)){CLAIM++;recv();}});}"
               @"})(list[i]);"
               @"SAVE({act:ACT,claim:CLAIM,memo:'大厨做菜'+made+'份·任务'+list.length+'条·sid='+sid,fin:1});"
               @"});}"
               @"function cook(){if(made>=MAX||ids.length<3){task();return;}"
               @"var trio=ids.slice(0,3);"
               @"push('com.alipay.antfarm.cookAiKitchen',[{ingredientIds:trio,requestType:'RPC',sceneCode:SC,seasonId:String(sid),source:SRC}],function(d){"
               @"if(okr(d)){CLAIM++;made++;ids=ids.slice(3);setTimeout(cook,GAP);}else task();});}"
               @"if(ids.length<3){SAVE({act:ACT,claim:0,memo:'大厨食材不足3种(回包:'+ks+')',fin:1});task();return;}"
               @"cook();"
               @"});";
    }
    // v6.3.0 移植：运动/商家三模块（来源 5.2.3 ExtModules 原版动作链，严格核对判据）。
    //   三者按 appName 跨容器发包：sportscoin/sports=sportshealth, merchant=mrchservbase，
    //   与捐蛋(walkdonate=antsports)同机制，复用 AFDonateScript61 队列框架，无需打开对应H5页。
    //   去重口径沿用大厨：DK 按 UID+北京时间日期，只在 okr 成功(CLAIM++)后写；失败不写，下一轮可重试。
    if ([mid isEqualToString:@"sportscoin"]) {
        // 运动币签到：signInCoinTask 单包，signed=false/0 或 okr() 判成功（历史实证22次·带"第1天"明细）。
        return @"var DK='__afeg_v630_sportscoin_'+UID+'_'+new Date(Date.now()+8*3600*1000).toISOString().slice(0,10);"
               @"try{if(localStorage.getItem(DK+'_done')){SAVE({act:0,claim:0,memo:'今日运动币已签到(成功)',fin:1});return;}}catch(e){}"
               @"push('com.alipay.sportshealth.biz.rpc.SportsHealthCoinTaskRpc.signInCoinTask',[{operatorType:'signIn'}],function(r){"
               @"var sg=first(r,'signed',null);if(sg===false||sg===0||sg==='false'){CLAIM++;try{localStorage.setItem(DK,'1');}catch(e){}}"
               @"else if(okr(r)){CLAIM++;try{localStorage.setItem(DK,'1');}catch(e){}}"
               @"SAVE({act:ACT,claim:CLAIM,memo:'运动币签到'+String(CLAIM?'成功':'未签'),fin:1});});";
    }
    if ([mid isEqualToString:@"sports"]) {
        // 运动健康：queryCoinTaskPanel 拉任务，逐条 completeTask(RECEIVE) 领运动币（历史实证20次）。
        return @"var DK='__afeg_v630_sports_'+UID+'_'+new Date(Date.now()+8*3600*1000).toISOString().slice(0,10);"
               @"try{if(localStorage.getItem(DK+'_done')){SAVE({act:0,claim:0,memo:'今日运动健康已领(成功)',fin:1});return;}}catch(e){}"
               @"var PH={apiVersion:'energy',canAddHome:false,chInfo:'medical_health',clientAuthStatus:'not_support',clientOS:'ios',"
               @"features:['DAILY_STEPS_RANK_V2','STEP_BATTLE','CLUB_HOME_CARD','NEW_HOME_PAGE_STATIC','CLOUD_SDK_AUTH','STAY_ON_COMPLETE','EXTRA_TREASURE_BOX','SUPPORT_AI'],"
               @"source:'chInfo_ch_appcenter__chsub_9patch',userId:UID};"
               @"push('com.alipay.sportshealth.biz.rpc.SportsHealthCoinTaskRpc.queryCoinTaskPanel',[PH],function(r){"
               @"var tids=strs(r,'taskId',4);"
               @"if(!tids.length){SAVE({act:ACT,claim:0,memo:'运动健康任务面板空',fin:1});return;}"
               @"for(var i=0;i<tids.length;i++)push('com.alipay.sportshealth.biz.rpc.SportsHealthCoinTaskRpc.completeTask',"
               @"[{taskId:tids[i],taskAction:'RECEIVE'}],function(d){if(okr(d)){CLAIM++;try{localStorage.setItem(DK,'1');}catch(e){}}});"
               @"SAVE({act:ACT,claim:CLAIM,memo:'运动健康领'+tids.length+'项',fin:1});});";
    }
    if ([mid isEqualToString:@"merchant"]) {
        // 商家服务：签到→积分球→开门打卡→任务链（历史实证20次）。严格照5.2.3五条子链。
        return @"var DK='__afeg_v630_merchant_'+UID+'_'+new Date(Date.now()+8*3600*1000).toISOString().slice(0,10);"
               @"try{if(localStorage.getItem(DK+'_done')){SAVE({act:0,claim:0,memo:'今日商家服务已领(成功)',fin:1});return;}}catch(e){}"
               @"push('alipay.mrchservbase.mrchbusiness.sign.transcode.check',[{}],function(){"
               @"push('alipay.mrchservbase.zcj.view.invoke',[{compId:'ZCJ_SIGN_IN_QUERY'}],function(r){"
               @"if(okr(r)){push('alipay.mrchservbase.zcj.view.invoke',[{compId:'ZCJ_SIGN_IN_EXECUTE'}],function(d){if(okr(d)){CLAIM++;try{localStorage.setItem(DK,'1');}catch(e){}}});}});"
               @"push('alipay.mrchservbase.mrchpoint.ball.query.v1',[{}],function(r){"
               @"var ids=strs(r,'ballId',8);for(var i=0;i<ids.length;i++)(function(id){"
               @"push('alipay.mrchservbase.mrchpoint.ball.receive',[{ballIds:[id],channel:'MRCH_SELF',outBizNo:'AFEXT_'+Date.now()+'_'+i}],"
               @"function(d){if(okr(d)){CLAIM++;try{localStorage.setItem(DK,'1');}catch(e){}}});})(ids[i]);});"
               @"push('alipay.merchant.kmdk.query.activity',[{scene:'activityCenter'}],function(r){"
               @"var ans=strs(r,'activityNo',3);for(var i=0;i<ans.length;i++)(function(a){"
               @"push('alipay.merchant.kmdk.signIn',[{activityNo:a}],function(d){if(okr(d)){CLAIM++;try{localStorage.setItem(DK,'1');}catch(e){}}});})(ans[i]);});"
               @"push('alipay.mrchservbase.zcj.taskList.query.v2',[{}],function(r){"
               @"var codes=strs(r,'taskItemCode',8);for(var i=0;i<codes.length;i++)(function(c){"
               @"push('alipay.mrchservbase.task.query.by.actioncode',[{actionCode:c}],function(r2){"
               @"var b=first(r2,'bizId','');if(b)push('com.alipay.adtask.biz.mobilegw.service.task.finish',[{bizId:b}],"
               @"function(d){if(okr(d)){CLAIM++;try{localStorage.setItem(DK,'1');}catch(e){}}});});})(codes[i]);});"
               @"SAVE({act:ACT,claim:CLAIM,memo:'商家服务签到/积分球/打卡链',fin:1});});"
               @"});";
    }
    // v6.5.2: 已删除小镇领奖(town)分支，仅保留蚂蚁保障/芝麻会员（来源 5.2.3 ExtModules 原版动作链）。
    //   appName：antinsurance 留空(由 operationType 决定,同 merchant)，sesame=zmmemberop(芝麻会员容器)。
    //   去重口径沿用前批：DK 按 UID+北京时间日期，只在 okr 成功(CLAIM++)后写；失败不写，下一轮可重试。
    if ([mid isEqualToString:@"antinsurance"]) {
        // 蚂蚁保障：待领保障金→福利抽奖→安心豆签到→积分账户查询（历史22次·okr确认）。
        return @"var DK='__afeg_v634_antinsurance_'+UID+'_'+new Date(Date.now()+8*3600*1000).toISOString().slice(0,10);"
               @"try{if(localStorage.getItem(DK+'_done')){SAVE({act:0,claim:0,memo:'今日蚂蚁保障已领(成功)',fin:1});return;}}catch(e){}"
               @"var MK=function(){try{localStorage.setItem(DK,'1');}catch(e){}};"
               @"push('com.alipay.insgiftbff.insgiftMain.queryMultiSceneWaitToGainList',[{entrance:'jkj_zhima_dairy66',eventToWaitParamDTO:{giftProdCode:'GIFT_UNIVERSAL_COVERAGE',rightNoList:['UNIVERSAL_ACCIDENT','UNIVERSAL_HOSPITAL','UNIVERSAL_OUTPATIENT','UNIVERSAL_SERIOUSNESS','UNIVERSAL_WEALTH','UNIVERSAL_TRANS','UNIVERSAL_FRAUD_LIABILITY']},signInParamDTO:{giftProdCode:'GIFT_UNIVERSAL_COVERAGE',rightNoList:['UNIVERSAL_ACCIDENT']}}],function(r){"
               @"var sends=walk(r,'sendType',[],0);for(var i=0;i<sends.length;i++){if(Number(sends[i])===1){push('com.alipay.insgiftbff.insgiftMain.gainMyAndFamilySumInsured',[{entrance:'jkj_zhima_dairy66',sendType:1}],function(d){if(okr(d)){CLAIM++;MK();}});break;}}}"
               @");"
               @"push('com.alipay.insmarketingbff.lottery.queryAvailableNum',[{planId:'INSP10723155',scene:'INSIOP_BUILD_SCENE_1000100100192_@alipay/insiop-lottery-image-draw'}],function(r){"
               @"var num=first(r,'num',0);if(Number(num)>=3){push('com.alipay.insmarketingbff.lottery.draw',[{extParams:{componentType:'insiop-lottery-draw-image'},planId:'INSP10723155',scene:'INSIOP_BUILD_SCENE_1000100100192_@alipay/insiop-lottery-image-draw'}],function(d){if(okr(d)){CLAIM++;MK();}});}});"
               @"push('com.alipay.insmarketingbff.bean.querySignInProcess',[{appletId:'AP16242232',scene:'INS_BLUE_BEAN_SIGN'}],function(r){"
               @"if(first(r,'canPush',false)===true){push('com.alipay.insmarketingbff.bean.signInTrigger',[{appletId:'AP16242232',scene:'INS_BLUE_BEAN_SIGN'}],function(d){if(okr(d)){CLAIM++;MK();}});}});"
               @"push('com.alipay.insmarketingbff.point.queryUserAccountInfo',[{channel:'HiChat',pointProdCode:'INS_BLUE_BEAN',pointUnitType:'COUNT'}]);";
    }
    if ([mid isEqualToString:@"sesame"]) {
        // 芝麻会员：炼金术(queryHome→alchemy→claimAward)+积分宝箱(queryTreasureBox→openTreasureBox)。
        //   ⚠️ 炼金会消耗芝麻粒换金豆——由独立开关 afEnableSesame640 控制、默认关；只在 okr 成功后写去重。
        return @"var DK='__afeg_v634_sesame_'+UID+'_'+new Date(Date.now()+8*3600*1000).toISOString().slice(0,10);"
               @"try{if(localStorage.getItem(DK+'_done')){SAVE({act:0,claim:0,memo:'今日芝麻会员已领(成功)',fin:1});return;}}catch(e){}"
               @"var P='com.antgroup.zmxy.zmmemberop.biz.rpc.';"
               @"var MK=function(){try{localStorage.setItem(DK,'1');}catch(e){}};"
               @"push(P+'AlchemyRpcManager.queryHome',[{}],function(){"
               @"push(P+'AlchemyRpcManager.alchemy',[{outerNewHand:false}]);"
               @"push(P+'AlchemyRpcManager.claimAward',[{}],function(d){if(okr(d)){CLAIM++;MK();}});"
               @"push(P+'PointHomeRpcManager.queryTreasureBox',[{}],function(r2){"
               @"var cd=first(r2,'countdownSeconds',0);"
               @"if(!cd||Number(cd)<=0){push(P+'PointHomeRpcManager.openTreasureBox',[{}],function(d){if(okr(d)){CLAIM++;MK();}});}"
               @"});"
               @"});";
    }
    // v6.5.90 移植：运动路线（收运动币）——薛3.3.3原生发包模板(iOS)+Ran4.2.4决策逻辑 1:1。
    //   appName=sportshealth；四项子链：每日签到、运动任务领币、收运动币、行走路线推进与开宝箱。
    //   发包 operationType/requestData 逐字对齐薛版 cstring 7030-7102（clientOS:'ios'、15项 features）；
    //   路线选择/步数计算/宝箱逐字对齐 Ran 5461 pathWalk（优先完成次数最少主题、排除 bad 城市）。
    if ([mid isEqualToString:@"sportspath"]) {
        return @"var DK='__afeg_v690_sportspath_'+UID+'_'+new Date(Date.now()+8*3600*1000).toISOString().slice(0,10);"
               @"try{if(localStorage.getItem(DK+'_done')){SAVE({act:0,claim:0,memo:'今日运动路线已跑(成功)',fin:1});return;}}catch(e){}"
               @"IDLECAP=50;GAP=650;"
               @"var FEAT=['DAILY_STEPS_RANK_V2','STEP_BATTLE','CLUB_HOME_CARD','NEW_HOME_PAGE_STATIC','CLOUD_SDK_AUTH','STAY_ON_COMPLETE','EXTRA_TREASURE_BOX','SUPPORT_AI','SUPPORT_TAB3','SUPPORT_FLYRABBIT','SUPPORT_NEW_MATCH','EXTERNAL_ADVERTISEMENT_TASK','PROP','PROPV2','ASIAN_GAMES'];"
               @"var MK=function(){try{localStorage.setItem(DK,'1');}catch(e){}};"
               @"var BAD=function(x){if(!x||typeof x!=='object')return '空回包';var e=x['错误']||x['错误Message']||x.error||x.errorMsg||x.errMsg||'';if(e)return String(e);var rc=String(x.resultCode===undefined?'':x.resultCode);if(rc&&rc!=='0'&&rc!=='100'&&rc!=='200'&&rc!=='1000'&&rc!=='成功'&&rc!=='SUCCESS'&&rc!=='success'&&rc!=='ok'&&rc!=='OK'&&rc!=='-')return 'resultCode '+rc;if(x.success===false)return 'success=false';var m=String((x.memo||x.resultMsg||x.memoMsg)||'');if(m==='成功'||m==='SUCCESS'||m==='ok'||m==='OK'||m==='-')return '';return m;};"
               @"var TODAY=function(){return new Date(Date.now()+8*3600*1000).toISOString().slice(0,10);};"
               @"var BADCity={'000000':1,'232700':1,'620900':1,'653100':1,'710100':1};"
               @"var PH={apiVersion:'energy',canAddHome:false,chInfo:'medical_health',clientAuthStatus:'not_support',clientOS:'ios',features:FEAT,topTaskId:''};"
               @"var QBM={apiVersion:'energy',bubbleId:'',canAddHome:false,chInfo:'ch_shouquan_shouye',clientAuthStatus:'not_support',clientOS:'ios',distributionChannel:'',features:FEAT,outBizNo:''};"
               @"push('com.alipay.sportshealth.biz.rpc.SportsHealthCoinTaskRpc.signInCoinTask',[{operatorType:'signIn'}],function(r){"
               @"var sg=first(r,'signed',null);if(sg===false||sg===0||sg==='false'){MEMO='运动路线·今日已签到';L('签到:已签');}else if(okr(r)||!BAD(r)){CLAIM++;MK();MEMO='运动路线·每日签到完成';L('签到:完成');}"
               @"});"
               @"push('com.alipay.sportshealth.biz.rpc.SportsHealthCoinTaskRpc.queryCoinTaskPanel',[PH],function(r){"
               @"var list=first(r,'taskList',[]);if(!Array.isArray(list))list=[];"
               @"for(var i=0;i<list.length;i++)(function(t){"
               @"var st=String(t.taskStatus||''),tid=t.taskId||'',act=t.taskAction||'';"
               @"if(st==='HAS_RECEIVED'||st==='RECEIVED')return;"
               @"if(st==='WAIT_RECEIVE'){var aid=t.assetId||'';if(aid)push('com.alipay.neverland.biz.rpc.pickBubbleTaskEnergy',[{apiVersion:'energy',medEnergyBallInfoRecordIds:[aid],pickAllEnergyBall:false,source:'SPORT'}],function(d){if(okr(d)||!BAD(d)){CLAIM++;MK();}});return;}"
               @"if(!act||!tid)return;"
               @"function doneTask(){push('com.alipay.sportshealth.biz.rpc.SportsHealthCoinTaskRpc.completeTask',[{taskAction:act,taskId:tid}],function(d){if(okr(d)||!BAD(d)){CLAIM++;MK();L('领币:'+tid);}});}"
               @"if(t.needSignUp)push('com.alipay.sportshealth.biz.rpc.SportsHealthCoinTaskRpc.signUpTask',[{taskId:tid}],function(u){if(okr(u)||!BAD(u))doneTask();});else doneTask();"
               @"})(list[i]);"
               @"});"
               @"push('com.alipay.sportshealth.biz.rpc.sportsHealthHomeRpc.queryEnergyBubbleModule',[QBM],function(r){"
               @"var bl=first(r,'recBubbleList',[]);if(!Array.isArray(bl))bl=[];"
               @"for(var i=0;i<bl.length;i++)(function(b){var id=b.energyBallInfoRecordId||b.recordId||b.bubbleId||b.assetId||'';if(id)push('com.alipay.neverland.biz.rpc.pickBubbleTaskEnergy',[{apiVersion:'energy',medEnergyBallInfoRecordIds:[id],pickAllEnergyBall:false,source:'SPORT'}],function(d){if(okr(d)||!BAD(d)){CLAIM++;MK();L('收运动气泡');}});})(bl[i]);"
               @"});"
               @"push('com.alipay.sportsplay.biz.rpc.walk.theme.queryThemeList',[{}],function(rt){"
               @"var tl=first(rt,'themeList',[]);if(!Array.isArray(tl)||!tl.length){MEMO='路线主题为空';L('路线主题为空');return;}"
               @"var th=null,best=999999;for(var i=0;i<tl.length;i++){var c=Number(tl[i].completeCount||0);if(!tl[i].locked&&c<best){best=c;th=tl[i];}}th=th||tl[0];"
               @"var tid=th.themeId||th.id||'';if(!tid)return;L('主题:'+tid);"
               @"push('com.alipay.sportsplay.biz.rpc.walk.queryWorldMap',[{themeId:tid}],function(rm){"
               @"var cl=first(rm,'cityList',[]);if(!Array.isArray(cl))cl=[];var cid='';"
               @"for(var i=0;i<cl.length;i++){var c=cl[i]||{},id=String(c.cityId||'');if(!id||BADCity[id]||c.locked)continue;cid=id;break;}"
               @"if(!cid){MEMO='没有可用路线城市';return;}"
               @"push('com.alipay.sportsplay.biz.rpc.walk.queryCityPath',[{cityId:cid}],function(rc){"
               @"var pl=first(rc,'cityPathList',[]);if(!Array.isArray(pl))pl=[];var pid='';"
               @"for(var j=0;j<pl.length;j++){var p=pl[j]||{};if(String(p.pathCompleteStatus||'')==='COMPLETED'||p.hasQuit)continue;pid=p.pathId||'';break;}"
               @"if(!pid&&pl.length)pid=pl[0].pathId||'';if(!pid){MEMO='没有可用行走路线';return;}"
               @"push('com.alipay.sportsplay.biz.rpc.walk.joinPath',[{pathId:pid}],function(rj){"
               @"var bj=BAD(rj);if(bj.indexOf('PAGE_NO_PERM')>=0){MEMO='路线RPC无权限';L('路线无权限');return;}"
               @"var today=TODAY();"
               @"push('com.alipay.sportsplay.biz.rpc.walk.queryPath',[{apiVersion:'energy',chInfo:'medical_health',clientOS:'ios',date:today,enableNewVersion:true,features:FEAT,pathId:pid,timezoneId:'Asia/Shanghai'}],function(rq){"
               @"var pth=(rq&&rq.path)||{},ups=(rq&&rq.userPathStep)||{};if(!Object.keys(pth).length){MEMO='queryPath未给路线';L('queryPath无路线');return;}"
               @"var minGo=Number(pth.minGoStepCount||0),span=Number(pth.dailyMaxGoStepCount||pth.pathStepCount||0);"
               @"var fwd=Number(ups.forwardStepCount||0),remain=Number(ups.remainStepCount||0);"
               @"if(ups.dayLimit){MEMO='今日路线步数已用完';L('今日步数用完');return;}"
               @"var cap=span>0?Math.max(span-(fwd%span),minGo):remain,use=Math.min(remain,cap);"
               @"if(use<minGo||use<=0){MEMO='剩余步数不够走';L('步数不够');return;}"
               @"push('com.alipay.sportsplay.biz.rpc.walk.go',[{date:today,pathId:pid,useStepCount:String(use)}],function(rg){if(!BAD(rg)){CLAIM++;MK();MEMO='行走路线推进'+use+'步';L('走路线'+use+'步');}});"
               @"var tb=first(rq,'treasureBoxList',[]);if(Array.isArray(tb))for(var k=0;k<tb.length;k++){var bn=tb[k].boxNo||tb[k].eventBillNo||'';if(bn)push('com.alipay.sportsplay.biz.rpc.walk.receiveEvent',[{eventBillNo:bn}],function(rd){if(okr(rd)||!BAD(rd)){CLAIM++;MK();L('开宝箱');}});}"
               @"});"
               @"});"
               @"});"
               @"});"
               @"});";
    }
    // v6.5.90 移植：步数复活/任务找回——Ran4.2.4 steprevive 全套 1:1（做今日任务换次数 + 用次数找回步数）。
    //   appName=sportshealth；严格照 Ran 5461 revTask/revUse 的 RPC、参数、时序与 BAD 成功判据。
    if ([mid isEqualToString:@"steprevive"]) {
        return @"var DK='__afeg_v690_steprevive_'+UID+'_'+new Date(Date.now()+8*3600*1000).toISOString().slice(0,10);"
               @"try{if(localStorage.getItem(DK+'_done')){SAVE({act:0,claim:0,memo:'今日步数复活已跑(成功)',fin:1});return;}}catch(e){}"
               @"GAP=1500;IDLECAP=40;"
               @"var P='com.alipay.sportsplay.biz.rpc.walk.steprevive.';"
               @"var MK=function(){try{localStorage.setItem(DK,'1');}catch(e){}};"
               // v6.5.94: 对齐 Ran 原版 D(r)=r.resData||r——本支付宝版本回包顶层为[resData,ariverRpcTraceId,header]，
               //   v6.5.90 误写为 r.data||r 导致 reviveTaskLists/remainReviveTimes/stepRevives 全读空、误报「复活任务0项|无复活次数」。
               @"var DR=function(z){return (z&&(z.resData||z))||{};};"
               @"var BAD=function(z){var x=DR(z);if(!x||typeof x!=='object')return '空回包';var e=x['错误']||x['错误Message']||x.error||x.errorMsg||x.errMsg||first(x,'错误','')||'';if(e)return String(e);var rc=String(x.resultCode===undefined?first(x,'resultCode',''):x.resultCode);if(rc&&rc!=='0'&&rc!=='100'&&rc!=='200'&&rc!=='1000'&&rc!=='成功'&&rc!=='SUCCESS'&&rc!=='success'&&rc!=='ok'&&rc!=='OK'&&rc!=='-')return 'resultCode '+rc;if(x.success===false||first(x,'success',null)===false)return 'success=false';var m=String((x.memo||x.resultMsg||x.memoMsg||first(x,'memo',''))||'');if(m==='成功'||m==='SUCCESS'||m==='ok'||m==='OK'||m==='-')return '';return m;};"
               @"push(P+'queryTaskList',[{}],function(r){"
               @"var bx=DR(r),list=bx.reviveTaskLists||bx.taskList||first(r,'reviveTaskLists',first(r,'taskList',[]));if(!Array.isArray(list))list=[];"
               @"var todo=[];"
               @"for(var i=0;i<list.length;i++)(function(t){"
               @"var st=String(t.taskStatus||''),id=t.taskId||'',cid=t.taskCenterId||'',nm=t.taskName||id||'?';"
               @"if(!id||st==='FINISHED'||st==='RECEIVED'||st==='COMPLETED'||st==='DONE')return;"
               @"if(String(nm).indexOf('橱窗')>=0)return;"
               @"todo.push({id:id,cid:cid,nm:nm});"
               @"})(list[i]);"
               @"L('复活任务'+todo.length+'项');"
               @"var LEFT=todo.length;"
               @"function reviveUse(){"
               @"push(P+'queryUserReviveStepT2',[{timeZone:'Asia/Shanghai'}],function(r0){"
               @"var bx=DR(r0),times=Number(bx.remainReviveTimes||first(r0,'remainReviveTimes',0)||0),list=bx.stepRevives||first(r0,'stepRevives',[]);"
               @"if(!Array.isArray(list))list=[];L('复活次数'+times);"
               @"if(!(times>0)){MEMO='无复活次数';L('无复活次数');return;}"
               @"var cand='',best=-1;"
               @"for(var i=0;i<list.length;i++){var it=list[i]||{},dt=it.date||'';if(!dt||it.max)continue;var c=Number(it.count||0);if(c>best){best=c;cand=dt;}}"
               @"if(!cand&&list.length){cand=(list[0]||{}).date||'';best=Number((list[0]||{}).count||0);}"
               @"if(!cand){MEMO='无可找回日期';L('无可找回日期');return;}"
               @"push(P+'reviveSteps',[{stepDate:cand,timeZone:'Asia/Shanghai'}],function(r2){if(!BAD(r2)){CLAIM++;MK();MEMO='找回'+cand+'的'+best+'步';L('找回'+cand+':'+best+'步');}});"
               @"});"
               @"}"
               @"if(!LEFT){reviveUse();return;}"
               @"for(var i=0;i<todo.length;i++)(function(t){"
               @"push(P+'triggerTask',[{taskId:t.id,taskCenterId:t.cid}],function(r1){"
               @"if(BAD(r1)){L('开始任务失败:'+t.nm);LEFT--;if(LEFT<=0)reviveUse();return;}"
               @"push(P+'completeTask',[{taskId:t.id,taskCenterId:t.cid}],function(r2){"
               @"if(!BAD(r2)){CLAIM++;MK();MEMO='复活任务完成「'+t.nm+'」';L('复活任务:'+t.nm);}else{L('完成任务失败:'+t.nm);}"
               @"LEFT--;if(LEFT<=0)reviveUse();"
               @"});"
               @"});"
               @"})(todo[i]);"
               @"});";
    }
    return @"";
}

static NSString *AFDonateScript61(NSString *mid, NSString *uid, NSString *appName) {
    NSString *body = AFDonateBody61(mid);
    if (!body.length) return nil;
    NSString *rk = [NSString stringWithFormat:@"__afextActions_%@", mid];
    NSMutableString *js = [NSMutableString stringWithString:@"(function(){try{"];
    [js appendFormat:@"var RKEY='%@',B=window.AlipayJSBridge,MEMO='',STOP=0;"
        @"function SAVE(o){o=o||{};if(MEMO&&!o.memo)o.memo=MEMO;if(LOG.length&&!o.log)o.log=LOG.join('|');o.tq=Q.length;var s=JSON.stringify(o);try{localStorage.setItem(RKEY,s);}catch(e){}try{window[RKEY]=s;}catch(e){}};"
        @"function ABORT(m){MEMO=String(m||'').slice(0,150);STOP=1;SAVE({act:ACT,claim:CLAIM,q:IDX,fin:1});}"
        @"if(!B||!B.call){SAVE({act:0,claim:0,memo:'页面无AlipayJSBridge',fin:1});return;}"
        @"var H={source:'chInfo_ch_appcenter__chsub_9patch','ags-source':'chInfo_ch_appcenter__chsub_9patch'};"
        @"var UID='%@',AFAPP='%@';", rk, uid ?: @"", appName ?: @"antfarm"];
    [js appendString:@"var Q=[],IDX=0,GAP=350,IDLECAP=8,ACT=0,CLAIM=0,DONE=0,EN=0,GOT=[],LOG=[];"];
    [js appendString:@"function L(x){try{if(LOG.length<24)LOG.push(String(x).slice(0,32));}catch(e){}}"];
    [js appendString:@"function walk(o,key,out,d){if(o==null||d>6)return out;if(Object.prototype.toString.call(o)==='[object Array]'){for(var i=0;i<o.length;i++)walk(o[i],key,out,d+1);return out;}if(typeof o!=='object')return out;for(var k in o){if(!Object.prototype.hasOwnProperty.call(o,k))continue;if(k===key)out.push(o[k]);walk(o[k],key,out,d+1);}return out;}"];
    [js appendString:@"function first(o,key,def){var a=walk(o,key,[],0);return a.length?a[0]:def;}"];
    [js appendString:@"function strs(o,key,lim){var a=walk(o,key,[],0),r=[],seen={};for(var i=0;i<a.length;i++){var v=a[i];if(typeof v!=='string'||!v||v.length>120)continue;if(seen[v])continue;seen[v]=1;r.push(v);if(lim&&r.length>=lim)break;}return r;}"];
    // v4.7.6：果园领奖回包判定（resultCode 100/SUCCESS 或 success=true，宽松兜底有数据字段）。
    // v5.1.23: 领奖真实性 —— 旧版兜底 `Object.keys(x).length>0` 把"任何非空回包"都算成功,
    //   taskFinish/collectTaskPrize 即使被服务端拒绝(回包带错误字段)也 CLAIM++, 于是日志满屏"已领取奖励"
    //   实际什么都没领到。现只认明确成功标志; 业务结构无标志时要求 data 里出现领奖特征字段。
    [js appendString:@"function okr(x){if(!x||typeof x!=='object')return false;var rc=String(first(x,'resultCode','')),su=first(x,'success',false),mm=String(first(x,'memo','')||first(x,'resultMsg',''));if(su===false||su==='false'||rc==='FAIL'||rc==='ERROR'||rc==='FAILED')return false;if(rc==='100'||rc==='SUCCESS'||rc==='0000')return true;if(su===true||su==='true')return true;if(mm==='SUCCESS'||mm==='成功')return true;var d=first(x,'data',null);if(d&&typeof d==='object'){var ks=Object.keys(d);for(var i=0;i<ks.length;i++){if(/prize|award|reward|energy|amount|sendStatus|finish/i.test(ks[i]))return true;}}return false;};"];
    [js appendString:@"function push(op,req,cb){Q.push({op:op,req:req,cb:cb});}"];
    // v5.1.23: 领奖具体内容 —— 每次"领取成功"的回包都从业务结构里抽奖励名/数量, 汇总进 SAVE.got,
    //   简洁日志才能写出「已领取奖励（奖励「金币」、数量「10」）」而不是空泛一句"已领取奖励"。
    [js appendString:@"var MAP={prizeName:'奖励',awardName:'奖励',prizeDesc:'奖励',awardDesc:'奖励',prizeTitle:'奖励',rewardName:'奖励',giftName:'礼物',energyValue:'能量',energy:'能量',beanNum:'芝麻粒',goldenBeanNum:'金豆',pointNum:'积分',sumInsured:'保障金',amount:'数量',count:'数量',num:'数量',score:'积分',coin:'金币',tips:'提示',name:'名称',title:'标题'};"];
    [js appendString:@"function pick(r){var K=['prizeName','awardName','prizeDesc','awardDesc','prizeTitle','rewardName','giftName','energyValue','energy','beanNum','goldenBeanNum','pointNum','sumInsured','amount','count','num','score','coin','tips','name','title'],o='';for(var i=0;i<K.length;i++){var v=first(r,K[i],null);if(v===null||v===undefined||typeof v==='object')continue;var s=String(v);if(!s||s.length>24)continue;if(/^(true|false)$/.test(s))continue;o+=(o?'、':'')+(MAP[K[i]]||K[i])+'「'+s+'」';if(o.length>60)break;}return o;}"];
    // v6.3.7：去重标记从"任一子任务成功即写 DK"改为"整条链正常跑完(未被限流STOP)且确实领到奖，才写 DK+'_done' 完成标记"。
    //   · 限流中断(STOP=1)/空转提前停 → 不写完成标记 → 下一轮可补跑未领完的子任务（已领子任务回包被服务端拒,okr=false 不会重复计数）。
    //   · stop 字段上报给原生：原生据此决定是否写当日去重标记、以及是否进入补跑冷却。
    //   · 捐赠模块(eggsdonate/walkdonate)入口仍读 DK，不受影响；扩展领奖 7 模块入口改读 DK+'_done'。
    [js appendString:@"function done(){DONE=1;if(!STOP&&CLAIM>0){try{localStorage.setItem(DK+'_done','1');}catch(e){}}SAVE({act:ACT,claim:CLAIM,q:IDX,en:EN,memo:MEMO,got:GOT.join('|'),fin:1,stop:STOP?1:0});}"];
    // 发包前 ACT++ 并即时落盘；getResponse 统一 true 保证 callback 触发推动队列；回包后再记一次领奖数。
        // v5.1.72: 回包命中限流关键词立即停止后续连发；发包间隔加 0~500ms 随机抖动
        // v6.4.1: 修复误判——旧判据对整个回包 JSON.stringify(r) 做全文正则，业务文案里出现
        //         “频繁/系统繁忙”等通用词就被误判为限流（town 场景 tips 文案多、每次都中招，
        //         再被 20 分钟补跑冷却放大成“每次跑都限流”）。改为只在明确的错误语义字段
        //         (memo/resultMsg/errorMsg/errorMessage/message/subMsg/resultCode)里取文本再匹配，
        //         并去掉宽泛单字词“频繁”，换成“操作/访问/请求频繁”“触发限流”等限流语义词。
        //         命中真限流仍立即 STOP，判据语义不变，仅消除业务文案误伤。
    [js appendString:@"function next(){if(IDX>=Q.length){done();return;}var t=Q[IDX++];ACT++;SAVE({act:ACT,claim:CLAIM,q:IDX,op:t.op,en:EN,memo:MEMO,got:GOT.join('|'),run:1});try{B.call('rpc',{operationType:t.op,showError:false,showLoading:false,headers:H,requestData:t.req,appName:AFAPP,getResponse:true},function(r){if(t.cb){var _c0=CLAIM;try{t.cb(r);}catch(e){MEMO='cb异常:'+String(e&&e.message);}var _g=pick(r);if(CLAIM>_c0&&GOT.length<6){if(!_g){var _p=String(t.op||'').split('.');_g='动作「'+_p[_p.length-1]+'」';}GOT.push(_g);}}var _er='';try{_er=[first(r,'memo',''),first(r,'resultMsg',''),first(r,'errorMsg',''),first(r,'errorMessage',''),first(r,'message',''),first(r,'subMsg',''),first(r,'resultCode','')].map(function(v){return String(v||'');}).join(' ');}catch(e){}var _mr=_er.match(/操作存在异常|请稍后再试|操作频繁|访问频繁|请求频繁|触发限流|TOO_MANY|RATE_LIMIT/);if(_mr){MEMO='服务端限流降温·命中['+_mr[0]+']原文:'+_er.slice(0,50);STOP=1;done();return;}if(STOP){done();return;}SAVE({act:ACT,claim:CLAIM,q:IDX,en:EN,memo:MEMO,got:GOT.join('|'),run:1});if(IDX>=IDLECAP&&CLAIM===0&&!STOP){MEMO='连续发包无奖励，提前停止（避免空转撞风控）';STOP=1;done();return;}if(IDX<Q.length)setTimeout(next,GAP+Math.floor(Math.random()*500));else done();});}catch(e){MEMO='发包异常:'+String(e&&e.message);SAVE({act:ACT,claim:CLAIM,q:IDX,fin:1});STOP=1;}}"];
    [js appendString:@"function run(){SAVE({act:0,claim:0,q:0,run:1});if(Q.length)setTimeout(next,0);else done();}"];
    [js appendString:body];
    [js appendString:@"run();}catch(e){SAVE({act:0,claim:0,memo:'脚本异常:'+String(e&&e.message),fin:1});}})()"];
    return js;
}

// ===== v6.3.7 限流后补跑冷却（按 mid 独立）=====
// 背景：扩展领奖 JS 命中限流会 STOP 且不写完成标记，允许下一轮补跑未领完的子任务；
//   但若仍按原 5 分钟定时器补跑，会密集重发撞风控。这里在回读发现 stop=1 时，
//   给该 mid 记一个 20 分钟（落在 15~30 分钟区间）的补跑冷却，到期后才允许再次注入。
//   正常完成(stop=0)不写冷却；与全局 afSoftRiskCooldownUntil72 并存、互不冲突。
static NSString *afClaimRetryKey637(NSString *mid) {
    NSString *uid = [AntForestManager sharedInstance].myUserId ?: @"";
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";
    if (!uid.length) uid = @"__unknown__";
    return [NSString stringWithFormat:@"afClaimRetryAfter637_%@_%@", mid, uid];
}
// v6.5.100：连续「无 fin 未跑完」次数（按 mid+UID，含北京时间日期，跨天/换号自动失效）。
//   第1次仍 3 分钟快速补跑，连续>=2次自动拉长到 20 分钟，压掉跨容器回包长期不达时的空转刷屏。
static NSString *afClaimIncompleteCountKey100(NSString *mid) {
    return [NSString stringWithFormat:@"%@_incomplete_streak", afClaimRetryKey637(mid)];
}
static NSString *afClaimIncompleteDay100(void) {
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    fmt.dateFormat = @"yyyy-MM-dd";
    return [fmt stringFromDate:[NSDate date]];
}
static NSInteger afClaimIncompleteStreak100(NSString *mid) {
    NSDictionary *rec = [[NSUserDefaults standardUserDefaults] dictionaryForKey:afClaimIncompleteCountKey100(mid)];
    if (![rec isKindOfClass:NSDictionary.class] || ![[rec[@"day"] description] isEqualToString:afClaimIncompleteDay100()]) return 0;
    return [rec[@"n"] integerValue];
}
static void afClaimResetIncomplete100(NSString *mid) {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:afClaimIncompleteCountKey100(mid)];
}
static BOOL afClaimRetryWait637(NSString *mid) {
    return [[NSUserDefaults standardUserDefaults] doubleForKey:afClaimRetryKey637(mid)] > [[NSDate date] timeIntervalSince1970];
}
static void afClaimNoteRetry637(NSString *mid) {
    afClaimResetIncomplete100(mid); // v6.5.100：限流中断属终态，清零连续未跑完计数
    [[NSUserDefaults standardUserDefaults] setDouble:([[NSDate date] timeIntervalSince1970] + 1200.0) forKey:afClaimRetryKey637(mid)];
}
// v6.4.2：整链正常跑完(stop=0)但 claim=0（服务端明确无奖可领、非限流）时记较长冷却，
//   避免“领奖0·无明细”每轮进森林/定时器反复重发刷屏。复用同一冷却 key，到期仍会再跑一次，
//   不写当日完成标记，故不会永久漏领（若稍后服务端补发奖励，冷却到期仍可领到）。
static void afClaimNoteEmpty642(NSString *mid) {
    afClaimResetIncomplete100(mid); // v6.5.100：fin:1 已跑完属终态，清零连续未跑完计数
    [[NSUserDefaults standardUserDefaults] setDouble:([[NSDate date] timeIntervalSince1970] + 7200.0) forKey:afClaimRetryKey637(mid)];
}

// v6.5.96 终态驱动补跑：前端自闭环队列正常/异常收尾都会写 fin:1（done()/ABORT()/catch/body早退）；
//   只有中途退出页、切后台被回收 webView、JS 上下文消失时才停在 run:1 快照、无 fin:1。
//   旧回读不认 fin：中途退出只要回读瞬间 claim>0 就写当日完成标记锁死一整天，claim==0 则记 2h 空奖冷却，
//   造成「第一次链路没跑完退出、下次没跑完的链路时而跑时而不跑」。现无 fin 时不写当日锁、记 3 分钟短冷却，
//   下次进森林/后台循环即可快速补跑；服务端对已领任务幂等拒收，不会重复入账。
// v6.5.100：连续无 fin >=2 次自动把冷却拉长到 20 分钟（第1次仍 3 分钟），并返回如实文案；
//   任一次真跑完(成功写当日锁 / claim=0 空奖冷却 / 限流中断)都在对应终态清零连续计数。
// v6.5.101：连续无 fin 渐进退避（次数决定档位，冷却封顶 60min）：
//   1次=3min(偶发快速补) / 2次=10min / 3次=20min / 4次=30min / >=5次=60min封顶。
//   较 v6.5.100 两档「3min→固定20min」：恢复更快(2次后仅10min)、长时无解降频更狠(封顶60min)，
//   压掉跨容器回包长期不达时的空转刷屏与风控消耗；streak 仍持续累加仅用于分档/展示，冷却不无限拉长。
static NSTimeInterval afClaimIncompleteWait101(NSInteger streak) {
    if (streak <= 1) return 180.0;   // 3min
    if (streak == 2) return 600.0;   // 10min
    if (streak == 3) return 1200.0;  // 20min
    if (streak == 4) return 1800.0;  // 30min
    return 3600.0;                   // >=5: 60min 封顶
}
static NSString *afClaimNoteIncomplete696(NSString *mid) {
    NSInteger streak = afClaimIncompleteStreak100(mid) + 1;
    [[NSUserDefaults standardUserDefaults] setObject:@{@"day": afClaimIncompleteDay100(), @"n": @(streak)}
                                              forKey:afClaimIncompleteCountKey100(mid)];
    NSTimeInterval wait = afClaimIncompleteWait101(streak);
    [[NSUserDefaults standardUserDefaults] setDouble:([[NSDate date] timeIntervalSince1970] + wait) forKey:afClaimRetryKey637(mid)];
    return [NSString stringWithFormat:@"（未跑完·连续%ld次·%ld分钟后补跑）", (long)streak, (long)(wait / 60.0)];
}

static BOOL afDonateOn61(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"afEnableDonate61"];
}

// ===== v6.5.58 公益捐赠去重与失败重试修复 =====
// 旧实现 afDonateRanToday61 是「检查并立即写入」且捐蛋/捐步共用一个当天标记：
//   只要某次脉冲走到这一步就把当天标记写死，哪怕注入失败/回读未确认成功，
//   之后整天静默早退，且捐蛋会吃掉捐步的唯一一次机会。
// 现改为：①捐蛋/捐步按 mid 各自独立的「北京时间日期 + UID」完成标记；
//         ②只在 14 秒回读确认成功时才写完成标记；
//         ③失败不写完成标记，按 mid 独立 30 分钟冷却后重试（仍受全局门禁/软风控冷却约束）。
static NSString *afDonateDay658(void) {
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    fmt.dateFormat = @"yyyy-MM-dd";
    return [fmt stringFromDate:[NSDate date]];
}
static NSString *afDonateUid658(void) {
    NSString *uid = [AntForestManager sharedInstance].myUserId ?: @"";
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";
    if (!uid.length) uid = @"__unknown__";
    return uid;
}
static NSString *afDonateDoneKey658(NSString *mid) {
    NSString *tag = [mid isEqualToString:@"eggsdonate"] ? @"egg" : @"walk";
    return [NSString stringWithFormat:@"afDonateDoneDay658_%@_%@", tag, afDonateUid658()];
}
static NSString *afDonateRetryKey658(NSString *mid) {
    return [NSString stringWithFormat:@"afDonateRetryAfter658_%@_%@", mid, afDonateUid658()];
}
static BOOL afDonateDoneToday658(NSString *mid) {
    return [[[NSUserDefaults standardUserDefaults] stringForKey:afDonateDoneKey658(mid)] isEqualToString:afDonateDay658()];
}
static void afDonateMarkDone658(NSString *mid) {
    NSString *day = afDonateDay658();
    [[NSUserDefaults standardUserDefaults] setObject:day forKey:afDonateDoneKey658(mid)];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:afDonateRetryKey658(mid)];
    // v6.5.59: 同步置看板「捐蛋/捐步」#full 完成态（纯展示记账，按 UID+北京日隔离），
    //   让原生成功判据直接作为看板完成态单一数据源，不再受日志 memo 被 JS done() 清空影响。
    AntForestManager *mgr = [AntForestManager sharedInstance];
    NSMutableDictionary *marks = [[mgr afDailyDoneMap6518ForDay:day] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSString *kw = [mid isEqualToString:@"eggsdonate"] ? @"捐蛋" : @"捐步";
    if (![marks[[kw stringByAppendingString:@"#full"]] boolValue]) {
        marks[kw] = @(YES);
        marks[[kw stringByAppendingString:@"#full"]] = @(YES);
        [mgr afSetDailyDoneMap6518ForDay:day map:marks];
    }
}
static BOOL afDonateRetryWait658(NSString *mid) {
    return [[NSUserDefaults standardUserDefaults] doubleForKey:afDonateRetryKey658(mid)] > [[NSDate date] timeIntervalSince1970];
}
static void afDonateNoteRetry658(NSString *mid) {
    [[NSUserDefaults standardUserDefaults] setDouble:([[NSDate date] timeIntervalSince1970] + 1800.0) forKey:afDonateRetryKey658(mid)];
}
// 回读成功判据：与 JS 内 DK 写入条件对齐，只认明确的正向成功文案或领奖计数，
//   排除「未确认成功」「未核实」等否定文案，避免失败被误判成完成。
static BOOL afDonateReadSuccess658(NSString *mid, NSString *memo, NSInteger claim) {
    if ([memo containsString:@"未确认"] || [memo containsString:@"未核实"]) return NO;
    if ([mid isEqualToString:@"eggsdonate"]) {
        return [memo containsString:@"捐蛋成功"] || [memo containsString:@"今日已捐蛋"] || claim > 0;
    }
    if ([mid isEqualToString:@"walkdonate"]) {
        return [memo containsString:@"捐步成功"] || [memo containsString:@"今日已捐步"] || claim > 0;
    }
    return NO;
}

// v6.2.0 小鸡大厨·风味季：独立开关 + 按 UID/北京日去重（与捐蛋分开控制）。
static BOOL afAiKitchenOn620(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"afEnableAiKitchen620"];
}
static BOOL afAiKitchenRanToday620(void) {
    NSString *uid = [AntForestManager sharedInstance].myUserId ?: @"";
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";
    if (!uid.length) uid = @"__unknown__";
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    fmt.dateFormat = @"yyyy-MM-dd";
    NSString *day = [fmt stringFromDate:[NSDate date]];
    NSString *key = [NSString stringWithFormat:@"afAiKitchenLastDay620_%@", uid];
    if ([[[NSUserDefaults standardUserDefaults] stringForKey:key] isEqualToString:day]) return YES;
    // 注意：这里只预告占位，真正写由 JS 成功回读后 afAiKitchenMarkDone620 完成；此处不写，避免失败也早退。
    return NO;
}
static void afAiKitchenMarkDone620(void) {
    afClaimResetIncomplete100(@"aikitchen"); // v6.5.100：成功写当日锁属终态，清零连续未跑完计数
    NSString *uid = [AntForestManager sharedInstance].myUserId ?: @"";
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";
    if (!uid.length) uid = @"__unknown__";
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    fmt.dateFormat = @"yyyy-MM-dd";
    [[NSUserDefaults standardUserDefaults] setObject:[fmt stringFromDate:[NSDate date]]
        forKey:[NSString stringWithFormat:@"afAiKitchenLastDay620_%@", uid]];
}

// v6.2.0 小鸡大厨注入：复用森林首页 H5 bridge（antfarm 场景），与捐蛋同容器。
static void afRunAiKitchen620(void) {
    if (![[AntForestManager sharedInstance] afAutomationBaseGateOpen]) return; // v6.5.8 P1：三件套门禁单一出口（全局+总闸+静默）
    if (!afAiKitchenOn620()) return;
    // 软风控降温期不注入（跨文件 static 依赖，用偏好键）
    if ([[NSUserDefaults standardUserDefaults] doubleForKey:@"afSoftRiskCooldownUntil72"] > [[NSDate date] timeIntervalSince1970]) return;
    if (afAiKitchenRanToday620()) return;
    if (afClaimRetryWait637(@"aikitchen")) return; // v6.3.7：限流中断后的补跑冷却期内不重复注入
    id controller = findAnyForestController();
    if (!controller) return;
    id webView = findWebViewInController(controller);
    SEL evalSel = @selector(evaluateJavaScript:completionHandler:);
    if (!webView || ![webView respondsToSelector:evalSel]) return;

    NSString *uid = [AntForestManager sharedInstance].myUserId ?: @"";
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";
    NSString *js = AFDonateScript61(@"aikitchen", uid, @"antfarm");
    if (!js.length) return;
    @try {
        ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(webView, evalSel, js, nil);
    } @catch (NSException *e) {}
    @try {
        NSString *clr = @"(function(){try{localStorage.removeItem('__afextActions_aikitchen');delete window.__afextActions_aikitchen;}catch(e){}})()";
        ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(webView, evalSel, clr, nil);
    } @catch (NSException *e) {}
    [[AntForestManager sharedInstance] recordStage:@"小鸡大厨风味季 · 已注入自闭环脚本（前端发包，约12秒后回读）"];

    __weak id weakWV = webView;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(14.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        id wv = weakWV;
        if (!wv || ![wv respondsToSelector:evalSel]) return;
        NSString *readJs = @"(function(){try{return localStorage.getItem('__afextActions_aikitchen')||window.__afextActions_aikitchen||'NONE';}catch(e){return 'ERR';}})()";
        @try {
            ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(wv, evalSel, readJs, ^(id result, NSError *error) {
                NSString *raw = (error || !result) ? @"NONE" : [NSString stringWithFormat:@"%@", result];
                NSString *memo = @""; NSString *got = @""; NSInteger claim = 0; BOOL stopped = NO, finished = NO;
                if ([raw hasPrefix:@"{"]) {
                    NSDictionary *jo = [NSJSONSerialization JSONObjectWithData:[raw dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
                    if ([jo isKindOfClass:NSDictionary.class]) { claim = [jo[@"claim"] integerValue]; memo = jo[@"memo"] ?: @""; got = jo[@"got"] ?: @""; stopped = [jo[@"stop"] integerValue] > 0; finished = [jo[@"fin"] integerValue] > 0; }
                } else {
                    memo = @"页面上下文不可用（未进入蚂蚁森林 H5 容器），本轮跳过";
                }
                if (got.length > 90) got = [[got substringToIndex:90] stringByAppendingString:@"…"];
                NSString *detail = got.length ? got : (memo.length ? memo : @"无明细");
                // v6.5.96/100：终态驱动——只有 fin:1 才算真跑完；无 fin 为中途退出，不写当日锁，连续>=2次拉长冷却。
                NSString *tail100 = @"";
                if (stopped) { afClaimNoteRetry637(@"aikitchen"); tail100 = @"（限流中断·20分钟后补跑）"; }
                else if (finished) { if (claim > 0) afAiKitchenMarkDone620(); else afClaimNoteEmpty642(@"aikitchen"); }
                else tail100 = afClaimNoteIncomplete696(@"aikitchen");
                [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"小鸡大厨风味季 · 领奖%ld · %@%@", (long)claim, detail, tail100]];
            });
        } @catch (NSException *e) {}
    });
}

// ===== v6.3.0 运动/商家三模块（运动币签到+运动健康+商家服务，来源 5.2.3 ExtModules 原版动作链）=====
// 说明：三者 appName 不同（sportscoin/sports=sportshealth, merchant=mrchservbase），但均由
//   AFDonateScript61 的 appName:AFAPP 参数跨容器发包（与 walkdonate=antsports 同机制），
//   无需真正打开对应 H5 页。三模块串行错峰注入（各间隔 6s），降低并发撞风控的概率。
static BOOL afSportsBundleOn630(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"afEnableSportsBundle630"];
}
// v6.3.7：由模块级单标记改为按 mid 独立去重——某个子模块限流中断时不被其它子模块的成功标记挡死，可单独补跑。
static BOOL afSportsBundleRanToday630(NSString *mid) {
    NSString *uid = [AntForestManager sharedInstance].myUserId ?: @"";
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";
    if (!uid.length) uid = @"__unknown__";
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    fmt.dateFormat = @"yyyy-MM-dd";
    NSString *day = [fmt stringFromDate:[NSDate date]];
    NSString *key = [NSString stringWithFormat:@"afSportsBundleLastDay630_%@_%@", mid, uid];
    return [[[NSUserDefaults standardUserDefaults] stringForKey:key] isEqualToString:day];
}
static void afSportsBundleMarkDone630(NSString *mid) {
    afClaimResetIncomplete100(mid); // v6.5.100：成功写当日锁属终态，清零连续未跑完计数
    NSString *uid = [AntForestManager sharedInstance].myUserId ?: @"";
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";
    if (!uid.length) uid = @"__unknown__";
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    fmt.dateFormat = @"yyyy-MM-dd";
    [[NSUserDefaults standardUserDefaults] setObject:[fmt stringFromDate:[NSDate date]]
                                              forKey:[NSString stringWithFormat:@"afSportsBundleLastDay630_%@_%@", mid, uid]];
}
static BOOL afSportsRouteOn690(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"afEnableSportsRoute690"];
}
static BOOL afStepReviveOn690(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"afEnableStepRevive690"];
}
// v6.5.91: 运动路线/步数复活日志中文名 + 子链打点展示（一眼确认每条子链跑没跑）
static NSString *afSportsNewMidLabel691(NSString *mid) {
    if ([mid isEqualToString:@"sportspath"]) return @"运动路线（收运动币）";
    if ([mid isEqualToString:@"steprevive"]) return @"步数复活/任务找回";
    return nil;
}
static NSString *afSportsNewDetail691(NSDictionary *jo) {
    NSString *logStr = jo[@"log"] ?: @"";
    NSString *memo = jo[@"memo"] ?: @"";
    NSString *got = jo[@"got"] ?: @"";
    if (got.length > 90) got = [[got substringToIndex:90] stringByAppendingString:@"…"];
    NSString *d = logStr.length ? logStr : (memo.length ? memo : (got.length ? got : @"无明细"));
    if (d.length > 240) d = [[d substringToIndex:240] stringByAppendingString:@"…"];
    return d;
}
// v6.9.11: 弹性回读（自动调度与手动 force 共用单一出口，删掉两处重复的固定窗口回读）。
//   根因：steprevive 17 项 ≈37 跳 ×(1.5~2.0s)≈65~75s，旧固定 75s 回读正好卡在链条末尾，
//   回读落在中途就只拿到 run:1 无 fin:1，被误判「未跑完」并记 3min→10min→…补跑冷却。
//   JS SAVE 现统一带 tq（总发包数），原生按 tq 动态算上限 = clamp(20s + tq*2.2s, 45s, 300s)，
//   每 15s 轮询：act/q 仍在增长即继续等（链条确实在推进）；连续 2 轮无增长或触顶才按「无 fin」收口；
//   拿到 fin:1 / stop:1 立即收尾。零发包参数/成功判据/门禁/去重/风控/入账改动。
static void afSportsNewReadProgress691(id webView, SEL evalSel, NSString *mid, BOOL manual) {
    if (!webView || ![webView respondsToSelector:evalSel]) return;
    // v6.9.34: 同一 mid 只允许一个回读器在跑，避免轮询叠加重复记日志
    static NSMutableSet<NSString *> *sSportsPollingMids6934 = nil;
    static dispatch_once_t oncePoll6934;
    dispatch_once(&oncePoll6934, ^{ sSportsPollingMids6934 = [NSMutableSet set]; });
    @synchronized(sSportsPollingMids6934) {
        if (mid.length && [sSportsPollingMids6934 containsObject:mid]) return;
        if (mid.length) [sSportsPollingMids6934 addObject:mid];
    }
    __weak id weakWV = webView;
    NSString *readJsFmt = @"(function(){try{return localStorage.getItem('__afextActions_%@')||window.__afextActions_%@||'NONE';}catch(e){return 'ERR';}})()";
    __block NSInteger lastAct = -1, lastQ = -1, stagnant = 0, round = 0;
    __block BOOL finished6934 = NO;
    __block void (^tick691)(void) = nil; // v6.9.34: 强自引用（结束置 nil 断开），修复 v6.9.11 用 __weak 导致第一轮后 weakTick 变 nil、轮询断链、永久无回包日志
    void (^finish691)(NSDictionary *jo) = ^(NSDictionary *jo) {
        if (finished6934) return;
        finished6934 = YES;
        tick691 = nil; // 断开自引用
        @synchronized(sSportsPollingMids6934) {
            if (mid.length) [sSportsPollingMids6934 removeObject:mid];
        }
        NSString *memo = @""; NSString *got = @""; NSInteger claim = 0; BOOL stopped = NO, finished = NO;
        if ([jo isKindOfClass:NSDictionary.class]) {
            claim = [jo[@"claim"] integerValue];
            memo = jo[@"memo"] ?: @"";
            got = jo[@"got"] ?: @"";
            stopped = [jo[@"stop"] integerValue] > 0;
            finished = [jo[@"fin"] integerValue] > 0;
        }
        if (got.length > 90) got = [[got substringToIndex:90] stringByAppendingString:@"…"];
        NSString *detail = got.length ? got : (memo.length ? memo : @"无明细");
        NSString *label691 = afSportsNewMidLabel691(mid);
        NSString *tail691 = @"";
        if (stopped) { afClaimNoteRetry637(mid); tail691 = @"（限流中断·20分钟后补跑）"; }
        else if (finished) {
            if (claim > 0) afSportsBundleMarkDone630(mid);
            else afClaimNoteEmpty642(mid);
        } else tail691 = afClaimNoteIncomplete696(mid);
        [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"%@%@ · 领奖%ld · %@%@",
            manual ? @"手动·" : @"", label691 ?: [NSString stringWithFormat:@"运动商家·%@", mid],
            (long)claim, label691 ? afSportsNewDetail691(jo) : detail, tail691]];
    };
    tick691 = ^{
        // v6.9.28 同款：自引用 block 执行期间精确保活，防中途自释
        __attribute__((objc_precise_lifetime)) void (^selfHold6934)(void) = tick691;
        (void)selfHold6934;
        id wv = weakWV;
        if (!wv || ![wv respondsToSelector:evalSel]) {
            // v6.9.34: 页面切换/WebView 释放导致回读中断，按「未跑完」收口（写短冷却+留日志），不再静默消失
            finish691(nil);
            return;
        }
        NSString *readJs = [NSString stringWithFormat:readJsFmt, mid, mid];
        @try {
            ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(wv, evalSel, readJs, ^(id result, NSError *error) {
                if (finished6934) return;
                NSString *raw = (error || !result) ? @"NONE" : [NSString stringWithFormat:@"%@", result];
                NSDictionary *jo = nil;
                if ([raw hasPrefix:@"{"]) jo = [NSJSONSerialization JSONObjectWithData:[raw dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
                if (![jo isKindOfClass:NSDictionary.class]) jo = nil;
                if ([jo[@"fin"] integerValue] > 0 || [jo[@"stop"] integerValue] > 0 || round >= 20) {
                    finish691(jo);
                    return;
                }
                NSInteger tq = [jo[@"tq"] integerValue];
                NSInteger act = [jo[@"act"] integerValue];
                NSInteger q = [jo[@"q"] integerValue];
                double maxWait = 20.0 + (double)tq * 2.2;
                if (maxWait < 45.0) maxWait = 45.0;
                if (maxWait > 300.0) maxWait = 300.0;
                if (act > lastAct || q > lastQ) { lastAct = act; lastQ = q; stagnant = 0; }
                else stagnant++;
                if (stagnant >= 2 || ((double)round + 1.0) * 15.0 >= maxWait) {
                    finish691(jo);
                    return;
                }
                round++;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    void (^nextTick6934)(void) = tick691; // v6.9.34: 强持有再调，杜绝弱引用变 nil 断链
                    if (nextTick6934) nextTick6934();
                });
            });
        } @catch (NSException *e) {}
    };
    // v6.9.34: 绝对兜底——evaluateJavaScript 回调永不到时也按「未跑完」收口并释放自引用
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(310.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!finished6934) finish691(nil);
    });
    tick691();
}
static void afRunSportsBundle630(void) {
    if (![[AntForestManager sharedInstance] afAutomationBaseGateOpen]) return; // v6.5.8 P1：三件套门禁单一出口（全局+总闸+静默）
    if (!afSportsBundleOn630() && !afSportsRouteOn690() && !afStepReviveOn690()) return;
    if ([[NSUserDefaults standardUserDefaults] doubleForKey:@"afSoftRiskCooldownUntil72"] > [[NSDate date] timeIntervalSince1970]) return;
    id controller = findAnyForestController();
    if (!controller) return;
    id webView = findWebViewInController(controller);
    SEL evalSel = @selector(evaluateJavaScript:completionHandler:);
    if (!webView || ![webView respondsToSelector:evalSel]) return;

    NSString *uid = [AntForestManager sharedInstance].myUserId ?: @"";
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";
    // v6.3.7：按 mid 独立过滤——今天已完成的、或限流中断处于补跑冷却期的子模块都不注入，
    //   未完成的子模块照常补跑，互不影响。
    NSMutableArray *mods = [NSMutableArray array];
    if (afSportsBundleOn630()) {
        if (!afSportsBundleRanToday630(@"sportscoin") && !afClaimRetryWait637(@"sportscoin")) [mods addObject:@{@"mid": @"sportscoin", @"app": @"sportshealth", @"delay": @0}];
        if (!afSportsBundleRanToday630(@"sports")      && !afClaimRetryWait637(@"sports"))      [mods addObject:@{@"mid": @"sports",      @"app": @"sportshealth", @"delay": @6}];
        if (!afSportsBundleRanToday630(@"merchant")    && !afClaimRetryWait637(@"merchant"))    [mods addObject:@{@"mid": @"merchant",    @"app": @"mrchservbase", @"delay": @12}];
    }
    // v6.5.90：运动路线（收运动币）与步数复活/任务找回，各自独立开关，复用同套去重复读框架，错峰 18/24s。
    if (afSportsRouteOn690() && !afSportsBundleRanToday630(@"sportspath") && !afClaimRetryWait637(@"sportspath")) [mods addObject:@{@"mid": @"sportspath", @"app": @"sportshealth", @"delay": @18}];
    if (afStepReviveOn690()  && !afSportsBundleRanToday630(@"steprevive") && !afClaimRetryWait637(@"steprevive")) [mods addObject:@{@"mid": @"steprevive", @"app": @"sportshealth", @"delay": @24}];
    if (!mods.count) return;
    __weak id weakWV = webView;
    for (NSDictionary *pair in mods) {
        NSString *mid = pair[@"mid"], *app = pair[@"app"];
        NSTimeInterval delay = [pair[@"delay"] doubleValue];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            id wv = weakWV;
            if (!wv || ![wv respondsToSelector:evalSel]) return;
            NSString *js = AFDonateScript61(mid, uid, app);
            if (!js.length) return;
            // v6.9.34: 先清上一轮进度残留，再注入脚本；旧顺序「先注入后清」会把脚本刚写的 run:1 快照也清掉，
            //   首轮回读恒为 NONE，空转一轮还多耗 15 秒（脚本快速 done() 时更会把 fin:1 一起清掉）
            @try {
                NSString *clr = [NSString stringWithFormat:@"(function(){try{localStorage.removeItem('__afextActions_%@');delete window.__afextActions_%@;}catch(e){}})()", mid, mid];
                ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(wv, evalSel, clr, nil);
            } @catch (NSException *e) {}
            @try {
                ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(wv, evalSel, js, nil);
            } @catch (NSException *e) {}
            // v6.9.11: 弹性回读单一出口（按 tq 动态算窗口、act/q 增长即续等），替代旧固定 14/40/75s 一刀切。
            afSportsNewReadProgress691(wv, evalSel, mid, NO);
        });
    }
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"运动/商家%@ · 已串行注入自闭环脚本（前端发包）", afSportsRouteOn690() || afStepReviveOn690() ? @"+运动路线/步数复活" : @"三模块"]];
}

// v6.5.90：手动面板单项触发运动路线/步数复活——绕过开关与当日去重，仅保留三件套门禁，
//   便于真机验证；注入与回读写去重口径与自动调度完全一致。
static void afRunSportsNewModule690Force(NSString *mid) {
    if (![[AntForestManager sharedInstance] afAutomationBaseGateOpen]) return;
    id controller = findAnyForestController();
    if (!controller) return;
    id webView = findWebViewInController(controller);
    SEL evalSel = @selector(evaluateJavaScript:completionHandler:);
    if (!webView || ![webView respondsToSelector:evalSel]) return;
    NSString *uid = [AntForestManager sharedInstance].myUserId ?: @"";
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";
    NSString *js = AFDonateScript61(mid, uid, @"sportshealth");
    if (!js.length) return;
    // v6.9.34: 先清残留再注入（同自动路径，防把脚本刚写的快照清掉）
    @try {
        NSString *clr = [NSString stringWithFormat:@"(function(){try{localStorage.removeItem('__afextActions_%@');delete window.__afextActions_%@;}catch(e){}})()", mid, mid];
        ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(webView, evalSel, clr, nil);
    } @catch (NSException *e) {}
    @try {
        ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(webView, evalSel, js, nil);
    } @catch (NSException *e) {}
    // v6.9.11: 与自动调度共用弹性回读单一出口，删掉固定 14/40/75s 窗口。
    afSportsNewReadProgress691(webView, evalSel, mid, YES);
}

// v6.5.2: 小镇领奖已删除，余下蚂蚁保障/芝麻会员两模块。蚂蚁保障为纯领奖；芝麻会员炼金消耗芝麻粒换金豆，
//   故芝麻会员单独开关(afEnableSesame640,默认关)，蚂蚁保障用 afEnableExtClaim640(默认关)。
//   两模块串行错峰 0/8 秒（与前批运动/商家 0/6/12 拉开），每模块 14s 回读、任一成功写当日 UID 去重。
static BOOL afExtClaimOn640(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"afEnableExtClaim640"];
}
static BOOL afSesameOn640(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"afEnableSesame640"];
}
static BOOL afExtClaimRanToday640(NSString *mid) {
    NSString *uid = [AntForestManager sharedInstance].myUserId ?: @"";
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";
    if (!uid.length) uid = @"__unknown__";
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    fmt.dateFormat = @"yyyy-MM-dd";
    NSString *day = [fmt stringFromDate:[NSDate date]];
    NSString *key = [NSString stringWithFormat:@"afExtClaimLastDay640_%@_%@", mid, uid];
    return [[[NSUserDefaults standardUserDefaults] stringForKey:key] isEqualToString:day];
}
static void afExtClaimMarkDone640(NSString *mid) {
    afClaimResetIncomplete100(mid); // v6.5.100：成功写当日锁属终态，清零连续未跑完计数
    NSString *uid = [AntForestManager sharedInstance].myUserId ?: @"";
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";
    if (!uid.length) uid = @"__unknown__";
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    fmt.dateFormat = @"yyyy-MM-dd";
    [[NSUserDefaults standardUserDefaults] setObject:[fmt stringFromDate:[NSDate date]]
                                              forKey:[NSString stringWithFormat:@"afExtClaimLastDay640_%@_%@", mid, uid]];
}
// v6.3.6 日志实名：把回读日志前缀由笼统的“扩展领奖”改成模块实名，
//   避免与用户理解的“未移植旧扩展领奖”混淆；仅改文案，不动任何判据/发包逻辑。
static NSString *afExtLabel640(NSString *mid) {
    if ([mid isEqualToString:@"antinsurance"]) return @"保障领奖";
    if ([mid isEqualToString:@"sesame"]) return @"芝麻会员";
    return mid;
}
static void afRunExtClaim640(void) {
    if (![[AntForestManager sharedInstance] afAutomationBaseGateOpen]) return; // v6.5.8 P1：三件套门禁单一出口（全局+总闸+静默）
    id controller = findAnyForestController();
    if (!controller) return;
    id webView = findWebViewInController(controller);
    SEL evalSel = @selector(evaluateJavaScript:completionHandler:);
    if (!webView || ![webView respondsToSelector:evalSel]) return;
    if ([[NSUserDefaults standardUserDefaults] doubleForKey:@"afSoftRiskCooldownUntil72"] > [[NSDate date] timeIntervalSince1970]) return;

    NSString *uid = [AntForestManager sharedInstance].myUserId ?: @"";
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";
    // mid -> appName，严格按 5.2.3 注册表；串行错峰 0/8/16 秒。
    NSMutableArray *mods = [NSMutableArray array];
    if (afExtClaimOn640()) {
        if (!afExtClaimRanToday640(@"antinsurance") && !afClaimRetryWait637(@"antinsurance")) [mods addObject:@{@"mid": @"antinsurance", @"app": @"",            @"delay": @0}];
    }
    if (afSesameOn640() && !afExtClaimRanToday640(@"sesame") && !afClaimRetryWait637(@"sesame")) {
        [mods addObject:@{@"mid": @"sesame", @"app": @"zmmemberop", @"delay": @8}];
    }
    if (!mods.count) return;

    __weak id weakWV = webView;
    for (NSDictionary *pair in mods) {
        NSString *mid = pair[@"mid"], *app = pair[@"app"];
        NSTimeInterval delay = [pair[@"delay"] doubleValue];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            id wv = weakWV;
            if (!wv || ![wv respondsToSelector:evalSel]) return;
            NSString *js = AFDonateScript61(mid, uid, app);
            if (!js.length) return;
            @try {
                ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(wv, evalSel, js, nil);
            } @catch (NSException *e) {}
            @try {
                NSString *clr = [NSString stringWithFormat:@"(function(){try{localStorage.removeItem('__afextActions_%@');delete window.__afextActions_%@;}catch(e){}})()", mid, mid];
                ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(wv, evalSel, clr, nil);
            } @catch (NSException *e) {}
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(14.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                NSString *readJs = [NSString stringWithFormat:@"(function(){try{return localStorage.getItem('__afextActions_%@')||window.__afextActions_%@||'NONE';}catch(e){return 'ERR';}})()", mid, mid];
                @try {
                    ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(wv, evalSel, readJs, ^(id result, NSError *error) {
                        NSString *raw = (error || !result) ? @"NONE" : [NSString stringWithFormat:@"%@", result];
                        NSString *memo = @""; NSString *got = @""; NSInteger claim = 0; BOOL stopped = NO, finished = NO;
                        if ([raw hasPrefix:@"{"]) {
                            NSDictionary *jo = [NSJSONSerialization JSONObjectWithData:[raw dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
                            if ([jo isKindOfClass:NSDictionary.class]) { claim = [jo[@"claim"] integerValue]; memo = jo[@"memo"] ?: @""; got = jo[@"got"] ?: @""; stopped = [jo[@"stop"] integerValue] > 0; finished = [jo[@"fin"] integerValue] > 0; }
                        }
                        if (got.length > 90) got = [[got substringToIndex:90] stringByAppendingString:@"…"];
                        NSString *detail = got.length ? got : (memo.length ? memo : @"无明细");
                        // v6.5.96/100：终态驱动——fin:1 才算真跑完；无 fin 为中途退出，不写当日锁、按连续次数记补跑冷却。
                        NSString *tail100 = @"";
                        if (stopped) { afClaimNoteRetry637(mid); tail100 = @"（限流中断·20分钟后补跑）"; }
                        else if (finished) { if (claim > 0) afExtClaimMarkDone640(mid); else afClaimNoteEmpty642(mid); }
                        else tail100 = afClaimNoteIncomplete696(mid);
                        [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"%@·%@ · 领奖%ld · %@%@", afExtLabel640(mid), mid, (long)claim, detail, tail100]];
                    });
                } @catch (NSException *e) {}
            });
        });
    }
    [[AntForestManager sharedInstance] recordStage:@"蚂蚁保障/芝麻会员 · 已串行注入自闭环脚本（0/8秒错峰，前端发包）"];
}

// ===== v6.5.24 会员签到（正式移植，对照 Sesame-Lovesky 上游判据）=====
// 上游核对 + v6.5.23 真机验证确认：查询与签到是同一个 RPC（queryMemberSigninCalendar），靠 autoSignIn 区分；
//   成功判据 = resData.resultCode==SUCCESS && resData.autoSignInSuccess==true（iOS 回包数据在 resData 层）。
// v6.5.25 判据修正：当天已签到时服务端返回 rc=SUCCESS 但 autoSignInSuccess 字段为空（幂等），
//   旧判据误判为「失败」导致每 5 分钟反复发包。新判据：rc=SUCCESS 即视为今日签到已处理并写当日去重停止当天重试；
//   fresh=1（autoSignInSuccess=true）为本次新签，fresh=0 为今日已签（服务端幂等）；只有 rc≠SUCCESS 或有 err 才算真失败留待下轮。
// 只发「签到」一个写操作：不领奖、不下单、不消耗芝麻粒、不发 alchemy/exchange 等下单类 RPC。
// 风控：独立开关(默认关) + 三件套门禁 + 软风控冷却 + UID/北京日去重（今日已处理即写标记，真失败留待下轮）。
// ===== v6.9.46: 会员领取日志（本地持久化，按账号隔离，最多 120 条；主日志滚动不会挤掉）=====
static NSString *const kAFMemberClaimLogKey6946 = @"afMemberClaimLog6946";
static void afMemberClaimLogAppend6946(NSString *line) {
    if (!line.length) return;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *key = afPortStatsScopedKey(kAFMemberClaimLogKey6946);
    NSMutableArray<NSString *> *arr = [[d arrayForKey:key] mutableCopy];
    if (!arr) arr = [NSMutableArray array];
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    fmt.dateFormat = @"MM-dd HH:mm:ss";
    NSString *stamp = [fmt stringFromDate:[NSDate date]];
    [arr insertObject:[NSString stringWithFormat:@"%@ %@", stamp, line] atIndex:0];
    if (arr.count > 120) [arr removeObjectsInRange:NSMakeRange(120, arr.count - 120)];
    [d setObject:arr forKey:key];
    [d synchronize];
}
static NSArray<NSString *> *afMemberClaimLogRead6946(void) {
    id arr = [NSUserDefaults.standardUserDefaults arrayForKey:afPortStatsScopedKey(kAFMemberClaimLogKey6946)];
    return [arr isKindOfClass:NSArray.class] ? (NSArray<NSString *> *)arr : @[];
}
static void afMemberClaimLogClear6946(void) {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:afPortStatsScopedKey(kAFMemberClaimLogKey6946)];
    [NSUserDefaults.standardUserDefaults synchronize];
}

static BOOL afMemberSignInOn6524(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"afEnableMemberSignIn6524"];
}
// UID + 北京时间日期去重；用 afPortStatsScopedKey 做 UID 隔离（切号不串），日期内联生成避开后置定义函数的顺序问题。
static NSString *afMemberSignInDayKey6524(void) {
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    fmt.dateFormat = @"yyyy-MM-dd";
    NSString *day = [fmt stringFromDate:[NSDate date]];
    return afPortStatsScopedKey([@"afMemberSignInLastDay6524_" stringByAppendingString:day]);
}
static BOOL afMemberSignInRanToday6524(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:afMemberSignInDayKey6524()];
}
static NSString *AFMemberSignInScript6524(void) {
    return @"(function(){try{"
           @"var B=window.AlipayJSBridge,K='__afMemberSignIn6524',out={done:0};"
           @"function save(){try{localStorage.setItem(K,JSON.stringify(out));}catch(e){}}"
           @"save();"
           @"if(!B||!B.call){out.done=1;out.err='NO_BRIDGE';save();return;}"
           @"var S='com.alipay.amic.biz.rpc.signin.h5.queryMemberSigninCalendar';"
           @"var reqS=[{autoSignIn:true,chInfo:'memberHomePage_ch_mytab',invitorUserId:'',sceneCode:'QUERY',sourcePassMap:{innerSource:'',source:'mytab',unid:''}}];"
           @"B.call('rpc',{operationType:S,showError:false,showLoading:false,headers:{},requestData:reqS,appName:'',getResponse:true},"
           @"function(r){try{if(typeof r==='string'){try{r=JSON.parse(r);}catch(e){}}"
           @"var rd=(r&&r.resData&&typeof r.resData==='object')?r.resData:r;"
           @"out.rc=String(rd.resultCode||'');out.autoOk=String(rd.autoSignInSuccess||'');"
           @"out.sumDay=String(rd.signinSumDay||'');out.point=String(rd.signinPoint||'');"
           @"out.fresh=(out.autoOk==='true')?1:0;"  // 1=本次新签；0=今日已签（服务端幂等，autoSignInSuccess 空）
           @"out.ok=(out.rc==='SUCCESS'&&!out.err)?1:0;"  // rc 成功且无脚本异常即视为今日签到已处理
           @"}catch(e){out.err=String(e&&e.message);}"
           @"out.done=1;save();});"
           @"}catch(e){try{localStorage.setItem(K,JSON.stringify({done:1,err:String(e&&e.message)}));}catch(_){}}})()";
}
static void afRunMemberSignIn6524(void) {
    if (!afMemberSignInOn6524()) return; // 独立开关，默认关
    if (![[AntForestManager sharedInstance] afAutomationBaseGateOpen]) return; // 三件套门禁
    if ([[NSUserDefaults standardUserDefaults] doubleForKey:@"afSoftRiskCooldownUntil72"] > [[NSDate date] timeIntervalSince1970]) return; // 软风控冷却
    if (afMemberSignInRanToday6524()) return; // UID+日期去重（成功才写，失败留待下轮）
    id controller = findAnyForestController();
    if (!controller) return;
    id webView = findWebViewInController(controller);
    SEL evalSel = @selector(evaluateJavaScript:completionHandler:);
    if (!webView || ![webView respondsToSelector:evalSel]) return;
    NSString *js = AFMemberSignInScript6524();
    @try {
        ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(webView, evalSel, js, nil);
    } @catch (NSException *e) {}
    __weak id weakWV = webView;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        id wv = weakWV;
        if (!wv || ![wv respondsToSelector:evalSel]) return;
        NSString *readJs = @"(function(){try{return localStorage.getItem('__afMemberSignIn6524')||'NONE';}catch(e){return 'ERR';}})()";
        @try {
            ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(wv, evalSel, readJs, ^(id result, NSError *error) {
                NSString *raw = (error || !result) ? @"NONE" : [NSString stringWithFormat:@"%@", result];
                NSData *data = [raw dataUsingEncoding:NSUTF8StringEncoding];
                NSDictionary *jo = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                if (![jo isKindOfClass:NSDictionary.class] || [jo[@"done"] integerValue] != 1) {
                    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"会员签到 · 回读未完成（raw=%@）", [raw substringToIndex:MIN(raw.length, 60)]]];
                    return; // 未完成不写去重，下轮再试
                }
                BOOL ok = [jo[@"ok"] integerValue] == 1;
                BOOL fresh = [jo[@"fresh"] integerValue] == 1;
                NSString *autoOk = jo[@"autoOk"] ?: @"", *sumDay = jo[@"sumDay"] ?: @"", *point = jo[@"point"] ?: @"";
                if (ok) {
                    [NSUserDefaults.standardUserDefaults setBool:YES forKey:afMemberSignInDayKey6524()]; // 今日已处理（新签或已签幂等）都写去重，停止当天重试
                    if (fresh) {
                        [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"会员签到 · 成功（本次新签，累计签到%@天，本次+%@积分）", sumDay, point]];
                        afMemberClaimLogAppend6946([NSString stringWithFormat:@"会员签到 · 新签成功（累计签到 %@ 天，+%@ 积分）", sumDay, point]);
                    } else {
                        [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"会员签到 · 今日已签到（服务端幂等，autoSignInSuccess空，累计签到%@天），已写去重不再重试", sumDay]];
                        afMemberClaimLogAppend6946([NSString stringWithFormat:@"会员签到 · 今日已签到（累计签到 %@ 天）", sumDay]);
                    }
                } else {
                    NSString *err = jo[@"err"] ?: @"";
                    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"会员签到 · 未成功（rc=%@ autoSignInSuccess=%@%@），下轮再试", jo[@"rc"] ?: @"", autoOk, err.length ? [NSString stringWithFormat:@" · %@", err] : @""]];
                    afMemberClaimLogAppend6946([NSString stringWithFormat:@"会员签到 · 未成功（rc=%@）", jo[@"rc"] ?: @"?"]);
                }
            });
        } @catch (NSException *e) {}
    });
}

// ===== v6.5.27 会员子功能族正式移植（5 项幂等领奖/任务，默认关）=====
// 来源：上游 Sesame-Lovesky antMember 模块只读核对 + v6.5.26 诊断实证（10 条 RPC 全通）。
// 5 项：①会员积分领取(queryPointCert→receivePointByUser) ②芝麻粒一键收取(queryCreditFeedback→collectCreditFeedback)
//   ③福利金签到(signCalendarQuery→signApply) ④芝麻粒任务(queryListV3→joinActivity→taskFeedback→pushActivity,黑名单+回读)
//   ⑤福利金任务(taskQuery→taskTrigger signup/send,黑名单)。成长待办(需真实支付)按用户要求不做。
// 统一风控：每项独立开关(默认关) + 三件套门禁 + 软风控冷却 + UID/北京日去重(今天成功即写标记,失败留待下轮)
//   + 宽容判据(rc=SUCCESS 且无脚本 err 即视为已处理,不因某字段空误报重试) + 首轮错峰 + 300s 周期 timer。
// 任务类(④⑤)额外：服务端拒绝的真实跳转类写本地黑名单永久跳过；上报后回读确认真实进度,不盲目重复。
// 说明：所有 operationType/requestData 与上游逐字核对；只发这 5 项白名单写操作,不发兑换/秒杀/消耗芝麻粒/下单。

// ---- UID+北京日去重通用 key（按功能名隔离，切号不串）----
static NSString *afMemberSubDayKey6527(NSString *feature) {
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    fmt.dateFormat = @"yyyy-MM-dd";
    NSString *day = [fmt stringFromDate:[NSDate date]];
    return afPortStatsScopedKey([NSString stringWithFormat:@"afMemberSub_%@_LastDay6527_%@", feature, day]);
}
static BOOL afMemberSubOn6527(NSString *flag) {
    return [NSUserDefaults.standardUserDefaults boolForKey:flag];
}
static BOOL afMemberSubRanToday6527(NSString *feature) {
    return [NSUserDefaults.standardUserDefaults boolForKey:afMemberSubDayKey6527(feature)];
}

// ---- ①会员积分领取：queryPointCert 拿 certList → 逐条 receivePointByUser（黑名单跳过）----
static NSString *AFMemberPointScript6527(void) {
    return @"(function(){try{"
           @"var B=window.AlipayJSBridge,K='__afMemberPoint6527',out={done:0};"
           @"function save(){try{localStorage.setItem(K,JSON.stringify(out));}catch(e){}}save();"
           @"if(!B||!B.call){out.done=1;out.err='NO_BRIDGE';save();return;}"
           @"var Q='alipay.antmember.biz.rpc.member.h5.queryPointCert';"
           @"var R='alipay.antmember.biz.rpc.member.h5.receivePointByUser';"
           @"var BL=(function(){try{return JSON.parse(localStorage.getItem('__afMemberPointBL6527')||'[]');}catch(e){return [];}})();"
           @"B.call('rpc',{operationType:Q,showError:false,showLoading:false,headers:{},requestData:[{page:1,pageSize:8}],appName:'',getResponse:true},"
           @"function(r){try{if(typeof r==='string'){try{r=JSON.parse(r);}catch(e){}}"
           @"var rd=(r&&r.resData&&typeof r.resData==='object')?r.resData:r;"
           @"out.rc=String(rd.resultCode||'');"
           @"var list=(rd&&rd.certList&&rd.certList.length)?rd.certList:[];"
           @"out.n=list.length;out.got=0;out.pending=0;"
           @"var done=0,idx=0;"
           @"function next(){if(idx>=list.length){out.done=1;save();return;}"
           @"var it=list[idx++];var title=String(it.bizTitle||'');"
           @"if(BL.indexOf(title)>=0){next();return;}"
           @"var id=String(it.id||'');if(!id){next();return;}"
           @"B.call('rpc',{operationType:R,showError:false,showLoading:false,headers:{},requestData:[{certId:id}],appName:'',getResponse:true},"
           @"function(r2){try{if(typeof r2==='string'){try{r2=JSON.parse(r2);}catch(e){}}"
           @"var d2=(r2&&r2.resData&&typeof r2.resData==='object')?r2.resData:r2;"
           @"if(String(d2.resultCode||'')==='SUCCESS'){out.got++;}else{out.pending++;BL.push(title);}"
           @"}catch(e){out.pending++;}"
           @"try{localStorage.setItem('__afMemberPointBL6527',JSON.stringify(BL));}catch(e){}"
           @"save();next();});}"
           @"if(list.length===0){out.done=1;save();}else{next();}"
           @"}catch(e){out.err=String(e&&e.message);out.done=1;save();}});"
           @"}catch(e){try{localStorage.setItem(K,JSON.stringify({done:1,err:String(e&&e.message)}));}catch(_){}}})()";
}

// ---- ②芝麻粒一键收取：queryCreditFeedback 有 UNCLAIMED → collectCreditFeedback(collectAll) ----
static NSString *AFMemberCreditScript6527(void) {
    return @"(function(){try{"
           @"var B=window.AlipayJSBridge,K='__afMemberCredit6527',out={done:0};"
           @"function save(){try{localStorage.setItem(K,JSON.stringify(out));}catch(e){}}save();"
           @"if(!B||!B.call){out.done=1;out.err='NO_BRIDGE';save();return;}"
           @"var Q='com.antgroup.zmxy.zmcustprod.biz.rpc.home.creditaccumulate.api.CreditAccumulateRpcManager.queryCreditFeedback';"
           @"var C='com.antgroup.zmxy.zmcustprod.biz.rpc.home.creditaccumulate.api.CreditAccumulateRpcManager.collectCreditFeedback';"
           @"B.call('rpc',{operationType:Q,showError:false,showLoading:false,headers:{},requestData:[{queryPotential:false,size:20,status:'UNCLAIMED'}],appName:'',getResponse:true},"
           @"function(r){try{if(typeof r==='string'){try{r=JSON.parse(r);}catch(e){}}"
           @"var rd=(r&&r.resData&&typeof r.resData==='object')?r.resData:r;"
           @"out.rc=String(rd.resultCode||'');"
           @"var list=(rd&&rd.creditFeedbackVOS&&rd.creditFeedbackVOS.length)?rd.creditFeedbackVOS:[];"
           @"out.n=list.length;"
           @"if(list.length===0){out.done=1;out.rc=out.rc||'SUCCESS';save();return;}"
           @"B.call('rpc',{operationType:C,showError:false,showLoading:false,headers:{},requestData:[{collectAll:true,status:'UNCLAIMED'}],appName:'',getResponse:true},"
           @"function(r2){try{if(typeof r2==='string'){try{r2=JSON.parse(r2);}catch(e){}}"
           @"var d2=(r2&&r2.resData&&typeof r2.resData==='object')?r2.resData:r2;"
           @"out.rc2=String(d2.resultCode||'');out.ok=(out.rc2==='SUCCESS')?1:0;"
           @"}catch(e){out.err=String(e&&e.message);}"
           @"out.done=1;save();});"
           @"}catch(e){out.err=String(e&&e.message);out.done=1;save();}});"
           @"}catch(e){try{localStorage.setItem(K,JSON.stringify({done:1,err:String(e&&e.message)}));}catch(_){}}})()";
}

// ---- ③福利金签到：signCalendarQuery 查 signApplyDone → 未签则 signApply ----
static NSString *AFMemberWelfareSignScript6527(void) {
    return @"(function(){try{"
           @"var B=window.AlipayJSBridge,K='__afMemberWelfareSign6527',out={done:0};"
           @"function save(){try{localStorage.setItem(K,JSON.stringify(out));}catch(e){}}save();"
           @"if(!B||!B.call){out.done=1;out.err='NO_BRIDGE';save();return;}"
           @"var O='com.alipay.loanpromoweb.member.play.signinPlay';"
           @"B.call('rpc',{operationType:O,showError:false,showLoading:false,headers:{},requestData:[{channel:'miniApp',needMultiple:false,operation:'signCalendarQuery',playId:'PLAY100177545',size:7}],appName:'',getResponse:true},"
           @"function(r){try{if(typeof r==='string'){try{r=JSON.parse(r);}catch(e){}}"
           @"var rd=(r&&r.resData&&typeof r.resData==='object')?r.resData:r;"
           @"out.rc=String(rd.resultCode||'');"
           @"var info=(rd&&rd.result&&rd.result.todaySignInfo)?rd.result.todaySignInfo:null;"
           @"if(!info){out.done=1;save();return;}"
           @"if(info.signApplyDone){out.already=1;out.ok=1;out.done=1;save();return;}"
           @"B.call('rpc',{operationType:O,showError:false,showLoading:false,headers:{},requestData:[{channel:'miniApp',needMultiple:false,operation:'signApply',playId:'PLAY100177545'}],appName:'',getResponse:true},"
           @"function(r2){try{if(typeof r2==='string'){try{r2=JSON.parse(r2);}catch(e){}}"
           @"var d2=(r2&&r2.resData&&typeof r2.resData==='object')?r2.resData:r2;"
           @"out.rc2=String(d2.resultCode||'');"
           @"var i2=(d2&&d2.result&&d2.result.todaySignInfo)?d2.result.todaySignInfo:null;"
           @"out.ok=((out.rc2==='SUCCESS'||String(d2.success||'')==='true')&&(!i2||i2.signApplyDone))?1:0;"  // 网商容器回包 success:true 无 resultCode，兼容两种
           @"}catch(e){out.err=String(e&&e.message);}"
           @"out.done=1;save();});"
           @"}catch(e){out.err=String(e&&e.message);out.done=1;save();}});"
           @"}catch(e){try{localStorage.setItem(K,JSON.stringify({done:1,err:String(e&&e.message)}));}catch(_){}}})()";
}

// ---- ④芝麻粒任务：queryListV3 → joinActivity → taskFeedback → pushActivity（黑名单+逐条容错）----
// 只处理服务端明确可自动完成的（跳过 finishFlag/已完成/黑名单）；ILLEGAL_ARGUMENT 永久拉黑，避免每轮刷真实跳转类。
static NSString *AFMemberSesameTaskScript6527(void) {
    return @"(function(){try{"
           @"var B=window.AlipayJSBridge,K='__afMemberSesameTask6527',out={done:0};"
           @"function save(){try{localStorage.setItem(K,JSON.stringify(out));}catch(e){}}save();"
           @"if(!B||!B.call){out.done=1;out.err='NO_BRIDGE';save();return;}"
           @"var Q='com.antgroup.zmxy.zmmemberop.biz.rpc.creditaccumulate.CreditAccumulateStrategyRpcManager.queryListV3';"
           @"var J='com.antgroup.zmxy.zmmemberop.biz.rpc.promise.PromiseRpcManager.joinActivity';"
           @"var F='com.antgroup.zmxy.zmmemberop.biz.rpc.creditaccumulate.CreditAccumulateStrategyRpcManager.taskFeedback';"
           @"var P='com.antgroup.zmxy.zmmemberop.biz.rpc.promise.PromiseRpcManager.pushActivity';"
           @"var BL=(function(){try{return JSON.parse(localStorage.getItem('__afMemberSesameTaskBL6527')||'[]');}catch(e){return [];}})();"
           @"B.call('rpc',{operationType:Q,showError:false,showLoading:false,headers:{},requestData:[{chInfo:'ch_zhimahome__chsub_zml_doudi',deliverStatus:'',deliveryTemplateId:'',sceneCode:'DAILY_MUST_DO_CARD',searchAddToHomeTask:true,searchGuidePopFlag:true,searchShareAssistTask:true,searchSubscribeTask:true,version:'new'}],appName:'',getResponse:true},"
           @"function(r){try{if(typeof r==='string'){try{r=JSON.parse(r);}catch(e){}}"
           @"var rd=(r&&r.resData&&typeof r.resData==='object')?r.resData:r;"
           @"out.rc=String(rd.resultCode||'');"
           @"var list=(rd&&rd.data&&rd.data.toCompleteVOS&&rd.data.toCompleteVOS.length)?rd.data.toCompleteVOS:[];"
           @"out.n=list.length;out.got=0;out.pending=0;"
           @"var idx=0;"
           @"function next(){if(idx>=list.length){out.done=1;save();return;}"
           @"var it=list[idx++];var title=String(it.title||'未知任务');"
           @"if(it.finishFlag||String(it.actionText||'')==='已完成'||BL.indexOf(title)>=0||!it.templateId){next();return;}"
           @"var tid=String(it.templateId);"
           @"B.call('rpc',{operationType:J,showError:false,showLoading:false,headers:{},requestData:[{chInfo:'seasameList',joinFromOuter:false,sceneCode:'zml',templateId:tid}],appName:'',getResponse:true},"
           @"function(j){try{if(typeof j==='string'){try{j=JSON.parse(j);}catch(e){}}"
           @"var jd=(j&&j.resData&&typeof j.resData==='object')?j.resData:j;"
           @"var jcode=String(jd.resultCode||'');"
           @"var rec='';if(jd.data&&jd.data.recordId){rec=String(jd.data.recordId);}"
           @"if(!rec&&jcode==='PROMISE_HAS_PROCESSING_TEMPLATE'){next();return;}"
           @"if(!rec){out.pending++;next();return;}"
           @"B.call('rpc',{operationType:F,showError:false,showLoading:false,headers:{},requestData:[{actionType:'TO_COMPLETE',bizType:'LIFE_RECORD',sceneCode:'zml',templateId:tid,version:'new'}],appName:'',getResponse:true},"
           @"function(fb){try{if(typeof fb==='string'){try{fb=JSON.parse(fb);}catch(e){}}"
           @"var fd=(fb&&fb.resData&&typeof fb.resData==='object')?fb.resData:fb;"
           @"if(String(fd.resultCode||'')!=='SUCCESS'){out.pending++;next();return;}"
           @"B.call('rpc',{operationType:P,showError:false,showLoading:false,headers:{},requestData:[{recordId:rec}],appName:'',getResponse:true},"
           @"function(pu){try{if(typeof pu==='string'){try{pu=JSON.parse(pu);}catch(e){}}"
           @"var pd=(pu&&pu.resData&&typeof pu.resData==='object')?pu.resData:pu;"
           @"var pcode=String(pd.resultCode||'');"
           @"if(pcode==='ILLEGAL_ARGUMENT'){BL.push(title);out.pending++;}"
           @"else if(String(pd.success||'')==='true'||pcode==='SUCCESS'){out.got++;}"
           @"else{out.pending++;}"
           @"}catch(e){out.pending++;}"
           @"try{localStorage.setItem('__afMemberSesameTaskBL6527',JSON.stringify(BL));}catch(e){}"
           @"save();next();});"
           @"}catch(e){out.pending++;save();next();}});"
           @"}catch(e){out.pending++;save();next();}});}"
           @"if(list.length===0){out.done=1;save();}else{next();}"
           @"}catch(e){out.err=String(e&&e.message);out.done=1;save();}});"
           @"}catch(e){try{localStorage.setItem(K,JSON.stringify({done:1,err:String(e&&e.message)}));}catch(_){}}})()";
}

// ---- ⑤福利金任务：taskQuery → 逐条 taskTrigger(signup 若未报名 / send 领奖)（黑名单）----
static NSString *AFMemberWelfareTaskScript6527(void) {
    return @"(function(){try{"
           @"var B=window.AlipayJSBridge,K='__afMemberWelfareTask6527',out={done:0};"
           @"function save(){try{localStorage.setItem(K,JSON.stringify(out));}catch(e){}}save();"
           @"if(!B||!B.call){out.done=1;out.err='NO_BRIDGE';save();return;}"
           @"var Q='com.alipay.loanpromoweb.promo.task.taskQuery';"
           @"var T='com.alipay.loanpromoweb.promo.task.taskTrigger';"
           @"var BL=(function(){try{return JSON.parse(localStorage.getItem('__afMemberWelfareTaskBL6527')||'[]');}catch(e){return [];}})();"
           @"function morph(it){try{var ep=it.taskExtProps||{};return JSON.parse(ep.TASK_MORPHO_DETAIL||'{}');}catch(e){return {};}}"
           @"function fire(tid,stage,cb){B.call('rpc',{operationType:T,showError:false,showLoading:false,headers:{},requestData:[{appletId:tid,stageCode:stage,taskCenId:'AP1269301'}],appName:'',getResponse:true},cb);}"
           @"B.call('rpc',{operationType:Q,showError:false,showLoading:false,headers:{},requestData:[{appletId:'AP1269301',completedBottom:true}],appName:'',getResponse:true},"
           @"function(r){try{if(typeof r==='string'){try{r=JSON.parse(r);}catch(e){}}"
           @"var rd=(r&&r.resData&&typeof r.resData==='object')?r.resData:r;"
           @"out.rc=String(rd.resultCode||'');"
           @"var list=(rd&&rd.result&&rd.result.taskDetailList&&rd.result.taskDetailList.length)?rd.result.taskDetailList:[];"
           @"out.n=list.length;out.got=0;out.pending=0;"
           @"var idx=0;"
           @"function checkOrder(d2){var res=d2&&d2.result?d2.result:{};var order=res.campOrder||{};var st=String(order.status||'');return (st&&st.toUpperCase()!=='SUCCESS')?0:1;}"
           @"function next(){if(idx>=list.length){out.done=1;out.ok=(String(rd.success||'')==='true'||out.rc==='SUCCESS'||out.got>0||out.n===0)?1:0;save();return;}"  // 网商容器 success:true 无 resultCode，兼容判成功
           @"var it=list[idx++];var detail=morph(it);var title=String(detail.title||'');var tid=String(it.taskId||'');"
           @"if(!tid||!title||String(it.taskProcessStatus||'').toUpperCase()==='RECEIVE_SUCCESS'||BL.indexOf(title)>=0){next();return;}"
           @"var needSign=(String(it.taskProcessStatus||'').toUpperCase()==='NONE_SIGNUP');"
           @"function doSend(){fire(tid,'send',function(r2){try{if(typeof r2==='string'){try{r2=JSON.parse(r2);}catch(e){}}"
           @"var d2=(r2&&r2.resData&&typeof r2.resData==='object')?r2.resData:r2;"
           @"if(String(d2.success||'')==='true'&&checkOrder(d2)){out.got++;}else{out.pending++;BL.push(title);}"
           @"}catch(e){out.pending++;}"
           @"try{localStorage.setItem('__afMemberWelfareTaskBL6527',JSON.stringify(BL));}catch(e){}"
           @"save();next();});}"
           @"if(needSign){fire(tid,'signup',function(r1){try{if(typeof r1==='string'){try{r1=JSON.parse(r1);}catch(e){}}"
           @"var d1=(r1&&r1.resData&&typeof r1.resData==='object')?r1.resData:r1;"
           @"if(String(d1.success||'')!=='true'||!checkOrder(d1)){out.pending++;BL.push(title);save();next();return;}"
           @"}catch(e){out.pending++;save();next();return;}doSend();});}else{doSend();}}"
           @"if(list.length===0){out.done=1;out.ok=(String(rd.success||'')==='true'||out.rc==='SUCCESS')?1:0;save();}else{next();}"
           @"}catch(e){out.err=String(e&&e.message);out.done=1;save();}});"
           @"}catch(e){try{localStorage.setItem(K,JSON.stringify({done:1,err:String(e&&e.message)}));}catch(_){}}})()";
}

// ---- 通用注入+回读执行器：注入脚本 → 延时回读 localStorage → 记日志 → 成功写当日去重 ----
static void afRunMemberSubTask6527(NSString *feature, NSString *flag, NSString *logName,
                                   NSString *script, NSString *key, NSString *logPrefix) {
    if (!afMemberSubOn6527(flag)) return; // 独立开关，默认关
    if (![[AntForestManager sharedInstance] afAutomationBaseGateOpen]) return; // 三件套门禁
    if ([[NSUserDefaults standardUserDefaults] doubleForKey:@"afSoftRiskCooldownUntil72"] > [[NSDate date] timeIntervalSince1970]) return; // 软风控冷却
    if (afMemberSubRanToday6527(feature)) return; // UID+日期去重
    id controller = findAnyForestController();
    if (!controller) return;
    id webView = findWebViewInController(controller);
    SEL evalSel = @selector(evaluateJavaScript:completionHandler:);
    if (!webView || ![webView respondsToSelector:evalSel]) return;
    @try {
        ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(webView, evalSel, script, nil);
    } @catch (NSException *e) {}
    __weak id weakWV = webView;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(9.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        id wv = weakWV;
        if (!wv || ![wv respondsToSelector:evalSel]) return;
        NSString *readJs = [NSString stringWithFormat:@"(function(){try{return localStorage.getItem('%@')||'NONE';}catch(e){return 'ERR';}})()", key];
        @try {
            ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(wv, evalSel, readJs, ^(id result, NSError *error) {
                NSString *raw = (error || !result) ? @"NONE" : [NSString stringWithFormat:@"%@", result];
                NSData *data = [raw dataUsingEncoding:NSUTF8StringEncoding];
                NSDictionary *jo = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                if (![jo isKindOfClass:NSDictionary.class] || [jo[@"done"] integerValue] != 1) {
                    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"%@ · 回读未完成（raw=%@）", logPrefix, [raw substringToIndex:MIN(raw.length, 60)]]];
                    return; // 未完成不写去重，下轮再试
                }
                NSString *err = jo[@"err"] ?: @"";
                BOOL ok = ([jo[@"ok"] integerValue] == 1) || (!err.length && ([[jo[@"rc"] description] isEqualToString:@"SUCCESS"] || [[jo[@"rc2"] description] isEqualToString:@"SUCCESS"]));
                if (ok) {
                    [NSUserDefaults.standardUserDefaults setBool:YES forKey:afMemberSubDayKey6527(feature)]; // 今日已处理，停止当天重试
                    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"%@ · 成功%@%@", logPrefix,
                        ([jo[@"got"] integerValue] > 0) ? [NSString stringWithFormat:@"（处理%ld项", (long)[jo[@"got"] integerValue]] : @"（今日已处理/无待办",
                        ([jo[@"pending"] integerValue] > 0) ? [NSString stringWithFormat:@"，%ld项未完成已跳过）", (long)[jo[@"pending"] integerValue]] : @"）"]];
                    afMemberClaimLogAppend6946([NSString stringWithFormat:@"%@ · 成功%@%@", logPrefix,
                        ([jo[@"got"] integerValue] > 0) ? [NSString stringWithFormat:@"（处理 %ld 项", (long)[jo[@"got"] integerValue]] : @"（今日已处理/无待办",
                        ([jo[@"pending"] integerValue] > 0) ? [NSString stringWithFormat:@"，%ld 项未完成已跳过）", (long)[jo[@"pending"] integerValue]] : @"）"]);
                } else {
                    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"%@ · 未成功（rc=%@%@），下轮再试", logPrefix, jo[@"rc"] ?: @"", err.length ? [NSString stringWithFormat:@" · %@", err] : @""]];
                    afMemberClaimLogAppend6946([NSString stringWithFormat:@"%@ · 未成功（rc=%@）", logPrefix, jo[@"rc"] ?: @"?"]);
                }
            });
        } @catch (NSException *e) {}
    });
}
// 各功能入口（供 timer 调用）
static void afRunMemberPoint6527(void)       { afRunMemberSubTask6527(@"Point",       @"afEnableMemberPoint6527",       @"会员积分领取", AFMemberPointScript6527(),       @"__afMemberPoint6527",       @"会员积分领取"); }
static void afRunMemberCredit6527(void)      { afRunMemberSubTask6527(@"Credit",      @"afEnableMemberCredit6527",      @"芝麻粒一键收取", AFMemberCreditScript6527(),      @"__afMemberCredit6527",      @"芝麻粒一键收取"); }
static void afRunMemberWelfareSign6527(void) { afRunMemberSubTask6527(@"WelfareSign", @"afEnableMemberWelfareSign6527", @"福利金签到",   AFMemberWelfareSignScript6527(), @"__afMemberWelfareSign6527", @"福利金签到"); }
static void afRunMemberSesameTask6527(void)  { afRunMemberSubTask6527(@"SesameTask",  @"afEnableMemberSesameTask6527",  @"芝麻粒任务",   AFMemberSesameTaskScript6527(),  @"__afMemberSesameTask6527",  @"芝麻粒任务"); }
static void afRunMemberWelfareTask6527(void) { afRunMemberSubTask6527(@"WelfareTask", @"afEnableMemberWelfareTask6527", @"福利金任务",   AFMemberWelfareTaskScript6527(),  @"__afMemberWelfareTask6527",  @"福利金任务"); }

// 找森林首页 webView（知遥版现成工具），注入自闭环脚本；回包由 JS 写 localStorage，这里只读进度记日志。
// v6.5.58：按 mid 独立判断「今日已完成 / 失败冷却中」，只注入待跑子项；
//   注入前不写任何当天标记，14 秒回读确认成功才写对应子项的完成标记，失败记 30 分钟冷却。
// v6.9.12: onlyMid 非空时为看板长按单独补跑——只跑该子项并跳过当日成功/失败冷却，
//   三件套门禁与软降温照旧，不改任何发包判据与去重口径。
static void afRunDonate61Forced(NSString *onlyMid);
static void afRunDonate61(void) { afRunDonate61Forced(nil); }
static void afRunDonate61Forced(NSString *onlyMid) {
    if (![[AntForestManager sharedInstance] afAutomationBaseGateOpen]) return; // v6.5.8 P1：三件套门禁单一出口（全局+总闸+静默）
    if (!afDonateOn61()) return;
    // 联动阶段1软降温：读同一个 key，限流期不注入（避免跨文件 static 依赖）
    if ([[NSUserDefaults standardUserDefaults] doubleForKey:@"afSoftRiskCooldownUntil72"] > [[NSDate date] timeIntervalSince1970]) return;
    id controller = findAnyForestController();
    if (!controller) return;
    id webView = findWebViewInController(controller);
    SEL evalSel = @selector(evaluateJavaScript:completionHandler:);
    if (!webView || ![webView respondsToSelector:evalSel]) return;

    NSString *uid = [AntForestManager sharedInstance].myUserId ?: @"";
    if (!uid.length) uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"";

    NSArray *mods = @[@[@"eggsdonate", @"antfarm"], @[@"walkdonate", @"antsports"]];
    NSMutableArray *todo = [NSMutableArray array];
    for (NSArray *pair in mods) {
        NSString *mid = pair[0];
        if (onlyMid.length) {
            if (![mid isEqualToString:onlyMid]) continue;
        } else {
            if (afDonateDoneToday658(mid)) continue;  // 该子项今日已确认成功
            if (afDonateRetryWait658(mid)) continue;  // 该子项失败冷却中
        }
        [todo addObject:pair];
    }
    if (!todo.count) return;

    for (NSArray *pair in todo) {
        NSString *mid = pair[0], *app = pair[1];
        NSString *js = AFDonateScript61(mid, uid, app);
        if (!js.length) continue;
        @try {
            ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(webView, evalSel, js, nil);
        } @catch (NSException *e) {}
        // 注入前清掉上一轮进度残留（localStorage + window），避免旧结果污染本轮日志
        @try {
            NSString *clr = [NSString stringWithFormat:@"(function(){try{localStorage.removeItem('__afextActions_%@');delete window.__afextActions_%@;}catch(e){}})()", mid, mid];
            ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(webView, evalSel, clr, nil);
        } @catch (NSException *e) {}
    }
    NSMutableArray *labels = [NSMutableArray array];
    for (NSArray *pair in todo) [labels addObject:[pair[0] isEqualToString:@"eggsdonate"] ? @"捐蛋" : @"捐步"];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"公益捐赠 · 已注入%@脚本（前端自闭环发包，约12秒后回读）", [labels componentsJoinedByString:@"/"]]];

    __weak id weakWV = webView;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(14.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        id wv = weakWV;
        if (!wv || ![wv respondsToSelector:evalSel]) return;
        for (NSArray *pair in todo) {
            NSString *mid = pair[0];
            NSString *label = [mid isEqualToString:@"eggsdonate"] ? @"捐蛋" : @"捐步";
            NSString *rk = [NSString stringWithFormat:@"__afextActions_%@", mid];
            NSString *readJs = [NSString stringWithFormat:@"(function(){try{return localStorage.getItem('%@')||window.%@||'NONE';}catch(e){return 'ERR';}})()", rk, rk];
            @try {
                ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(wv, evalSel, readJs, ^(id result, NSError *error) {
                    NSString *raw = (error || !result) ? @"NONE" : [NSString stringWithFormat:@"%@", result];
                    NSString *memo = @"";
                    NSInteger claim = 0;
                    BOOL parsed = NO;
                    if ([raw hasPrefix:@"{"]) {
                        NSDictionary *jo = [NSJSONSerialization JSONObjectWithData:[raw dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
                        if ([jo isKindOfClass:NSDictionary.class]) {
                            parsed = YES;
                            claim = [jo[@"claim"] integerValue];
                            memo = jo[@"memo"] ?: @"";
                        }
                    } else {
                        memo = @"页面上下文不可用（未进入对应 H5 容器），本轮跳过";
                    }
                    BOOL ok = parsed && afDonateReadSuccess658(mid, memo, claim);
                    if (ok) afDonateMarkDone658(mid);
                    else afDonateNoteRetry658(mid);
                    // v6.5.59: JS 的 done() 会用空 MEMO 覆盖成功回调写入的 memo，导致成功日志只剩「无明细」，
                    //   看板 afDailyFullPhrases6543 的 #full 判据（「捐蛋成功·已核实」/「捐步成功」）匹配不到、
                    //   捐步明明成功却显示「待跑」。成功时此处统一输出与 #full 判据对齐的明确成功短语；
                    //   纯展示日志文案，不改任何成功判据、发包判据与风控。
                    NSString *successPhrase = [mid isEqualToString:@"eggsdonate"] ? @"捐蛋成功·已核实" : @"捐步成功";
                    NSString *detail = ok ? successPhrase : (memo.length ? memo : @"无明细");
                    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"公益捐赠 · %@：领奖%ld · %@%@", label, (long)claim, detail, ok ? @"" : @" · 30分钟后重试"]];
                });
            } @catch (NSException *e) {}
        }
    });
}



// ========== v6.0.3 移植模块：小鸡睡觉 + 好友能量榜 ==========
@interface AntForestFriendRankPanel61 : UIViewController <UITableViewDataSource, UITableViewDelegate>
// v6.1.2: 系统原生分段控件（外观与 5.2 完全一致），切换用原生 valueChanged。
//   要点好几下的真正根因是导航栏大标题"收取排行榜"压在分段控件上拦截点击——已在 present 入口隐藏导航栏解决。
@property (nonatomic, strong) UISegmentedControl *segment;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray *rankRows;
@end

@implementation AntForestFriendRankPanel61

- (void)viewDidLoad {
    [super viewDidLoad];
    // v4.7.35: App 从后台回前台时，面板可能仍开着且 rankRows 缓存了跨天前的数据，自动重载一次。
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(loadRank) name:UIApplicationDidBecomeActiveNotification object:nil];
    // v6.9.17: 昵称反查回包落盘后即时重绘榜单（森友榜随机森友真名补上即可见，不再停留在「好友·uid后4位」）
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(loadRank) name:@"AFRankNamesUpdated6917" object:nil];
    self.view.backgroundColor = [UIColor colorWithRed:0.96 green:0.98 blue:0.96 alpha:1.0];
    // v6.1.2: 移除导航栏大标题“收取排行榜”——它压在分段控件上方拦截点击，是“要点好几下”的真正根因。
    //   旧版效果图（用户确认的样式）本就没有此标题，分段控件直接顶到顶部。
    self.title = nil;

    UIView *grabber = [[UIView alloc] init];
    grabber.backgroundColor = [UIColor systemGray3Color];
    grabber.layer.cornerRadius = 3;
    grabber.translatesAutoresizingMaskIntoConstraints = NO;

    // v6.1.2: 系统原生 UISegmentedControl，外观与 5.2 完全一致（用户已确认样式对了，不动外观）。
    //   切换回到原生 valueChanged（与 5.2 完全一致）——之前“要点好几下”的真凶是大标题遮挡，
    //   不是 UIControl 事件。大标题去除后，原生事件一次点即切，无需落点手势。
    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"好友榜", @"森友榜"]];
    seg.selectedSegmentIndex = 0;
    seg.translatesAutoresizingMaskIntoConstraints = NO;
    self.segment = seg;
    [seg addTarget:self action:@selector(afSwitchRank61:) forControlEvents:UIControlEventValueChanged];

    UILabel *hint = [[UILabel alloc] init];
    hint.text = @"仅展示今日实际收取过能量的好友";
    hint.font = [UIFont systemFontOfSize:12];
    hint.textColor = [UIColor secondaryLabelColor];
    hint.textAlignment = NSTextAlignmentCenter;
    hint.translatesAutoresizingMaskIntoConstraints = NO;

    UITableView *tv = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    tv.dataSource = self;
    tv.delegate = self;
    tv.rowHeight = 54;
    tv.backgroundColor = [UIColor clearColor];
    tv.tableFooterView = [UIView new];
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView = tv;

    [self.view addSubview:grabber];
    [self.view addSubview:seg];
    [self.view addSubview:hint];
    [self.view addSubview:tv];

    [NSLayoutConstraint activateConstraints:@[
        [grabber.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:10],
        [grabber.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [grabber.widthAnchor constraintEqualToConstant:44], [grabber.heightAnchor constraintEqualToConstant:6],
        // v6.1.0: 与 v5.2 原生分段控件一致——左右各留 20pt 拉满，高度交由系统决定（约 32pt）。
        [seg.topAnchor constraintEqualToAnchor:grabber.bottomAnchor constant:16],
        [seg.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [seg.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],
        [hint.topAnchor constraintEqualToAnchor:seg.bottomAnchor constant:10],
        [hint.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [hint.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],
        [tv.topAnchor constraintEqualToAnchor:hint.bottomAnchor constant:10],
        [tv.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:0],
        [tv.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:0],
        [tv.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:0],
    ]];
    [[AntForestManager sharedInstance] ensureFriendProfilesLoaded];
    [self loadRank];
}

// v6.1.2: 原生 valueChanged 切换——与 5.2 完全一致。大标题遮挡去除后，原生事件一次点即切。
//   selectedSegmentIndex 已由系统随点击更新，这里只记日志 + 重读对应榜数据。
- (void)afSwitchRank61:(UISegmentedControl *)sender {
    NSInteger target = sender.selectedSegmentIndex;
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"排行榜：已切换到%@", target == 0 ? @"好友榜" : @"森友榜"]];
    // v6.9.17: 打开/切换榜单即触发既有 queryExistingAccounts 缺名反查（8s 防抖、50个一批、走 safeFlushBridge）；
    //   仅补展示昵称，绝不改分榜判据或发包参数。
    [[AntForestManager sharedInstance] ensureFriendProfilesLoaded];
    [self loadRank];
}

- (void)loadRank {
    // v6.8.9: 打开榜单先做双向幂等归位——按真实支付宝好友名册 + PK 队伍名单把两榜条目归位
    //   （历史误记森友榜的好友归位好友榜，真实随机森友归位森友榜；只点开看也能修复，无一次性标记）。
    [[AntForestManager sharedInstance] afMigratePkRankToFriendRank615];
    // v4.7.35: 打开榜单前先做跨天校验——凌晨跨天后若尚未收取，持久键里仍是昨天的榜单残留。
    //  checkAndResetTodayEnergyIfNeeded 幂等（按 todayCollectedEnergyDate 判跨天），同一天不误清。
    [[AntForestManager sharedInstance] checkAndResetTodayEnergyIfNeeded];
    // v4.8.60: 删除 loadRank 双向归位迁移整段——彻底回退到 v3.2.43 行为:
    //   面板打开时直接读两榜持久键展示, 不再用动态队伍名单反复归位历史能量。
    //   跨天由 checkAndResetTodayEnergyIfNeeded 正常清零, 不依赖迁移。
    // v6.5.1: 榜单按账号隔离，读写同一 scoped key，切号不再串榜。
    NSString *key = afPortStatsScopedKey((self.segment.selectedSegmentIndex == 0) ? @"afFriendCollectRankToday" : @"afPkFriendCollectRankToday");
    NSDictionary *raw = [[NSUserDefaults standardUserDefaults] dictionaryForKey:key] ?: @{};
    NSMutableArray *rows = [NSMutableArray array];
    [raw enumerateKeysAndObjectsUsingBlock:^(id uid, id obj, BOOL *stop) {
        if (![obj isKindOfClass:NSDictionary.class]) return;
        // v4.8.60: 删除森友榜显示剔除——彻底回退到 v3.2.43: 记账时进哪个榜就显示在哪,
        //   面板只读对应键, 不再二次过滤。
        NSInteger grams = [obj[@"e"] integerValue];
        if (grams <= 0) return;
        // v4.7.76: 兜底剔除自己——写入/捕获时 myUserId 未就绪会把本人当好友记入榜单，显示层按 uid 再过滤一次
        NSString *afRankSelfUid76 = AntForestManager.sharedInstance.myUserId ?: ([[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"");
        if ([uid isKindOfClass:NSString.class] && [(NSString *)uid isEqualToString:afRankSelfUid76]) return;
        NSString *name = [obj[@"n"] isKindOfClass:NSString.class] ? obj[@"n"] : @"好友";
        // v3.2.51 + v6.9.18 ①: 「好友」占位与「好友·uid后4位」兜底名都用 uid 实时回查 friendsName 补真名。
        //   v6.9.16 写榜时把兜底名固化进持久字典 n 字段，v6.9.17 反查补到真名后，旧条件只认 @"好友"，
        //   导致早先收的那几条永远刷不出真名；此处仅放宽展示层回查并顺手更正持久 n 字段，
        //   分榜判据/入账/风控/发包参数零改动。
        BOOL afNeedsNameRefresh6918 = [name isEqualToString:@"好友"] ||
            ([name hasPrefix:@"好友·"] && [uid isKindOfClass:NSString.class] &&
             [(NSString *)uid length] > 4 &&
             [name isEqualToString:[NSString stringWithFormat:@"好友·%@", [(NSString *)uid substringFromIndex:((NSString *)uid).length - 4]]]);
        if (afNeedsNameRefresh6918 && [uid isKindOfClass:NSString.class]) {
            id afLiveContact = AntForestManager.sharedInstance.friendsName[uid];
            NSString *afLiveName = nil;
            if ([afLiveContact isKindOfClass:NSString.class]) afLiveName = (NSString *)afLiveContact;
            else afLiveName = [AntForestManager extractNameFromDictionary:afLiveContact];
            if (afLiveName.length && ![afLiveName isEqualToString:@"好友"]) {
                name = afLiveName;
                NSMutableDictionary *afRankEntry6918 = [obj mutableCopy];
                NSMutableDictionary *afRankSnap6918 = [[[NSUserDefaults standardUserDefaults] dictionaryForKey:key] mutableCopy];
                if (afRankEntry6918 && afRankSnap6918) {
                    afRankEntry6918[@"n"] = afLiveName;
                    afRankSnap6918[uid] = afRankEntry6918;
                    [[NSUserDefaults standardUserDefaults] setObject:afRankSnap6918 forKey:key];
                }
            } else if ([(NSString *)uid length] > 4) {
                name = [NSString stringWithFormat:@"好友·%@", [(NSString *)uid substringFromIndex:((NSString *)uid).length - 4]];
            }
        }
        [rows addObject:@{@"n": name, @"e": @(grams)}];
    }];
    [rows sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [b[@"e"] compare:a[@"e"]];
    }];
    self.rankRows = rows;
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.rankRows.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"afFriendRankCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];
    NSDictionary *row = self.rankRows[indexPath.row];
    NSInteger rank = indexPath.row + 1;
    NSString *badge = [NSString stringWithFormat:@"%ld", (long)rank];
    cell.textLabel.text = [NSString stringWithFormat:@"%@  %@", badge, row[@"n"]];
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld g", (long)[row[@"e"] integerValue]];
    cell.detailTextLabel.textColor = [UIColor colorWithRed:0.06 green:0.62 blue:0.32 alpha:1.0];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    NSInteger total = 0;
    for (NSDictionary *r in self.rankRows) total += [r[@"e"] integerValue];
    UILabel *h = [[UILabel alloc] init];

    // v6.1.4 分项对账：读每笔入账时打的来源标签，展示今日能量真实构成。
    //   旧版表头那行"今日赠能/巡护 2843g"读的是一个只写不读的僵尸键——
    //   该键全代码只被读取、从无写入，数字是历史残留的假值，本次已彻底移除。
    NSUserDefaults *afHd61 = NSUserDefaults.standardUserDefaults;
    NSDictionary *bd = [afHd61 dictionaryForKey:afPortStatsScopedKey(@"afTodayEnergyBreakdown61")] ?: @{};
    // v6.5.10：无论是否带 _day 日期戳，都读取分项真实值。
    //   v6.5.9 曾因"缺 _day 就整份当空"导致老数据全部归到"其它"——已废弃该做法。
    //   跨天残留改由写入端日期戳在下次入账时重建，显示端只做"按今日总和调平"，保证每项保留真实占比。
    // v6.5.91: 分项按来源具名展示——除固定 7 个来源外，breakdown 里其余带名称的来源
    //   (如 AFBookRead 用中文 key 写入的「无纸化阅读」) 一律按原名带数值列出，不再笼统归进「其它」。
    //   仅真正无名称的差额才叫「其它」；纯展示改动，不改任何入账口径/Σ分项==今日总和 的调平原则。
    NSArray<NSString *> *afFixedOrder = @[@"rain", @"mole", @"friend", @"species", @"reward", @"animal", @"self"];
    NSDictionary<NSString *, NSString *> *afFixedNames = @{
        @"rain":@"能量雨", @"mole":@"打地鼠", @"friend":@"其它收取",
        @"species":@"神奇物种", @"reward":@"领奖", @"animal":@"保护地巡护", @"self":@"自己"
    };
    NSMutableArray<NSMutableDictionary *> *afBreakdownItems = [NSMutableArray array];
    for (NSString *k in afFixedOrder) {
        NSInteger v = [bd[k] integerValue];
        if (v > 0) [afBreakdownItems addObject:[@{@"name": afFixedNames[k], @"val": @(v)} mutableCopy]];
    }
    // 具名来源（非固定 key、非 _day、值>0）：按 key 升序稳定排列，名称即原 key（如「无纸化阅读」）。
    NSMutableArray<NSString *> *afNamedKeys = [NSMutableArray array];
    for (NSString *k in bd) {
        if (![k isKindOfClass:NSString.class] || [k isEqualToString:@"_day"] || afFixedNames[k]) continue;
        id v651 = bd[k];
        if (![v651 respondsToSelector:@selector(integerValue)] || [v651 integerValue] <= 0) continue;
        [afNamedKeys addObject:k];
    }
    [afNamedKeys sortUsingSelector:@selector(compare:)];
    for (NSString *k in afNamedKeys) {
        [afBreakdownItems addObject:[@{@"name": k, @"val": @([bd[k] integerValue])} mutableCopy]];
    }
    NSInteger todayTotal = [AntForestManager sharedInstance].todayCollectedEnergy;

    // v6.5.10 显示调平：保证分解之和严格等于今日总和，每项都保留真实数值。
    //   today<=0→全归零；Σ分项>today(旧数据残留)→按比例压缩、误差归"其它"；Σ分项<today(未打标签)→差额归"其它"。
    NSInteger sumBreakdown = 0;
    for (NSDictionary *it in afBreakdownItems) sumBreakdown += [it[@"val"] integerValue];
    NSInteger other = 0;
    if (todayTotal <= 0) {
        [afBreakdownItems removeAllObjects];
    } else if (sumBreakdown > todayTotal) {
        double scale6510 = (double)todayTotal / (double)sumBreakdown;
        NSInteger used6510 = 0;
        for (NSMutableDictionary *it in afBreakdownItems) {
            NSInteger v = (NSInteger)([it[@"val"] integerValue] * scale6510);
            it[@"val"] = @(v);
            used6510 += v;
        }
        other = todayTotal - used6510; // 吸收舍入误差
        if (other < 0) other = 0;
    } else {
        other = todayTotal - sumBreakdown;
        if (other < 0) other = 0;
    }

    NSString *afRankName4833 = (self.segment.selectedSegmentIndex == 1) ? @"森友榜" : @"好友榜";
    // v6.5.11：分项一律按需显示(值>0才列出)，不再无条件显示"能量雨0+打地鼠0+好友0"；
    //   v6.5.91：分项名统一按来源具名展示（含 breakdown 中的中文具名来源），不再把「无纸化阅读」等吞进「其它」。
    NSMutableString *line2 = [NSMutableString stringWithFormat:@"今日 %ld g", (long)todayTotal];
    BOOL afHasTerm6511 = NO;
    for (NSDictionary *it in afBreakdownItems) {
        NSInteger v = [it[@"val"] integerValue];
        if (v <= 0) continue;
        [line2 appendFormat:@"%@ %@ %ld", afHasTerm6511 ? @" +" : @" =", it[@"name"], (long)v];
        afHasTerm6511 = YES;
    }
    if (other   > 0) { [line2 appendFormat:@"%@ 其它 %ld", afHasTerm6511 ? @" +" : @" =", (long)other];   afHasTerm6511 = YES; }

    h.numberOfLines = 3;
    h.text = [NSString stringWithFormat:@"  共 %lu 位 · %@合计 %ld g（进榜=收好友能量）\n  %@", (unsigned long)self.rankRows.count, afRankName4833, (long)total, line2];
    h.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
    h.textColor = [UIColor colorWithRed:0.06 green:0.62 blue:0.32 alpha:1.0];
    h.backgroundColor = [UIColor colorWithRed:0.91 green:0.97 blue:0.93 alpha:1.0];
    return h;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return 62;
}

@end

// ===== v6.0.3 小鸡睡觉（端到端验证+3次封顶，移植自 v5.2.3，方法名加 61 后缀避免冲突）=====
// 设计：独立开关默认关；20:00~次日07:59 生效；发包后回读 countDown/hasSleepToday/sleepStatus 才认成功；
//       失败 3 次/天封顶；跳过日志不去重。全部逻辑走庄园 manorBridge，不碰森林首页发包。
static NSString *afSleepDate61(void) {
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    fmt.dateFormat = @"yyyy-MM-dd";
    return [fmt stringFromDate:[NSDate date]];
}
static BOOL afSleepOn61(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"afEnableChickenSleep61"];
}
// 轻量任务决策记账（对齐 v5.2.3 recordTaskDecision 口径，独立 key 不污染知遥版任务历史）
static void afSleepDecision61(NSString *scene, NSString *result, NSString *reason) {
    if (!scene.length) return;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *key = afPortStatsScopedKey([@"afSleepDecision61_" stringByAppendingString:afSleepDate61()]);
    NSMutableArray *arr = [[d arrayForKey:key] mutableCopy] ?: [NSMutableArray array];
    [arr addObject:[NSString stringWithFormat:@"%@ | %@ | %@", scene, result, (reason.length ? reason : @"-")]];
    if (arr.count > 120) [arr removeObjectsInRange:NSMakeRange(0, arr.count - 120)];
    [d setObject:arr forKey:key];
}


@interface AntForestManager (ChickenSleep61)
- (void)afTryChickenSleep61WithRaw:(NSDictionary *)raw bridge:(id)bridge;
- (void)afCacheChickenSleep61:(NSDictionary *)raw;
- (void)afChickenSleepFallback61;
- (void)afHandleSleepVerify61:(NSDictionary *)raw;
- (void)afHandleChickenSleepResult61:(NSDictionary *)raw;
- (void)afChickenSleepTick61;
@end


@implementation AntForestManager (ChickenSleep61)
// v6.5.84: 回退 v6.5.83「必须等 queryLoveCabin 状态回包才判成功」——22:07 真机证明
//   个人小屋直发通道上 rpc_manor_sleepv683_ 回查回包无法到达（v5.1.23~27/v6.5.74 同款老坑），
//   导致「小鸡真睡了却打『7秒未取到服务端状态·暂不判定已睡』」且每 60 秒反复重发。
//   恢复 v6.5.82「发出即记账」稳定口径 + 诚实文案（不谎报已确认、不打误导失败），
//   保留 v6.5.83 的 SLEEPY 真值暂停投喂日志区分（纯只读、不依赖回查、确实有用）。

// v6.9.9: v6.9.5~6.9.8 为定位「20:00 后未入睡」临时加的「小鸡睡觉判定 · <原因>」一次性日志已删净；
//   真机 22:04 补发第 1 次后小鸡已确认入睡，跳过事实仍写入 afSleepDecision61 决策记账与
//   afSleepSkip61_ daily key（导出 detail / 决策看板可见），普通日志不再刷排查项。
static void afSleepSkip61(NSString *why) {
    if (!why.length) why = @"未知";
    NSUserDefaults *d522 = NSUserDefaults.standardUserDefaults;
    NSString *k522 = [NSString stringWithFormat:@"afSleepSkip61_%@_%@", afSleepDate61(), why];
    [d522 setBool:YES forKey:k522];
    afSleepDecision61(@"小鸡睡觉", @"跳过", why);
    // v6.5.35: 跳过原因不再走 recordStage——进森林首页2秒一次的门禁跳过(尤其"全局自动化总开关关闭")
    //   每次都刷普通日志, 用户误以为小鸡睡觉在反复运行。跳过事实仍写入 afSleepDecision61 决策记账
    //   (导出detail/决策看板可见)与 afSleepSkip61_  daily key, 仅不在普通日志刷屏; 发包判据/门禁/时段一律不变。
}

- (void)afTryChickenSleep61WithRaw:(NSDictionary *)raw bridge:(id)bridge {
    // v6.5.84: 保留 v6.0.9/v6.5.82 极简发包判据/门禁/时段/桥选择一律不变，恢复「发出即记账」口径。
    //   22:07 真机证伪 v6.5.83 的回查确认：sleep 包生效、小鸡真睡，但 rpc_manor_sleepv683_ 回查回包
    //   在个人小屋直发通道无法到达，导致「7秒未取到状态·暂不判定已睡」+ 每 60 秒重试刷屏。
    //   本版发出即置当日名额+诚实文案（不谎报已确认、也不打误导失败），一晚只发一次、不重发。
    // v6.4.9: 全局总开关 + 任务总闸两道门禁（与4组领奖timer/12项日常任务同口径）。
    if (![AntForestManager sharedInstance].enableGlobalAutomation) { afSleepSkip61(@"全局自动化总开关关闭"); return; }
    if (![AntForestManager sharedInstance].enableDailyTasks) { afSleepSkip61(@"任务总闸关闭"); return; }
    if (!self.enableAutoManor) { afSleepSkip61(@"蚂蚁庄园开关关闭"); return; }
    if (!afSleepOn61()) { afSleepSkip61(@"小鸡睡觉模块未启用"); return; }
    NSCalendar *cal518 = [NSCalendar currentCalendar];
    NSDateComponents *cc518 = [cal518 components:(NSCalendarUnitHour | NSCalendarUnitMinute) fromDate:[NSDate date]];
    NSInteger hm518 = cc518.hour * 60 + cc518.minute;
    // 睡眠时段 20:00~次日07:59；白天 08:00~19:59 完全不动。
    if (hm518 < 20 * 60 && hm518 >= 8 * 60) { afSleepSkip61(@"白天不睡（20:00~次日07:59）"); return; }
    NSString *day518 = afSleepDate61();
    NSString *dk518 = afPortStatsScopedKey([NSString stringWithFormat:@"afChickenSleep518_%@", day518]);
    NSString *sentKey518 = afPortStatsScopedKey([NSString stringWithFormat:@"afChickenSleep518SentAt_%@", day518]);
    NSString *retryKey518 = afPortStatsScopedKey([NSString stringWithFormat:@"afChickenSleep518Retry_%@", day518]);
    NSUserDefaults *ud518 = NSUserDefaults.standardUserDefaults;
    AntForestManager *mgr518 = [AntForestManager sharedInstance];
    if ([ud518 boolForKey:dk518]) {
        // v6.9.10: 口径改为「20:00 后什么时候进蚂蚁森林就什么时候睡，不必等吃完」——
        //   进食中不再拦截发包/补发；仅当服务端新鲜真值明确已睡(SLEEP/SLEEPING)或明确外出时跳过，
        //   服务端若因进食拒睡，由 15 分钟间隔 + 当日补发<=4 次(首轮1+补发4=5次，防风控)在下次进森林时再试。
        NSTimeInterval lastSent518 = [ud518 doubleForKey:sentKey518];
        if (lastSent518 <= 0) {
            // v6.9.8: 旧版「发出即记账」未写 SentAt，按当日 20:00 兜底计算间隔，避免历史名额永久锁死
            NSCalendar *cal698 = [NSCalendar currentCalendar];
            NSDateComponents *nowC698 = [cal698 components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:[NSDate date]];
            NSDateComponents *twenty698 = [NSDateComponents new];
            twenty698.year = nowC698.year; twenty698.month = nowC698.month; twenty698.day = nowC698.day;
            twenty698.hour = 20; twenty698.minute = 0;
            lastSent518 = [cal698 dateFromComponents:twenty698].timeIntervalSince1970;
        }
        NSInteger retryCnt518 = [ud518 integerForKey:retryKey518];
        NSTimeInterval now518 = [[NSDate date] timeIntervalSince1970];
        NSString *feedSt518 = [mgr518 afManorOwnFeedStatus698];
        // 注意：SLEEPY（困了/可睡，含 SLEEP 子串）并非已睡，不得误判为已入睡；698 返回 SLEEP 仅指已睡
        BOOL reallySleeping518 = [feedSt518 isEqualToString:@"SLEEP"] || [feedSt518 containsString:@"SLEEPING"];
        NSNumber *home518 = [mgr518 afManorOwnChickenAtHome6515];
        BOOL clearlyAway518 = (home518 && !home518.boolValue); // 仅明确外出拦截；无缓存按现状兜底
        BOOL canRetry518 = !reallySleeping518 && !clearlyAway518 &&
                           (now518 - lastSent518 >= 900.0) && retryCnt518 < 4;
        if (canRetry518) {
            [ud518 removeObjectForKey:dk518];
            [ud518 setInteger:(retryCnt518 + 1) forKey:retryKey518];
            [ud518 synchronize];
            [self recordStage:[NSString stringWithFormat:@"小鸡睡觉：距上次发包已 %.0f 分钟（%@），释放当日名额补发第 %ld 次",
                (now518 - lastSent518) / 60.0,
                feedSt518.length ? [NSString stringWithFormat:@"真值 %@" , feedSt518] : @"无新鲜真值按进森林即尝试兜底",
                (long)(retryCnt518 + 1)]];
        } else {
            return;
        }
    }

    // v6.9.10: 进食中也照常发 sleep（不再等空盆），仅已睡真值拦截，避免重复发包
    NSString *preFeedSt518 = [mgr518 afManorOwnFeedStatus698];
    if (preFeedSt518.length && ([preFeedSt518 isEqualToString:@"SLEEP"] || [preFeedSt518 containsString:@"SLEEPING"])) {
        return;
    }

    // v6.5.15: 小鸡确实在家才发睡觉包——读回包缓存的 animalInteractStatus（UID+5分钟时效）。
    //   明确外出(HIRE/STEALING/...) → 跳过本轮、不占当日名额（今晚召回后仍可再试）；
    //   明确 HOME → 照常发；无有效真值 → 按现状兜底发包（不放宽风控、不漏睡）。
    //   纯读缓存，不额外发包：真值来自进庄园本就有的回包。
    NSNumber *home6515 = [[AntForestManager sharedInstance] afManorOwnChickenAtHome6515];
    if (home6515 && !home6515.boolValue) {
        static NSTimeInterval sSleepAwayLogAt6515 = 0;
        NSTimeInterval nowAway6515 = [[NSDate date] timeIntervalSince1970];
        if (nowAway6515 - sSleepAwayLogAt6515 > 300.0) {
            sSleepAwayLogAt6515 = nowAway6515;
            [self recordStage:@"小鸡睡觉：小鸡外出不在家，本轮跳过睡觉发包（回家后再试，不占当日名额）"];
        }
        return;
    }

    // 桥选择: 5.1.22 弱依赖——传入桥 > 庄园桥 > 森林首页桥 > 奖励桥，不判死、不判跨容器。
    PSDJsBridge *b518 = (PSDJsBridge *)bridge;
    if (!b518) b518 = (self.manorBridge ?: self.jsBridge);
    if (!b518) b518 = (PSDJsBridge *)self.rewardTaskBridge;
    if (!b518) { afSleepSkip61(@"无JS Bridge（未进森林/庄园页）"); return; }

    NSDictionary *data518 = [raw[@"resData"] isKindOfClass:NSDictionary.class] ? raw[@"resData"] : (raw ?: @{});
    NSDictionary *sub518 = [data518[@"subFarmVO"] isKindOfClass:NSDictionary.class] ? data518[@"subFarmVO"] : data518;
    NSDictionary *own518 = [data518[@"ownAnimal"] isKindOfClass:NSDictionary.class] ? data518[@"ownAnimal"] : nil;
    NSString *gid518 = [NSString stringWithFormat:@"%@", sub518[@"groupId"] ?: (own518[@"groupId"] ?: (data518[@"groupId"] ?: @""))];
    if ([gid518 isEqualToString:@"(null)"]) gid518 = @"";
    NSString *space518 = [NSString stringWithFormat:@"%@", own518[@"spaceType"] ?: (data518[@"spaceType"] ?: @"")];
    if ([space518 isEqualToString:@"(null)"]) space518 = @"";
    if (!space518.length) space518 = [NSUserDefaults.standardUserDefaults stringForKey:afPortStatsScopedKey(@"afLoveSpace522")] ?: @"";
    if (!gid518.length) gid518 = [NSUserDefaults.standardUserDefaults stringForKey:afPortStatsScopedKey(@"afLoveGroup522")] ?: @"";
    BOOL family518 = (gid518.length > 0) || [space518 isEqualToString:@"ChickFamily"];
    NSString *url518 = self.manorH5Url.length ? self.manorH5Url : [self effectiveUrlForBridge:b518];
    if (!url518.length) url518 = @"https://66666674.h5app.alipay.com/www/index.html";
    NSString *uid518 = self.myUserId.length ? self.myUserId : @"";
    NSString *ts518 = [NSString stringWithFormat:@"%lld", (long long)([[NSDate date] timeIntervalSince1970] * 1000)];

    // 前置 queryLoveCabin（安卓是先查 canSleep 后睡；这里只为缓存家庭信息，不拦截发包）
    NSString *qa518 = [NSString stringWithFormat:@"[{\"handlerName\":\"rpc\",\"data\":{\"operationType\":\"com.alipay.antfarm.queryLoveCabin\",\"showError\":false,\"showLoading\":false,\"requestData\":[{\"requestType\":\"RPC\",\"sceneCode\":\"ANTFARM\",\"source\":\"LOVECABIN\",\"userId\":\"%@\"}],\"getResponse\":true},\"callbackId\":\"rpc_manor_sleepq518_%@.%@\"}]", uid518, ts518, [AntForestManager getNumberRandom:12]];
    afSleepDecision61(@"小鸡睡觉", @"执行", family518 ? @"家庭小屋·queryLoveCabin→sleep" : @"个人小屋·queryLoveCabin→sleep");
    [self recordStage:[NSString stringWithFormat:@"小鸡睡觉：开始（%@，groupId=%@）", (family518 ? @"亲密家庭" : @"个人小屋"), (gid518.length ? gid518 : @"-")]];
    [self safeFlushBridge:b518 message:qa518 url:url518];

    // v6.5.84: 恢复 5.1.22「发出即占当日名额 + 诚实文案」——不谎报已确认、也不打误导失败/未确认。
    //   发包参数/桥/门禁/时段一律不变；仅此一处记账与日志口径回退（详见方法头注释）。
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self2 = weakSelf; if (!self2) return;
        NSString *args518 = family518
            ? [NSString stringWithFormat:@"[{\"groupId\":\"%@\",\"requestType\":\"NORMAL\",\"sceneCode\":\"ANTFARM\",\"source\":\"H5\",\"spaceType\":\"ChickFamily\"}]", gid518]
            : @"[{\"requestType\":\"RPC\",\"sceneCode\":\"ANTFARM\",\"source\":\"LOVECABIN\",\"version\":\"unknown\"}]";
        NSString *a518 = [NSString stringWithFormat:@"[{\"handlerName\":\"rpc\",\"data\":{\"operationType\":\"com.alipay.antfarm.sleep\",\"showError\":false,\"showLoading\":false,\"requestData\":%@,\"getResponse\":true},\"callbackId\":\"rpc_manor_sleepdo518_%@.%@\"}]", args518, ts518, [AntForestManager getNumberRandom:12]];
        [self2 safeFlushBridge:b518 message:a518 url:url518];
        [ud518 setBool:YES forKey:dk518];
        [ud518 setDouble:[[NSDate date] timeIntervalSince1970] forKey:sentKey518]; // v6.9.7: 供未睡补发判距
        [ud518 synchronize];
        afSleepDecision61(@"小鸡睡觉", @"已发包", family518 ? @"亲密家庭·发出即记账" : @"个人小屋·发出即记账");
        [self2 recordStage:[NSString stringWithFormat:@"小鸡睡觉：%@ 已发送 sleep 请求（发出即记账，是否真睡以游戏内实际状态为准）", family518 ? @"·亲密家庭" : @"·个人小屋"]];
    });
}

- (void)afCacheChickenSleep61:(NSDictionary *)raw {
    // v6.0.9: 5.1.22 简单模式——回包只缓存家庭信息(spaceType/groupId/canSleep)，不再"回包驱动补发家庭 sleep"。
    if (![raw isKindOfClass:NSDictionary.class]) return;
    NSDictionary *d522 = [raw[@"resData"] isKindOfClass:NSDictionary.class] ? raw[@"resData"] : raw;
    if (![d522 isKindOfClass:NSDictionary.class]) return;
    NSDictionary *own522 = [d522[@"ownAnimal"] isKindOfClass:NSDictionary.class] ? d522[@"ownAnimal"] : nil;
    NSDictionary *nt522 = [d522[@"sleepNotifyInfo"] isKindOfClass:NSDictionary.class] ? d522[@"sleepNotifyInfo"] : nil;
    NSUserDefaults *u522 = NSUserDefaults.standardUserDefaults;
    NSString *space522 = [NSString stringWithFormat:@"%@", d522[@"spaceType"] ?: (own522[@"spaceType"] ?: @"")];
    if ([space522 isEqualToString:@"(null)"]) space522 = @"";
    NSString *gid522 = [NSString stringWithFormat:@"%@", d522[@"groupId"] ?: (own522[@"groupId"] ?: @"")];
    if ([gid522 isEqualToString:@"(null)"]) gid522 = @"";
    if (space522.length) [u522 setObject:space522 forKey:afPortStatsScopedKey(@"afLoveSpace522")];
    if (gid522.length) [u522 setObject:gid522 forKey:afPortStatsScopedKey(@"afLoveGroup522")];
    if (nt522) {
        id cs522 = nt522[@"canSleep"];
        BOOL can522 = [cs522 respondsToSelector:@selector(boolValue)] ? [cs522 boolValue] : YES;
        [u522 setBool:can522 forKey:afPortStatsScopedKey(@"afLoveCanSleep522")];
        [u522 setObject:afSleepDate61() forKey:afPortStatsScopedKey(@"afLoveCanSleepDay522")];
    }
}

- (void)afChickenSleepFallback61 {
    // v6.0.9: 简单模式已无"家庭升级失败回退"链路，保留空实现防止旧调用悬空。
}

// v6.5.84: 状态回查回包——回退 v6.5.83 名额/重判逻辑（个人小屋直发通道该回包无法稳定到达），
//   保留签名避免回包路由悬空调用；不做任何置位/重发，仅受理不产生误导日志。
- (void)afHandleSleepVerify61:(NSDictionary *)raw {
    (void)raw;
}

// v6.5.84: sleep 发包直接回包——发出即记账口径下，受理/失败均不改当日名额、不刷误导日志。
- (void)afHandleChickenSleepResult61:(NSDictionary *)raw {
    (void)raw;
}

- (void)afChickenSleepTick61 {
    if (!self.enableDailyTasks) return; // v5.1.57 自动任务总开关兜底
    [self afTryChickenSleep61WithRaw:nil bridge:nil];
}

// ===== v6.0.3 好友能量榜写入：收能量成功时按好友 uid 记账（供排行榜面板展示）=====
// v6.9.3: 直接移植 5.x 原版 v4.8.57 + v4.8.62 已验证成功的判据（此前 v6 移植漏掉两块核心，反复错位）：
//   原版 recordCollectedEnergy 注释原文：
//     「权威好友名册 = friendsRank.allKeys(浇水可选, 只由真支付宝总榜写入,
//       afWrPk4819 守卫挡 PK 榜回包) ∪ afRealAlipayFriendUids(通讯录 contactsDicArray)。
//       两者都不含随机匹配的森友 → 是好友归好友榜, 否则归森友榜。」
//   v6 漏移植点：①afRealAlipayFriendUids（v4.8.57 明确「只由 contactsDicArray 写入，
//     气泡/复活/榜单回包绝不碰」）；②把 friendsName 显示缓存（气泡/总榜回包都会写随机森友昵称）
//     和 waterFriendIds/energyRainGrantFriends 塞进判据，导致判据膨胀、随机森友被当成好友留在好友榜。
//   本次严格回归原版口径：
//     好友集合 = friendsRank.allKeys（v6 已有 isTotalRankResponse 守卫等价于 afWrPk4819）
//              ∪ afRealAlipayFriendUids_<UID>（仅 contactsDicArray 写入，按账号隔离）；
//     friendsName 仅用于显示昵称，绝不参与归属判定；绝不单独用 friendsRank 窄集合
//     （v6.1.5 把「理」误判进森友榜的根因，必须配合通讯录集合才完整）。
//   归类：在好友集合 → 好友榜；不在集合但可收能量 → 森友榜；名册未就绪 → 好友榜保守兜底。
//   归位双向幂等：历史收过的条目按同一判据重算两榜，无需重新收取即可修正。
- (NSMutableSet *)afPkAlipayFriendSet690 {
    NSMutableSet *s = [NSMutableSet setWithArray:(self.friendsRank.allKeys ?: @[])];
    NSArray *realUids = [[NSUserDefaults standardUserDefaults] arrayForKey:afPortStatsScopedKey(@"afRealAlipayFriendUids")] ?: @[];
    [s addObjectsFromArray:realUids];
    return s;
}

// v6.9.2: 返回 YES = 归森友榜；名册未就绪时保守归好友榜（零误判）。
- (BOOL)afPkTeamSplitEligible689ForUser:(NSString *)userId {
    if (!userId.length) return NO;
    NSMutableSet *friendSet = [self afPkAlipayFriendSet690];
    if (!friendSet.count) return NO; // 通讯录名册尚未加载 → 一律好友榜兜底
    if ([friendSet containsObject:userId]) return NO; // 支付宝好友永远归好友榜
    return YES; // 非支付宝好友但可收能量 = PK 赛随机森友 → 森友榜
}

- (void)afMigratePkRankToFriendRank615 {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    // v6.9.2：双向幂等归位（按通讯录好友名册把两榜合并重算，好友↔森友各自归位）。
    //   ①无一次性标记早退、不清空任一榜、有效项能量求和并合并真名、无效项丢弃；
    //   ②好友榜里发现的随机森友归位森友榜，森友榜里发现的支付宝好友归位好友榜；
    //   ③名册为空（尚未加载）时本轮不重判，仅净化无效项，避免把好友全扫进森友榜；
    //   ④按账号 UID 隔离，实际发生归位时打一条可验证日志。
    NSString *pkKey = afPortStatsScopedKey(@"afPkFriendCollectRankToday");
    NSString *frKey = afPortStatsScopedKey(@"afFriendCollectRankToday");
    NSDictionary *frRank = [d dictionaryForKey:frKey] ?: @{};
    NSDictionary *pkRank = [d dictionaryForKey:pkKey] ?: @{};
    if (!frRank.count && !pkRank.count) return;
    NSString *selfUid = self.myUserId.length ? self.myUserId : ([d stringForKey:@"lastKnownUserId"] ?: @"");
    NSMutableSet *friendSet = [self afPkAlipayFriendSet690];
    NSMutableArray *items = [NSMutableArray array];
    for (NSDictionary *src in @[frRank, pkRank]) {
        for (NSString *uid in src.allKeys) {
            if (![uid isKindOfClass:NSString.class] || !uid.length) continue;
            if (selfUid.length && [uid isEqualToString:selfUid]) continue;
            NSDictionary *e = [src[uid] isKindOfClass:NSDictionary.class] ? src[uid] : nil;
            NSInteger grams = [e[@"e"] integerValue];
            if (grams <= 0) continue;
            [items addObject:@{@"uid": uid, @"e": @(grams), @"n": (e[@"n"] ?: @"")}];
        }
    }
    NSMutableDictionary *outFriend = [NSMutableDictionary dictionary];
    NSMutableDictionary *outPk = [NSMutableDictionary dictionary];
    NSInteger movedToFriend = 0, movedToPk = 0;
    for (NSDictionary *item in items) {
        NSString *uid = item[@"uid"];
        BOOL toPk = friendSet.count ? [self afPkTeamSplitEligible689ForUser:uid] : NO;
        NSMutableDictionary *dest = toPk ? outPk : outFriend;
        NSMutableDictionary *entry = [dest[uid] isKindOfClass:NSDictionary.class] ? [dest[uid] mutableCopy] : [NSMutableDictionary dictionary];
        entry[@"e"] = @([entry[@"e"] integerValue] + [item[@"e"] integerValue]);
        NSString *nm = [item[@"n"] isKindOfClass:NSString.class] ? item[@"n"] : nil;
        if (!nm.length) nm = [self friendDisplayNameForUser:uid];
        if (nm.length && ![nm isEqualToString:@"好友"]) entry[@"n"] = nm;
        dest[uid] = entry;
        if (toPk && [frRank[uid] isKindOfClass:NSDictionary.class]) movedToPk++;
        if (!toPk && [pkRank[uid] isKindOfClass:NSDictionary.class]) movedToFriend++;
    }
    BOOL changed = (outFriend.count != frRank.count || outPk.count != pkRank.count || movedToPk > 0 || movedToFriend > 0);
    [d setObject:outFriend forKey:frKey];
    [d setObject:outPk forKey:pkKey];
    if (changed) {
        [self recordStage:[NSString stringWithFormat:@"榜单归位 · 归位好友 %ld 位 / 森友 %ld 位（好友榜 %lu / 森友榜 %lu，支付宝好友 %lu 位）",
                           (long)movedToFriend, (long)movedToPk, (unsigned long)outFriend.count, (unsigned long)outPk.count, (unsigned long)friendSet.count]];
    }
}

- (void)afRecordFriendRank61ForUser:(NSString *)userId energy:(NSInteger)grams isSelf:(BOOL)isSelf isAnimal:(BOOL)isAnimal {
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"afEnableFriendRank61"]) return;
    [self afMigratePkRankToFriendRank615]; // v6.8.9: 先做双向幂等归位
    NSString *selfUid = self.myUserId.length ? self.myUserId : ([[NSUserDefaults standardUserDefaults] stringForKey:@"lastKnownUserId"] ?: @"");
    BOOL afIsSelf61 = isSelf || (selfUid.length && [userId isEqualToString:selfUid]);
    if (afIsSelf61 || isAnimal || !userId.length || grams <= 0) return;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;

    // v6.8.9: 真实 PK 队伍名单捕获后按好友名册分榜；无名单时等价 v6.1.5 全记好友榜。
    // v6.5.1: 榜单按账号隔离，写入当前账号的 scoped key。
    BOOL toPk = [self afPkTeamSplitEligible689ForUser:userId];
    NSString *rankKey = afPortStatsScopedKey(toPk ? @"afPkFriendCollectRankToday" : @"afFriendCollectRankToday");
    NSMutableDictionary *rank = [[d dictionaryForKey:rankKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    id rawEntry = rank[userId];
    NSMutableDictionary *entry = [rawEntry isKindOfClass:NSDictionary.class] ? [rawEntry mutableCopy] : [NSMutableDictionary dictionary];
    NSInteger prev = [entry[@"e"] integerValue];
    entry[@"e"] = @(prev + grams);
    // 命名优先用完整名册 friendsName（v6.1.5 判据数据源），保证"理"等好友名字正确。
    NSString *nm = nil;
    id contact = self.friendsName[userId];
    if ([contact isKindOfClass:NSDictionary.class]) nm = [AntForestManager extractNameFromDictionary:contact];
    else if ([contact isKindOfClass:NSString.class]) nm = (NSString *)contact;
    if (!nm.length) nm = [self friendDisplayNameForUser:userId];
    // v6.9.16 ⑤: 随机森友回包始终不带昵称时，用 uid 后 4 位兜底，
    //   避免森友榜多条清一色「好友」无法区分；纯展示，不改分榜判据与入账口径。
    if (nm.length && ![nm isEqualToString:@"好友"]) entry[@"n"] = nm;
    else if (userId.length > 4) entry[@"n"] = [NSString stringWithFormat:@"好友·%@", [userId substringFromIndex:userId.length - 4]];
    rank[userId] = entry;
    [d setObject:rank forKey:rankKey];
}

@end


static NSURL *urlFromController(id controller) {
    if (!controller) return nil;
    if ([controller respondsToSelector:@selector(curUrl)]) {
        id u = ((id (*)(id, SEL))objc_msgSend)(controller, @selector(curUrl));
        if ([u isKindOfClass:NSURL.class]) return u;
        if ([u isKindOfClass:NSString.class]) return [NSURL URLWithString:u];
    }
    if ([controller respondsToSelector:@selector(url)]) {
        id u = ((id (*)(id, SEL))objc_msgSend)(controller, @selector(url));
        if ([u isKindOfClass:NSURL.class]) return u;
        if ([u isKindOfClass:NSString.class]) return [NSURL URLWithString:u];
    }
    if ([controller respondsToSelector:@selector(currentUrl)]) {
        id u = ((id (*)(id, SEL))objc_msgSend)(controller, @selector(currentUrl));
        if ([u isKindOfClass:NSURL.class]) return u;
        if ([u isKindOfClass:NSString.class]) return [NSURL URLWithString:u];
    }
    id webView = findWebViewInController(controller);
    if (webView && [webView respondsToSelector:@selector(URL)]) {
        id u = ((id (*)(id, SEL))objc_msgSend)(webView, @selector(URL));
        if ([u isKindOfClass:NSURL.class]) return u;
    }
    return nil;
}

static void installEnergyRainCollector(id controller) {
    id webView = [controller respondsToSelector:@selector(webView)] ? ((id (*)(id, SEL))objc_msgSend)(controller, @selector(webView)) : nil;
    if (!webView) webView = findWebViewInController(controller);
    SEL evaluate = @selector(evaluateJavaScript:completionHandler:);
    if (![webView respondsToSelector:evaluate]) {
        NSLog(@"[AntForestRain] collector unavailable");
        return;
    }
    
    NSString *script = @"(()=>{"
        "if(window.__antForestRainCollectorHook===6)return 'already installed';"
        "window.__antForestRainCollectorHook=6;"
        "const state={frames:{}};"
        "const parseStride=(f,stride)=>{"
            "const v=stride/4,a=[];"
            "for(let i=0;i+stride-1<f.length;i+=stride){"
                "const xs=[f[i],f[i+v],f[i+v*2],f[i+v*3]],ys=[f[i+1],f[i+v+1],f[i+v*2+1],f[i+v*3+1]];"
                "if(xs.every(Number.isFinite)&&ys.every(Number.isFinite)){"
                    "const x=Math.min(...xs),y=Math.min(...ys),w=Math.max(...xs)-x,h=Math.max(...ys)-y;"
                    "if(w>5&&h>5)a.push({x,y,w,h});"
                "}"
            "}"
            "return a;"
        "};"
        "const detectAndParse=(d)=>{"
            "try{"
                "const b=d instanceof ArrayBuffer?d:d.buffer;"
                "if(!b)return{stride:0,boxes:[]};"
                "const o=d.byteOffset||0;if(o%4!==0)return{stride:0,boxes:[]};"
                "const len=Math.floor(d.byteLength/4);if(len<20)return{stride:0,boxes:[]};"
                "const f=new Float32Array(b,o,len);"
                "const can24=(d.byteLength%96===0),can20=(d.byteLength%80===0);"
                "if(can24&&can20){"
                    "const looks20=(Number.isFinite(f[5])&&f[5]>100&&Number.isFinite(f[6])&&Math.abs(f[6])<1);"
                    "const looks24=(Number.isFinite(f[6])&&f[6]>100&&Number.isFinite(f[7])&&Math.abs(f[7])<1);"
                    "if(looks20&&!looks24){const a=parseStride(f,20);if(a.length)return{stride:20,boxes:a};}"
                    "if(looks24&&!looks20){const a=parseStride(f,24);if(a.length)return{stride:24,boxes:a};}"
                "}"
                "if(can20&&!can24){const a=parseStride(f,20);if(a.length)return{stride:20,boxes:a};}"
                "if(can24){const a=parseStride(f,24);if(a.length)return{stride:24,boxes:a};}"
                "if(can20){const a=parseStride(f,20);if(a.length)return{stride:20,boxes:a};}"
                "return{stride:0,boxes:[]};"
            "}catch(_){return{stride:0,boxes:[]};}"
        "};"
        "const dispatchTouch=(el,type,t,active)=>{"
            "try{"
                "let e;"
                "try{"
                    "const touch=new Touch(t);"
                    "e=new TouchEvent(type,{bubbles:true,cancelable:true,touches:active?[touch]:[],targetTouches:active?[touch]:[],changedTouches:[touch]});"
                "}catch(_){"
                    "e=new Event(type,{bubbles:true,cancelable:true});"
                    "Object.defineProperties(e,{touches:{value:active?[t]:[]},targetTouches:{value:active?[t]:[]},changedTouches:{value:[t]}});"
                "}"
                "el.dispatchEvent(e);"
            "}catch(_){}"
        "};"
        "const dispatchPointer=(el,type,x,y,id)=>{"
            "try{"
                "if(typeof PointerEvent==='function'){"
                    "el.dispatchEvent(new PointerEvent(type,{bubbles:true,cancelable:true,pointerId:id,pointerType:'touch',isPrimary:true,clientX:x,clientY:y,pageX:x,pageY:y,screenX:x,screenY:y,buttons:type==='pointerdown'?1:0}));"
                "}"
            "}catch(_){}"
        "};"
        "const tap=(el,x,y)=>{"
            "if(!el)return;"
            "const id=(Date.now()%100000)+1;"
            "const t={identifier:id,target:el,clientX:x,clientY:y,pageX:x,pageY:y,screenX:x,screenY:y};"
            "dispatchPointer(el,'pointerdown',x,y,id);"
            "dispatchTouch(el,'touchstart',t,true);"
            "setTimeout(()=>{"
                "dispatchTouch(el,'touchend',t,false);"
                "dispatchPointer(el,'pointerup',x,y,id);"
            "},12);"
        "};"
        "const processWebGL=(ctx,data)=>{"
            "try{"
                "const el=ctx&&ctx.canvas;if(!el||!data||data.byteLength<160)return;"
                "const rect=el.getBoundingClientRect();if(!rect||rect.width<180||rect.height<180)return;"
                "const parsed=detectAndParse(data);const raw=parsed.boxes;if(!raw||!raw.length)return;"
                "let maxRawX=0,maxRawY=0;"
                "for(const q of raw){if(q.x+q.w>maxRawX)maxRawX=q.x+q.w;if(q.y+q.h>maxRawY)maxRawY=q.y+q.h;}"
                "const needScale=(el.width>0&&rect.width>0&&maxRawX>rect.width*1.15)||(el.height>0&&rect.height>0&&maxRawY>rect.height*1.15);"
                "const scaleX=needScale?(rect.width/el.width):1;"
                "const scaleY=needScale?(rect.height/el.height):1;"
                "const maxX=rect.left+rect.width-8,maxY=rect.top+rect.height-20;"
                "const cur=[];"
                "for(const q of raw){"
                    "const w=q.w*scaleX,h=q.h*scaleY;"
                    "if(w<22||w>180||h<22||h>180)continue;"
                    "const cx=rect.left+(q.x+q.w/2)*scaleX,cy=rect.top+(q.y+q.h/2)*scaleY;"
                    "if(cx>rect.left+8&&cx<maxX&&cy>rect.top+30&&cy<maxY){cur.push({cx,cy,w,h});}"
                "}"
                "if(!cur.length)return;"
                "const cid=el.__afCid||(el.__afCid=Math.random().toString(36).slice(2,7));"
                "const old=state.frames[cid],time=Date.now();"
                "const taps=(old&&old.taps)||{};"
                "if(old&&old.boxes&&old.boxes.length){"
                    "for(const q of cur){"
                        "const hit=old.boxes.some(r=>Math.abs(q.cx-r.cx)<8&&(q.cy-r.cy)>0.3&&(q.cy-r.cy)<45&&Math.abs(q.w-r.w)<12);"
                        "if(hit){"
                            "const tk=Math.round(q.cx/24)+':'+Math.round(q.cy/48);"
                            "if(time-(taps[tk]||0)>160){"
                                "taps[tk]=time;"
                                "setTimeout(()=>tap(el,q.cx,q.cy),0);"
                            "}"
                        "}"
                    "}"
                "}"
                "state.frames[cid]={boxes:cur,taps};"
            "}catch(_){}"
        "};"
        "const hookGL=(P)=>{"
            "if(!P)return;"
            "const orig=P.bufferSubData;"
            "if(orig&&!orig.__afHooked){"
                "const wrapped=function(target,offset,data,...v){"
                    "if(data&&(data instanceof ArrayBuffer||ArrayBuffer.isView(data)))processWebGL(this,data);"
                    "return orig.call(this,target,offset,data,...v);"
                "};"
                "wrapped.__afHooked=1;"
                "P.bufferSubData=wrapped;"
            "}"
        "};"
        "hookGL(window.WebGLRenderingContext&&WebGLRenderingContext.prototype);"
        "hookGL(window.WebGL2RenderingContext&&WebGL2RenderingContext.prototype);"
        "return 'installed_v6';"
    "})()";
    
    void (*runJavaScript)(id, SEL, NSString *, void (^)(id, NSError *)) = (void *)objc_msgSend;
    runJavaScript(webView, evaluate, script, ^(id result, NSError *error) {
        NSLog(@"[AntForestRain] collector: %@%@", result ?: @"", error ? [NSString stringWithFormat:@" error=%@", error] : @"");
#if ENABLE_RAIN_CANVAS_PROBE
        [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"🌧 能量雨脚本状态：%@", result ?: (error.localizedDescription ?: @"nil")]];
#endif
#if ENABLE_PROBE_LOGS
        NSString *probeMsg = [NSString stringWithFormat:@"[RAIN-JS] webView=%@ result=%@ err=%@", NSStringFromClass([webView class]), result ?: @"nil", error ? error.localizedDescription : @"none"];
        [[AntForestManager sharedInstance] recordProbeLog:probeMsg];
        [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"🌧 探针·能量雨JS注入：%@", result ?: (error.localizedDescription ?: @"nil")]];
#endif
        if ([result isEqual:@"canvas unavailable"]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                installEnergyRainCollector(controller);
            });
        }
    });
#if ENABLE_RAIN_CANVAS_PROBE
    NSString *probeScript = @"(()=>{"
        "if(window.__afRainCanvasProbe)return 'probe_already';"
        "window.__afRainCanvasProbe=1;"
        "const P={sub:0,buf:0,d2d:0,samples:[],d2dSamples:[],canvases:[]};"
        "window.__afRainProbeFlush=()=>{"
            "P.canvases=Array.from(document.querySelectorAll('canvas')).map((c,i)=>{"
                "const r=c.getBoundingClientRect();"
                "return i+':'+c.width+'x'+c.height+'@'+Math.round(r.left)+','+Math.round(r.top)+','+Math.round(r.width)+'x'+Math.round(r.height);"
            "});"
            "const out=JSON.stringify({href:location.href,sub:P.sub,buf:P.buf,d2d:P.d2d,canvases:P.canvases,samples:P.samples.slice(0,4),d2dSamples:P.d2dSamples.slice(0,4)});"
            "P.sub=0;P.buf=0;P.d2d=0;P.samples=[];P.d2dSamples=[];"
            "return out;"
        "};"
        "const hookGL=(Pr)=>{"
            "if(!Pr)return;"
            "for(const fn of ['bufferSubData','bufferData']){"
                "const orig=Pr[fn];"
                "if(orig&&!orig.__afP){"
                    "const w=function(...args){"
                        "const data=fn==='bufferSubData'?args[2]:args[1];"
                        "if(fn==='bufferSubData')P.sub++;else P.buf++;"
                        "if(data&&(data instanceof ArrayBuffer||ArrayBuffer.isView(data))&&data.byteLength>=64&&P.samples.length<4){"
                            "try{"
                                "const b=data instanceof ArrayBuffer?data:data.buffer,o=data.byteOffset||0,l=Math.min(20,Math.floor(data.byteLength/4));"
                                "const f=o%4===0?Array.from(new Float32Array(b,o,l)).map(n=>Number.isFinite(n)?Math.round(n*10)/10:'NaN'):[];"
                                "P.samples.push({fn,len:data.byteLength,cw:this.canvas&&this.canvas.width,ch:this.canvas&&this.canvas.height,f});"
                            "}catch(_){}"
                        "}"
                        "return orig.apply(this,args);"
                    "};"
                    "w.__afP=1;Pr[fn]=w;"
                "}"
            "}"
        "};"
        "hookGL(window.WebGLRenderingContext&&WebGLRenderingContext.prototype);"
        "hookGL(window.WebGL2RenderingContext&&WebGL2RenderingContext.prototype);"
        "if(window.CanvasRenderingContext2D&&CanvasRenderingContext2D.prototype.drawImage){"
            "const orig=CanvasRenderingContext2D.prototype.drawImage;"
            "if(!orig.__afP){"
                "const w=function(img,...args){"
                    "P.d2d++;"
                    "if(P.d2dSamples.length<4){"
                        "P.d2dSamples.push({cw:this.canvas&&this.canvas.width,ch:this.canvas&&this.canvas.height,a:args.map(v=>Math.round(v))});"
                    "}"
                    "return orig.call(this,img,...args);"
                "};"
                "w.__afP=1;CanvasRenderingContext2D.prototype.drawImage=w;"
            "}"
        "}"
        "return 'probe_ok';"
    "})()";
    runJavaScript(webView, evaluate, probeScript, ^(id res, NSError *err) {
        [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"🌧 画布探针安装：%@", res ?: (err.localizedDescription ?: @"nil")]];
    });
    static const void *rainProbePollKey = &rainProbePollKey;
    if (!objc_getAssociatedObject(controller, rainProbePollKey)) {
        objc_setAssociatedObject(controller, rainProbePollKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak id weakWV = webView;
        for (int sec = 2; sec <= 22; sec += 2) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(sec * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                id wv = weakWV;
                if (!wv) return;
                runJavaScript(wv, evaluate, @"window.__afRainProbeFlush?window.__afRainProbeFlush():'no_probe'", ^(id res, NSError *err) {
                    if ([res isKindOfClass:NSString.class] && ![(NSString *)res isEqualToString:@"no_probe"]) {
                        [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"🌧 画布帧[%ds]：%@", sec, res]];
                    }
                });
            });
        }
    }
#endif
#if ENABLE_PROBE_LOGS
    NSString *domProbe = @"(()=>{try{return JSON.stringify({href:location.href,ready:document.readyState,title:document.title,canvases:document.querySelectorAll('canvas').length,webgl:!!window.WebGLRenderingContext,webgl2:!!window.WebGL2RenderingContext,bodyText:(document.body&&document.body.innerText||'').slice(0,120)})}catch(e){return 'probe_err:'+e}})()";
    runJavaScript(webView, evaluate, domProbe, ^(id result, NSError *error) {
        [[AntForestManager sharedInstance] recordProbeLog:[NSString stringWithFormat:@"[RAIN-DOM] %@ err=%@", result ?: @"nil", error ? error.localizedDescription : @"none"]];
    });
#endif
}

@interface UITouch (PrivateSynthesis)
- (void)setWindow:(UIWindow *)window;
- (void)setView:(UIView *)view;
- (void)setTapCount:(NSUInteger)tapCount;
- (void)setIsTap:(BOOL)isTap;
- (void)setTimestamp:(NSTimeInterval)timestamp;
- (void)setPhase:(UITouchPhase)phase;
- (void)setLocationInWindow:(CGPoint)location;
@end

static void simulateNativeTapOnView(UIView *view, CGPoint point) {
    if (!view) return;
    UIView *hitView = [view hitTest:point withEvent:nil] ?: view;
    UIWindow *window = view.window;
    if (!window) {
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (w.isKeyWindow) { window = w; break; }
        }
    }
    if (!window) window = [UIApplication sharedApplication].windows.firstObject;
    CGPoint winPoint = [view convertPoint:point toView:window];
    
    UITouch *touch = [[NSClassFromString(@"UITouch") alloc] init];
    if ([touch respondsToSelector:@selector(setWindow:)]) [touch setWindow:window];
    if ([touch respondsToSelector:@selector(setView:)]) [touch setView:hitView];
    if ([touch respondsToSelector:@selector(setTapCount:)]) [touch setTapCount:1];
    if ([touch respondsToSelector:@selector(setIsTap:)]) [touch setIsTap:YES];
    if ([touch respondsToSelector:@selector(setTimestamp:)]) [touch setTimestamp:[[NSDate date] timeIntervalSince1970]];
    if ([touch respondsToSelector:@selector(setPhase:)]) [touch setPhase:UITouchPhaseBegan];
    if ([touch respondsToSelector:@selector(setLocationInWindow:)]) [touch setLocationInWindow:winPoint];
    
    NSSet *touches = [NSSet setWithObject:touch];
    
    NSMutableSet *recognizers = [NSMutableSet set];
    UIView *v = hitView;
    while (v) {
        if (v.gestureRecognizers) [recognizers addObjectsFromArray:v.gestureRecognizers];
        v = v.superview;
    }
    
    @try {
        [hitView touchesBegan:touches withEvent:nil];
        for (UIGestureRecognizer *gr in recognizers) {
            if ([gr respondsToSelector:@selector(touchesBegan:withEvent:)]) {
                [gr touchesBegan:touches withEvent:nil];
            }
        }
    } @catch (NSException *e) {}
    
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if ([touch respondsToSelector:@selector(setPhase:)]) [touch setPhase:UITouchPhaseEnded];
        if ([touch respondsToSelector:@selector(setTimestamp:)]) [touch setTimestamp:[[NSDate date] timeIntervalSince1970]];
        @try {
            [hitView touchesEnded:touches withEvent:nil];
            for (UIGestureRecognizer *gr in recognizers) {
                if ([gr respondsToSelector:@selector(touchesEnded:withEvent:)]) {
                    [gr touchesEnded:touches withEvent:nil];
                }
            }
        } @catch (NSException *e) {}
    });
}

static void dismissFriendAnimalPopup(id controller) {
    if (!controller) return;
    id webView = findWebViewInController(controller);
    if (!webView) return;
    SEL evaluate = @selector(evaluateJavaScript:completionHandler:);
    if ([webView respondsToSelector:evaluate]) {
        NSString *js = @"(function(){"
        "var mask = document.querySelector('[class*=\"mask\"],[class*=\"modal\"],[class*=\"dialog\"],[class*=\"popup\"],[role=\"dialog\"]');"
        "if(!mask) return 'no_modal';"
        "var maskText = (mask.innerText || mask.textContent || '').trim();"
        "if(!maskText.includes('嗨，我是') && !maskText.includes('河姆渡福猪') && !maskText.includes('帮主人自动找能量')) return 'no_friend_animal_modal';"
        "var closeEls = Array.from(mask.querySelectorAll('button,a,div,span,img,svg,[role=\"button\"]')).filter(function(el){"
        "  var clz = (el.className || '').toString().toLowerCase();"
        "  var src = (el.src || el.getAttribute('src') || '').toLowerCase();"
        "  var aria = (el.getAttribute('aria-label') || '').toLowerCase();"
        "  var txt = (el.innerText || el.textContent || '').trim();"
        "  return clz.includes('close') || src.includes('close') || aria.includes('关') || aria.includes('close') || txt === '✕' || txt === '×' || txt === 'X' || txt === '我知道了';"
        "});"
        "if(closeEls.length > 0){"
        "  try{ closeEls[0].click(); }catch(_){}"
        "  return 'closed';"
        "}"
        "return 'no_close_btn';"
        "})();";
        void (*runJavaScript)(id, SEL, NSString *, void (^)(id, NSError *)) = (void *)objc_msgSend;
        runJavaScript(webView, evaluate, js, ^(id result, NSError *error) {});
    }
}

static void collectAnimalEnergyAtHome(__unused id controller) {
    // 保护地巡护能量由 AntForestManager 在后台通过官方静默 RPC (collectAnimalRobEnergy / collectAnimalEnergy / receiveAnimalEnergy) 安全收取，
    // 严禁在森林首页通过 DOM 盲扫点击气泡，彻底避免误触跳转其他页面（如活动卡片、排行榜等）。
}

static void installForestHomeCollector(__unused id controller) {
}

static BOOL isNewPatrolURL(NSURL *url, id controller) {
    NSString *str = url.absoluteString ? url.absoluteString : @"";
    NSString *lowerStr = [str lowercaseString];
    if ([str containsString:@"180020010001293606"] ||
        [str containsString:@"2060090000398301"] ||
        [lowerStr containsString:@"forest-guardian"] ||
        [lowerStr containsString:@"guardian"] ||
        [lowerStr containsString:@"monopoly"] ||
        [lowerStr containsString:@"patrol"] ||
        [lowerStr containsString:@"antisle"] ||
        [lowerStr containsString:@"hsdwy"]) {
        return YES;
    }
    for (NSString *sel in @[@"appId", @"appID", @"currentAppId", @"appName", @"name", @"title"]) {
        SEL s = NSSelectorFromString(sel);
        if ([controller respondsToSelector:s]) {
            id val = ((id (*)(id, SEL))objc_msgSend)(controller, s);
            NSString *valStr = [val isKindOfClass:NSString.class] ? val : [val description];
            NSString *lowerVal = [valStr lowercaseString];
            if ([valStr containsString:@"180020010001293606"] ||
                [valStr containsString:@"2060090000398301"] ||
                [lowerVal containsString:@"monopoly"] ||
                [lowerVal containsString:@"patrol"] ||
                [lowerVal containsString:@"antisle"] ||
                [lowerVal containsString:@"hsdwy"] ||
                [valStr containsString:@"保护地"] ||
                [valStr containsString:@"巡护"] ||
                [valStr containsString:@"大富翁"] ||
                [valStr containsString:@"南京红山"] ||
                [valStr containsString:@"红山动物园"]) return YES;
        }
    }
    return NO;
}

static BOOL isPatrolURL(NSURL *url, id controller) {
    return isNewPatrolURL(url, controller);
}

static void installMonopolyAutoPilot(id controller) {
    id webView = findWebViewInController(controller);
    SEL evaluate = @selector(evaluateJavaScript:completionHandler:);
    if (![webView respondsToSelector:evaluate]) return;
    
    NSString *script = @"(()=>{if(window.__afMonopolyInstalled)return'already';"
    "window.__afMonopolyInstalled=true;"
    "function sendLog(data){try{console.log('PATROL_LOG:'+JSON.stringify(data))}catch(e){}};"
    "let state={diceCount:-1,isBusy:false,lastActionTime:0,reportedDone:false};"
    "let openedDrawerOnce=false;"
    "function triggerTap(el){"
    "if(!el)return;"
    "const r=el.getBoundingClientRect();"
    "const x=Math.round(r.left+r.width/2);"
    "const y=Math.round(r.top+r.height/2);"
    "const clickTarget=el.closest('button,a,[role=\"button\"],[class*=\"btn\"],[class*=\"button\"]')||el;"
    "try{if(typeof clickTarget.click==='function'){clickTarget.click();return;}}catch(_){}"
    "try{"
    "if(window.TouchEvent&&window.Touch){"
    "const touch=new Touch({identifier:Date.now(),target:clickTarget,clientX:x,clientY:y,screenX:x,screenY:y,pageX:x,pageY:y});"
    "clickTarget.dispatchEvent(new TouchEvent('touchstart',{bubbles:true,cancelable:true,touches:[touch],targetTouches:[touch],changedTouches:[touch]}));"
    "clickTarget.dispatchEvent(new TouchEvent('touchend',{bubbles:true,cancelable:true,touches:[],targetTouches:[],changedTouches:[touch]}));"
    "return;"
    "}"
    "}catch(_){}"
    "try{"
    "const mOpts={bubbles:true,cancelable:true,view:window,clientX:x,clientY:y,pageX:x,pageY:y,screenX:x,screenY:y};"
    "clickTarget.dispatchEvent(new MouseEvent('click',mOpts));"
    "}catch(_){}"
    "}"
    "function findAndClick(keywords,minTop,maxTop){"
    "const els=Array.from(document.querySelectorAll('button,a,[role=\"button\"],[class*=\"btn\"],[class*=\"button\"],div,span,p'));"
    "for(let kw of keywords){"
    "for(let el of els){"
    "const rect=el.getBoundingClientRect();"
    "if(rect.width<=0||rect.height<=0||rect.height>140||rect.top<(minTop||50))continue;"
    "if(maxTop&&rect.bottom>maxTop)continue;"
    "const txt=(el.innerText||el.textContent||'').trim();"
    "const aria=(el.getAttribute('aria-label')||'').trim();"
    "if(txt===kw||aria===kw||(kw.length>=2&&(txt===' '+kw||txt===kw+' '||txt==='【'+kw+'】'))){triggerTap(el);return kw;}"
    "if(kw.length>=2&&(txt.startsWith(kw)||txt.endsWith(kw)||(kw==='GO'&&txt.toUpperCase()==='GO')||(kw==='前进'&&txt==='前进'))){triggerTap(el);return kw;}"
    "}}"
    "return null;}"
    "function tryOpenDrawerOnce(){"
    "if(window.__afMonopolyDrawerEverOpened)return;"
    "const isDrawerOpen=Array.from(document.querySelectorAll('*')).some(el=>{"
    "const t=(el.innerText||el.textContent||'').trim();"
    "return t==='做任务领骰子'||t==='做任务得机会'||t==='更多巡护步数'||t==='巡护任务'||t==='做任务领步数'||t.includes('做任务领骰子')||t.includes('更多巡护步数');"
    "});"
    "if(isDrawerOpen){window.__afMonopolyDrawerEverOpened=true;return;}"
    "const kw=findAndClick(['更多步数','更多巡护步数','领步数','赚步数','做任务领步数','做任务领骰子','做任务得机会','领骰子','做任务','巡护步数','巡护任务'],50);"
    "if(kw){window.__afMonopolyDrawerEverOpened=true;sendLog({type:'STATUS',msg:'保护地大富翁：已自动点击【'+kw+'】展开步数任务抽屉'});}"
    "}"
    "function checkIsOutOfDice(){"
    "if(state.diceCount===0)return true;"
    "const isTaskDrawerVisible=Array.from(document.querySelectorAll('*')).some(el=>{"
    "const t=(el.innerText||el.textContent||'').trim();"
    "return t==='做任务领骰子'||t==='做任务得机会'||t==='更多巡护步数'||t==='巡护任务'||t==='领骰子'||t.includes('做任务领骰子')||t.includes('更多巡护步数');"
    "});"
    "if(isTaskDrawerVisible){state.diceCount=0;return true;}"
    "const h=window.innerHeight;"
    "const bottomEls=Array.from(document.querySelectorAll('*')).filter(el=>{"
    "const r=el.getBoundingClientRect();"
    "return r.top>h*0.4&&r.width>0&&r.height>0&&r.width<120&&r.height<60;"
    "});"
    "for(let el of bottomEls){"
    "const t=(el.innerText||el.textContent||'').trim();"
    "if(t==='0'||t==='0个'||t==='x0'||t==='X0'||t==='0/5'||t==='0次'||t==='0个骰子'){state.diceCount=0;return true;}"
    "const m=t.match(/^[xX]?(\\d+)(?:个|次)?$/);"
    "if(m){const c=parseInt(m[1],10);if(c===0){state.diceCount=0;return true;}else if(c>0&&c<100){state.diceCount=c;}}"
    "}"
    "return false;"
    "}"
    "function monopolyStep(){"
    "if(state.isBusy)return;"
    "const now=Date.now();"
    "if(now-state.lastActionTime<1200)return;"
    "const evBtn=findAndClick(['跳过','开心收下','立即收下','收下动物','收下勋章','我知道了','确定','好的'],70);"
    "if(evBtn){"
    "state.isBusy=true;state.lastActionTime=now;"
    "sendLog({type:'STATUS',msg:'保护地大富翁：自动点击【'+evBtn+'】推进事件'});"
    "setTimeout(()=>{state.isBusy=false;},1500);"
    "return;"
    "}"
    // 新版巡护地：不自动关闭弹窗，允许用户自由查看“更多步数”与任务列表
    "if(checkIsOutOfDice()){"
    "if(!state.reportedDone){"
    "state.reportedDone=true;"
    "sendLog({type:'STATUS',msg:'保护地大富翁：今日巡护骰子已全部用尽，巡护圆满完成！'});"
    "}"
    "return;"
    "}"
    // 新版巡护地：保留自动做任务与弹窗事件处理，GO 摇骰子由用户手动点击
    "}"
    "function hookBridge(){"
    "if(!window.AlipayJSBridge||!window.AlipayJSBridge.call)return;"
    "if(window.__afMonopolyHooked)return;"
    "window.__afMonopolyHooked=true;"
    "const _call=window.AlipayJSBridge.call;"
    "window.AlipayJSBridge.call=function(name,params,cb){"
    "if(name==='rpc'&&params&&params.operationType){"
    "const origCb=cb;"
    "cb=function(res){"
    "let dc=undefined;"
    "if(res){"
    "if(res.totalDiceCount!==undefined)dc=Number(res.totalDiceCount);"
    "else if(res.resData&&res.resData.totalDiceCount!==undefined)dc=Number(res.resData.totalDiceCount);"
    "else if(res.diceCount!==undefined)dc=Number(res.diceCount);"
    "else if(res.resData&&res.resData.diceCount!==undefined)dc=Number(res.resData.diceCount);"
    "}"
    "if(dc!==undefined){"
    "state.diceCount=dc;"
    "if(dc===0&&!state.reportedDone){state.reportedDone=true;sendLog({type:'STATUS',msg:'保护地大富翁：今日巡护骰子已全部用尽，巡护圆满完成！'});}"
    "}"
    "setTimeout(monopolyStep,500);"
    "if(origCb)origCb(res);"
    "};"
    "}"
    "return _call.apply(window.AlipayJSBridge,[name,params,cb]);"
    "};"
    "}"
    "hookBridge();"
    "setTimeout(tryOpenDrawerOnce,600);"
    "setTimeout(monopolyStep,600);"
    "setInterval(monopolyStep,1200);"
    "sendLog({type:'STATUS',msg:'保护地大富翁：自动掷骰巡护已就绪'});"
    "return'monopoly-autopilot-installed';})()";
    
    void (*runJavaScript)(id, SEL, NSString *, void (^)(id, NSError *)) = (void *)objc_msgSend;
    runJavaScript(webView, evaluate, script, ^(id result, NSError *error) {
        NSLog(@"[AntForestPatrol] monopoly hook result: %@ error: %@", result, error);
    });
}

static void installPatrolAutoPilot(id controller) {
    NSURL *curUrl = urlFromController(controller);
    if (isNewPatrolURL(curUrl, controller)) {
        if ([AntForestManager sharedInstance].enableAutoPatrolNew) {
            installMonopolyAutoPilot(controller);
        }
    }
}

static void installEarnEnergyCollector(id controller) {
    static const void *collectorKey = &collectorKey;
    if (objc_getAssociatedObject(controller, collectorKey)) return;
    objc_setAssociatedObject(controller, collectorKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    id webView = [controller respondsToSelector:@selector(webView)] ? ((id (*)(id, SEL))objc_msgSend)(controller, @selector(webView)) : findWebViewInController(controller);
    SEL evaluate = @selector(evaluateJavaScript:completionHandler:);
    if (![webView respondsToSelector:evaluate]) return;
    NSString *script = @"(()=>{if(window.__antForestEarnCollectorInstalled)return 'installed';window.__antForestEarnCollectorInstalled=1;function initEarn(){const c=document.getElementById('J_treeCanvas')||document.querySelector('canvas');if(!c)return false;const p={active:true,hits:[]};window.__antForestEarnCollector=p;const tap=r=>{if(!p.active)return;const now=Date.now(),x=r.x+r.w/2,y=r.y+r.h/2,old=p.hits.find(q=>Math.abs(q.x-x)<55&&Math.abs(q.y-y)<80&&now-q.t<850);if(old)return;p.hits=p.hits.filter(q=>now-q.t<850);p.hits.push({x,y,t:now});const b=c.getBoundingClientRect(),cx=b.left+x*b.width/c.width,cy=b.top+y*b.height/c.height,t={identifier:now%1000000,target:c,clientX:cx,clientY:cy,pageX:cx,pageY:cy,screenX:cx,screenY:cy};try{const q=new Touch(t);c.dispatchEvent(new TouchEvent('touchstart',{bubbles:true,cancelable:true,touches:[q],targetTouches:[q],changedTouches:[q]}));setTimeout(()=>c.dispatchEvent(new TouchEvent('touchend',{bubbles:true,cancelable:true,touches:[],targetTouches:[],changedTouches:[q]})),12)}catch(_){}};const rect=d=>{try{if(!d||d.byteLength!==192)return null;const f=new Float32Array(d.buffer||d,d.byteOffset||0,24),xs=[f[0],f[6],f[12],f[18]],ys=[f[1],f[7],f[13],f[19]];if(!xs.every(Number.isFinite)||!ys.every(Number.isFinite))return null;const x=Math.min(...xs),y=Math.min(...ys),w=Math.max(...xs)-x,h=Math.max(...ys)-y;return w>=70&&w<=130&&h>=70&&h<=130?{x,y,w,h}:null}catch(_){return null}};const b=window.AlipayJSBridge;if(b&&b.call&&!b.__afEarnCollector){b.__afEarnCollector=1;const f=b.call;b.call=function(handler,data){if(/settlementWhackMole/.test(String(data&&data.operationType||'')))p.active=false;return f.apply(this,arguments)}}const hook=P=>{if(!P||P.__afEarnCollector)return;P.__afEarnCollector=1;const f=P.bufferSubData;if(f)P.bufferSubData=function(target,offset,data,...a){const r=this.canvas===c&&rect(data);if(r)tap(r);return f.call(this,target,offset,data,...a)}};hook(window.WebGLRenderingContext&&WebGLRenderingContext.prototype);hook(window.WebGL2RenderingContext&&WebGL2RenderingContext.prototype);return true}if(!initEarn()){const timer=setInterval(()=>{if(initEarn())clearInterval(timer)},300)}return 'installed'})()";
    void (*runJavaScript)(id, SEL, NSString *, void (^)(id, NSError *)) = (void *)objc_msgSend;
    runJavaScript(webView, evaluate, script, ^(id result, NSError *error) {
        if (error || ![result isEqual:@"installed"]) {
            objc_setAssociatedObject(controller, collectorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ installEarnEnergyCollector(controller); });
        }
    });
}

@interface AntForestLogPanel : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *todayLabel;
@property (nonatomic, strong) UILabel *totalLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *intervalButton;
@property (nonatomic, strong) UIView *switchCard;
@property (nonatomic, strong) UILabel *switchToggleLabel;
@property (nonatomic, assign) BOOL switchesExpanded;
@property (nonatomic, assign) NSInteger selectedCategory; // 0=全部, 1=森林, 2=庄园, 3=海洋, 4=农场, 5=任务, 6=系统
@property (nonatomic, strong) NSArray<UIButton *> *categoryButtons;
@property (nonatomic, strong) NSArray<NSArray *> *filteredEntries; // @[ @(seq), rawString ]
@property (nonatomic, strong) UIButton *globalPowerButton;
@property (nonatomic, strong) NSArray<UISwitch *> *quickSwitches;
@property (nonatomic, strong) UISwitch *autoSwitch;
@property (nonatomic, strong) UISwitch *selfSwitch;
@property (nonatomic, strong) UISwitch *rainSwitch;
@property (nonatomic, strong) UISwitch *loopSwitch;
@property (nonatomic, strong) NSMutableArray<UIButton *> *shutdownTimeButtons;
@property (nonatomic, strong) UIButton *returnTopButton;
@property (nonatomic, assign) NSInteger unreadCount;
@property (nonatomic, assign) NSInteger lastSeenLogCount;
@property (nonatomic, strong) NSString *lastTopLogRaw;
@property (nonatomic, strong) NSMutableSet<NSString *> *highlightKeys;
@property (nonatomic, assign) NSInteger highlightGeneration;
// v6.5.56: 右上角实时进度可视化 + 长按进入日常任务状态（一比一还原薛版 routineProgress* 组件，纯展示）
@property (nonatomic, strong) UILabel *routineProgressLabel;
@property (nonatomic, strong) UIView *routineProgressHitArea;
@property (nonatomic, strong) NSTimer *routineProgressTimer;
@property (nonatomic, copy) NSString *routineProgressText;
@property (nonatomic, assign) NSTimeInterval routineProgressSince;
// v6.5.72 方案B: 主面板「无纸阅读」胶囊状态机 + 确认弹窗 + 灰底遮挡（一比一还原薛版 3.3.3 AntForestLogPanel）
@property (nonatomic, strong) UIButton *readForestCapsule700;
@property (nonatomic, strong) UIControl *readConfirmOverlay720;
@property (nonatomic, strong) UIView *readConfirmBar720;
@end

@interface AntForestHelpPanel : UIViewController
@end

@interface AntForestManualPanel : UIViewController
@end

@interface AntForestManorSettingsPanel : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@end

@interface AntForestReviveSettingsPanel : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@end

@interface AFKeepAliveCenterPanel : UIViewController
@property (nonatomic, strong) UITextView *statusTextView;
@property (nonatomic, strong) UISwitch *keepAliveSwitch;
@property (nonatomic, strong) UISwitch *scheduledSwitch;
@property (nonatomic, strong) UILabel *scheduledDetailLabel;
// 移植原作者 v3.5.1: 真后台启动后自动关闭时长
@property (nonatomic, strong) UISegmentedControl *autoOffSegment;
@property (nonatomic, strong) UILabel *autoOffDetailLabel;
@end

// v6.4.0: 日常任务状态看板（只读诊断页，对齐薛宇航 3.3.2）
@interface AFDailyTaskStatusPanel : UIViewController
@property (nonatomic, strong) UITextView *statusTextView;
// v6.5.67: author AntForestDailyStatusPanel 复制文案（来自 dailyTaskStatusSnapshot.copyText）
@property (nonatomic, copy) NSString *exportSummaryText;
// v6.5.18: 任务 chip 网格容器 + 定时刷新（切号/新日志后实时更新，纯展示不发包）
@property (nonatomic, strong) UIStackView *taskGridHost6518;
@property (nonatomic, strong) NSTimer *dailyRefreshTimer6518;
// v6.9.12: 长按任务胶囊 0.5s 弹确认框单独补跑（对齐薛 3.3.3，复用现有手动补跑出口）
- (void)dailyTaskPillLongPressed6912:(UILongPressGestureRecognizer *)gesture;
- (void)afDailyTaskSingleRerun6912:(NSString *)action title:(NSString *)title;
@end

// v6.5.56: 一比一还原薛宇航 3.3.2 beta1 重度状态面板 AFRoutineStatusPanel / Section / Row
//   数据模型 headline / conclusion / sections / taskChips / topChips / score / tone；纯展示，零发包。
@interface AFRoutineStatusRow : NSObject
@property (nonatomic, copy) NSString *label;
@property (nonatomic, copy) NSString *value;
@property (nonatomic, copy) NSString *subTitle;
@property (nonatomic, assign) NSInteger state;
@property (nonatomic, copy) NSString *tone;
@end
@interface AFRoutineStatusSection : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, strong) NSArray<AFRoutineStatusRow *> *rows;
@property (nonatomic, strong) NSArray<NSString *> *chips;
@property (nonatomic, assign) NSInteger state;
@property (nonatomic, copy) NSString *tone;
@end
@interface AFRoutineStatusPanel : UIViewController
@property (nonatomic, copy) NSString *headline;
@property (nonatomic, copy) NSString *conclusion;
@property (nonatomic, strong) NSArray<AFRoutineStatusSection *> *sections;
@property (nonatomic, strong) NSArray<NSDictionary *> *taskChips;
@property (nonatomic, strong) NSArray<NSString *> *topChips;
@property (nonatomic, assign) NSInteger score;
@property (nonatomic, copy) NSString *tone;
@property (nonatomic, strong) UIStackView *rootStack5656;
@property (nonatomic, strong) NSTimer *refreshTimer5656;
@end

@interface AntForestSchedulePanel : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIDatePicker *picker;
@property (nonatomic, strong) UIButton *saveButton;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic) NSInteger editingIndex;
@end

@interface AntForestIntervalPanel : UIViewController
@end

@interface AntForestStepSimulatorPanel : UIViewController
@property (nonatomic, strong) UISwitch *enabledSwitch;
@property (nonatomic, strong) UITextField *minField;
@property (nonatomic, strong) UITextField *maxField;
@property (nonatomic, strong) UISegmentedControl *modeControl;
@property (nonatomic, strong) UILabel *statusLabel;
@end

@interface AntForestChangelogPanel : UIViewController
@end

@interface AntForestSettingsPanel : UIViewController <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UILabel *quietTipLabel;
@property (nonatomic, strong) UIButton *quietWindowButton;
@property (nonatomic, strong) UIButton *loveTreeButton;
@property (nonatomic, strong) UIButton *rewardButton;
@property (nonatomic, strong) UIButton *rainGrantButton;
@property (nonatomic, strong) UIButton *manorSettingsRowButton;
@property (nonatomic, strong) UIButton *reviveSettingsRowButton;
@property (nonatomic, strong) UILabel *speedModeDetailLabel;
@property (nonatomic, strong) UIButton *riskCooldownButton;
@property (nonatomic, strong) UIButton *villageStallHoursButton;
@property (nonatomic, strong) UIButton *shutdownRowButton;
@property (nonatomic, strong) UIButton *logLimitRowButton;
@property (nonatomic, strong) UIButton *dailyTasksRowButton;
@property (nonatomic, strong) UISwitch *dailyTasksSwitch;
@property (nonatomic, strong) UISwitch *lateNightSwitch;
@property (nonatomic, strong) UISwitch *shutdownSwitch;
@property (nonatomic, strong) UIView *tipCardView;
@property (nonatomic, strong) UIScrollView *settingsScrollView;
@property (nonatomic, strong) UIView *settingsContentView;
// v6.5.38: 设置页卡片拖拽排序（严格对照薛宇航3.3.2的抓点+快照+槽位+自动滚动机制）
@property (nonatomic, strong) NSMutableArray<UIView *> *settingsCards;   // 当前顺序的卡片
@property (nonatomic, weak) UIView *afDraggingCard;                      // 被拖起卡片
@property (nonatomic, assign) CGPoint afDragStartContentPoint;           // 长按起点(contentView坐标)
@property (nonatomic, assign) CGFloat afDragGrabOffsetY;                 // 抓点相对卡片顶部偏移(薛宇航grabOffsetY)
@property (nonatomic, assign) BOOL afDragMoved;                          // 是否真正拖动过
@property (nonatomic, assign) BOOL afDidReorder6538;                     // 本轮是否真正换位
@property (nonatomic, assign) NSUInteger afDragSlot;                     // 当前目标槽位(薛宇航slot)
@property (nonatomic, strong) NSArray<NSValue *> *afDragSlotFrames;      // 冻结的槽位快照(薛宇航snapshots)
@property (nonatomic, strong) NSTimer *afDragAutoScrollTimer;            // 边缘自动滚动timer
@property (nonatomic, assign) CGPoint afDragAutoScrollTouchPoint;        // 当前触点(tick读取)
@property (nonatomic, assign) BOOL settingsOrderInitialized6538;
// v6.5.41: 分组目录页过滤（0=全部原完整列表，1..7=只显示对应分组）
@property (nonatomic, assign) NSInteger afGroupFilter6541;
@property (nonatomic, copy) NSString *afGroupTitle6541;
@property (nonatomic, strong) NSDictionary<NSNumber *, NSArray<UIView *> *> *afGroupViews6541;
@end

@interface AntForestQuietWindowPanel : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@end

@interface AFRPCCapturePanel : UITableViewController
@end

// v6.5.38: 任务执行顺序页（严格对照薛宇航3.3.2 AFTaskOrderController）
// 系统原生 reorder 把手拖动，越靠上越先跑，下一轮串行链生效。纯调度顺序，不碰判据/风控。
@interface AFTaskOrderController6538 : UITableViewController
@property (nonatomic, strong) NSMutableArray<NSString *> *orderKeys;
@end

// v6.5.41: 设置页分组目录（参考安卓 ModelGroup 多级分组设计）
// 首页只显示分组入口，点进某组仅加载该组卡片；纯 UI 分组，不改任何发包判据与风控。
@interface AFSettingsDirectoryController6541 : UITableViewController
@end

@interface AntForestRainGrantPanel : UIViewController <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<NSString *> *friendIds;
@property (nonatomic, strong) NSArray<NSString *> *filteredFriendIds;
@property (nonatomic, strong) UISearchController *searchController;
@end
// v6.0.0 好友黑名单面板（来源 v5.2.3，套用知遥版 RainGrantPanel 模式）
@interface AntForestBlacklistPanel : UIViewController <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<NSString *> *friendIds;
@property (nonatomic, strong) NSArray<NSString *> *filteredFriendIds;
@property (nonatomic, strong) UISearchController *searchController;
@end

@interface AntForestManorHirePanel : UIViewController <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<NSString *> *friendIds;
@property (nonatomic, strong) NSArray<NSString *> *filteredFriendIds;
@property (nonatomic, strong) UISearchController *searchController;
@end

@interface AntForestWaterPanel : UIViewController <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<NSString *> *friendIds;
@property (nonatomic, strong) NSArray<NSString *> *filteredFriendIds;
@property (nonatomic, strong) UISearchController *searchController;
@end

@interface AntForestWaterSchedulePanel : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIDatePicker *picker;
@property (nonatomic, strong) UIButton *saveButton;
@property (nonatomic) NSInteger editingIndex;
@end

@implementation AntForestIntervalPanel
- (void)viewDidLoad {
    [super viewDidLoad];
    afThemeApply(self);
    UIButton *backButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [backButton setTitle:@"返回" forState:UIControlStateNormal];
    backButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    backButton.translatesAutoresizingMaskIntoConstraints = NO;
    [backButton addAction:[UIAction actionWithHandler:^(__unused UIAction *action) { [self dismissViewControllerAnimated:YES completion:nil]; }] forControlEvents:UIControlEventTouchUpInside];
    UILabel *title = [[UILabel alloc] init]; title.text = @"后台循环间隔"; title.font = [UIFont boldSystemFontOfSize:20]; title.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *hint = [[UILabel alloc] init]; hint.text = @"每隔设定时长自动巡检收能量、照看蚂蚁庄园并执行日常任务（需保持在森林页或配合真后台保活）"; hint.font = [UIFont systemFontOfSize:13]; hint.textColor = afMutedColor(); hint.numberOfLines = 0; hint.textAlignment = NSTextAlignmentCenter; hint.translatesAutoresizingMaskIntoConstraints = NO;
    UISlider *slider = [[UISlider alloc] init]; slider.minimumValue = 1; slider.maximumValue = 60; slider.value = [NSUserDefaults.standardUserDefaults integerForKey:@"backgroundIntervalMinutes"] ?: 5; slider.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *value = [[UILabel alloc] init]; value.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold]; value.textColor = afDeepTeal(); value.translatesAutoresizingMaskIntoConstraints = NO;
    void (^update)(void) = ^{ value.text = [NSString stringWithFormat:@"%d 分钟", (int)lroundf(slider.value)]; };
    update();
    [slider addAction:[UIAction actionWithHandler:^(__unused UIAction *action) { slider.value = roundf(slider.value); update(); }] forControlEvents:UIControlEventValueChanged];
    UIButton *save = [UIButton buttonWithType:UIButtonTypeSystem]; [save setTitle:@"保存" forState:UIControlStateNormal]; save.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold]; save.backgroundColor = afAccentGreen(); [save setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; save.layer.cornerRadius = 18; save.contentEdgeInsets = UIEdgeInsetsMake(10, 30, 10, 30); save.translatesAutoresizingMaskIntoConstraints = NO;
    [save addAction:[UIAction actionWithHandler:^(__unused UIAction *action) { NSInteger minutes = lroundf(slider.value); AntForestManager *manager = AntForestManager.sharedInstance; manager.collectInterval = minutes * 60; [NSUserDefaults.standardUserDefaults setInteger:minutes forKey:@"backgroundIntervalMinutes"]; if (manager.enableAutoCollect && manager.enableBackgroundLoop) [manager startAutoCollectTimerWithInterval:manager.collectInterval]; [self dismissViewControllerAnimated:YES completion:nil]; }] forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:backButton]; [self.view addSubview:title]; [self.view addSubview:hint]; [self.view addSubview:slider]; [self.view addSubview:value]; [self.view addSubview:save];
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:20], [title.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [backButton.centerYAnchor constraintEqualToAnchor:title.centerYAnchor], [backButton.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [hint.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:12], [hint.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24], [hint.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24],
        [value.topAnchor constraintEqualToAnchor:hint.bottomAnchor constant:18], [value.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [slider.topAnchor constraintEqualToAnchor:value.bottomAnchor constant:20], [slider.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:28], [slider.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-28],
        [save.topAnchor constraintEqualToAnchor:slider.bottomAnchor constant:24], [save.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
    ]];
}
@end

@implementation AntForestSchedulePanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"定时收取设置";
    self.editingIndex = NSNotFound;
    afThemeApply(self);

    UIView *enabledCard = [[UIView alloc] init]; afGlassCard(enabledCard, 20); enabledCard.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *enabledTitle = [[UILabel alloc] init]; enabledTitle.text = @"启用每日定时收取"; enabledTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold]; enabledTitle.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *enabledDetail = [[UILabel alloc] init]; enabledDetail.text = @"仅收取好友与自己的成熟能量"; enabledDetail.font = [UIFont systemFontOfSize:12]; enabledDetail.textColor = afMutedColor(); enabledDetail.translatesAutoresizingMaskIntoConstraints = NO;
    UISwitch *enabled = [[UISwitch alloc] init]; enabled.on = [AntForestManager sharedInstance].enableScheduledCollect; [enabled addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged]; afFixSwitchAutoLayoutSize(enabled);
    [enabledCard addSubview:enabledTitle]; [enabledCard addSubview:enabledDetail]; [enabledCard addSubview:enabled];

    self.picker = [[UIDatePicker alloc] init];
    self.picker.datePickerMode = UIDatePickerModeTime;
    if (@available(iOS 13.4, *)) {
        self.picker.preferredDatePickerStyle = UIDatePickerStyleCompact;
    }
    self.saveButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.saveButton setTitle:@"添加时间" forState:UIControlStateNormal];
    self.saveButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    self.saveButton.backgroundColor = afAccentGreen();
    [self.saveButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.saveButton.layer.cornerRadius = 10;
    self.saveButton.contentEdgeInsets = UIEdgeInsetsMake(6, 14, 6, 14);
    [self.saveButton addTarget:self action:@selector(addTime) forControlEvents:UIControlEventTouchUpInside];

    UIView *addCard = [[UIView alloc] init]; afGlassCard(addCard, 20); addCard.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *addTitle = [[UILabel alloc] init]; addTitle.text = @"添加定时收取时间"; addTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold]; addTitle.translatesAutoresizingMaskIntoConstraints = NO;
    UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[self.picker, self.saveButton]];
    bar.spacing = 16; bar.alignment = UIStackViewAlignmentCenter; bar.translatesAutoresizingMaskIntoConstraints = NO;
    [addCard addSubview:addTitle]; [addCard addSubview:bar];

    UILabel *sectionTitle = [[UILabel alloc] init]; sectionTitle.text = @"已添加的定时时间"; sectionTitle.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold]; sectionTitle.textColor = afMutedColor(); sectionTitle.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.dataSource = self; self.tableView.delegate = self; self.tableView.backgroundColor = [UIColor clearColor]; self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyLabel = [[UILabel alloc] init]; self.emptyLabel.text = @"尚未添加定时任务"; self.emptyLabel.font = [UIFont systemFontOfSize:14]; self.emptyLabel.textColor = afMutedColor(); self.emptyLabel.textAlignment = NSTextAlignmentCenter; self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:enabledCard]; [self.view addSubview:addCard]; [self.view addSubview:sectionTitle]; [self.view addSubview:self.tableView]; [self.view addSubview:self.emptyLabel];
    [NSLayoutConstraint activateConstraints:@[
        [enabledCard.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16], [enabledCard.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16], [enabledCard.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16], [enabledCard.heightAnchor constraintEqualToConstant:70],
        [enabledTitle.topAnchor constraintEqualToAnchor:enabledCard.topAnchor constant:14], [enabledTitle.leadingAnchor constraintEqualToAnchor:enabledCard.leadingAnchor constant:16],
        [enabledDetail.topAnchor constraintEqualToAnchor:enabledTitle.bottomAnchor constant:4], [enabledDetail.leadingAnchor constraintEqualToAnchor:enabledTitle.leadingAnchor],
        [enabled.centerYAnchor constraintEqualToAnchor:enabledCard.centerYAnchor], [enabled.trailingAnchor constraintEqualToAnchor:enabledCard.trailingAnchor constant:-16],
        [addCard.topAnchor constraintEqualToAnchor:enabledCard.bottomAnchor constant:12], [addCard.leadingAnchor constraintEqualToAnchor:enabledCard.leadingAnchor], [addCard.trailingAnchor constraintEqualToAnchor:enabledCard.trailingAnchor], [addCard.heightAnchor constraintEqualToConstant:74],
        [addTitle.topAnchor constraintEqualToAnchor:addCard.topAnchor constant:12], [addTitle.leadingAnchor constraintEqualToAnchor:addCard.leadingAnchor constant:16],
        [bar.topAnchor constraintEqualToAnchor:addTitle.bottomAnchor constant:6], [bar.leadingAnchor constraintEqualToAnchor:addCard.leadingAnchor constant:16],
        [sectionTitle.topAnchor constraintEqualToAnchor:addCard.bottomAnchor constant:18], [sectionTitle.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [self.tableView.topAnchor constraintEqualToAnchor:sectionTitle.bottomAnchor constant:2],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.emptyLabel.topAnchor constraintEqualToAnchor:sectionTitle.bottomAnchor constant:38], [self.emptyLabel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
    ]];
    [self updateEmptyState];
}

- (void)close {
    if (self.navigationController.viewControllers.count > 1) [self.navigationController popViewControllerAnimated:YES];
    else [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)updateEmptyState { self.emptyLabel.hidden = [AntForestManager sharedInstance].scheduledTimes.count > 0; }
- (void)toggle:(UISwitch *)sender {
    AntForestManager *manager = AntForestManager.sharedInstance;
    manager.enableScheduledCollect = sender.on;
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableScheduledCollect"];
    if (sender.on) [manager startScheduledCollectTimer]; else { [manager.scheduledCollectTimer invalidate]; manager.scheduledCollectTimer = nil; }
}
- (void)addTime {
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init]; formatter.dateFormat = @"HH:mm";
    NSString *time = [formatter stringFromDate:self.picker.date];
    NSMutableArray *times = [[AntForestManager sharedInstance].scheduledTimes mutableCopy] ?: NSMutableArray.array;
    if (self.editingIndex != NSNotFound) [times removeObjectAtIndex:self.editingIndex];
    if (![times containsObject:time]) [times addObject:time];
    [times sortUsingSelector:@selector(compare:)];
    [AntForestManager sharedInstance].scheduledTimes = times;
    [NSUserDefaults.standardUserDefaults setObject:times forKey:@"scheduledCollectTimes"];
    self.editingIndex = NSNotFound;
    [self.saveButton setTitle:@"添加时间" forState:UIControlStateNormal];
    [self.tableView reloadData];
    [self updateEmptyState];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return [AntForestManager sharedInstance].scheduledTimes.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"time"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"time"];
    NSString *timeStr = [AntForestManager sharedInstance].scheduledTimes[indexPath.row];
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:timeStr attributes:@{
        NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:18 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: afInkColor()
    }];
    NSAttributedString *hint = [[NSAttributedString alloc] initWithString:@"   点击修改" attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightRegular],
        NSForegroundColorAttributeName: afMutedColor()
    }];
    [attr appendAttributedString:hint];
    cell.textLabel.attributedText = attr;
    cell.imageView.image = [UIImage systemImageNamed:@"clock.fill"];
    cell.imageView.tintColor = afDeepTeal();
    
    UIButton *trashBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    trashBtn.frame = CGRectMake(0, 0, 36, 36);
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightRegular];
    [trashBtn setImage:[UIImage systemImageNamed:@"trash" withConfiguration:config] forState:UIControlStateNormal];
    trashBtn.tintColor = [UIColor colorWithRed:0.90 green:0.25 blue:0.25 alpha:1.0];
    trashBtn.tag = indexPath.row;
    [trashBtn addTarget:self action:@selector(handleDeleteButton:) forControlEvents:UIControlEventTouchUpInside];
    cell.accessoryView = trashBtn;
    return cell;
}
- (void)handleDeleteButton:(UIButton *)sender {
    NSInteger row = sender.tag;
    NSMutableArray *times = [[AntForestManager sharedInstance].scheduledTimes mutableCopy];
    if (row < times.count) {
        [times removeObjectAtIndex:row];
        [AntForestManager sharedInstance].scheduledTimes = times;
        [NSUserDefaults.standardUserDefaults setObject:times forKey:@"scheduledCollectTimes"];
        [self.tableView reloadData];
        [self updateEmptyState];
    }
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSString *currentTime = [AntForestManager sharedInstance].scheduledTimes[indexPath.row];
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"HH:mm";
    NSDate *currentDate = [formatter dateFromString:currentTime] ?: [NSDate date];
    
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"修改定时收取时间"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    UIViewController *vc = [[UIViewController alloc] init];
    vc.preferredContentSize = CGSizeMake(270, 160);
    UIDatePicker *picker = [[UIDatePicker alloc] initWithFrame:CGRectMake(0, 0, 270, 160)];
    picker.datePickerMode = UIDatePickerModeTime;
    if (@available(iOS 13.4, *)) {
        picker.preferredDatePickerStyle = UIDatePickerStyleWheels;
    }
    picker.date = currentDate;
    [vc.view addSubview:picker];
    [alert setValue:vc forKey:@"contentViewController"];
    
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存修改" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *newTime = [formatter stringFromDate:picker.date];
        NSMutableArray *times = [[AntForestManager sharedInstance].scheduledTimes mutableCopy] ?: NSMutableArray.array;
        if (indexPath.row < times.count) {
            [times removeObjectAtIndex:indexPath.row];
        }
        if (![times containsObject:newTime]) {
            [times addObject:newTime];
        }
        [times sortUsingSelector:@selector(compare:)];
        [AntForestManager sharedInstance].scheduledTimes = times;
        [NSUserDefaults.standardUserDefaults setObject:times forKey:@"scheduledCollectTimes"];
        [weakSelf.tableView reloadData];
        [weakSelf updateEmptyState];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (style != UITableViewCellEditingStyleDelete) return;
    NSMutableArray *times = [[AntForestManager sharedInstance].scheduledTimes mutableCopy]; [times removeObjectAtIndex:indexPath.row]; [AntForestManager sharedInstance].scheduledTimes = times; [NSUserDefaults.standardUserDefaults setObject:times forKey:@"scheduledCollectTimes"]; [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
    [self updateEmptyState];
}
@end

@implementation AntForestWaterSchedulePanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"定时浇水设置";
    self.editingIndex = NSNotFound;
    afThemeApply(self);
    
    UIView *addCard = [[UIView alloc] init]; afGlassCard(addCard, 20); addCard.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *addTitle = [[UILabel alloc] init]; addTitle.text = @"添加定时浇水时间"; addTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold]; addTitle.translatesAutoresizingMaskIntoConstraints = NO;
    
    self.picker = [[UIDatePicker alloc] init]; self.picker.datePickerMode = UIDatePickerModeTime;
    if (@available(iOS 13.4, *)) {
        self.picker.preferredDatePickerStyle = UIDatePickerStyleCompact;
    }
    self.saveButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.saveButton setTitle:@"添加时间" forState:UIControlStateNormal];
    self.saveButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    self.saveButton.backgroundColor = afAccentGreen();
    [self.saveButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.saveButton.layer.cornerRadius = 10;
    self.saveButton.contentEdgeInsets = UIEdgeInsetsMake(6, 14, 6, 14);
    [self.saveButton addTarget:self action:@selector(addTime) forControlEvents:UIControlEventTouchUpInside];
    
    UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[self.picker, self.saveButton]];
    bar.spacing = 16; bar.alignment = UIStackViewAlignmentCenter; bar.translatesAutoresizingMaskIntoConstraints = NO;
    [addCard addSubview:addTitle]; [addCard addSubview:bar];
    
    UILabel *sectionTitle = [[UILabel alloc] init]; sectionTitle.text = @"已添加的定时时间"; sectionTitle.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold]; sectionTitle.textColor = afMutedColor(); sectionTitle.translatesAutoresizingMaskIntoConstraints = NO;
    
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.dataSource = self; self.tableView.delegate = self; self.tableView.backgroundColor = [UIColor clearColor]; self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    
    [self.view addSubview:addCard]; [self.view addSubview:sectionTitle]; [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [addCard.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16],
        [addCard.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [addCard.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [addCard.heightAnchor constraintEqualToConstant:74],
        [addTitle.topAnchor constraintEqualToAnchor:addCard.topAnchor constant:12],
        [addTitle.leadingAnchor constraintEqualToAnchor:addCard.leadingAnchor constant:16],
        [bar.topAnchor constraintEqualToAnchor:addTitle.bottomAnchor constant:6],
        [bar.leadingAnchor constraintEqualToAnchor:addCard.leadingAnchor constant:16],
        [sectionTitle.topAnchor constraintEqualToAnchor:addCard.bottomAnchor constant:18],
        [sectionTitle.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [self.tableView.topAnchor constraintEqualToAnchor:sectionTitle.bottomAnchor constant:2],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (void)close { [self.navigationController popViewControllerAnimated:YES]; }
- (void)addTime {
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init]; formatter.dateFormat = @"HH:mm";
    NSString *time = [formatter stringFromDate:self.picker.date];
    NSMutableArray *times = [AntForestManager.sharedInstance.waterScheduledTimes mutableCopy] ?: NSMutableArray.array;
    if (self.editingIndex != NSNotFound) [times removeObjectAtIndex:self.editingIndex];
    if (![times containsObject:time]) [times addObject:time];
    [times sortUsingSelector:@selector(compare:)];
    AntForestManager.sharedInstance.waterScheduledTimes = times;
    [NSUserDefaults.standardUserDefaults setObject:times forKey:@"waterScheduledTimes"];
    self.editingIndex = NSNotFound;
    [self.saveButton setTitle:@"添加时间" forState:UIControlStateNormal];
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return AntForestManager.sharedInstance.waterScheduledTimes.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"waterTime"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"waterTime"];
    NSString *timeStr = AntForestManager.sharedInstance.waterScheduledTimes[indexPath.row];
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:timeStr attributes:@{
        NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:18 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: afInkColor()
    }];
    NSAttributedString *hint = [[NSAttributedString alloc] initWithString:@"   点击修改" attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightRegular],
        NSForegroundColorAttributeName: afMutedColor()
    }];
    [attr appendAttributedString:hint];
    cell.textLabel.attributedText = attr;
    cell.imageView.image = [UIImage systemImageNamed:@"clock.fill"];
    cell.imageView.tintColor = afDeepTeal();
    
    UIButton *trashBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    trashBtn.frame = CGRectMake(0, 0, 36, 36);
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightRegular];
    [trashBtn setImage:[UIImage systemImageNamed:@"trash" withConfiguration:config] forState:UIControlStateNormal];
    trashBtn.tintColor = [UIColor colorWithRed:0.90 green:0.25 blue:0.25 alpha:1.0];
    trashBtn.tag = indexPath.row;
    [trashBtn addTarget:self action:@selector(handleDeleteButton:) forControlEvents:UIControlEventTouchUpInside];
    cell.accessoryView = trashBtn;
    return cell;
}
- (void)handleDeleteButton:(UIButton *)sender {
    NSInteger row = sender.tag;
    NSMutableArray *times = [AntForestManager.sharedInstance.waterScheduledTimes mutableCopy];
    if (row < times.count) {
        [times removeObjectAtIndex:row];
        AntForestManager.sharedInstance.waterScheduledTimes = times;
        [NSUserDefaults.standardUserDefaults setObject:times forKey:@"waterScheduledTimes"];
        [self.tableView reloadData];
    }
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSString *currentTime = AntForestManager.sharedInstance.waterScheduledTimes[indexPath.row];
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"HH:mm";
    NSDate *currentDate = [formatter dateFromString:currentTime] ?: [NSDate date];
    
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"修改定时浇水时间"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    UIViewController *vc = [[UIViewController alloc] init];
    vc.preferredContentSize = CGSizeMake(270, 160);
    UIDatePicker *picker = [[UIDatePicker alloc] initWithFrame:CGRectMake(0, 0, 270, 160)];
    picker.datePickerMode = UIDatePickerModeTime;
    if (@available(iOS 13.4, *)) {
        picker.preferredDatePickerStyle = UIDatePickerStyleWheels;
    }
    picker.date = currentDate;
    [vc.view addSubview:picker];
    [alert setValue:vc forKey:@"contentViewController"];
    
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存修改" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *newTime = [formatter stringFromDate:picker.date];
        NSMutableArray *times = [AntForestManager.sharedInstance.waterScheduledTimes mutableCopy] ?: NSMutableArray.array;
        if (indexPath.row < times.count) {
            [times removeObjectAtIndex:indexPath.row];
        }
        if (![times containsObject:newTime]) {
            [times addObject:newTime];
        }
        [times sortUsingSelector:@selector(compare:)];
        AntForestManager.sharedInstance.waterScheduledTimes = times;
        [NSUserDefaults.standardUserDefaults setObject:times forKey:@"waterScheduledTimes"];
        [weakSelf.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (style != UITableViewCellEditingStyleDelete) return;
    NSMutableArray *times = [AntForestManager.sharedInstance.waterScheduledTimes mutableCopy]; [times removeObjectAtIndex:indexPath.row]; AntForestManager.sharedInstance.waterScheduledTimes = times; [NSUserDefaults.standardUserDefaults setObject:times forKey:@"waterScheduledTimes"]; [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
}
@end

@implementation AntForestWaterPanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"好友浇水设置";
    afThemeApply(self);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"开始浇水" style:UIBarButtonItemStyleDone target:self action:@selector(confirmStart)];
    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil]; self.searchController.searchResultsUpdater = self; self.searchController.obscuresBackgroundDuringPresentation = NO; self.searchController.searchBar.placeholder = @"搜索好友"; self.navigationItem.searchController = self.searchController;
    
    UIView *options = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 300)];
    
    UIView *card1 = [[UIView alloc] init];
    afGlassCard(card1, 20);
    card1.translatesAutoresizingMaskIntoConstraints = NO;
    
    UILabel *launchLabel = [[UILabel alloc] init]; launchLabel.text = @"打开蚂蚁森林自动浇水"; launchLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]; launchLabel.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *launchDetail = [[UILabel alloc] init]; launchDetail.text = @"进入森林首页时触发一次"; launchDetail.font = [UIFont systemFontOfSize:12]; launchDetail.textColor = afMutedColor(); launchDetail.translatesAutoresizingMaskIntoConstraints = NO;
    UISwitch *launchSwitch = [[UISwitch alloc] init]; launchSwitch.on = AntForestManager.sharedInstance.enableWaterOnLaunch; [launchSwitch addTarget:self action:@selector(toggleWaterOnLaunch:) forControlEvents:UIControlEventValueChanged]; afFixSwitchAutoLayoutSize(launchSwitch);
    
    UIView *div1 = [[UIView alloc] init]; div1.backgroundColor = UIColor.systemGray5Color; div1.translatesAutoresizingMaskIntoConstraints = NO;
    
    UILabel *autoLabel = [[UILabel alloc] init]; autoLabel.text = @"启用定时自动浇水"; autoLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]; autoLabel.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *autoDetail = [[UILabel alloc] init]; autoDetail.text = @"按设定时刻在后台定时浇水"; autoDetail.font = [UIFont systemFontOfSize:12]; autoDetail.textColor = afMutedColor(); autoDetail.translatesAutoresizingMaskIntoConstraints = NO;
    UISwitch *autoSwitch = [[UISwitch alloc] init]; autoSwitch.on = AntForestManager.sharedInstance.enableAutoWater; [autoSwitch addTarget:self action:@selector(toggleAutoWater:) forControlEvents:UIControlEventValueChanged]; afFixSwitchAutoLayoutSize(autoSwitch);
    
    UIView *div1b = [[UIView alloc] init]; div1b.backgroundColor = UIColor.systemGray5Color; div1b.translatesAutoresizingMaskIntoConstraints = NO;
    
    UILabel *remindLabel = [[UILabel alloc] init]; remindLabel.text = @"提醒对方来收"; remindLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]; remindLabel.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *remindDetail = [[UILabel alloc] init]; remindDetail.text = @"浇水后发送支付宝聊天提醒消息（sendChat=Y）"; remindDetail.font = [UIFont systemFontOfSize:12]; remindDetail.textColor = afMutedColor(); remindDetail.translatesAutoresizingMaskIntoConstraints = NO;
    UISwitch *remindSwitch = [[UISwitch alloc] init]; remindSwitch.on = AntForestManager.sharedInstance.waterReminderEnabled; [remindSwitch addTarget:self action:@selector(toggleReminder:) forControlEvents:UIControlEventValueChanged]; afFixSwitchAutoLayoutSize(remindSwitch);
    
    [card1 addSubview:launchLabel]; [card1 addSubview:launchDetail]; [card1 addSubview:launchSwitch];
    [card1 addSubview:div1];
    [card1 addSubview:autoLabel]; [card1 addSubview:autoDetail]; [card1 addSubview:autoSwitch];
    [card1 addSubview:div1b];
    [card1 addSubview:remindLabel]; [card1 addSubview:remindDetail]; [card1 addSubview:remindSwitch];
    
    UIView *card2 = [[UIView alloc] init];
    afGlassCard(card2, 20);
    card2.translatesAutoresizingMaskIntoConstraints = NO;
    
    UILabel *amountTitle = [[UILabel alloc] init]; amountTitle.text = @"每次浇水量"; amountTitle.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]; amountTitle.translatesAutoresizingMaskIntoConstraints = NO;
    UISegmentedControl *amount = [[UISegmentedControl alloc] initWithItems:@[@"10g", @"18g", @"33g", @"66g"]];
    NSInteger index = MAX(0, MIN(3, AntForestManager.sharedInstance.waterEnergyId - 39));
    amount.selectedSegmentIndex = index;
    [amount addTarget:self action:@selector(changeAmount:) forControlEvents:UIControlEventValueChanged];
    afStyleSegmented(amount);
    amount.translatesAutoresizingMaskIntoConstraints = NO;
    
    UIView *div2 = [[UIView alloc] init]; div2.backgroundColor = UIColor.systemGray5Color; div2.translatesAutoresizingMaskIntoConstraints = NO;
    
    UIButton *scheduleBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [scheduleBtn setTitle:@"定时浇水设置" forState:UIControlStateNormal];
    scheduleBtn.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    scheduleBtn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [scheduleBtn addTarget:self action:@selector(showSchedule) forControlEvents:UIControlEventTouchUpInside];
    scheduleBtn.translatesAutoresizingMaskIntoConstraints = NO;
    
    UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
    chevron.tintColor = UIColor.systemGray3Color;
    chevron.translatesAutoresizingMaskIntoConstraints = NO;
    
    [card2 addSubview:amountTitle]; [card2 addSubview:amount];
    [card2 addSubview:div2];
    [card2 addSubview:scheduleBtn]; [card2 addSubview:chevron];
    
    [options addSubview:card1]; [options addSubview:card2];
    
    [NSLayoutConstraint activateConstraints:@[
        [card1.topAnchor constraintEqualToAnchor:options.topAnchor constant:10],
        [card1.leadingAnchor constraintEqualToAnchor:options.leadingAnchor constant:16],
        [card1.trailingAnchor constraintEqualToAnchor:options.trailingAnchor constant:-16],
        [card1.heightAnchor constraintEqualToConstant:180],
        
        [launchLabel.topAnchor constraintEqualToAnchor:card1.topAnchor constant:12],
        [launchLabel.leadingAnchor constraintEqualToAnchor:card1.leadingAnchor constant:16],
        [launchDetail.topAnchor constraintEqualToAnchor:launchLabel.bottomAnchor constant:3],
        [launchDetail.leadingAnchor constraintEqualToAnchor:launchLabel.leadingAnchor],
        [launchSwitch.centerYAnchor constraintEqualToAnchor:launchLabel.bottomAnchor constant:1],
        [launchSwitch.trailingAnchor constraintEqualToAnchor:card1.trailingAnchor constant:-16],
        
        [div1.topAnchor constraintEqualToAnchor:card1.topAnchor constant:60],
        [div1.leadingAnchor constraintEqualToAnchor:card1.leadingAnchor constant:16],
        [div1.trailingAnchor constraintEqualToAnchor:card1.trailingAnchor constant:-16],
        [div1.heightAnchor constraintEqualToConstant:1],
        
        [autoLabel.topAnchor constraintEqualToAnchor:div1.bottomAnchor constant:10],
        [autoLabel.leadingAnchor constraintEqualToAnchor:card1.leadingAnchor constant:16],
        [autoDetail.topAnchor constraintEqualToAnchor:autoLabel.bottomAnchor constant:3],
        [autoDetail.leadingAnchor constraintEqualToAnchor:autoLabel.leadingAnchor],
        [autoSwitch.centerYAnchor constraintEqualToAnchor:autoLabel.bottomAnchor constant:1],
        [autoSwitch.trailingAnchor constraintEqualToAnchor:card1.trailingAnchor constant:-16],
        
        [div1b.topAnchor constraintEqualToAnchor:card1.topAnchor constant:120],
        [div1b.leadingAnchor constraintEqualToAnchor:card1.leadingAnchor constant:16],
        [div1b.trailingAnchor constraintEqualToAnchor:card1.trailingAnchor constant:-16],
        [div1b.heightAnchor constraintEqualToConstant:1],
        
        [remindLabel.topAnchor constraintEqualToAnchor:div1b.bottomAnchor constant:10],
        [remindLabel.leadingAnchor constraintEqualToAnchor:card1.leadingAnchor constant:16],
        [remindDetail.topAnchor constraintEqualToAnchor:remindLabel.bottomAnchor constant:3],
        [remindDetail.leadingAnchor constraintEqualToAnchor:remindLabel.leadingAnchor],
        [remindSwitch.centerYAnchor constraintEqualToAnchor:remindLabel.bottomAnchor constant:1],
        [remindSwitch.trailingAnchor constraintEqualToAnchor:card1.trailingAnchor constant:-16],
        
        [card2.topAnchor constraintEqualToAnchor:card1.bottomAnchor constant:10],
        [card2.leadingAnchor constraintEqualToAnchor:options.leadingAnchor constant:16],
        [card2.trailingAnchor constraintEqualToAnchor:options.trailingAnchor constant:-16],
        [card2.heightAnchor constraintEqualToConstant:98],
        
        [amountTitle.topAnchor constraintEqualToAnchor:card2.topAnchor constant:12],
        [amountTitle.leadingAnchor constraintEqualToAnchor:card2.leadingAnchor constant:16],
        [amount.centerYAnchor constraintEqualToAnchor:amountTitle.centerYAnchor],
        [amount.trailingAnchor constraintEqualToAnchor:card2.trailingAnchor constant:-16],
        [amount.widthAnchor constraintEqualToConstant:200],
        
        [div2.topAnchor constraintEqualToAnchor:card2.topAnchor constant:48],
        [div2.leadingAnchor constraintEqualToAnchor:card2.leadingAnchor constant:16],
        [div2.trailingAnchor constraintEqualToAnchor:card2.trailingAnchor constant:-16],
        [div2.heightAnchor constraintEqualToConstant:1],
        
        [scheduleBtn.topAnchor constraintEqualToAnchor:div2.bottomAnchor constant:8],
        [scheduleBtn.leadingAnchor constraintEqualToAnchor:card2.leadingAnchor constant:16],
        [scheduleBtn.trailingAnchor constraintEqualToAnchor:card2.trailingAnchor constant:-36],
        [scheduleBtn.heightAnchor constraintEqualToConstant:34],
        
        [chevron.centerYAnchor constraintEqualToAnchor:scheduleBtn.centerYAnchor],
        [chevron.trailingAnchor constraintEqualToAnchor:card2.trailingAnchor constant:-16],
    ]];
    
    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped]; self.tableView.dataSource = self; self.tableView.delegate = self; self.tableView.tableHeaderView = options; self.tableView.allowsMultipleSelection = YES; self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView]; [NSLayoutConstraint activateConstraints:@[[self.tableView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor], [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor], [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor], [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]]];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadFriends) name:@"WaterFriendListUpdated" object:nil];
    [self reloadFriends];
}

static NSCache<NSString *, UIImage *> *portFriendAvatarCache(void) {
    static NSCache<NSString *, UIImage *> *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 400;
    });
    return cache;
}

static UIImage *portCircularImageFrom(UIImage *source, CGFloat size) {
    if (!source) return nil;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
    CGRect rect = CGRectMake(0, 0, size, size);
    [[UIBezierPath bezierPathWithOvalInRect:rect] addClip];
    [source drawInRect:rect];
    UIImage *rounded = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return rounded;
}

static UIImage *portFriendAvatarPlaceholder(void) {
    static UIImage *placeholder = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGFloat size = 34.0;
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
        CGRect rect = CGRectMake(0, 0, size, size);
        [[UIColor colorWithRed:0.89 green:0.95 blue:0.91 alpha:1.0] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:rect] fill];
        UIImage *sym = [UIImage systemImageNamed:@"person.fill"];
        if (sym) {
            UIImage *tinted = [sym imageWithTintColor:[UIColor colorWithRed:0.15 green:0.46 blue:0.28 alpha:1.0] renderingMode:UIImageRenderingModeAlwaysOriginal];
            [tinted drawInRect:CGRectMake(8, 8, size - 16, size - 16)];
        }
        placeholder = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    });
    return placeholder;
}

static const void *kPortFriendCellUidKey = &kPortFriendCellUidKey;

static void portConfigureFriendPickerCell(UITableViewCell *cell, NSString *uid, BOOL selected) {
    AntForestManager *manager = AntForestManager.sharedInstance;
    NSString *fullName = [manager friendDisplayNameForUser:uid];
    cell.textLabel.text = fullName.length ? fullName : @"好友";
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    cell.textLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    cell.accessoryType = selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    objc_setAssociatedObject(cell, kPortFriendCellUidKey, uid, OBJC_ASSOCIATION_COPY_NONATOMIC);
    
    NSString *avatarUrl = [manager avatarURLForUser:uid];
    if (avatarUrl.length) {
        UIImage *cached = [portFriendAvatarCache() objectForKey:avatarUrl];
        if (cached) {
            cell.imageView.image = cached;
            return;
        }
        cell.imageView.image = portFriendAvatarPlaceholder();
        NSURL *url = [NSURL URLWithString:avatarUrl];
        if (url) {
            __weak UITableViewCell *weakCell = cell;
            NSString *expectedUid = [uid copy];
            NSString *cacheKey = [avatarUrl copy];
            [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
                if (error || !data.length) return;
                UIImage *raw = [UIImage imageWithData:data];
                UIImage *rounded = portCircularImageFrom(raw, 34.0);
                if (!rounded) return;
                [portFriendAvatarCache() setObject:rounded forKey:cacheKey];
                dispatch_async(dispatch_get_main_queue(), ^{
                    UITableViewCell *strongCell = weakCell;
                    if (!strongCell) return;
                    NSString *currentUid = objc_getAssociatedObject(strongCell, kPortFriendCellUidKey);
                    if ([currentUid isEqualToString:expectedUid]) {
                        strongCell.imageView.image = rounded;
                        [strongCell setNeedsLayout];
                    }
                });
            }] resume];
            return;
        }
    }
    cell.imageView.image = portFriendAvatarPlaceholder();
}

static NSArray<NSString *> *portSortedFriendIdsForSelection(NSArray<NSString *> *selectedIds, BOOL includeRankOrder) {
    AntForestManager *manager = AntForestManager.sharedInstance;
    NSMutableSet<NSString *> *candidateSet = [NSMutableSet set];
    for (NSString *uid in manager.friendsRank.allKeys) {
        if (uid.length && ![uid isEqualToString:manager.myUserId]) [candidateSet addObject:uid];
    }
    for (NSString *uid in manager.friendsName.allKeys) {
        if (uid.length && ![uid isEqualToString:manager.myUserId]) [candidateSet addObject:uid];
    }
    for (NSString *uid in selectedIds) {
        if (uid.length && ![uid isEqualToString:manager.myUserId]) [candidateSet addObject:uid];
    }
    NSMutableArray<NSString *> *ids = [NSMutableArray array];
    for (NSString *uid in candidateSet) {
        NSString *name = [manager friendDisplayNameForUser:uid];
        BOOL hasRealName = (name.length > 0 && ![name isEqualToString:@"好友"] && ![name isEqualToString:uid]);
        if (hasRealName || [selectedIds containsObject:uid] || [manager.friendsRank objectForKey:uid] != nil) {
            [ids addObject:uid];
        }
    }
    [ids sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        BOOL selA = [selectedIds containsObject:a];
        BOOL selB = [selectedIds containsObject:b];
        if (selA != selB) return selA ? NSOrderedAscending : NSOrderedDescending;
        NSString *nameA = [manager friendDisplayNameForUser:a] ?: @"";
        NSString *nameB = [manager friendDisplayNameForUser:b] ?: @"";
        BOOL realA = (nameA.length > 0 && ![nameA isEqualToString:@"好友"]);
        BOOL realB = (nameB.length > 0 && ![nameB isEqualToString:@"好友"]);
        if (realA != realB) return realA ? NSOrderedAscending : NSOrderedDescending;
        if (includeRankOrder) {
            NSInteger rA = manager.friendsRank[a] ? [manager.friendsRank[a] integerValue] : NSIntegerMax;
            NSInteger rB = manager.friendsRank[b] ? [manager.friendsRank[b] integerValue] : NSIntegerMax;
            if (rA != rB) return rA < rB ? NSOrderedAscending : NSOrderedDescending;
        }
        return [nameA localizedCompare:nameB];
    }];
    return ids;
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reloadFriends]; [AntForestManager.sharedInstance ensureFriendProfilesLoaded]; }
- (void)reloadFriends {
    AntForestManager *manager = AntForestManager.sharedInstance;
    self.friendIds = portSortedFriendIdsForSelection(manager.waterFriendIds, YES);
    [self updateSearchResultsForSearchController:self.searchController];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    NSString *query = searchController.searchBar.text.lowercaseString;
    AntForestManager *manager = AntForestManager.sharedInstance;
    self.filteredFriendIds = query.length ? [self.friendIds filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *uid, __unused NSDictionary *bindings) {
        NSString *name = [manager friendDisplayNameForUser:uid] ?: @"";
        return [name.lowercaseString containsString:query];
    }]] : self.friendIds;
    [self.tableView reloadData];
}
- (void)refreshFriends { [AntForestManager.sharedInstance refreshWaterFriends]; }
- (void)toggleWaterOnLaunch:(UISwitch *)sender { AntForestManager.sharedInstance.enableWaterOnLaunch = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableWaterOnLaunch"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"收取 · 打开蚂蚁森林自动浇水已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleAutoWater:(UISwitch *)sender { AntForestManager *m = AntForestManager.sharedInstance; m.enableAutoWater = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoWater"]; if (sender.on) [m startScheduledWaterTimer]; else { [m.scheduledWaterTimer invalidate]; m.scheduledWaterTimer = nil; } }
- (void)changeAmount:(UISegmentedControl *)sender { AntForestManager.sharedInstance.waterEnergyId = 39 + sender.selectedSegmentIndex; [NSUserDefaults.standardUserDefaults setInteger:AntForestManager.sharedInstance.waterEnergyId forKey:@"waterEnergyId"]; }
- (void)toggleReminder:(UISwitch *)sender { AntForestManager.sharedInstance.waterReminderEnabled = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"waterReminderEnabled"]; }
- (void)showSchedule { [self.navigationController pushViewController:[[AntForestWaterSchedulePanel alloc] init] animated:YES]; }
- (void)confirmStart {
    AntForestManager *manager = AntForestManager.sharedInstance;
    NSUInteger count = manager.waterFriendIds.count; NSInteger grams = manager.waterGrams;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"确认开始浇水？" message:[NSString stringWithFormat:@"已选 %lu 位好友，按每人最多 3 次、每次 %ld g 计算，最多消耗 %ld g。", (unsigned long)count, (long)grams, (long)(count * 3 * grams)] preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"开始浇水" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) { [manager startWateringSelectedFriendsWithReason:@"手动浇水"]; }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.filteredFriendIds.count; }
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section { return 46; }
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, 46)];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 7, header.bounds.size.width - 110, 32)]; title.autoresizingMask = UIViewAutoresizingFlexibleWidth; title.text = [NSString stringWithFormat:@"好友列表（已选 %lu 位）", (unsigned long)AntForestManager.sharedInstance.waterFriendIds.count]; title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]; title.textColor = afMutedColor();
    UIButton *refresh = [UIButton buttonWithType:UIButtonTypeSystem]; refresh.frame = CGRectMake(header.bounds.size.width - 84, 4, 68, 36); refresh.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin; [refresh setTitle:@"刷新" forState:UIControlStateNormal]; refresh.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold]; [refresh addTarget:self action:@selector(refreshFriends) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:title]; [header addSubview:refresh]; return header;
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath { return 50; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"waterFriend"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"waterFriend"];
    NSString *uid = self.filteredFriendIds[indexPath.row];
    portConfigureFriendPickerCell(cell, uid, [AntForestManager.sharedInstance.waterFriendIds containsObject:uid]);
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    NSString *uid = self.filteredFriendIds[indexPath.row]; NSMutableArray *selected = [AntForestManager.sharedInstance.waterFriendIds mutableCopy] ?: NSMutableArray.array; if ([selected containsObject:uid]) [selected removeObject:uid]; else [selected addObject:uid]; AntForestManager.sharedInstance.waterFriendIds = selected; [NSUserDefaults.standardUserDefaults setObject:selected forKey:@"waterFriendIds"]; [tableView deselectRowAtIndexPath:indexPath animated:YES]; [self.tableView reloadData];
}
@end

static void portInstallTableHeaderTip(UITableView *tableView, NSString *text) {
    UIView *tipWrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, MAX(tableView.bounds.size.width, 320), 60)];
    tipWrap.backgroundColor = UIColor.clearColor;
    UILabel *tip = [[UILabel alloc] init];
    tip.tag = 9901;
    tip.translatesAutoresizingMaskIntoConstraints = NO;
    tip.numberOfLines = 0;
    tip.lineBreakMode = NSLineBreakByWordWrapping;
    tip.font = [UIFont systemFontOfSize:12];
    tip.textColor = afMutedColor();
    tip.text = text;
    [tipWrap addSubview:tip];
    [NSLayoutConstraint activateConstraints:@[
        [tip.topAnchor constraintEqualToAnchor:tipWrap.topAnchor constant:10],
        [tip.leadingAnchor constraintEqualToAnchor:tipWrap.leadingAnchor constant:20],
        [tip.trailingAnchor constraintEqualToAnchor:tipWrap.trailingAnchor constant:-20],
        [tip.bottomAnchor constraintEqualToAnchor:tipWrap.bottomAnchor constant:-6],
    ]];
    tableView.tableHeaderView = tipWrap;
}

static void portLayoutTableHeaderTip(UITableView *tableView) {
    UIView *header = tableView.tableHeaderView;
    if (!header) return;
    CGFloat targetWidth = tableView.bounds.size.width;
    if (targetWidth <= 0) return;
    UILabel *tip = [header viewWithTag:9901];
    if ([tip isKindOfClass:UILabel.class]) {
        tip.preferredMaxLayoutWidth = MAX(100, targetWidth - 40);
    }
    CGSize fit = [header systemLayoutSizeFittingSize:CGSizeMake(targetWidth, UILayoutFittingCompressedSize.height)
                       withHorizontalFittingPriority:UILayoutPriorityRequired
                             verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    CGFloat targetHeight = ceil(fit.height);
    if (fabs(header.frame.size.width - targetWidth) > 0.5 || fabs(header.frame.size.height - targetHeight) > 0.5) {
        header.frame = CGRectMake(0, 0, targetWidth, targetHeight);
        tableView.tableHeaderView = header;
    }
}

@implementation AntForestRainGrantPanel
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"能量雨赠送好友";
    afThemeApply(self);
    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.obscuresBackgroundDuringPresentation = NO;
    self.searchController.searchResultsUpdater = self;
    self.searchController.searchBar.placeholder = @"搜索好友昵称";
    self.navigationItem.searchController = self.searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;
    
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    
    portInstallTableHeaderTip(self.tableView, @"严格仅向下方勾选的好友赠送能量雨机会以获取第 2 场；若未勾选任何好友，则只自动收取自己的第 1 场，绝不误送。");
    
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reloadFriends) name:@"WaterFriendListUpdated" object:nil];
    [self reloadFriends];
    if (!self.friendIds.count) {
        [AntForestManager.sharedInstance refreshWaterFriends];
    }
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    portLayoutTableHeaderTip(self.tableView);
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reloadFriends]; [AntForestManager.sharedInstance ensureFriendProfilesLoaded]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)reloadFriends {
    AntForestManager *manager = AntForestManager.sharedInstance;
    self.friendIds = portSortedFriendIdsForSelection(manager.energyRainGrantFriends, NO);
    [self updateSearchResultsForSearchController:self.searchController];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    NSString *query = searchController.searchBar.text.lowercaseString;
    AntForestManager *manager = AntForestManager.sharedInstance;
    self.filteredFriendIds = query.length ? [self.friendIds filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *uid, __unused NSDictionary *bindings) {
        NSString *name = [manager friendDisplayNameForUser:uid] ?: @"";
        return [name.lowercaseString containsString:query];
    }]] : self.friendIds;
    [self.tableView reloadData];
}
- (void)refreshFriends { [AntForestManager.sharedInstance refreshWaterFriends]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.filteredFriendIds.count; }
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath { return 50; }
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section { return 46; }
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, 46)];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 7, header.bounds.size.width - 110, 32)];
    title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    title.text = [NSString stringWithFormat:@"可赠送好友（已选 %lu 位）", (unsigned long)AntForestManager.sharedInstance.energyRainGrantFriends.count];
    title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    title.textColor = afMutedColor();
    UIButton *refresh = [UIButton buttonWithType:UIButtonTypeSystem];
    refresh.frame = CGRectMake(header.bounds.size.width - 84, 4, 68, 36);
    refresh.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [refresh setTitle:@"刷新" forState:UIControlStateNormal];
    refresh.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [refresh addTarget:self action:@selector(refreshFriends) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:title]; [header addSubview:refresh];
    return header;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"rainGrantFriend"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"rainGrantFriend"];
    NSString *uid = self.filteredFriendIds[indexPath.row];
    portConfigureFriendPickerCell(cell, uid, [AntForestManager.sharedInstance.energyRainGrantFriends containsObject:uid]);
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    NSString *uid = self.filteredFriendIds[indexPath.row];
    NSMutableArray *selected = [AntForestManager.sharedInstance.energyRainGrantFriends mutableCopy] ?: NSMutableArray.array;
    if ([selected containsObject:uid]) [selected removeObject:uid];
    else [selected addObject:uid];
    AntForestManager.sharedInstance.energyRainGrantFriends = selected;
    [NSUserDefaults.standardUserDefaults setObject:selected forKey:@"energyRainGrantFriends"];
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self.tableView reloadData];
}
@end

// v6.0.0 好友黑名单面板实现
@implementation AntForestBlacklistPanel
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"好友黑名单";
    afThemeApply(self);
    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.obscuresBackgroundDuringPresentation = NO;
    self.searchController.searchResultsUpdater = self;
    self.searchController.searchBar.placeholder = @"搜索好友昵称";
    self.navigationItem.searchController = self.searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.dataSource = self; self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    portInstallTableHeaderTip(self.tableView, @"勾选的好友将不被收取能量、不被浇水（按 uid 精确屏蔽）。带 ✓ 表示已屏蔽。");
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reloadFriends) name:@"WaterFriendListUpdated" object:nil];
    [self reloadFriends];
    if (!self.friendIds.count) [AntForestManager.sharedInstance refreshWaterFriends];
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; portLayoutTableHeaderTip(self.tableView); }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reloadFriends]; [AntForestManager.sharedInstance ensureFriendProfilesLoaded]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)reloadFriends {
    self.friendIds = portSortedFriendIdsForSelection(AntForestManager.sharedInstance.afFriendBlacklistUids, NO);
    [self updateSearchResultsForSearchController:self.searchController];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    NSString *query = searchController.searchBar.text.lowercaseString;
    AntForestManager *manager = AntForestManager.sharedInstance;
    self.filteredFriendIds = query.length ? [self.friendIds filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *uid, __unused NSDictionary *bindings) {
        NSString *name = [manager friendDisplayNameForUser:uid] ?: @"";
        return [name.lowercaseString containsString:query];
    }]] : self.friendIds;
    [self.tableView reloadData];
}
- (void)refreshFriends { [AntForestManager.sharedInstance refreshWaterFriends]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.filteredFriendIds.count; }
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath { return 50; }
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section { return 46; }
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, 46)];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 7, header.bounds.size.width - 110, 32)];
    title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    title.text = [NSString stringWithFormat:@"好友（已屏蔽 %lu 位）", (unsigned long)AntForestManager.sharedInstance.afFriendBlacklistUids.count];
    title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]; title.textColor = afMutedColor();
    UIButton *refresh = [UIButton buttonWithType:UIButtonTypeSystem];
    refresh.frame = CGRectMake(header.bounds.size.width - 84, 4, 68, 36);
    refresh.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [refresh setTitle:@"刷新" forState:UIControlStateNormal];
    refresh.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [refresh addTarget:self action:@selector(refreshFriends) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:title]; [header addSubview:refresh];
    return header;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"blacklistFriend"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"blacklistFriend"];
    NSString *uid = self.filteredFriendIds[indexPath.row];
    portConfigureFriendPickerCell(cell, uid, [AntForestManager.sharedInstance.afFriendBlacklistUids containsObject:uid]);
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    NSString *uid = self.filteredFriendIds[indexPath.row];
    AntForestManager *m = AntForestManager.sharedInstance;
    NSMutableArray *selected = [m.afFriendBlacklistUids mutableCopy] ?: NSMutableArray.array;
    if ([selected containsObject:uid]) [selected removeObject:uid]; else [selected addObject:uid];
    [m afSetFriendBlacklistUids:selected];
    NSString *name = [m friendDisplayNameForUser:uid] ?: uid;
    [m recordStage:[NSString stringWithFormat:@"好友黑名单 · %@「%@」，当前 %lu 位", [selected containsObject:uid] ? @"已屏蔽" : @"已解除", name, (unsigned long)selected.count]];
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self.tableView reloadData];
}
@end

@implementation AntForestManorHirePanel
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"选择雇佣好友";
    afThemeApply(self);
    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.obscuresBackgroundDuringPresentation = NO;
    self.searchController.searchResultsUpdater = self;
    self.searchController.searchBar.placeholder = @"搜索好友昵称";
    self.navigationItem.searchController = self.searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    portInstallTableHeaderTip(self.tableView, @"勾选多位好友作为备选池（最多同时雇 2 只）：按勾选顺序依次顺延补满空位，被召回后自动补雇；全部不选则自动从庄园好友榜雇佣。自动雇佣开关、雇佣数量、雇佣模式与最低饲料门槛请在上一页「蚂蚁庄园设置」里调整。");

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reloadFriends) name:@"WaterFriendListUpdated" object:nil];
    [self reloadFriends];
    if (!self.friendIds.count) {
        [AntForestManager.sharedInstance refreshWaterFriends];
    }
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *header = self.tableView.tableHeaderView;
    CGFloat width = self.tableView.bounds.size.width;
    if (header && width > 40) {
        UILabel *tipLabel = [header viewWithTag:9001];
        if ([tipLabel isKindOfClass:UILabel.class]) {
            tipLabel.preferredMaxLayoutWidth = width - 40;
        }
        CGSize fit = [header systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
                           withHorizontalFittingPriority:UILayoutPriorityRequired
                                 verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
        CGFloat targetH = ceil(fit.height);
        if (fabs(header.frame.size.width - width) > 0.5 || fabs(header.frame.size.height - targetH) > 0.5) {
            header.frame = CGRectMake(0, 0, width, targetH);
            self.tableView.tableHeaderView = header;
        }
    }
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reloadFriends]; [AntForestManager.sharedInstance ensureFriendProfilesLoaded]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)reloadFriends {
    self.friendIds = portSortedFriendIdsForSelection(AntForestManager.sharedInstance.manorHireFriendIds, NO);
    [self updateSearchResultsForSearchController:self.searchController];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    NSString *query = searchController.searchBar.text.lowercaseString;
    AntForestManager *manager = AntForestManager.sharedInstance;
    self.filteredFriendIds = query.length ? [self.friendIds filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *uid, __unused NSDictionary *bindings) {
        NSString *name = [manager friendDisplayNameForUser:uid] ?: @"";
        return [name.lowercaseString containsString:query];
    }]] : self.friendIds;
    [self.tableView reloadData];
}
- (void)refreshFriends { [AntForestManager.sharedInstance refreshWaterFriends]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.filteredFriendIds.count; }
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath { return 50; }
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section { return 46; }
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, 46)];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 7, header.bounds.size.width - 110, 32)];
    title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    title.text = [NSString stringWithFormat:@"可雇佣好友（已选 %lu 位）", (unsigned long)AntForestManager.sharedInstance.manorHireFriendIds.count];
    title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    title.textColor = afMutedColor();
    UIButton *refresh = [UIButton buttonWithType:UIButtonTypeSystem];
    refresh.frame = CGRectMake(header.bounds.size.width - 84, 4, 68, 36);
    refresh.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [refresh setTitle:@"刷新" forState:UIControlStateNormal];
    refresh.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [refresh addTarget:self action:@selector(refreshFriends) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:title]; [header addSubview:refresh];
    return header;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"manorHireFriend"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"manorHireFriend"];
    NSString *uid = self.filteredFriendIds[indexPath.row];
    portConfigureFriendPickerCell(cell, uid, [AntForestManager.sharedInstance.manorHireFriendIds containsObject:uid]);
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    NSString *uid = self.filteredFriendIds[indexPath.row];
    NSMutableArray *selected = [AntForestManager.sharedInstance.manorHireFriendIds mutableCopy] ?: NSMutableArray.array;
    if ([selected containsObject:uid]) [selected removeObject:uid];
    else [selected addObject:uid];
    AntForestManager.sharedInstance.manorHireFriendIds = selected;
    [NSUserDefaults.standardUserDefaults setObject:selected forKey:@"manorHireFriendIds"];
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self.tableView reloadData];
}
@end

@implementation AntForestStepSimulatorPanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"步数模拟设置";
    afThemeApply(self);
    AFStepSimulator *simulator = AFStepSimulator.shared;
    [simulator installAvailableHooks];
    
    UIView *card = [[UIView alloc] init]; afGlassCard(card, 20); card.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *enabledTitle = [[UILabel alloc] init]; enabledTitle.text = @"启用步数模拟"; enabledTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold]; enabledTitle.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *enabledDetail = [[UILabel alloc] init]; enabledDetail.text = @"关闭后立即恢复支付宝读取到的真实步数"; enabledDetail.font = [UIFont systemFontOfSize:12]; enabledDetail.textColor = afMutedColor(); enabledDetail.translatesAutoresizingMaskIntoConstraints = NO;
    self.enabledSwitch = [[UISwitch alloc] init]; self.enabledSwitch.on = simulator.enabled; self.enabledSwitch.onTintColor = afAccentGreen(); afFixSwitchAutoLayoutSize(self.enabledSwitch);
    [self.enabledSwitch addTarget:self action:@selector(toggleEnabled:) forControlEvents:UIControlEventValueChanged];
    
    UIView *rangeCard = [[UIView alloc] init]; afGlassCard(rangeCard, 20); rangeCard.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *rangeTitle = [[UILabel alloc] init]; rangeTitle.text = @"步数范围"; rangeTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold]; rangeTitle.translatesAutoresizingMaskIntoConstraints = NO;
    self.minField = [self numberFieldWithText:[NSString stringWithFormat:@"%ld", (long)simulator.minStep] placeholder:@"最小值"];
    self.maxField = [self numberFieldWithText:[NSString stringWithFormat:@"%ld", (long)simulator.maxStep] placeholder:@"最大值"];
    UILabel *separator = [[UILabel alloc] init]; separator.text = @"至"; separator.textColor = afMutedColor(); separator.font = [UIFont systemFontOfSize:14]; separator.translatesAutoresizingMaskIntoConstraints = NO;
    UIStackView *range = [[UIStackView alloc] initWithArrangedSubviews:@[self.minField, separator, self.maxField]]; range.axis = UILayoutConstraintAxisHorizontal; range.spacing = 10; range.alignment = UIStackViewAlignmentCenter; range.translatesAutoresizingMaskIntoConstraints = NO;
    [self.minField.widthAnchor constraintEqualToConstant:112].active = YES; [self.maxField.widthAnchor constraintEqualToConstant:112].active = YES;
    
    UIView *rangeDiv = [[UIView alloc] init]; rangeDiv.backgroundColor = UIColor.systemGray5Color; rangeDiv.translatesAutoresizingMaskIntoConstraints = NO;
    
    UILabel *modeTitle = [[UILabel alloc] init]; modeTitle.text = @"生成方式"; modeTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold]; modeTitle.translatesAutoresizingMaskIntoConstraints = NO;
    self.modeControl = [[UISegmentedControl alloc] initWithItems:@[@"日稳定", @"每次随机"]]; self.modeControl.selectedSegmentIndex = simulator.mode; afStyleSegmented(self.modeControl); self.modeControl.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *hint = [[UILabel alloc] init]; hint.text = @"日稳定：同一天读数一致；每次随机：每次读取实时变动。"; hint.font = [UIFont systemFontOfSize:12]; hint.textColor = afMutedColor(); hint.numberOfLines = 0; hint.translatesAutoresizingMaskIntoConstraints = NO;
    
    UIView *modeDiv = [[UIView alloc] init]; modeDiv.backgroundColor = UIColor.systemGray5Color; modeDiv.translatesAutoresizingMaskIntoConstraints = NO;
    
    self.statusLabel = [[UILabel alloc] init]; self.statusLabel.font = [UIFont systemFontOfSize:12]; self.statusLabel.textColor = afMutedColor(); self.statusLabel.numberOfLines = 0; self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self refreshStatus];
    
    UIButton *save = [UIButton buttonWithType:UIButtonTypeSystem];
    [save setTitle:@"保存设置" forState:UIControlStateNormal];
    save.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    UIColor *saveAccent = afAccentGreen();
    save.backgroundColor = saveAccent;
    save.layer.shadowColor = saveAccent.CGColor;
    save.layer.shadowOpacity = 0.28;
    save.layer.shadowRadius = 12;
    save.layer.shadowOffset = CGSizeMake(0, 6);
    [save setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    save.layer.cornerRadius = 14;
    save.layer.masksToBounds = YES;
    [save addTarget:self action:@selector(save) forControlEvents:UIControlEventTouchUpInside];
    save.translatesAutoresizingMaskIntoConstraints = NO;
    
    [self.view addSubview:card]; [self.view addSubview:rangeCard]; [card addSubview:enabledTitle]; [card addSubview:enabledDetail]; [card addSubview:self.enabledSwitch];
    [rangeCard addSubview:rangeTitle]; [rangeCard addSubview:range];
    [rangeCard addSubview:rangeDiv];
    [rangeCard addSubview:modeTitle]; [rangeCard addSubview:self.modeControl]; [rangeCard addSubview:hint];
    [rangeCard addSubview:modeDiv];
    [rangeCard addSubview:self.statusLabel]; [self.view addSubview:save];
    
    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16], [card.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16], [card.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16], [card.heightAnchor constraintEqualToConstant:70],
        [enabledTitle.topAnchor constraintEqualToAnchor:card.topAnchor constant:14], [enabledTitle.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16], [enabledDetail.topAnchor constraintEqualToAnchor:enabledTitle.bottomAnchor constant:4], [enabledDetail.leadingAnchor constraintEqualToAnchor:enabledTitle.leadingAnchor], [self.enabledSwitch.centerYAnchor constraintEqualToAnchor:card.centerYAnchor], [self.enabledSwitch.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        
        [rangeCard.topAnchor constraintEqualToAnchor:card.bottomAnchor constant:12], [rangeCard.leadingAnchor constraintEqualToAnchor:card.leadingAnchor], [rangeCard.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [rangeTitle.topAnchor constraintEqualToAnchor:rangeCard.topAnchor constant:14], [rangeTitle.leadingAnchor constraintEqualToAnchor:rangeCard.leadingAnchor constant:16], [range.topAnchor constraintEqualToAnchor:rangeTitle.bottomAnchor constant:10], [range.leadingAnchor constraintEqualToAnchor:rangeCard.leadingAnchor constant:16],
        
        [rangeDiv.topAnchor constraintEqualToAnchor:range.bottomAnchor constant:14], [rangeDiv.leadingAnchor constraintEqualToAnchor:rangeCard.leadingAnchor constant:16], [rangeDiv.trailingAnchor constraintEqualToAnchor:rangeCard.trailingAnchor constant:-16], [rangeDiv.heightAnchor constraintEqualToConstant:1],
        
        [modeTitle.topAnchor constraintEqualToAnchor:rangeDiv.bottomAnchor constant:14], [modeTitle.leadingAnchor constraintEqualToAnchor:rangeCard.leadingAnchor constant:16],
        [self.modeControl.topAnchor constraintEqualToAnchor:modeTitle.bottomAnchor constant:10], [self.modeControl.leadingAnchor constraintEqualToAnchor:rangeCard.leadingAnchor constant:16], [self.modeControl.trailingAnchor constraintEqualToAnchor:rangeCard.trailingAnchor constant:-16],
        [hint.topAnchor constraintEqualToAnchor:self.modeControl.bottomAnchor constant:8], [hint.leadingAnchor constraintEqualToAnchor:rangeCard.leadingAnchor constant:16], [hint.trailingAnchor constraintEqualToAnchor:rangeCard.trailingAnchor constant:-16],
        
        [modeDiv.topAnchor constraintEqualToAnchor:hint.bottomAnchor constant:12], [modeDiv.leadingAnchor constraintEqualToAnchor:rangeCard.leadingAnchor constant:16], [modeDiv.trailingAnchor constraintEqualToAnchor:rangeCard.trailingAnchor constant:-16], [modeDiv.heightAnchor constraintEqualToConstant:1],
        
        [self.statusLabel.topAnchor constraintEqualToAnchor:modeDiv.bottomAnchor constant:10], [self.statusLabel.leadingAnchor constraintEqualToAnchor:rangeCard.leadingAnchor constant:16], [self.statusLabel.trailingAnchor constraintEqualToAnchor:rangeCard.trailingAnchor constant:-16], [self.statusLabel.bottomAnchor constraintEqualToAnchor:rangeCard.bottomAnchor constant:-14],
        
        [save.topAnchor constraintEqualToAnchor:rangeCard.bottomAnchor constant:24], [save.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20], [save.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20], [save.heightAnchor constraintEqualToConstant:48],
    ]];
}

- (UITextField *)numberFieldWithText:(NSString *)text placeholder:(NSString *)placeholder {
    UITextField *field = [[UITextField alloc] init]; field.text = text; field.placeholder = placeholder; field.keyboardType = UIKeyboardTypeNumberPad; field.textAlignment = NSTextAlignmentCenter; field.borderStyle = UITextBorderStyleRoundedRect; field.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightMedium]; field.translatesAutoresizingMaskIntoConstraints = NO; return field;
}

- (void)refreshStatus { self.statusLabel.text = [NSString stringWithFormat:@"Hook 状态：%@", AFStepSimulator.shared.hookStatusText]; }
- (void)close { [self.navigationController popViewControllerAnimated:YES]; }
- (void)toggleEnabled:(UISwitch *)sender {
    AFStepSimulator *simulator = AFStepSimulator.shared;
    [simulator updateEnabled:sender.on minStep:simulator.minStep maxStep:simulator.maxStep mode:simulator.mode];
    [self refreshStatus];
}
- (void)save {
    NSInteger minStep = self.minField.text.integerValue;
    NSInteger maxStep = self.maxField.text.integerValue;
    if (minStep < 1 || maxStep < minStep || maxStep > 1000000) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"范围无效" message:@"请输入 1 至 1,000,000 之间、且最大值不小于最小值的步数范围。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    AFStepSimulator *simulator = AFStepSimulator.shared;
    [simulator updateEnabled:simulator.enabled minStep:minStep maxStep:maxStep mode:(AFStepSimulatorMode)self.modeControl.selectedSegmentIndex];
    [self refreshStatus];
    UIAlertController *okAlert = [UIAlertController alertControllerWithTitle:@"保存成功" message:@"步数模拟配置已生效" preferredStyle:UIAlertControllerStyleAlert];
    [okAlert addAction:[UIAlertAction actionWithTitle:@"好的" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:okAlert animated:YES completion:nil];
}

@end

// v6.5.38: 任务执行顺序页（严格对照薛宇航3.3.2 AFTaskOrderController）
@implementation AFTaskOrderController6538
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"任务执行顺序";
    afThemeApply(self);
    self.orderKeys = [[AntForestManager afTaskOrderKeys6538] mutableCopy];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
    // v6.5.40: 系统原生 reorder 把手只在 editing 模式显示（薛宇航 setEditing: 等价）；
    // 配合 editingStyleForRowAtIndexPath=None 与 shouldIndentWhileEditingRowAtIndexPath=NO，
    // 只出右侧三横线把手，不出现删除按钮与缩进。
    self.tableView.editing = YES;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"返回" style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"恢复默认" style:UIBarButtonItemStylePlain target:self action:@selector(resetOrder)];
}

- (void)close {
    [AntForestManager afTaskOrderSave6538:self.orderKeys];
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)resetOrder {
    NSString *resetMsg6538 = @"按插件原本的顺序重排：能量雨、打地鼠、光盘打卡、蚂蚁庄园、金豆夺宝、芭芭农场、蚂蚁新村、领奖励、保护地、海洋清理、海洋任务、海洋摸鱼、神奇物种。下一轮生效。";
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"恢复默认顺序" message:resetMsg6538 preferredStyle:UIAlertControllerStyleAlert];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [AntForestManager afTaskOrderReset6538];
        self.orderKeys = [[AntForestManager afTaskOrderKeys6538] mutableCopy];
        [self.tableView reloadData];
        [[AntForestManager sharedInstance] recordStage:@"任务调度 · 已恢复默认顺序"];
        afShowToast(@"已恢复默认顺序");
    }]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.orderKeys.count; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return @"拖动右侧把手调整先后，越靠上越先跑（下一轮开始生效）"; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"依赖约束：芭芭农场需在金豆夺宝之后；蚂蚁庄园日常与抽抽乐为一组一起走；能量雨/打地鼠/海洋清理只在每轮开头全量里跑，补漏轮不出现。仅调整执行先后，不加快频率、不改任何发包判据。";
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath { return 52; }
- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath { return YES; }
- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath { return YES; }
- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)tableView shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)indexPath { return NO; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"taskOrder6538"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"taskOrder6538"];
    NSString *key = self.orderKeys[indexPath.row];
    cell.textLabel.text = [NSString stringWithFormat:@"%lu. %@", (unsigned long)(indexPath.row + 1), [AntForestManager afTaskOrderName6538:key]];
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"模块标识：%@ · 下一轮生效", key];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightRegular];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.showsReorderControl = YES;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)fromIndexPath toIndexPath:(NSIndexPath *)toIndexPath {
    if (fromIndexPath.row == toIndexPath.row) return;
    NSString *key = self.orderKeys[fromIndexPath.row];
    [self.orderKeys removeObjectAtIndex:fromIndexPath.row];
    [self.orderKeys insertObject:key atIndex:toIndexPath.row];
    // 依赖强制（薛宇航 afEnforceOrderDeps 等价：金豆必须在芭芭农场前）
    NSUInteger gi = [self.orderKeys indexOfObject:@"golden"];
    NSUInteger fi = [self.orderKeys indexOfObject:@"farm"];
    if (gi != NSNotFound && fi != NSNotFound && gi > fi) {
        [self.orderKeys removeObjectAtIndex:gi];
        [self.orderKeys insertObject:@"golden" atIndex:fi];
        [tableView reloadData];
        afShowToast(@"芭芭农场依赖金豆夺宝，已自动排到其后");
    }
    [AntForestManager afTaskOrderSave6538:self.orderKeys];
}
@end

// v6.5.41: 设置页分组目录元数据（参考安卓 ModelGroup 分组思路，7 组 + 全部）
static NSArray<NSDictionary<NSString *, NSString *> *> *afSettingsGroups6541(void) {
    return @[
        @{@"name": @"总控与节奏", @"sub": @"静默期、收取节奏、风控冷却、真爱树、日常总闸、任务顺序、夜间降频、定时关闭", @"icon": @"slider.horizontal.3"},
        @{@"name": @"森林与好友", @"sub": @"定时收取、步数模拟、好友浇水、能量雨赠送、好友黑名单、自动复活、打地鼠、领奖励、保护地、光盘", @"icon": @"leaf.fill"},
        @{@"name": @"庄园与农场", @"sub": @"芭芭农场、金豆夺宝、蚂蚁庄园及设置、蚂蚁新村3项、小鸡睡觉、小鸡大厨", @"icon": @"oval.portrait.fill"},
        @{@"name": @"海洋与物种", @"sub": @"神奇海洋清理与任务、AI摸鱼、神奇物种抽卡", @"icon": @"fish.fill"},
        @{@"name": @"会员与芝麻", @"sub": @"芝麻会员炼金、会员签到/积分、芝麻粒一键收取、网商福利金签到/任务", @"icon": @"crown.fill"},
        @{@"name": @"公益与扩展", @"sub": @"公益捐赠、运动/商家领奖、蚂蚁保障领奖、无纸化阅读", @"icon": @"hands.sparkles.fill"},
        @{@"name": @"工具与维护", @"sub": @"抓包与记录、常驻后台、使用说明、手动面板、导出风控、好友缓存、日志上限、内存守护、VPN弹窗", @"icon": @"wrench.and.screwdriver.fill"},
    ];
}

@implementation AFSettingsDirectoryController6541
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"功能设置";
    afThemeApply(self);
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"返回" style:UIBarButtonItemStylePlain target:self action:@selector(close6541)];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 24)];
}

- (void)close6541 {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return afSettingsGroups6541().count + 1; }
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath { return 62; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return @"按功能分组，点进一组只看相关开关；也可查看全部（保留原完整列表与拖拽排序）"; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"settingsDir6541"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"settingsDir6541"];
    NSArray *groups = afSettingsGroups6541();
    if (indexPath.row < (NSInteger)groups.count) {
        NSDictionary *g = groups[indexPath.row];
        cell.textLabel.text = g[@"name"]; // v6.5.42: 去掉数字编号，标题更清爽
        cell.detailTextLabel.text = g[@"sub"];
        cell.imageView.image = [UIImage systemImageNamed:g[@"icon"]];
    } else {
        cell.textLabel.text = @"全部设置（原完整列表）"; // v6.5.42: 去掉数字编号
        cell.detailTextLabel.text = @"53 项一屏滚动查看，支持长按卡片拖动排序与任务执行顺序页";
        cell.imageView.image = [UIImage systemImageNamed:@"list.bullet"];
    }
    cell.textLabel.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
    cell.textLabel.textColor = afInkColor();
    cell.detailTextLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightRegular];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.detailTextLabel.numberOfLines = 2;
    cell.imageView.tintColor = afDeepTeal();
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSArray *groups = afSettingsGroups6541();
    AntForestSettingsPanel *panel = [[AntForestSettingsPanel alloc] init];
    if (indexPath.row < (NSInteger)groups.count) {
        panel.afGroupFilter6541 = indexPath.row + 1;
        panel.afGroupTitle6541 = groups[indexPath.row][@"name"];
    } else {
        panel.afGroupFilter6541 = 0; // 全部：原完整列表 + 拖拽排序
        panel.afGroupTitle6541 = @"全部设置";
    }
    [self.navigationController pushViewController:panel animated:YES];
}
@end

@implementation AntForestQuietWindowPanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"能量优先静默期";
    afThemeApply(self);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"恢复默认" style:UIBarButtonItemStylePlain target:self action:@selector(resetToDefault)];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    UILabel *header = [[UILabel alloc] init];
    header.numberOfLines = 0;
    header.font = [UIFont systemFontOfSize:13];
    header.textColor = afMutedColor();
    header.text = @"静默期内暂停所有日常任务，全力优先收取能量。共三段，可分别开关与设置起止时刻，格式 HH:mm（如 07:00）；留空即停用该段，支持跨午夜（如 23:30~00:30）。关闭对应段的开关即完全不静默。";
    UIView *headerWrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, UIScreen.mainScreen.bounds.size.width, 84)];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [headerWrap addSubview:header];
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:headerWrap.topAnchor constant:12],
        [header.bottomAnchor constraintEqualToAnchor:headerWrap.bottomAnchor constant:-8],
        [header.leadingAnchor constraintEqualToAnchor:headerWrap.leadingAnchor constant:20],
        [header.trailingAnchor constraintEqualToAnchor:headerWrap.trailingAnchor constant:-20],
    ]];
    self.tableView.tableHeaderView = headerWrap;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *header = self.tableView.tableHeaderView;
    if (header) {
        CGFloat width = CGRectGetWidth(self.tableView.bounds);
        if (width > 0) {
            CGSize fit = [header systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)];
            if (fabs(header.frame.size.height - fit.height) > 1.0) {
                CGRect f = header.frame;
                f.size.height = fit.height;
                header.frame = f;
                self.tableView.tableHeaderView = header;
            }
        }
    }
}

- (NSString *)keyNameForIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        return indexPath.row == 1 ? @"quietWindow1Start" : @"quietWindow1End";
    }
    if (indexPath.section == 1) {
        return indexPath.row == 1 ? @"quietWindow2Start" : @"quietWindow2End";
    }
    return indexPath.row == 1 ? @"quietWindow3Start" : @"quietWindow3End";
}

- (NSString *)valueForKeyName:(NSString *)key {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    if ([key isEqualToString:@"quietWindow1Start"]) return mgr.quietWindow1Start ?: @"";
    if ([key isEqualToString:@"quietWindow1End"]) return mgr.quietWindow1End ?: @"";
    if ([key isEqualToString:@"quietWindow2Start"]) return mgr.quietWindow2Start ?: @"";
    if ([key isEqualToString:@"quietWindow2End"]) return mgr.quietWindow2End ?: @"";
    if ([key isEqualToString:@"quietWindow3Start"]) return mgr.quietWindow3Start ?: @"";
    if ([key isEqualToString:@"quietWindow3End"]) return mgr.quietWindow3End ?: @"";
    return @"";
}

- (BOOL)isValidHHMM:(NSString *)str {
    if (str.length == 0) return YES;
    NSArray<NSString *> *parts = [str componentsSeparatedByString:@":"];
    if (parts.count != 2 || parts[0].length < 1 || parts[0].length > 2 || parts[1].length != 2) return NO;
    NSCharacterSet *nonDigit = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
    if ([parts[0] rangeOfCharacterFromSet:nonDigit].location != NSNotFound) return NO;
    if ([parts[1] rangeOfCharacterFromSet:nonDigit].location != NSNotFound) return NO;
    NSInteger h = [parts[0] integerValue];
    NSInteger m = [parts[1] integerValue];
    return (h >= 0 && h <= 23 && m >= 0 && m <= 59);
}

- (void)saveValue:(NSString *)val forKey:(NSString *)key {
    NSString *normalized = @"";
    if (val.length > 0) {
        NSArray<NSString *> *parts = [val componentsSeparatedByString:@":"];
        normalized = [NSString stringWithFormat:@"%02ld:%@", (long)[parts[0] integerValue], parts[1]];
    }
    AntForestManager *mgr = AntForestManager.sharedInstance;
    if ([key isEqualToString:@"quietWindow1Start"]) mgr.quietWindow1Start = normalized;
    else if ([key isEqualToString:@"quietWindow1End"]) mgr.quietWindow1End = normalized;
    else if ([key isEqualToString:@"quietWindow2Start"]) mgr.quietWindow2Start = normalized;
    else if ([key isEqualToString:@"quietWindow2End"]) mgr.quietWindow2End = normalized;
    else if ([key isEqualToString:@"quietWindow3Start"]) mgr.quietWindow3Start = normalized;
    else if ([key isEqualToString:@"quietWindow3End"]) mgr.quietWindow3End = normalized;
    [NSUserDefaults.standardUserDefaults setObject:normalized forKey:key];
    [NSUserDefaults.standardUserDefaults synchronize];
    [mgr recordStage:[NSString stringWithFormat:@"静默期 · %@ 已设为 %@，当前 %@", key, normalized.length ? normalized : @"停用", [mgr quietWindowsDescription]]];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"QuietWindowsUpdated" object:nil];
    [self refreshTable];
}

- (void)refreshTable {
    [self.tableView reloadData];
}

- (void)resetToDefault {
    [AntForestManager.sharedInstance resetQuietWindowsToDefault];
    [self refreshTable];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return 3; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return [NSString stringWithFormat:@"静默时段 %ld", (long)(section + 1)];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 2) {
        return [NSString stringWithFormat:@"当前生效：%@", [AntForestManager.sharedInstance quietWindowsDescription]];
    }
    return nil;
}

- (BOOL)isSegmentEnabledForSection:(NSInteger)section {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *key = [NSString stringWithFormat:@"enableQuietWindow%ld", (long)(section + 1)];
    BOOL fallback = (section < 2);
    if ([d objectForKey:key] == nil) return fallback;
    return [d boolForKey:key];
}

- (void)toggleQuietSegment:(UISwitch *)sender {
    NSInteger section = sender.tag - 500;
    if (section < 0 || section > 2) return;
    NSString *key = [NSString stringWithFormat:@"enableQuietWindow%ld", (long)(section + 1)];
    AntForestManager *mgr = AntForestManager.sharedInstance;
    if (section == 0) mgr.enableQuietWindow1 = sender.on;
    else if (section == 1) mgr.enableQuietWindow2 = sender.on;
    else mgr.enableQuietWindow3 = sender.on;
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:key];
    [NSUserDefaults.standardUserDefaults synchronize];
    [mgr recordStage:[NSString stringWithFormat:@"静默时段 · 第 %ld 段已%@（%@）", (long)(section + 1), sender.on ? @"开启" : @"关闭", [mgr quietWindowsDescription]]];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"QuietWindowsUpdated" object:nil];
    [self refreshTable];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row == 0) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"quietWindowSwitchCell"];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"quietWindowSwitchCell"];
        cell.textLabel.text = @"启用本段静默";
        cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UISwitch *sw = [[UISwitch alloc] init];
        sw.tag = 500 + indexPath.section;
        sw.on = [self isSegmentEnabledForSection:indexPath.section];
        afStyleSwitch(sw);
        [sw addTarget:self action:@selector(toggleQuietSegment:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        return cell;
    }
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"quietWindowCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"quietWindowCell"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    NSString *key = [self keyNameForIndexPath:indexPath];
    NSString *val = [self valueForKeyName:key];
    cell.textLabel.text = (indexPath.row == 1) ? @"开始时刻" : @"结束时刻";
    cell.detailTextLabel.text = val.length ? val : @"已停用（点击设置）";
    cell.detailTextLabel.textColor = val.length ? afInkColor() : UIColor.tertiaryLabelColor;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row == 0) return;
    [self editRowAtIndexPath:indexPath];
}

- (void)editRowAtIndexPath:(NSIndexPath *)indexPath {
    NSString *key = [self keyNameForIndexPath:indexPath];
    NSString *current = [self valueForKeyName:key];
    NSString *title = [NSString stringWithFormat:@"静默时段 %ld · %@", (long)(indexPath.section + 1), indexPath.row == 1 ? @"开始时刻" : @"结束时刻"];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:@"格式 HH:mm（24 小时制，如 07:30）\n留空并保存即停用该时刻"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull textField) {
        textField.text = current;
        textField.placeholder = @"HH:mm";
        textField.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"停用本时刻" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        [weakSelf saveValue:@"" forKey:key];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *input = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
        if (![weakSelf isValidHHMM:input]) {
            UIAlertController *err = [UIAlertController alertControllerWithTitle:@"格式不正确"
                                                                         message:@"请输入 HH:mm，例如 00:30、07:00、23:30。"
                                                                  preferredStyle:UIAlertControllerStyleAlert];
            [err addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
            [weakSelf presentViewController:err animated:YES completion:nil];
            return;
        }
        [weakSelf saveValue:input forKey:key];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

@implementation AntForestChangelogPanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"更新日志";
    afThemeApply(self);
    if (self.navigationController.viewControllers.firstObject == self) {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    }

    UIScrollView *scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:scrollView];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scrollView addSubview:stack];

    // 顶部版本卡片
    UIView *headerCard = [[UIView alloc] init];
    afGlassCard(headerCard, 20);
    headerCard.backgroundColor = afAlpha(afAccentGreen(), 0.15);
    headerCard.translatesAutoresizingMaskIntoConstraints = NO;

    UIImageView *badgeIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"sparkles"]];
    badgeIcon.tintColor = afDeepTeal();
    badgeIcon.contentMode = UIViewContentModeScaleAspectFit;
    badgeIcon.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *verTitle = [[UILabel alloc] init];
    verTitle.text = [NSString stringWithFormat:@"%@ · %@", AF_BRAND_NAME, AF_VERSION_TAG];
    verTitle.font = [UIFont systemFontOfSize:18 weight:UIFontWeightBold];
    verTitle.textColor = afDeepTeal();
    verTitle.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *verSub = [[UILabel alloc] init];
    verSub.text = @"含原版 v3.3.2 · 交互与调度增强 · 本版详细更新说明";
    verSub.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    verSub.textColor = afMutedColor();
    verSub.translatesAutoresizingMaskIntoConstraints = NO;

    [headerCard addSubview:badgeIcon];
    [headerCard addSubview:verTitle];
    [headerCard addSubview:verSub];
    [NSLayoutConstraint activateConstraints:@[
        [badgeIcon.leadingAnchor constraintEqualToAnchor:headerCard.leadingAnchor constant:16],
        [badgeIcon.centerYAnchor constraintEqualToAnchor:headerCard.centerYAnchor],
        [badgeIcon.widthAnchor constraintEqualToConstant:26],
        [badgeIcon.heightAnchor constraintEqualToConstant:26],
        [verTitle.topAnchor constraintEqualToAnchor:headerCard.topAnchor constant:14],
        [verTitle.leadingAnchor constraintEqualToAnchor:badgeIcon.trailingAnchor constant:12],
        [verTitle.trailingAnchor constraintEqualToAnchor:headerCard.trailingAnchor constant:-16],
        [verSub.topAnchor constraintEqualToAnchor:verTitle.bottomAnchor constant:3],
        [verSub.leadingAnchor constraintEqualToAnchor:verTitle.leadingAnchor],
        [verSub.trailingAnchor constraintEqualToAnchor:verTitle.trailingAnchor],
        [verSub.bottomAnchor constraintEqualToAnchor:headerCard.bottomAnchor constant:-14],
    ]];
    [stack addArrangedSubview:headerCard];

    NSArray<NSDictionary *> *sections = @[
        @{
            @"title": @"知遥版 v3.4.0 · 交互与调度增强（本次更新）",
            @"icon": @"wand.and.stars",
            @"items": @[
                @"【失败原因记账+历史失败缓存一次性迁移+可领奖项放行领奖】v6.9.57：针对 01-02 19:25 真机日志「绿洲仍显示 8/12、4 项需手动交互已跳过且其中 4 项今日尝试未成功、面板仍不打勾、手动做了个把也不动」定位到三个连锁原因：①v6.9.55 之前失败表把「400000040 需端内手动交互」与真失败混写、且没有任何原因记录；v6.9.55 起这些项整天被失败表直接跳过、永远不会再收到 400000040，手动账本一直为空 → 摘要把它们同时算成「手动已跳过」和「今日尝试未成功」（自相矛盾），failedRemain>0 又挡住面板打勾；②即使你在端内手动把任务做完、服务端已标 FINISHED/CAN_RECEIVE，列表解析在「失败表/冷却中直接跳过」处一刀切 continue，既不领奖也不计完成（此前还要求重试次数<3 才清失败记录），所以手动做了面板数字不动；③没有失败原因账，无法区分手动项与真失败项。本版：①新增失败原因账本（manual=400000040/不支持RPC 手动交互；retry=重试耗尽/每日上限等真失败），随每日缓存按账号持久化、跨天与切号清零，所有失败写入/清除点同步记账；②一次性历史迁移：升级后首次初始化时，把「在今日失败表、无原因记录、也不在手动账本」的旧项移出失败表并清冷却/重试计数，记一条「失败缓存迁移 · 清理 N 项旧版无原因失败记录…」，下次刷新让它们重新尝试一次——真手动项重新收到 400000040 即归入手动账本，真能自动的项直接补做完成，已有原因记录的新数据不再重复触发；③可领奖放行：任务虽在失败表/冷却中，但服务端已是 FINISHED/CAN_RECEIVE 或进度达标/完成次数已到（典型=你手动做完了），直接清掉失败/手动/冷却记录并放行领奖、计完成，并记一条「任务「X」服务端已可领取，放行领奖并清除旧失败记录」。这样摘要里手动项不再计入「今日尝试未成功」，可自动项全部做完且无真失败/冷却时绿洲乐园即置 ✓；仍为 400000040 的项只显示「需手动交互已跳过」。零新增发包接口（仅让旧失败项按既有限流重试一次）、零放宽门禁与风控、零改成功判据；绿洲/阶梯顺序与调度口径未动。",
                @"【后台调度停滞去重+防刷屏收口+乐园手动项分账修正+去重日志可见】v6.9.56：针对真机 01-02 18:51~19:06 账号2 日志三处问题：①「App 在后台，『芭芭农场』25 秒无新动作（WebView 被系统挂起），不判完成、直接放行下一步」在 4 分钟内被刷了 70 余条（间隔 1.5~3 秒），并把日志条目顶满、真正有用的记录被挤掉——根因是后台放行（清队列+放闸门）后运行锁立刻又被挂起中的在途任务占住，下一轮 1.5 秒轮询重新命中同一判据并再次打日志，链条实际一步未推进；现改为：同一等待步骤只放行并记录一次（按步骤键去重，不再重复清队列、不再重复计数被放弃步数），放行后锁仍被占则静默重试不打日志，连续 8 次（约 12 秒）仍推不动即「后台锁占用·本轮收口」提前结束本轮、不判完成、剩余步骤留待回前台/补漏轮重跑；同时后台 25 秒判定的起点改为「派发时刻与最后动作时刻取较晚者」，避免上一步残留日志时间让自己提前被放行、出现「派发后 12 秒无动作」与「25 秒无新动作」同秒双发；②绿洲乐园摘要仍写「已完成 8/12 项，其余 4 项需手动交互已跳过…；其中 4 项今日尝试未成功」——同一批 4 项既算手动又算失败：根因是手动账本登记的是执行回包的 resolvedKey（respSceneCode:respTaskType，绿洲常为 COMMON/GAME），而列表解析用的是列表里的 sceneCode:taskType，场景码不一致时精确匹配失败，现改为精确匹配不到时按 taskType 兜底认手动（手动项不再计入真失败，看板 ✓ 判定与摘要口径一致）；③v6.9.55 的任务列表去重只在系统 NSLog 里输出，面板导出日志看不到，现当发生合并时同步写一条「任务列表 · 去重：收到 X 条，合并重复 Y 条后剩 Z 条」到面板日志，便于确认绿洲 12 项是否为去重后的真实条数。纯日志/统计口径与后台停滞自愈，零新增接口、零放宽门禁与风控、零改发包成功判据；绿洲/阶梯的顺序页分组与调度口径仍未动。",
                @"【绿洲乐园任务去重+手动/失败分账+面板打勾补全】v6.9.55：针对真机 01-02 18:27 账号2 的「乐园只剩两个手玩任务，但日志写 8/12、4 项跳过且 4 项今日尝试未成功，面板还不打勾」逐条核对：①任务列表去重——同一回包里同一任务被 forestTasksNew/taskList/topList/taskTriggerPlayInfo 等多个容器别名重复下发时，旧版按多条计入 total/done/skipped 并重复入队，导致「12 项」虚增（实际 10 项）、完成数偏少（8 而非 10）、跳过数偏多（4 而非 2），同一任务还连打两遍「已领取」；现按任务身份去重：绿洲家族(LEYUAN/COMMON/GAME)按 taskType 去重并保留信息更全、COMMON/LEYUAN 主口径优先的一条，其它模块只按 sceneCode:taskType 精确去重，绝不合并不同任务，去重时输出一条「任务列表去重：收到 X 条，合并重复 Y 条后剩 Z 条」；②手动任务与真失败分账——服务端明确回 400000040/不支持RPC 的任务（如「玩无名之辈消耗90个包子」「天命行者通过9次副本」这类必须端内真玩游戏、按钮是「去完成」的项）记入独立的手动账本 gDailyManualTasks 并随每日缓存持久化，摘要里只体现为「其余 N 项需手动交互已跳过」，不再被算进「其中 X 项今日尝试未成功」，冷却中/真失败/手动三类彻底分开；③面板打勾链路补全——绿洲乐园此前既不在空闲打勾名单、又没有 #full 命中路径（面板项 modKey 为空且短语写的是「限时福利任务」而实际日志是「乐园任务」），所以永远不打勾也不显示进度；现补齐：面板项改用 LEYUAN 进度键、模块进度映射补 LEYUAN/DRAW、完成短语表/串行终态短语/面板 doneLogs 全部补上「绿洲乐园：当前有效乐园任务已全部完成」，空闲且无真失败无冷却时置 #full+fullVerified 让面板显示「绿洲乐园 ✓」，有真失败或冷却中保持不勾；④附带：手动项成功领取即从手动账本移除、跨天/切号清零，任务完成后从手动账本剔除。纯统计口径/展示与去重，零新增接口、零放宽门禁与风控、零改发包成功判据；绿洲/阶梯的顺序与调度口径仍未动。",
                @"【对照太子版：点赞/无能量刮刮卡日志 10 秒汇总降噪】v6.9.54：与太子专属版 v3.3.4-77 逐模块对照后，调度/门禁/风控/多圈/凭据恢复等我方已是超集，唯一明显落后是「日志降噪」两处——①心动小鱼点赞 1g 原每轮逐条打 10 行（真机 09:18:34~09:18:45 连刷 10 条「心动小鱼点赞获得 1g 绿色能量」），对齐太子 3.3.4-1 全修⑤改为 10 秒汇总：首条仍即时反馈，10 秒内后续点赞累计合并为一条「点赞累计获得 Ng（10 秒汇总）」，达上限时先冲出未打出的累计再报上限；②神奇物种无能量刮刮卡原每张一行「刮刮卡【名】已刮开」，同理改为 10 秒汇总计数「刮刮卡已刮开 N 张（无能量，10 秒汇总）」，有能量刮卡保持逐张原名原样。纯日志展示，零新增发包、零改成功判据/入账/门禁/风控/调度顺序；绿洲乐园与阶梯大奖顺序口径与 v6.9.52 一致未动。",
                @"【出发名单与步数对齐+完成口径细分+跨端Session过期重试】v6.9.53：针对真机 01-02 09:13~09:19 日志三处可诊断问题：①「任务调度 · 本轮按你排的顺序出发（10 步）」后面却列了 13 个模块名（能量雨、打地鼠、保护地明明已跳过、被跳过的模块也还在名单里）——根因是名单遍历的是顺序页全部模块键而不是本次实际 steps 的 stepKeys；现改为按实际 stepKeys 顺序去重生成，名单与步数严格一一对应，补漏轮同口径；②「已完成 25/35 项，其余 10 项需手动交互已跳过」把今日尝试未成功/冷却中的可自动项也一锅算成需手动——现保留原句结构（下游正则与看板判据完全兼容），只在末尾补注「；其中 X 项今日尝试未成功、Y 项冷却中稍后自动重试」（v6.9.50 起的 10 分钟短冷却与今日熔断分列，均为 0 时不加注）；③跨端任务上报「Session过期」（FAIL_SYS_SESSION_EXPIRED）此前不在令牌重试名单，直接放弃导致该淘宝任务领奖失败被计入未完成——现并入令牌重试口径（仍只在服务端已随包下发新 _m_h5_tk cookie 时重试一次、attempt 限一次、不额外多发请求）。纯日志文案与失败重试判据，零新增发包接口、零放宽门禁与风控、零改动成功判据与入账口径；绿洲乐园/阶梯大奖的顺序与执行口径仍未动。",
                @"【多圈/多次任务动态刷新预算·绿洲不再跑一半被切】v6.9.52：真机 2027-01-02 09:17:04 绿洲乐园派发后连跑 3 批（「玩一玩挪了个箭」「玩一玩消到你手软」各完成+领取 3 轮），09:18:23 就被切到下一步「阶梯大奖」，绿洲既没打「当前有效限时福利任务已全部完成」也没等来下一次刷新确认——核查代码确认是结构性问题（v6.9.50 只放宽了单任务执行次数，没放宽批次刷新预算）：串行链每步刷新轮次上限写死 2 轮（仅摸鱼剩余次数镜像>0 时放宽到 12），而绿洲这类「一批只推进 1 圈、必须再拉一次列表才拿到下一圈」的多圈/多次任务，2 轮刷新只够跑 3 批，第 4 批与最终确认会被直接切掉。本版：①每步新增动态刷新预算——解析时凡真正入队了「剩余待推进次数≥1」的多圈/多次任务（总次数取多圈文案解析值或 rightsTimesLimit，单任务封顶 10），把本步刷新上限抬到「已用刷新轮次 + 剩余次数 + 1」并封顶 12（240s 告警/330s 硬上限看门狗照旧兜底），冷却/失败/无待办不抬，普通单次任务模块仍为 2 轮不变；神奇海洋任务同口径接入；②步派发/总预算接续/状态重置时清零动态预算，绝不串到下一步；③因刷新上限放行时补一条「『模块』刷新轮次已达上限 N 轮仍未收到终态信号，放行下一步（未完成项交补漏轮继续）」诊断日志，一眼区分真完成与轮次用尽。零新增发包接口、零放宽门禁与风控（只是把本就该跑完的多圈批次跑完，单步最多多等几轮 2.5 秒刷新）；绿洲/阶梯的顺序页分组口径仍未动。",
                @"【调度轮询防串帧+签到统一入口+海洋回包合并降噪】v6.9.51：①串行链等待轮询加「轮次令牌+轮询代次」双校验：每次进入某一步自增代次，1.5 秒等待重入、派发后 1.5 秒推进、总预算 120 秒接续三类延时回调只认自己那一代，过期帧直接作废；门禁退出与链收尾同步作废所有在途帧，杜绝旧轮询帧在新一步继续推进、重置等待计时，消除「等待完成信号已 150s」这类已过期的等待告警与重复 dispatch；②签到检测/执行收敛为唯一入口 afSignEnsurePending6951：任务列表回包、queryCommonSign 回包、首页 combineHandlerVOMap、领奖励前置锁重试、队列 sign 步骤、任务中心拉取 6 处「发现未签到→清误缓存→发起签到」全部改走同一入口，入口内统一查今日已完成（SIGN_TODAY 已置则零发包返回）并按「signId|scene」4 秒合并同参数请求，多桥/多路径同刻检测到未签到只发一份，原有 signId 与各场景文案保持不变；③神奇海洋任务列表回包 1 秒同负载合并：同任务清单（任务类型/状态/领取次数/已领次数完全一致）在 1 秒内被多个桥重复回首时直接合并跳过，仅压「探测到 N 个任务」与逐条探针刷屏，不改解析逻辑、入队判据与任何发包。零新增接口、零放宽门禁与风控；绿洲乐园/阶梯大奖的开关位置、顺序页分组与执行口径本版完全未动。",
                @"【多圈任务识别+失败改短冷却+绿洲/海洋同修】v6.9.50：真机日志里绿洲「玩一玩套住那只羊 / 玩一玩镇邪人」这类「每转 1 圈得 10g 能量，最多可得 60g 能量」的多圈任务，服务端不下发 rightsTimesLimit（读到 0/1），旧逻辑按单次任务只给 3 次尝试，跑 2~3 圈后就被写进当日失败表、整天显示「需手动交互已跳过」。本版：①新增多圈任务识别——从任务标题/描述解析「最多可得 Xg ÷ 每次得 Yg」算出圈数上限（如 6 圈），并以「最多转 N 圈」兜底；多圈任务每日执行硬上限放宽为 圈数+2（仍封顶 ≤10 圈），进度推进或领取成功即清零重试计数，打满今日圈数后记为已完成、不再报「需手动交互」；②重试耗尽不再写入当日失败表整天封死，改为 10 分钟短冷却（按 taskKey，冷却结束清零重试并自动恢复尝试），仅服务端明确「不支持 RPC / 需手动交互」（400000040 等）仍维持当日跳过；普通任务每日硬上限 3→4；③绿洲乐园领奖回执日志补齐模块名前缀（不再误显示为「领奖励：已领取…」），同一任务 3 秒内重复入队的领取动作去重；④神奇海洋任务列表同口径接入：多圈识别、每日硬上限、重试耗尽短冷却、冷却跳过与完成判定一致；⑤补回「绿洲开关关闭时 1V1 能量挑战奖励检查」（此前只挂在绿洲步骤里，解耦后关绿洲就漏领），改由领奖励 rewardFinal 步骤在绿洲关闭时代跑。零新增接口、零放宽门禁与风控。",
                @"【无纸化阅读凭据失效自动重抓·对齐太子3.3.4-77】v6.9.49：真机日志「缓存 token 已失效，本轮先不动」后无纸化阅读再也不动——根因是缓存 token 过期后旧逻辑仍把它当「上次抓到的 token」硬闯网关，探活失败直接 return 等人工重新登录，既不重抓也不跳页。现逐条对齐太子版最新凭据恢复链（无纸化 UI 不变）：①token/ Cookie 均失效且无静态登录态 → 统一走 BRForceRefreshCredentials：清失效 token/authCode、写按 UID 的 authFailed 标记、180 秒冷却后前台跳阅读页重抓；②静态 authCode 换 token 失败（缺页面跳转 URL 上下文）同样清凭据并立即前台跳页；③进度接口探活失败不再「先拿本书试报一节」空跑，直接跳页重抓；④书城连续 3 次失败也清凭据跳页；⑤新增 token 失效自动重拉（90 秒冷却+在途合并）：先后台静态抓取，失败再转前台跳页；⑥前台跳页准入按 3.3.4-71 改为「凭据为空或 authFailed 强制放行（一次性）」，180 秒按 UID 冷却，去掉仅前台限制；⑦新开一轮抓取时重置页面看门狗状态，避免旧 180 秒窗口挡住新页面接管。抓到新 token 后照旧自动关闭阅读小程序并直接开读。零放宽门禁/风控/发包判据。",
                @"【绿洲乐园开关贴右修复+设置页开关约束自动化自检】v6.9.48：修 v6.9.46 新增「绿洲乐园（限时福利/宝箱）」设置行时漏写 UISwitch 的贴右约束（默认坐标 (0,0) 落到行左侧、盖住图标区），现补上与其它行一致的 trailingAnchor = 行尾 -18 / centerY 居中；同时把「新增设置行开关必须带 trailingAnchor」做成静态自检硬规则：扫描 PortEntry.m 里所有 `[行 addSubview:某Switch]`，逐个校验存在对应 `某Switch.trailingAnchor` 约束，缺失即自检报错拦在推送前，避免同类漏约束再次发生。纯布局修复，零逻辑/发包/门禁/风控改动。",
                @"【绿洲乐园单独上日常任务状态+保留无纸化阅读】v6.9.47：①按你的选择，日常任务状态清单不再用绿洲替换无纸化，改为保留「无纸化阅读」并单独新增「绿洲乐园」，15 项变 16 项（3 列胶囊网格自然排 6 行）；无纸化阅读仍按原开关 enableBookRead 与 BOOKREAD 进度显示，绿洲乐园走独立开关 enableAutoLeyuanTasks、独立完成短语与完成集合键「绿洲乐园#full」，两者互不串算；②同步补齐 v6.9.46 漏改的展示层：dailyTaskStatusSnapshot 写死清单（轻面板/复制文案实际数据源）、重度面板回填关键词表、长按补跑映射（绿洲乐园→leyuan，无纸化阅读→bookread 保留）全部补齐，完成集合关键词表扩为 16 项；③设置/总闸提示与使用说明里的「15 项」同步改为「16 项」。纯展示/导航口径，零发包、零调度/门禁/风控/入账改动，串行链执行完全不受影响。",
                @"【绿洲独立开关+无纸化静态抓登录态前置步+会员领取日志】v6.9.46：①绿洲乐园从领奖励开关拆出独立开关 enableAutoLeyuanTasks（未设置过时默认继承旧领奖励开关值一次，升级行为不突变）：设置页新增「绿洲乐园（限时福利/宝箱）」独立开关行（原行改为「领奖励 & 森林寻宝」），调度链 reward/xunbao/rewardFinal 只看领奖励开关、leyuan 只看绿洲开关，绿洲查询入口/出队复查/游戏中心附加任务/宝箱开奖/任务入队门禁/回包总门禁全部改查绿洲开关，完成记账从「领奖励」独立为「绿洲乐园」（完成短语表与完成集合键独立，不再互相串算）；②日常任务状态面板 15 项把「无纸化阅读」换成「绿洲乐园」（独立开关 + 独立完成标记），无纸化阅读开关/胶囊/长按补跑/定时器/读进度记录全部保留；③无纸化阅读并入串行链首轮：新增前置步 bookReadToken + bookRead（同属一个模块，进度只算 1 项），前置步后台静态抓登录态（AFBookRead 新增 hasCachedToken/hasAnyLoginSeed/clearCachedToken/afStaticFetchLoginState：Cookie 有效直接沿用，否则用存档 authCode 纯 HTTP 静态换 token，不跳页；失败清失效 authCode 并打标记），等待期间不判零动作、不做空闲兜底、也绝不拖累其它模块；静态抓失败且完全无登录种子时才前台拉起阅读小程序抓取（仅前台、按账号 240 秒冷却、今日满额跳过、已有种子绝不跳页），bookRead 步只下发不等阅读耗时（独立线程继续跑）；④新增会员领取日志：本地持久化（按账号隔离、最多 120 条、重启保留、主日志滚动不丢），记录会员签到（新签/今日已签/未成功）与会员积分领取、芝麻粒一键收取、福利金签到、芝麻粒任务、福利金任务每次成功/未成功结果；设置页第 7 组新增「会员领取日志（本地记录）」可查看/清空。零新增支付宝 RPC 发包、零风控/入账/成功判据放宽（无纸化仍走自身阅读网关与既有门禁）。",
                @"【数据总览（每日能量归档）+柱图曲线】v6.9.45：①新增每日能量归档（NSUserDefaults，按 UID 隔离，最多保留 31 天）：每次今日能量累加（收气泡/能量雨/打地鼠/物种刮卡/保护地巡护）、跨天清零前（把昨天收盘值写到昨天日期桶，不记到今天）、打开数据总览时都会落当天真值；不补造历史、零发包、不改任何入账口径。②新面板「数据总览」：最近 7 天（7 根柱，每根 1 天）/ 最近 30 天（6 根柱，每 5 天并 1 根、柱底标桶起始日）分段切换并记住选择，布局按「今天在最右」；绿柱柱顶标真实克数（今天那根更亮、日期标红），叠加红色平滑曲线；两列大数字「🍃 近 7/30 天收获」与「📈 累计收获」，下方「今日 / 区间日均 / 本地已记录天数」。③入口两处：主面板统计卡「累计」那一行点击（带 › 提示）弹出数据总览（关闭按钮返回），设置 → 数据总览（每日能量归档）。纯展示，零新增发包、零调度/门禁/风控/入账改动；无纸化与设置总览卡按你的要求本版不动。",
                @"【进度按本轮模块计数】v6.9.44：任务状态栏只有 15 个任务、右上角进度却显示 16，是因为进度分母一直是「串行步骤数」：领奖励拆 4 步（领奖励/森林寻宝/绿洲乐园/阶梯大奖）、庄园拆 3 步（庄园日常/小鸡睡觉/庄园抽抽乐）、海洋拆 2 步（海洋清理/海洋任务），全部模块开启时其实是 18 步；而状态栏 15 项是固定今日清单（含 无纸化阅读/捐蛋/捐步 这三个不在串行链里的项），两套口径本就不一致。现右上角进度与「任务实时动态」面板的 x/y 统一改为「本轮模块数」：内部子步只算其所在模块一项，分母=本轮实际入链模块数（补漏/侦察轮只算残留模块），分子=当前模块序号，与动态面板胶囊网格行数一一对应；进度条按「模块序号 + 模块内子步比例」平滑推进；动态面板主标题改为「第 X/Y 项 · 模块名（子步 a/b：子步名）」，状态栏「N 项 · M 步」步数明细保留不变。仅展示口径，零新增发包、零调度/门禁/风控/入账改动。",
                @"【任务实时动态+内存状态快照+本轮证据三态+全量诊断包】v6.9.43：参考太子专属版 3.3.4 的 serialLiveHUDInfo/三色动态口径，解决「任务状态进度显示不准、只有日志可看、排障看不到官方日志」三件事，全部纯展示零新增发包。①【内存实时快照】原进度读 NSUserDefaults 轨迹且 300 秒就过期，领奖励/海洋这类长步骤正常也掉落成「巡检中」；现新增内存状态机（模式/总步数/当前步/步骤名/阶段/等待原因/等待起点/看门狗上限/后台放行），在串行链起点、派发、进等待、后台25秒放行、硬上限安全收口、预算收口/接续、提前收口、正常收尾逐点写入，UI 只读这一份，不再受 300 秒过期与磁盘延迟影响；右上角进度同步升级为「日常任务 领奖励 7/16 · 等金豆 12/150s」。②【本轮证据三态】在 recordStage 统一归类模块证据（有产出 / 服务端确认无新任务 / 饱和），带 UI 文案过滤与「正在/等待/超时/异常/跳过…」负向词，状态按「本轮步序快照 + 位置 + 证据」判定：绿=完成、蓝=无新任务、橙=待重查或已放行、红=执行中/待跑、灰=不涉及/关闭；补漏/侦察轮自动把本轮不含的模块折叠，不再满屏红。③【任务实时动态面板】设置 → 任务实时动态（本轮步骤）：1 秒刷新只读，显示模式/阶段、第 X/Y 步、等待原因与已等/上限秒数、进度条、本轮模块胶囊网格、可折叠的不涉及/关闭分组、能量线四开关、本轮顺序；不发包、不改任何判据。④【诊断包（全量运行日志）】新增跨重启 4000 条环形缓冲，recordStage 全量留档 + NSLog 全量捕获（含不进面板的诊断 · 与官方探针/异常），与 300 条收取日志分离；支持查看 / 导出 txt（附抓包记录）/ 清空。",
                @"【浇水日志精简+做面包保留线下调+重跑文案】v6.9.42：①浇水日志精简（方案A）——真机 01-01 日志里每位好友成功打 16 行（凭据/限额/请求第N次/回包/成功N/本次完成，×3 次浇水），51 位好友把 284 条日志打满、其他模块日志全被挤掉；现单好友过程诊断先进缓冲：成功只留 1 行「浇水 · 好友：成功 3/3，66 g」，失败/异常才把该好友凭据/限额/请求/回包整段展开（排障信息一条不少），今日已浇满/黑名单/无效好友跳过静默计数、收尾合并 1 行「N 位好友已跳过」，任务结束行附「成功 X 位 / 跳过 Y 位 / 失败 Z 位，共 W g，耗时 T 秒」；仅日志口径，零发包/判据/去重/风控改动。②零食机做面包保留线默认 1710→180（对齐上游 makesnack 只留一顿 180g 保底）：原 1710 需库存≥1710+cost≈1770 才触发而上限仅 1800，几乎永不做面包；老默认 1710 一次性迁移到 180（用户手设其他值不动）；「余粮 1726g 低于保留线 1710g」文案修正为「余粮 Xg，做 1 份扣 Yg 后剩 Zg 会低于保留线 Rg」，未开启日志补 enabled/costFood/stock。③「日常任务 · 重跑已完成，恢复原有后台任务运作」改为「日常任务 · 手动重跑已结束，后台常规调度恢复」。",
                @"【后台收口四处补漏：闸门洞+浏览倒计时失效+迟到日志隔离+计数复位】v6.9.41：针对 v6.9.40 后台快速收口复核出的 4 个问题：①闸门条件有洞——旧判定要求「闸门未开」才收口，但「终态已命中、运行锁被后台冻结的回包占住」这条路径闸门已开、锁未空，会掉进等待分支却永不触发后台收口，仍干等 150/240/330s；现去掉该前置条件（进等待分支时 afBusy 本来就为真）。②浏览倒计时被误切后仍会迟到执行——浏览 N 秒是原生 dispatch_after(N+1) 静默等待（30 秒浏览=33 秒无日志 > 25 秒阈值），被放行后倒计时到点仍会写「浏览…完成」并提交领奖，串到下一步；现加浏览代际号，后台放行时 +1，旧倒计时比对不一致直接 return，不写日志不领奖。③迟到日志串台——领奖励/寻宝/乐园的查询回包在后台被冻结、回前台才回来（真机 18:13:50 那条「领奖励：已全部完成」就是 17:44 派发的回包 29 分钟后落到「森林寻宝」步骤上）；现把被放弃的步骤键记入集合，当前步骤不是它时该模块前缀日志只显示、不计入当前步动作日志数、不参与终态判定，该步重新派发时移除。④后台放行计数只在正常收尾清零，若本轮因门禁退出/预算收口未走收尾会残留到下一轮，现轮次起点也清零。仅后台路径判据与日志归属，前台行为不变；零新增发包、零风控/门禁/入账/调度顺序改动。",
                @"【后台快速收口（方案A）】v6.9.40：针对真机 12-31 18:24 日志「真后台跑不动链路、每步空等几分钟」：App 在后台时 WKWebView 的 WebContent 进程被 iOS 挂起，H5 任务只留一条「正在拉取…」就再无回包，而在途任务占着四把锁令 v6.9.37 的 18 秒空闲兜底不成立，领奖励卡满 330s 硬上限、森林寻宝从 17:50 一直等到 18:13 预算收口（6 步补漏拖了 41 分钟，真正干活的只有 2 分钟）。现加「后台快速收口」：App 处于后台（UIApplicationStateBackground，不是 != Active，避免通知中心/来电等 inactive 误伤）且本步满 25 秒没有新动作日志时，清在途队列直接放行下一步——不判完成、不写 #full、不计看门狗次数；后台不累计未确认连击且禁用「连续 2 步早停」，避免后台 3 分钟快补漏空转与回前台后残留早停；该步留给回前台后的补漏/断点续跑重捞。前台逻辑与判据完全不变；零新增发包、零门禁/风控/入账/调度顺序改动。收尾时补一条「本轮 N 步因后台被放行跳过」汇总。注：H5 页面类任务仍无法在后台完成（iOS 限制），要完整跑完需保持 App 在前台。",
                @"【打勾判据改为「此刻无可自动待办」】v6.9.39：针对真机 12-31 16:09 日志「庄园 8/31、农场 5/12、领奖励 25/34 跑了这么多轮还没打勾」：v6.9.38 用「未完成项里没有失败项」当打勾门槛太死——跨端跳转 Session 过期、服务端未下发令牌、后台无 UI 进小游戏失败等平台侧不可完成项也会被记进今日失败表并熔断，于是这个数字永远 >0，领奖励/庄园/农场跑完所有可自动项也永远不给 ✓。现改为按「此刻有没有可自动执行任务」判定：列表解析去重后若没有任何任务要入队（pendingAuto=0）、全局队列空闲且模块今日已完成数 >0，就认定剩余项全是手动交互/条件不满足/今日已熔断，写 #full 并打 ✓（同时写 #fullVerified6939 免被每日纠偏误清）；只要还有一项可自动执行任务（含活跃时段外未入队）就保持「部分 a/b」。覆盖领奖励（含摸鱼/物种/保护地同管线）、蚂蚁庄园、芭芭农场、神奇海洋；新增一条 NSLog 看板打勾依据日志便于核对。纯看板记账，零新增发包，零门禁/判据/风控/入账 / 调度排序改动。",
                @"【日志归属纠正+跳过项可核实+可自动跑完正确打勾】v6.9.38：针对真机 12-31 15:12/15:21 日志「领奖励是不是没跑完、为啥没打勾」：①日志串台纠正——物种场景的限时浏览任务此前没有专属前缀、落到默认「领奖励：正在执行…」，15:17~15:19 那 5 个浏览任务其实是 10/10「神奇物种」的，却像领奖励反复重跑；现物种执行/规划日志统一归到「神奇物种：」。②收尾「N 步未留动作日志」后面直接列出是哪些步（如（阶梯大奖）），不再只有一个数字让人猜。③跳过版汇总（已完成 a/b，其余 c 项需手动交互已跳过）附加最多 3 个被跳过项的真实名称，一眼可核实剩余项是什么。④看板打勾——此前带「需手动交互已跳过」的汇总只写调度跳过(#autoDone)不写 #full，导致「能自动的全做完」的领奖励等模块一直显示「部分 24/32」而非 ✓；现改为按任务列表上下文判定：未完成项里没有任何失败项（只剩手动交互/条件不满足）且完成数>0 才置 #full 并加 #fullVerified6938 防被每日纠偏误清，存在失败项仍保持部分；覆盖领奖励/摸鱼/海洋/物种/保护地。纯展示与日志文案，零新增发包，零门禁/判据/风控/入账改动。",
                @"【补漏到点自动唤醒+空闲收尾死锁修复】v6.9.37：针对真机 12-31 15:12 日志「开了后台但任务没继续跑」：①补漏没有自己的定时器——「15 分钟静默补漏 / 20 分钟最后确认 / 3 分钟快速补漏」原先只在下一次 autoCollectBubbles 扫描时才检查是否到期，自动收取关 + 后台循环 3600 秒时要等 1 小时的循环才补；且 3 分钟快速补漏还会被「相邻两轮 10 分钟间隔」与「距本轮启动不足 10 分钟」挡回。现收尾处按等待门槛预约一次到点唤醒（撞上扫描/链在跑则每 20 秒重试、最多 10 次），到点且补漏仍挂起时跳过这两项间隔直接进入补漏轮，门禁/判据/发包全部沿用原逻辑，零新增发包。②空闲收尾 18 秒兜底死锁——v6.9.30 的 afIdleSettled 要求空闲连击≥12，而等待分支又在 afNeedFinal（未拿终态）时把连击清零，自指条件令 18 秒空闲放行从未生效：真机 15:10:55 绿洲乐园批次完毕后 2.5 秒刷新无回包（后台 WebView 节流），链只能干等 240s 看门狗、330s 硬收口，看着像停住不跑；现只有四把锁被占才清零连击，锁全空但未拿终态时允许累加，满 12 次且 18 秒无新动作即放行。③提示：后台循环 3600 秒不是保活，长按绿叶开启常驻后台才是真后台保活；当前档位「半小时后自动关闭」到点会停保活、App 进后台会被系统挂起，长时间挂机请在「常驻后台与真后台状态」改成「不限制」。",
                @"【零动作不再假完成+未确认连续早停+3分钟快速补漏+计数修正】v6.9.36：针对真机 12-31 14:39 日志「11 步已派发，但保护地只跑一半、领奖励/森林寻宝/绿洲乐园/阶梯大奖/神奇物种全没跑」逐条修复，零新增发包、不改风控/门禁/分榜判据/今日入账口径。①完成判据不再把「本步 0 条日志」直接当完成：旧判据 afFinalSatisfied6920 第一项就是 sSerialStepLogCount6920 == 0，后台 WebView 挂起、RPC 回包全丢时，领奖励等 5 个 query 步骤派发后 0 日志 → 5 秒一步被判完成放行（14:39:30~14:39:49 连过 5 步、14:39:54 收尾）；现 0 日志先给 12 秒观察窗等回包，满 12 秒仍 0 日志才判「未执行」（记一条日志、放开闸门但不写完成/不写 #full、留待补漏），并累加未确认连击；无终态短语的步骤同样受观察窗约束。②5 个 query 类步骤（领奖励、森林寻宝、绿洲乐园、阶梯大奖、神奇物种）在确认桥可用、真正发 RPC 前补一条「正在拉取…」动作日志（仅链内当前步骤生效、每步仅一条），让「已派发」与「有动作」可区分，也为看门狗提供判断依据。③连续 2 步未获确认（0 动作或空闲兜底放行）判定页面/桥无响应，提前收口本轮，剩余未派发步骤保留并在约 3 分钟后自动发起一次快速补漏（不再空转把整轮耗光，也不用等 15 分钟 + 下一个 60 分钟循环）。④计数修正：调度自身日志（任务调度 · / 日常任务：前缀）不再计入步骤动作日志数；「未留动作日志」步数改为逐步累计（旧版只在链尾看最后一步的计数，永远只能记 0 或 1 步，实际 5 步没跑却报 1 步）。⑤保护地补模块级收尾证据：批次执行完毕打点后 15 秒无新动作即视为收尾（运行锁仍须空闲），不再干等 240 秒硬上限。⑥零新增发包，零风控/门禁/分榜判据/今日入账口径/主题/广告跳过/自定义顺序/断点续跑改动。\n",
                @"【链路不再漏跑（金豆联动一律让位+动态总时长+保留剩余步骤2分钟接续+断点续跑加固）】v6.9.35：针对真机 12-31 14:19「本轮漏跑摸鱼/保护地/物种」逐条修复，零新增发包、不改风控/门禁/分榜判据/今日入账口径。①金豆收尾联动在串行链运行期间一律让位：原先只在「下一步或当前步是农场」时让位，但 14:13 那轮农场已被 #autoDone 跳过不在链内，联动照样把农场拉起来占住共享队列锁，金豆等不到闸门、链停在第 4 步直到总上限，后面的摸鱼/保护地/物种全被丢掉；现只要链在运行就只保留产豆后那一次直连 bridge 的抽奖检查（不占锁），主列表/抽抽乐交由农场步骤自己拉，链外照常联动。②总时长预算按步数动态给：由固定 25 分钟（12 步重活也共用 25 分钟）改为 max(25 分钟, 15 分钟 + 步数×2.5 分钟)（12 步≈45 分钟），后台看门狗同步按该预算判定。③总上限收口不再丢掉剩余步骤：到预算时若还有未派发步骤，只收口当前这一步（清在途队列/开闸门）并保留 steps 与当前下标，约 2 分钟后原地接续继续派发（每轮最多接续 2 次，接续段按剩余步数重算预算 max(10 分钟, 4 分钟+剩余步×2 分钟) 并重新给 1 次安全收口额度），不再直接结束本轮去等 15 分钟+下一个 60 分钟循环；接续段全程持有同一运行令牌，不并发、不重复建链。④修掉总上限分支的潜藏递归（收尾调用会再次命中同一判断）。⑤断点续跑加固（参考上游「重跑靠 #full 跳过已完成模块」思路）：续跑起点自动越过今日已 #full 完成的模块组，不再重派已完成模块；同一步跨重启连续被派发 3 次仍未越过（多为该模块反复崩溃/秒退）则跳过该步并记日志，后续模块不再被拖死，本步留给补漏轮重试；续跑后顺序编号接着已派发步数显示，不再从 1 重数。⑥零新增发包，零风控/门禁/分榜判据/今日入账口径/主题/广告跳过/自定义顺序改动。\n",
                @"【运动/商家回读断链修复+日志降噪】v6.9.34：①真机 12-31 13:31:10 / 13:35:50 / 13:54:50 三次只有「运动/商家+运动路线/步数复活 · 已串行注入自闭环脚本」，之后再无任何「领奖N」结果日志，模块既不写完成标记也不记补跑冷却，5 分钟定时器反复重新注入。根因 v6.9.11 把两处固定回读合并成弹性轮询时，轮询 block 只由 __weak weakTick 引用，函数返回后局部强引用释放，第一轮回读后 weakTick 变 nil，15 秒后的续调直接落空——永久断链、静默无日志；叠加「先注入再清残留」的旧顺序会把脚本刚写的 run:1/fin:1 快照一并清掉，首轮回读恒为 NONE。现 ①改为 __block 强自引用 + 精确生命周期保活 + 收尾置 nil 断环，另加同 mid 防重与 310 秒绝对兜底；WebView 切走/释放时不再静默 return，而是按「未跑完」收口写日志（连续未跑完自动升 3 分钟→20 分钟补跑冷却）。②自动与手动两条注入路径都改为先清残留再注入。③日志降噪：面板与「复制日志」隐藏 8 类低价值过程日志（两类注入声明、Bridge 就绪、已跳过本人能量、步数模拟、后台循环已启动、单任务「需手动交互完成，已自动跳过」），调度判据/终态短语/每日完成标记/文件日志全部保留不动。④零新增发包，零风控/门禁/分榜判据/今日入账口径/主题/广告跳过/自定义顺序/断点续跑改动。\n",
                @"【让位收口复核加固（金豆晚到回调+异常终止清状态+抽抽乐不丢）】v6.9.33：对 v6.9.32 旁路让位逐条复核后补三处边角，全部零新增发包、不动调度/风控/入账判据。①金豆收尾让位判据补「农场已是当前步骤」：finishGoldenBeanRoundAndSyncOrchard 存在晚到回调，若在链已把农场步骤派发出去之后才回调，此时 sSerialNextStepKey6932 已变成下一步（如 village），原判据只看 next 会漏挡，联动又会发 orchardListTask+抽抽乐并把农场任务塞回共享队列占锁（退回 v6.9.32 修的那个现象）；现改为「下一步是 farm 或当前步骤已是 farm」都让位，晚到回调也挡得住。②让位分支保留金豆产豆后那一次强制抽奖检查：原来跳过整个联动时把 4.5 秒后的 runFarmOrchardDrawCheckForce 也一起丢了，而农场步骤里的抽抽乐自动抽只在 15 分钟节流窗外才排（4.8 秒），若回包未走 FARM_DRAW_TASK 分支可能延后抽奖；现在让位分支里单独延后 8 秒补一次强制抽奖检查（直走 bridge，不经共享队列、不占运行锁，30 秒自身的节流照旧）。③异常终止统一清活跃/下一步骤键：sSerialNextStepKey6932 此前只在正常链尾清空，25 分钟总时长收口、1500 秒看门狗重置、三件套门禁退出、无可跑步骤、afResetSerialGateState6920 重置（确认重跑/切号/熔断）都会留脏值；现这些终止路径统一清 sSerialActiveStepKey6919 与 sSerialNextStepKey6932，杜绝下一轮误让位。④零新增发包，零风控/门禁/分榜判据/今日入账口径/主题/广告跳过/自定义顺序/断点续跑/薛版实时文案格式改动。\n",
                @"【串行链运行中旁路一律让位（修链还在等金豆、农场已被抢先跑）】v6.9.32：①真机 12-31 13:32:43 派发 4/12「金豆夺宝」，13:33:10 起日志已在跑芭芭农场（探测到 10 个任务、规划/领取），13:33:35 导出时实时条仍是「日常任务 芭芭农场 · 等金豆夺宝 81s」，两边对不上。根因两层：串行链的完成闸门要求「四把锁全空」才放行上一步，而金豆收尾 finishGoldenBeanRoundAndSyncOrchard 会自动联动刷新农场（2.2 秒后发 orchardListTask + 抽抽乐列表、4.5 秒后 runFarmOrchardDrawCheckForce），把农场任务塞进共享队列并占住 vitalityTaskRunning → 4/12 金豆步骤一直等锁，实时条一直显示「等金豆夺宝」；同时页面/系统事件旁路（任务内跨端跳转触发 viewDidAppear、bridge 首绑、切回前台 didBecomeActive、URL 钩子）也能在链运行中直接拉起别的模块。现统一让位：新增只读查询 afIsSerialRouteRunning6932；串行链运行中 ①checkAndTriggerPageActionsForUrl 直接让位不再旁路启动；②didBecomeActive 农场刷新加 !running；③registerBridge 首绑 4 处自动领奖改为只绑桥不领取；④PortEntry viewDidAppear/桥首绑共 17 处页面触发块加 guard（仅跳过自动化触发，bridge 绑定一律保留不受影响）；⑤金豆收尾联动改为按「链上下一步骤是否就是农场」精确让位（新增 sSerialNextStepKey6932）：下一步是农场则交给链派发，若农场已排在金豆之前或未入链则照常联动，不漏金豆攒豆解锁的抽抽乐档位。②让位后链按顺序派发农场并打「顺序标记 5/12 芭芭农场已派发」，实时条与日志一致，不再出现「链在等上一步、下一步模块却在跑」。③零新增发包，零风控/门禁/分榜判据/今日入账口径/主题/广告跳过/自定义顺序/断点续跑/薛版实时文案格式改动。\n",
                @"【首页浇水收紧为每日仅首次触发】v6.9.31：①真机 12-31 12:48/12:50/13:05/13:13/13:30 每次重新打开支付宝进森林首页都重复出现「浇水 · 蚂蚁森林自动浇水开始：2 位好友，66 g，每人补足至每日 3 次」→「周。ZL：今日已浇满 3 次，已跳过」→「自己：无效好友，已跳过」，实为每次都重新发包查好友主页凭据与浇水限额，发现已满再跳过。根因 首页自动浇水只靠进程内布尔 waterLaunchAttempted 去重，App 每次重开进程即重置，当天反复重进就反复触发。现按自然日持久化首触标记 launchWaterDate（账号作用域，走 afStatsScopedKey），当天已触发过则再次进首页直接静默跳过、零发包；若目标好友今日已全部浇满 3 次，仅当天首次进入打一条「今日目标好友已全部浇满 3 次，启动浇水跳过（每日仅首次触发，不再重复）」后跳过，同样不再发包；只有真正启动浇水后才写标记（未选好友/风控冷却跳过不写，下次仍可补做），跨天自动失效恢复首次触发。②零新增发包，零风控/门禁/分榜判据/今日入账口径/主题/广告跳过/自定义顺序/断点续跑改动。\n",
                @"【全模块逐一核查：空闲收尾兜底+补漏轮恢复终态日志+补齐漏列终态短语】v6.9.30：逐个模块核完 13 个串行步骤，查出三类同源隐患并一并修掉，杜绝任何模块再干等 240/330s 硬上限——①空闲收尾兜底：模块确实干了活（有动作日志）却因漏列终态、60s 汇总节流或静默抑制没打出可识别完成文案时，此前只能干等看门狗；现加最后一道兜底：四把锁全空 + 连续 12 次×1.5s（18 秒）无任何新动作日志即认定收尾，打一条「日常任务：『X』连续 18 秒无新动作且运行锁全空，按空闲收尾放行下一步」后放行，不并发（锁全空+长静默才触发）。②补漏轮恢复终态日志：v6.9.30 前 runMode==1 补漏轮也挂着 sSerialRoutineSilentScout，把芭芭农场/金豆/海洋任务/神奇物种/领奖励与寻宝/乐园/保护地的终态汇总全吞掉（farm、dodo、oceanTasks、aifish 等多处终态包在 if(!silentScout) 里），补漏轮每步只能等硬上限；现静默标志只留给 runMode==2 低频侦察，补漏轮正常打终态。③补齐漏列终态短语：能量雨「首页状态查询未成功」「指定赠送名单中暂无今日可赠送的好友」「本局开局未成功」（开局失败原先还静默 return，现补日志）、打地鼠「后台 6 秒拼手速本轮已结束」、蚂蚁新村「当前账号未开通蚂蚁新村，今日不再检查」、AI摸鱼「已检查摸鱼状态，今日暂无可用摸鱼次数」。④零新增发包，零风控/门禁/分榜判据/今日入账口径/主题/广告跳过/乐园三阶段指纹判重/自定义顺序/断点续跑改动。\n",
                @"【庄园抽抽乐提前收尾+三子步日志可辨】v6.9.29：①真机 12-31 13:13:59~13:21:11：确认重跑快车道生效（15 秒内从第 1 步开跑，14 步依次派发），但 13:14:49 派发的「蚂蚁庄园」第 5/14 步从抽抽乐跑完（13:15:46 已打「IP装扮抽抽乐任务已完成，当前累计 79 次抽奖机会」）一直等到 13:20:21 撞 330s 硬上限才安全收口放行，金豆夺宝等后续 9 步全程被拖住。根因 蚂蚁庄园拆成三个子步（喂食/雇佣、小鸡睡觉、装扮抽抽乐）却共用 manor 这一个 stepKey，而终态短语表只列「蚂蚁庄园：当前有效饲料任务已全部完成」——只有喂食子步会打；抽抽乐子步跑完只打「日常/ IP 装扮抽抽乐任务已完成」，每隔 5 秒换一条池子文案，链上永远等不到终态短语，只能靠硬上限兜底。现按 v6.9.25 金豆同款「模块级收尾证据」处理：抽抽乐子步认 sManorDrawRunning 释放（正常回包释放 / 140s 看门狗释放）即算完成，其余两个子步在雇佣回包不在途时即算完成，抽抽乐跑完约 3 秒即开闸进入下一步，13:15:49 左右即可进金豆夺宝，不再白等 4.5 分钟。②日志可辨：三个子步共用 manor 键导致连续三条「顺序标记 3/14、4/14、5/14 蚂蚁庄园」看着像重复派发，现按出现次序显示为「蚂蚁庄园 → 小鸡睡觉 → 庄园抽抽乐」（纯日志展示，自定义顺序/断点续跑/过滤判据/看门狗阈值全部不变）。③纯完成信号与展示修复，零新增发包，零风控/门禁/分榜判据/今日入账口径/主题/广告跳过/乐园三阶段指纹判重改动。\n",
                @"【修复确认重跑闪退（自引用 block 提前释放）】v6.9.28：①真机 12-31 13:06 点「设置重跑」后支付宝 SIGSEGV 闪退，崩溃栈 objc_retain → objc_storeStrong → afResumeIdxForCurrentPlan6926 → autoCollectBubblesWithRush block_invoke，坏指针 0x6d726f466c616d69（“imalForm”，内存已被字符串复用）：根因 v6.9.20 起的链启动自引用 block startChain6920 在块内执行 startChain6920 = nil 打断循环引用，把正在执行的 block 立即释放，后续再读它捕获的 stepKeys 数组即悬垂；v6.9.27 确认重跑快车道让这条路径稳定命中，点重跑即崩。现给 startChain6920 加精确生命周期局部强持有（__attribute__((objc_precise_lifetime))），执行期间绝不提前释放自身；runStepAtIndex（步骤递归）与 afDrainQueuedManualActions6919 的 step6919 同样的自清循环引用写法一并补精确生命周期保活，彻底消除此类悬垂访问。②纯内存生命周期修复，零新增发包、零调度判据/风控/门禁/分榜/入账口径/主题/广告跳过改动。\n",
                @"【确认重跑即时生效+链路暂缓原因可见】v6.9.27：①真机 12-31 12:47:46 点「确认重跑」后 3 分钟内无任何顺序标记/链路日志，12:51 导出仍只有领奖励旁路：根因 v6.9.20 ④ 的「相邻两轮 10 分钟硬下限」在串行调度入口静默 return，而 v6.5.97 确认重跑清了今日完成/补漏/侦察却漏清该锚点（sLastAutoRoundEnd6920），还漏清 v6.9.26 新增的当日首轮断点；App 重启后锚点虽归零，但今日已封板会命中「每 4 小时静默侦察」分支同样静默 return，两条路都无声无息。现确认重跑同步清锚点与首轮断点、120 秒内一次性豁免，并走扫描错峰快车道（扫描等待上限 25→12 次、静默 6s/5s→1s/1s），约 15 秒内从第 1 步全量开跑。②串行调度所有「未启动即 return」的分支改为同原因 120 秒节流的「任务调度 · 链路暂缓」日志，写清原因与剩余时间：距上一轮不足 10 分钟还需 N 秒、今日首轮已封板（HH:mm）静默侦察还需 N 分钟（要现在重跑请点「确认重跑」）、今日 2 次侦察用完、补漏/启动/中断续跑间隔未到、链路执行中。③纯调度可达性与日志可见性修复，零新增发包，零风控/门禁/分榜判据/今日入账口径/主题/广告跳过/乐园指纹判重改动。\n",
                @"【领奖励四步拆分+摸鱼等到底+断点续跑+完成文案防倒置】v6.9.26：①真机 12-31 10:37~10:43「领奖励」连续三次顺序标记 5/8、6/8、7/8，且 6/8 拖了 217 秒才放行、等待期间把绿洲乐园跑在 6/8 名下：根因是领奖励/森林寻宝/绿洲乐园/阶梯大奖终审 4 步共用同一 stepKey reward，终态短语表只列了活力值两条，寻宝/乐园终态不在表内无法开闸，且刷新场景一次返回 VITALITY/DRAW/LEYUAN 三场景导致串场景执行。现拆为 reward（领奖励）/xunbao（森林寻宝）/leyuan（绿洲乐园）/rewardFinal（阶梯大奖）四个独立 stepKey：各自独立终态短语、独立场景（VITALITY/DRAW/LEYUAN/VITALITY）、独立看门狗（领奖励/绿洲乐园 240s、寻宝/阶梯大奖 150s，硬上限 +90s）与刷新轮次；自定义顺序分组仍把四步视为同一 reward 组整体移动，补漏/首轮跳过仍按 reward 组始终保留复核，不拆散不丢步。②真机 10:34 摸鱼步被「刷新轮次满 2 轮」提前放行（当时还剩 1 次摸鱼），「今日可用摸鱼次数已全部摸完」没打出、#autoDone 未写入，10:41 新一轮又从 1/7 重跑、10:42 才补完最后 1 次：现摸鱼剩余次数镜像到串行判据，剩余 >0 时刷新轮次上限 2→12，等待分支不再按 2 轮提前开闸，等摸完打终态写入 #autoDone；剩余=0 或跨天自动恢复 2 轮，150s/240s 看门狗兜底，绝不无限等。③真机 10:15~10:41 每次 App 重进首轮从头重派：现按当日首轮已派发步骤 id 序列落盘断点（planSig 完全一致才生效），重启后从最后派发的那一步就地续跑并写日志，已派发的前序不重跑；换日/换顺序/本轮完成即清断点，不跳未完成模块、不并发。④真机 10:42:15「AI摸鱼：当前有效摸鱼任务已全部完成（10/10）」紧接同秒「规划 3 项」顺序倒置：现「当前有效…任务已全部完成」汇总文案延迟 1.5 秒输出，1.5 秒内若收到新待办并打出「规划 N 项」立即撤销该条，避免旧回包先报完成、新回包再报待办的误导；纯日志时序收敛，不改任何发包与判据。零风控/门禁/分榜判据/今日入账口径/主题/广告跳过/乐园三阶段指纹判重改动。\n",
                @"【模块级完成信号+看门狗回稳+金豆跳转判重】v6.9.25：①真机 12-31 10:15~10:22 连续「顺序标记 1/12→1/8 金豆夺宝」后卡住、保护地等后排全程轮不到：根因 v6.9.23 把金豆终态短语「当前有效支金豆任务已全部完成」设为唯一开闸信号，但该短语只在 handleGoldenBeanIndexResponse 的 parsed.count==0 && !isRefreshOnly 分支打出，而金豆一次派发内先规划 7 项入 sGbTaskQueue，收尾 finishGoldenBeanRoundAndSyncOrchard 补查首页设 sGbNextIndexIsRefreshOnly=YES，回包在 isRefreshOnly 分支直接 return，永远走不到终态；且 afSerialScenesForStepKey6919(golden) 返回空、无刷新轮次兜底，90s 强推又被删，于是等待分支静默轮询至 420s 告警、600s 才安全收口一步。现改为模块级收尾证据：金豆认 sGbRunning==NO && !sGbTaskQueueRunning && sGbTaskQueue.count==0（真实收尾或 180s 看门狗释放即完成信号），其余模块保留「终态短语 OR 链内 2 轮刷新上限」；v6.9.24 终态撤销只认当前模块场景前缀日志，不再被共享队列里其他模块的动作撤销。②看门狗压缩到合理区间：告警 150s（金豆/农场/海洋/领奖励/庄园 240s）、硬上限告警 +90s（最多 330s）；安全收口不再直接放行，仍须四把锁空 + 连续 2 次×1.5s 无新动作日志才开下一步，每轮至多 1 次安全收口、不并发强推，单步最坏 3~5 分钟必放行，整链 8 步约 20~30 分钟跑完，后排保护地/物种/领奖励能轮到。③金豆 tp_jump/game_link 跨端跳转与小游戏入口按 taskId+归一化标题当日判重（不碰 finish_claim 真多阶段、不受 rightsTimes 递增绕过），挡掉 10:15:46 与 10:20:49 同样 7 项重跑；跨天清零、零新增发包。零风控/门禁/分榜判据/今日入账口径/主题/广告跳过改动。\n",
                @"【2.5s刷新回灌收敛+阶段指纹判重+终态补强】v6.9.24：①真机 12-31 00:42~00:51 乐园/AI摸鱼/海洋同标题多轮「正在完成+正在领取」（森林小车车 25 秒内连领 3 轮、森林乐消消 browse/finish 各 1 轮、海洋「17/21 全部完成」打 8 次）：根因 autoCollectBubbles 每次扫描都会在队列与刷新锁全空时把 sVitalityAutoRefreshRounds/sFarmAutoRefreshRounds 清零，令 2.5s 批次刷新无限续命；且 sVitalityQueuedKeys6916 按 action|标题 去重、多阶段一律豁免，同一任务形态变化或服务端状态滞后即重复回灌。现刷新预算只在跨天与全新串行链开始时重置，封死无限自循环；链内每模块 2 轮独立预算与全局 8 轮预算照旧，真多阶段照常靠刷新拉下一阶段。②新增「成功领奖阶段指纹」判重：领奖成功回包记录 (归一化标题|sceneCode → rightsTimes/alreadyReceiveAwardCount/rightsTimesLimit/taskStatus/taskProgress/taskRequire/doneTimes/标题(n/m)阶段号)，下次解析同标题时仅当指纹完全未推进且已按同一指纹成功领过才挡，覆盖 browse/finish/receive 全形态与全场景；全面核查主共享队列、海洋专属、金豆夺宝、芭芭农场、阶梯大奖、庄园/抽抽乐 6 类分阶段任务，真阶段推进（乐园同名游戏三阶段、农场多次浏览、金豆 MULTI_STAGE、海洋拼图、阶段宝箱）指纹必变一律放行，绝不一刀切、不误伤，失败仍有重试机会。③v6.9.23 终态开闸补强：海洋/领奖励终态短语在队列仍有任务时也会反复打出，现终态命中后若出现新规划或新动作日志即撤销终态命中，须连续 2 次×1.5s 四把锁全空且无后续动作才放行下一步。零新增发包、零风控/门禁/分榜判据/今日入账口径/主题/广告跳过改动，总发包下降。\n",
                @"【调度改完成信号驱动+后台挂起恢复自愈】v6.9.23：①真机 12-31 00:29~00:31「等前序模块超时（90s）…已清在途队列」连续强推：根因是 v6.9.20 把 90s 超时当成模块完成信号，而金豆夺宝（24 项任务）/神奇海洋/芭芭农场等本身耗时远超 90s，每步必然撞强推；且 clearStaleQueue6916 只清队列锁、不中止前序已发出的异步 RPC 与自闭环脚本，导致前序继续发包与下一步并发，顺序标记 n/13 只记派发不记完成。现以各模块自身收尾打出的终态短语（金豆「当前有效支金豆任务已全部完成」、庄园「当前有效饲料任务已全部完成」、海洋/摸鱼/物种/农场/新村/保护地/领奖励同口径）为唯一完成信号，全链合并为单一开闸出口：收掉 executeNextVitalityTask、3s 稳定窗与 afRecordStageHook6920 里绕过终态直接开闸的第二条路径，统一由等待分支「连续 2 次×1.5s 四把锁全空 + 终态命中（或无终态要求）」放行下一步。②90s 降级为分级看门狗：按模块 240s/420s 只告警不并发放行，超硬上限每轮最多 1 次安全收口并登记遗留由补漏轮重捞，25 分钟整轮熔断照旧，杜绝步步强推造成的连锁并发与队列被清丢任务。③00:16:16 后 12 分钟空白核查：庄园签到/答题/浏览任务/跨端回调/饲料领取全链路经查无同步阻塞或无超时死锁（rpcQueue 有自恢复泵、领奖回包 8s 时间窗、handleManorTaskList 定时刷新走 dispatch_after），系 iOS 后台挂起；新增挂起恢复自愈——等待分支检测到 >60s 空档即重置等待起点与空闲连击、补偿整轮起始时间、清零过期庄园领奖在途标记，避免恢复瞬间把挂起时长误判成模块超时而连续强推。④顺序标记文案去掉误导性的「前序占用放行」，超时改记「等待完成信号已 Ns，继续等待，不并发放行」，链尾汇总据实报看门狗次数与遗留补漏。零新增发包、零风控/门禁/分榜判据/今日入账口径/主题/广告跳过改动。\n",
                @"【游戏广告跳过移植（薛3.3.3 AFAdSpeedBridge）】v6.9.22：1:1 移植薛宇航 3.3.3「游戏广告跳过」——设置页独立一张卡、NSUserDefaults key enableAdSpeed、默认关，不受任务总闸与调度轮次影响，仅在 com.alipay 进程生效。开启后 hook WKWebView initWithFrame:configuration: 注入 WKUserScript（atDocumentStart、forMainFrameOnly:NO）广告 shim：接管 window.my / window.antgame(.ad/.my) / window.ap.my 的 createRewardedAd / createRewardedVideoAd / createInterstitialAd，对返回广告对象接管 show/load/onClose，不播原生广告、直接回调 onClose(isEnded=true, completed=true, reward=true)；__asShim/__asFired 防重复注入与重复回调，aslog 走 WKScriptMessageHandler 收敛到运行日志；另按薛版 12 个广告页 URL 关键词每 2 秒兜底执行 __asFireAdClose，开关关闭即停止注入与兜底，已打开页面需重进恢复广告播放。日志导出配置行同步显示该项状态。不改任何现有发包参数、风控门禁、分榜判据、今日入账口径与主题，广告跳过默认关零副作用。\n",
                @"【完成口径拆两本账+新村回填+已完成不再重跑】v6.9.21：①真机 20:41 看板「没跑完却打勾」——根因 afAutoItemsAllDoneSkippedSummary75 的 a+c>=b 判据在 6 处拼装点都是 skipped=total-done，a+c==b 恒成立，只要做了 1 项就置 #full（1/5+4、17/37+20、26/32+6、4/6+2、18/21+3 全部命中）。现拆两本账：#full 严格只认真终态（donePhrases 命中及新村「服务端无待办」），看板 ✓ 与右上角进度读它；新增 #autoDone 保留可自动项已处理完口径供调度跳过，看板对跳过版汇总按真实 a/b 显示「部分 a/b」而非虚报 ✓。升级一次性纠偏换 v6.9.21 flag 且覆盖全部 15 项（原仅「当前有效」短语模块漏保护地/领奖励/物种），只清误置 #full、不动 #autoDone。②「新村跑过却没打勾」——afBackfillRoutineModuleDoneFromLogs 的 count>0 短路导致当天有任何一条标记就永不回填历史终态，现去掉短路按日志逐条幂等回填。③「已完成又反复跑」——首轮/补漏/侦察三级自动链统一按 #autoDone 跳过已完成模块组（reward 复核始终保留，长按清完成同时清两键并豁免），保护地同骰子数防重 5s→30s（修 20:39:36→20:39:49 间隔 13s 重复掷骰），海洋 force=YES 自动路径统一 2s 节流（修 20:41:09→20:41:11 同批 21 任务重复探测），手动/长按补跑 manual:YES 豁免。零新增发包、零风控/门禁/分榜判据/今日入账口径/主题改动，总发包下降。\n",
                @"【调度终态确认+连续空闲+顺序标记+重复发包根治】v6.9.20：①修 v6.9.19 闸门漏防（真机 18:47 补漏轮与手动补跑摸鱼并发、18:48:07 双场景同秒刷新）：等待条件由「瞬时四把锁」升级为「连续 2 次×1.5s 全空」消除任务间隙误判；手动单跑总闸覆盖「链启动前已有队列/刷新在飞」，链启动先等既有队列清空再派发首步；风控硬熔断/切号/确认重跑统一清零 v6.9.19 闸门与排队状态，杜绝旧闸门残留挡新链或跨账号串味。②Ran 4.2.4 式终态双确认：复用真机终态短语表，上一步留下动作日志且定义了终态短语时须命中终态才放行下一步，零动作日志的跳过步骤不强求，90s 单步超时与 25 分钟整轮熔断原样兜底，节奏更快且不并发。③薛 815 式顺序标记与两轮间隔：每步派发打「顺序标记 n/N」，链尾汇总未留动作日志步数与前序占用放行步数（纯展示零发包）；相邻两轮自动链最小间隔硬下限 10 分钟。④根治真机 18:23~18:24 芭芭农场「【限时】逛一逛领200肥」重复领 4 轮自旋：农场无 (n/m) 阶段号的同键多阶段任务连续成功领取 ≥2 次而服务端状态未变即加入今日跳过，带阶段号的真多阶段任务豁免。⑤跨模块同名奖励标题归一化去重（「去玩一玩森林解压王」与「玩一玩森林解压王」不再各领一次），不改多阶段豁免。⑥保护地同骰子数 5s 内重复出现不重发 rollDice；能量雨首页桥未就绪/查询失败补跳过说明日志（60s 节流），消除「排第一却零日志静默空过」。全项零新增发包、零风控/门禁/分榜判据/今日入账口径/主题改动，总发包数下降。\n",
                @"【调度按完成确认串行+顺序真生效+统一串行总闸】v6.9.19：①完成确认型串行——此前 runStepAtIndex 每步固定 4s 就派发下一步，且只等 vitalityTaskRunning/sVitalityRefreshPending/sManorDrawRunning/sGbRunning 四把锁，庄园/金豆/农场/新村/保护地/海洋/摸鱼/物种等异步 RPC 模块不占锁，导致多模块同时在飞、发包与日志顺序由回包速度决定（真机 16:47:48~16:48:10 领奖励/绿洲乐园/海洋任务交错，「玩一玩森林解压王」领3次、「健康问题」做/领各2轮）。现每步派发后关完成闸门，下一步须等闸门打开（无队列刷新 3s 稳定窗 / 有刷新 4.5s 窗口）且四把锁清空才派发；轮询 4s→1.5s，保留单步 90s 超时与整轮 25 分钟熔断兜底，绝不死锁。②刷新按模块独立按序——executeNextVitalityTask 队列清空时原按 executedScenes 一次广播全部场景的 2.5s 刷新（16:47:54/16:48:03 绿洲与海洋同秒各打一行），且 v6.9.16 后 sVitalityAutoRefreshRounds 全链共享 8 轮令前排吃光后排配额；现串行链内只刷新当前步骤对应场景、一次只发一个场景、每模块至多 2 轮独立预算，非链路径（手动/后台循环）保持原逻辑零回归。③统一串行总闸——链在跑时手动/长按单跑（日常任务类）统一排队到链尾按 3s 间隔补跑，post-scan 庄园/海洋/复活旁路不再并发插队；能量线 collect/self/water/scan 保持即时不耽误收能量。④顺序真生效——首轮/补漏/侦察三级调度均应用自定义顺序，顺序页保存后当前链剩余未派发步骤即时按新序重排（已派发不动）；右上角快照新增完成闸门/本模块刷新轮次/排队手工单跑数，重度面板显示排队数。零新增发包、零风控/门禁/分榜判据/今日入账口径/主题改动，实际重复刷新发包下降。\n",
                @"【森友榜兜底名实时回填+新村终态判定】v6.9.18：①真机 17:19 森友榜后收的3位已显示真名（*胜华/*刚/*晓红），早先4位仍停在「好友·uid后4位」——根因是 v6.9.16 写榜时把兜底名固化进持久字典 n 字段，而 loadRank 只在 n==「好友」时才回查 friendsName，v6.9.17 反查补到真名也刷不出旧条目。现把「好友·uid后4位」兜底名纳入同一实时回查条件，补到真名即替换显示并顺手更正持久 n 字段；打开/切换榜单即自动回填，零新增发包、分榜判据/入账/风控零改动。②蚂蚁新村 16:58/17:05 已打「今日加速产币任务已全部完成（服务端无待办，其余3项需手动交互已跳过）」看板仍待跑——根因是跳过版保护 afAutoItemsAllDoneSkippedSummary75 正则只认「已完成 a/b 项，其余 c 项需手动交互已跳过」，不认「服务端无待办」写法，令 #full 不置位；快照新村 doneLogs 又漏登记这条终态短语。现扩展识别「服务端无待办」终态并补进 doneLogs，纯展示判定、零发包与成功判据改动。",
                @"【森友榜昵称反查补齐】v6.9.17：真机 v6.9.16 森友榜 4 位随机森友仍只显示「好友·uid后4位」——根因是既有官方按 uid 批量反查昵称链路 queryExistingAccounts（ensureFriendProfilesLoaded，8s 防抖/50 个一批/走 safeFlushBridge）采集来源仅 friendsRank/waterFriendIds/energyRainGrantFriends/manorHireFriendIds/friendsName，自 v6.9.3 分榜判据收窄后随机森友进了森友榜却脱离了反查集合；而气泡收取回包里 userBaseInfo/userEnergy 是本人、气泡项只有 userId/bubbleId/collectedEnergy，被动补抓必然落空。现把森友榜与好友榜今日 uid、friendsBubbles.allKeys 并入「仅展示用」缺名反查集合，扩展回包补抓容器覆盖 contactsDicArray/accounts/accountList/userInfoMap 等，补到昵称即按账号落盘并 post AFRankNamesUpdated6917 通知让已打开的榜单即时重绘；严格只补空 friendsName，绝不写 afRealAlipayFriendUids，分榜判据/入账/风控/发包参数零改动。",
                @"【调度自旋收敛+森友榜身份兜底】v6.9.16：①刷新预算按整轮计——原串行链每派发一步清零 sVitalityAutoRefreshRounds，令 8 轮上限形同虚设，2.5s 刷新反复回捞同一批任务刷屏；现只在全新一轮串行链开始时重置，上限真正生效。②同一任务跨场景去重——按 action+标题挡住队列与本轮已提交的同名浏览/完成/领取任务，杜绝领奖励/绿洲乐园/海洋重复入队，不写完成缓存、失败仍有重试机会。③串行链自带 25 分钟总时长熔断、单步等待 210s→90s、超时一并清在途队列与 vitalityTaskRunning——修中途退出/桥断后旧队列永久占锁导致保护地/新村排不到的问题，按超时安排 15 分钟后静默补漏。④右上角进度文案修正——等待态显示真实等待秒数(≤90s)，非等待态才显示整轮耗时，不再把整轮耗时误写成「等前序模块 2028s」。⑤森友榜身份兜底——显示名册补抓独立于 isCollectBubbleResp 门槛(分榜判据未动)、friendDisplayNameForUser 兼容 NSString/NSDictionary，真名仍缺失时榜单显示「好友·uid后4位」可区分不同森友。零新增发包、零风控/门禁/入账口径放宽。",
                @"【森友榜昵称补抓】v6.9.15：真机 15:54 森友榜 4 位(5/4/2/1g)全显示「好友」占位——根因是显示名册 friendsName 的两处写入均覆盖不到随机森友：总榜 totalDatas 只含支付宝好友/总榜用户，而 matchFriendIdAndBubbles 的 !isCollectBubbleResp 门槛把 collectEnergy 收取回包排除；收能量后 friendsName 恒空，写榜/展示/收取日志三处只能回落「好友」。现 recordCollectedEnergyFromResponse 成功入账时按已确认 userId 从该气泡与好友页回包补抓昵称(只补空不覆盖已有真名、严格校验候选 uid 防串名)，并兼容名册 NSString/NSDictionary 两种存储；写榜、榜单回查与「成功收取好友X的能量」日志三处同步拿到真名。零新增发包、零风控/门禁/分榜判据/入账口径改动。",
                @"【无纸化阅读满额尾差补记】v6.9.14：真机 11:01 无纸化阅读服务端已打满 150/150 g，但看板分项只记 140 g——根因是临近满额每章开头查询 /user/forestPro 时，一旦读到 current>=total 就只打「今日已满额」并直接 return，漏记上次结算基线 lastEnergy 到 current 的 10 g 尾差（章末查询分支原本按差值正常记账）。现章首满额早退分支在本轮已建立基线(lastEnergy>=0)且确有上涨时补记 current-lastEnergy 并走统一 addPlayEnergy 记账入口（分项名「无纸化阅读」），打一行「补齐服务端尾差 +Xg」；本轮首章即满额(lastEnergy<0，能量来自服务端既有进度)仍不补记，避免重复入账。统计口径保持「今日=全部入账总和」不变，零上报节奏/发包/门禁/去重/风控改动。",
                @"【跨天榜单清零+长按补跑真生效+黑名单扫描过滤】v6.9.13：①真机 12-30 好友榜合计 350g 中仅 76g 为当日实收、274g 为 12-29 残留——根因是启动 initializeManager 跨天分支提前把 todayCollectedEnergyDate 写成今天，令 checkAndResetTodayEnergyIfNeeded 判「同日」跳过两榜与分项清零；现跨天清零统一收敛到单一入口，不再提前写日期，好友榜/森友榜与今日统计严格同日。②v6.9.12 长按单独补跑只清 #full、不清各模块内存今日标记与进度字典，能量雨/打地鼠/光盘的 s*DoneDate==today 不看 force 直接静默 return（长按能量雨两次零发包零日志）、无纸化阅读 doneToday 同样早退；现 force 补跑放行这三个模块的当日完成标记（保留进行中锁并对 force 打跳过说明）、阅读新增 runFromHomeLoopForced6913 放行 doneToday、afClearDailyModuleFull6912 同步清该项进度字典 done/total，确认卡文案如实说明进行中/风控冷却仍会跳过；风控、名额、静默窗与发包参数零放宽。③好友黑名单此前只拦浇水与 collectBubbles:，扫描阶段仍对已屏蔽好友打「收取好友能量球」误导日志并入队；现扫描处一处拦住 AVAILABLE/WAITING/canHelpCollect 三分支，本人能量不受影响。主题/液态玻璃零改动。",
                @"【日常任务状态长按单独补跑】v6.9.12：仿薛 3.3.3 态势感知「长按任务色块 → 确认卡 → 单独补跑一次」，给日常任务状态面板 15 个任务胶囊加 0.5 秒长按手势（allowableMovement=CGFLOAT_MAX 防手指微抖失败），弹系统确认卡说明「只重置这一项，其他项与整轮进度不变；不改轮次、不开启新一轮，仍受总闸与风控门禁约束」。确认后仅清该项 #full 今日完成标记（AntForestManager.afClearDailyModuleFull6912，按 UID+日期隔离），再复用手动面板既有单项补跑出口 manualRunAction / afRunDonate61Forced / AFBookRead.runFromHomeLoop，零新增发包入口、零重复链路；单跑前统一过 afAutomationBaseGateOpen 三件套门禁，不改任何发包参数、成功判据、去重、风控与分榜口径。",
                @"【V781超时刷屏收敛+运动/步数复活弹性回读】v6.9.11：①00:37~00:38 账号2真机日志 V781 一轮连刷 8 条「无有效回包（超时，继续下一项）」、每包白等 6s 共空发 15 包：根因是超时回调逐条打明细且熔断只认「连续空壳≥10 / 当日90包」，超时不计数不熔断。现逐条超时明细删净（超时数已由「本轮汇总」承载），单轮连续 3 次超时(≈18s 无有效回包)即判桥暂不可用、清空剩余队列提前收口，下一轮桥恢复照常自动重试；零新增跨轮冷却/风控参数、零漏领风险。②运动路线/步数复活/运动商家「每次跑不完·3分钟后补跑」根因：steprevive 17项≈37跳×1.5~2.0s≈65~75s，固定 75s 回读正好卡在末尾，回读落在中途只拿到 run:1 无 fin:1 被误判未跑完。现 JS SAVE 统一带 tq（总发包数），自动与手动 force 两处固定回读合并为单一弹性回读出口：按 tq 动态算上限 clamp(20s+tq×2.2s, 45s, 300s)、每 15s 轮询，act/q 仍在增长即继续等，连续 2 轮无增长或触顶才按无 fin 收口，拿到 fin:1/stop:1 立即收尾。所有发包参数/桥/成功判据/门禁/去重/风控/分榜判据/入账口径零改动。",
                @"【进森林即睡：取消进食等待，回归极简判据】v6.9.10：①按「20:00 后什么时候进蚂蚁森林就什么时候睡，不必等吃完」撤销 v6.9.7~6.9.8 的进食中前置拦截与补发「必须空盆」条件，进食中也照常发 sleep，仅在服务端新鲜真值已睡(SLEEP/SLEEPING)或明确外出(被雇佣 HIRE 等)时跳过；②被雇佣外出不发包、不占名额，召回回来后（在家真值 HOME 或缓存过期兜底）下次进森林即发 sleep，与自动投喂互不阻塞；③既然进食不再阻塞，名额回收机制兜底服务端拒睡：距上次发包>=15分钟、未睡且未明确外出即释放名额补发，当日补发上限由2放宽至4（首轮1+补发4=5次，仍不刷包）。发包参数/桥/门禁/时段(20:00~次日07:59)/UID名额隔离/风控/分榜判据/入账口径零改动。",
                @"【全链路复查收尾：删判定日志+结果日志单出口+睡眠文案纠正】v6.9.9：①真机22:04补发第1次后小鸡已确认入睡，v6.9.5~6.9.8为排查加的「小鸡睡觉判定 · <原因>」一次性日志整条链删净（函数与全部6处调用点），跳过事实仍写afSleepDecision61决策记账与afSleepSkip61_按日键（导出detail可见），普通日志不再刷排查项；补发日志改准确文案（无新鲜真值时不再显示「服务端真值 （未睡/未进食/在家）」）；②从头到尾复查日志链路：删除V781 13处与afV781LogResult687一对一重复的明细结果日志（厨房垃圾/果园食材/每日食材/零食机/亲密家庭/AI厨房/改分/限定活动），结果统一由单出口打印并计入成功/跳过统计，入口检查/汇总/过程异常日志不动；③修庄园状态文案：isEating含睡眠态（防空盆误投喂），原日志一律报「小鸡正在进食中」，现按真实isSleeping区分「小鸡睡眠中」/「小鸡正在进食中」，判据与发包零改动；④核对内存5分钟节流、高频日志300秒/30秒节流、发包去重闸门与每日轮次上限均健全，零发包参数/门禁/风控/分榜判据/入账口径改动。",
                @"【小鸡睡觉真值补全+名额补发修复+V781日志降噪】v6.9.8：①真机21:55判定日志「进食状态=无真值｜在家缓存=无缓存｜补发=0/2」暴露v6.9.7补发判据三重锁死：subFarm回包不带animalFeedStatus/animalInteractStatus导致两项缓存恒为空、旧版20:00发包未写afChickenSleep518SentAt_导致lastSent=0。现AntForestManager新增afManorOwnFeedStatus698，纯读已有enterFarm回包的盆内余粮/倒计时/睡眠态（零新增发包，按UID+5分钟时效），进食中日志直接显示EATING(盆内180g/倒计时02:26:33)、空盆显示EMPTY(空盆)；②名额释放补发改为以该综合真值判据：明确已睡(SLEEP)不发包、明确进食中(EATING/盆内>0/倒计时>0)不占名额、明确外出才拦截(无在家缓存不再硬拦)，lastSent缺失时按当日20:00兜底，仍保持距上次发包>=15分钟且当日补发<2次（一晚最多首轮1+补发2=3次，不增风控）；③V781逐条「发包/回包」普通日志收敛（发包/回包/空壳计数已由本轮汇总承载，仅空壳异常保留明细），入口检查/结果/汇总日志不动，单轮日志显著减负；④零发包参数/门禁/风控/分榜判据/入账口径改动。",
                @"【V781睡眠UI清理+小鸡睡觉名额释放补发】v6.9.7：①真机21:48判定日志已定位到「今日已发包（名额已占）」——根因是v6.5.84发出即记账：20:00发包时小鸡仍在进食（21:27盆内180g/倒计时2:54:40），服务端拒睡但当日名额锁死整晚不再试。现改为：进食中（服务端新鲜真值EATING）跳过且不占名额；发包成功同时记录发送时刻afChickenSleep518SentAt_；名额已占时若服务端真值明确「未睡且非SLEEPY误判+不在进食+在家」、距上次发包>=15分钟且当日补发<2次（一晚最多首轮1+补发2=3次，不增风控），自动释放名额补发并打印释放原因；②V781睡眠重复项代码已在v6.9.5/v6.9.6删净，但设置页仍保留无效的「小鸡睡眠/叫醒」开关与「小鸡睡眠开始时间」行、判定日志仍打印V781睡眠开关，本次一并移除，并改为显示进食状态/在家缓存/补发次数，避免误以为V781睡眠还在；③21:10那份含「版本=693」与回包样本的V781日志属升级前旧版历史记录，不代表当前版本；④零发包参数/门禁/风控/分榜判据/入账口径改动。",
                @"【全量排重收口+防重复发包链闸门】v6.9.6：逐项核对全部64个发包operationType、112处发包点与每日去重键，收口2处真实残余重复并加机器防回归闸门。①庄园小鸡肥料罐：删除庄园enterFarm回包逐罐collectManurePot链（AntForestManager原逐罐potNum>=100发包），统一由芭芭农场批量链收取（manurePotNOs合并+15秒节流，真机已证生效），杜绝同批肥料罐双链双发与风控计数；②厨房每日免费食材：旧厨房链runManorKitchenBackground与V781厨房入口同发collectDailyFoodMaterial（同op同source同参数、各自独立日键），改共享当日去重afTryClaimKitchenDailyFood696先到先得，保留双入口兜底但每天只发一次；③防回归：新增tests/check_dup_rpc.sh并挂入推送前静态自检7.52，按op锁定发包点上限白名单，硬禁collectManurePot>1、V781重复sleep入队、collectDailyFoodMaterial双链无共享去重，后续新增同一op第二处发包必须显式登记业务区分才能过检，从机制上避免再添加重复功能；④V781小鸡睡眠handler与设置开关保持v6.9.5停用状态不动，待极简链判定日志确认后再定夺。零森林首页链路/门禁/风控/分榜判据/入账口径改动。",
                @"【小鸡睡觉单链去重+全判据一次性日志】v6.9.5：①真机开关已开但20:00后小鸡未入睡——根因排查需要看到每条门禁/判据的真实取值，给极简睡觉链新增「小鸡睡觉判定 · <原因>」一次性日志（每个原因当日仅1条，不刷屏），同时打印睡觉开关/V781睡眠开关、当前时刻、20:00~07:59时段、今日名额、自家鸡在家缓存、三件套总闸与桥状态；②两条睡觉链路确实重复（均发queryLoveCabin→com.alipay.antfarm.sleep），且V781单飞6.5秒认领窗口会把剥空的极简链回包误认领：保留v6.0.3极简链（20:00~次日07:59，独立开关afEnableChickenSleep61，真机已证sleep包生效，覆盖首页/庄园触发），停用V781的chicken_sleep入睡入队（原22:00窗口+canSleep/hasSleepToday回包判据易假阴性且与极简链重复发包），V781其余8项扩展与sleep handler保留不动；③零发包参数/门禁/风控/分榜判据/入账口径改动。",
                @"【最优收尾：删残留检测+修小鸡睡觉领奖误报+内存真降载+旧键迁移】v6.9.4：①删除移植成功后已无用的检测代码：V781载荷结构/关键分支样本探测日志(v6.8.3/v6.8.5临时诊断，曾单轮刷3大段字典撑爆日志)、PK队伍名单采集afCapturePkTeamIds689FromResponse及周键(v6.9.3判据已只用friendsRank.allKeys∪afRealAlipayFriendUids，采集零参与)，严格PK opType硬闸保留供前端PK交互隔离；②修真机「让小鸡去睡觉」1次领奖却刷10条成功领取饲料奖励：领奖发包改专用callbackId rpc_manor_award_+8秒在途一次性消费，仅haveAddFoodStock>0或确认为领奖回包才记成功与回补投喂，不再把后续memo=SUCCESS普通回包误算领奖；③内存警告真降载：5分钟日志节流、临时缓存无条件清、日志内存态裁至最近120条、清URLCache，零发包判据/门禁/风控/入账改动；④补v6.5.8之前无UID后缀旧键幂等迁移afMigrateUnscopedKeysIfNeeded694（首次设号/切号执行，只迁不覆盖、迁完删旧键，白名单严格排除两榜与afRealAlipayFriendUids/PK名单，绝不串号）；⑤每日日常轮次上限核对：v6已有首轮1+补漏≤2+静默侦察≤2=5轮/天，与薛815默认5等价，不重复叠加；V781代次升694。",
                @"【回归5.x原版成功判据：通讯录权威集合+显示缓存剔除】v6.9.3：真机v6.9.2好友榜仍45人，根因是v6移植时漏掉5.x原版v4.8.57/v4.8.62已验证成功的两块核心——①afRealAlipayFriendUids（只由contactsDicArray支付宝通讯录写入，气泡/复活/榜单回包绝不碰）；②判据从friendsName显示缓存（气泡回包19900/总榜20359都会写入随机森友昵称）与waterFriendIds/energyRainGrantFriends中剔除。现严格回归原版v4.8.62判据：好友集合=friendsRank.allKeys(真总榜，isTotalRankResponse守卫挡PK榜)∪afRealAlipayFriendUids_<UID>(通讯录权威集合，按账号隔离)，friendsName仅用于显示昵称；在集合→好友榜，不在集合但可收能量→森友榜，名册未就绪→好友榜兜底；历史错位条目按同一判据双向幂等归位，无需重收，日志输出「榜单归位 · 归位好友A位 / 森友B位（支付宝好友M位）」；V781每日去重代次升693，零森林首页链路/门禁/风控/入账口径改动。",
                @"【分榜判据定型：通讯录好友名册直判+双向归位】v6.9.2：真机取证本账号支付宝通讯录只有5位好友（栋/可乐/理/理/周。ZL），此前森友榜的「世界和平/柠檬/韩佳悦/*浩林/*秀敏」本就是PK赛随机森友，v6.9.1作废污染名单后误把5位真森友一并对齐进好友榜、森友榜清空。①分榜判据改用支付宝通讯录权威好友名册friendsName∪friendsRank∪waterFriendIds∪energyRainGrantFriends（均来自非PK好友链路，明确剔除可能混有随机森友的friendsBubbles，且不单独用friendsRank窄集合判归属，杜绝v6.1.5「理」误判复发）：在名册→好友榜，不在名册但可收能量→森友榜，名册未就绪→好友榜保守兜底；②归位恢复双向幂等（无一次性标记、不清空任一榜），好友榜里的随机森友归位森友榜、森友榜里的支付宝好友归位好友榜，能量求和并合并真名；③不再依赖易污染的PK队伍名单，日志输出「榜单归位 · 归位好友A位 / 森友B位（通讯录好友M位）」可验证；④V781每日去重代次升692，零森林首页链路/门禁/风控/入账口径改动。",
                @"【分榜污染根治：收紧PK名单采集硬闸+作废旧污染名单】v6.9.1：v6.9.0真机日志定位到根因——PK队伍名单捕获挂在过宽的isPkOrPvp分支且采集了friendRanking（支付宝好友排行榜），导致collectEnergy/queryEnergyRanking/queryFriendHomePage/listTaskopengreen等普通好友回包全被灌进队伍名单（真机「本周100位」），「世界和平/柠檬/韩佳悦/*浩林/*秀敏」等支付宝好友因不在缓存名册却命中污染名单而被判进森友榜，故归位只搬回1位。①采集加严格硬闸：仅isStrictPkOperationName为真且非filluserrobflag的真PK赛opType才采，且彻底删除friendRanking采集源（仅留pkRanking/pkRankList/pkDatas/energyChallengeRank/challengeRank/rankHeadPortraitVOS/extendInfo.rankHeadPortraitVOS/currentSeasonInfo/seasonInfo）；②队伍名单与周键升为afPkRankFriendIds691/afPkRankFriendWeek691，被污染的旧名单整体作废、无一次性标记、装上即清净重抓；③好友证据并集与好友榜只进不出归位保持，旧污染名单失效后森友榜残留好友在下次打开榜单/收能量时自动归位好友榜；④V781每日去重代次升691，零森林首页链路/门禁/风控/入账口径改动。",
                @"【分榜归位根治：历史错位好友即时归位+好友榜只进不出】v6.9.0：修复v6.8.9真机「已捕获PK队伍名单但之前收的错位好友仍未归位」问题。①根因：v6.8.9只认friendsName∪friendsRank作支付宝好友证据，而之前收过能量的好友常只留在气泡/浇水/能量雨缓存，PK榜回包又含支付宝好友（历史诊断实测「队伍∩支付宝好友=19」），导致这些好友命中PK队伍名单却没命中好友名册，归位时被反复判回森友榜；②扩展好友权威证据为friendsName∪friendsRank∪friendsBubbles∪waterFriendIds∪energyRainGrantFriends（全为非PK支付宝好友链路），捕获PK队伍名单时源头剔除好友，队伍名单绝不混入支付宝好友；③归位改「好友榜只进不出+森友榜按判据重判」，已在好友榜的条目绝不因判据波动搬回森友榜，历史错位好友命中任一好友证据即归位好友榜并合并能量，真实随机森友仍留森友榜；④捕获PK名单后即时触发归位，无需再手动打开榜单，实际归位时打印「榜单归位 · 归位好友N位 → 好友榜」可验证日志；⑤跨天两榜清零与账号UID隔离保持，V781每日去重代次升690，零森林首页链路/门禁/风控/入账口径改动。",
                @"【好友榜/森友榜分榜恢复+历史误判根治】v6.8.9：按用户选择走方案③恢复分榜，逐项对齐 5.x 原版 v4.8.62 判据并补齐真实 PK 队伍名单数据源，杜绝 v6.1.5/v6.3.3 反复踩过的坑：①AntForestManager 从真 PK 赛回包 10 个榜/头像字段(friendRanking/pkRanking/pkRankList/pkDatas/energyChallengeRank/challengeRank/rankHeadPortraitVOS/extendInfo.rankHeadPortraitVOS/currentSeasonInfo/seasonInfo)只读捕获真实队伍名单 afPkRankFriendIds，剔除自己、同周(周一06:00换周)累积合并、封顶100、按账号UID隔离，绝不影响前端 PK 视图与 friendsRank/friendsName 总榜缓存；②归类判据=支付宝好友权威名册(friendsName.allKeys ∪ friendsRank.allKeys，含通讯录 contactsDicArray，绝不单独用 friendsRank 窄集合)优先归好友榜，非好友且在 PK 队伍名单内才归森友榜；未抓到 PK 队伍名单时一律好友榜(等价 v6.1.5 保守兜底，零误判)；③归位由「单向清空森友榜」改为双向幂等(无一次性标记早退，每次写榜/开榜按当前判据把两榜合并重算、丢弃无效项、合并能量与真名)，存量「理/可乐」等误记好友归位好友榜，真实随机森友归位森友榜；跨天两榜清零与账号隔离保持。④庄园V781每日去重代次升689，零森林首页链路/门禁/风控/入账口径改动。",
                @"【庄园V781真机收尾：汇总链尾对齐+AI厨房固定3种食材+失败明细直出】v6.8.8：v6.8.7真机(版本=687)日志证实8入口/15发15收/0超时/0空壳，并首次落地「AI厨房任务领奖 成功(服务端确认成功)」。针对日志暴露的3处问题收尾：①本轮汇总此前在kitchen_tasks延迟0.6s的step入队前打印，漏计后续领奖成功(显示成功0/成功项无)；新增延迟块活跃计数sV781PendingBlocks688，仅在队列、在途、延迟块三者全空时才打汇总；②AI厨房回包{memo=做饭食材个数错误;resultCode=AI_KITCHEN11;success=0}，根因是旧PickKitchenCombo按「最多3种」取不足3种也发包；对齐薛_afManorV781PickKitchenCombo改为count>0的ingredientId升序排序后恰好取3种，不足3种直接跳过并写明原因；③失败明细新增afV781ErrDetail687优先输出服务端memo/resultCode，AI厨房与乐园改分不再用「未返回评分/奖励明细」掩盖真实错误。每日去重代次升688，零森林首页链路/榜单/开关/门禁/风控/入账口径改动。",
                @"【庄园V781全量最优加固：4处缺陷修复+5项真收益增强+可验证成败汇总】v6.8.7：①缺陷修复：信封元字段ariverRpcTraceId/header纳入载荷白名单，彻底修掉内层{success=1}被外层壳抢占；空壳判定改为跨进程「本轮是否有业务字段回包」累加，不再被最后一条回包覆盖；桥卸载/风控时清队列防卡死，超时认领窗口与6s对齐并加1s迟到忽略，每日90包/连续10次空壳熔断；AI厨房与集市回包统一同步foodStock/foodStockLimit。②真收益增强：新增庄园侧游戏中心宝箱(ANTFARM queryGameList→drawGameCenterAward，对齐薛manor_gc_list/manor_chest_draw)、小鸡睡眠/叫醒(queryLoveCabin→sleep/wakeUp，仅设定时段且服务端明确canSleep/!hasSleepToday/非进食才发)、乐园改分奖励明细与剩余局数驱动(最多5局)、厨房任务relist重试、家庭/厨房任务安全过滤afV781TaskIsSafe687。③细粒度开关：「蚂蚁庄园设置」新增第三分区，7个独立开关(亲密家庭/AI厨房/零食机/乐园改分/集市与宝箱/限定活动/小鸡睡眠)及做面包保留饲料(默认1710g)/最早小时/睡眠开始时间(默认22:00)可调，默认全开。④可验证性：每项落地统一打印「庄园V781：结果 <功能名> 成功/跳过/未成功（明细）」，一轮结束打印「庄园V781：本轮汇总（入口/发包/回包/成功/跳过/超时/空壳/成功项）」，凭汇总行即可确认功能成败。每日去重代次升687，零森林首页链路/门禁/风控熔断/入账口径改动。",
                @"【庄园V781风控加固与日志口径收尾】v6.8.6：v6.8.5真机(版本=685)日志证实V781全链路已跑通：单飞发包不节流后12发12收全配对，集市5项detail均返回真实状态NO_ENOUGH_POINT(乐园积分不足，非代码缺陷)，AI厨房回包{success=1}确为成功但服务端不返评分，限定活动已于17:48真实领奖成功。针对风控与误导日志收尾：①单飞泵加0.3秒最小发包间隔(真机6秒连发22~23包偏密，拉长至约12秒、峰值速率减半，不触发服务端频控)；②版本代次变化/重启触发的自动全量重跑每日最多3次，防连续发版当天反复刷包；③AI厨房日志不再把{success=1}误报成「评分0」，改为「成功（服务端未返回评分）」；④乐园改分计数按UID+北京日重置，不再跨版本累加成「第3局」；⑤载荷探测业务键全为0时优先保留resData内层，避免误选含ariverRpcTraceId/header的外层壳。每日去重代次升686，零森林首页链路/开关/门禁/风控熔断/入账口径改动。",
                @"【庄园V781真机跑通后续：发包不节流+集市/厨房字段适配与卡点打点】v6.8.5：v6.8.4真机(版本=684)日志证实载荷探测完全成功——resData本就是NSDictionary且含31~44个业务字段，单飞12发12收全配对，并首次落地真实业务「乐园限定活动领奖成功」。针对剩余卡点补齐：①取消发包日志按tag 60s节流(单飞串行已保证一发一收有序，旧节流把5次mall_detail发包记成1条，造成「1发5收」假象)；②AI厨房兼容真机字段aiKitchenCanCook/aiKitchenIngredientList/dishName别名，避免字段错位导致不做菜或误报评分0；③集市detail逐项输出暂不兑换原因(状态阻断/非饲料/库存超上限/已兑过)，不再静默跳过；④当日首条mall_detail/kitchen_cook/opt_award/kitchen_enter各打印一次载荷样本，下轮日志可定死集市不兑与厨房评分0的确切原因。每日去重代次同步升685，零森林首页链路/开关/门禁/风控/入账口径改动。",
                @"【庄园V781空转轮不白占当日名额+版本代次自动重跑】v6.8.4：v6.8.3真机日志显示17:43:01入口检查全绿(桥=庄园/url=有)却一条发包都没有。根因：7个入口的当日完成标记afManorV781_680_<tag>写进NSUserDefaults，16:55那轮v6.8.2空转已把当日名额全占满，17:42重启后新进程虽清空内存队列，仍被持久化done标记挡住整天不再跑。现补齐：①每日去重键加版本代次afV781Epoch684(684)，升级后旧版当日done自动失效、新版本当天即可重跑一轮；②每个V781回包记录「载荷是否为空壳」(跨进程持久化)，若上轮全为空壳则清当日7个入口done与单步集合发起限速重试(间隔60分钟、每日最多3次)，空转不再锁死一整天；③入口检查日志加版本号，下轮日志可直接确认装的是哪一版。零森林首页链路/开关/门禁/风控/入账口径改动。",
                @"【庄园V781回包载荷深度探测+空壳不算成功】v6.8.3：v6.8.2真机(进庄园页)日志证实单飞串行完全生效——12发12收、tag 100%一一配对，回包归属错配彻底解决；但所有回包respId/op为空、业务字段几乎取不到，集市/限定/家庭/厨房任务列表全为空导致业务链空转，且空回包被旧成功判据(无错误码即成功)记成「已收厨房垃圾/AI厨房做菜完成/乐园改分上报成功」等假成功。现补齐：①回包载荷深度探测(afV781PickPayload683+afV781AsDict683：按resData/data/result/response/payload/bizResult顺序解析，兼容业务JSON被包成JSON字符串或单元素数组，取业务键最丰富的一层交给V781状态机；放行判定仍按原始resData/rawDict其它链特征执行，不误伤森林/芭芭农场等链路)；②当日首条回包打印一次「回包结构样本」诊断日志(顶层键/resData类型/载荷键/样本)，每条回包日志附载荷键数，下轮真机日志即可定位业务字段所在层；③收紧afV781IsSuccess680：只剩元字段的空壳回包不再算成功，有明确业务字段或成功码仍照常判定，杜绝假成功日志。零森林首页链路/开关/门禁/去重/入账口径改动。",
                @"【庄园V781单飞串行状态机：一发一收+在途唯一归属+超时兜底】v6.8.2：v6.8.1真机(进庄园页)日志证实入口/发包/回包诊断全通、7入口包全发出，4条入口回包靠强特征命中并推动二级动作包(收垃圾/签到/做菜/领奖)，但支付宝回包respId与operationType全被剥空，导致14包并行在途时二级动作回包无法归属tag、无一条成功日志落地。改单飞串行状态机：①7路并行错峰改为串行队列(afV781Enqueue682入队+afV781Pump682泵)，任意时刻最多一个在途包，收到其回包或6s超时才推进下一包(单轮60包上限防死循环，同日重入不打断在跑链，仅新一天重置队列)；②回包归属改在途唯一tag(afV781OnResponse682：精确callbackId须与在途一致、respId/op非空非v781或带afV781LooksLikeOtherChain682其它链特征一律放行，其余认领为在途回包并合成tag推进)，彻底绕开respId/op被剥空；③总线isV781Resp681同步放宽到单飞在途无特征回包，仍经handleManorResponse原有风控熔断；④各handler的fan-out发包与延时全部改入队，由队列天然串行。零森林首页链路/成功判据/入账口径/开关改动。",
                @"【庄园V781回包特征兜底路由+全链诊断日志】v6.8.1：真机日志显示v6.8.0的V781扩展链无一条结果日志。根因：回包路由仅认callbackId前缀rpc_manor_v781_，支付宝回包剥掉callbackId/opType时整条状态机失效，且回包可能被总线误分派到森林领奖励链；同时入口/发包无日志无法观测。现补齐：①三层回包tag推断(afV781InferTag681：①callbackId精确前缀→②45s内按opType匹配V781发包窗口afV781TrackSent681→③仅V781活跃期按强特征字段映射确定tag，且respId非空但非v781一律放行不抢占森林/芭芭农场链)；总线加isV781Resp681阻止V781回包被森林链截胡，仍经handleManorResponse原有风控熔断检测；②全链诊断日志(入口一次性打印门禁/桥/url状态，发包按tag60s节流打印op与桥类型，回包按tag60s节流打印respId与op)，下一轮真机日志即可区分没发包/发了没回包/回包字段不符。零森林首页链路/成功判据/入账口径/开关改动。",
                @"【庄园V781完整扩展链：首页兜底+回包逐级推进+集市/限定/AI厨房做任务领奖】v6.8.0：按薛3.3.3(815)原生V781状态机完整补齐三块：①桥选择加森林首页jsBridge兜底(afV781Bridge680→effectiveManorBridge，可见庄园桥优先、否则回落首页桥，首页即可发包，不再强制进庄园页)；②回包按rpc_manor_v781_<tag>精确分派逐级推进(afHandleManorV781Response680，afV781TagFromRespId680精确提取tag避免前缀误命中)，改动都由真实回包字段驱动、单步afV781MarkStage680去重防重复发包；③补齐集市(getMallHome→getMallItemDetail→buyMallItem，按itemStatusList排除REACH_LIMIT/NO_ENOUGH_POINT、商品名解析饲料克数且兑后不超lastManorFoodStockLimit才兑)、限定活动(queryOptionalPlay→doFarmTask伪完成→finishTask→receiveTaskAwardantfarm领奖，排除交易/支付/充值类任务)、AI厨房(enterAiKitchen→cookAiKitchen按ingredientList选食材→listFarmTask→finishTaskantfarm/receiveTaskAwardantfarm做任务领奖)，并保留厨房垃圾/果园食材/每日食材/零食机做面包(保留1710g饲料)/亲密家庭签到+任务+权益/小鸡乐园改分全链。每项按UID+北京日每日一次，受三件套门禁/庄园开关/风控冷却/活跃时段/静默窗约束；零森林首页链路/成功判据/入账口径改动。",
                @"【庄园页扩展：进入庄园界面才触发】v6.7.0：薛 3.3.3(815) 的庄园新扩展（亲密家庭/小鸡乐园改分/乐园集市/乐园限定活动/零食机/厨房垃圾）在森林首页 H5 桥无路由（v6.5.77 真机证伪），现改为仅在用户真正进入庄园 H5 页面（manorBridge 已挂载可见）时触发（runManorPageExtensions670 挂在庄园日常体检后），每项按 UID+北京日每日一次；enterKitchen 探路后按 garbageAmount 收厨房垃圾、按 snackMachineInfo.enabled/costFood 且在保留 1710g 饲料前提下做面包（makeSnack）；亲密家庭 enterFamily→familyAwardList→receiveFamilyAward 领未领奖励；小鸡乐园 initFarmGame→recordFarmGame 改分；乐园集市 getMallHome / 限定活动 queryOptionalPlay 只读查询不扣分；受三件套门禁/庄园开关/风控冷却/活跃时段/静默窗约束，森林首页绝不发送。",
                @"【补漏只补残留+末次确认轻量化】v6.7.0：把静默补漏轮(runMode=1)由「全量重跑所有已开启模块」改为「只补残留」——按每日完成集合 afDailyDoneKey6518 的 #full 标记过滤掉今日已完成的模块组（按连续相同 stepKey 为一组整体移除，绝不拆散模块内部多步），只跑未置 #full 的残留模块（含上轮超时未跑完的模块，因其不会置 #full）；领奖励/阶梯大奖(reward)始终保留作复核；第 2 次补漏（末次确认）进一步缩为「领奖励复核 + 阶梯大奖复核」两步；补漏轮日志从过滤后的真实 stepKeys 生成，无残留时清补漏挂起标记避免空转。首轮全量(runMode=0)与侦察轮(runMode=2)零改动，零发包参数/成功判据/门禁/去重/风控/入账口径改动，省时省电少空跑日志。",
                @"【补漏轮也按你排的顺序跑】v6.6.1：把串行链自定义顺序的应用范围由首轮全量（runMode=0）放宽到补漏轮（runMode=1），进首页补漏/静默补漏时链内存在的模块（金豆/芭芭农场/蚂蚁新村/领奖励/保护地/海洋任务/摸鱼/物种）也按用户排的先后顺序执行，并新增一条「补漏按你排的顺序出发」真实顺序日志（从实际 stepKeys 去重生成，非写死）；能量雨/打地鼠/光盘/庄园仍只在首轮全量加入 steps，子页面即时触发不纳入串行链，afTaskOrderApplySteps 本身按组整体移动、未覆盖组按原相对顺序追加、数量不符兜底放弃，绝不丢步。零发包参数/成功判据/门禁/去重/风控/入账口径改动，其余模块零影响。",
                @"【版本号升 6.6 系列首版 v6.6.0】承接 v6.5.101 全部功能与修复（渐进退避补跑冷却 3/10/20/30/60min封顶、确认重跑清旧队列、顺序文案读真实排序、解救小鱼回包节流、顶栏圆圈箭头短按扫描/长按重跑、金豆判据顺序、步数复活 resData 剥包、新村356条题库、检查更新双仓库）。本次仅版本号由 v6.5.101 升至 v6.6.0，零功能/发包/判据/门禁/去重/风控/入账/布局改动；afIsVersionNewer 兼容 v 前缀与多段数字比较，检查更新判据不受影响。",
                @"【补跑冷却改渐进退避+次数/冷却时间封顶】v6.5.101：把 v6.5.100「3min→连续≥2次固定20min」的两档粗冷却优化为按连续无fin次数渐进退避并封顶——1次3min（偶发丢包快速补）/2次10min/3次20min/4次30min/≥5次60min封顶（afClaimIncompleteWait101），日志尾标如实显示「（未跑完·连续N次·X分钟后补跑）」；streak 持续累加仅用于展示与分档、冷却封顶60min不无限拉长，跨北京日/换号自动失效，任一次真跑完（fin:1成功写当日锁/claim=0空奖2h）或限流中断（stop:1→20min）即 afClaimResetIncomplete100 清零回到3min快速档，冷却到期仍会再试一次、真有奖不漏领。较一刀切20min恢复更快且长时无解大幅降频，压刷屏少撞风控，零发包参数/成功判据/门禁/去重语义/风控/入账口径改动，其余模块零影响。",
                @"【连续2次未跑完自动拉长补跑冷却】v6.5.100：针对12-28账号2运动商家/运动路线/步数复活整日反复「领奖0·无明细（未跑完·3分钟后补跑）」空转刷屏（跨容器回包未达、713MB内存+8次内存警告）——v6.5.96 无 fin 统一记3分钟短冷却，配合5分钟注入定时器会每轮重发空跑。现按 mid+UID 记连续无 fin 次数(afClaimIncompleteCount100)：第1次仍3分钟快速补跑，连续≥2次自动拉长到20分钟冷却(afClaimNoteIncomplete696)，压掉无效发包与刷屏、少撞风控；任一次真跑完(fin:1 成功写当日锁 / claim=0 空奖2h冷却)或限流中断(stop:1→20min)即清零连续计数，冷却到期仍会再跑一次，真有奖时不漏领。日志尾标如实显示「（未跑完·连续N次·20分钟后补跑）」。零发包参数/成功判据/门禁/去重语义/风控/入账口径改动，其余模块零影响。",
                @"【重跑清旧队列+顺序文案读真实排序+解救小鱼回包节流】v6.5.99：①【确认重跑清在跑队列】afForceRerunDailyRoutine697 除重置三级调度状态外，同步清空在跑的 vitalityTaskQueue 并复位 vitalityTaskRunning/sVitalityRefreshPending/sManorDrawRunning/sGbRunning 与 gCurrentExecutingTaskKey，杜绝旧队列霸占串行链 210 秒等待门把排第一的能量雨顶到最后；仅复位运行态，不改任何发包/成功判据/门禁/去重/风控/入账口径。②【活跃期顺序文案读真实排序】16527 原写死的「能量雨→打地鼠→光盘→…」固定文案改为实时读取 afTaskOrderCurrentKeys() 生成真实顺序，不再误导；仅日志文案，零调度改动。③【解救小鱼成功回包节流】8969 解救成功分支加 5 秒节流（新增 sLastAIFishRescueRespHandledAt），切界面积压回包集中到达时 5 秒内只打一次日志、只重拉一次 homepage，压掉 1 秒 9 连刷屏与重复请求；冷却清零照旧、不重复领奖。补漏轮排序与子页面即时触发均保持不动。",
                @"【顶栏圆圈箭头长短按对调：短按立即扫描、长按确认重跑】v6.5.98：按用户要求把 v6.5.97 顶栏圆圈箭头的长短按行为反过来——短按恢复原「立即扫描」入口（等同后台循环一次正常扫描，受风控与全局开关约束），长按 0.5 秒弹「确认重跑？」系统确认框（重置今日完成/补漏/侦察状态并强制全链重跑，跑完自动恢复原有后台任务）。顶栏 6 钮布局、图标、手动面板「确认重跑一轮日常任务」独立卡片与所有链路/发包/成功判据/门禁/去重/风控/入账口径零改动，仅交互映射对调。",
                @"【确认重跑+进森林立即补漏+看门狗75s（对齐太子野3.3.4-34）】v6.5.97：针对「链路没跑完退出、下次链尾保护地/摸鱼/物种时而跑时而不跑」与顶栏圆圈箭头只有「立即扫描」不能重启链路，横向对照薛宇航3.3.3(815)原生步进断点续跑、太子野3.3.4-34「确认重跑/进森林立即补漏/超时解锁」，选定太子野方案落地（薛版需重写原生步进链、依赖原生判定步完成，与本版前端队列+动态push架构不符，风险最大）。①【首页顶栏「确认重跑」按钮】把顶栏圆圈箭头（用户圈出的那个）升级为短按「确认重跑一轮日常任务」（弹系统确认框、保留旋转动画），长按保留原「立即扫描」入口；顶栏 6 钮一比一布局零改动、零功能丢失，另在手动操作面板顶部同步加独立「确认重跑」卡片双入口。确认后调 afForceRerunDailyRoutine697：重置当日完成/补漏/侦察状态(内存+scoped key)并强制 runMode=0 全链重跑，重跑期间靠既有 isScanRunning/sSerialRoutineRunning 锁串行化，90s 后自动恢复；带 afAutomationBaseGateOpen/活跃时段/能量静默/风控门禁与防重入「重跑已在运行中」；服务端幂等保证已领不重复入账。②【进入森林立即补漏】portViewDidAppear 本人森林首页分支错峰4.5s(晚于首页就绪链3.5s扫描)调 afTryEnterForestGapFill697：120分钟间隔防抖+跨天重置+isScanRunning/sSerialRoutineRunning门禁，不与现有扫描/串行链冲突；若当日已封板且补漏用尽，放开一次补漏机会并清等待门槛让链尾残留模块立即补跑。③【扫描挂起看门狗75s】kScanStallSeconds 45→75 对齐太子野「检测到前一轮扫描超时挂起 >75s 自动解除死锁并重置状态」。零发包参数/成功判据/门禁/去重语义/风控/入账口径改动，其余模块零影响。",
                @"【终态驱动补跑：修复链路没跑完退出后被锁死/时而跑时而不跑】v6.5.96：针对「第一次链路没跑完就退出、下次进去没跑完的链路时而跑时而不跑」——参考薛宇航3.3.3(815)「从断点续跑/只认真正结束」与太子野3.3.4-34「进森林补漏/超时解锁」思路，核对本版前端自闭环队列 AFDonateScript61：所有收尾路径(done()/ABORT()/发包catch/最外层catch/body早退)均写 fin:1，仅中途退出页、切后台回收 webView、JS上下文消失时停在 run:1 快照、无 fin:1；而原生 4 处回读块(aikitchen/自动调度/手动force/扩展领奖)旧判据全不读 fin，中途退出只要回读瞬间 claim>0 就写当日完成标记锁死一整天，claim==0 则记 2h 空奖冷却，致未跑完链路长时不再补跑。现统一改终态驱动四态：stopped→20min 限流冷却；fin:1&&claim>0→写当日完成标记；fin:1&&claim==0→2h 空奖冷却；无 fin→不写当日锁、记 3min 短冷却(afClaimNoteIncomplete696)，下次进森林/后台循环快速补跑，服务端幂等保证已领不重复入账；并给无 fin 补跑日志加「（未跑完·3分钟后补跑）」提示。公益捐赠沿用 afDonateReadSuccess658 独立判据(失败30min重试不写当日锁)不动。零发包参数/成功判据/门禁/去重语义/风控/入账口径改动，其余模块零影响。",
                @"【步数复活回读窗口与子链打点扩容】v6.5.95：针对 v6.5.94 复测日志「手动·步数复活/任务找回 · 领奖4 · 复活任务17项…」（resData 剥包根因已修复、读到17项待办并实际领奖，但回读只抓到前4项）——17项×triggerTask+completeTask 两跳≈34次发包、GAP=1500ms 合计约60s，而自动与手动回读窗口均仅40s，回读落在链条中途导致日志看起来「没跑完」；另 L() 上限12条会被17个「复活任务:任务名」占满、把「复活次数N/找回步数」关键结果挤掉，afSportsNewDetail691 展示上限150字亦截断。本版纯展示/回读窗口优化：steprevive 回读窗口 40s→75s（自动调度与手动 force 两处，sportspath 保持40s、其余模块14s），通用队列 L() 上限 12→24，afSportsNewDetail691 展示上限 150→240；零发包参数/成功判据/门禁/去重/风控/入账口径改动，其余模块零影响。",
                @"【步数复活resData剥包根因修复+删运动路线诊断】v6.5.94：①【步数复活/任务找回根因修复】v6.5.93 诊断与 12-27 17:12 账号2日志（换号且有可复活步数仍报「复活任务0项|复活次数0|无复活次数|领奖0」）证明不是账号状态：Ran4.2.4 原版 D(r)=r.resData||r 剥的是 resData，而 v6.5.90 移植时误写为 (r.data||r) 再 d.data||d；本支付宝版本回包顶层为 [resData,ariverRpcTraceId,header]，业务字段 reviveTaskLists/remainReviveTimes/stepRevives 全在 resData 内，浅层读 data 全落空导致误判无任务无次数、整条链空转。现 steprevive 入口加 DR(z)=z.resData||z 对齐 Ran 原版 D()，BAD() 改接收 DR(z) 并补 first() 递归兜底，queryTaskList/queryUserReviveStepT2 统一用 DR()+first() 读业务字段；不改任何 RPC、参数、成功判据语义、门禁、去重、风控与入账口径。②【删运动路线回包诊断】12-27 17:12 日志「手动·运动路线（收运动币）· 领奖33」+ signInCoinTask/queryCoinTaskPanel/queryEnergyBubbleModule/queryThemeList/pickBubbleTaskEnergy 全链路「发/收 k[resData,ariverRpcTraceId,header]」确认运动路线早已跑通，v6.5.92「领奖0·无明细」为当时账号状态/时机所致；按约定删净 v6.5.93 全部 DION/D/DIAG/afSportsNewDetail691 diag 展示，恢复 v6.5.92 子链 log 展示，其余模块零影响。",
                @"【运动路线回包诊断】v6.5.93：针对「手动·运动路线（收运动币）· 领奖0 · 无明细」，仅 sportspath 入口启用 DION=1 回包诊断，逐条 RPC 记录「发 操作名」「收 操作名:顶层keys/resultCode/错误文案」与「终 队列长度/发包数/领奖数/停标/memo」，随 SAVE.diag 落盘；手动 force 与自动调度两处回读在 afSportsNewDetail691 中把 diag 诊断与 log 子链打点拼接展示（上限480字），一次手动跑即可定死卡点在「发包桥未通/回包剥callbackId/回包无业务字段/服务端报错」哪一环。纯展示诊断零发包参数/成功判据/门禁/去重/风控/入账口径改动，其余全部模块 DIAG 恒空、日志零影响。",
                @"【运动路线/步数复活时序对齐+日志子链打点】v6.5.92：①【步数复活/任务找回时序修复】对应 Ran4.2.4 revTask→count→revUse 原版顺序：v6.5.90 把 queryUserReviveStepT2 与 queryTaskList 平级入队，而 triggerTask/completeTask 在 queryTaskList 回调里动态追加到队尾，导致「查复活次数/找回步数」跑在「做今日复活任务换次数」之前，次数尚未增加就判「无复活次数」、换到的次数本轮用不上。现改为 queryTaskList 回调内用 LEFT 计数串行驱动：全部 triggerTask→completeTask 完成（或失败）后才调用 reviveUse() 触发 queryUserReviveStepT2→reviveSteps，严格对齐 Ran 原版「先做任务换次数、再查次数找回历史步数」。②【两模块日志中文化+子链独立打点】通用队列框架新增 LOG 数组与 L() 打点并随 SAVE.log 落盘，sportspath 对签到/领币/收运动气泡/主题/走路线步数/开宝箱/路线无权限、steprevive 对复活任务项数/开始与完成失败/复活次数/找回日期步数各关键子链逐一打点；自动调度与手动 force 两处回读日志把英文 mid 改为中文「运动路线（收运动币）·」「步数复活/任务找回 ·」，并优先展示 log 子链明细，一眼确认每条子链是否执行，既便于定位也不再被英文缩写与空泛「无明细」误导。纯时序编排/展示优化，不改任何 RPC 参数、成功判据、门禁、去重、风控与入账口径。",
                @"【好友榜今日能量分项具名展示+手动日志去重】v6.5.91：①好友榜页头统计行此前只认 rain/mole/friend/reward/animal/species/self 七个固定 key，其余带名称来源（如 AFBookRead 以中文 key「无纸化阅读」写入的 150g）全被吞进「其它」，导致截图出现「其它 150」看不出来源。现改为通用具名分项：固定来源保留原名并把 animal「巡护」明确为「保护地巡护」，breakdown 中所有其余具名 key（值>0）按 key 原名带数值列出并计入调平，仅真正无名称的差额才叫「其它」；本次截图即变为「能量雨 190 + 打地鼠 13 + 其它收取 75 + 无纸化阅读 150」，今后任何新增具名来源自动带名称。纯展示改动，不改入账口径/Σ分项==今日总和 的调平原则/发包/判据/风控。②修复手动面板运动路线/步数复活按钮日志「立即执行立即执行…」重复前缀（label 已含「立即执行」时不再重复拼接）。",
                @"【删除金豆诊断+移植运动路线(收运动币)+步数复活/任务找回】v6.5.90：①金豆夺宝已于 12-27 09:54 日志确认闭环跑通（签到+588支/求签+128支/27项支金豆任务/攒豆链路全通），按用户要求删净 v6.5.86~88 全部纯诊断日志（PortEntry.m 方案B回包入口整块，AntForestManager.m 7处金豆诊断与诊断专用变量），保留 v6.5.89 isManorResponse 根因修复与历史 changelog。②【运动路线（收运动币）】1:1 移植薛宇航3.3.3原生发包模板(iOS clientOS、15项 features、13条 sportsplay/sportshealth RPC)与 Ran4.2.4 pathWalk 决策逻辑（优先完成次数最少的未锁定主题、排除5个 bad 城市、选未完成路线、queryPath 步数推进计算、go/receiveEvent 开宝箱），串联每日签到+运动任务领币+收运动币+行走路线推进开宝箱四子链。③【步数复活/任务找回】1:1 移植 Ran4.2.4 steprevive 全套：queryTaskList→triggerTask→completeTask 做今日复活任务换次数，queryUserReviveStepT2→reviveSteps 用次数找回历史步数（挑 count 最大日期、跳过 max）。两项各自独立开关默认关、按 UID+北京日去重、复用前端自闭环队列/三件套门禁/软风控冷却/限流补跑冷却，设置页第6组与手动面板各增一键入口。不涉钱不浏览、不改任何现有成功判据。",
                @"【金豆夺宝根因修复：isManorResponse 金豆结构排除提到 farmTaskList 之前（对齐 TrollFools 原版）】v6.5.89：12-27 09:27 账号2 手动停在金豆页日志一次定死根因——com.alipay.goldenbean.index 真回包已回到 transformResponseData（resCode=100 成功、resKeys 含 jarInfo/taskList/targetRewardInfo/taskAwardToReceive/farmTaskList），但被 isManorResponse 误判为「蚂蚁庄园回包」截胡：本支付宝版本回包 respId=(空)、opType 空（剥掉 callbackId/responseId），第一段仅靠 rpc_af_gb_/goldenbean 前缀排除失效，而我的 fork 把「farmTaskList→判庄园 YES」排在「jarInfo→排除金豆 NO」之前，导致 isManorPayloadEarly=YES → isGoldenBeanResp=NO，handleGoldenBeanResponse 从未被调用（金豆数据已回却跑不通）。对照 TrollFools 原版：jarInfo/minerInfo/fortuneDrawInfo/manureExchangeInfo 等金豆专属结构在第一段先 return NO，再判庄园，故其不受回包剥 callbackId 影响；知遥原版虽同序但依赖回包带回 rpc_af_gb_ 前缀在第一段排除。本版将金豆/森林/农场专属结构排除提前纳入 isManorResponse 第一段（与 TrollFools 1:1 顺序一致），保留知遥庄园唯一结构优先判定与其余全部判据；此前 v6.5.86~88 纯诊断不动。这才是「别人能跑只有我的不行」的真正原因——不是环境差异、不是缺功能，而是判据顺序与回包剥 callbackId 叠加。",
                @"【金豆夺宝回包入口resData诊断（方案B补充）】v6.5.88：按 12-27 01:45 账号2 方案B日志定位——①回包确实进 hook（bridge=XRJsBridge 被自动扫描接管），推翻「回包没进本hook/桥类没覆盖」假设；②所有回包 respId=(空)、顶层 keys 仅 (resData, ariverRpcTraceId, header)，发包所带 callbackId=rpc_af_gb_* 在回包里未回传；③日志中 opType=com.alipay.goldenbean.index 实为 lastRpcOperationType 兜底值（回包自身无 operationType），紧跟其后的 enterFarm/takeLook 等森林首页正常回包同样 respId 空、被同一兜底误标，并非金豆 index 真回包；④本轮为 00:00 自动调度、金豆桥窗口不活跃，发包回落森林首页桥 home.html 上下文，本就不返回金豆首页数据。本版在诊断B入口行补打「opType 来源（回包自带/上次发包兜底）、resCode、resKeys（resData 内部字段）」，跑一次即可区分「请求没到金豆服务（resKeys 为森林首页字段）」与「金豆数据已回但 respId 空致路由失效（resKeys 含 jarInfo/minerInfo）」与「服务端拒绝（resCode 错误）」。纯展示诊断，零发包判据/门禁/去重/风控/参数改动。",
                @"【金豆夺宝回包入口无条件诊断（方案B）】v6.5.87：回应「别人能跑为什么只有我的出问题」——五份对照源码（知遥/TrollFools/薛3.3.3/太子3.3.4/Ran4.2.4）金豆核心 8 个 RPC/H5 URL/23 个回包前缀/540 行回包处理及桥接 hook 安装逻辑逐字一致，21:42 日志亦证发包桥=金豆页桥、窗口活跃、URL 正确、index 已真正下发，故差异在运行时环境（支付宝版本/注入进程/桥类/账号灰度）而非代码缺功能。v6.5.86 的 6 类回包诊断全挂在「已识别金豆特征」之后，若回包根本没进本 hook 或 respId 前缀已变则一行都不会打，形成盲区。本版在 portTransformResponseData 回包最入口（任何前置 return 与金豆特征过滤之前）无条件打一行「bridge 类名/controller 类名/respId/opType/url」，带 30s 节流防刷屏：①若连入口心跳都没有＝回包压根没进本 hook（金豆页在另一进程/另一桥类，不是代码问题）；②若有入口行但 respId 非 rpc_af_gb_*＝支付宝改了回包协议，按实际值一比一适配；③若有 rpc_af_gb_* 入口行则回到 v6.5.86 下游诊断继续定死。纯展示诊断，零发包判据/门禁/去重/风控/参数改动。",
                @"【金豆夺宝发包/回包链路诊断日志】v6.5.86：用户手动停在金豆页复测仍跑不通，严格对照知遥/TrollFools/薛3.3.3/太子3.3.4/Ran4.2.4 五份源码确认 8 个 goldenbean RPC、H5 URL、23 个回包前缀、发包与 540 行回包处理逐字一致（不缺任何功能），卡点必在运行时发包/回包某一静默环节。本版仅补纯展示诊断日志、零发包判据改动：①发包前打「发包桥类型（金豆页桥/森林首页桥回落/其它）、金豆桥窗口活跃与否、目标 URL」；②请求队列 0.25s 去重拦下金豆请求时在面板打一行（此前仅 NSLog 不可见）；③index 真正下发到 bridge 打一行，区分「入队未下发」与「已下发无回包」；④index 回包 !ok 的静默 return 补打 respId/code/desc，ok=YES 补打一行不受 300s 汇总节流掩盖；⑤回包被 isForestDraw/isManor 前置排除时打一行。跑一次即可从日志定死卡在发包、去重、桥回落、回包未到、ok=NO 还是被截胡。所有成功判据/门禁/去重/风控/发包参数零改动。",
                @"【日常任务状态#full补查全覆盖+金豆完成短语补齐】v6.5.85：按 12-26 账号2 真机日志（日志条目=300 被打满、最老仅到 12:51:22）与截图定位「金豆/摸鱼/保护地/物种/捐蛋/捐步跑了却显示待跑/已完1」——①【#full 补查无条件前置到全部 15 项】薛版单一完成集合 afDailyDoneKey6518 由 addLog 旁路逐条持久化到 NSUserDefaults、捐蛋/捐步另由 afDonateMarkDone658 直接写同份集合，均不受内存 300 条日志滚动挤出影响，与右上角实时进度同源；原 v6.5.80 补查只写在 makeItem 的 total>0 进度分支内，而金豆/保护地/摸鱼/物种走独立 RPC 不进活力任务进度字典（total=0）、捐蛋/捐步 modKey=@\"\" 根本走不到进度分支，六项永远够不到 #full。现对所有 15 项先无条件查 #full 命中即判 ✓（无 modKey 的捐蛋/捐步以 name 作 #full 键），再走 done/total 与 doneLogs 回退。②【金豆 doneLogs 补回本地真实完成短语】v6.5.79 对齐知遥时收窄了金豆词组，本地实际打的「金豆夺宝：当前有效支金豆任务已全部完成（已完成 X/Y 项…）」不在其中，现补回；同时对 logDoneToday 增加跳过版保护——含「需手动交互已跳过」的汇总行仅当可自动项全做完(a>0 且 a+c>=b)才算完成，保住 v6.5.60/v6.5.75 的 0/N 全跳过不误报口径。纯展示判定，零发包、不改任何成功判据/门禁/去重/风控、日志上限维持 300。",
                @"【关开关队列即时停+小鸡睡觉回退+手动面板全覆盖+检查更新双仓库】v6.5.84：①【关开关后队列残留即时停（全场景）】22:06:44 关闭芭芭农场后已入队的 13 项肥料任务仍跑到 22:11:18：根因共享 vitalityTaskQueue 仅在拉取/入队处查开关、出队执行不复查，v6.5.31 只给 OCEAN 加过出队复查。现把出队前场景复查扩展到全部 13 组（农场/海洋任务/摸鱼/物种/保护地/领奖励·寻宝·绿洲），关闭则丢弃该项异步处理下一条，正在执行的当前项自然收尾；不改任何成功/发包判据与风控。②【小鸡睡觉回退发出即记账】22:07 真机证伪 v6.5.83 回查确认：sleep 包生效、小鸡真睡，但个人小屋直发通道上 rpc_manor_sleepv683_ 状态回查回包无法到达（v5.1.23~27/v6.5.74 同款老坑），导致「7 秒未取到服务端状态·暂不判定已睡」且每 60 秒反复重发。现回退到 v6.5.82「发出即置当日名额」稳定口径，删掉 1.6 秒回查/7 秒超时/60 秒冷却/3 次上限，文案改诚实「已发送 sleep 请求（发出即记账，是否真睡以游戏内实际状态为准）」，不谎报已确认也不打误导失败；保留 v6.5.83 的 SLEEPY 真值暂停投喂日志区分（只读不依赖回查）。发包判据/参数/桥/门禁/时段/风控零改动。③【手动操作面板全覆盖】按用户要求把串行链全部 13 组及组内独立动作（能量雨/打地鼠/光盘/庄园体检/小鸡睡觉/庄园抽抽乐/金豆/农场/新村/活力值领奖/森林寻宝/绿洲乐园/阶梯大奖/保护地/海洋清理/海洋任务/AI摸鱼/神奇物种）逐项列出，跑漏可单项立即补跑，每组调用链内同一 force/单项入口，不改任何门禁/去重/风控。④【检查更新双仓库对比】按上次约定，手动「检查更新」同时查询知遥 linjianyi1998/AntForest-ZhiYao 与本人 omega111112/AntForestPort 两边 releases/latest，分别展示版本号/发布时间/更新说明/跳转链接并各自 afIsVersionNewer 独立判断，任一方 404/限流不影响另一方；纯展示/联网检查不改任何判据。",
                @"【小鸡睡觉回包校验（吸收 Ran 真睡着口径）】v6.5.83：核对 Ran 4.2.4「亲密家庭·家庭睡觉」后确认其更强点在于回包校验（callback 判 memo/resultMsg、真睡才报「已在家庭睡觉」），但其依赖串场引擎打开庄园页 H5 容器内注入 JS 且须开通亲密家庭拿 groupId，本机账号 groupId=- 且无串场引擎，1:1 整体搬入无法确认生效（v6.5.74→77 已真机证伪）。故保留本机个人小屋直发通道（兼容当前账号），只吸收 Ran「真睡着才置名额+报成功」口径：发 sleep 包后 1.6 秒回查 queryLoveCabin（rpc_manor_sleepv683_），以 countDown/hasSleepToday/sleepStatus 真值判真睡才置当日名额并报「已确认睡着」；明确失败或受理但状态未生效则不占名额、允许当晚重试（60 秒冷却+3 次/天上限防刷），7 秒无状态回包不谎报已睡也不锁死重试；新增 afManorOwnFeedStatus6513/afManorSleepPauseByRealSLEEPY6513 只读快照，暂停投喂日志区分「SLEEPY 真值」与「睡眠时段兜底」不再写死 SLEEPY；睡觉确认回包路由提到 isManor 分支外规避 v5.1.23~27 回包被挡老坑。发包判据/参数/桥/门禁/时段/风控零改动，纯成功判据与日志口径增强。",
                @"【新村问答题库+检查更新改指自有仓库+两处日志收敛】v6.5.82：①【新村职业小知识问答题库】原版/知遥均无条件取 opts.firstObject（如「智能制造工程技术人员的主要工作是」误选「传统手工生产」），现内置 356 条公开题库（题干归一化精确+最长子串匹配正确答案，答案必须在服务端 options 中才采用，命中标注「题库匹配」，未命中回退首项），纯选项选择增强，不改发包/领奖/风控。②【检查更新指向自有仓库】v6.5.77 1:1 移植时基线写死知遥 3.4.5、API 指向 linjianyi1998/AntForest-ZhiYao，装上会弹「发现新版本 v3.5.1」且「前往下载」下载知遥原版；现仅把 AF_PLUGIN_VERSION/AF_GITHUB_LATEST_RELEASE_API/AF_GITHUB_RELEASES_PAGE 与设置行文案改指 omega111112/AntForestPort（基线 6.5.82，afIsVersionNewer 兼容 v 前缀），纯展示/联网检查不改任何判据。③【AI摸鱼暂停日志节流】v6.5.75 空转保护生效后「连续 4 次无奖励回包暂停 15 分钟」仍每分钟重刷，现给该日志加 900 秒节流（冷却状态照旧置位）。④【巡护/赠能日志收敛】wateringBubbles「发现赠能/巡护能量并自动收取」按 enableAutoCollect 收敛，与 v6.5.78 好友气泡口径一致，开关关时不再打误导日志、也不再空排队（collectBubbles 入口本就有该门禁），开关开时日志与派发照旧。所有发包/成功/门禁/去重/风控零改动。",
                @"【日常任务状态面板点击即进（参照知遥）】v6.5.81：知遥原版右上角「日常任务 <状态>」按钮点击即进日常任务状态面板（长按也可），本地 v6.5.68 删掉顶栏按钮后只剩长按右上角实时进度才可进入，操作偏繁琐。现参照知遥给右上角实时进度 routineHit5656 补 UITapGestureRecognizer 点击手势 → routineProgressTapped: → showDailyTaskStatusFromLog641，点一下即打开 AFDailyTaskStatusPanel；保留原长按手势向后兼容（长按识别自动取消点击，不重复弹出）。纯交互入口，顶栏布局/薛版实时进度文案/面板 UI 与所有发包/成功/门禁/去重/风控零改动。",
                @"【修复任务已完成却显示进度x/y】v6.5.80：定位「任务跑完但日常任务状态栏仍显示 20/29、11/12」根因——进度字典按任务条数实时写，遇到「已完成 a/b 项，其余 c 项需手动交互已跳过」时 done 恒<total，而 makeItem 一旦 total>0 就直接按 done/total 返回 partial、跳过完成词组与完成集合；但本地薛版单一完成集合 afDailyDoneKey6518 早已用 v6.5.75 判据(a>0 且 a+c>=b)把「可自动项全做完、仅剩手动跳过」正确置 #full（右上角实时进度读它所以显示✓），两套记账口径打架才是「对不上」真身。现仅在 makeItem 进度分支补查同份 #full 完成集合（新增 afFullKwForDailyModKey 映射，快照开头先 afBackfillRoutineModuleDoneFromLogs 回填），已置 #full 即返回 ✓ 不再降级为 x/y；知遥美化 UI、四态配色、六字段骨架、15 项与所有发包/成功/门禁/去重/风控零改动，纯展示判定。",
                @"【日常任务状态判定逐字对齐知遥 v3.5.1】v6.5.79：严格逐行核对 dailyTaskStatusSnapshot，确认 UI 美化/四态配色/六字段骨架/completedTokens/modKey/已完N 与知遥 v3.5.1 全部一致，唯一实质偏差是前 12 项 doneLogs 完成词组仍停留在本地 v6.5.43 的窄精确短语（如「蚂蚁庄园：当前有效饲料任务已全部完成」「金豆夺宝：当前有效支金豆任务已全部完成」「光盘行动：今日已完成光盘打卡」），导致同一轮跑完知遥判 ✓、本地判待跑/已完N。现按用户选定「保留 15 项 + 判定对齐知遥」把前 12 项 doneLogs 逐字对齐知遥 v3.5.1 宽泛词+后台完成词（能量雨/打地鼠/光盘/庄园/金豆/农场/海洋/摸鱼/新村），保留本地 3 项（无纸化阅读/捐蛋/捐步）与 UID+日期隔离进度源；logDoneToday 日期前缀保留本地已修正的 yyyy-MM-dd（知遥 MM-dd 对 yyyy-MM-dd HH:mm:ss 日志行恒不命中，不跟随其笔误）。纯展示判定口径，零发包、不改任何成功判据/门禁/去重/风控。",
                @"【修复检查更新闪退+偷取关时好友能量误导日志】v6.5.78：①修复点击设置页「检查更新」闪退——v6.5.77 移植时误将 checkPluginUpdates 放进 AntForestLogPanel，而按钮属于 AntForestSettingsPanel，点击触发 unrecognized selector；按知遥原版移回 AntForestSettingsPanel，方法体零改动。②修复关闭「偷取能量」后日志仍刷「收取好友…能量球/帮助好友收取能量球」误导日志——v6.4.5/v3.5.0 三开关解耦让 enableDailyTasks(日常任务总闸)放行回包，虽 collectBubbles 入口 enableAutoCollect 门禁已静默拦住发包，但回包段无条件记录日志；现对非本人气泡按 enableAutoCollect 收敛日志与派发，本人收自己与日常任务回包解耦照旧、所有发包/成功/风控判据零改动。",
                @"【收口移除三项无效功能 + 1:1 移植知遥 v3.4.5 检查更新】v6.5.77：①【C 方向收口移除三项】按用户选定 C 完整移除，14:43 真机日志证明注入目标为森林首页 H5，对 enterFamily/feedFriendAnimal/familyEatTogether/queryOptionalPlay 无 RPC 路由、callback 不触发，不串场则三项不可能生效；彻底移除 v6.5.74 引入的「小鸡睡觉加叫醒+自定义时间、亲密家庭帮喂+请客、小鸡乐园+乐园签到」设置行/开关/时间面板/300秒触发时钟/发包脚本/执行器，恢复原有小鸡睡觉极简模式（每晚20:00~次日07:59）与暂停投喂兜底判据，不再每轮空跑刷「完成0·无明细」误导日志；v6.5.74 保护地巡护总闸漏网日志修复、v6.5.75 AI摸鱼空转与看板完成态修复、v6.5.76 无纸化满额来源说明与默认日志上限 300 全部保留，所有现有成功功能判据/发包判据/门禁/去重/风控零改动。②【1:1 移植知遥 v3.4.5 插件更新信息】按用户要求覆盖此前「自动检查更新 API 不用」，逐字移植 AntForestManager 的 currentPluginVersion / checkForUpdatesManual:completion: / afIsVersionNewer（GitHub Releases API linjianyi1998/AntForest-ZhiYao/releases/latest、6小时静默节流、版本号比较、arm64e/universal 资产选择），PortEntry 设置页「检查更新」行 + 手动弹窗（前往下载/复制链接/稍后）+ 主面板打开时 6 小时静默检查与发现新版本弹窗（前往下载/忽略此版本）；基线与 API 指向知遥仓库，仅展示/联网检查，不触碰任何发包与风控。",
                @"【无纸化满额来源说明+默认日志上限提升】v6.5.76：不动无纸化运行判据/发包/记账/风控，仅补强日志可见性。①满额早退来源说明：11:28 日志「免费书54本随机挑第34本」1秒后即弹「今日已满额150/150g（服务端已打满，无需再读）」、没有中间过程——根因是首章查询 /user/forestPro 时服务端进度本就已是 150/150，本轮一章都没上报就直接 markDone 收口（150g 来自更早轮次或手动阅读）；本版在首章即满额且本轮 gained==0 时补一行「本轮首章查询即满额，能量来自服务端既有进度，本轮未上报章节（非刚读满）」，保留原「今日已满额」文案供 v6.5.54 完成标志匹配。②默认日志上限 200→300：未手动设过 logRetentionLimit 的用户默认保留 300 条（picker 已有 300 档位，已自定义者不受影响），减少 AI 摸鱼等高频模块刷屏把无纸化逐章「+Ng」进度行挤出日志。所有成功功能判据、发包判据、风控与去重零改动。",
                @"【三项发包与计时优化+AI摸鱼空转/看板完成态修复】v6.5.75：按真机日志逐项定位并最优修复，不改任何成功功能判据/门禁/去重/风控。①【亲密家庭三项「完成0·无明细」修复】11:03:50 三项同秒注入、11:04:04 同时「完成0·无明细」：根因两处——(a) 复用 AFDonateScript61 时固定带 appName:'antfarm' 跨容器参数，而 enterFamily/feedFriendAnimal/familyEatTogether/queryOptionalPlay/antfarm.sign 均是森林首页 H5 容器内直发（Ran 4.2.4 R() 不带 appName），首包回包进不了 callback、队列停在首包；(b) 三个同相位 300s NSTimer 每 5 分钟同秒齐发三段脚本。本版三项去掉 appName:AFAPP 对齐 Ran 口径，并改单一时钟源 0/6/12 秒串行错峰。②【AI摸鱼空转60次修复】11:13–11:15 空摸 60 次且后台未成功：根因解救回包判据过宽（8 秒内任意带 success 的 homepage/touchfish 回包都误判成「解救成功」，反复清零耗尽冷却、狂刷「重新拉取」），叠加连摸只看 60 次上限、不认真实收益。本版收紧 isPendingAIFishRescueResp 只认明确 rescueFish/RPC callbackId，并新增连续 4 次无奖励回包即停、冷却 15 分钟的空转保护。③【日常任务状态已完成不显示✓修复】v6.5.60 把所有带「其余 N 项需手动交互已跳过」的汇总一刀切不置 #full，导致「已完成 30/38、其余 8 项需手动」这类自动项已全做完的模块显示「部分」而非 ✓；本版改为精确判据 a>0 且 a+c>=b 才算完成（0/N 全跳过仍不置，保住 v6.5.60 的 0/4 误报修复），同步更新纠偏口径。",
                @"【亲密家庭三项1:1还原+保护地巡护总闸漏网日志修复】v6.5.74：按用户选定「三项一起·挂本地触发点」，逐条核对 Ran 4.2.4 反汇编真实RPC/参数/文案后 1:1 落地，不搬串场主动切页引擎、全部独立开关默认关、可单独回退。①【小鸡睡觉加叫醒+自定义时间】1:1 Ran AFFamilySleepPanel：设置页「亲密家庭·睡觉 / 起床时间」点开面板含「回家睡觉时间/叫醒时间（次日）/立刻让小鸡回家庭睡觉/立刻叫醒/关闭家庭睡觉（同时关掉上面的开关）」，默认 20:00→次日07:00、支持跨零点、两时刻不能相同；睡觉时段按自定义「回家睡觉→次日叫醒」窗判据（白天不动），手动「立刻让小鸡回家庭睡觉」走 Ran 原链 com.alipay.antfarm.enterFamily→sleep(spaceType:ChickFamily)；手动「立刻叫醒」与自动叫醒走 com.alipay.antfarm.wakeUp(source:aixinxiaowutojiating)，独立开关默认关、起床窗内一次、UID北京日去重，挂本地串行链 afChickenSleepTick61，受三件套门禁+庄园开关+软风控冷却；暂停投喂兜底时段同步跟随自定义时间。②【亲密家庭帮喂+请客】两独立开关默认关，1:1 Ran 5444 行 JS：帮喂 enterFamily 取成员、对 HOME+HUNGRY+在家小鸡逐个 feedFriendAnimal(sceneCode:ChickFamily)、服务端 feedFriendLimit 上限自动跳过；请客⚠️会消耗美食，仅早餐06–11/午餐11–16/晚餐16–20餐次、库存足够且今日未 EatTogether 才发 familyEatTogether；挂本地首页定时链、首轮46/50秒错峰、UID日去重+限流补跑冷却。③【小鸡乐园·乐园币签到】1:1 Ran AFChickPark 三段链路：com.alipay.charitygamecenter.queryOptionalPlay 查活动并领已完成任务奖 → 三候选 com.alipay.antfarm.sign / com.alipay.charitygamecenter.sign / com.alipay.charitygamecenter.gameCenterSign(version:10.8.30) → com.alipay.antiep.finishTaskopengreen 补记签到任务，独立开关默认关、首轮54秒错峰、UID日去重。④【保护地巡护总闸漏网日志修复】用户反馈总电源关了日志仍出「保护地巡护：探测到…正在通过官方专有接口收取…」：定位 AntForestManager.m matchFriendIdAndBubbles: 里 userCreatureVO 巡护探测段位于 enableAutoCollect 门禁之前、只看被动回包不打总闸，故关总电源后仍刷误导日志；实际 collectMonopolyCreatureEnergyWithCode/receiveAnimalEnergyWithPropId 首行均有 enableGlobalAutomation 总闸、并未真发包。本版在探测段前置 enableGlobalAutomation 门禁，总电源关着时连探测日志也不再刷屏，不影响切号识别与其余门禁。所有现有成功功能判据、发包判据、风控与去重零改动。",
                @"【修复方案B点击「阅读·可开读」闪退】v6.5.73：定位到 v6.5.72 showReadForestConfirm720 里确认条 bar 的约束引用了 host.centerXAnchor/host.centerYAnchor/host.widthAnchor，但 [host addSubview:bar] 写在 [NSLayoutConstraint activateConstraints:] 之后，激活时 bar 与 host 尚无共同祖先，UIKit 抛 NSInvalidArgumentException（no common ancestor）导致点击瞬间闪退；改为先 [host addSubview:bar] 再激活约束；同时确认条补 zPosition=30，须高于灰底遮挡 readConfirmOverlay 的 zPosition=20，否则「开始/取消」按钮被遮挡层盖住点不到；方案B胶囊五态/文案/位置/门禁与无纸化运行内核均零改动。",
                @"【方案B·无纸阅读胶囊状态机+确认弹窗+灰底遮挡 一比一还原薛版3.3.3】v6.5.72：按用户「A方案搞了这么久都还不行，采取方案B吧，一比一对照一下」，放弃 v6.5.69~71 自研一键胶囊，改为严格按薛宇航 3.3.3 AntForestLogPanel 一比一落地整套 B 档：①胶囊 readForestCapsule 还原为 10pt monospacedDigit 字体/圆角7.5/内边距(0,7,0,7)/zPosition12/高15 的右上角极小胶囊（trailing 对齐设置按钮、centerY 对齐版本行，薛版原位置），五态文案逐字对齐「阅读·已关闭/阅读·已满额/阅读·阅读中/阅读·待登录/阅读·可开读」并按状态着色；②点击弹「开始无纸阅读？」确认条（afMakeClearConfirmBar 同款：系统背景+阴影+缩放淡入动画，「开始」confirmReadForestStart /「取消」cancelReadForestConfirm），外加灰底遮挡 readConfirmOverlay（透明 UIControl / zPosition20 / 点按空白处取消），确认后才走三件套门禁与 AFBookRead.startOneTapFromSettings；③长按 0.5s 清缓存登录态与满额标记；④无纸化运行内核（五章聚合/发包/成功/风控判据）零改动，设置页原行保留为备用入口。",
                @"【无纸阅读主面板开关缩成薛版小胶囊】v6.5.71：按用户反馈「这个开关太大了、类似薛放到设置下方搞个小开关就行」，把 v6.5.70 的 50pt 双行大横幅缩为薛宇航 3.3.3 同款紧凑单行小胶囊（高度 30、圆角 15、淡绿描边、小书图标+状态文字「无纸阅读 · 已开启/已关闭/已满额/阅读中」），位置仍在设置按钮下方区域；点一下开读、长按清缓存逻辑与门禁原样保留；无纸化运行内核（五章聚合/发包/成功/风控判据）零改动。",
                @"【无纸阅读一键胶囊移到主面板（对齐薛版 readForestCapsule）】v6.5.70：按用户反馈「设置下什么都没看到」，把无纸阅读一键入口从「设置→公益与扩展」两层里提到主面板设置按钮正下方——对齐薛宇航 3.3.3 AntForestLogPanel.readForestCapsule：一条显眼胶囊「无纸阅读 · 点此一键开读（长按清缓存）」，点一下即触发 AFBookRead.startOneTapFromSettings（三件套门禁/满额/执行中/缓存令牌全保留，无令牌自动拉起阅读小程序无感抓登录态），长按清除缓存登录态与今日满额标记；设置页原行保留为备用入口，源码语义零重复、只看此胶囊即可跑。",
                @"【无纸化阅读一键入口（对齐薛宇航 3.3.3）】v6.5.69：① 设置页「无纸阅读（看免费书攒能量）」由纯说明行改为一键入口——点这一行触发 AFBookRead.startOneTapFromSettings：判三件套门禁/今日满额/执行中/缓存登录态；有登录令牌直接开读不重复打开小程序，无登录态则主动 alipays://platformapi/startapp?appId=2021003114652763 拉起阅读小程序无感抓登录态（复用既有 watchReaderPage 与网络嗅探内核），抓到即保守关闭阅读小程序返回插件页、后台自动读满 150g（不改五章聚合/发包/成功/风控判据）。② 长按这一行清除已缓存登录令牌与今日满额标记（对齐薛版 handleReadForestLongPress），开关 toast/日志同步。",
                @"【顶栏样式一比一还原作者 v3.5.1】v6.5.68：按用户要求把电源开关移到顶栏按钮最左边、样式与作者逐字一致（power 14 bold、32x32、圆角 16、描边 1.5、阴影 0.16），其余顶栏圆钮同步对齐作者样式（pointSize 13、32x32、圆角 16、spacing 4），删掉「设置」旁的任务状态圆钮（日常任务状态仍可长按右上角实时进度或从设置页进入）；电源控制逻辑（toggleGlobalAutomation → setGlobalAutomationEnabled:persist:YES，控制全部自动化功能）完全不动，仅移动位置与外观，右上角薛版实时进度与重度面板不动。",
                @"【状态快照完全对齐作者 dailyTaskStatusSnapshot】v6.5.67：按用户要求把状态快照完全改成和原作者 v3.4.2 一样，删掉我之前在 PortEntry.m 自创的 afDailyStatusItemAuthorStyle/afDailyHeaderStatusAuthor 映射层与多行图例复制文案。①【AntForestManager 新增 dailyTaskStatusSnapshot】一比一移植作者六字段只读快照 headerStatus/items/energy/scheduledEnabled/scheduledTimes/copyText：items 用作者 makeItem 四态（done ✓ / partial x/y 或已完N / pending 待跑 / off 关闭）、logDoneToday 按当日日志命中完成短语、completedCountForTokens 按 gDailyCompletedTasks token 回退「已完N」、headerStatus 按总闸/静默/运行中/侦察完成/待运行判定、copyText 与能量/定时收取文案逐字对齐作者；按用户此前确认保留本地 15 项（作者 12 项 + 无纸化阅读/捐蛋/捐步），进度与完成集合复用本地 UID 隔离实现，data 源零发包不改判据。②【面板与复制全吃快照】AFDailyTaskStatusPanel 的 viewDidLoad/rebuildTaskGrid6518/copyStatus 与 afDailyTaskStatusText 全部直接读快照字段，删除自定义转换函数。③【顶栏第六按钮说明】作者 v3.4.2 顶栏第六按钮=全局自动化总开关 enableGlobalAutomation，本地左上角 globalPowerButton 已等价存在；设置页「日常任务总闸（15 项）」为本地独有的日常任务分项总闸，两者是「与」关系不重复，未改按钮。右上角薛版实时进度与重度面板不动。",
                @"【对齐原作者 linjianyi1998/AntForest-ZhiYao 最近版本】v6.5.66：严格逐版核对 v3.4.2~v3.5.1，只移植本地确实缺失的功能、已有等价实现不重复改。①【日常任务状态面板照作者口径（保留 15 项）】按作者 AntForestDailyStatusPanel 的视觉与数据源口径重写：grabber+居中标题、今日任务完成情况 3 列四态胶囊（done 绿/partial 黄/pending 红/off 灰）、能量 4 开关+定时收取卡片、底部圆角复制按钮，保留本地 15 项（含无纸化阅读/捐蛋/捐步）与 x/y 实时进度、5 秒定时刷新；右上角薛版实时进度与重度面板不动。②【v3.4.3 海洋 RESCUE 去重】开启 AI摸鱼时海洋侧不再重复拉 ANTAIFISH_RESCUE_AND_RESTORE。③【v3.5.0 收取好友能量解耦】回包出口改为三开关（偷取/收自己/日常任务）任一开即放行，仍受全局总闸约束。④【v3.5.0 AI摸鱼防截胡与跑满】连摸上限 20→60、10 秒断链看门狗续摸、解救 pending 状态识别、homepage/touchfish/rescueFish 专用 rpc_af_aifish_* callbackId；本地 safeFlushBridge 门禁不变。⑤【v3.5.0 每日能量签到误报修复】energyContinuousSign 不再清除 SIGN_TODAY，无真实 signId 不盲发空 entityId 的 antiep.sign，先拉 queryTaskList 获取真实实体。⑥【v3.5.1 真后台启动后自动关闭】常驻后台状态页新增「不限制/半小时/一小时/两小时」四档，开启真后台即倒计时、到点自动关闭并记录日志，运行中切换立即重算、状态报告显示剩余时间。原作者 v3.4.4 进度持久化/已完N、v3.5.0 庄园字段优先与睡觉余粮保护、森林寻宝防截胡本地已等价或更优，不重复改；自动检查更新 API 按用户要求不移植。纯功能对齐，不改任何发包判据/成功判据/风控与去重。",
                @"【开关介绍对齐实际功能+右上角实时文案去重「等」字】v6.5.65：①【设置页/使用说明介绍同步】按近期多次门禁与判据修复逐条核对介绍文案，消除与实际功能不符的表述：日常任务总闸由「12 项」改为「15 项」（看板 15 项、串行链 13 模块，与 v6.5.14 起一致，同步顶部提示卡/四列长按说明/使用说明/toast）；无纸化阅读补「三件套门禁（全局自动化/任务总闸/静默时段）+ 进度接入看板 x/150g + 同 token 冷却不重复开轮」；公益捐赠由「命中限流即停」改为「捐蛋/捐步分开记成功标记、回读确认才写看板、失败按各自 30 分钟冷却重试」；小鸡睡觉由「回读状态确认成功、失败每日 3 次封顶」改为「发出即算成功、占当日名额、外出跳过不占名额」（对齐 v6.0.9/v6.4.9 极简回退与 v6.5.15 在家判据）；全局自动化总控补「步数模拟按自身开关独立运行、不受总闸约束」。纯文案对齐，不动任何发包判据、门禁、成功判据、风控与去重。②【右上角实时进度文案去重「等」字】薛版格式「日常任务 %@ · 等%@ %lds」第二个 %@ 是前序模块名；旧代码等待前一步收尾时误传「等待前一步收尾」，与格式串的「等」叠成「等等待前一步收尾」（多一个等字、出现「等等待」三连字）。现改为传前序模块短名（如「等金豆」「等领奖励」），并在文案拼装处剥掉重复「等」前缀兼容当天残留轨迹；薛版逐字格式不变，纯展示、不改判据。",
                @"【无纸化重复跑修复+全局总闸补齐漏网功能】v6.5.64：①【无纸化不再重复开轮/刷屏】针对系统故障期日志每 20~30 秒重复出现「从页面请求头里发现 token / 页面自带 token（JWT 形态），直接接管」并每次重新走一轮的问题：AFBookRead 新增同一张 token 的轮次冷却（本轮结束后 10 分钟内，页面重复交来的同一张 token 不再重开 startWithAuthCode，也不重复打印接管日志；换新 token 立即放行，30 分钟定时器 runFromHomeLoop 不受影响）与同 token 嗅探节流（120 秒），并在轮次结束时复位 v6.5.63「页面 token 已信任」标记、避免旧 token 长期被当新 token 跳过校验；gBRRunning 并发互斥不变。②【全局自动化总闸补齐】按核查结果堵住未受全局总闸约束的被动路径：统一发包出口 safeFlushBridge 增加总开关门禁；自动复活（入队/发送/好友扫描/回包）、1V1 能量挑战（自动开启与领奖）、神奇海洋（清理/好友海域/海洋能量/任务回包）、能量雨（后台轮次/回包/页面入口）、打地鼠、光盘绿色打卡、气泡与巡护动物能量收取、好友浇水发送、庄园/农场/游戏奖励等响应处理器均补 enableGlobalAutomation 门禁，总闸关闭后被动回包不再触发任何发包；步数模拟仍按原设计仅由自身开关控制、不受总闸约束。纯门禁收紧，不动任何发包判据/成功判据/风控与去重。",
                @"【无纸化阅读进度接入看板+页面 token 免重复探测】v6.5.63：①【看板具体进度】无纸化阅读的 0~150g 进度接入日常任务看板——AntForestManager 新增 afRecordModuleProgress6550:done:total: 外部写入口（复用按 UID+日期隔离的进度字典与旧回包不回退保护），AFBookRead 在首查、每5章查询与满额判定处用服务端回包的 current/total 写入 BOOKREAD 模块；看板「无纸化阅读」由原来的三态（关闭/待跑/✓）改为可显示具体 x/y（如 5/150），done>=total 或出现满额/完成日志则显示 ✓。纯展示记账，不动发包判据、成功判据、门禁与风控。②【页面 token 免重复探测】页面请求头抓到并已信任的 JWT 交给 runLoop 后，原来还会再串行打一轮 /authorization + /user/forestPro + /user/info 校验，网络慢时白等 20~40 秒（日志里「页面自带 token…直接接管」到「用上次抓到的 token 继续」之间的空档）；现对「页面/网关刚交来且指纹一致」的同一张 token 跳过这轮重复探测直接开读，缓存里翻出来的旧 token 仍照常校验，缓存 token 失效时仍按原逻辑本轮不动。",
                @"【修复跳过版汇总日志误判看板已完成】v6.5.60：修复「芭芭农场任务 0/4 项完成、其余 4 项需手动交互已跳过，但日常任务状态已打勾」——根因是 afDailyFullPhrases6543 的完成标志只按前缀「当前有效肥料任务已全部完成」子串匹配，而跳过版汇总日志「芭芭农场：当前有效肥料任务已全部完成（已完成 0/4 项，其余 4 项需手动交互已跳过）」同样含该前缀，导致仅做 0 项也置 #full。① afMarkRoutineModuleDoneFromStage 对含「需手动交互已跳过」的跳过版汇总日志不再置 #full（仅保留已跑标记，看板按进度字典显示部分 x/y 或待跑）；② 新增 afReconcileSkippedFull660，在看板读取完成集合的单一出口对当天已误置的 #full 做一次性纠偏清除（仅当该模块当天无不带跳过尾缀的真实完成日志支撑时清除，按 UID+日期隔离仅执行一次），兼容升级前已产生的错误标记；③ 覆盖同类模板（蚂蚁庄园/金豆夺宝/神奇海洋/通用活力值等所有「当前有效…已全部完成（…其余 N 项需手动交互已跳过）」）；纯展示记账，不动日志正文、发包判据、成功判据、门禁、去重与风控。",
                @"【修复捐步成功看板不更新+公益捐赠与会员积分日志分类归位】v6.5.59：① 捐步成功但日常任务状态仍显示待跑——根因是 JS 的 done() 用空 MEMO 覆盖了成功回调写入的 memo，回读日志只剩「领奖1 · 无明细」，而看板 #full 判据只认「捐步成功」/「今日已捐步(成功)」，匹配不到；现成功回读日志统一输出与 #full 判据对齐的明确成功短语（捐蛋成功·已核实/捐步成功），并在 afDonateMarkDone658 成功时同步置看板「捐蛋/捐步」#full 完成态、打开看板时按原生成功标记回填升级前已成功的记录，纯展示记账；② 日志分类归位——afLogCategoryForText 补「公益捐赠/捐蛋/捐步/捐赠/会员积分」归「任务」类（此前捐蛋捐步全落「系统」，与日常任务看板 15 项不一致）、补「排行榜」归「森林」类（「排行榜：已切换到森友榜」此前落「系统」）；仅改日志文案与日志归类，不动任何发包判据、成功判据、门禁、去重与风控。",
                @"【公益捐赠去重与失败重试修复】v6.5.58：修复「今日捐步没跑」的原生层缺陷——旧 afDonateRanToday61 是「检查并立即写入」且捐蛋/捐步共用的当天标记，注入前就吃掉当天唯一一次机会，一旦注入失败或回读未确认成功，之后整天静默早退、连日志都不再写，且捐蛋会占用捐步机会。①【分开记标记】捐蛋/捐步改为按 mid 各自独立的「北京时间日期 + UID」完成标记（新 key 让旧的错误标记自然失效，当天可重新尝试），互不占用；②【成功才写标记】注入前不再写任何当天标记，14 秒回读只认明确的正向成功文案（捐蛋成功/今日已捐蛋、捐步成功/今日已捐步或领奖数大于0，排除未确认/未核实）才写对应子项完成标记；③【失败冷却重试】失败不写完成标记，按 mid 独立 30 分钟冷却后重试，仍受全局门禁、公益捐赠开关与软风控冷却约束，不改任何 JS 发包判据、成功判据与风控。",
                @"【右上角实时进度一比一还原图二+长按进轻量看板+修闪退+部分态带x/y】v6.5.57：按真机图二（薛版3.3.2）逐项修正 v6.5.56 的四处偏差，全部为纯展示/只读记账，不动任何发包判据、成功判据、门禁、去重与风控。①【位置与显示方式】右上角实时进度 routineHit5656 从版本行下方移到顶栏右上角（与「今日」统计行齐平、圆钮下移至「累计」行），样式改为图二低调小字（透明底、无胶囊边框、右对齐），保留长按热区；②【文案与动态刷新】afRoutineProgressText 改为薛版「日常任务 %@」逐字格式（「日常任务 侦察完成 / 日常任务 <步骤> · <N>s / 日常任务 <步骤> · 等<前序> <N>s / 日常任务 总闸关 / 静默至 / 任务闸关 / 冷却中 / 循环关 / 空闲 · 下一轮 N 分钟 / 空闲 · 待手动」），移除把「收自己关」当主文案的门禁前置（收自己属能量线、且用户配置收取自己=关会永远定格不刷新），5 秒刷新可见真实运行/完成/空闲态；③【长按进图二轻量看板+修闪退】routineProgressLongPressed: 改为打开 AFDailyTaskStatusPanel（与右侧 checklist 圆钮同一图二轻量看板：今日任务完成情况 + chip + 能量 + 定时收取 + 复制），并修复 AFRoutineStatusPanel 的 rebuildRoutinePanel 里 %@ 格式化 NSUInteger（sections 数组 count）导致的 EXC_BAD_ACCESS 长按闪退隐患；④【部分态带具体 x/y】afDailyTaskItems 取消「仅凭日志关键词 ran 即判部分」的宽松映射，部分态只在拿到实时 done/total 时置位并显示 x/y（如庄园 2/35、领奖励 36/42），无进度来源的模块按 ✓完成/待跑/关闭判定，消除裸「部分」；轻量看板小标题对齐图二「今日任务完成情况」。",
                @"【日常任务状态一比一还原薛版3.3.2beta1+删庄园临时诊断】v6.5.56：严格核对薛宇航 3.3.2 beta1 编译产物后按「方案2 + AB 都做」一比一还原日常任务状态并删除 v6.5.55 临时庄园诊断，全部为纯展示/只读记账，不动任何发包判据、成功判据、门禁、去重与风控。①【方案2·完成态单一数据源】落地薛版 afMarkRoutineModuleDoneFromStage / afBackfillRoutineModuleDoneFromLogs / donePhrases 口径——日志阶段文案 → 单一持久化完成集合（afDailyDoneKey6518），addLog 旁路唯一入口收口转调，看板四态与进度文案只读这一份集合，进度字典仅作「部分」态 x/y 展示补充、绝不反向降级已完成态；②【重度面板 AFRoutineStatusPanel】移植薛版 AFRoutineStatusPanel / Section / Row 三类和 headline / conclusion / sections / taskChips / topChips / score / tone 数据模型，分区与结论文案逐字对齐（今日进度 / 本轮结果 / 下一动作 / 今日轮次 / 当前任务执行顺序；全局自动化关着，所有自动化都不会跑。/ 处在静默时段内（%@），时段结束自动恢复。/ 日常任务总闸关着，日常模块不会自动跑。/ 账号处于风控冷却，日常任务链整体暂停，冷却结束自动恢复。/ 后台循环关着，只能靠定时收取或手动触发。/ 今天已经跑完一轮，之后按后台心跳间隔查漏。/ 等下一轮后台心跳自动开始。）；③【A档·右上角实时进度可视化】日志面板右上角新增 routineProgressLabel / routineProgressHitArea / routineProgressTimer / routineProgressText / routineProgressSince 与 updateRoutineProgressLabel / routineProgressLongPressed: / routineProgressDidChange:、AFRoutineProgressChanged 通知，5 秒只读刷新，文案逐字对齐薛版常量表（总闸关 / 静默至 %@ / 任务闸关 / 冷却中 / 循环关 / 收自己关 / 巡检 %@ · %lds / 今日 %ld/%ld 项 · 已完成 / 空闲 · 下一轮 %ld 分钟 / 空闲 · 待手动 / %ld 分钟后补漏），长按进度进入 AFRoutineStatusPanel 日常任务状态；④【B档·只读实时轨迹】串行链步骤派发/等待/收尾处加 afPersistRoutineLiveTraceStep / afRoutineLiveTrace / afSaveResumeStepIndex / afResumeStepIndexForMode 只读轨迹埋点（UID+日期隔离，绝不参与调度判断），供「巡检 %@ · %lds」逐字显示当前步骤/等待模块；⑤【删临时诊断】删除 v6.5.55 afManorFeedDiag6555 函数与 3 处调用点（真机 19:28 回包已确认满盆进食中、判据正常）。",
                @"【回退轻量加固+福利金诊断收尾+庄园喂养只读诊断+看板完成态修复】v6.5.55：① 按用户要求回退 v6.5.49「轻量加固」——删除 afSerialRoutineRunning6549 只读运行态出口及其在 PortEntry 6 个 afRun* 独立定时器、2 个无纸化阅读定时器共 8 处串行链让路判断，独立定时器恢复各自错峰+三件套门禁+软风控冷却+UID 日期去重原设计（纯回退调度让路，不改任何发包判据/风控）；② 福利金签到只读诊断完成并整块删除：真机回包确认 signCalendarQuery 返回服务端 BizError 20004301「签到异常,小程序无可用奖品或预算不足」（success=false），非插件判据问题、属活动预算不可用，按约定删除临时诊断代码与 52s/300s 调度；③ 看板 #full 完成标志优先于回包进度计数——修「AI摸鱼已全部摸完但状态仍显示部分」：allTaskList 中需手动交互的任务未被计为 done 时进度字典 done<total 会把已置位 #full 的模块降级为部分，现仅在无 #full 标志时才用进度判部分态，已 ✓ 的不再降级（纯展示记账，不改发包判据/风控）；④ 针对真机反馈「首页小鸡喂养与召回没成功、小鸡仍饿着」，加一段严格只读的庄园喂养诊断（临时版，验证后删）：按 tag 独立 60 秒节流记录体检入口门禁、enterFarm 回包判据全分量（盆内/倒计时/背包/睡眠/进食态/余粮/isEating/睡眠暂停/投喂间隔/退避）与投喂回包成功拒收，不额外发包、不改任何判据/门禁/去重/风控，用于据真机回包定位根因后再精准修判据。",
                @"【看板完成标志补齐·无纸化阅读与新村】v6.5.54：修复无纸化阅读今日已满额 150/150 g、看板仍显示「部分」的问题——根因是完成标志表 afDailyFullPhrases6543 里登记「无纸化阅读 · 今日已完成」，而实际满额日志为「无纸化阅读 · 今日已满额 … g（服务端已打满，无需再读）」（含「今日已完成」的那条只在下次 startWithAuthCode 入口且 doneToday 为真时才打，本轮跑满不会触发），导致 #full 永不置位；现补「无纸化阅读 · 今日已满额」完成标志。同类排查 15 项后仅蚂蚁新村还有标志偏窄问题（仅认贴罚单子流程完成），补一条保守终态日志「蚂蚁新村 · 今日加速产币任务已全部完成」——仅当服务端回包里已无任何「可自动完成但仍 TODO」的有效任务时才打，宁可不打也不误报，并加入完成标志表。纯展示记账，不改任何发包判据、成功判据、领奖逻辑与风控。",
                @"【福利金签到只读诊断·临时版】v6.5.54：为定位网商福利金签到长期报「未成功（rc=）」的根因，一次性只读诊断 signCalendarQuery 原始回包结构。从森林首页 webView 注入与业务脚本完全同参的 signCalendarQuery（operationType=com.alipay.loanpromoweb.member.play.signinPlay，playId=PLAY100177545），递归 shape dump（深度6/每层30键/字符串80字，沿用6535加宽套路）+ 递归命中 todaySign/signApplyDone 节点，查明 todaySignInfo 真实层级与字段。严格只读——绝不发 signApply（签到写操作），不签到/不领奖/不下单/不消耗；三件套门禁+软风控冷却+串行链让路+全局一次性flag，结果双写localStorage+window.name跨源保留，单轮15秒回读不重试（防风控）+12秒超时兜底，52秒错峰注入避开现有全部时点，日志前缀「🔍福利金签到诊断6554」。拿到结构后定位判据，验证后整块删除本临时诊断代码。不改任何现有功能判据、开关、门禁与风控。",
                @"【全局总开关补齐首页领奖事件链门禁】v6.5.53 修复「全局自动化总开关已关闭、进蚂蚁森林首页仍刷领奖励日志并发包」的问题：总开关 setGlobalAutomationEnabled:NO 只停了定时器与带 afAutomationBaseGateOpen 的入口，但「进首页 → Bridge 就绪 → startSilentRewardContext → queryVitalityTaskList → 回包执行能量签到/领奖」这条首页事件链只判断分项开关 enableAutoRewardTasks，漏接总开关，导致总关关闭后每次进首页仍跑领奖励签到。现五处补 enableGlobalAutomation 门禁：① PortEntry 首页触发门槛；② startSilentRewardContext（堵后台探针路径）；③ 领奖页 URL 入口；④ queryVitalityTaskListWithForce（收口全部查询发包）；⑤ handleVitalityTaskListResponse 与 executeNextVitalityTask（被动回包不刷日志/规划，关总开关时清空遗留队列）。纯收紧门禁，不改任何发包判据、成功判据与风控，首页跳转 hook 全部先调原实现、不拦截导航，门禁加在触发条件处不写 ForestHomeStartKey，不会锁死首页跳转。",
                @"【庄园喂养/雇佣识别与防死刷优化（严格核对移植 v3.3.3 确定有用项）】v6.5.52 对照 walt-chenp v3.3.3 逐项核对当前源码后，只移植确定有用、零风控影响或收紧发包的部分：① isManorResponse 把庄园专属结构(subFarmVO/farmVO/ownAnimal/farmTaskList/antfarmP2POfflineTime)提到 lotteryPlusInfo 等共享字段之前放行，修 enterFarm 回包带 lotteryPlusInfo 被误判芭芭农场丢弃；② 投喂/同步/收肥/雇佣排行榜回包改用专用 callbackId + 时间窗精确识别，防串线；③ 封顶式进食休眠（睡眠≤30分/清醒满编按档位 5·9·18 分），修雇佣鸡加速进食后按单鸡5小时倒计时睡死，巡检 minGap 与风控冷却一律不动；④ 余粮 hasBowlFood/饲料缓存回退/投喂拒收退避15分/90秒防连刷，杜绝空盆死刷（睡觉暂停沿用本插件 v6.5.13 更准的 SLEEPY 真值判据，不重复）；⑤ isSelfFarmId 判定防 syncAnimalStatus 把自家雇佣鸡误判为他人庄园丢弃，雇佣优先匹配好友自家小鸡；⑥ 雇佣成功清旧休眠锁 + 2.5s 主动同步 3 鸡状态；⑦ 森林寻宝/AI摸鱼回包加 isForestDrawResp/isManorPayloadEarly 隔离，防被芭芭农场与金豆处理器截胡；⑧「在院 X/3 只」日志。另把「今日首轮已结束」文案改为准确表达「首轮调度已派发完，部分模块超时/刷新触顶，15 分钟后静默补漏未完成任务（并非全部完成）」。按红线未移植：活性看门狗放宽、雇佣冷却与巡检 minGap 缩短、离屏自愈（已有等价实现）、签到判据（不改已成功判据）。",
                @"【看板进度按任务自身场景分模块记账】v6.5.51 修复 v6.5.50 大部分模块仍显示「部分」无具体进度的问题：原写入点只按回包级单个 respSceneCode 记账、一次回包只写一个模块，且农场场景被 sceneTotalCount 排除导致永不显示 x/y；改为在 allTaskList 循环内按每条任务自身 sceneCode 经 afModuleKeyForSceneCode6550 独立累计各模块 done/total，循环后批量写入所有命中模块，一次回包可同时刷新庄园/农场/保护地/海洋/物种/摸鱼/领奖励多模块。纯展示记账，不改任何发包判据、门禁与风控。",
                @"【看板带实时进度+首页门槛对齐】v6.5.50 两项一起做：① 日常任务状态看板对齐薛宇航 3.4.2 的 x/y 实时进度——AntForestManager 新增按 UID+日期隔离的模块进度字典 afDailyModuleProgress6550（写入点复用任务回包的 sceneDoneCount/sceneTotalCount，经 afModuleKeyForSceneCode6550 映射到 MANOR/FARM/REWARD/MONOPOLY/OCEAN/DODO/AIFISH，DRAW/LOTTERY/LEYUAN 不并入领奖励以免错算），看板 chip 与复制文本对有进度模块显示 done/total（done>=total 显示 ✓），清日志同步清进度，切号天然不串号；② PortEntry 首页启动门槛补 enableDailyTasks，任务总闸单独开时也能走首页就绪链（领奖励探针/真爱树/诊断）。纯展示记账与门槛对齐，不改任何发包判据、门禁与风控。",
                @"【独立定时器为首轮链让路】v6.5.49 新增 AntForestManager 只读运行态出口 afSerialRoutineRunning6549，PortEntry 的 5 分钟独立定时器（捐蛋/捐步、小鸡大厨、运动/商家、蚂蚁保障/芝麻会员、会员签到、会员子功能族 5 项）与无纸化阅读 30 分钟定时器，在每日首轮/补漏/侦察串行链运行期间一律跳过本轮注入，链停后下轮 5 分钟自然补上，彻底消除两条线同时发包的理论重叠。纯调度让路，不改任何模块发包判据、门禁、去重与风控口径。",
                @"【移植原作者 v3.4.1 全部更新】v6.5.48 严格对照 linjianyi1998/AntForest-ZhiYao v3.4.1（提交 e6c9d84 + bd7e3bf）逐处移植，保留本插件自有增强(aiFishBridge/庄园分支/任务顺序等)：① AI摸鱼任务链路修复——effectiveUrlForSceneCode 与 urlForSceneCode:bridge: 把 AIFISH/ANTAIFISH 判定提到 RESCUE/OCEAN 之前，urlAIFish 回退改为 aiFishH5Url→effectiveUrlForSceneCode→bridge，apply/finish/receive 三处 isAIFishScene 优先于 isOceanScene 且保持 source=ANT_OCEAN；② 小游戏任务时序优化——对 appId 以 2021/206017 开头的小游戏把 apply→finish 延迟拉长至 3.2 秒、finish 领奖等待改为 5.0 秒起，并优先复用当前场景 bridge；③ AI摸鱼场景归类统一——scenePrefix/moduleTag/planningPrefix 等日志标签全部让 AIFISH 优先，ANTAIFISH_RESCUE_AND_RESTORE 不再误显示为神奇海洋；④ 移除常用开关重复按钮——删除展开区与顶部四列重复的「自动收取」行与「后台循环」开关，仅留「收取自己能量/自动能量雨/后台循环间隔」并同步帮助文案。纯移植原版修复与 UI 去重，不改本插件发包判据与风控口径。",
                @"【日志分类归位独立任务模块】v6.5.47 修复后面新增功能的日志没按森林/庄园/海洋/农场/任务分类的问题：日志面板 6 类归类函数 afLogCategoryForText 按正文关键词实时归类，此前光盘/绿色打卡、新版保护地(大富翁)、神奇物种被粗放塞进「农场」，而绿色打卡、阶梯大奖、游戏组件无关键词落进「系统」，导致同一功能日志被拆到两类。现把这些独立日常任务模块一并归位到「任务」：光盘/绿色打卡/绿色行动/绿色生活、保护地/大富翁、物种、阶梯大奖、游戏组件；农场只留芭芭农场与其子玩法(刮刮乐/刮卡/隐藏福利/体检)。纯日志展示归类，不改任何日志正文、发包判据与风控。",
                @"【切号识别对齐安卓放宽本人来源】v6.5.46 修复切号后统计数字与日志[账号N]仍停在旧号(前后都显示账号1)的问题：根因是 v6.5.44 把 myUserId 识别收窄为仅认 loginUserBaseInfo 回包，而蚂蚁森林首页回包不带该字段，且「自动收取=关」时 matchFriendIdAndBubbles 在 enableAutoCollect 门禁处提前 return，导致后面两处本人识别走不到、myUserId 永不更新。参照安卓 UserIdMap.initUser / ApplicationHook.getUserId(从登录账号模型直接反射当前登录 uid，与业务回包解耦)的思路，将门禁之前的本人识别改为分级提取明确属于当前登录用户的来源：① loginUserBaseInfo.userId；② myself 本人首页回包；③ 本人首页载荷(combineHandlerVOMap/userBaseInfo/userEnergy)且排除好友页/榜单(friendId/friendRanking/totalDatas/PK)防污染；命中新 uid 走 setter 触发完整切号重置与新号日志重载，账号标签与统计随之切换。纯账号识别与展示层，不改任何发包判据与风控。",
                @"【账号隔离对齐安卓加固】v6.5.45 参照本地安卓 Sesame 仓库的账号隔离体系(按UID分目录+归属校验+集中重载+账号序号)，对现有 v6.5.44 方案做四项低风险加固(A/B/C/D，不改发包判据与风控)：A 读写归属对齐——仿安卓 ensureLoadedForCurrentUid，日志内存态记录归属 scope，addLog/落盘前校验，切号瞬间旧线程排队的日志也不会写进新号内存态或文件；B 切号每日去重内存态补清——把此前未纳入切号清单的新村/能量雨/多多/游戏中心额外等每日去重缓存集中清零，刻意不动任何风控节流/软降温/进行中并发标记，避免放宽风控或切号瞬间重复发包；C uid 文件名白名单——仿安卓 USER_ID_PATTERN，拼 AntForestPort_<uid>.log 前校验 uid 仅含 [0-9A-Za-z_-]，挡住路径穿越；D 日志账号标签——仿安卓 accountIndex 只增不改序号(账号N)，日志正文加「[账号N]」前缀，不写 uid/昵称，导出分享可辨归属且不泄漏账号信息，时间行仍在前兼容「时间\\n正文」解析。",
                @"【切号日志与统计隔离】v6.5.44 修复切号后上一个账号的日志和统计数字显示到新账号的问题：① 日志按 UID 分文件存储（AntForestPort_<uid>.log），切号前先把旧号内存日志落盘到旧号文件、切号后按新号文件重载并发出 LogUpdated 刷新面板，不再共用单文件 AntForestPort.log 与裸 key 回退；② 根因修正 myUserId 识别：旧代码在回包里仅在 _myUserId 为空时赋值、却无条件把 curUid 写入 lastKnownUserId，切号后 _myUserId 仍停在上号且好友页回包的 curUid 可能是好友 uid 污染 lastKnownUserId；现仅以 loginUserBaseInfo(当前登录用户)驱动 setter 触发完整切号重置(统计重载 + 调度 static 清理 + 日志重载)。纯本地存储与展示层隔离，不改任何发包判据与风控。",
                @"【日常任务看板对齐薛版四态】v6.5.43 按薛宇航 3.3.2 的 AFRoutineStatusPanel 四态语义重做看板：原来 addLog 只要日志正文出现模块名即打钩（如农场出现「正在拉取肥料任务」就显示已完成，导致实际未跑完却 15/15 全满）。现改为四态：✓完成(出现该项精确「全部完成」日志标志，如农场「当前有效肥料任务已全部完成」/「当前所有任务奖励已全部领取完毕」)、部分(今日有执行日志但未出现完成标志)、待跑(开关开但今日无日志)、关闭(对应模块开关关)。15 项逐项核对完成标志与开关映射（农场以 enableAutoFarmTasks+三件套门禁为准，金豆仅联动），旁路标记按 UID+日期隔离追加 [kw#full]，纯展示记账、日志正文零改动、不发包、不改任何调度/发包判据与风控。",
                @"【修复设置页误命中VPN根类日志】v6.5.43 修复进入设置页后日志出现「命中[VPN] 根类=...」的误报：根因是 v5.1.86 的插件自有界面白名单只认 AntForest 前缀，而 v6.5.38/41 新增的 AFSettingsDirectoryController6541 / AFTaskOrderController6538 是 AF 前缀，导致分组目录页「工具与维护 / VPN弹窗」文案穿透进支付宝 VPN 风控弹窗扫描，误记日志并写入 3 分钟软降温(若开启自动关闭还可能误点按钮)。双层修复：① 类白名单补 AF 前缀插件控制器；② 文案排除串补「工具与维护/VPN弹窗/按功能分组/全部设置（原完整列表）/任务执行顺序」，覆盖视图提升到 window 顶层容器的场景。真实 VPN/代理/风控拦截页识别与软降温口径零改动，不改任何发包判据与风控。",
                @"【设置页去数字编号与分组页拖拽】v6.5.42 按用户反馈调整分组目录：① 去掉 7 个分组入口及「全部设置」前的 1.~8. 数字编号，标题更清爽；② 修复「进分组后开关长按拖不动」——v6.5.41 分组模式直接 return 不挂长按手势，现改为分组页也支持组内长按拖拽排序，复用 v6.5.38/40 的覆盖层手势与冻结槽位机制(allowableMovement=CGFLOAT_MAX、边缘自动滚动、短按弹说明)；③ 严格禁止跨组拖拽、只允许同组内换位：命中目标槽卡片与拖动卡片不同组即忽略换位，全部设置页历史顺序按组块稳定归位，分组页保存时以全局顺序为基准仅替换本组原有槽位、其余 6 组原样保留，重进分组页按已保存全局顺序恢复本组相对顺序；④ 修复 v6.5.39 每次进入设置页无条件清理 AFSettingsOrderKeys 导致上次拖拽顺序丢失的问题，改为仅首次升级清理一次旧顺序。纯 UI 层，不改任何发包判据与风控。",
                @"【设置页分组目录】v6.5.41 参考安卓仓库 ModelGroup 多级分组设计，把原来 53 项一长条改为分组目录：首页 7 个分组入口（总控与节奏/森林与好友/庄园与农场/海洋与物种/会员与芝麻/公益与扩展/工具与维护）+ 1 个「全部设置（原完整列表）」入口；点进某组只加载该组卡片，运行时失效卡片级约束并按组重建链式约束，原始 53 行约束链源码不动。全部入口保留原有长按拖拽排序与任务执行顺序页。纯 UI 分组，不改任何发包判据与风控。",
                @"【长按拖不动与顺序页把手修复】v6.5.40 修复两处 UI 问题：① 设置页卡片长按没反应/拖不动——v6.5.38 重写时漏设 UILongPressGestureRecognizer.allowableMovement(默认仅 10pt，手指稍一拖动即 Failed，根本进不了 StateBegan)，补回 CGFLOAT_MAX，并按薛宇航3.3.2补 gestureRecognizerShouldBegin 与 shouldReceiveTouch 精细管控(仅卡片区起手、不干扰开关短按)；② 任务执行顺序页右侧无拖动把手——漏设 tableView.editing=YES(系统原生 reorder 把手只在编辑模式显示)，补上后配合 editingStyle=None 与不缩进，只出右侧三横线把手。均为纯 UI 修复，不改任何发包判据与风控。",
                @"【设置页进不去 · 崩溃修复】v6.5.39 修复 v6.5.38 新增「任务执行顺序」入口行(taskOrderRow)漏加 [contentView addSubview:taskOrderRow] 的问题：该行已有 topAnchor 等约束但未被加进 contentView，激活约束时因与 dailyTaskRow 无公共父视图直接抛 Unable to activate constraint / no common ancestor，设置页一打开即崩溃。补上 addSubview，并清理 v6.5.16~18 遗留的旧顺序 key(AFSettingsOrderKeys，v6.5.19 删除时未清)。纯 UI 修复，保留拖拽排序与任务执行顺序页，不改任何发包判据与风控。",
                @"【设置页卡片拖拽排序 · 重做】v6.5.38 严格对照薛宇航3.3.2机制重新移植设置页卡片长按拖动排序：手势挂在内容覆盖层(不再挂单个按钮，根治“长按变开关”)、抓点偏移+冻结槽位快照+槽位判定+独立边缘自动滚动timer(根治“换位拉锯/松手回原位”)；短按弹说明、单击照常触发、真正换位才保存并提示。顺序存本机按UID隔离，覆盖更新不丢。纯UI层，不发包、不碰任何功能判据与风控。",
                @"【任务执行顺序页】v6.5.38 严格对照薛宇航3.3.2 AFTaskOrderController：设置页新增「任务执行顺序」入口，独立页面用系统原生把手拖动13个日常模块(能量雨/打地鼠/光盘/庄园/金豆/芭芭农场/蚂蚁新村/领奖励/保护地/海洋清理/海洋任务/海洋摸鱼/物种)先后，越靠上越先跑，下一轮串行链生效，支持一键恢复默认；依赖强制(芭芭农场在金豆之后)自动纠正。串行链steps按模块组整体重排、绝不拆散模块内部步骤，补漏/侦察轮保持原顺序。仅调整执行先后，不加快频率、不改任何发包判据与风控。",
                @"【切号统计串号根治】v6.5.11 修复“切号后分项逐项全0、全归其它”的根因：todayCollectedEnergy/totalCollectedEnergy 是纯内存属性，此前仅“跨天”才清零、同一天切号从不从新账号 scoped key 重载，导致内存留着旧号数值(如281)而 breakdown 按新UID读(空)、差额全归其它。本版在切号分支无条件按新号 scoped key 重载这两个内存值，与 breakdown 口径对齐。同时表头改为分项按需显示(值>0才列出)，不再无条件显示“能量雨0+打地鼠0+好友0”；breakdown 的 friend 兜底类改称“其它收取”、不再误标“好友”(真实好友收取见好友榜合计)。仅改统计显示与切号重载，能量累加口径、发包判据、风控口径零改动。",
                @"【今日统计分项修复】v6.5.10 修复榜单表头分项显示：读取端改为始终读取分项真实值、不再因缺日期标记把分项整份当空（v6.5.9 曾误把老数据全部归到“其它”），每项都保留具体数值；仅当分项之和>今日总和(旧数据残留)时按比例压缩、缺口归“其它”、today<=0 全归零，保证分解严格等于今日总和。分项字典 afTodayEnergyBreakdown61 写入时自带 _day 日期戳、非今日重建，从源头杜绝昨日残留。新增“神奇物种”独立分项，刮刮卡能量由领奖改记 species，不再混进好友/领奖；好友榜仍只记真实收取的好友能量，与分项口径互不干扰。仅改统计显示与分项标签，能量累加口径、发包判据、风控口径零改动。",
                @"【P0 业务去重按账号隔离】v6.5.8 把此前跨账号共用的每日业务状态/去重 key 全部按 UID 隔离：浇水(waterDaily*)、复活(autoRevive*/reviveRobFlagScan*)、海洋(oceanCleaned*/oceanLimitReachedToday)、保护地动物(todayAnimalEnergyCollectedDate/animal_日期_code)、光盘(ecoLifeDoneDate/ecoLifeDish*ImageId)、活力任务(vitality_task_cache_date/vitality_daily_*)、庄园答题签到(lastManorAnswerDate/lastManorSignDate)、庄园状态缓存(antforest_lastManor*)、寻宝地区码、真爱树(9个key)、小鸡睡觉(afChickenSleep518/决策日志/家庭信息522)、无纸化阅读登录态(token/cookie/authCode/day/done)。读写两端成对挂 UID，切号时一并重置对应 static/ivar 内存缓存（动物集合/活力任务/光盘/庄园/今日已睡），彻底解决“切号后新号读到旧号已完成标记而跳过任务”。注意：软风控冷却、用户开关设置、设备级 key 保持不动，发包判据/风控口径零改动。",
                @"【P1 门禁单一出口】v6.5.8 抽出公共门禁 afAutomationBaseGateOpen（全局总开关+任务总闸+能量优先静默期三件套），4组领奖 timer、无纸化阅读 timer、三级日常任务链统一调用，避免两套门禁日后漂移。口径逐条等价：领奖原本就是这三件套；无纸化阅读原本只有全局+总闸两道，本次补齐静默期（收紧不放松）；链的活跃时段 isWithinTaskActiveHours 作为链专属附加门禁保留。软风控设备级冷却仍是各模块自身判断，不在三件套内。零行为放宽、风控口径不变。",
                @"【全局自动化总开关】主面板左上角新增电源按钮，关闭后包括收取、后台循环、定时任务与真后台保活全部停止；开启时震动反馈并给出提示。",
                @"【定时关闭全局自动化】默认每日 23:00 到点自动关闭全局开关并停掉真后台；设置页可开关、改时刻并查看最近执行日期；四列开关第三列也可操作。",
                @"【日常任务总闸】12 项日常任务增加独立总闸（默认开启，保持原有行为）；关闭时任务一律不发请求，设置页顶部提示卡会变成橙色，点一下直接开启。",
                @"【三段静默时段】由两段扩展为三段，每段可独立开关并设置起止时刻，支持跨午夜；静默期间只暂停任务域，收能量、收自己、定时收取、浇水、复活与步数模拟不受影响。",
                @"【夜间降频开关】00:35–06:50 降低庄园巡检（45 分钟一轮）与森林扫描（30 分钟一轮）频率，可单独关闭按白天档位运行；定时与蹲点抢收、收自己能量不受影响。",
                @"【真后台保活增强】改为内嵌 3 段静音 WAV 循环轮播，支持音频中断续播、播放器重建、每次播完检查与 2 秒心跳；新增真后台定时关闭（可设时刻）与状态自检页，检查 UIBackgroundModes、音频会话、播放器状态、后台心跳和持久化保活标志。",
                @"【四列快捷开关】主面板新增四列开关：偷取能量、任务总闸、定时关闭、后台循环；长按任意一列弹出气泡说明，定时关闭列点击可改时刻。版本号与统计区上方新增电源键。",
                @"【悬浮绿叶独立窗口】绿叶改为独立悬浮窗口，可拖动、松手自动吸附最近一侧并记忆位置；双击绿叶可隐藏，点击边缘小圆点恢复；长按仍切换常驻后台。",
                @"【日志面板重做】分类长按复制该类日志、右上角复制当前可见日志与设置；清空菜单支持分项清理、按分类清理、设置日志保留条数（默认 200 条）并在清空后刷新当前 H5 页面；上翻历史日志时出现「返回最新」与新日志高亮和未读数；底部新增四列快捷开关。",
                @"【蚂蚁庄园独立设置页】可设雇佣数量（1–2 只）、雇佣模式（名单优先/仅指定名单/好友榜优先）、最低饲料存量门槛（0 为不限制）；指定名单保持选择顺序，失败自动试探下一位并按模式决定是否回退好友榜。",
                @"【自动复活独立设置页】可设生效时段（默认 06:00–23:59，支持跨午夜）与每日上限（3/6/10/15/20，默认 6 位），到上限当天停止、次日归零。",
                @"【好友列表按账号隔离】好友昵称、能量球与排行榜缓存按账号分开保存并自动迁移旧数据；设置页可清空当前账号的浇水/能量雨好友缓存与勾选名单（保留浇水次数记录）。",
                @"【1V1 能量挑战自动开启】检测到 1V1 能量挑战未开启时，每日自动调用 updateUserConfig 开启一次；并继续自动领取每日奖励。",
                @"【风控冷却导出与定时仅收本人】设置页可一键复制森林/庄园风控冷却状态与剩余时间排查文本；自动收取关闭但定时收取开启时，到点只收取本人能量。",
                @"【使用说明与手动操作】新增独立使用说明页与手动操作面板（立即收好友能量、收自己、浇水、庄园体检、新村、领奖励、1V1、海洋监控）。",
                @"【自定义 Toast 与卡片转场】所有操作反馈改用统一风格的深绿毛玻璃 Toast；子页面跳转统一加入卡片式淡入转场动画。",
                @"【修复启动闪退】修复悬浮绿叶独立窗口在创建并显示时被系统窗口通知递归触发、重复创建窗口导致支付宝启动闪退的问题；自身悬浮窗的通知不再触发重建。",
                @"【修复悬浮绿叶不显示】修复启动过早时悬浮窗口未挂到当前窗口场景（UIWindowScene）导致窗口永远不显示的问题：等场景就绪后再创建悬浮窗，并增加多次重试与场景变化重挂。",
                @"【悬浮绿叶恢复显示】参考原版仓库做法：绿叶按钮改为直接挂到支付宝当前主窗口（不再新建独立悬浮窗口），随页面切换常驻且不受窗口场景与层级影响；拖动吸附、双击隐藏、长按开关常驻后台等交互全部保留。",
                @"【修复设置页空白】补齐“日常任务总闸 / 夜间降频 / 定时关闭全局自动化”三个开关未加入行视图导致的约束异常，为新增设置行补上固定高度；设置页滚动容器与主题背景改用 Auto Layout 约束铺满，点设置不再只看到导航栏。",
                @"【去掉重复的底部快捷开关】功能面板顶部已有四列快捷开关，移除底部重复的“收能量 / 任务总闸 / 定时关闭 / 后台循环”开关条，日志列表直接延伸到底部安全区。"
            ]
        },
        @{
            @"title": @"ZL专属版 v6.0.3",
            @"icon": @"sparkles",
            @"items": @[
                @"【小鸡睡觉】每晚20:00~次日07:59自动让小鸡睡觉；发出 sleep 包即算成功（v6.0.9 回到 5.1.22 稳定模式），默认关闭。",
                @"【收取排行榜】新增好友榜/森友榜面板，按好友维度展示今日收取能量；点开榜单即开始记账，默认关闭。",
                @"【公益捐赠】v6.0.1 已加入捐蛋/捐步自闭环脚本，真机验证通过。",
                @"【小鸡大厨·风味季】v6.2.0 从 5.2.3 移植：每日读季节ID与食材库存，用前3种食材自动做菜（最多8次），并自动完成/领取 AI 厨房任务；复用捐蛋同款前端自闭环发包（命中限流即停、连续8包无奖提前停），按账号+日期去重、默认关闭，需真机验证。",
                @"【运动/商家领奖】v6.3.0 从 5.2.3 移植：每日运动币签到、运动健康领币、商家服务签到/积分球/打卡/任务领奖；三模块严格照原版RPC判据，0/6/12秒串行错峰发包（规避多线齐发撞风控），复用前端自闭环队列、按账号+日期去重、默认关闭，需真机验证。",
                @"【设置页精简】v6.3.1 移除设置页“收取排行榜”独立入口，榜单功能不变——仍从日志面板点“今日能量”打开（好友榜/森友榜）。",
                @"【捐赠日志精简】v6.3.2 捐蛋/捐步成功日志只报“已成功”，不再附冗长回包JSON；捐步成功补写明细，告别“无明细”。",
                @"【森友榜残留修复】v6.3.3 修复旧版误记森友榜的“理/可乐”等残留：归位改为幂等(每次开榜无条件把森友榜残留并入好友榜并清空)，跨天也清零两榜，彻底根治一次性迁移标记失效导致的复发。",
                @"【扩展领奖补缺】v6.3.4 从 5.2.3 补齐三模块(此前误判已覆盖)：小镇(签到/任务/场景/房屋/气球,历史22次带奖励名)、蚂蚁保障(保障金/抽奖/安心豆,22次)、芝麻会员炼金(消耗芝麻粒换金豆+积分宝箱,22次)。严格照原版RPC判据,复用前端自闭环队列、按UID+日期去重、0/8/16秒串行错峰。小镇+蚂蚁保障共用独立开关(默认关)；芝麻会员单独开关(默认关,因消耗芝麻粒需谨慎)。",
                @"【领奖日志明细】v6.3.5 修复扩展领奖/运动商家/小鸡大厨回读日志一律“无明细”：原生补读JS写入的got奖励名字段(扩展BFF奖励字段识别+抽不到时用动作名兜底)，有奖显示具体奖励、无奖才显示限流等状态；公益捐赠日志保持v6.3.2精简不变。",
                @"【领奖日志实名】v6.3.6 三模块回读日志前缀由笼统的“扩展领奖”改为模块实名：小镇领奖·town / 保障领奖·antinsurance / 芝麻会员·sesame，一眼可辨是哪个模块；仅改日志文案，判据/发包/去重逻辑零改动。",
                @"【去重与补跑】v6.3.7 修复每日一次任务的两个隐患：①去重标记改为“整条动作链正常跑完且领到奖才写完成标记(DK+_done)”，不再任一子任务成功就锁死当天，避免多子任务模块(小镇/商家/大厨)漏领；②限流中断(stop=1)不占位、按模块记20分钟补跑冷却(按UID隔离)，到期补跑未领子任务、期间不密集重发；③运动/商家去重由模块级改为按子模块独立，限流的子模块不被其它成功标记挡死。判据/RPC动作链不变。",
                @"【全局总开关联动】v6.3.8 修复“全局自动化已关闭但领奖仍在后台跑”：公益捐赠/小鸡大厨/运动商家/小镇保障芝麻这4组领奖timer入口统一加全局开关门禁，总开关一关整组立即停，与老框架语义一致；各模块独立开关不变。",
                @"【风控口径对齐知遥】v6.3.9 4组领奖timer再接入“任务总闸(enableDailyTasks)”与“能量优先静默时段”两道门禁，与知遥12项日常任务的三道门(全局/任务总闸/静默)口径完全一致——静默期真正只收能量不领奖；静默判据复用同一函数、零逻辑重复。",
                @"【日常任务状态看板】v6.4.0 移植薛宇航 3.3.2 的“日常任务状态”只读诊断页：一眼查看今日12项日常任务完成打勾、能量四开关(收自己/偷取/复活/浇水)、定时收取时刻表与全局/任务总闸状态，底部可一键复制整份状态文本。纯只读、不发任何请求、不碰“任务”图标现有的单击筛选与长按复制。",
                @"【限流误判修复】v6.4.1 修复小镇领奖(town)每次跑都报“服务端限流降温”的误判：旧判据把整条RPC回包序列化后全文匹配“频繁/系统繁忙”等通用词，业务文案里出现这些词就被当成限流并停止，再叠加20分钟补跑冷却，导致该模块几乎不干活。改为只在明确的错误字段(memo/resultMsg/errorMsg/message/resultCode等)取文本匹配，并去掉宽泛单字“频繁”；真限流仍立即停，判据语义不变。",
                @"【看板入口移到主面板】v6.4.1 按用户要求把“日常任务状态”入口从设置页移到日志面板右上角工具栏(清单图标)，一键直达；顶栏圆钮尺寸/间距微调，6个按钮不挤压左侧统计。日志面板无导航栏，打开看板改为包UINavigationController再present。设置页不再重复放入口。",
                @"【无奖空跑降温】v6.4.2 修复领奖0模块(运动sports/商家merchant/保障antinsurance等)几分钟一轮反复重发刷屏：整链正常跑完且非限流、但确实无奖可领(claim=0)时，记2小时冷却，期间不再重复注入；限流中断仍走20分钟短冷却、真领到奖仍写当日完成标记，两条原逻辑不变。不写当日标记故服务端稍后补发奖仍可在冷却到期后领到，不会永久漏领。（另说明：此前升级v6.3.7时运动商家去重key由整批拆成按子模块，旧的当日已完成标记读不到，会在升级当天重跑一次，之后稳定不复现。）",
                @"【移除小鸡睡觉诊断日志】v6.5.0 测试排查已完成，移除 v6.4.3 为定位“到点了没睡”临时加的4处诊断日志(诊断函数及首页触发/今日已睡/sleep回包/游戏状态4处调用)。仅删测试诊断，发包判据、时段/全局/任务总闸/今日已睡门禁、常规“已发包/回包”操作日志全部保留，风控口径不变。以后所有为测试临时加的诊断日志，验证通过后一律按此移除。",
                @"【切号调度隔离】v6.5.1 修复切换账号后整条日常任务链不跑：三级调度的10个状态标记(今日已完成/补漏/侦察/起始时刻等)此前是全局固定key，旧号写下的“今日已完成”被新号读到就直接跳过全量链。现全部按账号UID隔离(serialRoutine*_<uid>)，并在切号时清空内存static态强制重读新号key；各账号各记各的，切回旧号不会重复跑，发包判据/门禁/风控不变。",
                @"【好友榜切号隔离】v6.5.1 好友能量榜此前同样用全局固定key(afFriendCollectRankToday/afPkFriendCollectRankToday)，切号后新号看到旧号的榜单。现读写/迁移/跨天清零全部按账号UID隔离，切号时清掉待扫描static队列；只改存储作用域，记账/归类/发包判据不变。",
                @"【日志分类补齐新功能】v6.5.1 修复新功能日志全落“系统”类：归类函数补关键词——金豆夺宝(金豆/金猫/矿工/求签/浮豆/砸蛋/抽抽乐)与1V1能量挑战归“任务”，刮刮乐/刮卡/隐藏福利/体检归“农场”，步数模拟仍归“系统”。仅改日志归类，不影响任何功能逻辑。",
                @"【删除小镇领奖】v6.5.2 按用户要求移除小镇领奖(town)整个模块：脚本分支、mods注册、日志标签映射、设置页文案全部删除；小镇与蚂蚁保障共用的开关 afEnableExtClaim640 保留给蚂蚁保障独占，错峰由0/8/16调整为0/8秒。蚂蚁保障/芝麻会员两模块及其判据/门禁/去重逻辑零改动。",
                @"【日志分类补齐领奖模块】v6.5.2 修复运动/商家/蚂蚁保障/芝麻会员日志落“系统”类：归类函数补关键词——运动/商家/运动币/积分球/保障/安心豆/芝麻/炼金归“任务”。仅改日志归类，不影响任何功能逻辑。",
                @"【新增无纸化阅读】v6.5.3 移植自 Sesame 系上游(Android ReadForestTask/iOS AFBookRead)：直连阅读网关 m.zhangwenwh.com/api 上报阅读时长换森林绿色能量，不走支付宝RPC。登录态由阅读小程序页抓取(Cookie/localStorage/authCode)并缓存，进一次页面后首页后台每30分钟用缓存登录态自动跑，满额150g停。独立开关默认关、需真机验证，并接入全局总开关+任务总闸+静默期三道门禁；游戏收益并入统一记账入口(AFBookRead 通过 addPlayEnergy 桥接 afAddPlayEnergy61)。补齐 AFBookRead.h、去 AFCompat/AFNoteExtraEnergy 依赖。参照 GitHub 上游实现，不放宽风控。",
                @"【无纸化阅读登录态修复】v6.5.4 修复“进了阅读小程序但一直抓不到登录态”：旧版从 WKWebsiteDataStore.defaultDataStore 读 Cookie，那里只有支付宝主站 Cookie（384 个里没有阅读站域名），而阅读站 HttpOnly 登录态实际在小程序 webview 自己的 configuration.websiteDataStore 里。现优先从传入 webview 的独立 Cookie 罐读（动态取 configuration 兼容自定义容器，取不到才退回默认罐），并把读取时机从仅 0.6/5/15 秒扩展到点过第一本书后的 45/90 秒再各读一次；日志标注“小程序独立/默认”罐来源便于验证。门禁/发包判据/风控零改动。",
                @"【无纸化阅读·对齐上游节奏+清理探测日志】v6.5.7 按用户要求把进度查询从“每章2次”改为对齐安卓上游 ReadForestTask 的 CHECK_EVERY_CHAPTERS=5：首章必查建立基线，之后平时每5章查一次、临近满额(剩≤8g)每章查，forestPro 请求密度降为原来的 1/5；中间跳过章节照常上报，能量在查询时按 lastEnergy 差值一次性补记，不丢能量、不碰记账入口。同时清理登录态探测过程的刷屏日志（等N秒token没出/authCode三通道失败/Cookie罐无阅读站/页面基址/页内点书/接住Cookie字节数/已看到N请求无token/authorization位数不足/token三接口没过/进入小程序正在抓取/排障响应片段），保留抓到token→开始阅读→上报→满额的正常日志与所有功能逻辑（点书、抓Cookie、嗅探动作全部保留）。v6.5.6 曾清理临时诊断。三道门禁/发包判据/风控零改动。",
                @"【无纸化阅读·功能成功+清理诊断】v6.5.6 真机验证网络嗅探已成功：从页面请求头抓到 JWT token（长度339，eyJ0eXAi 开头），自动阅读《风情摇曳》一路-report 到今日满额 150/150g。按用户要求删除 v6.5.5 为定位加的临时诊断：①AFBookRead.m 的“[诊断]网关请求头一览”、②PortEntry.m 的 probeBookReadAuthClasses 授权类扫描及调用、③“已等3分钟…把页面Cookie抓一份贴我”引导语，恢复成普通等待日志；正式网络嗅探 hook（installBookReadNetworkHook655/sniffRequestForToken/sniffResponseData）保留。三道门禁/发包判据/风控/上报节奏零改动。",
                @"【无纸化阅读网络嗅探】v6.5.5 经真机验证 v6.5.4 的独立 Cookie 罐仍抓不到（383 个无阅读站域名，页面停在 miniprogram 容器壳、点书返回?），确认 iOS 无法复刻上游 Android 的系统级 authCode hook（Oauth2AuthCodeServiceImpl）。改从网络层兜底：hook NSURLSession 的 dataTaskWithRequest:completionHandler:，在阅读开关开且目标是阅读网关时，请求发出前把请求头喂给 sniffRequestForToken（抓 Cookie/token）、回包喂给 sniffResponseData（抓 token/Set-Cookie）；插件自有请求带 x-af-book-self 标记跳过，避免自抓自递归。其余请求纯透传、零副作用。三道门禁/发包判据/风控不变。",
                @"【无纸化阅读临时诊断】v6.5.5 为定位登录态来源加两条一次性诊断：①网关请求头名字一览（只打名字不打值）；②扫描支付宝内 Oauth2/AuthCode/OpenAuth 相关类及方法名，判断 iOS 是否有上游授权服务的对应物。功能验证成功后按约定删除这两条诊断，保留正式嗅探逻辑。",
                @"【首页触发门槛修复】v6.4.4 修复 v6.4.3 诊断看不到、小鸡到点不睡的真正根因：旧版“首页触发”与睡觉触发被埋在 finishForestHomeStart 内，而该函数依赖 ForestHomeStartKey（仅“自动收取/自动浇水”开启时才设置）；两开关都关的用户进森林首页时函数第一行即 return，既不打诊断也不尝试睡觉。现把触发/诊断移到 portViewDidAppear 的本人森林首页命中分支（无收能量开关门槛），进首页即打诊断并尝试睡觉；时段/模块开关/今日已睡等门禁与发包逻辑全部不变。",
                @"【偷取能量开关解耦】v6.4.5 按用户要求让“偷取能量/自动收取”开关只管收能量，不再聚合12项日常任务：此前日常任务串行链嵌在收能量主循环函数内，入口/链内4处门禁/定时器启停全看 enableAutoCollect，关掉偷取能量会连日常任务一起停。现改为——函数入口“收能量与任务总闸都关才早退”、链内4处门禁改用 enableDailyTasks（任务总闸）、主循环定时器在“收能量或任务任一开”时启动、关偷取能量时只要任务总闸还开就不停定时器、开任务总闸独立启动定时器。收能量发包门禁/静默期/风控/全局开关全部不变；现在关掉偷取能量只停收能量，日常任务照常跑。",
                @"【设置页修复】v6.0.2 修复部分开关不显示导致设置页空白的问题。",
                @"【今日能量统计修复】v6.0.4 能量雨/打地鼠等玩法收益计入今日与累计统计，不再出现收了能量今日仍显示 0。",
                @"【排行榜入口修复】v6.0.5 主面板点“今日能量”即可打开收取排行榜（好友/森友榜）；修复 v6.0.4 首版因手势误绑到设置页方法导致的点击闪退。",
                @"【排行榜切换修复】v6.0.7 好友榜/森友榜切换改用独立按钮，修复原分段控件偶发“点森友榜高亮不动”的问题；切换即写日志便于诊断。",
                @"【排行榜样式优化】v6.1.0 严格对齐 5.2：好友榜/森友榜恢复系统原生分段控件（iOS 原样、整段可点、切换可靠），去掉自绘按钮样式。",
                @"【排行榜点击修复】v6.1.2 去除压在分段控件上方的导航栏大标题“收取排行榜”（点好几下的真正根因），切换回到原生 valueChanged（与5.2完全一致），外观与点击一次到位。",
                @"【庄园投喂死循环修复】v6.1.3 小鸡睡觉时段（20:00~次日07:59）暂停自动投喂；另加空盆投喂30秒通用节流兜底，彻底切断“空盆→投喂→2.5s强制重进→空盆”高频死循环，避免日志刷屏与高频发包；白天正常投喂与小鸡睡觉不变。",
                @"【榜单分项对账】v6.1.4 榜单表头改为真实分项：今日总和=能量雨+打地鼠+好友+领奖+巡护+其它，每笔入账当场打来源标签、分项之和严格等于今日统计；彻底移除从不写入的僵尸键 afTodayGiftEnergy（假“赠能/巡护 2843g”）；进榜仍只记收好友能量。",
                @"【榜单归类修复】v6.1.5 严格对齐5.x原版：收能量好友一律记入好友榜、不再误进森友榜（原判据错用浇水榜窄集合 friendsRank，改用完整名册 friendsName）；未参加PK赛森友榜本应为空；一次性把历史误记（如“理”）迁回好友榜。",
                @"【小鸡睡觉修复】v6.0.9 回到 5.1.22 稳定模式：发出即算成功，去掉会误杀的4s回包判死/端到端验证；并补上每次进森林首页自动触发，无需手动进庄园。",
                @"【小鸡睡觉回退到极简可用版】v6.4.9 撤回 v6.4.6~6.4.8 的真值判据/回包路由/起床/定时/探针整套改造（真机多版验证“发起核查后回包始终无法识别、小鸡始终不睡”），回到 v5.1.22 已验证可用的极简模式：进森林首页直接发 sleep 包、发出即记账。仅保留用户要求的全局总开关 + 任务总闸两道门禁（关任一则整组停），其余时段/模块开关/今日已睡门禁不变。",
                @"【限流误伤修复】v6.4.9 小镇领奖等扩展领奖的限流判据剔除“系统出错/系统繁忙”两个泛化错误文案（真机命中“系统出错，正在排查”被误判为服务端限流、白进20分钟冷却），只保留“操作频繁/访问频繁/请求频繁/触发限流/请稍后再试/TOO_MANY/RATE_LIMIT”等真正的频率限流信号；命中诊断继续保留，判据整体更严格、不放宽风控。",
                @"【庄园睡眠暂停投喂修复】v6.5.13 修复“小鸡被雇佣没睡成、召回后醒着饿着却在睡眠时段被误暂停投喂”：暂停判据由“纯时间 20:00~07:59 一刀切”改为“按小鸡真实进食状态 animalFeedStatus”——真睡着(SLEEPY)才暂停，醒着(HUNGRY/EATING)照常喂。真值取本人庄园回包 subFarm.animals[].animalFeedStatus，按 UID + 5 分钟时效隔离，无真值时回退原时间判据兜底。真睡着仍零新增发包，醒鸡投喂走原有 30 秒空盆节流，不放宽风控、发包判据不变。v6.5.12 只读诊断经真机确认 SLEEPY/HUNGRY 两态可读后已按约定删除。",
                @"【日常任务状态看板美化】v6.5.14 按用户要求把看板从纯文本列表改为薛宇航 3.3.2 风格：任务/能量开关/定时时刻全部改为浅绿圆角 chip 网格（完成打 ✓、开关分绿灰底），底部保留深绿“复制”按钮。任务清单由 12 项扩到 15 项，新增 无纸化阅读 / 捐蛋 / 捐步 三项（按今日日志关键词判定是否跑过）。纯 UI + 显示逻辑，只读、不发包、不碰任何功能判据与风控口径。",
                @"【睡觉前判在家】v6.5.15 小鸡确实在家才发睡觉包：发包前读进庄园回包里现成的 animalInteractStatus（按 UID + 5 分钟时效缓存），明确外出(HIRE/STEALING 等)则本轮跳过睡觉发包、不占当日名额（召回后当晚仍可再睡），明确 HOME 照常发，无有效真值时按原逻辑兜底发包（不漏睡、不放宽）。纯读缓存、零额外发包，收能量/浇水/偷取等发包判据一律不动。",
                @"【P0 实时进度条】v6.5.15 日志面板版本号下方新增一条三级调度实时进度文案（运行中/模式/已跑时长/等待模块，或今日已完成/上次完成距今/下次动作，或静默/非活跃/门禁状态），每 5 秒只读刷新一次。纯展示，不发包、不碰调度判据。P1（设置页卡片拖拽排序）当前版已实现，本次核对确认、不重复改。",
                @"【进度条与拖拽修复】v6.5.16 修复两处：① 进度条一直卡在“全局自动化已关闭”——v6.5.15 误读了一个从未写入的 key（afEnableGlobalAutomation，恒为 NO），改为读真实属性 enableGlobalAutomation（启动时已从正确 key 恢复、默认开），进度条现按真实调度状态刷新。② 设置页卡片长按拖不动却弹“已保存”——长按手势 allowableMovement 原为 30pt，手指稍移即 Failed、还没走到换位判定就结束；放大到 CGFLOAT_MAX，并让卡片拖动时实时跟随手指、命中判定改用视觉中心、只有真正换位才保存并提示。两项均为纯 UI/显示层修复，不发包、不碰任何功能判据与风控。卡片顺序仍存 AFSettingsOrderKeys，覆盖更新不会丢失、无需重拖。",
                @"【拖拽换位根因修复】v6.5.17 修复“开关长按能提起但滑动换不了位、松手回原位”：真正根因是长按手势被 UIScrollView 的 pan 抢占而转 Cancelled，卡片还没走到换位判定就被复位。改为长按成立即暂时禁用 scrollView pan（松手/取消恢复，短按滑动仍可正常滚动列表）；命中判定改用手指在 contentView 的坐标、去掉被重复计入的 dy；换位改为即时重建约束并重置位移基准，避免控制器动画中间态与跳动。纯 UI 手势修复，不发包、不碰任何功能判据与风控。卡片顺序仍存 AFSettingsOrderKeys，不会因覆盖更新丢失。",
                @"【三模块发包只读诊断】v6.5.17 应要求临时加入只读诊断（标记“🔍诊断6517”，验证后删除）：在串行链调度决策、农场/海洋任务/海洋清理/庄园日常各入口记录 runMode、今日是否已完成、门禁、各开关与 bridge 绑定、是否进入链，用于确认森林首页后台这三个独立模块是否真的被调度与发包。仅记录状态、不发包、不改任何判据与门禁。",
                @"【四项最优修复】v6.5.18：① 删除全部 🔍诊断6517 只读诊断（新号日志已验证农场/海洋/庄园独立日常在森林首页后台能跑、诊断任务完成）。② 进度条切号后一直卡“等待本轮日常链启动”——切号会清空内存 static，而这些只在链调度时才从新号 scoped key 重载；进度条定时器先读到空值且不自愈。改为读 static 前惰性重载当前 UID 的 scoped key，切号后立刻显示新号真实状态。③ 设置页卡片长按能提起但换不了位——旧判定取“手指下方最后一张卡片”且不以被拖卡片为锚点，往下拖却往上换、重建约束后又换回，反复拉锯。改为“手指落在哪张卡片就换到哪”，用 exchange 交换，交换后手指落在被拖卡片自身被跳过，拉锯消除。④ 日常任务状态看板切号串号——原来扫全局日志判定完成，日志不带 UID，旧号日志算到新号；改为 addLog 写日志时旁路按 UID+日期打标记（日志正文零改动），看板读标记并加 5 秒定时刷新，清日志时一并清标记；首次进入做一次性历史兼容扫日志补标，避免旧任务变灰。四项均为纯展示/记账/UI 层，不发包、不改任何功能判据与风控。",
                @"【小鸡领粮回补投喂 + 移除设置拖拽】v6.5.19：① 修“进庄园没自动喂、领到粮也不补喂”——背包 0g 时空盆分支只记日志并 return，随后签到/任务领粮的回包只更新背包存量、不再触发投喂检查，导致小鸡一直空盆直到手动喂。改为领粮入账后延时 5 秒触发一次进包，让既有 Step3 权威判据（在家/非进食/盆空/≥180g/睡觉暂停/30 秒节流）自然接管投喂；带 30 秒专用节流防多笔任务连领反复进包，切号清零节流。纯调度层，不新增、不放宽任何发包判据与风控。② 按用户要求删除设置页卡片长按拖动排序功能（手势、换位、顺序保存、相关帮助文案一并移除）；主面板分类长按复制日志、快捷开关长按说明、绿叶长按等其它功能不受影响。",
                @"【看板定时器冗余清理】v6.5.20 整体体检优化点①：日常任务状态看板的 5 秒刷新 timer 用 scheduledTimerWithTimeInterval: 创建时已自动加入当前 runloop 并启动，原代码紧接着再手动 addTimer:forMode:NSRunLoopCommonModes 属重复加入（冗余）。删除多余的手动 addTimer，触发频率与功能完全不变。纯 UI 清理，不发包、不碰任何功能判据与风控。",
                @"【会员模块RPC只读诊断·临时版】v6.5.21：为移植芝麻会员完整模块（签到/积分/芝麻分进度等）先做可行性诊断。从森林首页 webView 注入一次性只读脚本，对 queryMemberInfo / queryMemberSigninCalendar(autoSignIn:false) 两个纯查询 RPC 各试 4 个候选 appName（空/alipaymember/antmember/zmmemberop），回包摘要写 localStorage、12 秒后回读并以“🔍会员诊断6521”前缀打日志。只发查询、不领奖/不签到/不做任何写操作、不碰芝麻粒消耗，受三件套门禁，一次性 flag 保证只跑一次。此版仅用于真机确认 iOS 跨容器 RPC 路由是否通，验证后下个版本整块删除诊断代码。",
                @"【会员诊断结构dump增强】v6.5.22：v6.5.21 回读 8 组全是 rc=SUCCESS/success=true/memo=ok 但 dataKeys 全空，且 4 个 appName 结果完全一致——原脚本只记录 r.data 字段，存在盲区，无法判断数据究竟在顶层还是 response/data 哪一层。本版对每个回包做完整结构 dump：先尝试把字符串回包 JSON.parse，再递归列出顶层 key 与各层 key+类型+短值预览（限深 3 层、单组限长），日志以“🔍会员诊断6522”前缀打印 top/shape。仍严格只读、三件套门禁、一次性 flag、森林首页注入；拿到结构后定位数据层级，再决定是否正式移植，验证后整块删除诊断代码。",
                @"【会员签到写入验证·临时版】v6.5.23：6522 结构dump 已确认数据在 resData 层（会员 grade/pointBalance、签到 signinSumDay/signinPoint 均真实返回），且 4 个 appName 业务数据一致、空 appName 即可调通。上游 Sesame-Lovesky 核对确认：查询与签到是同一个 RPC（queryMemberSigninCalendar），靠 autoSignIn 参数区分，成功判据=resData.resultCode==SUCCESS && resData.autoSignInSuccess==true。本版把 autoSignIn 翻成 true 真机签到一次，读 resData.autoSignInSuccess 判定；只发签到这一个写操作，不领奖/不下单/不消耗芝麻粒/不发 alchemy 等下单类 RPC。风控：三件套门禁 + UID/日期去重 + 全局一次性 flag，只签一次即停。日志前缀“🔍会员签到验证6523”。验证后整块删除本临时代码，再决定是否正式移植会员签到（长期挂定时链+独立开关）。",
                @"【会员签到·正式移植】v6.5.24：v6.5.23 真机验证成功（rc=SUCCESS/autoSignInSuccess=true/累计签到由0变1/得3积分），删掉全部临时诊断验证代码（6521/6522/6523），正式移植会员每日签到。独立开关 afEnableMemberSignIn6524 默认关；三件套门禁 + 软风控冷却 + UID/北京日去重（仅成功后写标记，失败留待下轮重试，每日最多一次成功）；森林首页 webView 注入 queryMemberSigninCalendar(autoSignIn:true)，判据读 resData.resultCode==SUCCESS && resData.autoSignInSuccess==true。只发签到一个写操作，不领奖/不下单/不消耗芝麻粒。5 分钟定时检查 + 首轮延后25秒错峰，设置页新增开关行。",
                @"【会员签到·判据修正】v6.5.25：修复正式版首日「已签到却显示未成功」——当天已签过时服务端返回 rc=SUCCESS 但 autoSignInSuccess 字段为空（幂等），旧判据必须 autoSignInSuccess==true 才成功，导致误判失败、每 5 分钟反复发包（刷日志+增风控）。新判据 rc==SUCCESS 且无脚本错误即视为今日签到已处理并写当日去重、停止当天重试；脚本新增 fresh 字段（autoSignInSuccess==true=本次新签，空=今日已签幂等）分别打日志；仅 rc≠SUCCESS 或有 err 才算真失败留待下轮。开关/去重/localStorage key 全部沿用 6524，已打开开关与当日状态不丢。仍只发签到一个写操作，不领奖/不下单/不消耗芝麻粒，不动门禁与风控。",
                @"【会员子功能族只读诊断·临时版】v6.5.26：为批量移植第一批低风险会员子功能（会员积分/攒芝麻分进度/芝麻粒领取/网商福利金）先做可行性诊断。从森林首页 webView 一次性注入 10 条纯查询 RPC（queryPointCert/queryMemberInfo/queryHome/queryToDoList/queryScoreProgress/queryCreditFeedback/queryListV3/queryTaskLists/signCalendarQuery/taskQuery），空 appName，复用 6522 递归 shape 结构 dump，一次定位每条回包数据层级。严格只读——不签到/不领奖/不下单/不消耗芝麻粒/不 taskTrigger，signCalendarQuery 是查日历非 signApply；三件套门禁+软风控冷却+全局一次性 flag，每条回包独立容错、11 秒超时兜底。日志前缀“🔍会员子功能诊断6526”。拿到结构后按可行性分批正式移植，验证后整块删除本临时诊断代码。",
                @"【会员子功能族·批量移植】v6.5.27：基于 6526 诊断实证（10 条 RPC 全通）+ 上游 antMember 逐字核对，一次性移植 5 项幂等领奖/任务：①会员积分领取(queryPointCert→receivePointByUser，凭证黑名单跳过) ②芝麻粒一键收取(queryCreditFeedback→collectCreditFeedback collectAll) ③福利金签到(signCalendarQuery→signApply，已签幂等) ④芝麻粒任务(queryListV3→joinActivity→taskFeedback→pushActivity，ILLEGAL_ARGUMENT 真实跳转类永久拉黑) ⑤福利金任务(taskQuery→taskTrigger signup/send，campOrder 非 SUCCESS 拉黑)。成长待办(需真实支付)按用户要求不做。5 项各独立开关(默认关)+三件套门禁+软风控冷却+UID北京日去重(当日处理完即停，失败留待下轮)+宽容判据(rc=SUCCESS 即视为已处理，不因字段空误报)；任务类含本地黑名单+逐条容错，不上报需真实浏览/跳转的任务。首轮 32/36/34/38/42 秒错峰，300s 周期 timer，不碰现有功能判据。日志写明各项处理/未完成数，真机验证哪项不成功下一版即单独删除。删除 v6.5.26 临时诊断整块代码。",
                @"【网商福利金判据修正】v6.5.28：v6.5.27 真机验证 5 项中 3 项成功（积分领取处理1项/芝麻粒一键收取今日已处理/芝麻粒任务处理2项），仅网商福利金签到与任务 2 项误报「未成功（rc=）」——根因是网商 loanpromoweb 容器回包为 success:true+result，**没有 resultCode 字段**，旧判据写死 rc==='SUCCESS' 永远落空（与 v6.5.25 会员签到误报同类）。修正：福利金签到 signApply 判据兼容 success:true 且 signApplyDone；福利金任务在遍历结束与空列表两处补 out.ok（认 rd.success==='true'/rc==='SUCCESS'/有领取/无待办）。仅改这 2 项判据，其余 3 项成功功能与所有开关/门禁/去重/错峰一律不动。",
                @"【下一批4组功能只读诊断·临时版】v6.5.29：会员子功能5项+签到已全部真机闭环后，为移植下一批功能先做可行性诊断，一次性注入纯查询RPC探通道与数据结构，严格只读——不领奖/不下注/不兑换/不消耗。①动物竞猜(淘宝mtop通道，与支付宝rpc不同机制)：getConfigData拿accessCode、getUserMultiTaskListByScene查任务；并探AlipayJSBridge能否拿到authCode(源码getAuthSkipResult，iOS无Android反射类)。②我的快递·包裹游历：queryTaskRewards/queryPointAccount/promoprod任务listQuery。③黄金票：needle.v2.index首页/consume.query提取页信息(仅查询，不提现)。④会员任务：signPageTaskList/queryAllStatusTaskList。空appName+递归shape结构dump(复用6522套路)，一次性flag+三件套门禁+软风控冷却+超时兜底，44秒错峰注入，日志前缀“🔍下一批诊断6529”。探通哪些下版正式移植(仅纯领奖/查询子动作)，需浏览/交易/兑换/涉钱的一律不做；验证后整块删除本临时诊断代码。同时删除5项开关toggle里的“真机验证不成功下版会删除”临时文案，改为“每日自动领奖不下注不消耗”。",
                @"【黄金票签到+会员任务探测·正式移植】v6.5.30：v6.5.29 诊断 9/9 全通（黄金票首页 canSign/toBeCollectInfo 有值、needle 系列可调；会员任务 28 项全 adTask=true）。删除 6529 只读诊断整块代码+调度入口，正式移植两项。①黄金票签到+待收：查 needle.v2.index 首页，canSign 则 needle.index.collect(trigger:Y)+welfareCenter.trigger(SIGN) 签到并回读确认，toBeCollectInfo.totalProfitValue>0 则 needle.index.collect 收待收；判据认 success/isSuccess/resultCode=SUCCESS；★绝不发 consume.submit 提现、不做积分兑换。②会员任务只读探测：查 signPageTaskList/queryAllStatusTaskList，对广告/浏览类(adTask/browseSeconds/targetBusiness=BROWSE)一律跳过并如实记日志数，★不发 applyTask/executeTask/applyAdTask/finishAdTask 等浏览写操作（上游无独立纯领奖RPC，需浏览才发奖，故只探测不刷浏览）。两项各独立开关(默认关)+三件套门禁+软风控冷却+UID北京日去重+宽容判据+首轮46/50秒错峰+300s周期timer。不碰积分兑换/秒杀/游戏P2E/黄金票提现/真实支付/自动下注等既有红线，不改任何现有成功功能判据。",
                @"【回读跨源修复与海洋开关即时停】v6.5.31：真机日志反馈两问题。①黄金票/会员任务探测回读未完成(raw=NONE)：根因是回读脚本写 localStorage，页面被绿洲乐园等跨端浏览任务导航到第三方域后 localStorage 按 origin 隔离读不到；修法为两个脚本结果双写 localStorage+window.name(window.name 同一 webView 跨导航含跨域保留)，回读优先取 window.name、回退 localStorage。保持单轮11秒回读+发包数量不变+三件套门禁/软风控冷却/UID日去重/46-50秒错峰全部不变，风控零变化，仅修复跨源读取。②神奇海洋运行途中关开关后已入队任务继续跑：根因是开关只在拉取/入队处检查、出队执行不复查；修法在队列出队执行前按 isOceanScene && !enableAutoOceanTasks 复查，关闭则丢弃该项异步处理下一条，关开关立即停；仅作用于 OCEAN 场景不影响其它模块。不改任何现有成功功能判据，不碰任何红线。",
                @"【移除会员任务探测】v6.5.32：用户指令「会员任务探测删了」。删除 v6.5.30 移植的会员任务只读探测全部代码——脚本 AFMemberTaskProbe6530、开关 afEnableMemberTask6530、入口 afRunMemberTask6530、UI 开关行与约束、toggle 映射分支、调度定时器(50秒错峰)、执行器会员日志分支。删除后设置页不再显示会员任务探测开关，不再发 signPageTaskList/queryAllStatusTaskList 两条只读查询。黄金票签到+待收功能完整保留(开关/脚本/46秒错峰/bottom 约束均不动)，v6.5.31 回读双源修复与海洋开关即时停也保留。不改任何现有成功功能判据，不碰任何红线。",
                @"【移除黄金票与会员任务探测】v6.5.33：用户指令「黄金票也一起删了」。继 v6.5.32 删除会员任务探测后，本版删除黄金票签到+待收全部代码——脚本 AFGoldTicketScript6530、通用执行器 afRunNext6530、辅助函数 afNextDayKey6530/afNextOn6530/afNextRanToday6530、开关 afEnableGoldTicket6530、入口 afRunGoldTicket6530、UI 开关行与约束、toggle 方法、调度(46秒错峰+300s周期timer)、回读双源逻辑(window.name/localStorage)。删除后设置页不再显示黄金票开关，不再发 needle.v2.index/needle.index.collect/welfareCenter.trigger 等 RPC，也不再有 raw=NONE 回读未完成日志。至此 v6.5.30 移植的两项功能全部移除；v6.5.31 海洋开关运行途中关即时停修复保留。UI 约束链已恢复到 memberSubWTaskRow6527.bottomAnchor。不改任何现有成功功能判据，不碰任何红线。",
                @"【天天赚现金只读诊断·临时版】v6.5.34：为评估「天天赚现金」能否移植，先做可行性只读诊断。从森林首页 webView 一次性注入 2 条纯查询 RPC（signStatusQuery 查签到日历/今日签到状态/sceneCode、benefitInfosQuery 查累计金额 signTotalAmount），参数沿用上游原样 activityId=SIGN_TASK_CENTER+source=sousuo；空 appName+递归 shape 结构 dump（复用 6529 套路），一次定位数据层级。严格只读——绝不发 doSign(签到写) 与 receiveCash(领 5 元现金，涉钱红线)，不签到/不领现/不下单。三件套门禁+软风控冷却+全局一次性 flag，结果双写 localStorage+window.name 跨源保留，回读优先 window.name 回退 localStorage，保持单轮 15 秒/不重试（防风控），48 秒错峰注入（避开现有 8~42 秒全部时点），12 秒超时兜底。日志前缀「🔍天天赚现金诊断6534」。拿到结构后判断可否移植，验证后整块删除本临时诊断代码。不改任何现有功能判据，不碰任何红线。",
                @"【静默小鸡睡觉跳过日志 + 天天赚现金诊断加宽重跑】v6.5.35：①真机反馈每次进森林首页都刷「🐣 小鸡睡觉：跳过（全局自动化总开关关闭）」，误以为反复运行——实际只是进首页2秒一次的门检查询被第一道门禁拦下、根本没发包。本版将 afSleepSkip61 的 recordStage 跳过日志去掉，跳过事实仍写 afSleepDecision61 决策记账与 afSleepSkip61_ 日key(导出detail可见)，仅不在普通日志刷屏；发包判据/三道门禁/时段一律不变。②v6.5.34 诊断回读：signStatusQuery rc=SUCCESS 但关键判据字段(signDayInfos/todaySignFlag/sceneCode)被日志截断看不到，benefitInfosQuery rc=SYSTEM_FAILURE。本版放宽 shape dump(深度3→6/每层14→30键/字符串36→80字/ObjC截断460→1600)并新增 focusSign 专项提取 signDayInfos 每日 date/today/scene，换一次性 flag(6534→6535)重跑一次拿全判据；仍严格只读，绝不发 doSign/receiveCash，不改任何现有功能判据，不碰任何红线。",
                @"【移除天天赚现金签到】v6.5.37：用户指令「直接删除签到功能」。v6.5.36 适配版真机验证——query rc=SUCCESS 但 doSign rc=CAPTCHA_BLOCK（支付宝服务端行为风控要求验证码，非参数/判据问题，补 sceneCode 也过不了），且旧逻辑失败不写去重、5分钟周期会每轮重发持续撞验证码风控。本版整块删除签到全部代码——脚本 AFDailyCashSignInScript6536、开关 afDailyCashSignInOn6536/afEnableDailyCashSignIn6536、日去重 afDailyCashSignInDayKey6536/RanToday6536、执行器 afRunDailyCashSignIn6536、UI 开关行与约束、toggle 方法、调度(300s周期+48秒首轮错峰)、回读双写。删除后设置页不再显示「天天赚现金签到」开关，不再发 doSign，不再有每5分钟撞验证码的风控风险。UI 约束链恢复 memberSubPointRow6527.topAnchor 接 memberSignRow6524。不改任何现有成功功能判据，不碰任何红线。",
            ]
        },
        @{
            @"title": @"知遥版 v3.4.0（本版新增）",
            @"icon": @"sparkles",
            @"items": @[
                @"【长按绿叶，常驻后台】长按绿叶约 1 秒开启或取消；开启后绿叶右上角显示绿点，通过静音音频循环 + 后台任务续期让支付宝在后台保持运行，重启支付宝后保持上次状态。",
                @"【蚂蚁新村：小摊回到原来的好友家】停产小摊收摊后，回到收摊前所在好友的新村找空位重新摆摊；原好友家没有空位或查询超时才回退为一键摆摊。",
                @"【蚂蚁庄园：雇佣好友小鸡开关】「蚂蚁庄园设置」页可单独关闭自动雇佣（默认开启）；关闭后仅保留自动喂食、召回与驱赶。",
                @"【自动收取与后台循环默认关闭】新装或升级后第一次启动为关闭状态，可在面板手动开启。",
                @"【请求排队发送】所有 RPC 请求按最小间隔排队发出，250ms 内完全相同的请求只发一次；目标页面离屏时自动回落到森林首页桥接。",
                @"【扫描更稳】每一轮找能量都刷新计时，45 秒无进展或单轮超过 4 分钟才判定卡住；同一活动页被反复打开时暂停该站自动任务 20 分钟。",
                @"【日志写文件】日志写入沙盒 AntForestPort.log（4MB 滚动），每 10 分钟或收到内存警告时整理缓存。",
                @"【自动识别桥接类】自动寻找并接管类名含 JsBridge 的 H5 桥接类，支付宝改名后仍可工作；接管继承方法时不再改父类实现。",
                @"【抓包开关】功能设置最下方新增“抓包（记录 H5 请求）”与“查看抓包记录”，可复制已记录的请求与回包（最多 600 条）。",
                @"【设置页排版修复】修正合并后“定时收取设置”与“真爱树攒能量”卡片重叠、卡片之间露出半行文字的问题；现在按“静默期说明 → 收取节奏档位 → 风控保护冷却 → 能量优先静默期 → 真爱树攒能量 → 定时收取设置 → 步数模拟设置…”顺序完整排列。",
                @"【点击树叶改为半屏显示】点击绿叶打开功能面板时默认以半屏弹出，可上拉展开为全屏。",
                @"【蚂蚁新村：收摊重摆时长可选】由固定满 6 小时收摊改为可在 2–6 小时之间选择（默认 6 小时），摊摆满所选时长就自动收摊并回到原好友家重摆。",
                @"【蚂蚁新村：请走超时好友开关】设置页新增“蚂蚁新村请走超时好友”开关（默认开启），关闭后不再自动请走自己家摆满 121 分钟的好友小摊。",
                @"【设置页：真爱树卡片去掉多余箭头】“真爱树攒能量（每日一次）”卡片右侧只保留开关，不再叠加向右箭头与开关重合。",
                @"【修复日志面板按钮重影】面板已打开或重复点击绿叶时不再叠加弹出第二个面板，顶部按钮不会再出现重影。",
                @"【常用开关展开不再挤压】半屏时展开“常用开关”会把面板临时加高（约 630 高度，可再上拉到全屏），“后台循环”等四行开关完整显示不再被压缩或遮挡；收起后恢复半屏。",
                @"【全新界面视觉升级】整体换装天空蓝渐变 + 毛玻璃卡片风格：主面板统计区、快捷按钮、常用开关卡片、分类入口、功能设置全部行、更新日志与各子页面统一圆角玻璃卡片、彩色图标徽标与柔和阴影；仅调整外观，所有开关与功能逻辑保持不变。",
                @"【修复重复签到与无效投喂】每日签到增加 2 秒同请求去重、签到完成后自动清理队列中重复签到任务并跳过；蚂蚁庄园背包饲料不足 180g 时不再发起 180g 投喂请求，等待签到或任务补充饲料后再喂。",
                @"【文案细节修正】看门狗日志中的超时秒数改为按实际阈值显示（不再写死 30 秒），并整理头文件里粘连的注释文字。",
                @"【合并蚂蚁庄园重复入口】去掉重复的“蚂蚁庄园雇佣好友”入口：自动雇佣开关、雇佣数量、雇佣模式、最低饲料门槛与好友名单全部汇总在「蚂蚁庄园设置」一页；点“选择雇佣好友（按顺序）”进入纯好友勾选页，不再出现两个页面各带一个相同开关的情况。",
                @"【修复开关溢出卡片】适配 iOS 26 新版开关尺寸（63×28）：所有自写 Auto Layout 开关统一补上系统真实宽高约束，修复「常驻后台与真后台状态」等卡片里开关向右溢出并被屏幕裁切的问题；日志面板四列快捷开关改为按缩放后的尺寸包裹，不再与其他列挤压。",
                @"【合并自动复活重复入口】去掉设置页单独的“自动复活好友过期能量”开关行：自动复活开关、生效时段与每日上限统一放进「自动复活设置」一页；设置页原位置改为带实时状态（开关/时段/上限）的「自动复活设置」入口，不再出现两个开关控制同一状态。",
                @"【主面板开关状态同步】主面板顶部四列快捷开关与「常用开关」里重复的“自动收取 / 后台循环”改为同一套处理逻辑并双向同步（此前在顶部切「偷取能量 / 后台循环」后，展开区开关仍显示旧状态）；常用开关右侧列宽也适配 iOS 26 的 63pt 开关。",
                @"【定时关闭状态同步】在设置页切换「定时关闭全局自动化」或修改时刻后，通知主面板同步顶部「定时关闭」快捷列状态与时间，两处不再出现显示不一致。"
            ]
        },
        @{
            @"title": @"新增功能（原版 v3.3.2）",
            @"icon": @"star.fill",
            @"items": @[
                @"【金豆夺宝联动抽抽乐】零消耗自动签到、求签、收浮豆与金豆苗、做支金豆任务、金猫矿工挖矿与砸蛋，自动联动领取芭芭农场抽抽乐攒豆档位与抽奖（绝不消耗肥料换豆）。",
                @"【收取节奏三档可调】支持「安全 / 均衡 / 极速」实时切换：安全档慢速模拟真人更防限制（推荐），均衡档更省时，极速档全速抢收（易触发封控，自担风险）。",
                @"【风控保护冷却与手动解除】蚂蚁森林与蚂蚁庄园独立防风控冷却，偶发繁忙自动缓冲重试、连续异常触发冷却，设置页可实时查看并一键手动解除、立即恢复运行。",
                @"【神奇物种 V2 刮刮卡】兼容旧版与已灰度 V2 新版，自动扫描图鉴及新抽/道具/交换卡片中的全部待刮卡并逐张刮开领能量，自动计入今日能量统计。"
            ]
        },
        @{
            @"title": @"后台调度与防风控优化（原版 v3.3.2）",
            @"icon": @"checkmark.shield.fill",
            @"items": @[
                @"【三级智能调度】每日活跃期首轮完整跑完 12 个模块，随后自动静默查漏补缺；封板后常规 10 分钟循环不再重复全扫，仅午后/晚间低频静默侦察新刷出的限时任务（无新任务零日志，有新任务立即补做）。",
                @"【神奇海洋持续监控】独立拆出持续运行，全天按节奏清理自己海域新刷垃圾、自动收取成熟海洋能量球与惊喜拼图，未满 20 位上限前错峰帮好友清理。",
                @"【蚂蚁庄园防风控降频】新增庄园独立防风控保护、小鸡满盆进食智能休眠（倒计时 > 12 分钟自动休眠零发包）、凌晨低谷降频与雇佣小鸡随机错峰。"
            ]
        },
        @{
            @"title": @"任务覆盖与稳定性修复（原版 v3.3.2）",
            @"icon": @"wrench.and.screwdriver.fill",
            @"items": @[
                @"【芭芭农场真后台优化】修复长时间挂真后台农场任务不执行及跨场景回包串流问题，补全隐藏福利体检、丰收礼包、砸金蛋、抽抽乐与更多浏览/小游戏任务。",
                @"【领奖励与保护地修复】修复“去淘宝看科普视频”“逛出行大促领权益”“逛一逛点淘得红包”“去UC芭芭农场施肥”及新版保护地“去快手看蚂蚁森林”不执行问题。",
                @"【防闪退与日志优化】修复后台串行调度偶发内存闪退，统一各子模块任务进度日志格式，消除神奇物种页面 Bridge 重复刷屏。"
            ]
        }
    ];

    for (NSDictionary *sec in sections) {
        [stack addArrangedSubview:[self buildSectionCardWithTitle:sec[@"title"] icon:sec[@"icon"] items:sec[@"items"]]];
    }

    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor constant:14],
        [stack.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor constant:-24],
        [stack.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor constant:-32],
    ]];
}

- (UIView *)buildSectionCardWithTitle:(NSString *)title icon:(NSString *)iconName items:(NSArray<NSString *> *)items {
    UIView *card = [[UIView alloc] init];
    afGlassCard(card, 20);
    card.translatesAutoresizingMaskIntoConstraints = NO;

    UIImageView *iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:iconName]];
    iconView.tintColor = afDeepTeal();
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    iconView.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = title;
    titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    titleLabel.textColor = afInkColor();
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *divider = [[UIView alloc] init];
    divider.backgroundColor = afAlpha(afMutedColor(), 0.16);
    divider.alpha = 0.35;
    divider.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *listStack = [[UIStackView alloc] init];
    listStack.axis = UILayoutConstraintAxisVertical;
    listStack.spacing = 10;
    listStack.translatesAutoresizingMaskIntoConstraints = NO;

    for (NSString *text in items) {
        UIStackView *row = [[UIStackView alloc] init];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.alignment = UIStackViewAlignmentTop;
        row.spacing = 8;

        UILabel *dot = [[UILabel alloc] init];
        dot.text = @"•";
        dot.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
        dot.textColor = afDeepTeal();
        [dot setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        UILabel *itemLabel = [[UILabel alloc] init];
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.lineSpacing = 3;
        itemLabel.attributedText = [[NSAttributedString alloc] initWithString:text attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:13.5],
            NSForegroundColorAttributeName: afInkColor(),
            NSParagraphStyleAttributeName: ps
        }];
        itemLabel.numberOfLines = 0;

        [row addArrangedSubview:dot];
        [row addArrangedSubview:itemLabel];
        [listStack addArrangedSubview:row];
    }

    [card addSubview:iconView];
    [card addSubview:titleLabel];
    [card addSubview:divider];
    [card addSubview:listStack];

    [NSLayoutConstraint activateConstraints:@[
        [iconView.topAnchor constraintEqualToAnchor:card.topAnchor constant:15],
        [iconView.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [iconView.widthAnchor constraintEqualToConstant:19],
        [iconView.heightAnchor constraintEqualToConstant:19],
        [titleLabel.centerYAnchor constraintEqualToAnchor:iconView.centerYAnchor],
        [titleLabel.leadingAnchor constraintEqualToAnchor:iconView.trailingAnchor constant:8],
        [titleLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [divider.topAnchor constraintEqualToAnchor:iconView.bottomAnchor constant:12],
        [divider.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [divider.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [divider.heightAnchor constraintEqualToConstant:0.5],
        [listStack.topAnchor constraintEqualToAnchor:divider.bottomAnchor constant:12],
        [listStack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [listStack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [listStack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16],
    ]];
    return card;
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

@implementation AFRPCCapturePanel
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"抓包记录（H5 请求）";
    afThemeApply(self);
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 70;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"返回" style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithTitle:@"复制" style:UIBarButtonItemStylePlain target:self action:@selector(copyRecords)],
        [[UIBarButtonItem alloc] initWithTitle:@"清空" style:UIBarButtonItemStylePlain target:self action:@selector(clearRecords)],
    ];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.tableView reloadData]; }
- (void)close { [self.navigationController popViewControllerAnimated:YES]; }
- (void)clearRecords {
    [sRPCCaptureRecords removeAllObjects];
    [self.tableView reloadData];
}
- (void)copyRecords {
    NSMutableString *text = [NSMutableString string];
    for (NSDictionary *record in sRPCCaptureRecords.reverseObjectEnumerator) {
        [text appendFormat:@"%@ %@ %@ %@\n", record[@"time"], record[@"dir"], record[@"op"], record[@"payload"]];
    }
    [UIPasteboard generalPasteboard].string = text.length ? text : @"（暂无抓包记录）";
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return sRPCCaptureRecords.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"rpcCapture"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"rpcCapture"];
    // 最新的记录排在最上面
    NSDictionary *record = sRPCCaptureRecords[sRPCCaptureRecords.count - 1 - indexPath.row];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.62];
    cell.textLabel.text = [NSString stringWithFormat:@"%@  %@  %@", record[@"dir"], record[@"op"], record[@"time"]];
    cell.textLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.text = record[@"payload"];
    cell.detailTextLabel.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    cell.detailTextLabel.numberOfLines = 0;
    return cell;
}
@end

// ======================================================================
// v6.9.43: 任务实时动态（本轮步骤/进度/模块三态/顺序，1 秒刷新只读）
//   数据源 = AntForestManager 的内存状态机 afSerialLiveHUDInfo6943（纯展示，不发包）
// ======================================================================
static UIColor *afLiveToneBg6943(NSString *tone) {
    if ([tone isEqualToString:@"green"])  return [UIColor colorWithRed:0.878 green:0.957 blue:0.918 alpha:1.0];
    if ([tone isEqualToString:@"blue"])   return [UIColor colorWithRed:0.902 green:0.941 blue:0.988 alpha:1.0];
    if ([tone isEqualToString:@"orange"]) return [UIColor colorWithRed:1.000 green:0.941 blue:0.882 alpha:1.0];
    if ([tone isEqualToString:@"red"])    return [UIColor colorWithRed:0.992 green:0.925 blue:0.918 alpha:1.0];
    return [UIColor colorWithRed:0.930 green:0.940 blue:0.950 alpha:1.0];
}
static UIColor *afLiveToneFg6943(NSString *tone) {
    if ([tone isEqualToString:@"green"])  return [UIColor colorWithRed:0.078 green:0.478 blue:0.290 alpha:1.0];
    if ([tone isEqualToString:@"blue"])   return [UIColor colorWithRed:0.118 green:0.365 blue:0.667 alpha:1.0];
    if ([tone isEqualToString:@"orange"]) return [UIColor colorWithRed:0.647 green:0.365 blue:0.000 alpha:1.0];
    if ([tone isEqualToString:@"red"])    return [UIColor colorWithRed:0.702 green:0.173 blue:0.118 alpha:1.0];
    return [UIColor colorWithRed:0.412 green:0.447 blue:0.494 alpha:1.0];
}
static void afLiveFillPills6943(UIStackView *stack, NSArray<NSDictionary *> *rows) {
    for (UIView *v in [stack.arrangedSubviews copy]) {
        [stack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    if (!rows.count) {
        UILabel *empty = [[UILabel alloc] init];
        empty.text = @"（暂无）";
        empty.font = [UIFont systemFontOfSize:11.5];
        empty.textColor = [UIColor secondaryLabelColor];
        [stack addArrangedSubview:empty];
        return;
    }
    NSInteger cols = 3;
    UIStackView *rowStack = nil;
    for (NSUInteger i = 0; i < rows.count; i++) {
        if (i % (NSUInteger)cols == 0) {
            rowStack = [[UIStackView alloc] init];
            rowStack.axis = UILayoutConstraintAxisHorizontal;
            rowStack.spacing = 6;
            rowStack.distribution = UIStackViewDistributionFillEqually;
            rowStack.alignment = UIStackViewAlignmentFill;
            [stack addArrangedSubview:rowStack];
        }
        NSDictionary *r = rows[i];
        UILabel *pill = [[UILabel alloc] init];
        pill.numberOfLines = 2;
        pill.textAlignment = NSTextAlignmentCenter;
        pill.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        pill.adjustsFontSizeToFitWidth = YES;
        pill.minimumScaleFactor = 0.75;
        pill.layer.cornerRadius = 8;
        pill.clipsToBounds = YES;
        pill.text = [NSString stringWithFormat:@"%@\n%@", r[@"name"] ?: @"-", r[@"state"] ?: @"-"];
        pill.backgroundColor = afLiveToneBg6943(r[@"tone"]);
        pill.textColor = afLiveToneFg6943(r[@"tone"]);
        [pill.heightAnchor constraintEqualToConstant:40].active = YES;
        [rowStack addArrangedSubview:pill];
    }
    NSUInteger rem = rows.count % (NSUInteger)cols;
    if (rem != 0 && rowStack) {
        for (NSUInteger k = 0; k < (NSUInteger)cols - rem; k++) {
            UIView *spacer = [[UIView alloc] init];
            [rowStack addArrangedSubview:spacer];
        }
    }
}

@interface AFSerialLivePanel6943 : UIViewController
@property (nonatomic, strong) UILabel *headLabel;
@property (nonatomic, strong) UILabel *stepLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UILabel *orderLabel;
@property (nonatomic, strong) UIProgressView *bar;
@property (nonatomic, strong) UIButton *outToggle;
@property (nonatomic, strong) UIStackView *pillStack;
@property (nonatomic, strong) UIStackView *outStack;
@property (nonatomic, strong) UIStackView *energyStack;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, copy) NSString *sig6943;
@property (nonatomic, assign) BOOL outOpen6943;
@end

@implementation AFSerialLivePanel6943
- (void)viewDidLoad {
    [super viewDidLoad];
    afThemeApply(self);
    self.title = @"任务实时动态";
    UIScrollView *sv = [[UIScrollView alloc] init];
    sv.translatesAutoresizingMaskIntoConstraints = NO;
    sv.alwaysBounceVertical = YES;
    [self.view addSubview:sv];
    UIStackView *root = [[UIStackView alloc] init];
    root.axis = UILayoutConstraintAxisVertical;
    root.spacing = 8;
    root.translatesAutoresizingMaskIntoConstraints = NO;
    [sv addSubview:root];
    [NSLayoutConstraint activateConstraints:@[
        [sv.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [sv.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [sv.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [sv.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [root.topAnchor constraintEqualToAnchor:sv.contentLayoutGuide.topAnchor constant:12],
        [root.leadingAnchor constraintEqualToAnchor:sv.contentLayoutGuide.leadingAnchor constant:16],
        [root.trailingAnchor constraintEqualToAnchor:sv.contentLayoutGuide.trailingAnchor constant:-16],
        [root.bottomAnchor constraintEqualToAnchor:sv.contentLayoutGuide.bottomAnchor constant:-24],
        [root.widthAnchor constraintEqualToAnchor:sv.frameLayoutGuide.widthAnchor constant:-32],
    ]];
    self.headLabel = [self afLiveLabel6943:17 weight:UIFontWeightBold color:afInkColor()];
    self.stepLabel = [self afLiveLabel6943:15 weight:UIFontWeightSemibold color:afInkColor()];
    self.subLabel = [self afLiveLabel6943:12.5 weight:UIFontWeightRegular color:[UIColor secondaryLabelColor]];
    [root addArrangedSubview:self.headLabel];
    [root addArrangedSubview:self.stepLabel];
    [root addArrangedSubview:self.subLabel];
    self.bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.bar.progressTintColor = afAccentGreen();
    self.bar.trackTintColor = [UIColor colorWithWhite:0.5 alpha:0.15];
    [root addArrangedSubview:self.bar];
    [self.bar.heightAnchor constraintEqualToConstant:4].active = YES;
    [root addArrangedSubview:[self afLiveSection6943:@"本轮模块（按当前顺序）"]];
    self.pillStack = [[UIStackView alloc] init];
    self.pillStack.axis = UILayoutConstraintAxisVertical;
    self.pillStack.spacing = 6;
    [root addArrangedSubview:self.pillStack];
    self.outToggle = [UIButton buttonWithType:UIButtonTypeSystem];
    self.outToggle.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    self.outToggle.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    [self.outToggle setTitleColor:afDeepTeal() forState:UIControlStateNormal];
    [self.outToggle addTarget:self action:@selector(toggleOut6943) forControlEvents:UIControlEventTouchUpInside];
    [root addArrangedSubview:self.outToggle];
    self.outStack = [[UIStackView alloc] init];
    self.outStack.axis = UILayoutConstraintAxisVertical;
    self.outStack.spacing = 6;
    [root addArrangedSubview:self.outStack];
    [root addArrangedSubview:[self afLiveSection6943:@"能量线开关"]];
    self.energyStack = [[UIStackView alloc] init];
    self.energyStack.axis = UILayoutConstraintAxisVertical;
    self.energyStack.spacing = 6;
    [root addArrangedSubview:self.energyStack];
    [root addArrangedSubview:[self afLiveSection6943:@"本轮顺序"]];
    self.orderLabel = [self afLiveLabel6943:12 weight:UIFontWeightRegular color:[UIColor secondaryLabelColor]];
    self.orderLabel.numberOfLines = 0;
    [root addArrangedSubview:self.orderLabel];
    UILabel *foot = [self afLiveLabel6943:11 weight:UIFontWeightRegular color:[UIColor tertiaryLabelColor]];
    foot.numberOfLines = 0;
    foot.text = @"本页 1 秒自动刷新，只读调度器内存状态（模式/步序/等待原因与上限/模块证据），不发包、不改任何判据与风控。\n图例：绿=本轮有产出证据；蓝=服务端确认无新任务/已满额；橙=待重查（日志有但无产出）或已放行；红=执行中/待跑；灰=不涉及或关闭。";
    [root addArrangedSubview:foot];
}
- (UILabel *)afLiveLabel6943:(CGFloat)size weight:(UIFontWeight)weight color:(UIColor *)color {
    UILabel *l = [[UILabel alloc] init];
    l.font = [UIFont systemFontOfSize:size weight:weight];
    l.textColor = color;
    l.numberOfLines = 0;
    return l;
}
- (UILabel *)afLiveSection6943:(NSString *)text {
    UILabel *l = [self afLiveLabel6943:12 weight:UIFontWeightBold color:[UIColor colorWithWhite:0.55 alpha:1.0]];
    l.text = text;
    return l;
}
- (void)toggleOut6943 {
    self.outOpen6943 = !self.outOpen6943;
    [self refresh6943];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refresh6943];
    [self.timer invalidate];
    __weak typeof(self) weakSelf = self;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(__unused NSTimer *t) {
        [weakSelf refresh6943];
    }];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.timer invalidate];
    self.timer = nil;
}
- (void)refresh6943 {
    NSDictionary *info = [[AntForestManager sharedInstance] afSerialLiveHUDInfo6943];
    BOOL hasLive = [info[@"hasLive"] boolValue];
    self.headLabel.text = [NSString stringWithFormat:@"%@ · %@", info[@"mode"] ?: @"未启动", info[@"phase"] ?: @"未启动"];
    self.stepLabel.text = info[@"stepText"] ?: @"";
    self.subLabel.text = info[@"subText"] ?: @"";
    self.bar.hidden = !hasLive;
    self.bar.progress = [info[@"progress"] floatValue];
    NSArray<NSDictionary *> *main = info[@"rows"] ?: @[];
    NSArray<NSDictionary *> *out = info[@"outRows"] ?: @[];
    NSArray<NSDictionary *> *energy = info[@"energy"] ?: @[];
    NSString *sig = [NSString stringWithFormat:@"%@|%@|%@|%d", main, out, energy, self.outOpen6943];
    if (![sig isEqualToString:(self.sig6943 ?: @"")]) {
        self.sig6943 = sig;
        afLiveFillPills6943(self.pillStack, main);
        afLiveFillPills6943(self.outStack, out);
        afLiveFillPills6943(self.energyStack, energy);
        [self.outToggle setTitle:[NSString stringWithFormat:@"%@不涉及 / 关闭（%lu 项）", self.outOpen6943 ? @"▾ " : @"▸ ", (unsigned long)out.count] forState:UIControlStateNormal];
        self.outToggle.hidden = (out.count == 0);
        self.outToggle.enabled = (out.count > 0);
        self.outStack.hidden = !(self.outOpen6943 && out.count > 0);
    }
    self.orderLabel.text = info[@"orderText"] ?: @"-";
}
@end

// ======================================================================
// v6.9.45: 数据总览（每日能量归档展示：最近 7 天 / 最近 30 天柱图 + 红色平滑曲线）
//   数据来源：AntForestManager afEnergyOverviewData6945Range30:（本地 NSUserDefaults 归档，
//   按 UID 隔离、最多 31 天、今天在最右）。纯展示，不发包、不写任何调度/判据状态；
//   只有「最近 7 天 / 最近 30 天」分段选择存 NSUserDefaults 偏好。
// ======================================================================
@interface AFEnergyChartView6945 : UIView
@property (nonatomic, copy) NSArray<NSDictionary<NSString *, id> *> *buckets;
@end

@implementation AFEnergyChartView6945
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}
- (void)setBuckets:(NSArray<NSDictionary<NSString *, id> *> *)buckets {
    _buckets = [buckets copy];
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    NSArray<NSDictionary<NSString *, id> *> *b = self.buckets ?: @[];
    if (!b.count) return;
    CGFloat W = rect.size.width, H = rect.size.height;
    if (W < 40 || H < 40) return;
    CGFloat topPad = 26.0, bottomPad = 20.0, sidePad = 10.0;
    CGFloat baseY = H - bottomPad;
    CGFloat chartH = MAX(1.0, baseY - topPad);
    NSInteger maxV = 1;
    for (NSDictionary *d in b) {
        NSInteger v = [d[@"value"] integerValue];
        if (v > maxV) maxV = v;
    }
    NSUInteger n = b.count;
    CGFloat slot = (W - sidePad * 2.0) / (CGFloat)n;
    CGFloat barW = MIN(30.0, MAX(8.0, slot * 0.46));

    // 基线
    UIBezierPath *base = [UIBezierPath bezierPath];
    [base moveToPoint:CGPointMake(sidePad, baseY)];
    [base addLineToPoint:CGPointMake(W - sidePad, baseY)];
    base.lineWidth = 1.0;
    [[UIColor colorWithRed:0.47 green:0.69 blue:0.80 alpha:0.30] setStroke];
    [base stroke];

    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    NSDictionary *valOn = @{NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:9 weight:UIFontWeightBold],
                            NSForegroundColorAttributeName: [UIColor colorWithRed:0.11 green:0.42 blue:0.29 alpha:1.0],
                            NSParagraphStyleAttributeName: ps};
    NSDictionary *valOff = @{NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:9 weight:UIFontWeightRegular],
                             NSForegroundColorAttributeName: [UIColor colorWithRed:0.62 green:0.70 blue:0.76 alpha:1.0],
                             NSParagraphStyleAttributeName: ps};
    NSDictionary *labNor = @{NSFontAttributeName: [UIFont systemFontOfSize:9 weight:UIFontWeightRegular],
                             NSForegroundColorAttributeName: [UIColor colorWithRed:0.54 green:0.65 blue:0.72 alpha:1.0],
                             NSParagraphStyleAttributeName: ps};
    NSDictionary *labToday = @{NSFontAttributeName: [UIFont systemFontOfSize:9 weight:UIFontWeightBold],
                               NSForegroundColorAttributeName: [UIColor colorWithRed:0.90 green:0.24 blue:0.24 alpha:1.0],
                               NSParagraphStyleAttributeName: ps};

    NSMutableArray<NSValue *> *pts = [NSMutableArray array];
    for (NSUInteger i = 0; i < n; i++) {
        NSDictionary *d = b[i];
        NSInteger val = [d[@"value"] integerValue];
        BOOL isToday = [d[@"isToday"] boolValue];
        CGFloat cx = sidePad + slot * (i + 0.5);
        CGFloat barH = val > 0 ? MAX(3.0, chartH * (CGFloat)val / (CGFloat)maxV) : 2.0;
        CGRect barRect = CGRectMake(cx - barW / 2.0, baseY - barH, barW, barH);
        UIBezierPath *bp = [UIBezierPath bezierPathWithRoundedRect:barRect
                                                  byRoundingCorners:UIRectCornerTopLeft | UIRectCornerTopRight
                                                        cornerRadii:CGSizeMake(3.0, 3.0)];
        UIColor *barColor = val > 0
            ? [UIColor colorWithRed:0.24 green:0.70 blue:0.44 alpha:(isToday ? 0.98 : 0.82)]
            : [UIColor colorWithRed:0.24 green:0.70 blue:0.44 alpha:0.22];
        [barColor setFill];
        [bp fill];
        NSString *valText = [NSString stringWithFormat:@"%ld", (long)val];
        [valText drawInRect:CGRectMake(cx - slot / 2.0, baseY - barH - 15.0, slot, 12.0)
             withAttributes:(val > 0 ? valOn : valOff)];
        NSString *labText = [d[@"label"] isKindOfClass:NSString.class] ? d[@"label"] : @"";
        [labText drawInRect:CGRectMake(cx - slot / 2.0, baseY + 4.0, slot, 12.0)
             withAttributes:(isToday ? labToday : labNor)];
        CGFloat py = (val > 0) ? (baseY - barH) : baseY;
        [pts addObject:[NSValue valueWithCGPoint:CGPointMake(cx, py)]];
    }

    // 红色平滑曲线（与柱顶同一归一化高度，0 值落基线上）
    if (pts.count >= 2) {
        UIBezierPath *line = [UIBezierPath bezierPath];
        [line moveToPoint:[pts[0] CGPointValue]];
        for (NSUInteger i = 1; i < pts.count; i++) {
            CGPoint a = [pts[i - 1] CGPointValue];
            CGPoint c = [pts[i] CGPointValue];
            CGFloat mx = (a.x + c.x) / 2.0;
            [line addCurveToPoint:c controlPoint1:CGPointMake(mx, a.y) controlPoint2:CGPointMake(mx, c.y)];
        }
        line.lineWidth = 1.8;
        line.lineCapStyle = kCGLineCapRound;
        line.lineJoinStyle = kCGLineJoinRound;
        [[UIColor colorWithRed:0.90 green:0.24 blue:0.24 alpha:0.92] setStroke];
        [line stroke];
        for (NSValue *pv in pts) {
            CGPoint p = [pv CGPointValue];
            UIBezierPath *dot = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(p.x - 2.2, p.y - 2.2, 4.4, 4.4)];
            [[UIColor colorWithRed:0.90 green:0.24 blue:0.24 alpha:1.0] setFill];
            [dot fill];
        }
    }
}
@end

@interface AFEnergyOverviewPanel6945 : UIViewController
@property (nonatomic, assign) BOOL range30;
@property (nonatomic, strong) UIButton *btn7;
@property (nonatomic, strong) UIButton *btn30;
@property (nonatomic, strong) UILabel *rangeTitleLabel;
@property (nonatomic, strong) UILabel *rangeValueLabel;
@property (nonatomic, strong) UILabel *totalValueLabel;
@property (nonatomic, strong) UILabel *subLineLabel;
@property (nonatomic, strong) AFEnergyChartView6945 *chart;
@end

@implementation AFEnergyOverviewPanel6945
- (void)viewDidLoad {
    [super viewDidLoad];
    afThemeApply(self);
    self.title = @"数据总览";
    self.range30 = [[NSUserDefaults standardUserDefaults] boolForKey:@"afEnergyOverviewRange30V1"];

    UIScrollView *sv = [[UIScrollView alloc] init];
    sv.translatesAutoresizingMaskIntoConstraints = NO;
    sv.alwaysBounceVertical = YES;
    [self.view addSubview:sv];
    UIStackView *root = [[UIStackView alloc] init];
    root.axis = UILayoutConstraintAxisVertical;
    root.spacing = 12;
    root.translatesAutoresizingMaskIntoConstraints = NO;
    [sv addSubview:root];
    [NSLayoutConstraint activateConstraints:@[
        [sv.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [sv.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [sv.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [sv.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [root.topAnchor constraintEqualToAnchor:sv.contentLayoutGuide.topAnchor constant:14],
        [root.leadingAnchor constraintEqualToAnchor:sv.contentLayoutGuide.leadingAnchor constant:16],
        [root.trailingAnchor constraintEqualToAnchor:sv.contentLayoutGuide.trailingAnchor constant:-16],
        [root.bottomAnchor constraintEqualToAnchor:sv.contentLayoutGuide.bottomAnchor constant:-24],
        [root.widthAnchor constraintEqualToAnchor:sv.frameLayoutGuide.widthAnchor constant:-32],
    ]];

    // 1. 分段：最近 7 天 / 最近 30 天
    UIStackView *seg = [[UIStackView alloc] init];
    seg.axis = UILayoutConstraintAxisHorizontal;
    seg.distribution = UIStackViewDistributionFillEqually;
    seg.spacing = 2;
    seg.backgroundColor = [UIColor colorWithRed:0.83 green:0.91 blue:0.95 alpha:0.75];
    seg.layer.cornerRadius = 11;
    seg.clipsToBounds = YES;
    seg.translatesAutoresizingMaskIntoConstraints = NO;
    self.btn7 = [self afEnergySegButton6945:@"最近 7 天" tag:7];
    self.btn30 = [self afEnergySegButton6945:@"最近 30 天" tag:30];
    [seg addArrangedSubview:self.btn7];
    [seg addArrangedSubview:self.btn30];
    [root addArrangedSubview:seg];
    [seg.heightAnchor constraintEqualToConstant:34].active = YES;

    // 2. 两列大数字：区间收获 / 累计收获
    UIView *numCard = [[UIView alloc] init];
    afGlassCard(numCard, 20);
    numCard.translatesAutoresizingMaskIntoConstraints = NO;
    [root addArrangedSubview:numCard];

    self.rangeTitleLabel = [self afEnergyLabel6945:12 weight:UIFontWeightMedium color:[UIColor colorWithRed:0.44 green:0.58 blue:0.66 alpha:1.0]];
    self.rangeTitleLabel.textAlignment = NSTextAlignmentCenter;
    self.rangeTitleLabel.text = @"🍃 近 7 天收获";
    self.rangeValueLabel = [self afEnergyLabel6945:25 weight:UIFontWeightBold color:[UIColor colorWithRed:0.11 green:0.42 blue:0.29 alpha:1.0]];
    self.rangeValueLabel.font = [UIFont monospacedDigitSystemFontOfSize:25 weight:UIFontWeightBold];
    self.rangeValueLabel.textAlignment = NSTextAlignmentCenter;
    self.rangeValueLabel.adjustsFontSizeToFitWidth = YES;
    self.rangeValueLabel.minimumScaleFactor = 0.6;
    self.rangeValueLabel.text = @"-";
    UILabel *totalTitleLabel = [self afEnergyLabel6945:12 weight:UIFontWeightMedium color:[UIColor colorWithRed:0.44 green:0.58 blue:0.66 alpha:1.0]];
    totalTitleLabel.textAlignment = NSTextAlignmentCenter;
    totalTitleLabel.text = @"📈 累计收获";
    self.totalValueLabel = [self afEnergyLabel6945:25 weight:UIFontWeightBold color:[UIColor colorWithRed:0.16 green:0.45 blue:0.72 alpha:1.0]];
    self.totalValueLabel.font = [UIFont monospacedDigitSystemFontOfSize:25 weight:UIFontWeightBold];
    self.totalValueLabel.textAlignment = NSTextAlignmentCenter;
    self.totalValueLabel.adjustsFontSizeToFitWidth = YES;
    self.totalValueLabel.minimumScaleFactor = 0.6;
    self.totalValueLabel.text = @"-";
    UIStackView *col1 = [[UIStackView alloc] initWithArrangedSubviews:@[self.rangeTitleLabel, self.rangeValueLabel]];
    col1.axis = UILayoutConstraintAxisVertical;
    col1.alignment = UIStackViewAlignmentCenter;
    col1.spacing = 4;
    UIStackView *col2 = [[UIStackView alloc] initWithArrangedSubviews:@[totalTitleLabel, self.totalValueLabel]];
    col2.axis = UILayoutConstraintAxisVertical;
    col2.alignment = UIStackViewAlignmentCenter;
    col2.spacing = 4;
    UIView *divider = [[UIView alloc] init];
    divider.backgroundColor = [UIColor colorWithRed:0.47 green:0.69 blue:0.80 alpha:0.28];
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    [divider.widthAnchor constraintEqualToConstant:1].active = YES;
    [divider.heightAnchor constraintEqualToConstant:38].active = YES;
    UIStackView *cols = [[UIStackView alloc] initWithArrangedSubviews:@[col1, divider, col2]];
    cols.axis = UILayoutConstraintAxisHorizontal;
    cols.distribution = UIStackViewDistributionFillEqually;
    cols.alignment = UIStackViewAlignmentCenter;
    cols.translatesAutoresizingMaskIntoConstraints = NO;
    [numCard addSubview:cols];
    [NSLayoutConstraint activateConstraints:@[
        [cols.topAnchor constraintEqualToAnchor:numCard.topAnchor constant:14],
        [cols.leadingAnchor constraintEqualToAnchor:numCard.leadingAnchor constant:8],
        [cols.trailingAnchor constraintEqualToAnchor:numCard.trailingAnchor constant:-8],
        [cols.bottomAnchor constraintEqualToAnchor:numCard.bottomAnchor constant:-12],
    ]];
    self.subLineLabel = [self afEnergyLabel6945:11.5 weight:UIFontWeightRegular color:[UIColor colorWithRed:0.44 green:0.58 blue:0.66 alpha:1.0]];
    self.subLineLabel.textAlignment = NSTextAlignmentCenter;
    self.subLineLabel.text = @"-";
    [root addArrangedSubview:self.subLineLabel];

    // 3. 柱图 + 红色平滑曲线
    UIView *chartCard = [[UIView alloc] init];
    afGlassCard(chartCard, 20);
    chartCard.translatesAutoresizingMaskIntoConstraints = NO;
    [root addArrangedSubview:chartCard];
    UILabel *chartTitle = [self afEnergyLabel6945:12 weight:UIFontWeightBold color:[UIColor colorWithWhite:0.55 alpha:1.0]];
    chartTitle.text = @"每日获取能量走势（今天在最右）";
    chartTitle.translatesAutoresizingMaskIntoConstraints = NO;
    [chartCard addSubview:chartTitle];
    self.chart = [[AFEnergyChartView6945 alloc] init];
    self.chart.translatesAutoresizingMaskIntoConstraints = NO;
    [chartCard addSubview:self.chart];
    [NSLayoutConstraint activateConstraints:@[
        [chartTitle.topAnchor constraintEqualToAnchor:chartCard.topAnchor constant:12],
        [chartTitle.leadingAnchor constraintEqualToAnchor:chartCard.leadingAnchor constant:12],
        [chartTitle.trailingAnchor constraintEqualToAnchor:chartCard.trailingAnchor constant:-12],
        [self.chart.topAnchor constraintEqualToAnchor:chartTitle.bottomAnchor constant:2],
        [self.chart.leadingAnchor constraintEqualToAnchor:chartCard.leadingAnchor constant:6],
        [self.chart.trailingAnchor constraintEqualToAnchor:chartCard.trailingAnchor constant:-6],
        [self.chart.bottomAnchor constraintEqualToAnchor:chartCard.bottomAnchor constant:-10],
        [self.chart.heightAnchor constraintEqualToConstant:200],
    ]];

    // 4. 说明与图例
    UILabel *note = [self afEnergyLabel6945:11 weight:UIFontWeightRegular color:[UIColor colorWithWhite:0.50 alpha:1.0]];
    note.numberOfLines = 0;
    note.text = @"图例：绿柱 = 每根代表当天（30 天模式为每 5 天并 1 根，柱底标该桶起始日）获取的绿色能量，柱顶为真实克数；红线 = 同一归一化比例的走势；今天那根日期标红。\n口径：每天「今日获取能量」的收盘值按账号隔离写入本机归档，最多保留 31 天。升级本版之前的日期按 0 计，不补造历史；累计为历史累计值。\n分段切换与查看只读本地归档，不发包、不改任何任务判据与调度。";
    [root addArrangedSubview:note];
}
- (UILabel *)afEnergyLabel6945:(CGFloat)size weight:(UIFontWeight)weight color:(UIColor *)color {
    UILabel *l = [[UILabel alloc] init];
    l.font = [UIFont systemFontOfSize:size weight:weight];
    l.textColor = color;
    l.numberOfLines = 0;
    return l;
}
- (UIButton *)afEnergySegButton6945:(NSString *)title tag:(NSInteger)tag {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.tag = tag;
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    b.layer.cornerRadius = 9;
    b.clipsToBounds = YES;
    [b addTarget:self action:@selector(afEnergyRangeTapped6945:) forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refresh6945];
}
- (void)afEnergyRangeTapped6945:(UIButton *)sender {
    BOOL r30 = (sender.tag == 30);
    if (r30 == self.range30) return;
    self.range30 = r30;
    [[NSUserDefaults standardUserDefaults] setBool:r30 forKey:@"afEnergyOverviewRange30V1"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self refresh6945];
}
- (void)afEnergyRefreshSeg6945 {
    [self afEnergyTintSeg6945:self.btn7 on:!self.range30];
    [self afEnergyTintSeg6945:self.btn30 on:self.range30];
}
- (void)afEnergyTintSeg6945:(UIButton *)b on:(BOOL)on {
    if (!b) return;
    b.backgroundColor = on ? [UIColor colorWithWhite:1.0 alpha:0.95] : [UIColor clearColor];
    [b setTitleColor:(on ? [UIColor colorWithRed:0.11 green:0.48 blue:0.30 alpha:1.0]
                         : [UIColor colorWithRed:0.36 green:0.50 blue:0.60 alpha:1.0])
            forState:UIControlStateNormal];
}
- (void)refresh6945 {
    AntForestManager *m = [AntForestManager sharedInstance];
    [m afEnergyArchiveRecordToday6945]; // 打开/切换时把当天最新值回写归档（纯本地）
    NSDictionary<NSString *, id> *data = [m afEnergyOverviewData6945Range30:self.range30];
    self.rangeTitleLabel.text = self.range30 ? @"🍃 近 30 天收获" : @"🍃 近 7 天收获";
    self.rangeValueLabel.text = [NSString stringWithFormat:@"%ld g", (long)[data[@"sum"] integerValue]];
    NSInteger total = [data[@"total"] integerValue];
    self.totalValueLabel.text = total >= 1000
        ? [NSString stringWithFormat:@"%.2f kg", total / 1000.0]
        : [NSString stringWithFormat:@"%ld g", (long)total];
    self.subLineLabel.text = [NSString stringWithFormat:@"今日 %ld g · 区间日均 %ld g · 本地已记录 %ld 天",
                              (long)[data[@"today"] integerValue], (long)[data[@"avg"] integerValue],
                              (long)[data[@"recordedDays"] integerValue]];
    id buckets = data[@"buckets"];
    self.chart.buckets = [buckets isKindOfClass:NSArray.class] ? buckets : @[];
    [self afEnergyRefreshSeg6945];
}
- (void)closeModal6945 {
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end

// ======================================================================
// v6.9.43: 诊断包（全量运行日志）面板：查看 / 导出 / 清除
//   存储与 NSLog 捕获入口在 AntForestManager.m（extern 见文件头）
// ======================================================================
@interface AFDiagnosticPackPanel6943 : UIViewController
@property (nonatomic, strong) UITextView *packView;
@end
@implementation AFDiagnosticPackPanel6943
- (void)viewDidLoad {
    [super viewDidLoad];
    afThemeApply(self);
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"返回" style:UIBarButtonItemStylePlain target:self action:@selector(close6943)];
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithTitle:@"导出" style:UIBarButtonItemStylePlain target:self action:@selector(export6943)],
        [[UIBarButtonItem alloc] initWithTitle:@"清空" style:UIBarButtonItemStylePlain target:self action:@selector(clear6943)],
    ];
    UITextView *tv = [[UITextView alloc] init];
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    tv.editable = NO;
    tv.selectable = YES;
    tv.alwaysBounceVertical = YES;
    tv.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightRegular];
    tv.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.55];
    tv.layer.cornerRadius = 12;
    tv.textColor = afInkColor();
    tv.textContainerInset = UIEdgeInsetsMake(10, 10, 10, 10);
    [self.view addSubview:tv];
    self.packView = tv;
    [NSLayoutConstraint activateConstraints:@[
        [tv.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8],
        [tv.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [tv.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [tv.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-12],
    ]];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reload6943];
}
- (void)reload6943 {
    NSArray<NSString *> *lines = afDiagPackRead6943();
    self.title = [NSString stringWithFormat:@"诊断包（%lu 条）", (unsigned long)lines.count];
    self.packView.text = lines.count ? [lines componentsJoinedByString:@"\n"] : @"诊断包暂无日志\n（插件运行日志、诊断 · 探针日志与所有 NSLog 会记录在这里，跨重启保留，上限 4000 条）";
    if (lines.count) {
        [self.packView scrollRangeToVisible:NSMakeRange(self.packView.text.length - 1, 1)];
    }
}
- (void)close6943 {
    [self.navigationController popViewControllerAnimated:YES];
}
- (void)export6943 {
    NSArray<NSString *> *lines = afDiagPackRead6943();
    NSMutableString *out = [NSMutableString stringWithFormat:@"AntForestPort 诊断包（%@）\n导出时间：%@\n日志条目：%lu\n\n",
                            AF_VERSION_TAG, getCurrentDateTimeString(), (unsigned long)lines.count];
    [out appendString:lines.count ? [lines componentsJoinedByString:@"\n"] : @"诊断包暂无日志"];
    if (sRPCCaptureRecords.count) {
        [out appendFormat:@"\n\n========================================\n抓包记录（共 %lu 条）\n========================================\n", (unsigned long)sRPCCaptureRecords.count];
        for (NSDictionary *record in sRPCCaptureRecords.reverseObjectEnumerator) {
            [out appendFormat:@"\n%@ %@ %@ %@", record[@"time"], record[@"dir"], record[@"op"], record[@"payload"]];
        }
    }
    NSString *stamp = [[getCurrentDateTimeString() stringByReplacingOccurrencesOfString:@":" withString:@"-"] stringByReplacingOccurrencesOfString:@" " withString:@"_"];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"AntForestPort-诊断包-%@.txt", stamp]];
    BOOL ok = [out writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    if (!ok) { afShowToast(@"导出文件写入失败"); return; }
    UIActivityViewController *vc = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
    if (vc.popoverPresentationController) vc.popoverPresentationController.sourceView = self.view;
    [self presentViewController:vc animated:YES completion:nil];
}
- (void)clear6943 {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"清空诊断包" message:@"仅清空全量运行日志（含诊断/NSLog），不影响常规收取日志、统计与任何配置。" preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        afDiagPackClear6943();
        [self reload6943];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
@end

// ======================================================================
// v6.9.46: 会员领取日志面板（本地持久化，按账号隔离，最多 120 条）
// ======================================================================
@interface AFMemberClaimLogPanel6946 : UIViewController
@property (nonatomic, strong) UITextView *logView;
@end
@implementation AFMemberClaimLogPanel6946
- (void)viewDidLoad {
    [super viewDidLoad];
    afThemeApply(self);
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"返回" style:UIBarButtonItemStylePlain target:self action:@selector(close6946)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"清空" style:UIBarButtonItemStylePlain target:self action:@selector(clear6946)];
    UITextView *tv = [[UITextView alloc] init];
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    tv.editable = NO;
    tv.selectable = YES;
    tv.alwaysBounceVertical = YES;
    tv.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    tv.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.55];
    tv.layer.cornerRadius = 12;
    tv.textColor = afInkColor();
    tv.textContainerInset = UIEdgeInsetsMake(10, 10, 10, 10);
    [self.view addSubview:tv];
    self.logView = tv;
    [NSLayoutConstraint activateConstraints:@[
        [tv.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8],
        [tv.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [tv.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [tv.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-12],
    ]];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reload6946];
}
- (void)reload6946 {
    NSArray<NSString *> *lines = afMemberClaimLogRead6946();
    self.title = [NSString stringWithFormat:@"会员领取日志（%lu 条）", (unsigned long)lines.count];
    self.logView.text = lines.count ? [lines componentsJoinedByString:@"\n"] : @"暂无会员领取记录\n（会员签到、会员积分领取、芝麻粒一键收取、福利金签到/任务每次执行结果会记在这里；最多 120 条，按账号隔离，重启保留）";
}
- (void)close6946 { [self.navigationController popViewControllerAnimated:YES]; }
- (void)clear6946 {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"清空会员领取日志" message:@"仅清空本账号的会员领取日志记录，不影响每日去重标记、开关与统计。" preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        afMemberClaimLogClear6946();
        [self reload6946];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
@end

@implementation AntForestSettingsPanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"功能设置";
    afThemeApply(self);
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"返回" style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"更新日志" style:UIBarButtonItemStylePlain target:self action:@selector(showChangelog)];
    
    UIScrollView *scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scrollView.alwaysBounceVertical = YES;
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scrollView];
    self.settingsScrollView = scrollView;
    
    UIView *contentView = [[UIView alloc] init];
    contentView.translatesAutoresizingMaskIntoConstraints = NO;
    [scrollView addSubview:contentView];
    self.settingsContentView = contentView;
    self.settingsCards = [NSMutableArray array]; // v6.5.38: 拖拽排序卡片数组
    
    UIView *quietTipCard = [[UIView alloc] init];
    afGlassCard(quietTipCard, 20);
    quietTipCard.backgroundColor = afAlpha(afAccentGreen(), 0.13);
    quietTipCard.translatesAutoresizingMaskIntoConstraints = NO;
    quietTipCard.accessibilityIdentifier = @"tip";
    quietTipCard.userInteractionEnabled = YES;
    UITapGestureRecognizer *tipTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTopTipTapped)];
    [quietTipCard addGestureRecognizer:tipTap];
    self.tipCardView = quietTipCard;
    UIImageView *quietIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"clock.fill"]];
    quietIcon.tintColor = afDeepTeal();
    quietIcon.tag = 1009;
    quietIcon.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *quietLabel = [[UILabel alloc] init];
    quietLabel.text = [NSString stringWithFormat:@"能量优先静默期（共三段可开关）：每日 %@ 暂停任务域，优先收取能量；其余时段按设定时刻自动执行。点击卡片查看使用说明。", [AntForestManager.sharedInstance quietWindowsDescription]];
    quietLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    quietLabel.textColor = afInkColor();
    quietLabel.numberOfLines = 0;
    quietLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.quietTipLabel = quietLabel;
    [quietTipCard addSubview:quietIcon];
    [quietTipCard addSubview:quietLabel];
    [NSLayoutConstraint activateConstraints:@[
        [quietIcon.leadingAnchor constraintEqualToAnchor:quietTipCard.leadingAnchor constant:14],
        [quietIcon.centerYAnchor constraintEqualToAnchor:quietTipCard.centerYAnchor],
        [quietIcon.widthAnchor constraintEqualToConstant:18],
        [quietIcon.heightAnchor constraintEqualToConstant:18],
        [quietLabel.topAnchor constraintEqualToAnchor:quietTipCard.topAnchor constant:10],
        [quietLabel.bottomAnchor constraintEqualToAnchor:quietTipCard.bottomAnchor constant:-10],
        [quietLabel.leadingAnchor constraintEqualToAnchor:quietIcon.trailingAnchor constant:10],
        [quietLabel.trailingAnchor constraintEqualToAnchor:quietTipCard.trailingAnchor constant:-14],
    ]];
    
    NSString *quietBtnDetail = [NSString stringWithFormat:@"当前 %@；点击自定义三段起止时刻与开关，留空即停用", [AntForestManager.sharedInstance quietWindowsDescription]];
    UIButton *quietWindow = [self settingsButtonWithTitle:@"能量优先静默期（可自定义）" detail:quietBtnDetail icon:@"clock.fill" action:@selector(showQuietWindows)];
    self.quietWindowButton = quietWindow;

    NSString *loveTreeDetail = [NSString stringWithFormat:@"每日自动攒一次能量 · 当前「%@」；攒完自动领奖；未开通的账号自动过滤", [AntForestManager.sharedInstance loveTreeStatusDescription]];
    UIButton *loveTree = [self settingsButtonWithTitle:@"真爱树攒能量（每日一次）" detail:loveTreeDetail icon:@"heart.fill" action:@selector(showLoveTreeOptions) showChevron:NO];
    self.loveTreeButton = loveTree;
    UISwitch *loveTreeSwitch = [[UISwitch alloc] init]; loveTreeSwitch.on = AntForestManager.sharedInstance.enableLoveTreeDonate; afFixSwitchAutoLayoutSize(loveTreeSwitch); [loveTreeSwitch addTarget:self action:@selector(toggleLoveTreeDonate:) forControlEvents:UIControlEventValueChanged]; [loveTree addSubview:loveTreeSwitch];

    UIView *speedCard = [[UIView alloc] init];
    afGlassCard(speedCard, 20);
    speedCard.translatesAutoresizingMaskIntoConstraints = NO;
    speedCard.accessibilityIdentifier = @"speed";
    UIImageView *speedIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"speedometer"]];
    speedIcon.tintColor = afDeepTeal();
    speedIcon.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *speedTitle = [[UILabel alloc] init];
    speedTitle.text = @"收取节奏档位";
    speedTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    speedTitle.textColor = afInkColor();
    speedTitle.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *speedDetail = [[UILabel alloc] init];
    NSInteger curSpeedMode = AntForestManager.sharedInstance.collectSpeedMode;
    if (curSpeedMode < 0 || curSpeedMode > 2) curSpeedMode = 0;
    speedDetail.text = (curSpeedMode == 2)
        ? @"极快速度抢收，容易触发蚂蚁森林封控（自担风险）"
        : ((curSpeedMode == 1)
            ? @"速度稍快一些，收能量更省时"
            : @"慢速模拟真人，更不容易被限制（推荐）");
    speedDetail.font = [UIFont systemFontOfSize:11];
    speedDetail.textColor = (curSpeedMode == 2) ? UIColor.systemOrangeColor : afMutedColor();
    speedDetail.numberOfLines = 2;
    speedDetail.adjustsFontSizeToFitWidth = YES;
    speedDetail.minimumScaleFactor = 0.75;
    speedDetail.translatesAutoresizingMaskIntoConstraints = NO;
    self.speedModeDetailLabel = speedDetail;
    UISegmentedControl *speedControl = [[UISegmentedControl alloc] initWithItems:@[@"安全", @"均衡", @"极速"]];
    speedControl.selectedSegmentIndex = curSpeedMode;
    afStyleSegmented(speedControl);
    [speedControl addTarget:self action:@selector(changeCollectSpeedMode:) forControlEvents:UIControlEventValueChanged];
    speedControl.translatesAutoresizingMaskIntoConstraints = NO;
    [speedCard addSubview:speedIcon];
    [speedCard addSubview:speedTitle];
    [speedCard addSubview:speedDetail];
    [speedCard addSubview:speedControl];
    [NSLayoutConstraint activateConstraints:@[
        [speedIcon.leadingAnchor constraintEqualToAnchor:speedCard.leadingAnchor constant:18],
        [speedIcon.centerYAnchor constraintEqualToAnchor:speedCard.centerYAnchor],
        [speedIcon.widthAnchor constraintEqualToConstant:22],
        [speedIcon.heightAnchor constraintEqualToConstant:22],
        [speedControl.trailingAnchor constraintEqualToAnchor:speedCard.trailingAnchor constant:-14],
        [speedControl.centerYAnchor constraintEqualToAnchor:speedCard.centerYAnchor],
        [speedControl.widthAnchor constraintEqualToConstant:136],
        [speedTitle.topAnchor constraintEqualToAnchor:speedCard.topAnchor constant:12],
        [speedTitle.leadingAnchor constraintEqualToAnchor:speedIcon.trailingAnchor constant:12],
        [speedTitle.trailingAnchor constraintLessThanOrEqualToAnchor:speedControl.leadingAnchor constant:-10],
        [speedDetail.topAnchor constraintEqualToAnchor:speedTitle.bottomAnchor constant:3],
        [speedDetail.leadingAnchor constraintEqualToAnchor:speedTitle.leadingAnchor],
        [speedDetail.trailingAnchor constraintLessThanOrEqualToAnchor:speedControl.leadingAnchor constant:-10],
    ]];
    
    UIButton *riskCooldown = [self settingsButtonWithTitle:@"风控保护冷却" detail:[AntForestManager.sharedInstance forestRiskCooldownStatusText] icon:@"checkmark.shield.fill" action:@selector(handleRiskCooldownTap)];
    self.riskCooldownButton = riskCooldown;
    [self updateRiskCooldownButtonAppearance];
    
    UIButton *schedule = [self settingsButtonWithTitle:@"定时收取设置" detail:@"管理每日固定收取时刻" icon:@"calendar" action:@selector(showSchedule)];
    UIButton *step = [self settingsButtonWithTitle:@"步数模拟设置" detail:@"独立配置支付宝可见步数" icon:@"figure.walk" action:@selector(showStepSimulator)];
    UIButton *water = [self settingsButtonWithTitle:@"好友浇水设置" detail:@"选择好友、克数与定时任务" icon:@"drop.fill" action:@selector(showWater)];
    NSUInteger rainGrantCount = AntForestManager.sharedInstance.energyRainGrantFriends.count;
    NSString *rainGrantDetail = [NSString stringWithFormat:@"已选 %lu 位好友；森林首页后台满分收能量雨，仅向已选好友赠送以获第 2 场（未选不送）", (unsigned long)rainGrantCount];
    UIButton *rainGrant = [self settingsButtonWithTitle:@"能量雨赠送好友" detail:rainGrantDetail icon:@"cloud.rain.fill" action:@selector(showRainGrant)];
    self.rainGrantButton = rainGrant;
    UIButton *blacklist = [self settingsButtonWithTitle:@"好友黑名单" detail:@"勾选的好友不收取能量、不浇水" icon:@"hand.raised.fill" action:@selector(showFriendBlacklist)];
    UIButton *reviveSettingsRow = [self settingsButtonWithTitle:@"自动复活设置" detail:[self reviveSettingsDetailText] icon:@"heart.text.square.fill" action:@selector(showReviveSettings)];
    self.reviveSettingsRowButton = reviveSettingsRow;
    UIButton *earn = [self settingsButtonWithTitle:@"赚能量（打地鼠玩法）" detail:@"森林首页后台自动 6 秒拼手速打地鼠（兼容模式），进活动页时继续辅助点击" icon:@"hand.tap.fill" action:nil];
    UISwitch *earnSwitch = [[UISwitch alloc] init]; earnSwitch.on = AntForestManager.sharedInstance.enableAutoEarn; afFixSwitchAutoLayoutSize(earnSwitch); [earnSwitch addTarget:self action:@selector(toggleAutoEarn:) forControlEvents:UIControlEventValueChanged]; [earn addSubview:earnSwitch];
    UIButton *ocean = [self settingsButtonWithTitle:@"神奇海洋（清理与迎回）" detail:@"森林首页后台自动清理自己与好友海域、收集拼图并欢迎伙伴回家" icon:@"sparkles" action:nil];
    UISwitch *oceanSwitch = [[UISwitch alloc] init]; oceanSwitch.on = AntForestManager.sharedInstance.enableCleanOcean; afFixSwitchAutoLayoutSize(oceanSwitch); [oceanSwitch addTarget:self action:@selector(toggleCleanOcean:) forControlEvents:UIControlEventValueChanged]; [ocean addSubview:oceanSwitch];
    UIButton *oceanTasks = [self settingsButtonWithTitle:@"神奇海洋（任务与答题）" detail:@"森林首页后台自动完成海洋日常任务、每日答题与拼图领奖" icon:@"sparkles.rectangle.stack.fill" action:nil];
    UISwitch *oceanTasksSwitch = [[UISwitch alloc] init]; oceanTasksSwitch.on = AntForestManager.sharedInstance.enableAutoOceanTasks; afFixSwitchAutoLayoutSize(oceanTasksSwitch); [oceanTasksSwitch addTarget:self action:@selector(toggleAutoOceanTasks:) forControlEvents:UIControlEventValueChanged]; [oceanTasks addSubview:oceanTasksSwitch];
    NSString *currentRewardStartTime = AntForestManager.sharedInstance.rewardTaskStartTime ?: @"07:00";
    NSString *rewardDetail = [NSString stringWithFormat:@"每日 %@ 开启（点击改时刻）；森林首页后台自动签到、领奖励/阶梯奖与森林寻宝任务/开宝箱", currentRewardStartTime];
    UIButton *reward = [self settingsButtonWithTitle:@"领奖励 & 森林寻宝" detail:rewardDetail icon:@"gift.fill" action:@selector(showRewardTimePicker)];
    self.rewardButton = reward;
    UISwitch *rewardSwitch = [[UISwitch alloc] init]; rewardSwitch.on = AntForestManager.sharedInstance.enableAutoRewardTasks; afFixSwitchAutoLayoutSize(rewardSwitch); [rewardSwitch addTarget:self action:@selector(toggleAutoRewardTasks:) forControlEvents:UIControlEventValueChanged]; [reward addSubview:rewardSwitch];
    // v6.9.46: 绿洲乐园从领奖励拆出独立开关（默认继承旧领奖励开关值一次，行为不突变）
    UIButton *leyuanTasks = [self settingsButtonWithTitle:@"绿洲乐园（限时福利/宝箱）" detail:@"独立开关：绿洲乐园日常任务、限时福利任务与游戏宝箱（不再随领奖励开关开关）" icon:@"tree.fill" action:nil];
    UISwitch *leyuanSwitch = [[UISwitch alloc] init]; leyuanSwitch.on = AntForestManager.sharedInstance.enableAutoLeyuanTasks; afFixSwitchAutoLayoutSize(leyuanSwitch); [leyuanSwitch addTarget:self action:@selector(toggleAutoLeyuanTasks:) forControlEvents:UIControlEventValueChanged]; [leyuanTasks addSubview:leyuanSwitch];
    
    UIButton *aiFish = [self settingsButtonWithTitle:@"AI摸鱼（任务与自动摸鱼）" detail:@"森林首页后台自动完成摸鱼任务、连摸领能量、救鱼与心动小鱼点赞赚能量" icon:@"fish.fill" action:nil];
    UISwitch *aiFishSwitch = [[UISwitch alloc] init]; aiFishSwitch.on = AntForestManager.sharedInstance.enableAutoAIFish; afFixSwitchAutoLayoutSize(aiFishSwitch); [aiFishSwitch addTarget:self action:@selector(toggleAutoAIFish:) forControlEvents:UIControlEventValueChanged]; [aiFish addSubview:aiFishSwitch];
    
    UIButton *dodoTasks = [self settingsButtonWithTitle:@"神奇物种（任务与抽卡）" detail:@"森林首页后台自动每日免费抽卡（平日1次/周末2次）、V2刮刮卡领能量并完成物种任务领奖" icon:@"pawprint.fill" action:nil];
    UISwitch *dodoTasksSwitch = [[UISwitch alloc] init]; dodoTasksSwitch.on = AntForestManager.sharedInstance.enableAutoDodoTasks; afFixSwitchAutoLayoutSize(dodoTasksSwitch); [dodoTasksSwitch addTarget:self action:@selector(toggleAutoDodoTasks:) forControlEvents:UIControlEventValueChanged]; [dodoTasks addSubview:dodoTasksSwitch];
    
    UIButton *farmTasks = [self settingsButtonWithTitle:@"芭芭农场（做任务集肥料）" detail:@"森林首页后台自动签到、领小鸡肥与做部分浏览/抽奖任务（进农场可补做更多）" icon:@"leaf.circle.fill" action:nil];
    UISwitch *farmTasksSwitch = [[UISwitch alloc] init]; farmTasksSwitch.on = AntForestManager.sharedInstance.enableAutoFarmTasks; afFixSwitchAutoLayoutSize(farmTasksSwitch); [farmTasksSwitch addTarget:self action:@selector(toggleAutoFarmTasks:) forControlEvents:UIControlEventValueChanged]; [farmTasks addSubview:farmTasksSwitch];
    
    UIButton *goldenBean = [self settingsButtonWithTitle:@"金豆夺宝（攒豆联动抽抽乐）" detail:@"零消耗自动签到、求签、收浮豆、做金豆任务、金猫矿工挖矿与砸蛋，联动领农场抽抽乐机会（不消耗肥料换豆）" icon:@"sparkles" action:nil];
    UISwitch *goldenBeanSwitch = [[UISwitch alloc] init]; goldenBeanSwitch.on = AntForestManager.sharedInstance.enableAutoGoldenBean; afFixSwitchAutoLayoutSize(goldenBeanSwitch); [goldenBeanSwitch addTarget:self action:@selector(toggleAutoGoldenBean:) forControlEvents:UIControlEventValueChanged]; [goldenBean addSubview:goldenBeanSwitch];
    
    UIButton *manorTasks = [self settingsButtonWithTitle:@"蚂蚁庄园" detail:@"随后台循环持续监控喂食、召回、驱赶、补雇与收蛋/收肥，活跃期自动签到/答题/厨房/抽抽乐任务/领饲料" icon:@"oval.portrait.fill" action:nil];
    UISwitch *manorTasksSwitch = [[UISwitch alloc] init]; manorTasksSwitch.on = AntForestManager.sharedInstance.enableAutoManor; afFixSwitchAutoLayoutSize(manorTasksSwitch); [manorTasksSwitch addTarget:self action:@selector(toggleAutoManor:) forControlEvents:UIControlEventValueChanged]; [manorTasks addSubview:manorTasksSwitch];
    
    UIButton *manorSettingsRow = [self settingsButtonWithTitle:@"蚂蚁庄园设置" detail:[self manorSettingsDetailText] icon:@"gearshape.2.fill" action:@selector(showManorSettings)];
    self.manorSettingsRowButton = manorSettingsRow;

    UIButton *antVillage = [self settingsButtonWithTitle:@"蚂蚁新村（木兰币与加速产币）" detail:@"领木兰币/签到/加速任务/到期收摊重摆/自动贴罚单" icon:@"building.2.fill" action:nil];
    UISwitch *antVillageSwitch = [[UISwitch alloc] init]; antVillageSwitch.on = AntForestManager.sharedInstance.enableAutoAntVillage; afFixSwitchAutoLayoutSize(antVillageSwitch); [antVillageSwitch addTarget:self action:@selector(toggleAutoAntVillage:) forControlEvents:UIControlEventValueChanged]; [antVillage addSubview:antVillageSwitch];
    UIButton *villageStallHours = [self settingsButtonWithTitle:@"蚂蚁新村收摊重摆时长" detail:@"" icon:@"timer" action:@selector(showVillageStallHoursPicker)];
    self.villageStallHoursButton = villageStallHours;
    [self updateVillageStallHoursDetail];
    UIButton *villageKick = [self settingsButtonWithTitle:@"蚂蚁新村请走超时好友" detail:@"自动请走自己家摆满 121 分钟的好友小摊（关闭后不请走）" icon:@"person.crop.circle.badge.xmark" action:nil];
    UISwitch *villageKickSwitch = [[UISwitch alloc] init]; villageKickSwitch.on = AntForestManager.sharedInstance.enableAntVillageKickTimeout; afFixSwitchAutoLayoutSize(villageKickSwitch); [villageKickSwitch addTarget:self action:@selector(toggleAntVillageKickTimeout:) forControlEvents:UIControlEventValueChanged]; [villageKick addSubview:villageKickSwitch];
    
    UIButton *patrolNew = [self settingsButtonWithTitle:@"新版保护地（大富翁）" detail:@"森林首页后台自动完成巡护步数任务、领机会、掷骰子并确认事件" icon:@"dice.fill" action:nil];
    UISwitch *patrolNewSwitch = [[UISwitch alloc] init]; patrolNewSwitch.on = AntForestManager.sharedInstance.enableAutoPatrolNew; afFixSwitchAutoLayoutSize(patrolNewSwitch); [patrolNewSwitch addTarget:self action:@selector(toggleAutoPatrolNew:) forControlEvents:UIControlEventValueChanged]; [patrolNew addSubview:patrolNewSwitch];
    
    UIButton *ecoLife = [self settingsButtonWithTitle:@"光盘行动与绿色打卡" detail:@"森林首页后台自动绿色打卡与光盘行动（首次需手动光盘打卡1次缓存照片ID）" icon:@"fork.knife.circle.fill" action:nil];
    UISwitch *ecoLifeSwitch = [[UISwitch alloc] init]; ecoLifeSwitch.on = AntForestManager.sharedInstance.enableAutoEcoLife; afFixSwitchAutoLayoutSize(ecoLifeSwitch); [ecoLifeSwitch addTarget:self action:@selector(toggleAutoEcoLife:) forControlEvents:UIControlEventValueChanged]; [ecoLife addSubview:ecoLifeSwitch];

    UIButton *captureRow = [self settingsButtonWithTitle:@"抓包（记录 H5 请求）" detail:@"打开后把每条发出的请求与参数、以及对应的回包结果记进「查看抓包记录」（最多 600 条），用于支付宝改接口时补参数" icon:@"antenna.radiowaves.left.and.right" action:nil];
    UISwitch *captureSwitch = [[UISwitch alloc] init]; captureSwitch.on = sRPCCaptureEnabled; afFixSwitchAutoLayoutSize(captureSwitch); [captureSwitch addTarget:self action:@selector(toggleRPCCapture:) forControlEvents:UIControlEventValueChanged]; [captureRow addSubview:captureSwitch];
    UIButton *captureLogRow = [self settingsButtonWithTitle:@"查看抓包记录" detail:@"复制或清空已记录的请求与回包" icon:@"list.bullet.rectangle" action:@selector(showRPCCapture)];

    AntForestManager *mgrS = AntForestManager.sharedInstance;
    UIButton *dailyTaskRow = [self settingsButtonWithTitle:@"日常任务总闸（16 项）" detail:@"关着时 16 项日常任务一律不发请求（看板 16 项、串行链模块单独计）；与全局自动化、静默时段是“与”的关系，步数模拟不受总闸约束" icon:@"switch.2" action:@selector(handleTopTipTapped) showChevron:NO];
    self.dailyTasksRowButton = dailyTaskRow;
    UISwitch *dailyTaskSwitch = [[UISwitch alloc] init]; dailyTaskSwitch.on = mgrS.enableDailyTasks; afFixSwitchAutoLayoutSize(dailyTaskSwitch); [dailyTaskSwitch addTarget:self action:@selector(toggleDailyTasks:) forControlEvents:UIControlEventValueChanged]; [dailyTaskRow addSubview:dailyTaskSwitch]; self.dailyTasksSwitch = dailyTaskSwitch;
    // v6.5.38: 任务执行顺序入口（严格对照薛宇航"点开逐项调先后，越靠上越先跑"）
    UIButton *taskOrderRow = [self settingsButtonWithTitle:@"任务执行顺序（拖动调整）" detail:@"点开逐项调先后，越靠上越先跑，下一轮生效；支持恢复默认" icon:@"arrow.up.arrow.down" action:@selector(showTaskOrder6538)];
    UIButton *nightRow = [self settingsButtonWithTitle:@"夜间降频（00:35–06:50）" detail:@"降低庄园巡检（45 分钟）与森林扫描（30 分钟）频率；定时与蹲点抢收、收自己不受影响" icon:@"moon.stars.fill" action:nil showChevron:NO];
    UISwitch *nightSwitch = [[UISwitch alloc] init]; nightSwitch.on = mgrS.enableLateNightThrottle; afFixSwitchAutoLayoutSize(nightSwitch); [nightSwitch addTarget:self action:@selector(toggleLateNightThrottle:) forControlEvents:UIControlEventValueChanged]; [nightRow addSubview:nightSwitch]; self.lateNightSwitch = nightSwitch;
    UIButton *shutdownRow = [self settingsButtonWithTitle:@"定时关闭全局自动化" detail:[mgrS scheduledGlobalShutdownStatusText] icon:@"power" action:@selector(showScheduledShutdownTimePicker) showChevron:NO];
    self.shutdownRowButton = shutdownRow;
    UISwitch *shutdownSwitch = [[UISwitch alloc] init]; shutdownSwitch.on = mgrS.enableScheduledGlobalShutdown; afFixSwitchAutoLayoutSize(shutdownSwitch); [shutdownSwitch addTarget:self action:@selector(toggleScheduledGlobalShutdown:) forControlEvents:UIControlEventValueChanged]; [shutdownRow addSubview:shutdownSwitch]; self.shutdownSwitch = shutdownSwitch;
    UIButton *keepAliveRow = [self settingsButtonWithTitle:@"常驻后台与真后台状态" detail:@"UIBackgroundModes / 音频会话 / 播放器 / 后台心跳自检，设置定时关闭真后台" icon:@"waveform.path.ecg" action:@selector(showKeepAliveCenter)];
    // v6.4.1: “日常任务状态”入口已从设置页移到主面板右上角工具栏，此处不再重复放入口。
    UIButton *helpRow = [self settingsButtonWithTitle:@"使用说明" detail:@"全部功能与隐藏操作：全局开关、四列开关、绿叶手势、日志操作" icon:@"book.fill" action:@selector(showHelp)];
    UIButton *taskLiveRow = [self settingsButtonWithTitle:@"任务实时动态（本轮步骤）" detail:@"1 秒刷新：模式 / 第几步 / 等待原因与上限 / 各模块完成·无新任务·待重查·执行中·待跑" icon:@"waveform.path.ecg" action:@selector(showSerialLivePanel6943)];
    UIButton *diagPackRow = [self settingsButtonWithTitle:@"诊断包（全量运行日志）" detail:@"记录插件全部运行日志（含诊断 · 探针与 NSLog），可查看 / 导出 / 清除，跨重启保留 4000 条" icon:@"doc.text.magnifyingglass" action:@selector(showDiagnosticPack6943)];
    UIButton *energyOverviewRow = [self settingsButtonWithTitle:@"数据总览（每日能量归档）" detail:@"最近 7 天 / 30 天柱图 + 红色曲线：按天记录每日获取能量（按账号隔离，最多 31 天，今天在最右），纯本地读取不发包" icon:@"chart.bar.fill" action:@selector(showEnergyOverviewPanel6945)];
    UIButton *memberClaimLogRow6946 = [self settingsButtonWithTitle:@"会员领取日志（本地记录）" detail:@"查看/清空会员签到、会员积分、芝麻粒、福利金签到/任务的每次领取结果（最多 120 条，按账号隔离，主日志滚动不会丢）" icon:@"list.bullet.rectangle" action:@selector(showMemberClaimLog6946)];
    UIButton *manualRow = [self settingsButtonWithTitle:@"手动操作面板" detail:@"一键立即收好友能量、收自己、浇水、庄园体检、新村、领奖励、1V1、海洋监控" icon:@"hand.tap.fill" action:@selector(showManualPanel)];
    UIButton *exportRiskRow = [self settingsButtonWithTitle:@"导出风控冷却信息" detail:@"复制当前森林/庄园冷却状态、剩余时间与开关状态排查文本" icon:@"doc.text.fill" action:@selector(exportRiskCooldown)];
    UIButton *clearCacheRow = [self settingsButtonWithTitle:@"好友缓存（按账号隔离）" detail:@"好友昵称/能量球/排行榜按账号隔离保存；点击可清空当前账号浇水/能量雨好友缓存" icon:@"person.2.circle.fill" action:@selector(showClearFriendCacheConfirm)];
    UIButton *logLimitRow = [self settingsButtonWithTitle:@"日志保留上限" detail:[NSString stringWithFormat:@"当前保留 %ld 条运行日志（可选 100–1000 条）", (long)mgrS.logRetentionLimit] icon:@"list.bullet" action:@selector(showLogRetentionPicker)];
    // v6.5.82: 检查更新指向本人独立仓库 omega111112/AntForestPort，基线对齐本插件版本
    UIButton *checkUpdateRow = [self settingsButtonWithTitle:@"检查更新" detail:[NSString stringWithFormat:@"同时查看知遥原版与本人仓库最新版本（当前 %@）", AF_VERSION_TAG] icon:@"arrow.down.circle.fill" action:@selector(checkPluginUpdates)];
    // v6.0.0: 内存守护开关（默认开），点击左侧进详情调档位
    BOOL mgOn60 = [[AFMemGuard511 shared] masterOn];
    UIButton *memGuardRow = [self settingsButtonWithTitle:@"内存守护（峰值自动降级）" detail:@"内存紧张时自动清缓存并暂停耗内存任务，保留本人收能量" icon:@"memorychip.fill" action:@selector(showMemGuardDetail60)];
    UISwitch *memGuardSwitch60 = [[UISwitch alloc] init]; memGuardSwitch60.on = mgOn60; afFixSwitchAutoLayoutSize(memGuardSwitch60);
    [memGuardSwitch60 addTarget:self action:@selector(toggleMemGuard60:) forControlEvents:UIControlEventValueChanged];
    [memGuardRow addSubview:memGuardSwitch60];
    // v6.0.0: VPN弹窗自动关闭开关（默认关，需手动开）
    UIButton *vpnRow = [self settingsButtonWithTitle:@"VPN弹窗自动关闭（默认关）" detail:@"检测到 VPN/代理/环境异常弹窗时自动关闭，避免小号反复弹窗打断自动化" icon:@"hand.raised.fill" action:nil];
    UISwitch *vpnSwitch60 = [[UISwitch alloc] init]; vpnSwitch60.on = [[NSUserDefaults standardUserDefaults] boolForKey:@"afAutoCloseVpnAlert"]; afFixSwitchAutoLayoutSize(vpnSwitch60);
    [vpnSwitch60 addTarget:self action:@selector(toggleVpnAlert60:) forControlEvents:UIControlEventValueChanged];
    [vpnRow addSubview:vpnSwitch60];
    // v6.9.22: 游戏广告跳过（1:1 移植薛 3.3.3，独立开关默认关，不受任务总闸/调度轮次影响）
    UIButton *adSpeedRow6922 = [self settingsButtonWithTitle:@"游戏广告跳过（默认关）" detail:@"只对支付宝小游戏/小程序生效；开启后重进游戏，点「观看广告」直接回调完成、不播放广告；不受任务总闸与调度轮次影响" icon:@"fastforward.fill" action:nil];
    UISwitch *adSpeedSwitch6922 = [[UISwitch alloc] init]; adSpeedSwitch6922.on = afAdSpeedOn6922(); afFixSwitchAutoLayoutSize(adSpeedSwitch6922);
    [adSpeedSwitch6922 addTarget:self action:@selector(toggleAdSpeed6922:) forControlEvents:UIControlEventValueChanged]; [adSpeedRow6922 addSubview:adSpeedSwitch6922];
    UIButton *donateRow = [self settingsButtonWithTitle:@"公益捐赠（捐蛋+捐步）" detail:@"每日自动捐蛋1次、捐步1次；两项分开记成功标记，14 秒回读确认成功才写看板，失败按各自 30 分钟冷却重试（默认关，需真机验证端点）" icon:@"hands.sparkles.fill" action:nil];
    UISwitch *donateSwitch61 = [[UISwitch alloc] init]; donateSwitch61.on = afDonateOn61(); afFixSwitchAutoLayoutSize(donateSwitch61); [donateSwitch61 addTarget:self action:@selector(toggleDonate61:) forControlEvents:UIControlEventValueChanged]; [donateRow addSubview:donateSwitch61];
    UIButton *aikitchenRow620 = [self settingsButtonWithTitle:@"小鸡大厨·风味季（默认关）" detail:@"每日读季节食材→前3种做菜→自动完成领奖；前端自闭环发包，命中限流即停（默认关，需真机验证）" icon:@"chefhat.fill" action:nil];
    UISwitch *aikitchenSwitch620 = [[UISwitch alloc] init]; aikitchenSwitch620.on = afAiKitchenOn620(); afFixSwitchAutoLayoutSize(aikitchenSwitch620); [aikitchenSwitch620 addTarget:self action:@selector(toggleAiKitchen620:) forControlEvents:UIControlEventValueChanged]; [aikitchenRow620 addSubview:aikitchenSwitch620];
    UIButton *sportsBundleRow630 = [self settingsButtonWithTitle:@"运动/商家领奖（默认关）" detail:@"每日运动币签到+运动健康+商家服务领奖；三模块0/6/12秒串行错峰发包，命中限流即停（默认关，需真机验证）" icon:@"figure.walk.circle.fill" action:nil];
    UISwitch *sportsBundleSwitch630 = [[UISwitch alloc] init]; sportsBundleSwitch630.on = afSportsBundleOn630(); afFixSwitchAutoLayoutSize(sportsBundleSwitch630); [sportsBundleSwitch630 addTarget:self action:@selector(toggleSportsBundle630:) forControlEvents:UIControlEventValueChanged]; [sportsBundleRow630 addSubview:sportsBundleSwitch630];
    // v6.5.90: 运动路线（收运动币）——薛3.3.3/Ran4.2.4 1:1 移植，独立开关默认关
    UIButton *sportsRouteRow690 = [self settingsButtonWithTitle:@"运动路线（收运动币·默认关）" detail:@"支付宝运动每日签到+运动任务领币+收运动币+行走路线推进与开宝箱；1:1移植薛3.3.3原生发包参数与Ran4.2.4路线决策，独立开关+按UID/日期去重（默认关，需真机验证）" icon:@"figure.walk.circle.fill" action:nil];
    UISwitch *sportsRouteSwitch690 = [[UISwitch alloc] init]; sportsRouteSwitch690.on = afSportsRouteOn690(); afFixSwitchAutoLayoutSize(sportsRouteSwitch690); [sportsRouteSwitch690 addTarget:self action:@selector(toggleSportsRoute690:) forControlEvents:UIControlEventValueChanged]; [sportsRouteRow690 addSubview:sportsRouteSwitch690];
    // v6.5.90: 步数复活/任务找回——Ran4.2.4 steprevive 1:1 移植，独立开关默认关
    UIButton *stepReviveRow690 = [self settingsButtonWithTitle:@"步数复活/任务找回（默认关）" detail:@"支付宝运动→任务找回：做今日复活任务换次数(triggerTask→completeTask)，再用次数找回历史步数(reviveSteps)；纯步数找回不涉钱，独立开关+按UID/日期去重（默认关，需真机验证）" icon:@"arrow.uturn.backward.circle.fill" action:nil];
    UISwitch *stepReviveSwitch690 = [[UISwitch alloc] init]; stepReviveSwitch690.on = afStepReviveOn690(); afFixSwitchAutoLayoutSize(stepReviveSwitch690); [stepReviveSwitch690 addTarget:self action:@selector(toggleStepRevive690:) forControlEvents:UIControlEventValueChanged]; [stepReviveRow690 addSubview:stepReviveSwitch690];
    UIButton *extClaimRow640 = [self settingsButtonWithTitle:@"蚂蚁保障领奖（默认关）" detail:@"每日蚂蚁保障(保障金/抽奖/安心豆)领奖；纯领奖无副作用，前端发包（默认关，需真机验证）" icon:@"building.2.fill" action:nil];
    UISwitch *extClaimSwitch640 = [[UISwitch alloc] init]; extClaimSwitch640.on = afExtClaimOn640(); afFixSwitchAutoLayoutSize(extClaimSwitch640); [extClaimSwitch640 addTarget:self action:@selector(toggleExtClaim640:) forControlEvents:UIControlEventValueChanged]; [extClaimRow640 addSubview:extClaimSwitch640];
    UIButton *sesameRow640 = [self settingsButtonWithTitle:@"芝麻会员炼金（默认关·消耗芝麻粒）" detail:@"每日炼金(消耗芝麻粒换金豆)+积分宝箱开箱；⚠️会消耗你的芝麻粒，非纯领奖，请谨慎开启（默认关，需真机验证）" icon:@"sparkles.rectanglestack.fill" action:nil];
    UISwitch *sesameSwitch640 = [[UISwitch alloc] init]; sesameSwitch640.on = afSesameOn640(); afFixSwitchAutoLayoutSize(sesameSwitch640); [sesameSwitch640 addTarget:self action:@selector(toggleSesame640:) forControlEvents:UIControlEventValueChanged]; [sesameRow640 addSubview:sesameSwitch640];
    UIButton *sleepRow61 = [self settingsButtonWithTitle:@"小鸡睡觉（极简模式）" detail:@"每晚20:00~次日07:59自动发 sleep 包即占当日名额（明确外出时跳过、不占名额）；受全局自动化/任务总闸/庄园开关门禁，默认关" icon:@"bed.double.fill" action:nil];
    UISwitch *sleepSwitch61 = [[UISwitch alloc] init]; sleepSwitch61.on = afSleepOn61(); afFixSwitchAutoLayoutSize(sleepSwitch61); [sleepSwitch61 addTarget:self action:@selector(toggleChickenSleep61:) forControlEvents:UIControlEventValueChanged]; [sleepRow61 addSubview:sleepSwitch61];
    // v6.5.69: 无纸化阅读一键入口（对齐薛宇航 3.3.3 设置页「点这一行手动重试，长按清除已缓存登录态」）
    UIButton *bookReadRow653 = [self settingsButtonWithTitle:@"无纸阅读（看免费书攒能量）" detail:@"点这一行一键开读：登录态缺失时自动无感拉起阅读小程序抓取，成功即后台自动读满 150g、进度接入日常任务看板（x/150g）；长按清除已缓存登录令牌与今日满额标记。受开关+全局自动化/任务总闸/静默时段三件套门禁，同 token 冷却不重复开轮（默认关，需真机验证）" icon:@"book.circle.fill" action:@selector(handleReadForestTap653)];
    UILongPressGestureRecognizer *bookReadLP653 = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleReadForestLongPress653:)];
    bookReadLP653.minimumPressDuration = 0.45;
    [bookReadRow653 addGestureRecognizer:bookReadLP653];
    UISwitch *bookReadSwitch653 = [[UISwitch alloc] init]; bookReadSwitch653.on = [[AFBookRead shared] enabled]; afFixSwitchAutoLayoutSize(bookReadSwitch653); [bookReadSwitch653 addTarget:self action:@selector(toggleBookRead653:) forControlEvents:UIControlEventValueChanged]; [bookReadRow653 addSubview:bookReadSwitch653];
    // v6.5.24: 会员每日签到独立开关（默认关，真机已验证签到通道可行）
    UIButton *memberSignRow6524 = [self settingsButtonWithTitle:@"会员每日签到（默认关）" detail:@"每日支付宝会员签到领积分（真机已验证成功）；仅签到一个写操作，不消耗芝麻粒/不下单。开关+三件套门禁+UID日期去重，进森林首页后台自动尝试" icon:@"calendar.badge.checkmark" action:nil];
    UISwitch *memberSignSwitch6524 = [[UISwitch alloc] init]; memberSignSwitch6524.on = afMemberSignInOn6524(); afFixSwitchAutoLayoutSize(memberSignSwitch6524); [memberSignSwitch6524 addTarget:self action:@selector(toggleMemberSignIn6524:) forControlEvents:UIControlEventValueChanged]; [memberSignRow6524 addSubview:memberSignSwitch6524];
    // v6.5.27: 会员子功能族 5 项独立开关（默认关，真机验证哪项不成功下版单独删）
    UIButton *memberSubPointRow6527 = [self settingsButtonWithTitle:@"会员积分领取（默认关）" detail:@"领会员积分凭证的现成积分；黑名单跳过交易类。开关+门禁+当日去重+错峰" icon:@"point.3.filled.hexagon" action:nil];
    UISwitch *memberSubPointSw6527 = [[UISwitch alloc] init]; memberSubPointSw6527.on = afMemberSubOn6527(@"afEnableMemberPoint6527"); afFixSwitchAutoLayoutSize(memberSubPointSw6527); [memberSubPointSw6527 addTarget:self action:@selector(toggleMemberSub6527:) forControlEvents:UIControlEventValueChanged]; memberSubPointSw6527.tag = 1; [memberSubPointRow6527 addSubview:memberSubPointSw6527];
    UIButton *memberSubCreditRow6527 = [self settingsButtonWithTitle:@"芝麻粒一键收取（默认关）" detail:@"收取签到等行为攒下的可收芝麻粒（UNCLAIMED），幂等无消耗。开关+门禁+当日去重" icon:@"circle.circle.fill" action:nil];
    UISwitch *memberSubCreditSw6527 = [[UISwitch alloc] init]; memberSubCreditSw6527.on = afMemberSubOn6527(@"afEnableMemberCredit6527"); afFixSwitchAutoLayoutSize(memberSubCreditSw6527); [memberSubCreditSw6527 addTarget:self action:@selector(toggleMemberSub6527:) forControlEvents:UIControlEventValueChanged]; memberSubCreditSw6527.tag = 2; [memberSubCreditRow6527 addSubview:memberSubCreditSw6527];
    UIButton *memberSubWSignRow6527 = [self settingsButtonWithTitle:@"网商福利金签到（默认关）" detail:@"网商银行福利金每日签到领积分，已签幂等；不领奖不下单。开关+门禁+当日去重" icon:@"calendar.badge.plus" action:nil];
    UISwitch *memberSubWSignSw6527 = [[UISwitch alloc] init]; memberSubWSignSw6527.on = afMemberSubOn6527(@"afEnableMemberWelfareSign6527"); afFixSwitchAutoLayoutSize(memberSubWSignSw6527); [memberSubWSignSw6527 addTarget:self action:@selector(toggleMemberSub6527:) forControlEvents:UIControlEventValueChanged]; memberSubWSignSw6527.tag = 3; [memberSubWSignRow6527 addSubview:memberSubWSignSw6527];
    UIButton *memberSubSTaskRow6527 = [self settingsButtonWithTitle:@"芝麻粒任务（默认关·验证中）" detail:@"自动上报可自动完成的芝麻粒任务；真实跳转类自动拉黑，上报后回读确认，不刷浏览。开关+门禁+当日去重" icon:@"checkmark.circle.badge.questionmark" action:nil];
    UISwitch *memberSubSTaskSw6527 = [[UISwitch alloc] init]; memberSubSTaskSw6527.on = afMemberSubOn6527(@"afEnableMemberSesameTask6527"); afFixSwitchAutoLayoutSize(memberSubSTaskSw6527); [memberSubSTaskSw6527 addTarget:self action:@selector(toggleMemberSub6527:) forControlEvents:UIControlEventValueChanged]; memberSubSTaskSw6527.tag = 4; [memberSubSTaskRow6527 addSubview:memberSubSTaskSw6527];
    UIButton *memberSubWTaskRow6527 = [self settingsButtonWithTitle:@"网商福利金任务（默认关·验证中）" detail:@"福利金任务报名+领奖；campOrder 非成功自动拉黑，不刷浏览。开关+门禁+当日去重" icon:@"gift.circle.fill" action:nil];
    UISwitch *memberSubWTaskSw6527 = [[UISwitch alloc] init]; memberSubWTaskSw6527.on = afMemberSubOn6527(@"afEnableMemberWelfareTask6527"); afFixSwitchAutoLayoutSize(memberSubWTaskSw6527); [memberSubWTaskSw6527 addTarget:self action:@selector(toggleMemberSub6527:) forControlEvents:UIControlEventValueChanged]; memberSubWTaskSw6527.tag = 5; [memberSubWTaskRow6527 addSubview:memberSubWTaskSw6527];
    self.logLimitRowButton = logLimitRow;
    
    [contentView addSubview:quietTipCard]; [contentView addSubview:taskLiveRow]; [contentView addSubview:diagPackRow]; [contentView addSubview:energyOverviewRow]; [contentView addSubview:memberClaimLogRow6946]; [contentView addSubview:speedCard]; [contentView addSubview:riskCooldown]; [contentView addSubview:quietWindow]; [contentView addSubview:loveTree]; [contentView addSubview:schedule]; [contentView addSubview:step]; [contentView addSubview:water]; [contentView addSubview:rainGrant]; [contentView addSubview:blacklist]; [contentView addSubview:reviveSettingsRow]; [contentView addSubview:earn]; [contentView addSubview:ocean]; [contentView addSubview:oceanTasks]; [contentView addSubview:reward]; [contentView addSubview:leyuanTasks]; [contentView addSubview:aiFish]; [contentView addSubview:dodoTasks]; [contentView addSubview:farmTasks]; [contentView addSubview:goldenBean]; [contentView addSubview:manorTasks]; [contentView addSubview:manorSettingsRow]; [contentView addSubview:antVillage]; [contentView addSubview:villageStallHours]; [contentView addSubview:villageKick]; [contentView addSubview:patrolNew]; [contentView addSubview:ecoLife]; [contentView addSubview:captureRow]; [contentView addSubview:captureLogRow]; [contentView addSubview:dailyTaskRow]; [contentView addSubview:taskOrderRow]; [contentView addSubview:nightRow]; [contentView addSubview:shutdownRow]; [contentView addSubview:keepAliveRow]; [contentView addSubview:helpRow]; [contentView addSubview:manualRow]; [contentView addSubview:exportRiskRow]; [contentView addSubview:clearCacheRow]; [contentView addSubview:logLimitRow]; [contentView addSubview:checkUpdateRow]; [contentView addSubview:memGuardRow]; [contentView addSubview:vpnRow]; [contentView addSubview:adSpeedRow6922]; [contentView addSubview:donateRow]; [contentView addSubview:aikitchenRow620]; [contentView addSubview:sportsBundleRow630]; [contentView addSubview:extClaimRow640]; [contentView addSubview:sesameRow640]; [contentView addSubview:sleepRow61]; [contentView addSubview:bookReadRow653]; [contentView addSubview:memberSignRow6524]; [contentView addSubview:memberSubPointRow6527]; [contentView addSubview:memberSubCreditRow6527]; [contentView addSubview:memberSubWSignRow6527]; [contentView addSubview:memberSubSTaskRow6527]; [contentView addSubview:memberSubWTaskRow6527]; [contentView addSubview:sportsRouteRow690]; [contentView addSubview:stepReviveRow690];  
    [NSLayoutConstraint activateConstraints:@[
        [contentView.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor],
        [contentView.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor],
        [contentView.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor],
        [contentView.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor],
        [contentView.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor],
        [scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scrollView.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        
        [quietTipCard.topAnchor constraintEqualToAnchor:contentView.topAnchor constant:14], [quietTipCard.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:16], [quietTipCard.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-16],
        [speedCard.topAnchor constraintEqualToAnchor:quietTipCard.bottomAnchor constant:12], [speedCard.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:16], [speedCard.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-16], [speedCard.heightAnchor constraintEqualToConstant:70],
        [riskCooldown.topAnchor constraintEqualToAnchor:speedCard.bottomAnchor constant:12], [riskCooldown.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:16], [riskCooldown.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-16], [riskCooldown.heightAnchor constraintEqualToConstant:70],
        [quietWindow.topAnchor constraintEqualToAnchor:riskCooldown.bottomAnchor constant:12], [quietWindow.leadingAnchor constraintEqualToAnchor:contentView.leadingAnchor constant:16], [quietWindow.trailingAnchor constraintEqualToAnchor:contentView.trailingAnchor constant:-16], [quietWindow.heightAnchor constraintEqualToConstant:70],
        [loveTree.topAnchor constraintEqualToAnchor:quietWindow.bottomAnchor constant:12], [loveTree.leadingAnchor constraintEqualToAnchor:quietWindow.leadingAnchor], [loveTree.trailingAnchor constraintEqualToAnchor:quietWindow.trailingAnchor], [loveTree.heightAnchor constraintEqualToConstant:70],
        [schedule.topAnchor constraintEqualToAnchor:loveTree.bottomAnchor constant:12], [schedule.leadingAnchor constraintEqualToAnchor:quietWindow.leadingAnchor], [schedule.trailingAnchor constraintEqualToAnchor:quietWindow.trailingAnchor], [schedule.heightAnchor constraintEqualToConstant:70],
        [step.topAnchor constraintEqualToAnchor:schedule.bottomAnchor constant:12], [step.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [step.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [step.heightAnchor constraintEqualToConstant:70],
        [water.topAnchor constraintEqualToAnchor:step.bottomAnchor constant:12], [water.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [water.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [water.heightAnchor constraintEqualToConstant:70],
        [rainGrant.topAnchor constraintEqualToAnchor:water.bottomAnchor constant:12], [rainGrant.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [rainGrant.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [rainGrant.heightAnchor constraintEqualToConstant:70],
        // v6.0.0 修复: 黑名单按钮补进约束链(原漏加导致不显示)
        [blacklist.topAnchor constraintEqualToAnchor:rainGrant.bottomAnchor constant:12], [blacklist.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [blacklist.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [blacklist.heightAnchor constraintEqualToConstant:70],
        [reviveSettingsRow.topAnchor constraintEqualToAnchor:blacklist.bottomAnchor constant:12], [reviveSettingsRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [reviveSettingsRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [reviveSettingsRow.heightAnchor constraintEqualToConstant:70],
        [earn.topAnchor constraintEqualToAnchor:reviveSettingsRow.bottomAnchor constant:12], [earn.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [earn.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [earn.heightAnchor constraintEqualToConstant:70],
        [ocean.topAnchor constraintEqualToAnchor:earn.bottomAnchor constant:12], [ocean.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [ocean.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [ocean.heightAnchor constraintEqualToConstant:70],
        [oceanTasks.topAnchor constraintEqualToAnchor:ocean.bottomAnchor constant:12], [oceanTasks.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [oceanTasks.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [oceanTasks.heightAnchor constraintEqualToConstant:70],
        [reward.topAnchor constraintEqualToAnchor:oceanTasks.bottomAnchor constant:12], [reward.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [reward.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [reward.heightAnchor constraintEqualToConstant:70],
        [leyuanTasks.topAnchor constraintEqualToAnchor:reward.bottomAnchor constant:12], [leyuanTasks.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [leyuanTasks.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [leyuanTasks.heightAnchor constraintEqualToConstant:70],
        [aiFish.topAnchor constraintEqualToAnchor:leyuanTasks.bottomAnchor constant:12], [aiFish.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [aiFish.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [aiFish.heightAnchor constraintEqualToConstant:70],
        [dodoTasks.topAnchor constraintEqualToAnchor:aiFish.bottomAnchor constant:12], [dodoTasks.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [dodoTasks.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [dodoTasks.heightAnchor constraintEqualToConstant:70],
        [farmTasks.topAnchor constraintEqualToAnchor:dodoTasks.bottomAnchor constant:12], [farmTasks.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [farmTasks.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [farmTasks.heightAnchor constraintEqualToConstant:70],
        [goldenBean.topAnchor constraintEqualToAnchor:farmTasks.bottomAnchor constant:12], [goldenBean.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [goldenBean.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [goldenBean.heightAnchor constraintEqualToConstant:74],
        [manorTasks.topAnchor constraintEqualToAnchor:goldenBean.bottomAnchor constant:12], [manorTasks.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [manorTasks.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [manorTasks.heightAnchor constraintEqualToConstant:70],
        [manorSettingsRow.topAnchor constraintEqualToAnchor:manorTasks.bottomAnchor constant:12], [manorSettingsRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [manorSettingsRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [manorSettingsRow.heightAnchor constraintEqualToConstant:70],
        [antVillage.topAnchor constraintEqualToAnchor:manorSettingsRow.bottomAnchor constant:12], [antVillage.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [antVillage.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [antVillage.heightAnchor constraintEqualToConstant:70],
        [villageStallHours.topAnchor constraintEqualToAnchor:antVillage.bottomAnchor constant:12], [villageStallHours.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [villageStallHours.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [villageStallHours.heightAnchor constraintEqualToConstant:70],
        [villageKick.topAnchor constraintEqualToAnchor:villageStallHours.bottomAnchor constant:12], [villageKick.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [villageKick.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [villageKick.heightAnchor constraintEqualToConstant:70],
        [patrolNew.topAnchor constraintEqualToAnchor:villageKick.bottomAnchor constant:12], [patrolNew.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [patrolNew.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [patrolNew.heightAnchor constraintEqualToConstant:70],
        [ecoLife.topAnchor constraintEqualToAnchor:patrolNew.bottomAnchor constant:12], [ecoLife.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [ecoLife.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [ecoLife.heightAnchor constraintEqualToConstant:70],
        [captureRow.topAnchor constraintEqualToAnchor:ecoLife.bottomAnchor constant:12], [captureRow.leadingAnchor constraintEqualToAnchor:ecoLife.leadingAnchor], [captureRow.trailingAnchor constraintEqualToAnchor:ecoLife.trailingAnchor], [captureRow.heightAnchor constraintEqualToConstant:70],
        [captureLogRow.topAnchor constraintEqualToAnchor:captureRow.bottomAnchor constant:12], [captureLogRow.leadingAnchor constraintEqualToAnchor:ecoLife.leadingAnchor], [captureLogRow.trailingAnchor constraintEqualToAnchor:ecoLife.trailingAnchor], [captureLogRow.heightAnchor constraintEqualToConstant:64],
        [dailyTaskRow.topAnchor constraintEqualToAnchor:captureLogRow.bottomAnchor constant:12], [dailyTaskRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [dailyTaskRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [dailyTaskRow.heightAnchor constraintEqualToConstant:70],
        [taskOrderRow.topAnchor constraintEqualToAnchor:dailyTaskRow.bottomAnchor constant:12], [taskOrderRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [taskOrderRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [taskOrderRow.heightAnchor constraintEqualToConstant:70],
        [nightRow.topAnchor constraintEqualToAnchor:taskOrderRow.bottomAnchor constant:12], [nightRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [nightRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [nightRow.heightAnchor constraintEqualToConstant:70],
        [shutdownRow.topAnchor constraintEqualToAnchor:nightRow.bottomAnchor constant:12], [shutdownRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [shutdownRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [shutdownRow.heightAnchor constraintEqualToConstant:70],
        [keepAliveRow.topAnchor constraintEqualToAnchor:shutdownRow.bottomAnchor constant:12], [keepAliveRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [keepAliveRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [keepAliveRow.heightAnchor constraintEqualToConstant:70],
        [helpRow.topAnchor constraintEqualToAnchor:keepAliveRow.bottomAnchor constant:12], [helpRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [helpRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [helpRow.heightAnchor constraintEqualToConstant:70],
        [manualRow.topAnchor constraintEqualToAnchor:helpRow.bottomAnchor constant:12], [manualRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [manualRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [manualRow.heightAnchor constraintEqualToConstant:70],
        [exportRiskRow.topAnchor constraintEqualToAnchor:manualRow.bottomAnchor constant:12], [exportRiskRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [exportRiskRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [exportRiskRow.heightAnchor constraintEqualToConstant:70],
        [clearCacheRow.topAnchor constraintEqualToAnchor:exportRiskRow.bottomAnchor constant:12], [clearCacheRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [clearCacheRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [clearCacheRow.heightAnchor constraintEqualToConstant:70],
        [logLimitRow.topAnchor constraintEqualToAnchor:clearCacheRow.bottomAnchor constant:12], [logLimitRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [logLimitRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [logLimitRow.heightAnchor constraintEqualToConstant:70],
        [checkUpdateRow.topAnchor constraintEqualToAnchor:logLimitRow.bottomAnchor constant:12], [checkUpdateRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [checkUpdateRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [checkUpdateRow.heightAnchor constraintEqualToConstant:70],
        [memGuardRow.topAnchor constraintEqualToAnchor:checkUpdateRow.bottomAnchor constant:12], [memGuardRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [memGuardRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [memGuardRow.heightAnchor constraintEqualToConstant:70],
        [vpnRow.topAnchor constraintEqualToAnchor:memGuardRow.bottomAnchor constant:12], [vpnRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [vpnRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [vpnRow.heightAnchor constraintEqualToConstant:70],
        [adSpeedRow6922.topAnchor constraintEqualToAnchor:vpnRow.bottomAnchor constant:12], [adSpeedRow6922.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [adSpeedRow6922.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [adSpeedRow6922.heightAnchor constraintEqualToConstant:80],
        [adSpeedSwitch6922.trailingAnchor constraintEqualToAnchor:adSpeedRow6922.trailingAnchor constant:-18], [adSpeedSwitch6922.centerYAnchor constraintEqualToAnchor:adSpeedRow6922.centerYAnchor],
        [donateRow.topAnchor constraintEqualToAnchor:adSpeedRow6922.bottomAnchor constant:12], [donateRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [donateRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [donateRow.heightAnchor constraintEqualToConstant:70],
        [donateSwitch61.trailingAnchor constraintEqualToAnchor:donateRow.trailingAnchor constant:-18], [donateSwitch61.centerYAnchor constraintEqualToAnchor:donateRow.centerYAnchor],
        [aikitchenRow620.topAnchor constraintEqualToAnchor:donateRow.bottomAnchor constant:12], [aikitchenRow620.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [aikitchenRow620.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [aikitchenRow620.heightAnchor constraintEqualToConstant:70],
        [aikitchenSwitch620.trailingAnchor constraintEqualToAnchor:aikitchenRow620.trailingAnchor constant:-18], [aikitchenSwitch620.centerYAnchor constraintEqualToAnchor:aikitchenRow620.centerYAnchor],
        [sportsBundleRow630.topAnchor constraintEqualToAnchor:aikitchenRow620.bottomAnchor constant:12], [sportsBundleRow630.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [sportsBundleRow630.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [sportsBundleRow630.heightAnchor constraintEqualToConstant:70],
        [sportsBundleSwitch630.trailingAnchor constraintEqualToAnchor:sportsBundleRow630.trailingAnchor constant:-18], [sportsBundleSwitch630.centerYAnchor constraintEqualToAnchor:sportsBundleRow630.centerYAnchor],
        [extClaimRow640.topAnchor constraintEqualToAnchor:sportsBundleRow630.bottomAnchor constant:12], [extClaimRow640.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [extClaimRow640.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [extClaimRow640.heightAnchor constraintEqualToConstant:70],
        [extClaimSwitch640.trailingAnchor constraintEqualToAnchor:extClaimRow640.trailingAnchor constant:-18], [extClaimSwitch640.centerYAnchor constraintEqualToAnchor:extClaimRow640.centerYAnchor],
        [sesameRow640.topAnchor constraintEqualToAnchor:extClaimRow640.bottomAnchor constant:12], [sesameRow640.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [sesameRow640.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [sesameRow640.heightAnchor constraintEqualToConstant:70],
        [sesameSwitch640.trailingAnchor constraintEqualToAnchor:sesameRow640.trailingAnchor constant:-18], [sesameSwitch640.centerYAnchor constraintEqualToAnchor:sesameRow640.centerYAnchor],
        [sleepRow61.topAnchor constraintEqualToAnchor:sesameRow640.bottomAnchor constant:12], [sleepRow61.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [sleepRow61.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [sleepRow61.heightAnchor constraintEqualToConstant:70],
        [sleepSwitch61.trailingAnchor constraintEqualToAnchor:sleepRow61.trailingAnchor constant:-18], [sleepSwitch61.centerYAnchor constraintEqualToAnchor:sleepRow61.centerYAnchor],
        [bookReadRow653.topAnchor constraintEqualToAnchor:sleepRow61.bottomAnchor constant:12], [bookReadRow653.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [bookReadRow653.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [bookReadRow653.heightAnchor constraintEqualToConstant:80],
        [bookReadSwitch653.trailingAnchor constraintEqualToAnchor:bookReadRow653.trailingAnchor constant:-18], [bookReadSwitch653.centerYAnchor constraintEqualToAnchor:bookReadRow653.centerYAnchor],
        [memberSignRow6524.topAnchor constraintEqualToAnchor:bookReadRow653.bottomAnchor constant:12], [memberSignRow6524.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [memberSignRow6524.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [memberSignRow6524.heightAnchor constraintEqualToConstant:80],
        [memberSignSwitch6524.trailingAnchor constraintEqualToAnchor:memberSignRow6524.trailingAnchor constant:-18], [memberSignSwitch6524.centerYAnchor constraintEqualToAnchor:memberSignRow6524.centerYAnchor],
        [memberSubPointRow6527.topAnchor constraintEqualToAnchor:memberSignRow6524.bottomAnchor constant:12], [memberSubPointRow6527.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [memberSubPointRow6527.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [memberSubPointRow6527.heightAnchor constraintEqualToConstant:80],
        [memberSubPointSw6527.trailingAnchor constraintEqualToAnchor:memberSubPointRow6527.trailingAnchor constant:-18], [memberSubPointSw6527.centerYAnchor constraintEqualToAnchor:memberSubPointRow6527.centerYAnchor],
        [memberSubCreditRow6527.topAnchor constraintEqualToAnchor:memberSubPointRow6527.bottomAnchor constant:12], [memberSubCreditRow6527.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [memberSubCreditRow6527.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [memberSubCreditRow6527.heightAnchor constraintEqualToConstant:80],
        [memberSubCreditSw6527.trailingAnchor constraintEqualToAnchor:memberSubCreditRow6527.trailingAnchor constant:-18], [memberSubCreditSw6527.centerYAnchor constraintEqualToAnchor:memberSubCreditRow6527.centerYAnchor],
        [memberSubWSignRow6527.topAnchor constraintEqualToAnchor:memberSubCreditRow6527.bottomAnchor constant:12], [memberSubWSignRow6527.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [memberSubWSignRow6527.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [memberSubWSignRow6527.heightAnchor constraintEqualToConstant:80],
        [memberSubWSignSw6527.trailingAnchor constraintEqualToAnchor:memberSubWSignRow6527.trailingAnchor constant:-18], [memberSubWSignSw6527.centerYAnchor constraintEqualToAnchor:memberSubWSignRow6527.centerYAnchor],
        [memberSubSTaskRow6527.topAnchor constraintEqualToAnchor:memberSubWSignRow6527.bottomAnchor constant:12], [memberSubSTaskRow6527.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [memberSubSTaskRow6527.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [memberSubSTaskRow6527.heightAnchor constraintEqualToConstant:80],
        [memberSubSTaskSw6527.trailingAnchor constraintEqualToAnchor:memberSubSTaskRow6527.trailingAnchor constant:-18], [memberSubSTaskSw6527.centerYAnchor constraintEqualToAnchor:memberSubSTaskRow6527.centerYAnchor],
        [memberSubWTaskRow6527.topAnchor constraintEqualToAnchor:memberSubSTaskRow6527.bottomAnchor constant:12], [memberSubWTaskRow6527.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [memberSubWTaskRow6527.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [memberSubWTaskRow6527.heightAnchor constraintEqualToConstant:80],
        [memberSubWTaskSw6527.trailingAnchor constraintEqualToAnchor:memberSubWTaskRow6527.trailingAnchor constant:-18], [memberSubWTaskSw6527.centerYAnchor constraintEqualToAnchor:memberSubWTaskRow6527.centerYAnchor],
        [sportsRouteRow690.topAnchor constraintEqualToAnchor:memberSubWTaskRow6527.bottomAnchor constant:12], [sportsRouteRow690.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [sportsRouteRow690.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [sportsRouteRow690.heightAnchor constraintEqualToConstant:80],
        [sportsRouteSwitch690.trailingAnchor constraintEqualToAnchor:sportsRouteRow690.trailingAnchor constant:-18], [sportsRouteSwitch690.centerYAnchor constraintEqualToAnchor:sportsRouteRow690.centerYAnchor],
        [stepReviveRow690.topAnchor constraintEqualToAnchor:sportsRouteRow690.bottomAnchor constant:12], [stepReviveRow690.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [stepReviveRow690.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [stepReviveRow690.heightAnchor constraintEqualToConstant:80],
        [stepReviveSwitch690.trailingAnchor constraintEqualToAnchor:stepReviveRow690.trailingAnchor constant:-18], [stepReviveSwitch690.centerYAnchor constraintEqualToAnchor:stepReviveRow690.centerYAnchor],
        [taskLiveRow.topAnchor constraintEqualToAnchor:stepReviveRow690.bottomAnchor constant:12], [taskLiveRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [taskLiveRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [taskLiveRow.heightAnchor constraintEqualToConstant:70],
        [diagPackRow.topAnchor constraintEqualToAnchor:taskLiveRow.bottomAnchor constant:12], [diagPackRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [diagPackRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [diagPackRow.heightAnchor constraintEqualToConstant:70],
        [energyOverviewRow.topAnchor constraintEqualToAnchor:diagPackRow.bottomAnchor constant:12], [energyOverviewRow.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [energyOverviewRow.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [energyOverviewRow.heightAnchor constraintEqualToConstant:70],
        [memberClaimLogRow6946.topAnchor constraintEqualToAnchor:energyOverviewRow.bottomAnchor constant:12], [memberClaimLogRow6946.leadingAnchor constraintEqualToAnchor:schedule.leadingAnchor], [memberClaimLogRow6946.trailingAnchor constraintEqualToAnchor:schedule.trailingAnchor], [memberClaimLogRow6946.heightAnchor constraintEqualToConstant:70],
        [memberClaimLogRow6946.bottomAnchor constraintEqualToAnchor:contentView.bottomAnchor constant:-24],
        [memGuardSwitch60.trailingAnchor constraintEqualToAnchor:memGuardRow.trailingAnchor constant:-18], [memGuardSwitch60.centerYAnchor constraintEqualToAnchor:memGuardRow.centerYAnchor],
        [vpnSwitch60.trailingAnchor constraintEqualToAnchor:vpnRow.trailingAnchor constant:-18], [vpnSwitch60.centerYAnchor constraintEqualToAnchor:vpnRow.centerYAnchor],
        [dailyTaskSwitch.trailingAnchor constraintEqualToAnchor:dailyTaskRow.trailingAnchor constant:-18], [dailyTaskSwitch.centerYAnchor constraintEqualToAnchor:dailyTaskRow.centerYAnchor],
        [nightSwitch.trailingAnchor constraintEqualToAnchor:nightRow.trailingAnchor constant:-18], [nightSwitch.centerYAnchor constraintEqualToAnchor:nightRow.centerYAnchor],
        [shutdownSwitch.trailingAnchor constraintEqualToAnchor:shutdownRow.trailingAnchor constant:-18], [shutdownSwitch.centerYAnchor constraintEqualToAnchor:shutdownRow.centerYAnchor],
        [captureSwitch.trailingAnchor constraintEqualToAnchor:captureRow.trailingAnchor constant:-18], [captureSwitch.centerYAnchor constraintEqualToAnchor:captureRow.centerYAnchor],
        
        [loveTreeSwitch.trailingAnchor constraintEqualToAnchor:loveTree.trailingAnchor constant:-18], [loveTreeSwitch.centerYAnchor constraintEqualToAnchor:loveTree.centerYAnchor],
        [earnSwitch.trailingAnchor constraintEqualToAnchor:earn.trailingAnchor constant:-18], [earnSwitch.centerYAnchor constraintEqualToAnchor:earn.centerYAnchor],
        [oceanSwitch.trailingAnchor constraintEqualToAnchor:ocean.trailingAnchor constant:-18], [oceanSwitch.centerYAnchor constraintEqualToAnchor:ocean.centerYAnchor],
        [oceanTasksSwitch.trailingAnchor constraintEqualToAnchor:oceanTasks.trailingAnchor constant:-18], [oceanTasksSwitch.centerYAnchor constraintEqualToAnchor:oceanTasks.centerYAnchor],
        [rewardSwitch.trailingAnchor constraintEqualToAnchor:reward.trailingAnchor constant:-18], [rewardSwitch.centerYAnchor constraintEqualToAnchor:reward.centerYAnchor],
        // v6.9.48: 绿洲乐园开关漏了贴右约束（默认落 (0,0) 跑到左侧盖住图标），补齐与其它行一致
        [leyuanSwitch.trailingAnchor constraintEqualToAnchor:leyuanTasks.trailingAnchor constant:-18], [leyuanSwitch.centerYAnchor constraintEqualToAnchor:leyuanTasks.centerYAnchor],
        [aiFishSwitch.trailingAnchor constraintEqualToAnchor:aiFish.trailingAnchor constant:-18], [aiFishSwitch.centerYAnchor constraintEqualToAnchor:aiFish.centerYAnchor],
        [dodoTasksSwitch.trailingAnchor constraintEqualToAnchor:dodoTasks.trailingAnchor constant:-18], [dodoTasksSwitch.centerYAnchor constraintEqualToAnchor:dodoTasks.centerYAnchor],
        [farmTasksSwitch.trailingAnchor constraintEqualToAnchor:farmTasks.trailingAnchor constant:-18], [farmTasksSwitch.centerYAnchor constraintEqualToAnchor:farmTasks.centerYAnchor],
        [goldenBeanSwitch.trailingAnchor constraintEqualToAnchor:goldenBean.trailingAnchor constant:-18], [goldenBeanSwitch.centerYAnchor constraintEqualToAnchor:goldenBean.centerYAnchor],
        [manorTasksSwitch.trailingAnchor constraintEqualToAnchor:manorTasks.trailingAnchor constant:-18], [manorTasksSwitch.centerYAnchor constraintEqualToAnchor:manorTasks.centerYAnchor],
        [antVillageSwitch.trailingAnchor constraintEqualToAnchor:antVillage.trailingAnchor constant:-18], [antVillageSwitch.centerYAnchor constraintEqualToAnchor:antVillage.centerYAnchor],
        [villageKickSwitch.trailingAnchor constraintEqualToAnchor:villageKick.trailingAnchor constant:-18], [villageKickSwitch.centerYAnchor constraintEqualToAnchor:villageKick.centerYAnchor],
        [patrolNewSwitch.trailingAnchor constraintEqualToAnchor:patrolNew.trailingAnchor constant:-18], [patrolNewSwitch.centerYAnchor constraintEqualToAnchor:patrolNew.centerYAnchor],
        [ecoLifeSwitch.trailingAnchor constraintEqualToAnchor:ecoLife.trailingAnchor constant:-18], [ecoLifeSwitch.centerYAnchor constraintEqualToAnchor:ecoLife.centerYAnchor],
    ]];
    afTintSwitches(contentView);
    // v6.5.41: 分组目录——用视图对象直接引用建立 7 组映射（编译器校验变量名，零字符串错配风险）
    // 53 张卡片全覆盖、无遗漏无重复；分组顺序沿用原始约束链顺序。
    self.afGroupViews6541 = @{
        @1: @[quietTipCard, speedCard, riskCooldown, quietWindow, loveTree, dailyTaskRow, taskOrderRow, nightRow, shutdownRow],
        @2: @[schedule, step, water, rainGrant, blacklist, reviveSettingsRow, earn, reward, leyuanTasks, patrolNew, ecoLife],
        @3: @[farmTasks, goldenBean, manorTasks, manorSettingsRow, antVillage, villageStallHours, villageKick, aikitchenRow620, sleepRow61],
        @4: @[ocean, oceanTasks, aiFish, dodoTasks],
        @5: @[sesameRow640, memberSignRow6524, memberSubPointRow6527, memberSubCreditRow6527, memberSubWSignRow6527, memberSubSTaskRow6527, memberSubWTaskRow6527],
        @6: @[donateRow, sportsBundleRow630, extClaimRow640, bookReadRow653, sportsRouteRow690, stepReviveRow690],
        @7: @[captureRow, captureLogRow, keepAliveRow, helpRow, taskLiveRow, diagPackRow, energyOverviewRow, memberClaimLogRow6946, manualRow, exportRiskRow, clearCacheRow, logLimitRow, checkUpdateRow, memGuardRow, vpnRow, adSpeedRow6922],
    };
    [self afApplyGroupFilter6541]; // v6.5.41: 分组模式下裁剪卡片并重建链式约束
    [self setupSettingsCardInteractions6538]; // v6.5.38: 覆盖层拖拽手势
    [self updateSettingsTopTip];
}

// v6.5.38 设置页卡片拖拽排序 —— 严格对照薛宇航3.3.2机制
// 关键：手势挂在 contentView(覆盖整张卡片列表)而非单个 UIButton 上，避免与 UIControl.touch 冲突
//       （老版 v6.5.16~18 把长按挂在 button 上，长按后 button 的 touchUpInside 仍触发 = "长按变开关"）。
//       用「抓点偏移 + 冻结槽位快照 + 槽位判定 + 独立自动滚动」替代老版的实时 frame + exchange，
//       根治"换位拉锯/松手回原位"。纯 UI 层，不发包、不碰任何功能判据与风控。
// v6.5.41: 按分组裁剪卡片并重建本组链式约束（全部模式 g=0 时不动原链，零回归）
// 关键：不动原始 53 行约束链源码；运行时先失效卡片级约束，再移除非本组卡片，
//       最后按本组顺序重建 leading/trailing/top 链与链尾 bottom（height 约束保留原样）。
- (void)afApplyGroupFilter6541 {
    NSInteger g = self.afGroupFilter6541;
    UIView *cv = self.settingsContentView;
    if (g <= 0 || !cv) return;
    NSArray<UIView *> *allow = self.afGroupViews6541[@(g)];
    if (!allow.count) return;
    self.title = self.afGroupTitle6541.length ? self.afGroupTitle6541 : @"功能设置";
    NSSet<UIView *> *allowSet = [NSSet setWithArray:allow];
    // v6.5.42: 按已保存的全局顺序恢复本组相对顺序（仅排本组，不跨组）
    NSArray<NSString *> *globalOrder6542 = [[NSUserDefaults standardUserDefaults] arrayForKey:@"AFSettingsOrderKeys"];
    if (globalOrder6542.count) {
        NSMutableArray<UIView *> *sorted6542 = [allow mutableCopy];
        [sorted6542 sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
            NSUInteger ia = [globalOrder6542 indexOfObject:a.accessibilityIdentifier];
            NSUInteger ib = [globalOrder6542 indexOfObject:b.accessibilityIdentifier];
            if (ia == NSNotFound) ia = 100000;
            if (ib == NSNotFound) ib = 100000;
            if (ia < ib) return NSOrderedAscending;
            if (ia > ib) return NSOrderedDescending;
            return NSOrderedSame;
        }];
        allow = sorted6542;
    }
    // 1) 失效 contentView 上所有「卡片级」约束（Top/Bottom/Leading/Trailing），
    //    保留 Height 约束（无 secondItem，卡片自身定值）与 contentView↔scrollView 的 5 条约束。
    for (NSLayoutConstraint *c in [cv.constraints copy]) {
        UIView *first = [c.firstItem isKindOfClass:UIView.class] ? (UIView *)c.firstItem : nil;
        if (!first || ![first.accessibilityIdentifier length]) continue;
        NSLayoutAttribute attr = c.firstAttribute;
        if (attr == NSLayoutAttributeTop || attr == NSLayoutAttributeBottom ||
            attr == NSLayoutAttributeLeading || attr == NSLayoutAttributeTrailing) {
            [c setActive:NO];
        }
    }
    // 2) 移除不属于本组的卡片，并失效其上残留的 height 约束
    for (UIView *sub in [cv.subviews copy]) {
        if (!sub.accessibilityIdentifier.length) continue;
        if ([allowSet containsObject:sub]) continue;
        for (NSLayoutConstraint *c in [cv.constraints copy]) {
            if (c.firstItem == sub || c.secondItem == sub) [c setActive:NO];
        }
        [sub removeFromSuperview];
    }
    // 3) 按本组顺序重建：leading/trailing 锚定 contentView（解耦对 schedule 的依赖）+ top 链 + 链尾 bottom
    NSMutableArray<NSLayoutConstraint *> *cons = [NSMutableArray array];
    UIView *prev = nil;
    for (UIView *card in allow) {
        [cons addObject:[card.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:16]];
        [cons addObject:[card.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-16]];
        [cons addObject:[card.topAnchor constraintEqualToAnchor:(prev ? prev.bottomAnchor : cv.topAnchor) constant:(prev ? 12 : 14)]];
        prev = card;
    }
    if (prev) [cons addObject:[prev.bottomAnchor constraintEqualToAnchor:cv.bottomAnchor constant:-24]];
    [NSLayoutConstraint activateConstraints:cons];
    [cv layoutIfNeeded];
    self.settingsCards = [allow mutableCopy];
}

- (void)setupSettingsCardInteractions6538 {
    if (!self.settingsContentView) return;
    // v6.5.42: 分组页也挂长按手势，支持同组内拖拽排序（禁止跨组，见 handleSettingsCardPress6538）
    // v6.5.39: 清理 v6.5.16~18 遗留的旧顺序（v6.5.19 删除时未清），避免旧标题干扰首次打开
    // v6.5.42: 改为「仅首次清理一次」——原实现每次进入设置页都清 key，会把用户上次拖拽保存的顺序抹掉；
    //   且分组页(g>0)绝不清理，否则会破坏已存的全量组内顺序。
    if (self.afGroupFilter6541 <= 0) {
        NSUserDefaults *ud6542 = [NSUserDefaults standardUserDefaults];
        if (![ud6542 boolForKey:@"AFSettingsOrderLegacyCleaned6542"]) {
            [ud6542 removeObjectForKey:@"AFSettingsOrderKeys"];
            [ud6542 setBool:YES forKey:@"AFSettingsOrderLegacyCleaned6542"];
            [ud6542 synchronize];
        }
    }
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleSettingsCardPress6538:)];
    lp.minimumPressDuration = 0.5;
    // v6.5.40: 关键修复——UILongPressGestureRecognizer.allowableMovement 默认仅 10pt，
    // 手指稍一拖动就 Failed，导致"长按没反应/卡片不动"（v6.5.16 当年就踩过此坑并放大到 CGFLOAT_MAX，
    // v6.5.38 重写时漏掉）。放大后长按期间手指可自由移动，配合 StateBegan 禁用 scrollView pan 完成拖拽。
    lp.allowableMovement = CGFLOAT_MAX;
    lp.delegate = (id< UIGestureRecognizerDelegate >)self; // 与 scrollView pan 共存判定
    [self.settingsContentView addGestureRecognizer:lp];
}

// v6.5.40: 薛宇航 shouldReceiveTouch / gestureRecognizerShouldBegin 等价——
// 只让长按在真实卡片区域内起手，落在卡片间隙/空白处不接收，也不干扰子控件短按点击
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if (![gestureRecognizer isKindOfClass:UILongPressGestureRecognizer.class]) return YES;
    CGPoint pt = [touch locationInView:self.settingsContentView];
    for (UIView *card in self.settingsCards) {
        if (CGRectContainsPoint(card.frame, pt)) return YES;
    }
    return NO;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (![gestureRecognizer isKindOfClass:UILongPressGestureRecognizer.class]) return YES;
    CGPoint pt = [gestureRecognizer locationInView:self.settingsContentView];
    for (UIView *card in self.settingsCards) {
        if (CGRectContainsPoint(card.frame, pt)) return YES;
    }
    return NO;
}

// 允许长按手势与 contentView 上其它手势共存（不与子控件 tap 互斥，短按仍走 button 点击）
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}

// v6.5.42: 卡片所属组号（1..7，基于视图对象引用映射，0=未知）
- (NSInteger)afGroupOfCard6542:(UIView *)card {
    for (NSNumber *g in self.afGroupViews6541) {
        if ([self.afGroupViews6541[g] containsObject:card]) return g.integerValue;
    }
    return 0;
}

// v6.5.42: 按组块稳定排序（同组相对顺序保留、组间先后固定），杜绝跨组混排
- (NSArray<UIView *> *)afSortCardsByGroup6542:(NSArray<UIView *> *)cards {
    NSMutableArray<UIView *> *out = [NSMutableArray array];
    for (NSInteger g = 1; g <= 7; g++) {
        NSArray<UIView *> *grp = self.afGroupViews6541[@(g)];
        if (!grp.count) continue;
        NSSet<UIView *> *grpSet = [NSSet setWithArray:grp];
        for (UIView *c in cards) if ([grpSet containsObject:c]) [out addObject:c];
    }
    NSMutableSet<UIView *> *known = [NSMutableSet set];
    for (NSArray<UIView *> *grp in self.afGroupViews6541.allValues) [known addObjectsFromArray:grp];
    for (UIView *c in cards) if (![known containsObject:c]) [out addObject:c];
    return out;
}

// viewDidLayoutSubviews 里按 saved 顺序重建（薛宇航 afApplySettingsOrder 等价）
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // v6.5.41: 分组目录页跳过全局顺序重建，避免与裁剪后的分组链冲突
    if (self.afGroupFilter6541 > 0) return;
    if (!self.settingsContentView || self.settingsOrderInitialized6538) return;
    if (self.settingsContentView.bounds.size.height <= 1) return;
    NSMutableArray<UIView *> *cards = [NSMutableArray array];
    for (UIView *sub in self.settingsContentView.subviews) {
        if (sub.accessibilityIdentifier.length > 0) [cards addObject:sub];
    }
    if (!cards.count) return;
    [cards sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        if (a.frame.origin.y < b.frame.origin.y) return NSOrderedAscending;
        if (a.frame.origin.y > b.frame.origin.y) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    self.settingsCards = cards;
    self.settingsOrderInitialized6538 = YES;
    NSArray<NSString *> *saved = [[NSUserDefaults standardUserDefaults] arrayForKey:@"AFSettingsOrderKeys"];
    if (saved.count) {
        NSMutableArray<UIView *> *ordered = [cards mutableCopy];
        [ordered sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
            NSUInteger ia = [saved indexOfObject:a.accessibilityIdentifier];
            NSUInteger ib = [saved indexOfObject:b.accessibilityIdentifier];
            if (ia == NSNotFound) ia = 100000;
            if (ib == NSNotFound) ib = 100000;
            if (ia < ib) return NSOrderedAscending;
            if (ia > ib) return NSOrderedDescending;
            return NSOrderedSame;
        }];
        // v6.5.42: 按组块稳定归位，禁止跨组混排（同组内已保存的相对顺序保留）
        self.settingsCards = [[self afSortCardsByGroup6542:ordered] mutableCopy];
        [self rebuildSettingsOrderConstraints6538Animated:NO];
    }
}

// 按 settingsCards 顺序重建链式 top/bottom 约束
- (void)rebuildSettingsOrderConstraints6538Animated:(BOOL)animated {
    if (!self.settingsContentView || !self.settingsCards.count) return;
    NSMutableArray<NSLayoutConstraint *> *toRemove = [NSMutableArray array];
    for (NSLayoutConstraint *c in self.settingsContentView.constraints) {
        UIView *first = [c.firstItem isKindOfClass:UIView.class] ? (UIView *)c.firstItem : nil;
        if (!first || ![self.settingsCards containsObject:first]) continue;
        if (c.firstAttribute == NSLayoutAttributeTop) [toRemove addObject:c];
        else if (c.firstAttribute == NSLayoutAttributeBottom && c.secondItem == self.settingsContentView) [toRemove addObject:c];
    }
    [NSLayoutConstraint deactivateConstraints:toRemove];
    [self.settingsContentView removeConstraints:toRemove];
    NSMutableArray<NSLayoutConstraint *> *newCons = [NSMutableArray array];
    UIView *prev = nil;
    for (UIView *card in self.settingsCards) {
        CGFloat topConst = prev ? 12 : 14;
        NSLayoutConstraint *top = [card.topAnchor constraintEqualToAnchor:(prev ? prev.bottomAnchor : self.settingsContentView.topAnchor) constant:topConst];
        [newCons addObject:top];
        prev = card;
    }
    if (prev) [newCons addObject:[prev.bottomAnchor constraintEqualToAnchor:self.settingsContentView.bottomAnchor constant:-24]];
    [NSLayoutConstraint activateConstraints:newCons];
    if (animated) {
        [UIView animateWithDuration:0.18 animations:^{ [self.settingsContentView layoutIfNeeded]; }];
    } else {
        [self.settingsContentView layoutIfNeeded];
    }
}

// v6.5.42: 全局顺序基准——已保存的全量顺序优先（须覆盖全部卡片），否则用 7 组拼接的默认顺序
- (NSMutableArray<NSString *> *)afSettingsGlobalOrderBaseline6542 {
    NSMutableArray<NSString *> *def = [NSMutableArray array];
    for (NSInteger g = 1; g <= 7; g++) {
        for (UIView *card in self.afGroupViews6541[@(g)] ?: @[]) {
            if (card.accessibilityIdentifier.length) [def addObject:card.accessibilityIdentifier];
        }
    }
    NSArray *saved = [[NSUserDefaults standardUserDefaults] arrayForKey:@"AFSettingsOrderKeys"];
    if (saved.count == def.count) {
        NSMutableSet<NSString *> *defSet = [NSSet setWithArray:def];
        NSMutableArray<NSString *> *merged = [NSMutableArray array];
        for (id k in saved) {
            if ([k isKindOfClass:NSString.class] && [defSet containsObject:k] && ![merged containsObject:k]) {
                [merged addObject:k];
            }
        }
        if (merged.count == def.count) return merged;
    }
    return def;
}

// 保存顺序（薛宇航 afSaveSettingsOrderFromStack 等价）
// v6.5.42: 分组模式下仅把本组新顺序替换回全局顺序中本组原有槽位，其余 6 组原样保留，禁止跨组覆盖
- (void)saveSettingsCardOrder6538 {
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    for (UIView *card in self.settingsCards) {
        if (card.accessibilityIdentifier.length) [keys addObject:card.accessibilityIdentifier];
    }
    if (!keys.count) return;
    if (self.afGroupFilter6541 > 0) {
        NSMutableArray<NSString *> *global = [self afSettingsGlobalOrderBaseline6542];
        NSSet<NSString *> *groupSet = [NSSet setWithArray:keys];
        NSMutableArray<NSString *> *merged = [NSMutableArray array];
        NSUInteger gi = 0;
        for (NSString *k in global) {
            if ([groupSet containsObject:k]) {
                if (gi < keys.count) [merged addObject:keys[gi++]];
            } else {
                [merged addObject:k];
            }
        }
        while (gi < keys.count) [merged addObject:keys[gi++]];
        keys = merged;
    }
    [[NSUserDefaults standardUserDefaults] setObject:keys forKey:@"AFSettingsOrderKeys"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

// 冻结当前卡片槽位快照（薛宇航 snapshots 等价）—— 换位判定基于快照，避免约束重建后的 frame 抖动反馈
- (void)freezeDragSlotFrames6538 {
    NSMutableArray *frames = [NSMutableArray array];
    for (UIView *card in self.settingsCards) {
        [frames addObject:[NSValue valueWithCGRect:card.frame]];
    }
    self.afDragSlotFrames = frames;
}

// 边缘自动滚动 timer tick（薛宇航 afSettingsReorderAutoScrollTick 等价）
- (void)afDragAutoScrollTick6538 {
    if (!self.afDraggingCard) { [self stopDragAutoScroll6538]; return; }
    UIScrollView *sv = self.settingsScrollView;
    CGPoint p = self.afDragAutoScrollTouchPoint;
    CGFloat scrollY = sv.contentOffset.y;
    CGFloat viewH = sv.bounds.size.height;
    CGFloat newY = scrollY;
    if (p.y < scrollY + 90) newY = MAX(0, scrollY - 12);
    else if (p.y > scrollY + viewH - 110) newY = MIN(MAX(0, sv.contentSize.height - viewH), scrollY + 12);
    if (newY != scrollY) [sv setContentOffset:CGPointMake(0, newY) animated:NO];
}

- (void)startDragAutoScroll6538WithPoint:(CGPoint)contentPoint {
    [self stopDragAutoScroll6538];
    self.afDragAutoScrollTouchPoint = contentPoint;
    self.afDragAutoScrollTimer = [NSTimer scheduledTimerWithTimeInterval:0.06 target:self selector:@selector(afDragAutoScrollTick6538) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:self.afDragAutoScrollTimer forMode:NSRunLoopCommonModes];
}

- (void)stopDragAutoScroll6538 {
    if (self.afDragAutoScrollTimer) {
        [self.afDragAutoScrollTimer invalidate];
        self.afDragAutoScrollTimer = nil;
    }
}

// 手势主处理（薛宇航 afHandleSettingsReorder / afUpdateSettingsReorderAtTouchPoint 等价）
- (void)handleSettingsCardPress6538:(UILongPressGestureRecognizer *)gesture {
    CGPoint contentPt = [gesture locationInView:self.settingsContentView];
    if (gesture.state == UIGestureRecognizerStateBegan) {
        // 命中：手指落在哪张卡片上就拖哪张（用实时 frame 命中一次即可）
        UIView *hit = nil;
        for (UIView *card in self.settingsCards) {
            if (CGRectContainsPoint(card.frame, contentPt)) { hit = card; break; }
        }
        if (!hit) return; // 落在卡片间隙/空白处不启动拖拽
        self.afDraggingCard = hit;
        self.afDragMoved = NO;
        self.afDidReorder6538 = NO;
        self.afDragStartContentPoint = contentPt;
        self.afDragGrabOffsetY = contentPt.y - CGRectGetMinY(hit.frame);
        self.afDragSlot = [self.settingsCards indexOfObject:hit];
        [self freezeDragSlotFrames6538];
        // 长按成立即禁用 scrollView pan（薛宇航机制），松手/取消恢复；短按滑动仍可正常滚动
        self.settingsScrollView.panGestureRecognizer.enabled = NO;
        [self.settingsContentView bringSubviewToFront:hit];
        [UIView animateWithDuration:0.14 animations:^{
            hit.transform = CGAffineTransformMakeScale(1.03, 1.03);
            hit.layer.shadowOpacity = 0.26;
            hit.layer.shadowRadius = 18;
        }];
        [self startDragAutoScroll6538WithPoint:contentPt];
        return;
    }
    if (!self.afDraggingCard) return;
    if (gesture.state == UIGestureRecognizerStateChanged) {
        UIView *moving = self.afDraggingCard;
        // 跟手位移用 contentView 坐标（与冻结快照同坐标系，扣掉抓点偏移）
        CGFloat dy = contentPt.y - self.afDragStartContentPoint.y;
        CGFloat dx = contentPt.x - self.afDragStartContentPoint.x;
        if (fabs(dx) + fabs(dy) > 8.0) self.afDragMoved = YES;
        moving.transform = CGAffineTransformConcat(CGAffineTransformMakeScale(1.03, 1.03), CGAffineTransformMakeTranslation(dx, dy));
        // 更新自动滚动触点（NSTimer.userInfo 只读，改为把触点存进属性供 tick 读取）
        self.afDragAutoScrollTouchPoint = contentPt;
        // 槽位判定：手指落点(fingerY) 与冻结快照各槽中心比较（薛宇航 slot 机制）
        //   用手指位置而非被拖卡片视觉位置，避免与自身 frame 重叠造成拉锯。
        NSUInteger fromSlot = [self.settingsCards indexOfObject:moving];
        NSUInteger targetSlot = fromSlot;
        NSArray *frames = self.afDragSlotFrames;
        for (NSUInteger i = 0; i < frames.count; i++) {
            CGRect fr = [frames[i] CGRectValue];
            if (contentPt.y >= CGRectGetMinY(fr) && contentPt.y <= CGRectGetMaxY(fr)) {
                targetSlot = i;
                break;
            }
        }
        // v6.5.42: 禁止跨组拖拽——目标槽卡片与拖动卡片必须同组，否则忽略本次换位
        if (targetSlot != fromSlot && targetSlot < self.settingsCards.count) {
            UIView *targetCard = self.settingsCards[targetSlot];
            if ([self afGroupOfCard6542:targetCard] != [self afGroupOfCard6542:moving]) {
                targetSlot = fromSlot;
            }
        }
        if (targetSlot != fromSlot && targetSlot < self.settingsCards.count) {
            [self.settingsCards removeObjectAtIndex:fromSlot];
            [self.settingsCards insertObject:moving atIndex:targetSlot];
            self.afDidReorder6538 = YES;
            // 重排后重置抓点基准，冻结新快照，避免下一帧继续判定造成拉锯
            self.afDragStartContentPoint = contentPt;
            self.afDragGrabOffsetY = self.afDragGrabOffsetY; // 保持不变，视觉连续
            [self rebuildSettingsOrderConstraints6538Animated:NO];
            [self freezeDragSlotFrames6538];
            moving.transform = CGAffineTransformMakeScale(1.03, 1.03);
        }
        return;
    }
    if (gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled || gesture.state == UIGestureRecognizerStateFailed) {
        UIView *ending = self.afDraggingCard;
        self.afDraggingCard = nil;
        self.settingsScrollView.panGestureRecognizer.enabled = YES;
        [self stopDragAutoScroll6538];
        self.afDragSlotFrames = nil;
        if (ending) {
            [UIView animateWithDuration:0.18 animations:^{
                ending.transform = CGAffineTransformIdentity;
                ending.layer.shadowOpacity = 0.10;
                ending.layer.shadowRadius = 14;
            }];
        }
        if (self.afDidReorder6538) {
            [self saveSettingsCardOrder6538];
            afShowToast(@"卡片顺序已保存");
        } else if (!self.afDragMoved && ending) {
            [self showExplanationForSettingsCard6538:ending]; // 短按弹说明，单击照常触发 button
        }
        // 拖过但未换位：静默复位
        self.afDidReorder6538 = NO;
        return;
    }
}

// 短按卡片弹说明（薛宇航"长按不动弹出该卡说明"等价；拖动过则不弹）
- (void)showExplanationForSettingsCard6538:(UIView *)card {
    NSString *title = card.accessibilityIdentifier.length ? card.accessibilityIdentifier : @"卡片说明";
    NSString *body = card.accessibilityLabel.length ? card.accessibilityLabel : @"长按卡片可拖动排序，松手自动保存顺序。";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"说明 · %@", title]
                                                                   message:[NSString stringWithFormat:@"%@\n\n提示：长按卡片拖动可调整顺序（靠近上下边缘自动滚动），松手自动保存。", body]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (UIButton *)settingsButtonWithTitle:(NSString *)title detail:(NSString *)detail icon:(NSString *)icon action:(SEL)action showChevron:(BOOL)showChevron {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    afGlassCard(button, 18);
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.accessibilityIdentifier = title;
    button.accessibilityLabel = [NSString stringWithFormat:@"%@：%@", title, detail ?: @""];
    if (action) [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];

    UIView *iconBadge = [[UIView alloc] init];
    iconBadge.backgroundColor = afAlpha(afAccentGreen(), 0.14);
    iconBadge.layer.cornerRadius = 13;
    iconBadge.layer.borderWidth = 1;
    iconBadge.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.65].CGColor;
    iconBadge.userInteractionEnabled = NO;
    iconBadge.translatesAutoresizingMaskIntoConstraints = NO;

    UIImageView *image = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:icon]];
    image.tintColor = afDeepTeal();
    image.contentMode = UIViewContentModeScaleAspectFit;
    image.userInteractionEnabled = NO;
    image.translatesAutoresizingMaskIntoConstraints = NO;
    [iconBadge addSubview:image];

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = title;
    titleLabel.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
    titleLabel.textColor = afInkColor();
    titleLabel.userInteractionEnabled = NO;
    titleLabel.tag = 1004;
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *detailLabel = [[UILabel alloc] init];
    detailLabel.text = detail;
    detailLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
    detailLabel.textColor = afMutedColor();
    detailLabel.userInteractionEnabled = NO;
    detailLabel.translatesAutoresizingMaskIntoConstraints = NO;
    detailLabel.tag = 1002;
    detailLabel.numberOfLines = 2;
    detailLabel.adjustsFontSizeToFitWidth = YES;
    detailLabel.minimumScaleFactor = 0.75;

    UIImageView *chevron = (showChevron && action) ? [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]] : nil;
    chevron.tintColor = afAlpha(afMutedColor(), 0.6);
    chevron.userInteractionEnabled = NO;
    chevron.translatesAutoresizingMaskIntoConstraints = NO;

    [button addSubview:iconBadge]; [button addSubview:titleLabel]; [button addSubview:detailLabel]; if (chevron) [button addSubview:chevron];
    [NSLayoutConstraint activateConstraints:@[
        [iconBadge.leadingAnchor constraintEqualToAnchor:button.leadingAnchor constant:14],
        [iconBadge.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],
        [iconBadge.widthAnchor constraintEqualToConstant:36],
        [iconBadge.heightAnchor constraintEqualToConstant:36],
        [image.centerXAnchor constraintEqualToAnchor:iconBadge.centerXAnchor],
        [image.centerYAnchor constraintEqualToAnchor:iconBadge.centerYAnchor],
        [image.widthAnchor constraintEqualToConstant:19],
        [image.heightAnchor constraintEqualToConstant:19],
        [titleLabel.topAnchor constraintEqualToAnchor:button.topAnchor constant:12],
        [titleLabel.leadingAnchor constraintEqualToAnchor:iconBadge.trailingAnchor constant:12],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:button.trailingAnchor constant:-76],
        [detailLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:3],
        [detailLabel.leadingAnchor constraintEqualToAnchor:titleLabel.leadingAnchor],
        [detailLabel.trailingAnchor constraintLessThanOrEqualToAnchor:button.trailingAnchor constant:-76],
    ]];
    if (chevron) [NSLayoutConstraint activateConstraints:@[[chevron.trailingAnchor constraintEqualToAnchor:button.trailingAnchor constant:-16], [chevron.centerYAnchor constraintEqualToAnchor:button.centerYAnchor]]];
    return button;
}

- (UIButton *)settingsButtonWithTitle:(NSString *)title detail:(NSString *)detail icon:(NSString *)icon action:(SEL)action {
    return [self settingsButtonWithTitle:title detail:detail icon:icon action:action showChevron:YES];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSString *quietDesc = [AntForestManager.sharedInstance quietWindowsDescription];
    if (self.quietTipLabel) {
        self.quietTipLabel.text = [NSString stringWithFormat:@"能量优先静默期（共三段可开关）：每日 %@ 暂停任务域，优先收取能量；其余时段按设定时刻自动执行。点击卡片查看使用说明。", quietDesc];
    }
    if (self.quietWindowButton) {
        UILabel *detailLabel = (UILabel *)[self.quietWindowButton viewWithTag:1002];
        if (detailLabel) {
            detailLabel.text = [NSString stringWithFormat:@"当前 %@；点击自定义三段起止时刻与开关，留空即停用", quietDesc];
        }
    }
    [self updateLoveTreeButtonDetail];
    [self updateVillageStallHoursDetail];
    [self updateRiskCooldownButtonAppearance];
    [self updateSettingsTopTip];
    [self updateShutdownRowDetail];
    if (self.dailyTasksSwitch) self.dailyTasksSwitch.on = AntForestManager.sharedInstance.enableDailyTasks;
    if (self.lateNightSwitch) self.lateNightSwitch.on = AntForestManager.sharedInstance.enableLateNightThrottle;
    if (self.shutdownSwitch) self.shutdownSwitch.on = AntForestManager.sharedInstance.enableScheduledGlobalShutdown;
    if (self.logLimitRowButton) {
        UILabel *detailLabel = (UILabel *)[self.logLimitRowButton viewWithTag:1002];
        if (detailLabel) detailLabel.text = [NSString stringWithFormat:@"当前保留 %ld 条运行日志（可选 100–1000 条）", (long)AntForestManager.sharedInstance.logRetentionLimit];
    }
    if (self.rainGrantButton) {
        UILabel *detailLabel = (UILabel *)[self.rainGrantButton viewWithTag:1002];
        if (detailLabel) {
            NSUInteger rainGrantCount = AntForestManager.sharedInstance.energyRainGrantFriends.count;
            detailLabel.text = [NSString stringWithFormat:@"已选 %lu 位好友；森林首页后台满分收能量雨，仅向已选好友赠送以获第 2 场（未选不送）", (unsigned long)rainGrantCount];
        }
    }
    if (self.manorSettingsRowButton) {
        UILabel *detailLabel = (UILabel *)[self.manorSettingsRowButton viewWithTag:1002];
        if (detailLabel) detailLabel.text = [self manorSettingsDetailText];
    }
    if (self.reviveSettingsRowButton) {
        UILabel *detailLabel = (UILabel *)[self.reviveSettingsRowButton viewWithTag:1002];
        if (detailLabel) detailLabel.text = [self reviveSettingsDetailText];
    }
}
- (void)handleTopTipTapped {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    if (!mgr.enableDailyTasks) {
        mgr.enableDailyTasks = YES;
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"enableDailyTasks"];
        [NSUserDefaults.standardUserDefaults synchronize];
        if (self.dailyTasksSwitch) self.dailyTasksSwitch.on = YES;
        [mgr recordStage:@"任务总闸 · 已开启（16 项日常任务恢复按各开关运行）"];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"AFDailyTasksChanged" object:nil];
        [self updateSettingsTopTip];
        afShowToast(@"任务总闸已开启");
        return;
    }
    afPushCard(self, [[AntForestHelpPanel alloc] init]);
}

- (void)updateSettingsTopTip {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    UIView *card = self.tipCardView;
    if (!card) return;
    UIImageView *icon = (UIImageView *)[card viewWithTag:1009];
    BOOL gateOff = !mgr.enableDailyTasks;
    if (gateOff) {
        card.backgroundColor = [UIColor colorWithRed:1.0 green:0.58 blue:0.0 alpha:0.18];
        icon.tintColor = UIColor.systemOrangeColor;
        self.quietTipLabel.textColor = UIColor.systemOrangeColor;
        self.quietTipLabel.text = @"任务总闸已关闭，下方 16 项任务开关暂不生效 · 点此开启";
        card.accessibilityLabel = @"任务总闸：点击直接开启 16 项日常任务。";
    } else {
        card.backgroundColor = afAlpha(afAccentGreen(), 0.13);
        icon.tintColor = afDeepTeal();
        self.quietTipLabel.textColor = afInkColor();
        self.quietTipLabel.text = [NSString stringWithFormat:@"能量优先静默期（共三段可开关）：每日 %@ 暂停任务域，优先收取能量；其余时段按设定时刻自动执行。点击卡片查看使用说明。", [mgr quietWindowsDescription]];
        card.accessibilityLabel = @"顶部提示卡：当前任务总闸已开启。点击打开使用说明。任务类开关需任务总闸与全局自动化开启，且不在静默时段内才生效。";
    }
}

- (void)toggleDailyTasks:(UISwitch *)sender {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    mgr.enableDailyTasks = sender.on;
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableDailyTasks"];
    [NSUserDefaults.standardUserDefaults synchronize];
    [mgr recordStage:[NSString stringWithFormat:@"任务总闸 · 已%@", sender.on ? @"开启" : @"关闭"]];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"AFDailyTasksChanged" object:nil];
    [self updateSettingsTopTip];
    afShowToast(sender.on ? @"任务总闸已开启" : @"任务总闸已关闭，16 项任务暂停");
}

- (void)toggleLateNightThrottle:(UISwitch *)sender {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    mgr.enableLateNightThrottle = sender.on;
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableLateNightThrottle"];
    [NSUserDefaults.standardUserDefaults synchronize];
    [mgr recordStage:[NSString stringWithFormat:@"设置 · 夜间降频已%@", sender.on ? @"开启" : @"关闭"]];
    afShowToast(sender.on ? @"夜间降频已开启" : @"夜间降频已关闭");
}

- (void)toggleScheduledGlobalShutdown:(UISwitch *)sender {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    mgr.enableScheduledGlobalShutdown = sender.on;
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableScheduledGlobalShutdown"];
    [NSUserDefaults.standardUserDefaults synchronize];
    if (sender.on) [mgr startScheduledGlobalShutdownTimer];
    [mgr recordStage:[NSString stringWithFormat:@"定时关闭 · 用户已%@（每日 %@）", sender.on ? @"开启" : @"关闭", mgr.scheduledGlobalShutdownTime ?: @"23:00"]];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"AFQuickSwitchStateChanged" object:nil];
    [self updateShutdownRowDetail];
    afShowToast(sender.on ? [NSString stringWithFormat:@"定时关闭已开启（每日 %@）", mgr.scheduledGlobalShutdownTime ?: @"23:00"] : @"定时关闭已关闭");
}

- (void)updateShutdownRowDetail {
    if (!self.shutdownRowButton) return;
    UILabel *detailLabel = (UILabel *)[self.shutdownRowButton viewWithTag:1002];
    if (detailLabel) detailLabel.text = [AntForestManager.sharedInstance scheduledGlobalShutdownStatusText];
}

- (void)showScheduledShutdownTimePicker {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    afPresentTimePicker(self, @"定时关闭全局自动化", mgr.scheduledGlobalShutdownTime ?: @"23:00", ^(NSString *newTime) {
        mgr.scheduledGlobalShutdownTime = newTime;
        [NSUserDefaults.standardUserDefaults setObject:newTime forKey:@"scheduledGlobalShutdownTime"];
        [NSUserDefaults.standardUserDefaults removeObjectForKey:@"lastScheduledGlobalShutdownDay"];
        [NSUserDefaults.standardUserDefaults synchronize];
        [mgr startScheduledGlobalShutdownTimer];
        [mgr recordStage:[NSString stringWithFormat:@"定时关闭 · 时间已修改为 %@", newTime]];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"AFQuickSwitchStateChanged" object:nil];
        [self updateShutdownRowDetail];
        afShowToast([NSString stringWithFormat:@"已设置每日 %@ 自动关闭", newTime]);
    });
}

- (void)showManorSettings { afPushCard(self, [[AntForestManorSettingsPanel alloc] init]); }
- (void)showReviveSettings { afPushCard(self, [[AntForestReviveSettingsPanel alloc] init]); }
- (void)showKeepAliveCenter { afPushCard(self, [[AFKeepAliveCenterPanel alloc] init]); }
- (void)showHelp { afPushCard(self, [[AntForestHelpPanel alloc] init]); }
- (void)showSerialLivePanel6943 { afPushCard(self, [[AFSerialLivePanel6943 alloc] init]); }
- (void)showDiagnosticPack6943 { afPushCard(self, [[AFDiagnosticPackPanel6943 alloc] init]); }
- (void)showEnergyOverviewPanel6945 { afPushCard(self, [[AFEnergyOverviewPanel6945 alloc] init]); }
- (void)showMemberClaimLog6946 { afPushCard(self, [[AFMemberClaimLogPanel6946 alloc] init]); }
- (void)showManualPanel { afPushCard(self, [[AntForestManualPanel alloc] init]); }

- (void)exportRiskCooldown {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    NSString *text = [mgr riskCooldownExportText];
    afCopyTextWithToast(text, @"风控冷却信息已复制");
    [mgr recordStage:@"风控 · 已导出冷却状态排查文本到剪贴板"];
}

- (void)showClearFriendCacheConfirm {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空当前账号好友缓存？"
                                                                   message:@"会清空当前账号保存的好友昵称、能量球、排行榜缓存，以及浇水/能量雨好友勾选名单；浇水次数记录与今日统计保留。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"清空当前账号缓存" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        [AntForestManager.sharedInstance clearCurrentAccountFriendCache];
        afShowToast(@"已清空当前账号好友缓存");
        if (weakSelf.rainGrantButton) {
            UILabel *detailLabel = (UILabel *)[weakSelf.rainGrantButton viewWithTag:1002];
            if (detailLabel) detailLabel.text = @"已选 0 位好友；森林首页后台满分收能量雨，仅向已选好友赠送以获第 2 场（未选不送）";
        }
        [weakSelf.view setNeedsLayout];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

// v6.5.84: 同时检查知遥原版与本人插件两边 GitHub Releases 并分别展示（任一方失败不影响另一方）
- (void)checkPluginUpdates {
    afShowToast(@"正在检查知遥与本人仓库更新...");
    __weak typeof(self) weakSelf = self;
    [[AntForestManager sharedInstance] checkBothReposUpdatesWithCompletion:^(NSDictionary *mine, NSDictionary *zhiyao) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        NSString *cur = [[AntForestManager sharedInstance] currentPluginVersion];
        NSMutableString *msg = [NSMutableString string];
        // 本人插件
        [msg appendString:@"【我的插件 · omega111112/AntForestPort】\n"];
        NSString *mErr = mine[@"error"];
        if (mErr.length) {
            [msg appendFormat:@"查询失败：%@\n", mErr];
        } else {
            NSString *mTag = mine[@"tag"] ?: @"";
            NSString *mPub = mine[@"published"] ?: @"";
            BOOL mNew = [mine[@"hasUpdate"] boolValue];
            [msg appendFormat:@"当前 v%@ · 最新 %@%@%@\n", cur,
             (mTag.length ? mTag : @"暂无发布"),
             (mPub.length ? [NSString stringWithFormat:@"（%@）", mPub] : @""),
             (mTag.length ? (mNew ? @" · 有新版本" : @" · 已是最新") : @"")];
            NSString *mBody = mine[@"body"] ?: @"";
            if (mBody.length) {
                [msg appendFormat:@"更新说明：%@\n", (mBody.length > 160 ? [[mBody substringToIndex:160] stringByAppendingString:@"..."] : mBody)];
            }
        }
        [msg appendString:@"\n"];
        // 知遥原版
        [msg appendString:@"【知遥原版 · linjianyi1998/AntForest-ZhiYao】\n"];
        NSString *zErr = zhiyao[@"error"];
        if (zErr.length) {
            [msg appendFormat:@"查询失败：%@\n", zErr];
        } else {
            NSString *zTag = zhiyao[@"tag"] ?: @"";
            NSString *zPub = zhiyao[@"published"] ?: @"";
            BOOL zNew = [zhiyao[@"hasUpdate"] boolValue];
            [msg appendFormat:@"最新 %@%@%@\n", (zTag.length ? zTag : @"暂无发布"),
             (zPub.length ? [NSString stringWithFormat:@"（%@）", zPub] : @""),
             (zTag.length ? (zNew ? @" · 有更新" : @" · 无新版本") : @"")];
            NSString *zBody = zhiyao[@"body"] ?: @"";
            if (zBody.length) {
                [msg appendFormat:@"更新说明：%@\n", (zBody.length > 160 ? [[zBody substringToIndex:160] stringByAppendingString:@"..."] : zBody)];
            }
        }
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"检查更新 · 知遥 / 我的插件" message:msg preferredStyle:UIAlertControllerStyleAlert];
        NSString *mUrl = mine[@"downloadUrl"] ?: mine[@"pageUrl"];
        NSString *zUrl = zhiyao[@"pageUrl"];
        if ([mUrl isKindOfClass:NSString.class] && mUrl.length) {
            [alert addAction:[UIAlertAction actionWithTitle:@"前往我的插件" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
                NSURL *u = [NSURL URLWithString:mUrl];
                if (u) [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
            }]];
        }
        if ([zUrl isKindOfClass:NSString.class] && zUrl.length) {
            [alert addAction:[UIAlertAction actionWithTitle:@"前往知遥原版" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
                NSURL *u = [NSURL URLWithString:zUrl];
                if (u) [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
            }]];
        }
        if ([mUrl isKindOfClass:NSString.class] && mUrl.length) {
            [alert addAction:[UIAlertAction actionWithTitle:@"复制我的下载链接" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
                [UIPasteboard generalPasteboard].string = mUrl;
                afShowToast(@"已复制我的插件下载链接");
            }]];
        }
        [alert addAction:[UIAlertAction actionWithTitle:@"稍后" style:UIAlertActionStyleCancel handler:nil]];
        [strongSelf presentViewController:alert animated:YES completion:nil];
    }];
}

- (void)showLogRetentionPicker {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    NSArray<NSNumber *> *limits = @[@100, @200, @300, @500, @1000];
    NSMutableArray<NSString *> *options = [NSMutableArray array];
    NSInteger currentIdx = 1;
    for (NSInteger i = 0; i < (NSInteger)limits.count; i++) {
        NSInteger v = [limits[i] integerValue];
        [options addObject:[NSString stringWithFormat:@"保留 %ld 条", (long)v]];
        if (v == mgr.logRetentionLimit) currentIdx = i;
    }
    __weak typeof(self) weakSelf = self;
    afPresentChoiceSheet(self, self.logLimitRowButton, @"日志保留上限", @"超过上限时自动移除最早的日志；不影响今日/累计统计。", options, currentIdx, ^(NSInteger index) {
        if (index < 0 || index >= (NSInteger)limits.count) return;
        NSInteger limit = [limits[index] integerValue];
        mgr.logRetentionLimit = limit;
        [NSUserDefaults.standardUserDefaults setInteger:limit forKey:@"logRetentionLimit"];
        [NSUserDefaults.standardUserDefaults synchronize];
        while (mgr.logRecord.count > (NSUInteger)limit) [mgr.logRecord removeObjectAtIndex:0];
        if (weakSelf.logLimitRowButton) {
            UILabel *detailLabel = (UILabel *)[weakSelf.logLimitRowButton viewWithTag:1002];
            if (detailLabel) detailLabel.text = [NSString stringWithFormat:@"当前保留 %ld 条运行日志（可选 100–1000 条）", (long)limit];
        }
        [mgr recordStage:[NSString stringWithFormat:@"日志 · 保留上限已设为 %ld 条", (long)limit]];
        afShowToast([NSString stringWithFormat:@"日志上限已设为 %ld 条", (long)limit]);
    });
}

- (void)showQuietWindows { afPushCard(self, [[AntForestQuietWindowPanel alloc] init]); }
- (NSString *)manorSettingsDetailText {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    NSInteger count = MAX((NSInteger)1, MIN((NSInteger)2, mgr.manorHireCount));
    NSArray<NSString *> *modes = @[@"名单优先", @"仅指定名单", @"好友榜优先"];
    NSInteger mode = mgr.manorHireMode;
    if (mode < 0 || mode > 2) mode = 0;
    return [NSString stringWithFormat:@"%@ · 雇佣 %ld 只 · %@ · 名单 %lu 位（含开关/数量/模式/饲料门槛/好友选择）",
            mgr.enableManorHire ? @"自动雇佣已开启" : @"自动雇佣已关闭",
            (long)count, modes[mode], (unsigned long)mgr.manorHireFriendIds.count];
}
- (NSString *)reviveSettingsDetailText {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    NSString *start = mgr.reviveStartTime.length ? mgr.reviveStartTime : @"06:00";
    NSString *end = mgr.reviveEndTime.length ? mgr.reviveEndTime : @"23:59";
    NSInteger limit = mgr.reviveDailyLimit > 0 ? mgr.reviveDailyLimit : 6;
    return [NSString stringWithFormat:@"%@ · 生效时段 %@–%@ · 每日最多 %ld 位（含开关/时段/上限）",
            mgr.enableAutoRevive ? @"自动复活已开启" : @"自动复活已关闭", start, end, (long)limit];
}
- (void)updateLoveTreeButtonDetail {
    if (!self.loveTreeButton) return;
    UILabel *detailLabel = (UILabel *)[self.loveTreeButton viewWithTag:1002];
    if (detailLabel) {
        detailLabel.text = [NSString stringWithFormat:@"每日自动攒一次能量 · 当前「%@」；攒完自动领奖；未开通的账号自动过滤", [AntForestManager.sharedInstance loveTreeStatusDescription]];
    }
}
- (void)toggleLoveTreeDonate:(UISwitch *)sender {
    AntForestManager.sharedInstance.enableLoveTreeDonate = sender.on;
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableLoveTreeDonate"];
    [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"真爱树 · 每日自动攒能量已%@", sender.on ? @"开启" : @"关闭"]];
    [self updateLoveTreeButtonDetail];
}
- (void)showLoveTreeOptions {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    NSString *msg = [NSString stringWithFormat:@"当前状态：%@\n\n每天只自动攒一次；攒完出现「去领奖」会自动点击领取。未开通的账号自动过滤，不发起任何请求。\n若首页入口是画布渲染导致自动点击不生效，可开一次「学习模式」，然后手动点一次攒能量，插件会记住真实请求并每天自动重放。", [mgr loveTreeStatusDescription]];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"真爱树攒能量" message:msg preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"立即检查一次" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [mgr runLoveTreeCheckNow];
        [weakSelf updateLoveTreeButtonDetail];
    }]];
    NSString *claimToggleTitle = mgr.enableLoveTreeAutoClaim ? @"关闭「攒完自动领奖」" : @"开启「攒完自动领奖」";
    [sheet addAction:[UIAlertAction actionWithTitle:claimToggleTitle style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        mgr.enableLoveTreeAutoClaim = !mgr.enableLoveTreeAutoClaim;
        [NSUserDefaults.standardUserDefaults setBool:mgr.enableLoveTreeAutoClaim forKey:@"enableLoveTreeAutoClaim"];
        [mgr recordStage:[NSString stringWithFormat:@"真爱树 · 攒完自动领奖已%@", mgr.enableLoveTreeAutoClaim ? @"开启" : @"关闭"]];
        [weakSelf updateLoveTreeButtonDetail];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"开一次学习模式（60 秒）" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [mgr beginLoveTreeLearning];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"开一次领奖学习模式（60 秒）" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [mgr beginLoveTreeClaimLearning];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"导出当前页面按钮文案（一次性）" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [mgr dumpLoveTreePageSnapshot];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"清除学到的接口" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        [mgr clearLoveTreeLearnedRpc];
        [weakSelf updateLoveTreeButtonDetail];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController && self.loveTreeButton) {
        sheet.popoverPresentationController.sourceView = self.loveTreeButton;
        sheet.popoverPresentationController.sourceRect = self.loveTreeButton.bounds;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)showSchedule { afPushCard(self, [[AntForestSchedulePanel alloc] init]); }
- (void)showStepSimulator { afPushCard(self, [[AntForestStepSimulatorPanel alloc] init]); }
- (void)showWater { afPushCard(self, [[AntForestWaterPanel alloc] init]); }
- (void)showRainGrant { afPushCard(self, [[AntForestRainGrantPanel alloc] init]); }
// v6.0.0 好友黑名单入口
- (void)showFriendBlacklist { afPushCard(self, [[AntForestBlacklistPanel alloc] init]); }
// v6.0.0: 内存守护开关与详情
// v6.0.0: VPN弹窗自动关闭开关回调
- (void)toggleVpnAlert60:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"afAutoCloseVpnAlert"];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"VPN弹窗自动关闭 · 已%@", sender.on ? @"开启" : @"关闭"]];
}
// v6.9.22: 游戏广告跳过独立开关（默认关，不受任务总闸/调度轮次影响）
- (void)toggleAdSpeed6922:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAdSpeed"];
    [NSUserDefaults.standardUserDefaults synchronize];
    afAdSpeedStartFallback6922();
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"游戏广告跳过 · %@",
        sender.on ? @"开关已开启（重进支付宝小游戏生效）" : @"开关已关闭：停止广告注入与兜底；已打开的小游戏页面需重进后恢复广告播放"]];
}
- (void)toggleDonate61:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"afEnableDonate61"];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"公益捐赠(捐蛋+捐步) · 已%@", sender.on ? @"开启（每日各1次，下次脉冲尝试）" : @"关闭"]];
}
- (void)toggleAiKitchen620:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"afEnableAiKitchen620"];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"小鸡大厨风味季 · 已%@", sender.on ? @"开启（每日1次，下次进蚂蚁森林自动尝试）" : @"关闭"]];
}
- (void)toggleSportsBundle630:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"afEnableSportsBundle630"];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"运动/商家领奖 · 已%@", sender.on ? @"开启（运动币签到+运动健康+商家服务，三模块错峰，下次进蚂蚁森林自动尝试）" : @"关闭"]];
}
- (void)toggleSportsRoute690:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"afEnableSportsRoute690"];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"运动路线（收运动币） · 已%@", sender.on ? @"开启（每日签到+运动任务领币+收运动币+行走路线推进开宝箱，下次进蚂蚁森林自动尝试）" : @"关闭"]];
}
- (void)toggleStepRevive690:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"afEnableStepRevive690"];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"步数复活/任务找回 · 已%@", sender.on ? @"开启（做今日复活任务换次数+用次数找回历史步数，下次进蚂蚁森林自动尝试）" : @"关闭"]];
}
- (void)toggleExtClaim640:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"afEnableExtClaim640"];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"蚂蚁保障领奖 · 已%@", sender.on ? @"开启（纯领奖无副作用，下次进蚂蚁森林自动尝试）" : @"关闭"]];
}
- (void)toggleSesame640:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"afEnableSesame640"];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"芝麻会员炼金 · 已%@", sender.on ? @"开启（⚠️会消耗芝麻粒换金豆+积分宝箱开箱，请留意芝麻粒余额）" : @"关闭"]];
}
- (void)toggleChickenSleep61:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"afEnableChickenSleep61"];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"小鸡睡觉 · 已%@", sender.on ? @"开启（每晚20:00~次日07:59，进蚂蚁森林即自动尝试）" : @"关闭"]];
}
// v6.5.3
- (void)toggleBookRead653:(UISwitch *)sender {
    [[AFBookRead shared] setEnabled:sender.on];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"无纸化阅读 · 已%@", sender.on ? @"开启（点这一行可一键开读，也可进一次阅读小程序自动抓取登录态，之后首页后台自动跑）" : @"关闭"]];
}
// v6.5.69: 设置页点「无纸阅读」一行 → 一键开读（对齐薛版 handleReadForestTap）
- (void)handleReadForestTap653 {
    if (![[AFBookRead shared] enabled]) {
        afShowToast(@"请先打开「无纸阅读」右侧开关");
        return;
    }
    [AFBookRead startOneTapFromSettings];
}
// v6.5.69: 长按清除已缓存登录态与今日满额标记（对齐薛版 handleReadForestLongPress）
- (void)handleReadForestLongPress653:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    [AFBookRead clearCachedLoginState];
    afShowToast(@"无纸阅读 · 已清除缓存登录态与满额标记");
}
// v6.5.24: 会员每日签到开关
- (void)toggleMemberSignIn6524:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"afEnableMemberSignIn6524"];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"会员每日签到 · 已%@", sender.on ? @"开启（每日签到1次领积分，仅签到无其它副作用，下次进森林首页后台尝试）" : @"关闭"]];
}
// v6.5.27: 会员子功能族 5 项开关（tag 1积分/2芝麻粒/3福利金签到/4芝麻粒任务/5福利金任务）
- (void)toggleMemberSub6527:(UISwitch *)sender {
    NSDictionary *map = @{@1:@[@"afEnableMemberPoint6527",@"会员积分领取"],
                          @2:@[@"afEnableMemberCredit6527",@"芝麻粒一键收取"],
                          @3:@[@"afEnableMemberWelfareSign6527",@"网商福利金签到"],
                          @4:@[@"afEnableMemberSesameTask6527",@"芝麻粒任务"],
                          @5:@[@"afEnableMemberWelfareTask6527",@"网商福利金任务"]};
    NSArray *cfg = map[@(sender.tag)] ?: @[@"afEnableMemberSubUnknown6527",@"会员子功能"];
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:cfg[0]];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"%@ · 已%@（%@，下次进森林首页后台按错峰尝试）", cfg[1], sender.on ? @"开启" : @"关闭", sender.on ? @"默认关已打开，每日自动领奖不下注不消耗" : @"已关闭不再发包"]];
}
- (void)showFriendRank61 {
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"afEnableFriendRank61"];
    afPushCard(self, [[AntForestFriendRankPanel61 alloc] init]);
}
- (void)toggleMemGuard60:(UISwitch *)sender {
    [[AFMemGuard511 shared] setMasterOn:sender.on];
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"内存守护 · 已%@", sender.on ? @"开启（峰值自动降级）" : @"关闭"]];
}
- (void)showMemGuardDetail60 {
    AFMemGuard511 *g = [AFMemGuard511 shared];
    NSString *msg = [NSString stringWithFormat:@"%@\n\n阈值档位：0宽松(40%%/120MB) 1标准(30%%/200MB) 2敏感(20%%/300MB)，当前 %ld。\n\n标准档：进程占用≥30%% 或 可用≤200MB，连续2次→轻量；连续30秒安全→恢复。轻量时暂停好友扫描/页面自动化，保留本人收能量。", [g statusText], (long)[g level]];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"🧠 内存守护" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"宽松(0)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ [g setLevel:0]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"标准(1)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ [g setLevel:1]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"敏感(2)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ [g setLevel:2]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"完成" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}
- (void)toggleRPCCapture:(UISwitch *)sender {
    sRPCCaptureEnabled = sender.on;
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:kRPCCaptureDefaultsKey];
    [AntForestManager.sharedInstance recordStage:sender.on
        ? @"抓包 · 已开启，之后每条请求和回包都会记进「查看抓包记录」（最多 600 条）"
        : @"抓包 · 已关闭"];
}
- (void)showRPCCapture { afPushCard(self, [[AFRPCCapturePanel alloc] init]); }
- (void)showTaskOrder6538 { afPushCard(self, [[AFTaskOrderController6538 alloc] init]); } // v6.5.38 任务执行顺序
- (void)updateRewardButtonDetail {
    if (!self.rewardButton) return;
    UILabel *detailLabel = (UILabel *)[self.rewardButton viewWithTag:1002];
    if (detailLabel) {
        NSString *currentRewardStartTime = AntForestManager.sharedInstance.rewardTaskStartTime ?: @"07:00";
        detailLabel.text = [NSString stringWithFormat:@"每日 %@ 开启（点击改时刻）；森林首页后台自动签到、领奖励/阶梯奖与森林寻宝任务/开宝箱", currentRewardStartTime];
    }
}
- (void)showRewardTimePicker {
    NSString *currentTime = AntForestManager.sharedInstance.rewardTaskStartTime ?: @"07:00";
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"HH:mm";
    NSDate *currentDate = [formatter dateFromString:currentTime] ?: [formatter dateFromString:@"07:00"] ?: [NSDate date];
    
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"设置任务开始时间"
                                                                   message:[NSString stringWithFormat:@"请选择每日开始执行日常任务的时间（默认 07:00）。\n注：每日 %@ 为能量优先静默期，暂停所有日常任务。", [AntForestManager.sharedInstance quietWindowsDescription]]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    UIViewController *vc = [[UIViewController alloc] init];
    vc.preferredContentSize = CGSizeMake(270, 160);
    UIDatePicker *picker = [[UIDatePicker alloc] initWithFrame:CGRectMake(0, 0, 270, 160)];
    picker.datePickerMode = UIDatePickerModeTime;
    if (@available(iOS 13.4, *)) {
        picker.preferredDatePickerStyle = UIDatePickerStyleWheels;
    }
    picker.date = currentDate;
    [vc.view addSubview:picker];
    [alert setValue:vc forKey:@"contentViewController"];
    
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存设置" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *newTime = [formatter stringFromDate:picker.date];
        AntForestManager.sharedInstance.rewardTaskStartTime = newTime;
        [NSUserDefaults.standardUserDefaults setObject:newTime forKey:@"rewardTaskStartTime"];
        [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"领奖励 · 任务每日开始时间已设置为 %@", newTime]];
        [weakSelf updateRewardButtonDetail];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)updateRiskCooldownButtonAppearance {
    if (!self.riskCooldownButton) return;
    BOOL active = [AntForestManager.sharedInstance isForestRiskCooldownActive];
    UILabel *detailLabel = (UILabel *)[self.riskCooldownButton viewWithTag:1002];
    if (detailLabel) {
        detailLabel.text = [AntForestManager.sharedInstance forestRiskCooldownStatusText];
        detailLabel.textColor = active ? [UIColor systemOrangeColor] : afMutedColor();
    }
    self.riskCooldownButton.backgroundColor = active
        ? [UIColor colorWithRed:1.0 green:0.58 blue:0.0 alpha:0.12]
        : [UIColor colorWithWhite:1.0 alpha:0.78];
}

- (void)handleRiskCooldownTap {
    BOOL active = [AntForestManager.sharedInstance isForestRiskCooldownActive];
    if (!active) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"风控保护状态正常" message:@"当前森林与蚂蚁庄园均未冷却。\n\n触发规则：\n• 森林偶发“请稍后再试/频繁”先自动重试 2 次，连续第 3 次轻冷却 30 分钟；明确风控先保留 1 次重试，连续第 2 次冷却 2 小时（天后再试为 24 小时）；\n• 蚂蚁庄园检测到“访问被拒绝/代理/VPN”等风控时独立冷却 45 分钟，不影响森林收能量；\n• 任意冷却期间均可随时点此手动解除。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"手动解除风控冷却？" message:@"解除后会立刻恢复好友能量收取与后台日常任务。\n\n建议确认账号已恢复正常或先切换为「安全」收取节奏后再解除。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"暂不解除" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"立即解除冷却" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        [AntForestManager.sharedInstance clearForestRiskCooldownManually];
        [weakSelf updateRiskCooldownButtonAppearance];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)changeCollectSpeedMode:(UISegmentedControl *)sender {
    NSInteger mode = sender.selectedSegmentIndex;
    if (mode < 0 || mode > 2) mode = 0;
    AntForestManager.sharedInstance.collectSpeedMode = mode;
    [NSUserDefaults.standardUserDefaults setInteger:mode forKey:@"collectSpeedMode"];
    if (self.speedModeDetailLabel) {
        self.speedModeDetailLabel.text = (mode == 2)
            ? @"极快速度抢收，容易触发蚂蚁森林封控（自担风险）"
            : ((mode == 1)
                ? @"速度稍快一些，收能量更省时"
                : @"慢速模拟真人，更不容易被限制（推荐）");
        self.speedModeDetailLabel.textColor = (mode == 2) ? UIColor.systemOrangeColor : afMutedColor();
    }
    NSString *modeLog = (mode == 2)
        ? @"收取节奏：已切换为【极速档】（极快速度抢收，容易触发蚂蚁森林封控）"
        : ((mode == 1)
            ? @"收取节奏：已切换为【均衡档】（收能量更快）"
            : @"收取节奏：已切换为【安全档】（慢速防限制推荐）");
    [AntForestManager.sharedInstance recordStage:modeLog];
}
- (void)toggleAutoEarn:(UISwitch *)sender { AntForestManager.sharedInstance.enableAutoEarn = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoEarn"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"打地鼠 · 功能已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleCleanOcean:(UISwitch *)sender { AntForestManager.sharedInstance.enableCleanOcean = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableCleanOcean"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"神奇海洋 · 自动清理已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleAutoOceanTasks:(UISwitch *)sender { AntForestManager.sharedInstance.enableAutoOceanTasks = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoOceanTasks"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"神奇海洋 · 自动任务已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleAutoRewardTasks:(UISwitch *)sender { AntForestManager.sharedInstance.enableAutoRewardTasks = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoRewardTasks"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"领奖励与森林寻宝 · 自动处理已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleAutoLeyuanTasks:(UISwitch *)sender { AntForestManager.sharedInstance.enableAutoLeyuanTasks = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoLeyuanTasks"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"绿洲乐园 · 自动处理已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleAutoAIFish:(UISwitch *)sender { AntForestManager.sharedInstance.enableAutoAIFish = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoAIFish"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"AI摸鱼 · 功能已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleAutoDodoTasks:(UISwitch *)sender { AntForestManager.sharedInstance.enableAutoDodoTasks = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoDodoTasks"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"神奇物种 · 自动任务已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleAutoFarmTasks:(UISwitch *)sender { AntForestManager.sharedInstance.enableAutoFarmTasks = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoFarmTasks"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"芭芭农场 · 做任务集肥料已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleAutoGoldenBean:(UISwitch *)sender { AntForestManager.sharedInstance.enableAutoGoldenBean = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoGoldenBean"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"金豆夺宝 · 攒豆联动抽抽乐已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleAutoManor:(UISwitch *)sender { AntForestManager.sharedInstance.enableAutoManor = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoManor"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"蚂蚁庄园 · 功能已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleAutoAntVillage:(UISwitch *)sender { AntForestManager.sharedInstance.enableAutoAntVillage = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoAntVillage"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"蚂蚁新村 · 功能已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleAutoPatrolNew:(UISwitch *)sender { AntForestManager.sharedInstance.enableAutoPatrolNew = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoPatrolNew"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"新版保护地（大富翁） · 功能已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleAutoEcoLife:(UISwitch *)sender { AntForestManager.sharedInstance.enableAutoEcoLife = sender.on; [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoEcoLife"]; [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"光盘行动与绿色打卡 · 功能已%@", sender.on ? @"开启" : @"关闭"]]; }
- (void)toggleAntVillageKickTimeout:(UISwitch *)sender {
    AntForestManager.sharedInstance.enableAntVillageKickTimeout = sender.on;
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAntVillageKickTimeout"];
    [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"蚂蚁新村 · 自动请走超时好友已%@", sender.on ? @"开启" : @"关闭"]];
}
- (void)updateVillageStallHoursDetail {
    if (!self.villageStallHoursButton) return;
    UILabel *detailLabel = (UILabel *)[self.villageStallHoursButton viewWithTag:1002];
    if (!detailLabel) return;
    NSInteger hours = AntForestManager.sharedInstance.antVillageStallHours;
    if (hours < 2 || hours > 6) hours = 6;
    detailLabel.text = [NSString stringWithFormat:@"当前摆满 %ld 小时自动收摊并回原好友家重摆（可选 2–6 小时）", (long)hours];
}
- (void)showVillageStallHoursPicker {
    AntForestManager *manager = AntForestManager.sharedInstance;
    NSInteger current = manager.antVillageStallHours;
    if (current < 2 || current > 6) current = 6;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"蚂蚁新村收摊重摆时长"
                                                                   message:[NSString stringWithFormat:@"当前：摆满 %ld 小时自动收摊并回原好友家重摆。\n超过所选时长就自动收摊；6 小时为摊位停产上限。", (long)current]
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    for (NSInteger hours = 2; hours <= 6; hours++) {
        NSString *title = (hours == 6) ? @"6 小时（停产上限）" : [NSString stringWithFormat:@"%ld 小时", (long)hours];
        if (hours == current) title = [title stringByAppendingString:@"  ✓ 当前"];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            manager.antVillageStallHours = hours;
            [NSUserDefaults.standardUserDefaults setInteger:hours forKey:@"antVillageStallHours"];
            [manager recordStage:[NSString stringWithFormat:@"蚂蚁新村 · 收摊重摆时长已设置为摆满 %ld 小时", (long)hours]];
            [weakSelf updateVillageStallHoursDetail];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.villageStallHoursButton ?: self.view;
        sheet.popoverPresentationController.sourceRect = self.villageStallHoursButton ? self.villageStallHoursButton.bounds : CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    }
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)showChangelog {
    afPushCard(self, [[AntForestChangelogPanel alloc] init]);
}
// v6.5.41: 设置页现在由分组目录 push 进来，返回应 pop 回目录页；若仍是栈底则 dismiss
- (void)close {
    if (self.navigationController && self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

@end

@implementation AntForestLogPanel

static UIImage *afSymbolImage(NSString *primary, NSString *fallback, CGFloat pointSize, UIImageSymbolWeight weight) {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:pointSize weight:weight];
    UIImage *img = [UIImage systemImageNamed:primary withConfiguration:cfg];
    if (!img && fallback.length) {
        img = [UIImage systemImageNamed:fallback withConfiguration:cfg];
    }
    return img;
}

static NSInteger afLogCategoryForText(NSString *text) {
    if (!text.length) return 6;
    // v6.5.1: 新功能日志按功能入口归类——此前金豆夺宝/1V1/刮刮乐等新功能日志没配关键词，全落进"系统"类。
    // 注意顺序：更具体的场景词要放在宽泛词之前，避免被"任务/农场"等宽泛词抢先命中。
    if ([text containsString:@"庄园"] || [text containsString:@"小鸡"] || [text containsString:@"饲料"] || [text containsString:@"雇佣"] || [text containsString:@"蚂蚁新村"] || [text containsString:@"木兰币"] || [text containsString:@"罚单"] || [text containsString:@"小摊"]) return 2; // 庄园/新村
    if ([text containsString:@"海洋"] || [text containsString:@"海域"] || [text containsString:@"拼图"] || [text containsString:@"垃圾"]) return 3; // 海洋
    // v6.5.1: 刮刮乐/隐藏福利/体检是芭芭农场下的玩法，归农场；放在"任务"之前避免被抢。
    if ([text containsString:@"刮刮乐"] || [text containsString:@"刮卡"] || [text containsString:@"隐藏福利"] || [text containsString:@"体检"]) return 4;
    if ([text containsString:@"芭芭"] || [text containsString:@"农场"] || [text containsString:@"肥料"]) return 4; // 芭芭农场（含刮刮乐/隐藏福利/体检子玩法）
    // v6.5.47: 光盘/绿色打卡、保护地(大富翁)、物种、阶梯大奖、游戏组件均为独立日常任务模块，
    //   此前光盘/保护地/物种被塞进「农场」行、绿色打卡/阶梯大奖/游戏组件无关键词落「系统」，一并归位到「任务」。
    //   放在「农场」行之后，避免被「肥料/农场」等宽泛词抢先命中。
    // v6.5.1: 金豆夺宝（金猫矿工/求签/浮豆/金豆苗/砸蛋/抽抽乐）与1V1能量挑战，属日常任务域，归任务。
    if ([text containsString:@"金豆夺宝"] || [text containsString:@"金豆"] || [text containsString:@"金猫"] || [text containsString:@"矿工"] || [text containsString:@"下钩"] || [text containsString:@"求签"] || [text containsString:@"浮豆"] || [text containsString:@"金豆苗"] || [text containsString:@"砸蛋"] || [text containsString:@"抽抽乐"] || [text containsString:@"1V1"] || [text containsString:@"能量挑战"]) return 5;
    // v6.5.2: 运动/商家/蚂蚁保障/芝麻会员日志此前全落“系统”类（日志写“领奖N”不含“领奖励”），补专属关键词归“任务”。
    // v6.5.59: 公益捐赠(捐蛋+捐步)与会员积分领取此前无关键词、全部落「系统」，补齐归「任务」（与日常任务看板 15 项一致）。
    if ([text containsString:@"领奖励"] || [text containsString:@"寻宝"] || [text containsString:@"绿洲"] || [text containsString:@"摸鱼"] || [text containsString:@"签到"] || [text containsString:@"任务"] || [text containsString:@"运动"] || [text containsString:@"商家"] || [text containsString:@"运动币"] || [text containsString:@"积分球"] || [text containsString:@"保障"] || [text containsString:@"安心豆"] || [text containsString:@"芝麻"] || [text containsString:@"炼金"] || [text containsString:@"无纸化阅读"] || [text containsString:@"阅读网关"] || [text containsString:@"阅读小程序"] || [text containsString:@"光盘"] || [text containsString:@"绿色打卡"] || [text containsString:@"绿色行动"] || [text containsString:@"绿色生活"] || [text containsString:@"保护地"] || [text containsString:@"大富翁"] || [text containsString:@"物种"] || [text containsString:@"阶梯大奖"] || [text containsString:@"游戏组件"] || [text containsString:@"公益捐赠"] || [text containsString:@"捐蛋"] || [text containsString:@"捐步"] || [text containsString:@"捐赠"] || [text containsString:@"会员积分"]) return 5; // 任务/运动商家/保障/芝麻会员/无纸化阅读/光盘绿色打卡/保护地/物种/阶梯大奖/游戏组件/公益捐赠/会员积分
    // v6.5.59: 「排行榜：已切换到森友榜」此前不含「好友」落「系统」，好友榜/森友榜同属森林排行榜，补「排行榜」统一归森林。
    if ([text containsString:@"能量球"] || [text containsString:@"收取"] || [text containsString:@"能量雨"] || [text containsString:@"复活"] || [text containsString:@"浇水"] || [text containsString:@"真爱树"] || [text containsString:@"打地鼠"] || [text containsString:@"赠能"] || [text containsString:@"好友"] || [text containsString:@"排行榜"]) return 1; // 森林
    return 6; // 系统（含步数模拟、内存警告、风控、后台循环等系统级）
}

static UIColor *afCategoryColor(NSInteger cat) {
    switch (cat) {
        case 1: return afThemeColor(0x25B882, 1.0); // 森林绿
        case 2: return afThemeColor(0xF3706C, 1.0); // 庄园珊瑚红
        case 3: return afThemeColor(0x3A9FE8, 1.0); // 海洋蓝
        case 4: return afThemeColor(0xF29B3D, 1.0); // 农场橙
        case 5: return afThemeColor(0x8279E8, 1.0); // 任务紫
        default: return afThemeColor(0x627D8E, 1.0); // 系统蓝灰
    }
}

static UIImage *afCategoryIcon(NSInteger cat, CGFloat size) {
    switch (cat) {
        case 1: return afSymbolImage(@"leaf.fill", @"leaf.fill", size, UIImageSymbolWeightMedium);
        case 2: return afSymbolImage(@"bird.fill", @"oval.portrait.fill", size, UIImageSymbolWeightMedium);
        case 3: return afSymbolImage(@"water.waves", @"drop.circle.fill", size, UIImageSymbolWeightMedium);
        case 4: return afSymbolImage(@"carrot.fill", @"leaf.circle.fill", size, UIImageSymbolWeightMedium);
        case 5: return afSymbolImage(@"checklist", @"list.bullet.circle.fill", size, UIImageSymbolWeightMedium);
        default: return afSymbolImage(@"gearshape.fill", @"gearshape.fill", size, UIImageSymbolWeightMedium);
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    afThemeApply(self);
    self.switchesExpanded = NO;
    self.selectedCategory = 0;
    self.highlightKeys = [NSMutableSet set];
    self.shutdownTimeButtons = [NSMutableArray array];
    self.lastSeenLogCount = 0;
    self.unreadCount = 0;

    if (!self.switchCard && !self.tableView) {
        self.view.backgroundColor = [UIColor clearColor];
    }
    UIView *grabber = [[UIView alloc] init];
    grabber.backgroundColor = afAlpha(afMutedColor(), 0.35);
    grabber.layer.cornerRadius = 2.5;
    grabber.translatesAutoresizingMaskIntoConstraints = NO;

    // 1. 顶部左侧：今日 / 累计两行紧凑统计
    self.todayLabel = [[UILabel alloc] init];
    self.todayLabel.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightBold];
    self.todayLabel.textColor = afInkColor();
    self.todayLabel.adjustsFontSizeToFitWidth = YES;
    self.todayLabel.minimumScaleFactor = 0.78;

    self.totalLabel = [[UILabel alloc] init];
    self.totalLabel.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightBold];
    self.totalLabel.textColor = afInkColor();
    self.totalLabel.adjustsFontSizeToFitWidth = YES;
    self.totalLabel.minimumScaleFactor = 0.78;

    UIStackView *todayRow = [self compactStatRowWithIcon:@"sun.max.fill" label:self.todayLabel];
    // v6.0.4 修复：恢复旧版"点今日能量打开收取排行榜"手势（v6.0.3 重写统计栏时漏绑，导致点了没反应）。
    // 注意：showFriendRank61 定义在 AntForestSettingsPanel，本类是 AntForestLogPanel，不能直接用那个 selector
    // （否则 unrecognized selector 闪退）。这里指向本类自己的 showFriendRankFromLog604。
    todayRow.userInteractionEnabled = YES;
    UITapGestureRecognizer *afRankTap604 = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(showFriendRankFromLog604)];
    [todayRow addGestureRecognizer:afRankTap604];
    UIStackView *totalRow = [self compactStatRowWithIcon:@"chart.bar.fill" label:self.totalLabel];
    // v6.9.45: 点「累计」行打开「数据总览」（每日能量归档：7 天/30 天柱图 + 曲线），只读展示不发包
    totalRow.userInteractionEnabled = YES;
    [totalRow addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(showEnergyOverviewFromLog6945)]];
    UIImageView *totalChevron695 = [[UIImageView alloc] initWithImage:afSymbolImage(@"chevron.right", @"chevron.right", 11, UIImageSymbolWeightSemibold)];
    totalChevron695.tintColor = afMutedColor();
    totalChevron695.contentMode = UIViewContentModeScaleAspectFit;
    [totalRow addArrangedSubview:totalChevron695];
    UIStackView *leftStats = [[UIStackView alloc] initWithArrangedSubviews:@[todayRow, totalRow]];
    leftStats.axis = UILayoutConstraintAxisVertical;
    leftStats.spacing = 8;
    leftStats.alignment = UIStackViewAlignmentLeading;
    leftStats.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *statsCard = [[UIView alloc] init];
    afGlassCard(statsCard, 20);
    statsCard.translatesAutoresizingMaskIntoConstraints = NO;

    // 2. 顶部右侧：6 个圆形工具按钮（全局开关 / 清空 / 复制 / 浇水 / 刷新扫描 / 设置）
    //    v6.5.68: 按作者 v3.5.1 一比一还原——电源开关移到顶栏按钮最左边、样式逐字一致（power 14 bold、
    //             32x32、圆角 16、描边 1.5、阴影 0.16）；删掉原「设置」旁的任务状态圆钮（日常任务状态仍可
    //             长按右上角实时进度 / 从设置页进入），顶栏按钮样式与作者完全一致。
    UIButton *powerButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImage *powerImg = [UIImage systemImageNamed:@"power" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightBold]];
    [powerButton setImage:powerImg forState:UIControlStateNormal];
    powerButton.tintColor = UIColor.whiteColor;
    powerButton.backgroundColor = afAccentGreen();
    powerButton.layer.cornerRadius = 16;
    powerButton.layer.borderWidth = 1.5;
    powerButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.9].CGColor;
    powerButton.layer.shadowColor = afThemeCGColor(0x1E5670, 1.0);
    powerButton.layer.shadowOpacity = 0.16;
    powerButton.layer.shadowRadius = 8;
    powerButton.layer.shadowOffset = CGSizeMake(0, 3);
    powerButton.accessibilityLabel = @"全局自动化总开关";
    powerButton.translatesAutoresizingMaskIntoConstraints = NO;
    [powerButton.widthAnchor constraintEqualToConstant:32].active = YES;
    [powerButton.heightAnchor constraintEqualToConstant:32].active = YES;
    [powerButton addTarget:self action:@selector(toggleGlobalAutomation) forControlEvents:UIControlEventTouchUpInside];
    self.globalPowerButton = powerButton;

    UIButton *clearButton = [self topBarButtonWithIcon:@"trash.fill" action:@selector(clearLogs) accessibilityLabel:@"清空日志"];
    UIButton *copyButton = [self topBarButtonWithIcon:@"doc.on.doc.fill" action:@selector(copyDiagnosticLogs:) accessibilityLabel:@"复制日志"];
    UIButton *waterButton = [self topBarButtonWithIcon:@"drop.fill" action:@selector(showQuickWater) accessibilityLabel:@"好友浇水"];
    UIButton *scanButton = [self topBarButtonWithIcon:@"arrow.clockwise" action:@selector(triggerQuickScan:) accessibilityLabel:@"立即扫描（长按确认重跑）"];
    // v6.5.98: 短按=原「立即扫描」入口，长按=确认重跑；顶栏 6 钮布局与功能零改动。
    UILongPressGestureRecognizer *scanLongPress697 = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(scanButtonLongPressed697:)];
    scanLongPress697.minimumPressDuration = 0.5;
    scanLongPress697.cancelsTouchesInView = YES;
    [scanButton addGestureRecognizer:scanLongPress697];
    UIButton *settingsButton = [self topBarButtonWithIcon:@"gearshape.fill" action:@selector(showSettings) accessibilityLabel:@"功能设置"];
    UIStackView *rightButtons = [[UIStackView alloc] initWithArrangedSubviews:@[powerButton, clearButton, copyButton, waterButton, scanButton, settingsButton]];
    rightButtons.axis = UILayoutConstraintAxisHorizontal;
    rightButtons.spacing = 4;
    rightButtons.alignment = UIStackViewAlignmentCenter;
    rightButtons.translatesAutoresizingMaskIntoConstraints = NO;

    // 3. 居中版本号按钮（点击可查看更新日志）
    UIButton *versionButton = [UIButton buttonWithType:UIButtonTypeSystem];
    versionButton.translatesAutoresizingMaskIntoConstraints = NO;
#if ENABLE_RAIN_CANVAS_PROBE
    NSString *verTitle = [NSString stringWithFormat:@"当前版本：%@ 能量雨画布探针版", AF_VERSION_TAG];
#elif ENABLE_PROBE_LOGS
    NSString *verTitle = [NSString stringWithFormat:@"当前版本：%@ 能量雨探针版", AF_VERSION_TAG];
#else
    NSString *verTitle = [NSString stringWithFormat:@"当前版本：%@ · %@", AF_BRAND_NAME, AF_VERSION_TAG];
#endif
    [versionButton setTitle:verTitle forState:UIControlStateNormal];
    [versionButton setTitleColor:afMutedColor() forState:UIControlStateNormal];
    versionButton.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    versionButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.55];
    versionButton.layer.cornerRadius = 10;
    versionButton.contentEdgeInsets = UIEdgeInsetsMake(0, 10, 0, 10);
    UIImage *vBadge = afSymbolImage(@"checkmark.seal.fill", @"info.circle.fill", 11, UIImageSymbolWeightMedium);
    [versionButton setImage:vBadge forState:UIControlStateNormal];
    versionButton.tintColor = afAccentGreen();
    versionButton.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    versionButton.imageEdgeInsets = UIEdgeInsetsMake(0, 4, 0, -4);
    [versionButton addTarget:self action:@selector(showChangelog) forControlEvents:UIControlEventTouchUpInside];

    // v6.5.57: 右上角实时进度可视化（一比一还原薛版 3.3.2 图二「日常任务 侦察完成」）
    //   位置：顶栏右上角，与「今日」统计行齐平（圆钮下移至与「累计」行齐平）；
    //   样式：低调小字、无胶囊边框（图二观感），保留长按热区进入日常任务状态。
    //   只读驱动自 afRoutineProgressText，5 秒定时刷新；纯展示、零发包、不改任何判据/风控。
    UIView *routineHit5656 = [[UIView alloc] init];
    routineHit5656.backgroundColor = [UIColor clearColor];
    routineHit5656.userInteractionEnabled = YES;
    routineHit5656.translatesAutoresizingMaskIntoConstraints = NO;
    self.routineProgressHitArea = routineHit5656;
    UILabel *routineLbl5656 = [[UILabel alloc] init];
    routineLbl5656.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    routineLbl5656.textColor = afDeepTeal();
    routineLbl5656.textAlignment = NSTextAlignmentRight;
    routineLbl5656.adjustsFontSizeToFitWidth = YES;
    routineLbl5656.minimumScaleFactor = 0.8;
    routineLbl5656.translatesAutoresizingMaskIntoConstraints = NO;
    self.routineProgressLabel = routineLbl5656;
    [routineHit5656 addSubview:routineLbl5656];
    // v6.5.81: 参照知遥 dailyStatusButton「点击即进日常任务状态面板」，补点击手势；
    //   保留长按手势向后兼容（两手势共存，长按识别会取消点击，不会重复弹出）。
    UITapGestureRecognizer *routineTap5656 = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(routineProgressTapped:)];
    [routineHit5656 addGestureRecognizer:routineTap5656];
    UILongPressGestureRecognizer *routineLP5656 = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(routineProgressLongPressed:)];
    routineLP5656.minimumPressDuration = 0.5;
    [routineHit5656 addGestureRecognizer:routineLP5656];
    [NSLayoutConstraint activateConstraints:@[
        [routineLbl5656.topAnchor constraintEqualToAnchor:routineHit5656.topAnchor constant:2],
        [routineLbl5656.bottomAnchor constraintEqualToAnchor:routineHit5656.bottomAnchor constant:-2],
        [routineLbl5656.leadingAnchor constraintEqualToAnchor:routineHit5656.leadingAnchor constant:4],
        [routineLbl5656.trailingAnchor constraintEqualToAnchor:routineHit5656.trailingAnchor constant:-4],
        [routineHit5656.heightAnchor constraintEqualToConstant:24],
    ]];

    // 4. 可折叠「常用开关」胶囊栏
    UIButton *toggleCapsule = [UIButton buttonWithType:UIButtonTypeCustom];
    toggleCapsule.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.74];
    toggleCapsule.layer.cornerRadius = 19;
    toggleCapsule.layer.borderWidth = 1;
    toggleCapsule.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.9].CGColor;
    toggleCapsule.layer.shadowColor = afThemeCGColor(0x1E5670, 1.0);
    toggleCapsule.layer.shadowOpacity = 0.10;
    toggleCapsule.layer.shadowRadius = 10;
    toggleCapsule.layer.shadowOffset = CGSizeMake(0, 4);
    toggleCapsule.translatesAutoresizingMaskIntoConstraints = NO;
    [toggleCapsule addTarget:self action:@selector(toggleSwitchesPanel) forControlEvents:UIControlEventTouchUpInside];

    UIView *leftLine = [[UIView alloc] init];
    leftLine.backgroundColor = afAlpha(afAccentGreen(), 0.8);
    leftLine.layer.cornerRadius = 1;
    leftLine.userInteractionEnabled = NO;
    leftLine.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *rightLine = [[UIView alloc] init];
    rightLine.backgroundColor = afAlpha(afAccentGreen(), 0.8);
    rightLine.layer.cornerRadius = 1;
    rightLine.userInteractionEnabled = NO;
    rightLine.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *toggleLabel = [[UILabel alloc] init];
    toggleLabel.text = @"▼  常用开关  ▼";
    toggleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    toggleLabel.textColor = afInkColor();
    toggleLabel.userInteractionEnabled = NO;
    toggleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.switchToggleLabel = toggleLabel;

    [toggleCapsule addSubview:leftLine];
    [toggleCapsule addSubview:toggleLabel];
    [toggleCapsule addSubview:rightLine];
    [NSLayoutConstraint activateConstraints:@[
        [toggleCapsule.heightAnchor constraintEqualToConstant:38],
        [toggleLabel.centerXAnchor constraintEqualToAnchor:toggleCapsule.centerXAnchor],
        [toggleLabel.centerYAnchor constraintEqualToAnchor:toggleCapsule.centerYAnchor],
        [leftLine.leadingAnchor constraintEqualToAnchor:toggleCapsule.leadingAnchor constant:16],
        [leftLine.trailingAnchor constraintEqualToAnchor:toggleLabel.leadingAnchor constant:-12],
        [leftLine.centerYAnchor constraintEqualToAnchor:toggleCapsule.centerYAnchor],
        [leftLine.heightAnchor constraintEqualToConstant:2],
        [rightLine.leadingAnchor constraintEqualToAnchor:toggleLabel.trailingAnchor constant:12],
        [rightLine.trailingAnchor constraintEqualToAnchor:toggleCapsule.trailingAnchor constant:-16],
        [rightLine.centerYAnchor constraintEqualToAnchor:toggleCapsule.centerYAnchor],
        [rightLine.heightAnchor constraintEqualToConstant:2],
    ]];

    // 5. v3.4.1: 可折叠常用开关卡片仅保留顶部四列快捷开关未包含的项，
    //   删除与顶部「偷取能量 / 后台循环」重复的「自动收取」行和「后台循环」开关。
    self.autoSwitch = nil;
    self.statusLabel = nil;

    UIView *selfIcon = [self iconWithName:@"person.fill" size:24];
    UILabel *selfLabel = [[UILabel alloc] init];
    selfLabel.text = @"收取自己能量";
    selfLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    selfLabel.textColor = afInkColor();
    UILabel *selfDetail = [[UILabel alloc] init];
    selfDetail.text = @"优先收取本人森林产生的成熟能量";
    selfDetail.font = [UIFont systemFontOfSize:11.5];
    selfDetail.textColor = afMutedColor();
    UIStackView *selfText = [[UIStackView alloc] initWithArrangedSubviews:@[selfLabel, selfDetail]];
    selfText.axis = UILayoutConstraintAxisVertical; selfText.spacing = 2;
    UISwitch *selfSwitch = [[UISwitch alloc] init];
    self.selfSwitch = selfSwitch;
    selfSwitch.on = [AntForestManager sharedInstance].enableSelfCollect;
    [selfSwitch addTarget:self action:@selector(toggleSelfCollect:) forControlEvents:UIControlEventValueChanged];
    UIStackView *selfLeading = [[UIStackView alloc] initWithArrangedSubviews:@[selfIcon, selfText]];
    selfLeading.spacing = 10; selfLeading.alignment = UIStackViewAlignmentCenter;
    UIStackView *selfRow = [[UIStackView alloc] initWithArrangedSubviews:@[selfLeading, selfSwitch]];
    selfRow.alignment = UIStackViewAlignmentCenter; selfRow.distribution = UIStackViewDistributionEqualSpacing; selfRow.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *rainIcon = [self iconWithName:@"cloud.rain.fill" size:24];
    UILabel *rainLabel = [[UILabel alloc] init];
    rainLabel.text = @"自动能量雨";
    rainLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    rainLabel.textColor = afInkColor();
    UILabel *rainDetail = [[UILabel alloc] init];
    rainDetail.text = @"首页后台满分收能量雨（设置页指定赠好友）";
    rainDetail.font = [UIFont systemFontOfSize:11.5];
    rainDetail.textColor = afMutedColor();
    rainDetail.numberOfLines = 0;
    UIStackView *rainText = [[UIStackView alloc] initWithArrangedSubviews:@[rainLabel, rainDetail]];
    rainText.axis = UILayoutConstraintAxisVertical; rainText.spacing = 2;
    UISwitch *rainSwitch = [[UISwitch alloc] init];
    self.rainSwitch = rainSwitch;
    rainSwitch.on = ((AntForestManager *)[AntForestManager sharedInstance]).enableAutoRain;
    [rainSwitch addTarget:self action:@selector(toggleAutoRain:) forControlEvents:UIControlEventValueChanged];
    [rainSwitch setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [rainSwitch setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *rainLeading = [[UIStackView alloc] initWithArrangedSubviews:@[rainIcon, rainText]];
    rainLeading.spacing = 10; rainLeading.alignment = UIStackViewAlignmentCenter;
    UIStackView *rainRow = [[UIStackView alloc] initWithArrangedSubviews:@[rainLeading, rainSwitch]];
    rainRow.alignment = UIStackViewAlignmentCenter; rainRow.distribution = UIStackViewDistributionFill; rainRow.spacing = 10; rainRow.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *loopIcon = [self iconWithName:@"clock.arrow.circlepath" size:24];
    UILabel *loopLabel = [[UILabel alloc] init];
    loopLabel.text = @"后台循环间隔";
    loopLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    loopLabel.textColor = afInkColor();
    UILabel *loopDetail = [[UILabel alloc] init];
    loopDetail.text = @"设定自动巡检收能量、照看庄园与任务的分钟间隔";
    loopDetail.font = [UIFont systemFontOfSize:11.5];
    loopDetail.textColor = afMutedColor();
    loopDetail.numberOfLines = 0;
    UIStackView *loopText = [[UIStackView alloc] initWithArrangedSubviews:@[loopLabel, loopDetail]];
    loopText.axis = UILayoutConstraintAxisVertical; loopText.spacing = 2;
    UIButton *intervalButton = [UIButton buttonWithType:UIButtonTypeSystem];
    intervalButton.layer.borderWidth = 1; intervalButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.9].CGColor; intervalButton.layer.cornerRadius = 10;
    intervalButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.66];
    [intervalButton setTitleColor:afDeepTeal() forState:UIControlStateNormal];
    intervalButton.titleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
    [intervalButton addTarget:self action:@selector(showIntervalSettings) forControlEvents:UIControlEventTouchUpInside];
    self.intervalButton = intervalButton;
    [self updateIntervalLabel];
    self.loopSwitch = nil;
    UIStackView *loopLeading = [[UIStackView alloc] initWithArrangedSubviews:@[loopIcon, loopText]];
    loopLeading.spacing = 10; loopLeading.alignment = UIStackViewAlignmentCenter;
    [intervalButton.widthAnchor constraintEqualToConstant:66].active = YES;
    UIStackView *loopControls = [[UIStackView alloc] initWithArrangedSubviews:@[intervalButton]];
    loopControls.spacing = 8; loopControls.alignment = UIStackViewAlignmentCenter;
    [loopControls setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [loopControls setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *loopRow = [[UIStackView alloc] initWithArrangedSubviews:@[loopLeading, loopControls]];
    loopRow.alignment = UIStackViewAlignmentCenter; loopRow.distribution = UIStackViewDistributionFill; loopRow.spacing = 10; loopRow.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *card = [[UIView alloc] init];
    afGlassCard(card, 24);
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.hidden = YES;
    self.switchCard = card;
    UIView *divider1 = [[UIView alloc] init]; divider1.backgroundColor = UIColor.systemGray5Color; divider1.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *divider2 = [[UIView alloc] init]; divider2.backgroundColor = UIColor.systemGray5Color; divider2.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:selfRow];
    [card addSubview:rainRow];
    [card addSubview:loopRow];
    [card addSubview:divider1]; [card addSubview:divider2];
    [NSLayoutConstraint activateConstraints:@[
        [selfRow.topAnchor constraintEqualToAnchor:card.topAnchor constant:10],
        [selfRow.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [selfRow.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [selfLeading.trailingAnchor constraintLessThanOrEqualToAnchor:selfSwitch.leadingAnchor constant:-8],
        [rainRow.topAnchor constraintEqualToAnchor:selfRow.bottomAnchor constant:10],
        [rainRow.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [rainRow.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [rainLeading.trailingAnchor constraintLessThanOrEqualToAnchor:rainSwitch.leadingAnchor constant:-8],
        [divider1.topAnchor constraintEqualToAnchor:rainRow.topAnchor constant:-5],
        [divider1.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14], [divider1.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14], [divider1.heightAnchor constraintEqualToConstant:1],
        [loopRow.topAnchor constraintEqualToAnchor:rainRow.bottomAnchor constant:10],
        [loopRow.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [loopRow.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [loopLeading.trailingAnchor constraintLessThanOrEqualToAnchor:loopControls.leadingAnchor constant:-8],
        [divider2.topAnchor constraintEqualToAnchor:loopRow.topAnchor constant:-5],
        [divider2.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14], [divider2.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14], [divider2.heightAnchor constraintEqualToConstant:1],
        [card.bottomAnchor constraintEqualToAnchor:loopRow.bottomAnchor constant:10],
    ]];

    // 6. 6 个彩色圆角模块分类筛选卡（森林 / 庄园 / 海洋 / 农场 / 任务 / 系统）
    NSArray<NSString *> *catTitles = @[@"森林", @"庄园", @"海洋", @"农场", @"任务", @"系统"];
    NSMutableArray<UIButton *> *catBtns = [NSMutableArray array];
    UIStackView *categoryBar = [[UIStackView alloc] init];
    categoryBar.axis = UILayoutConstraintAxisHorizontal;
    categoryBar.distribution = UIStackViewDistributionFillEqually;
    categoryBar.spacing = 6;
    categoryBar.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSInteger i = 0; i < (NSInteger)catTitles.count; i++) {
        NSInteger cat = i + 1;
        UIButton *btn = [self categoryTileWithCategory:cat title:catTitles[i]];
        [catBtns addObject:btn];
        [categoryBar addArrangedSubview:btn];
    }
    self.categoryButtons = catBtns;

    UIStackView *quickBar = [self buildQuickSwitchBar];

    // v6.5.72 方案B: 主面板「无纸阅读」胶囊（一比一还原薛宇航 3.3.3 AntForestLogPanel.readForestCapsule）
    //   10pt monospacedDigit 字体 / 圆角7.5 / 内边距(0,7,0,7) / zPosition12 / 高15 / 右对齐设置按钮、centerY 对齐版本行；
    //   五态文案「阅读·已关闭 / 阅读·已满额 / 阅读·阅读中 / 阅读·待登录 / 阅读·可开读」按状态着色；
    //   点击→showReadForestConfirm720（确认条+灰底遮挡），长按 0.5s→清缓存登录态与满额标记。
    UIButton *bookReadCapsule700 = [UIButton buttonWithType:UIButtonTypeCustom];
    bookReadCapsule700.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightSemibold];
    bookReadCapsule700.contentEdgeInsets = UIEdgeInsetsMake(0, 7, 0, 7);
    bookReadCapsule700.translatesAutoresizingMaskIntoConstraints = NO;
    bookReadCapsule700.layer.cornerRadius = 7.5;
    bookReadCapsule700.layer.zPosition = 12;
    bookReadCapsule700.accessibilityLabel = @"无纸阅读一键开读";
    self.readForestCapsule700 = bookReadCapsule700;
    [bookReadCapsule700 setTitle:@"阅读·可开读" forState:UIControlStateNormal];
    [bookReadCapsule700 setTitleColor:afDeepTeal() forState:UIControlStateNormal];
    bookReadCapsule700.backgroundColor = afAlpha(afAccentGreen(), 0.16);
    [bookReadCapsule700 addTarget:self action:@selector(showReadForestConfirm720) forControlEvents:UIControlEventTouchUpInside];
    UILongPressGestureRecognizer *bookReadCapsuleLP700 = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleHomeReadCapsuleLongPress700:)];
    bookReadCapsuleLP700.minimumPressDuration = 0.5;
    bookReadCapsuleLP700.cancelsTouchesInView = YES;
    [bookReadCapsule700 addGestureRecognizer:bookReadCapsuleLP700];

    // 中部垂直容器（四列快捷开关 + 胶囊 + 可折叠开关卡 + 6 分类卡片）
    UIStackView *middleStack = [[UIStackView alloc] initWithArrangedSubviews:@[quickBar, toggleCapsule, card, categoryBar]];
    middleStack.axis = UILayoutConstraintAxisVertical;
    middleStack.spacing = 10;
    middleStack.translatesAutoresizingMaskIntoConstraints = NO;

    // 7. 序号 + 彩色图标日志列表
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 52;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;

    // v6.5.68: 电源按钮已移入 rightButtons 最左（见上方），此处不再单独创建左上角绿钮。
    [self.view addSubview:grabber];
    [self.view addSubview:statsCard];
    [self.view addSubview:leftStats];
    [self.view addSubview:rightButtons];
    [self.view addSubview:versionButton];
    [self.view addSubview:bookReadCapsule700];
    [self.view addSubview:routineHit5656];
    [self.view addSubview:middleStack];
    [self.view addSubview:self.tableView];
    UIButton *returnTop = [UIButton buttonWithType:UIButtonTypeSystem];
    returnTop.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.92];
    returnTop.layer.cornerRadius = 16;
    returnTop.layer.borderWidth = 1;
    returnTop.layer.borderColor = afAlpha(afAccentGreen(), 0.5).CGColor;
    returnTop.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    [returnTop setTitleColor:afDeepTeal() forState:UIControlStateNormal];
    [returnTop setTitle:@"返回最新" forState:UIControlStateNormal];
    returnTop.hidden = YES;
    returnTop.translatesAutoresizingMaskIntoConstraints = NO;
    [returnTop addTarget:self action:@selector(returnToLatestLogs) forControlEvents:UIControlEventTouchUpInside];
    self.returnTopButton = returnTop;
    [self.view addSubview:returnTop];

    [NSLayoutConstraint activateConstraints:@[
        [grabber.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:8],
        [grabber.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [grabber.widthAnchor constraintEqualToConstant:40],
        [grabber.heightAnchor constraintEqualToConstant:5],

        [statsCard.topAnchor constraintEqualToAnchor:leftStats.topAnchor constant:-6],
        [statsCard.bottomAnchor constraintEqualToAnchor:leftStats.bottomAnchor constant:6],
        [statsCard.leadingAnchor constraintEqualToAnchor:leftStats.leadingAnchor constant:-8],
        [statsCard.trailingAnchor constraintEqualToAnchor:leftStats.trailingAnchor constant:8],
        // v6.5.68: 电源移入 rightButtons 最左，统计栏回到作者式的左对齐（leading 22）
        [leftStats.topAnchor constraintEqualToAnchor:grabber.bottomAnchor constant:12],
        [leftStats.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:22],
        [leftStats.trailingAnchor constraintLessThanOrEqualToAnchor:rightButtons.leadingAnchor constant:-8],

        // v6.5.57: 一比一还原图二顶栏——「今日」行右侧放实时进度，6 圆钮下移到「累计」行右侧
        [routineHit5656.centerYAnchor constraintEqualToAnchor:todayRow.centerYAnchor],
        [routineHit5656.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-14],
        [routineHit5656.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor constant:-28],

        [rightButtons.centerYAnchor constraintEqualToAnchor:totalRow.centerYAnchor],
        [rightButtons.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-14],

        [versionButton.topAnchor constraintEqualToAnchor:leftStats.bottomAnchor constant:16],
        [versionButton.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [versionButton.heightAnchor constraintEqualToConstant:20],

        // v6.5.72 方案B: 胶囊 right==设置按钮行右缘 / centerY==版本行 / 高15（一比一薛版 trailing→settingsButton、centerY→版本行、height15）
        [bookReadCapsule700.trailingAnchor constraintEqualToAnchor:rightButtons.trailingAnchor],
        [bookReadCapsule700.centerYAnchor constraintEqualToAnchor:versionButton.centerYAnchor],
        [bookReadCapsule700.heightAnchor constraintEqualToConstant:15],
        [middleStack.topAnchor constraintEqualToAnchor:versionButton.bottomAnchor constant:10],
        [middleStack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:14],
        [middleStack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-14],
        [quickBar.heightAnchor constraintEqualToConstant:62],
        [categoryBar.heightAnchor constraintEqualToConstant:62],

        [self.tableView.topAnchor constraintEqualToAnchor:middleStack.bottomAnchor constant:10],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:6],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-10],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-4],
        [returnTop.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [returnTop.topAnchor constraintEqualToAnchor:self.tableView.topAnchor constant:4],
        [returnTop.heightAnchor constraintEqualToConstant:32],
        [returnTop.widthAnchor constraintGreaterThanOrEqualToConstant:96],
    ]];

    [self updateCategorySelectionStyles];
    afTintSwitches(self.view);
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onLogUpdated) name:@"LogUpdated" object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onQuickStateChanged) name:@"AFGlobalAutomationChanged" object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onQuickStateChanged) name:@"AFDailyTasksChanged" object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onQuickStateChanged) name:@"AFQuickSwitchStateChanged" object:nil];
    [self syncQuickSwitchStates];
    [self updateGlobalAutomationButton];
    // v6.5.77: 1:1 移植知遥 v3.4.5 主面板 6 小时静默检查 + 「忽略此版本」弹窗
    __weak typeof(self) weakUpdateSelf = self;
    [[AntForestManager sharedInstance] checkForUpdatesManual:NO completion:^(BOOL hasUpdate, NSString *latestVersion, NSString *releaseNotes, NSString *downloadUrl, NSString *errorMessage) {
        typeof(self) strongSelf = weakUpdateSelf;
        if (!strongSelf || !hasUpdate || !latestVersion.length || errorMessage.length) return;
        NSString *dismissKey = @"dismissedUpdateVersion";
        if ([[NSUserDefaults.standardUserDefaults stringForKey:dismissKey] isEqualToString:latestVersion]) return;
        if (strongSelf.presentedViewController) return;
        NSString *msg = releaseNotes.length ? (releaseNotes.length > 300 ? [[releaseNotes substringToIndex:300] stringByAppendingString:@"..."] : releaseNotes) : @"发现新版本可用，前往下载最新 dylib。";
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"发现新版本 %@", latestVersion] message:msg preferredStyle:UIAlertControllerStyleAlert];
        if (downloadUrl.length) {
            [alert addAction:[UIAlertAction actionWithTitle:@"前往下载" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
                NSURL *u = [NSURL URLWithString:downloadUrl];
                if (u) [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
            }]];
        }
        [alert addAction:[UIAlertAction actionWithTitle:@"忽略此版本" style:UIAlertActionStyleCancel handler:^(__unused UIAlertAction *action) {
            [NSUserDefaults.standardUserDefaults setObject:latestVersion forKey:dismissKey];
        }]];
        [strongSelf presentViewController:alert animated:YES completion:nil];
    }];
    // v6.5.56: 右上角实时进度 5 秒定时刷新（只读快照，零发包、不改判据/风控）
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(routineProgressDidChange:) name:@"AFRoutineProgressChanged" object:nil];
    self.routineProgressSince = [[NSDate date] timeIntervalSince1970];
    [self updateRoutineProgressLabel];
    self.routineProgressTimer = [NSTimer scheduledTimerWithTimeInterval:5.0 target:self selector:@selector(updateRoutineProgressLabel) userInfo:nil repeats:YES];
    [self refresh];
}

// v6.5.72 方案B: 刷新主面板无纸阅读胶囊五态（一比一还原薛版 updateReadForestCapsule）
//   逐字对齐薛版 3.3.3 文案「阅读·已关闭 / 阅读·已满额 / 阅读·阅读中 / 阅读·待登录 / 阅读·可开读」并按状态着色
- (void)updateReadForestCapsule701 {
    UIButton *cap = self.readForestCapsule700;
    if (!cap) return;
    AFBookRead *br = [AFBookRead shared];
    NSString *txt;
    UIColor *fg;
    UIColor *bg;
    if (![br enabled]) {
        txt = @"阅读·已关闭"; fg = afMutedColor(); bg = [UIColor colorWithWhite:1.0 alpha:0.60];
    } else if ([br doneToday]) {
        txt = @"阅读·已满额"; fg = afDeepTeal(); bg = afAlpha(afAccentGreen(), 0.14);
    } else if ([AFBookRead isReaderRunning]) {
        txt = @"阅读·阅读中"; fg = afAccentBlue(); bg = afAlpha(afAccentBlue(), 0.14);
    } else if (![AFBookRead hasCachedLoginState]) {
        txt = @"阅读·待登录"; fg = afAccentOrange(); bg = afAlpha(afAccentOrange(), 0.14);
    } else {
        txt = @"阅读·可开读"; fg = afDeepTeal(); bg = afAlpha(afAccentGreen(), 0.16);
    }
    if (![txt isEqualToString:[cap titleForState:UIControlStateNormal]]) {
        [cap setTitle:txt forState:UIControlStateNormal];
    }
    [cap setTitleColor:fg forState:UIControlStateNormal];
    cap.backgroundColor = bg;
}

// v6.5.72 方案B: 点按胶囊 → 薛版「开始无纸阅读？」确认条 + 灰底遮挡（一比一还原 showReadForestConfirm / afMakeClearConfirmBarInRect）
- (void)showReadForestConfirm720 {
    UIView *host = self.view;
    if (!host) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self showReadForestConfirm720]; });
        return;
    }
    // 灰底遮挡：透明 UIControl / zPosition 20 / 点按空白处取消（薛版 readConfirmOverlay）
    UIControl *overlay = self.readConfirmOverlay720;
    if (!overlay) {
        overlay = [[UIControl alloc] initWithFrame:host.bounds];
        overlay.backgroundColor = [UIColor clearColor];
        overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        overlay.layer.zPosition = 20;
        [overlay addTarget:self action:@selector(cancelReadForestConfirm720) forControlEvents:UIControlEventTouchUpInside];
        [host addSubview:overlay];
        self.readConfirmOverlay720 = overlay;
    }
    overlay.frame = host.bounds;
    overlay.hidden = NO;

    // 确认条：系统背景 + 阴影 + 缩放淡入动画（薛版 afMakeClearConfirmBarInRect:...，tag 900）
    if (self.readConfirmBar720) [self.readConfirmBar720 removeFromSuperview];
    UIView *bar = [[UIView alloc] initWithFrame:CGRectZero];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    bar.tag = 900;
    bar.backgroundColor = [UIColor systemBackgroundColor];
    bar.layer.zPosition = 30; // v6.5.73: 确认条须在灰底遮挡(zPosition20)之上，否则按钮被盖住点不到
    bar.layer.cornerRadius = 14;
    bar.layer.shadowColor = [UIColor blackColor].CGColor;
    bar.layer.shadowOpacity = 0.15;
    bar.layer.shadowRadius = 8;
    bar.layer.shadowOffset = CGSizeMake(0, 3);
    UILabel *title = [[UILabel alloc] init];
    title.text = @"开始无纸阅读？";
    title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    title.textColor = afInkColor();
    title.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *sub = [[UILabel alloc] init];
    sub.text = @"自动开读攒能量，每日最高 150g";
    sub.font = [UIFont systemFontOfSize:12];
    sub.textColor = afMutedColor();
    sub.numberOfLines = 0;
    sub.translatesAutoresizingMaskIntoConstraints = NO;
    UIStackView *txtStack = [[UIStackView alloc] initWithArrangedSubviews:@[title, sub]];
    txtStack.axis = UILayoutConstraintAxisVertical;
    txtStack.spacing = 4;
    txtStack.translatesAutoresizingMaskIntoConstraints = NO;
    UIButton *cancelBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [cancelBtn setTitle:@"取消" forState:UIControlStateNormal];
    cancelBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    [cancelBtn addTarget:self action:@selector(cancelReadForestConfirm720) forControlEvents:UIControlEventTouchUpInside];
    UIButton *startBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [startBtn setTitle:@"开始" forState:UIControlStateNormal];
    startBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [startBtn setTitleColor:afDeepTeal() forState:UIControlStateNormal];
    [startBtn addTarget:self action:@selector(confirmReadForestStart720) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *btnStack = [[UIStackView alloc] initWithArrangedSubviews:@[cancelBtn, startBtn]];
    btnStack.axis = UILayoutConstraintAxisHorizontal;
    btnStack.spacing = 12;
    btnStack.distribution = UIStackViewDistributionFillEqually;
    btnStack.translatesAutoresizingMaskIntoConstraints = NO;
    UIStackView *barStack = [[UIStackView alloc] initWithArrangedSubviews:@[txtStack, btnStack]];
    barStack.axis = UILayoutConstraintAxisVertical;
    barStack.spacing = 14;
    barStack.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:barStack];
    // v6.5.73: 必须先 bar 入 host 再激活含 host 锚点的约束，否则 "no common ancestor" 抛异常闪退
    [host addSubview:bar];
    [NSLayoutConstraint activateConstraints:@[
        [barStack.topAnchor constraintEqualToAnchor:bar.topAnchor constant:16],
        [barStack.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:16],
        [barStack.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-16],
        [barStack.bottomAnchor constraintEqualToAnchor:bar.bottomAnchor constant:-16],
        [bar.centerXAnchor constraintEqualToAnchor:host.centerXAnchor],
        [bar.centerYAnchor constraintEqualToAnchor:host.centerYAnchor],
        [bar.widthAnchor constraintLessThanOrEqualToAnchor:host.widthAnchor constant:-48],
    ]];
    self.readConfirmBar720 = bar;
    bar.transform = CGAffineTransformMakeScale(0.92, 0.92);
    bar.alpha = 0;
    [UIView animateWithDuration:0.18 animations:^{
        bar.transform = CGAffineTransformIdentity;
        bar.alpha = 1.0;
    }];
}

// v6.5.72 方案B: 取消确认（薛版 cancelReadForestConfirm）
- (void)cancelReadForestConfirm720 {
    UIView *bar = self.readConfirmBar720;
    UIControl *overlay = self.readConfirmOverlay720;
    self.readConfirmBar720 = nil;
    self.readConfirmOverlay720 = nil;
    [UIView animateWithDuration:0.14 animations:^{
        bar.alpha = 0;
        overlay.alpha = 0;
    } completion:^(BOOL finished) {
        [bar removeFromSuperview];
        [overlay removeFromSuperview];
    }];
}

// v6.5.72 方案B: 确认开读（薛版 confirmReadForestStart）——先关弹窗，再走三件套门禁与一键入口，运行内核零改动
- (void)confirmReadForestStart720 {
    [self cancelReadForestConfirm720];
    [self handleHomeReadCapsuleTap700];
}
// v6.5.56: 刷新右上角实时进度文案（对齐薛版 updateRoutineProgressLabel / routineProgressDidChange）
- (void)updateRoutineProgressLabel {
    [self updateReadForestCapsule701];
    if (!self.routineProgressLabel) return;
    NSString *txt = [[AntForestManager sharedInstance] afRoutineProgressText];
    if (!txt.length) txt = @"巡检中";
    if (![txt isEqualToString:self.routineProgressText]) {
        self.routineProgressText = txt;
        self.routineProgressLabel.text = txt;
        // 对齐薛版 routineProgressDidChange / AFRoutineProgressChanged（文案变化时广播，纯展示）
        [[NSNotificationCenter defaultCenter] postNotificationName:@"AFRoutineProgressChanged" object:nil];
    }
}
- (void)routineProgressDidChange:(NSNotification *)note {
    [self updateRoutineProgressLabel];
}
// v6.5.70: 主面板「无纸阅读」一键胶囊点击（对齐薛版 AntForestLogPanel.handleHomeReadCapsuleTap）
//   受全局电源/任务总闸/静默时段门禁约束（与 AFBookRead.startOneTapFromSettings 一致，不放宽风控）；
//   无纸阅读独立开关未开时点一下自动打开并立即开读，真正「点一下就跑」。
- (void)handleHomeReadCapsuleTap700 {
    AntForestManager *m = [AntForestManager sharedInstance];
    if (!m.enableGlobalAutomation) { afShowToast(@"请先打开顶栏电源开关（全局自动化）"); return; }
    if (!m.enableDailyTasks) { afShowToast(@"请先打开「任务总闸」"); return; }
    SEL quietSel = NSSelectorFromString(@"afEnergyPriorityQuietWindow639");
    if ([m respondsToSelector:quietSel] && ((BOOL (*)(id, SEL))objc_msgSend)(m, quietSel)) {
        afShowToast(@"当前处于能量优先静默期，暂不启动无纸阅读");
        return;
    }
    AFBookRead *br = [AFBookRead shared];
    if ([br doneToday]) { afShowToast(@"无纸阅读 · 今日已读满 150g，明天再来"); return; }
    if (![br enabled]) {
        [br setEnabled:YES];
        [m recordStage:@"无纸化阅读 · 已开启（主面板一键胶囊自动打开）"];
    }
    afShowToast(@"无纸阅读 · 已开始开读");
    [self updateReadForestCapsule701];
    [AFBookRead startOneTapFromSettings];
}
// v6.5.72 方案B: 长按清除已缓存登录令牌与今日满额标记（对齐薛版 handleHomeReadCapsuleLongPress:）
- (void)handleHomeReadCapsuleLongPress700:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    [AFBookRead clearCachedLoginState];
    afShowToast(@"无纸阅读 · 已清除缓存登录态（长按）");
    [self updateReadForestCapsule701];
}
// v6.5.57: 长按右上角实时进度 → 打开图二轻量看板 AFDailyTaskStatusPanel（薛版 routineProgressLongPressed）
//   图二薛版长按实时进度进入的「日常任务状态」即轻量看板（今日任务完成情况 + chip + 能量 + 定时收取 + 复制）。
//   v6.5.68: 顶栏设置旁的 checklist 圆钮已删，日常任务状态统一由此长按入口与设置页进入。
- (void)routineProgressTapped:(UITapGestureRecognizer *)gesture {
    [self showDailyTaskStatusFromLog641];
}

- (void)routineProgressLongPressed:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    [self showDailyTaskStatusFromLog641];
}

- (UIStackView *)compactStatRowWithIcon:(NSString *)iconName label:(UILabel *)label {
    UIView *badge = [[UIView alloc] init];
    badge.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.80];
    badge.layer.cornerRadius = 15;
    badge.layer.borderWidth = 1;
    badge.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.92].CGColor;
    badge.translatesAutoresizingMaskIntoConstraints = NO;
    [badge.widthAnchor constraintEqualToConstant:30].active = YES;
    [badge.heightAnchor constraintEqualToConstant:30].active = YES;

    BOOL warm = [iconName containsString:@"sun"];
    UIImageView *iv = [[UIImageView alloc] initWithImage:afSymbolImage(iconName, @"leaf.fill", 14, UIImageSymbolWeightSemibold)];
    iv.tintColor = warm ? afAccentOrange() : afAccentGreen();
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.translatesAutoresizingMaskIntoConstraints = NO;
    [badge addSubview:iv];
    [NSLayoutConstraint activateConstraints:@[
        [iv.centerXAnchor constraintEqualToAnchor:badge.centerXAnchor],
        [iv.centerYAnchor constraintEqualToAnchor:badge.centerYAnchor],
        [iv.widthAnchor constraintEqualToConstant:16],
        [iv.heightAnchor constraintEqualToConstant:16],
    ]];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[badge, label]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 8;
    row.alignment = UIStackViewAlignmentCenter;
    return row;
}

- (UIButton *)categoryTileWithCategory:(NSInteger)cat title:(NSString *)title {
    UIColor *color = afCategoryColor(cat);
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.tag = cat;
    btn.layer.cornerRadius = 18;
    btn.layer.borderWidth = 1;
    btn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.76];
    btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.9].CGColor;
    btn.layer.shadowColor = afThemeCGColor(0x1E5670, 1.0);
    btn.layer.shadowOpacity = 0.08;
    btn.layer.shadowRadius = 10;
    btn.layer.shadowOffset = CGSizeMake(0, 4);
    [btn addTarget:self action:@selector(onCategoryTapped:) forControlEvents:UIControlEventTouchUpInside];
    UILongPressGestureRecognizer *catLongPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onCategoryLongPress:)];
    catLongPress.minimumPressDuration = 0.45;
    [btn addGestureRecognizer:catLongPress];

    UIView *iconBg = [[UIView alloc] init];
    iconBg.backgroundColor = [color colorWithAlphaComponent:0.13];
    iconBg.layer.cornerRadius = 12;
    iconBg.userInteractionEnabled = NO;
    iconBg.translatesAutoresizingMaskIntoConstraints = NO;

    UIImageView *iv = [[UIImageView alloc] initWithImage:afCategoryIcon(cat, 20)];
    iv.tintColor = color;
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.userInteractionEnabled = NO;
    iv.translatesAutoresizingMaskIntoConstraints = NO;
    [iconBg addSubview:iv];

    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = title;
    lbl.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
    lbl.textColor = (cat == 6) ? afInkColor() : color;
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.userInteractionEnabled = NO;
    lbl.translatesAutoresizingMaskIntoConstraints = NO;

    [btn addSubview:iconBg];
    [btn addSubview:lbl];
    [NSLayoutConstraint activateConstraints:@[
        [iconBg.centerXAnchor constraintEqualToAnchor:btn.centerXAnchor],
        [iconBg.topAnchor constraintEqualToAnchor:btn.topAnchor constant:5],
        [iconBg.widthAnchor constraintEqualToConstant:34],
        [iconBg.heightAnchor constraintEqualToConstant:34],
        [iv.centerXAnchor constraintEqualToAnchor:iconBg.centerXAnchor],
        [iv.centerYAnchor constraintEqualToAnchor:iconBg.centerYAnchor],
        [iv.widthAnchor constraintEqualToConstant:20],
        [iv.heightAnchor constraintEqualToConstant:20],
        [lbl.topAnchor constraintEqualToAnchor:iconBg.bottomAnchor constant:1],
        [lbl.centerXAnchor constraintEqualToAnchor:btn.centerXAnchor],
    ]];
    return btn;
}

- (void)onCategoryTapped:(UIButton *)sender {
    NSInteger cat = sender.tag;
    self.selectedCategory = (self.selectedCategory == cat) ? 0 : cat;
    [self updateCategorySelectionStyles];
    [self rebuildFilteredEntries];
    [self.tableView reloadData];
}

- (void)updateCategorySelectionStyles {
    for (UIButton *btn in self.categoryButtons) {
        UIColor *color = afCategoryColor(btn.tag);
        BOOL selected = (self.selectedCategory == btn.tag);
        btn.backgroundColor = selected ? [color colorWithAlphaComponent:0.16] : [UIColor colorWithWhite:1.0 alpha:0.76];
        btn.layer.borderWidth = selected ? 1.8 : 1.0;
        btn.layer.borderColor = selected ? [color colorWithAlphaComponent:0.88].CGColor : [UIColor colorWithWhite:1.0 alpha:0.9].CGColor;
    }
}

// 展开常用开关时把半屏面板临时加高，避免 4 行开关在矮面板里被压缩/遮挡
- (void)updateSheetDetentForSwitches {
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = self.sheetPresentationController;
        if (!sheet) return;
        if (@available(iOS 16.0, *)) {
            UISheetPresentationControllerDetent *expandedDetent = [UISheetPresentationControllerDetent customDetentWithIdentifier:@"antForestSwitchesExpanded" resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
                return MIN(context.maximumDetentValue, 630.0);
            }];
            __weak typeof(self) weakSelf = self;
            [sheet animateChanges:^{
                typeof(self) strongSelf = weakSelf;
                if (!strongSelf) return;
                if (strongSelf.switchesExpanded) {
                    sheet.detents = @[[UISheetPresentationControllerDetent mediumDetent], expandedDetent, [UISheetPresentationControllerDetent largeDetent]];
                    sheet.selectedDetentIdentifier = @"antForestSwitchesExpanded";
                } else {
                    sheet.detents = @[[UISheetPresentationControllerDetent mediumDetent], [UISheetPresentationControllerDetent largeDetent]];
                    sheet.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierMedium;
                }
            }];
        } else {
            [sheet animateChanges:^{
                sheet.selectedDetentIdentifier = self.switchesExpanded ? UISheetPresentationControllerDetentIdentifierLarge : UISheetPresentationControllerDetentIdentifierMedium;
            }];
        }
    }
}

- (void)toggleSwitchesPanel {
    self.switchesExpanded = !self.switchesExpanded;
    self.switchToggleLabel.text = self.switchesExpanded ? @"▲  常用开关  ▲" : @"▼  常用开关  ▼";
    [UIView animateWithDuration:0.22 animations:^{
        self.switchCard.hidden = !self.switchesExpanded;
        [self.view layoutIfNeeded];
    }];
    [self updateSheetDetentForSwitches];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self.view layoutIfNeeded];
    });
}

- (void)showQuickWater {
    AntForestWaterPanel *water = [[AntForestWaterPanel alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:water];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)triggerQuickScan:(UIButton *)sender {
    [UIView animateWithDuration:0.35 animations:^{
        sender.transform = CGAffineTransformMakeRotation(M_PI);
    } completion:^(__unused BOOL finished) {
        sender.transform = CGAffineTransformIdentity;
    }];
    AntForestManager *manager = AntForestManager.sharedInstance;
    if (manager.jsBridge && !manager.isScanRunning) {
        [manager autoCollectBubbles];
    }
    [self refresh];
}

// v6.5.98: 顶栏圆圈箭头长按=确认重跑一轮日常任务（对齐太子野 3.3.4-34 确认重跑弹窗）
- (void)triggerRerunConfirm697:(id)sender {
    if ([sender isKindOfClass:UIButton.class]) {
        UIButton *btn = (UIButton *)sender;
        [UIView animateWithDuration:0.35 animations:^{
            btn.transform = CGAffineTransformMakeRotation(M_PI);
        } completion:^(__unused BOOL finished) {
            btn.transform = CGAffineTransformIdentity;
        }];
    }
    AntForestManager *manager = AntForestManager.sharedInstance;
    if (!manager.enableGlobalAutomation) {
        afShowToast(@"全局自动化已关闭，无法重跑");
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"确认重跑？"
                                                                    message:@"将立即重跑一轮日常任务；重跑期间原有后台循环与在跑任务暂停，重跑完成后自动恢复之前的任务运作。短按圆圈箭头仍可立即扫描。"
                                                             preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"重跑" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
        [manager afForceRerunDailyRoutine697];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

// v6.5.98: 长按圆圈箭头=确认重跑（短按保留原「立即扫描」入口，顶栏 6 钮布局零改动）
- (void)scanButtonLongPressed697:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    [self triggerRerunConfirm697:g.view];
}

// v6.9.34: 低价值过程日志只在内存里留底（文件日志/逻辑判定/终态短语完全不受影响），
//   面板与「复制日志」不再展示，避免刷屏把顺序标记/领奖结果/异常这类关键信息淹没。
static BOOL afIsQuietDisplayLog6934(NSString *raw) {
    if (!raw.length) return NO;
    static NSArray<NSString *> *quiet = nil;
    static dispatch_once_t onceQ;
    dispatch_once(&onceQ, ^{
        quiet = @[
            @"已串行注入自闭环脚本",          // 运动/商家、蚂蚁保障/芝麻会员 注入声明（结果另有「领奖N」日志）
            @"已注入自闭环脚本（前端发包",      // 小鸡大厨增量式注入声明
            @"森林首页 H5 Bridge 已就绪",      // 桥接就绪过程日志
            @"首页 H5 Bridge 已就绪",
            @"已跳过本人能量",                // 每次扫描都打
            @"步数模拟 ·",                    // 每次步数注入都打
            @"后台循环已启动",                // 启动声明
            @"需手动交互完成，已自动跳过"       // 单任务级噪声，尾部已有「其余 N 项需手动交互已跳过」汇总
        ];
    });
    for (NSString *q in quiet) {
        if ([raw containsString:q]) return YES;
    }
    return NO;
}

- (void)rebuildFilteredEntries {
    NSArray *logs = ((AntForestManager *)[AntForestManager sharedInstance]).logRecord;
    NSMutableArray<NSArray *> *result = [NSMutableArray array];
    NSInteger total = (NSInteger)logs.count;
    for (NSInteger i = total - 1; i >= 0; i--) {
        NSString *raw = [logs[i] isKindOfClass:NSString.class] ? logs[i] : [logs[i] description];
        if (afIsQuietDisplayLog6934(raw)) continue; // v6.9.34: 低价值过程日志不占面板
        if (self.selectedCategory != 0 && afLogCategoryForText(raw) != self.selectedCategory) {
            continue;
        }
        [result addObject:@[@(i + 1), raw ?: @""]];
    }
    self.filteredEntries = result;
}

- (UIView *)iconWithName:(NSString *)name size:(CGFloat)size {
    UIImageView *imageView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:name]];
    imageView.tintColor = afDeepTeal();
    imageView.contentMode = UIViewContentModeScaleAspectFit;
    if (size <= 26) {
        UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 34, 34)];
        badge.backgroundColor = afAlpha(afAccentGreen(), 0.15);
        badge.layer.cornerRadius = 12;
        badge.layer.borderWidth = 1;
        badge.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.65].CGColor;
        imageView.frame = CGRectMake(9, 9, 16, 16);
        [badge addSubview:imageView];
        [badge.widthAnchor constraintEqualToConstant:34].active = YES;
        [badge.heightAnchor constraintEqualToConstant:34].active = YES;
        return badge;
    }
    return imageView;
}

- (UIButton *)topBarButtonWithIcon:(NSString *)iconName action:(SEL)action accessibilityLabel:(NSString *)label {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    // v6.5.68: 与作者 v3.5.1 topBarButtonWithIcon 逐字一致（pointSize 13 / 圆角 16）
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
    UIImage *img = [UIImage systemImageNamed:iconName withConfiguration:config];
    [btn setImage:img forState:UIControlStateNormal];
    btn.tintColor = afDeepTeal();
    btn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.80];
    btn.layer.cornerRadius = 16;
    btn.layer.borderWidth = 1;
    btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.92].CGColor;
    btn.layer.shadowColor = afThemeCGColor(0x1E5670, 1.0);
    btn.layer.shadowOpacity = 0.12;
    btn.layer.shadowRadius = 8;
    btn.layer.shadowOffset = CGSizeMake(0, 3);
    btn.accessibilityLabel = label;
    if (action) [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    // v6.5.68: 顶栏按钮样式按作者 v3.5.1 一比一还原（pointSize 13 / 圆角 16 / 32x32，spacing 4）
    [btn.widthAnchor constraintEqualToConstant:32].active = YES;
    [btn.heightAnchor constraintEqualToConstant:32].active = YES;
    return btn;
}

- (void)onLogUpdated {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(refresh) object:nil];
    [self performSelector:@selector(refresh) withObject:nil afterDelay:0.15];
}

- (void)refresh {
    AntForestManager *manager = [AntForestManager sharedInstance];
    [manager checkAndResetTodayEnergyIfNeeded];
    self.todayLabel.text = [NSString stringWithFormat:@"今日：%ldg", (long)manager.todayCollectedEnergy];
    if (manager.totalCollectedEnergy >= 1000) {
        self.totalLabel.text = [NSString stringWithFormat:@"累计：%.2fkg", manager.totalCollectedEnergy / 1000.0];
    } else {
        self.totalLabel.text = [NSString stringWithFormat:@"累计：%ldg", (long)manager.totalCollectedEnergy];
    }
    NSArray *logs = manager.logRecord;
    NSInteger currentCount = (NSInteger)logs.count;
    NSString *topRaw = currentCount > 0 ? [logs.lastObject isKindOfClass:NSString.class] ? logs.lastObject : [logs.lastObject description] : nil;
    BOOL atTop = self.tableView.contentOffset.y <= 10.0;
    if (self.lastTopLogRaw && topRaw && ![self.lastTopLogRaw isEqualToString:topRaw]) {
        NSInteger added = 1;
        for (NSInteger i = currentCount - 1; i >= 0; i--) {
            NSString *r = [logs[i] isKindOfClass:NSString.class] ? logs[i] : [logs[i] description];
            if ([r isEqualToString:self.lastTopLogRaw]) { added = currentCount - 1 - i; break; }
        }
        if (added < 1) added = 1;
        if (added > currentCount) added = currentCount;
        for (NSInteger i = currentCount - added; i < currentCount; i++) {
            if (i < 0) continue;
            NSString *r = [logs[i] isKindOfClass:NSString.class] ? logs[i] : [logs[i] description];
            [self.highlightKeys addObject:[NSString stringWithFormat:@"%ld|%@", (long)(i + 1), r ?: @""]];
        }
        self.highlightGeneration++;
        NSInteger gen = self.highlightGeneration;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self.highlightGeneration == gen) {
                [self.highlightKeys removeAllObjects];
                [self.tableView reloadData];
            }
        });
        if (atTop) {
            self.lastSeenLogCount = currentCount;
            self.unreadCount = 0;
        } else {
            self.unreadCount += added;
        }
    } else if (currentCount < self.lastSeenLogCount) {
        self.lastSeenLogCount = currentCount;
        self.unreadCount = 0;
    }
    self.lastTopLogRaw = topRaw;
    if (atTop) {
        self.lastSeenLogCount = currentCount;
        if (self.unreadCount > 0) self.unreadCount = 0;
    }
    [self rebuildFilteredEntries];
    [self.tableView reloadData];
    [self updateReturnTopButton];
    [self syncQuickSwitchStates];
    [self updateGlobalAutomationButton];
}

- (void)toggleAutoCollect:(UISwitch *)sender {
    [self applyQuickSwitchIndex:0 on:sender.on];
}

- (void)toggleSelfCollect:(UISwitch *)sender {
    AntForestManager *manager = AntForestManager.sharedInstance;
    manager.enableSelfCollect = sender.on;
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableSelfCollect"];
    [manager recordStage:[NSString stringWithFormat:@"收取 · 收取自己能量已%@", sender.on ? @"开启" : @"关闭"]];
    if (sender.on && manager.enableAutoCollect && manager.jsBridge && manager.myUserId.length) {
        [manager recordStage:@"收取 · 请求本人首页（含赠能）"];
        [manager queryMyBubbles];
    }
    [self syncQuickSwitchStates];
}

- (void)toggleAutoRain:(UISwitch *)sender {
    AntForestManager *manager = [AntForestManager sharedInstance];
    manager.enableAutoRain = sender.on;
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:@"enableAutoRain"];
    [self syncQuickSwitchStates];
}

- (void)updateIntervalLabel {
    NSInteger minutes = MAX(1, [NSUserDefaults.standardUserDefaults integerForKey:@"backgroundIntervalMinutes"] ?: 5);
    [self.intervalButton setTitle:[NSString stringWithFormat:@"%ld 分钟", (long)minutes] forState:UIControlStateNormal];
}

- (void)showIntervalSettings {
    AntForestIntervalPanel *settings = [[AntForestIntervalPanel alloc] init];
    settings.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) settings.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent];
    [self presentViewController:settings animated:YES completion:nil];
}

- (void)toggleBackgroundLoop:(UISwitch *)sender {
    [self applyQuickSwitchIndex:3 on:sender.on];
}


- (void)showSettings {
    // v6.5.41: 先进入分组目录页（7 组 + 全部），点进某组才构建对应卡片
    AFSettingsDirectoryController6541 *directory = [[AFSettingsDirectoryController6541 alloc] init];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:directory];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:navigation animated:YES completion:nil];
}

- (void)clearLogs {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空管理" message:@"选择清理操作；运行日志与统计克数互不影响。" preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"仅清空运行日志（保留今日/累计克数）" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf clearRunningLogsOnly];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"仅清空今日/累计统计（保留日志）" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf clearStatsOnly];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"清空日志并重置能量统计克数" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        AntForestManager *manager = [AntForestManager sharedInstance];
        [manager.logRecord removeAllObjects];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"logRecord"];
        // v6.5.18: 清日志时一并清当天看板标记（不动统计克数）。
        [manager afClearDailyDoneMap6518ForDay:nil];
        manager.todayCollectedEnergy = 0;
        manager.totalCollectedEnergy = 0;
        // v6.0.0: 同时清 scoped key, 否则切号隔离后清空无效/回弹。
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:afPortStatsScopedKey(@"todayCollectedEnergy")];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:afPortStatsScopedKey(@"totalCollectedEnergy")];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:afPortStatsScopedKey(@"todayCollectedEnergyDate")];
        [[NSUserDefaults standardUserDefaults] setInteger:0 forKey:@"todayCollectedEnergy"];
        [[NSUserDefaults standardUserDefaults] setInteger:0 forKey:@"totalCollectedEnergy"];
        [[NSUserDefaults standardUserDefaults] synchronize];
        [manager checkAndResetTodayEnergyIfNeeded];
        [weakSelf resetLogReadingState];
        [weakSelf refresh];
        [manager recordStage:@"日志 · 已清空全部运行日志并重置能量统计"];
        afShowToast(@"日志与统计已清空");
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"按分类清理日志…" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf showClearCategorySheet];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"清空抓包探针记录" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [[AntForestManager sharedInstance] clearProbeLogs];
        afShowToast(@"抓包探针记录已清空");
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"设置日志保留条数…" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf showLogRetentionPicker];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"刷新当前 H5 页面" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [[AntForestManager sharedInstance] notifyActiveH5PageToRefresh];
        [[AntForestManager sharedInstance] recordStage:@"日志 · 已手动刷新当前 H5 页面"];
        afShowToast(@"已通知当前 H5 页面刷新");
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (alert.popoverPresentationController) {
        alert.popoverPresentationController.sourceView = self.view;
        alert.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    }
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)resetLogReadingState {
    self.lastTopLogRaw = nil;
    self.lastSeenLogCount = 0;
    self.unreadCount = 0;
    self.highlightKeys = [NSMutableSet set];
    self.highlightGeneration++;
    [self updateReturnTopButton];
}

- (void)clearRunningLogsOnly {
    AntForestManager *manager = [AntForestManager sharedInstance];
    [manager.logRecord removeAllObjects];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"logRecord"];
    // v6.5.18: 清日志时一并清当天看板标记（纯展示记账，语义与日志一致，不动统计克数）。
    [manager afClearDailyDoneMap6518ForDay:nil];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self resetLogReadingState];
    [manager notifyActiveH5PageToRefresh];
    [self refresh];
    [manager recordStage:@"日志 · 已清空运行日志（保留统计克数），并刷新当前 H5 页面"];
    afShowToast(@"运行日志已清空，已刷新当前 H5 页面");
}

- (void)clearStatsOnly {
    AntForestManager *manager = [AntForestManager sharedInstance];
    manager.todayCollectedEnergy = 0;
    manager.totalCollectedEnergy = 0;
    // v6.0.0: 同时清 scoped key, 否则切号隔离后清空无效/回弹。
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:afPortStatsScopedKey(@"todayCollectedEnergy")];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:afPortStatsScopedKey(@"totalCollectedEnergy")];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:afPortStatsScopedKey(@"todayCollectedEnergyDate")];
    [[NSUserDefaults standardUserDefaults] setInteger:0 forKey:@"todayCollectedEnergy"];
    [[NSUserDefaults standardUserDefaults] setInteger:0 forKey:@"totalCollectedEnergy"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [manager checkAndResetTodayEnergyIfNeeded];
    [self refresh];
    afShowToast(@"今日/累计统计已清零，日志保留");
}

- (void)showClearCategorySheet {
    NSArray<NSString *> *names = @[@"森林", @"庄园", @"海洋", @"农场", @"任务", @"系统"];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"按分类清理日志" message:@"只会移除所选分类的历史日志条目。" preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    for (NSInteger i = 0; i < (NSInteger)names.count; i++) {
        NSInteger cat = i + 1;
        NSString *name = names[i];
        [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"清理%@日志", name] style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
            AntForestManager *manager = AntForestManager.sharedInstance;
            NSMutableArray *kept = [NSMutableArray array];
            for (id obj in manager.logRecord) {
                NSString *raw = [obj isKindOfClass:NSString.class] ? obj : [obj description];
                NSString *body = raw ?: @"";
                NSRange nl = [body rangeOfString:@"\n"];
                if (nl.location != NSNotFound) body = [body substringFromIndex:nl.location + 1];
                if (afLogCategoryForText(body) != cat) [kept addObject:obj];
            }
            NSInteger removed = (NSInteger)manager.logRecord.count - (NSInteger)kept.count;
            [manager.logRecord setArray:kept];
            [weakSelf resetLogReadingState];
            [weakSelf refresh];
            [manager recordStage:[NSString stringWithFormat:@"日志 · 已按分类清理%@日志 %ld 条", name, (long)removed]];
            afShowToast([NSString stringWithFormat:@"已清理%@日志 %ld 条", name, (long)removed]);
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.view;
        sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)showLogRetentionPicker {
    AntForestManager *manager = AntForestManager.sharedInstance;
    NSArray<NSNumber *> *limits = @[@100, @200, @300, @500, @1000];
    NSMutableArray<NSString *> *opts = [NSMutableArray array];
    NSInteger cur = 1;
    for (NSInteger i = 0; i < (NSInteger)limits.count; i++) {
        [opts addObject:[NSString stringWithFormat:@"保留 %ld 条", (long)[limits[i] integerValue]]];
        if ([limits[i] integerValue] == manager.logRetentionLimit) cur = i;
    }
    __weak typeof(self) weakSelf = self;
    afPresentChoiceSheet(self, self.tableView, @"日志保留上限", @"超过上限时自动移除最早日志；不影响今日/累计统计。", opts, cur, ^(NSInteger index) {
        NSInteger limit = [limits[index] integerValue];
        manager.logRetentionLimit = limit;
        [NSUserDefaults.standardUserDefaults setInteger:limit forKey:@"logRetentionLimit"];
        [NSUserDefaults.standardUserDefaults synchronize];
        while (manager.logRecord.count > (NSUInteger)limit) [manager.logRecord removeObjectAtIndex:0];
        [weakSelf resetLogReadingState];
        [weakSelf refresh];
        [manager recordStage:[NSString stringWithFormat:@"日志 · 保留上限已设为 %ld 条", (long)limit]];
        afShowToast([NSString stringWithFormat:@"日志上限已设为 %ld 条", (long)limit]);
    });
}

- (void)copyDiagnosticLogs:(UIButton *)sender {
    AntForestManager *manager = AntForestManager.sharedInstance;
    [manager checkAndResetTodayEnergyIfNeeded];
    NSArray *logs = manager.logRecord.reverseObjectEnumerator.allObjects;
    NSPredicate *predicate = [NSPredicate predicateWithBlock:^BOOL(NSString *log, __unused NSDictionary *bindings) {
        return log.length > 0 && ![log containsString:@"[Diag]"] && ![log containsString:@"诊断 ·"] && !afIsQuietDisplayLog6934(log);
    }];
    NSArray *records = [logs filteredArrayUsingPredicate:predicate];
    NSString *rewardDesc = manager.enableAutoRewardTasks ? [NSString stringWithFormat:@"开（每日 %@）", manager.rewardTaskStartTime ?: @"07:00"] : @"关";
    NSString *header = [NSString stringWithFormat:@"AntForestPort-Ocean 收取日志\n导出时间：%@\n｜内存占用：%.0f MB\n配置：自动收取=%@，收取自己=%@，自动能量雨=%@，赚能量（打地鼠玩法）=%@，神奇海洋清理=%@，神奇海洋任务=%@，领奖励与森林寻宝=%@，AI摸鱼=%@，神奇物种任务=%@，芭芭农场做任务集肥料=%@，蚂蚁庄园=%@，新版保护地（大富翁）=%@，光盘与绿色打卡=%@，自动复活好友过期能量=%@，后台循环=%@，循环间隔=%ld 秒，定时收取=%@，打开蚂蚁森林自动浇水=%@，定时自动浇水=%@（%ld g，%lu 位好友），步数模拟=%@，无纸化阅读=%@，游戏广告跳过=%@\n统计：今日=%ld g，累计=%ld g，日志条目=%lu\n\n",
                      getCurrentDateTimeString(), afMemoryFootprintMB(), manager.enableAutoCollect ? @"开" : @"关", manager.enableSelfCollect ? @"开" : @"关", manager.enableAutoRain ? @"开" : @"关", manager.enableAutoEarn ? @"开" : @"关", manager.enableCleanOcean ? @"开" : @"关", manager.enableAutoOceanTasks ? @"开" : @"关", rewardDesc, manager.enableAutoAIFish ? @"开" : @"关", manager.enableAutoDodoTasks ? @"开" : @"关", manager.enableAutoFarmTasks ? @"开" : @"关", manager.enableAutoManor ? @"开" : @"关", manager.enableAutoPatrolNew ? @"开" : @"关", manager.enableAutoEcoLife ? @"开" : @"关", manager.enableAutoRevive ? @"开" : @"关", manager.enableBackgroundLoop ? @"开" : @"关", (long)manager.collectInterval, manager.enableScheduledCollect ? @"开" : @"关", manager.enableWaterOnLaunch ? @"开" : @"关", manager.enableAutoWater ? @"开" : @"关", (long)manager.waterGrams, (unsigned long)manager.waterFriendIds.count, AFStepSimulator.shared.enabled ? @"开" : @"关", [[AFBookRead shared] enabled] ? @"开" : @"关", afAdSpeedOn6922() ? @"开" : @"关", (long)manager.todayCollectedEnergy, (long)manager.totalCollectedEnergy, (unsigned long)records.count];
    NSMutableString *fullOutput = [NSMutableString stringWithString:header];
    if (records.count) {
        [fullOutput appendString:[records componentsJoinedByString:@"\n\n"]];
    } else {
        [fullOutput appendString:@"没有常规收取日志\n"];
    }
    
    NSArray *probes = manager.probeRecords;
    if (probes.count) {
        [fullOutput appendFormat:@"\n\n========================================\n📋 全量抓包探针数据（共 %lu 条）\n========================================\n\n", (unsigned long)probes.count];
        [fullOutput appendString:[probes componentsJoinedByString:@"\n\n"]];
    }
    
    UIPasteboard.generalPasteboard.string = fullOutput;
    [sender setImage:[UIImage systemImageNamed:@"checkmark"] forState:UIControlStateNormal];
    afShowToast([NSString stringWithFormat:@"已复制当前日志与设置（%lu 条）", (unsigned long)records.count]);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [sender setImage:[UIImage systemImageNamed:@"doc.on.doc"] forState:UIControlStateNormal];
    });
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.filteredEntries.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"LogCellV2";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    UILabel *seqLabel;
    UIImageView *icon;
    UILabel *timeLabel;
    UILabel *bodyLabel;
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.backgroundColor = [UIColor clearColor];
        cell.contentView.backgroundColor = [UIColor clearColor];

        seqLabel = [[UILabel alloc] init];
        seqLabel.tag = 10;
        seqLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium];
        seqLabel.textColor = afMutedColor();
        seqLabel.textAlignment = NSTextAlignmentRight;
        seqLabel.translatesAutoresizingMaskIntoConstraints = NO;

        icon = [[UIImageView alloc] init];
        icon.tag = 11;
        icon.contentMode = UIViewContentModeScaleAspectFit;
        icon.translatesAutoresizingMaskIntoConstraints = NO;

        timeLabel = [[UILabel alloc] init];
        timeLabel.tag = 12;
        timeLabel.font = [UIFont monospacedDigitSystemFontOfSize:11.5 weight:UIFontWeightRegular];
        timeLabel.textColor = afMutedColor();
        timeLabel.translatesAutoresizingMaskIntoConstraints = NO;

        bodyLabel = [[UILabel alloc] init];
        bodyLabel.tag = 13;
        bodyLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
        bodyLabel.textColor = [UIColor colorWithRed:0.12 green:0.14 blue:0.16 alpha:1.0];
        bodyLabel.numberOfLines = 0;
        bodyLabel.lineBreakMode = NSLineBreakByWordWrapping;
        bodyLabel.translatesAutoresizingMaskIntoConstraints = NO;

        [cell.contentView addSubview:seqLabel];
        [cell.contentView addSubview:icon];
        [cell.contentView addSubview:timeLabel];
        [cell.contentView addSubview:bodyLabel];
        [NSLayoutConstraint activateConstraints:@[
            [seqLabel.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:4],
            [seqLabel.centerYAnchor constraintEqualToAnchor:icon.centerYAnchor],
            [seqLabel.widthAnchor constraintEqualToConstant:34],

            [icon.leadingAnchor constraintEqualToAnchor:seqLabel.trailingAnchor constant:8],
            [icon.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor],
            [icon.widthAnchor constraintEqualToConstant:22],
            [icon.heightAnchor constraintEqualToConstant:22],

            [timeLabel.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
            [timeLabel.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:7],
            [timeLabel.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-6],

            [bodyLabel.leadingAnchor constraintEqualToAnchor:timeLabel.leadingAnchor],
            [bodyLabel.topAnchor constraintEqualToAnchor:timeLabel.bottomAnchor constant:2],
            [bodyLabel.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-6],
            [bodyLabel.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-7],
        ]];
    } else {
        seqLabel = [cell.contentView viewWithTag:10];
        icon = [cell.contentView viewWithTag:11];
        timeLabel = [cell.contentView viewWithTag:12];
        bodyLabel = [cell.contentView viewWithTag:13];
    }

    NSArray *entry = self.filteredEntries[indexPath.row];
    NSInteger seq = [entry[0] integerValue];
    NSString *raw = entry[1];
    seqLabel.text = [NSString stringWithFormat:@"%ld", (long)seq];

    NSString *timeStr = @"";
    NSString *bodyStr = raw;
    NSRange nl = [raw rangeOfString:@"\n"];
    if (nl.location != NSNotFound) {
        timeStr = [raw substringToIndex:nl.location];
        bodyStr = [raw substringFromIndex:nl.location + 1];
        if (timeStr.length >= 19 && [timeStr characterAtIndex:4] == '-') {
            timeStr = [timeStr substringFromIndex:5]; // 去掉 "2026-"，显示 "12-13 20:14:17"
        }
    }
    timeLabel.text = timeStr;
    bodyLabel.text = bodyStr;

    NSInteger cat = afLogCategoryForText(bodyStr);
    icon.image = afCategoryIcon(cat, 18);
    icon.tintColor = afCategoryColor(cat);
    NSString *entryKey = [NSString stringWithFormat:@"%@|%@", entry[0], raw ?: @""];
    BOOL isNewHighlight = [self.highlightKeys containsObject:entryKey];
    cell.contentView.backgroundColor = isNewHighlight ? afAlpha(afAccentGreen(), 0.16) : UIColor.clearColor;
    cell.contentView.layer.cornerRadius = 12;
    cell.contentView.layer.masksToBounds = YES;
    return cell;
}


- (void)showChangelog {
    afPushCard(self, [[AntForestChangelogPanel alloc] init]);
}

// v6.0.5: 日志面板点"今日能量"打开收取排行榜（本类自有方法，勿复用设置页的 showFriendRank61）。
// 关键：日志面板是裸 present 出来的、没有 navigationController，不能用 afPushCard（会静默返回=点了没反应）。
// 必须像 showSettings 一样把榜单包进 UINavigationController 再 present，榜单才有导航栏可返回。
// v6.9.45: 主面板「累计」行点击 → 数据总览（卡片方式弹出，关闭按钮返回；纯本地读取不发包）
- (void)showEnergyOverviewFromLog6945 {
    AFEnergyOverviewPanel6945 *panel = [[AFEnergyOverviewPanel6945 alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:panel];
    panel.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:panel
                                                                             action:@selector(closeModal6945)];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)showFriendRankFromLog604 {
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"afEnableFriendRank61"];
    AntForestFriendRankPanel61 *rankPanel = [[AntForestFriendRankPanel61 alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:rankPanel];
    // v6.1.2: 隐藏导航栏——旧版效果图榜单顶部只有小横条+分段控件，无导航栏/大标题（下拉即可关闭）。
    nav.navigationBarHidden = YES;
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        nav.sheetPresentationController.detents = @[[UISheetPresentationControllerDetent mediumDetent], [UISheetPresentationControllerDetent largeDetent]];
    }
    [self presentViewController:nav animated:YES completion:nil];
}

// v6.4.1: 日志面板右上角“日常任务状态”一键入口。移植原作者 v3.4.2 面板口径后直接 present
//   （面板自带 grabber + 标题 + 底部复制按钮，无需再包 UINavigationController），日志面板是裸 present 可直接唤起。
- (void)showDailyTaskStatusFromLog641 {
    AFDailyTaskStatusPanel *panel = [[AFDailyTaskStatusPanel alloc] init];
    panel.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = panel.sheetPresentationController;
        if (sheet) {
            sheet.detents = @[[UISheetPresentationControllerDetent mediumDetent], [UISheetPresentationControllerDetent largeDetent]];
            sheet.prefersGrabberVisible = NO;
            sheet.preferredCornerRadius = 28.0;
        }
    }
    [self presentViewController:panel animated:YES completion:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self syncQuickSwitchStates];
    [self updateGlobalAutomationButton];
}

- (UIView *)quickTileWithTitle:(NSString *)title icon:(NSString *)iconName switchTag:(NSInteger)swTag showTimeButton:(BOOL)showTimeButton {
    UIView *tile = [[UIView alloc] init];
    tile.tag = swTag;
    tile.accessibilityIdentifier = title;
    tile.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.72];
    tile.layer.cornerRadius = 16;
    tile.layer.borderWidth = 1;
    tile.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.9].CGColor;
    tile.translatesAutoresizingMaskIntoConstraints = NO;

    UIImageView *icon = [[UIImageView alloc] initWithImage:afSymbolImage(iconName, @"circle.fill", 17, UIImageSymbolWeightSemibold)];
    icon.tintColor = afDeepTeal();
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.userInteractionEnabled = NO;
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    [icon.widthAnchor constraintEqualToConstant:18].active = YES;
    [icon.heightAnchor constraintEqualToConstant:18].active = YES;

    UILabel *label = [[UILabel alloc] init];
    label.text = title;
    label.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold];
    label.textColor = afInkColor();
    label.textAlignment = NSTextAlignmentCenter;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.8;
    label.userInteractionEnabled = NO;
    label.translatesAutoresizingMaskIntoConstraints = NO;

    UISwitch *sw = [[UISwitch alloc] init];
    sw.tag = swTag;
    afStyleSwitch(sw);
    [sw addTarget:self action:@selector(onQuickSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    UIView *swBox = afScaledSwitchBox(sw, 0.62);

    UIStackView *col = nil;
    if (showTimeButton) {
        UIButton *timeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        timeBtn.tag = 1008;
        timeBtn.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:9 weight:UIFontWeightSemibold];
        [timeBtn setTitleColor:afMutedColor() forState:UIControlStateNormal];
        NSString *t = AntForestManager.sharedInstance.scheduledGlobalShutdownTime ?: @"23:00";
        [timeBtn setTitle:[NSString stringWithFormat:@"%@ ▾", t] forState:UIControlStateNormal];
        [timeBtn addTarget:self action:@selector(showScheduledShutdownTimePicker) forControlEvents:UIControlEventTouchUpInside];
        [self.shutdownTimeButtons addObject:timeBtn];
        UIStackView *controls = [[UIStackView alloc] initWithArrangedSubviews:@[timeBtn, swBox]];
        controls.axis = UILayoutConstraintAxisHorizontal;
        controls.alignment = UIStackViewAlignmentCenter;
        controls.spacing = -2;
        col = [[UIStackView alloc] initWithArrangedSubviews:@[icon, label, controls]];
    } else {
        col = [[UIStackView alloc] initWithArrangedSubviews:@[icon, label, swBox]];
    }
    col.axis = UILayoutConstraintAxisVertical;
    col.alignment = UIStackViewAlignmentCenter;
    col.spacing = 0;
    col.translatesAutoresizingMaskIntoConstraints = NO;
    [tile addSubview:col];
    [NSLayoutConstraint activateConstraints:@[
        [col.centerXAnchor constraintEqualToAnchor:tile.centerXAnchor],
        [col.topAnchor constraintEqualToAnchor:tile.topAnchor constant:4],
        [col.bottomAnchor constraintLessThanOrEqualToAnchor:tile.bottomAnchor constant:-2],
        [col.leadingAnchor constraintGreaterThanOrEqualToAnchor:tile.leadingAnchor constant:2],
        [col.trailingAnchor constraintLessThanOrEqualToAnchor:tile.trailingAnchor constant:-2],
    ]];
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onQuickTileLongPress:)];
    lp.minimumPressDuration = 0.4;
    [tile addGestureRecognizer:lp];
    return tile;
}

- (UIStackView *)buildQuickSwitchBar {
    UIStackView *bar = [[UIStackView alloc] init];
    bar.axis = UILayoutConstraintAxisHorizontal;
    bar.distribution = UIStackViewDistributionFillEqually;
    bar.spacing = 6;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    NSArray<NSString *> *titles = @[@"偷取能量", @"任务总闸", @"定时关闭", @"后台循环"];
    NSArray<NSString *> *icons = @[@"hand.raised.fill", @"switch.2", @"power", @"clock.arrow.circlepath"];
    NSMutableArray<UISwitch *> *switches = [NSMutableArray array];
    for (NSInteger i = 0; i < 4; i++) {
        UIView *tile = [self quickTileWithTitle:titles[i] icon:icons[i] switchTag:101 + i showTimeButton:(i == 2)];
        [bar addArrangedSubview:tile];
        UISwitch *sw = nil;
        if (i != 2) {
            // find switch in tile subtree
            NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:tile];
            while (queue.count) {
                UIView *v = queue.firstObject; [queue removeObjectAtIndex:0];
                if ([v isKindOfClass:UISwitch.class]) { sw = (UISwitch *)v; break; }
                [queue addObjectsFromArray:v.subviews];
            }
        } else {
            // shutdown column uses time button + tap on label? add small switch omitted; use switch kept as overlay not possible; add switch below via column?
            NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:tile];
            while (queue.count) {
                UIView *v = queue.firstObject; [queue removeObjectAtIndex:0];
                if ([v isKindOfClass:UISwitch.class]) { sw = (UISwitch *)v; break; }
                [queue addObjectsFromArray:v.subviews];
            }
        }
        if (sw) [switches addObject:sw];
    }
    self.quickSwitches = switches;
    // 定时关闭列缺少开关时，改为点击时间按钮旁边的小开关由底部快捷开关控制；这里把该列时间按钮改为长按说明+点击改时刻
    return bar;
}


- (void)onQuickSwitchChanged:(UISwitch *)sender {
    NSInteger idx = (NSInteger)(sender.tag % 100) - 1;
    if (idx < 0 || idx > 3) return;
    [self applyQuickSwitchIndex:idx on:sender.on];
}

- (void)applyQuickSwitchIndex:(NSInteger)idx on:(BOOL)on {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (idx == 0) {
        mgr.enableAutoCollect = on;
        [defaults setBool:on forKey:@"enableAutoCollect"];
        if (on) {
            if (mgr.enableGlobalAutomation && mgr.enableBackgroundLoop) [mgr startAutoCollectTimerWithInterval:mgr.collectInterval ?: 300];
            if (mgr.enableScheduledCollect) [mgr startScheduledCollectTimer];
            if (mgr.enableGlobalAutomation && !mgr.enableBackgroundLoop && mgr.jsBridge) [mgr autoCollectBubbles];
        } else {
            // v6.4.5: 关掉偷取能量不再连带停掉日常任务——仅当任务总闸也关时才停主循环定时器
            if (!mgr.enableDailyTasks) [mgr stopAutoCollectTimer];
            [mgr.scheduledCollectTimer invalidate]; mgr.scheduledCollectTimer = nil;
        }
        [mgr recordStage:[NSString stringWithFormat:@"收取 · 自动收取已%@", on ? @"开启" : @"关闭"]];
    } else if (idx == 1) {
        mgr.enableDailyTasks = on;
        [defaults setBool:on forKey:@"enableDailyTasks"];
        // v6.4.5: 任务总闸独立驱动主循环定时器，不再依赖偷取能量开关
        if (on && mgr.enableGlobalAutomation && mgr.enableBackgroundLoop) [mgr startAutoCollectTimerWithInterval:mgr.collectInterval ?: 300];
        [mgr recordStage:[NSString stringWithFormat:@"任务总闸 · 已%@", on ? @"开启" : @"关闭"]];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"AFDailyTasksChanged" object:nil];
    } else if (idx == 2) {
        mgr.enableScheduledGlobalShutdown = on;
        [defaults setBool:on forKey:@"enableScheduledGlobalShutdown"];
        if (on) [mgr startScheduledGlobalShutdownTimer];
        [mgr recordStage:[NSString stringWithFormat:@"定时关闭 · 用户已%@（每日 %@）", on ? @"开启" : @"关闭", mgr.scheduledGlobalShutdownTime ?: @"23:00"]];
    } else {
        mgr.enableBackgroundLoop = on;
        [defaults setBool:on forKey:@"enableBackgroundLoop"];
        if (on && (mgr.enableAutoCollect || mgr.enableDailyTasks) && mgr.enableGlobalAutomation) [mgr startAutoCollectTimerWithInterval:mgr.collectInterval ?: 300]; // v6.4.5: 解耦日常任务
        else if (!on) [mgr stopAutoCollectTimer];
        [mgr recordStage:[NSString stringWithFormat:@"收取 · 后台循环已%@", on ? @"开启" : @"关闭"]];
    }
    [defaults synchronize];
    [self syncQuickSwitchStates];
    [self updateGlobalAutomationButton];
    NSArray<NSString *> *names = @[@"偷取能量", @"任务总闸", @"定时关闭", @"后台循环"];
    afShowToast([NSString stringWithFormat:@"%@已%@", names[idx], on ? @"开启" : @"关闭"]);
}

- (void)syncQuickSwitchStates {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    NSArray<NSNumber *> *values = @[@(mgr.enableAutoCollect), @(mgr.enableDailyTasks), @(mgr.enableScheduledGlobalShutdown), @(mgr.enableBackgroundLoop)];
    for (UISwitch *sw in self.quickSwitches) {
        NSInteger idx = (NSInteger)(sw.tag % 100) - 1;
        if (idx >= 0 && idx < 4) sw.on = [values[idx] boolValue];
    }
    if (self.autoSwitch) self.autoSwitch.on = mgr.enableAutoCollect;
    if (self.selfSwitch) self.selfSwitch.on = mgr.enableSelfCollect;
    if (self.rainSwitch) self.rainSwitch.on = mgr.enableAutoRain;
    if (self.loopSwitch) self.loopSwitch.on = mgr.enableBackgroundLoop;
    if (self.statusLabel) self.statusLabel.text = mgr.enableAutoCollect ? @"运行中" : @"已关闭";
    NSString *time = mgr.scheduledGlobalShutdownTime ?: @"23:00";
    for (UIButton *btn in self.shutdownTimeButtons) {
        [btn setTitle:[NSString stringWithFormat:@"%@ ▾", time] forState:UIControlStateNormal];
    }
}

- (void)updateGlobalAutomationButton {
    if (!self.globalPowerButton) return;
    BOOL on = AntForestManager.sharedInstance.enableGlobalAutomation;
    self.globalPowerButton.backgroundColor = on ? afAccentGreen() : afThemeColor(0x8A9BA8, 1.0);
    self.globalPowerButton.accessibilityLabel = on ? @"全局自动化总开关（当前开启）" : @"全局自动化总开关（当前关闭）";
}

- (void)toggleGlobalAutomation {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    BOOL newState = !mgr.enableGlobalAutomation;
    UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [feedback impactOccurred];
    [mgr setGlobalAutomationEnabled:newState persist:YES];
    [mgr recordStage:newState ? @"全局自动化 · 已开启，按各功能原有开关状态运行" : @"全局自动化 · 已关闭全部自动任务（后台循环同步关闭）"];
    [self updateGlobalAutomationButton];
    [self syncQuickSwitchStates];
    afShowToast(newState ? @"全局自动化已开启" : @"全局自动化已关闭（含收取与后台循环）");
}

- (void)onQuickStateChanged {
    [self syncQuickSwitchStates];
    [self updateGlobalAutomationButton];
}

- (void)showScheduledShutdownTimePicker {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    afPresentTimePicker(self, @"定时关闭全局自动化", mgr.scheduledGlobalShutdownTime ?: @"23:00", ^(NSString *newTime) {
        mgr.scheduledGlobalShutdownTime = newTime;
        [NSUserDefaults.standardUserDefaults setObject:newTime forKey:@"scheduledGlobalShutdownTime"];
        [NSUserDefaults.standardUserDefaults removeObjectForKey:@"lastScheduledGlobalShutdownDay"];
        [NSUserDefaults.standardUserDefaults synchronize];
        [mgr startScheduledGlobalShutdownTimer];
        [mgr recordStage:[NSString stringWithFormat:@"定时关闭 · 时间已修改为 %@", newTime]];
        [self syncQuickSwitchStates];
        afShowToast([NSString stringWithFormat:@"已设置每日 %@ 自动关闭", newTime]);
    });
}

- (void)onQuickTileLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    NSInteger idx = (NSInteger)gesture.view.tag - 101;
    NSArray<NSString *> *titles = @[@"偷取能量", @"任务总闸", @"定时关闭", @"后台循环"];
    NSArray<NSString *> *exps = @[
        @"偷取能量（自动收取）：智能扫描好友成熟能量并自动收取。受全局自动化总控，并受森林风控冷却约束；关闭后不会扫描好友能量。",
        @"任务总闸：控制 16 项日常任务整体（看板 16 项、串行链模块单独计）。关闭时这些任务一律不发请求；与全局自动化、静默时段是“与”的关系，步数模拟不受总闸约束。设置页顶部提示卡变橙时可点开直接开启。",
        @"定时关闭：到达设定时刻（默认 23:00）自动关闭全局自动化并停掉真后台，不会自动恢复。点此列的时间按钮可修改关闭时刻。",
        @"后台循环：按设定分钟数（默认 5 分钟，范围 1–60）在后台循环巡检收能量、照看庄园与任务；它只决定多久跑一轮，不决定跑哪些任务。"
    ];
    if (idx < 0 || idx > 3) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"说明 · %@", titles[idx]] message:exps[idx] preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)onCategoryLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    NSInteger cat = gesture.view.tag;
    NSArray<NSString *> *names = @[@"全部", @"森林", @"庄园", @"海洋", @"农场", @"任务", @"系统"];
    if (cat < 1 || cat > 6) return;
    AntForestManager *manager = AntForestManager.sharedInstance;
    NSMutableArray<NSString *> *matched = [NSMutableArray array];
    for (id obj in manager.logRecord) {
        NSString *raw = [obj isKindOfClass:NSString.class] ? obj : [obj description];
        NSString *body = raw ?: @"";
        NSRange nl = [body rangeOfString:@"\n"];
        if (nl.location != NSNotFound) body = [body substringFromIndex:nl.location + 1];
        if (afLogCategoryForText(body) == cat) [matched addObject:raw ?: @""];
    }
    NSString *name = names[cat];
    if (!matched.count) {
        afShowToast([NSString stringWithFormat:@"暂无%@分类日志", name]);
        return;
    }
    NSString *text = [matched componentsJoinedByString:@"\n\n"];
    afCopyTextWithToast(text, [NSString stringWithFormat:@"已复制%@日志（%lu 条）", name, (unsigned long)matched.count]);
    [manager recordStage:[NSString stringWithFormat:@"日志 · 长按分类复制%@日志 %lu 条", name, (unsigned long)matched.count]];
}

- (void)returnToLatestLogs {
    self.unreadCount = 0;
    self.lastSeenLogCount = (NSInteger)AntForestManager.sharedInstance.logRecord.count;
    self.highlightKeys = [NSMutableSet set];
    [self.tableView setContentOffset:CGPointZero animated:YES];
    [self refresh];
}

- (void)updateReturnTopButton {
    if (!self.returnTopButton) return;
    BOOL show = self.tableView.contentOffset.y > 50.0 || self.unreadCount > 0;
    self.returnTopButton.hidden = !show;
    NSString *title = self.unreadCount > 0 ? [NSString stringWithFormat:@"返回最新 (%ld)", (long)self.unreadCount] : @"返回最新";
    [self.returnTopButton setTitle:title forState:UIControlStateNormal];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (scrollView != self.tableView) return;
    if (scrollView.contentOffset.y <= 12.0 && self.unreadCount > 0) {
        self.unreadCount = 0;
        self.lastSeenLogCount = (NSInteger)AntForestManager.sharedInstance.logRecord.count;
    }
    [self updateReturnTopButton];
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    if (scrollView == self.tableView) [self updateReturnTopButton];
}

- (void)dealloc {
    [self.routineProgressTimer invalidate];
    self.routineProgressTimer = nil;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end

static void showLogPanel(UIButton *button) {
    static __weak AntForestLogPanel *sActiveLogPanel = nil;
    if (sActiveLogPanel && sActiveLogPanel.presentingViewController) return; // 面板已打开，避免重复叠加
    UIResponder *responder = button;
    while (responder && ![responder isKindOfClass:[UIViewController class]]) responder = responder.nextResponder;
    UIViewController *presenter = (UIViewController *)responder;
    if (!presenter) presenter = [UIApplication sharedApplication].keyWindow.rootViewController;
    for (UIViewController *vc = presenter; vc; vc = vc.presentedViewController) {
        if ([vc isKindOfClass:[AntForestLogPanel class]]) return; // 已有日志面板（含正在弹出），不重复创建造成按钮重影
    }
    while (presenter.presentedViewController) presenter = presenter.presentedViewController;
    if (!presenter) return;
    AntForestLogPanel *panel = [[AntForestLogPanel alloc] init];
    sActiveLogPanel = panel;
    panel.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        // 默认半屏打开，可上拉展开为全屏
        panel.sheetPresentationController.detents = @[[UISheetPresentationControllerDetent mediumDetent], [UISheetPresentationControllerDetent largeDetent]];
        panel.sheetPresentationController.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierMedium;
        panel.sheetPresentationController.prefersGrabberVisible = YES;
    }
    [presenter presentViewController:panel animated:YES completion:nil];
}

static BOOL buttonIsCollapsed(UIButton *button) {
    return [objc_getAssociatedObject(button, AntForestButtonCollapsedKey) boolValue];
}

static BOOL buttonIsOnLeft(UIButton *button) {
    NSNumber *side = [[NSUserDefaults standardUserDefaults] objectForKey:AntForestButtonSideKey];
    return side ? side.boolValue : button.center.x <= button.superview.bounds.size.width / 2;
}

static CGFloat buttonCenterY(UIButton *button) {
    UIView *view = button.superview;
    UIEdgeInsets safe = view.safeAreaInsets;
    return MIN(MAX(button.center.y, safe.top + 24), view.bounds.size.height - safe.bottom - 24);
}

static void saveButtonPosition(UIButton *button, BOOL left) {
    UIView *view = button.superview;
    if (!view.bounds.size.width || !view.bounds.size.height) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setFloat:button.center.x / view.bounds.size.width forKey:AntForestButtonXKey];
    [defaults setFloat:button.center.y / view.bounds.size.height forKey:AntForestButtonYKey];
    [defaults setBool:left forKey:AntForestButtonSideKey];
}

static void setButtonCollapsed(UIButton *button, BOOL collapsed, BOOL animated) {
    UIView *view = button.superview;
    if (!view) return;
    BOOL left = buttonIsOnLeft(button);
    UIEdgeInsets safe = view.safeAreaInsets;
    CGFloat scale = 0.72;
    CGFloat visibleWidth = 14;
    CGFloat halfWidth = button.bounds.size.width * scale / 2;
    CGPoint center = CGPointMake(left ? safe.left - halfWidth + visibleWidth : view.bounds.size.width - safe.right + halfWidth - visibleWidth, buttonCenterY(button));
    if (!collapsed) center.x = left ? safe.left + 24 : view.bounds.size.width - safe.right - 24;
    void (^changes)(void) = ^{
        button.transform = collapsed ? CGAffineTransformMakeScale(scale, scale) : CGAffineTransformIdentity;
        button.alpha = collapsed ? 0.88 : 1.0;
        button.center = center;
    };
    if (animated) [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut animations:changes completion:nil];
    else changes();
    objc_setAssociatedObject(button, AntForestButtonCollapsedKey, @(collapsed), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void scheduleButtonCollapse(UIButton *button) {
    NSInteger token = [objc_getAssociatedObject(button, AntForestButtonCollapseTokenKey) integerValue] + 1;
    objc_setAssociatedObject(button, AntForestButtonCollapseTokenKey, @(token), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (button.superview && [objc_getAssociatedObject(button, AntForestButtonCollapseTokenKey) integerValue] == token) {
            setButtonCollapsed(button, YES, YES);
        }
    });
}

static void expandButton(UIButton *button) {
    NSInteger token = [objc_getAssociatedObject(button, AntForestButtonCollapseTokenKey) integerValue] + 1;
    objc_setAssociatedObject(button, AntForestButtonCollapseTokenKey, @(token), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (buttonIsCollapsed(button)) setButtonCollapsed(button, NO, YES);
}

static void dockButton(UIButton *button) {
    UIView *view = button.superview;
    if (!view) return;
    BOOL left = button.center.x <= view.bounds.size.width / 2;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setBool:left forKey:AntForestButtonSideKey];
    CGFloat w = MAX(1.0, view.bounds.size.width);
    CGFloat h = MAX(1.0, view.bounds.size.height);
    [d setFloat:(left ? 24.0 / w : 1.0 - 24.0 / w) forKey:AntForestButtonXKey];
    [d setFloat:button.center.y / h forKey:AntForestButtonYKey];
    [d synchronize];
    setButtonCollapsed(button, NO, YES);
    scheduleButtonCollapse(button);
}

static void handleButtonPan(id controller, SEL _cmd, UIPanGestureRecognizer *gesture) {
    UIButton *button = (UIButton *)gesture.view;
    UIView *view = button.superview;
    if (!view) return;
    CGPoint translation = [gesture translationInView:view];
    if (buttonIsCollapsed(button)) {
        BOOL inward = buttonIsOnLeft(button) ? translation.x > 10 : translation.x < -10;
        if (inward) {
            expandButton(button);
            [gesture setTranslation:CGPointZero inView:view];
        } else if (gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled) {
            scheduleButtonCollapse(button);
        }
        return;
    }
    if (gesture.state == UIGestureRecognizerStateBegan) expandButton(button);
    if (gesture.state == UIGestureRecognizerStateChanged || gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled) {
        CGPoint center = CGPointMake(button.center.x + translation.x, button.center.y + translation.y);
        UIEdgeInsets safe = view.safeAreaInsets;
        center.x = MIN(MAX(center.x, safe.left + 24), view.bounds.size.width - safe.right - 24);
        center.y = MIN(MAX(center.y, safe.top + 24), view.bounds.size.height - safe.bottom - 24);
        button.center = center;
        [gesture setTranslation:CGPointZero inView:view];
    }
    if (gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled) dockButton(button);
}

static UIButton *sLeafRestoreDot = nil;
static BOOL sLeafHiddenByGesture = NO;
static NSTimeInterval sLeafLongPressSuppressTapUntil = 0;

static void attachLeafPan(UIButton *button, UIView *parentView) {
    if (!button || !parentView) return;
    for (UIGestureRecognizer *gr in [button.gestureRecognizers copy]) {
        if ([gr isKindOfClass:UIPanGestureRecognizer.class]) [button removeGestureRecognizer:gr];
    }
    Class targetClass = parentView.class;
    if (!class_getInstanceMethod(targetClass, @selector(antforestHandlePan:))) {
        class_addMethod(targetClass, @selector(antforestHandlePan:), (IMP)handleButtonPan, "v@:@");
    }
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:parentView action:@selector(antforestHandlePan:)];
    pan.cancelsTouchesInView = NO;
    [button addGestureRecognizer:pan];
}

static void keepAliveApply(BOOL enabled, BOOL announce);
static void handleLeafLongPress(id controller, SEL _cmd, UILongPressGestureRecognizer *gesture);

static void attachLeafLongPress(UIButton *button, UIView *parentView) {
    if (!button || !parentView) return;
    for (UIGestureRecognizer *gr in [button.gestureRecognizers copy]) {
        if ([gr isKindOfClass:UILongPressGestureRecognizer.class]) [button removeGestureRecognizer:gr];
    }
    Class targetClass = parentView.class;
    if (!class_getInstanceMethod(targetClass, @selector(antforestHandleLeafLongPress:))) {
        class_addMethod(targetClass, @selector(antforestHandleLeafLongPress:), (IMP)handleLeafLongPress, "v@:@");
    }
    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:parentView action:@selector(antforestHandleLeafLongPress:)];
    longPress.minimumPressDuration = 0.8;
    longPress.allowableMovement = 12;
    [button addGestureRecognizer:longPress];
}

static void handleLeafSingleTap(id controller, SEL _cmd, UITapGestureRecognizer *gesture) {
    if (gesture.state != UIGestureRecognizerStateEnded) return;
    UIButton *button = (UIButton *)gesture.view;
    if (![button isKindOfClass:UIButton.class]) return;
    if (sLeafHiddenByGesture) return;
    if ([[NSDate date] timeIntervalSinceReferenceDate] < sLeafLongPressSuppressTapUntil) return;
    if (buttonIsCollapsed(button)) {
        expandButton(button);
        scheduleButtonCollapse(button);
    } else {
        showLogPanel(button);
    }
}

static void handleLeafDoubleTap(id controller, SEL _cmd, UITapGestureRecognizer *gesture) {
    if (gesture.state != UIGestureRecognizerStateEnded) return;
    UIButton *button = (UIButton *)gesture.view;
    UIView *view = button.superview;
    if (!view) return;
    sLeafHiddenByGesture = YES;
    button.hidden = YES;
    if (sLeafRestoreDot) [sLeafRestoreDot removeFromSuperview];
    UIButton *dot = [UIButton buttonWithType:UIButtonTypeCustom];
    dot.tag = AntForestButtonTag + 77;
    dot.backgroundColor = [UIColor colorWithRed:0.06 green:0.22 blue:0.14 alpha:0.55];
    dot.layer.cornerRadius = 10;
    dot.frame = CGRectMake(button.center.x - 10, button.center.y - 10, 20, 20);
    UIImage *img = [UIImage systemImageNamed:@"leaf.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:10 weight:UIImageSymbolWeightSemibold]];
    [dot setImage:img forState:UIControlStateNormal];
    dot.tintColor = UIColor.whiteColor;
    __weak UIButton *weakDot = dot;
    __weak UIButton *weakButton = button;
    [dot addAction:[UIAction actionWithHandler:^(__kindof UIAction * _Nonnull action) {
        sLeafHiddenByGesture = NO;
        [weakDot removeFromSuperview];
        sLeafRestoreDot = nil;
        weakButton.hidden = NO;
        expandButton(weakButton);
        scheduleButtonCollapse(weakButton);
        afShowToast(@"绿叶已恢复显示");
    }] forControlEvents:UIControlEventTouchUpInside];
    [view addSubview:dot];
    sLeafRestoreDot = dot;
    [[AntForestManager sharedInstance] recordStage:@"悬浮绿叶 · 已通过双击隐藏（点边缘小圆点恢复）"];
    afShowToast(@"绿叶已隐藏，点边缘小圆点恢复");
}

static void attachLeafTapGestures(UIButton *button, UIView *parentView) {
    if (!button || !parentView) return;
    Class targetClass = parentView.class;
    if (!class_getInstanceMethod(targetClass, @selector(antforestHandleLeafTap:))) {
        class_addMethod(targetClass, @selector(antforestHandleLeafTap:), (IMP)handleLeafSingleTap, "v@:@");
    }
    if (!class_getInstanceMethod(targetClass, @selector(antforestHandleLeafDoubleTap:))) {
        class_addMethod(targetClass, @selector(antforestHandleLeafDoubleTap:), (IMP)handleLeafDoubleTap, "v@:@");
    }
    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:parentView action:@selector(antforestHandleLeafDoubleTap:)];
    doubleTap.numberOfTapsRequired = 2;
    UITapGestureRecognizer *singleTap = [[UITapGestureRecognizer alloc] initWithTarget:parentView action:@selector(antforestHandleLeafTap:)];
    singleTap.numberOfTapsRequired = 1;
    [singleTap requireGestureRecognizerToFail:doubleTap];
    [button addGestureRecognizer:doubleTap];
    [button addGestureRecognizer:singleTap];
}

#pragma mark - 常驻后台（3 段静音 WAV 循环 + 续播重建 + 播完检查 + 定时关闭 + 状态自检）

static NSString * const kKeepAliveDefaultsKey = @"keepAliveBackgroundEnabled";
static NSString * const kKeepAliveScheduledEnabledKey = @"trueBackgroundScheduledShutdownEnabled";
static NSString * const kKeepAliveScheduledTimeKey = @"trueBackgroundScheduledShutdownTime";
static NSString * const kKeepAliveScheduledLastDayKey = @"trueBackgroundScheduledShutdownLastDay";
static NSString * const kKeepAliveHeartbeatKey = @"keepAliveLastHeartbeatAt";
// 移植原作者 v3.5.1: 真后台启动后自动关闭时长（0=不限制, 30=半小时, 60=一小时, 120=两小时）
static NSString * const kKeepAliveAutoOffDurationKey = @"keepAliveAutoOffDurationMinutes";
static NSString * const kKeepAliveAutoOffDeadlineKey = @"keepAliveAutoOffDeadlineAt";
static NSString *keepAliveAutoOffDurationLabel(NSInteger minutes) {
    if (minutes == 30) return @"半小时";
    if (minutes == 60) return @"一小时";
    if (minutes == 120) return @"两小时";
    return @"不限制";
}
static const NSInteger AntForestKeepAliveBadgeTag = 941205;
static AVAudioPlayer *sKeepAlivePlayer = nil;
static NSInteger sKeepAliveWavIndex = 0;
static NSTimeInterval sKeepAliveLastHeartbeatAt = 0;
static NSUInteger sKeepAliveHeartbeatCount = 0;
static NSUInteger sKeepAliveRebuildCount = 0;
static BOOL sKeepAliveRequested = NO;
static BOOL sKeepAliveMonitorStarted = NO;
static BOOL sKeepAliveSessionActive = NO;
static NSMutableArray<NSString *> *sKeepAliveEvents = nil;
static id sKeepAliveAudioDelegate = nil;

static void keepAlivePlayCurrentSegment(void);

@interface AFKeepAliveAudioDelegate : NSObject <AVAudioPlayerDelegate>
@end
@implementation AFKeepAliveAudioDelegate
- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    (void)player; (void)flag;
    if (!sKeepAliveRequested) return;
    sKeepAliveWavIndex = (sKeepAliveWavIndex + 1) % 3;
    keepAlivePlayCurrentSegment();
}
@end

static BOOL keepAliveEnabled(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:kKeepAliveDefaultsKey];
}

static void keepAliveLogEvent(NSString *event) {
    if (!event.length) return;
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    fmt.dateFormat = @"HH:mm:ss";
    NSString *line = [NSString stringWithFormat:@"%@ %@", [fmt stringFromDate:[NSDate date]], event];
    if (!sKeepAliveEvents) sKeepAliveEvents = [NSMutableArray array];
    [sKeepAliveEvents addObject:line];
    while (sKeepAliveEvents.count > 12) [sKeepAliveEvents removeObjectAtIndex:0];
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"AFKeepAliveStatusUpdated" object:nil];
    });
}

static void afWriteSilentWav(NSString *path, double seconds) {
    if (!path.length || [NSFileManager.defaultManager fileExistsAtPath:path]) return;
    uint32_t sampleRate = 8000;
    uint32_t samples = (uint32_t)MAX(1.0, seconds * sampleRate);
    uint32_t dataSize = samples * 2;
    uint32_t riffSize = 36 + dataSize;
    NSMutableData *data = [NSMutableData data];
    [data appendBytes:"RIFF" length:4];
    [data appendBytes:&riffSize length:4];
    [data appendBytes:"WAVEfmt " length:8];
    uint32_t fmtSize = 16; [data appendBytes:&fmtSize length:4];
    uint16_t audioFormat = 1; [data appendBytes:&audioFormat length:2];
    uint16_t channels = 1; [data appendBytes:&channels length:2];
    [data appendBytes:&sampleRate length:4];
    uint32_t byteRate = sampleRate * 2; [data appendBytes:&byteRate length:4];
    uint16_t blockAlign = 2; [data appendBytes:&blockAlign length:2];
    uint16_t bitsPerSample = 16; [data appendBytes:&bitsPerSample length:2];
    [data appendBytes:"data" length:4];
    [data appendBytes:&dataSize length:4];
    [data appendData:[NSMutableData dataWithLength:dataSize]];
    [data writeToFile:path atomically:YES];
}

static NSString *keepAliveWavPathForIndex(NSInteger index) {
    NSArray<NSNumber *> *durations = @[@1.2, @1.8, @1.5];
    NSInteger idx = ((index % 3) + 3) % 3;
    NSString *name = [NSString stringWithFormat:@"AntForestPort-keepalive-%ld.wav", (long)(idx + 1)];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    afWriteSilentWav(path, [durations[idx] doubleValue]);
    return path;
}

static void keepAlivePlayCurrentSegment(void) {
    if (!sKeepAliveRequested) return;
    @try {
        NSError *error = nil;
        AVAudioSession *session = [AVAudioSession sharedInstance];
        [session setCategory:AVAudioSessionCategoryPlayback withOptions:AVAudioSessionCategoryOptionMixWithOthers error:&error];
        sKeepAliveSessionActive = [session setActive:YES error:&error];
        if (!sKeepAliveAudioDelegate) sKeepAliveAudioDelegate = [[AFKeepAliveAudioDelegate alloc] init];
        NSString *path = keepAliveWavPathForIndex(sKeepAliveWavIndex);
        AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] error:&error];
        if (!player) {
            keepAliveLogEvent(@"重建保活播放器失败，下一心跳重试");
            return;
        }
        player.delegate = (id<AVAudioPlayerDelegate>)sKeepAliveAudioDelegate;
        player.numberOfLoops = 0;
        [player prepareToPlay];
        sKeepAlivePlayer = player;
        [player play];
        sKeepAliveRebuildCount++;
        sKeepAliveLastHeartbeatAt = [[NSDate date] timeIntervalSince1970];
        [NSUserDefaults.standardUserDefaults setDouble:sKeepAliveLastHeartbeatAt forKey:kKeepAliveHeartbeatKey];
    } @catch (NSException *exception) {
        keepAliveLogEvent([NSString stringWithFormat:@"保活播放异常：%@", exception.reason ?: @""]);
    }
}

static void keepAliveAudioStart(void) {
    if (sKeepAlivePlayer && sKeepAlivePlayer.playing) return;
    keepAlivePlayCurrentSegment();
}

static void keepAliveAudioStop(void) {
    [sKeepAlivePlayer stop];
    sKeepAlivePlayer = nil;
    sKeepAliveSessionActive = NO;
}

static void keepAliveRefreshBadge(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ keepAliveRefreshBadge(); });
        return;
    }
    BOOL on = sKeepAliveRequested;
    for (UIWindow *win in UIApplication.sharedApplication.windows) {
        UIView *found = [win viewWithTag:AntForestButtonTag];
        if (![found isKindOfClass:UIButton.class]) continue;
        UIButton *button = (UIButton *)found;
        UIView *badge = [button viewWithTag:AntForestKeepAliveBadgeTag];
        if (!on) {
            [badge removeFromSuperview];
            continue;
        }
        if (!badge) {
            badge = [[UIView alloc] init];
            badge.tag = AntForestKeepAliveBadgeTag;
            badge.backgroundColor = [UIColor colorWithRed:0.20 green:0.85 blue:0.45 alpha:1.0];
            badge.layer.cornerRadius = 5;
            badge.layer.borderWidth = 2;
            badge.layer.borderColor = UIColor.whiteColor.CGColor;
            badge.userInteractionEnabled = NO;
            badge.frame = CGRectMake(button.bounds.size.width - 13, -1, 10, 10);
            [button addSubview:badge];
        }
    }
}

static NSString *keepAliveBackgroundModesString(void) {
    id modes = [NSBundle.mainBundle.infoDictionary objectForKey:@"UIBackgroundModes"];
    if ([modes isKindOfClass:NSArray.class]) {
        NSArray *arr = (NSArray *)modes;
        return arr.count ? [arr componentsJoinedByString:@", "] : @"未配置";
    }
    return @"未配置";
}

static NSString *keepAliveStatusReport(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    AVAudioSession *session = [AVAudioSession sharedInstance];
    NSString *sessionDesc = [NSString stringWithFormat:@"%@ / %@", session.category ?: @"未知", sKeepAliveSessionActive ? @"激活" : @"未激活"];
    NSString *playerDesc = (sKeepAlivePlayer.isPlaying)
        ? [NSString stringWithFormat:@"播放中（第 %ld/3 段，重建 %lu 次）", (long)(sKeepAliveWavIndex + 1), (unsigned long)sKeepAliveRebuildCount]
        : @"未在播（后台会被挂起，只有前台生效）";
    NSTimeInterval lastHb = sKeepAliveLastHeartbeatAt > 0 ? sKeepAliveLastHeartbeatAt : [d doubleForKey:kKeepAliveHeartbeatKey];
    NSString *hbDesc = @"后台存活判定：没有后台心跳记录，说明进后台后一次检查都没跑过";
    if (lastHb > 0) {
        NSTimeInterval ago = MAX(0.0, now - lastHb);
        if (ago <= 15.0) {
            hbDesc = [NSString stringWithFormat:@"后台存活判定：后台一直在跑（上次心跳 %.0f 秒前，本次启动累计 %lu 次）", ago, (unsigned long)sKeepAliveHeartbeatCount];
        } else {
            hbDesc = [NSString stringWithFormat:@"后台存活判定：后台可能被系统挂起，心跳断档 %.0f 秒（这是“只有回前台才关闭”的直接证据）", ago];
        }
    }
    BOOL schedOn = [d boolForKey:kKeepAliveScheduledEnabledKey];
    NSString *schedTime = [d stringForKey:kKeepAliveScheduledTimeKey];
    if (!schedTime.length) schedTime = @"23:00";
    NSString *schedStatus = schedOn
        ? [NSString stringWithFormat:@"已开启，每日 %@ 自动关闭真后台；上次执行：%@", schedTime, [d stringForKey:kKeepAliveScheduledLastDayKey] ?: @"尚未执行"]
        : @"已关闭（到点不会执行）";
    NSInteger autoOffMin = [d integerForKey:kKeepAliveAutoOffDurationKey];
    NSTimeInterval autoOffDeadline = [d doubleForKey:kKeepAliveAutoOffDeadlineKey];
    NSString *autoOffStatus = keepAliveAutoOffDurationLabel(autoOffMin);
    if (sKeepAliveRequested && autoOffMin > 0 && autoOffDeadline > now) {
        NSInteger remainMin = (NSInteger)ceil((autoOffDeadline - now) / 60.0);
        autoOffStatus = [NSString stringWithFormat:@"启动后 %@（本次剩余约 %ld 分钟）", autoOffStatus, (long)remainMin];
    }
    NSMutableString *report = [NSMutableString stringWithFormat:@"常驻后台：%@（长按绿叶可开关）\n持久化保活标志：%@\n宿主后台模式 UIBackgroundModes = %@\n音频会话：%@（采样率 %.0f）\n保活播放器：%@\n%@\n启动后自动关闭：%@\n定时关闭真后台：%@\n当前全局自动化：%@\n\n最近记录：\n",
        sKeepAliveRequested ? @"已开启" : @"已关闭",
        [d boolForKey:kKeepAliveDefaultsKey] ? @"开" : @"关",
        keepAliveBackgroundModesString(),
        sessionDesc, session.sampleRate,
        playerDesc, hbDesc, autoOffStatus, schedStatus,
        AntForestManager.sharedInstance.enableGlobalAutomation ? @"开" : @"关"];
    if (!sKeepAliveEvents) sKeepAliveEvents = [NSMutableArray array];
    for (NSString *ev in sKeepAliveEvents.reverseObjectEnumerator) [report appendFormat:@"• %@\n", ev];
    if (!sKeepAliveEvents.count) [report appendString:@"• 暂无\n"];
    return report;
}

static void keepAliveRunScheduledCheckNow(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    BOOL schedOn = [d boolForKey:kKeepAliveScheduledEnabledKey];
    NSString *time = [d stringForKey:kKeepAliveScheduledTimeKey];
    if (!time.length) time = @"23:00";
    if (!schedOn) {
        keepAliveLogEvent(@"已手动执行定时关闭检查：开关未开启，不会执行");
        afShowToast(@"定时关闭真后台未开启");
        return;
    }
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    fmt.dateFormat = @"HH:mm";
    NSString *nowTime = [fmt stringFromDate:[NSDate date]];
    fmt.dateFormat = @"yyyy-MM-dd";
    NSString *today = [fmt stringFromDate:[NSDate date]];
    if ([nowTime isEqualToString:time] && ![[d stringForKey:kKeepAliveScheduledLastDayKey] isEqualToString:today]) {
        [d setObject:today forKey:kKeepAliveScheduledLastDayKey];
        [d synchronize];
        keepAliveLogEvent([NSString stringWithFormat:@"手动执行：已到设定时间 %@，关闭真后台", time]);
        if (sKeepAliveRequested) keepAliveApply(NO, YES);
        else keepAliveLogEvent(@"手动执行：真后台原本已关闭，本次跳过");
    } else {
        keepAliveLogEvent([NSString stringWithFormat:@"已手动执行定时关闭检查：当前 %@，设定 %@，未到点或不重复执行", nowTime, time]);
        afShowToast(@"已执行定时关闭检查，详见最近记录");
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"AFKeepAliveStatusUpdated" object:nil];
    });
}

static UIBackgroundTaskIdentifier sKeepAliveBgTask = 0;
static BOOL sKeepAliveBgTaskActive = NO;

static void keepAliveEndBackgroundTask(void) {
    if (!sKeepAliveBgTaskActive) return;
    sKeepAliveBgTaskActive = NO;
    [UIApplication.sharedApplication endBackgroundTask:sKeepAliveBgTask];
}

static void keepAliveBeginBackgroundTask(void) {
    if (!sKeepAliveRequested || sKeepAliveBgTaskActive) return;
    sKeepAliveBgTask = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"AntForestPortKeepAlive" expirationHandler:^{
        keepAliveEndBackgroundTask();
        if (!sKeepAliveRequested) return;
        keepAliveLogEvent(@"后台任务即将到期，已重建保活音频并续期后台任务");
        keepAliveAudioStart();
        keepAliveBeginBackgroundTask();
    }];
    sKeepAliveBgTaskActive = (sKeepAliveBgTask != UIBackgroundTaskInvalid);
}

static void keepAliveMonitorTick(void) {
    if (!sKeepAliveRequested) return;
    if (!AntForestManager.sharedInstance.enableGlobalAutomation) return;
    sKeepAliveHeartbeatCount++;
    sKeepAliveLastHeartbeatAt = [[NSDate date] timeIntervalSince1970];
    [NSUserDefaults.standardUserDefaults setDouble:sKeepAliveLastHeartbeatAt forKey:kKeepAliveHeartbeatKey];
    if (!sKeepAlivePlayer || !sKeepAlivePlayer.playing) {
        keepAliveLogEvent(@"播完检查：播放器未在播放，已重建并续播");
        keepAlivePlayCurrentSegment();
    }
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    // 移植原作者 v3.5.1: 启动后自动关闭倒计时到点即停真后台
    NSTimeInterval autoOffDeadline = [d doubleForKey:kKeepAliveAutoOffDeadlineKey];
    if (autoOffDeadline > 0 && [[NSDate date] timeIntervalSince1970] >= autoOffDeadline) {
        NSInteger mins = [d integerForKey:kKeepAliveAutoOffDurationKey];
        [d removeObjectForKey:kKeepAliveAutoOffDeadlineKey];
        [d synchronize];
        NSString *durText = keepAliveAutoOffDurationLabel(mins);
        keepAliveLogEvent([NSString stringWithFormat:@"已到达启动后%@时长上限，自动关闭真后台", durText]);
        [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"常驻后台 · 已满%@，已自动关闭", durText]];
        keepAliveApply(NO, NO);
        return;
    }
    if ([d boolForKey:kKeepAliveScheduledEnabledKey]) {
        NSString *time = [d stringForKey:kKeepAliveScheduledTimeKey];
        if (!time.length) time = @"23:00";
        NSDate *now = [NSDate date];
        NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
        fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        fmt.dateFormat = @"HH:mm";
        if ([[fmt stringFromDate:now] isEqualToString:time]) {
            fmt.dateFormat = @"yyyy-MM-dd";
            NSString *day = [fmt stringFromDate:now];
            if (![[d stringForKey:kKeepAliveScheduledLastDayKey] isEqualToString:day]) {
                [d setObject:day forKey:kKeepAliveScheduledLastDayKey];
                [d synchronize];
                keepAliveLogEvent([NSString stringWithFormat:@"已到设定时间 %@，自动关闭真后台", time]);
                keepAliveApply(NO, NO);
            }
        }
    }
}

static void keepAliveApply(BOOL enabled, BOOL announce) {
    sKeepAliveRequested = enabled;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setBool:enabled forKey:kKeepAliveDefaultsKey];
    NSInteger autoOffMin = [d integerForKey:kKeepAliveAutoOffDurationKey];
    if (enabled) {
        if (autoOffMin > 0) {
            [d setDouble:([[NSDate date] timeIntervalSince1970] + (NSTimeInterval)autoOffMin * 60.0) forKey:kKeepAliveAutoOffDeadlineKey];
        } else {
            [d removeObjectForKey:kKeepAliveAutoOffDeadlineKey];
        }
        [d synchronize];
        keepAliveAudioStart();
    } else {
        [d removeObjectForKey:kKeepAliveAutoOffDeadlineKey];
        [d synchronize];
        keepAliveAudioStop();
        keepAliveEndBackgroundTask();
    }
    keepAliveRefreshBadge();
    NSString *durNote = (enabled && autoOffMin > 0) ? [NSString stringWithFormat:@"（%@后自动关闭）", keepAliveAutoOffDurationLabel(autoOffMin)] : @"";
    keepAliveLogEvent(enabled ? [NSString stringWithFormat:@"已开启常驻后台（3 段静音 WAV 循环播放）%@", durNote] : @"已关闭常驻后台");
    [[AntForestManager sharedInstance] recordStage:enabled
        ? [NSString stringWithFormat:@"常驻后台 · 已开启：3 段静音 WAV 循环 + 续播/重建检查%@；再次长按绿叶可取消", durNote]
        : @"常驻后台 · 已关闭"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"AFKeepAliveStatusUpdated" object:nil];
    });
    if (!announce) return;
    NSString *message = enabled
        ? (autoOffMin > 0
            ? [NSString stringWithFormat:@"常驻后台已开启\n%@后自动关闭", keepAliveAutoOffDurationLabel(autoOffMin)]
            : @"常驻后台已开启\n再次长按绿叶可取消")
        : @"常驻后台已关闭";
    afShowToast(message);
}

static void handleLeafLongPress(id controller, SEL _cmd, UILongPressGestureRecognizer *gesture) {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    UIButton *button = (UIButton *)gesture.view;
    if (![button isKindOfClass:UIButton.class] || !button.superview) return;
    sLeafLongPressSuppressTapUntil = [[NSDate date] timeIntervalSinceReferenceDate] + 1.5;
    if (buttonIsCollapsed(button)) expandButton(button);
    keepAliveApply(!sKeepAliveRequested, YES);
    scheduleButtonCollapse(button);
}

static void keepAliveInstall(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:AVAudioSessionInterruptionNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSInteger type = [note.userInfo[AVAudioSessionInterruptionTypeKey] integerValue];
            if (type == AVAudioSessionInterruptionTypeEnded && sKeepAliveRequested) {
                sKeepAliveWavIndex = (sKeepAliveWavIndex + 1) % 3;
                keepAliveLogEvent(@"音频被打断结束，自动续播下一段 WAV");
                keepAliveAudioStart();
            }
        }];
        [center addObserverForName:AVAudioSessionMediaServicesWereResetNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            if (sKeepAliveRequested) {
                keepAliveLogEvent(@"音频服务重置，重建播放器续播");
                keepAliveAudioStart();
            }
        }];
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            if (sKeepAliveRequested) keepAliveAudioStart();
            keepAliveEndBackgroundTask();
            keepAliveRefreshBadge();
            dispatch_async(dispatch_get_main_queue(), ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:@"AFKeepAliveStatusUpdated" object:nil];
            });
        }];
        [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            keepAliveLogEvent(@"进入后台，启动保活音频与后台任务");
            if (sKeepAliveRequested) {
                keepAliveAudioStart();
                keepAliveBeginBackgroundTask();
            }
        }];
        [center addObserverForName:@"AFGlobalAutomationChanged" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            if (!AntForestManager.sharedInstance.enableGlobalAutomation && sKeepAliveRequested) {
                keepAliveLogEvent(@"全局自动化已关闭，同步停掉真后台");
                keepAliveApply(NO, NO);
            }
        }];
        [center addObserverForName:@"AFScheduledGlobalShutdownFired" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            if (sKeepAliveRequested) {
                keepAliveLogEvent(@"收到定时关闭全局信号，停掉真后台");
                keepAliveApply(NO, NO);
            }
        }];
        if (!sKeepAliveMonitorStarted) {
            sKeepAliveMonitorStarted = YES;
            [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(__unused NSTimer *timer) {
                keepAliveMonitorTick();
            }];
        }
    });
    BOOL savedKeepAlive = [[NSUserDefaults.standardUserDefaults objectForKey:kKeepAliveDefaultsKey] boolValue];
    sKeepAliveRequested = savedKeepAlive && AntForestManager.sharedInstance.enableGlobalAutomation;
    if (sKeepAliveRequested) {
        dispatch_async(dispatch_get_main_queue(), ^{ keepAliveAudioStart(); });
    }
    dispatch_async(dispatch_get_main_queue(), ^{ keepAliveRefreshBadge(); });
}

static UIWindow *leafTargetWindow(void) {
    UIApplication *app = UIApplication.sharedApplication;
    UIWindow *keyWin = app.keyWindow;
    if (keyWin && !keyWin.hidden && keyWin.bounds.size.width > 100 && keyWin.rootViewController) {
        return keyWin;
    }
    for (UIWindow *win in app.windows) {
        if (!win.hidden && win.rootViewController && win.bounds.size.width > 100 && win.bounds.size.height > 100) {
            return win;
        }
    }
    return keyWin ?: app.windows.firstObject;
}

// 参考原版仓库做法：绿叶按钮直接挂到支付宝当前主窗口（不新建独立 UIWindow），
// 这样在页面切换时常驻、也不受 UIWindowScene / 窗口层级影响，保证一定能显示。
static UIButton *createLeafButtonInView(UIView *parentView, BOOL reveal) {
    if (!parentView) return nil;
    UIView *dup = [parentView viewWithTag:AntForestButtonTag];
    if ([dup isKindOfClass:UIButton.class]) return (UIButton *)dup;
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tag = AntForestButtonTag;
    button.tintColor = UIColor.whiteColor;
    button.backgroundColor = [UIColor colorWithRed:0.06 green:0.22 blue:0.14 alpha:0.92];
    button.layer.cornerRadius = 24;
    button.layer.shadowColor = UIColor.blackColor.CGColor;
    button.layer.shadowOpacity = 0.2;
    button.layer.shadowRadius = 8;
    CGFloat width = parentView.bounds.size.width > 100 ? parentView.bounds.size.width : UIScreen.mainScreen.bounds.size.width;
    CGFloat height = parentView.bounds.size.height > 100 ? parentView.bounds.size.height : UIScreen.mainScreen.bounds.size.height;
    button.frame = CGRectMake(width - 64, 160, 48, 48);
    button.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleBottomMargin;
    UIImage *image = [UIImage systemImageNamed:@"leaf.fill"];
    [button setImage:image forState:UIControlStateNormal];
    [parentView addSubview:button];
    CGFloat savedX = [[NSUserDefaults standardUserDefaults] floatForKey:AntForestButtonXKey];
    CGFloat savedY = [[NSUserDefaults standardUserDefaults] floatForKey:AntForestButtonYKey];
    if (savedX > 0 && savedY > 0) {
        BOOL leftSide = [[NSUserDefaults standardUserDefaults] objectForKey:AntForestButtonSideKey] ? [[NSUserDefaults standardUserDefaults] boolForKey:AntForestButtonSideKey] : (savedX <= 0.5);
        CGFloat x = leftSide ? 24.0 : width - 24.0;
        CGFloat y = MIN(MAX(savedY * height, 70.0), height - 70.0);
        button.center = CGPointMake(x, y);
    }
    attachLeafPan(button, parentView);
    attachLeafLongPress(button, parentView);
    attachLeafTapGestures(button, parentView);
    keepAliveRefreshBadge();
    if (sLeafHiddenByGesture) button.hidden = YES;
    if (reveal) {
        expandButton(button);
        scheduleButtonCollapse(button);
    } else {
        setButtonCollapsed(button, YES, NO);
    }
    return button;
}

static void ensureLeafOnActiveWindow(BOOL reveal) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ ensureLeafOnActiveWindow(reveal); });
        return;
    }
    UIWindow *targetWindow = leafTargetWindow();
    if (!targetWindow) return;
    NSMutableArray<UIButton *> *found = [NSMutableArray array];
    for (UIWindow *win in UIApplication.sharedApplication.windows) {
        UIView *v = [win viewWithTag:AntForestButtonTag];
        if ([v isKindOfClass:UIButton.class]) [found addObject:(UIButton *)v];
    }
    if (found.count > 0) {
        UIButton *keep = found.firstObject;
        for (NSUInteger i = 1; i < found.count; i++) {
            if (found[i] != keep) [found[i] removeFromSuperview];
        }
        if (keep.superview != targetWindow) {
            [keep removeFromSuperview];
            [targetWindow addSubview:keep];
            CGFloat savedX = [[NSUserDefaults standardUserDefaults] floatForKey:AntForestButtonXKey];
            CGFloat savedY = [[NSUserDefaults standardUserDefaults] floatForKey:AntForestButtonYKey];
            if (savedX > 0 && savedY > 0) {
                BOOL leftSide = [[NSUserDefaults standardUserDefaults] objectForKey:AntForestButtonSideKey] ? [[NSUserDefaults standardUserDefaults] boolForKey:AntForestButtonSideKey] : (savedX <= 0.5);
                keep.center = CGPointMake(leftSide ? 24.0 : targetWindow.bounds.size.width - 24.0,
                                          MIN(MAX(savedY * targetWindow.bounds.size.height, 70.0), targetWindow.bounds.size.height - 70.0));
            } else {
                keep.frame = CGRectMake(targetWindow.bounds.size.width - 64, targetWindow.safeAreaInsets.top + 160, 48, 48);
            }
            attachLeafPan(keep, targetWindow);
            attachLeafLongPress(keep, targetWindow);
            attachLeafTapGestures(keep, targetWindow);
            keepAliveRefreshBadge();
        }
        if (sLeafHiddenByGesture) keep.hidden = YES;
        if (reveal) {
            expandButton(keep);
            scheduleButtonCollapse(keep);
        }
        return;
    }
    createLeafButtonInView(targetWindow, reveal);
}

static void scheduleLeafBootstrap(void) {
    static const double delays[] = {0.4, 1.2, 2.5, 5.0, 8.0};
    for (size_t i = 0; i < sizeof(delays) / sizeof(delays[0]); i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            ensureLeafOnActiveWindow(NO);
        });
    }
}

static void installEarlyLeafHooks(void) {
    NSArray<NSNotificationName> *names = @[
        UIApplicationDidFinishLaunchingNotification,
        UIWindowDidBecomeKeyNotification,
        UIWindowDidBecomeVisibleNotification,
        UIApplicationDidBecomeActiveNotification
    ];
    for (NSNotificationName name in names) {
        [[NSNotificationCenter defaultCenter] addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            ensureLeafOnActiveWindow(NO);
        }];
    }
    scheduleLeafBootstrap();
}

static void addLogButton(UIViewController *controller, BOOL reveal) {
    if (!controller.view) return;

    UIWindow *window = controller.view.window;
    if (!window) window = UIApplication.sharedApplication.keyWindow;
    if (!window && UIApplication.sharedApplication.windows.count > 0) {
        window = UIApplication.sharedApplication.windows.firstObject;
    }

    // 全局防重：保证全局有且仅有一个绿叶按钮
    UIButton *existingButton = nil;
    if (window) {
        UIView *v = [window viewWithTag:AntForestButtonTag];
        if ([v isKindOfClass:UIButton.class]) existingButton = (UIButton *)v;
    }
    if (!existingButton && controller.view) {
        UIView *v = [controller.view viewWithTag:AntForestButtonTag];
        if ([v isKindOfClass:UIButton.class]) existingButton = (UIButton *)v;
    }

    if (existingButton) {
        if (reveal) {
            expandButton(existingButton);
            scheduleButtonCollapse(existingButton);
        }
        return;
    }

    NSString *clsName = NSStringFromClass(controller.class);
    if (![controller isKindOfClass:NSClassFromString(@"H5WebViewController")] &&
        ![clsName containsString:@"Launcher"] &&
        ![clsName isEqualToString:@"DTViewController"]) {
        return;
    }

    UIView *parentView = window ?: controller.view;
    createLeafButtonInView(parentView, reveal);
}

#pragma mark - 使用说明 / 手动操作 / 庄园设置 / 复活设置 / 真后台状态

@implementation AntForestHelpPanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"使用说明";
    afThemeApply(self);
    UIScrollView *scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:scrollView];
    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scrollView addSubview:stack];

    NSArray<NSDictionary *> *sections = @[
        @{@"title": @"总控与调度", @"icon": @"power", @"body": @"【全局自动化】主面板左上角电源按钮，是最外层总开关；关掉后包括收取、后台循环、定时任务与真后台保活全部停止，被动回包也不再触发发包；仅步数模拟按自身开关独立运行、不受总闸约束。开启时有提示反馈。\n\n【任务总闸】控制 15 项日常任务整体（看板 15 项、串行链 13 模块，默认开启）；关着时这些任务一律不发请求。设置页顶部提示卡会变成橙色，点一下直接开启；主面板四列开关第二列也能开关。\n\n【三道门】全局自动化、任务总闸、静默时段三段是“与”的关系，任何一道关着任务都不动。\n\n【静默时段】共三段，可分别开关与设置起止时刻，支持跨午夜。静默期间任务域暂停，但森林收能量、收取本人能量、定时收取、蹲点秒收、好友浇水、自动复活、步数模拟不受静默时段影响（仍受全局自动化总闸约束）。\n\n【夜间降频】00:35–06:50 降低频率：好友扫描约 30 分钟一轮、庄园巡检 45 分钟一轮；定时与蹲点抢收、收自己能量不受影响，可在设置页单独关闭。\n\n【定时关闭全局自动化】默认 23:00（可改），到点自动关闭全局开关并停真后台，不会自动恢复。\n\n【定时关闭真后台】在「常驻后台与真后台状态」里设置独立时刻，到点只停保活，不改全局开关。"},
        @{@"title": @"主面板与四列开关", @"icon": @"square.grid.2x2.fill", @"body": @"【四列开关】偷取能量（自动收取）、任务总闸、定时关闭、后台循环。长按任意一列的图标/标题/说明会弹出气泡说明；点定时关闭列可改关闭时刻。\n\n【常用开关】中间「常用开关」胶囊可展开三行详细开关（收取自己能量、自动能量雨、后台循环间隔），不含与顶部四列重复的「自动收取」「后台循环」开关；展开时半屏会自动加高避免挤压，收起恢复半屏。\n\n【后台循环间隔】点击「常用开关」中「后台循环间隔」行内的分钟按钮可改循环间隔（1～60 分钟，默认 5 分钟）。\n\n【日志】面板顶部显示今日/累计收取；右上角按钮依次为清空、复制当前可见日志与设置、手动浇水、立即扫描、功能设置。\n\n【日志分类】森林/庄园/海洋/农场/任务/系统六类，点分类只显示该类，再点一次取消；长按某个分类直接复制该类全部日志。\n\n【返回最新】上翻历史日志后，日志区右上角出现「返回最新」，有新日志时显示未读数；新日志会高亮。\n\n【清空管理】清空按钮里可以设置日志保留条数（100–1000，默认 200）、按分类清理、单独清理统计或抓包记录；清空日志后会刷新当前 H5 页面。"},
        @{@"title": @"悬浮绿叶与常驻后台", @"icon": @"leaf.fill", @"body": @"【悬浮绿叶】绿叶挂在支付宝当前主窗口上，不随页面切换丢失；按住拖动可移动位置，松手自动吸附最近一侧并记住位置；静置约 2 秒自动贴边缩成竖把手，点一下或向内拖动可展开。\n\n【单击】打开/折叠收取记录面板（半屏）。\n\n【长按约 0.8 秒】开启或取消常驻后台，开启后绿叶右上角显示绿色圆点。\n\n【双击隐藏】双击绿叶可隐藏，边缘留下小圆点，点小圆点恢复。\n\n【常驻后台】使用 3 段静音 WAV 循环轮播，带音频中断续播、播放器重建、播完检查与 2 秒心跳；「常驻后台与真后台状态」页可查看 UIBackgroundModes、音频会话、播放器状态、后台心跳与持久化保活标志，并可手动自检、重建播放器、执行定时关闭检查。"},
        @{@"title": @"任务与账号缓存", @"icon": @"checklist", @"body": @"【蚂蚁庄园设置】可设自动雇佣开关、雇佣数量（1–2 只）、雇佣模式（名单优先/仅指定名单/好友榜优先）、最低饲料存量门槛（0 为不限制）；指定好友名单按选择顺序依次探测，失败自动下一位，按模式决定是否回退好友榜。\n\n【自动复活设置】顶部可开关自动复活，并可设生效时段（默认 06:00–23:59，支持跨午夜）与每日上限（3/6/10/15/20，默认 6 位）；到上限当天停止、次日归零。\n\n【1V1 能量挑战】检测到未开启时每天自动调用 updateUserConfig 开启一次；检测到待领奖励自动领取。\n\n【好友缓存按账号隔离】好友昵称、能量球和排行榜缓存按账号分开保存并自动迁移旧数据；设置页可清空当前账号的浇水/能量雨好友缓存与勾选名单（保留浇水次数记录）。\n\n【风控冷却】森林与庄园独立冷却，设置页可点开查看并手动解除，也可一键复制冷却排查文本。\n\n【设置页交互】长按任意卡片会弹出该卡片说明；长按并拖动可调整卡片顺序（靠近上下边缘会自动滚动），松手自动保存；顶部提示卡可点按（总闸关闭时点它直接开启，否则打开本页说明）。\n\n【任务执行顺序】设置页「任务执行顺序」页可拖动 13 个日常模块的先后，越靠上越先跑，下一轮生效，支持恢复默认；只调先后，不加快频率、不改发包判据。\n\n【定时收取】自动收取关闭时，若定时收取开启，到点只收取本人能量。"},
        @{@"title": @"手动操作与更新日志", @"icon": @"hand.tap.fill", @"body": @"【手动操作面板】在设置页进入，按「能量与浇水 / 串行链 13 组逐项单跑 / 其他独立功能」分区列出全部功能，跑漏了可单项立即补跑（各自受对应开关与全局开关约束）。\n\n【更新日志】设置页右上角「更新日志」记录每个版本的更新内容；每次更新都会同步写入。"},
    ];

    for (NSDictionary *sec in sections) {
        UIView *card = [[UIView alloc] init];
        afGlassCard(card, 20);
        card.translatesAutoresizingMaskIntoConstraints = NO;
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:sec[@"icon"]]];
        icon.tintColor = afDeepTeal();
        icon.contentMode = UIViewContentModeScaleAspectFit;
        icon.translatesAutoresizingMaskIntoConstraints = NO;
        UILabel *title = [[UILabel alloc] init];
        title.text = sec[@"title"];
        title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
        title.textColor = afInkColor();
        title.translatesAutoresizingMaskIntoConstraints = NO;
        UILabel *body = [[UILabel alloc] init];
        body.text = sec[@"body"];
        body.font = [UIFont systemFontOfSize:12.8 weight:UIFontWeightRegular];
        body.textColor = afInkColor();
        body.numberOfLines = 0;
        body.lineBreakMode = NSLineBreakByWordWrapping;
        body.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:icon]; [card addSubview:title]; [card addSubview:body];
        [NSLayoutConstraint activateConstraints:@[
            [icon.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
            [icon.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
            [icon.widthAnchor constraintEqualToConstant:20],
            [icon.heightAnchor constraintEqualToConstant:20],
            [title.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
            [title.centerYAnchor constraintEqualToAnchor:icon.centerYAnchor],
            [title.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
            [body.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:8],
            [body.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
            [body.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
            [body.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        ]];
        [stack addArrangedSubview:card];
    }
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor constant:14],
        [stack.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor constant:-24],
        [stack.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor constant:-32],
    ]];
}

@end

@implementation AntForestManualPanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"手动操作面板";
    afThemeApply(self);
    UIScrollView *scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:scrollView];
    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scrollView addSubview:stack];

    UILabel *tip = [[UILabel alloc] init];
    tip.numberOfLines = 0;
    tip.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    tip.textColor = afMutedColor();
    tip.text = @"点击任意操作立即执行一次；若全局自动化已关闭，操作会被跳过并记入日志。";
    [stack addArrangedSubview:tip];

    // v6.5.84: 按用户要求把串行链全部 13 组及组内各独立动作一一列出，跑漏可单项立即补跑。
    //   每项直接调用对应链内同一入口（force/单项），不改任何门禁/发包判据/去重/风控。
    // v6.5.97: 对齐太子野 3.3.4-34「确认重跑」——独立入口，不覆盖顶栏「立即扫描」；点击弹确认框，重置今日完成/补漏/侦察状态并强制全链重跑。
    NSArray<NSDictionary *> *items = @[
        @{@"section": @"链路重跑"},
        @{@"title": @"确认重跑一轮日常任务", @"detail": @"重置今日完成/补漏/侦察状态，暂停原有后台任务与在跑队列，严格按自定义顺序从头重跑；跑完自动恢复", @"icon": @"arrow.triangle.2.circlepath", @"action": @"rerun"},
        @{@"section": @"能量与浇水"},
        @{@"title": @"立即扫描并收取好友能量", @"detail": @"等同后台循环的一次正常扫描（受风控与全局开关约束）", @"icon": @"arrow.clockwise", @"action": @"collect"},
        @{@"title": @"立即收取自己能量", @"detail": @"查询本人首页并收取成熟能量球", @"icon": @"person.fill", @"action": @"self"},
        @{@"title": @"立即按已选好友浇水", @"detail": @"按好友浇水设置中的勾选名单与克数执行一轮", @"icon": @"drop.fill", @"action": @"water"},
        @{@"section": @"串行链 · 逐项单跑（与任务执行顺序一致）"},
        @{@"title": @"立即执行能量雨", @"detail": @"能量雨玩法与赠送好友能量", @"icon": @"cloud.rain.fill", @"action": @"rain"},
        @{@"title": @"立即执行打地鼠赚能量", @"detail": @"打地鼠玩法赚能量", @"icon": @"gamecontroller.fill", @"action": @"mole"},
        @{@"title": @"立即执行光盘与绿色打卡", @"detail": @"光盘行动与绿色打卡签到", @"icon": @"leaf.fill", @"action": @"eco"},
        @{@"title": @"立即执行蚂蚁庄园体检", @"detail": @"签到、答题、厨房、喂食、雇佣与收肥一次性检查", @"icon": @"bird.fill", @"action": @"manor"},
        @{@"title": @"立即执行小鸡睡觉", @"detail": @"受睡觉开关与 20:00~次日07:59 时段约束，发出即记账", @"icon": @"moon.fill", @"action": @"sleep"},
        @{@"title": @"立即执行庄园装扮抽抽乐", @"detail": @"庄园日常池与 IP 池装扮抽奖", @"icon": @"dice.fill", @"action": @"manorDraw"},
        @{@"title": @"立即执行金豆夺宝", @"detail": @"攒支金豆并联动抽抽乐", @"icon": @"circle.fill", @"action": @"golden"},
        @{@"title": @"立即执行芭芭农场任务", @"detail": @"签到、收肥料与做浏览/抽奖任务", @"icon": @"leaf.circle.fill", @"action": @"farm"},
        @{@"title": @"立即执行蚂蚁新村自动化", @"detail": @"领木兰币、签到、加速任务、收摊重摆与贴罚单", @"icon": @"building.2.fill", @"action": @"village"},
        @{@"title": @"立即拉取领奖励（活力值任务）", @"detail": @"拉取活力值任务并自动领奖", @"icon": @"gift.fill", @"action": @"reward"},
        @{@"title": @"立即执行森林寻宝", @"detail": @"森林寻宝抽奖与领奖", @"icon": @"safari.fill", @"action": @"lottery"},
        @{@"title": @"立即执行绿洲乐园", @"detail": @"拉取乐园日常任务与宝箱奖励", @"icon": @"tree.fill", @"action": @"leyuan"},
        @{@"title": @"立即领取阶梯大奖", @"detail": @"终审领取今日累计阶梯 +40/+60/+100g 能量", @"icon": @"trophy.fill", @"action": @"stage"},
        @{@"title": @"立即执行新版保护地（大富翁）", @"detail": @"掷骰子巡护、领奖与事件能量", @"icon": @"map.fill", @"action": @"patrol"},
        @{@"title": @"立即执行神奇海洋清理", @"detail": @"清理海域垃圾、收海洋能量球与好友海洋", @"icon": @"water.waves", @"action": @"ocean"},
        @{@"title": @"立即执行神奇海洋任务", @"detail": @"海洋任务与拼图", @"icon": @"fish.fill", @"action": @"oceanTasks"},
        @{@"title": @"立即执行 AI 摸鱼", @"detail": @"摸鱼任务与奖励", @"icon": @"sparkles", @"action": @"aifish"},
        @{@"title": @"立即执行神奇物种任务", @"detail": @"神奇物种任务与领奖", @"icon": @"hare.fill", @"action": @"dodo"},
        @{@"section": @"其他独立功能"},
        @{@"title": @"立即检查 1V1 能量挑战", @"detail": @"查询是否未开启（自动开启）并领取待领奖励", @"icon": @"figure.fencing", @"action": @"pvp"},
        @{@"title": @"立即执行运动路线（收运动币）", @"detail": @"签到+运动任务领币+收运动币+行走路线推进开宝箱（前端发包）", @"icon": @"figure.walk.circle.fill", @"action": @"sportsroute"},
        @{@"title": @"立即执行步数复活/任务找回", @"detail": @"做今日复活任务换次数+用次数找回历史步数（前端发包）", @"icon": @"arrow.uturn.backward.circle.fill", @"action": @"steprevive"},
    ];
    for (NSUInteger i = 0; i < items.count; i++) {
        NSDictionary *it = items[i];
        if (it[@"section"]) {
            UILabel *sec = [[UILabel alloc] init];
            sec.text = it[@"section"];
            sec.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
            sec.textColor = afMutedColor();
            sec.numberOfLines = 0;
            [stack addArrangedSubview:sec];
            continue;
        }
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        afGlassCard(btn, 18);
        btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        btn.accessibilityIdentifier = it[@"action"];
        btn.accessibilityLabel = [NSString stringWithFormat:@"%@：%@", it[@"title"], it[@"detail"]];
        btn.translatesAutoresizingMaskIntoConstraints = NO;
        [btn addTarget:self action:@selector(runManualAction:) forControlEvents:UIControlEventTouchUpInside];
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:(NSString *)it[@"icon"] ?: @"play.fill"]];
        icon.tintColor = afDeepTeal();
        icon.contentMode = UIViewContentModeScaleAspectFit;
        icon.userInteractionEnabled = NO;
        icon.translatesAutoresizingMaskIntoConstraints = NO;
        UILabel *title = [[UILabel alloc] init];
        title.text = it[@"title"];
        title.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
        title.textColor = afInkColor();
        title.userInteractionEnabled = NO;
        title.translatesAutoresizingMaskIntoConstraints = NO;
        UILabel *detail = [[UILabel alloc] init];
        detail.text = it[@"detail"];
        detail.font = [UIFont systemFontOfSize:11.5];
        detail.textColor = afMutedColor();
        detail.numberOfLines = 0;
        detail.userInteractionEnabled = NO;
        detail.translatesAutoresizingMaskIntoConstraints = NO;
        [btn addSubview:icon]; [btn addSubview:title]; [btn addSubview:detail];
        [NSLayoutConstraint activateConstraints:@[
            [icon.leadingAnchor constraintEqualToAnchor:btn.leadingAnchor constant:14],
            [icon.centerYAnchor constraintEqualToAnchor:btn.centerYAnchor],
            [icon.widthAnchor constraintEqualToConstant:20], [icon.heightAnchor constraintEqualToConstant:20],
            [title.topAnchor constraintEqualToAnchor:btn.topAnchor constant:12],
            [title.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:12],
            [title.trailingAnchor constraintEqualToAnchor:btn.trailingAnchor constant:-14],
            [detail.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:3],
            [detail.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
            [detail.trailingAnchor constraintEqualToAnchor:title.trailingAnchor],
            [detail.bottomAnchor constraintEqualToAnchor:btn.bottomAnchor constant:-12],
        ]];
        [stack addArrangedSubview:btn];
    }
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor constant:14],
        [stack.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor constant:-24],
        [stack.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor constant:-32],
    ]];
}

- (void)runManualAction:(UIButton *)sender {
    NSString *action = sender.accessibilityIdentifier;
    AntForestManager *mgr = AntForestManager.sharedInstance;
    NSString *label = sender.accessibilityLabel ?: action ?: @"手动操作";
    NSRange colon = [label rangeOfString:@"："];
    if (colon.location != NSNotFound) label = [label substringToIndex:colon.location];
    if (!mgr.enableGlobalAutomation) {
        afShowToast(@"全局自动化已关闭，无法执行手动操作");
        [mgr recordStage:[NSString stringWithFormat:@"手动操作 · %@ 被跳过：全局自动化已关闭", label]];
        return;
    }
    // v6.5.97: 确认重跑一轮日常任务（对齐太子野 3.3.4-34 确认弹窗），独立入口不覆盖任何现有功能。
    if ([action isEqualToString:@"rerun"]) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"确认重跑？"
                                                                        message:@"将立即重跑一轮日常任务；重跑期间原有后台循环与在跑任务暂停，重跑完成后自动恢复之前的任务运作。"
                                                                 preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"重跑" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
            [mgr afForceRerunDailyRoutine697];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    // v6.5.90：运动路线/步数复活为 PortEntry.m 静态注入链，手动面板在此直接触发 force 入口。
    if ([action isEqualToString:@"sportsroute"] || [action isEqualToString:@"steprevive"]) {
        [mgr recordStage:[NSString stringWithFormat:@"手动操作 · %@%@", [label hasPrefix:@"立即执行"] ? @"" : @"立即执行", label]];
        afRunSportsNewModule690Force([action isEqualToString:@"sportsroute"] ? @"sportspath" : @"steprevive");
        return;
    }
    [mgr manualRunAction:action];
    afShowToast([NSString stringWithFormat:@"已触发：%@", label]);
}

@end

// v6.8.7: 庄园 V781 扩展子开关（设置页「蚂蚁庄园设置」第三分区）
// v6.9.7: 小鸡睡眠已统一由极简链负责，移除此处无效的 V781 睡眠开关与睡眠开始时间行，
//   避免设置页与判定日志仍显示「V781睡眠开关=开」造成重复未删的误解。
static NSArray<NSString *> *afV781SwitchKeys687(void) {
    return @[@"enableManorFamily", @"enableManorKitchenAI", @"enableManorMakeSnack",
             @"enableManorLeyuanGames", @"enableManorLeyuanMall", @"enableManorLeyuanOptional"];
}
static NSArray<NSString *> *afV781SwitchTitles687(void) {
    return @[@"亲密家庭签到与任务", @"AI 厨房做饭与任务", @"零食机做面包",
             @"小鸡乐园改分", @"乐园集市与庄园宝箱", @"乐园限定活动"];
}

@implementation AntForestManorSettingsPanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"蚂蚁庄园设置";
    afThemeApply(self);
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? 4 : (section == 1 ? 2 : 8);
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"雇佣参数" : (section == 1 ? @"雇佣好友名单（按选择顺序）" : @"庄园扩展子开关（V781，默认全开）");
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) {
        AntForestManager *mgr = AntForestManager.sharedInstance;
        NSArray<NSString *> *modes = @[@"名单优先（好友榜兜底）", @"仅指定名单", @"好友榜优先"];
        NSInteger mode = mgr.manorHireMode;
        if (mode < 0 || mode > 2) mode = 0;
        return [NSString stringWithFormat:@"当前：%@ · 数量 %ld 只 · 模式「%@」· 饲料门槛 %ldg（0 不限制）· 名单 %lu 位\n饲料低于门槛（且至少需 50g）时不雇佣；失败自动尝试下一位。",
                mgr.enableManorHire ? @"自动雇佣开" : @"自动雇佣关",
                (long)MAX((NSInteger)1, MIN((NSInteger)2, mgr.manorHireCount)),
                modes[mode], (long)MAX((NSInteger)0, mgr.manorHireMinFoodStock),
                (unsigned long)mgr.manorHireFriendIds.count];
    }
    if (section == 2) {
        return @"各子功能独立开关，关闭后对应入口不发任何 RPC；零食机保留饲料线与最早小时可调。小鸡睡觉请见首页「小鸡睡觉」开关（20:00~次日07:59，V781 不再重复发包）。";
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"manorSettingsCell"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"manorSettingsCell"];
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.textLabel.textColor = afInkColor();
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"自动雇佣好友小鸡";
            cell.detailTextLabel.text = nil;
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = mgr.enableManorHire;
            afStyleSwitch(sw);
            [sw addTarget:self action:@selector(toggleHire:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"雇佣数量";
            NSInteger c = mgr.manorHireCount;
            if (c < 1 || c > 2) c = 2;
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld 只（可选 1–2 只）", (long)c];
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"雇佣模式";
            NSArray<NSString *> *modes = @[@"名单优先（好友榜兜底）", @"仅指定名单", @"好友榜优先"];
            NSInteger mode = mgr.manorHireMode;
            if (mode < 0 || mode > 2) mode = 0;
            cell.detailTextLabel.text = modes[mode];
        } else {
            cell.textLabel.text = @"最低饲料存量门槛";
            NSInteger threshold = MAX((NSInteger)0, mgr.manorHireMinFoodStock);
            cell.detailTextLabel.text = threshold == 0 ? @"0 g（不限制）" : [NSString stringWithFormat:@"%ld g", (long)threshold];
        }
    } else if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"选择雇佣好友（按顺序）";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"已选 %lu 位", (unsigned long)mgr.manorHireFriendIds.count];
        } else {
            cell.textLabel.text = @"清空已选雇佣名单";
            cell.textLabel.textColor = UIColor.systemRedColor;
            cell.detailTextLabel.text = nil;
            cell.accessoryType = UITableViewCellAccessoryNone;
        }
    } else {
        NSArray<NSString *> *keys687 = afV781SwitchKeys687();
        NSArray<NSString *> *titles687 = afV781SwitchTitles687();
        if (indexPath.row < keys687.count) {
            cell.textLabel.text = titles687[indexPath.row];
            cell.detailTextLabel.text = nil;
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            UISwitch *sw = [[UISwitch alloc] init];
            NSString *k687 = keys687[indexPath.row];
            sw.on = [NSUserDefaults.standardUserDefaults objectForKey:k687] ? [NSUserDefaults.standardUserDefaults boolForKey:k687] : YES;
            sw.tag = indexPath.row;
            afStyleSwitch(sw);
            [sw addTarget:self action:@selector(toggleV781Switch687:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (indexPath.row == 6) {
            cell.textLabel.text = @"做面包保留饲料";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld g（默认 180）", (long)MAX((NSInteger)0, mgr.manorMakeSnackReserveFood)];
        } else if (indexPath.row == 7) {
            cell.textLabel.text = @"做面包最早小时";
            NSInteger h687 = MAX((NSInteger)0, MIN((NSInteger)23, mgr.manorMakeSnackEarliestHour));
            cell.detailTextLabel.text = h687 == 0 ? @"0 点（不限）" : [NSString stringWithFormat:@"%ld 点", (long)h687];
        }
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    AntForestManager *mgr = AntForestManager.sharedInstance;
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    if (indexPath.section == 0) {
        if (indexPath.row == 0) return;
        if (indexPath.row == 1) {
            NSArray<NSString *> *opts = @[@"1 只", @"2 只"];
            NSInteger cur = MAX((NSInteger)1, MIN((NSInteger)2, mgr.manorHireCount)) - 1;
            afPresentChoiceSheet(self, cell, @"雇佣数量", @"本轮最多雇佣多少只好友小鸡（1–2 只，默认 2 只）。", opts, cur, ^(NSInteger index) {
                NSInteger count = index + 1;
                mgr.manorHireCount = count;
                [NSUserDefaults.standardUserDefaults setInteger:count forKey:@"manorHireCount"];
                [mgr recordStage:[NSString stringWithFormat:@"蚂蚁庄园 · 雇佣数量已设为 %ld 只", (long)count]];
                [self.tableView reloadData];
                afShowToast([NSString stringWithFormat:@"雇佣数量已设为 %ld 只", (long)count]);
            });
        } else if (indexPath.row == 2) {
            NSArray<NSString *> *opts = @[@"名单优先（不足时好友榜兜底）", @"仅指定名单（不启用好友榜）", @"好友榜优先"];
            NSInteger cur = mgr.manorHireMode;
            if (cur < 0 || cur > 2) cur = 0;
            afPresentChoiceSheet(self, cell, @"雇佣模式", @"指定名单始终按选择顺序依次探测，失败自动尝试下一位。", opts, cur, ^(NSInteger index) {
                mgr.manorHireMode = index;
                [NSUserDefaults.standardUserDefaults setInteger:index forKey:@"manorHireMode"];
                [mgr recordStage:[NSString stringWithFormat:@"蚂蚁庄园 · 雇佣模式已设为「%@」", opts[index]]];
                [self.tableView reloadData];
                afShowToast([NSString stringWithFormat:@"雇佣模式：%@", opts[index]]);
            });
        } else if (indexPath.row == 3) {
            NSInteger cur = MAX((NSInteger)0, mgr.manorHireMinFoodStock);
            afPresentTextInput(self, @"最低饲料存量门槛", @"饲料低于该数值时不雇佣小鸡；设置为 0 表示不限制（至少需 50g 才够雇佣）。", [NSString stringWithFormat:@"%ld", (long)cur], @"例如 50 或 0", ^(NSString *text) {
                NSInteger val = text.integerValue;
                if (val < 0) val = 0;
                if (val > 100000) val = 100000;
                mgr.manorHireMinFoodStock = val;
                [NSUserDefaults.standardUserDefaults setInteger:val forKey:@"manorHireMinFoodStock"];
                [mgr recordStage:[NSString stringWithFormat:@"蚂蚁庄园 · 最低饲料门槛已设为 %ldg%@", (long)val, val == 0 ? @"（不限制）" : @""]];
                [self.tableView reloadData];
                afShowToast(val == 0 ? @"饲料门槛已设为不限制" : [NSString stringWithFormat:@"饲料门槛已设为 %ldg", (long)val]);
            });
        }
    } else if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            afPushCard(self, [[AntForestManorHirePanel alloc] init]);
        } else {
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空已选雇佣名单？" message:@"清空后若模式为名单优先或好友榜优先，将从庄园好友榜自动雇佣。" preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:@"清空名单" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
                mgr.manorHireFriendIds = @[];
                [NSUserDefaults.standardUserDefaults setObject:@[] forKey:@"manorHireFriendIds"];
                [NSUserDefaults.standardUserDefaults synchronize];
                [mgr recordStage:@"蚂蚁庄园 · 已清空指定雇佣好友名单"];
                [self.tableView reloadData];
                afShowToast(@"已清空雇佣名单");
            }]];
            [self presentViewController:alert animated:YES completion:nil];
        }
    } else {
        if (indexPath.row == 6) {
            NSInteger cur = MAX((NSInteger)0, mgr.manorMakeSnackReserveFood);
            afPresentTextInput(self, @"做面包保留饲料", @"零食机做面包时保留的饲料下限（g），默认 180（只留一顿保底），按「蚂蚁庄园设置」可调整。", [NSString stringWithFormat:@"%ld", (long)cur], @"例如 180", ^(NSString *text) {
                NSInteger val = text.integerValue;
                val = MAX((NSInteger)0, MIN((NSInteger)1800, val));
                mgr.manorMakeSnackReserveFood = val;
                [NSUserDefaults.standardUserDefaults setInteger:val forKey:@"manorMakeSnackReserveFood"];
                [NSUserDefaults.standardUserDefaults synchronize];
                [mgr recordStage:[NSString stringWithFormat:@"蚂蚁庄园 · 做面包保留饲料已设为 %ldg", (long)val]];
                [self.tableView reloadData];
                afShowToast([NSString stringWithFormat:@"保留饲料已设为 %ldg", (long)val]);
            });
        } else if (indexPath.row == 7) {
            NSInteger cur = MAX((NSInteger)0, MIN((NSInteger)23, mgr.manorMakeSnackEarliestHour));
            afPresentTextInput(self, @"做面包最早小时", @"0 表示全天允许；设置为 8 则 8 点前不做零食机面包，避免过早消耗饲料。", [NSString stringWithFormat:@"%ld", (long)cur], @"0–23", ^(NSString *text) {
                NSInteger val = text.integerValue;
                val = MAX((NSInteger)0, MIN((NSInteger)23, val));
                mgr.manorMakeSnackEarliestHour = val;
                [NSUserDefaults.standardUserDefaults setInteger:val forKey:@"manorMakeSnackEarliestHour"];
                [NSUserDefaults.standardUserDefaults synchronize];
                [mgr recordStage:[NSString stringWithFormat:@"蚂蚁庄园 · 做面包最早小时已设为 %ld 点", (long)val]];
                [self.tableView reloadData];
                afShowToast(val == 0 ? @"做面包时间已设为全天" : [NSString stringWithFormat:@"最早 %ld 点后做面包", (long)val]);
            });
        }
    }
}

- (void)toggleV781Switch687:(UISwitch *)sender {
    NSArray<NSString *> *keys687 = afV781SwitchKeys687();
    NSArray<NSString *> *titles687 = afV781SwitchTitles687();
    if (sender.tag < 0 || sender.tag >= (NSInteger)keys687.count) return;
    NSString *k687 = keys687[sender.tag];
    AntForestManager *mgr = AntForestManager.sharedInstance;
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:k687];
    [NSUserDefaults.standardUserDefaults synchronize];
    if ([k687 isEqualToString:@"enableManorFamily"]) mgr.enableManorFamily = sender.on;
    else if ([k687 isEqualToString:@"enableManorKitchenAI"]) mgr.enableManorKitchenAI = sender.on;
    else if ([k687 isEqualToString:@"enableManorMakeSnack"]) mgr.enableManorMakeSnack = sender.on;
    else if ([k687 isEqualToString:@"enableManorLeyuanGames"]) mgr.enableManorLeyuanGames = sender.on;
    else if ([k687 isEqualToString:@"enableManorLeyuanMall"]) mgr.enableManorLeyuanMall = sender.on;
    else if ([k687 isEqualToString:@"enableManorLeyuanOptional"]) mgr.enableManorLeyuanOptional = sender.on;
    [mgr recordStage:[NSString stringWithFormat:@"蚂蚁庄园 · %@已%@", titles687[sender.tag], sender.on ? @"开启" : @"关闭"]];
    afShowToast([NSString stringWithFormat:@"%@已%@", titles687[sender.tag], sender.on ? @"开启" : @"关闭"]);
}

- (void)toggleHire:(UISwitch *)sender {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    mgr.enableManorHire = sender.on;
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableManorHire"];
    [NSUserDefaults.standardUserDefaults synchronize];
    if (!sender.on) [mgr cancelManorHireScan];
    [mgr recordStage:[NSString stringWithFormat:@"蚂蚁庄园 · 自动雇佣好友小鸡已%@", sender.on ? @"开启" : @"关闭"]];
    [self.tableView reloadData];
    afShowToast(sender.on ? @"自动雇佣已开启" : @"自动雇佣已关闭");
}

@end

@implementation AntForestReviveSettingsPanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"自动复活设置";
    afThemeApply(self);
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (NSString *)startTimeString {
    NSString *t = [NSUserDefaults.standardUserDefaults stringForKey:@"reviveStartTime"];
    return t.length ? t : @"06:00";
}
- (NSString *)endTimeString {
    NSString *t = [NSUserDefaults.standardUserDefaults stringForKey:@"reviveEndTime"];
    return t.length ? t : @"23:59";
}
- (NSInteger)limitValue {
    NSInteger lim = [NSUserDefaults.standardUserDefaults integerForKey:@"reviveDailyLimit"];
    if (lim <= 0) lim = 6;
    return lim;
}

- (BOOL)isValidHHMM:(NSString *)str {
    if (str.length == 0) return NO;
    NSArray<NSString *> *parts = [str componentsSeparatedByString:@":"];
    if (parts.count != 2 || parts[0].length < 1 || parts[0].length > 2 || parts[1].length != 2) return NO;
    NSCharacterSet *nonDigit = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
    if ([parts[0] rangeOfCharacterFromSet:nonDigit].location != NSNotFound) return NO;
    if ([parts[1] rangeOfCharacterFromSet:nonDigit].location != NSNotFound) return NO;
    return ([parts[0] integerValue] >= 0 && [parts[0] integerValue] <= 23 && [parts[1] integerValue] >= 0 && [parts[1] integerValue] <= 59);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 3 : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"生效时段与开关" : @"每日上限";
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) {
        AntForestManager *mgr = AntForestManager.sharedInstance;
        NSArray *todayRevived = [[NSUserDefaults standardUserDefaults] arrayForKey:afPortStatsScopedKey(@"autoReviveSuccessFriendsToday")]; // v6.5.8 按UID隔离,与写入端一致
        return [NSString stringWithFormat:@"当前：%@ · 生效时段 %@–%@（支持跨午夜）· 每日最多 %ld 位 · 今日已成功复活 %lu 位。\n只复活好友即将过期的能量球，不受任务总闸和静默时段影响，只受账号风控约束。",
                mgr.enableAutoRevive ? @"已开启" : @"已关闭", [self startTimeString], [self endTimeString],
                (long)[self limitValue], (unsigned long)([todayRevived isKindOfClass:NSArray.class] ? todayRevived.count : 0)];
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"reviveSettingsCell"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"reviveSettingsCell"];
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.textLabel.textColor = afInkColor();
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"自动复活好友过期能量";
            cell.detailTextLabel.text = nil;
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = AntForestManager.sharedInstance.enableAutoRevive;
            afStyleSwitch(sw);
            [sw addTarget:self action:@selector(toggleRevive:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"开始时刻";
            cell.detailTextLabel.text = [self startTimeString];
        } else {
            cell.textLabel.text = @"结束时刻";
            cell.detailTextLabel.text = [self endTimeString];
        }
    } else {
        cell.textLabel.text = @"每日最多复活";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld 位", (long)[self limitValue]];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0 && indexPath.row == 0) return;
    AntForestManager *mgr = AntForestManager.sharedInstance;
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    if (indexPath.section == 0) {
        BOOL isStart = (indexPath.row == 1);
        NSString *current = isStart ? [self startTimeString] : [self endTimeString];
        NSString *key = isStart ? @"reviveStartTime" : @"reviveEndTime";
        afPresentTextInput(self, isStart ? @"复活开始时刻" : @"复活结束时刻", @"格式 HH:mm（24 小时制，如 06:00）；支持跨午夜（如 23:00~06:00）。", current, @"HH:mm", ^(NSString *text) {
            if (![self isValidHHMM:text]) {
                afShowToast(@"时间格式不正确，请输入 HH:mm");
                return;
            }
            if (isStart) mgr.reviveStartTime = text; else mgr.reviveEndTime = text;
            [NSUserDefaults.standardUserDefaults setObject:text forKey:key];
            [NSUserDefaults.standardUserDefaults synchronize];
            [mgr recordStage:[NSString stringWithFormat:@"自动复活 · %@设置为 %@（生效时段 %@–%@，每日最多 %ld 位）", isStart ? @"开始时刻" : @"结束时刻", text, [self startTimeString], [self endTimeString], (long)[self limitValue]]];
            [self.tableView reloadData];
            afShowToast([NSString stringWithFormat:@"已设置为 %@", text]);
        });
    } else {
        NSArray<NSNumber *> *limits = @[@3, @6, @10, @15, @20];
        NSMutableArray<NSString *> *opts = [NSMutableArray array];
        NSInteger cur = 1;
        for (NSInteger i = 0; i < (NSInteger)limits.count; i++) {
            [opts addObject:[NSString stringWithFormat:@"%ld 位", (long)[limits[i] integerValue]]];
            if ([limits[i] integerValue] == [self limitValue]) cur = i;
        }
        afPresentChoiceSheet(self, cell, @"每日最多复活", @"超过上限后当天不再复活好友能量，次日自动归零。", opts, cur, ^(NSInteger index) {
            NSInteger val = [limits[index] integerValue];
            mgr.reviveDailyLimit = val;
            [NSUserDefaults.standardUserDefaults setInteger:val forKey:@"reviveDailyLimit"];
            [NSUserDefaults.standardUserDefaults synchronize];
            [mgr recordStage:[NSString stringWithFormat:@"自动复活 · 每日上限设置为 %ld 位", (long)val]];
            [self.tableView reloadData];
            afShowToast([NSString stringWithFormat:@"每日上限已设为 %ld 位", (long)val]);
        });
    }
}

- (void)toggleRevive:(UISwitch *)sender {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    mgr.enableAutoRevive = sender.on;
    [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"enableAutoRevive"];
    [NSUserDefaults.standardUserDefaults synchronize];
    [mgr recordStage:[NSString stringWithFormat:@"自动复活 · 已%@（%@–%@，每日最多 %ld 位）", sender.on ? @"开启" : @"关闭", [self startTimeString], [self endTimeString], (long)[self limitValue]]];
    [self.tableView reloadData];
    afShowToast(sender.on ? @"自动复活已开启" : @"自动复活已关闭");
}

@end

@implementation AFKeepAliveCenterPanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"常驻后台与真后台状态";
    afThemeApply(self);
    UIScrollView *scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:scrollView];
    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scrollView addSubview:stack];

    UIView *keepCard = [self cardWithTitle:@"常驻后台（真后台保活）" detail:@"通过 3 段静音 WAV 循环播放保持支付宝后台存活；开启后绿叶右上角显示绿点，长按绿叶也可切换。" switchControl:&_keepAliveSwitch action:@selector(toggleKeepAlive:)];
    [stack addArrangedSubview:keepCard];

    // 移植原作者 v3.5.1: 真后台启动后自动关闭四档时长
    UIView *autoOffCard = [[UIView alloc] init];
    afGlassCard(autoOffCard, 18);
    autoOffCard.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *autoOffTitle = [[UILabel alloc] init];
    autoOffTitle.text = @"启动后自动关闭";
    autoOffTitle.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
    autoOffTitle.textColor = afInkColor();
    autoOffTitle.translatesAutoresizingMaskIntoConstraints = NO;
    UISegmentedControl *autoOffSeg = [[UISegmentedControl alloc] initWithItems:@[@"不限制", @"半小时", @"一小时", @"两小时"]];
    autoOffSeg.translatesAutoresizingMaskIntoConstraints = NO;
    autoOffSeg.selectedSegmentTintColor = afAccentGreen();
    [autoOffSeg setTitleTextAttributes:@{NSForegroundColorAttributeName: UIColor.whiteColor, NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold]} forState:UIControlStateSelected];
    [autoOffSeg setTitleTextAttributes:@{NSForegroundColorAttributeName: afInkColor(), NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightMedium]} forState:UIControlStateNormal];
    [autoOffSeg addTarget:self action:@selector(autoOffDurationChanged:) forControlEvents:UIControlEventValueChanged];
    self.autoOffSegment = autoOffSeg;
    UILabel *autoOffDetail = [[UILabel alloc] init];
    autoOffDetail.font = [UIFont systemFontOfSize:11.5];
    autoOffDetail.textColor = afMutedColor();
    autoOffDetail.numberOfLines = 0;
    autoOffDetail.translatesAutoresizingMaskIntoConstraints = NO;
    self.autoOffDetailLabel = autoOffDetail;
    [autoOffCard addSubview:autoOffTitle];
    [autoOffCard addSubview:autoOffSeg];
    [autoOffCard addSubview:autoOffDetail];
    [NSLayoutConstraint activateConstraints:@[
        [autoOffTitle.topAnchor constraintEqualToAnchor:autoOffCard.topAnchor constant:12],
        [autoOffTitle.leadingAnchor constraintEqualToAnchor:autoOffCard.leadingAnchor constant:16],
        [autoOffTitle.trailingAnchor constraintEqualToAnchor:autoOffCard.trailingAnchor constant:-16],
        [autoOffSeg.topAnchor constraintEqualToAnchor:autoOffTitle.bottomAnchor constant:10],
        [autoOffSeg.leadingAnchor constraintEqualToAnchor:autoOffCard.leadingAnchor constant:16],
        [autoOffSeg.trailingAnchor constraintEqualToAnchor:autoOffCard.trailingAnchor constant:-16],
        [autoOffSeg.heightAnchor constraintEqualToConstant:32],
        [autoOffDetail.topAnchor constraintEqualToAnchor:autoOffSeg.bottomAnchor constant:8],
        [autoOffDetail.leadingAnchor constraintEqualToAnchor:autoOffCard.leadingAnchor constant:16],
        [autoOffDetail.trailingAnchor constraintEqualToAnchor:autoOffCard.trailingAnchor constant:-16],
        [autoOffDetail.bottomAnchor constraintEqualToAnchor:autoOffCard.bottomAnchor constant:-12],
    ]];
    [stack addArrangedSubview:autoOffCard];

    UIView *schedCard = [self cardWithTitle:@"定时关闭真后台" detail:@"到达设定时刻自动关闭保活（只停真后台，不改变全局自动化开关）。" switchControl:&_scheduledSwitch action:@selector(toggleScheduledOff:)];
    [stack addArrangedSubview:schedCard];

    UIButton *timeRow = [UIButton buttonWithType:UIButtonTypeSystem];
    afGlassCard(timeRow, 18);
    timeRow.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    timeRow.translatesAutoresizingMaskIntoConstraints = NO;
    [timeRow addTarget:self action:@selector(changeScheduledTime) forControlEvents:UIControlEventTouchUpInside];
    UIImageView *clockIcon = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"clock.fill"] ?: [UIImage systemImageNamed:@"clock.fill"]];
    clockIcon.tintColor = afDeepTeal();
    clockIcon.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *timeTitle = [[UILabel alloc] init];
    timeTitle.text = @"定时关闭时刻";
    timeTitle.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
    timeTitle.textColor = afInkColor();
    timeTitle.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *timeDetail = [[UILabel alloc] init];
    timeDetail.font = [UIFont systemFontOfSize:11.5];
    timeDetail.textColor = afMutedColor();
    timeDetail.numberOfLines = 0;
    timeDetail.translatesAutoresizingMaskIntoConstraints = NO;
    self.scheduledDetailLabel = timeDetail;
    [timeRow addSubview:clockIcon]; [timeRow addSubview:timeTitle]; [timeRow addSubview:timeDetail];
    [NSLayoutConstraint activateConstraints:@[
        [clockIcon.leadingAnchor constraintEqualToAnchor:timeRow.leadingAnchor constant:16],
        [clockIcon.centerYAnchor constraintEqualToAnchor:timeRow.centerYAnchor],
        [clockIcon.widthAnchor constraintEqualToConstant:20], [clockIcon.heightAnchor constraintEqualToConstant:20],
        [timeTitle.topAnchor constraintEqualToAnchor:timeRow.topAnchor constant:12],
        [timeTitle.leadingAnchor constraintEqualToAnchor:clockIcon.trailingAnchor constant:12],
        [timeTitle.trailingAnchor constraintEqualToAnchor:timeRow.trailingAnchor constant:-14],
        [timeDetail.topAnchor constraintEqualToAnchor:timeTitle.bottomAnchor constant:3],
        [timeDetail.leadingAnchor constraintEqualToAnchor:timeTitle.leadingAnchor],
        [timeDetail.trailingAnchor constraintEqualToAnchor:timeTitle.trailingAnchor],
        [timeDetail.bottomAnchor constraintEqualToAnchor:timeRow.bottomAnchor constant:-12],
    ]];
    [stack addArrangedSubview:timeRow];

    UIView *statusCard = [[UIView alloc] init];
    afGlassCard(statusCard, 20);
    statusCard.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *statusTitle = [[UILabel alloc] init];
    statusTitle.text = @"后台状态自检（真后台诊断）";
    statusTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    statusTitle.textColor = afInkColor();
    statusTitle.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusTextView = [[UITextView alloc] init];
    self.statusTextView.editable = NO;
    self.statusTextView.selectable = YES;
    self.statusTextView.scrollEnabled = NO;
    self.statusTextView.backgroundColor = [UIColor clearColor];
    self.statusTextView.font = [UIFont monospacedSystemFontOfSize:11.5 weight:UIFontWeightRegular];
    self.statusTextView.textColor = afInkColor();
    self.statusTextView.textContainerInset = UIEdgeInsetsZero;
    self.statusTextView.textContainer.lineFragmentPadding = 0;
    self.statusTextView.translatesAutoresizingMaskIntoConstraints = NO;
    [statusCard addSubview:statusTitle]; [statusCard addSubview:self.statusTextView];
    [NSLayoutConstraint activateConstraints:@[
        [statusTitle.topAnchor constraintEqualToAnchor:statusCard.topAnchor constant:14],
        [statusTitle.leadingAnchor constraintEqualToAnchor:statusCard.leadingAnchor constant:14],
        [statusTitle.trailingAnchor constraintEqualToAnchor:statusCard.trailingAnchor constant:-14],
        [self.statusTextView.topAnchor constraintEqualToAnchor:statusTitle.bottomAnchor constant:8],
        [self.statusTextView.leadingAnchor constraintEqualToAnchor:statusCard.leadingAnchor constant:14],
        [self.statusTextView.trailingAnchor constraintEqualToAnchor:statusCard.trailingAnchor constant:-14],
        [self.statusTextView.bottomAnchor constraintEqualToAnchor:statusCard.bottomAnchor constant:-12],
    ]];
    [stack addArrangedSubview:statusCard];

    [stack addArrangedSubview:[self actionButtonWithTitle:@"立即自检一次" icon:@"checkmark.shield.fill" action:@selector(runCheckNow)]];
    [stack addArrangedSubview:[self actionButtonWithTitle:@"立即执行定时关闭检查" icon:@"clock.badge.checkmark.fill" action:@selector(runShutdownCheckNow)]];
    [stack addArrangedSubview:[self actionButtonWithTitle:@"重建保活播放器并续播" icon:@"arrow.clockwise.circle.fill" action:@selector(rebuildPlayer)]];

    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor constant:14],
        [stack.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor constant:-24],
        [stack.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor constant:-32],
    ]];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshStatus) name:@"AFKeepAliveStatusUpdated" object:nil];
    [self refreshAll];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIView *)cardWithTitle:(NSString *)title detail:(NSString *)detail switchControl:(UISwitch * __strong *)switchOut action:(SEL)action {
    UIView *card = [[UIView alloc] init];
    afGlassCard(card, 18);
    card.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = title;
    titleLabel.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
    titleLabel.textColor = afInkColor();
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *detailLabel = [[UILabel alloc] init];
    detailLabel.text = detail;
    detailLabel.font = [UIFont systemFontOfSize:11.5];
    detailLabel.textColor = afMutedColor();
    detailLabel.numberOfLines = 2;
    detailLabel.translatesAutoresizingMaskIntoConstraints = NO;
    UISwitch *sw = [[UISwitch alloc] init];
    afStyleSwitch(sw);
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    afFixSwitchAutoLayoutSize(sw);
    if (switchOut) *switchOut = sw;
    [card addSubview:titleLabel]; [card addSubview:detailLabel]; [card addSubview:sw];
    [NSLayoutConstraint activateConstraints:@[
        [titleLabel.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [titleLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:sw.leadingAnchor constant:-8],
        [detailLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:3],
        [detailLabel.leadingAnchor constraintEqualToAnchor:titleLabel.leadingAnchor],
        [detailLabel.trailingAnchor constraintLessThanOrEqualToAnchor:sw.leadingAnchor constant:-8],
        [detailLabel.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        [sw.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [sw.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
    ]];
    return card;
}

- (UIButton *)actionButtonWithTitle:(NSString *)title icon:(NSString *)icon action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    afGlassCard(btn, 16);
    btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    [btn setTitle:[NSString stringWithFormat:@"  %@", title] forState:UIControlStateNormal];
    [btn setTitleColor:afDeepTeal() forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [btn setImage:[UIImage systemImageNamed:icon] forState:UIControlStateNormal];
    btn.tintColor = afDeepTeal();
    btn.contentEdgeInsets = UIEdgeInsetsMake(12, 14, 12, 14);
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [btn.heightAnchor constraintEqualToConstant:48].active = YES;
    return btn;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshAll];
}

- (void)updateScheduledDetail {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *time = [d stringForKey:kKeepAliveScheduledTimeKey];
    if (!time.length) time = @"23:00";
    NSString *last = [d stringForKey:kKeepAliveScheduledLastDayKey];
    BOOL on = [d boolForKey:kKeepAliveScheduledEnabledKey];
    self.scheduledDetailLabel.text = [NSString stringWithFormat:@"%@ · 每日 %@ 自动关闭真后台；上次执行：%@", on ? @"已开启" : @"已关闭", time, last.length ? last : @"尚未执行"];
}

// 移植原作者 v3.5.1: 启动后自动关闭时长状态与切换
- (void)updateAutoOffDetail {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSInteger mins = [d integerForKey:kKeepAliveAutoOffDurationKey];
    NSInteger idx = 0;
    if (mins == 30) idx = 1;
    else if (mins == 60) idx = 2;
    else if (mins == 120) idx = 3;
    if (self.autoOffSegment) self.autoOffSegment.selectedSegmentIndex = idx;
    if (mins <= 0) {
        self.autoOffDetailLabel.text = @"不自动倒计时关闭，仅受「定时关闭真后台」或手动关闭控制。";
        return;
    }
    NSTimeInterval deadline = [d doubleForKey:kKeepAliveAutoOffDeadlineKey];
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (sKeepAliveRequested && deadline > now) {
        NSInteger remainMin = (NSInteger)ceil((deadline - now) / 60.0);
        self.autoOffDetailLabel.text = [NSString stringWithFormat:@"每次开启后%@自动关闭 · 本次剩余约 %ld 分钟", keepAliveAutoOffDurationLabel(mins), (long)remainMin];
    } else {
        self.autoOffDetailLabel.text = [NSString stringWithFormat:@"每次开启真后台时，自动倒计时%@后关闭。", keepAliveAutoOffDurationLabel(mins)];
    }
}

- (void)autoOffDurationChanged:(UISegmentedControl *)sender {
    NSArray<NSNumber *> *options = @[@0, @30, @60, @120];
    NSInteger idx = sender.selectedSegmentIndex;
    if (idx < 0 || idx >= (NSInteger)options.count) idx = 0;
    NSInteger mins = options[idx].integerValue;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setInteger:mins forKey:kKeepAliveAutoOffDurationKey];
    if (sKeepAliveRequested) {
        if (mins > 0) {
            [d setDouble:([[NSDate date] timeIntervalSince1970] + (NSTimeInterval)mins * 60.0) forKey:kKeepAliveAutoOffDeadlineKey];
        } else {
            [d removeObjectForKey:kKeepAliveAutoOffDeadlineKey];
        }
    } else if (mins <= 0) {
        [d removeObjectForKey:kKeepAliveAutoOffDeadlineKey];
    }
    [d synchronize];
    NSString *label = keepAliveAutoOffDurationLabel(mins);
    keepAliveLogEvent(mins > 0
        ? [NSString stringWithFormat:@"启动后自动关闭时长已设为 %@", label]
        : @"已取消启动后自动关闭时长限制");
    [self updateAutoOffDetail];
    [self refreshStatus];
    afShowToast(mins > 0
        ? [NSString stringWithFormat:@"每次开启真后台后%@自动关闭", label]
        : @"已设为不限制时长");
}

- (void)refreshAll {
    self.keepAliveSwitch.on = sKeepAliveRequested;
    self.scheduledSwitch.on = [NSUserDefaults.standardUserDefaults boolForKey:kKeepAliveScheduledEnabledKey];
    [self updateAutoOffDetail];
    [self updateScheduledDetail];
    [self refreshStatus];
}

- (void)refreshStatus {
    self.statusTextView.text = keepAliveStatusReport();
}

- (void)toggleKeepAlive:(UISwitch *)sender {
    if (sender.on && !AntForestManager.sharedInstance.enableGlobalAutomation) {
        sender.on = NO;
        afShowToast(@"全局自动化已关闭，请先开启全局自动化");
        return;
    }
    keepAliveApply(sender.on, YES);
    [self refreshAll];
}

- (void)toggleScheduledOff:(UISwitch *)sender {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setBool:sender.on forKey:kKeepAliveScheduledEnabledKey];
    if (sender.on) [d removeObjectForKey:kKeepAliveScheduledLastDayKey];
    [d synchronize];
    keepAliveLogEvent([NSString stringWithFormat:@"定时关闭真后台已%@", sender.on ? @"开启" : @"关闭"]);
    [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"真后台 · 定时关闭已%@", sender.on ? @"开启" : @"关闭"]];
    [self updateScheduledDetail];
    afShowToast(sender.on ? @"定时关闭真后台已开启" : @"定时关闭真后台已关闭");
}

- (void)changeScheduledTime {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *cur = [d stringForKey:kKeepAliveScheduledTimeKey];
    if (!cur.length) cur = @"23:00";
    afPresentTimePicker(self, @"定时关闭真后台", cur, ^(NSString *newTime) {
        NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
        [ud setObject:newTime forKey:kKeepAliveScheduledTimeKey];
        [ud removeObjectForKey:kKeepAliveScheduledLastDayKey];
        [ud synchronize];
        keepAliveLogEvent([NSString stringWithFormat:@"定时关闭真后台时间已修改为 %@", newTime]);
        [AntForestManager.sharedInstance recordStage:[NSString stringWithFormat:@"真后台 · 定时关闭时刻已设为 %@", newTime]];
        [self updateScheduledDetail];
        afShowToast([NSString stringWithFormat:@"已设置每日 %@ 关闭真后台", newTime]);
    });
}

- (void)runCheckNow {
    keepAliveLogEvent(@"已手动执行一次真后台自检");
    [self refreshStatus];
    afShowToast(@"已执行一次真后台自检，状态已刷新");
}

- (void)runShutdownCheckNow {
    keepAliveRunScheduledCheckNow();
    [self refreshStatus];
}

- (void)rebuildPlayer {
    keepAliveAudioStop();
    keepAliveAudioStart();
    keepAliveLogEvent(@"已手动重建保活播放器并续播");
    [self refreshStatus];
    afShowToast(sKeepAliveRequested ? @"保活播放器已重建并续播" : @"常驻后台当前未开启，已重置播放器");
}

@end

// ============ v6.4.0 日常任务状态看板（只读诊断，对齐薛宇航 3.3.2） ============
// 本地计算北京当天日期（yyyy-MM-dd），与日志时间戳前缀一致；零跨文件依赖。
static NSString *afDailyTaskTodayString640(void) {
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    fmt.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    fmt.dateFormat = @"yyyy-MM-dd";
    return [fmt stringFromDate:[NSDate date]] ?: @"";
}
// v6.5.14: chip 样式辅助（日常任务状态看板美化，对齐薛宇航 3.3.2 视觉）
static UILabel *afDailySectionTitle6514(NSString *text) {
    UILabel *l = [[UILabel alloc] init];
    l.text = text;
    l.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    l.textColor = afMutedColor();
    l.textAlignment = NSTextAlignmentCenter;
    l.translatesAutoresizingMaskIntoConstraints = NO;
    return l;
}
static UIView *afDailyChip6514(NSString *title, BOOL on, BOOL showCheck) {
    UIView *chip = [[UIView alloc] init];
    chip.backgroundColor = on ? afThemeColor(0xE3F6ED, 1.0) : afThemeColor(0xEFF1F3, 1.0);
    chip.layer.cornerRadius = 8;
    chip.layer.masksToBounds = YES;
    chip.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *l = [[UILabel alloc] init];
    l.text = (showCheck && on) ? [NSString stringWithFormat:@"%@ ✓", title] : title;
    l.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    l.textColor = on ? afThemeColor(0x1E9E73, 1.0) : afMutedColor();
    l.textAlignment = NSTextAlignmentCenter;
    l.translatesAutoresizingMaskIntoConstraints = NO;
    [chip addSubview:l];
    [NSLayoutConstraint activateConstraints:@[
        [l.topAnchor constraintEqualToAnchor:chip.topAnchor constant:6],
        [l.bottomAnchor constraintEqualToAnchor:chip.bottomAnchor constant:-6],
        [l.leadingAnchor constraintEqualToAnchor:chip.leadingAnchor constant:4],
        [l.trailingAnchor constraintEqualToAnchor:chip.trailingAnchor constant:-4],
        [chip.heightAnchor constraintEqualToConstant:34],
    ]];
    return chip;
}
// v6.5.43: 对齐薛宇航 3.3.2 四态看板 chip（✓完成 / 部分 / 待跑 / 关闭）
//   state: 0=关闭 1=待跑 2=部分 3=已完成
// v6.5.50: 新增 progress 参数（如 @"2/35"），有值时覆盖「部分」后缀，对齐薛版 3.4.2 的 x/y 实时进度。
static UIView *afDailyChipState6543(NSString *title, NSInteger state, NSString *progress) {
    UIColor *bg = nil, *fg = nil;
    NSString *suffix = nil;
    if (state == 3) {
        bg = afThemeColor(0xE3F6ED, 1.0); fg = afThemeColor(0x1E9E73, 1.0); suffix = @"✓";
    } else if (state == 2) {
        bg = afThemeColor(0xFFF2DE, 1.0); fg = afThemeColor(0xC67A1E, 1.0); suffix = @"部分";
    } else if (state == 1) {
        bg = afThemeColor(0xEFF1F3, 1.0); fg = afMutedColor(); suffix = @"待跑";
    } else {
        bg = afThemeColor(0xF5F6F7, 1.0); fg = afThemeColor(0xAAB2BA, 1.0); suffix = @"关闭";
    }
    if (state == 2 && progress.length) suffix = progress; // 部分态且拿到实时进度时显示 done/total
    UIView *chip = [[UIView alloc] init];
    chip.backgroundColor = bg;
    chip.layer.cornerRadius = 8;
    chip.layer.masksToBounds = YES;
    chip.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *l = [[UILabel alloc] init];
    l.text = [NSString stringWithFormat:@"%@ %@", title, suffix];
    l.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    l.textColor = fg;
    l.textAlignment = NSTextAlignmentCenter;
    l.translatesAutoresizingMaskIntoConstraints = NO;
    [chip addSubview:l];
    [NSLayoutConstraint activateConstraints:@[
        [l.topAnchor constraintEqualToAnchor:chip.topAnchor constant:6],
        [l.bottomAnchor constraintEqualToAnchor:chip.bottomAnchor constant:-6],
        [l.leadingAnchor constraintEqualToAnchor:chip.leadingAnchor constant:3],
        [l.trailingAnchor constraintEqualToAnchor:chip.trailingAnchor constant:-3],
        [chip.heightAnchor constraintEqualToConstant:34],
    ]];
    return chip;
}
// 依据当天运行日志判定 15 项日常任务今日是否跑过（v6.5.14 新增 无纸化阅读/捐蛋/捐步）。
// v6.5.18: 改读按 UID+日期隔离的旁路标记（addLog 写日志时同步打标），切号不再串号；日志正文零改动。
static NSArray<NSDictionary *> *afDailyTaskItems(void) {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    NSString *today = afDailyTaskTodayString640();
    // 15 项关键词（与 AntForestManager.m 的 afDailyDoneKeywords6518 一一对应）。
    NSArray<NSString *> *keywords = @[@"能量雨", @"打地鼠", @"蚂蚁庄园", @"芭芭农场", @"金豆", @"保护地", @"海洋",
                                      @"物种", @"领奖励", @"摸鱼", @"光盘", @"蚂蚁新村", @"绿洲乐园", @"无纸化阅读", @"捐蛋", @"捐步"];
    // 读当前 UID + 今天的标记字典。
    NSMutableDictionary *doneMap = [[mgr afDailyDoneMap6518ForDay:today] mutableCopy] ?: [NSMutableDictionary dictionary];
    // v6.5.59 升级回填：v6.5.58 原生已确认成功并写了 afDonateDoneDay658_*，但当时未同步看板 #full；
    //   这里按原生成功标记补置「捐蛋/捐步」#full，避免今天已成功捐步仍显示「待跑」。纯展示记账。
    {
        BOOL changed = NO;
        for (NSArray *pair in @[@[@"eggsdonate", @"捐蛋"], @[@"walkdonate", @"捐步"]]) {
            NSString *kw = pair[1];
            if (afDonateDoneToday658(pair[0]) && ![doneMap[[kw stringByAppendingString:@"#full"]] boolValue]) {
                doneMap[kw] = @(YES);
                doneMap[[kw stringByAppendingString:@"#full"]] = @(YES);
                changed = YES;
            }
        }
        if (changed) [mgr afSetDailyDoneMap6518ForDay:today map:doneMap];
    }
    // 历史兼容：若该 UID 今天尚无标记（升级前的旧日志没经过旁路打标），首次用旧逻辑扫一次日志补标，
    //   避免当前已完成任务突然全变灰。补完写入该 UID 的 scoped key，下次直接走旁路标记。
    if (doneMap.count == 0) {
        NSMutableDictionary *backfill = [NSMutableDictionary dictionary];
        for (id obj in mgr.logRecord) {
            NSString *raw = [obj isKindOfClass:NSString.class] ? obj : [obj description];
            if (!raw.length || ![raw hasPrefix:today]) continue;
            NSRange nl = [raw rangeOfString:@"\n"];
            NSString *body = (nl.location != NSNotFound ? [raw substringFromIndex:nl.location + 1] : raw);
            for (NSString *kw in keywords) if ([body containsString:kw]) backfill[kw] = @(YES);
        }
        if (backfill.count) {
            [mgr afSetDailyDoneMap6518ForDay:today map:backfill];
            doneMap = backfill;
        }
    }
    // v6.5.57: 一比一还原薛版图二——「部分」态一律带具体 x/y，不出现裸「部分」。
    //   薛版四态（✓完成 / 部分 x/y / 待跑 / 关闭）中，「部分」只用于「跑过且拿到实时 done/total」的模块；
    //   仅凭日志关键词判「部分」会让无进度来源的模块显示裸「部分」且无数字，故取消 didRun→部分 的宽松映射，
    //   改为「只要没有实时进度就按 ✓完成 / 待跑 / 关闭 判定」，有进度时仍按 done/total 显示 x/y。
    //   纯展示记账，不改任何发包判据、门禁、去重与风控。
    // v6.5.50: 每项 [显示名, runKw, 开关键, 进度模块key(可选)]，对齐薛宇航 3.4.2 的 x/y 实时进度。
    //   state: 0=关闭(模块开关关) 1=待跑(开关开但今日无日志) 2=部分(跑过但未全完成) 3=已完成(出现全部完成标志)
    NSDictionary<NSString *, NSDictionary *> *progressMap = [mgr afDailyModuleProgress6550ForDay:today];
    NSArray<NSArray<NSString *> *> *defs = @[
        @[@"能量雨",     @"能量雨",     @"enableAutoRain",      @""],
        @[@"打地鼠",     @"打地鼠",     @"enableAutoEarn",      @""],
        @[@"庄园",       @"蚂蚁庄园",   @"enableAutoManor",     @"MANOR"],
        @[@"农场",       @"芭芭农场",   @"enableAutoFarmTasks", @"FARM"],
        @[@"金豆",       @"金豆",       @"enableAutoGoldenBean",@""],
        @[@"保护地",     @"保护地",     @"enableAutoPatrolNew", @"MONOPOLY"],
        @[@"海洋",       @"海洋",       @"enableAutoOceanTasks",@"OCEAN"],
        @[@"物种",       @"物种",       @"enableAutoDodoTasks", @"DODO"],
        @[@"领奖励",     @"领奖励",     @"enableAutoRewardTasks",@"REWARD"],
        @[@"绿洲乐园",   @"绿洲乐园",   @"enableAutoLeyuanTasks",@""],
        @[@"摸鱼",       @"摸鱼",       @"enableAutoAIFish",    @"AIFISH"],
        @[@"光盘",       @"光盘",       @"enableAutoEcoLife",   @""],
        @[@"新村",       @"蚂蚁新村",   @"enableAutoAntVillage",@""],
        @[@"无纸化阅读", @"无纸化阅读", @"enableBookRead",      @"BOOKREAD"],
        @[@"捐蛋",       @"捐蛋",       @"afEnableDonate61",    @""],
        @[@"捐步",       @"捐步",       @"afEnableDonate61",    @""],
    ];
    BOOL (^switchOn)(NSString *) = ^BOOL(NSString *k) {
        if ([k isEqualToString:@"enableAutoRain"]) return mgr.enableAutoRain;
        if ([k isEqualToString:@"enableAutoEarn"]) return mgr.enableAutoEarn;
        if ([k isEqualToString:@"enableAutoManor"]) return mgr.enableAutoManor;
        if ([k isEqualToString:@"enableAutoFarmTasks"]) return mgr.enableAutoFarmTasks;
        if ([k isEqualToString:@"enableAutoGoldenBean"]) return mgr.enableAutoGoldenBean;
        if ([k isEqualToString:@"enableAutoPatrolNew"]) return mgr.enableAutoPatrolNew;
        if ([k isEqualToString:@"enableAutoOceanTasks"]) return mgr.enableAutoOceanTasks;
        if ([k isEqualToString:@"enableAutoDodoTasks"]) return mgr.enableAutoDodoTasks;
        if ([k isEqualToString:@"enableAutoRewardTasks"]) return mgr.enableAutoRewardTasks;
        if ([k isEqualToString:@"enableAutoLeyuanTasks"]) return mgr.enableAutoLeyuanTasks;
        if ([k isEqualToString:@"enableAutoAIFish"]) return mgr.enableAutoAIFish;
        if ([k isEqualToString:@"enableAutoEcoLife"]) return mgr.enableAutoEcoLife;
        if ([k isEqualToString:@"enableAutoAntVillage"]) return mgr.enableAutoAntVillage;
        if ([k isEqualToString:@"enableBookRead"]) return [[NSUserDefaults standardUserDefaults] boolForKey:@"enableBookRead"];
        if ([k isEqualToString:@"afEnableDonate61"]) return afDonateOn61();
        return YES;
    };
    NSMutableArray *items = [NSMutableArray array];
    for (NSArray<NSString *> *row in defs) {
        NSString *kw = row[1];
        BOOL on = switchOn(row[2]);
        BOOL full = [doneMap[[kw stringByAppendingString:@"#full"]] boolValue];
        // v6.5.57: 无实时进度的模块不判「部分」（避免裸「部分」无数字）；
        //   有 #full→✓，否则待跑；on 关→关闭。仅下方拿到 done/total 时才置「部分」并显示 x/y。
        NSInteger state = !on ? 0 : (full ? 3 : 1);
        // v6.5.50: 有进度模块读 done/total，done>=total→✓；否则部分态带 "done/total" 后缀（对齐薛版 3.4.2）
        NSString *progress = nil;
        NSString *modKey = row.count > 3 ? row[3] : nil;
        if (on && modKey.length) {
            NSDictionary *p = progressMap[modKey];
            NSInteger pDone = [p[@"done"] integerValue];
            NSInteger pTotal = [p[@"total"] integerValue];
            if (pTotal > 0) {
                // v6.5.55 + v6.5.56 方案2：完成态单一数据源（薛版 donePhrases → 完成集合）。
                //   明确的「全部完成」日志标志(#full)优先于回包进度计数——AI摸鱼次数已全部摸完/任务已全部完成，
                //   但 allTaskList 里若有需手动交互的任务未被计为 done，进度字典 done<total 会把已置位 #full 的
                //   模块错误降级为「部分」（如摸鱼 12/14）。进度字典仅作「部分态」的 x/y 展示补充，
                //   绝不反向降级已完成态。纯展示记账，不改任何发包判据/风控。
                if (pDone >= pTotal || full) {
                    state = 3;
                } else {
                    state = 2;
                    progress = [NSString stringWithFormat:@"%ld/%ld", (long)pDone, (long)pTotal];
                }
            }
        }
        NSMutableDictionary *item = [@{@"name": row[0], @"state": @(state), @"done": @(state == 3)} mutableCopy];
        if (progress.length) item[@"progress"] = progress;
        [items addObject:item];
    }
    return items;
}
// v6.5.67: 复制文案完全取作者 dailyTaskStatusSnapshot 的 copyText（删掉我之前自定义的多行图例文案）。
static NSString *afDailyTaskStatusText(void) {
    NSDictionary *snap = [[AntForestManager sharedInstance] dailyTaskStatusSnapshot];
    NSString *copyText = snap[@"copyText"];
    return [copyText isKindOfClass:NSString.class] ? copyText : @"";
}

@implementation AFDailyTaskStatusPanel

// v6.5.14: 把一组 chip 按每行 columns 个排成网格，逐行加入 stack（间距 8）。
static void afAddChipGrid6514(UIStackView *stack, NSArray<UIView *> *chips, NSInteger columns) {
    NSMutableArray<UIView *> *row = [NSMutableArray array];
    for (UIView *chip in chips) {
        [row addObject:chip];
        if (row.count == columns) {
            UIStackView *rowStack = [[UIStackView alloc] initWithArrangedSubviews:row];
            rowStack.axis = UILayoutConstraintAxisHorizontal;
            rowStack.spacing = 8;
            rowStack.distribution = UIStackViewDistributionFillEqually;
            [stack addArrangedSubview:rowStack];
            row = [NSMutableArray array];
        }
    }
    if (row.count) {
        // 末行用空白 chip 补齐，保持等宽对齐
        while (row.count < columns) {
            UIView *blank = [[UIView alloc] init];
            blank.translatesAutoresizingMaskIntoConstraints = NO;
            [row addObject:blank];
        }
        UIStackView *rowStack = [[UIStackView alloc] initWithArrangedSubviews:row];
        rowStack.axis = UILayoutConstraintAxisHorizontal;
        rowStack.spacing = 8;
        rowStack.distribution = UIStackViewDistributionFillEqually;
        [stack addArrangedSubview:rowStack];
    }
}

// 移植原作者 v3.4.2 的四态胶囊样式（done 绿 / partial 黄 / pending 红 / off 灰）
- (UILabel *)statusPillWithText:(NSString *)text state:(NSString *)state height:(CGFloat)height {
    UILabel *pill = [[UILabel alloc] init];
    pill.text = text ?: @"";
    pill.textAlignment = NSTextAlignmentCenter;
    pill.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    pill.adjustsFontSizeToFitWidth = YES;
    pill.minimumScaleFactor = 0.72;
    pill.layer.cornerRadius = 10;
    pill.layer.masksToBounds = YES;
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    [pill.heightAnchor constraintEqualToConstant:height].active = YES;
    if ([state isEqualToString:@"done"]) {
        pill.backgroundColor = afThemeColor(0xE8F7EE, 1.0); pill.textColor = afThemeColor(0x0E7C51, 1.0);
    } else if ([state isEqualToString:@"partial"]) {
        pill.backgroundColor = afThemeColor(0xFFF3DD, 1.0); pill.textColor = afThemeColor(0x9A6300, 1.0);
    } else if ([state isEqualToString:@"pending"]) {
        pill.backgroundColor = afThemeColor(0xFCEBEC, 1.0); pill.textColor = afThemeColor(0xA43C47, 1.0);
    } else {
        pill.backgroundColor = afThemeColor(0xF1F3F5, 1.0); pill.textColor = afThemeColor(0x7A8491, 1.0);
    }
    return pill;
}

// v6.9.12: 15 项看板任务名 → 本地手动面板既有单项补跑 action（零新增发包入口、零重复链路）
static NSString *afDailyTaskRerunAction6912(NSString *name) {
    if ([name isEqualToString:@"能量雨"]) return @"rain";
    if ([name isEqualToString:@"打地鼠"]) return @"mole";
    if ([name isEqualToString:@"光盘"]) return @"eco";
    if ([name isEqualToString:@"庄园"]) return @"manor";
    if ([name isEqualToString:@"金豆"]) return @"golden";
    if ([name isEqualToString:@"农场"]) return @"farm";
    if ([name isEqualToString:@"领奖励"]) return @"reward";
    if ([name isEqualToString:@"保护地"]) return @"patrol";
    if ([name isEqualToString:@"海洋"]) return @"ocean";
    if ([name isEqualToString:@"摸鱼"]) return @"aifish";
    if ([name isEqualToString:@"物种"]) return @"dodo";
    if ([name isEqualToString:@"新村"]) return @"village";
    if ([name isEqualToString:@"绿洲乐园"]) return @"leyuan";
    if ([name isEqualToString:@"无纸化阅读"]) return @"bookread";
    if ([name isEqualToString:@"捐蛋"]) return @"eggsdonate";
    if ([name isEqualToString:@"捐步"]) return @"walkdonate";
    return nil;
}

// v6.5.67: 完全移植原作者 v3.4.2 AntForestDailyStatusPanel——全部数据直接从 dailyTaskStatusSnapshot 六字段取，
//   保留本地 15 项 + 5 秒定时刷新；右上角薛版实时进度与重度面板不动。
- (void)viewDidLoad {
    [super viewDidLoad];
    afThemeApply(self);

    NSDictionary *snap = [[AntForestManager sharedInstance] dailyTaskStatusSnapshot];
    NSArray<NSDictionary *> *items = [snap[@"items"] isKindOfClass:NSArray.class] ? snap[@"items"] : @[];
    NSArray<NSDictionary *> *energy = [snap[@"energy"] isKindOfClass:NSArray.class] ? snap[@"energy"] : @[];
    NSArray<NSString *> *schedTimes = [snap[@"scheduledTimes"] isKindOfClass:NSArray.class] ? snap[@"scheduledTimes"] : @[];
    BOOL schedOn = [snap[@"scheduledEnabled"] boolValue];
    self.exportSummaryText = [snap[@"copyText"] isKindOfClass:NSString.class] ? snap[@"copyText"] : @"";

    UIView *grabber = [[UIView alloc] init];
    grabber.backgroundColor = afAlpha(afMutedColor(), 0.35);
    grabber.layer.cornerRadius = 2.5;
    grabber.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = @"日常任务状态";
    titleLabel.font = [UIFont systemFontOfSize:19 weight:UIFontWeightBold];
    titleLabel.textColor = afInkColor();
    titleLabel.textAlignment = NSTextAlignmentCenter;
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;

    // 1. 今日任务完成情况（3 列圆角胶囊网格，保留 15 项）
    UIView *tasksCard = [[UIView alloc] init];
    afGlassCard(tasksCard, 20);
    tasksCard.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *tasksSub = [[UILabel alloc] init];
    tasksSub.text = @"今日任务完成情况";
    tasksSub.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    tasksSub.textColor = afMutedColor();
    tasksSub.textAlignment = NSTextAlignmentCenter;
    tasksSub.translatesAutoresizingMaskIntoConstraints = NO;
    UIStackView *grid = [[UIStackView alloc] init];
    grid.axis = UILayoutConstraintAxisVertical;
    grid.spacing = 10;
    grid.translatesAutoresizingMaskIntoConstraints = NO;
    self.taskGridHost6518 = grid;
    [tasksCard addSubview:tasksSub];
    [tasksCard addSubview:grid];
    [NSLayoutConstraint activateConstraints:@[
        [tasksSub.topAnchor constraintEqualToAnchor:tasksCard.topAnchor constant:14],
        [tasksSub.leadingAnchor constraintEqualToAnchor:tasksCard.leadingAnchor constant:14],
        [tasksSub.trailingAnchor constraintEqualToAnchor:tasksCard.trailingAnchor constant:-14],
        [grid.topAnchor constraintEqualToAnchor:tasksSub.bottomAnchor constant:12],
        [grid.leadingAnchor constraintEqualToAnchor:tasksCard.leadingAnchor constant:14],
        [grid.trailingAnchor constraintEqualToAnchor:tasksCard.trailingAnchor constant:-14],
        [grid.bottomAnchor constraintEqualToAnchor:tasksCard.bottomAnchor constant:-14],
    ]];
    [self rebuildTaskGrid6518];

    // 2. 能量（4 列开关状态 + 定时收取，照作者口径）
    UILabel *energySectionLabel = [[UILabel alloc] init];
    energySectionLabel.text = @"能量";
    energySectionLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    energySectionLabel.textColor = afMutedColor();
    energySectionLabel.textAlignment = NSTextAlignmentCenter;
    energySectionLabel.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *energyCard = [[UIView alloc] init];
    afGlassCard(energyCard, 20);
    energyCard.translatesAutoresizingMaskIntoConstraints = NO;
    UIStackView *energyRow = [[UIStackView alloc] init];
    energyRow.axis = UILayoutConstraintAxisHorizontal;
    energyRow.spacing = 8;
    energyRow.distribution = UIStackViewDistributionFillEqually;
    energyRow.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSDictionary *e in energy) {
        BOOL isOn = [e[@"on"] boolValue];
        NSString *txt = [NSString stringWithFormat:@"%@ %@", e[@"name"] ?: @"", isOn ? @"开" : @"关"];
        [energyRow addArrangedSubview:[self statusPillWithText:txt state:(isOn ? @"done" : @"off") height:34]];
    }
    UILabel *schedTitle = [[UILabel alloc] init];
    schedTitle.text = @"定时收取";
    schedTitle.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    schedTitle.textColor = afInkColor();
    schedTitle.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *schedCount = [[UILabel alloc] init];
    schedCount.text = [NSString stringWithFormat:@"%lu 个时刻", (unsigned long)schedTimes.count];
    schedCount.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    schedCount.textColor = schedOn ? afDeepTeal() : afMutedColor();
    schedCount.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *schedDetail = [[UILabel alloc] init];
    schedDetail.text = schedTimes.count > 0 ? [schedTimes componentsJoinedByString:@"、"] : @"未设置";
    schedDetail.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    schedDetail.textColor = afMutedColor();
    schedDetail.numberOfLines = 0;
    schedDetail.translatesAutoresizingMaskIntoConstraints = NO;
    [energyCard addSubview:energyRow];
    [energyCard addSubview:schedTitle];
    [energyCard addSubview:schedCount];
    [energyCard addSubview:schedDetail];
    [NSLayoutConstraint activateConstraints:@[
        [energyRow.topAnchor constraintEqualToAnchor:energyCard.topAnchor constant:14],
        [energyRow.leadingAnchor constraintEqualToAnchor:energyCard.leadingAnchor constant:12],
        [energyRow.trailingAnchor constraintEqualToAnchor:energyCard.trailingAnchor constant:-12],
        [schedTitle.topAnchor constraintEqualToAnchor:energyRow.bottomAnchor constant:14],
        [schedTitle.leadingAnchor constraintEqualToAnchor:energyCard.leadingAnchor constant:14],
        [schedCount.centerYAnchor constraintEqualToAnchor:schedTitle.centerYAnchor],
        [schedCount.trailingAnchor constraintEqualToAnchor:energyCard.trailingAnchor constant:-14],
        [schedDetail.topAnchor constraintEqualToAnchor:schedTitle.bottomAnchor constant:4],
        [schedDetail.leadingAnchor constraintEqualToAnchor:energyCard.leadingAnchor constant:14],
        [schedDetail.trailingAnchor constraintEqualToAnchor:energyCard.trailingAnchor constant:-14],
        [schedDetail.bottomAnchor constraintEqualToAnchor:energyCard.bottomAnchor constant:-14],
    ]];

    UIButton *copyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    copyBtn.backgroundColor = afAccentGreen();
    [copyBtn setTitle:@"复制" forState:UIControlStateNormal];
    [copyBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    copyBtn.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    copyBtn.layer.cornerRadius = 22;
    copyBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [copyBtn addTarget:self action:@selector(copyStatus) forControlEvents:UIControlEventTouchUpInside];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *content = [[UIView alloc] init];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:content];
    [content addSubview:tasksCard];
    [content addSubview:energySectionLabel];
    [content addSubview:energyCard];

    [self.view addSubview:grabber];
    [self.view addSubview:titleLabel];
    [self.view addSubview:scroll];
    [self.view addSubview:copyBtn];

    [NSLayoutConstraint activateConstraints:@[
        [grabber.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:8],
        [grabber.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [grabber.widthAnchor constraintEqualToConstant:40],
        [grabber.heightAnchor constraintEqualToConstant:5],
        [titleLabel.topAnchor constraintEqualToAnchor:grabber.bottomAnchor constant:12],
        [titleLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [titleLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [scroll.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:12],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:copyBtn.topAnchor constant:-12],
        [content.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [content.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [content.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [content.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [tasksCard.topAnchor constraintEqualToAnchor:content.topAnchor],
        [tasksCard.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:14],
        [tasksCard.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-14],
        [energySectionLabel.topAnchor constraintEqualToAnchor:tasksCard.bottomAnchor constant:14],
        [energySectionLabel.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:14],
        [energySectionLabel.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-14],
        [energyCard.topAnchor constraintEqualToAnchor:energySectionLabel.bottomAnchor constant:8],
        [energyCard.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:14],
        [energyCard.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-14],
        [energyCard.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-8],
        [copyBtn.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [copyBtn.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [copyBtn.heightAnchor constraintEqualToConstant:44],
        [copyBtn.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-12],
    ]];
    // v6.5.18: 任务状态 5 秒定时刷新（纯展示、读 scoped 标记，零发包）。
    self.dailyRefreshTimer6518 = [NSTimer scheduledTimerWithTimeInterval:5.0 target:self selector:@selector(rebuildTaskGrid6518) userInfo:nil repeats:YES];
}

// v6.5.67: 重建 15 项任务胶囊网格——直接取作者 dailyTaskStatusSnapshot 的 items（name/state/text），
//   只在状态签名变化时重绘，避免每秒影响布局；四态胶囊配色逐字对齐 AntForestDailyStatusPanel。
- (void)rebuildTaskGrid6518 {
    UIStackView *host = self.taskGridHost6518;
    if (!host) return;
    NSArray<NSDictionary *> *items = [[[AntForestManager sharedInstance] dailyTaskStatusSnapshot][@"items"] isKindOfClass:NSArray.class]
        ? [[AntForestManager sharedInstance] dailyTaskStatusSnapshot][@"items"] : @[];
    NSMutableString *sig = [NSMutableString string];
    for (NSDictionary *it in items) [sig appendFormat:@"%@%@%@", it[@"name"] ?: @"", it[@"state"] ?: @"", it[@"text"] ?: @""];
    if ([host.accessibilityIdentifier isEqualToString:sig]) return;
    host.accessibilityIdentifier = sig;
    for (UIView *v in [host.arrangedSubviews copy]) {
        [host removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    NSMutableArray *taskPills = [NSMutableArray array];
    for (NSDictionary *it in items) {
        NSString *name = it[@"name"] ?: @"";
        NSString *action = afDailyTaskRerunAction6912(name);
        UILabel *pill = [self statusPillWithText:it[@"text"] state:it[@"state"] height:38];
        if (action.length) {
            // v6.9.12: 长按 0.5s 单独补跑；allowableMovement=CGFLOAT_MAX 避免手指微抖导致手势 Failed
            pill.userInteractionEnabled = YES;
            pill.accessibilityIdentifier = action;
            pill.accessibilityLabel = name;
            UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(dailyTaskPillLongPressed6912:)];
            lp.minimumPressDuration = 0.5;
            lp.allowableMovement = CGFLOAT_MAX;
            [pill addGestureRecognizer:lp];
        }
        [taskPills addObject:pill];
    }
    afAddChipGrid6514(host, taskPills, 3);
}

// v6.9.12: 仿薛 3.3.3「长按任务色块 → 确认卡 → 单独补跑一次」
- (void)dailyTaskPillLongPressed6912:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    NSString *action = gesture.view.accessibilityIdentifier;
    NSString *name = gesture.view.accessibilityLabel;
    if (!action.length) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"单独补跑「%@」一次？", name ?: action]
                                                                message:@"只重置这一项，其他项与整轮进度不变；不改轮次、不开启新一轮。仍受总闸、静默窗、风控冷却约束；模块仍在运行中会跳过。"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"单独补跑" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
        [self afDailyTaskSingleRerun6912:action title:name];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)afDailyTaskSingleRerun6912:(NSString *)action title:(NSString *)title {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    if (!mgr.enableGlobalAutomation || ![mgr afAutomationBaseGateOpen]) {
        afShowToast(@"总闸或静默期未开，无法单独补跑");
        [mgr recordStage:[NSString stringWithFormat:@"日常任务状态 · 单独补跑「%@」被跳过：总闸关闭或处于静默期", title ?: action]];
        return;
    }
    // 只清这一项的 #full 今日完成标记，其他项、整轮进度、统计与日志一概不动
    [mgr afClearDailyModuleFull6912:title];
    [mgr recordStage:[NSString stringWithFormat:@"日常任务状态 · 单独补跑「%@」一次（其余项与整轮进度不变）", title ?: action]];
    if ([action isEqualToString:@"bookread"]) {
        [[AFBookRead shared] runFromHomeLoopForced6913];
    } else if ([action isEqualToString:@"eggsdonate"] || [action isEqualToString:@"walkdonate"]) {
        afRunDonate61Forced(action);
    } else {
        [mgr manualRunAction:action];
    }
    afShowToast([NSString stringWithFormat:@"已单独补跑：%@", title ?: action]);
}

- (void)dealloc {
    [self.dailyRefreshTimer6518 invalidate];
    self.dailyRefreshTimer6518 = nil;
}

- (void)copyStatus {
    afCopyTextWithToast(afDailyTaskStatusText(), @"日常任务状态已复制");
    [AntForestManager.sharedInstance recordStage:@"日常任务状态 · 已复制到剪贴板"];
}

@end

// ===== v6.5.56: 重度状态面板 AFRoutineStatusPanel / Section / Row（一比一还原薛宇航 3.3.2 beta1）=====
//   数据源全部来自 AntForestManager 的只读快照 afRoutineStatusSnapshot + 完成态单一集合 afDailyTaskItems，
//   分区（今日进度 / 本轮结果 / 下一动作 / 今日轮次 / 当前任务执行顺序）与状态词逐字对齐薛版，
//   纯展示记账：零发包、不改任何判据/门禁/去重/风控。
@implementation AFRoutineStatusRow
@end
@implementation AFRoutineStatusSection
@end

static AFRoutineStatusRow *afRoutineRow(NSString *label, NSString *value, NSString *subTitle, NSInteger state, NSString *tone) {
    AFRoutineStatusRow *r = [[AFRoutineStatusRow alloc] init];
    r.label = label ?: @"";
    r.value = value ?: @"";
    r.subTitle = subTitle ?: @"";
    r.state = state;
    r.tone = tone ?: @"normal";
    return r;
}
static AFRoutineStatusSection *afRoutineSection(NSString *title, NSArray<AFRoutineStatusRow *> *rows, NSArray<NSString *> *chips, NSInteger state, NSString *tone) {
    AFRoutineStatusSection *s = [[AFRoutineStatusSection alloc] init];
    s.title = title ?: @"";
    s.rows = rows ?: @[];
    s.chips = chips ?: @[];
    s.state = state;
    s.tone = tone ?: @"normal";
    return s;
}
// 依据只读快照构造薛版 headline / conclusion / sections / taskChips / topChips / score / tone。
//   分区标题与结论文案逐字对齐薛版 3.3.2 beta1 常量表：
//   今日进度 / 本轮结果 / 下一动作 / 今日轮次 / 当前任务执行顺序；
//   全局自动化关着，所有自动化都不会跑。/ 处在静默时段内（%@），时段结束自动恢复。/
//   日常任务总闸关着，日常模块不会自动跑。/ 账号处于风控冷却，日常任务链整体暂停，冷却结束自动恢复。/
//   后台循环关着，只能靠定时收取或手动触发。/ 今天已经跑完一轮，之后按后台心跳间隔查漏。/ 等下一轮后台心跳自动开始。
static NSDictionary<NSString *, id> *afRoutinePanelModel(void) {
    AntForestManager *mgr = AntForestManager.sharedInstance;
    NSDictionary<NSString *, id> *s = [mgr afRoutineStatusSnapshot];
    NSArray<NSDictionary *> *items = afDailyTaskItems();
    NSInteger total = [s[@"totalItems"] integerValue];
    NSInteger doneFull = [s[@"doneFull"] integerValue];
    NSInteger partial = 0, pending = 0, closed = 0;
    for (NSDictionary *it in items) {
        NSInteger st = [it[@"state"] integerValue];
        if (st == 2) partial++; else if (st == 1) pending++; else if (st == 0) closed++;
    }
    NSString *headline = [NSString stringWithFormat:@"今日已完成 %ld/%ld 项 · %@", (long)doneFull, (long)total,
                          doneFull >= total && total > 0 ? @"全部完成" : (partial ? @"部分" : @"进行中")];
    // 薛版结论：按门禁/冷却/完成态给出一整句说明（逐字对齐常量表）
    NSString *conclusion = @"等下一轮后台心跳自动开始。";
    if (![s[@"globalOn"] boolValue]) {
        conclusion = @"全局自动化关着，所有自动化都不会跑。";
    } else if ([s[@"quiet"] boolValue]) {
        conclusion = [NSString stringWithFormat:@"处在静默时段内（%@），时段结束自动恢复。", s[@"quietUntil"] ?: @""];
    } else if (![s[@"dailyOn"] boolValue]) {
        conclusion = @"日常任务总闸关着，日常模块不会自动跑。";
    } else if ([s[@"softCooling"] boolValue] || [s[@"forestRisk"] boolValue] || [s[@"manorRisk"] boolValue]) {
        conclusion = @"账号处于风控冷却，日常任务链整体暂停，冷却结束自动恢复。";
    } else if (![s[@"loopOn"] boolValue]) {
        conclusion = @"后台循环关着，只能靠定时收取或手动触发。";
    } else if ([s[@"completedToday"] boolValue]) {
        conclusion = @"今天已经跑完一轮，之后按后台心跳间隔查漏。";
    }
    NSMutableArray<NSString *> *topChips = [NSMutableArray array];
    if (![s[@"globalOn"] boolValue]) [topChips addObject:@"总闸关"];
    if ([s[@"quiet"] boolValue]) [topChips addObject:[NSString stringWithFormat:@"静默至 %@", s[@"quietUntil"] ?: @""]];
    if (![s[@"dailyOn"] boolValue]) [topChips addObject:@"任务闸关"];
    if ([s[@"softCooling"] boolValue] || [s[@"forestRisk"] boolValue] || [s[@"manorRisk"] boolValue]) [topChips addObject:@"冷却中"];
    if (![s[@"loopOn"] boolValue]) [topChips addObject:@"循环关"];
    if (![s[@"selfOn"] boolValue]) [topChips addObject:@"收自己关"];
    // 分区1：今日进度
    NSArray<AFRoutineStatusRow *> *secProgress = @[
        afRoutineRow(@"今日进度", [NSString stringWithFormat:@"今日 %ld/%ld 项 · %@", (long)doneFull, (long)total,
            doneFull >= total && total > 0 ? @"已完成" : (partial ? @"部分" : @"待跑")], nil, doneFull >= total ? 3 : 2, doneFull >= total ? @"good" : @"normal"),
        afRoutineRow(@"森林 / 庄园", [NSString stringWithFormat:@"森林=%@｜庄园=%@",
            [s[@"forestRisk"] boolValue] ? @"冷却中" : @"正常", [s[@"manorRisk"] boolValue] ? @"冷却中" : @"正常"], nil, 1, @"normal"),
    ];
    // 分区2：本轮结果
    NSArray<AFRoutineStatusRow *> *secResult = @[
        afRoutineRow(@"本轮结果", [s[@"running"] boolValue]
            ? [NSString stringWithFormat:@"巡检 %@ · %lds",
                ([s[@"waitName"] length] ? s[@"waitName"] : (([s[@"activeStep"] length] ? s[@"activeStep"] : @"中"))),
                (long)[s[@"runElapsedSec"] integerValue]]
            : ([s[@"completedToday"] boolValue] ? @"今日已清空" : @"全部正常"),
            [NSString stringWithFormat:@"%lu 项 · %ld 步%@", (unsigned long)total, (long)[s[@"stepTotal"] integerValue],
                [s[@"serialQueuedManualCount"] integerValue] > 0
                    ? [NSString stringWithFormat:@" · 排队 %ld 项", (long)[s[@"serialQueuedManualCount"] integerValue]] : @""],
            [s[@"running"] boolValue] ? 2 : 3, @"normal"),
        afRoutineRow(@"待跑 / 关闭", [NSString stringWithFormat:@"%ld / %ld", (long)pending, (long)closed], nil, 1, @"normal"),
    ];
    // 分区3：下一动作
    NSArray<AFRoutineStatusRow *> *secNext = @[
        afRoutineRow(@"下一动作", [mgr afNextRoutineRunTimePhrase], conclusion, 1, @"normal"),
    ];
    // 分区4：今日轮次
    NSArray<AFRoutineStatusRow *> *secRounds = @[
        afRoutineRow(@"今日轮次", [NSString stringWithFormat:@"第 %ld 轮", (long)([s[@"runMode"] integerValue] + 1)],
            [NSString stringWithFormat:@"今日已补漏 %ld 次 · 只保留低频侦察", (long)[s[@"scoutCountToday"] integerValue]], 1, @"normal"),
    ];
    // 分区5：当前任务执行顺序（15 项 chip 网格在渲染时由 taskChips 绘制）
    NSArray<AFRoutineStatusSection *> *sections = @[
        afRoutineSection(@"今日进度", secProgress, @[], doneFull >= total ? 3 : 2, doneFull >= total ? @"good" : @"normal"),
        afRoutineSection(@"本轮结果", secResult, @[], 2, @"normal"),
        afRoutineSection(@"下一动作", secNext, @[], 1, @"normal"),
        afRoutineSection(@"今日轮次", secRounds, @[], 1, @"normal"),
        afRoutineSection(@"当前任务执行顺序", @[], @[], doneFull >= total ? 3 : 2, @"normal"),
    ];
    return @{@"headline": headline, @"conclusion": conclusion, @"sections": sections,
             @"taskChips": items, @"topChips": topChips, @"score": @(doneFull),
             @"tone": (doneFull >= total && total > 0) ? @"good" : @"normal"};
}

@implementation AFRoutineStatusPanel
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"日常任务状态";
    afThemeApply(self);
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.alwaysBounceVertical = YES;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    UIView *card = [[UIView alloc] init];
    afGlassCard(card, 20);
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:card];
    UIStackView *root = [[UIStackView alloc] init];
    root.axis = UILayoutConstraintAxisVertical;
    root.spacing = 12;
    root.translatesAutoresizingMaskIntoConstraints = NO;
    self.rootStack5656 = root;
    [card addSubview:root];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [card.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [card.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [card.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [card.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-16],
        [card.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
        [root.topAnchor constraintEqualToAnchor:card.topAnchor constant:16],
        [root.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [root.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [root.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16],
    ]];
    [self rebuildRoutinePanel];
    self.refreshTimer5656 = [NSTimer scheduledTimerWithTimeInterval:5.0 target:self selector:@selector(rebuildRoutinePanel) userInfo:nil repeats:YES];
}
- (void)rebuildRoutinePanel {
    UIStackView *root = self.rootStack5656;
    if (!root) return;
    NSDictionary<NSString *, id> *model = afRoutinePanelModel();
    NSString *sig5656 = [NSString stringWithFormat:@"%@|%@|%@|%lu", model[@"headline"], model[@"conclusion"],
                         [model[@"topChips"] componentsJoinedByString:@","], (unsigned long)[model[@"sections"] count]];
    if ([root.accessibilityIdentifier isEqualToString:sig5656]) return;
    root.accessibilityIdentifier = sig5656;
    for (UIView *v in [root.arrangedSubviews copy]) {
        [root removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    // 标题 headline + 结论 conclusion
    UILabel *head = [[UILabel alloc] init];
    head.text = model[@"headline"];
    head.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    head.textColor = afInkColor();
    head.textAlignment = NSTextAlignmentCenter;
    [root addArrangedSubview:head];
    UILabel *conc = [[UILabel alloc] init];
    conc.text = model[@"conclusion"];
    conc.font = [UIFont systemFontOfSize:12];
    conc.textColor = afMutedColor();
    conc.textAlignment = NSTextAlignmentCenter;
    conc.numberOfLines = 0;
    [root addArrangedSubview:conc];
    // 顶部状态 chip
    NSMutableArray<UIView *> *topViews = [NSMutableArray array];
    for (NSString *t in model[@"topChips"]) [topViews addObject:afDailyChip6514(t, YES, NO)];
    if (topViews.count) afAddChipGrid6514(root, topViews, 3);
    // 分区渲染
    for (AFRoutineStatusSection *sec in model[@"sections"]) {
        [root addArrangedSubview:afDailySectionTitle6514(sec.title)];
        for (AFRoutineStatusRow *row in sec.rows) {
            UIView *line = [[UIView alloc] init];
            line.backgroundColor = afThemeColor(0xF5F7F8, 1.0);
            line.layer.cornerRadius = 8;
            line.translatesAutoresizingMaskIntoConstraints = NO;
            UILabel *lab = [[UILabel alloc] init];
            lab.text = row.label;
            lab.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
            lab.textColor = afInkColor();
            lab.translatesAutoresizingMaskIntoConstraints = NO;
            UILabel *val = [[UILabel alloc] init];
            val.text = row.value;
            val.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
            val.textColor = row.state == 3 ? afThemeColor(0x1E9E73, 1.0) : afMutedColor();
            val.textAlignment = NSTextAlignmentRight;
            val.numberOfLines = 0;
            val.translatesAutoresizingMaskIntoConstraints = NO;
            [line addSubview:lab]; [line addSubview:val];
            [NSLayoutConstraint activateConstraints:@[
                [lab.topAnchor constraintEqualToAnchor:line.topAnchor constant:8],
                [lab.bottomAnchor constraintEqualToAnchor:line.bottomAnchor constant:-8],
                [lab.leadingAnchor constraintEqualToAnchor:line.leadingAnchor constant:10],
                [val.centerYAnchor constraintEqualToAnchor:line.centerYAnchor],
                [val.leadingAnchor constraintGreaterThanOrEqualToAnchor:lab.trailingAnchor constant:8],
                [val.trailingAnchor constraintEqualToAnchor:line.trailingAnchor constant:-10],
            ]];
            [root addArrangedSubview:line];
        }
        if ([sec.title isEqualToString:@"当前任务执行顺序"]) {
            NSMutableArray<UIView *> *chips = [NSMutableArray array];
            for (NSDictionary *it in model[@"taskChips"]) {
                [chips addObject:afDailyChipState6543(it[@"name"], [it[@"state"] integerValue], it[@"progress"])];
            }
            afAddChipGrid6514(root, chips, 3);
        }
    }
    UIButton *copyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    afGlassCard(copyBtn, 18);
    [copyBtn setTitle:@"复制" forState:UIControlStateNormal];
    [copyBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    copyBtn.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    copyBtn.backgroundColor = afAccentGreen();
    copyBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [copyBtn addTarget:self action:@selector(copyRoutineStatus) forControlEvents:UIControlEventTouchUpInside];
    [root addArrangedSubview:copyBtn];
    [copyBtn.heightAnchor constraintEqualToConstant:44].active = YES;
}
- (void)copyRoutineStatus {
    afCopyTextWithToast(afDailyTaskStatusText(), @"已复制当前状态到剪贴板");
    [AntForestManager.sharedInstance recordStage:@"日常任务状态 · 已复制当前状态到剪贴板"];
}
- (void)dealloc {
    [self.refreshTimer5656 invalidate];
    self.refreshTimer5656 = nil;
}
@end

static id unarchiveDataSafe(NSData *data, Class primaryClass) {
    if (!data) return nil;
    NSError *error = nil;
    NSSet *classes = [NSSet setWithArray:@[NSDictionary.class, NSArray.class, NSString.class, NSNumber.class]];
    id obj = [NSKeyedUnarchiver unarchivedObjectOfClasses:classes fromData:data error:&error];
    if (!obj) {
        @try {
            obj = [NSKeyedUnarchiver unarchiveObjectWithData:data];
        } @catch (__unused NSException *e) {}
    }
    return [obj isKindOfClass:primaryClass] ? obj : nil;
}

static void initializeManager(void) {
    AntForestManager *manager = [AntForestManager sharedInstance];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSData *bubbles = [manager accountScopedDataForKey:@"friendsBubbles"];
    NSData *names = [manager accountScopedDataForKey:@"friendsName"];
    NSData *logs = [defaults objectForKey:@"logRecord"];
    NSData *ranks = [manager accountScopedDataForKey:@"cachedFriendsRank"];
    manager.friendsBubbles = [unarchiveDataSafe(bubbles, NSDictionary.class) mutableCopy] ?: [NSMutableDictionary dictionary];
    manager.friendsName = [unarchiveDataSafe(names, NSDictionary.class) mutableCopy] ?: [NSMutableDictionary dictionary];
    manager.friendsRank = [unarchiveDataSafe(ranks, NSDictionary.class) mutableCopy] ?: [NSMutableDictionary dictionary];
    manager.logRecord = afLoadLogRecords(unarchiveDataSafe(logs, NSArray.class));
    // v6.0.0: 统计按uid读取scoped key, 老裸key一次性迁移。
    NSString *kTotal60 = afPortStatsScopedKey(@"totalCollectedEnergy");
    NSString *kToday60 = afPortStatsScopedKey(@"todayCollectedEnergy");
    NSString *kDate60  = afPortStatsScopedKey(@"todayCollectedEnergyDate");
    if ([defaults objectForKey:kTotal60] == nil && [defaults objectForKey:@"totalCollectedEnergy"] != nil)
        [defaults setInteger:[defaults integerForKey:@"totalCollectedEnergy"] forKey:kTotal60];
    if ([defaults objectForKey:kToday60] == nil && [defaults objectForKey:@"todayCollectedEnergy"] != nil)
        [defaults setInteger:[defaults integerForKey:@"todayCollectedEnergy"] forKey:kToday60];
    if ([defaults objectForKey:kDate60] == nil && [defaults objectForKey:@"todayCollectedEnergyDate"] != nil)
        [defaults setObject:[defaults stringForKey:@"todayCollectedEnergyDate"] forKey:kDate60];
    manager.totalCollectedEnergy = [defaults integerForKey:kTotal60];
    if (manager.totalCollectedEnergy > 1000000) {
        manager.totalCollectedEnergy = 0;
        [defaults setInteger:0 forKey:kTotal60];
    }
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"yyyy-MM-dd";
    NSString *today = [formatter stringFromDate:NSDate.date];
    if ([[defaults stringForKey:kDate60] isEqualToString:today]) {
        manager.todayCollectedEnergy = [defaults integerForKey:kToday60];
        if (manager.todayCollectedEnergy > 50000) {
            manager.todayCollectedEnergy = 0;
            [defaults setInteger:0 forKey:kToday60];
        }
    } else {
        // v6.9.13: 跨天清零统一收敛到 checkAndResetTodayEnergyIfNeeded——
        //   此前这里提前把 todayCollectedEnergyDate 写成 today，导致随后 checkAndResetTodayEnergyIfNeeded
        //   判「同日」跳过两榜(afFriendCollectRankToday/afPkFriendCollectRankToday)与分项清零，
        //   昨日榜单残留跨天累积（真机 12-30 好友榜 350g 里 274g 为 12-29 残留）。
        //   单一清零入口会同时清今日/分项/两榜并写入日期，禁止在此重复写日期。
        [manager checkAndResetTodayEnergyIfNeeded];
    }
    // 知遥版：自动收取（好友能量）与后台循环默认关闭。
    // 老版本升级后首次启动做一次性归零，避免旧配置里存的 YES 让开关仍默认打开；
    // 归零后仍可在面板手动开启，手动值会保存并在后续启动保留。
    if (![defaults boolForKey:@"defaultsOffMigrated_v331"]) {
        [defaults setBool:YES forKey:@"defaultsOffMigrated_v331"];
        [defaults setBool:NO forKey:@"enableAutoCollect"];
        [defaults setBool:NO forKey:@"enableBackgroundLoop"];
        [defaults synchronize];
    }
    manager.enableAutoCollect = [defaults objectForKey:@"enableAutoCollect"] ? [defaults boolForKey:@"enableAutoCollect"] : NO;
    manager.enableSelfCollect = [defaults objectForKey:@"enableSelfCollect"] ? [defaults boolForKey:@"enableSelfCollect"] : YES;
    manager.enableAutoRain = [defaults objectForKey:@"enableAutoRain"] ? [defaults boolForKey:@"enableAutoRain"] : manager.enableAutoCollect;
    manager.enableAutoEarn = [defaults objectForKey:@"enableAutoEarn"] ? [defaults boolForKey:@"enableAutoEarn"] : YES;
    manager.enableAutoRevive = [defaults objectForKey:@"enableAutoRevive"] ? [defaults boolForKey:@"enableAutoRevive"] : YES;
    manager.enableCleanOcean = [defaults objectForKey:@"enableCleanOcean"] ? [defaults boolForKey:@"enableCleanOcean"] : YES;
    manager.enableAutoOceanTasks = [defaults objectForKey:@"enableAutoOceanTasks"] ? [defaults boolForKey:@"enableAutoOceanTasks"] : YES;
    manager.enableAutoRewardTasks = [defaults objectForKey:@"enableAutoRewardTasks"] ? [defaults boolForKey:@"enableAutoRewardTasks"] : YES;
    // v6.9.46: 绿洲乐园独立开关——未设置过时继承旧领奖励开关值（升级行为不突变），设置过则按独立值
    manager.enableAutoLeyuanTasks = [defaults objectForKey:@"enableAutoLeyuanTasks"] ? [defaults boolForKey:@"enableAutoLeyuanTasks"] : manager.enableAutoRewardTasks;
    manager.rewardTaskStartTime = [defaults stringForKey:@"rewardTaskStartTime"] ?: @"07:00";
    manager.quietWindow1Start = [defaults objectForKey:@"quietWindow1Start"] != nil ? [defaults stringForKey:@"quietWindow1Start"] : @"00:00";
    manager.quietWindow1End = [defaults objectForKey:@"quietWindow1End"] != nil ? [defaults stringForKey:@"quietWindow1End"] : @"00:30";
    manager.quietWindow2Start = [defaults objectForKey:@"quietWindow2Start"] != nil ? [defaults stringForKey:@"quietWindow2Start"] : @"07:00";
    manager.quietWindow2End = [defaults objectForKey:@"quietWindow2End"] != nil ? [defaults stringForKey:@"quietWindow2End"] : @"07:30";
    manager.quietWindow3Start = [defaults objectForKey:@"quietWindow3Start"] != nil ? [defaults stringForKey:@"quietWindow3Start"] : @"12:00";
    manager.quietWindow3End = [defaults objectForKey:@"quietWindow3End"] != nil ? [defaults stringForKey:@"quietWindow3End"] : @"13:00";
    manager.enableQuietWindow1 = [defaults objectForKey:@"enableQuietWindow1"] != nil ? [defaults boolForKey:@"enableQuietWindow1"] : YES;
    manager.enableQuietWindow2 = [defaults objectForKey:@"enableQuietWindow2"] != nil ? [defaults boolForKey:@"enableQuietWindow2"] : YES;
    manager.enableQuietWindow3 = [defaults objectForKey:@"enableQuietWindow3"] != nil ? [defaults boolForKey:@"enableQuietWindow3"] : NO;
    manager.enableGlobalAutomation = [defaults objectForKey:@"enableGlobalAutomation"] != nil ? [defaults boolForKey:@"enableGlobalAutomation"] : YES;
    manager.enableDailyTasks = [defaults objectForKey:@"enableDailyTasks"] != nil ? [defaults boolForKey:@"enableDailyTasks"] : YES;
    manager.enableLateNightThrottle = [defaults objectForKey:@"enableLateNightThrottle"] != nil ? [defaults boolForKey:@"enableLateNightThrottle"] : YES;
    manager.enableScheduledGlobalShutdown = [defaults boolForKey:@"enableScheduledGlobalShutdown"];
    manager.scheduledGlobalShutdownTime = [defaults stringForKey:@"scheduledGlobalShutdownTime"] ?: @"23:00";
    NSInteger logLimitInit = [defaults integerForKey:@"logRetentionLimit"];
    // v6.5.76: 未自定义时默认上限 200→300，避免 AI 摸鱼等高频模块刷屏把无纸化逐章进度行挤出日志；
    //   已手动设过 logRetentionLimit 的用户完全不受影响，picker 已有 300 档位、无需改 UI。
    if (logLimitInit < 50 || logLimitInit > 2000) logLimitInit = 300;
    manager.logRetentionLimit = logLimitInit;
    manager.reviveStartTime = [defaults stringForKey:@"reviveStartTime"] ?: @"06:00";
    manager.reviveEndTime = [defaults stringForKey:@"reviveEndTime"] ?: @"23:59";
    NSInteger reviveLimitInit = [defaults integerForKey:@"reviveDailyLimit"];
    if (reviveLimitInit <= 0 || reviveLimitInit > 50) reviveLimitInit = 6;
    manager.reviveDailyLimit = reviveLimitInit;
    NSInteger manorHireCountInit = [defaults integerForKey:@"manorHireCount"];
    if (manorHireCountInit < 1 || manorHireCountInit > 2) manorHireCountInit = 2;
    manager.manorHireCount = manorHireCountInit;
    NSInteger manorHireModeInit = [defaults integerForKey:@"manorHireMode"];
    if (manorHireModeInit < 0 || manorHireModeInit > 2) manorHireModeInit = 0;
    manager.manorHireMode = manorHireModeInit;
    NSInteger manorHireMinFoodInit = [defaults integerForKey:@"manorHireMinFoodStock"];
    if (manorHireMinFoodInit < 0) manorHireMinFoodInit = 0;
    manager.manorHireMinFoodStock = manorHireMinFoodInit;
    manager.enableLoveTreeDonate = [defaults objectForKey:@"enableLoveTreeDonate"] ? [defaults boolForKey:@"enableLoveTreeDonate"] : YES;
    manager.enableLoveTreeAutoClaim = [defaults objectForKey:@"enableLoveTreeAutoClaim"] ? [defaults boolForKey:@"enableLoveTreeAutoClaim"] : YES;
    manager.loveTreeLearnedOperationType = [defaults stringForKey:afPortStatsScopedKey(@"loveTreeLearnedOperationType")];
    manager.loveTreeLearnedRequestData = [defaults stringForKey:afPortStatsScopedKey(@"loveTreeLearnedRequestData")];
    manager.enableAutoAIFish = [defaults objectForKey:@"enableAutoAIFish"] ? [defaults boolForKey:@"enableAutoAIFish"] : YES;
    manager.enableAutoDodoTasks = [defaults objectForKey:@"enableAutoDodoTasks"] ? [defaults boolForKey:@"enableAutoDodoTasks"] : YES;
    manager.enableAutoFarmTasks = [defaults objectForKey:@"enableAutoFarmTasks"] ? [defaults boolForKey:@"enableAutoFarmTasks"] : YES;
    manager.enableAutoGoldenBean = [defaults objectForKey:@"enableAutoGoldenBean"] ? [defaults boolForKey:@"enableAutoGoldenBean"] : YES;
    manager.enableAutoManor = [defaults objectForKey:@"enableAutoManor"] ? [defaults boolForKey:@"enableAutoManor"] : YES;
    manager.enableManorHire = [defaults objectForKey:@"enableManorHire"] ? [defaults boolForKey:@"enableManorHire"] : YES; // 可在“蚂蚁庄园设置”页关闭，默认保持开启
    // v6.8.7: 庄园 V781 扩展细粒度开关与参数（默认全开；可在「蚂蚁庄园设置」单独关闭）
    manager.enableManorFamily = [defaults objectForKey:@"enableManorFamily"] ? [defaults boolForKey:@"enableManorFamily"] : YES;
    manager.enableManorKitchenAI = [defaults objectForKey:@"enableManorKitchenAI"] ? [defaults boolForKey:@"enableManorKitchenAI"] : YES;
    manager.enableManorMakeSnack = [defaults objectForKey:@"enableManorMakeSnack"] ? [defaults boolForKey:@"enableManorMakeSnack"] : YES;
    NSInteger reserve687 = [defaults objectForKey:@"manorMakeSnackReserveFood"] ? [defaults integerForKey:@"manorMakeSnackReserveFood"] : 180;
    // v6.9.42: 老默认 1710 几乎永不触发做面包（需库存≥1710+cost≈1770 而上限 1800），一次性迁移到新默认 180
    //   （仅当未迁移过且当前值为老默认 1710 时迁移；用户手动设过别的值不动）
    if (![defaults boolForKey:@"afSnackReserveMigrated6942"]) {
        [defaults setBool:YES forKey:@"afSnackReserveMigrated6942"];
        if (![defaults objectForKey:@"manorMakeSnackReserveFood"] || reserve687 == 1710) {
            reserve687 = 180;
            [defaults setInteger:reserve687 forKey:@"manorMakeSnackReserveFood"];
        }
    }
    manager.manorMakeSnackReserveFood = MAX(0, MIN(reserve687, 1800));
    NSInteger earliest687 = [defaults objectForKey:@"manorMakeSnackEarliestHour"] ? [defaults integerForKey:@"manorMakeSnackEarliestHour"] : 0;
    manager.manorMakeSnackEarliestHour = MAX(0, MIN(earliest687, 23));
    manager.enableManorLeyuanGames = [defaults objectForKey:@"enableManorLeyuanGames"] ? [defaults boolForKey:@"enableManorLeyuanGames"] : YES;
    manager.enableManorLeyuanMall = [defaults objectForKey:@"enableManorLeyuanMall"] ? [defaults boolForKey:@"enableManorLeyuanMall"] : YES;
    manager.enableManorLeyuanOptional = [defaults objectForKey:@"enableManorLeyuanOptional"] ? [defaults boolForKey:@"enableManorLeyuanOptional"] : YES;
    manager.enableManorChickenSleep = [defaults objectForKey:@"enableManorChickenSleep"] ? [defaults boolForKey:@"enableManorChickenSleep"] : YES;
    manager.manorSleepTime = [defaults stringForKey:@"manorSleepTime"] ?: @"22:00";
    NSInteger sleepMin687 = [defaults objectForKey:@"manorSleepMinutes"] ? [defaults integerForKey:@"manorSleepMinutes"] : 480;
    manager.manorSleepMinutes = MAX(60, MIN(sleepMin687, 720));
    sRPCCaptureEnabled = [defaults boolForKey:kRPCCaptureDefaultsKey];    manager.enableAutoAntVillage = [defaults objectForKey:@"enableAutoAntVillage"] ? [defaults boolForKey:@"enableAutoAntVillage"] : YES;
    NSInteger villageStallHours = [defaults integerForKey:@"antVillageStallHours"];
    if (villageStallHours < 2 || villageStallHours > 6) villageStallHours = 6;
    manager.antVillageStallHours = villageStallHours;
    manager.enableAntVillageKickTimeout = [defaults objectForKey:@"enableAntVillageKickTimeout"] ? [defaults boolForKey:@"enableAntVillageKickTimeout"] : YES;
    manager.enableAutoPatrol = NO;
    manager.enableAutoPatrolNew = [defaults objectForKey:@"enableAutoPatrolNew"] ? [defaults boolForKey:@"enableAutoPatrolNew"] : YES;
    manager.enableAutoEcoLife = [defaults objectForKey:@"enableAutoEcoLife"] ? [defaults boolForKey:@"enableAutoEcoLife"] : YES;
    manager.enableBackgroundLoop = [defaults objectForKey:@"enableBackgroundLoop"] ? [defaults boolForKey:@"enableBackgroundLoop"] : NO;
    manager.enableScheduledCollect = [defaults boolForKey:@"enableScheduledCollect"];
    manager.scheduledTimes = [defaults arrayForKey:@"scheduledCollectTimes"] ?: @[];
    manager.enableAutoWater = [defaults boolForKey:@"enableAutoWater"];
    manager.enableWaterOnLaunch = [defaults boolForKey:@"enableWaterOnLaunch"];
    manager.waterReminderEnabled = [defaults objectForKey:@"waterReminderEnabled"] ? [defaults boolForKey:@"waterReminderEnabled"] : YES;
    NSInteger waterEnergyId = [defaults integerForKey:@"waterEnergyId"];
    manager.waterEnergyId = (waterEnergyId >= 39 && waterEnergyId <= 42) ? waterEnergyId : 39;
    manager.waterFriendIds = [defaults arrayForKey:@"waterFriendIds"] ?: @[];
    manager.energyRainGrantFriends = [defaults arrayForKey:@"energyRainGrantFriends"] ?: @[];
    manager.manorHireFriendIds = [defaults arrayForKey:@"manorHireFriendIds"] ?: @[];
    manager.waterScheduledTimes = [defaults arrayForKey:@"waterScheduledTimes"] ?: @[];
    manager.collectInterval = MAX(1, [defaults integerForKey:@"backgroundIntervalMinutes"] ?: 5) * 60;
    manager.bridgeProbeHandler = ^{
        probeAndRestoreForestBridge();
    };
    probeAndRestoreForestBridge();
    [manager recordStage:[NSString stringWithFormat:@"诊断 · 初始化：自动=%d，循环=%d", manager.enableAutoCollect, manager.enableBackgroundLoop]];
    [manager startScheduledGlobalShutdownTimer];
    if (manager.enableGlobalAutomation) {
        if ((manager.enableAutoCollect || manager.enableDailyTasks) && manager.enableBackgroundLoop) [manager startAutoCollectTimerWithInterval:manager.collectInterval]; // v6.4.5: 解耦日常任务
        if (manager.enableAutoCollect || manager.enableScheduledCollect) [manager startScheduledCollectTimer];
        if (manager.enableAutoWater) [manager startScheduledWaterTimer];
    }
}

static BOOL isSilentTransitTaskURL(NSURL *url) {
    if (!url) return NO;
    NSString *urlStr = [url.absoluteString lowercaseString];
    return [urlStr containsString:@"starlink"] ||
           [urlStr containsString:@"market.m.taobao.com"] ||
           [urlStr containsString:@"taobao.com"] ||
           [urlStr containsString:@"tmall.com"] ||
           [urlStr containsString:@"tb.cn"] ||
           [urlStr containsString:@"wakeup-transit"] ||
           [urlStr containsString:@"taobaoqiandao"] ||
           [urlStr containsString:@"qiandao"] ||
           [urlStr containsString:@"daoliu"];
}

static void portViewDidLoad(id self, SEL _cmd) {
    originalViewDidLoad(self, _cmd);
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ initializeManager(); });
    NSURL *url = urlFromController(self);
    NSTimeInterval lastTrigger = [AntForestManager sharedInstance].lastSilentTaskTransitTimestamp;
    BOOL isRecentSilent = (lastTrigger > 0 && [[NSDate date] timeIntervalSince1970] - lastTrigger < 10.0);
    if (isRecentSilent && isSilentTransitTaskURL(url)) {
        if ([self respondsToSelector:@selector(view)]) {
            UIView *v = [self view];
            v.alpha = 0.001;
            v.hidden = YES;
        }
    }
}

static void portViewDidAppear(id self, SEL _cmd, BOOL animated) {
    originalViewDidAppear(self, _cmd, animated);
    [[AFStepSimulator shared] installAvailableHooks];
    NSURL *url = urlFromController(self);
    
    // 静默外链任务（如淘宝签到星链唤端中间页）：在真实端内容器全透明静默加载，并在完成鉴权归因后自动无感关闭
    NSTimeInterval lastTrigger = [AntForestManager sharedInstance].lastSilentTaskTransitTimestamp;
    BOOL isRecentSilent = (lastTrigger > 0 && [[NSDate date] timeIntervalSince1970] - lastTrigger < 10.0);
    if (isRecentSilent && isSilentTransitTaskURL(url)) {
        if ([self respondsToSelector:@selector(view)]) {
            UIView *v = [self view];
            v.alpha = 0.001;
            v.hidden = YES;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if ([self respondsToSelector:@selector(navigationController)] && [self navigationController]) {
                [[self navigationController] popViewControllerAnimated:NO];
            } else if ([self respondsToSelector:@selector(dismissViewControllerAnimated:completion:)]) {
                [self dismissViewControllerAnimated:NO completion:nil];
            }
        });
        return;
    }

    AntForestManager *manager = [AntForestManager sharedInstance];
#if ENABLE_PROBE_LOGS
    @try {
        NSMutableArray *meta = [NSMutableArray array];
        for (NSString *sel in @[@"appId", @"appID", @"currentAppId", @"appName", @"title", @"defaultTitle"]) {
            SEL s = NSSelectorFromString(sel);
            if ([self respondsToSelector:s]) {
                id val = ((id (*)(id, SEL))objc_msgSend)(self, s);
                if (val) [meta addObject:[NSString stringWithFormat:@"%@=%@", sel, val]];
            }
        }
        BOOL rainHit = isEnergyRain(url, self);
        id wv = [self respondsToSelector:@selector(webView)] ? ((id (*)(id, SEL))objc_msgSend)(self, @selector(webView)) : findWebViewInController(self);
        NSString *vcLog = [NSString stringWithFormat:@"[VC-APPEAR] cls=%@ isRain=%d autoRain=%d wv=%@ url=%@ meta={%@}",
                           NSStringFromClass([self class]), rainHit, manager.enableAutoRain,
                           wv ? NSStringFromClass([wv class]) : @"nil",
                           url.absoluteString ?: @"nil",
                           [meta componentsJoinedByString:@", "]];
        [manager recordProbeLog:vcLog];
        [manager recordStage:[NSString stringWithFormat:@"🌧 探针·页面出现(%@) isRain=%d", NSStringFromClass([self class]), rainHit]];
        if (wv && !rainHit) {
            SEL evalSel = NSSelectorFromString(@"evaluateJavaScript:completionHandler:");
            if ([wv respondsToSelector:evalSel]) {
                static const void *afJsRpcProbeKey = &afJsRpcProbeKey;
                if (!objc_getAssociatedObject(wv, afJsRpcProbeKey)) {
                    objc_setAssociatedObject(wv, afJsRpcProbeKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    NSString *hookJs = @"(()=>{"
                        "if(window.__afRpcHooked)return 'already';"
                        "const install=()=>{"
                            "if(!window.AlipayJSBridge||typeof AlipayJSBridge.call!=='function'||AlipayJSBridge.call.__afH)return false;"
                            "window.__afRpcReqs=window.__afRpcReqs||[];"
                            "const orig=AlipayJSBridge.call;"
                            "const wrapped=function(name,data,cb){"
                                "try{"
                                    "const n=String(name||'');"
                                    "if(n==='rpc'||n==='mtop'||n==='sendMtop'||n==='startApp'){"
                                        "const op=(data&&(data.operationType||data.api||data.appId))||'';"
                                        "const s=JSON.stringify({api:n,op:op,req:data&&data.requestData?data.requestData:data});"
                                        "window.__afRpcReqs.push(s.slice(0,1200));"
                                        "if(window.__afRpcReqs.length>40)window.__afRpcReqs.shift();"
                                    "}"
                                "}catch(_){}"
                                "return orig.apply(this,arguments);"
                            "};"
                            "wrapped.__afH=1;AlipayJSBridge.call=wrapped;window.__afRpcHooked=1;return true;"
                        "};"
                        "if(!install()){const t=setInterval(()=>{if(install())clearInterval(t);},300);setTimeout(()=>clearInterval(t),15000);}"
                        "return 'ok';"
                    "})()";
                    ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(wv, evalSel, hookJs, nil);
                    __weak id weakWV = wv;
                    [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
                        id strongWV = weakWV;
                        if (!strongWV) { [timer invalidate]; return; }
                        NSString *flushJs = @"(()=>{if(!window.__afRpcReqs||!window.__afRpcReqs.length)return '';const a=window.__afRpcReqs.splice(0,20);return JSON.stringify(a);})()";
                        ((void (*)(id, SEL, NSString *, void (^)(id, NSError *)))objc_msgSend)(strongWV, evalSel, flushJs, ^(id res, NSError *err) {
                            if (![res isKindOfClass:NSString.class] || ![(NSString *)res length]) return;
                            NSData *d = [(NSString *)res dataUsingEncoding:NSUTF8StringEncoding];
                            NSArray *arr = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
                            if (![arr isKindOfClass:NSArray.class]) return;
                            for (NSString *item in arr) {
                                if (![item isKindOfClass:NSString.class]) continue;
                                if ([item containsString:@"remoteLog"] || [item containsString:@"spm"] || [item containsString:@"h5Performance"]) continue;
                                [manager recordProbeLog:[NSString stringWithFormat:@"[JS-RPC] %@", item]];
                                [manager recordStage:[NSString stringWithFormat:@"🎯 探针·JS真实RPC：\n%@", item.length > 600 ? [item substringToIndex:600] : item]];
                            }
                        });
                    }];
                }
            }
        }
    } @catch (NSException *e) {}
#endif
    
    // 第一优先级：能量雨快速判定并彻底返回，绝不执行任何森林首页、巡护、寻宝逻辑
    if (isEnergyRain(url, self)) {
        if (manager.enableGlobalAutomation && manager.enableAutoRain) { // v6.5.64: 总闸门禁

            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(800 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                installEnergyRainCollector(self);
            });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2500 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                installEnergyRainCollector(self);
            });
        }
        addLogButton(self, NO);
        return;
    }

    // 1v1能量挑战 / PK挑战赛子页面隔离保护：绝不绑定或污染森林首页/任务 Bridge，直接返回
    if (isPkOrChallengeURL(url)) {
        manager.lastPkInteractionTime = [[NSDate date] timeIntervalSince1970];
        addLogButton(self, NO);
        return;
    }

    BOOL earnEnergy = isEarnEnergyURL(url);
    BOOL forestHome = isForestHomeURL(url) && !earnEnergy;
    BOOL isSelfHome = isSelfForestHomeURL(url) && !earnEnergy;
    id pageBridge = isSelfHome ? forestBridgeFromController(self) : nil;
    if (pageBridge && manager.jsBridge != pageBridge) {
        manager.jsBridge = pageBridge;
        [manager recordStage:@"诊断 · 已绑定森林首页 H5 Bridge"];
    }
    if (isSelfHome) {
        currentForestHomeController = self;
        [manager recordStage:[NSString stringWithFormat:@"诊断 · 森林首页出现：桥接=%d", manager.jsBridge != nil]];
        // v6.4.4: 小鸡睡觉首页触发——移出 finishForestHomeStart 的收能量开关门槛，
        //   改为"只要进入本人森林首页就尝试一次"。v6.5.0 移除测试诊断日志，触发逻辑不变。
        // v6.4.9: 回退真值判据到极简模式；全局总开关/任务总闸门禁已在 afTryChickenSleep61WithRaw 内部统一接管。
        //   此处不能调用后面的静态开关函数(定义靠后会编译错)，改读同一个 defaults key。
        BOOL sleepOn644 = [[NSUserDefaults standardUserDefaults] boolForKey:@"afEnableChickenSleep61"];
        if (sleepOn644) {
            id bridge644 = manager.jsBridge ?: pageBridge;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [manager afTryChickenSleep61WithRaw:nil bridge:bridge644];
            });
        }
    }
    BOOL revealLeaf = isSelfHome && shouldRevealLeafOnNextForestAppearance;
    if (revealLeaf) shouldRevealLeafOnNextForestAppearance = NO;
    // v6.5.50: 门槛补上 enableDailyTasks，任务总闸单独开时也能走首页就绪链（领奖励探针/真爱树/诊断），消除语义不一致。
    // v6.5.53: 门槛补上全局总开关 enableGlobalAutomation——总开关关闭时不启动首页就绪链，
    //   因此不会触发领奖励静默探针/发包/日志。门禁加在触发条件处（而非 startForestHomeWhenBridgeReady 内部），
    //   ForestHomeStartKey 根本不会被设置，零残留、不锁死首页跳转；总开关重开后下次进首页自动恢复。
    if (isSelfHome && manager.enableGlobalAutomation && (manager.enableWaterOnLaunch || manager.enableAutoCollect || manager.enableDailyTasks)) {
        startForestHomeWhenBridgeReady(self);
    }
    // v6.5.97: 对齐太子野 3.3.4-34「进入森林立即补漏」——错峰 4.5s（晚于首页就绪链 3.5s 扫描），
    //   内部已有 120 分钟间隔防抖 + isScanRunning/sSerialRoutineRunning 门禁，不与现有扫描/串行链冲突。
    if (isSelfHome) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [manager afTryEnterForestGapFill697];
        });
    } else if (forestHome && !isSelfHome) {
        // 在好友森林页面：严禁运行首页动物收集脉冲，自动扫描并关闭“河姆渡福猪”等动物引导弹窗
        NSArray<NSNumber *> *delays = @[@200, @600, @1200, @2000, @3200];
        for (NSNumber *d in delays) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)([d integerValue] * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                dismissFriendAnimalPopup(self);
            });
        }
    }
    if (isPatrolURL(url, self) && manager.enableAutoPatrolNew) {
        manager.monopolyDrawerOpened = NO;
        id bridge = rewardBridgeFromController(self) ?: forestBridgeFromController(self);
        if (bridge && [bridge respondsToSelector:@selector(_doFlushMessageQueue:url:)]) {
            manager.monopolyBridge = bridge;
            manager.monopolyH5Url = url.absoluteString;
            [manager recordStage:@"新版保护地：进入保护地界面，已绑定 Bridge"];
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(300 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
            if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中由链按顺序派发，页面旁路让位（bridge 绑定已在上方完成）
            [manager queryMonopolyTaskListWithForce:YES];
            if (!manager.monopolyDrawerOpened) {
                [manager openMonopolyTaskPanelOnWebView];
            }
        });
        NSArray<NSNumber *> *delays = @[@800, @1500, @2500, @4000, @6000];
        for (NSNumber *d in delays) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)([d integerValue] * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                NSURL *cur = urlFromController(self);
                if (isPatrolURL(cur, self)) {
                    if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位，避免轮询里反复拉起保护地
                    id b = rewardBridgeFromController(self) ?: forestBridgeFromController(self);
                    if (b && [b respondsToSelector:@selector(_doFlushMessageQueue:url:)]) {
                        if (manager.monopolyBridge != b) {
                            manager.monopolyBridge = b;
                            manager.monopolyH5Url = cur.absoluteString ?: url.absoluteString;
                            [manager recordStage:@"新版保护地：轮询中成功就绪并绑定 Bridge"];
                        }
                    }
                    [manager queryMonopolyTaskListWithForce:YES];
                    if (!manager.monopolyDrawerOpened) {
                        [manager openMonopolyTaskPanelOnWebView];
                    }
                    installPatrolAutoPilot(self);
                }
            });
        }
    }
    if (earnEnergy && manager.enableAutoEarn) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            installEarnEnergyCollector(self);
        });
    }
    if (isLotteryURL(url) && manager.enableAutoRewardTasks) {
        id bridge = rewardBridgeFromController(self) ?: forestBridgeFromController(self);
        if (bridge && [bridge respondsToSelector:@selector(_doFlushMessageQueue:url:)]) {
            manager.lotteryBridge = bridge;
            manager.lotteryH5Url = url.absoluteString;
        }
        NSLog(@"[AntForestPort] 🎰 进入森林寻宝，已就绪 Bridge: %@", bridge);
        [manager recordStage:@"森林寻宝：进入寻宝界面，已就绪 Bridge，开始拉取寻宝任务与抽奖机会..."];
        NSArray<NSNumber *> *delays = @[@400, @1200, @2500];
        for (NSNumber *d in delays) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)([d integerValue] * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                NSURL *cur = urlFromController(self);
                if (isLotteryURL(cur) && ![manager afIsSerialRouteRunning6932]) { // v6.9.32: 串行链运行中让位
                    id b = rewardBridgeFromController(self) ?: forestBridgeFromController(self);
                    if (b && [b respondsToSelector:@selector(_doFlushMessageQueue:url:)]) {
                        manager.lotteryBridge = b;
                        manager.lotteryH5Url = cur.absoluteString;
                    }
                    [manager queryLotteryTaskListWithForce:YES];
                }
            });
        }
    }
    if (isRewardTaskURL(url) && manager.enableGlobalAutomation && manager.enableAutoRewardTasks) {
        id bridge = rewardBridgeFromController(self) ?: forestBridgeFromController(self);
        if (bridge && [bridge respondsToSelector:@selector(_doFlushMessageQueue:url:)]) {
            manager.rewardTaskBridge = bridge;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(400 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
            if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
            [manager queryVitalityTaskListWithForce:YES];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1200 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
            if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
            [manager queryVitalityTaskListWithForce:YES];
        });
    }
    if (isOceanURL(url)) {
        id bridge = rewardBridgeFromController(self) ?: forestBridgeFromController(self);
        if (bridge && [bridge respondsToSelector:@selector(_doFlushMessageQueue:url:)]) {
            manager.oceanBridge = bridge;
            manager.oceanH5Url = url.absoluteString;
        }
        if (manager.enableAutoOceanTasks) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(600 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
                [manager queryOceanTaskListWithForce:YES];
            });
        }
        if (manager.enableCleanOcean) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(800 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
                [manager cleanMyOceanThoroughly];
                [manager queryOceanFriendList];
            });
        }
    }
    if (isAIFishURL(url)) {
        id bridge = rewardBridgeFromController(self) ?: forestBridgeFromController(self);
        if (bridge && [bridge respondsToSelector:@selector(_doFlushMessageQueue:url:)]) {
            manager.aiFishBridge = bridge;
            manager.aiFishH5Url = url.absoluteString;
        }
        if (manager.enableAutoAIFish) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(600 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
                [manager queryAIFishTaskListWithForce:YES];
            });
        }
    }
    if (isDodoURL(url)) {
        id bridge = rewardBridgeFromController(self) ?: forestBridgeFromController(self);
        if (bridge && [bridge respondsToSelector:@selector(_doFlushMessageQueue:url:)]) {
            manager.dodoBridge = bridge;
            manager.dodoH5Url = url.absoluteString;
        }
        if (manager.enableAutoDodoTasks) {
            static NSTimeInterval sLastDodoEntryLogAt = 0;
            NSTimeInterval nowDodoEntry = [[NSDate date] timeIntervalSince1970];
            if (nowDodoEntry - sLastDodoEntryLogAt >= 15.0) {
                sLastDodoEntryLogAt = nowDodoEntry;
                [manager recordStage:@"神奇物种：进入神奇物种，已就绪 Bridge，开始拉取与调度物种任务..."];
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(800 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
                [manager queryDodoTaskListWithForce:YES];
            });
        }
    }
    // v6.5.3: 无纸化阅读——进页面时用页面 webview 抓登录态(Cookie/localStorage/authCode并缓存)，
    //   之后首页后台循环用缓存登录态直接上报，不必再进页面。以 ![self];
    if (isBookReadURL(url)) {
        id brWV = findWebViewInController(self);
        if (!brWV && [self respondsToSelector:@selector(webView)]) {
            brWV = ((id (*)(id, SEL))objc_msgSend)(self, @selector(webView));
        }
        if (brWV && [[AFBookRead shared] enabled] && manager.enableGlobalAutomation && manager.enableDailyTasks) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [AFBookRead watchReaderPage:brWV];
            });
        }
    }
    if (isGoldenBeanURL(url)) {
        id bridge = rewardBridgeFromController(self) ?: forestBridgeFromController(self);
        if (bridge && [bridge respondsToSelector:@selector(_doFlushMessageQueue:url:)]) {
            manager.goldenBeanBridge = bridge;
            manager.goldenBeanH5Url = url.absoluteString;
        }
        if (manager.enableAutoGoldenBean) {
            static NSTimeInterval sLastGbEntryLogAt = 0;
            NSTimeInterval nowGbEntry = [[NSDate date] timeIntervalSince1970];
            if (nowGbEntry - sLastGbEntryLogAt >= 15.0) {
                sLastGbEntryLogAt = nowGbEntry;
                [manager recordStage:@"金豆夺宝：进入金豆夺宝，已就绪 Bridge，开始自动攒豆与挖矿..."];
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(800 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
                [manager runGoldenBeanAutomationWithForce:YES];
            });
        }
    }
    if (isFarmURL(url)) {
        id bridge = rewardBridgeFromController(self) ?: forestBridgeFromController(self);
        if (bridge && [bridge respondsToSelector:@selector(_doFlushMessageQueue:url:)]) {
            manager.farmBridge = bridge;
            manager.farmH5Url = url.absoluteString;
        }
        if (manager.enableAutoFarmTasks) {
            NSLog(@"[AntForestPort] 🌾 进入芭芭农场，已就绪 Bridge: %@", bridge);
            [manager recordStage:@"芭芭农场：进入农场，已就绪 Bridge，开始监听与调度任务/肥料..."];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(800 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
                [manager queryFarmTaskListWithForce:YES];
                [manager openFarmTaskPanelOnWebView];
                [manager claimAllVisibleFarmRewardsOnWebView];
            });
        }
        if (manager.enableAutoGoldenBean) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2500 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
                [manager runGoldenBeanAutomationWithForce:NO];
            });
        }
    }
    if ([AntForestManager isManorURL:url] && manager.enableAutoManor) {
        id bridge = rewardBridgeFromController(self) ?: forestBridgeFromController(self);
        if (bridge && [bridge respondsToSelector:@selector(_doFlushMessageQueue:url:)]) {
            if (manager.manorBridge != bridge) {
                manager.manorBridge = bridge;
                manager.manorH5Url = url.absoluteString;
                [manager recordStage:@"蚂蚁庄园：进入庄园，已就绪 Bridge，开始自动体检与任务调度..."];
            }
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(500 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
            if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
            [manager checkAndRunManorAutomations];
        });
    }
    addLogButton(self, revealLeaf);
}

static BOOL isNoiseProbeLog(NSString *log) {
    if (!log) return YES;
    if ([log containsString:@"deliverByPageId"] ||
        [log containsString:@"ANTFOREST_GAME_CENTER_FLOW"] ||
        [log containsString:@"offlineResources"] ||
        [log containsString:@"manifest.json"] ||
        [log containsString:@"runtime."] ||
        [log containsString:@"all_vendor."] ||
        [log containsString:@"galacean_downgrade"] ||
        [log containsString:@"signInWarmCopyConfig"] ||
        [log containsString:@"swiper.min"] ||
        [log containsString:@"dataPrefetch"] ||
        [log containsString:@"contactsDicArray"] ||
        [log containsString:@"recentApps"] ||
        [log containsString:@"systemMemoryLevel"] ||
        [log containsString:@"screenReaderEnabled"] ||
        [log containsString:@"SHOULDUSENEWTOUCHEVENT"] ||
        [log containsString:@"\"safeArea\""] ||
        [log containsString:@"queryFriendHomePage"] ||
        [log containsString:@"setAPDataStorage"] ||
        [log containsString:@"getAPDataStorage"] ||
        [log containsString:@"batchQuerySendTreeItems"] ||
        [log containsString:@"querySendTreeFriendList"]) {
        return YES;
    }
    return NO;
}

static inline BOOL isRelevantPluginURL(NSString *urlStr) {
    if (!urlStr.length) return NO;
    NSString *u = [urlStr lowercaseString];
    return [u containsString:@"forest"] || [u containsString:@"orchard"] || [u containsString:@"farm"] ||
           [u containsString:@"ocean"] || [u containsString:@"aifish"] || [u containsString:@"patrol"] ||
           [u containsString:@"monopoly"] || [u containsString:@"lottery"] || [u containsString:@"draw"] ||
           [u containsString:@"vitality"] || [u containsString:@"antisle"] || [u containsString:@"hsdwy"] ||
           [u containsString:@"manor"] || [u containsString:@"antfarm"] || [u containsString:@"66666674"] || [u containsString:@"2017090512380701"] ||
           [u containsString:@"180020010001247580"] ||
           [u containsString:@"180020010001263018"] || [u containsString:@"180020010001279274"] ||
           [u containsString:@"180020010001290531"] || [u containsString:@"180020010001293606"] ||
           [u containsString:@"2060090000398301"] ||
           [u containsString:@"2021003115672468"];
}

#ifndef ENABLE_PROBE_LOGS
#define ENABLE_PROBE_LOGS 0
#endif
#define AFProbeLog(...) do { if (ENABLE_PROBE_LOGS) NSLog(__VA_ARGS__); } while(0)

static const void *PortRPCOriginalIMPKey = &PortRPCOriginalIMPKey;
static id portCallRPC(id self, SEL _cmd, id rpcConfig, id completeBlock) {
    @try {
        NSString *str = nil;
        if ([rpcConfig isKindOfClass:NSString.class]) str = rpcConfig;
        else if ([NSJSONSerialization isValidJSONObject:rpcConfig]) {
            NSData *d = [NSJSONSerialization dataWithJSONObject:rpcConfig options:0 error:nil];
            if (d) str = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
        }
        if (!str) str = [rpcConfig description];
        
        NSString *opType = nil;
        id reqDataObj = nil;
        if ([rpcConfig isKindOfClass:NSDictionary.class]) {
            opType = rpcConfig[@"operationType"];
            reqDataObj = rpcConfig[@"requestData"];
        } else {
            @try {
                id val = [rpcConfig valueForKey:@"operationType"];
                if ([val isKindOfClass:NSString.class]) opType = val;
            } @catch (NSException *e) {}
            @try {
                reqDataObj = [rpcConfig valueForKey:@"requestData"];
            } @catch (NSException *e) {}
        }
        
        NSString *reqDataStr = nil;
        if ([NSJSONSerialization isValidJSONObject:reqDataObj]) {
            NSData *d = [NSJSONSerialization dataWithJSONObject:reqDataObj options:0 error:nil];
            if (d) reqDataStr = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
        } else if (reqDataObj) {
            reqDataStr = [reqDataObj description];
        }
        
        if (opType.length && reqDataStr.length && (!str.length || [str containsString:@"<"])) {
            str = [NSString stringWithFormat:@"{\"operationType\":\"%@\",\"requestData\":%@}", opType, reqDataStr];
        }
        
#if ENABLE_PROBE_LOGS
        if (str.length && !isNoiseProbeLog(str)) {
            AFProbeLog(@"\n🔍 [PatrolProbe-RPC-REQ]\n📦 %@", str);
            [[AntForestManager sharedInstance] recordProbeLog:[NSString stringWithFormat:@"[RPC-REQ] %@", str]];
            
            NSString *preview = (reqDataStr ?: str);
            if (preview.length > 500) preview = [preview substringToIndex:500];
            [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"🎯 探针·请求方法：%@\n入参：%@", opType ?: @"-", preview]];
        }
#endif
    } @catch (NSException *e) {}
    
    IMP original = NULL;
    for (Class cls = object_getClass(self); cls && !original; cls = class_getSuperclass(cls)) {
        original = [objc_getAssociatedObject(cls, PortRPCOriginalIMPKey) pointerValue];
    }
    if (original) {
        return ((id (*)(id, SEL, id, id))original)(self, _cmd, rpcConfig, completeBlock);
    }
    return nil;
}

static BOOL hookRPCProbeMethod(Class cls) {
#if !ENABLE_PROBE_LOGS
    return NO;
#else
    SEL selector = @selector(callRPC:completeBlock:);
    unsigned int methodCount = 0;
    Method *methods = class_copyMethodList(cls, &methodCount);
    Method target = NULL;
    for (unsigned int i = 0; i < methodCount; i++) {
        if (method_getName(methods[i]) == selector) { target = methods[i]; break; }
    }
    if (!target || method_getImplementation(target) == (IMP)portCallRPC) {
        if (methods) free(methods);
        return NO;
    }
    IMP original = method_getImplementation(target);
    objc_setAssociatedObject(cls, PortRPCOriginalIMPKey, [NSValue valueWithPointer:original], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    method_setImplementation(target, (IMP)portCallRPC);
    if (methods) free(methods);
    return YES;
#endif
}

static NSString *gLastRpcOperationType = nil;
static void (*originalDoFlushMessageQueue)(id, SEL, id, id);

// 每个桥接类各自保存原实现：同时接管多个类（PSDJsBridge、RVKJsBridge 以及自动识别到的类）时互不覆盖
static NSMutableDictionary<NSString *, NSValue *> *sPortOriginalIMPs = nil;

static void portStoreOriginal(NSString *key, IMP imp) {
    if (!key || !imp) return;
    if (!sPortOriginalIMPs) sPortOriginalIMPs = [NSMutableDictionary dictionary];
    if (!sPortOriginalIMPs[key]) sPortOriginalIMPs[key] = [NSValue valueWithPointer:imp];
}

// 实例所属的类自己没有保存过原实现时，沿父类链向上找
static IMP afOriginalForInstance(id instance, NSString *suffix) {
    Class cls = instance ? object_getClass(instance) : Nil;
    while (cls) {
        IMP imp = [sPortOriginalIMPs[[NSStringFromClass(cls) stringByAppendingString:suffix]] pointerValue];
        if (imp) return imp;
        cls = class_getSuperclass(cls);
    }
    return NULL;
}

static void afCallOriginalFlush(id self, SEL _cmd, id msg, id url) {
    void (*orig)(id, SEL, id, id) = (void (*)(id, SEL, id, id))afOriginalForInstance(self, @"|flush");
    if (orig) { orig(self, _cmd, msg, url); return; }
    if (originalDoFlushMessageQueue) originalDoFlushMessageQueue(self, _cmd, msg, url);
}

static id afCallOriginalTransform(id self, SEL _cmd, id value) {
    id (*orig)(id, SEL, id) = (id (*)(id, SEL, id))afOriginalForInstance(self, @"|transform");
    if (orig) return orig(self, _cmd, value);
    return originalTransformResponseData ? originalTransformResponseData(self, _cmd, value) : value;
}

static void afCallOriginalUpdate(id self, SEL _cmd, id value) {
    void (*orig)(id, SEL, id) = (void (*)(id, SEL, id))afOriginalForInstance(self, @"|ready");
    if (orig) { orig(self, _cmd, value); return; }
    if (originalUpdateBridgeReadyStatus) originalUpdateBridgeReadyStatus(self, _cmd, value);
}
static void portDoFlushMessageQueue(id self, SEL _cmd, id msg, id url) {
    @try {
        NSString *urlStr = [url isKindOfClass:NSString.class] ? url : ([url respondsToSelector:@selector(absoluteString)] ? [url absoluteString] : @"");
        NSString *msgStr = nil;
        if ([msg isKindOfClass:NSString.class]) {
            msgStr = msg;
        } else if ([NSJSONSerialization isValidJSONObject:msg]) {
            NSData *d = [NSJSONSerialization dataWithJSONObject:msg options:0 error:nil];
            if (d) msgStr = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
        }
        if (!msgStr) msgStr = [msg description];
        
        if (msgStr.length) {
            [[AntForestManager sharedInstance] learnLoveTreeRpcFromRequest:msgStr];
            static NSRegularExpression *opRegex = nil;
            static dispatch_once_t onceToken;
            dispatch_once(&onceToken, ^{
                opRegex = [NSRegularExpression regularExpressionWithPattern:@"\"operationType\"\\s*:\\s*\"([^\"]+)\"" options:0 error:nil];
            });
            NSTextCheckingResult *match = [opRegex firstMatchInString:msgStr options:0 range:NSMakeRange(0, msgStr.length)];
            if (match && match.numberOfRanges > 1) {
                NSString *extractedOp = [msgStr substringWithRange:[match rangeAtIndex:1]];
                if (extractedOp.length) {
                    gLastRpcOperationType = [extractedOp copy];
                    [AntForestManager sharedInstance].lastRpcOperationType = [extractedOp copy];
                    if (isStrictPkOperationName(extractedOp)) {
                        [AntForestManager sharedInstance].lastPkInteractionTime = [[NSDate date] timeIntervalSince1970];
                    }
                }
            }
            
            if (sRPCCaptureEnabled && [msgStr containsString:@"handlerName\":\"rpc\""]) {
                afCaptureAdd(@"发", gLastRpcOperationType, afCapturePayload(msgStr));
            }

            // 神奇海洋：精准捕获正在清理的海域目标用户ID（好友海域 vs 个人海域）
            if ([msgStr containsString:@"cleanFriendOcean"] || [msgStr containsString:@"cleanedUserId"]) {
                static NSRegularExpression *userRegex = nil;
                static dispatch_once_t uToken;
                dispatch_once(&uToken, ^{
                    userRegex = [NSRegularExpression regularExpressionWithPattern:@"\"(?:cleanedUserId|userId)\"\\s*:\\s*\"([^\"]+)\"" options:0 error:nil];
                });
                NSTextCheckingResult *uMatch = [userRegex firstMatchInString:msgStr options:0 range:NSMakeRange(0, msgStr.length)];
                NSString *u = (uMatch && uMatch.numberOfRanges > 1) ? [msgStr substringWithRange:[uMatch rangeAtIndex:1]] : nil;
                if (!u.length || [u isEqualToString:[AntForestManager sharedInstance].myUserId]) {
                    static NSRegularExpression *urlUserRegex = nil;
                    static dispatch_once_t urlUToken;
                    dispatch_once(&urlUToken, ^{
                        urlUserRegex = [NSRegularExpression regularExpressionWithPattern:@"[?&]userId=([^&#]+)" options:0 error:nil];
                    });
                    NSTextCheckingResult *urlMatch = [urlUserRegex firstMatchInString:urlStr options:0 range:NSMakeRange(0, urlStr.length)];
                    if (urlMatch && urlMatch.numberOfRanges > 1) {
                        NSString *urlUid = [urlStr substringWithRange:[urlMatch rangeAtIndex:1]];
                        if (urlUid.length && ![urlUid isEqualToString:[AntForestManager sharedInstance].myUserId]) {
                            u = urlUid;
                        }
                    }
                }
                if (u.length) {
                    [AntForestManager sharedInstance].lastCleanedOceanUserId = u;
                }
            } else if ([msgStr containsString:@"cleanOcean"]) {
                NSString *u = nil;
                if ([urlStr containsString:@"userId="]) {
                    static NSRegularExpression *urlUserRegex = nil;
                    static dispatch_once_t urlUToken;
                    dispatch_once(&urlUToken, ^{
                        urlUserRegex = [NSRegularExpression regularExpressionWithPattern:@"[?&]userId=([^&#]+)" options:0 error:nil];
                    });
                    NSTextCheckingResult *urlMatch = [urlUserRegex firstMatchInString:urlStr options:0 range:NSMakeRange(0, urlStr.length)];
                    if (urlMatch && urlMatch.numberOfRanges > 1) {
                        NSString *urlUid = [urlStr substringWithRange:[urlMatch rangeAtIndex:1]];
                        if (urlUid.length && ![urlUid isEqualToString:[AntForestManager sharedInstance].myUserId]) {
                            u = urlUid;
                        }
                    }
                }
                if (u.length) {
                    [AntForestManager sharedInstance].lastCleanedOceanUserId = u;
                } else {
                    [AntForestManager sharedInstance].lastCleanedOceanUserId = [AntForestManager sharedInstance].myUserId;
                }
            }
        }
        
#if ENABLE_PROBE_LOGS
        if (msgStr.length && !isNoiseProbeLog(msgStr)) {
            AFProbeLog(@"\n🔍 [PatrolProbe-REQ]\n📍 URL: %@\n📦 Request: %@\n", urlStr, msgStr);
            [[AntForestManager sharedInstance] recordProbeLog:[NSString stringWithFormat:@"[REQ] URL: %@\nData: %@", urlStr, msgStr]];
            
            NSString *preview = msgStr.length > 500 ? [msgStr substringToIndex:500] : msgStr;
            [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"🎯 探针·JSBridge调用：\n%@", preview]];
        }
#endif
    } @catch (NSException *e) {}
    
    afCallOriginalFlush(self, _cmd, msg, url);
}

#if ENABLE_PROBE_LOGS
static void (*originalCallJsApiFull)(id, SEL, id, id, id, unsigned long long, BOOL, id);
static void (*originalCallJsApiShort)(id, SEL, id, id, id, id);
static void (*originalFlushMsgWithUrl)(id, SEL, id, id);
static void (*originalDispatchMessage)(id, SEL, id);
static BOOL (*originalDispatchFastMode)(id, SEL, id, id);
static id (*originalDTRpcExecuteOp)(id, SEL, id);

static NSString *probeJsonString(id obj, NSUInteger maxLen) {
    if (!obj) return @"";
    NSString *s = nil;
    @try {
        if ([obj isKindOfClass:NSString.class]) {
            s = obj;
        } else if ([NSJSONSerialization isValidJSONObject:obj]) {
            NSData *d = [NSJSONSerialization dataWithJSONObject:obj options:0 error:nil];
            if (d) s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
        }
        if (!s) s = [obj description] ?: @"";
    } @catch (NSException *e) {
        s = @"";
    }
    if (maxLen > 0 && s.length > maxLen) {
        return [NSString stringWithFormat:@"%@...<len=%lu>", [s substringToIndex:maxLen], (unsigned long)s.length];
    }
    return s;
}

static void logProbeJsApiCall(id apiName, id url, id data) {
    @try {
        NSString *api = [apiName isKindOfClass:NSString.class] ? apiName : [apiName description];
        if (!api.length) return;
        NSString *lower = api.lowercaseString;
        BOOL interesting = [lower isEqualToString:@"rpc"] ||
                           [lower containsString:@"mtop"] ||
                           [lower isEqualToString:@"startapp"] ||
                           [lower isEqualToString:@"pushwindow"] ||
                           [lower containsString:@"task"] ||
                           [lower containsString:@"exchange"] ||
                           [lower containsString:@"oasis"] ||
                           [lower containsString:@"forest"];
        if (!interesting) return;
        NSString *dataStr = probeJsonString(data, 1200);
        if (dataStr.length && isNoiseProbeLog(dataStr)) return;
        NSString *urlStr = [url isKindOfClass:NSString.class] ? url : ([url respondsToSelector:@selector(absoluteString)] ? [url absoluteString] : @"");
        [[AntForestManager sharedInstance] recordProbeLog:[NSString stringWithFormat:@"[JSAPI:%@] url=%@ data=%@", api, urlStr ?: @"", dataStr]];
        [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"🎯 探针·H5真实请求[%@]：\n%@", api, dataStr]];
    } @catch (NSException *e) {}
}

static void portCallJsApiFull(id self, SEL _cmd, id apiName, id url, id data, unsigned long long callFrom, BOOL disableCheck, id cb) {
    logProbeJsApiCall(apiName, url, data);
    if (originalCallJsApiFull) {
        originalCallJsApiFull(self, _cmd, apiName, url, data, callFrom, disableCheck, cb);
    }
}

static void portCallJsApiShort(id self, SEL _cmd, id apiName, id url, id data, id cb) {
    logProbeJsApiCall(apiName, url, data);
    if (originalCallJsApiShort) {
        originalCallJsApiShort(self, _cmd, apiName, url, data, cb);
    }
}

static void portFlushMsgWithUrl(id self, SEL _cmd, id msg, id url) {
    @try {
        NSString *s = probeJsonString(msg, 1200);
        if (s.length && ([s containsString:@"operationType"] || [s containsString:@"startApp"] || [s containsString:@"mtop"]) && !isNoiseProbeLog(s)) {
            [[AntForestManager sharedInstance] recordProbeLog:[NSString stringWithFormat:@"[FLUSH-MSG] %@", s]];
            [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"🎯 探针·H5消息请求：\n%@", s]];
        }
    } @catch (NSException *e) {}
    if (originalFlushMsgWithUrl) {
        originalFlushMsgWithUrl(self, _cmd, msg, url);
    }
}

static void portDispatchMessage(id self, SEL _cmd, id msg) {
    @try {
        NSString *s = probeJsonString(msg, 1200);
        if (s.length && ([s containsString:@"operationType"] || [s containsString:@"startApp"] || [s containsString:@"mtop"]) && !isNoiseProbeLog(s)) {
            [[AntForestManager sharedInstance] recordProbeLog:[NSString stringWithFormat:@"[DISPATCH] %@", s]];
            [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"🎯 探针·Dispatch请求：\n%@", s]];
        }
    } @catch (NSException *e) {}
    if (originalDispatchMessage) {
        originalDispatchMessage(self, _cmd, msg);
    }
}

static BOOL portDispatchFastMode(id self, SEL _cmd, id event, id cb) {
    @try {
        NSString *s = probeJsonString(event, 1200);
        if (s.length && ([s containsString:@"operationType"] || [s containsString:@"rpc"] || [s containsString:@"startApp"]) && !isNoiseProbeLog(s)) {
            [[AntForestManager sharedInstance] recordProbeLog:[NSString stringWithFormat:@"[FAST] %@", s]];
            [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"🎯 探针·Fast请求：\n%@", s]];
        }
    } @catch (NSException *e) {}
    return originalDispatchFastMode ? originalDispatchFastMode(self, _cmd, event, cb) : NO;
}

static id portDTRpcExecuteOp(id self, SEL _cmd, id op) {
    @try {
        id method = nil;
        id params = nil;
        @try { method = [op valueForKey:@"method"]; } @catch (NSException *e) {}
        @try { params = [op valueForKey:@"params"]; } @catch (NSException *e) {}
        NSString *opType = nil;
        if (method) {
            @try { opType = [method valueForKey:@"operationType"]; } @catch (NSException *e) {}
        }
        if (!opType.length) {
            @try { opType = [op valueForKey:@"operationType"]; } @catch (NSException *e) {}
        }
        if ([opType isKindOfClass:NSString.class] && opType.length && !isNoiseProbeLog(opType)) {
            NSString *lower = opType.lowercaseString;
            BOOL isForestRelated = [lower containsString:@"forest"] ||
                                   [lower containsString:@"antiep"] ||
                                   [lower containsString:@"ocean"] ||
                                   [lower containsString:@"oasis"] ||
                                   [lower containsString:@"lvzhou"] ||
                                   [lower containsString:@"draw"] ||
                                   [lower containsString:@"lottery"] ||
                                   [lower containsString:@"vitality"] ||
                                   [lower containsString:@"exchange"] ||
                                   [lower containsString:@"task"] ||
                                   [lower containsString:@"dodo"] ||
                                   [lower containsString:@"monopoly"] ||
                                   [lower containsString:@"green"] ||
                                   [lower containsString:@"farm"] ||
                                   [lower containsString:@"orchard"] ||
                                   [lower containsString:@"manor"] ||
                                   [lower containsString:@"park"];
            if (isForestRelated) {
                NSString *pStr = probeJsonString(params, 1200);
                [[AntForestManager sharedInstance] recordProbeLog:[NSString stringWithFormat:@"[DTRPC-REQ] op=%@ params=%@", opType, pStr]];
                [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"🎯 探针·底层RPC请求：%@\n入参：%@", opType, pStr]];
            }
        }
    } @catch (NSException *e) {}
    return originalDTRpcExecuteOp ? originalDTRpcExecuteOp(self, _cmd, op) : nil;
}
#endif

static id portTransformResponseData(id self, SEL _cmd, id value) {
    if (sRPCCaptureEnabled) afCaptureResponse(value);
    id controller = forestControllerForBridge(self);
    AntForestManager *manager = [AntForestManager sharedInstance];
    NSURL *ctrlUrl = [controller respondsToSelector:@selector(url)] ? [controller url] : nil;
    if (!ctrlUrl) {
        NSString *bridgeUrlStr = [manager effectiveUrlForBridge:self];
        if (bridgeUrlStr.length) ctrlUrl = [NSURL URLWithString:bridgeUrlStr];
    }
#if ENABLE_PROBE_LOGS
    @try {
        NSString *resStr = nil;
        if ([NSJSONSerialization isValidJSONObject:value]) {
            NSData *d = [NSJSONSerialization dataWithJSONObject:value options:0 error:nil];
            if (d) resStr = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
        }
        if (!resStr) resStr = [value description];
        
        if (resStr.length && !isNoiseProbeLog(resStr)) {
            BOOL dbgRain = isEnergyRain(ctrlUrl, controller);
            NSString *compactRes = resStr.length > 1800 ? [NSString stringWithFormat:@"%@...<len=%lu>", [resStr substringToIndex:1800], (unsigned long)resStr.length] : resStr;
            [manager recordProbeLog:[NSString stringWithFormat:@"[RES] ctrl=%@ isRain=%d url=%@ data=%@",
                                     controller ? NSStringFromClass([controller class]) : @"nil",
                                     dbgRain,
                                     ctrlUrl.absoluteString ?: @"nil",
                                     compactRes]];
            
            NSString *preview = resStr.length > 500 ? [resStr substringToIndex:500] : resStr;
            [manager recordStage:[NSString stringWithFormat:@"🎯 探针·服务端RPC回包(isRain=%d)：\n%@", dbgRain, preview]];
            if ([value isKindOfClass:NSDictionary.class]) {
                NSDictionary *playInfo = [value[@"taskTriggerPlayInfo"] isKindOfClass:NSDictionary.class] ? value[@"taskTriggerPlayInfo"] : nil;
                NSArray *tList = [playInfo[@"taskList"] isKindOfClass:NSArray.class] ? playInfo[@"taskList"] : nil;
                if (tList.count) {
                    NSMutableArray *lines = [NSMutableArray array];
                    for (NSDictionary *t in tList) {
                        if (![t isKindOfClass:NSDictionary.class]) continue;
                        NSString *sc = t[@"sceneCode"] ?: @"-";
                        NSString *tt = t[@"taskType"] ?: @"-";
                        NSString *st = t[@"taskStatus"] ?: @"-";
                        NSString *ti = t[@"title"] ?: t[@"taskTitle"] ?: (t[@"bizInfo"] ? @"(biz)" : @"-");
                        [lines addObject:[NSString stringWithFormat:@"%@|%@|%@|%@", sc, tt, st, ti]];
                    }
                    NSString *summary = [NSString stringWithFormat:@"[LEYUAN-TASKS count=%lu] %@", (unsigned long)tList.count, [lines componentsJoinedByString:@" ; "]];
                    [manager recordProbeLog:summary];
                    [manager recordStage:[NSString stringWithFormat:@"🌴 探针·绿洲乐园任务列表(%lu项)：\n%@", (unsigned long)tList.count, [lines componentsJoinedByString:@"\n"]]];
                }
            }
        }
    } @catch (NSException *e) {}
#endif
    if (isEnergyRain(ctrlUrl, controller)) {
        return afCallOriginalTransform(self, _cmd, value);
        return value;
    }

    NSDictionary *dict = [value isKindOfClass:NSDictionary.class] ? value : nil;
    NSDictionary *resData = [dict[@"resData"] isKindOfClass:NSDictionary.class] ? dict[@"resData"] : nil;
    [manager noteLoveTreeEntryInHomeResponse:value];

    // 0. 1v1能量挑战 (pvpHome.html) / PK排位赛独立子页面绝对隔离保护：
    // 该页面初始化时会并发请求 queryPvpHomeInfo 与 com.alipay.antiep.listTask(ANTFOREST_VITALITY_TASK)，
    // 若不隔离会导致插件将 pvpHome.html 的 Bridge 误绑为 rewardTaskBridge/jsBridge 并在其上狂发森林任务 RPC，导致卡在“稍等片刻...”！
    if (ctrlUrl && isPkOrChallengeURL(ctrlUrl)) {
        manager.lastPkInteractionTime = [[NSDate date] timeIntervalSince1970];
        if (manager.rewardTaskBridge == self) {
            manager.rewardTaskBridge = manager.jsBridge;
        }
        return afCallOriginalTransform(self, _cmd, value);
        return value;
    }

    // 1. URL与Bridge上下文特征探测
    BOOL isForestByUrl = ctrlUrl && isForestHomeURL(ctrlUrl);
    BOOL isKnownForestBridge = (manager.jsBridge == self);
    BOOL isManorByUrl = ctrlUrl && [AntForestManager isManorURL:ctrlUrl];
    BOOL isGoldenBeanByUrl = ctrlUrl && isGoldenBeanURL(ctrlUrl);
    BOOL isFarmByUrl = !isGoldenBeanByUrl && ctrlUrl && isFarmURL(ctrlUrl);

    // 森林首页绝对优先保护：若是森林首页URL或已绑定的森林首页Bridge（且未发生向庄园/农场的明确跳转），100%锁定为森林，绝不被农场/庄园判定截胡！
    BOOL isForest = NO;
    if (isForestByUrl || (isKnownForestBridge && !isManorByUrl && !isFarmByUrl && !isGoldenBeanByUrl) || isForestResponse(value)) {
        if (!isManorByUrl && !isFarmByUrl && !isGoldenBeanByUrl) {
            isForest = YES;
        }
    }

    BOOL isManor = NO;
    BOOL isFarmResp = NO;

    if (isForest) {
        if (manager.manorBridge == self) manager.manorBridge = nil;
        if (manager.farmBridge == self) manager.farmBridge = nil;
        if (manager.oceanBridge == self) manager.oceanBridge = nil;
    } else if (isGoldenBeanByUrl) {
        if (manager.farmBridge == self) manager.farmBridge = nil;
        if (manager.manorBridge == self) manager.manorBridge = nil;
        if (self != manager.jsBridge && [self respondsToSelector:@selector(_doFlushMessageQueue:url:)]) {
            manager.goldenBeanBridge = self;
            manager.goldenBeanH5Url = ctrlUrl.absoluteString;
        }
    } else {
        // 仅在明确不是森林的场景下，才判定庄园与农场
        BOOL isManorByData = [AntForestManager isManorResponse:value];
        isManor = isManorByUrl || isManorByData || (manager.manorBridge == self);

        BOOL isFarmByData = (resData[@"manureFactory"] || dict[@"manureFactory"] ||
                             resData[@"signTaskInfo"] || dict[@"signTaskInfo"] ||
                             resData[@"balloonCooper"] || dict[@"balloonCooper"] ||
                             resData[@"helpFarmChannelConfig"] || dict[@"helpFarmChannelConfig"] ||
                             resData[@"subplotsActivityList"] || dict[@"subplotsActivityList"] ||
                             resData[@"indexDeliveryList"] || dict[@"indexDeliveryList"] ||
                             ((isFarmByUrl || manager.farmBridge == self) && (resData[@"taskList"] || dict[@"taskList"] || resData[@"limitedTimeChallenge"] || dict[@"limitedTimeChallenge"])));
        isFarmResp = !isManor && (isFarmByUrl || isFarmByData || (manager.farmBridge == self));

        if (isFarmResp) {
            if (manager.manorBridge == self) manager.manorBridge = nil;
        } else if (isManor) {
            if (manager.farmBridge == self) manager.farmBridge = nil;
        }
    }

    if (isForest) {
        if (ctrlUrl && isSelfForestHomeURL(ctrlUrl)) {
            if (manager.jsBridge != self) {
                manager.jsBridge = self;
                [manager recordStage:@"诊断 · 已绑定森林首页 H5 Bridge"];
            }
        }
    }
    if ([self respondsToSelector:@selector(_doFlushMessageQueue:url:)]) {
        if (isFarmResp) {
            BOOL isFirstBind = (manager.farmBridge != self);
            if (isFirstBind) {
                manager.farmBridge = self;
                [manager recordStage:@"芭芭农场 · 已绑定农场 H5 Bridge"];
                if (manager.enableAutoFarmTasks) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1000 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                        if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
                        [manager queryFarmTaskList];
                        [manager openFarmTaskPanelOnWebView];
                        [manager claimAllVisibleFarmRewardsOnWebView];
                    });
                }
                if (manager.enableAutoGoldenBean) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3000 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                        if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
                        [manager runGoldenBeanAutomationWithForce:NO];
                    });
                }
            }
            NSString *gbCbId = [NSString stringWithFormat:@"%@", dict[@"responseId"] ?: (dict[@"callbackId"] ?: @"")];
            BOOL isGbTaskListPayload = NO;
            NSArray *gbProbeArr = [resData[@"taskList"] isKindOfClass:NSArray.class] ? resData[@"taskList"] : ([dict[@"taskList"] isKindOfClass:NSArray.class] ? dict[@"taskList"] : nil);
            for (id gObj in gbProbeArr) {
                if (![gObj isKindOfClass:NSDictionary.class]) continue;
                NSDictionary *gd = (NSDictionary *)gObj;
                NSString *gSc = [gd[@"sceneCode"] isKindOfClass:NSString.class] ? gd[@"sceneCode"] : @"";
                NSString *gTid = [gd[@"taskId"] isKindOfClass:NSString.class] ? gd[@"taskId"] : ([gd[@"taskType"] isKindOfClass:NSString.class] ? gd[@"taskType"] : @"");
                if ([gSc containsString:@"GOLDEN_BEAN"] || [gSc containsString:@"GOLDENBEAN"] ||
                    [gTid hasPrefix:@"GOLDEN_BEAN"] || [gTid hasPrefix:@"GOLDENBEAN_"] ||
                    [gTid hasPrefix:@"ZHIMA_"] || [gTid hasPrefix:@"XLIGHT_MIXED_"] ||
                    [gTid isEqualToString:@"MANURE_EXCHANGE"]) {
                    isGbTaskListPayload = YES;
                    break;
                }
            }
            BOOL isGbPayload = [gbCbId hasPrefix:@"rpc_af_gb_"] ||
                               isGbTaskListPayload ||
                               resData[@"jarInfo"] != nil ||
                               resData[@"minerInfo"] != nil ||
                               resData[@"fortuneDrawInfo"] != nil ||
                               resData[@"manureExchangeInfo"] != nil ||
                               resData[@"floatingBeans"] != nil ||
                               resData[@"marketingPopupTask"] != nil ||
                               (resData[@"currentLevel"] != nil && resData[@"taskProgress"] != nil);
            if (!isGbPayload) {
                [manager handleFarmResponse:dict ?: resData];
            }
        }
        if (isManor && manager.enableAutoManor) {
            // ManorProbe-RPC-REQ: 庄园自动化由 handleManorResponse 与静默 RPC 驱动
            BOOL isFirstBind = (manager.manorBridge != self);
            if (isFirstBind) {
                manager.manorBridge = self;
                [manager recordStage:@"蚂蚁庄园 · 已绑定庄园 H5 Bridge"];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(500 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                    if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
                    [manager checkAndRunManorAutomations];
                });
            }
            [manager handleManorResponse:dict ?: resData];
            // v6.0.3 小鸡睡觉回包路由（独立开关默认关；afSleepOn61 内部再判一次）
            if (afSleepOn61()) {
                NSString *cb61 = [NSString stringWithFormat:@"%@", dict[@"callbackId"] ?: (dict[@"responseId"] ?: @"")];
                // v6.0.8 修复：op 必须用【当前回包自己的】operationType，不能用全局 gLastRpcOperationType。
                //   后者是"最后一次发包"的全局值，回包时可能已被覆盖/为空/手动进庄园没走发包 hook，
                //   导致 enterFarm 判断几乎不成立——日志实证开启小鸡睡觉一小时无任何发包记录。
                //   对齐旧版 v5.2.3：dict[@"operationType"] ?: resData[@"operationType"]。
                NSString *op61 = [NSString stringWithFormat:@"%@", dict[@"operationType"] ?: (resData[@"operationType"] ?: @"")];
                // 回包里 operationType 可能藏在 requestData/顶层不一，拼上 callbackId 一起判断更稳。
                NSString *sig61 = [NSString stringWithFormat:@"%@ %@", op61, cb61];
                // enterFarm 回包任意一次即尝试（内部有时段/每日/3次封顶门禁）。
                //   callbackId 兜底：手动进庄园是 rpc_1797xxx / rpc_manor_bg_enter_xxx，未必带 operationType。
                BOOL isEnterFarm61 = ([sig61 containsString:@"enterFarm"] ||
                                      [cb61 containsString:@"manor_bg_enter"] ||
                                      [cb61 containsString:@"rpc_1797"]);
                if (isEnterFarm61) {
                    [manager afTryChickenSleep61WithRaw:(dict ?: resData) bridge:self];
                }
                // queryLoveCabin/enterFamily/queryFamilyInfo 回包 → 缓存家庭信息 + 回包驱动补发家庭 sleep
                if ([cb61 containsString:@"rpc_manor_sleepq518_"] || [cb61 containsString:@"rpc_manor_fam526_"] ||
                    [cb61 containsString:@"rpc_manor_famq526_"] || [sig61 containsString:@"queryLoveCabin"] ||
                    [sig61 containsString:@"enterFamily"] || [sig61 containsString:@"queryFamilyInfo"]) {
                    [manager afCacheChickenSleep61:dict];
                }
                // v6.5.83: sleep 发包回包与状态回查回包已统一提到 isManor 分支外路由（见下方 @try 块），
                //   避免森林首页发包时回包被 isManor 门禁挡掉导致确认不执行；此处不再重复处理。
            }
        }
        BOOL isVillage = (ctrlUrl && [AntForestManager isVillageURL:ctrlUrl]) || [AntForestManager isVillageResponse:value];
        if (isVillage && manager.enableAutoAntVillage) {
            if (ctrlUrl && [AntForestManager isVillageURL:ctrlUrl] && manager.villageBridge != self) {
                manager.villageBridge = self;
                static NSTimeInterval sLastVillageBindLogAt = 0;
                NSTimeInterval nowBind = [[NSDate date] timeIntervalSince1970];
                if (nowBind - sLastVillageBindLogAt > 60.0) {
                    sLastVillageBindLogAt = nowBind;
                    [manager recordStage:@"蚂蚁新村 · 已绑定新村 H5 Bridge"];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(500 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                        if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
                        [manager runAntVillageAutomationWithForce:YES];
                    });
                }
            }
            [manager handleVillageResponse:dict ?: resData];
        }
        if (ctrlUrl && isDodoURL(ctrlUrl) && self != manager.jsBridge) {
            if (manager.dodoBridge != self) {
                manager.dodoBridge = self;
                manager.dodoH5Url = ctrlUrl.absoluteString;
                static NSTimeInterval sLastDodoBindLogAt = 0;
                NSTimeInterval nowBind = [[NSDate date] timeIntervalSince1970];
                if (nowBind - sLastDodoBindLogAt >= 15.0) {
                    sLastDodoBindLogAt = nowBind;
                    [manager recordStage:@"神奇物种 · 已绑定物种 H5 Bridge"];
                }
            }
        }
        BOOL isOceanResp = !isForest && self != manager.jsBridge && (isOceanURL(ctrlUrl) || (ctrlUrl && [ctrlUrl.absoluteString containsString:@"2021003115672468"]));
        if (isOceanResp && (resData[@"antOceanTaskVOList"] || [dict[@"antOceanTaskVOList"] isKindOfClass:NSArray.class] || [gLastRpcOperationType containsString:@"antocean"])) {
            if (manager.oceanBridge != self) {
                manager.oceanBridge = self;
                [manager recordStage:@"神奇海洋 · 已绑定海洋 H5 Bridge"];
            }
        }
        BOOL isMonopolyRpcResp = (gLastRpcOperationType.length && ([gLastRpcOperationType containsString:@"monopoly"] || [gLastRpcOperationType containsString:@"antisle"] || [gLastRpcOperationType containsString:@"hsdwy"]));
        BOOL hasMonopolyData = resData[@"usingCreatureInfo"] || dict[@"usingCreatureInfo"] || resData[@"creatureCode"] || dict[@"creatureCode"] || resData[@"monopoly"] || dict[@"monopoly"] || resData[@"totalDiceCount"] || dict[@"totalDiceCount"] || resData[@"diceCount"] || dict[@"diceCount"];
        if ((isMonopolyRpcResp || hasMonopolyData) && manager.enableAutoPatrolNew && self != manager.jsBridge) {
            BOOL isFirstBind = (manager.monopolyBridge != self);
            if (isFirstBind) {
                manager.monopolyBridge = self;
                [manager recordStage:@"新版保护地 · 已绑定大富翁 H5 Bridge (RPC响应)"];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(300 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                    if ([manager afIsSerialRouteRunning6932]) return; // v6.9.32: 串行链运行中让位
                    [manager queryMonopolyTaskListWithForce:YES];
                    if (!manager.monopolyDrawerOpened) {
                        [manager openMonopolyTaskPanelOnWebView];
                    }
                });
            }
        }
        NSArray *taskInfoList = [resData[@"taskInfoList"] isKindOfClass:NSArray.class] ? resData[@"taskInfoList"] : ([dict[@"taskInfoList"] isKindOfClass:NSArray.class] ? dict[@"taskInfoList"] : nil);
        if (resData[@"forestTasksNew"] || taskInfoList || resData[@"drawAsset"] || resData[@"drawEntranceVO"] || resData[@"drawActivity"] || resData[@"drawPrize"] || resData[@"drawPrizes"]) {
            BOOL isMonopoly = (manager.monopolyBridge == self);
            BOOL isAIFish = (manager.aiFishBridge == self && self != manager.jsBridge);
            BOOL isOcean = (manager.oceanBridge == self);
            BOOL isFarm = (manager.farmBridge == self);
            BOOL isLottery = (manager.lotteryBridge == self);
            for (id t in taskInfoList) {
                if ([t isKindOfClass:NSDictionary.class]) {
                    NSString *sc = t[@"taskBaseInfo"][@"sceneCode"];
                    if ([sc containsString:@"MONOPOLY"] || [sc containsString:@"HSDWY"]) {
                        isMonopoly = YES;
                    } else if ([sc containsString:@"AIFISH"]) {
                        if (!isForest && self != manager.jsBridge) {
                            isAIFish = YES;
                        }
                    } else if ([sc containsString:@"OCEAN"]) {
                        isOcean = YES;
                    } else if ([sc containsString:@"FARM"] || [sc containsString:@"ORCHARD"] || [sc isEqualToString:@"10021"] || [sc isEqualToString:@"3646"] || [sc hasPrefix:@"BABA_"]) {
                        if (!isManor) {
                            isFarm = YES;
                        }
                    } else if ([sc containsString:@"DRAW"] || [sc containsString:@"LOTTERY"]) {
                        isLottery = YES;
                    }
                }
            }
            if (resData[@"drawAsset"] || resData[@"drawEntranceVO"] || resData[@"drawActivity"] || resData[@"drawPrize"] || resData[@"drawPrizes"]) {
                isLottery = YES;
            }
            if (isMonopoly) {
                BOOL isFirstBind = (manager.monopolyBridge != self);
                manager.monopolyBridge = self;
                if (isFirstBind) {
                    [manager recordStage:@"新版保护地 · 已绑定大富翁 H5 Bridge (任务列表)"];
                }
                manager.monopolyDrawerOpened = YES;
            }
            if (isAIFish && !isForest && self != manager.jsBridge) {
                manager.aiFishBridge = self;
            }
            if (isOcean && !isForest && self != manager.jsBridge) {
                manager.oceanBridge = self;
            }
            if (isFarm && !isManor && !isForest) {
                manager.farmBridge = self;
            }
            if (isLottery) {
                manager.lotteryBridge = self;
            }
            if (!isMonopoly && !isAIFish && !isOcean && !isFarm && !isLottery && !isManor) {
                if (!ctrlUrl || isSelfForestHomeURL(ctrlUrl) || isRewardTaskURL(ctrlUrl)) {
                    if (manager.rewardTaskBridge != self) {
                        manager.rewardTaskBridge = self;
                    }
                }
            }
        }
    }
    @try {
        // v6.5.84: 保留 sleep 回包路由（isManor 分支外）与两个 handler 签名防止悬空，
        //   但已回退为「发出即记账」口径，回包不再改当日名额、不再重判/重发/打误导日志。
        if (afSleepOn61() && [dict isKindOfClass:NSDictionary.class]) {
            NSString *sleepCb683 = [NSString stringWithFormat:@"%@", dict[@"callbackId"] ?: (dict[@"responseId"] ?: @"")];
            if ([sleepCb683 containsString:@"rpc_manor_sleepdo518_"]) {
                [manager afHandleChickenSleepResult61:dict];
            } else if ([sleepCb683 containsString:@"rpc_manor_sleepv683_"] || [sleepCb683 containsString:@"rpc_manor_sleepv527_"]) {
                [manager afHandleSleepVerify61:dict];
            }
        }
        if (!isManor) {
            [manager matchFriendIdAndBubbles:value];
        }
        if (manager.enableAutoCollect && manager.enableSelfCollect && isMyHomeResponse(value, manager)) {
            manager.lastPkInteractionTime = 0;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(700 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{ tryAutoCollectWaterGift(); });
        }
    } @catch (NSException *e) {
        NSLog(@"[AntForestPort] portTransformResponseData caught exception: %@", e);
    }
    
    // 隔离插件后台静默发起的非用户点击请求（精准匹配 af_silent_ 唯一前缀）：
    // 1. 绝不拦截用户手动点击的榜单（用户的 callbackId 是前端生成的，无 af_silent_ 前缀，100% 透传完整 totalDatas）；
    // 2. 插件后台发起的静默请求（如 queryFriendsBubbles、takeLook、queryTotalRank 等）若透传给前端，会导致 H5 收到 nextAction="Friend" 误判为已离开首页，从而卸载/死锁首页排行榜；
    // 对 af_silent_ 前缀的后台回包，返回纯净的空成功回包，切断对 H5 视图路由的跨页面污染。
    NSString *respId = dict[@"responseId"] ?: dict[@"callbackId"];
    if (respId.length && [respId containsString:@"af_silent_"]) {
        NSMutableDictionary *safeResp = [NSMutableDictionary dictionary];
        safeResp[@"resultStatus"] = @1000;
        safeResp[@"resultCode"] = @"SUCCESS";
        safeResp[@"success"] = @YES;
        safeResp[@"resData"] = @{@"success": @YES, @"resultCode": @"SUCCESS"};
        safeResp[@"responseId"] = respId;
        return afCallOriginalTransform(self, _cmd, safeResp);
        return safeResp;
    }
    
    return afCallOriginalTransform(self, _cmd, value);
    return value;
}

static void portUpdateBridgeReadyStatus(id self, SEL _cmd, id value) {
    afCallOriginalUpdate(self, _cmd, value);
    id controller = forestControllerForBridge(self);
    if (isEnergyRain(nil, controller)) {
        return;
    }
    static BOOL isUpdatingBridge = NO;
    if (isUpdatingBridge) return;
    isUpdatingBridge = YES;
    @try {
        if ([self respondsToSelector:@selector(isBridgeReady)] && !((BOOL (*)(id, SEL))objc_msgSend)(self, @selector(isBridgeReady))) {
            isUpdatingBridge = NO;
            return;
        }
        id controller = forestControllerForBridge(self);
        NSURL *url = [controller respondsToSelector:@selector(url)] ? [controller url] : nil;
        if (isForestHomeURL(url) && !isEarnEnergyURL(url)) {
            objc_setAssociatedObject(controller, ForestHomeBridgeKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            dispatch_async(dispatch_get_main_queue(), ^{
                finishForestHomeStart(controller, self);
                [[AntForestManager sharedInstance] scheduleLoveTreeAutoClaim];
            });
        }
    } @catch (NSException *e) {
    } @finally {
        isUpdatingBridge = NO;
    }
}

static BOOL hookMethod(Class cls, SEL selector, IMP replacement, IMP *original) {
    if (!cls || !selector || !replacement) return NO;
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return NO;
    IMP existing = method_getImplementation(method);
    if (existing == replacement) return NO; // Already hooked!
    // 这个方法如果是继承来的，先在本类补一个同名方法再接管，原实现取父类的，
    // 这样不会把父类的实现改掉、误伤支付宝里所有同父类的页面。
    if (class_addMethod(cls, selector, replacement, method_getTypeEncoding(method))) {
        if (original && !*original) {
            *original = class_getMethodImplementation(class_getSuperclass(cls), selector);
        }
        return YES;
    }
    IMP prev = method_setImplementation(method, replacement);
    if (original && !*original) {
        *original = prev;
    }
    return YES;
}

static void (*originalDTViewDidAppear)(UIViewController *self, SEL _cmd, BOOL animated);
static void portDTViewDidAppear(UIViewController *self, SEL _cmd, BOOL animated) {
    if (originalDTViewDidAppear) originalDTViewDidAppear(self, _cmd, animated);
    NSString *clsName = NSStringFromClass(self.class);
    if ([clsName containsString:@"Launcher"] || [clsName isEqualToString:@"DTViewController"]) {
        addLogButton(self, NO);
    }
}

// 接管一个方法，原实现按“类名|方法”保存；方法如果是继承来的，就在本类补一个同名方法，不改父类
static BOOL portHookMethod(Class cls, SEL selector, IMP replacement, NSString *key, IMP *legacy) {
    if (!cls || !selector || !replacement) return NO;
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return NO;
    if (method_getImplementation(method) == replacement) return NO; // 这个类或它的父类已经接管过
    IMP previous = NULL;
    if (class_addMethod(cls, selector, replacement, method_getTypeEncoding(method))) {
        // 方法继承自父类：原实现取父类的
        previous = class_getMethodImplementation(class_getSuperclass(cls), selector);
    } else {
        previous = method_setImplementation(method, replacement);
        if (previous == replacement) return NO;
    }
    portStoreOriginal(key, previous);
    if (legacy && !*legacy) *legacy = previous;
    return YES;
}

// 接管单个桥接类的三个核心方法
static BOOL installBridgeHooksOnClass(Class cls) {
    if (!cls) return NO;
    NSString *name = NSStringFromClass(cls);
    BOOL a = portHookMethod(cls, @selector(transformResponseData:), (IMP)portTransformResponseData, [name stringByAppendingString:@"|transform"], (IMP *)&originalTransformResponseData);
    BOOL b = portHookMethod(cls, @selector(updateBridgeReadyStatus:), (IMP)portUpdateBridgeReadyStatus, [name stringByAppendingString:@"|ready"], (IMP *)&originalUpdateBridgeReadyStatus);
    BOOL c = portHookMethod(cls, @selector(_doFlushMessageQueue:url:), (IMP)portDoFlushMessageQueue, [name stringByAppendingString:@"|flush"], (IMP *)&originalDoFlushMessageQueue);
    return a || b || c;
}

// 自动寻找支付宝的 H5 桥接类：类名含 JsBridge，并且自己实现了“回包转换”和“消息发送”两个方法的类都接管。
// 支付宝更新后即使把 PSDJsBridge / RVKJsBridge 改了名，也能自动找到新的类。
static void installBridgeHooksByScanning(void) {
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    if (!classes) return;
    NSInteger hooked = 0;
    for (unsigned int i = 0; i < count && hooked < 8; i++) {
        Class cls = classes[i];
        if (![NSStringFromClass(cls) containsString:@"JsBridge"]) continue;
        unsigned int methodCount = 0;
        Method *methods = class_copyMethodList(cls, &methodCount);
        if (!methods) continue;
        BOOL hasTransform = NO;
        BOOL hasFlush = NO;
        for (unsigned int m = 0; m < methodCount; m++) {
            SEL sel = method_getName(methods[m]);
            if (sel == @selector(transformResponseData:)) hasTransform = YES;
            if (sel == @selector(_doFlushMessageQueue:url:)) hasFlush = YES;
        }
        free(methods);
        if (!hasTransform || !hasFlush) continue;
        if (installBridgeHooksOnClass(cls)) hooked++;
    }
    free(classes);
    NSLog(@"[AntForestPort][Diag] 桥接类自动识别：本次新接管 %ld 个 H5 桥接类", (long)hooked);
}

// ===== v6.5.5 无纸化阅读：网络层嗅探 hook（正式修复，保留）=====
// 阅读小程序发往 m.zhangwenwh.com 的请求头里必带登录态（Cookie / authorization）。
// 上游 Android 靠系统级 authCode hook 直接拿授权码，iOS 没有该能力（详见上游 AuthCodeHelper.java），
// 因此改为在网络请求发出前嗅探请求头、回包时嗅探回包，抓到后交 AFBookRead 缓存并自动跑。
// 只在"无纸化阅读开关开 + 目标是阅读网关"时才动作，其余请求纯透传，零副作用。
static NSURLSessionDataTask *(*origBRDataTaskReqComp655)(NSURLSession *, SEL, NSURLRequest *, void (^)(NSData *, NSURLResponse *, NSError *));

static NSURLSessionDataTask *portBRDataTaskReqComp655(NSURLSession *self, SEL _cmd, NSURLRequest *req, void (^completion)(NSData *, NSURLResponse *, NSError *)) {
    BOOL need = NO;
    // 排除插件自有探针请求（带 x-af-book-self），避免 hook 包装自己的请求造成自抓自
    BOOL selfReq = (req && [[req.allHTTPHeaderFields objectForKey:@"x-af-book-self"] length] > 0);
    if ([[AFBookRead shared] enabled] && req && req.URL.host && !selfReq &&
        [req.URL.host.lowercaseString containsString:@"zhangwenwh"]) need = YES;
    void (^pass)(NSData *, NSURLResponse *, NSError *) = completion;
    if (need) {
        [AFBookRead sniffRequestForToken:req];
        void (^orig)(NSData *, NSURLResponse *, NSError *) = [completion copy];
        pass = ^(NSData *data, NSURLResponse *resp, NSError *err) {
            [AFBookRead sniffResponseData:data url:resp.URL response:resp];
            if (orig) orig(data, resp, err);
        };
    }
    if (origBRDataTaskReqComp655) return origBRDataTaskReqComp655(self, _cmd, req, pass);
    return nil;
}

static void installBookReadNetworkHook655(void) {
    Class sess = NSURLSession.class;
    if (!sess) return;
    hookMethod(sess, @selector(dataTaskWithRequest:completionHandler:), (IMP)portBRDataTaskReqComp655, (IMP *)&origBRDataTaskReqComp655);
}

// ===== v6.0.0 移植：VPN弹窗自动关闭(来源 v5.2.3, 适配知遥版基础设施)=====
// v4.9.3: 通用风控弹窗扫描关闭(默认关, 沿用开关 "afAutoCloseVpnAlert")。
//   支付宝全屏安全弹窗不是 UIAlertController, 改由 UIWindow addSubview: 捕获新增视图后扫描层级。
//   严格文案匹配: 仅当层级文本命中风控关键词才动作; 只点"我知道了/确定/关闭"类按钮, 绝不 removeFromSuperview。
static void (*originalWindowAddSubview493)(UIWindow *, SEL, UIView *);
static BOOL afVpnPopupBusy493 = NO;

static NSArray<NSString *> *afVpnRiskWords493(void) {
    return @[@"VPN", @"代理", @"环境异常", @"环境风险", @"检测到", @"风险", @"验证", @"拦截", @"不安全", @"网络异常"];
}
static NSArray<NSString *> *afVpnCloseWords493(void) {
    return @[@"我知道了", @"知道了", @"确定", @"确认", @"关闭", @"取消", @"跳过", @"暂不", @"继续", @"好的", @"OK"];
}
static NSString *afVpnHitWord493(NSString *txt) {
    if (txt.length == 0) return nil;
    for (NSString *w in afVpnRiskWords493()) if ([txt containsString:w]) return w;
    return nil;
}
// 递归收集一个视图层级里的所有文案 + 可点按钮
static void afVpnCollect493(UIView *v, NSMutableString *allText, NSMutableArray<UIButton *> *closeBtns, NSInteger depth) {
    if (!v || depth > 10) return;
    if ([v isKindOfClass:UILabel.class]) {
        NSString *s = ((UILabel *)v).text;
        if (s.length) [allText appendFormat:@" %@", s];
    } else if ([v isKindOfClass:UIButton.class]) {
        UIButton *b = (UIButton *)v;
        NSString *s = b.titleLabel.text ?: [b titleForState:UIControlStateNormal];
        if (s.length) {
            [allText appendFormat:@" %@", s];
            for (NSString *cw in afVpnCloseWords493()) if ([s containsString:cw]) { [closeBtns addObject:b]; break; }
        }
    }
    NSString *ax = v.accessibilityLabel;
    if (ax.length) [allText appendFormat:@" %@", ax];
    for (UIView *sub in v.subviews) afVpnCollect493(sub, allText, closeBtns, depth + 1);
}
// v5.1.86: 插件自有界面(设置/日志/榜单等 AntForest* ViewController)不参与风控弹窗扫描。
//   此前仅靠文案特征串排除设置面板, 日志面板文案变体(收取日志/切换日志详略)漏网,
//   面板里历史日志含"拦截/检测到"等词会被误判为风控弹窗并写入3分钟软降温。
// v6.5.43: 类名白名单补 AF 前缀插件控制器(v6.5.38/41 新增的 AFSettingsDirectoryController6541 /
//   AFTaskOrderController6538 等), 否则进设置页目录会把自己的「工具与维护 / VPN弹窗」文案
//   误判为支付宝 VPN 风控弹窗, 刷「命中[VPN] 根类=...」并误写3分钟软降温。
static BOOL afIsPluginOwnClass493(NSString *name) {
    if ([name hasPrefix:@"AntForest"]) return YES;
    // v6.9.43: 插件自有 AF 前缀面板/控制器统一放行（AFRoutineStatusPanel / AFDailyTaskStatusPanel /
    //   AFKeepAliveCenterPanel / AFRPCCapturePanel / AFSerialLivePanel6943 / AFDiagnosticPackPanel6943 等）。
    //   诊断包面板展示全量 NSLog，必然含「拦截/检测到/风控」等词，若不排除会被误判为风控弹窗并写3分钟软降温。
    if ([name hasPrefix:@"AF"] && ([name containsString:@"Panel"] ||
                                   [name containsString:@"Controller"] ||
                                   [name containsString:@"SettingsDirectory"] ||
                                   [name containsString:@"TaskOrder"])) return YES;
    return NO;
}
static BOOL afIsPluginOwnedView493(UIView *v) {
    if (!v) return NO;
    for (UIView *cur = v; cur; cur = cur.superview) {
        if (afIsPluginOwnClass493(NSStringFromClass(cur.class))) return YES;
        UIResponder *r = cur.nextResponder;
        for (int i = 0; r && i < 8; i++) {
            if ([r isKindOfClass:UIViewController.class]) {
                if (afIsPluginOwnClass493(NSStringFromClass(r.class))) return YES;
                break;
            }
            r = r.nextResponder;
        }
    }
    return NO;
}
static void afVpnScan493(UIView *root) {
    if (!root) return;
    if (afIsPluginOwnedView493(root)) return; // v5.1.86: 插件自己的设置/日志/榜单面板不参与风控扫描
    // v4.9.7: 去掉开头的 afAutoCloseVpnAlert 开关门槛(该开关默认关, 导致 v4.9.6 风控页识别根本不执行)。
    //   "识别到风控页/滑块→停手+冷却"是保护机制, 始终生效; 只有"自动点关闭按钮"才受开关控制(见下方)。
    NSMutableString *txt = [NSMutableString string];
    NSMutableArray<UIButton *> *btns = [NSMutableArray array];
    afVpnCollect493(root, txt, btns, 0);
    // v4.9.5: 排除插件自己的设置面板——面板含"VPN弹窗自动关闭/工具与调试/玩法自动化"字样,
    //   会被风控词误命中而疯狂刷屏(16:38 日志实证), 且面板"关闭"按钮有被误点风险。特征串命中即跳过。
    // v5.1.86: 日志面板(收取日志/日志筛选/复制/清空/详略切换) 同样排除，防止历史日志里的关键词误命中。
    if ([txt containsString:@"玩法自动化"] || [txt containsString:@"工具与调试"] ||
        [txt containsString:@"RPC抓包探针"] || [txt containsString:@"VPN弹窗自动关闭"] ||
        [txt containsString:@"收取日志"] || [txt containsString:@"日志筛选"] || [txt containsString:@"复制日志"] ||
        [txt containsString:@"清空日志"] || [txt containsString:@"切换日志详略"] || [txt containsString:@"当前简洁模式"] ||
        [txt containsString:@"当前详细模式"] ||
        // v6.5.43: v6.5.41 分组目录页文案排除（root 提升到 window 顶层容器时按类白名单可能查不到控制器）
        [txt containsString:@"工具与维护"] || [txt containsString:@"VPN弹窗"] ||
        [txt containsString:@"按功能分组"] || [txt containsString:@"全部设置（原完整列表）"] ||
        [txt containsString:@"任务执行顺序"]) return;
    NSString *hit = afVpnHitWord493(txt);
    if (!hit) return;  // 未命中风控词, 不碰
    // v4.9.7: "自动点关闭按钮"仍受 afAutoCloseVpnAlert 开关控制(默认关), 不擅自替用户点弹窗。
    //   上面"风控页/滑块→停手+冷却"已在开关检查之前 return, 不受此限。
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"afAutoCloseVpnAlert"]) return;
    // v4.9.6: 支付宝服务端风控拦截页 / 安全滑块统一识别 —— 治本处理: 停本轮海洋清理 + 冷却20分钟, 不绕过。
    //   用户截图实锤: "访问被拒绝/请检查代理软件或VPN/网络繁忙" 是 H5 风控拦截页,
    //   v4.9.5 只认 APCaptcha/向右滑动验证走不到滑块分支, 反而落到"点关闭按钮"(按钮=[] -> 无效刷屏)。
    //   自动过滑块/模拟点关闭 = 对抗平台安全机制(轨迹检测+封号风险), 绝不做。
    BOOL afIsCaptcha496 = ([NSStringFromClass(root.class) containsString:@"APCaptcha"] ||
                           [txt containsString:@"向右滑动验证"] ||
                           [txt containsString:@"为保障您的正常访问请进行验证"] ||
                           [txt containsString:@"反馈码"]);
    BOOL afIsRiskBlock496 = ([txt containsString:@"访问被拒绝"] || [txt containsString:@"Access denied"] ||
                             [txt containsString:@"请检查代理"] || [txt containsString:@"网络繁忙"] ||
                             [txt containsString:@"环境异常"] || [txt containsString:@"不安全"]);
    if (afIsCaptcha496 || afIsRiskBlock496) {
        if (!afVpnPopupBusy493) {
            afVpnPopupBusy493 = YES;
            NSString *scene496 = [NSString stringWithFormat:@"%@ 根类=%@ 文案=%@",
                (afIsCaptcha496 ? @"安全滑块验证·需手动滑(插件不自动过)" : @"风控拦截页(访问被拒绝/代理/VPN/网络繁忙)"),
                NSStringFromClass(root.class), (txt.length > 60 ? [txt substringToIndex:60] : txt)];
            [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"⚠️ 风控拦截页(不绕过, 请手动处理) · %@", scene496]];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ afVpnPopupBusy493 = NO; });
        }
        return;
    }
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (UIButton *b in btns) {
        NSString *s = b.titleLabel.text ?: [b titleForState:UIControlStateNormal];
        if (s.length) [titles addObject:s];
    }
    // v5.1.73: 命中 VPN/代理提示即写入全局软降温 3 分钟（不熔断当天任务），避免弹窗期间继续密集发包
    {
        NSUserDefaults *vd = NSUserDefaults.standardUserDefaults;
        NSTimeInterval nowV = [[NSDate date] timeIntervalSince1970];
        if (nowV + 180.0 > [vd doubleForKey:@"afSoftRiskCooldownUntil72"]) [vd setDouble:nowV + 180.0 forKey:@"afSoftRiskCooldownUntil72"];
    }
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"命中[%@] 根类=%@ 按钮=[%@] 文本=%@", hit, NSStringFromClass(root.class), [titles componentsJoinedByString:@"/"], (txt.length > 80 ? [txt substringToIndex:80] : txt)]];
    if (afVpnPopupBusy493) return;
    afVpnPopupBusy493 = YES;
    // v5.1.73: 按钮可能比文案晚一拍加入；没找到关闭按钮时 0.8 秒后重扫（每次弹窗最多重试 2 次）
    static NSInteger sVpnNoBtnRetry73 = 0;
    if (btns.count == 0) {
        if (sVpnNoBtnRetry73 < 2) {
            sVpnNoBtnRetry73++;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                afVpnScan493(root);
            });
        }
    } else {
        sVpnNoBtnRetry73 = 0;
    }
    // 只点"确定/我知道了"类按钮, 不移除视图; 点完解锁, 允许下一次弹窗继续处理
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL tapped = NO;
        for (UIButton *b in btns) {
            if (!b.userInteractionEnabled || b.hidden) continue;
            @try { [b sendActionsForControlEvents:UIControlEventTouchUpInside]; tapped = YES; } @catch (__unused NSException *e) {}
            break;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ afVpnPopupBusy493 = NO; });
        if (tapped) [[AntForestManager sharedInstance] recordStage:@"已自动点击关闭按钮"];
    });
}
static void portWindowAddSubview493(UIWindow *self, SEL _cmd, UIView *view) {
    if (originalWindowAddSubview493) originalWindowAddSubview493(self, _cmd, view);
    // v4.9.7: 去掉开头开关门槛——风控页识别需始终生效; 开关只控制在 afVpnScan493 内是否点关闭按钮。
    if (![view isKindOfClass:UIView.class]) return;
    if (afIsPluginOwnedView493(view)) return; // v5.1.86: 插件自有面板的子视图直接跳过, 连调度扫描都不进
    // v5.1.73: 风控弹窗常由多个子视图分别 addSubview 组成，只扫刚加入的单个 view 往往只拿到一个 UILabel（按钮=[]）。
    //   向上提升到 window 顶层容器（最多 4 层）再扫描，才能收集到同弹窗里的关闭按钮。
    UIView *rootView73 = view;
    for (int i = 0; i < 4; i++) {
        UIView *sup73 = rootView73.superview;
        if (!sup73 || sup73 == rootView73.window) break;
        rootView73 = sup73;
    }
    __weak UIView *wv = rootView73;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        afVpnScan493(wv);
    });
}

// v4.9.2 O1: VPN/代理弹窗温和关闭(默认关, NSUserDefaults "afAutoCloseVpnAlert")。
//   仅匹配 title/message 明确含 VPN/代理/环境异常 文案的 UIAlertController, 记诊断并 dismiss;
//   不碰插件自己的设置弹窗与正常确认框。iOS 无 Android 的 CaptchaDialog selector, 故走通用 UIAlertController 守门。
static void (*originalAlertViewDidAppear492)(UIViewController *, SEL, BOOL);
static void portAlertViewDidAppear492(UIViewController *self, SEL _cmd, BOOL animated) {
    if (originalAlertViewDidAppear492) originalAlertViewDidAppear492(self, _cmd, animated);
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"afAutoCloseVpnAlert"]) return;
    if (![self isKindOfClass:UIAlertController.class]) return;
    UIAlertController *ac = (UIAlertController *)self;
    NSString *txt = [NSString stringWithFormat:@"%@ %@", ac.title ?: @"", ac.message ?: @""];
    BOOL isVpnAlert = ([txt containsString:@"VPN"] || [txt containsString:@"代理"] || [txt containsString:@"环境异常"]);
    if (!isVpnAlert) return;
    [[AntForestManager sharedInstance] recordStage:[NSString stringWithFormat:@"检测到并温和关闭: %@", (txt.length > 60 ? [txt substringToIndex:60] : txt)]];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (ac.presentingViewController) {
            [ac dismissViewControllerAnimated:NO completion:nil];
        }
    });
}


__attribute__((constructor))
static void installHooks(void) {
    @autoreleasepool {
        BOOL shouldInstall = NO;
        @synchronized (NSProcessInfo.class) {
            shouldInstall = class_addMethod(NSProcessInfo.class, sel_registerName("antforestPortHooksInstalled"), (IMP)portInstallMarker, "v@:");
        }
        if (!shouldInstall) return;
        initializeManager();
        keepAliveInstall();
        installEarlyLeafHooks();
        // v6.0.0: VPN/代理弹窗自动关闭 hook(函数内开关默认关, 关闭时零副作用)
        Class vpnWindowCls = UIWindow.class;
        if (vpnWindowCls) hookMethod(vpnWindowCls, @selector(addSubview:), (IMP)portWindowAddSubview493, (IMP *)&originalWindowAddSubview493);
        Class vpnAlertCls = UIAlertController.class;
        if (vpnAlertCls) hookMethod(vpnAlertCls, @selector(viewDidAppear:), (IMP)portAlertViewDidAppear492, (IMP *)&originalAlertViewDidAppear492);
        // v6.9.22: 游戏广告跳过（1:1 移植薛 3.3.3 AFAdSpeedBridge，默认关，开关开才注入 shim）
        hookMethod(WKWebView.class, @selector(initWithFrame:configuration:), (IMP)portWKWebViewInitWithFrameConfig6922, (IMP *)&originalWKWebViewInitWithFrameConfig6922);
        afAdSpeedStartFallback6922();
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *notification) {
            shouldRevealLeafOnNextForestAppearance = YES;
            [[AFStepSimulator shared] installAvailableHooks];
        }];
        [[AFStepSimulator shared] installAvailableHooks];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [[AFStepSimulator shared] installAvailableHooks]; });
        Class webController = NSClassFromString(@"H5WebViewController");
        if (webController) {
            class_addMethod(webController, @selector(antforestHandlePan:), (IMP)handleButtonPan, "v@:@");
            hookMethod(webController, @selector(viewDidLoad), (IMP)portViewDidLoad, (IMP *)&originalViewDidLoad);
            hookMethod(webController, @selector(viewDidAppear:), (IMP)portViewDidAppear, (IMP *)&originalViewDidAppear);
        }
        
        Class dtController = NSClassFromString(@"DTViewController");
        if (dtController) {
            class_addMethod(dtController, @selector(antforestHandlePan:), (IMP)handleButtonPan, "v@:@");
            hookMethod(dtController, @selector(viewDidAppear:), (IMP)portDTViewDidAppear, (IMP *)&originalDTViewDidAppear);
        }
        
        Class psdClass = NSClassFromString(@"PSDJsBridge");
        Class rvkClass = NSClassFromString(@"RVKJsBridge");
        Class targetBridgeClass = psdClass ?: rvkClass;
        if (targetBridgeClass) {
            installBridgeHooksOnClass(targetBridgeClass);
#if ENABLE_PROBE_LOGS
            hookMethod(targetBridgeClass, @selector(callJsApi:url:data:callFrom:disableCheckPermission:responseCallback:), (IMP)portCallJsApiFull, (IMP *)&originalCallJsApiFull);
            hookMethod(targetBridgeClass, @selector(callJsApi:url:data:responseCallback:), (IMP)portCallJsApiShort, (IMP *)&originalCallJsApiShort);
            hookMethod(targetBridgeClass, @selector(_flushMessageQueueWithMessage:url:), (IMP)portFlushMsgWithUrl, (IMP *)&originalFlushMsgWithUrl);
            hookMethod(targetBridgeClass, @selector(_dispatchMessage:), (IMP)portDispatchMessage, (IMP *)&originalDispatchMessage);
            hookMethod(targetBridgeClass, @selector(dispatchJsapiInFastMode:responseCallback:), (IMP)portDispatchFastMode, (IMP *)&originalDispatchFastMode);
            if (rvkClass && rvkClass != targetBridgeClass) {
                hookMethod(rvkClass, @selector(callJsApi:url:data:callFrom:disableCheckPermission:responseCallback:), (IMP)portCallJsApiFull, (IMP *)&originalCallJsApiFull);
                hookMethod(rvkClass, @selector(callJsApi:url:data:responseCallback:), (IMP)portCallJsApiShort, (IMP *)&originalCallJsApiShort);
                hookMethod(rvkClass, @selector(_flushMessageQueueWithMessage:url:), (IMP)portFlushMsgWithUrl, (IMP *)&originalFlushMsgWithUrl);
                hookMethod(rvkClass, @selector(_dispatchMessage:), (IMP)portDispatchMessage, (IMP *)&originalDispatchMessage);
                hookMethod(rvkClass, @selector(dispatchJsapiInFastMode:responseCallback:), (IMP)portDispatchFastMode, (IMP *)&originalDispatchFastMode);
            }
            Class dtRpcClientClass = NSClassFromString(@"DTRpcClient");
            if (dtRpcClientClass) {
                hookMethod(dtRpcClientClass, @selector(executeOperation:), (IMP)portDTRpcExecuteOp, (IMP *)&originalDTRpcExecuteOp);
            }
#endif
        }
        
        // 自动寻找 H5 桥接类（3 秒、10 秒后再各补扫一次，覆盖支付宝延迟加载的类）
        installBridgeHooksByScanning();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ installBridgeHooksByScanning(); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ installBridgeHooksByScanning(); });

        // 收到内存警告时立即整理；之后每 10 分钟自动整理一次
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidReceiveMemoryWarningNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            [[AntForestManager sharedInstance] performMaintenance:YES];
        }];
        [NSTimer scheduledTimerWithTimeInterval:600 repeats:YES block:^(__unused NSTimer *timer) {
            [[AntForestManager sharedInstance] performMaintenance:NO];
        }];
        // v6.0.1: 公益捐赠（捐蛋/捐步）每日检查——默认关，开后每5分钟尝试一次，内部按 UID+日期去重
        [NSTimer scheduledTimerWithTimeInterval:300 repeats:YES block:^(__unused NSTimer *timer) {
            afRunDonate61();
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ afRunDonate61(); });
        // v6.2.0: 小鸡大厨风味季——独立开关，每5分钟检查、内部按 UID+日期去重；与捐蛋错峰4秒，避免同秒齐发撞风控。
        [NSTimer scheduledTimerWithTimeInterval:300 repeats:YES block:^(__unused NSTimer *timer) {
            afRunAiKitchen620();
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ afRunAiKitchen620(); });
        // v6.3.0: 运动/商家三模块——独立开关，每5分钟检查、内部按 UID+日期去重；首轮延后20秒与大厨再错峰，
        //   模块内部还做 0/6/12 秒串行错峰，避免 5.x 时代"多线17秒齐发"撞强风控的老问题。
        [NSTimer scheduledTimerWithTimeInterval:300 repeats:YES block:^(__unused NSTimer *timer) {
            afRunSportsBundle630();
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ afRunSportsBundle630(); });
        // v6.5.2: 蚂蚁保障/芝麻会员（小镇已删除）——两个独立开关(芝麻默认关)，每5分钟检查、内部按UID+日期去重；
        //   首轮延后30秒与前批再错峰，模块内部 0/8 秒串行错峰，避免并发撞风控。
        [NSTimer scheduledTimerWithTimeInterval:300 repeats:YES block:^(__unused NSTimer *timer) {
            afRunExtClaim640();
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ afRunExtClaim640(); });
        // v6.5.24: 会员签到（正式移植，默认关）——5 分钟检查一次，内部开关+门禁+UID日期去重；首轮延后25秒与芝麻错峰。
        [NSTimer scheduledTimerWithTimeInterval:300 repeats:YES block:^(__unused NSTimer *timer) {
            afRunMemberSignIn6524();
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ afRunMemberSignIn6524(); });
        // v6.5.27: 会员子功能族 5 项正式移植（默认关）——各 300s 周期 + 首轮错峰，内部开关+门禁+UID日去重。
        //   首轮 32/36/34/38/42 秒，错开前批 8/12/18/20/25/30/40s 与会员签到 25s；真机哪项不成功下版单独删。
        [NSTimer scheduledTimerWithTimeInterval:300 repeats:YES block:^(__unused NSTimer *timer) { afRunMemberPoint6527(); }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(32 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ afRunMemberPoint6527(); });
        [NSTimer scheduledTimerWithTimeInterval:300 repeats:YES block:^(__unused NSTimer *timer) { afRunMemberCredit6527(); }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(36 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ afRunMemberCredit6527(); });
        [NSTimer scheduledTimerWithTimeInterval:300 repeats:YES block:^(__unused NSTimer *timer) { afRunMemberWelfareSign6527(); }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(34 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ afRunMemberWelfareSign6527(); });
        [NSTimer scheduledTimerWithTimeInterval:300 repeats:YES block:^(__unused NSTimer *timer) { afRunMemberSesameTask6527(); }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(38 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ afRunMemberSesameTask6527(); });
        [NSTimer scheduledTimerWithTimeInterval:300 repeats:YES block:^(__unused NSTimer *timer) { afRunMemberWelfareTask6527(); }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(42 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ afRunMemberWelfareTask6527(); });
        // v6.5.5: 无纸化阅读网络层嗅探 hook——从阅读小程序真实发出的请求里抓登录态（正式修复，保留）
        installBookReadNetworkHook655();
        // v6.5.3: 无纸化阅读——每30分钟检查一次，用缓存登录态直接上报；首轮延后40秒与前批错峰。
        //   只有开关开+有缓存登录态+未达满额才真正发包，否则低频提示后返回。
        [NSTimer scheduledTimerWithTimeInterval:1800 repeats:YES block:^(__unused NSTimer *timer) {
            [[AFBookRead shared] runFromHomeLoop];
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(40 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [[AFBookRead shared] runFromHomeLoop];
        });
        int classCount = objc_getClassList(NULL, 0);
        if (classCount > 0) {
            Class *classes = (Class *)malloc(sizeof(Class) * classCount);
            if (classes) {
                classCount = objc_getClassList(classes, classCount);
                for (int i = 0; i < classCount; i++) {
                    hookRPCProbeMethod(classes[i]);
                }
                free(classes);
            }
        }
        NSLog(@"[AntForestPort] Bridge and controllers hooked safely.");
    }
}
