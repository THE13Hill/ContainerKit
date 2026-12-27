//
//  CKBrowserFileCell.h
//  ContainerKit
//
//  Purpose: row view for the browser, including the extension rules that decide
//  whether a file opens in the text or the image viewer.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface CKBrowserFileCell : UITableViewCell

- (void)customSetSelected:(BOOL)selected;
+ (BOOL)maybeTextFilename:(NSString *)fName;
+ (BOOL)maybeImageFilename:(NSString *)fName;

- (void)setItemNameStr:(NSString *)name;
- (void)setItemFolderType:(BOOL)flag;
- (void)setItemSizeStr:(NSString *)sizeStr;
- (void)setItemDateStr:(NSString *)dateStr;

@end

NS_ASSUME_NONNULL_END
