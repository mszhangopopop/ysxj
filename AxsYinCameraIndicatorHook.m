#import "AxsYinCameraIndicatorHook.h"
#import "AxsYinCameraConfig.h"
#import "AxsYinCameraRecorder.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <dispatch/dispatch.h>
#include <stdlib.h>

static BOOL AxsYinCameraShouldHideIndicator(void) {
    @try {
        AxsYinCameraConfig *config = [AxsYinCameraConfig axs_yincamera_shared];
        if ([config axs_yincamera_boolForKey:@"showPrivacyIndicator" defaultValue:NO]) {
            return NO;
        }
        return [[AxsYinCameraRecorder axs_yincamera_sharedRecorder]
                axs_yincamera_isVideoRecording];
    } @catch (NSException *exception) {
        return NO;
    }
}

static __weak id AxsYinCameraRecordingIndicatorManager;

static void AxsYinCameraHideIndicatorViewController(Ivar ivar, id manager) {
    if (!ivar) {
        return;
    }
    id viewController = object_getIvar(manager, ivar);
    if (viewController) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(
            viewController, @selector(updateIndicatorVisibility:), NO);
    }
}

typedef void (*AxsYinCameraIndicatorVisibleIMP)(id self, SEL _cmd, BOOL visible);
typedef void (*AxsYinCameraIndicatorVisibleAtLocationIMP)(id self, SEL _cmd, BOOL visible, NSUInteger location);
typedef id (*AxsYinCameraSensorActivityIMP)(id self, SEL _cmd);

static AxsYinCameraIndicatorVisibleAtLocationIMP AxsYinCameraOriginalSetIndicatorVisibleAtLocation;
static AxsYinCameraIndicatorVisibleIMP AxsYinCameraOriginalSetIndicatorVisible;
static AxsYinCameraIndicatorVisibleIMP AxsYinCameraOriginalSetIndicatorVisibleAtStatusBarLocation;
static AxsYinCameraIndicatorVisibleIMP AxsYinCameraOriginalUpdateIndicatorVisibility;
static AxsYinCameraIndicatorVisibleIMP AxsYinCameraOriginalUpdateIndicatorVisibilityWithFastFadeAnimation;
static AxsYinCameraIndicatorVisibleIMP AxsYinCameraOriginalUpdateIndicatorVisibilityWithSpringAnimation;
static AxsYinCameraSensorActivityIMP AxsYinCameraOriginalCCUIActiveSensorActivityData;
static AxsYinCameraSensorActivityIMP AxsYinCameraOriginalCCUIMostRecentSensorActivityData;
static AxsYinCameraSensorActivityIMP AxsYinCameraOriginalSBActiveAndRecentSensorActivityAttributions;
static AxsYinCameraSensorActivityIMP AxsYinCameraOriginalSBActiveCameraAndMicrophoneActivityAttributions;
static AxsYinCameraSensorActivityIMP AxsYinCameraOriginalSBActiveSensorActivityAttributions;
static AxsYinCameraSensorActivityIMP AxsYinCameraOriginalSBMostRecentCameraAndMicrophoneSensorActivityAttribution;
static AxsYinCameraSensorActivityIMP AxsYinCameraOriginalSBRecentSensorActivityAttributions;
static AxsYinCameraSensorActivityIMP AxsYinCameraOriginalSBRecentCameraAndMicrophoneActivityAttributions;

#pragma mark - SBRecordingIndicatorManager replacements

static void AxsYinCameraSetIndicatorVisibleAtLocation(id self, SEL _cmd, BOOL visible, NSUInteger location) {
    AxsYinCameraRecordingIndicatorManager = self;
    AxsYinCameraOriginalSetIndicatorVisibleAtLocation(
        self, _cmd, visible & !AxsYinCameraShouldHideIndicator(), location);
}

static void AxsYinCameraSetIndicatorVisible(id self, SEL _cmd, BOOL visible) {
    AxsYinCameraRecordingIndicatorManager = self;
    AxsYinCameraOriginalSetIndicatorVisible(
        self, _cmd, visible & !AxsYinCameraShouldHideIndicator());
}

static void AxsYinCameraSetIndicatorVisibleAtStatusBarLocation(id self, SEL _cmd, BOOL visible) {
    AxsYinCameraRecordingIndicatorManager = self;
    AxsYinCameraOriginalSetIndicatorVisibleAtStatusBarLocation(
        self, _cmd, visible & !AxsYinCameraShouldHideIndicator());
}

#pragma mark - SBRecordingIndicatorViewController replacements

static void AxsYinCameraUpdateIndicatorVisibility(id self, SEL _cmd, BOOL visible) {
    AxsYinCameraOriginalUpdateIndicatorVisibility(
        self, _cmd, visible & !AxsYinCameraShouldHideIndicator());
}

static void AxsYinCameraUpdateIndicatorVisibilityWithFastFadeAnimation(id self, SEL _cmd, BOOL visible) {
    AxsYinCameraOriginalUpdateIndicatorVisibilityWithFastFadeAnimation(
        self, _cmd, visible & !AxsYinCameraShouldHideIndicator());
}

static void AxsYinCameraUpdateIndicatorVisibilityWithSpringAnimation(id self, SEL _cmd, BOOL visible) {
    AxsYinCameraOriginalUpdateIndicatorVisibilityWithSpringAnimation(
        self, _cmd, visible & !AxsYinCameraShouldHideIndicator());
}

#pragma mark - Sensor activity replacements

static id AxsYinCameraCCUIActiveSensorActivityData(id self, SEL _cmd) {
    if (AxsYinCameraShouldHideIndicator()) {
        return [NSSet set];
    }
    return AxsYinCameraOriginalCCUIActiveSensorActivityData(self, _cmd);
}

static id AxsYinCameraCCUIMostRecentSensorActivityData(id self, SEL _cmd) {
    if (AxsYinCameraShouldHideIndicator()) {
        return nil;
    }
    return AxsYinCameraOriginalCCUIMostRecentSensorActivityData(self, _cmd);
}

static id AxsYinCameraSBActiveAndRecentSensorActivityAttributions(id self, SEL _cmd) {
    if (AxsYinCameraShouldHideIndicator()) {
        return [NSSet set];
    }
    return AxsYinCameraOriginalSBActiveAndRecentSensorActivityAttributions(self, _cmd);
}

static id AxsYinCameraSBActiveCameraAndMicrophoneActivityAttributions(id self, SEL _cmd) {
    if (AxsYinCameraShouldHideIndicator()) {
        return [NSSet set];
    }
    return AxsYinCameraOriginalSBActiveCameraAndMicrophoneActivityAttributions(self, _cmd);
}

static id AxsYinCameraSBActiveSensorActivityAttributions(id self, SEL _cmd) {
    if (AxsYinCameraShouldHideIndicator()) {
        return [NSSet set];
    }
    return AxsYinCameraOriginalSBActiveSensorActivityAttributions(self, _cmd);
}

static id AxsYinCameraSBMostRecentCameraAndMicrophoneSensorActivityAttribution(id self, SEL _cmd) {
    if (AxsYinCameraShouldHideIndicator()) {
        return nil;
    }
    return AxsYinCameraOriginalSBMostRecentCameraAndMicrophoneSensorActivityAttribution(self, _cmd);
}

static id AxsYinCameraSBRecentSensorActivityAttributions(id self, SEL _cmd) {
    if (AxsYinCameraShouldHideIndicator()) {
        return [NSSet set];
    }
    return AxsYinCameraOriginalSBRecentSensorActivityAttributions(self, _cmd);
}

static id AxsYinCameraSBRecentCameraAndMicrophoneActivityAttributions(id self, SEL _cmd) {
    if (AxsYinCameraShouldHideIndicator()) {
        return [NSSet set];
    }
    return AxsYinCameraOriginalSBRecentCameraAndMicrophoneActivityAttributions(self, _cmd);
}

#pragma mark - Hook installation

static void AxsYinCameraInstallIndicatorHook(Class cls, SEL selector, IMP replacement,
                                             IMP *original) {
    if (!cls || !selector || !replacement || !original) {
        return;
    }
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) {
        return;
    }
    *original = method_setImplementation(method, replacement);
}

static NSString *AxsYinCameraIndicatorProcessName(void) {
    const char *progname = getprogname();
    if (!progname || progname[0] == '\0') {
        NSString *processName = [NSProcessInfo processInfo].processName;
        return processName.length > 0 ? processName : @"unknown";
    }
    return [NSString stringWithUTF8String:progname];
}

@interface AxsYinCameraIndicatorHook ()
@property (nonatomic, assign) BOOL axs_yincamera_kvoInstalled;
- (void)axs_yincamera_installKVO;
@end

@implementation AxsYinCameraIndicatorHook

+ (instancetype)axs_yincamera_shared {
    static AxsYinCameraIndicatorHook *sharedHook;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedHook = [[self alloc] init];
    });
    return sharedHook;
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change
                       context:(void *)context {
    if (![keyPath isEqualToString:@"axs_yincamera_isVideoRecording"]) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    if ([change[NSKeyValueChangeNewKey] boolValue]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!AxsYinCameraShouldHideIndicator()) {
                return;
            }
            id manager = AxsYinCameraRecordingIndicatorManager;
            if (!manager) {
                return;
            }
            Class managerClass = object_getClass(manager);
            AxsYinCameraHideIndicatorViewController(
                class_getInstanceVariable(managerClass,
                                          "_recordingIndicatorViewController"),
                manager);
            AxsYinCameraHideIndicatorViewController(
                class_getInstanceVariable(
                    managerClass,
                    "_recordingIndicatorViewControllerSystemAperturePortal"),
                manager);
            AxsYinCameraHideIndicatorViewController(
                class_getInstanceVariable(
                    managerClass,
                    "_recordingIndicatorViewControllerUIKitStatusBarPortal"),
                manager);
        });
    }
}

- (void)axs_yincamera_installKVO {
    if (self.axs_yincamera_kvoInstalled) {
        return;
    }
    self.axs_yincamera_kvoInstalled = YES;
    @try {
        [[AxsYinCameraRecorder axs_yincamera_sharedRecorder]
            addObserver:self
             forKeyPath:@"axs_yincamera_isVideoRecording"
                options:NSKeyValueObservingOptionNew
                context:NULL];
    } @catch (NSException *exception) {
    }
}

- (void)axs_yincamera_install {
    NSString *processName = AxsYinCameraIndicatorProcessName();
    BOOL isSpringBoard = [processName isEqualToString:@"SpringBoard"] ||
                         [processName isEqualToString:@"com.apple.springboard"];
    if (!isSpringBoard) {
        if ([processName isEqualToString:@"mediaserverd"] ||
            [processName isEqualToString:@"cameracaptured"]) {
            return;
        }
        if (!NSClassFromString(@"SpringBoard")) {
            return;
        }
    }

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // atLocation 那个参数是整数，不是对象
        Class managerClass = NSClassFromString(@"SBRecordingIndicatorManager");
        AxsYinCameraInstallIndicatorHook(
            managerClass, @selector(_setIndicatorVisible:atLocation:),
            (IMP)AxsYinCameraSetIndicatorVisibleAtLocation,
            (IMP *)&AxsYinCameraOriginalSetIndicatorVisibleAtLocation);
        AxsYinCameraInstallIndicatorHook(
            managerClass, @selector(setIndicatorVisible:),
            (IMP)AxsYinCameraSetIndicatorVisible,
            (IMP *)&AxsYinCameraOriginalSetIndicatorVisible);
        AxsYinCameraInstallIndicatorHook(
            managerClass, @selector(setIndicatorVisibleAtStatusBarLocation:),
            (IMP)AxsYinCameraSetIndicatorVisibleAtStatusBarLocation,
            (IMP *)&AxsYinCameraOriginalSetIndicatorVisibleAtStatusBarLocation);

        Class viewControllerClass = NSClassFromString(@"SBRecordingIndicatorViewController");
        AxsYinCameraInstallIndicatorHook(
            viewControllerClass, @selector(updateIndicatorVisibility:),
            (IMP)AxsYinCameraUpdateIndicatorVisibility,
            (IMP *)&AxsYinCameraOriginalUpdateIndicatorVisibility);
        AxsYinCameraInstallIndicatorHook(
            viewControllerClass, @selector(updateIndicatorVisibilityWithFastFadeAnimation:),
            (IMP)AxsYinCameraUpdateIndicatorVisibilityWithFastFadeAnimation,
            (IMP *)&AxsYinCameraOriginalUpdateIndicatorVisibilityWithFastFadeAnimation);
        AxsYinCameraInstallIndicatorHook(
            viewControllerClass, @selector(_updateIndicatorVisibilityWithSpringAnimation:),
            (IMP)AxsYinCameraUpdateIndicatorVisibilityWithSpringAnimation,
            (IMP *)&AxsYinCameraOriginalUpdateIndicatorVisibilityWithSpringAnimation);

        Class ccuiClass = NSClassFromString(@"CCUISensorActivityDataProvider");
        AxsYinCameraInstallIndicatorHook(
            ccuiClass, @selector(activeSensorActivityData),
            (IMP)AxsYinCameraCCUIActiveSensorActivityData,
            (IMP *)&AxsYinCameraOriginalCCUIActiveSensorActivityData);
        AxsYinCameraInstallIndicatorHook(
            ccuiClass, @selector(mostRecentSensorActivityData),
            (IMP)AxsYinCameraCCUIMostRecentSensorActivityData,
            (IMP *)&AxsYinCameraOriginalCCUIMostRecentSensorActivityData);

        Class sbClass = NSClassFromString(@"SBSensorActivityDataProvider");
        AxsYinCameraInstallIndicatorHook(
            sbClass, @selector(activeAndRecentSensorActivityAttributions),
            (IMP)AxsYinCameraSBActiveAndRecentSensorActivityAttributions,
            (IMP *)&AxsYinCameraOriginalSBActiveAndRecentSensorActivityAttributions);
        AxsYinCameraInstallIndicatorHook(
            sbClass, @selector(activeCameraAndMicrophoneActivityAttributions),
            (IMP)AxsYinCameraSBActiveCameraAndMicrophoneActivityAttributions,
            (IMP *)&AxsYinCameraOriginalSBActiveCameraAndMicrophoneActivityAttributions);
        AxsYinCameraInstallIndicatorHook(
            sbClass, @selector(activeSensorActivityAttributions),
            (IMP)AxsYinCameraSBActiveSensorActivityAttributions,
            (IMP *)&AxsYinCameraOriginalSBActiveSensorActivityAttributions);
        AxsYinCameraInstallIndicatorHook(
            sbClass, @selector(mostRecentCameraAndMicrophoneSensorActivityAttribution),
            (IMP)AxsYinCameraSBMostRecentCameraAndMicrophoneSensorActivityAttribution,
            (IMP *)&AxsYinCameraOriginalSBMostRecentCameraAndMicrophoneSensorActivityAttribution);
        AxsYinCameraInstallIndicatorHook(
            sbClass, @selector(recentSensorActivityAttributions),
            (IMP)AxsYinCameraSBRecentSensorActivityAttributions,
            (IMP *)&AxsYinCameraOriginalSBRecentSensorActivityAttributions);
        AxsYinCameraInstallIndicatorHook(
            sbClass, @selector(_recentCameraAndMicrophoneActivityAttributions),
            (IMP)AxsYinCameraSBRecentCameraAndMicrophoneActivityAttributions,
            (IMP *)&AxsYinCameraOriginalSBRecentCameraAndMicrophoneActivityAttributions);

        [self axs_yincamera_installKVO];
    });
}

@end
