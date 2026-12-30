#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Returns the app icon from IconServices. This honors custom icons installed
/// in the IconServices cache, which NSRunningApplication.icon does not.
/// The icon is rendered with the current system icon and widget style.
/// Returns nil when IconServices cannot render a usable icon.
FOUNDATION_EXPORT NSImage * _Nullable MTAppIconForBundle(NSURL *bundleURL);

/// A stable key for the current system icon and widget style, including the
/// resolved tint colour. Changes when icons need to be rendered again.
FOUNDATION_EXPORT NSString * _Nonnull MTIconAppearanceSignature(void);

NS_ASSUME_NONNULL_END
