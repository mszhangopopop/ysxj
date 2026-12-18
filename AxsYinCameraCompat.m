#import "AxsYinCameraCompat.h"

#include <sys/stat.h>
#include <unistd.h>

static BOOL AxsYinCameraCompatDaemonGateActiveFlag;

// 17 上类名变了
Class AxsYinCameraCompatFallbackClientClass(void) {
    @try {
        
        
        return objc_getClass("FigCaptureClientApplicationStateMonitorClient");
    } @catch (NSException *exception) {
        return nil;
    }
}

void AxsYinCameraCompatSetDaemonGateActive(BOOL active) {
    AxsYinCameraCompatDaemonGateActiveFlag = active;
}

BOOL AxsYinCameraCompatDaemonGateActive(void) {
    return AxsYinCameraCompatDaemonGateActiveFlag;
}

BOOL AxsYinCameraCompatShouldAllow(BOOL enabled, BOOL isSpringBoard) {
    return enabled && isSpringBoard;
}

BOOL AxsYinCameraCompatStatePrewriteEnabled(void) {
    @try {
        NSOperatingSystemVersion version =
            [NSProcessInfo processInfo].operatingSystemVersion;
        return version.majorVersion >= 17;
    } @catch (NSException *exception) {
        return NO;
    }
}

static NSString *const AxsYinCameraCompatStateFilePath =
    @"/var/mobile/Library/YinCamera.state.plist";

void AxsYinCameraCompatPrewriteState(void) {
    if (!AxsYinCameraCompatStatePrewriteEnabled()) {
        return;
    }
    @try {
        NSMutableDictionary *state =
            [[NSDictionary dictionaryWithContentsOfFile:AxsYinCameraCompatStateFilePath]
                mutableCopy];
        if (!state) {
            state = [NSMutableDictionary dictionary];
        }
        state[@"video"] = @YES;
        state[@"videoOwner"] = @(getpid());
        [state writeToFile:AxsYinCameraCompatStateFilePath atomically:YES];
        chmod(AxsYinCameraCompatStateFilePath.fileSystemRepresentation, 0666);
    } @catch (NSException *exception) {
    }
}

void AxsYinCameraCompatClearPrewrittenState(void) {
    if (!AxsYinCameraCompatStatePrewriteEnabled()) {
        return;
    }
    @try {
        NSMutableDictionary *state =
            [[NSDictionary dictionaryWithContentsOfFile:AxsYinCameraCompatStateFilePath]
                mutableCopy];
        if (state && [state[@"videoOwner"] intValue] == getpid()) {
            state[@"video"] = @NO;
            state[@"videoOwner"] = @0;
            [state writeToFile:AxsYinCameraCompatStateFilePath atomically:YES];
            chmod(AxsYinCameraCompatStateFilePath.fileSystemRepresentation, 0666);
        }
    } @catch (NSException *exception) {
    }
}

#import <objc/message.h>

static BOOL (*AxsYinCameraCompatProbeOriginal)(id self, SEL _cmd);
static BOOL AxsYinCameraCompatProbeGetter(id self, SEL _cmd) {
    BOOL original = AxsYinCameraCompatProbeOriginal
        ? AxsYinCameraCompatProbeOriginal(self, _cmd) : NO;
    @try {
    } @catch (NSException *exception) {
    }
    return original;
}

void AxsYinCameraCompatInstallClientProbe(void) {
    @try {
        NSBundle *bundle = [NSBundle bundleWithPath:
            @"/System/Library/PrivateFrameworks/CMCapture.framework"];
        NSError *error = nil;
        if (bundle) { [bundle loadAndReturnError:&error]; }
        Class oldClass = objc_getClass("FigCaptureClientSessionMonitorClient");
        Class newClass = objc_getClass("FigCaptureClientApplicationStateMonitorClient");
        Class target = newClass ?: oldClass;
        if (!target) {
            return;
        }
        Method method = class_getInstanceMethod(target, @selector(hasBackgroundCameraAccess));
        if (!method || AxsYinCameraCompatProbeOriginal) {
            return;
        }
        AxsYinCameraCompatProbeOriginal =
            (BOOL (*)(id, SEL))method_setImplementation(
                method, (IMP)AxsYinCameraCompatProbeGetter);
    } @catch (NSException *exception) {
    }
}
