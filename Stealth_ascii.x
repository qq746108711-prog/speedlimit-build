
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <sys/stat.h>
#import <unistd.h>
#import <dlfcn.h>

static NSArray<NSString *> *kBadPaths;
static NSSet<NSString *>       *kBadClasses;

__attribute__((constructor)) static void SLStealthInit(void) {
    kBadPaths = @[
        @"/Tweaks/", @"nantianmen", @"speedlimit", @"防超速", @"libsubstrate",
        @"TweakLoader", @"ellekit", @"CydiaSubstrate", @"Substrate",
        @"frida", @"cycript", @"/var/jb", @"/usr/sbin/sshd", @"/bin/bash",
        @"/usr/bin/ssh", @"/Applications/Cydia.app", @"/Applications/Sileo.app",
        @"/etc/apt", @"/private/var/lib/dpkg", @"libhooker", @"libellekit"
    ];
    kBadClasses = [NSSet setWithArray:@[
        @"SLDelegateProxy", @"SLTargetClass",
        @"DDLicenseManager", @"SecurityGuard", @"SilentVerifier", @"SimpleRiderManager",
        @"TargetCircle", @"FloatWindowHelper", @"ConfigHandler", @"CircleCenterPin",
        @"FakeLocMapVC", @"CircleMapVC", @"TapHandler", @"HDDylibLoader", @"RiderIdDetector"
    ]];
}

static BOOL SLBad(NSString *s) {
    if (![s isKindOfClass:[NSString class]] || s.length == 0) return NO;
    for (NSString *f in kBadPaths) {
        if ([s rangeOfString:f options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    }
    return NO;
}
static BOOL SLBadC(const char *p) { return p ? SLBad(@(p)) : NO; }

#pragma mark - 1. dyld 镜像列表（用 dlsym 拿原始函数，避免自递归）

static uint32_t (*o_count)(void);
static const char *(*o_name)(uint32_t);
static const struct mach_header *(*o_header)(uint32_t);
static intptr_t (*o_slide)(uint32_t);

static void SLEnsure(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        o_count  = (uint32_t (*)(void))dlsym(RTLD_NEXT, "_dyld_image_count");
        o_name   = (const char *(*)(uint32_t))dlsym(RTLD_NEXT, "_dyld_get_image_name");
        o_header = (const struct mach_header *(*)(uint32_t))dlsym(RTLD_NEXT, "_dyld_get_image_header");
        o_slide  = (intptr_t (*)(uint32_t))dlsym(RTLD_NEXT, "_dyld_get_image_vmaddr_slide");
    });
}

static NSMutableArray<NSNumber *> *gIndex = nil;

static void SLBuildIndex(void) {
    SLEnsure();
    if (gIndex) return;
    NSMutableArray *arr = [NSMutableArray array];
    uint32_t n = o_count ? o_count() : 0;
    for (uint32_t i = 0; i < n; i++) {
        const char *nm = o_name ? o_name(i) : NULL;
        if (!nm) continue;
        if (!SLBad(@(nm))) [arr addObject:@(i)];
    }
    gIndex = arr;
}

%hookf(uint32_t, _dyld_image_count) {
    SLBuildIndex();
    return (uint32_t)gIndex.count;
}
%hookf(const char *, _dyld_get_image_name, uint32_t idx) {
    SLBuildIndex();
    if (idx >= gIndex.count) return NULL;
    return o_name ? o_name([gIndex[idx] unsignedIntValue]) : NULL;
}
%hookf(const struct mach_header *, _dyld_get_image_header, uint32_t idx) {
    SLBuildIndex();
    if (idx >= gIndex.count) return NULL;
    return o_header ? o_header([gIndex[idx] unsignedIntValue]) : NULL;
}
%hookf(intptr_t, _dyld_get_image_vmaddr_slide, uint32_t idx) {
    SLBuildIndex();
    if (idx >= gIndex.count) return 0;
    return o_slide ? o_slide([gIndex[idx] unsignedIntValue]) : 0;
}

#pragma mark - 2. ObjC 类列表 / 按名取类

%hookf(int, objc_getClassList, Class *buffer, int bufferCount) {
    int total = %orig(NULL, 0);
    if (total <= 0) return total;
    Class *tmp = (Class *)malloc(sizeof(Class) * total);
    total = %orig(tmp, total);
    int out = 0;
    for (int i = 0; i < total; i++) {
        const char *nm = class_getName(tmp[i]);
        if (nm && [kBadClasses containsObject:@(nm)]) continue;
        if (buffer && out < bufferCount) buffer[out] = tmp[i];
        out++;
    }
    free(tmp);
    if (!buffer) return out;
    return out < bufferCount ? out : bufferCount;
}

%hookf(Class *, objc_copyClassList, unsigned int *outCount) {
    unsigned int n = 0;
    Class *list = %orig(&n);
    if (!list) { if (outCount) *outCount = 0; return NULL; }
    unsigned int out = 0;
    for (unsigned int i = 0; i < n; i++) {
        const char *nm = class_getName(list[i]);
        if (nm && [kBadClasses containsObject:@(nm)]) continue;
        list[out++] = list[i];
    }
    if (outCount) *outCount = out;
    return list;
}

static BOOL SLHiddenClass(NSString *name) {
    return name && [kBadClasses containsObject:name];
}

%hookf(Class, objc_getClass, const char *name) {
    if (name && SLHiddenClass(@(name))) return Nil;
    return %orig;
}
%hookf(Class, objc_lookUpClass, const char *name) {
    if (name && SLHiddenClass(@(name))) return Nil;
    return %orig;
}
%hookf(Class, NSClassFromString, NSString *name) {
    if (SLHiddenClass(name)) return Nil;
    return %orig;
}

#pragma mark - 3. 文件系统

%hook NSFileManager
- (BOOL)fileExistsAtPath:(NSString *)path {
    if (SLBad(path)) return NO;
    return %orig;
}
- (BOOL)fileExistsAtPath:(NSString *)path isDirectory:(BOOL *)flag {
    if (SLBad(path)) { if (flag) *flag = NO; return NO; }
    return %orig;
}
- (NSArray<NSString *> *)contentsOfDirectoryAtPath:(NSString *)path error:(NSError **)err {
    if (SLBad(path)) return @[];
    NSArray *a = %orig;
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *n in a) { if (!SLBad(n)) [out addObject:n]; }
    return out;
}
- (NSArray<NSString *> *)subpathsAtPath:(NSString *)path {
    NSArray *a = %orig;
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *n in a) {
        if (!SLBad(n) && !SLBad([path stringByAppendingPathComponent:n])) [out addObject:n];
    }
    return out;
}
%end

%hookf(int, stat, const char *p, struct stat *buf) {
    if (SLBadC(p)) return -1;
    return %orig;
}
%hookf(int, lstat, const char *p, struct stat *buf) {
    if (SLBadC(p)) return -1;
    return %orig;
}
%hookf(int, access, const char *p, int mode) {
    if (SLBadC(p)) return -1;
    return %orig;
}

#pragma mark - 4. 环境变量

%hook NSProcessInfo
- (NSDictionary<NSString *, NSString *> *)environment {
    NSMutableDictionary *d = [%orig mutableCopy];
    [d removeObjectForKey:@"DYLD_INSERT_LIBRARIES"];
    [d removeObjectForKey:@"DYLD_LIBRARY_PATH"];
    [d removeObjectForKey:@"DYLD_FRAMEWORK_PATH"];
    return d;
}
%end

%hookf(char *, getenv, const char *name) {
    if (name && (strcmp(name, "DYLD_INSERT_LIBRARIES") == 0 ||
                 strcmp(name, "DYLD_LIBRARY_PATH") == 0 ||
                 strcmp(name, "DYLD_FRAMEWORK_PATH") == 0)) return NULL;
    return %orig;
}