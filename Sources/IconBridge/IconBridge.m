#import "IconBridge.h"
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <sys/stat.h>
#import <unistd.h>

static void MTLoadIconServices(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/IconServices.framework/IconServices", RTLD_NOW);
    });
}

static void MTInvalidateIconCacheIndex(id cache) {
    if (!cache) return;
    SEL indexSelector = sel_registerName("storeIndex");
    if (![cache respondsToSelector:indexSelector]) return;
    id index = ((id (*)(id, SEL))objc_msgSend)(cache, indexSelector);
    SEL invalidateSelector = sel_registerName("invalidate");
    if (index && [index respondsToSelector:invalidateSelector]) {
        ((void (*)(id, SEL))objc_msgSend)(index, invalidateSelector);
    }
}

static void MTInvalidateIconServicesIndexes(void) {
    Class managerClass = NSClassFromString(@"ISIconManager");
    SEL sharedSelector = sel_registerName("sharedInstance");
    if (managerClass && [managerClass respondsToSelector:sharedSelector]) {
        id manager = ((id (*)(id, SEL))objc_msgSend)(managerClass, sharedSelector);
        SEL cacheSelector = sel_registerName("iconCache");
        if (manager && [manager respondsToSelector:cacheSelector]) {
            MTInvalidateIconCacheIndex(((id (*)(id, SEL))objc_msgSend)(manager, cacheSelector));
        }
    }
    Class cacheClass = NSClassFromString(@"ISIconCache");
    SEL defaultSelector = sel_registerName("defaultIconCache");
    if (cacheClass && [cacheClass respondsToSelector:defaultSelector]) {
        MTInvalidateIconCacheIndex(((id (*)(id, SEL))objc_msgSend)(cacheClass, defaultSelector));
    }
}

// Iconkeeper and other tools rewrite store.index while apps keep running.
// Long-lived processes keep IconServices' index in memory until invalidated.
static void MTRefreshIconServicesIndexIfNeeded(void) {
    static BOOL hasStamp = NO;
    static ino_t lastInode = 0;
    static off_t lastSize = 0;
    static long lastSecond = 0;
    static long lastNanosecond = 0;

    char buffer[PATH_MAX];
    if (confstr(_CS_DARWIN_USER_CACHE_DIR, buffer, sizeof(buffer)) <= 0) return;
    char path[PATH_MAX];
    snprintf(path, sizeof(path), "%scom.apple.iconservices/store.index", buffer);
    struct stat info;
    if (stat(path, &info) != 0) return;
    if (hasStamp && lastInode == info.st_ino && lastSize == info.st_size &&
        lastSecond == info.st_mtimespec.tv_sec && lastNanosecond == info.st_mtimespec.tv_nsec) {
        return;
    }
    MTInvalidateIconServicesIndexes();
    hasStamp = YES;
    lastInode = info.st_ino;
    lastSize = info.st_size;
    lastSecond = info.st_mtimespec.tv_sec;
    lastNanosecond = info.st_mtimespec.tv_nsec;
}

static NSInteger MTThemeFromName(NSString *name) {
    if ([name isEqualToString:@"RegularAutomatic"]) return 0;
    if ([name isEqualToString:@"RegularLight"]) return 1;
    if ([name isEqualToString:@"RegularDark"]) return 2;
    if ([name isEqualToString:@"ClearAutomatic"]) return 3;
    if ([name isEqualToString:@"ClearLight"]) return 4;
    if ([name isEqualToString:@"ClearDark"]) return 5;
    if ([name isEqualToString:@"TintedAutomatic"]) return 6;
    if ([name isEqualToString:@"TintedLight"]) return 7;
    if ([name isEqualToString:@"TintedDark"]) return 8;
    return NSNotFound;
}

static id MTWorkspaceIconAppearanceConfiguration(void) {
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    SEL selector = sel_registerName("currentIconAppearanceConfiguration");
    if (![workspace respondsToSelector:selector]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(workspace, selector);
}

static BOOL MTInterfaceIsDark(void) {
    CFPreferencesAppSynchronize(kCFPreferencesAnyApplication);
    CFPropertyListRef value = CFPreferencesCopyValue(
        CFSTR("AppleInterfaceStyle"), kCFPreferencesAnyApplication,
        kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    BOOL dark = NO;
    if (value) {
        if (CFGetTypeID(value) == CFStringGetTypeID()) {
            dark = [(NSString *)value caseInsensitiveCompare:@"Dark"] == NSOrderedSame;
        }
        CFRelease(value);
    }
    return dark;
}

static NSInteger MTIconAppearanceTheme(id workspaceConfig) {
    CFPreferencesAppSynchronize(kCFPreferencesAnyApplication);
    CFPropertyListRef value = CFPreferencesCopyValue(
        CFSTR("AppleIconAppearanceTheme"), kCFPreferencesAnyApplication,
        kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (value) {
        NSInteger theme = NSNotFound;
        if (CFGetTypeID(value) == CFStringGetTypeID()) {
            theme = MTThemeFromName((NSString *)value);
            if (theme == NSNotFound) theme = 1;
        }
        CFRelease(value);
        if (theme != NSNotFound) return theme;
    }
    SEL selector = sel_registerName("iconAppearanceTheme");
    if (workspaceConfig && [workspaceConfig respondsToSelector:selector]) {
        NSInteger theme = (NSInteger)((unsigned (*)(id, SEL))objc_msgSend)(workspaceConfig, selector);
        return (theme >= 0 && theme <= 8) ? theme : 0;
    }
    return 1;
}

static id MTCreateIconAppearanceConfiguration(NSInteger theme, id workspaceConfig) {
    Class configClass = NSClassFromString(@"SLSIconAppearanceConfiguration");
    SEL initSelector = sel_registerName(
        "_initWithIconAppearanceTheme:iconTintColorName:otherIconTintColor:appearanceTheme:");
    if (configClass && class_getInstanceMethod(configClass, initSelector)) {
        unsigned tintName = 0;
        CGColorRef otherColor = NULL;
        SEL tintNameSelector = sel_registerName("iconTintColorName");
        SEL otherColorSelector = sel_registerName("otherIconTintColor");
        if (workspaceConfig && [workspaceConfig respondsToSelector:tintNameSelector]) {
            tintName = ((unsigned (*)(id, SEL))objc_msgSend)(workspaceConfig, tintNameSelector);
        }
        if (workspaceConfig && [workspaceConfig respondsToSelector:otherColorSelector]) {
            otherColor = ((CGColorRef (*)(id, SEL))objc_msgSend)(workspaceConfig, otherColorSelector);
        }
        id config = ((id (*)(id, SEL, unsigned, unsigned, CGColorRef, unsigned))objc_msgSend)(
            ((id (*)(id, SEL))objc_msgSend)(configClass, sel_registerName("alloc")),
            initSelector, (unsigned)theme, tintName, otherColor, MTInterfaceIsDark() ? 1u : 0u);
        if (config) return [config autorelease];
    }
    return workspaceConfig;
}

NSString *MTIconAppearanceSignature(void) {
    id config = MTWorkspaceIconAppearanceConfiguration();
    NSInteger theme = MTIconAppearanceTheme(config);
    NSString *color = @"";
    if (theme >= 6 && theme <= 8) {
        SEL selector = sel_registerName("resolvedIconTintColor");
        if (config && [config respondsToSelector:selector]) {
            NSColor *resolved = ((id (*)(id, SEL))objc_msgSend)(config, selector);
            NSColor *srgb = [resolved colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: resolved;
            if (srgb) {
                CGFloat red = 0, green = 0, blue = 0, alpha = 0;
                [srgb getRed:&red green:&green blue:&blue alpha:&alpha];
                color = [NSString stringWithFormat:@"%.4f,%.4f,%.4f,%.4f", red, green, blue, alpha];
            }
        }
    }
    return [NSString stringWithFormat:@"%ld:%d:%@", (long)theme, MTInterfaceIsDark() ? 1 : 0, color];
}

static BOOL MTIconIsUsable(CGImageRef image) {
    if (!image) return NO;
    const size_t side = 16;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(
        NULL, side, side, 8, side * 4, space,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!context) return YES;
    CGContextDrawImage(context, CGRectMake(0, 0, side, side), image);
    const uint8_t *data = CGBitmapContextGetData(context);
    BOOL usable = NO;
    for (size_t i = 0; data && i < side * side; i++) {
        if (data[i * 4 + 3] > 64) {
            usable = YES;
            break;
        }
    }
    CGContextRelease(context);
    return usable;
}

NSImage *MTAppIconForBundle(NSURL *bundleURL) {
    MTLoadIconServices();
    MTRefreshIconServicesIndexIfNeeded();
    Class bundleIconClass = NSClassFromString(@"ISBundleIcon");
    Class descriptorClass = NSClassFromString(@"ISImageDescriptor");
    if (!bundleIconClass || !descriptorClass) return nil;
    id icon = ((id (*)(id, SEL, id))objc_msgSend)(
        ((id (*)(id, SEL))objc_msgSend)(bundleIconClass, sel_registerName("alloc")),
        sel_registerName("initWithBundleURL:"), bundleURL);
    if (!icon) return nil;
    id descriptor = ((id (*)(id, SEL, CGSize, double))objc_msgSend)(
        ((id (*)(id, SEL))objc_msgSend)(descriptorClass, sel_registerName("alloc")),
        sel_registerName("initWithSize:scale:"), CGSizeMake(64, 64), 2.0);
    if (!descriptor) {
        [icon release];
        return nil;
    }
    id workspaceConfig = MTWorkspaceIconAppearanceConfiguration();
    NSInteger theme = MTIconAppearanceTheme(workspaceConfig);
    id appearanceConfig = MTCreateIconAppearanceConfiguration(theme, workspaceConfig);
    SEL applySelector = sel_registerName("applyIconAppearanceConfiguration:");
    if (appearanceConfig && [descriptor respondsToSelector:applySelector]) {
        ((void (*)(id, SEL, id))objc_msgSend)(descriptor, applySelector, appearanceConfig);
    }
    CGImageRef cgImage = ((CGImageRef (*)(id, SEL, id))objc_msgSend)(
        icon, sel_registerName("CGImageForImageDescriptor:"), descriptor);
    [descriptor release];
    [icon release];
    if (!MTIconIsUsable(cgImage)) return nil;
    NSImage *image = [[NSImage alloc] initWithCGImage:cgImage size:NSMakeSize(32, 32)];
    return [image autorelease];
}
