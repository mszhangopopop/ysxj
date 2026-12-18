#import "AxsYinCameraController.h"
#import <dispatch/dispatch.h>

extern __attribute__((visibility("hidden"))) void AxsYinCameraInstallOnce(void);

@implementation AxsYinCameraController

+ (void)axs_yincamera_install {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        AxsYinCameraInstallOnce();
    });
}

@end
