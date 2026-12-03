// DDLocationSpoofer.m
//
// 默认关闭。开启后：
//   - hook CLLocationManager 的 location / startUpdatingLocation / delegate 回调，
//     把对外上报的坐标替换为设定坐标；
//   - hook DiDi 定位链（OSCGPSDispatch / CCGPSDataProviderProtocol 的常用方法）做二次覆盖。
// 注意：仅修改“App 对外上报/展示的坐标”，不修改系统定位。

#import "DDLocationSpoofer.h"
#import "DDRuntime.h"
#import "DDConfig.h"
#import <objc/runtime.h>

static CLLocation *gFakeLocation = nil;

@implementation DDLocationSpoofer

+ (instancetype)shared {
    static DDLocationSpoofer *i = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ i = [[self alloc] init]; });
    return i;
}

- (void)install {
    [self hookCLLocationManager];
    [self hookDiDiLocationChain];
    [DDConfig log:@"location spoofer installed (inactive by default)"];
}

- (void)setFakeCoordinate:(CLLocationCoordinate2D)coord {
    _active = YES;
    _fakeCoordinate = coord;
    gFakeLocation = [[CLLocation alloc] initWithCoordinate:coord altitude:0
                                          horizontalAccuracy:5 verticalAccuracy:5
                                                 timestamp:[NSDate date]];
}

- (void)clear { gFakeLocation = nil; _active = NO; }

- (BOOL)active {
    return _active && [DDConfig shared].fakeLocEnabled && gFakeLocation != nil;
}

#pragma mark - CLLocationManager

- (void)hookCLLocationManager {
    Class cls = [DDRuntime dd_class:@"CLLocationManager"];
    if (!cls) return;

    // 1) - (CLLocation *)location
    SEL locSel = @selector(location);
    Method lm = class_getInstanceMethod(cls, locSel);
    if (lm) {
        __weak typeof(self) weakSelf = self;
        IMP newImp = imp_implementationWithBlock(^id(id selfObj) {
            if (weakSelf.active) return gFakeLocation;
            return ((id (*)(id, SEL))method_getImplementation(lm))(selfObj, locSel);
        });
        method_setImplementation(lm, newImp);
    }

    // 2) delegate 回调：CLLocationManagerDelegate 是协议，实际宿主 delegate 类各不相同，
    //    用“方法名包含 didUpdateLocations 的类”批量替换。
    for (Class c in [DDRuntime dd_classesNamed:@"Location"]) {
        [self hookDelegateClass:c];
    }
}

- (void)hookDelegateClass:(Class)c {
    unsigned n = 0;
    Method *ms = class_copyMethodList(c, &n);
    if (!ms) return;
    for (unsigned i = 0; i < n; i++) {
        SEL sel = method_getName(ms[i]);
        NSString *name = NSStringFromSelector(sel);
        if ([name rangeOfString:@"didUpdateLocations" options:NSCaseInsensitiveSearch].location == NSNotFound &&
            [name rangeOfString:@"didUpdateToLocation" options:NSCaseInsensitiveSearch].location == NSNotFound) continue;
        __weak typeof(self) weakSelf = self;
        IMP orig = method_getImplementation(ms[i]);
        IMP newImp = imp_implementationWithBlock(^void(id selfObj, id manager, id locs) {
            if (weakSelf.active) {
                // 用假坐标替换数组
                if ([locs isKindOfClass:[NSArray class]]) {
                    locs = @[gFakeLocation];
                }
            }
            ((void (*)(id, SEL, id, id))orig)(selfObj, sel, manager, locs);
        });
        method_setImplementation(ms[i], newImp);
    }
    free(ms);
}

#pragma mark - DiDi 定位链

- (void)hookDiDiLocationChain {
    // DiDi 常见定位类：OSCGPSDispatch / OSCGPSBizDataProvider / OSCGpsAcc /
    // CCGPSDataProviderProtocol 的实现 / BNLKLocationManager / EDBaiduMapView
    for (NSString *name in @[@"OSCGPSDispatch", @"OSCGPSBizDataProvider", @"OSCGpsAcc",
                             @"BNLKLocationManager", @"EDBaiduMapView"]) {
        Class c = [DDRuntime dd_class:name];
        if (!c) continue;
        [self hookLocationProviders:c];
    }
}

- (void)hookLocationProviders:(Class)c {
    unsigned n = 0;
    Method *ms = class_copyMethodList(c, &n);
    if (!ms) return;
    for (unsigned i = 0; i < n; i++) {
        SEL sel = method_getName(ms[i]);
        NSString *s = NSStringFromSelector(sel);
        if ([s rangeOfString:@"location" options:NSCaseInsensitiveSearch].location == NSNotFound &&
            [s rangeOfString:@"Location" options:NSCaseInsensitiveSearch].location == NSNotFound) continue;
        if ([s hasPrefix:@"set"] || [s hasPrefix:@"_"]) continue;
        __weak typeof(self) weakSelf = self;
        const char *enc = method_getTypeEncoding(ms[i]);
        if (!enc || enc[0] != '@') continue;    // 只处理返回对象的方法
        IMP orig = method_getImplementation(ms[i]);
        IMP newImp = imp_implementationWithBlock(^id(id selfObj) {
            id v = ((id (*)(id, SEL))orig)(selfObj, sel);
            if (weakSelf.active && v) {
                if ([v isKindOfClass:[CLLocation class]]) return gFakeLocation;
                @try {
                    if ([v respondsToSelector:@selector(setLatitude:)] ) {
                        [(id)v setValue:@(weakSelf.fakeCoordinate.latitude) forKey:@"latitude"];
                        [(id)v setValue:@(weakSelf.fakeCoordinate.longitude) forKey:@"longitude"];
                        [(id)v setValue:@(weakSelf.fakeCoordinate.latitude) forKey:@"lat"];
                        [(id)v setValue:@(weakSelf.fakeCoordinate.longitude) forKey:@"lng"];
                    }
                } @catch (__unused NSException *e) {}
            }
            return v;
        });
        method_setImplementation(ms[i], newImp);
    }
    free(ms);
}

@end
