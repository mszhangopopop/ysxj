#import "AxsYinCameraRecorder.h"
#import "AxsYinCameraConfig.h"
#import "AxsYinCameraCompat.h"

#import <AVFoundation/AVFoundation.h>
#import <CoreHaptics/CoreHaptics.h>
#import <CoreMedia/CoreMedia.h>
#import <Photos/Photos.h>
#import <UIKit/UIKit.h>

#import <errno.h>
#import <math.h>
#import <signal.h>
#import <sys/stat.h>
#import <unistd.h>

static NSString *const AxsYinCameraStateFilePath = @"/var/mobile/Library/YinCamera.state.plist";

static void AxsYinCameraFixOwnership(NSString *path) {
    if (path.length > 0) {
        @try {
            chown(path.fileSystemRepresentation, 501, 501);
        } @catch (NSException *exception) {
        }
    }
}

static AVCaptureVideoOrientation AxsYinCameraCurrentVideoOrientation(void) {
    UIDeviceOrientation deviceOrientation = [UIDevice currentDevice].orientation;
    if (deviceOrientation >= UIDeviceOrientationPortrait &&
        deviceOrientation <= UIDeviceOrientationLandscapeRight) {
        return (AVCaptureVideoOrientation)deviceOrientation;
    }

    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]] &&
            scene.activationState == UISceneActivationStateForegroundActive &&
            ((UIWindowScene *)scene).interfaceOrientation != UIInterfaceOrientationUnknown) {
            switch (((UIWindowScene *)scene).interfaceOrientation) {
                case UIInterfaceOrientationPortraitUpsideDown:
                    return AVCaptureVideoOrientationPortraitUpsideDown;
                case UIInterfaceOrientationLandscapeRight:
                    return AVCaptureVideoOrientationLandscapeLeft;
                case UIInterfaceOrientationLandscapeLeft:
                    return AVCaptureVideoOrientationLandscapeRight;
                default:
                    return AVCaptureVideoOrientationPortrait;
            }
        }
    }
    return AVCaptureVideoOrientationPortrait;
}

@interface AxsYinCameraRecorder () <AVCapturePhotoCaptureDelegate, AVCaptureFileOutputRecordingDelegate>

@property (nonatomic, strong) dispatch_queue_t sessionQueue;
@property (nonatomic, strong) AVCaptureSession *session;
@property (nonatomic, strong) AVCaptureDeviceInput *videoInput;
@property (nonatomic, strong) AVCaptureDeviceInput *audioInput;
@property (nonatomic, strong) AVCaptureMovieFileOutput *movieOutput;
@property (nonatomic, strong) UIImpactFeedbackGenerator *feedbackGeneratorLight;
@property (nonatomic, strong) UIImpactFeedbackGenerator *feedbackGeneratorMedium;
@property (nonatomic, strong) UIImpactFeedbackGenerator *feedbackGeneratorHeavy;
@property (nonatomic, strong) CHHapticEngine *hapticEngine;
@property (nonatomic, assign) BOOL hapticEngineReady;
@property (nonatomic, assign) BOOL tearingDown;
@property (nonatomic, strong) NSURL *currentVideoURL;
@property (nonatomic, strong) NSMutableArray *videoSegments;
@property (nonatomic, strong) NSURL *currentSegmentURL;
@property (nonatomic, assign) BOOL videoFinalizing;
@property (nonatomic, strong) NSString *forcedPreset;
@property (nonatomic, assign) NSInteger sessionCameraPosition;
@property (nonatomic, assign) BOOL pendingCameraSwitch;
@property (nonatomic, strong) AVCaptureSession *photoSession;
@property (nonatomic, strong) AVCapturePhotoOutput *photoOutput;
@property (nonatomic, strong) AVCaptureDeviceInput *photoInput;
@property (nonatomic, strong) NSURL *currentPhotoURL;

- (void)axs_yincamera_applyVideoOrientationToOutput;
- (void)axs_yincamera_sessionInterruptionEnded:(NSNotification *)notification;
- (void)axs_yincamera_diagSessionNotification:(NSNotification *)notification;
- (AxsYinCameraConfig *)axs_yincamera_config;
- (BOOL)axs_yincamera_cfgBool:(NSString *)key def:(BOOL)defaultValue;
- (NSInteger)axs_yincamera_cfgInt:(NSString *)key def:(NSInteger)defaultValue;
- (double)axs_yincamera_cfgDouble:(NSString *)key def:(double)defaultValue;
- (NSString *)axs_yincamera_cfgString:(NSString *)key def:(NSString *)defaultValue;
- (BOOL)axs_yincamera_ensureVideoPermission;
- (BOOL)axs_yincamera_ensureAudioPermission;
- (AVCaptureDevice *)axs_yincamera_videoDeviceForPosition:(AVCaptureDevicePosition)position ultraWide:(BOOL)ultraWide;
- (AVCaptureSessionPreset)axs_yincamera_presetFromQuality;
- (NSInteger)axs_yincamera_configuredFPS;
- (CGSize)axs_yincamera_targetVideoSize;
- (BOOL)axs_yincamera_format:(AVCaptureDeviceFormat *)format supportsFPS:(NSInteger)fps;
- (AVCaptureDeviceFormat *)axs_yincamera_bestFormatForDevice:(AVCaptureDevice *)device;
- (NSInteger)axs_yincamera_bestFPSForFormat:(AVCaptureDeviceFormat *)format preferred:(NSInteger)preferred;
- (void)axs_yincamera_applyVideoFormat:(AVCaptureDeviceFormat *)format toDevice:(AVCaptureDevice *)device;
- (BOOL)axs_yincamera_tryStartRunning:(NSString *)eventName;
- (void)axs_yincamera_applyTorchToDevice:(AVCaptureDevice *)device;
- (void)axs_yincamera_disableTorchForDevice:(AVCaptureDevice *)device;
- (BOOL)axs_yincamera_activateAudioSessionForRecording:(BOOL)playAndRecord;
- (void)axs_yincamera_deactivateAudioSessionIfIdle;
- (BOOL)axs_yincamera_setupSessionWithMovieOutput:(BOOL)withMovieOutput recordAudio:(BOOL)recordAudio;
- (void)axs_yincamera_teardownSession;
- (NSString *)axs_yincamera_fileBaseNameForType:(NSString *)type;
- (NSURL *)axs_yincamera_outputURLForType:(NSString *)type ext:(NSString *)ext;
- (void)axs_yincamera_saveVideoToLibrary:(NSURL *)url completion:(void (^)(BOOL success))completion;
- (void)axs_yincamera_performSaveVideo:(NSURL *)url completion:(void (^)(BOOL success))completion;
- (void)axs_yincamera_saveToPhotosAndCleanup:(NSURL *)url cleanupURLs:(NSArray *)cleanupURLs;
- (void)axs_yincamera_savePhotoToLibrary:(NSURL *)url completion:(void (^)(BOOL success))completion;
- (void)axs_yincamera_performSavePhoto:(NSURL *)url completion:(void (^)(BOOL success))completion;
- (void)axs_yincamera_ensureHapticsAllowed;
- (BOOL)axs_yincamera_playCoreHapticWithIntensity:(double)intensity sharpness:(double)sharpness duration:(double)duration;
- (void)axs_yincamera_fireHapticForEvent:(NSString *)eventName;
- (void)axs_yincamera_broadcastState;
- (void)axs_yincamera_continueRecordingAfterCameraSwitch;
- (void)axs_yincamera_cleanupPhotoSession;
- (void)axs_yincamera_innerCapturePhoto;
- (void)axs_yincamera_innerStartVideo;
- (void)axs_yincamera_innerStopVideo;
- (BOOL)axs_yincamera_ownsSession:(AVCaptureSession *)session;
- (void)axs_yincamera_finalizeVideoSegments;

@end

@implementation AxsYinCameraRecorder

+ (instancetype)axs_yincamera_sharedRecorder {
    static AxsYinCameraRecorder *sharedRecorder;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedRecorder = [[self alloc] init];
    });
    return sharedRecorder;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _sessionQueue = dispatch_queue_create("com.axs.yincamera.session", DISPATCH_QUEUE_SERIAL);
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(axs_yincamera_sessionInterruptionEnded:)
                                                     name:AVCaptureSessionInterruptionEndedNotification
                                                   object:nil];
        
        for (NSNotificationName diagName in @[AVCaptureSessionWasInterruptedNotification,
                                              AVCaptureSessionInterruptionEndedNotification,
                                              AVCaptureSessionRuntimeErrorNotification,
                                              AVCaptureSessionDidStartRunningNotification,
                                              AVCaptureSessionDidStopRunningNotification]) {
            [[NSNotificationCenter defaultCenter] addObserver:self
                                                     selector:@selector(axs_yincamera_diagSessionNotification:)
                                                         name:diagName
                                                       object:nil];
        }
        
        dispatch_async(_sessionQueue, ^{
            @try {
                NSDictionary *state = [NSDictionary dictionaryWithContentsOfFile:AxsYinCameraStateFilePath];
                if ([state[@"video"] boolValue]) {
                    int owner = [state[@"videoOwner"] intValue];
                    if (owner < 1 || (kill(owner, 0) != 0 && errno == ESRCH)) {
                        NSMutableDictionary *mutableState = [state mutableCopy];
                        if (!mutableState) {
                            mutableState = [NSMutableDictionary dictionary];
                        }
                        mutableState[@"video"] = @NO;
                        mutableState[@"videoOwner"] = @0;
                        [mutableState writeToFile:AxsYinCameraStateFilePath atomically:YES];
                        @try {
                            chmod(AxsYinCameraStateFilePath.fileSystemRepresentation, 0666);
                        } @catch (NSException *exception) {
                        }
                    }
                }
            } @catch (NSException *exception) {
            }
        });
    }
    return self;
}

#pragma mark - 方向与中断恢复

- (void)axs_yincamera_applyVideoOrientationToOutput {
    for (AVCaptureConnection *connection in self.movieOutput.connections) {
        if (connection.isVideoOrientationSupported) {
            connection.videoOrientation = AxsYinCameraCurrentVideoOrientation();
        }
    }
}

- (void)axs_yincamera_diagSessionNotification:(NSNotification *)notification {
}

- (void)axs_yincamera_sessionInterruptionEnded:(NSNotification *)notification {
    if (![self axs_yincamera_ownsSession:notification.object]) {
        return;
    }
    dispatch_async(self.sessionQueue, ^{
        if (self.axs_yincamera_isVideoRecording && self.session && self.movieOutput &&
            !self.movieOutput.isRecording) {
            if (!self.session.isRunning) {
                [self.session startRunning];
            }
            if (self.session.isRunning) {
                NSURL *segmentURL = [self axs_yincamera_outputURLForType:@"video" ext:@"mov"];
                self.currentSegmentURL = segmentURL;
                [self axs_yincamera_applyVideoOrientationToOutput];
                [self.movieOutput startRecordingToOutputFileURL:segmentURL recordingDelegate:self];
                [self axs_yincamera_broadcastState];
            }
        }
    });
}

#pragma mark - 配置读取

- (AxsYinCameraConfig *)axs_yincamera_config {
    return [AxsYinCameraConfig axs_yincamera_shared];
}

- (BOOL)axs_yincamera_cfgBool:(NSString *)key def:(BOOL)defaultValue {
    return [[self axs_yincamera_config] axs_yincamera_boolForKey:key defaultValue:defaultValue];
}

- (NSInteger)axs_yincamera_cfgInt:(NSString *)key def:(NSInteger)defaultValue {
    return [[self axs_yincamera_config] axs_yincamera_integerForKey:key defaultValue:defaultValue];
}

- (double)axs_yincamera_cfgDouble:(NSString *)key def:(double)defaultValue {
    return [[self axs_yincamera_config] axs_yincamera_doubleForKey:key defaultValue:defaultValue];
}

- (NSString *)axs_yincamera_cfgString:(NSString *)key def:(NSString *)defaultValue {
    return [[self axs_yincamera_config] axs_yincamera_stringForKey:key defaultValue:defaultValue];
}

#pragma mark - 权限

- (BOOL)axs_yincamera_ensureVideoPermission {
    AVAuthorizationStatus status = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (status == AVAuthorizationStatusAuthorized) {
        return YES;
    }
    if (status == AVAuthorizationStatusRestricted || status == AVAuthorizationStatusDenied) {
        return NO;
    }
    __block BOOL granted = NO;
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo
                             completionHandler:^(BOOL grantedAccess) {
                                 granted = grantedAccess;
                                 dispatch_semaphore_signal(semaphore);
                             }];
    dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    return granted;
}

- (BOOL)axs_yincamera_ensureAudioPermission {
    AVAuthorizationStatus status = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
    if (status == AVAuthorizationStatusAuthorized) {
        return YES;
    }
    if (status == AVAuthorizationStatusRestricted || status == AVAuthorizationStatusDenied) {
        return NO;
    }
    __block BOOL granted = NO;
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio
                             completionHandler:^(BOOL grantedAccess) {
                                 granted = grantedAccess;
                                 dispatch_semaphore_signal(semaphore);
                             }];
    dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    return granted;
}

#pragma mark - 设备与格式选择

- (AVCaptureDevice *)axs_yincamera_videoDeviceForPosition:(AVCaptureDevicePosition)position ultraWide:(BOOL)ultraWide {
    NSMutableArray *deviceTypes = [NSMutableArray array];
    if (position == AVCaptureDevicePositionBack) {
        if (ultraWide) {
            [deviceTypes addObject:AVCaptureDeviceTypeBuiltInUltraWideCamera];
        }
        [deviceTypes addObject:AVCaptureDeviceTypeBuiltInWideAngleCamera];
        [deviceTypes addObject:AVCaptureDeviceTypeBuiltInTelephotoCamera];
    } else {
        [deviceTypes addObject:AVCaptureDeviceTypeBuiltInWideAngleCamera];
    }

    AVCaptureDeviceDiscoverySession *discoverySession =
        [AVCaptureDeviceDiscoverySession discoverySessionWithDeviceTypes:deviceTypes
                                                               mediaType:AVMediaTypeVideo
                                                                position:position];
    
    for (AVCaptureDeviceType deviceType in deviceTypes) {
        for (AVCaptureDevice *device in discoverySession.devices) {
            if ([device.deviceType isEqualToString:deviceType]) {
                return device;
            }
        }
    }
    return discoverySession.devices.firstObject;
}

- (AVCaptureSessionPreset)axs_yincamera_presetFromQuality {
    if (self.forcedPreset) {
        return self.forcedPreset;
    }
    NSInteger quality = [self axs_yincamera_cfgInt:@"videoQuality" def:0];
    if (quality == 3) {
        return AVCaptureSessionPreset3840x2160;
    } else if (quality == 2) {
        return AVCaptureSessionPreset640x480;
    } else if (quality == 1) {
        return AVCaptureSessionPreset1280x720;
    }
    return AVCaptureSessionPreset1920x1080;
}

- (NSInteger)axs_yincamera_configuredFPS {
    NSInteger fps = [self axs_yincamera_cfgInt:@"videoFPS" def:30];
    switch (fps) {
        case 24:
        case 25:
        case 30:
        case 60:
        case 120:
            return fps;
        default:
            return 30;
    }
}

- (CGSize)axs_yincamera_targetVideoSize {
    NSInteger quality = [self axs_yincamera_cfgInt:@"videoQuality" def:0];
    if (quality == 1) {
        return CGSizeMake(1280, 720);
    } else if (quality == 3) {
        return CGSizeMake(3840, 2160);
    } else if (quality == 2) {
        return CGSizeMake(640, 480);
    }
    return CGSizeMake(1920, 1080);
}

- (BOOL)axs_yincamera_format:(AVCaptureDeviceFormat *)format supportsFPS:(NSInteger)fps {
    CMTime frameDuration = CMTimeMake(1, (int32_t)fps);
    for (AVFrameRateRange *range in format.videoSupportedFrameRateRanges) {
        if (CMTimeCompare(frameDuration, range.minFrameDuration) >= 0 &&
            CMTimeCompare(frameDuration, range.maxFrameDuration) <= 0) {
            return YES;
        }
    }
    return NO;
}

- (AVCaptureDeviceFormat *)axs_yincamera_bestFormatForDevice:(AVCaptureDevice *)device {
    if (!device) {
        return nil;
    }
    NSInteger fps = [self axs_yincamera_configuredFPS];
    CGSize targetSize = [self axs_yincamera_targetVideoSize];
    double targetLongSide = MAX(targetSize.width, targetSize.height);
    double targetShortSide = MIN(targetSize.width, targetSize.height);
    double targetArea = targetLongSide * targetShortSide;

    AVCaptureDeviceFormat *exactFormat = nil;
    AVCaptureDeviceFormat *bestUnderTargetFormat = nil;
    double bestUnderTargetArea = -1;
    AVCaptureDeviceFormat *largestFormat = nil;
    double largestArea = -1;

    for (AVCaptureDeviceFormat *format in device.formats) {
        CMVideoDimensions dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription);
        if (dimensions.width <= 0 || dimensions.height <= 0) {
            continue;
        }
        double longSide = MAX(dimensions.width, dimensions.height);
        double shortSide = MIN(dimensions.width, dimensions.height);
        BOOL exactSize = fabs(longSide - targetLongSide) < 1.0 &&
                         fabs(shortSide - targetShortSide) < 1.0;
        BOOL supportsFPS = [self axs_yincamera_format:format supportsFPS:fps];
        if (exactSize && supportsFPS) {
            return format;
        }
        if (!exactFormat && exactSize) {
            exactFormat = format;
        }
        if (supportsFPS) {
            double area = longSide * shortSide;
            if (area <= targetArea + 1.0 && area > bestUnderTargetArea) {
                bestUnderTargetArea = area;
                bestUnderTargetFormat = format;
            }
            if (area > largestArea) {
                largestArea = area;
                largestFormat = format;
            }
        }
    }

    if (exactFormat) {
        return exactFormat;
    }
    return bestUnderTargetFormat ?: largestFormat;
}

- (NSInteger)axs_yincamera_bestFPSForFormat:(AVCaptureDeviceFormat *)format preferred:(NSInteger)preferred {
    if ([self axs_yincamera_format:format supportsFPS:preferred]) {
        return preferred;
    }
    NSInteger bestBelow = 0;
    NSInteger bestAbove = 0;
    for (AVFrameRateRange *range in format.videoSupportedFrameRateRanges) {
        double minSeconds = CMTimeGetSeconds(range.minFrameDuration);
        double maxSeconds = CMTimeGetSeconds(range.maxFrameDuration);
        if (minSeconds > 0 && maxSeconds > 0) {
            NSInteger maxFPS = (NSInteger)(1.0 / minSeconds);
            NSInteger minFPS = (NSInteger)(1.0 / maxSeconds);
            if (maxFPS > bestBelow && maxFPS < preferred) {
                bestBelow = maxFPS;
            }
            if (minFPS > preferred && (bestAbove == 0 || minFPS < bestAbove)) {
                bestAbove = minFPS;
            }
        }
    }
    if (bestBelow >= 1) {
        return bestBelow;
    }
    if (bestAbove >= 1) {
        return bestAbove;
    }
    return 30;
}

- (void)axs_yincamera_applyVideoFormat:(AVCaptureDeviceFormat *)format toDevice:(AVCaptureDevice *)device {
    if (!device) {
        return;
    }
    NSInteger fps = [self axs_yincamera_configuredFPS];
    NSError *error = nil;
    BOOL locked = [device lockForConfiguration:&error];
    if (locked) {
        @try {
            if (format && device.formats && [device.formats containsObject:format]) {
                device.activeFormat = format;
            }
            NSInteger bestFPS = [self axs_yincamera_bestFPSForFormat:device.activeFormat preferred:fps];
            CMTime frameDuration = CMTimeMake(1, (int32_t)bestFPS);
            device.activeVideoMinFrameDuration = frameDuration;
            device.activeVideoMaxFrameDuration = frameDuration;
        } @catch (NSException *exception) {
        }
        [device unlockForConfiguration];
    }
}

- (BOOL)axs_yincamera_tryStartRunning:(NSString *)eventName {
    for (NSInteger attempt = 0; attempt < 3; attempt++) {
        [self.session startRunning];
        if (self.session.isRunning) {
            if ([eventName hasPrefix:@"video"]) {
                [self axs_yincamera_ensureHapticsAllowed];
            }
            return YES;
        }
        [NSThread sleepForTimeInterval:0.5];
    }
    return NO;
}

#pragma mark - 手电筒与音频会话

- (void)axs_yincamera_applyTorchToDevice:(AVCaptureDevice *)device {
    if ([self axs_yincamera_cfgBool:@"torchEnabled" def:NO] &&
        device.position == AVCaptureDevicePositionBack && device.hasTorch) {
        NSError *error = nil;
        if ([device lockForConfiguration:&error]) {
            if ([device isTorchModeSupported:AVCaptureTorchModeOn]) {
                double level = [self axs_yincamera_cfgDouble:@"torchLevel" def:0.5];
                float torchLevel = 1.0f;
                if ((float)level <= 1.0f) {
                    torchLevel = (float)level;
                }
                if (torchLevel <= 0.1f) {
                    torchLevel = 0.1f;
                }
                [device setTorchModeOnWithLevel:torchLevel error:&error];
            }
            [device unlockForConfiguration];
        }
    }
}

- (void)axs_yincamera_disableTorchForDevice:(AVCaptureDevice *)device {
    if (device && device.hasTorch) {
        @try {
            [device lockForConfiguration:nil];
            device.torchMode = AVCaptureTorchModeOff;
            [device unlockForConfiguration];
        } @catch (NSException *exception) {
        }
    }
}

- (BOOL)axs_yincamera_activateAudioSessionForRecording:(BOOL)playAndRecord {
    AVAudioSession *audioSession = [AVAudioSession sharedInstance];
    AVAudioSessionCategory category =
        playAndRecord ? AVAudioSessionCategoryPlayAndRecord : AVAudioSessionCategoryRecord;
    AVAudioSessionCategoryOptions options = AVAudioSessionCategoryOptionAllowBluetooth;
    if ([self axs_yincamera_cfgBool:@"mixWithOthers" def:YES]) {
        options |= AVAudioSessionCategoryOptionMixWithOthers;
    }
    if (playAndRecord) {
        options |= AVAudioSessionCategoryOptionDefaultToSpeaker;
    }

    NSError *categoryError = nil;
    [audioSession setCategory:category withOptions:options error:&categoryError];
    if (categoryError) {
        return NO;
    }
    NSError *hapticsError = nil;
    BOOL hapticsOK = [audioSession setAllowHapticsAndSystemSoundsDuringRecording:YES error:&hapticsError];
    if (!hapticsOK) {
        return NO;
    }
    NSError *activeError = hapticsError;
    [audioSession setActive:YES error:&activeError];
    return activeError == nil;
}

- (void)axs_yincamera_deactivateAudioSessionIfIdle {
    if (!self.axs_yincamera_isVideoRecording) {
        [[AVAudioSession sharedInstance]
            setActive:NO
          withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation
                error:nil];
        self.hapticEngineReady = NO;
    }
}

#pragma mark - 会话搭建与拆除

- (BOOL)axs_yincamera_setupSessionWithMovieOutput:(BOOL)withMovieOutput recordAudio:(BOOL)recordAudio {
    NSInteger cameraPosition = [self axs_yincamera_cfgInt:@"cameraPosition" def:0];
    AVCaptureDevicePosition position =
        cameraPosition == 1 ? AVCaptureDevicePositionFront : AVCaptureDevicePositionBack;
    BOOL ultraWide = [self axs_yincamera_cfgBool:@"ultraWide" def:NO];
    AVCaptureDevice *device = [self axs_yincamera_videoDeviceForPosition:position ultraWide:ultraWide];
    if (!device) {
        return NO;
    }

    AVCaptureSession *session = [[AVCaptureSession alloc] init];
    AVCaptureDeviceFormat *format = nil;
    if (!self.forcedPreset) {
        format = [self axs_yincamera_bestFormatForDevice:device];
        if (format && [session canSetSessionPreset:AVCaptureSessionPresetInputPriority]) {
            session.sessionPreset = AVCaptureSessionPresetInputPriority;
        } else {
            session.sessionPreset = [self axs_yincamera_presetFromQuality];
        }
    } else {
        session.sessionPreset = self.forcedPreset;
    }

    NSError *error = nil;
    AVCaptureDeviceInput *videoInput = [AVCaptureDeviceInput deviceInputWithDevice:device error:&error];
    if (error || !videoInput) {
        return NO;
    }
    if (![session canAddInput:videoInput]) {
        return NO;
    }
    [session addInput:videoInput];
    self.videoInput = videoInput;
    self.sessionCameraPosition = (cameraPosition == 1);
    self.pendingCameraSwitch = NO;
    self.audioInput = nil;

    if (recordAudio) {
        AVCaptureDevice *audioDevice = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeAudio];
        NSError *audioError = nil;
        AVCaptureDeviceInput *audioInput =
            [AVCaptureDeviceInput deviceInputWithDevice:audioDevice error:&audioError];
        if (!audioInput) {
            return NO;
        }
        if (![session canAddInput:audioInput]) {
            return NO;
        }
        [session addInput:audioInput];
        self.audioInput = audioInput;
    }

    self.movieOutput = nil;
    if (withMovieOutput) {
        AVCaptureMovieFileOutput *movieOutput = [[AVCaptureMovieFileOutput alloc] init];
        if (![session canAddOutput:movieOutput]) {
            return NO;
        }
        [session addOutput:movieOutput];
        self.movieOutput = movieOutput;
    }

    [self axs_yincamera_applyVideoFormat:format toDevice:device];
    [self axs_yincamera_applyTorchToDevice:device];

    if (!recordAudio || [self axs_yincamera_activateAudioSessionForRecording:YES]) {
        self.session = session;
        return YES;
    }
    return NO;
}

- (void)axs_yincamera_teardownSession {
    self.tearingDown = YES;
    @try {
        if (self.movieOutput.isRecording) {
            [self.movieOutput stopRecording];
        }
        if (self.session.isRunning) {
            [self.session stopRunning];
        }
        [self axs_yincamera_disableTorchForDevice:self.videoInput.device];
    } @catch (NSException *exception) {
    }
    self.session = nil;
    self.videoInput = nil;
    self.audioInput = nil;
    self.movieOutput = nil;
    self.videoFinalizing = NO;
    self.videoSegments = nil;
    self.currentSegmentURL = nil;
    self.pendingCameraSwitch = NO;
    self.sessionCameraPosition = 0;
    self.tearingDown = NO;
    [self axs_yincamera_deactivateAudioSessionIfIdle];
}

#pragma mark - 输出文件

- (NSString *)axs_yincamera_fileBaseNameForType:(NSString *)type {
    NSDate *now = [NSDate date];
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"yyyyMMdd";
    NSString *dateString = [formatter stringFromDate:now];
    formatter.dateFormat = @"HHmmssSSS";
    NSString *timeString = [formatter stringFromDate:now];

    NSString *template = [self axs_yincamera_cfgString:@"filenameTemplate"
                                                   def:@"YC-{date}-{time}-{type}"];
    if (template.length == 0) {
        template = @"YC-{date}-{time}-{type}";
    }
    NSString *name = [template stringByReplacingOccurrencesOfString:@"{date}" withString:dateString];
    name = [name stringByReplacingOccurrencesOfString:@"{time}" withString:timeString];
    name = [name stringByReplacingOccurrencesOfString:@"{type}" withString:type];
    name = [name stringByReplacingOccurrencesOfString:@"{seq}" withString:timeString];

    NSCharacterSet *invalidCharacters =
        [NSCharacterSet characterSetWithCharactersInString:@"/:\\?%*|\"<>"];
    name = [[name componentsSeparatedByCharactersInSet:invalidCharacters]
        componentsJoinedByString:@"_"];
    if (name.length == 0) {
        name = [NSString stringWithFormat:@"YC-%@-%@", dateString, type];
    }
    return name;
}

- (NSURL *)axs_yincamera_outputURLForType:(NSString *)type ext:(NSString *)ext {
    NSString *folder = [[self axs_yincamera_cfgString:@"saveFolder" def:@"Camera"] lastPathComponent];
    if (folder.length == 0) {
        folder = @"Camera";
    }
    NSString *directory = [@"/var/mobile/Media" stringByAppendingPathComponent:folder];
    NSError *error = nil;
    [[NSFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:&error];
    AxsYinCameraFixOwnership(directory);

    NSString *fileName = [NSString stringWithFormat:@"%@.%@",
                                                    [self axs_yincamera_fileBaseNameForType:type], ext];
    return [NSURL fileURLWithPath:[directory stringByAppendingPathComponent:fileName]];
}

#pragma mark - 保存到相册

- (void)axs_yincamera_saveVideoToLibrary:(NSURL *)url
                              completion:(void (^)(BOOL success))completion {
    if (![self axs_yincamera_cfgBool:@"saveToPhotos" def:NO]) {
        if (completion) {
            completion(NO);
        }
        return;
    }
    @try {
        PHAuthorizationStatus status = [PHPhotoLibrary authorizationStatus];
        if (status == PHAuthorizationStatusNotDetermined) {
            [PHPhotoLibrary requestAuthorization:^(PHAuthorizationStatus requestedStatus) {
                if (requestedStatus == PHAuthorizationStatusAuthorized ||
                    requestedStatus == PHAuthorizationStatusLimited) {
                    [self axs_yincamera_performSaveVideo:url completion:completion];
                } else if (completion) {
                    completion(NO);
                }
            }];
        } else if (status == PHAuthorizationStatusAuthorized || status == PHAuthorizationStatusLimited) {
            [self axs_yincamera_performSaveVideo:url completion:completion];
        } else if (completion) {
            completion(NO);
        }
    } @catch (NSException *exception) {
        if (completion) {
            completion(NO);
        }
    }
}

- (void)axs_yincamera_performSaveVideo:(NSURL *)url
                            completion:(void (^)(BOOL success))completion {
    NSFileManager *fileManager = [NSFileManager defaultManager];
    unsigned long long fileSize =
        [[fileManager attributesOfItemAtPath:url.path error:nil] fileSize];
    if (![fileManager fileExistsAtPath:url.path] || fileSize == 0) {
        if (completion) {
            completion(NO);
        }
        return;
    }
    [[PHPhotoLibrary sharedPhotoLibrary]
        performChanges:^{
            [PHAssetCreationRequest creationRequestForAssetFromVideoAtFileURL:url];
        }
        completionHandler:^(BOOL success, NSError *error) {
            if (completion) {
                completion(success);
            }
        }];
}

- (void)axs_yincamera_saveToPhotosAndCleanup:(NSURL *)url cleanupURLs:(NSArray *)cleanupURLs {
    [self axs_yincamera_saveVideoToLibrary:url
                                completion:^(BOOL success) {
                                    if (!success) {
                                        return;
                                    }
                                    NSFileManager *fileManager = [NSFileManager defaultManager];
                                    for (NSURL *cleanupURL in cleanupURLs) {
                                        if (cleanupURL) {
                                            [fileManager removeItemAtURL:cleanupURL error:nil];
                                        }
                                    }
                                }];
}

- (void)axs_yincamera_savePhotoToLibrary:(NSURL *)url
                              completion:(void (^)(BOOL success))completion {
    @try {
        PHAuthorizationStatus status = [PHPhotoLibrary authorizationStatus];
        if (status == PHAuthorizationStatusNotDetermined) {
            [PHPhotoLibrary requestAuthorization:^(PHAuthorizationStatus requestedStatus) {
                if (requestedStatus == PHAuthorizationStatusAuthorized ||
                    requestedStatus == PHAuthorizationStatusLimited) {
                    [self axs_yincamera_performSavePhoto:url completion:completion];
                } else if (completion) {
                    completion(NO);
                }
            }];
        } else if (status == PHAuthorizationStatusAuthorized || status == PHAuthorizationStatusLimited) {
            [self axs_yincamera_performSavePhoto:url completion:completion];
        } else if (completion) {
            completion(NO);
        }
    } @catch (NSException *exception) {
        if (completion) {
            completion(NO);
        }
    }
}

- (void)axs_yincamera_performSavePhoto:(NSURL *)url
                            completion:(void (^)(BOOL success))completion {
    NSFileManager *fileManager = [NSFileManager defaultManager];
    unsigned long long fileSize =
        [[fileManager attributesOfItemAtPath:url.path error:nil] fileSize];
    if (![fileManager fileExistsAtPath:url.path] || fileSize == 0) {
        if (completion) {
            completion(NO);
        }
        return;
    }
    [[PHPhotoLibrary sharedPhotoLibrary]
        performChanges:^{
            [PHAssetCreationRequest creationRequestForAssetFromImageAtFileURL:url];
        }
        completionHandler:^(BOOL success, NSError *error) {
            if (completion) {
                completion(success);
            }
        }];
}

#pragma mark - 震动反馈

- (void)axs_yincamera_ensureHapticsAllowed {
    [[AVAudioSession sharedInstance]
        setAllowHapticsAndSystemSoundsDuringRecording:YES
                                                error:nil];
}

- (BOOL)axs_yincamera_playCoreHapticWithIntensity:(double)intensity
                                        sharpness:(double)sharpness
                                         duration:(double)duration {
    duration = MAX(duration, 0.05);
    @try {
        if (!self.hapticEngine) {
            NSError *error = nil;
            CHHapticEngine *engine =
                [[CHHapticEngine alloc] initWithAudioSession:[AVAudioSession sharedInstance] error:&error];
            if (!engine || error) {
                return NO;
            }
            __weak AxsYinCameraRecorder *weakSelf = self;
            engine.resetHandler = ^{
                weakSelf.hapticEngineReady = NO;
                weakSelf.hapticEngine = nil;
            };
            engine.stoppedHandler = ^(CHHapticEngineStoppedReason reason) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    weakSelf.hapticEngineReady = NO;
                });
            };
            self.hapticEngine = engine;
        }

        if (!self.hapticEngineReady) {
            NSError *error = nil;
            BOOL started = [self.hapticEngine startAndReturnError:&error];
            if (error || !started) {
                return NO;
            }
            self.hapticEngineReady = YES;
        }

        CHHapticEventParameter *intensityParameter =
            [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity
                                                          value:(float)intensity];
        CHHapticEventParameter *sharpnessParameter =
            [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticSharpness
                                                          value:(float)sharpness];
        CHHapticEvent *event =
            [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticContinuous
                                          parameters:@[intensityParameter, sharpnessParameter]
                                        relativeTime:0
                                            duration:duration];
        NSError *patternError = nil;
        CHHapticPattern *pattern = [[CHHapticPattern alloc] initWithEvents:@[event]
                                                                parameters:@[]
                                                                     error:&patternError];
        if (!pattern || patternError) {
            return NO;
        }
        
        
        
        for (NSInteger attempt = 0; attempt < 2; attempt++) {
            if (attempt > 0) {
                self.hapticEngineReady = NO;
                NSError *restartError = nil;
                BOOL restarted = [self.hapticEngine startAndReturnError:&restartError];
                if (!restarted || restartError) {
                    return NO;
                }
                self.hapticEngineReady = YES;
            }
            NSError *playerError = nil;
            id<CHHapticPatternPlayer> player =
                [self.hapticEngine createPlayerWithPattern:pattern error:&playerError];
            if (!player || playerError) {
                continue;
            }
            NSError *startError = nil;
            BOOL started = [player startAtTime:0 error:&startError];
            if (started && !startError) {
                
                
                
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                             (int64_t)((duration + 0.3) * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                                   (void)player;
                               });
                return YES;
            }
        }
        return NO;
    } @catch (NSException *exception) {
        return NO;
    }
}

- (void)axs_yincamera_fireHapticForEvent:(NSString *)eventName {
    if (![self axs_yincamera_cfgBool:@"hapticEnabled" def:YES]) {
        return;
    }
    double intensity;
    double duration;
    NSInteger repeatCount = 1;
    if ([eventName isEqualToString:@"front"]) {
        intensity = 0.85;
        duration = 0.12;
    } else if ([eventName isEqualToString:@"back"]) {
        intensity = 1.0;
        duration = 0.22;
    } else if ([eventName isEqualToString:@"photo"]) {
        intensity = 1.0;
        duration = 0.15;
    } else if ([eventName isEqualToString:@"videoStart"]) {
        intensity = 1.0;
        duration = 0.20;
        repeatCount = MAX(1, MIN(3, [self axs_yincamera_cfgInt:@"videoStartHapticCount" def:2]));
    } else if ([eventName isEqualToString:@"video"]) {
        intensity = 1.0;
        duration = 0.20;
        repeatCount = MAX(1, MIN(3, [self axs_yincamera_cfgInt:@"videoStopHapticCount" def:1]));
    } else {
        intensity = 1.0;
        duration = 0.20;
    }
    NSInteger strength = [self axs_yincamera_cfgInt:@"hapticStrength" def:2];
    double scale = strength <= 0 ? 0.3 : (strength == 1 ? 0.6 : 1.0);
    intensity = MIN(intensity * scale, 1.0);
    double sharpness = 0.3 + 0.4 * intensity;

    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            [self axs_yincamera_ensureHapticsAllowed];

            for (NSInteger index = 0; index < repeatCount; index++) {
                dispatch_block_t fire = ^{
                    @try {
                        UIImpactFeedbackStyle style;
                        if (intensity < 0.34) {
                            style = UIImpactFeedbackStyleLight;
                        } else if (intensity < 0.67) {
                            style = UIImpactFeedbackStyleMedium;
                        } else {
                            style = UIImpactFeedbackStyleHeavy;
                        }

                        UIImpactFeedbackGenerator *generator;
                        if (style == UIImpactFeedbackStyleLight) {
                            if (!self.feedbackGeneratorLight) {
                                self.feedbackGeneratorLight =
                                    [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
                            }
                            generator = self.feedbackGeneratorLight;
                        } else if (style == UIImpactFeedbackStyleMedium) {
                            if (!self.feedbackGeneratorMedium) {
                                self.feedbackGeneratorMedium =
                                    [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
                            }
                            generator = self.feedbackGeneratorMedium;
                        } else {
                            if (!self.feedbackGeneratorHeavy) {
                                self.feedbackGeneratorHeavy =
                                    [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
                            }
                            generator = self.feedbackGeneratorHeavy;
                        }
                        [generator prepare];
                        if ([generator respondsToSelector:@selector(impactOccurredWithIntensity:)]) {
                            [generator impactOccurredWithIntensity:MIN(intensity, 1.0)];
                        } else {
                            [generator impactOccurred];
                        }

                        [self axs_yincamera_playCoreHapticWithIntensity:intensity
                                                              sharpness:sharpness
                                                               duration:duration];
                    } @catch (NSException *exception) {
                    }
                };
                if (index == 0) {
                    fire();
                } else {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                                 (int64_t)(index * 0.38 * NSEC_PER_SEC)),
                                   dispatch_get_main_queue(), fire);
                }
            }
        } @catch (NSException *exception) {
        }
    });
}

#pragma mark - 状态广播

- (void)axs_yincamera_broadcastState {
    NSMutableDictionary *state =
        [[NSDictionary dictionaryWithContentsOfFile:AxsYinCameraStateFilePath] mutableCopy];
    if (!state) {
        state = [NSMutableDictionary dictionary];
    }
    int pid = getpid();
    if (self.axs_yincamera_isVideoRecording) {
        state[@"video"] = @YES;
        state[@"videoOwner"] = @(pid);
    } else if ([state[@"videoOwner"] intValue] == pid) {
        state[@"video"] = @NO;
    }
    [state writeToFile:AxsYinCameraStateFilePath atomically:YES];
    @try {
        chmod(AxsYinCameraStateFilePath.fileSystemRepresentation, 0666);
    } @catch (NSException *exception) {
    }
}

#pragma mark - 录制控制入口

- (void)axs_yincamera_toggleVideo {
    dispatch_async(self.sessionQueue, ^{
        if (self.axs_yincamera_isVideoRecording) {
            [self axs_yincamera_innerStopVideo];
        } else {
            [self axs_yincamera_innerStartVideo];
        }
    });
}

- (void)axs_yincamera_switchCamera {
    dispatch_async(self.sessionQueue, ^{
        @try {
            if (!self.axs_yincamera_isVideoRecording || !self.session || !self.videoInput ||
                !self.movieOutput) {
                return;
            }
            NSInteger currentPosition = self.sessionCameraPosition;
            BOOL ultraWide = [self axs_yincamera_cfgBool:@"ultraWide" def:NO];
            AVCaptureDevicePosition newPosition =
                currentPosition == 1 ? AVCaptureDevicePositionBack : AVCaptureDevicePositionFront;
            AVCaptureDevice *device = [self axs_yincamera_videoDeviceForPosition:newPosition
                                                                       ultraWide:ultraWide];
            if (!device) {
                [self axs_yincamera_fireHapticForEvent:@"video"];
                return;
            }
            NSError *error = nil;
            AVCaptureDeviceInput *newInput = [AVCaptureDeviceInput deviceInputWithDevice:device error:&error];
            if (!newInput || error) {
                [self axs_yincamera_fireHapticForEvent:@"video"];
                return;
            }

            self.pendingCameraSwitch = YES;
            [self.session beginConfiguration];
            [self.session removeInput:self.videoInput];
            if ([self.session canAddInput:newInput]) {
                [self.session addInput:newInput];
                self.videoInput = newInput;
                self.sessionCameraPosition = (currentPosition != 1);
                [self.session commitConfiguration];

                AVCaptureDeviceFormat *format = [self axs_yincamera_bestFormatForDevice:device];
                [self axs_yincamera_applyVideoFormat:format toDevice:device];
                [self axs_yincamera_applyTorchToDevice:device];
                [self axs_yincamera_fireHapticForEvent:currentPosition == 1 ? @"back" : @"front"];
            } else {
                [self.session addInput:self.videoInput];
                [self.session commitConfiguration];
                self.pendingCameraSwitch = NO;
                [self axs_yincamera_fireHapticForEvent:@"video"];
            }
        } @catch (NSException *exception) {
            self.pendingCameraSwitch = NO;
            [self axs_yincamera_fireHapticForEvent:@"video"];
        }
    });
}

- (void)axs_yincamera_continueRecordingAfterCameraSwitch {
    if (!self.axs_yincamera_isVideoRecording || !self.session || !self.movieOutput ||
        self.movieOutput.isRecording) {
        return;
    }
    if (!self.session.isRunning) {
        [self.session startRunning];
    }
    if (self.session.isRunning && self.movieOutput.connections.count > 0) {
        NSURL *segmentURL = [self axs_yincamera_outputURLForType:@"video" ext:@"mov"];
        self.currentSegmentURL = segmentURL;
        [self axs_yincamera_applyVideoOrientationToOutput];
        [self.movieOutput startRecordingToOutputFileURL:segmentURL recordingDelegate:self];
        [self axs_yincamera_broadcastState];
        return;
    }
    
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)),
                   self.sessionQueue, ^{
                       if (!self.axs_yincamera_isVideoRecording || !self.movieOutput ||
                           self.movieOutput.isRecording) {
                           return;
                       }
                       if (!self.session.isRunning) {
                           [self.session startRunning];
                       }
                       if (self.session.isRunning && self.movieOutput.connections.count > 0) {
                           NSURL *segmentURL = [self axs_yincamera_outputURLForType:@"video" ext:@"mov"];
                           self.currentSegmentURL = segmentURL;
                           [self axs_yincamera_applyVideoOrientationToOutput];
                           [self.movieOutput startRecordingToOutputFileURL:segmentURL
                                                         recordingDelegate:self];
                           [self axs_yincamera_broadcastState];
                       }
                   });
}

#pragma mark - 拍照

- (void)axs_yincamera_capturePhoto {
    dispatch_async(self.sessionQueue, ^{
        [self axs_yincamera_innerCapturePhoto];
    });
}

- (void)axs_yincamera_cleanupPhotoSession {
    
    
    
    
    if (!self.axs_yincamera_isVideoRecording) {
        AxsYinCameraCompatClearPrewrittenState();
    }
    AVCaptureSession *photoSession = self.photoSession;
    AVCaptureDeviceInput *photoInput = self.photoInput;
    self.photoSession = nil;
    self.photoOutput = nil;
    self.photoInput = nil;
    self.currentPhotoURL = nil;
    @try {
        if (photoSession.isRunning) {
            [photoSession stopRunning];
        }
        [self axs_yincamera_disableTorchForDevice:photoInput.device];
    } @catch (NSException *exception) {
    }
}

- (void)axs_yincamera_innerCapturePhoto {
    if (self.axs_yincamera_isVideoRecording || self.videoFinalizing || self.session ||
        self.photoOutput) {
        return;
    }
    if (![self axs_yincamera_ensureVideoPermission]) {
        return;
    }
    NSInteger cameraPosition = [self axs_yincamera_cfgInt:@"cameraPosition" def:0];
    AVCaptureDevicePosition position =
        cameraPosition == 1 ? AVCaptureDevicePositionFront : AVCaptureDevicePositionBack;
    BOOL ultraWide = [self axs_yincamera_cfgBool:@"ultraWide" def:NO];
    AVCaptureDevice *device = [self axs_yincamera_videoDeviceForPosition:position ultraWide:ultraWide];
    if (!device) {
        return;
    }
    NSError *error = nil;
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:device error:&error];
    if (!input || error) {
        return;
    }

    AVCaptureSession *session = [[AVCaptureSession alloc] init];
    session.sessionPreset = AVCaptureSessionPresetPhoto;
    if (![session canAddInput:input]) {
        return;
    }
    [session addInput:input];
    AVCapturePhotoOutput *photoOutput = [[AVCapturePhotoOutput alloc] init];
    if (![session canAddOutput:photoOutput]) {
        return;
    }
    [session addOutput:photoOutput];
    self.photoInput = input;
    self.photoOutput = photoOutput;
    self.photoSession = session;
    [self axs_yincamera_applyTorchToDevice:device];

    
    
    
    
    AxsYinCameraCompatPrewriteState();
    [session startRunning];
    if (!session.isRunning) {
        [self axs_yincamera_cleanupPhotoSession];
        return;
    }

    AVCaptureConnection *connection = [photoOutput connectionWithMediaType:AVMediaTypeVideo];
    if (connection.isVideoOrientationSupported) {
        connection.videoOrientation = AxsYinCameraCurrentVideoOrientation();
    }
    self.currentPhotoURL = [self axs_yincamera_outputURLForType:@"photo" ext:@"jpg"];
    AVCapturePhotoSettings *settings = [AVCapturePhotoSettings photoSettings];
    if ([photoOutput.supportedFlashModes containsObject:@(AVCaptureFlashModeOff)]) {
        settings.flashMode = AVCaptureFlashModeOff;
    }
    [photoOutput capturePhotoWithSettings:settings delegate:self];
    [self axs_yincamera_fireHapticForEvent:@"photo"];
}

- (void)captureOutput:(AVCapturePhotoOutput *)output
    didFinishProcessingPhoto:(AVCapturePhoto *)photo
                       error:(NSError *)error {
    NSURL *photoURL = self.currentPhotoURL;
    NSData *photoData = nil;
    if (photo && !error) {
        photoData = photo.fileDataRepresentation;
    }
    dispatch_async(self.sessionQueue, ^{
        NSURL *savedURL = nil;
        if (photoData.length > 0 && photoURL) {
            if ([photoData writeToFile:photoURL.path atomically:YES]) {
                AxsYinCameraFixOwnership(photoURL.path);
                savedURL = photoURL;
            }
        }
        [self axs_yincamera_cleanupPhotoSession];
        if (savedURL && [self axs_yincamera_cfgBool:@"saveToPhotos" def:NO]) {
            [self axs_yincamera_savePhotoToLibrary:savedURL
                                        completion:^(BOOL success) {
                                            if (success) {
                                                [[NSFileManager defaultManager]
                                                    removeItemAtURL:savedURL
                                                              error:nil];
                                            }
                                        }];
        }
    });
}

#pragma mark - 视频开始与停止

- (void)axs_yincamera_innerStartVideo {
    if (self.axs_yincamera_isVideoRecording) {
        return;
    }

    
    NSDictionary *state = [NSDictionary dictionaryWithContentsOfFile:AxsYinCameraStateFilePath];
    int pid = getpid();
    int owner = [state[@"videoOwner"] intValue];
    if ([state[@"video"] boolValue] && owner != pid) {
        if (owner > 0) {
            if (kill(owner, 0) == 0) {
                return;
            }
            if (errno != ESRCH) {
                return;
            }
        }
        NSMutableDictionary *mutableState = [state mutableCopy];
        if (!mutableState) {
            mutableState = [NSMutableDictionary dictionary];
        }
        mutableState[@"video"] = @NO;
        mutableState[@"videoOwner"] = @0;
        [mutableState writeToFile:AxsYinCameraStateFilePath atomically:YES];
        @try {
            chmod(AxsYinCameraStateFilePath.fileSystemRepresentation, 0666);
        } @catch (NSException *exception) {
        }
    }

    BOOL recordVideo = [self axs_yincamera_cfgBool:@"recordVideo" def:YES];
    BOOL recordAudio = NO;
    if (!recordVideo || ![self axs_yincamera_ensureVideoPermission]) {
        [self axs_yincamera_broadcastState];
        return;
    }
    recordAudio = [self axs_yincamera_cfgBool:@"recordAudio" def:YES];
    if (recordAudio && ![self axs_yincamera_ensureAudioPermission]) {
        [self axs_yincamera_broadcastState];
        return;
    }

    
    
    
    
    AxsYinCameraCompatPrewriteState();
    
    BOOL started = NO;
    if ([self axs_yincamera_setupSessionWithMovieOutput:YES recordAudio:recordAudio]) {
        if ([self axs_yincamera_tryStartRunning:@"video"]) {
            started = YES;
        } else {
            [self axs_yincamera_teardownSession];
            if ([self axs_yincamera_setupSessionWithMovieOutput:YES recordAudio:NO] &&
                [self axs_yincamera_tryStartRunning:@"video-无音频"]) {
                started = YES;
            } else {
                [self axs_yincamera_teardownSession];
                self.forcedPreset = AVCaptureSessionPresetMedium;
                if ([self axs_yincamera_setupSessionWithMovieOutput:YES recordAudio:NO]) {
                    started = [self axs_yincamera_tryStartRunning:@"video-中画质"];
                }
                self.forcedPreset = nil;
            }
        }
    }
    if (!started) {
        [self axs_yincamera_teardownSession];
        [self axs_yincamera_broadcastState];
        return;
    }

    NSURL *videoURL = [self axs_yincamera_outputURLForType:@"video" ext:@"mov"];
    self.currentVideoURL = videoURL;
    self.currentSegmentURL = videoURL;
    self.videoSegments = [NSMutableArray array];
    self.videoFinalizing = NO;
    [self axs_yincamera_applyVideoOrientationToOutput];
    [self.movieOutput startRecordingToOutputFileURL:videoURL recordingDelegate:self];
    self.axs_yincamera_isVideoRecording = YES;
    [self axs_yincamera_fireHapticForEvent:@"videoStart"];
    [self axs_yincamera_broadcastState];
}

- (void)axs_yincamera_innerStopVideo {
    if (!self.axs_yincamera_isVideoRecording) {
        if (self.videoSegments.count > 0 && !self.videoFinalizing) {
            [self axs_yincamera_finalizeVideoSegments];
        }
        return;
    }

    self.axs_yincamera_isVideoRecording = NO;
    self.pendingCameraSwitch = NO;
    [self axs_yincamera_disableTorchForDevice:self.videoInput.device];
    if (self.movieOutput.isRecording) {
        [self.movieOutput stopRecording];
    } else {
        
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                       self.sessionQueue, ^{
                           if (!self.videoFinalizing) {
                               [self axs_yincamera_finalizeVideoSegments];
                           }
                       });
    }
    [self axs_yincamera_fireHapticForEvent:@"video"];
    [self axs_yincamera_broadcastState];

    
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)),
                   self.sessionQueue, ^{
                       if (self.videoFinalizing) {
                           return;
                       }
                       if (!self.axs_yincamera_isVideoRecording &&
                           self.videoSegments.count > 0) {
                           [self axs_yincamera_finalizeVideoSegments];
                           return;
                       }
                       if (self.session && self.videoSegments.count == 0) {
                           [self axs_yincamera_teardownSession];
                       }
                   });
}

- (BOOL)axs_yincamera_ownsSession:(AVCaptureSession *)session {
    if (!session) {
        return NO;
    }
    return self.session == session;
}

- (void)captureOutput:(AVCaptureFileOutput *)output
    didFinishRecordingToOutputFileAtURL:(NSURL *)outputFileURL
                        fromConnections:(NSArray *)connections
                                  error:(NSError *)error {
    AxsYinCameraFixOwnership(outputFileURL.path);
    unsigned long long fileSize =
        [[[NSFileManager defaultManager] attributesOfItemAtPath:outputFileURL.path error:nil] fileSize];
    dispatch_async(self.sessionQueue, ^{
        if (!self.videoSegments) {
            self.videoSegments = [NSMutableArray array];
        }
        BOOL alreadyRecorded = NO;
        for (NSURL *segmentURL in self.videoSegments) {
            if ([segmentURL.path isEqualToString:outputFileURL.path]) {
                alreadyRecorded = YES;
                break;
            }
        }
        if (!alreadyRecorded && fileSize > 0) {
            [self.videoSegments addObject:outputFileURL];
        }

        if (self.pendingCameraSwitch && self.axs_yincamera_isVideoRecording) {
            self.pendingCameraSwitch = NO;
            [self axs_yincamera_continueRecordingAfterCameraSwitch];
        } else if (!self.axs_yincamera_isVideoRecording) {
            [self axs_yincamera_finalizeVideoSegments];
        }
    });
}

#pragma mark - 分段合并与收尾

- (void)axs_yincamera_finalizeVideoSegments {
    if (self.videoFinalizing) {
        return;
    }
    self.videoFinalizing = YES;

    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSMutableArray *validSegments = [NSMutableArray array];
    for (NSURL *segmentURL in self.videoSegments ?: @[]) {
        NSDictionary *attributes = [fileManager attributesOfItemAtPath:segmentURL.path error:nil];
        if (attributes && [attributes fileSize] > 0) {
            [validSegments addObject:segmentURL];
        }
    }
    self.videoSegments = nil;
    self.currentSegmentURL = nil;

    if (validSegments.count == 0) {
        self.videoFinalizing = NO;
        [self axs_yincamera_teardownSession];
        return;
    }

    BOOL saveToPhotos = [self axs_yincamera_cfgBool:@"saveToPhotos" def:NO];
    NSMutableArray *cleanupURLs = [NSMutableArray arrayWithArray:validSegments];

    if (validSegments.count == 1) {
        NSURL *videoURL = validSegments.firstObject;
        AxsYinCameraFixOwnership(videoURL.path);
        self.currentVideoURL = videoURL;
        if (saveToPhotos) {
            [self axs_yincamera_saveToPhotosAndCleanup:videoURL cleanupURLs:cleanupURLs];
        } else {
            [self axs_yincamera_saveVideoToLibrary:videoURL completion:nil];
        }
        self.videoFinalizing = NO;
        [self axs_yincamera_teardownSession];
        return;
    }

    
    AVMutableComposition *composition = [AVMutableComposition composition];
    for (AVMediaType mediaType in @[AVMediaTypeVideo, AVMediaTypeAudio]) {
        AVMutableCompositionTrack *compositionTrack =
            [composition addMutableTrackWithMediaType:mediaType
                                     preferredTrackID:kCMPersistentTrackID_Invalid];
        if (!compositionTrack) {
            continue;
        }
        CMTime cursorTime = kCMTimeZero;
        CGAffineTransform preferredTransform = CGAffineTransformIdentity;
        BOOL hasPreferredTransform = NO;
        for (NSURL *segmentURL in validSegments) {
            AVURLAsset *asset = [AVURLAsset URLAssetWithURL:segmentURL options:nil];
            NSArray *tracks = [asset tracksWithMediaType:mediaType];
            if (tracks.count == 0) {
                continue;
            }
            AVAssetTrack *track = tracks.firstObject;
            if ([mediaType isEqualToString:AVMediaTypeVideo] && !hasPreferredTransform) {
                preferredTransform = track.preferredTransform;
                hasPreferredTransform = YES;
            }
            CMTimeRange timeRange = CMTimeRangeMake(kCMTimeZero, asset.duration);
            NSError *insertError = nil;
            if (![compositionTrack insertTimeRange:timeRange
                                           ofTrack:track
                                            atTime:cursorTime
                                             error:&insertError]) {
                self.videoFinalizing = NO;
                [self axs_yincamera_teardownSession];
                return;
            }
            cursorTime = CMTimeAdd(cursorTime, asset.duration);
        }
        if ([mediaType isEqualToString:AVMediaTypeVideo] && hasPreferredTransform) {
            compositionTrack.preferredTransform = preferredTransform;
        }
    }

    NSString *mergedFileName =
        [NSString stringWithFormat:@"YC-merge-%@.mov", [NSUUID UUID].UUIDString];
    NSURL *mergedTempURL = [NSURL fileURLWithPath:
        [NSTemporaryDirectory() stringByAppendingPathComponent:mergedFileName]];
    NSURL *mergedURL = [self axs_yincamera_outputURLForType:@"video" ext:@"mov"];
    [cleanupURLs addObject:mergedTempURL];
    [cleanupURLs addObject:mergedURL];

    AVAssetExportSession *exportSession =
        [AVAssetExportSession exportSessionWithAsset:composition
                                          presetName:AVAssetExportPresetPassthrough];
    if (!exportSession) {
        NSURL *videoURL = validSegments.firstObject;
        if (saveToPhotos) {
            [self axs_yincamera_saveToPhotosAndCleanup:videoURL cleanupURLs:cleanupURLs];
        } else {
            [self axs_yincamera_saveVideoToLibrary:videoURL completion:nil];
        }
        self.videoFinalizing = NO;
        [self axs_yincamera_teardownSession];
        return;
    }

    exportSession.outputURL = mergedTempURL;
    exportSession.outputFileType = AVFileTypeQuickTimeMovie;
    exportSession.shouldOptimizeForNetworkUse = NO;

    __weak AxsYinCameraRecorder *weakSelf = self;
    [exportSession exportAsynchronouslyWithCompletionHandler:^{
        AxsYinCameraRecorder *strongSelf = weakSelf;
        dispatch_async(strongSelf.sessionQueue, ^{
            NSFileManager *manager = [NSFileManager defaultManager];
            if (exportSession.status == AVAssetExportSessionStatusCompleted &&
                [manager fileExistsAtPath:mergedTempURL.path]) {
                if ([manager fileExistsAtPath:mergedURL.path]) {
                    [manager removeItemAtURL:mergedURL error:nil];
                }
                NSError *moveError = nil;
                if ([manager moveItemAtURL:mergedTempURL toURL:mergedURL error:&moveError]) {
                    AxsYinCameraFixOwnership(mergedURL.path);
                    strongSelf.currentVideoURL = mergedURL;
                    if (saveToPhotos) {
                        [strongSelf axs_yincamera_saveToPhotosAndCleanup:mergedURL
                                                             cleanupURLs:cleanupURLs];
                    } else {
                        for (NSURL *segmentURL in validSegments) {
                            if (![segmentURL.path isEqualToString:mergedURL.path]) {
                                [manager removeItemAtURL:segmentURL error:nil];
                            }
                        }
                        [strongSelf axs_yincamera_saveVideoToLibrary:mergedURL completion:nil];
                    }
                } else if (saveToPhotos) {
                    [strongSelf axs_yincamera_saveToPhotosAndCleanup:mergedTempURL
                                                         cleanupURLs:cleanupURLs];
                } else {
                    [strongSelf axs_yincamera_saveVideoToLibrary:mergedTempURL completion:nil];
                    [manager removeItemAtURL:mergedTempURL error:nil];
                }
            } else {
                NSURL *fallbackURL = validSegments.firstObject;
                if (saveToPhotos) {
                    [strongSelf axs_yincamera_saveToPhotosAndCleanup:fallbackURL
                                                         cleanupURLs:cleanupURLs];
                } else {
                    [strongSelf axs_yincamera_saveVideoToLibrary:fallbackURL completion:nil];
                }
            }

            if (!saveToPhotos) {
                [manager removeItemAtURL:mergedTempURL error:nil];
            }
            strongSelf.videoFinalizing = NO;
            [strongSelf axs_yincamera_teardownSession];
        });
    }];
}

@end
