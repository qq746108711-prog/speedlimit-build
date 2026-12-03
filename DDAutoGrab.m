// DDAutoGrab.m
#import "DDAutoGrab.h"
#import "DDRuntime.h"
#import "DDConfig.h"
#import "DDFilterEngine.h"
#import <objc/runtime.h>

static NSTimeInterval gLastGrab = 0;

@implementation DDAutoGrab

+ (instancetype)shared {
    static DDAutoGrab *i = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ i = [[self alloc] init]; });
    return i;
}

- (void)install {
    [self hookListenRequest];
    [DDConfig log:@"auto grab installed"];
}

#pragma mark - 1) 篡改听单请求：强制 autoGrabFlag=1 + 注入偏好
//   原生模型：TaxiDriverOrderComingReq{autoGrabFlag, preferDistance, preferLongitude,
//   preferLatitude, preferStartTime, preferToTime, listenNearHome, goHome, busy, carpool, fastcarSw}
- (void)hookListenRequest {
    Class cls = [DDRuntime dd_class:@"TaxiDriverOrderComingReq"];
    if (!cls) { [DDConfig log:@"TaxiDriverOrderComingReq not found"]; return; }
    for (NSString *prop in @[@"autoGrabFlag", @"preferDistance", @"preferLongitude",
                             @"preferLatitude", @"preferStartTime", @"preferToTime",
                             @"listenNearHome", @"goHome", @"busy", @"carpool", @"fastcarSw"]) {
        [self forceScalarProperty:prop class:cls];
    }
}

- (void)forceScalarProperty:(NSString *)prop class:(Class)cls {
    if (prop.length == 0) return;
    NSString *cap = [[prop substringToIndex:1] uppercaseString];
    if (prop.length > 1) cap = [cap stringByAppendingString:[prop substringFromIndex:1]];
    SEL sel = NSSelectorFromString([NSString stringWithFormat:@"set%@:", cap]);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    const char *enc = method_getTypeEncoding(m);
    if (!enc || strlen(enc) < 4) return;
    if (enc[3] == '@') return;              // 对象 setter 交给 DDOrderCapture

    char t = enc[3];
    BOOL isFloat = (t == 'd' || t == 'f' || t == 'D');
    BOOL isInt = (t == 'i' || t == 'I' || t == 'l' || t == 'L' || t == 'q' || t == 'Q' ||
                  t == 's' || t == 'S' || t == 'c' || t == 'C' || t == 'B');
    if (!isFloat && !isInt) return;

    SEL alt = NSSelectorFromString([NSString stringWithFormat:@"dd_orig_set%@:", cap]);
    if (class_getInstanceMethod(cls, alt)) return;

    __weak typeof(self) weakSelf = self;
    const char *typeEnc = enc;
    id block = isFloat
        ? (id)^void(id selfObj, double v) {
              DDConfig *c = [DDConfig shared];
              double forced = [weakSelf forcedDoubleFor:prop original:v config:c];
              @try {
                  NSInvocation *inv = [NSInvocation invocationWithMethodSignature:
                                       [NSMethodSignature signatureWithObjCTypes:typeEnc]];
                  [inv setTarget:selfObj];
                  [inv setSelector:alt];
                  [inv setArgument:&forced atIndex:2];
                  [inv invoke];
              } @catch (__unused NSException *e) {}
          }
        : (id)^void(id selfObj, long long v) {
              DDConfig *c = [DDConfig shared];
              long long forced = [weakSelf forcedIntegerFor:prop original:v config:c];
              @try {
                  NSInvocation *inv = [NSInvocation invocationWithMethodSignature:
                                       [NSMethodSignature signatureWithObjCTypes:typeEnc]];
                  [inv setTarget:selfObj];
                  [inv setSelector:alt];
                  [inv setArgument:&forced atIndex:2];
                  [inv invoke];
              } @catch (__unused NSException *e) {}
          };
    IMP origImp = class_replaceMethod(cls, sel, imp_implementationWithBlock(block), enc);
    if (origImp) class_addMethod(cls, alt, origImp, enc);
}

- (double)forcedDoubleFor:(NSString *)prop original:(double)v config:(DDConfig *)c {
    if ([prop isEqualToString:@"preferDistance"]) {
        double km = c.currentRule.maxDistanceKm;
        return km > 0 ? km * 1000.0 : 0;
    }
    if ([prop isEqualToString:@"preferLongitude"] || [prop isEqualToString:@"preferLatitude"]) return 0;
    return v;
}

- (long long)forcedIntegerFor:(NSString *)prop original:(long long)v config:(DDConfig *)c {
    if ([prop isEqualToString:@"autoGrabFlag"]) return c.autoGrabEnabled ? 1 : 0;
    if ([prop isEqualToString:@"preferStartTime"] || [prop isEqualToString:@"preferToTime"]) return 0;
    if ([prop isEqualToString:@"listenNearHome"] || [prop isEqualToString:@"goHome"] ||
        [prop isEqualToString:@"busy"] || [prop isEqualToString:@"carpool"] ||
        [prop isEqualToString:@"fastcarSw"]) return 0;
    return v;
}


#pragma mark - 2) 命中订单 → 抢单

- (void)handleOrder:(NSDictionary *)order {
    DDConfig *c = [DDConfig shared];
    if (!c.masterEnabled) return;

    NSString *oid = ([DDFilterEngine dd_string:order[@"oid"]] ? [DDFilterEngine dd_string:order[@"oid"]] : [DDFilterEngine dd_string:order[@"orderId"]]);
    if (!oid) return;

    NSString *reason = nil;
    BOOL ok = [[DDFilterEngine shared] acceptOrder:order rule:c.currentRule reason:&reason];
    [DDConfig log:@"order %@ : %@ (%@)", oid, ok ? @"ACCEPT" : @"skip", reason ? reason : @"-"];

    [self showToast:[NSString stringWithFormat:@"%@ %@ (%@)", ok ? @"✅" : @"⛔", oid, reason ? reason : @"-"]];

    if (!ok || !c.autoGrabEnabled) return;

    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - gLastGrab < c.currentRule.grabInterval) return;
    gLastGrab = now;

    BOOL sent = [self sendAcceptOrder:order];
    if (!sent) sent = [self tapGrabButton];
    if (sent) {
        c.totalGrab++;
        [c save];
        [DDConfig log:@"grab fired for %@", oid];
    }
}

#pragma mark - 3) 发送抢单请求

- (BOOL)sendAcceptOrder:(NSDictionary *)order {
    // 方案 A：走 Hummer 网络桥 HMRequest（需要目标方法签名，见 README）
    // 这里用运行时按名探测常见签名，命中即调用。
    Class cls = [DDRuntime dd_class:@"HMRequest"];
    if (!cls) return NO;

    NSString *oid = ([DDFilterEngine dd_string:order[@"oid"]] ? [DDFilterEngine dd_string:order[@"oid"]] : [DDFilterEngine dd_string:order[@"orderId"]]);
    NSString *uid = [DDConfig shared].boundRiderId ? [DDConfig shared].boundRiderId : @"";
    NSNumber *lat = @0, *lng = @0;
    // 取订单起点作为抢单位置（与 App 行为一致：用当前定位）
    lat = (order[@"fromLat"] ? order[@"fromLat"] : (order[@"startLat"] ? order[@"startLat"] : @0));
    lng = (order[@"fromLng"] ? order[@"fromLng"] : (order[@"startLng"] ? order[@"startLng"] : @0));

    NSDictionary *params = @{
        @"did": uid,
        @"lat": lat,
        @"lng": lng,
        @"oid": oid,
        @"acceptLimitFlag": @YES,
        @"acceptOrderType": @1,
        @"serviceMode": order[@"serviceMode"] ? order[@"serviceMode"] : @0,
        @"driverAcceptBargain": @0,
        @"distanceCheck": @0,
        @"tripId": order[@"tripId"] ? order[@"tripId"] : @""
    };
    NSDictionary *req = @{ @"apiName": @"freight.o.d.acceptOrder", @"apiVersion": @"1.0.0", @"params": params };

    // 常见候选：xxxWithRequest / post / sendRequest，参数中含 NSDictionary
    NSArray<NSString *> *cands = @[
        @"postRequest:success:fail:", @"post:success:fail:", @"sendRequest:success:fail:",
        @"requestWithParameters:success:fail:", @"sendWithParameters:",
        @"enqueueRequest:completion:", @"sendRequest:", @"post:"
    ];
    for (NSString *name in cands) {
        SEL s = NSSelectorFromString(name);
        if (![cls instancesRespondToSelector:s]) continue;
        // 找一个活着的实例：Hummer 一般用单例/共享队列。这里尝试 sharedInstance 类方法
        id inst = nil;
        for (NSString *sing in @[@"sharedInstance", @"shared", @"sharedRequest", @"sharedManager", @"defaultInstance"]) {
            SEL ss = NSSelectorFromString(sing);
            if ([cls respondsToSelector:ss]) { inst = [DDRuntime dd_call:cls selector:sing args:@[]]; if (inst) break; }
        }
        if (!inst) continue;
        id ret = [DDRuntime dd_call:inst selector:name args:@[req, [NSNull null], [NSNull null]]];
        [DDConfig log:@"acceptOrder via HMRequest %@ -> %@", name, ret ? ret : @"(void)"];
        return YES;
    }
    return NO;
}

#pragma mark - 4) 兜底：UI 模拟点击

- (BOOL)tapGrabButton {
    NSArray<NSString *> *labels = @[@"立即抢", @"抢单", @"接单", @"抢", @"立即接单", @"抢到此单", @"确认抢单"];
    UIWindow *win = [UIApplication sharedApplication].keyWindow;
    UIView *hit = [self findView:win withLabels:labels];
    if (!hit) return NO;
    CGPoint p = CGPointMake(CGRectGetMidX(hit.bounds), CGRectGetMidY(hit.bounds));
    CGPoint w = [hit convertPoint:p toView:win];
    [self tapAt:w inWindow:win];
    [DDConfig log:@"tap fallback on %@", NSStringFromClass([hit class])];
    return YES;
}

- (UIView *)findView:(UIView *)v withLabels:(NSArray<NSString *> *)labels {
    if (!v) return nil;
    if ([v isKindOfClass:[UIButton class]] || [v isKindOfClass:[UILabel class]] || [v isKindOfClass:[UITextView class]]) {
        NSString *t = nil;
        if ([v isKindOfClass:[UIButton class]]) {
            t = [(UIButton *)v currentTitle];
            if (!t) t = [[(UIButton *)v titleLabel] text];
        } else if ([v isKindOfClass:[UILabel class]]) {
            t = [(UILabel *)v text];
        } else {
            t = [(UITextView *)v text];
        }
        if (t.length) {
            for (NSString *L in labels) {
                if ([t rangeOfString:L options:NSCaseInsensitiveSearch].location != NSNotFound) return v;
            }
        }
    }
    for (UIView *s in v.subviews) {
        UIView *r = [self findView:s withLabels:labels];
        if (r) return r;
    }
    return nil;
}

- (void)tapAt:(CGPoint)point inWindow:(UIWindow *)win {
    // 用 UIEvent 私有构造会被拒；这里改用-mostView 的 actionsForTarget 触发
    UIView *target = [win hitTest:point withEvent:nil];
    if (!target) return;
    // 优先走 accessible activation
    if ([target isKindOfClass:[UIControl class]]) {
        [(UIControl *)target sendActionsForControlEvents:UIControlEventTouchUpInside];
        return;
    }
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, nil);
    if ([target respondsToSelector:@selector(accessibilityElement)]) {
        [target accessibilityActivate];
    }
}

#pragma mark - 5) 提示

- (void)showToast:(NSString *)text {
    static dispatch_once_t once;
    static UILabel *toast = nil;
    dispatch_once(&once, ^{
        toast = [[UILabel alloc] init];
        toast.backgroundColor = [UIColor colorWithWhite:0 alpha:0.8];
        toast.textColor = [UIColor whiteColor];
        toast.font = [UIFont systemFontOfSize:13];
        toast.numberOfLines = 0;
        toast.textAlignment = NSTextAlignmentCenter;
        toast.layer.cornerRadius = 8;
        toast.clipsToBounds = YES;
    });
    if (!text.length) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *win = [UIApplication sharedApplication].keyWindow;
        toast.text = text;
        [toast sizeToFit];
        CGRect f = toast.frame;
        f.size.width += 24; f.size.height += 16;
        toast.frame = f;
        toast.center = CGPointMake(win.bounds.size.width / 2, win.bounds.size.height * 0.22);
        [win addSubview:toast];
        [UIView animateWithDuration:1.6 delay:0.9 options:UIViewAnimationOptionCurveEaseIn animations:^{
            toast.alpha = 0;
        } completion:^(BOOL done) { [toast removeFromSuperview]; toast.alpha = 1; }];
    });
}

@end
