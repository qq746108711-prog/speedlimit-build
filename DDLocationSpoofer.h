// DDLocationSpoofer.h —— 可选虚拟定位（默认关闭；替代原 FakeLocMapVC + LMXLocationInfo 注入）
#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DDLocationSpoofer : NSObject <CLLocationManagerDelegate>
+ (instancetype)shared;
- (void)install;
- (void)setFakeCoordinate:(CLLocationCoordinate2D)coord;
- (void)clear;
@property (nonatomic, assign) CLLocationCoordinate2D fakeCoordinate;
@property (nonatomic, assign) BOOL active;
@end

NS_ASSUME_NONNULL_END
