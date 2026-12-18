#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class AxsYinCameraHeaderView;
@class PSSpecifier;

@interface PSListController : UIViewController {
    NSMutableArray *_specifiers;
}

- (NSMutableArray *)specifiers;
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)plistName target:(id)target;
- (UITableView *)table;
- (void)reloadSpecifiers;
- (void)addSpecifier:(PSSpecifier *)specifier animated:(BOOL)animated;
- (void)insertSpecifier:(PSSpecifier *)specifier afterSpecifier:(PSSpecifier *)afterSpecifier animated:(BOOL)animated;
- (void)removeSpecifier:(PSSpecifier *)specifier animated:(BOOL)animated;
- (PSSpecifier *)specifierAtIndexPath:(NSIndexPath *)indexPath;
- (id)readPreferenceValue:(PSSpecifier *)specifier;
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier;
- (void)tableView:(UITableView *)tableView
    willDisplayCell:(UITableViewCell *)cell
    forRowAtIndexPath:(NSIndexPath *)indexPath;

@end

@interface PSSpecifier : NSObject

+ (instancetype)preferenceSpecifierNamed:(NSString *)name
                                  target:(id)target
                                     set:(SEL)setter
                                     get:(SEL)getter
                                  detail:(Class)detailClass
                                    cell:(NSInteger)cellType
                                    edit:(Class)editClass;

- (void)setButtonAction:(SEL)action;
- (id)propertyForKey:(NSString *)key;
- (NSString *)name;
- (void)setName:(NSString *)name;

@end

@interface AxsYinCameraRootListController : PSListController

@property (nonatomic, strong) AxsYinCameraHeaderView *axs_headerView;
@property (nonatomic, strong) PSSpecifier *axs_filzaSpecifier;

@end
