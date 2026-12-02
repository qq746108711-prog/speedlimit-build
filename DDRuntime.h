// DDRuntime.h —— 运行时工具：按名字找类、按选择器挂钩、原地枚举属性
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

NS_ASSUME_NONNULL_BEGIN

@interface DDRuntime : NSObject

+ (nullable Class)dd_class:(NSString *)name;
+ (NSArray<Class> *)dd_classesNamed:(NSString *)substring;      // 名字包含 substring 的类
+ (NSArray<NSString *> *)dd_instanceMethodsOf:(Class)cls;
+ (NSArray<NSString *> *)dd_classMethodsOf:(Class)cls;
+ (NSArray<NSString *> *)dd_propertyNamesOf:(Class)cls;

// 用 block 替换某个类的实例方法（自动处理未实现）
+ (void)dd_hookInstanceSelector:(SEL)sel
                        onClass:(Class)cls
                     usingBlock:(id)block
                         withImp:(IMP)newImp;

// 通用 Method Swizzling
+ (void)dd_swizzle:(Class)cls
              sel:(SEL)a
             with:(SEL)b
      classMethod:(BOOL)isMeta;

+ (id)dd_call:(id)target selector:(NSString *)sel args:(NSArray *)args;
+ (void)dd_callVoid:(id)target selector:(NSString *)sel args:(NSArray *)args;

// 关键：把任意对象的属性字典取出来（用于订单模型）
+ (NSDictionary *)dd_dictionaryOfObject:(id)obj;

@end

NS_ASSUME_NONNULL_END
