#import "AxsYinCameraConfig.h"
#import <CoreFoundation/CoreFoundation.h>

@interface AxsYinCameraConfig ()
@property (copy) NSDictionary *snapshot;
@property (nonatomic, strong) dispatch_queue_t reloadQueue;
- (void)axs_yincamera_reload;
@end

static void AxsYinCameraConfigPreferencesChanged(CFNotificationCenterRef center,
                                                  void *observer,
                                                  CFStringRef name,
                                                  const void *object,
                                                  CFDictionaryRef userInfo) {
    AxsYinCameraConfig *config = (__bridge AxsYinCameraConfig *)observer;
    dispatch_async(config.reloadQueue, ^{
        [config axs_yincamera_reload];
    });
}

@implementation AxsYinCameraConfig

+ (instancetype)axs_yincamera_shared {
    static AxsYinCameraConfig *sharedConfig;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedConfig = [[self alloc] init];
    });
    return sharedConfig;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _reloadQueue = dispatch_queue_create("com.axs.yincamera.preferences", NULL);
        [self axs_yincamera_reload];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        (__bridge const void *)self,
                                        AxsYinCameraConfigPreferencesChanged,
                                        CFSTR("com.axs.yincamera.preferences-changed"),
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        dispatch_async(_reloadQueue, ^{
            [self axs_yincamera_reload];
        });
    }
    return self;
}

- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            (__bridge const void *)self);
}

- (void)axs_yincamera_reload {
    self.snapshot = AxsYinCameraLoadPreferences();
}

- (id)axs_yincamera_valueForKey:(NSString *)key defaultValue:(id)defaultValue {
    id value = self.snapshot[key];
    return value ?: defaultValue;
}

- (NSInteger)axs_yincamera_integerForKey:(NSString *)key defaultValue:(NSInteger)defaultValue {
    id value = [self axs_yincamera_valueForKey:key defaultValue:nil];
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value integerValue];
    }
    return defaultValue;
}

- (BOOL)axs_yincamera_boolForKey:(NSString *)key defaultValue:(BOOL)defaultValue {
    id value = [self axs_yincamera_valueForKey:key defaultValue:nil];
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value boolValue];
    }
    return defaultValue;
}

- (double)axs_yincamera_doubleForKey:(NSString *)key defaultValue:(double)defaultValue {
    id value = [self axs_yincamera_valueForKey:key defaultValue:nil];
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value doubleValue];
    }
    if ([value isKindOfClass:[NSString class]]) {
        NSString *trimmed = [value stringByTrimmingCharactersInSet:
                             [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (trimmed.length > 0) {
            double number = [trimmed doubleValue];
            if (number > 0) {
                return number;
            }
        }
    }
    return defaultValue;
}

- (NSString *)axs_yincamera_stringForKey:(NSString *)key defaultValue:(NSString *)defaultValue {
    id value = [self axs_yincamera_valueForKey:key defaultValue:nil];
    if ([value isKindOfClass:[NSString class]] && [value length] > 0) {
        return value;
    }
    return defaultValue;
}

- (BOOL)axs_yincamera_isEnabled {
    id value = [self axs_yincamera_valueForKey:@"enabled" defaultValue:@NO];
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value boolValue];
    }
    return NO;
}

@end
