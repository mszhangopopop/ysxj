#import "AxsYinCameraGestureHandler.h"
#import "AxsYinCameraConfig.h"
#import "AxsYinCameraKeyState.h"
#import "AxsYinCameraRecorder.h"
#import <CoreFoundation/CoreFoundation.h>
#import <mach/mach_time.h>
#import <objc/runtime.h>

static double AxsYinCameraNow(void) {
    static mach_timebase_info_data_t timebase;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        mach_timebase_info(&timebase);
    });
    return (double)mach_absolute_time() * timebase.numer / timebase.denom / 1000000000.0;
}

@interface AxsYinCameraGestureHandler ()
@property (nonatomic, strong) dispatch_queue_t queue;
@property (nonatomic, strong) AxsYinCameraKeyState *up;
@property (nonatomic, strong) AxsYinCameraKeyState *down;
@property (nonatomic, strong) id upActions;
@property (nonatomic, strong) id downActions;

@property (nonatomic, assign) double upTrackedDownAt;
@property (nonatomic, assign) double downTrackedDownAt;

- (NSString *)axs_yincamera_videoTrigger;
- (NSString *)axs_yincamera_cameraSwitchTrigger;
- (NSString *)axs_yincamera_photoTrigger;
- (double)axs_yincamera_longPressDuration;
- (double)axs_yincamera_effectiveLongThresholdWithDoubleActive:(BOOL)doubleActive;
- (void)axs_yincamera_fireSwitchCamera;
- (void)axs_yincamera_fireVideoToggle;
- (void)axs_yincamera_firePhoto;
- (void)axs_yincamera_fireGesture:(NSString *)gesture keyName:(NSString *)keyName;
- (BOOL)axs_yincamera_actionsProvidesIsDown:(id)actions up:(BOOL)up;
- (void)axs_yincamera_rememberActions:(id)actions up:(BOOL)up;
- (BOOL)axs_yincamera_isKeyStillDown:(BOOL)up;
- (void)axs_yincamera_handlePressUp:(BOOL)up actions:(id)actions;
@end

@implementation AxsYinCameraGestureHandler

+ (instancetype)axs_yincamera_sharedHandler {
    static AxsYinCameraGestureHandler *sharedHandler;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedHandler = [[self alloc] init];
    });
    return sharedHandler;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _queue = dispatch_queue_create("com.axs.yincamera.gesture", NULL);
        _up = [[AxsYinCameraKeyState alloc] init];
        _down = [[AxsYinCameraKeyState alloc] init];
    }
    return self;
}

#pragma mark - Trigger configuration

- (NSString *)axs_yincamera_videoTrigger {
    AxsYinCameraConfig *config = [AxsYinCameraConfig axs_yincamera_shared];
    NSString *trigger = [config axs_yincamera_stringForKey:@"videoTrigger" defaultValue:nil];
    if ([trigger isEqualToString:@"none"] ||
        [trigger isEqualToString:@"long-up"] ||
        [trigger isEqualToString:@"long-down"] ||
        [trigger isEqualToString:@"double-up"] ||
        [trigger isEqualToString:@"double-down"]) {
        return trigger;
    }
    if (trigger.length == 0) {
        NSString *legacyKey = [config axs_yincamera_stringForKey:@"longVideoKey" defaultValue:nil];
        if ([legacyKey isEqualToString:@"up"]) {
            return @"long-up";
        }
        if ([legacyKey isEqualToString:@"down"]) {
            return @"long-down";
        }
    }
    return @"long-down";
}

- (NSString *)axs_yincamera_cameraSwitchTrigger {
    AxsYinCameraConfig *config = [AxsYinCameraConfig axs_yincamera_shared];
    NSString *trigger = [config axs_yincamera_stringForKey:@"cameraSwitchTrigger" defaultValue:nil];
    if ([trigger isEqualToString:@"none"] ||
        [trigger isEqualToString:@"long-up"] ||
        [trigger isEqualToString:@"long-down"] ||
        [trigger isEqualToString:@"double-up"] ||
        [trigger isEqualToString:@"double-down"]) {
        return trigger;
    }
    if (trigger.length == 0) {
        NSString *legacyKey = [config axs_yincamera_stringForKey:@"doubleCameraKey" defaultValue:nil];
        if ([legacyKey isEqualToString:@"up"]) {
            return @"double-up";
        }
        if ([legacyKey isEqualToString:@"down"]) {
            return @"double-down";
        }
    }
    return @"double-up";
}

- (NSString *)axs_yincamera_photoTrigger {
    AxsYinCameraConfig *config = [AxsYinCameraConfig axs_yincamera_shared];
    NSString *trigger = [config axs_yincamera_stringForKey:@"photoTrigger" defaultValue:nil];
    if (![trigger isEqualToString:@"none"] &&
        ![trigger isEqualToString:@"long-up"] &&
        ![trigger isEqualToString:@"long-down"] &&
        ![trigger isEqualToString:@"double-up"] &&
        ![trigger isEqualToString:@"double-down"]) {
        trigger = @"long-up";
    }
    return trigger;
}

- (double)axs_yincamera_longPressDuration {
    return [[AxsYinCameraConfig axs_yincamera_shared]
        axs_yincamera_doubleForKey:@"longPressDuration" defaultValue:0.5];
}

- (double)axs_yincamera_effectiveLongThresholdWithDoubleActive:(BOOL)doubleActive {
    double duration = [self axs_yincamera_longPressDuration];
    if (doubleActive && duration < 0.73) {
        return 0.73;
    }
    return duration;
}

#pragma mark - Firing actions

- (void)axs_yincamera_fireSwitchCamera {
    if (![[AxsYinCameraConfig axs_yincamera_shared] axs_yincamera_isEnabled]) {
        return;
    }
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.axs.yincamera.ensure-hook"),
                                         NULL, NULL, true);
    [[AxsYinCameraRecorder axs_yincamera_sharedRecorder] axs_yincamera_switchCamera];
}

- (void)axs_yincamera_fireVideoToggle {
    if (![[AxsYinCameraConfig axs_yincamera_shared] axs_yincamera_isEnabled]) {
        return;
    }
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.axs.yincamera.ensure-hook"),
                                         NULL, NULL, true);
    [[AxsYinCameraRecorder axs_yincamera_sharedRecorder] axs_yincamera_toggleVideo];
}

- (void)axs_yincamera_firePhoto {
    if (![[AxsYinCameraConfig axs_yincamera_shared] axs_yincamera_isEnabled]) {
        return;
    }
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.axs.yincamera.ensure-hook"),
                                         NULL, NULL, true);
    [[AxsYinCameraRecorder axs_yincamera_sharedRecorder] axs_yincamera_capturePhoto];
}

- (void)axs_yincamera_fireGesture:(NSString *)gesture keyName:(NSString *)keyName {
    NSString *trigger = [NSString stringWithFormat:@"%@-%@", gesture, keyName];
    if ([[self axs_yincamera_videoTrigger] isEqualToString:@"none"] ||
        [[self axs_yincamera_cameraSwitchTrigger] isEqualToString:@"none"] ||
        [[self axs_yincamera_photoTrigger] isEqualToString:@"none"]) {
    }
    if ([[self axs_yincamera_cameraSwitchTrigger] isEqualToString:trigger]) {
        [self axs_yincamera_fireSwitchCamera];
    }
    if ([[self axs_yincamera_videoTrigger] isEqualToString:trigger]) {
        [self axs_yincamera_fireVideoToggle];
    }
    if ([[self axs_yincamera_photoTrigger] isEqualToString:trigger]) {
        [self axs_yincamera_firePhoto];
    }
}

#pragma mark - Volume button state

- (void)axs_yincamera_pressVolumeUpWithActions:(id)actions {
    [self axs_yincamera_handlePressUp:YES actions:actions];
}

- (void)axs_yincamera_pressVolumeDownWithActions:(id)actions {
    [self axs_yincamera_handlePressUp:NO actions:actions];
}

- (BOOL)axs_yincamera_actionsProvidesIsDown:(id)actions up:(BOOL)up {
    if (!actions) {
        return NO;
    }
    const char *ivarName = up ? "_volumeIncreaseIsDown" : "_volumeDecreaseIsDown";
    Class cls = object_getClass(actions);
    while (cls) {
        if (class_getInstanceVariable(cls, ivarName)) {
            return YES;
        }
        cls = class_getSuperclass(cls);
    }
    return NO;
}

- (void)axs_yincamera_rememberActions:(id)actions up:(BOOL)up {
    if (!actions) {
        return;
    }
    BOOL providesIsDown = [self axs_yincamera_actionsProvidesIsDown:actions up:up];
    if (up) {
        if (providesIsDown || !self.upActions) {
            self.upActions = actions;
        }
    } else {
        if (providesIsDown || !self.downActions) {
            self.downActions = actions;
        }
    }
}

- (BOOL)axs_yincamera_isKeyStillDownOriginal:(BOOL)up {
    id actions = up ? self.upActions : self.downActions;
    if (!actions) {
        return YES;
    }
    const char *ivarName = up ? "_volumeIncreaseIsDown" : "_volumeDecreaseIsDown";
    Class cls = object_getClass(actions);
    while (cls) {
        Ivar ivar = class_getInstanceVariable(cls, ivarName);
        if (ivar) {
            return *(BOOL *)((uint8_t *)(__bridge void *)actions + ivar_getOffset(ivar)) != NO;
        }
        cls = class_getSuperclass(cls);
    }
    NSString *key = up ? @"volumeIncreaseIsDown" : @"volumeDecreaseIsDown";
    @try {
        id value = [actions valueForKey:key];
        if ([value isKindOfClass:[NSNumber class]]) {
            return [value boolValue];
        }
    } @catch (NSException *exception) {
    }
    return YES;
}

- (BOOL)axs_yincamera_isKeyStillDown:(BOOL)up {
    BOOL original = [self axs_yincamera_isKeyStillDownOriginal:up];
    if (original) {
        return YES;
    }
    @try {
        if (!self.pressUpTrackingAvailable) {
            return NO;
        }
        double trackedAt = up ? self.upTrackedDownAt : self.downTrackedDownAt;
        AxsYinCameraKeyState *state = up ? self.up : self.down;
        BOOL tracked = trackedAt > 0 && state.lastPress > 0 &&
                       trackedAt >= state.lastPress - 0.05;
        return tracked;
    } @catch (NSException *exception) {
        return NO;
    }
}

- (void)axs_yincamera_releaseVolumeUp {
    dispatch_async(self.queue, ^{
        self.upTrackedDownAt = 0;
    });
}

- (void)axs_yincamera_releaseVolumeDown {
    dispatch_async(self.queue, ^{
        self.downTrackedDownAt = 0;
    });
}

#pragma mark - Press handling

- (void)axs_yincamera_handlePressUp:(BOOL)up actions:(id)actions {
    dispatch_async(self.queue, ^{
        [self axs_yincamera_rememberActions:actions up:up];
        AxsYinCameraKeyState *state = up ? self.up : self.down;
        double now = AxsYinCameraNow();
        if (now - state.lastDownEvent < 0.15) {
            return;
        }
        if (state.lastLongFire > 0 && now - state.lastLongFire < 0.25) {
            return;
        }
        state.lastDownEvent = now;
        if (up) { self.upTrackedDownAt = now; } else { self.downTrackedDownAt = now; }

        NSString *keyName = up ? @"up" : @"down";
        NSString *doubleTrigger = [@"double-" stringByAppendingString:keyName];
        NSString *longTrigger = [@"long-" stringByAppendingString:keyName];
        NSString *videoTrigger = [self axs_yincamera_videoTrigger];
        NSString *switchTrigger = [self axs_yincamera_cameraSwitchTrigger];
        NSString *photoTrigger = [self axs_yincamera_photoTrigger];
        BOOL doubleActive = [videoTrigger isEqualToString:doubleTrigger] ||
                            [switchTrigger isEqualToString:doubleTrigger] ||
                            [photoTrigger isEqualToString:doubleTrigger];
        BOOL longActive = [videoTrigger isEqualToString:longTrigger] ||
                          [switchTrigger isEqualToString:longTrigger] ||
                          [photoTrigger isEqualToString:longTrigger];

        if (doubleActive) {
            double interval = now - state.lastPress;
            if (state.lastPress > 0 && interval >= 0.055 && interval <= 0.65) {
                [state resetSequence];
                [self axs_yincamera_fireGesture:@"double" keyName:keyName];
                return;
            }
            if (interval < 0.055) {
                return;
            }
        }

        [state cancelLong];
        state.lastPress = now;
        if (longActive) {
            double threshold = [self axs_yincamera_effectiveLongThresholdWithDoubleActive:doubleActive];
            __weak typeof(self) weakSelf = self;
            dispatch_block_t longBlock = dispatch_block_create(0, ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf || state.lastPress == 0) {
                    return;
                }
                BOOL stillDown = [strongSelf axs_yincamera_isKeyStillDown:up];
                state.lastPress = 0;
                if (stillDown) {
                    state.lastLongFire = AxsYinCameraNow();
                    [strongSelf axs_yincamera_fireGesture:@"long" keyName:keyName];
                }
                [state cancelLong];
            });
            state.longBlock = longBlock;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                         (int64_t)(threshold * 1000000000.0)),
                           self.queue, longBlock);
        }
    });
}

@end
