// DDConfig.h —— 配置中心（多方案），替代原插件 ConfigHandler + LPDUserConfigModel
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DDFilterRule : NSObject <NSSecureCoding>
@property (nonatomic, copy) NSString *name;          // 方案名
@property (nonatomic, assign) BOOL enabled;
// 距离/价格
@property (nonatomic, assign) double maxDistanceKm;      // 0 = 不限
@property (nonatomic, assign) double minPriceYuan;       // 0 = 不限
@property (nonatomic, assign) double maxPriceYuan;       // 0 = 不限
// 维度白/黑名单
@property (nonatomic, strong) NSArray<NSString *> *includeTags;
@property (nonatomic, strong) NSArray<NSString *> *excludeTags;
@property (nonatomic, strong) NSArray<NSNumber *> *bizTypes;      // 允许的 bizType
@property (nonatomic, strong) NSArray<NSString *> *carTypes;
// 时间窗（分钟，0-1440）
@property (nonatomic, assign) NSInteger timeFrom;
@property (nonatomic, assign) NSInteger timeTo;
// 抢单节奏
@property (nonatomic, assign) double grabInterval;       // 秒
@property (nonatomic, assign) NSInteger maxGrabPerLoop;  // 每轮最多抢几单
- (BOOL)matchWithError:(NSError **)err;
+ (instancetype)defaultRule;
@end

@interface DDConfig : NSObject

+ (instancetype)shared;

// 开关
@property (nonatomic, assign) BOOL masterEnabled;        // 总开关
@property (nonatomic, assign) BOOL autoGrabEnabled;      // 自动抢单
@property (nonatomic, assign) BOOL soundEnabled;
@property (nonatomic, assign) BOOL forceOnlineEnabled;   // 强制在线
@property (nonatomic, assign) double floatAlpha;
@property (nonatomic, assign) BOOL fakeLocEnabled;       // 虚拟定位（默认关）

// 方案
@property (nonatomic, strong) NSMutableArray<DDFilterRule *> *schemes;
@property (nonatomic, assign) NSInteger currentSchemeIndex;

// 骑手标识（原 kBoundRiderId / kSavedRiderType）
@property (nonatomic, copy) NSString *boundRiderId;
@property (nonatomic, copy) NSString *savedRiderType;

// 统计（原 gongyi_total_grab）
@property (nonatomic, assign) NSInteger totalGrab;

- (DDFilterRule *)currentRule;
- (void)save;
- (void)load;
- (void)addScheme:(DDFilterRule *)r;
- (void)deleteSchemeAtIndex:(NSInteger)idx;

// 日志
+ (void)log:(NSString *)fmt, ...;
+ (NSArray<NSString *> *)recentLogs;

@end

NS_ASSUME_NONNULL_END
