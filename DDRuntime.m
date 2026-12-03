// DDRuntime.m
#import "DDRuntime.h"
#import <dlfcn.h>

@implementation DDRuntime

+ (nullable Class)dd_class:(NSString *)name {
    return NSClassFromString(name);
}

+ (NSArray<Class> *)dd_classesNamed:(NSString *)substring {
    NSMutableArray *out = [NSMutableArray array];
    unsigned n = 0;
    Class *list = objc_copyClassList(&n);
    if (list) {
        for (unsigned i = 0; i < n; i++) {
            Class c = list[i];
            NSString *nm = NSStringFromClass(c);
            if ([nm rangeOfString:substring options:NSCaseInsensitiveSearch].location != NSNotFound) {
                [out addObject:c];
            }
        }
        free(list);
    }
    return out;
}

+ (NSArray<NSString *> *)dd_instanceMethodsOf:(Class)cls {
    NSMutableArray *out = [NSMutableArray array];
    if (!cls) return out;
    unsigned n = 0;
    Method *ms = class_copyMethodList(cls, &n);
    if (ms) {
        for (unsigned i = 0; i < n; i++) {
            [out addObject:NSStringFromSelector(method_getName(ms[i]))];
        }
        free(ms);
    }
    return out;
}

+ (NSArray<NSString *> *)dd_classMethodsOf:(Class)cls {
    return [self dd_instanceMethodsOf:object_getClass(cls)];
}

+ (NSArray<NSString *> *)dd_propertyNamesOf:(Class)cls {
    NSMutableArray *out = [NSMutableArray array];
    if (!cls) return out;
    unsigned n = 0;
    objc_property_t *ps = class_copyPropertyList(cls, &n);
    if (ps) {
        for (unsigned i = 0; i < n; i++) {
            const char *pn = property_getName(ps[i]);
            if (pn) [out addObject:[NSString stringWithUTF8String:pn]];
        }
        free(ps);
    }
    return out;
}

+ (void)dd_swizzle:(Class)cls sel:(SEL)a with:(SEL)b classMethod:(BOOL)isMeta {
    if (!cls) return;
    Class target = isMeta ? object_getClass(cls) : cls;
    Method ma = class_getInstanceMethod(target, a);
    Method mb = class_getInstanceMethod(target, b);
    if (!ma || !mb) return;
    if (class_addMethod(target, a, method_getImplementation(mb), method_getTypeEncoding(mb))) {
        class_replaceMethod(target, b, method_getImplementation(ma), method_getTypeEncoding(ma));
    } else {
        method_exchangeImplementations(ma, mb);
    }
}

+ (id)dd_call:(id)target selector:(NSString *)sel args:(NSArray *)args {
    SEL s = NSSelectorFromString(sel);
    if (!target || ![target respondsToSelector:s]) return nil;
    NSMethodSignature *sig = [target methodSignatureForSelector:s];
    if (!sig) return nil;
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    [inv setTarget:target];
    [inv setSelector:s];
    for (NSUInteger i = 0; i < args.count && i + 2 < sig.numberOfArguments; i++) {
        id v = args[i];
        if (v == [NSNull null]) v = nil;
        [inv setArgument:&v atIndex:i + 2];
    }
    [inv invoke];
    id ret = nil;
    if (sig.methodReturnLength) {
        void *buf = alloca(sig.methodReturnLength);
        [inv getReturnValue:buf];
        ret = [NSValue valueWithBytes:buf objCType:sig.methodReturnType];
    }
    return ret;
}

+ (void)dd_callVoid:(id)target selector:(NSString *)sel args:(NSArray *)args {
    [self dd_call:target selector:sel args:args];
}

+ (NSDictionary *)dd_dictionaryOfObject:(id)obj {
    if (!obj) return @{};
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    Class cls = [obj class];
    NSArray *props = [self dd_propertyNamesOf:cls];
    for (NSString *p in props) {
        @try {
            id v = [obj valueForKey:p];
            if (v) d[p] = v;
        } @catch (__unused NSException *e) {}
    }
    // 兜底：直接读 Apple 常见订单字段（即使宿主类没声明）
    static NSArray *extra = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        extra = @[
            @"oid", @"orderId", @"order_id", @"broadcastId", @"key",
            @"orderPrice", @"orderFloatPrice", @"dynamicPrice", @"worth_cents",
            @"distance", @"to_dist", @"to_dist_raw", @"from_dist", @"fetch_distance",
            @"fromLat", @"fromLng", @"toLat", @"toLng", @"startLat", @"startLng", @"endLat", @"endLng",
            @"from", @"to", @"fromAddr1", @"toAddr1", @"startPosName", @"endPosName",
            @"bizType", @"orderType", @"carType", @"carTypeName", @"tagList", @"tags",
            @"useTime", @"publishTime", @"predict_ts", @"etaTime", @"tip", @"bonus",
            @"is_transfer", @"isZhipaiOrder", @"orderSource", @"serviceMode", @"tripId",
            @"assignType", @"isFastcar", @"isCarpoll", @"modeType", @"status", @"orderServiceStatus",
            @"priorPush", @"priorPushUpRank", @"historyNum", @"pushToken", @"sendInfo",
            @"important_order_tags", @"convention_order_tags", @"fail_reason", @"remark"
        ];
    });
    for (NSString *k in extra) {
        if (d[k]) continue;
        @try {
            id v = [obj valueForKey:k];
            if (v && [v isKindOfClass:[NSNull class]] == NO) d[k] = v;
        } @catch (__unused NSException *e) {}
    }
    return d;
}

@end
