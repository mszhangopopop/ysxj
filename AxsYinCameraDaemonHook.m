#import "AxsYinCameraDaemonHook.h"
#import "AxsYinCameraConfig.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import "AxsYinCameraCompat.h"

static BOOL (*AxsYinCameraOriginalHasBackgroundCameraAccess)(id self, SEL _cmd);

static BOOL AxsYinCameraHasBackgroundCameraAccess(id self, SEL _cmd) {
    
    
    
    
    
    
    
    if (AxsYinCameraCompatDaemonGateActive()) {
        @try {
            static int compatCallCount;
            if (compatCallCount < 3) {
                compatCallCount++;
            }
            NSDictionary *compatPreferences = AxsYinCameraLoadPreferences();
            NSString *compatApplicationID =
                ((id (*)(id, SEL))objc_msgSend)(self, @selector(applicationID));
            BOOL compatEnabled = [compatPreferences[@"enabled"] boolValue];
            BOOL compatIsSpringBoard =
                [compatApplicationID isEqualToString:@"com.apple.springboard"];
            if (AxsYinCameraCompatShouldAllow(compatEnabled, compatIsSpringBoard)) {
                return YES;
            }
        } @catch (NSException *exception) {
        }
        return AxsYinCameraOriginalHasBackgroundCameraAccess(self, _cmd);
    }
    NSDictionary *preferences = AxsYinCameraLoadPreferences();
    NSString *applicationID = ((id (*)(id, SEL))objc_msgSend)(self, @selector(applicationID));
    BOOL enabled = [preferences[@"enabled"] boolValue];
    BOOL isSpringBoard = [applicationID isEqualToString:@"com.apple.springboard"];
    if (enabled && isSpringBoard) {
        NSDictionary *state = [NSDictionary dictionaryWithContentsOfFile:
                               @"/var/mobile/Library/YinCamera.state.plist"];
        BOOL video = [state[@"video"] boolValue];
        if (video) {
            return YES;
        }
        BOOL original = AxsYinCameraOriginalHasBackgroundCameraAccess(self, _cmd);
        return original;
    }
    BOOL original = AxsYinCameraOriginalHasBackgroundCameraAccess(self, _cmd);
    return original;
}

@interface AxsYinCameraDaemonHook ()
@property (nonatomic, assign) BOOL installed;
@end

@implementation AxsYinCameraDaemonHook

+ (instancetype)axs_yincamera_shared {
    static AxsYinCameraDaemonHook *sharedHook;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedHook = [[self alloc] init];
    });
    return sharedHook;
}

- (void)axs_yincamera_install {
    if (self.installed) {
        return;
    }
    NSBundle *bundle = [NSBundle bundleWithPath:
                        @"/System/Library/PrivateFrameworks/CMCapture.framework"];
    if (!bundle) {
        return;
    }
    NSError *error = nil;
    BOOL loaded = [bundle loadAndReturnError:&error];
    if (!loaded) {
        return;
    }
    Class clientClass = objc_getClass("FigCaptureClientSessionMonitorClient");
    BOOL compatRenamedClass = NO;
    if (!clientClass) {
        
        
        
        
        
        
        
        clientClass = AxsYinCameraCompatFallbackClientClass();
        compatRenamedClass = clientClass != nil;
    }
    if (!clientClass) {
        return;
    }
    Method method = class_getInstanceMethod(clientClass, @selector(hasBackgroundCameraAccess));
    if (!method) {
        return;
    }
    AxsYinCameraOriginalHasBackgroundCameraAccess =
        (BOOL (*)(id, SEL))method_setImplementation(method,
                                                    (IMP)AxsYinCameraHasBackgroundCameraAccess);
    AxsYinCameraCompatSetDaemonGateActive(compatRenamedClass);
    self.installed = YES;
}

@end
