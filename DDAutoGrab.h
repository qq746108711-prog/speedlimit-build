// DDAutoGrab.h —— 自动抢单：命中规则后触发抢单；顺带把 App 的听单请求篡改成自动抢单
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface DDAutoGrab : NSObject
+ (instancetype)shared;
- (void)install;
- (void)handleOrder:(NSDictionary *)order;
- (BOOL)sendAcceptOrder:(NSDictionary *)order;
- (BOOL)tapGrabButton;                      // 兜底：模拟点击“抢单/接单/立即抢”
- (void)showToast:(NSString *)text;
@end

NS_ASSUME_NONNULL_END
