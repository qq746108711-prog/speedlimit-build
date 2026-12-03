// DDFloatWindow.m
#import "DDFloatWindow.h"
#import "DDConfig.h"

@interface DDFloatWindow () <UIGestureRecognizerDelegate>
@property (nonatomic, strong, readwrite) UIWindow *window;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) NSArray<NSString *> *rows;
@end

@implementation DDFloatWindow

+ (instancetype)shared {
    static DDFloatWindow *i = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ i = [[self alloc] init]; });
    return i;
}

- (void)show {
    if (_window) { _window.hidden = NO; _visible = YES; return; }
    UIWindow *w = [[UIWindow alloc] initWithFrame:CGRectMake(12, 140, 190, 46)];
    w.windowLevel = UIWindowLevelAlert + 10;
    w.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.86];
    w.layer.cornerRadius = 10;
    w.clipsToBounds = YES;

    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(8, 4, 150, 20)];
    l.textColor = [UIColor whiteColor];
    l.font = [UIFont boldSystemFontOfSize:12];
    l.text = @"滴滴抢单";
    [w addSubview:l];
    _statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(8, 24, 174, 18)];
    _statusLabel.textColor = [UIColor colorWithRed:0.4 green:1 blue:0.5 alpha:1];
    _statusLabel.font = [UIFont systemFontOfSize:11];
    _statusLabel.numberOfLines = 2;
    [w addSubview:_statusLabel];

    UIButton *cfg = [UIButton buttonWithType:UIButtonTypeSystem];
    cfg.frame = CGRectMake(150, 4, 32, 20);
    [cfg setTitle:@"⚙" forState:UIControlStateNormal];
    [cfg setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [cfg addTarget:self action:@selector(onConfig) forControlEvents:UIControlEventTouchUpInside];
    [w addSubview:cfg];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    [w addGestureRecognizer:pan];

    w.rootViewController = [UIViewController new];
    w.rootViewController.view.backgroundColor = [UIColor clearColor];
    [w makeKeyAndVisible];
    _window = w;
    _visible = YES;
    [self refresh];
}

- (void)hide { _window.hidden = YES; _visible = NO; }
- (void)toggle { _visible ? [self hide] : [self show]; }

- (void)refresh {
    DDConfig *c = [DDConfig shared];
    _statusLabel.text = [NSString stringWithFormat:@"%@ 方案:%@\n已抢:%ld",
                         c.masterEnabled ? (c.autoGrabEnabled ? @"自动抢单:开" : @"自动抢单:关") : @"总开关:关",
                         c.currentRule.name ?: @"-", (long)c.totalGrab];
}

- (void)onConfig {
    [self refresh];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"DDGrabOpenConfig" object:nil];
}

- (void)onPan:(UIPanGestureRecognizer *)g {
    UIWindow *w = _window;
    CGPoint t = [g translationInView:w];
    CGPoint center = w.center;
    center.x += t.x; center.y += t.y;
    w.center = center;
    [g setTranslation:CGPointZero inView:w];
}

@end
