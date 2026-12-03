// DDConfig.m
#import "DDConfig.h"

#define DDDEBUG 1
@implementation DDFilterRule

+ (BOOL)supportsSecureCoding { return YES; }

- (instancetype)init {
    if (self = [super init]) {
        _name = @"默认方案";
        _enabled = YES;
        _maxDistanceKm = 0;
        _minPriceYuan = 0;
        _maxPriceYuan = 0;
        _includeTags = @[];
        _excludeTags = @[];
        _bizTypes = @[];
        _carTypes = @[];
        _timeFrom = 0;
        _timeTo = 0;
        _grabInterval = 1.0;
        _maxGrabPerLoop = 1;
    }
    return self;
}

+ (instancetype)defaultRule { return [[self alloc] init]; }

- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:_name forKey:@"name"];
    [c encodeBool:_enabled forKey:@"enabled"];
    [c encodeDouble:_maxDistanceKm forKey:@"maxDistanceKm"];
    [c encodeDouble:_minPriceYuan forKey:@"minPriceYuan"];
    [c encodeDouble:_maxPriceYuan forKey:@"maxPriceYuan"];
    [c encodeObject:_includeTags forKey:@"includeTags"];
    [c encodeObject:_excludeTags forKey:@"excludeTags"];
    [c encodeObject:_bizTypes forKey:@"bizTypes"];
    [c encodeObject:_carTypes forKey:@"carTypes"];
    [c encodeInteger:_timeFrom forKey:@"timeFrom"];
    [c encodeInteger:_timeTo forKey:@"timeTo"];
    [c encodeDouble:_grabInterval forKey:@"grabInterval"];
    [c encodeInteger:_maxGrabPerLoop forKey:@"maxGrabPerLoop"];
}

- (instancetype)initWithCoder:(NSCoder *)c {
    if (self = [super init]) {
        _name = [c decodeObjectOfClass:[NSString class] forKey:@"name"] ?: @"默认方案";
        _enabled = [c decodeBoolForKey:@"enabled"];
        _maxDistanceKm = [c decodeDoubleForKey:@"maxDistanceKm"];
        _minPriceYuan = [c decodeDoubleForKey:@"minPriceYuan"];
        _maxPriceYuan = [c decodeDoubleForKey:@"maxPriceYuan"];
        _includeTags = [c decodeObjectOfClasses:[NSSet setWithArray:@[[NSArray class],[NSString class]]] forKey:@"includeTags"] ?: @[];
        _excludeTags = [c decodeObjectOfClasses:[NSSet setWithArray:@[[NSArray class],[NSString class]]] forKey:@"excludeTags"] ?: @[];
        _bizTypes = [c decodeObjectOfClasses:[NSSet setWithArray:@[[NSArray class],[NSNumber class]]] forKey:@"bizTypes"] ?: @[];
        _carTypes = [c decodeObjectOfClasses:[NSSet setWithArray:@[[NSArray class],[NSString class]]] forKey:@"carTypes"] ?: @[];
        _timeFrom = [c decodeIntegerForKey:@"timeFrom"];
        _timeTo = [c decodeIntegerForKey:@"timeTo"];
        _grabInterval = [c decodeDoubleForKey:@"grabInterval"];
        _maxGrabPerLoop = [c decodeIntegerForKey:@"maxGrabPerLoop"];
    }
    return self;
}

- (BOOL)matchWithError:(NSError **)err { return YES; }

@end

static NSString *const kDDStoreKey = @"com.dd.grab.config.v1";
static NSMutableArray<NSString *> *gLogLines = nil;

@implementation DDConfig

+ (instancetype)shared {
    static DDConfig *i = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ i = [[self alloc] init]; [i load]; });
    return i;
}

- (instancetype)init {
    if (self = [super init]) {
        _schemes = [NSMutableArray array];
        _currentSchemeIndex = 0;
        _floatAlpha = 0.85;
    }
    return self;
}

- (DDFilterRule *)currentRule {
    if (_schemes.count == 0) {
        [_schemes addObject:[DDFilterRule defaultRule]];
    }
    if (_currentSchemeIndex < 0 || _currentSchemeIndex >= (NSInteger)_schemes.count) {
        _currentSchemeIndex = 0;
    }
    return _schemes[_currentSchemeIndex];
}

- (void)save {
    @try {
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        d[@"masterEnabled"] = @(_masterEnabled);
        d[@"autoGrabEnabled"] = @(_autoGrabEnabled);
        d[@"soundEnabled"] = @(_soundEnabled);
        d[@"forceOnlineEnabled"] = @(_forceOnlineEnabled);
        d[@"floatAlpha"] = @(_floatAlpha);
        d[@"fakeLocEnabled"] = @(_fakeLocEnabled);
        d[@"currentSchemeIndex"] = @(_currentSchemeIndex);
        d[@"boundRiderId"] = _boundRiderId ?: @"";
        d[@"savedRiderType"] = _savedRiderType ?: @"";
        d[@"totalGrab"] = @(_totalGrab);
        d[@"schemes"] = [NSKeyedArchiver archivedDataWithRootObject:_schemes requiringSecureCoding:YES error:nil] ?: [NSData data];
        [[NSUserDefaults standardUserDefaults] setObject:d forKey:kDDStoreKey];
        [[NSUserDefaults standardUserDefaults] synchronize];
    } @catch (__unused NSException *e) {}
}

- (void)load {
    NSDictionary *d = [[NSUserDefaults standardUserDefaults] objectForKey:kDDStoreKey];
    if (![d isKindOfClass:[NSDictionary class]]) return;
    _masterEnabled = [d[@"masterEnabled"] boolValue];
    _autoGrabEnabled = [d[@"autoGrabEnabled"] boolValue];
    _soundEnabled = [d[@"soundEnabled"] boolValue];
    _forceOnlineEnabled = [d[@"forceOnlineEnabled"] boolValue];
    _floatAlpha = [d[@"floatAlpha"] doubleValue] ?: 0.85;
    _fakeLocEnabled = [d[@"fakeLocEnabled"] boolValue];
    _currentSchemeIndex = [d[@"currentSchemeIndex"] integerValue];
    _boundRiderId = d[@"boundRiderId"];
    _savedRiderType = d[@"savedRiderType"];
    _totalGrab = [d[@"totalGrab"] integerValue];
    NSData *sd = d[@"schemes"];
    if ([sd isKindOfClass:[NSData class]] && sd.length) {
        NSArray *arr = [NSKeyedUnarchiver unarchivedObjectOfClasses:[NSSet setWithArray:@[[NSArray class],[DDFilterRule class]]] fromData:sd error:nil];
        if (arr.count) _schemes = [arr mutableCopy];
    }
}

- (void)addScheme:(DDFilterRule *)r {
    if (!r) return;
    [_schemes addObject:r];
    _currentSchemeIndex = (NSInteger)_schemes.count - 1;
    [self save];
}

- (void)deleteSchemeAtIndex:(NSInteger)idx {
    if (idx < 0 || idx >= (NSInteger)_schemes.count) return;
    [_schemes removeObjectAtIndex:idx];
    if (_currentSchemeIndex >= (NSInteger)_schemes.count) _currentSchemeIndex = (NSInteger)_schemes.count - 1;
    [self save];
}

+ (NSArray<NSString *> *)recentLogs { return gLogLines ? [gLogLines copy] : @[]; }

+ (void)log:(NSString *)fmt, ... {
#if DDDEBUG
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[DDGrab] %@", s);
    static dispatch_once_t once; dispatch_once(&once, ^{ gLogLines = [NSMutableArray array]; });
    [gLogLines addObject:s];
    if (gLogLines.count > 120) [gLogLines removeObjectAtIndex:0];
#endif
}

@end
