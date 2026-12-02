// DDFilterEngine.m
#import "DDFilterEngine.h"

@implementation DDFilterEngine

+ (instancetype)shared {
    static DDFilterEngine *i = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ i = [[self alloc] init]; });
    return i;
}

+ (double)dd_number:(id)v {
    if (!v || [v isKindOfClass:[NSNull class]]) return 0;
    if ([v isKindOfClass:[NSNumber class]]) return [v doubleValue];
    if ([v isKindOfClass:[NSString class]]) {
        NSString *s = [(NSString *)v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        // 去掉“元 / ¥ / 万 / 公里”等后缀
        NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"元¥$,， "];
        s = [[s componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@""];
        if ([s hasSuffix:@"万"]) { return [s doubleValue] * 10000.0; }
        if ([s hasSuffix:@"k"] || [s hasSuffix:@"K"]) { return [s doubleValue] * 1000.0; }
        return [s doubleValue];
    }
    return 0;
}

+ (NSString *)dd_string:(id)v {
    if (!v || [v isKindOfClass:[NSNull class]]) return nil;
    if ([v isKindOfClass:[NSString class]]) return v;
    if ([v isKindOfClass:[NSNumber class]]) return [(NSNumber *)v stringValue];
    if ([v isKindOfClass:[NSArray class]]) return [(NSArray *)v componentsJoinedByString:@","];
    return [v description];
}

+ (double)kmToMeters:(double)km { return km * 1000.0; }

- (BOOL)acceptOrder:(NSDictionary *)o rule:(DDFilterRule *)r reason:(NSString **)reason {
    if (!r || !r.enabled) { if (reason) *reason = @"方案未启用"; return NO; }

    // 1. 价格
    double price = [self.class dd_number:o[@"orderPrice"]];
    if (price == 0) price = [self.class dd_number:o[@"orderFloatPrice"]];
    if (price == 0) price = [self.class dd_number:o[@"dynamicPrice"]];
    if (price == 0) price = [self.class dd_number:o[@"worth_cents"]] / 100.0;
    if (price == 0) price = [self.class dd_number:o[@"totalEarnings"]];
    if (r.minPriceYuan > 0 && price < r.minPriceYuan) { if (reason) *reason = [NSString stringWithFormat:@"价格 %.2f < %.2f", price, r.minPriceYuan]; return NO; }
    if (r.maxPriceYuan > 0 && price > r.maxPriceYuan) { if (reason) *reason = [NSString stringWithFormat:@"价格 %.2f > %.2f", price, r.maxPriceYuan]; return NO; }

    // 2. 距离
    double dist = [self.class dd_number:o[@"distance"]];
    if (dist == 0) dist = [self.class dd_number:o[@"to_dist"]];
    if (dist == 0) dist = [self.class dd_number:o[@"to_dist_raw"]];
    if (dist == 0) dist = [self.class dd_number:o[@"from_dist"]];
    if (dist == 0) dist = [self.class dd_number:o[@"fetch_distance"]];
    // 单位归一：>10000 视为米
    double km = dist > 10000 ? dist / 1000.0 : dist;
    if (r.maxDistanceKm > 0 && km > r.maxDistanceKm) { if (reason) *reason = [NSString stringWithFormat:@"距离 %.2fkm > %.2fkm", km, r.maxDistanceKm]; return NO; }

    // 3. 标签
    NSString *tags = [self.class dd_string:o[@"tagList"]] ?: [self.class dd_string:o[@"tags"]];
    tags = [tags stringByAppendingString:@","];
    tags = [tags stringByAppendingString:[self.class dd_string:o[@"important_order_tags"]] ?: @""];
    for (NSString *t in r.excludeTags) {
        if (t.length && [tags rangeOfString:t options:NSCaseInsensitiveSearch].location != NSNotFound) {
            if (reason) *reason = [NSString stringWithFormat:@"命中排除标签 %@", t]; return NO;
        }
    }
    if (r.includeTags.count) {
        BOOL hit = NO;
        for (NSString *t in r.includeTags) {
            if (t.length && [tags rangeOfString:t options:NSCaseInsensitiveSearch].location != NSNotFound) { hit = YES; break; }
        }
        if (!hit) { if (reason) *reason = @"未命中包含标签"; return NO; }
    }

    // 4. bizType 白名单
    if (r.bizTypes.count) {
        NSNumber *bt = o[@"bizType"] ?: o[@"orderType"];
        BOOL hit = NO;
        for (NSNumber *n in r.bizTypes) { if ([n isEqualToNumber:bt]) { hit = YES; break; } }
        if (!hit) { if (reason) *reason = [NSString stringWithFormat:@"bizType %@ 不在白名单", bt ?: @"?"]; return NO; }
    }

    // 5. 车型
    if (r.carTypes.count) {
        NSString *ct = [self.class dd_string:o[@"carType"]] ?: [self.class dd_string:o[@"carTypeName"]];
        BOOL hit = NO;
        for (NSString *t in r.carTypes) { if (t.length && [ct rangeOfString:t options:NSCaseInsensitiveSearch].location != NSNotFound) { hit = YES; break; } }
        if (!hit) { if (reason) *reason = [NSString stringWithFormat:@"车型 %@ 不在白名单", ct ?: @"?"]; return NO; }
    }

    // 6. 时间窗
    if (r.timeFrom > 0 || r.timeTo > 0) {
        NSTimeInterval ts = [self.class dd_number:o[@"useTime"]];
        if (ts == 0) ts = [self.class dd_number:o[@"publishTime"]];
        if (ts == 0) ts = [self.class dd_number:o[@"predict_ts"]];
        if (ts > 0) {
            NSDate *d = [NSDate dateWithTimeIntervalSince1970:ts];
            NSCalendar *cal = [NSCalendar currentCalendar];
            NSInteger mins = [cal component:NSCalendarUnitHour fromDate:d] * 60 + [cal component:NSCalendarUnitMinute fromDate:d];
            if (r.timeFrom <= r.timeTo) {
                if (mins < r.timeFrom || mins > r.timeTo) { if (reason) *reason = [NSString stringWithFormat:@"时间 %ld 不在窗口[%ld,%ld]", (long)mins, (long)r.timeFrom, (long)r.timeTo]; return NO; }
            } else {
                if (mins < r.timeFrom && mins > r.timeTo) { if (reason) *reason = [NSString stringWithFormat:@"时间 %ld 不在窗口[%ld,%ld]", (long)mins, (long)r.timeFrom, (long)r.timeTo]; return NO; }
            }
        }
    }

    if (reason) *reason = [NSString stringWithFormat:@"命中：价格 %.2f 距离 %.2fkm", price, km];
    return YES;
}

@end
