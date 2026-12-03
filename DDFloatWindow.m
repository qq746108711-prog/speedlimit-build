// DDFloatWindow.m
//
// 关键修复：先设 window.rootViewController，再把控件加到 rootVC.view 上，
// 否则 rootVC.view 会盖在按钮之上（透明但吃触摸）→ 看得见、点不到。
#import "DDFloatWindow.h"
#import "DDConfig.h"
#import "DDOrderCapture.h"

@interface DDFloatWindow () <UIGestureRecognizerDelegate>
@property (nonatomic, strong, readwrite) UIWindow *window;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *masterBtn;
@property (nonatomic, strong) UIButton *cfgBtn;
@property (nonatomic, strong) UIButton *logBtn;
@end

@implementation DDFloatWindow

+ (instancetype)shared {
    static DDFloatWindow *i = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ i = [[self alloc] init]; });
    return i;
}

- (void)show {
    if (_window) { _window.hidden = NO; _visible = YES; [self refresh]; return; }

    UIWindow *w = [[UIWindow alloc] initWithFrame:CGRectMake(10, 110, 264, 74)];
    w.windowLevel = UIWindowLevelAlert + 100;
    w.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.92];
    w.layer.cornerRadius = 14;
    w.clipsToBounds = YES;

    // ① 先设 rootViewController
    w.rootViewController = [UIViewController new];
    UIView *v = w.rootViewController.view;
    v.backgroundColor = [UIColor clearColor];

    // ② 再把控件加到 rootVC.view 上（保证在最上层、可触摸）
    _titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 6, 130, 20)];
    _titleLabel.text = @"滴滴抢单";
    _titleLabel.font = [UIFont boldSystemFontOfSize:14];
    _titleLabel.textColor = [UIColor whiteColor];
    [v addSubview:_titleLabel];

    _statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 28, 240, 40)];
    _statusLabel.font = [UIFont systemFontOfSize:11];
    _statusLabel.textColor = [UIColor colorWithRed:0.55 green:1 blue:0.65 alpha:1];
    _statusLabel.numberOfLines = 3;
    [v addSubview:_statusLabel];

    _masterBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _masterBtn.frame = CGRectMake(150, 6, 34, 26);
    [_masterBtn setTitle:@"⏻" forState:UIControlStateNormal];
    _masterBtn.titleLabel.font = [UIFont systemFontOfSize:15];
    [_masterBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [_masterBtn addTarget:self action:@selector(onMaster) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:_masterBtn];

    _cfgBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _cfgBtn.frame = CGRectMake(188, 6, 34, 26);
    [_cfgBtn setTitle:@"⚙" forState:UIControlStateNormal];
    _cfgBtn.titleLabel.font = [UIFont systemFontOfSize:15];
    [_cfgBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [_cfgBtn addTarget:self action:@selector(onConfig) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:_cfgBtn];

    _logBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _logBtn.frame = CGRectMake(226, 6, 30, 26);
    [_logBtn setTitle:@"☰" forState:UIControlStateNormal];
    _logBtn.titleLabel.font = [UIFont systemFontOfSize:14];
    [_logBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [_logBtn addTarget:self action:@selector(onLog) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:_logBtn];

    // 整窗点击 = 打开设置（不吞掉按钮的触摸）
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTapWindow:)];
    tap.cancelsTouchesInView = NO;
    [v addGestureRecognizer:tap];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    pan.cancelsTouchesInView = NO;
    [v addGestureRecognizer:pan];

    [w makeKeyAndVisible];
    _window = w;
    _visible = YES;
    [self refresh];
}

- (void)hide { _window.hidden = YES; _visible = NO; }
- (void)toggle { _visible ? [self hide] : [self show]; }

- (void)refresh {
    DDConfig *c = [DDConfig shared];
    NSInteger hooked = [[DDOrderCapture shared] hookedClassCount];
    NSInteger seen = [[DDOrderCapture shared] seenOrderCount];
    NSString *mode = c.masterEnabled ? (c.autoGrabEnabled ? @"自动抢:开" : @"自动抢:关") : @"总开关:关";
    _statusLabel.text = [NSString stringWithFormat:@"%@  已抢:%ld\n钩类:%ld 订单:%ld",
                         mode, (long)c.totalGrab, (long)hooked, (long)seen];
    [_masterBtn setTitle:c.masterEnabled ? @"⏻" : @"⏻" forState:UIControlStateNormal];
    _masterBtn.alpha = c.masterEnabled ? 1.0 : 0.4;
}

- (void)onMaster {
    DDConfig *c = [DDConfig shared];
    c.masterEnabled = !c.masterEnabled;
    [c save];
    [self refresh];
    [DDConfig log:@"master=%d", c.masterEnabled];
}

- (void)onConfig {
    [[NSNotificationCenter defaultCenter] postNotificationName:@"DDGrabOpenConfig" object:nil];
}

- (void)onTapWindow:(UITapGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateEnded) [self onConfig];
}

- (void)onLog {
    NSArray *logs = [DDConfig recentLogs];
    NSString *text = logs.count ? [logs componentsJoinedByString:@"\n"] : @"(无日志)";
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"运行日志"
                                                             message:text
                                                      preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"复制" style:UIAlertActionStyleDefault handler:^(UIAlertAction *_) {
        [UIPasteboard generalPasteboard].string = text;
    }]];
    UIViewController *root = _window.rootViewController;
    while (root.presentedViewController) root = root.presentedViewController;
    [root presentViewController:a animated:YES completion:nil];
}

- (void)onPan:(UIPanGestureRecognizer *)g {
    UIView *w = _window;
    CGPoint t = [g translationInView:w];
    CGPoint center = w.center;
    center.x += t.x; center.y += t.y;
    w.center = center;
    [g setTranslation:CGPointZero inView:w];
}

@end
