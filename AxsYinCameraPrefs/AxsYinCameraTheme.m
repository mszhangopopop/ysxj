#import "AxsYinCameraTheme.h"

@implementation AxsYinCameraTheme
@end

UIColor *axs_yincamera_themeColor(void) {
    static UIColor *themeColor;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        UIColor *lightColor = [UIColor colorWithRed:0.29 green:0.482 blue:0.718 alpha:1.0];
        UIColor *darkColor = [UIColor colorWithRed:0.478 green:0.647 blue:0.839 alpha:1.0];
        themeColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traitCollection) {
            return traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? darkColor : lightColor;
        }];
    });
    return themeColor;
}

UIColor *axs_yincamera_themeTintBackground(void) {
    static UIColor *tintBackground;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tintBackground = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traitCollection) {
            CGFloat alpha = traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? 0.22 : 0.12;
            return [axs_yincamera_themeColor() colorWithAlphaComponent:alpha];
        }];
    });
    return tintBackground;
}

UIImage *axs_yincamera_appIcon(void) {
    static UIImage *appIcon;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSBundle *bundle = [NSBundle bundleForClass:[AxsYinCameraTheme class]];
        NSString *iconPath = [bundle pathForResource:@"icon@2x" ofType:@"png"]
            ?: [bundle pathForResource:@"icon@3x" ofType:@"png"]
            ?: [bundle pathForResource:@"icon" ofType:@"png"];
        appIcon = iconPath ? [UIImage imageWithContentsOfFile:iconPath] : nil;
    });
    return appIcon;
}
