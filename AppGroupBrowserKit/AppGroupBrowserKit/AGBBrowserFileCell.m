//
//  BrowserFileCell.m
//  AppGroupBrowserKit
//

#import "AGBBrowserFileCell.h"

@interface AGBBrowserFileCell () {

    UIView * itemRectView;

    UIImageView * fileTypeIcon;
    UILabel * itemName;
    UILabel * itemDate;
    UILabel * itemSize;

    UIImageView * rightIcon;

    BOOL _customSelected;
    BOOL _folderType;
}

@end

@implementation AGBBrowserFileCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        [self _setupViews];
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super initWithCoder:coder];
    if (self) {
        [self _setupViews];
    }
    return self;
}

- (void)awakeFromNib {
    [super awakeFromNib];
    [self _setupViews];
}

- (NSBundle *)agbk_bundle {
    return [NSBundle bundleForClass:[AGBBrowserFileCell class]];
}

- (UIImage *)agbk_imageNamed:(NSString *)name {
    return [UIImage imageNamed:name inBundle:[self agbk_bundle] compatibleWithTraitCollection:nil];
}

# pragma mark - privacy

- (void)_setupViews {

    if (itemRectView) {
        return;
    }

    self.selectionStyle = UITableViewCellSelectionStyleNone;
    self.backgroundColor = [UIColor clearColor];
    self.tintColor = [UIColor clearColor];
    self.contentView.backgroundColor = [UIColor clearColor];

    itemRectView = [[UIView alloc] init];
    itemRectView.translatesAutoresizingMaskIntoConstraints = NO;
    itemRectView.backgroundColor = [UIColor clearColor];
    itemRectView.layer.borderWidth = 0.5;
    itemRectView.layer.borderColor = [UIColor orangeColor].CGColor;
    itemRectView.layer.cornerRadius = 5;
    [self.contentView addSubview:itemRectView];

    fileTypeIcon = [[UIImageView alloc] init];
    fileTypeIcon.translatesAutoresizingMaskIntoConstraints = NO;
    fileTypeIcon.contentMode = UIViewContentModeScaleAspectFit;
    fileTypeIcon.clipsToBounds = YES;
    fileTypeIcon.image = [self agbk_imageNamed:@"more_data_file"];
    [itemRectView addSubview:fileTypeIcon];

    itemName = [[UILabel alloc] init];
    itemName.translatesAutoresizingMaskIntoConstraints = NO;
    itemName.backgroundColor = [UIColor clearColor];
    itemName.font = [UIFont boldSystemFontOfSize:15];
    itemName.textColor = [UIColor orangeColor];
    itemName.lineBreakMode = NSLineBreakByWordWrapping;
    itemName.adjustsFontForContentSizeCategory = YES;
    itemName.minimumScaleFactor = 0.5;
    [itemRectView addSubview:itemName];

    itemDate = [[UILabel alloc] init];
    itemDate.translatesAutoresizingMaskIntoConstraints = NO;
    itemDate.backgroundColor = [UIColor clearColor];
    itemDate.font = [UIFont systemFontOfSize:12];
    itemDate.textColor = [UIColor grayColor];
    itemDate.lineBreakMode = NSLineBreakByTruncatingTail;
    [itemRectView addSubview:itemDate];

    itemSize = [[UILabel alloc] init];
    itemSize.translatesAutoresizingMaskIntoConstraints = NO;
    itemSize.backgroundColor = [UIColor clearColor];
    itemSize.font = [UIFont systemFontOfSize:12];
    itemSize.textColor = [UIColor grayColor];
    itemSize.lineBreakMode = NSLineBreakByTruncatingTail;
    [itemRectView addSubview:itemSize];

    rightIcon = [[UIImageView alloc] init];
    rightIcon.translatesAutoresizingMaskIntoConstraints = NO;
    rightIcon.contentMode = UIViewContentModeCenter;
    rightIcon.clipsToBounds = YES;
    rightIcon.image = [self agbk_imageNamed:@"checker_off_gray"];
    [itemRectView addSubview:rightIcon];

    [NSLayoutConstraint activateConstraints:@[
        [itemRectView.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:5],
        [itemRectView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:5],
        [itemRectView.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-5],
        [itemRectView.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-5],

        [fileTypeIcon.leadingAnchor constraintEqualToAnchor:itemRectView.leadingAnchor constant:6],
        [fileTypeIcon.centerYAnchor constraintEqualToAnchor:itemRectView.centerYAnchor],
        [fileTypeIcon.widthAnchor constraintEqualToConstant:32],
        [fileTypeIcon.heightAnchor constraintEqualToConstant:32],

        [rightIcon.trailingAnchor constraintEqualToAnchor:itemRectView.trailingAnchor constant:-5],
        [rightIcon.centerYAnchor constraintEqualToAnchor:itemRectView.centerYAnchor],
        [rightIcon.widthAnchor constraintEqualToConstant:40],
        [rightIcon.heightAnchor constraintEqualToConstant:40],

        [itemName.topAnchor constraintEqualToAnchor:itemRectView.topAnchor constant:10],
        [itemName.leadingAnchor constraintEqualToAnchor:itemRectView.leadingAnchor constant:40],
        [itemName.trailingAnchor constraintEqualToAnchor:rightIcon.leadingAnchor constant:-3],
        [itemName.heightAnchor constraintEqualToConstant:24],

        [itemDate.topAnchor constraintEqualToAnchor:itemName.bottomAnchor],
        [itemDate.leadingAnchor constraintEqualToAnchor:itemName.leadingAnchor],
        [itemDate.widthAnchor constraintEqualToConstant:131],
        [itemDate.heightAnchor constraintEqualToConstant:16],

        [itemSize.topAnchor constraintEqualToAnchor:itemName.bottomAnchor],
        [itemSize.leadingAnchor constraintEqualToAnchor:itemDate.trailingAnchor],
        [itemSize.trailingAnchor constraintEqualToAnchor:rightIcon.leadingAnchor constant:-3],
        [itemSize.heightAnchor constraintEqualToConstant:16]
    ]];
}

- (void)_setItemFileType:(NSString *)fileName {

    BOOL isTextFile = [AGBBrowserFileCell maybeTextFilename:fileName];
    BOOL isImageFile = [AGBBrowserFileCell maybeImageFilename:fileName];
    
    if (isTextFile) {
        fileTypeIcon.image = [self agbk_imageNamed:@"more_text_file"];
    }
    else if (isImageFile) {
        fileTypeIcon.image = [self agbk_imageNamed:@"more_image_file"];
    }
    else {
        fileTypeIcon.image = [self agbk_imageNamed:@"more_data_file"];
    }
}


# pragma mark - public

+ (BOOL)maybeTextFilename:(NSString *)fName {

    NSString *extl = [[fName pathExtension] lowercaseString];
    if (extl) {
        if ([extl isEqualToString:@"txt"]
            || [extl isEqualToString:@"log"]
            || [extl isEqualToString:@"xml"]
            || [extl isEqualToString:@"plist"]
            || [extl isEqualToString:@"json"]) {

            return YES;
        }
    }
    return NO;
}

+ (BOOL)maybeImageFilename:(NSString *)fName {

    NSString *extl = [[fName pathExtension] lowercaseString];
    if (extl) {
        if ([extl isEqualToString:@"png"]
            || [extl isEqualToString:@"jpg"]
            || [extl isEqualToString:@"jpeg"]
            || [extl isEqualToString:@"bmp"]
            || [extl isEqualToString:@"tif"]
            || [extl isEqualToString:@"tiff"]
            || [extl isEqualToString:@"webp"]
            || [extl isEqualToString:@"gif"]) {

            return YES;
        }
    }
    return NO;
}

- (void)customSetSelected:(BOOL)selected {

    if (_folderType) {
        return;
    }

    _customSelected = selected;

    if (_customSelected) {
        rightIcon.image = [self agbk_imageNamed:@"checker_on_green"];
        itemName.textColor = [UIColor greenColor];
    }
    else {
        rightIcon.image = [self agbk_imageNamed:@"checker_off_gray"];
        itemName.textColor = [UIColor orangeColor];
    }
}

- (void)setItemNameStr:(NSString *)str {

    itemName.text = str;
    [self _setItemFileType:str];
}

- (void)setItemFolderType:(BOOL)flag {

    _folderType = flag;

    if (_folderType) {

        fileTypeIcon.image = [self agbk_imageNamed:@"more_dir_file"];
        rightIcon.image = [self agbk_imageNamed:@"more_expend_right"];

        itemName.textColor = [UIColor lightGrayColor];
        itemRectView.layer.borderColor = [UIColor lightGrayColor].CGColor;
    }
    else {

        itemRectView.layer.borderColor = [UIColor orangeColor].CGColor;
    }
}

- (void)setItemSizeStr:(NSString *)sizeStr {

    itemSize.text = sizeStr;
}

- (void)setItemDateStr:(NSString *)dateStr {

    itemDate.text = dateStr;
}

@end
