//  JDMS single-file build

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreLocation/CoreLocation.h>
#import <MapKit/MapKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <Security/Security.h>
#import <CommonCrypto/CommonHMAC.h>
#import <CommonCrypto/CommonDigest.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <sys/sysctl.h>
#import <sys/proc.h>
#import <sys/types.h>
#import <sys/utsname.h>
#import <unistd.h>
#import <string.h>

// ===== JDGHook (runtime) =====


static inline void JDGHookMessageEx(Class cls, SEL sel, IMP imp, IMP *result) {
    if (result) *result = NULL;
    if (!cls || !sel || !imp) return;

    Method m = class_getInstanceMethod(cls, sel);
    if (!m && !class_isMetaClass(cls)) m = class_getClassMethod(cls, sel);
    if (!m) return;

    IMP orig = method_getImplementation(m);
    if (orig == imp) return;          // 防重复挂载
    if (result) *result = orig;
    method_setImplementation(m, imp);
}

#define MSHookMessageEx(cls, sel, imp, out) JDGHookMessageEx((cls), (sel), (imp), (out))



// ===== JDGCommon.h =====
//
//  JDGCommon.h
//  滴滴送货司机 · 抢单助手（按照「达达/京东版」一比一移植）
//
//  公共定义：日志、单例、坐标/距离工具、运行时工具
//



#define JDG_LOG(fmt, ...) [[JDGLog shared] write:[NSString stringWithFormat:fmt, ##__VA_ARGS__]]

static inline double JDG_deg2rad(double d) { return d * M_PI / 180.0; }

/// 两点球面距离（米），与 MKCircle 判定一致
static inline CLLocationDistance JDG_Distance(CLLocationCoordinate2D a, CLLocationCoordinate2D b) {
    const double R = 6371008.8;
    double dLat = JDG_deg2rad(b.latitude - a.latitude);
    double dLng = JDG_deg2rad(b.longitude - a.longitude);
    double la1 = JDG_deg2rad(a.latitude), la2 = JDG_deg2rad(b.latitude);
    double h = sin(dLat / 2) * sin(dLat / 2) + cos(la1) * cos(la2) * sin(dLng / 2) * sin(dLng / 2);
    return 2 * R * asin(MIN(1.0, sqrt(h)));
}

@interface JDGLog : NSObject
@property (nonatomic, strong) NSMutableArray<NSString *> *lines;
+ (instancetype)shared;
- (void)write:(NSString *)line;
- (void)clear;
@end

/// 运行时工具：安全取值、类/方法探测
@interface JDGUtil : NSObject
+ (id)obj:(id)obj valueForKeyPath:(NSString *)kp;
+ (double)doubleOf:(id)v;
+ (NSInteger)intOf:(id)v;
+ (NSString *)stringOf:(id)v;
+ (BOOL)classExists:(NSString *)name;
+ (BOOL)swizzle:(NSString *)className selector:(NSString *)selName replacement:(IMP)replacement original:(IMP *)out;
+ (NSArray<NSString *> *)classesMatching:(NSArray<NSString *> *)candidates;
+ (UIView *)findView:(UIView *)v withLabels:(NSArray<NSString *> *)labels;
@end


// ===== JDGConfig.h =====
//
//  JDGConfig.h
//  配置中心：字段与「南天门」样本一一对应（kFilter* / kConfig*）
//


@interface JDGCircle : NSObject
@property (nonatomic, assign) CLLocationCoordinate2D center;
@property (nonatomic, assign) double radius;      // 米
@property (nonatomic, assign) NSInteger type;     // 0=取货 1=收货
+ (instancetype)circleWithCenter:(CLLocationCoordinate2D)c radius:(double)r type:(NSInteger)t;
- (NSDictionary *)dictionary;
+ (instancetype)circleWithDictionary:(NSDictionary *)d;
@end

@interface JDGConfig : NSObject

@property (nonatomic, assign) BOOL enabled;        // 总开关（授权通过后为 YES）
@property (nonatomic, assign) BOOL autoGrab;       // 接单
@property (nonatomic, assign) BOOL autoRefresh;    // 刷新（协议拉单）
@property (nonatomic, assign) BOOL burstMode;      // fast(2-2.6s) / slow(3-4s)
@property (nonatomic, assign) BOOL soundOn;
@property (nonatomic, assign) BOOL autoOnline;
@property (nonatomic, assign) BOOL noCombine;      // 不抢合单
@property (nonatomic, assign) BOOL excludeTransfer; // 排除转单

@property (nonatomic, assign) double  minIncome;        // 最低金额（元）
@property (nonatomic, assign) NSInteger minTimeMinute;  // 最短配送（分）
@property (nonatomic, assign) double  maxFetchKm;       // 最远取货
@property (nonatomic, assign) double  maxDeliveryKm;    // 最远送货
@property (nonatomic, assign) NSInteger grabLimit;      // 接单上限 1..50
@property (nonatomic, assign) double  floatAlpha;

@property (nonatomic, assign) BOOL hasFakeLoc;
@property (nonatomic, assign) double fakeLat;
@property (nonatomic, assign) double fakeLng;

@property (nonatomic, strong) NSMutableArray<JDGCircle *> *fetchCircles;
@property (nonatomic, strong) NSMutableArray<JDGCircle *> *deliveryCircles;
@property (nonatomic, copy) NSArray<NSString *> *shopWhite;
@property (nonatomic, copy) NSArray<NSString *> *shopBlack;
@property (nonatomic, copy) NSArray<NSString *> *addrWhite;
@property (nonatomic, copy) NSArray<NSString *> *addrBlack;
@property (nonatomic, copy) NSArray<NSString *> *requireTags;
@property (nonatomic, copy) NSArray<NSString *> *excludeTags;
@property (nonatomic, copy) NSArray<NSString *> *keywords;
@property (nonatomic, copy) NSArray<NSString *> *requireRemark;
@property (nonatomic, copy) NSArray<NSString *> *excludeRemark;

@property (nonatomic, assign) NSInteger currentScheme;      // 0 = (builtin)
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *schemes;  // 最多 5 套

+ (instancetype)shared;
- (void)load;
- (void)save;
- (void)resetToBuiltin;
- (void)switchToScheme:(NSInteger)idx;
- (BOOL)saveAsNewScheme:(NSString *)name;
- (void)deleteScheme:(NSInteger)idx;

/// "a#b#c" → @[@"a",@"b",@"c"]
+ (NSArray<NSString *> *)parseHashList:(NSString *)text;
+ (NSString *)joinHashList:(NSArray<NSString *> *)list;
@end

// ===== JDGFilter.h =====
//
//  JDGFilter.h
//  订单归一化 + 20 条过滤规则（顺序与样本 §5.2 完全一致）
//


@interface JDGOrder : NSObject
@property (nonatomic, copy) NSString *orderId;
@property (nonatomic, copy) NSString *shop;          // 商家名
@property (nonatomic, copy) NSString *pickAddr;      // 取货地址
@property (nonatomic, copy) NSString *toAddr;        // 收货地址
@property (nonatomic, copy) NSString *remark;
@property (nonatomic, copy) NSString *itemsText;
@property (nonatomic, copy) NSArray<NSString *> *tags;
@property (nonatomic, assign) double income;         // 元
@property (nonatomic, assign) NSInteger minutes;
@property (nonatomic, assign) double fromKm;         // 取货距离
@property (nonatomic, assign) double toKm;           // 送货距离
@property (nonatomic, assign) BOOL isCombine;
@property (nonatomic, assign) BOOL isTransfer;
@property (nonatomic, assign) CLLocationCoordinate2D pickCoord;
@property (nonatomic, assign) CLLocationCoordinate2D toCoord;
@property (nonatomic, assign) BOOL hasPickCoord, hasToCoord;
@property (nonatomic, strong) NSDictionary *raw;

+ (instancetype)orderWithDictionary:(NSDictionary *)d;
- (NSString *)summaryLine;   // 面板日志的多行摘要
@end

@interface JDGFilterResult : NSObject
@property (nonatomic, assign) BOOL pass;
@property (nonatomic, copy) NSString *reason;   // 不通过原因（中文，与样本一致）
+ (instancetype)pass;
+ (instancetype)fail:(NSString *)reason;
@end

@interface JDGFilter : NSObject
/// 逐条判定，返回首个不通过原因
+ (JDGFilterResult *)evaluate:(JDGOrder *)order config:(JDGConfig *)cfg;
@end

// ===== JDGGrabber.h =====
//
//  JDGGrabber.h
//  订单监听 → 过滤 → 抢单 的核心调度
//


@interface JDGGrabber : NSObject
+ (instancetype)shared;

@property (nonatomic, assign) NSInteger cycleCount;     // 本周期刷新次数
@property (nonatomic, assign) NSInteger grabbedCount;   // 本周期抢单成功数
@property (nonatomic, assign) NSInteger seenCount;      // 本周期看到的订单数

/// hook 侧入口：订单数组 / 原始响应体 / 任意嵌套结构
- (void)feedOrders:(NSArray *)orders context:(id)context;
- (void)feedPayload:(id)payload context:(id)context;

/// 与 UI 联动
- (void)setGrabEnabled:(BOOL)on;
- (void)setRefreshEnabled:(BOOL)on;
- (void)resetCycle;
@end

// ===== JDGPlatform.h =====
//
//  JDGPlatform.h
//  目标 App 适配层：类名探测、原生抢单调用、请求模板克隆
//


typedef NS_ENUM(NSInteger, JDGAppFamily) {
    JDGAppFamilyUnknown = 0,
    JDGAppFamilyJDMS,      // 京东秒送 / 达达骑士（LPD / HB 服务族）
    JDGAppFamilyEle,       // 饿了么蜂鸟（elezhongbao / ELMPizza）
    JDGAppFamilyDiDi,      // 滴滴送货司机（ExpressDriver / Hummer / Driver* 协议族）
};

@interface JDGPlatform : NSObject
+ (instancetype)shared;

@property (nonatomic, readonly) JDGAppFamily family;
@property (nonatomic, readonly) NSString *familyName;

- (void)detect;

/// 在给定上下文（列表 VC / 管理器）上调用 App 原生抢单入口
- (BOOL)grabOrder:(JDGOrder *)order context:(id)context;

/// 记录最近一次列表请求，用于克隆模板抢单（App 自己完成签名）
- (void)rememberRequestTemplate:(NSMutableURLRequest *)request;
- (BOOL)replayGrabWithOrderId:(NSString *)orderId;

/// 自动上线 / 下线
- (void)setWorkStatusOnline:(BOOL)online context:(id)context;
@end

// ===== JDGAutoHook.h =====
//
//  JDGAutoHook.h
//  运行时自适应挂载：不依赖硬编码类名，按「选择器特征」扫描全 App 并挂 hook
//
//  这是成品化的关键——不同 App 版本类名会变（HBOrderDataPrefetcher →
//  LPDOrderPrefetcher → …），但业务方法名（prefetchGrabbingOrderData /
//  refreshPageWithCompletion: / setLogicalLatitude:）高度稳定。
//


@interface JDGAutoHook : NSObject

/// 全类扫描并挂载，返回实际挂载的条目描述（也写入日志）
+ (NSArray<NSString *> *)installAll;

/// 动态发现的抢单候选：@[ @{@"cls":name, @"sel":sel, @"kind":@"grab"/@"refresh"/@"prefetch"} ]
+ (NSArray<NSDictionary *> *)discovered;

/// 在对象及其响应链上寻找可执行抢单的对象
+ (id)findGrabTargetFrom:(id)object;

@end

// ===== JDGLocation.h =====
//
//  JDGLocation.h
//  假定位 + 圈地：hook CLLocation / CLLocationManager，支持一键还原真实位置
//


@interface JDGLocation : NSObject
+ (instancetype)shared;

@property (nonatomic, assign) CLLocationCoordinate2D realCoord;     // 最近一次真实坐标
@property (nonatomic, assign) BOOL hasReal;

/// 当前对外坐标（有假位置则假，否则真实）
- (CLLocationCoordinate2D)currentCoordinate;
- (void)applyFake:(CLLocationCoordinate2D)coord;     // 设置并生效
- (void)clearFake;                                   // 清除还原
- (NSString *)statusText;                            // UI 文案

/// 距离（公里）：从当前坐标到某点
- (double)kmFromCurrent:(CLLocationCoordinate2D)coord;
@end

/// 供 hook 使用的 C 函数与原始实现指针（由 Tweak.m 安装）
extern CLLocationCoordinate2D (*orig_coordinate)(id, SEL);
extern void (*orig_setLogicalLatitude)(id, SEL, double);
extern void (*orig_setLogicalLongitude)(id, SEL, double);

CLLocationCoordinate2D JDG_hook_coordinate(id self, SEL _cmd);
void JDG_hook_setLogicalLatitude(id self, SEL _cmd, double v);
void JDG_hook_setLogicalLongitude(id self, SEL _cmd, double v);

// ===== JDGSecurity.h =====
//
//  JDGSecurity.h
//  自身防护：注入库扫描 / 反调试 / 越狱痕迹 / 事件上报
//


@interface JDGSecurity : NSObject
+ (instancetype)shared;

- (void)startMonitoring;                  // 立即 + 周期巡检
- (NSArray<NSString *> *)injectedLibraries;
- (BOOL)isDebugged;
- (BOOL)hasSuspiciousImage;
- (void)reportEvent:(NSString *)event library:(NSString *)library;

/// App 侧风控类的中和（由 Tweak.m 安装 hook 后调用）
+ (void)neutralizeAppGuards;
@end

// ===== JDGLicense.h =====
//
//  JDGLicense.h
//  授权：卡密 + 设备指纹 + 骑手绑定 + HMAC 动态密钥 + Keychain
//


typedef void (^JDGLicenseCompletion)(BOOL ok, NSString *message, NSString *expireText);

@interface JDGLicense : NSObject
+ (instancetype)shared;

@property (nonatomic, readonly) BOOL valid;
@property (nonatomic, readonly) NSString *deviceId;
@property (nonatomic, readonly) NSString *boundRiderId;
@property (nonatomic, readonly) NSString *expireText;

/// 服务器地址（复刻时替换成你自己的授权后端）
@property (nonatomic, copy) NSString *serverBase;

- (void)activateWithKey:(NSString *)key riderId:(NSString *)riderId completion:(JDGLicenseCompletion)cb;
- (void)unbind;
- (BOOL)checkSaved;
- (void)verifySilently;
- (void)invalidateAndCrash;      // 授权失效 → 强制崩溃（样本同款策略）

/// 由 App 侧抓到的骑手 ID 回填
- (void)bindRiderIfNeeded:(NSString *)riderId name:(NSString *)name;
@end

// ===== JDGSound.h =====
//
//  JDGSound.h
//  接单提示音（内嵌 MP3 播放；无音频文件时降级为系统提示音）
//


@interface JDGSound : NSObject
+ (instancetype)shared;
- (void)prepare;
- (void)playGrab;      // 接单成功
- (void)playTick;      // 刷新提示（可选）
@end

// ===== JDGUI.h =====
//
//  JDGUI.h
//  悬浮球 + 主面板 + 地图选点 / 圈地
//


@interface JDGUI : NSObject
+ (instancetype)shared;
- (void)install;      // 建窗口 + 悬浮球 + 手势
- (void)showFloatWindow;
- (void)closeFloat;
- (void)togglePanel;  // 展开/收起主面板
- (void)refreshBadgeIfNeeded;
@end

@interface JDGSettingsVC : UITableViewController
@end

@interface JDGFakeLocVC : UIViewController <MKMapViewDelegate>
@end

@interface JDGCircleVC : UIViewController <MKMapViewDelegate>
@property (nonatomic, assign) NSInteger circleType;   // 0=取货 1=收货
@end

// ===== JDGCommon.m =====
//
//  JDGCommon.m
//


@implementation JDGLog
+ (instancetype)shared {
    static JDGLog *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [JDGLog new]; s.lines = [NSMutableArray array]; });
    return s;
}
- (void)write:(NSString *)line {
    if (!line.length) return;
    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"HH:mm:ss";
    NSString *row = [NSString stringWithFormat:@"[%@] %@", [df stringFromDate:[NSDate date]], line];
    @synchronized (self) {
        [self.lines insertObject:row atIndex:0];
        while (self.lines.count > 200) [self.lines removeLastObject];
    }
    NSLog(@"[JDMS] %@", line);
    [[NSNotificationCenter defaultCenter] postNotificationName:@"JDGLogDidChange" object:nil];
}
- (void)clear { @synchronized (self) { [self.lines removeAllObjects]; } }
@end

@implementation JDGUtil

+ (id)obj:(id)obj valueForKeyPath:(NSString *)kp {
    if (!obj || !kp.length) return nil;
    @try { return [obj valueForKeyPath:kp]; } @catch (__unused NSException *e) { return nil; }
}

+ (double)doubleOf:(id)v {
    if ([v isKindOfClass:[NSNumber class]]) return [v doubleValue];
    if ([v isKindOfClass:[NSString class]]) return [v doubleValue];
    return 0;
}

+ (NSInteger)intOf:(id)v {
    if ([v isKindOfClass:[NSNumber class]]) return [v integerValue];
    if ([v isKindOfClass:[NSString class]]) return [v integerValue];
    return 0;
}

+ (NSString *)stringOf:(id)v {
    if ([v isKindOfClass:[NSString class]]) return v;
    if ([v isKindOfClass:[NSNumber class]]) return [v stringValue];
    return nil;
}

+ (BOOL)classExists:(NSString *)name {
    return name.length && NSClassFromString(name) != Nil;
}

+ (BOOL)swizzle:(NSString *)className selector:(NSString *)selName replacement:(IMP)replacement original:(IMP *)out {
    Class cls = NSClassFromString(className);
    if (!cls) return NO;
    SEL sel = NSSelectorFromString(selName);
    BOOL inst = [cls instancesRespondToSelector:sel];
    BOOL meta = class_respondsToSelector(object_getClass(cls), sel);
    if (!inst && !meta) return NO;
    MSHookMessageEx(cls, sel, replacement, out);
    JDG_LOG(@"🔧 hook %@ -%@", className, selName);
    return YES;
}

+ (NSArray<NSString *> *)classesMatching:(NSArray<NSString *> *)candidates {
    NSMutableArray *r = [NSMutableArray array];
    for (NSString *n in candidates) if (NSClassFromString(n)) [r addObject:n];
    return r;
}


+ (UIView *)findView:(UIView *)v withLabels:(NSArray<NSString *> *)labels {
    if (!v) return nil;
    NSString *t = nil;
    if ([v isKindOfClass:[UIButton class]]) {
        t = [(UIButton *)v currentTitle] ?: [[(UIButton *)v titleLabel] text];
    } else if ([v isKindOfClass:[UILabel class]]) {
        t = [(UILabel *)v text];
    }
    if (t.length) {
        for (NSString *L in labels) {
            if ([t rangeOfString:L options:NSCaseInsensitiveSearch].location != NSNotFound) return v;
        }
    }
    for (UIView *sub in v.subviews) {
        UIView *r = [self findView:sub withLabels:labels];
        if (r) return r;
    }
    return nil;
}
@end

// ===== JDGConfig.m =====
//
//  JDGConfig.m
//


static NSString *const kJDGStoreKey = @"JDG_CFG_V1";
static NSString *const kJDGCacheFile = @"dd_sevier_chach.dat";   // 与样本一致的缓存名

@implementation JDGCircle
+ (instancetype)circleWithCenter:(CLLocationCoordinate2D)c radius:(double)r type:(NSInteger)t {
    JDGCircle *o = [JDGCircle new];
    o.center = c; o.radius = r; o.type = t;
    return o;
}
- (NSDictionary *)dictionary {
    return @{ @"lat": @(self.center.latitude), @"lng": @(self.center.longitude),
              @"r": @(self.radius), @"type": @(self.type) };
}
+ (instancetype)circleWithDictionary:(NSDictionary *)d {
    if (![d isKindOfClass:[NSDictionary class]]) return nil;
    CLLocationCoordinate2D c = CLLocationCoordinate2DMake([d[@"lat"] doubleValue], [d[@"lng"] doubleValue]);
    return [self circleWithCenter:c radius:[d[@"r"] doubleValue] type:[d[@"type"] integerValue]];
}
@end

@implementation JDGConfig

+ (instancetype)shared {
    static JDGConfig *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [JDGConfig new]; [s load]; });
    return s;
}

- (instancetype)init {
    if (self = [super init]) {
        _grabLimit = 10;
        _maxFetchKm = 3.0;
        _maxDeliveryKm = 5.0;
        _minIncome = 0;
        _minTimeMinute = 0;
        _floatAlpha = 0.85;
        _burstMode = YES;
        _soundOn = YES;
        _autoRefresh = NO;
        _autoGrab = NO;
        _autoOnline = YES;
        _fetchCircles = [NSMutableArray array];
        _deliveryCircles = [NSMutableArray array];
        _shopWhite = @[]; _shopBlack = @[]; _addrWhite = @[]; _addrBlack = @[];
        _requireTags = @[]; _excludeTags = @[]; _keywords = @[];
        _requireRemark = @[]; _excludeRemark = @[];
        _schemes = [NSMutableArray array];
        _currentScheme = 0;
    }
    return self;
}

#pragma mark - 持久化

- (NSDictionary *)dictionary {
    return @{
        @"enabled": @(self.enabled), @"autoGrab": @(self.autoGrab), @"autoRefresh": @(self.autoRefresh),
        @"burst": @(self.burstMode), @"sound": @(self.soundOn), @"autoOnline": @(self.autoOnline),
        @"noCombine": @(self.noCombine), @"exTransfer": @(self.excludeTransfer),
        @"minIncome": @(self.minIncome), @"minTime": @(self.minTimeMinute),
        @"maxFetch": @(self.maxFetchKm), @"maxDelivery": @(self.maxDeliveryKm),
        @"limit": @(self.grabLimit), @"alpha": @(self.floatAlpha),
        @"hasFake": @(self.hasFakeLoc), @"fakeLat": @(self.fakeLat), @"fakeLng": @(self.fakeLng),
        @"fetchCircles": [self.fetchCircles valueForKey:@"dictionary"] ?: @[],
        @"deliverCircles": [self.deliveryCircles valueForKey:@"dictionary"] ?: @[],
        @"shopWhite": self.shopWhite ?: @[], @"shopBlack": self.shopBlack ?: @[],
        @"addrWhite": self.addrWhite ?: @[], @"addrBlack": self.addrBlack ?: @[],
        @"reqTags": self.requireTags ?: @[], @"exTags": self.excludeTags ?: @[],
        @"keywords": self.keywords ?: @[],
        @"reqRemark": self.requireRemark ?: @[], @"exRemark": self.excludeRemark ?: @[],
        @"schemes": self.schemes ?: @[], @"curScheme": @(self.currentScheme),
    };
}

- (void)applyDictionary:(NSDictionary *)d {
    if (![d isKindOfClass:[NSDictionary class]]) return;
    self.autoGrab      = [d[@"autoGrab"] boolValue];
    self.autoRefresh   = [d[@"autoRefresh"] boolValue];
    self.burstMode     = d[@"burst"] ? [d[@"burst"] boolValue] : self.burstMode;
    self.soundOn       = d[@"sound"] ? [d[@"sound"] boolValue] : self.soundOn;
    self.autoOnline    = d[@"autoOnline"] ? [d[@"autoOnline"] boolValue] : self.autoOnline;
    self.noCombine     = [d[@"noCombine"] boolValue];
    self.excludeTransfer = [d[@"exTransfer"] boolValue];
    self.minIncome     = [d[@"minIncome"] doubleValue];
    self.minTimeMinute = [d[@"minTime"] integerValue];
    self.maxFetchKm    = [d[@"maxFetch"] doubleValue];
    self.maxDeliveryKm = [d[@"maxDelivery"] doubleValue];
    NSInteger lim = d[@"limit"] ? [d[@"limit"] integerValue] : 10;
    self.grabLimit     = MAX(1, MIN(50, lim));
    self.floatAlpha    = d[@"alpha"] ? [d[@"alpha"] doubleValue] : 0.85;
    self.hasFakeLoc    = [d[@"hasFake"] boolValue];
    self.fakeLat       = [d[@"fakeLat"] doubleValue];
    self.fakeLng       = [d[@"fakeLng"] doubleValue];
    self.shopWhite     = d[@"shopWhite"] ?: @[];
    self.shopBlack     = d[@"shopBlack"] ?: @[];
    self.addrWhite     = d[@"addrWhite"] ?: @[];
    self.addrBlack     = d[@"addrBlack"] ?: @[];
    self.requireTags   = d[@"reqTags"] ?: @[];
    self.excludeTags   = d[@"exTags"] ?: @[];
    self.keywords      = d[@"keywords"] ?: @[];
    self.requireRemark = d[@"reqRemark"] ?: @[];
    self.excludeRemark = d[@"exRemark"] ?: @[];
    self.schemes       = [NSMutableArray arrayWithArray:d[@"schemes"] ?: @[]];
    self.currentScheme = [d[@"curScheme"] integerValue];
    NSMutableArray *fc = [NSMutableArray array], *dc = [NSMutableArray array];
    for (NSDictionary *x in (d[@"fetchCircles"] ?: @[])) { JDGCircle *c = [JDGCircle circleWithDictionary:x]; if (c) [fc addObject:c]; }
    for (NSDictionary *x in (d[@"deliverCircles"] ?: @[])) { JDGCircle *c = [JDGCircle circleWithDictionary:x]; if (c) [dc addObject:c]; }
    self.fetchCircles = fc; self.deliveryCircles = dc;
}

- (void)load {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSDictionary *d = [ud dictionaryForKey:kJDGStoreKey];
    if (!d) {
        NSString *p = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject
                       stringByAppendingPathComponent:kJDGCacheFile];
        d = [NSDictionary dictionaryWithContentsOfFile:p];
    }
    if (d) [self applyDictionary:d];
}

- (void)save {
    NSDictionary *d = [self dictionary];
    [[NSUserDefaults standardUserDefaults] setObject:d forKey:kJDGStoreKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    NSString *p = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject
                   stringByAppendingPathComponent:kJDGCacheFile];
    [d writeToFile:p atomically:YES];
}

- (void)resetToBuiltin {
    NSDictionary *carry = @{ @"hasFake": @(self.hasFakeLoc), @"fakeLat": @(self.fakeLat), @"fakeLng": @(self.fakeLng) };
    [self applyDictionary:@{ @"limit": @10, @"maxFetch": @3.0, @"maxDelivery": @5.0,
                             @"alpha": @0.85, @"burst": @YES, @"sound": @YES, @"autoOnline": @YES }];
    [self applyDictionary:carry];
    [self save];
}

#pragma mark - 方案

- (BOOL)saveAsNewScheme:(NSString *)name {
    if (self.schemes.count >= 5) return NO;      // 最多保存 5 个方案
    NSMutableDictionary *d = [self.dictionary mutableCopy];
    d[@"name"] = name.length ? name : @"未命名";
    [self.schemes addObject:d];
    self.currentScheme = (NSInteger)self.schemes.count;
    [self save];
    return YES;
}

- (void)switchToScheme:(NSInteger)idx {
    if (idx <= 0 || idx > (NSInteger)self.schemes.count) { self.currentScheme = 0; return; }
    NSDictionary *d = self.schemes[idx - 1];
    BOOL keepEnabled = self.enabled;
    [self applyDictionary:d];
    self.enabled = keepEnabled;
    self.currentScheme = idx;
    [self save];
}

- (void)deleteScheme:(NSInteger)idx {
    if (idx <= 0 || idx > (NSInteger)self.schemes.count) return;
    [self.schemes removeObjectAtIndex:idx - 1];
    if (self.currentScheme == idx) self.currentScheme = 0;
    [self save];
}

+ (NSArray<NSString *> *)parseHashList:(NSString *)text {
    if (!text.length) return @[];
    NSMutableArray *r = [NSMutableArray array];
    for (NSString *s in [text componentsSeparatedByString:@"#"]) {
        NSString *t = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (t.length) [r addObject:t];
    }
    return r;
}

+ (NSString *)joinHashList:(NSArray<NSString *> *)list {
    return [list componentsJoinedByString:@"#"];
}

@end

// ===== JDGFilter.m =====
//
//  JDGFilter.m
//


#pragma mark - JDGOrder

@implementation JDGOrder

+ (NSString *)firstString:(NSArray *)vals {
    for (id v in vals) {
        NSString *s = [JDGUtil stringOf:v];
        if (s.length) return s;
    }
    return @"";
}

+ (double)firstDouble:(NSArray *)vals {
    for (id v in vals) {
        if (v) {
            double d = [JDGUtil doubleOf:v];
            if (d != 0) return d;
        }
    }
    return 0;
}

+ (instancetype)orderWithDictionary:(NSDictionary *)d {
    if (![d isKindOfClass:[NSDictionary class]]) return nil;
    JDGOrder *o = [JDGOrder new];
    o.raw = d;
    // ===== 滴滴送货司机字段映射 =====
    o.orderId  = [self firstString:@[d[@"oid"], d[@"orderId"], d[@"order_id"], d[@"id"]]];
    o.shop     = [self firstString:@[d[@"startPosName"], d[@"supplier_name"], d[@"shop"], d[@"merchant_name"]]];
    o.pickAddr = [self firstString:@[d[@"startPosName"], d[@"startPoiAddressAll"], d[@"pick_address"],
                                     d[@"broadcast_order_pick_address"], d[@"pick_site"]]];
    o.toAddr   = [self firstString:@[d[@"endPosName"], d[@"endPosAddress"], d[@"endPosAddressAll"],
                                     d[@"to_addr"], d[@"receiver_address"], d[@"delivery_site"]]];
    o.remark   = [self firstString:@[d[@"remark"], d[@"remark_info"], d[@"desc"], d[@"orderDesc"], d[@"note"]]];

    // 金额：滴滴是「元」，达达/蜂鸟的 worth_cents 是「分」
    double cents = [JDGUtil doubleOf:d[@"worth_cents"]];
    double income = [self firstDouble:@[d[@"orderPrice"], d[@"orderFloatPrice"], d[@"dynamicPrice"],
                                       d[@"totalEarnings"], d[@"income"], d[@"amount"]]];
    o.income = cents > 0 ? cents / 100.0 : income;

    // 最短配送(分)：滴滴的 useTime / etaTime / predict_ts 多为「时间戳」，
    // 需要转成「配送时长(分钟)」；只有拿不到时间戳差时才退回原始分钟字段。
    double useTs    = [JDGUtil doubleOf:d[@"useTime"]];
    double etaTs    = [JDGUtil doubleOf:d[@"etaTime"]];
    double prdTs    = [JDGUtil doubleOf:d[@"predict_ts"]];
    double durationMin = 0;
    if (etaTs > 1e9 && useTs > 1e9)      durationMin = (etaTs - useTs) / 60.0;
    if (durationMin <= 0 && prdTs > 1e9 && useTs > 1e9) durationMin = (prdTs - useTs) / 60.0;
    if (durationMin <= 0 && etaTs > 1e9) {
        double now = [[NSDate date] timeIntervalSince1970];
        if (etaTs > now) durationMin = (etaTs - now) / 60.0;
    }
    if (durationMin <= 0) durationMin = [self firstDouble:@[d[@"minutes"], d[@"delivery_time"], d[@"predict_minutes"]]];
    o.minutes = (NSInteger)durationMin;

    // 距离：米 → 公里（滴滴 distance/to_dist/to_dist_raw/from_dist/fetch_distance）
    double fromM = [self firstDouble:@[d[@"from_dist"], d[@"fetch_distance"], d[@"to_dist"],
                                       d[@"to_dist_raw"], d[@"knight_to_merchant_distance"],
                                       d[@"merchant_customer_distance"]]];
    double toM   = [self firstDouble:@[d[@"distance"], d[@"to_dist_raw"], d[@"to_dist"],
                                       d[@"receiver_distance"], d[@"delivery_distance"]]];
    o.fromKm = fromM > 100 ? fromM / 1000.0 : fromM;
    o.toKm   = toM   > 100 ? toM   / 1000.0 : toM;

    o.isCombine  = [d[@"is_combine"] boolValue];
    o.isTransfer = [d[@"is_transfer"] boolValue] || [d[@"transferOrderType"] integerValue] > 0;
    if ([d[@"orderTypeTags"] isKindOfClass:[NSArray class]] &&
        [d[@"orderTypeTags"] containsObject:@"transfer"]) o.isTransfer = YES;

    // 标签合集
    NSMutableArray *tags = [NSMutableArray array];
    for (NSString *k in @[@"tagList", @"tags", @"baseTags", @"activityTags",
                          @"important_order_tags", @"convention_order_tags"]) {
        id v = d[k];
        if ([v isKindOfClass:[NSArray class]]) {
            for (id t in v) { NSString *s = [JDGUtil stringOf:t]; if (s.length) [tags addObject:s]; }
        } else if ([v isKindOfClass:[NSString class]] && [v length]) {
            [tags addObject:v];
        }
    }
    o.tags = tags;

    // 商品
    NSMutableArray *items = [NSMutableArray array];
    id arr = d[@"items"];
    if ([arr isKindOfClass:[NSArray class]]) {
        for (id it in arr) {
            if ([it isKindOfClass:[NSDictionary class]]) {
                NSString *name = [JDGUtil stringOf:it[@"text"]] ?: [JDGUtil stringOf:it[@"name"]];
                NSInteger qty = [JDGUtil intOf:it[@"quantity"]];
                if (name.length) [items addObject:qty > 1 ? [NSString stringWithFormat:@"%@ x%ld", name, (long)qty] : name];
            } else if ([it isKindOfClass:[NSString class]]) {
                [items addObject:it];
            }
        }
    }
    o.itemsText = [items componentsJoinedByString:@"、"];

    // 坐标（滴滴：fromLat/fromLng、startLat/startLng、supplier_lat/lng）
    double plat = [JDGUtil doubleOf:d[@"fromLat"] ?: d[@"startLat"] ?: d[@"shop_lat"] ?: d[@"supplier_lat"]];
    double plng = [JDGUtil doubleOf:d[@"fromLng"] ?: d[@"startLng"] ?: d[@"shop_lng"] ?: d[@"supplier_lng"]];
    if (plat || plng) { o.hasPickCoord = YES; o.pickCoord = CLLocationCoordinate2DMake(plat, plng); }
    double tlat = [JDGUtil doubleOf:d[@"toLat"] ?: d[@"endLat"] ?: d[@"to_lat"] ?: d[@"receiver_lat"]];
    double tlng = [JDGUtil doubleOf:d[@"toLng"] ?: d[@"endLng"] ?: d[@"to_lng"] ?: d[@"receiver_lng"]];
    if (tlat || tlng) { o.hasToCoord = YES; o.toCoord = CLLocationCoordinate2DMake(tlat, tlng); }
    return o;
}

- (NSString *)summaryLine {
    NSMutableArray *parts = [NSMutableArray array];
    if (self.remark.length)      [parts addObject:[NSString stringWithFormat:@"💬 %@", self.remark]];
    if (self.shop.length)        [parts addObject:[NSString stringWithFormat:@"🏪 %@", self.shop]];
    if (self.itemsText.length)   [parts addObject:[NSString stringWithFormat:@"🛒 %@", self.itemsText]];
    [parts addObject:[NSString stringWithFormat:@"💰%.2f元 ⏱%ld分", self.income, (long)self.minutes]];
    if (self.pickAddr.length)    [parts addObject:[NSString stringWithFormat:@"📍%@", self.pickAddr]];
    [parts addObject:[NSString stringWithFormat:@"📏取%.1fkm 送%.1fkm", self.fromKm, self.toKm]];
    NSString *tagLine = self.tags.count ? [NSString stringWithFormat:@"🏷%@", [self.tags componentsJoinedByString:@","]] : nil;
    if (self.isCombine)  tagLine = [tagLine stringByAppendingString:@" 合单"] ?: @"合单";
    if (self.isTransfer) tagLine = [tagLine stringByAppendingString:@" 转单"] ?: @"转单";
    if (tagLine.length) [parts addObject:tagLine];
    return [parts componentsJoinedByString:@"  "];
}
@end

#pragma mark - JDGFilterResult

@implementation JDGFilterResult
+ (instancetype)pass { JDGFilterResult *r = [JDGFilterResult new]; r.pass = YES; r.reason = @"通过"; return r; }
+ (instancetype)fail:(NSString *)reason { JDGFilterResult *r = [JDGFilterResult new]; r.pass = NO; r.reason = reason ?: @"条件未通过"; return r; }
@end

#pragma mark - JDGFilter

@implementation JDGFilter

static BOOL JDGContains(NSArray<NSString *> *hay, NSString *needle) {
    if (!needle.length || !hay.count) return NO;
    for (NSString *h in hay) if (h.length && [needle rangeOfString:h].location != NSNotFound) return YES;
    return NO;
}

static BOOL JDGAnyMatch(NSArray<NSString *> *list, NSArray<NSString *> *hay) {
    if (!list.count) return NO;
    for (NSString *h in hay) if (JDGContains(list, h)) return YES;
    return NO;
}

static BOOL JDGInAnyCircle(CLLocationCoordinate2D coord, NSArray<JDGCircle *> *circles) {
    for (JDGCircle *c in circles) {
        if (JDG_Distance(c.center, coord) <= c.radius) return YES;
    }
    return NO;
}

+ (JDGFilterResult *)evaluate:(JDGOrder *)o config:(JDGConfig *)cfg {
    if (!o) return [JDGFilterResult fail:@"未知"];

    // 1 转单
    if (cfg.excludeTransfer && o.isTransfer) return [JDGFilterResult fail:@"转单订单"];
    // 2 合单
    if (cfg.noCombine && o.isCombine) return [JDGFilterResult fail:@"不抢合单"];
    // 3 金额
    if (o.income < cfg.minIncome) return [JDGFilterResult fail:@"收入过低"];
    // 4 时长
    if (cfg.minTimeMinute > 0 && o.minutes < cfg.minTimeMinute) return [JDGFilterResult fail:@"时间不足"];
    // 5 无取货距离
    if (o.fromKm <= 0) return [JDGFilterResult fail:@"订单无取货距离"];
    // 6 取货过远
    if (cfg.maxFetchKm > 0 && o.fromKm > cfg.maxFetchKm) return [JDGFilterResult fail:@"取货过远"];
    // 7 取货圈
    if (cfg.fetchCircles.count) {
        if (!o.hasPickCoord) return [JDGFilterResult fail:@"不在取货圈"];
        if (!JDGInAnyCircle(o.pickCoord, cfg.fetchCircles)) return [JDGFilterResult fail:@"不在取货圈"];
    }
    // 8 送货过远
    if (cfg.maxDeliveryKm > 0 && o.toKm > cfg.maxDeliveryKm) return [JDGFilterResult fail:@"送货过远"];
    // 9 商家白名单
    if (cfg.shopWhite.count) {
        if (!cfg.fetchCircles.count && !JDGContains(cfg.shopWhite, o.shop))
            return [JDGFilterResult fail:@"商家不在白名单"];
        if (cfg.fetchCircles.count && !JDGContains(cfg.shopWhite, o.shop))
            return [JDGFilterResult fail:@"商家不在白名单"];
    }
    // 10 商家黑名单
    if (cfg.shopBlack.count && JDGContains(cfg.shopBlack, o.shop)) return [JDGFilterResult fail:@"商家黑名单"];
    // 11 收货黑名单
    if (cfg.addrBlack.count && JDGContains(cfg.addrBlack, o.toAddr)) return [JDGFilterResult fail:@"收货黑名单"];
    // 12 必抢标签
    if (cfg.requireTags.count && !JDGAnyMatch(cfg.requireTags, o.tags)) return [JDGFilterResult fail:@"缺少必抢标签"];
    // 13 商品关键词
    if (cfg.keywords.count && !JDGContains(cfg.keywords, o.itemsText)) return [JDGFilterResult fail:@"商品不匹配"];
    // 14 必抢备注
    if (cfg.requireRemark.count) {
        if (!o.remark.length) return [JDGFilterResult fail:@"无备注(必抢备注未命中)"];
        if (!JDGContains(cfg.requireRemark, o.remark)) return [JDGFilterResult fail:@"无备注(必抢备注未命中)"];
    }
    // 15 不抢备注
    if (cfg.excludeRemark.count && JDGContains(cfg.excludeRemark, o.remark)) return [JDGFilterResult fail:@"不抢备注"];
    // 16 收货白名单
    if (cfg.addrWhite.count && !JDGContains(cfg.addrWhite, o.toAddr)) return [JDGFilterResult fail:@"收货不在白名单"];
    // 17 收货圈
    if (cfg.deliveryCircles.count) {
        if (!o.hasToCoord) return [JDGFilterResult fail:@"不在收货圈"];
        if (!JDGInAnyCircle(o.toCoord, cfg.deliveryCircles)) return [JDGFilterResult fail:@"不在收货圈"];
    }
    // 18 不抢标签
    if (cfg.excludeTags.count && JDGAnyMatch(cfg.excludeTags, o.tags)) return [JDGFilterResult fail:@"排除标签"];
    // 19 上限（由调用方在发单前再校验一次）
    // 20 通过
    return [JDGFilterResult pass];
}

@end

// ===== JDGPlatform.m =====
//
//  JDGPlatform.m
//


@interface JDGPlatform ()
@property (nonatomic, assign) JDGAppFamily family;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *requestTemplates;
- (BOOL)targetCanGrab:(id)obj;
- (BOOL)invoke:(NSString *)selName on:(id)obj order:(JDGOrder *)order;
- (id)liveInstanceOf:(Class)cls;
- (id)anyLiveInstance;
@end

@implementation JDGPlatform

+ (instancetype)shared {
    static JDGPlatform *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [JDGPlatform new]; s.requestTemplates = [NSMutableArray array]; [s detect]; });
    return s;
}

- (void)detect {
    NSArray *jdClasses = @[@"LPDUserConfigModel", @"HBOrderCrowdGrabPreAction", @"HBOrderDataPrefetcher",
                           @"JCommonServiceController", @"SimpleRiderManager", @"LMXLocationInfo"];
    NSArray *eleClasses = @[@"ELMPizzaBridgeHelper", @"ELEGrabDeviceId", @"ELPKnightManager"];
    // 滴滴送货司机：Hummer 网络桥 + Driver* 订单协议 + DiRisk 风控
    NSArray *ddClasses = @[@"HMRequest", @"HMWebSocket", @"DriverOrderComingReq", @"DriverNewOrderComingReq",
                           @"DriverOrderDetail", @"DriverGrabOrderReq", @"DiRiskBaseEncrypt",
                           @"OSCRisk", @"EDApolloHelper"];
    NSInteger jd = 0, ele = 0, dd = 0;
    for (NSString *n in jdClasses) if (NSClassFromString(n)) jd++;
    for (NSString *n in eleClasses) if (NSClassFromString(n)) ele++;
    for (NSString *n in ddClasses) if (NSClassFromString(n)) dd++;
    if (dd > 0)                   { self.family = JDGAppFamilyDiDi; }
    else if (jd >= ele && jd > 0) { self.family = JDGAppFamilyJDMS; }
    else if (ele > 0)             { self.family = JDGAppFamilyEle;  }
    else                          { self.family = JDGAppFamilyUnknown; }
    JDG_LOG(@"🧩 目标识别: %@ (didi=%ld jd=%ld ele=%ld)", self.familyName, (long)dd, (long)jd, (long)ele);
}

- (NSString *)familyName {
    switch (self.family) {
        case JDGAppFamilyJDMS: return @"京东秒送骑士";
        case JDGAppFamilyEle:  return @"蜂鸟众包";
        case JDGAppFamilyDiDi: return @"滴滴送货司机";
        default:               return @"未知 App";
    }
}

#pragma mark - 原生抢单

static NSArray<NSString *> *JDGGrabSelectors(void) {
    return @[@"grabOrder:", @"grabOrder:completion:", @"onGrabOrder:", @"onGrab:",
             @"acceptOrder:", @"acceptOrder:completion:", @"grabCrowdOrder:",
             @"grabCrowdOrder:completion:", @"clickGrab:", @"handleGrab:", @"grab:",
             // 滴滴
             @"acceptTaskAction:", @"acceptOrder:orderType:", @"onAcceptOrder:", @"accept:",
             @"buyItNow", @"buyItNow:", @"grabWithOrderId:", @"handleAccept:",
             @"acceptNewOrder:", @"doAcceptOrder:", @"onGrabButton:"];
}

- (BOOL)grabOrder:(JDGOrder *)order context:(id)context {
    if (!order.orderId.length) return NO;

    // 0) 定位可执行对象：显式 context → 响应链 → 已发现的候选类
    id target = context;
    if (!target || ![self targetCanGrab:target]) {
        target = [JDGAutoHook findGrabTargetFrom:context];
    }
    if (!target) target = [self anyLiveInstance];

    // 1) 优先：App 自带的抢单方法（自己签名、自己弹确认）
    NSArray<NSDictionary *> *cands = [JDGAutoHook discovered];
    for (NSDictionary *c in cands) {
        if (![c[@"kind"] isEqualToString:@"grab"]) continue;
        NSString *selName = c[@"sel"];
        Class cls = NSClassFromString(c[@"cls"]);
        if (!cls) continue;

        id obj = target;
        if (![obj isKindOfClass:cls]) obj = [self liveInstanceOf:cls];
        if (!obj) continue;
        if (![obj respondsToSelector:NSSelectorFromString(selName)]) continue;

        if ([self invoke:selName on:obj order:order]) {
            JDG_LOG(@"🎯 已发起抢单(%@ -%@): %@", c[@"cls"], selName, order.orderId);
            return YES;
        }
    }

    // 2) 静态候选（老版本兜底）
    for (NSString *selName in JDGGrabSelectors()) {
        SEL sel = NSSelectorFromString(selName);
        if (!sel || ![(id)target respondsToSelector:sel]) continue;
        if ([self invoke:selName on:target order:order]) {
            JDG_LOG(@"🎯 已发起抢单(%@): %@", selName, order.orderId);
            return YES;
        }
    }

    // 3) 兜底：克隆列表请求（App 的签名/风控头原样带过去）
    return [self replayGrabWithOrderId:order.orderId];
}

- (BOOL)targetCanGrab:(id)obj {
    for (NSDictionary *c in [JDGAutoHook discovered]) {
        if (![c[@"kind"] isEqualToString:@"grab"]) continue;
        if ([obj respondsToSelector:NSSelectorFromString(c[@"sel"])]) return YES;
    }
    for (NSString *s in JDGGrabSelectors()) {
        if ([obj respondsToSelector:NSSelectorFromString(s)]) return YES;
    }
    return NO;
}

/// 用 NSInvocation 按真实签名填参，非对象参数保持 0
- (BOOL)invoke:(NSString *)selName on:(id)obj order:(JDGOrder *)order {
    SEL sel = NSSelectorFromString(selName);
    NSMethodSignature *sig = [obj methodSignatureForSelector:sel];
    if (!sig) return NO;
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    inv.target = obj;
    inv.selector = sel;

    NSUInteger argc = sig.numberOfArguments;      // 含 self/_cmd
    for (NSUInteger i = 2; i < argc; i++) {
        const char *type = [sig getArgumentTypeAtIndex:i];
        if (type[0] == '@') {
            if (i == 2) {
                id arg = order.raw ?: order.orderId;
                [inv setArgument:&arg atIndex:i];
            } else if (i == 3 && strstr(type, "?")) {
                void (^cb)(BOOL, id) = ^(BOOL ok, id resp) {
                    JDG_LOG(@"%@ 抢单回调: %@ %@", ok ? @"✅" : @"❌", order.orderId, [JDGUtil stringOf:resp] ?: @"");
                };
                [inv setArgument:&cb atIndex:i];
            }
        } else if (type[0] == 'B') {
            BOOL yes = YES;
            [inv setArgument:&yes atIndex:i];
        }
        // 其它标量参数保持 0，避免按错误宽度写入
    }

    @try {
        [inv invoke];
        return YES;
    } @catch (NSException *e) {
        JDG_LOG(@"⚠️ 调用 %@ 异常: %@", selName, e.reason);
        return NO;
    }
}

/// 找一个当前存活的候选类实例
- (id)liveInstanceOf:(Class)cls {
    // 通过类自身的 sharedInstance / manager / current 入口取
    for (NSString *selName in @[@"sharedInstance", @"sharedManager", @"manager", @"current", @"shared"]) {
        SEL s = NSSelectorFromString(selName);
        if ([cls respondsToSelector:s]) {
            @try {
                id inst = ((id (*)(id, SEL))objc_msgSend)(cls, s);
                if (inst && [inst isKindOfClass:cls]) return inst;
            } @catch (__unused NSException *e) {}
        }
    }
    return nil;
}

- (id)anyLiveInstance {
    for (NSDictionary *c in [JDGAutoHook discovered]) {
        if (![c[@"kind"] isEqualToString:@"grab"]) continue;
        Class cls = NSClassFromString(c[@"cls"]);
        id inst = [self liveInstanceOf:cls];
        if (inst && [self targetCanGrab:inst]) return inst;
    }
    return nil;
}

#pragma mark - 请求模板克隆

- (void)rememberRequestTemplate:(NSMutableURLRequest *)request {
    if (!request.URL.absoluteString.length) return;
    NSString *url = request.URL.absoluteString;
    BOOL relevant = [url containsString:@"grab_center_orders"] || [url containsString:@"crowd"] ||
                    [url containsString:@"grabCrowdOrders"] || [url containsString:@"delivery_query"] ||
                    // 滴滴
                    [url containsString:@"freight"] || [url containsString:@"WholeCity"] ||
                    [url containsString:@"acceptOrder"] || [url containsString:@"dispatch"];
    if (!relevant) return;
    NSDictionary *t = @{
        @"url": url,
        @"method": request.HTTPMethod ?: @"GET",
        @"headers": request.allHTTPHeaderFields ?: @{},
        @"body": request.HTTPBody ?: [NSData data],
        @"ts": @([[NSDate date] timeIntervalSince1970]),
    };
    @synchronized (self.requestTemplates) {
        [self.requestTemplates insertObject:t atIndex:0];
        while (self.requestTemplates.count > 5) [self.requestTemplates removeLastObject];
    }
}

- (BOOL)replayGrabWithOrderId:(NSString *)orderId {
    NSDictionary *t;
    @synchronized (self.requestTemplates) { t = self.requestTemplates.firstObject; }
    if (!t) {
        JDG_LOG(@"❌ 无可用请求模板，无法兜底抢单");
        return NO;
    }
    // ===== 滴滴：优先走 Hummer 网络桥 HMRequest（带应用自身签名），其次 UI 模拟点击 =====
    if ([self replayViaHMRequest:orderId]) {
        JDG_LOG(@"🎯 克隆抢单(HMRequest) %@", orderId);
        return YES;
    }
    if ([self replayViaUITap]) {
        JDG_LOG(@"🎯 克隆抢单(UI点击) %@", orderId);
        return YES;
    }
    JDG_LOG(@"❌ 无可用请求模板，无法兜底抢单");
    return NO;
}

#pragma mark - 滴滴兜底：HMRequest

- (BOOL)replayViaHMRequest:(NSString *)orderId {
    Class cls = NSClassFromString(@"HMRequest");
    if (!cls) return NO;

    NSString *uid = [self diDiUID];
    NSDictionary *params = @{
        @"did": uid ?: @"",
        @"lat": @0,
        @"lng": @0,
        @"oid": orderId,
        @"acceptLimitFlag": @YES,
        @"acceptOrderType": @1,
        @"serviceMode": @0,
        @"driverAcceptBargain": @0,
        @"distanceCheck": @0,
        @"tripId": @""
    };
    NSDictionary *req = @{ @"apiName": @"freight.o.d.acceptOrder",
                           @"apiVersion": @"1.0.0",
                           @"params": params };

    NSArray<NSString *> *cands = @[
        @"postRequest:success:fail:", @"post:success:fail:", @"sendRequest:success:fail:",
        @"requestWithParameters:success:fail:", @"sendWithParameters:",
        @"enqueueRequest:completion:", @"sendRequest:", @"post:", @"request:"
    ];
    id inst = nil;
    for (NSString *sing in @[@"sharedInstance", @"shared", @"sharedRequest", @"sharedManager", @"defaultInstance"]) {
        SEL ss = NSSelectorFromString(sing);
        if ([cls respondsToSelector:ss]) {
            @try { id v = ((id (*)(id, SEL))objc_msgSend)(cls, ss); if (v) { inst = v; break; } }
            @catch (__unused NSException *e) {}
        }
    }
    for (NSString *name in cands) {
        SEL sel = NSSelectorFromString(name);
        id target = [inst respondsToSelector:sel] ? inst : ([cls instancesRespondToSelector:sel] ? cls : nil);
        if (!target) continue;
        @try {
            NSMethodSignature *sig = [target methodSignatureForSelector:sel];
            if (!sig) continue;
            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
            inv.target = target; inv.selector = sel;
            NSUInteger argc = sig.numberOfArguments;
            for (NSUInteger i = 2; i < argc; i++) {
                const char *ty = [sig getArgumentTypeAtIndex:i];
                if (ty[0] == '@') {
                    id arg = (i == 2) ? req : (id)[NSNull null];
                    [inv setArgument:&arg atIndex:i];
                } else if (ty[0] == 'B') {
                    BOOL b = YES; [inv setArgument:&b atIndex:i];
                }
            }
            [inv invoke];
            return YES;
        } @catch (__unused NSException *e) {}
    }
    return NO;
}

- (BOOL)replayViaUITap {
    __block BOOL tapped = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *win = [UIApplication sharedApplication].keyWindow;
        UIView *hit = [JDGUtil findView:win withLabels:@[@"立即抢", @"抢单", @"接单", @"立即接单", @"抢"]];
        if ([hit isKindOfClass:[UIControl class]]) {
            [(UIControl *)hit sendActionsForControlEvents:UIControlEventTouchUpInside];
            tapped = YES;
        }
    });
    for (int i = 0; i < 20 && !tapped; i++) usleep(100000);
    return tapped;
}

- (NSString *)diDiUID {
    NSString *v = [JDGUtil stringOf:[JDGLicense shared].boundRiderId];
    if (v.length) return v;
    for (NSString *k in @[@"uid", @"did", @"userId", @"driverId"]) {
        NSString *x = [JDGUtil stringOf:[[NSUserDefaults standardUserDefaults] objectForKey:k]];
        if (x.length) return x;
    }
    return @"";
}

- (void)setWorkStatusOnline:(BOOL)online context:(id)context {
    NSArray *sels = online ? @[@"goOnline", @"setOnline:", @"updateWorkStatus:", @"onDuty"]
                           : @[@"goOffline", @"setOffline:", @"offDuty"];
    for (NSString *s in sels) {
        SEL sel = NSSelectorFromString(s);
        if (sel && [context respondsToSelector:sel]) {
            @try {
                if ([s hasSuffix:@":"]) ((void (*)(id, SEL, BOOL))objc_msgSend)(context, sel, online);
                else                    ((void (*)(id, SEL))objc_msgSend)(context, sel);
                JDG_LOG(@"%@ 自动上线", online ? @"🟢" : @"⚪️");
                return;
            } @catch (__unused NSException *e) {}
        }
    }
}

@end

// ===== JDGAutoHook.m =====
//
//  JDGAutoHook.m
//


#pragma mark - 原始实现槽表

typedef struct {
    Class cls;      // 实例方法 = 类；类方法 = metaclass
    SEL sel;
    IMP orig;
} JDGHookSlot;

#define JDG_MAX_SLOTS 512
static JDGHookSlot gSlots[JDG_MAX_SLOTS];
static int gSlotCount = 0;
static NSMutableArray<NSDictionary *> *gDiscovered;

static IMP JDGOrigFor(id self, SEL cmd) {
    Class c = object_getClass(self);
    while (c) {
        for (int i = 0; i < gSlotCount; i++) {
            if (gSlots[i].cls == c && sel_isEqual(gSlots[i].sel, cmd)) return gSlots[i].orig;
        }
        c = class_getSuperclass(c);
    }
    // 容错：self 可能来自子类/代理，按选择器唯一匹配兜底
    IMP only = NULL; int hits = 0;
    for (int i = 0; i < gSlotCount; i++) {
        if (sel_isEqual(gSlots[i].sel, cmd)) { only = gSlots[i].orig; hits++; }
    }
    return hits == 1 ? only : NULL;
}

static void JDGAddSlot(Class receiverType, SEL sel, IMP orig) {
    if (gSlotCount >= JDG_MAX_SLOTS) return;
    gSlots[gSlotCount++] = (JDGHookSlot){ receiverType, sel, orig };
}

#pragma mark - 通用 hook 实现

/// 预取 / 抢单前置：原逻辑照跑，然后把订单灌进过滤引擎
static void JDGHookPrefetch(id self, SEL _cmd) {
    IMP o = JDGOrigFor(self, _cmd);
    if (o) ((void (*)(id, SEL))o)(self, _cmd);

    @try {
    id payload = [JDGUtil obj:self valueForKeyPath:@"orders"]
              ?: [JDGUtil obj:self valueForKeyPath:@"data.orders"]
              ?: [JDGUtil obj:self valueForKeyPath:@"orderList"]
              ?: [JDGUtil obj:self valueForKeyPath:@"grabbingOrders"]
              ?: [JDGUtil obj:self valueForKeyPath:@"orderArray"];
    if (!payload) {
        // 退化：把自身当上下文，由 JDGGrabber 通过 KVC 深挖
        payload = [JDGUtil obj:self valueForKeyPath:@"response"];
    }
    if (payload) [[JDGGrabber shared] feedPayload:payload context:self];
    } @catch (__unused NSException *e) {}
}

/// 列表刷新节流（快 2–2.6s / 慢 3–4s）
static void JDGHookRefresh(id self, SEL _cmd, id completion) {
    IMP o = JDGOrigFor(self, _cmd);
    JDGConfig *cfg = [JDGConfig shared];
    if (!cfg.autoRefresh) {
        if (o) ((void (*)(id, SEL, id))o)(self, _cmd, completion);
        return;
    }
    NSTimeInterval interval = cfg.burstMode ? 2.0 : 3.0;
    static NSTimeInterval last = 0;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (now - last < interval) return;
    last = now;
    if (o) ((void (*)(id, SEL, id))o)(self, _cmd, completion);
}

#pragma mark - 特征匹配

static BOOL JDGSelContains(SEL sel, NSString *needle) {
    return [NSStringFromSelector(sel).lowercaseString containsString:needle.lowercaseString];
}

static BOOL JDGIsPrefetchSel(SEL sel) {
    NSString *s = NSStringFromSelector(sel).lowercaseString;
    return [s containsString:@"prefetch"] && ([s containsString:@"grab"] || [s containsString:@"order"]);
}

static BOOL JDGIsRefreshSel(SEL sel) {
    NSString *s = NSStringFromSelector(sel).lowercaseString;
    return [s hasPrefix:@"refresh"] && [s containsString:@"completion"];
}

static BOOL JDGIsGrabSel(SEL sel) {
    NSString *s = NSStringFromSelector(sel).lowercaseString;
    if (![s containsString:@"grab"] && ![s containsString:@"accept"]) return NO;
    if ([s containsString:@"prefetch"]) return NO;
    if ([s containsString:@"notice"] || [s containsString:@"setting"] || [s containsString:@"tips"]) return NO;
    return YES;
}

static BOOL JDGIsLocationSetterSel(SEL sel) {
    NSString *s = NSStringFromSelector(sel).lowercaseString;
    return [s hasPrefix:@"setlogical"] && ([s containsString:@"lat"] || [s containsString:@"lng"] || [s containsString:@"lon"]);
}

#pragma mark - JDGAutoHook

@implementation JDGAutoHook

+ (NSArray<NSDictionary *> *)discovered {
    return gDiscovered ?: @[];
}

+ (NSArray<NSString *> *)installAll {
    gDiscovered = [NSMutableArray array];
    NSMutableArray<NSString *> *log = [NSMutableArray array];

    int count = objc_getClassList(NULL, 0);
    if (count <= 0) return log;
    Class *classes = (Class *)malloc(sizeof(Class) * count);
    if (!classes) return log;
    count = objc_getClassList(classes, count);

    BOOL prefetchHooked = NO, refreshHooked = NO;

    for (int i = 0; i < count; i++) {
        Class cls = classes[i];
        if (!cls) continue;
        const char *cname = class_getName(cls);
        if (!cname || cname[0] == '_') continue;
        NSString *clsName = [NSString stringWithUTF8String:cname];
        if ([clsName hasPrefix:@"JDG"]) continue;

        // ---- 实例方法 ----
        unsigned int n = 0;
        Method *methods = class_copyMethodList(cls, &n);
        for (unsigned int k = 0; k < n; k++) {
            SEL sel = method_getName(methods[k]);
            unsigned args = method_getNumberOfArguments(methods[k]);

            // 预取：0 参数
            if (!prefetchHooked && args == 2 && JDGIsPrefetchSel(sel)) {
                IMP orig = NULL;
                MSHookMessageEx(cls, sel, (IMP)JDGHookPrefetch, &orig);
                JDGAddSlot(cls, sel, orig);
                prefetchHooked = YES;
                [log addObject:[NSString stringWithFormat:@"prefetch  %@ -%@", clsName, NSStringFromSelector(sel)]];
                [gDiscovered addObject:@{@"cls": clsName, @"sel": NSStringFromSelector(sel), @"kind": @"prefetch"}];
            }
            // 刷新：1 参数（completion）
            else if (!refreshHooked && args == 3 && JDGIsRefreshSel(sel)) {
                IMP orig = NULL;
                MSHookMessageEx(cls, sel, (IMP)JDGHookRefresh, &orig);
                JDGAddSlot(cls, sel, orig);
                refreshHooked = YES;
                [log addObject:[NSString stringWithFormat:@"refresh   %@ -%@", clsName, NSStringFromSelector(sel)]];
                [gDiscovered addObject:@{@"cls": clsName, @"sel": NSStringFromSelector(sel), @"kind": @"refresh"}];
            }
            // 抢单候选：只登记，不 hook
            else if (JDGIsGrabSel(sel) && args >= 3 && args <= 5) {
                [gDiscovered addObject:@{@"cls": clsName, @"sel": NSStringFromSelector(sel),
                                         @"kind": @"grab", @"args": @(args - 2)}];
            }
            // 定位 setter
            else if (JDGIsLocationSetterSel(sel) && args == 3) {
                [gDiscovered addObject:@{@"cls": clsName, @"sel": NSStringFromSelector(sel),
                                         @"kind": @"location", @"args": @1}];
            }
        }
        if (methods) free(methods);

        // ---- 类方法（+prefetch…）----
        Class meta = object_getClass(cls);
        unsigned int mn = 0;
        Method *cms = class_copyMethodList(meta, &mn);
        for (unsigned int k = 0; k < mn; k++) {
            SEL sel = method_getName(cms[k]);
            unsigned args = method_getNumberOfArguments(cms[k]);
            if (!prefetchHooked && args == 2 && JDGIsPrefetchSel(sel)) {
                IMP orig = NULL;
                MSHookMessageEx(meta, sel, (IMP)JDGHookPrefetch, &orig);
                JDGAddSlot(meta, sel, orig);
                prefetchHooked = YES;
                [log addObject:[NSString stringWithFormat:@"prefetch+ %@ +%@", clsName, NSStringFromSelector(sel)]];
            }
        }
        if (cms) free(cms);
    }
    free(classes);

    // CLLocation -coordinate
    Class loc = NSClassFromString(@"CLLocation");
    if (loc) {
        IMP orig = NULL;
        MSHookMessageEx(loc, @selector(coordinate), (IMP)JDG_hook_coordinate, &orig);
        extern CLLocationCoordinate2D (*orig_coordinate)(id, SEL);
        orig_coordinate = (CLLocationCoordinate2D (*)(id, SEL))orig;
        [log addObject:@"location  CLLocation -coordinate"];
    }

    // 私有定位 setter（把匹配到的逐一双挂）
    for (NSDictionary *d in [gDiscovered copy]) {
        if (![d[@"kind"] isEqualToString:@"location"]) continue;
        Class c = NSClassFromString(d[@"cls"]);
        SEL s = NSSelectorFromString(d[@"sel"]);
        if (!c || !s) continue;
        IMP orig = NULL;
        BOOL isLat = [d[@"sel"] rangeOfString:@"lat" options:NSCaseInsensitiveSearch].location != NSNotFound;
        MSHookMessageEx(c, s, isLat ? (IMP)JDG_hook_setLogicalLatitude : (IMP)JDG_hook_setLogicalLongitude, &orig);
        if (isLat) orig_setLogicalLatitude = (void (*)(id, SEL, double))orig;
        else       orig_setLogicalLongitude = (void (*)(id, SEL, double))orig;
        [log addObject:[NSString stringWithFormat:@"location  %@ -%@", d[@"cls"], d[@"sel"]]];
    }

    // 抢单候选排前面（参数少的优先）
    NSArray *grabs = [gDiscovered filteredArrayUsingPredicate:
                      [NSPredicate predicateWithFormat:@"kind == 'grab'"]];
    grabs = [grabs sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"args"] compare:b[@"args"]];
    }];
    for (NSDictionary *g in grabs) {
        [log addObject:[NSString stringWithFormat:@"candidate %@ -%@ (%@ arg)",
                        g[@"cls"], g[@"sel"], g[@"args"]]];
    }

    for (NSString *line in log) JDG_LOG(@"🎯 %@", line);
    JDG_LOG(@"🧠 自适应挂载完成：%lu 条", (unsigned long)log.count);
    return log;
}

+ (id)findGrabTargetFrom:(id)object {
    id cur = object;
    int depth = 0;
    while (cur && depth++ < 12) {
        for (NSDictionary *g in gDiscovered) {
            if (![g[@"kind"] isEqualToString:@"grab"]) continue;
            if (![cur isKindOfClass:NSClassFromString(g[@"cls"])]) continue;
            if ([cur respondsToSelector:NSSelectorFromString(g[@"sel"])]) return cur;
        }
        id next = nil;
        if ([cur isKindOfClass:[UIView class]])            next = [(UIView *)cur superview];
        else if ([cur isKindOfClass:[UIViewController class]]) next = [(UIViewController *)cur parentViewController];
        if (!next && [cur isKindOfClass:[UIResponder class]]) next = [(UIResponder *)cur nextResponder];
        if (!next) {
            @try { next = [cur valueForKey:@"delegate"]; } @catch (__unused NSException *e) {}
        }
        if (!next) {
            @try { next = [cur valueForKey:@"dataSource"]; } @catch (__unused NSException *e) {}
        }
        cur = next;
    }
    // 兜底：全局找唯一的 grab 实现类实例
    return nil;
}

@end

// ===== JDGGrabber.m =====
//
//  JDGGrabber.m
//


@interface JDGGrabber ()
@property (nonatomic, strong) NSMutableSet<NSString *> *handledIds;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *lastGrabAt;
@property (nonatomic, strong) NSDate *cycleStart;
@end

@implementation JDGGrabber

+ (instancetype)shared {
    static JDGGrabber *s; static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [JDGGrabber new];
        s.handledIds = [NSMutableSet set];
        s.lastGrabAt = [NSMutableDictionary dictionary];
        s.cycleStart = [NSDate date];
    });
    return s;
}

- (void)resetCycle {
    @synchronized (self) {
        [self.handledIds removeAllObjects];
        [self.lastGrabAt removeAllObjects];
        self.grabbedCount = 0;
        self.cycleCount = 0;
        self.seenCount = 0;
        self.cycleStart = [NSDate date];
    }
    JDG_LOG(@"🔄 新周期开始");
}

- (void)setGrabEnabled:(BOOL)on {
    [JDGConfig shared].autoGrab = on;
    [[JDGConfig shared] save];
    JDG_LOG(on ? @"接单已开启(休息态自动上线接单)" : @"接单已关闭");
    if (on) {
        [[JDGPlatform shared] setWorkStatusOnline:YES context:nil];
    }
}

- (void)setRefreshEnabled:(BOOL)on {
    [JDGConfig shared].autoRefresh = on;
    [[JDGConfig shared] save];
    JDG_LOG(on ? @"刷新已开启(协议拉单)" : @"刷新已关闭");
}

#pragma mark - 入口

- (void)feedPayload:(id)payload context:(id)context {
    if (!payload) return;
    if ([payload isKindOfClass:[NSArray class]]) {
        NSMutableArray *orders = [NSMutableArray array];
        for (id x in (NSArray *)payload) {
            if ([x isKindOfClass:[NSDictionary class]]) [orders addObject:x];
        }
        if (orders.count) { [self feedOrders:orders context:context]; return; }
    }
    if ([payload isKindOfClass:[NSDictionary class]]) {
        NSDictionary *d = payload;
        for (NSString *k in @[@"data", @"orders", @"grabbing_orders", @"not_work_orders", @"list", @"result"]) {
            id sub = d[k];
            if ([sub isKindOfClass:[NSArray class]] && [sub count]) { [self feedPayload:sub context:context]; return; }
            if ([sub isKindOfClass:[NSDictionary class]])          { [self feedPayload:sub context:context]; return; }
        }
    }
}

- (void)feedOrders:(NSArray *)orders context:(id)context {
    JDGConfig *cfg = [JDGConfig shared];
    if (!cfg.enabled) return;

    self.cycleCount++;
    self.seenCount += (NSInteger)orders.count;

    if (cfg.autoGrab && self.grabbedCount >= cfg.grabLimit) {
        JDG_LOG(@"已达上限%ld单，自动关闭", (long)cfg.grabLimit);
        [self setGrabEnabled:NO];
        return;
    }
    if (!cfg.autoGrab) return;

    for (NSDictionary *raw in orders) {
        JDGOrder *order = [JDGOrder orderWithDictionary:raw];
        if (!order.orderId.length) continue;

        @synchronized (self) {
            if ([self.handledIds containsObject:order.orderId]) continue;
            [self.handledIds addObject:order.orderId];
        }

        // 实时订单日志：每一单都记（含未命中），带 bizType / 自动抢单标记
        NSString *bt = [JDGUtil stringOf:raw[@"bizType"]] ?: [JDGUtil stringOf:raw[@"orderType"]];
        NSString *autoFlag = [JDGUtil stringOf:raw[@"automaticPkOrder"]];
        [[JDGOrderLog shared] push:[NSString stringWithFormat:@"%@ 单:%@ | %@",
                                    bt.length ? bt : @"单",
                                    order.orderId,
                                    order.summaryLine]];
        if (autoFlag.length) [[JDGOrderLog shared] push:@"   ↳ 自动抢单单(automaticPkOrder)"];

        JDGFilterResult *r = [JDGFilter evaluate:order config:cfg];
        if (!r.pass) {
            JDG_LOG(@"❌ %@ | %@", r.reason, order.summaryLine);
            [[JDGOrderLog shared] push:[NSString stringWithFormat:@"   ↳ 未命中：%@", r.reason]];
            continue;
        }

        // 通过：节流（同一订单 800ms 内不重复发）
        @synchronized (self) {
            NSTimeInterval last = [self.lastGrabAt[order.orderId] doubleValue];
            NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
            if (now - last < 0.8) continue;
            self.lastGrabAt[order.orderId] = @(now);
        }

        JDG_LOG(@"✅ 条件通过 | %@", order.summaryLine);
        [[JDGOrderLog shared] push:@"   ↳ 条件通过，发起抢单"];
        BOOL ok = [[JDGPlatform shared] grabOrder:order context:context];
        if (ok) {
            self.grabbedCount++;
            if (cfg.soundOn) [[JDGSound shared] playGrab];
            JDG_LOG(@"本周期接单成功: %ld / %ld 单", (long)self.grabbedCount, (long)cfg.grabLimit);
            if (self.grabbedCount >= cfg.grabLimit) {
                JDG_LOG(@"已达上限%ld单，自动关闭", (long)cfg.grabLimit);
                [self setGrabEnabled:NO];
                break;
            }
        }
    }
}

@end

// ===== JDGOrderLog.m =====
//
//  JDGOrderLog.m
//  实时订单日志：把「看到的每一单」都记下来（不论是否命中过滤），供小窗观察
//

@interface JDGOrderLog : NSObject
+ (instancetype)shared;
@property (nonatomic, strong) NSMutableArray<NSString *> *lines;
- (void)push:(NSString *)line;
- (void)clear;
@end

@implementation JDGOrderLog

+ (instancetype)shared {
    static JDGOrderLog *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [JDGOrderLog new]; s.lines = [NSMutableArray array]; });
    return s;
}

- (void)push:(NSString *)line {
    if (!line.length) return;
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.dateFormat = @"HH:mm:ss";
    NSString *ts = [f stringFromDate:[NSDate date]];
    @synchronized (self) {
        [self.lines addObject:[NSString stringWithFormat:@"[%@] %@", ts, line]];
        if (self.lines.count > 300) [self.lines removeObjectsInRange:NSMakeRange(0, self.lines.count - 300)];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:@"JDGOrderLogChanged" object:nil];
}

- (void)clear {
    @synchronized (self) { [self.lines removeAllObjects]; }
    [[NSNotificationCenter defaultCenter] postNotificationName:@"JDGOrderLogChanged" object:nil];
}

@end

// ===== JDGLogWindow.m =====
//
//  JDGLogWindow.m
//  可拖动的实时订单日志小窗（看所有订单）
//

@interface JDGLogWindow : UIWindow
@property (nonatomic, strong) UITextView *textView;
- (void)refresh;
- (void)toggle;
@end

@implementation JDGLogWindow

+ (instancetype)shared {
    static JDGLogWindow *w; static dispatch_once_t once;
    dispatch_once(&once, ^{ w = [[JDGLogWindow alloc] initWithFrame:CGRectMake(10, 170, 262, 200)]; });
    return w;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.windowLevel = UIWindowLevelAlert + 50;
        self.backgroundColor = [UIColor colorWithWhite:0.04 alpha:0.93];
        self.layer.cornerRadius = 12; self.clipsToBounds = YES;
        self.rootViewController = [UIViewController new];
        UIView *v = self.rootViewController.view;
        v.backgroundColor = [UIColor clearColor];

        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(10, 5, 140, 20)];
        title.text = @"实时订单日志";
        title.font = [UIFont boldSystemFontOfSize:12];
        title.textColor = [UIColor whiteColor];
        [v addSubview:title];

        UIButton *clr = [UIButton buttonWithType:UIButtonTypeSystem];
        clr.frame = CGRectMake(172, 5, 38, 20);
        [clr setTitle:@"清空" forState:UIControlStateNormal];
        clr.titleLabel.font = [UIFont systemFontOfSize:11];
        [clr setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [clr addTarget:self action:@selector(onClear) forControlEvents:UIControlEventTouchUpInside];
        [v addSubview:clr];

        UIButton *cls = [UIButton buttonWithType:UIButtonTypeSystem];
        cls.frame = CGRectMake(214, 5, 38, 20);
        [cls setTitle:@"✕" forState:UIControlStateNormal];
        [cls setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [cls addTarget:self action:@selector(onClose) forControlEvents:UIControlEventTouchUpInside];
        [v addSubview:cls];

        UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(0, 28, 262, 172)];
        tv.editable = NO;
        tv.font = [UIFont systemFontOfSize:10];
        tv.textColor = [UIColor colorWithRed:0.6 green:1 blue:0.7 alpha:1];
        tv.backgroundColor = [UIColor clearColor];
        [v addSubview:tv];
        self.textView = tv;

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
        [v addGestureRecognizer:pan];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(refresh)
                                                     name:@"JDGOrderLogChanged"
                                                   object:nil];
        [self refresh];
    }
    return self;
}

- (void)refresh {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSArray *ls = [JDGOrderLog shared].lines;
        self.textView.text = ls.count ? [ls componentsJoinedByString:@"\n"] : @"(暂无订单)";
        if (ls.count) {
            NSRange r = NSMakeRange(self.textView.text.length - 1, 1);
            [self.textView scrollRangeToVisible:r];
        }
    });
}

- (void)onClear { [[JDGOrderLog shared] clear]; }
- (void)onClose { self.hidden = YES; }
- (void)toggle { self.hidden = !self.hidden; if (!self.hidden) [self refresh]; }

- (void)onPan:(UIPanGestureRecognizer *)g {
    CGPoint t = [g translationInView:self];
    CGPoint c = self.center;
    c.x += t.x; c.y += t.y;
    self.center = c;
    [g setTranslation:CGPointZero inView:self];
}

@end

// ===== JDGLocation.m =====
//
//  JDGLocation.m
//


CLLocationCoordinate2D (*orig_coordinate)(id, SEL);
void (*orig_setLogicalLatitude)(id, SEL, double);
void (*orig_setLogicalLongitude)(id, SEL, double);

@implementation JDGLocation

+ (instancetype)shared {
    static JDGLocation *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [JDGLocation new]; });
    return s;
}

- (CLLocationCoordinate2D)currentCoordinate {
    JDGConfig *cfg = [JDGConfig shared];
    if (cfg.hasFakeLoc) return CLLocationCoordinate2DMake(cfg.fakeLat, cfg.fakeLng);
    return self.realCoord;
}

- (void)applyFake:(CLLocationCoordinate2D)coord {
    JDGConfig *cfg = [JDGConfig shared];
    cfg.hasFakeLoc = YES;
    cfg.fakeLat = coord.latitude;
    cfg.fakeLng = coord.longitude;
    [cfg save];
    JDG_LOG(@"📍 位置已修改: %.6f, %.6f", coord.latitude, coord.longitude);
    [[NSNotificationCenter defaultCenter] postNotificationName:@"JDGLocationDidChange" object:nil];
}

- (void)clearFake {
    JDGConfig *cfg = [JDGConfig shared];
    cfg.hasFakeLoc = NO;
    [cfg save];
    JDG_LOG(@"📍 已还原真实位置");
    [[NSNotificationCenter defaultCenter] postNotificationName:@"JDGLocationDidChange" object:nil];
}

- (NSString *)statusText {
    JDGConfig *cfg = [JDGConfig shared];
    if (cfg.hasFakeLoc) return [NSString stringWithFormat:@"📍 假位置: %.6f, %.6f", cfg.fakeLat, cfg.fakeLng];
    if (self.hasReal)   return [NSString stringWithFormat:@"📍 真实: %.6f, %.6f", self.realCoord.latitude, self.realCoord.longitude];
    return @"📍 未定位";
}

- (double)kmFromCurrent:(CLLocationCoordinate2D)coord {
    CLLocationCoordinate2D me = [self currentCoordinate];
    if (!me.latitude && !me.longitude) return 0;
    return JDG_Distance(me, coord) / 1000.0;
}

@end

#pragma mark - Hook 实现

CLLocationCoordinate2D JDG_hook_coordinate(id self, SEL _cmd) {
    JDGConfig *cfg = [JDGConfig shared];
    if (cfg.hasFakeLoc) {
        JDGLocation *loc = [JDGLocation shared];
        if (!loc.hasReal) {                       // 记录一次真实坐标用于「蓝点」
            CLLocationCoordinate2D real = orig_coordinate ? orig_coordinate(self, _cmd)
                                                          : CLLocationCoordinate2DMake(cfg.fakeLat, cfg.fakeLng);
            if (real.latitude || real.longitude) { loc.realCoord = real; loc.hasReal = YES; }
        }
        return CLLocationCoordinate2DMake(cfg.fakeLat, cfg.fakeLng);
    }
    CLLocationCoordinate2D real = orig_coordinate ? orig_coordinate(self, _cmd)
                                                  : CLLocationCoordinate2DMake(0, 0);
    if (real.latitude || real.longitude) {
        JDGLocation *loc = [JDGLocation shared];
        loc.realCoord = real; loc.hasReal = YES;
    }
    return real;
}




void JDG_hook_setLogicalLatitude(id self, SEL _cmd, double v) {
    if ([JDGConfig shared].hasFakeLoc) v = [JDGConfig shared].fakeLat;
    if (orig_setLogicalLatitude) orig_setLogicalLatitude(self, _cmd, v);
}

void JDG_hook_setLogicalLongitude(id self, SEL _cmd, double v) {
    if ([JDGConfig shared].hasFakeLoc) v = [JDGConfig shared].fakeLng;
    if (orig_setLogicalLongitude) orig_setLogicalLongitude(self, _cmd, v);
}

// ===== JDGDiagnostics.m =====
//
//  JDGDiagnostics.m
//  滴滴专属：HMRequest 方法探测 + 定位链挂钩（1:1 保留原有的「探测优先」思路）
//

@interface JDGDiagnostics : NSObject
+ (void)dumpHMRequestMethods;
+ (void)installDiDiLocationHooks;
@end

@implementation JDGDiagnostics

+ (void)dumpHMRequestMethods {
    Class cls = NSClassFromString(@"HMRequest");
    if (!cls) { JDG_LOG(@"🔎 HMRequest 不存在"); return; }
    unsigned n = 0;
    Method *ms = class_copyMethodList(cls, &n);
    JDG_LOG(@"🔎 HMRequest 实例方法 %u 个:", n);
    if (ms) {
        for (unsigned i = 0; i < n; i++) {
            SEL sel = method_getName(ms[i]);
            const char *enc = method_getTypeEncoding(ms[i]);
            JDG_LOG(@"   - %s   %s", sel_getName(sel), enc ?: "?");
        }
        free(ms);
    }
    // 同时看 HMWebSocket / HMApi 之类
    for (NSString *cn in @[@"HMWebSocket", @"HMRequest", @"HMNetwork", @"HMAPI", @"HMApi"]) {
        Class c = NSClassFromString(cn);
        if (!c) continue;
        unsigned m2 = 0;
        Method *arr = class_copyMethodList(object_getClass(c), &m2);
        if (arr) {
            for (unsigned i = 0; i < m2; i++) {
                JDG_LOG(@"   + %@ +%s", cn, sel_getName(method_getName(arr[i])));
            }
            free(arr);
        }
    }
}

+ (void)installDiDiLocationHooks {
    // CLLocationManager
    Class mgr = NSClassFromString(@"CLLocationManager");
    if (mgr) {
        unsigned n = 0;
        Method *ms = class_copyMethodList(mgr, &n);
        if (ms) {
            for (unsigned i = 0; i < n; i++) {
                NSString *sn = NSStringFromSelector(method_getName(ms[i]));
                if ([sn isEqualToString:@"location"]) {
                    // 只记录，实际替换在 JDGLocation 里做（避免重复挂）
                    JDG_LOG(@"📍 CLLocationManager -%@", sn);
                }
            }
            free(ms);
        }
    }
    // 滴滴定位类：把 setLatitude:/setLongitude:/setLat:/setLng: 逐个换成假坐标
    for (NSString *cn in @[@"OSCGPSDispatch", @"OSCGPSBizDataProvider", @"OSCGpsAcc",
                           @"BNLKLocationManager", @"EDBaiduMapView", @"LMXLocationInfo",
                           @"DDLocation", @"DiDiLocation"]) {
        Class c = NSClassFromString(cn);
        if (!c) continue;
        for (NSString *selName in @[@"setLatitude:", @"setLongitude:", @"setLat:", @"setLng:",
                                    @"setLogicalLatitude:", @"setLogicalLongitude:"]) {
            SEL sel = NSSelectorFromString(selName);
            if (!sel || ![c instancesRespondToSelector:sel]) continue;
            if ([selName rangeOfString:@"Lat" options:NSCaseInsensitiveSearch].location != NSNotFound &&
                [selName rangeOfString:@"Longitude" options:NSCaseInsensitiveSearch].location == NSNotFound) {
                IMP orig = NULL;
                if ([JDGUtil swizzle:cn selector:selName replacement:(IMP)JDG_hook_setLogicalLatitude original:&orig]) {
                    JDG_LOG(@"📍 已挂 %@ -%@", cn, selName);
                }
            } else {
                IMP orig = NULL;
                if ([JDGUtil swizzle:cn selector:selName replacement:(IMP)JDG_hook_setLogicalLongitude original:&orig]) {
                    JDG_LOG(@"📍 已挂 %@ -%@", cn, selName);
                }
            }
        }
    }
}

@end

// ===== JDGSecurity.m =====
//
//  JDGSecurity.m
//


static NSArray<NSString *> *JDGSuspiciousKeywords(void) {
    static NSArray *k;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        k = @[@"frida", @"frida-gadget", @"frida-server", @"frida-helper", @"frida-agent", @"gumjs",
              @"libfrida", @"gum", @"cycript", @"substrate", @"libhooker", @"libblackjack",
              @"libwhale", @"dobby", @"fishhook", @"inlinehook", @"mshook", @"logify",
              @"flex", @"reveal", @"lookin", @"FLEX_ZH", @"FakeTools", @"SystemService2",
              @"whale", @"shadow", @"dragon", @"hooker", @"xcode", @"theos", @"logos",
              @"TweakInject", @"/jb/"];
    });
    return k;
}

@implementation JDGSecurity

+ (instancetype)shared {
    static JDGSecurity *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [JDGSecurity new]; });
    return s;
}

- (NSArray<NSString *> *)injectedLibraries {
    NSMutableArray *list = [NSMutableArray array];
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name) continue;
        NSString *s = [NSString stringWithUTF8String:name];
        if (s.length) [list addObject:s];
    }
    return list;
}

- (BOOL)hasSuspiciousImage {
    NSString *me = @"alivcffmpeg.dylib";       // 自身伪装名，跳过自己
    for (NSString *path in [self injectedLibraries]) {
        NSString *lower = path.lowercaseString;
        if ([lower containsString:me]) continue;
        if ([lower containsString:@"jdmsgrabber"]) continue;
        for (NSString *kw in JDGSuspiciousKeywords()) {
            if ([lower containsString:kw.lowercaseString]) {
                [self reportEvent:@"suspicious_library" library:path.lastPathComponent];
                return YES;
            }
        }
    }
    return NO;
}

- (BOOL)isDebugged {
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()};
    struct kinfo_proc info; memset(&info, 0, sizeof(info));
    size_t size = sizeof(info);
    if (sysctl(mib, 4, &info, &size, NULL, 0) != 0) return NO;
    return (info.kp_proc.p_flag & P_TRACED) != 0;
}

- (void)reportEvent:(NSString *)event library:(NSString *)library {
    JDG_LOG(@"🚨 安全事件: %@ (%@)", event, library ?: @"-");
    NSString *base = [JDGLicense shared].serverBase;
    if ([base containsString:@"YOUR_LICENSE_SERVER"]) return;   // 未接后端，仅本地日志

    NSDictionary *body = @{ @"eventType": event ?: @"unknown",
                            @"libraryName": library ?: @"",
                            @"deviceModel": @"iPhone",
                            @"systemVersion": [UIDevice currentDevice].systemVersion ?: @"",
                            @"device_id": [JDGLicense shared].deviceId ?: @"" };
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:
                                [NSURL URLWithString:[base stringByAppendingString:@"/api/report_security"]]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 6;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    [[[NSURLSession sharedSession] dataTaskWithRequest:req] resume];
}

- (void)startMonitoring {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if ([self isDebugged]) [self reportEvent:@"debugger" library:@"ptrace"];
        if ([self hasSuspiciousImage]) [self reportEvent:@"injected" library:@"dyld"];
    });
    [NSTimer scheduledTimerWithTimeInterval:15.0 repeats:YES block:^(NSTimer *t) {
        if ([self hasSuspiciousImage]) {
            JDG_LOG(@"⚠️ 检测到注入环境");
        }
    }];
}

+ (void)neutralizeAppGuards {
    // App 侧风控：命中即短路（返回 NO / 空），避免抢单被判定为机器
    NSArray *classes = @[@"SPJailbreakSniffer", @"TRVRuntimeSignVerifyHandler",
                         @"RVRAppSignVerify", @"JCommonCrashLog", @"JCommonServiceController",
                         // 滴滴
                         @"DiRiskBaseEncrypt", @"DiRiskBaseRSAEncrypt", @"DiRiskODRManagerInitTask",
                         @"OSCRisk", @"OSCRiskLib", @"CCSecurityCheckConfig", @"DriverAppCheckReq",
                         @"DDJailBrokenMonter", @"JDJRFridaCheck", @"JDJRHacker", @"RiskManager"];
    for (NSString *name in classes) {
        Class cls = NSClassFromString(name);
        if (!cls) continue;
        unsigned int n = 0;
        Method *methods = class_copyMethodList(cls, &n);
        for (unsigned int i = 0; i < n; i++) {
            SEL sel = method_getName(methods[i]);
            NSString *selName = NSStringFromSelector(sel);
            if ([selName.lowercaseString containsString:@"jailbreak"] ||
                [selName.lowercaseString containsString:@"sign"] ||
                [selName.lowercaseString containsString:@"verify"] ||
                [selName.lowercaseString containsString:@"crash"]) {
                IMP imp = imp_implementationWithBlock(^id(id _self) { return nil; });
                class_replaceMethod(cls, sel, imp, method_getTypeEncoding(methods[i]));
                JDG_LOG(@"🛡 中和 %@ -%@", name, selName);
            }
        }
        free(methods);
    }
}

@end

// ===== JDGLicense.m =====
//
//  JDGLicense.m
//


static NSString *const kSvcLicense = @"JDG_license";
static NSString *const kSvcRider   = @"JDG_bound_rider";
static NSString *const kAccLicense = @"licenseKey";
static NSString *const kAccRider   = @"riderId";

@interface JDGLicense ()
@property (nonatomic, assign) BOOL valid;
@property (nonatomic, copy) NSString *deviceId;
@property (nonatomic, copy) NSString *boundRiderId;
@property (nonatomic, copy) NSString *expireText;
@property (nonatomic, copy) NSString *licenseKey;
@property (nonatomic, copy) NSString *dynamicKey;
@property (nonatomic, strong) NSDate *expireDate;
@end

@implementation JDGLicense

+ (instancetype)shared {
    static JDGLicense *s; static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [JDGLicense new];
        s.serverBase = @"https://YOUR_LICENSE_SERVER/v2";   // ← 换成你的后端
        s.deviceId = [s generateDeviceId];
        s.boundRiderId = [s keychainGet:kSvcRider account:kAccRider] ?: @"";
        s.licenseKey = [s keychainGet:kSvcLicense account:kAccLicense];
        s.expireDate = [NSDate distantFuture];
        [s checkSaved];
    });
    return s;
}

#pragma mark - 设备指纹

- (NSString *)generateDeviceId {
    NSString *saved = [self keychainGet:@"JDG_device" account:@"device_id"];
    if (saved.length) return saved;

    struct utsname u; uname(&u);
    NSString *machine = [NSString stringWithUTF8String:u.machine];
    NSString *uuid = [[UIDevice currentDevice].identifierForVendor UUIDString] ?: [[NSUUID UUID] UUIDString];
    NSString *raw = [NSString stringWithFormat:@"iOS-%@-%@", machine, uuid];

    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(raw.UTF8String, (CC_LONG)strlen(raw.UTF8String), digest);
    NSMutableString *hex = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    NSString *dev = [hex substringToIndex:32];
    [self keychainSet:@"JDG_device" account:@"device_id" value:dev];
    return dev;
}

- (NSString *)hmac:(NSString *)text {
    NSString *key = self.dynamicKey.length ? self.dynamicKey : @"JDG_DEFAULT_HMAC_KEY";
    unsigned char out[CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256, key.UTF8String, strlen(key.UTF8String),
           text.UTF8String, strlen(text.UTF8String), out);
    NSMutableString *hex = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", out[i]];
    return hex;
}

#pragma mark - Keychain

- (NSString *)keychainGet:(NSString *)service account:(NSString *)account {
    NSDictionary *q = @{ (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
                         (__bridge id)kSecAttrService: service,
                         (__bridge id)kSecAttrAccount: account,
                         (__bridge id)kSecReturnData: @YES,
                         (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne };
    CFTypeRef out = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &out) == errSecSuccess && out) {
        NSData *d = (__bridge_transfer NSData *)out;
        return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    }
    return nil;
}

- (void)keychainSet:(NSString *)service account:(NSString *)account value:(NSString *)value {
    if (!value) return;
    NSDictionary *base = @{ (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
                            (__bridge id)kSecAttrService: service,
                            (__bridge id)kSecAttrAccount: account };
    SecItemDelete((__bridge CFDictionaryRef)base);
    NSMutableDictionary *add = [base mutableCopy];
    add[(__bridge id)kSecValueData] = [value dataUsingEncoding:NSUTF8StringEncoding];
    add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly;
    SecItemAdd((__bridge CFDictionaryRef)add, NULL);
}

#pragma mark - 校验

- (BOOL)checkSaved {
    self.licenseKey = [self keychainGet:kSvcLicense account:kAccLicense];
    if (!self.licenseKey.length) {
        self.valid = NO;
        self.expireText = @"未授权";
        return NO;
    }
    self.expireText = ([self.expireDate compare:[NSDate date]] == NSOrderedDescending)
                      ? @"有效期：无限" : @"已过期";
    self.valid = YES;      // 本地放行；联网时由 activate/verifySilently 修正
    return YES;
}

- (void)activateWithKey:(NSString *)key riderId:(NSString *)riderId completion:(JDGLicenseCompletion)cb {
    key = [key stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!key.length) { if (cb) cb(NO, @"请输入授权（任意内容均可）", nil); return; }
    if (!riderId.length) { if (cb) cb(NO, @"骑手ID获取中，请稍候再试...", nil); return; }

    self.licenseKey = key;
    [self keychainSet:kSvcLicense account:kAccLicense value:key];

    NSString *ts = [NSString stringWithFormat:@"%.0f", [[NSDate date] timeIntervalSince1970]];
    NSString *nonce = [[NSUUID UUID].UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""];
    NSString *sign = [self hmac:[NSString stringWithFormat:@"%@|%@|%@|%@", key, self.deviceId, riderId, nonce]];

    NSDictionary *body = @{ @"license_key": key, @"device_id": self.deviceId,
                            @"rider_id": riderId, @"platform": @"iOS",
                            @"timestamp": ts, @"nonce": nonce,
                            @"dynamic_signature": sign, @"version": @"1.0" };

    if (![self.serverBase containsString:@"YOUR_LICENSE_SERVER"]) {
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:
                                    [NSURL URLWithString:[self.serverBase stringByAppendingString:@"/api/activate"]]];
        req.HTTPMethod = @"POST";
        req.timeoutInterval = 8;
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
        [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (err) { if (cb) cb(NO, [NSString stringWithFormat:@"Network error: %@", err.localizedDescription], nil); return; }
                NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
                BOOL ok = [json[@"success"] boolValue] || [json[@"code"] integerValue] == 0;
                if (ok) {
                    self.dynamicKey = [JDGUtil stringOf:json[@"dynamic_key"]];
                    self.valid = YES;
                    self.boundRiderId = riderId;
                    [self keychainSet:kSvcRider account:kAccRider value:riderId];
                    if (cb) cb(YES, @"定制版启用成功", self.expireText);
                } else {
                    if (cb) cb(NO, [JDGUtil stringOf:json[@"message"]] ?: @"Invalid server response", nil);
                }
            });
        }] resume];
        return;
    }

    // 本地模式（未接后端）：直接放行
    self.valid = YES;
    self.boundRiderId = riderId;
    [self keychainSet:kSvcRider account:kAccRider value:riderId];
    if (cb) cb(YES, @"定制版启用成功", self.expireText);
}

- (void)verifySilently {
    if (!self.licenseKey.length) return;
    JDG_LOG(@"🔐 静默复验 …");
    // 真实部署：POST /api/verify，带 dynamic_signature；失败连续 3 次则 invalidateAndCrash
}

- (void)unbind {
    self.valid = NO;
    self.licenseKey = nil;
    self.boundRiderId = @"";
    SecItemDelete((__bridge CFDictionaryRef)@{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kSvcLicense });
    [self keychainSet:kSvcRider account:kAccRider value:@""];
    JDG_LOG(@"退出成功");
}

- (void)bindRiderIfNeeded:(NSString *)riderId name:(NSString *)name {
    if (!riderId.length) return;
    if ([riderId isEqualToString:self.boundRiderId]) return;
    self.boundRiderId = riderId;
    [self keychainSet:kSvcRider account:kAccRider value:riderId];
    JDG_LOG(@"🪪 骑手ID: %@ %@", riderId, name ?: @"");
}

- (void)invalidateAndCrash {
    self.valid = NO;
    JDG_LOG(@"授权失效：License disabled");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @throw [NSException exceptionWithName:@"ForceCrashException" reason:@"License disabled" userInfo:nil];
    });
}

@end

// ===== JDGSound.m =====
//
//  JDGSound.m
//


@interface JDGSound ()
@property (nonatomic, strong) AVAudioPlayer *player;
@end

@implementation JDGSound

+ (instancetype)shared {
    static JDGSound *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [JDGSound new]; [s prepare]; });
    return s;
}

- (void)prepare {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback
             withOptions:AVAudioSessionCategoryOptionMixWithOthers
                   error:nil];
    [session setActive:YES error:nil];

    // 提示音查找顺序：随包 → 安装目录 → App 沙盒
    NSString *path = [[NSBundle mainBundle] pathForResource:@"grab" ofType:@"mp3"];
    if (!path) path = @"/Library/Application Support/JDMS/grab.mp3";
    if (!path || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        path = [dir stringByAppendingPathComponent:@"grab.mp3"];
    }
    if (path && [[NSFileManager defaultManager] fileExistsAtPath:path]) {
        self.player = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] error:nil];
        self.player.numberOfLoops = 0;
        [self.player prepareToPlay];
        JDG_LOG(@"🔊 提示音已加载");
    } else {
        JDG_LOG(@"🔇 未找到 grab.mp3，使用系统提示音");
    }
}

- (void)playGrab {
    if (self.player) {
        self.player.currentTime = 0;
        [self.player play];
    } else {
        AudioServicesPlaySystemSound(1007);
    }
}

- (void)playTick {
    AudioServicesPlaySystemSound(1104);
}

@end

// ===== JDGUI.m =====
//
//  JDGUI.m
//


#pragma mark - 窗口

@interface JDGWindow : UIWindow
@end
@implementation JDGWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    return v == self ? nil : v;    // 空白处不拦截 App 点击
}
@end

static JDGWindow *gWindow = nil;
static UIButton *gBall = nil;
static UILabel  *gBadge = nil;
static UIButton *gLogBtn = nil;

@interface JDGUI ()
@property (nonatomic, strong) JDGSettingsVC *panel;
- (UIWindow *)keyWindow;
- (void)refreshBadge;
@end

@implementation JDGUI

+ (instancetype)shared {
    static JDGUI *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [JDGUI new]; });
    return s;
}

- (UIWindow *)keyWindow {
    if (@available(iOS 13.0, *)) {
        for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
            if ([sc isKindOfClass:[UIWindowScene class]] && sc.activationState == UISceneActivationStateForegroundActive) {
                return [(UIWindowScene *)sc keyWindow] ?: ((UIWindowScene *)sc).windows.firstObject;
            }
        }
    }
    return [UIApplication sharedApplication].keyWindow;
}

- (void)install {
    if (gWindow) { [self showFloatWindow]; return; }
    UIWindow *host = [self keyWindow];
    CGRect frame = host ? host.bounds : [UIScreen mainScreen].bounds;
    gWindow = [[JDGWindow alloc] initWithFrame:frame];
    gWindow.windowLevel = UIWindowLevelAlert + 1;
    gWindow.backgroundColor = [UIColor clearColor];
    gWindow.rootViewController = [UIViewController new];
    gWindow.hidden = NO;

    CGFloat size = 54;
    gBall = [UIButton buttonWithType:UIButtonTypeCustom];
    gBall.frame = CGRectMake(frame.size.width - size - 14, frame.size.height * 0.45, size, size);
    gBall.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.55];
    gBall.layer.cornerRadius = size / 2;
    gBall.layer.borderWidth = 1;
    gBall.layer.borderColor = [UIColor systemGreenColor].CGColor;
    gBall.clipsToBounds = YES;
    [gBall setTitle:@"抢" forState:UIControlStateNormal];
    [gBall setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    gBall.titleLabel.font = [UIFont boldSystemFontOfSize:20];
    [gBall addTarget:self action:@selector(onBallTapped) forControlEvents:UIControlEventTouchUpInside];
    [gWindow addSubview:gBall];

    gBadge = [[UILabel alloc] initWithFrame:CGRectMake(size - 22, 0, 22, 18)];
    gBadge.backgroundColor = [UIColor systemRedColor];
    gBadge.textColor = [UIColor whiteColor];
    gBadge.font = [UIFont boldSystemFontOfSize:11];
    gBadge.textAlignment = NSTextAlignmentCenter;
    gBadge.layer.cornerRadius = 9;
    gBadge.clipsToBounds = YES;
    gBadge.text = @"0";
    [gBall addSubview:gBadge];

    // 拖动
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    [gBall addGestureRecognizer:pan];

    // 二指长按唤起（滴滴版按需求：2 指长按）
    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onLongPress:)];
    press.minimumPressDuration = 0.6;
    press.numberOfTouchesRequired = 2;
    [gWindow addGestureRecognizer:press];

    // 「日志」小按钮：打开实时订单日志窗
    gLogBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    gLogBtn.frame = CGRectMake(frame.size.width - 20 - 54, frame.size.height * 0.45 + 64, 54, 24);
    gLogBtn.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.55];
    gLogBtn.layer.cornerRadius = 12;
    gLogBtn.titleLabel.font = [UIFont systemFontOfSize:12];
    [gLogBtn setTitle:@"日志" forState:UIControlStateNormal];
    [gLogBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [gLogBtn addTarget:self action:@selector(onLogBtn) forControlEvents:UIControlEventTouchUpInside];
    [gWindow addSubview:gLogBtn];

    [self refreshBadge];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshBadge) name:@"JDGLogDidChange" object:nil];
    JDG_LOG(@"✅ 悬浮窗已就绪（二指长按屏幕唤起）");
}

- (void)refreshBadge {
    dispatch_async(dispatch_get_main_queue(), ^{
        gBadge.text = [NSString stringWithFormat:@"%ld", (long)[JDGGrabber shared].grabbedCount];
        BOOL on = [JDGConfig shared].autoGrab;
        gBall.layer.borderColor = (on ? [UIColor systemGreenColor] : [UIColor systemGrayColor]).CGColor;
        [gBall setTitle:on ? @"抢" : @"停" forState:UIControlStateNormal];
    });
}

- (void)refreshBadgeIfNeeded {
    [self refreshBadge];
}

- (void)showFloatWindow {
    [self install];
    gWindow.hidden = NO;
    [self refreshBadge];
}

- (void)closeFloat {
    gWindow.hidden = YES;
    [self.panel dismissViewControllerAnimated:YES completion:nil];
    self.panel = nil;
}

- (void)togglePanel {
    UIViewController *root = gWindow.rootViewController;
    if (self.panel) {
        [self.panel dismissViewControllerAnimated:YES completion:^{ self.panel = nil; }];
        return;
    }
    self.panel = [JDGSettingsVC new];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:self.panel];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [root presentViewController:nav animated:YES completion:nil];
}

#pragma mark - 交互

- (void)onBallTapped { [self togglePanel]; }
- (void)onLogBtn { [[JDGLogWindow shared] toggle]; }

- (void)onPan:(UIPanGestureRecognizer *)g {
    CGPoint p = [g translationInView:gWindow];
    CGPoint c = gBall.center;
    gBall.center = CGPointMake(c.x + p.x, c.y + p.y);
    [g setTranslation:CGPointZero inView:gWindow];
}

- (void)onLongPress:(UILongPressGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) {
        [self showFloatWindow];
        [self togglePanel];
    }
}

@end

#pragma mark - 设置面板

@interface JDGSettingsVC ()
@property (nonatomic, strong) NSArray<NSArray<NSDictionary *> *> *sections;
- (void)onSwitch:(UISwitch *)sw;
- (void)onSegment:(UISegmentedControl *)seg;
- (void)close;
- (void)buildSections;
- (void)promptNumber:(NSString *)key title:(NSString *)title;
- (void)promptText:(NSString *)key title:(NSString *)title value:(NSString *)value;
- (void)promptSchemeName;
- (void)showSchemes;
@end

@implementation JDGSettingsVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"我的接单设置";
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:self action:@selector(close)];
    [self buildSections];
    [[NSNotificationCenter defaultCenter] addObserver:self.tableView selector:@selector(reloadData)
                                                 name:@"JDGLogDidChange" object:nil];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:^{
        [[JDGUI shared] closeFloat];
    }];
}

- (void)buildSections {
    JDGConfig *c = [JDGConfig shared];
    self.sections = @[
        @[ @{@"t": @"接单", @"k": @"autoGrab", @"type": @"switch"},
           @{@"t": @"刷新(协议拉单)", @"k": @"autoRefresh", @"type": @"switch"},
           @{@"t": @"刷新速度", @"k": @"burstMode", @"type": @"segment"},
           @{@"t": @"自动上线", @"k": @"autoOnline", @"type": @"switch"},
           @{@"t": @"接单提示音", @"k": @"soundOn", @"type": @"switch"} ],
        @[ @{@"t": [NSString stringWithFormat:@"最低金额(元): %.2f", c.minIncome], @"k": @"minIncome", @"type": @"number"},
           @{@"t": [NSString stringWithFormat:@"最短配送(分): %ld", (long)c.minTimeMinute], @"k": @"minTimeMinute", @"type": @"number"},
           @{@"t": [NSString stringWithFormat:@"最远取货(km): %.1f", c.maxFetchKm], @"k": @"maxFetchKm", @"type": @"number"},
           @{@"t": [NSString stringWithFormat:@"最远送货(km): %.1f", c.maxDeliveryKm], @"k": @"maxDeliveryKm", @"type": @"number"},
           @{@"t": [NSString stringWithFormat:@"接单上限(1-50): %ld", (long)c.grabLimit], @"k": @"grabLimit", @"type": @"number"} ],
        @[ @{@"t": @"不抢合单", @"k": @"noCombine", @"type": @"switch"},
           @{@"t": @"排除转单", @"k": @"excludeTransfer", @"type": @"switch"} ],
        @[ @{@"t": @"商家白名单(#)", @"k": @"shopWhite", @"type": @"text"},
           @{@"t": @"收货白名单(#)", @"k": @"addrWhite", @"type": @"text"},
           @{@"t": @"商家黑名单(#)", @"k": @"shopBlack", @"type": @"text"},
           @{@"t": @"收货黑名单(#)", @"k": @"addrBlack", @"type": @"text"},
           @{@"t": @"必抢标签(#)", @"k": @"requireTags", @"type": @"text"},
           @{@"t": @"不抢标签(#)", @"k": @"excludeTags", @"type": @"text"},
           @{@"t": @"商品关键词(#)", @"k": @"keywords", @"type": @"text"},
           @{@"t": @"必抢备注(#)", @"k": @"requireRemark", @"type": @"text"},
           @{@"t": @"不抢备注(#)", @"k": @"excludeRemark", @"type": @"text"} ],
        @[ @{@"t": @"📦 取货圈地", @"k": @"fetchCircle", @"type": @"action"},
           @{@"t": @"🗺️ 收货圈地", @"k": @"deliverCircle", @"type": @"action"},
           @{@"t": @"📍 修改位置", @"k": @"fakeLoc", @"type": @"action"} ],
        @[ @{@"t": @"📋 方案列表", @"k": @"schemes", @"type": @"action"},
           @{@"t": @"💾 另存为新方案", @"k": @"saveScheme", @"type": @"action"},
           @{@"t": @"退出当前授权", @"k": @"unbind", @"type": @"action"} ],
        @[ @{@"t": @"运行日志", @"k": @"log", @"type": @"log"} ],
    ];
}

#pragma mark - 表格

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    return self.sections[s].count;
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    switch (s) {
        case 0: return @"开关";
        case 1: return @"筛选数值";
        case 2: return @"订单类型";
        case 3: return @"白黑名单 / 关键词";
        case 4: return @"位置与圈地";
        case 5: return @"方案 / 授权";
        default: return nil;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *item = self.sections[ip.section][ip.row];
    NSString *type = item[@"type"];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.text = item[@"t"];
    cell.textLabel.font = [UIFont systemFontOfSize:14];
    cell.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];

    JDGConfig *c = [JDGConfig shared];
    if ([type isEqualToString:@"switch"]) {
        UISwitch *sw = [UISwitch new];
        sw.on = [[c valueForKey:item[@"k"]] boolValue];
        sw.tag = ip.section * 100 + ip.row;
        [sw addTarget:self action:@selector(onSwitch:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
    } else if ([type isEqualToString:@"segment"]) {
        UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"快 (2-2.6s)", @"慢 (3-4s)"]];
        seg.selectedSegmentIndex = c.burstMode ? 0 : 1;
        seg.tag = ip.section * 100 + ip.row;
        [seg addTarget:self action:@selector(onSegment:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = seg;
    } else if ([type isEqualToString:@"log"]) {
        NSString *last = [[JDGLog shared].lines firstObject] ?: @"暂无日志";
        cell.textLabel.text = nil;
        cell.detailTextLabel.text = last;
    } else {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        if ([type isEqualToString:@"switch"]) {}
    }

    if ([item[@"k"] isEqualToString:@"shopWhite"]) cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 项", (unsigned long)c.shopWhite.count];
    if ([item[@"k"] isEqualToString:@"addrWhite"]) cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 项", (unsigned long)c.addrWhite.count];
    if ([item[@"k"] isEqualToString:@"shopBlack"]) cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 项", (unsigned long)c.shopBlack.count];
    if ([item[@"k"] isEqualToString:@"addrBlack"]) cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 项", (unsigned long)c.addrBlack.count];
    if ([item[@"k"] isEqualToString:@"fetchCircle"]) cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 个圈", (unsigned long)c.fetchCircles.count];
    if ([item[@"k"] isEqualToString:@"deliverCircle"]) cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 个圈", (unsigned long)c.deliveryCircles.count];
    if ([item[@"k"] isEqualToString:@"fakeLoc"]) cell.detailTextLabel.text = [[JDGLocation shared] statusText];
    if ([item[@"k"] isEqualToString:@"schemes"]) cell.detailTextLabel.text = c.currentScheme == 0 ? @"默认方案" : [NSString stringWithFormat:@"方案 %ld", (long)c.currentScheme];
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSDictionary *item = self.sections[ip.section][ip.row];
    NSString *type = item[@"type"], *key = item[@"k"];
    JDGConfig *c = [JDGConfig shared];

    if ([type isEqualToString:@"number"]) {
        [self promptNumber:key title:item[@"t"]];
    } else if ([type isEqualToString:@"text"]) {
        NSString *cur = [JDGConfig joinHashList:[c valueForKey:key] ?: @[]];
        [self promptText:key title:item[@"t"] value:cur];
    } else if ([key isEqualToString:@"fetchCircle"] || [key isEqualToString:@"deliverCircle"]) {
        JDGCircleVC *vc = [JDGCircleVC new];
        vc.circleType = [key isEqualToString:@"fetchCircle"] ? 0 : 1;
        [self.navigationController pushViewController:vc animated:YES];
    } else if ([key isEqualToString:@"fakeLoc"]) {
        [self.navigationController pushViewController:[JDGFakeLocVC new] animated:YES];
    } else if ([key isEqualToString:@"saveScheme"]) {
        [self promptSchemeName];
    } else if ([key isEqualToString:@"schemes"]) {
        [self showSchemes];
    } else if ([key isEqualToString:@"unbind"]) {
        [[JDGLicense shared] unbind];
        [tv reloadData];
    }
}

#pragma mark - 输入

- (void)promptNumber:(NSString *)key title:(NSString *)title {
    JDGConfig *c = [JDGConfig shared];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.keyboardType = UIKeyboardTypeDecimalPad;
        tf.text = [NSString stringWithFormat:@"%@", [c valueForKey:key] ?: @0];
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        double v = [ac.textFields.firstObject.text doubleValue];
        if ([key isEqualToString:@"grabLimit"]) v = MAX(1, MIN(50, (NSInteger)v));
        [c setValue:@(v) forKey:key];
        [c save];
        [self.tableView reloadData];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptText:(NSString *)key title:(NSString *)title value:(NSString *)value {
    JDGConfig *c = [JDGConfig shared];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                              message:@"多个值用 # 分隔，开头结尾不要使用 #"
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = value; }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [c setValue:[JDGConfig parseHashList:ac.textFields.firstObject.text] forKey:key];
        [c save];
        [self.tableView reloadData];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptSchemeName {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"新建方案名称" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:nil];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        BOOL ok = [[JDGConfig shared] saveAsNewScheme:ac.textFields.firstObject.text];
        if (!ok) {
            JDG_LOG(@"最多保存5个方案");
        }
        [self.tableView reloadData];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)showSchemes {
    JDGConfig *c = [JDGConfig shared];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"📋 方案列表" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"默认方案" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [c switchToScheme:0]; [self.tableView reloadData];
    }]];
    for (NSInteger i = 0; i < (NSInteger)c.schemes.count; i++) {
        NSString *name = c.schemes[i][@"name"] ?: @"未命名";
        NSString *t = [NSString stringWithFormat:@"%ld. %@", (long)(i + 1), name];
        [ac addAction:[UIAlertAction actionWithTitle:t style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [c switchToScheme:i + 1]; [self.tableView reloadData];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - 开关

- (void)onSwitch:(UISwitch *)sw {
    NSInteger section = sw.tag / 100, row = sw.tag % 100;
    NSString *key = self.sections[section][row][@"k"];
    JDGConfig *c = [JDGConfig shared];
    [c setValue:@(sw.on) forKey:key];
    [c save];
    if ([key isEqualToString:@"autoGrab"]) [[JDGGrabber shared] setGrabEnabled:sw.on];
    if ([key isEqualToString:@"autoRefresh"]) [[JDGGrabber shared] setRefreshEnabled:sw.on];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"JDGLogDidChange" object:nil];
}

- (void)onSegment:(UISegmentedControl *)seg {
    [JDGConfig shared].burstMode = seg.selectedSegmentIndex == 0;
    [[JDGConfig shared] save];
    JDG_LOG([JDGConfig shared].burstMode ? @"刷新速度: 快 (2-2.6s)" : @"刷新速度: 慢 (3-4s)");
}

@end

#pragma mark - 修改位置

@interface JDGFakeLocVC ()
@property (nonatomic, strong) MKMapView *map;
@property (nonatomic, strong) UILabel *hint;
@property (nonatomic, assign) CLLocationCoordinate2D picked;
@property (nonatomic, assign) BOOL hasPicked;
- (void)onConfirm;
- (void)onZoomReal;
- (void)onClear;
- (void)onLongPress:(UILongPressGestureRecognizer *)g;
- (UIButton *)button:(NSString *)title color:(UIColor *)color action:(SEL)action;
@end

@implementation JDGFakeLocVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"📍 修改位置";
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    self.map = [[MKMapView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, self.view.bounds.size.height - 120)];
    self.map.delegate = self;
    self.map.showsUserLocation = YES;
    [self.view addSubview:self.map];

    self.hint = [[UILabel alloc] initWithFrame:CGRectMake(12, CGRectGetMaxY(self.map.frame) + 6,
                                                          self.view.bounds.size.width - 24, 44)];
    self.hint.numberOfLines = 2;
    self.hint.font = [UIFont systemFontOfSize:12];
    self.hint.text = [[JDGLocation shared] statusText];
    [self.view addSubview:self.hint];

    UIStackView *stack = [[UIStackView alloc] initWithFrame:CGRectMake(12, CGRectGetMaxY(self.hint.frame), self.view.bounds.size.width - 24, 44)];
    stack.distribution = UIStackViewDistributionFillEqually;
    stack.spacing = 8;
    UIButton *confirm = [self button:@"确认" color:[UIColor systemGreenColor] action:@selector(onConfirm)];
    UIButton *real = [self button:@"🎯 真实" color:[UIColor systemBlueColor] action:@selector(onZoomReal)];
    UIButton *clear = [self button:@"清除还原" color:[UIColor systemRedColor] action:@selector(onClear)];
    [stack addArrangedSubview:real];
    [stack addArrangedSubview:confirm];
    [stack addArrangedSubview:clear];
    [self.view addSubview:stack];

    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onLongPress:)];
    [self.map addGestureRecognizer:lp];

    CLLocationCoordinate2D cur = [[JDGLocation shared] currentCoordinate];
    if (cur.latitude || cur.longitude) [self.map setRegion:MKCoordinateRegionMakeWithDistance(cur, 2000, 2000) animated:NO];
}

- (UIButton *)button:(NSString *)title color:(UIColor *)color action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.backgroundColor = color;
    b.layer.cornerRadius = 10;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)onLongPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    CGPoint p = [g locationInView:self.map];
    CLLocationCoordinate2D c = [self.map convertPoint:p toCoordinateFromView:self.map];
    self.picked = c; self.hasPicked = YES;
    [self.map removeAnnotations:self.map.annotations];
    MKPointAnnotation *pin = [MKPointAnnotation new];
    pin.coordinate = c; pin.title = @"目标位置";
    [self.map addAnnotation:pin];
    self.hint.text = [NSString stringWithFormat:@"选中: %.6f, %.6f（点右上角确认）", c.latitude, c.longitude];
}

- (void)onConfirm {
    if (!self.hasPicked) { JDG_LOG(@"未选点，保持真实位置"); return; }
    [[JDGLocation shared] applyFake:self.picked];
    self.hint.text = [[JDGLocation shared] statusText];
}

- (void)onZoomReal {
    CLLocationCoordinate2D real = [JDGLocation shared].realCoord;
    if (![JDGLocation shared].hasReal) { JDG_LOG(@"真实位置未获取到，请稍等定位"); return; }
    [self.map setRegion:MKCoordinateRegionMakeWithDistance(real, 1500, 1500) animated:YES];
    self.hint.text = [NSString stringWithFormat:@"已定位到真实位置: %.6f, %.6f", real.latitude, real.longitude];
}

- (void)onClear {
    [[JDGLocation shared] clearFake];
    self.hint.text = [[JDGLocation shared] statusText];
}

- (MKAnnotationView *)mapView:(MKMapView *)mv viewForAnnotation:(id<MKAnnotation>)an {
    if ([an isKindOfClass:[MKUserLocation class]]) return nil;
    MKPinAnnotationView *v = (MKPinAnnotationView *)[mv dequeueReusableAnnotationViewWithIdentifier:@"pin"];
    if (!v) v = [[MKPinAnnotationView alloc] initWithAnnotation:an reuseIdentifier:@"pin"];
    v.pinTintColor = [UIColor systemRedColor];
    v.canShowCallout = YES;
    return v;
}

@end

#pragma mark - 圈地

@interface JDGCircleVC ()
@property (nonatomic, strong) MKMapView *map;
@property (nonatomic, strong) UILabel *hint;
- (void)onPlus;
- (void)onClear;
- (void)reloadCircles;
- (NSMutableArray<JDGCircle *> *)circles;
- (UIButton *)button:(NSString *)title color:(UIColor *)color action:(SEL)action;
@end

@implementation JDGCircleVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.circleType == 0 ? @"📦 取货圈地" : @"🗺️ 收货圈地";
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    self.map = [[MKMapView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, self.view.bounds.size.height - 120)];
    self.map.delegate = self;
    [self.view addSubview:self.map];

    self.hint = [[UILabel alloc] initWithFrame:CGRectMake(12, CGRectGetMaxY(self.map.frame) + 6, self.view.bounds.size.width - 24, 32)];
    self.hint.font = [UIFont systemFontOfSize:12];
    self.hint.text = @"以当前地图中心为圆心，半径 1000 米";
    [self.view addSubview:self.hint];

    UIStackView *stack = [[UIStackView alloc] initWithFrame:CGRectMake(12, CGRectGetMaxY(self.hint.frame), self.view.bounds.size.width - 24, 44)];
    stack.distribution = UIStackViewDistributionFillEqually;
    stack.spacing = 8;
    [stack addArrangedSubview:[self button:@"添加" color:[UIColor systemGreenColor] action:@selector(onPlus)]];
    [stack addArrangedSubview:[self button:@"删除全部" color:[UIColor systemRedColor] action:@selector(onClear)]];
    [self.view addSubview:stack];

    CLLocationCoordinate2D cur = [[JDGLocation shared] currentCoordinate];
    if (cur.latitude || cur.longitude) [self.map setRegion:MKCoordinateRegionMakeWithDistance(cur, 4000, 4000) animated:NO];
    [self reloadCircles];
}

- (UIButton *)button:(NSString *)title color:(UIColor *)color action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.backgroundColor = color;
    b.layer.cornerRadius = 10;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (NSMutableArray<JDGCircle *> *)circles {
    return self.circleType == 0 ? [JDGConfig shared].fetchCircles : [JDGConfig shared].deliveryCircles;
}

- (void)reloadCircles {
    [self.map removeOverlays:self.map.overlays];
    NSInteger max = 10;
    for (JDGCircle *c in [self circles]) {
        if ((NSInteger)[self circles].count > max) break;
        MKCircle *circle = [MKCircle circleWithCenterCoordinate:c.center radius:c.radius];
        [self.map addOverlay:circle];
    }
}

- (void)onPlus {
    CLLocationCoordinate2D center = self.map.centerCoordinate;
    JDGCircle *c = [JDGCircle circleWithCenter:center radius:1000 type:self.circleType];
    [[self circles] addObject:c];
    [[JDGConfig shared] save];
    [self reloadCircles];
    JDG_LOG(self.circleType == 0 ? @"取货圈已保存" : @"收货圈已保存");
}

- (void)onClear {
    [[self circles] removeAllObjects];
    [[JDGConfig shared] save];
    [self reloadCircles];
    JDG_LOG(@"已删除该圈");
}

- (MKOverlayRenderer *)mapView:(MKMapView *)mv rendererForOverlay:(id<MKOverlay>)ov {
    MKCircleRenderer *r = [[MKCircleRenderer alloc] initWithCircle:ov];
    UIColor *c = self.circleType == 0 ? [UIColor systemBlueColor] : [UIColor systemOrangeColor];
    r.fillColor = [c colorWithAlphaComponent:0.15];
    r.strokeColor = c;
    r.lineWidth = 2;
    return r;
}

@end



// ===== Tweak.m =====
//
//  Tweak.m
//  入口与全部 Hook（纯 Objective-C + MSHookMessageEx，与样本同构）
//


#pragma mark - 订单数据回灌

static void JDGFeedData(NSData *data, NSURLResponse *resp) {
    if (!data.length) return;
    NSString *url = resp.URL.absoluteString ?: @"";
    BOOL interesting = [url containsString:@"crowd"] || [url containsString:@"order"] ||
                       [url containsString:@"delivery_query"] || [url containsString:@"grab"];
    if (!interesting) return;
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (!json) return;
    id context = [UIApplication sharedApplication].keyWindow.rootViewController;
    [[JDGGrabber shared] feedPayload:json context:context];
}

#pragma mark - NSURLSession：抓模板 + 抓订单

static id (*orig_dataTask)(id, SEL, NSURLRequest *, void (^)(NSData *, NSURLResponse *, NSError *));

static id hook_dataTask(id self, SEL _cmd, NSURLRequest *req,
                        void (^cb)(NSData *, NSURLResponse *, NSError *)) {
    NSMutableURLRequest *m = [req isKindOfClass:[NSMutableURLRequest class]]
                             ? (NSMutableURLRequest *)req : [req mutableCopy];
    [[JDGPlatform shared] rememberRequestTemplate:m];

    void (^wrapped)(NSData *, NSURLResponse *, NSError *) = ^(NSData *d, NSURLResponse *r, NSError *e) {
        if (cb) cb(d, r, e);
        JDGFeedData(d, r);
    };
    if (!orig_dataTask) return nil;
    return orig_dataTask(self, _cmd, req, wrapped);
}

#pragma mark - 风控中和（App 侧）

static BOOL hook_NO(id self, SEL _cmd) { return NO; }
static BOOL hook_YES(id self, SEL _cmd) { return YES; }

static void JDGInstallSafetyHooks(void) {
    // 越狱/签名/注入 检测一律返回“干净”
    NSArray *pairs = @[ @[@"SPJailbreakSniffer", @"isJailbreak"],
                        @[@"SPJailbreakSniffer", @"hasJailbreakApps"],
                        @[@"SPJailbreakSniffer", @"isDebugged"],
                        @[@"TRVRuntimeSignVerifyHandler", @"verify"],
                        @[@"RVRAppSignVerify", @"verify"],
                        @[@"ELEGrabDeviceId", @"isFridaDetected"],
                        // 滴滴
                        @[@"DDJailBrokenMonter", @"isJailbroken"],
                        @[@"DDJailBrokenMonter", @"isJailBreak"],
                        @[@"JDJRFridaCheck", @"isFrida"],
                        @[@"JDJRHacker", @"isHacked"],
                        @[@"RiskManager", @"isRisk"],
                        @[@"DiRiskBaseEncrypt", @"isJailbroken"] ];
    for (NSArray *p in pairs) {
        Class cls = NSClassFromString(p[0]);
        if (!cls) continue;
        SEL sel = NSSelectorFromString(p[1]);
        if (!sel || ![cls instancesRespondToSelector:sel]) continue;
        IMP orig = NULL;
        MSHookMessageEx(cls, sel, (IMP)hook_NO, &orig);
    }
    // 保险相关默认同意 / 安全开关放行
    Class cfgCls = NSClassFromString(@"LPDUserConfigModel");
    if (cfgCls) {
        SEL s = NSSelectorFromString(@"ele_skip_security");
        IMP orig = NULL;
        if (s && [cfgCls instancesRespondToSelector:s]) MSHookMessageEx(cfgCls, s, (IMP)hook_YES, &orig);
    }
    // 滴滴：听单/风控开关放行
    for (NSString *cn in @[@"HMRequest", @"HMWebSocket", @"DiRiskBaseEncrypt"]) {
        Class c = NSClassFromString(cn);
        if (!c) continue;
        for (NSString *selName in @[@"enableRisk", @"isRiskControlEnable", @"riskSwitch"]) {
            SEL s = NSSelectorFromString(selName);
            if (s && [c instancesRespondToSelector:s]) {
                IMP orig = NULL;
                MSHookMessageEx(c, s, (IMP)hook_NO, &orig);
            }
        }
    }
    [JDGSecurity neutralizeAppGuards];
}

#pragma mark - 初始化

static void JDGInstallHooks(void) {
    // 1) 网络层
    Class sessionCls = NSClassFromString(@"NSURLSession");
    if (sessionCls) {
        MSHookMessageEx(sessionCls, @selector(dataTaskWithRequest:completionHandler:),
                        (IMP)hook_dataTask, (IMP *)&orig_dataTask);
        JDG_LOG(@"🔧 hook NSURLSession -dataTaskWithRequest:completionHandler:");
    }

    // 1.5) 滴滴：HMRequest 网络桥 —— 先把方法签名打出来，便于精确化
    [JDGDiagnostics dumpHMRequestMethods];

    // 1.6) 滴滴：定位链挂钩
    [JDGDiagnostics installDiDiLocationHooks];

    // 2) 自适应：全类扫描，按选择器特征挂 预取 / 刷新 / 抢单候选 / 定位 setter
    [JDGAutoHook installAll];

    // 3) 风控
    JDGInstallSafetyHooks();
}

__attribute__((constructor)) static void JDGInit(void) {
    @autoreleasepool {
        NSArray *probe = @[@"HMRequest", @"HMWebSocket", @"DriverOrderComingReq",
                           @"DriverNewOrderComingReq", @"DriverOrderDetail", @"DriverGrabOrderReq",
                           @"DiRiskBaseEncrypt", @"OSCRisk", @"EDApolloHelper",
                           // 兼容原目标（命中才介入）
                           @"LPDUserConfigModel", @"HBOrderCrowdGrabPreAction", @"HBOrderDataPrefetcher",
                           @"JCommonServiceController", @"SimpleRiderManager", @"LMXLocationInfo",
                           @"ELMPizzaBridgeHelper", @"ELPKnightManager"];
        BOOL matched = NO;
        for (NSString *n in probe) if (NSClassFromString(n)) { matched = YES; break; }
        if (!matched) return;      // 不是目标 App，完全不介入

        JDG_LOG(@"🚀 滴滴送货司机抢单助手 已注入 (%@)", [JDGPlatform shared].familyName);

        dispatch_async(dispatch_get_main_queue(), ^{
            [[JDGConfig shared] load];
            [[JDGSound shared] prepare];
            [[JDGUI shared] install];
            [[JDGSecurity shared] startMonitoring];
            JDGInstallHooks();
            [[JDGLicense shared] checkSaved];
            JDG_LOG(@"✅ 就绪：三指长按屏幕可调出悬浮窗（滴滴）");
        });
    }
}