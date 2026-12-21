#import "IconBridge.h"
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>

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
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/IconServices.framework/IconServices", RTLD_NOW);
    });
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
    CGImageRef cgImage = ((CGImageRef (*)(id, SEL, id))objc_msgSend)(
        icon, sel_registerName("CGImageForImageDescriptor:"), descriptor);
    [descriptor release];
    [icon release];
    if (!MTIconIsUsable(cgImage)) return nil;
    NSImage *image = [[NSImage alloc] initWithCGImage:cgImage size:NSMakeSize(32, 32)];
    return [image autorelease];
}
