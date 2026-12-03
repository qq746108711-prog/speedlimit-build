// DDDiDiGrab.m —— 入口与配置面板（免 substrate / 免 Logos，适配 speedlimit-build 的 theos CI）
//
// 由「蜂鸟.dylib」魔改而来：去掉蜂鸟专属的 riderId 扫描、蜂鸟安全 SDK 绕过、
// 在线授权服务器，保留并重构：订单捕获 / 规则过滤 / 自动抢单 / 悬浮窗 /
// 可选虚拟定位 / 本地多方案配置。
//
// 目标 App：滴滴送货司机 ExpressDriver 2.22.75

#import "DDConfig.h"
#import "DDOrderCapture.h"
#import "DDAutoGrab.h"
#import "DDFloatWindow.h"
#import "DDLocationSpoofer.h"
#import "DDSecurityBypass.h"
#import "DDRuntime.h"
#import <objc/runtime.h>
#import <UIKit/UIKit.h>

#pragma mark - 配置面板

@interface DDPanelController : UIViewController
@property (nonatomic, strong) UISwitch *swMaster;
@property (nonatomic, strong) UISwitch *swAuto;
@property (nonatomic, strong) UISwitch *swSound;
@property (nonatomic, strong) UISwitch *swOnline;
@property (nonatomic, strong) UISwitch *swFakeLoc;
@property (nonatomic, strong) UISlider *slSpeed;
@property (nonatomic, strong) UISlider *slAlpha;
@property (nonatomic, strong) UITextView *diagView;
@end

@interface DDPanelController ()
- (NSString *)diagText;
- (void)onRefreshDiag;
- (void)onCopyLog;
@end

@implementation DDPanelController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.92];
    self.title = @"滴滴抢单设置";
    DDConfig *c = [DDConfig shared];

    CGFloat y = 84;
    self.swMaster = [self switch:@"总开关" y:y on:c.masterEnabled action:@selector(onMaster:)]; y += 40;
    self.swAuto   = [self switch:@"自动抢单" y:y on:c.autoGrabEnabled action:@selector(onAuto:)]; y += 40;
    self.swSound  = [self switch:@"提示音" y:y on:c.soundEnabled action:@selector(onSound:)]; y += 40;
    self.swOnline = [self switch:@"强制在线" y:y on:c.forceOnlineEnabled action:@selector(onOnline:)]; y += 40;
    self.swFakeLoc= [self switch:@"虚拟定位(谨慎)" y:y on:c.fakeLocEnabled action:@selector(onFakeLoc:)]; y += 52;

    UILabel *l1 = [self label:@"抢单间隔" y:y]; y += 22;
    (void)l1;
    self.slSpeed = [[UISlider alloc] initWithFrame:CGRectMake(16, y, 260, 24)];
    self.slSpeed.minimumValue = 0.2; self.slSpeed.maximumValue = 5.0;
    self.slSpeed.value = c.currentRule.grabInterval;
    [self.slSpeed addTarget:self action:@selector(onSpeed:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.slSpeed]; y += 34;

    UILabel *l2 = [self label:@"悬浮窗透明度" y:y]; y += 22;
    (void)l2;
    self.slAlpha = [[UISlider alloc] initWithFrame:CGRectMake(16, y, 260, 24)];
    self.slAlpha.minimumValue = 0.2; self.slAlpha.maximumValue = 1.0;
    self.slAlpha.value = c.floatAlpha;
    [self.slAlpha addTarget:self action:@selector(onAlpha:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.slAlpha]; y += 40;

    // ---- 运行状态 / 日志 ----
    UILabel *diagTitle = [self label:@"运行状态" y:y]; (void)diagTitle; y += 22;
    self.diagView = [[UITextView alloc] initWithFrame:CGRectMake(16, y, 260, 150)];
    self.diagView.editable = NO;
    self.diagView.font = [UIFont systemFontOfSize:11];
    self.diagView.textColor = [UIColor whiteColor];
    self.diagView.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    self.diagView.layer.cornerRadius = 8;
    self.diagView.text = [self diagText];
    [self.view addSubview:self.diagView];
    y += 158;

    UIButton *refresh = [UIButton buttonWithType:UIButtonTypeSystem];
    refresh.frame = CGRectMake(16, y, 120, 32);
    [refresh setTitle:@"刷新状态" forState:UIControlStateNormal];
    [refresh addTarget:self action:@selector(onRefreshDiag) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:refresh];

    UIButton *copyLog = [UIButton buttonWithType:UIButtonTypeSystem];
    copyLog.frame = CGRectMake(150, y, 126, 32);
    [copyLog setTitle:@"复制日志" forState:UIControlStateNormal];
    [copyLog addTarget:self action:@selector(onCopyLog) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:copyLog];
    y += 42;

    UIButton *add = [UIButton buttonWithType:UIButtonTypeSystem];
    add.frame = CGRectMake(16, y, 120, 32);
    [add setTitle:@"+ 新方案" forState:UIControlStateNormal];
    [add addTarget:self action:@selector(onAddScheme) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:add];

    UIButton *del = [UIButton buttonWithType:UIButtonTypeSystem];
    del.frame = CGRectMake(150, y, 120, 32);
    [del setTitle:@"- 删当前" forState:UIControlStateNormal];
    [del addTarget:self action:@selector(onDelScheme) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:del];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(16, y + 44, 254, 32);
    [close setTitle:@"完成" forState:UIControlStateNormal];
    [close addTarget:self action:@selector(onClose) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:close];
}

- (UISwitch *)switch:(NSString *)t y:(CGFloat)y on:(BOOL)on action:(SEL)sel {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16, y, 180, 28)];
    l.text = t; l.textColor = [UIColor whiteColor]; l.font = [UIFont systemFontOfSize:14];
    [self.view addSubview:l];
    UISwitch *s = [[UISwitch alloc] initWithFrame:CGRectMake(236, y, 51, 31)];
    s.on = on;
    [s addTarget:self action:sel forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:s];
    return s;
}

- (UILabel *)label:(NSString *)t y:(CGFloat)y {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16, y, 260, 20)];
    l.text = t; l.textColor = [UIColor whiteColor]; l.font = [UIFont systemFontOfSize:13];
    [self.view addSubview:l];
    return l;
}

- (void)onMaster:(UISwitch *)s { [DDConfig shared].masterEnabled = s.on; [[DDConfig shared] save]; }
- (void)onAuto:(UISwitch *)s   { [DDConfig shared].autoGrabEnabled = s.on; [[DDConfig shared] save]; }
- (void)onSound:(UISwitch *)s  { [DDConfig shared].soundEnabled = s.on; [[DDConfig shared] save]; }
- (void)onOnline:(UISwitch *)s { [DDConfig shared].forceOnlineEnabled = s.on; [[DDConfig shared] save]; }
- (void)onFakeLoc:(UISwitch * )s { [DDConfig shared].fakeLocEnabled = s.on; [[DDConfig shared] save]; }
- (void)onSpeed:(UISlider *)s  { [DDConfig shared].currentRule.grabInterval = s.value; [[DDConfig shared] save]; }
- (void)onAlpha:(UISlider *)s {
    [DDConfig shared].floatAlpha = s.value; [[DDConfig shared] save];
    [DDFloatWindow shared].window.alpha = s.value;
}

- (void)onAddScheme {
    DDFilterRule *r = [DDFilterRule defaultRule];
    r.name = [NSString stringWithFormat:@"方案%ld", (long)[DDConfig shared].schemes.count + 1];
    [[DDConfig shared] addScheme:r];
}
- (void)onDelScheme { [[DDConfig shared] deleteSchemeAtIndex:[DDConfig shared].currentSchemeIndex]; }
- (void)onClose { [self dismissViewControllerAnimated:YES completion:nil]; }

- (NSString *)diagText {
    NSMutableString *m = [NSMutableString string];
    [m appendString:[[DDOrderCapture shared] diagnostics] ?: @""];
    [m appendString:@"\n\n---- 最近日志 ----\n"];
    NSArray *logs = [DDConfig recentLogs];
    NSArray *tail = logs;
    if (logs.count > 12) tail = [logs subarrayWithRange:NSMakeRange(logs.count - 12, 12)];
    [m appendString:tail.count ? [tail componentsJoinedByString:@"\n"] : @"(无)"];
    return m;
}

- (void)onRefreshDiag { self.diagView.text = [self diagText]; }

- (void)onCopyLog {
    NSString *t = self.diagView.text ?: @"";
    [UIPasteboard generalPasteboard].string = t;
    [DDConfig log:@"日志已复制"];
}

@end

#pragma mark - 配置面板弹出（通知驱动）

@interface DDPanelPresenter : NSObject
@end

@implementation DDPanelPresenter

+ (void)load {
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onOpenConfig)
                                                 name:@"DDGrabOpenConfig"
                                               object:nil];
}

+ (void)onOpenConfig {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *win = [UIApplication sharedApplication].keyWindow;
        UIViewController *root = win.rootViewController;
        while (root.presentedViewController) root = root.presentedViewController;
        if ([root isKindOfClass:[UINavigationController class]] &&
            [[(UINavigationController *)root topViewController] isKindOfClass:[DDPanelController class]]) {
            return;   // 已打开
        }
        DDPanelController *p = [[DDPanelController alloc] init];
        UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:p];
        n.modalPresentationStyle = UIModalPresentationFormSheet;
        @try { [root presentViewController:n animated:YES completion:nil]; }
        @catch (__unused NSException *e) {}
    });
}

@end

#pragma mark - 入口（替代 Logos %ctor / %hook UIApplication）

@interface DDTweakLoader : NSObject
@end

@implementation DDTweakLoader

+ (void)load {
    [DDConfig log:@"DDDiDiGrab loaded"];

    // 1) 安全/环境检测消解
    [[DDSecurityBypass shared] install];
    // 2) 定位（默认关闭）
    [[DDLocationSpoofer shared] install];
    // 3) 自动抢单（含听单请求篡改）
    [[DDAutoGrab shared] install];

    // 4) 订单捕获
    DDOrderCapture *cap = [DDOrderCapture shared];
    [cap setOnNewOrder:^(NSDictionary *order) {
        [[DDAutoGrab shared] handleOrder:order];
    }];
    [cap install];

    // 5) 挂 UIApplication didFinishLaunchingWithOptions：显示悬浮窗
    Class cls = NSClassFromString(@"UIApplication");
    SEL sel = @selector(application:didFinishLaunchingWithOptions:);
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (m) {
        IMP orig = method_getImplementation(m);
        IMP newImp = imp_implementationWithBlock(^BOOL(id self, id app, id opts) {
            BOOL ret = ((BOOL (*)(id, SEL, id, id))orig)(self, sel, app, opts);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                [[DDFloatWindow shared] show];
            });
            return ret;
        });
        method_setImplementation(m, newImp);
    }

    // 6) 兜底：如果启动时没走到 didFinishLaunching，延时再显示一次
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [[DDFloatWindow shared] show];
    });

    [DDConfig log:@"DD Grab tweak ready"];
}

@end
