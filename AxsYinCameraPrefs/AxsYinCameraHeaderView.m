#import "AxsYinCameraHeaderView.h"
#import "AxsYinCameraTheme.h"

@implementation AxsYinCameraHeaderView

+ (CGFloat)axs_yincamera_preferredHeight {
    return 112.0;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = NO;

        _cardView = [[UIView alloc] init];
        _cardView.layer.cornerRadius = 16.0;
        _cardView.layer.masksToBounds = YES;
        _cardView.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traitCollection) {
            if (traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) {
                return [UIColor colorWithRed:0.11 green:0.137 blue:0.18 alpha:1.0];
            }
            return [UIColor colorWithRed:0.933 green:0.953 blue:0.976 alpha:1.0];
        }];
        [self addSubview:_cardView];

        _iconView = [[UIImageView alloc] init];
        _iconView.contentMode = UIViewContentModeScaleAspectFill;
        _iconView.layer.cornerRadius = 13.0;
        _iconView.layer.masksToBounds = YES;
        _iconView.layer.borderWidth = 1.0;
        _iconView.layer.borderColor = [axs_yincamera_themeColor() colorWithAlphaComponent:0.25].CGColor;
        _iconView.image = axs_yincamera_appIcon();
        [_cardView addSubview:_iconView];

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.text = @"隐私相机";
        _nameLabel.font = [UIFont systemFontOfSize:19.0 weight:UIFontWeightBold];
        _nameLabel.textColor = [UIColor labelColor];
        [_cardView addSubview:_nameLabel];

        _versionLabel = [[UILabel alloc] init];
        _versionLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
        _versionLabel.textColor = axs_yincamera_themeColor();
        _versionLabel.textAlignment = NSTextAlignmentCenter;
        _versionLabel.backgroundColor = axs_yincamera_themeTintBackground();
        _versionLabel.layer.cornerRadius = 9.0;
        _versionLabel.layer.masksToBounds = YES;
        _versionLabel.text = [self axs_yincamera_versionText];
        [_cardView addSubview:_versionLabel];

        _sloganLabel = [[UILabel alloc] init];
        _sloganLabel.text = @"后台静默拍照 · 录像 · 4K · 120fps";
        _sloganLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
        _sloganLabel.textColor = [UIColor secondaryLabelColor];
        _sloganLabel.numberOfLines = 1;
        _sloganLabel.adjustsFontSizeToFitWidth = YES;
        _sloganLabel.minimumScaleFactor = 0.8;
        [_cardView addSubview:_sloganLabel];

        _featureLabel = [[UILabel alloc] init];
        _featureLabel.text = @"支持音量键触发 · 手势触发 · 可保存相册 / 文件夹";
        _featureLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightRegular];
        _featureLabel.textColor = [UIColor tertiaryLabelColor];
        _featureLabel.numberOfLines = 1;
        _featureLabel.adjustsFontSizeToFitWidth = YES;
        _featureLabel.minimumScaleFactor = 0.8;
        [_cardView addSubview:_featureLabel];
    }
    return self;
}

- (NSString *)axs_yincamera_versionText {
    NSString *version = [[NSBundle bundleForClass:[self class]]
        objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    if (version.length == 0) {
        version = @"5.2.0";
    }
    return [NSString stringWithFormat:@"V%@", version];
}

- (void)layoutSubviews {
    [super layoutSubviews];

    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat height = CGRectGetHeight(self.bounds);

    CGFloat cardWidth = MAX(width - 32.0, 0.0);
    CGFloat cardHeight = height - 20.0;
    self.cardView.frame = CGRectMake(16.0, 10.0, cardWidth, cardHeight);

    self.iconView.frame = CGRectMake(16.0, (cardHeight - 54.0) * 0.5, 54.0, 54.0);

    CGFloat textWidth = MAX(cardWidth - 84.0 - 14.0, 0.0);

    CGSize nameSize = [self.nameLabel sizeThatFits:CGSizeMake(textWidth, 24.0)];
    CGFloat nameWidth = MIN(nameSize.width, textWidth);
    self.nameLabel.frame = CGRectMake(84.0, 13.0, nameWidth, 24.0);

    CGSize versionSize = [self.versionLabel sizeThatFits:CGSizeMake(120.0, 17.0)];
    self.versionLabel.frame = CGRectMake(CGRectGetMaxX(self.nameLabel.frame) + 8.0, 16.5,
                                         versionSize.width + 14.0, 17.0);

    self.sloganLabel.frame = CGRectMake(84.0, 41.0, textWidth, 16.0);
    self.featureLabel.frame = CGRectMake(84.0, 61.0, textWidth, 16.0);
}

@end
