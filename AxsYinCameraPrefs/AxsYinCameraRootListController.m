#import "AxsYinCameraRootListController.h"
#import "AxsYinCameraHeaderView.h"
#import "AxsYinCameraTheme.h"

static NSString *const AxsYinCameraPreferencesDomain = @"com.axs.yincamera";
static NSString *const AxsYinCameraPreferencesPath =
    @"/var/mobile/Library/Preferences/com.axs.yincamera.plist";
static NSString *const AxsYinCameraPreferencesChangedNotification =
    @"com.axs.yincamera.preferences-changed";

static NSDictionary *AxsYinCameraReadPreferences(void) {
    NSDictionary *preferences = nil;
    if (AxsYinCameraPreferencesPath.length != 0) {
        preferences = [NSDictionary dictionaryWithContentsOfFile:AxsYinCameraPreferencesPath];
    }
    if (![preferences isKindOfClass:[NSDictionary class]]) {
        NSUserDefaults *defaults =
            [[NSUserDefaults alloc] initWithSuiteName:AxsYinCameraPreferencesDomain];
        [defaults synchronize];
        preferences = [defaults persistentDomainForName:AxsYinCameraPreferencesDomain] ?: @{};
    }
    return preferences;
}

static BOOL AxsYinCameraWritePreferenceValue(NSString *key, id value, NSError **error) {
    if (key.length == 0 || AxsYinCameraPreferencesPath.length == 0) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:AxsYinCameraPreferencesDomain
                                         code:1
                                     userInfo:@{NSLocalizedDescriptionKey:
                                                    @"Invalid preference path or key"}];
        }
        return NO;
    }

    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSMutableDictionary *preferences;
    if (![fileManager fileExistsAtPath:AxsYinCameraPreferencesPath]) {
        preferences = [AxsYinCameraReadPreferences() mutableCopy];
    } else {
        NSData *data = [NSData dataWithContentsOfFile:AxsYinCameraPreferencesPath
                                              options:0
                                                error:error];
        id plist = nil;
        if (data != nil) {
            plist = [NSPropertyListSerialization propertyListWithData:data
                                                                options:NSPropertyListMutableContainers
                                                                 format:NULL
                                                                  error:error];
        }
        if (![plist isKindOfClass:[NSDictionary class]]) {
            if (error != NULL && *error == nil) {
                *error = [NSError errorWithDomain:AxsYinCameraPreferencesDomain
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

    NSString *directory = [AxsYinCameraPreferencesPath stringByDeletingLastPathComponent];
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
    BOOL wroteFile = data != nil &&
        [data writeToFile:AxsYinCameraPreferencesPath options:NSDataWritingAtomic error:error];
    if (!wroteFile) {
        return NO;
    }

    NSUserDefaults *defaults =
        [[NSUserDefaults alloc] initWithSuiteName:AxsYinCameraPreferencesDomain];
    [defaults setPersistentDomain:preferences forName:AxsYinCameraPreferencesDomain];
    [defaults synchronize];

    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)AxsYinCameraPreferencesChangedNotification,
                                         NULL, NULL, true);
    return YES;
}

@interface AxsYinCameraRootListController ()

- (void)axs_yincamera_addButton:(NSString *)title action:(SEL)action to:(NSMutableArray *)specifiers;
- (void)axs_yincamera_openURL:(NSURL *)url fallback:(NSURL *)fallbackURL;
- (void)axs_yincamera_openRepository:(PSSpecifier *)specifier;
- (void)axs_yincamera_openTelegram:(PSSpecifier *)specifier;
- (void)axs_yincamera_installHeader;
- (void)axs_yincamera_syncHeaderWidth;
- (NSArray *)axs_yincamera_choicesForKind:(NSString *)kind;
- (NSString *)axs_yincamera_displayNameForKind:(NSString *)kind value:(id)value;
- (void)axs_yincamera_refreshChoiceTitles;
- (void)axs_yincamera_chooseValue:(PSSpecifier *)specifier;
- (void)axs_yincamera_showSystemURLs:(PSSpecifier *)specifier;
- (BOOL)axs_yincamera_saveToPhotosEnabled;
- (void)axs_yincamera_syncFilzaRowAnimated:(BOOL)animated;
- (void)axs_yincamera_applyThemeToCell:(UITableViewCell *)cell specifier:(PSSpecifier *)specifier;
- (NSArray *)axs_yincamera_allSubviewsOfView:(UIView *)view;
- (void)axs_yincamera_showAlertTitle:(NSString *)title message:(NSString *)message;
- (void)axs_yincamera_openFilza:(PSSpecifier *)specifier;
- (void)axs_yincamera_openFilzaURLs:(NSArray *)urls index:(NSUInteger)index;

@end

@implementation AxsYinCameraRootListController

- (NSMutableArray *)specifiers {
    if (_specifiers == nil) {
        _specifiers = [[self loadSpecifiersFromPlistName:@"AxsYinCameraRoot" target:self] mutableCopy];
        [self axs_yincamera_refreshChoiceTitles];

        PSSpecifier *aboutGroup =
            [PSSpecifier preferenceSpecifierNamed:@"关于我们"
                                          target:self
                                             set:NULL
                                             get:NULL
                                          detail:Nil
                                            cell:0 
                                            edit:Nil];
        [_specifiers addObject:aboutGroup];
        [self axs_yincamera_addButton:@"Sileo 越狱源"
                               action:@selector(axs_yincamera_openRepository:)
                                   to:_specifiers];
        [self axs_yincamera_addButton:@"TG分享频道"
                               action:@selector(axs_yincamera_openTelegram:)
                                   to:_specifiers];
    }
    return _specifiers;
}

- (void)axs_yincamera_addButton:(NSString *)title action:(SEL)action to:(NSMutableArray *)specifiers {
    PSSpecifier *specifier =
        [PSSpecifier preferenceSpecifierNamed:title
                                      target:self
                                         set:NULL
                                         get:NULL
                                      detail:Nil
                                        cell:13 
                                        edit:Nil];
    [specifier setButtonAction:action];
    [specifiers addObject:specifier];
}

- (void)axs_yincamera_openURL:(NSURL *)url fallback:(NSURL *)fallbackURL {
    if (url == nil) {
        return;
    }
    [[UIApplication sharedApplication] openURL:url
                                       options:@{}
                             completionHandler:^(BOOL success) {
        if (success) {
            return;
        }
        if (fallbackURL != nil) {
            [self axs_yincamera_openURL:fallbackURL fallback:nil];
        } else {
            [self axs_yincamera_showAlertTitle:@"无法打开链接"
                                       message:@"请确认已安装对应应用。"];
        }
    }];
}

- (void)axs_yincamera_openRepository:(PSSpecifier *)specifier {
    NSString *repository = @"https://iosdumpzzz.github.io/iosdump.repo";
    NSString *encoded = [repository stringByAddingPercentEncodingWithAllowedCharacters:
                                       [NSCharacterSet URLQueryAllowedCharacterSet]]
        ?: repository;
    NSURL *sileoURL = [NSURL URLWithString:[@"sileo://source/" stringByAppendingString:encoded]];
    [self axs_yincamera_openURL:sileoURL fallback:[NSURL URLWithString:repository]];
}

- (void)axs_yincamera_openTelegram:(PSSpecifier *)specifier {
    [self axs_yincamera_openURL:[NSURL URLWithString:@"tg://resolve?domain=iosdumpzzz"]
                       fallback:[NSURL URLWithString:@"https://t.me/iosdumpzzz"]];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"隐私相机";
    self.view.tintColor = axs_yincamera_themeColor();
    self.table.tintColor = axs_yincamera_themeColor();
    [self axs_yincamera_installHeader];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self axs_yincamera_syncFilzaRowAnimated:NO];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self axs_yincamera_syncHeaderWidth];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self axs_yincamera_syncHeaderWidth];
}

- (void)axs_yincamera_installHeader {
    UITableView *table = self.table;
    if (table == nil) {
        return;
    }
    CGFloat width = table.bounds.size.width;
    if (width <= 0.0) {
        width = [UIScreen mainScreen].bounds.size.width;
    }
    AxsYinCameraHeaderView *headerView = [[AxsYinCameraHeaderView alloc]
        initWithFrame:CGRectMake(0.0, 0.0, width,
                                 [AxsYinCameraHeaderView axs_yincamera_preferredHeight])];
    self.axs_headerView = headerView;
    table.tableHeaderView = headerView;
}

- (void)axs_yincamera_syncHeaderWidth {
    UITableView *table = self.table;
    if (table == nil) {
        return;
    }
    if (self.axs_headerView == nil) {
        [self axs_yincamera_installHeader];
        return;
    }
    CGFloat width = CGRectGetWidth(table.bounds);
    if (width <= 0.0) {
        return;
    }
    if (table.tableHeaderView != self.axs_headerView ||
        fabs(self.axs_headerView.bounds.size.width - width) > 0.5) {
        CGRect frame = self.axs_headerView.frame;
        frame.size = CGSizeMake(width, [AxsYinCameraHeaderView axs_yincamera_preferredHeight]);
        self.axs_headerView.frame = frame;
        table.tableHeaderView = self.axs_headerView;
    }
}

- (NSArray *)axs_yincamera_choicesForKind:(NSString *)kind {
    if ([kind isEqualToString:@"camera"]) {
        return @[@[@"后置摄像头", @0],
                 @[@"前置摄像头", @1]];
    }
    if ([kind isEqualToString:@"videoQuality"]) {
        return @[@[@"4K", @3],
                 @[@"1080p", @0],
                 @[@"720p", @1],
                 @[@"480p", @2]];
    }
    if ([kind isEqualToString:@"videoFPS"]) {
        return @[@[@"24 帧", @24],
                 @[@"25 帧", @25],
                 @[@"30 帧", @30],
                 @[@"60 帧", @60],
                 @[@"120 帧", @120]];
    }
    if ([kind isEqualToString:@"hapticStrength"]) {
        return @[@[@"弱", @0],
                 @[@"中", @1],
                 @[@"强", @2]];
    }
    if ([kind isEqualToString:@"videoStartHapticCount"] ||
        [kind isEqualToString:@"videoStopHapticCount"]) {
        return @[@[@"1 次", @1],
                 @[@"2 次", @2],
                 @[@"3 次", @3]];
    }
    if ([kind isEqualToString:@"longPressDuration"]) {
        return @[@[@"0.5 秒", @0.5],
                 @[@"1.0 秒", @1.0],
                 @[@"1.5 秒", @1.5],
                 @[@"2.0 秒", @2.0]];
    }
    if ([kind isEqualToString:@"videoTrigger"] ||
        [kind isEqualToString:@"photoTrigger"] ||
        [kind isEqualToString:@"cameraSwitchTrigger"]) {
        return @[@[@"不启用（仅URL触发）", @"none"],
                 @[@"长按音量+", @"long-up"],
                 @[@"长按音量-", @"long-down"],
                 @[@"双击音量+", @"double-up"],
                 @[@"双击音量-", @"double-down"]];
    }
    return @[];
}

- (NSString *)axs_yincamera_displayNameForKind:(NSString *)kind value:(id)value {
    for (NSArray *choice in [self axs_yincamera_choicesForKind:kind]) {
        id candidate = choice[1];
        BOOL matches;
        if ([candidate isKindOfClass:[NSNumber class]] &&
            [value isKindOfClass:[NSNumber class]]) {
            matches = [candidate doubleValue] == [value doubleValue];
        } else {
            matches = [candidate isEqual:value];
        }
        if (matches) {
            return choice[0];
        }
    }
    return [NSString stringWithFormat:@"%@", value];
}

- (void)axs_yincamera_refreshChoiceTitles {
    NSDictionary *preferences = AxsYinCameraReadPreferences();
    for (PSSpecifier *specifier in _specifiers) {
        NSString *kind = [specifier propertyForKey:@"choiceKind"];
        if (kind.length == 0) {
            continue;
        }
        id value = preferences[[specifier propertyForKey:@"key"]];
        if (value == nil) {
            value = [specifier propertyForKey:@"default"];
        }
        NSString *displayName = [self axs_yincamera_displayNameForKind:kind value:value];

        NSString *label = [specifier propertyForKey:@"label"];
        if (label == nil) {
            label = [specifier name] ?: @"";
        }
        NSRange separator = [label rangeOfString:@"："];
        if (separator.location != NSNotFound) {
            label = [label substringToIndex:separator.location];
        }
        [specifier setName:[NSString stringWithFormat:@"%@：%@", label, displayName]];
    }
}

- (void)axs_yincamera_chooseValue:(PSSpecifier *)specifier {
    NSString *kind = [specifier propertyForKey:@"choiceKind"];
    NSString *key = [specifier propertyForKey:@"key"];
    NSArray *choices = [self axs_yincamera_choicesForKind:kind];
    if (kind.length == 0 || key.length == 0 || choices.count == 0) {
        return;
    }

    NSString *title = [specifier propertyForKey:@"label"];
    if (title.length == 0) {
        title = [specifier name] ?: @"请选择";
    }
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:title
                                            message:nil
                                     preferredStyle:UIAlertControllerStyleActionSheet];
    if (alert.popoverPresentationController != nil) {
        alert.popoverPresentationController.sourceView = self.view;
        alert.popoverPresentationController.sourceRect =
            CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1.0, 1.0);
        alert.popoverPresentationController.permittedArrowDirections = 0;
    }
    for (NSArray *choice in choices) {
        id value = choice[1];
        UIAlertAction *action =
            [UIAlertAction actionWithTitle:choice[0]
                                     style:UIAlertActionStyleDefault
                                   handler:^(UIAlertAction *alertAction) {
            NSError *error = nil;
            if (!AxsYinCameraWritePreferenceValue(key, value, &error)) {
                [self axs_yincamera_showAlertTitle:@"设置未保存"
                                           message:error.localizedDescription
                                               ?: @"请检查配置文件路径和写入权限。"];
            } else {
                [self axs_yincamera_refreshChoiceTitles];
                [self reloadSpecifiers];
            }
        }];
        [alert addAction:action];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"取消"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (key.length == 0) {
        return nil;
    }
    return AxsYinCameraReadPreferences()[key] ?: [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (key.length == 0) {
        return;
    }
    NSError *error = nil;
    if (!AxsYinCameraWritePreferenceValue(key, value, &error)) {
        UIAlertController *alert =
            [UIAlertController alertControllerWithTitle:@"设置未保存"
                                                message:error.localizedDescription
                                                    ?: @"请检查配置文件路径和写入权限。"
                                         preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定"
                                                  style:UIAlertActionStyleDefault
                                                handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        [self reloadSpecifiers];
    } else if ([key isEqualToString:@"saveToPhotos"]) {
        [self axs_yincamera_syncFilzaRowAnimated:YES];
    }
}

- (void)axs_yincamera_showSystemURLs:(PSSpecifier *)specifier {
    NSArray *entries = @[@[@"总开关", @"prefs:root=camera_toggle"],
                         @[@"拍照", @"prefs:root=camera_photo"],
                         @[@"录像", @"prefs:root=camera_video"],
                         @[@"切摄像头", @"prefs:root=camera_switch"]];

    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"系统URL链接"
                                            message:@"点击复制"
                                     preferredStyle:UIAlertControllerStyleActionSheet];
    if (alert.popoverPresentationController != nil) {
        alert.popoverPresentationController.sourceView = self.view;
        alert.popoverPresentationController.sourceRect =
            CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1.0, 1.0);
        alert.popoverPresentationController.permittedArrowDirections = 0;
    }
    for (NSArray *entry in entries) {
        NSString *url = entry[1];
        UIAlertAction *action =
            [UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%@  %@", entry[0], url]
                                     style:UIAlertActionStyleDefault
                                   handler:^(UIAlertAction *alertAction) {
            [UIPasteboard generalPasteboard].string = url;
        }];
        [alert addAction:action];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"取消"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (BOOL)axs_yincamera_saveToPhotosEnabled {
    id value = nil;
    BOOL found = NO;
    for (PSSpecifier *specifier in [self specifiers]) {
        if ([[specifier propertyForKey:@"key"] isEqualToString:@"saveToPhotos"]) {
            value = [self readPreferenceValue:specifier];
            found = YES;
            break;
        }
    }
    if (!found) {
        value = AxsYinCameraReadPreferences()[@"saveToPhotos"];
    }
    return [(value ?: @NO) boolValue];
}

- (void)axs_yincamera_syncFilzaRowAnimated:(BOOL)animated {
    PSSpecifier *filzaSpecifier = nil;
    for (PSSpecifier *specifier in [self specifiers]) {
        if ([[specifier propertyForKey:@"key"] isEqualToString:@"filzaCameraFolder"]) {
            filzaSpecifier = specifier;
            break;
        }
    }
    if (filzaSpecifier == nil) {
        filzaSpecifier = self.axs_filzaSpecifier;
    }
    if (filzaSpecifier == nil) {
        return;
    }
    self.axs_filzaSpecifier = filzaSpecifier;

    BOOL saveToPhotos = [self axs_yincamera_saveToPhotosEnabled];
    BOOL isShown = [[self specifiers] containsObject:filzaSpecifier];
    if (!saveToPhotos && !isShown) {
        PSSpecifier *saveToPhotosSpecifier = nil;
        for (PSSpecifier *specifier in [self specifiers]) {
            if ([[specifier propertyForKey:@"key"] isEqualToString:@"saveToPhotos"]) {
                saveToPhotosSpecifier = specifier;
                break;
            }
        }
        if (saveToPhotosSpecifier != nil) {
            [self insertSpecifier:filzaSpecifier
                   afterSpecifier:saveToPhotosSpecifier
                         animated:animated];
        } else {
            [self addSpecifier:filzaSpecifier animated:animated];
        }
    } else if (saveToPhotos && isShown) {
        [self removeSpecifier:filzaSpecifier animated:animated];
    }
}

- (void)tableView:(UITableView *)tableView
    willDisplayCell:(UITableViewCell *)cell
    forRowAtIndexPath:(NSIndexPath *)indexPath {
    if ([PSListController instancesRespondToSelector:_cmd]) {
        [super tableView:tableView willDisplayCell:cell forRowAtIndexPath:indexPath];
    }
    PSSpecifier *specifier = [self specifierAtIndexPath:indexPath];
    if (specifier != nil) {
        [self axs_yincamera_applyThemeToCell:cell specifier:specifier];
    }
}

- (void)axs_yincamera_applyThemeToCell:(UITableViewCell *)cell specifier:(PSSpecifier *)specifier {
    for (UIView *subview in [self axs_yincamera_allSubviewsOfView:cell]) {
        if ([subview isKindOfClass:[UISwitch class]]) {
            [(UISwitch *)subview setOnTintColor:axs_yincamera_themeColor()];
        }
    }
}

- (NSArray *)axs_yincamera_allSubviewsOfView:(UIView *)view {
    NSMutableArray *subviews = [NSMutableArray array];
    for (UIView *subview in view.subviews) {
        [subviews addObject:subview];
        [subviews addObjectsFromArray:[self axs_yincamera_allSubviewsOfView:subview]];
    }
    return subviews;
}

- (void)axs_yincamera_showAlertTitle:(NSString *)title message:(NSString *)message {
    if (!self.isViewLoaded || self.view.window == nil) {
        return;
    }
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:title
                                            message:message
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好的"
                                              style:UIAlertActionStyleDefault
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)axs_yincamera_openFilza:(PSSpecifier *)specifier {
    NSString *path = [specifier propertyForKey:@"filzaPath"];
    if (path.length == 0) {
        return;
    }
    if ([path isEqualToString:@"/var/mobile/Media/Camera"]) {
        [[NSFileManager defaultManager] createDirectoryAtPath:path
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
    }
    if ([path hasPrefix:@"/"]) {
        path = [path substringFromIndex:1];
    }
    NSString *encodedPath = [path stringByAddingPercentEncodingWithAllowedCharacters:
                                      [NSCharacterSet URLPathAllowedCharacterSet]];
    NSArray *urls = @[[NSString stringWithFormat:@"filza://view/%@", encodedPath],
                      [NSString stringWithFormat:@"filza://%@", encodedPath]];
    [self axs_yincamera_openFilzaURLs:urls index:0];
}

- (void)axs_yincamera_openFilzaURLs:(NSArray *)urls index:(NSUInteger)index {
    if (index >= urls.count) {
        [self axs_yincamera_showAlertTitle:@"无法打开 Filza"
                                   message:@"未检测到 Filza，或该路径无法访问。请确认已安装 Filza 后重试。"];
        return;
    }
    NSURL *url = [NSURL URLWithString:urls[index]];
    if (url == nil) {
        [self axs_yincamera_openFilzaURLs:urls index:index + 1];
        return;
    }
    [[UIApplication sharedApplication] openURL:url
                                       options:@{}
                             completionHandler:^(BOOL success) {
        if (success) {
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self axs_yincamera_openFilzaURLs:urls index:index + 1];
        });
    }];
}

@end
