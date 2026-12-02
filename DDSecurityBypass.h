// DDSecurityBypass.h —— 针对滴滴 DiRisk/OSCRisk 的最小化检测绕过（替代原 SecurityGuard 的蜂鸟安全 SDK 绕过）
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DDSecurityBypass : NSObject
+ (instancetype)shared;
- (void)install;
@end

NS_ASSUME_NONNULL_END
