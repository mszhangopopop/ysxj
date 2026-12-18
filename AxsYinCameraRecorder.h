#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface AxsYinCameraRecorder : NSObject

@property (atomic, assign) BOOL axs_yincamera_isVideoRecording;

+ (instancetype)axs_yincamera_sharedRecorder;

- (void)axs_yincamera_toggleVideo;

- (void)axs_yincamera_switchCamera;

- (void)axs_yincamera_capturePhoto;

@end

NS_ASSUME_NONNULL_END
