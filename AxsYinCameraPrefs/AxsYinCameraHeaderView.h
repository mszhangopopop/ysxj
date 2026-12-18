#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface AxsYinCameraHeaderView : UIView

@property (nonatomic, strong) UIView *cardView;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *versionLabel;
@property (nonatomic, strong) UILabel *sloganLabel;
@property (nonatomic, strong) UILabel *featureLabel;

+ (CGFloat)axs_yincamera_preferredHeight;
- (NSString *)axs_yincamera_versionText;

@end

NS_ASSUME_NONNULL_END
