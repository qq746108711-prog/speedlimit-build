// DDFloatWindow.h —— 悬浮窗（替代原 FloatWindowHelper + TapHandler）
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface DDFloatWindow : NSObject
+ (instancetype)shared;
- (void)show;
- (void)hide;
- (void)toggle;
@property (nonatomic, assign) BOOL visible;
@property (nonatomic, strong, readonly) UIWindow *window;
@end

NS_ASSUME_NONNULL_END
