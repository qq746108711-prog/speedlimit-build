// DDOrderCapture.m
//
// 捕获策略（不依赖头文件，全部运行时解析）：
//  1) 找到 DriverOrderComingReq / DriverNewOrderComingReq / DriverOrderDetail /
//     DriverGrabOrderReq 等订单模型类；
//  2) 对“对象类型”属性的 setter 做方法交换：先调用原实现（保证 App 行为不变），
//     再把值记录进 _orders[oid]；
//  3) 找到 HMRequest（Hummer 网络桥）里像“发送请求”的方法并打印，便于人工确认；
//  4) 发现新 oid 时回调给自动抢单模块。

#import "DDOrderCapture.h"
#import "DDRuntime.h"
#import "DDConfig.h"
#import <objc/runtime.h>

@interface DDOrderCapture ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableDictionary *> *orders;
@property (nonatomic, strong) void (^handler)(NSDictionary *);
@property (nonatomic, strong) dispatch_queue_t queue;
@property (nonatomic, strong) NSMutableSet<NSString *> *seenOids;
@property (nonatomic, strong) NSMutableSet<NSString *> *hookedClasses;
@end

@implementation DDOrderCapture

+ (instancetype)shared {
    static DDOrderCapture *i = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ i = [[self alloc] init]; });
    return i;
}

- (instancetype)init {
    if (self = [super init]) {
        _orders = [NSMutableDictionary dictionary];
        _seenOids = [NSMutableSet set];
        _hookedClasses = [NSMutableSet set];
        _queue = dispatch_queue_create("com.dd.grab.capture", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (void)setOnNewOrder:(void (^)(NSDictionary *))handler { self.handler = handler; }

- (NSArray<NSDictionary *> *)pendingOrders {
    __block NSArray *out = nil;
    dispatch_sync(_queue, ^{ out = [_orders allValues]; });
    return out ?: @[];
}

- (void)removePending:(NSString *)oid {
    dispatch_async(_queue, ^{ [_orders removeObjectForKey:oid]; });
}

- (void)install {
    // 1) 精确类名
    NSArray *exact = @[@"DriverOrderComingReq", @"DriverNewOrderComingReq",
                       @"DriverOrderDetail", @"DriverGrabOrderReq",
                       @"TaxiDriverOrderComingReq"];
    for (NSString *name in exact) {
        [self hookOrderModelClass:name];
    }
    // 2) 兜底：凡是名字里带 OrderComing / OrderDetail / GrabOrder 的类都挂上
    for (NSString *key in @[@"OrderComing", @"OrderDetail", @"GrabOrder"]) {
        for (Class c in [DDRuntime dd_classesNamed:key]) {
            if (![_hookedClasses containsObject:NSStringFromClass(c)]) {
                [self hookClassInstance:c];
            }
        }
    }
    [self enumerateNetworkBridge];
    [DDConfig log:@"order capture installed: hooked=%ld seen=%ld", (long)self.hookedClassCount, (long)self.seenOrderCount];
}

- (NSInteger)hookedClassCount { return (NSInteger)_hookedClasses.count; }
- (NSInteger)seenOrderCount    { return (NSInteger)_seenOids.count; }

- (NSString *)diagnostics {
    NSMutableArray *lines = [NSMutableArray array];
    [lines addObject:[NSString stringWithFormat:@"已挂钩类: %ld", (long)self.hookedClassCount]];
    [lines addObject:[NSString stringWithFormat:@"已见订单: %ld", (long)self.seenOrderCount]];
    [lines addObject:[NSString stringWithFormat:@"HMRequest: %@", [DDRuntime dd_class:@"HMRequest"] ? @"存在" : @"未找到"]];
    for (NSString *n in @[@"DriverOrderComingReq", @"DriverNewOrderComingReq",
                          @"DriverOrderDetail", @"DriverGrabOrderReq",
                          @"TaxiDriverOrderComingReq"]) {
        [lines addObject:[NSString stringWithFormat:@"%@: %@", n, [DDRuntime dd_class:n] ? @"存在" : @"未找到"]];
    }
    return [lines componentsJoinedByString:@"\n"];
}

#pragma mark - 模型属性挂钩

- (void)hookOrderModelClass:(NSString *)name {
    Class cls = [DDRuntime dd_class:name];
    if (!cls) { [DDConfig log:@"model %@ not found", name]; return; }
    [self hookClassInstance:cls];
}

- (void)hookClassInstance:(Class)cls {
    if (!cls) return;
    NSString *cn = NSStringFromClass(cls);
    if ([_hookedClasses containsObject:cn]) return;
    [_hookedClasses addObject:cn];
    NSArray *props = [DDRuntime dd_propertyNamesOf:cls];
    NSInteger n = 0;
    for (NSString *p in props) {
        if ([self hookObjectSetterForProperty:p class:cls]) n++;
    }
    [DDConfig log:@"hooked %@ (%ld object setters)", cn, (long)n];
}

// 只挂钩形如 v@:@ 的 setter（对象参数），避免标量参数 + performSelector 崩溃
- (BOOL)hookObjectSetterForProperty:(NSString *)prop class:(Class)cls {
    if (prop.length == 0) return NO;
    NSString *cap = [[prop substringToIndex:1] uppercaseString];
    if (prop.length > 1) cap = [cap stringByAppendingString:[prop substringFromIndex:1]];
    NSString *setter = [NSString stringWithFormat:@"set%@:", cap];
    SEL sel = NSSelectorFromString(setter);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return NO;
    const char *enc = method_getTypeEncoding(m);
    if (!enc || strlen(enc) < 4) return NO;
    // 期望 v@:@  （有时是 v@:B 等，跳过）
    if (!(enc[0] == 'v' && enc[1] == '@' && enc[2] == ':' && enc[3] == '@')) return NO;

    SEL alt = NSSelectorFromString([NSString stringWithFormat:@"dd_orig_set%@:", cap]);
    if (class_getInstanceMethod(cls, alt)) return NO;

    __weak typeof(self) weakSelf = self;
    __block IMP origHolder = NULL;   // __block：block 内可见赋值
    id block = ^(id selfObj, id value) {
        // 1) 直接调原 setter 实现（避免 performSelector 的 -Warc-performSelector-leaks）
        if (origHolder) ((void (*)(id, SEL, id))origHolder)(selfObj, alt, value);
        // 2) 记录
        [weakSelf storeValue:value forKey:prop onObject:selfObj];
    };
    IMP newImp = imp_implementationWithBlock(block);
    IMP prev = class_replaceMethod(cls, sel, newImp, enc);
    if (!prev) return NO;
    origHolder = prev;
    if (!class_addMethod(cls, alt, prev, enc)) return NO;
    return YES;
}

- (void)storeValue:(id)value forKey:(NSString *)key onObject:(id)obj {
    if (!obj) return;
    @try {
        NSString *oid = nil;
        @try { id v = [obj valueForKey:@"oid"]; if ([v isKindOfClass:[NSString class]]) oid = v; } @catch (__unused NSException *e) {}
        if (!oid) { @try { id v = [obj valueForKey:@"orderId"]; if ([v isKindOfClass:[NSString class]]) oid = v; } @catch (__unused NSException *e) {} }
        if (!oid) return;

        id store = value;
        if ([value isKindOfClass:[NSArray class]]) store = @([value count]);
        else if ([value isKindOfClass:[NSDictionary class]]) store = @([value count]);
        else if (!value) store = [NSNull null];

        dispatch_async(_queue, ^{
            NSMutableDictionary *rec = self->_orders[oid];
            if (!rec) { rec = [NSMutableDictionary dictionary]; self->_orders[oid] = rec; }
            rec[key] = store;
            [self maybeNotify:oid];
        });
    } @catch (__unused NSException *e) {}
}

- (void)maybeNotify:(NSString *)oid {
    if (!oid || [_seenOids containsObject:oid]) return;
    NSMutableDictionary *rec = _orders[oid];
    if (!rec || rec.count < 3) return;   // 字段还不够，等下一次
    [_seenOids addObject:oid];
    void (^h)(NSDictionary *) = self.handler;
    if (h) {
        NSDictionary *copy = [rec copy];
        dispatch_async(dispatch_get_main_queue(), ^{ h(copy); });
    }
}

#pragma mark - 网络桥观察

- (void)enumerateNetworkBridge {
    Class cls = [DDRuntime dd_class:@"HMRequest"];
    if (!cls) { [DDConfig log:@"HMRequest not found"]; return; }
    [DDConfig log:@"HMRequest methods:"];
    for (NSString *name in [DDRuntime dd_instanceMethodsOf:cls]) {
        [DDConfig log:@"  - %@", name];
    }
}

@end
