#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <dispatch/dispatch.h>
#import <objc/runtime.h>
#include <stdlib.h>
#include <sys/stat.h>

#import "AxsYinCameraConfig.h"
#import "AxsYinCameraController.h"
#import "AxsYinCameraDaemonHook.h"
#import "AxsYinCameraGestureHandler.h"
#import "AxsYinCameraIndicatorHook.h"
#import "AxsYinCameraRecorder.h"
#import "AxsYinCameraCompat.h"

#pragma mark - Process identification

static NSString *AxsYinCameraProcessName(void) {
    const char *progname = getprogname();
    if (!progname || progname[0] == '\0') {
        NSString *processName = [NSProcessInfo processInfo].processName;
        return processName.length > 0 ? processName : @"unknown";
    }
    return [NSString stringWithUTF8String:progname];
}

static BOOL AxsYinCameraIsDaemonProcess(NSString *processName) {
    return [processName isEqualToString:@"mediaserverd"] ||
           [processName isEqualToString:@"cameracaptured"];
}

static BOOL AxsYinCameraIsSpringBoardProcess(void) {
    NSString *processName = AxsYinCameraProcessName();
    if ([processName isEqualToString:@"SpringBoard"] ||
        [processName isEqualToString:@"com.apple.springboard"]) {
        return YES;
    }
    if (AxsYinCameraIsDaemonProcess(processName)) {
        return NO;
    }
    return NSClassFromString(@"SpringBoard") != nil;
}

#pragma mark - Preferences

static NSDictionary *AxsYinCameraCurrentPreferences(void) {
    NSString *path = @"/var/mobile/Library/Preferences/com.axs.yincamera.plist";
    NSDictionary *preferences = nil;
    if (path.length > 0) {
        preferences = [NSDictionary dictionaryWithContentsOfFile:path];
    }
    if (![preferences isKindOfClass:[NSDictionary class]]) {
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:@"com.axs.yincamera"];
        [defaults synchronize];
        preferences = [defaults persistentDomainForName:@"com.axs.yincamera"] ?: @{};
    }
    return preferences;
}

static BOOL AxsYinCameraWritePreferenceValue(NSString *key, id value, NSError **error) {
    NSString *path = @"/var/mobile/Library/Preferences/com.axs.yincamera.plist";
    if (key.length == 0 || path.length == 0) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:@"com.axs.yincamera"
                                         code:1
                                     userInfo:@{NSLocalizedDescriptionKey:
                                                    @"Invalid preference path or key"}];
        }
        return NO;
    }

    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSMutableDictionary *preferences;
    if (![fileManager fileExistsAtPath:path]) {
        preferences = [AxsYinCameraCurrentPreferences() mutableCopy];
    } else {
        NSData *data = [NSData dataWithContentsOfFile:path options:0 error:error];
        id plist = nil;
        if (data != nil) {
            plist = [NSPropertyListSerialization propertyListWithData:data
                                                                options:NSPropertyListMutableContainers
                                                                 format:NULL
                                                                  error:error];
        }
        if (![plist isKindOfClass:[NSDictionary class]]) {
            if (error != NULL && *error == nil) {
                *error = [NSError errorWithDomain:@"com.axs.yincamera"
                                             code:2
                                         userInfo:@{NSLocalizedDescriptionKey:
                                                        @"Preferences are not a dictionary"}];
            }
            return NO;
        }
        preferences = [plist mutableCopy];
    }

    if (value != nil) {
        preferences[key] = value;
    } else {
        [preferences removeObjectForKey:key];
    }

    NSString *directory = [path stringByDeletingLastPathComponent];
    if (![fileManager createDirectoryAtPath:directory
                withIntermediateDirectories:YES
                                 attributes:nil
                                      error:error]) {
        return NO;
    }

    NSData *data = [NSPropertyListSerialization dataWithPropertyList:preferences
                                                                format:NSPropertyListBinaryFormat_v1_0
                                                               options:0
                                                                 error:error];
    if (data == nil ||
        ![data writeToFile:path options:NSDataWritingAtomic error:error]) {
        return NO;
    }

    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:@"com.axs.yincamera"];
    [defaults setPersistentDomain:preferences forName:@"com.axs.yincamera"];
    [defaults synchronize];

    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.axs.yincamera.preferences-changed"),
                                         NULL, NULL, true);
    return YES;
}

#pragma mark - Volume button hooks

static NSMutableDictionary<NSString *, NSValue *> *AxsYinCameraVolumeOriginals(void) {
    static NSMutableDictionary<NSString *, NSValue *> *originals;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        originals = [NSMutableDictionary dictionary];
    });
    return originals;
}

static void AxsYinCameraVolumeButtonPressed(id self, SEL _cmd, id argument) {
    NSMutableDictionary<NSString *, NSValue *> *originals = AxsYinCameraVolumeOriginals();
    void (*original)(id, SEL, id) = NULL;
    @synchronized (originals) {
        Class cls = object_getClass(self);
        while (cls) {
            NSString *key = [NSString stringWithFormat:@"%@|%@",
                             NSStringFromClass(cls), NSStringFromSelector(_cmd)];
            NSValue *value = originals[key];
            if (value) {
                original = (void (*)(id, SEL, id))[value pointerValue];
                break;
            }
            cls = class_getSuperclass(cls);
        }
    }
    @try {
        if (original) {
            original(self, _cmd, argument);
        }
    } @catch (NSException *exception) {
    }

    @try {
        NSString *selectorName = NSStringFromSelector(_cmd);
        BOOL isUp = [selectorName containsString:@"Increase"] ||
                    [selectorName containsString:@"volumeUp"] ||
                    [selectorName containsString:@"UpButton"];
        AxsYinCameraGestureHandler *handler = [AxsYinCameraGestureHandler axs_yincamera_sharedHandler];
        if (isUp) {
            [handler axs_yincamera_pressVolumeUpWithActions:self];
        } else {
            [handler axs_yincamera_pressVolumeDownWithActions:self];
        }
    } @catch (NSException *exception) {
    }
}

static void AxsYinCameraVolumeButtonReleased(id self, SEL _cmd, id argument) {
    NSMutableDictionary<NSString *, NSValue *> *originals = AxsYinCameraVolumeOriginals();
    void (*original)(id, SEL, id) = NULL;
    @synchronized (originals) {
        Class cls = object_getClass(self);
        while (cls) {
            NSString *key = [NSString stringWithFormat:@"%@|%@",
                             NSStringFromClass(cls), NSStringFromSelector(_cmd)];
            NSValue *value = originals[key];
            if (value) {
                original = (void (*)(id, SEL, id))[value pointerValue];
                break;
            }
            cls = class_getSuperclass(cls);
        }
    }
    @try {
        if (original) {
            original(self, _cmd, argument);
        }
    } @catch (NSException *exception) {
    }
    @try {
        NSString *selectorName = NSStringFromSelector(_cmd);
        BOOL isUp = [selectorName containsString:@"Increase"] ||
                    [selectorName containsString:@"volumeUp"] ||
                    [selectorName containsString:@"UpButton"];
        AxsYinCameraGestureHandler *handler =
            [AxsYinCameraGestureHandler axs_yincamera_sharedHandler];
        if (isUp) {
            [handler axs_yincamera_releaseVolumeUp];
        } else {
            [handler axs_yincamera_releaseVolumeDown];
        }
    } @catch (NSException *exception) {
    }
}

static void AxsYinCameraVolumeButtonUpFunnel(id self, SEL _cmd, BOOL increase) {
    NSMutableDictionary<NSString *, NSValue *> *originals = AxsYinCameraVolumeOriginals();
    void (*original)(id, SEL, BOOL) = NULL;
    @synchronized (originals) {
        NSString *key = [NSString stringWithFormat:@"%@|%@",
                         NSStringFromClass(object_getClass(self)),
                         NSStringFromSelector(_cmd)];
        NSValue *value = originals[key];
        if (value) {
            original = (void (*)(id, SEL, BOOL))[value pointerValue];
        }
    }
    @try {
        if (original) {
            original(self, _cmd, increase);
        }
    } @catch (NSException *exception) {
    }
    @try {
        AxsYinCameraGestureHandler *handler =
            [AxsYinCameraGestureHandler axs_yincamera_sharedHandler];
        if (increase) {
            [handler axs_yincamera_releaseVolumeUp];
        } else {
            [handler axs_yincamera_releaseVolumeDown];
        }
    } @catch (NSException *exception) {
    }
}

static BOOL AxsYinCameraHookVolumeReleaseSelector(Class cls, SEL selector) {
    @try {
        Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
        if (!method) {
            return NO;
        }
        NSMutableDictionary<NSString *, NSValue *> *originals =
            AxsYinCameraVolumeOriginals();
        NSString *key = [NSString stringWithFormat:@"%@|%@",
                         NSStringFromClass(cls), NSStringFromSelector(selector)];
        @synchronized (originals) {
            if (!originals[key]) {
                IMP previous = method_setImplementation(
                    method, (IMP)AxsYinCameraVolumeButtonReleased);
                originals[key] = [NSValue valueWithPointer:(void *)previous];
            }
        }
        return YES;
    } @catch (NSException *exception) {
        return NO;
    }
}

static void AxsYinCameraHookVolumeSelector(Class cls, SEL selector) {
    if (!cls || !selector) {
        return;
    }
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) {
        return;
    }
    NSString *key = [NSString stringWithFormat:@"%@|%@",
                     NSStringFromClass(cls), NSStringFromSelector(selector)];
    NSMutableDictionary<NSString *, NSValue *> *originals = AxsYinCameraVolumeOriginals();
    if (!originals[key]) {
        originals[key] = [NSValue valueWithPointer:(void *)method_getImplementation(method)];
        method_setImplementation(method, (IMP)AxsYinCameraVolumeButtonPressed);
    } else {
    }
}

static BOOL AxsYinCameraVolumeHooksInstalled;

static void AxsYinCameraInstallVolumeHooks(void) {
    if (AxsYinCameraVolumeHooksInstalled) {
        return;
    }
    if (!AxsYinCameraIsSpringBoardProcess()) {
        return;
    }
    NSDictionary *preferences = AxsYinCameraCurrentPreferences();
    if (![preferences[@"enabled"] boolValue]) {
        return;
    }

    Class actionsClass = NSClassFromString(@"SBVolumeHardwareButtonActions");
    if (actionsClass) {
        AxsYinCameraHookVolumeSelector(actionsClass,
                                       @selector(volumeIncreasePressDownWithModifiers:));
        AxsYinCameraHookVolumeSelector(actionsClass,
                                       @selector(volumeDecreasePressDownWithModifiers:));
        
        
        
        
        @try {
            BOOL funnelRelease = NO;
            SEL funnel = @selector(_handleVolumeButtonUpForIncrease:);
            Method funnelMethod = class_getInstanceMethod(actionsClass, funnel);
            if (funnelMethod) {
                NSMutableDictionary<NSString *, NSValue *> *originals =
                    AxsYinCameraVolumeOriginals();
                NSString *key = [NSString stringWithFormat:@"%@|%@",
                                 NSStringFromClass(actionsClass),
                                 NSStringFromSelector(funnel)];
                @synchronized (originals) {
                    if (!originals[key]) {
                        IMP previous = method_setImplementation(
                            funnelMethod, (IMP)AxsYinCameraVolumeButtonUpFunnel);
                        originals[key] =
                            [NSValue valueWithPointer:(void *)previous];
                    }
                }
                funnelRelease = YES;
            }
            BOOL upRelease = funnelRelease;
            BOOL downRelease = funnelRelease;
            if (!funnelRelease) {
                upRelease = AxsYinCameraHookVolumeReleaseSelector(
                    actionsClass, @selector(volumeIncreasePressUpWithModifiers:));
                downRelease = AxsYinCameraHookVolumeReleaseSelector(
                    actionsClass, @selector(volumeDecreasePressUpWithModifiers:));
            }
            [AxsYinCameraGestureHandler axs_yincamera_sharedHandler]
                .pressUpTrackingAvailable = upRelease && downRelease;
        } @catch (NSException *exception) {
        }
    }

    for (NSString *className in @[@"SBVolumeControl", @"VolumeControl"]) {
        Class cls = NSClassFromString(className);
        if (!cls) {
            continue;
        }
        for (NSString *selectorName in @[@"increaseVolumePressed", @"decreaseVolumePressed"]) {
            SEL selector = NSSelectorFromString(selectorName);
            if (class_getInstanceMethod(cls, selector)) {
                AxsYinCameraHookVolumeSelector(cls, selector);
            }
        }
    }

    Class springBoardClass = NSClassFromString(@"SpringBoard");
    if (springBoardClass) {
        NSDictionary<NSString *, NSNumber *> *selectors = @{
            @"handleVolumeDown:": @1,
            @"handleVolumeUp:": @0,
            @"volumeDownButtonDown:": @1,
            @"volumeDownButtonPressed:": @1,
            @"volumeUpButtonDown:": @0,
            @"volumeUpButtonPressed:": @0,
        };
        [selectors enumerateKeysAndObjectsUsingBlock:
         ^(NSString *selectorName, NSNumber *value, BOOL *stop) {
            SEL selector = NSSelectorFromString(selectorName);
            if (class_getInstanceMethod(springBoardClass, selector)) {
                AxsYinCameraHookVolumeSelector(springBoardClass, selector);
            }
        }];
    }

    AxsYinCameraVolumeHooksInstalled = YES;
}

static void AxsYinCameraPreferencesChanged(CFNotificationCenterRef center,
                                           void *observer,
                                           CFStringRef name,
                                           const void *object,
                                           CFDictionaryRef userInfo) {
    if ([(__bridge NSString *)name isEqualToString:@"com.axs.yincamera.preferences-changed"] &&
        AxsYinCameraIsSpringBoardProcess() &&
        !AxsYinCameraVolumeHooksInstalled) {
        @try {
            AxsYinCameraInstallVolumeHooks();
        } @catch (NSException *exception) {
        }
    }
}

#pragma mark - prefs: deep link hook

static void (*AxsYinCameraOriginalApplicationOpenURL)(id self, SEL _cmd, id url);

static void AxsYinCameraApplicationOpenURL(id self, SEL _cmd, id urlObject) {
    NSURL *url = nil;
    if ([urlObject isKindOfClass:[NSURL class]]) {
        url = urlObject;
    } else if ([urlObject isKindOfClass:[NSString class]]) {
        url = [NSURL URLWithString:urlObject];
    }

    if (url) {
        NSString *scheme = url.scheme.lowercaseString;
        if ([scheme isEqualToString:@"prefs"] || [scheme isEqualToString:@"app-prefs"]) {
            NSString *absoluteString = url.absoluteString.lowercaseString;
            if ([absoluteString rangeOfString:@"root=camera_toggle"].location != NSNotFound) {
                
                
                BOOL enabled = [AxsYinCameraCurrentPreferences()[@"enabled"] boolValue];
                NSError *error = nil;
                (void)AxsYinCameraWritePreferenceValue(@"enabled",
                                                 [NSNumber numberWithBool:!enabled],
                                                 &error);
                return;
            }
            BOOL isPhoto = [absoluteString rangeOfString:@"root=camera_photo"].location != NSNotFound;
            BOOL isVideo = [absoluteString rangeOfString:@"root=camera_video"].location != NSNotFound;
            BOOL isSwitch = [absoluteString rangeOfString:@"root=camera_switch"].location != NSNotFound;
            if (isPhoto || isVideo || isSwitch) {
                if (![[AxsYinCameraConfig axs_yincamera_shared] axs_yincamera_isEnabled]) {
                    return;
                }
                AxsYinCameraRecorder *recorder =
                    [AxsYinCameraRecorder axs_yincamera_sharedRecorder];
                if (isPhoto) {
                    [recorder axs_yincamera_capturePhoto];
                } else if (isVideo) {
                    [recorder axs_yincamera_toggleVideo];
                } else {
                    [recorder axs_yincamera_switchCamera];
                }
                return;
            }
        }
    }

    if (AxsYinCameraOriginalApplicationOpenURL) {
        AxsYinCameraOriginalApplicationOpenURL(self, _cmd, urlObject);
    }
}

#pragma mark - Controller install

extern "C" __attribute__((visibility("hidden"))) void AxsYinCameraInstallOnce(void) {
    @autoreleasepool {
        BOOL isSpringBoard = AxsYinCameraIsSpringBoardProcess();
        BOOL isDaemon = AxsYinCameraIsDaemonProcess(AxsYinCameraProcessName());

        
        
        @try {
            (void)[AxsYinCameraConfig axs_yincamera_shared];
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            NULL,
                                            AxsYinCameraPreferencesChanged,
                                            CFSTR("com.axs.yincamera.preferences-changed"),
                                            NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
        } @catch (NSException *exception) {
        }

        if (isSpringBoard) {
            @try {
                NSString *statePath = @"/var/mobile/Library/YinCamera.state.plist";
                BOOL stateExists = [[NSFileManager defaultManager] fileExistsAtPath:statePath];
                if (!stateExists) {
                    NSDictionary *state = @{@"video": @NO, @"videoOwner": @0};
                    [state writeToFile:statePath atomically:YES];
                    chmod(statePath.fileSystemRepresentation, 0666);
                }
            } @catch (NSException *exception) {
            }

            @try {
                AxsYinCameraInstallVolumeHooks();
            } @catch (NSException *exception) {
            }
            
            
            
            
            AxsYinCameraCompatInstallClientProbe();
            @try {
                [[AxsYinCameraIndicatorHook axs_yincamera_shared] axs_yincamera_install];
            } @catch (NSException *exception) {
            }

            @try {
                if (!AxsYinCameraOriginalApplicationOpenURL) {
                    Class springBoardClass = NSClassFromString(@"SpringBoard");
                    Method method = springBoardClass
                        ? class_getInstanceMethod(springBoardClass, @selector(applicationOpenURL:))
                        : NULL;
                    if (method) {
                        AxsYinCameraOriginalApplicationOpenURL =
                            (void (*)(id, SEL, id))method_getImplementation(method);
                        method_setImplementation(method, (IMP)AxsYinCameraApplicationOpenURL);
                    }
                }
            } @catch (NSException *exception) {
            }
        } else if (isDaemon) {
            @try {
                [[AxsYinCameraDaemonHook axs_yincamera_shared] axs_yincamera_install];
            } @catch (NSException *exception) {
            }
        }
    }
}

#pragma mark - Constructor

__attribute__((constructor))
static void AxsYinCameraConstructor(void) {
    @autoreleasepool {
        int64_t delay = AxsYinCameraIsSpringBoardProcess() ? 8000000000LL : 1000000000LL;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay),
                       dispatch_get_global_queue(QOS_CLASS_UTILITY, 0),
                       ^{
                           [AxsYinCameraController axs_yincamera_install];
                       });
    }
}
