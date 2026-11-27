// 蜂鸟众包 · 限速模块（独立开关）
//   ① 所有 CLLocation.speed 被夹到 40 km/h 以内
//   ② 位置回调按 40 km/h 的节奏节流：App 若自己用坐标算速度，也算不出 40 以上
//   ③ 屏幕左上角一个可拖动的独立开关，随时开关，状态持久化

#import <UIKit/UIKit.h>
#import <CoreLocation/CoreLocation.h>
#import <objc/runtime.h>

static NSString *const kEnabledKey = @"SL.SpeedLimit.Enabled";
static NSString *const kKmhKey     = @"SL.SpeedLimit.Kmh";

static BOOL SLEnalbed(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:kEnabledKey] == nil) return YES;
    return [d boolForKey:kEnabledKey];
}

static double SLLimitKmh(void) {
    double v = [[NSUserDefaults standardUserDefaults] doubleForKey:kKmhKey];
    return (v > 5 && v < 200) ? v : 40.0;
}

static inline double SL_LimitMps(void) { return SLLimitKmh() / 3.6; }

// -1 表示无效速度，不能动
static inline CLLocationSpeed SLClamp(CLLocationSpeed s) {
    if (!SLEnalbed() || s < 0) return s;
    double limit = SL_LimitMps();
    return (s > limit) ? (CLLocationSpeed)limit : s;
}

#pragma mark - ① 速度属性

%hook CLLocation
- (CLLocationSpeed)speed {
    return SLClamp(%orig);
}
- (id)valueForKey:(NSString *)key {
    id v = %orig;
    if ([key isEqualToString:@"speed"]) return @(SLClamp([v doubleValue]));
    return v;
}
%end

#pragma mark - ② 坐标节流（代理）

@interface SLDelegateProxy : NSProxy
@property (nonatomic, weak) id target;
@property (nonatomic, strong) CLLocation *lastDelivered;
@end

@implementation SLDelegateProxy

- (instancetype)initWithTarget:(id)target {
    self.target = target;
    return self;
}

- (BOOL)respondsToSelector:(SEL)sel {
    if (sel == @selector(locationManager:didUpdateLocations:)) return YES;
    return [self.target respondsToSelector:sel];
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    NSMethodSignature *sig = [self.target methodSignatureForSelector:sel];
    if (sig) return sig;
    if (sel == @selector(locationManager:didUpdateLocations:)) {
        return [NSMethodSignature signatureWithObjCTypes:"v@:@@"];
    }
    return nil;
}

- (void)forwardInvocation:(NSInvocation *)inv {
    if (inv.selector != @selector(locationManager:didUpdateLocations:)) {
        if ([self.target respondsToSelector:inv.selector]) [inv invokeWithTarget:self.target];
        return;
    }

    __unsafe_unretained CLLocationManager *manager = nil;
    __unsafe_unretained NSArray *locations = nil;
    [inv getArgument:&manager atIndex:2];
    [inv getArgument:&locations atIndex:3];

    if (!SLEnalbed() || locations.count == 0) {
        self.lastDelivered = locations.lastObject;
        [inv invokeWithTarget:self.target];
        return;
    }

    NSMutableArray<CLLocation *> *out = [NSMutableArray array];
    double limit = SL_LimitMps();

    for (CLLocation *loc in locations) {
        CLLocation *last = self.lastDelivered;
        if (!last) { [out addObject:loc]; self.lastDelivered = loc; continue; }

        NSTimeInterval dt = [loc.timestamp timeIntervalSinceDate:last.timestamp];
        CLLocationDistance dist = [loc distanceFromLocation:last];

        if (dt <= 0) {                       // 时间戳异常，直接换成上一帧
            [out addObject:last];
            continue;
        }

        double implied = dist / dt;          // 由坐标推出来的速度
        if (implied <= limit) {              // 没超速，原样放行
            [out addObject:loc];
            self.lastDelivered = loc;
            continue;
        }

        // 超速：沿原方向只走「40km/h × dt」这么远，伪造一个合规点
        double allowed = limit * dt;
        double ratio = allowed / dist;

        CLLocationCoordinate2D a = last.coordinate, b = loc.coordinate;
        CLLocationCoordinate2D mid;
        mid.latitude  = a.latitude  + (b.latitude  - a.latitude)  * ratio;
        mid.longitude = a.longitude + (b.longitude - a.longitude) * ratio;

        CLLocation *fake = [[CLLocation alloc] initWithCoordinate:mid
                                                         altitude:loc.altitude
                                               horizontalAccuracy:loc.horizontalAccuracy
                                                 verticalAccuracy:loc.verticalAccuracy
                                                           course:loc.course
                                                            speed:limit
                                                        timestamp:loc.timestamp];
        [out addObject:fake];
        self.lastDelivered = fake;
    }

    NSArray *deliver = out;
    [inv setArgument:&deliver atIndex:3];
    [inv invokeWithTarget:self.target];
}

- (BOOL)isKindOfClass:(Class)aClass { return [self.target isKindOfClass:aClass]; }
- (Class)class { return [self.target class]; }
- (NSString *)description { return [self.target description]; }
- (void)forwardingTargetForSelector:(SEL)sel {
    return [self.target respondsToSelector:sel] ? self.target : nil;
}

@end

static char kProxyKey;

%hook CLLocationManager
- (void)setDelegate:(id<CLLocationManagerDelegate>)delegate {
    if (!SLEnalbed() || delegate == nil) {
        objc_setAssociatedObject(self, &kProxyKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        %orig(delegate);
        return;
    }
    if ([delegate isKindOfClass:[SLDelegateProxy class]]) { %orig(delegate); return; }

    SLDelegateProxy *existing = objc_getAssociatedObject(self, &kProxyKey);
    if (existing && existing.target == delegate) { %orig((id<CLLocationManagerDelegate>)existing); return; }

    SLDelegateProxy *proxy = [[SLDelegateProxy alloc] initWithTarget:delegate];
    objc_setAssociatedObject(self, &kProxyKey, proxy, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig((id<CLLocationManagerDelegate>)proxy);
}
%end

#pragma mark - ③ 悬浮开关

static UIWindow *gWindow = nil;
static UISwitch *gSwitch = nil;
static UILabel  *gLabel  = nil;
static id        gTarget  = nil;

static UIWindowScene *SLActiveScene(void) {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if ([s isKindOfClass:[UIWindowScene class]] &&
            s.activationState == UISceneActivationStateForegroundActive) {
            return (UIWindowScene *)s;
        }
    }
    return nil;
}

static void SLRefreshLabel(void) {
    gLabel.text = [NSString stringWithFormat:@"限速 %.0f km/h", SLLimitKmh()];
    gLabel.textColor = SLEnalbed() ? [UIColor systemGreenColor] : [UIColor systemGrayColor];
}

static Class SLTargetClass(void) {
    static Class cls = Nil;
    if (cls) return cls;
    cls = objc_allocateClassPair([NSObject class], "SLToggleTarget", 0);

    IMP toggled = imp_implementationWithBlock(^(id _self, UISwitch *sw) {
        [[NSUserDefaults standardUserDefaults] setBool:sw.isOn forKey:kEnabledKey];
        [[NSUserDefaults standardUserDefaults] synchronize];
        SLRefreshLabel();
        UIImpactFeedbackGenerator *h = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [h impactOccurred];
    });
    class_addMethod(cls, @selector(sl_toggled:), toggled, "v@:@");

    IMP pan = imp_implementationWithBlock(^(id _self, UIPanGestureRecognizer *g) {
        UIWindow *w = gWindow;
        CGPoint t = [g translationInView:w.superview];
        w.center = CGPointMake(w.center.x + t.x, w.center.y + t.y);
        [g setTranslation:CGPointZero inView:w.superview];
    });
    class_addMethod(cls, @selector(sl_pan:), pan, "v@:@");

    objc_registerClassPair(cls);
    return cls;
}

static void SLBuildUI(void) {
    if (gWindow) { gWindow.hidden = NO; return; }
    UIWindowScene *scene = SLActiveScene();
    if (!scene) return;

    gTarget = [[SLTargetClass() alloc] init];

    CGFloat w = 172, h = 44;
    gWindow = [[UIWindow alloc] initWithWindowScene:scene];
    gWindow.frame = CGRectMake(16, 140, w, h);
    gWindow.windowLevel = UIWindowLevelAlert + 10;
    gWindow.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.9];
    gWindow.layer.cornerRadius = 12;
    gWindow.layer.masksToBounds = YES;
    gWindow.rootViewController = [UIViewController new];
    gWindow.hidden = NO;

    gLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 0, w - 64, h)];
    gLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [gWindow addSubview:gLabel];

    gSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 54, 7, 51, 31)];
    gSwitch.transform = CGAffineTransformMakeScale(0.78, 0.78);
    gSwitch.on = SLEnalbed();
    [gSwitch addTarget:gTarget action:@selector(sl_toggled:) forControlEvents:UIControlEventValueChanged];
    [gWindow addSubview:gSwitch];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:gTarget action:@selector(sl_pan:)];
    [gWindow addGestureRecognizer:pan];

    SLRefreshLabel();
}

static void SLBuildUIRetry(int left) {
    SLBuildUI();
    if (!gWindow && left > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SLBuildUIRetry(left - 1);
        });
    }
}

%ctor {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SLBuildUIRetry(20);
    });
}
