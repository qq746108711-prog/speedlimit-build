// DDFilterEngine.h —— 抢单规则过滤
#import <Foundation/Foundation.h>
#import "DDConfig.h"

NS_ASSUME_NONNULL_BEGIN

@interface DDFilterEngine : NSObject
+ (instancetype)shared;
- (BOOL)acceptOrder:(NSDictionary *)order rule:(DDFilterRule *)rule reason:(NSString * _Nullable * _Nullable)reason;
+ (double)dd_number:(id)v;
+ (NSString *)dd_string:(id)v;
+ (double)kmToMeters:(double)km;
@end

NS_ASSUME_NONNULL_END
