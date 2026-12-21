#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Returns the app icon from IconServices. This honors custom icons installed
/// in the IconServices cache, which NSRunningApplication.icon does not.
/// Returns nil when IconServices cannot render a usable icon.
FOUNDATION_EXPORT NSImage * _Nullable MTAppIconForBundle(NSURL *bundleURL);

NS_ASSUME_NONNULL_END
