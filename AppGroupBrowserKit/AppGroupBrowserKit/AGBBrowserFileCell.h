//
//  BrowserFileCell.h
//  AppGroupBrowserKit
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface AGBBrowserFileCell : UITableViewCell

- (void)customSetSelected:(BOOL)selected;
+ (BOOL)maybeTextFilename:(NSString *)fName;
+ (BOOL)maybeImageFilename:(NSString *)fName;

- (void)setItemNameStr:(NSString *)name;
- (void)setItemFolderType:(BOOL)flag;
- (void)setItemSizeStr:(NSString *)sizeStr;
- (void)setItemDateStr:(NSString *)dateStr;

@end

NS_ASSUME_NONNULL_END
