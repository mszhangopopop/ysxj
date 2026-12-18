#import <Foundation/Foundation.h>

@interface AxsYinCameraGestureHandler : NSObject

+ (instancetype)axs_yincamera_sharedHandler;
- (void)axs_yincamera_pressVolumeUpWithActions:(id)actions;
- (void)axs_yincamera_pressVolumeDownWithActions:(id)actions;

- (void)axs_yincamera_releaseVolumeUp;
- (void)axs_yincamera_releaseVolumeDown;
@property (nonatomic, assign) BOOL pressUpTrackingAvailable;

@end
