#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>

NS_ASSUME_NONNULL_BEGIN

@interface AxsYinCameraConfig : NSObject

+ (instancetype)axs_yincamera_shared;

- (nullable id)axs_yincamera_valueForKey:(NSString *)key defaultValue:(nullable id)defaultValue;
- (NSInteger)axs_yincamera_integerForKey:(NSString *)key defaultValue:(NSInteger)defaultValue;
- (BOOL)axs_yincamera_boolForKey:(NSString *)key defaultValue:(BOOL)defaultValue;
- (double)axs_yincamera_doubleForKey:(NSString *)key defaultValue:(double)defaultValue;
- (nullable NSString *)axs_yincamera_stringForKey:(NSString *)key defaultValue:(nullable NSString *)defaultValue;
- (BOOL)axs_yincamera_isEnabled;

@end

static inline NSDictionary *AxsYinCameraLoadPreferences(void) {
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

NS_ASSUME_NONNULL_END
