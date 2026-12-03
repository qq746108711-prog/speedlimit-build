// DDOrderCapture.h —— 订单捕获：挂钩订单模型/推送/网络桥，抽取字段
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DDOrderCapture : NSObject
+ (instancetype)shared;
- (void)install;
- (void)setOnNewOrder:(void (^)(NSDictionary *order))handler;
- (NSArray<NSDictionary *> *)pendingOrders;
- (NSInteger)hookedClassCount;
- (NSInteger)seenOrderCount;
- (NSString *)diagnostics;
- (void)removePending:(NSString *)oid;
@end

NS_ASSUME_NONNULL_END
