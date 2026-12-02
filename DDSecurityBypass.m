// DDSecurityBypass.m
//
// 目标：让滴滴的风险/环境检测（DiRiskBase*、OSCRisk、CCSecurityCheck*、
// 以及任何名字含 Jailbreak/Sniffer/Root 的类）返回“干净”结果。
// 做法：运行时扫描类与方法，对命中关键词的**无参 BOOL/NSInteger 返回方法**
// 直接替换为返回 NO/0 的 block；对通用 Enum 返回方法返回 0。
// 原插件的 SecurityGuard 是“检测方”，本模块是“被检测方”的消解，方向相反但必要
//（插件自身也必须不被崩掉：原插件 forceCrash 的坑不能踩）。

#import "DDSecurityBypass.h"
#import "DDRuntime.h"
#import "DDConfig.h"
#import <objc/runtime.h>

static BOOL gInstalled = NO;

@implementation DDSecurityBypass

+ (instancetype)shared {
    static DDSecurityBypass *i = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ i = [[self alloc] init]; });
    return i;
}

- (void)install {
    if (gInstalled) return;
    gInstalled = YES;
    [self bypassDiRisk];
    [self bypassGenericChecks];
    [DDConfig log:@"security bypass installed"];
}

- (NSArray<Class> *)candidateClasses {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *key in @[@"DiRisk", @"OSCRisk", @"Risk", @"Jailbreak", @"Sniffer",
                            @"SecurityCheck", @"AntiCheat", @"Deviceprint", @"Emulator"]) {
        for (Class c in [DDRuntime dd_classesNamed:key]) {
            if (![out containsObject:c]) [out addObject:c];
        }
    }
    return out;
}

- (void)bypassDiRisk {
    for (Class c in [self candidateClasses]) {
        unsigned n = 0;
        Method *ms = class_copyMethodList(c, &n);
        if (!ms) continue;
        for (unsigned i = 0; i < n; i++) {
            SEL sel = method_getName(ms[i]);
            NSString *s = NSStringFromSelector(sel);
            if (![self isDetectionSelector:s]) continue;
            const char *enc = method_getTypeEncoding(ms[i]);
            if (!enc) continue;
            NSString *encS = [NSString stringWithUTF8String:enc];
            NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:enc];
            if (sig.numberOfArguments != 2) continue;   // 只要无参方法
            if ([encS hasPrefix:@"B"] || [encS hasPrefix:@"c"]) {
                method_setImplementation(ms[i], imp_implementationWithBlock(^BOOL(id _s){ return NO; }));
            } else if (strchr("iIlLqQsS", encS[0])) {
                method_setImplementation(ms[i], imp_implementationWithBlock(^NSInteger(id _s){ return 0; }));
            } else if (encS[0] == '@') {
                method_setImplementation(ms[i], imp_implementationWithBlock(^id(id _s){ return nil; }));
            }
        }
        free(ms);
    }
}

- (void)bypassGenericChecks {
    // 上报类方法直接吞掉：reportSecurityEvent / trackEvent / sendEvent 等
    for (Class c in [self candidateClasses]) {
        unsigned n = 0;
        Method *ms = class_copyMethodList(object_getClass(c), &n);
        if (!ms) continue;
        for (unsigned i = 0; i < n; i++) {
            NSString *s = NSStringFromSelector(method_getName(ms[i]));
            if ([s rangeOfString:@"report" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [s rangeOfString:@"track" options:NSCaseInsensitiveSearch].location != NSNotFound) {
                method_setImplementation(ms[i], imp_implementationWithBlock(^void(id _s, id _a, id _b){}));
            }
        }
        free(ms);
    }
}

- (BOOL)isDetectionSelector:(NSString *)s {
    NSArray *keys = @[@"jailbreak", @"isJailbreak", @"root", @"isRoot", @"frida",
                      @"debugged", @"isDebugged", @"debugger", @"emulator", @"simulator",
                      @"hook", @"inject", @"tamper", @"cheat", @"risk", @"sniff",
                      @"isSuspicious", @"suspicious", @"integrity", @"signature",
                      @"isProxy", @"proxy", @"vpn", @"isRunInBackground"];
    for (NSString *k in keys) {
        if ([s rangeOfString:k options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    }
    return NO;
}

@end
