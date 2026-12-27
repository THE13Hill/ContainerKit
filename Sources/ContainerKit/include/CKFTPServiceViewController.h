//
//  CKFTPServiceViewController.h
//  ContainerKit
//
//  Purpose: themed FTP configuration panel presented from the browser toolbar.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface CKFTPServiceViewController : UIViewController

- (instancetype)initWithRootDirectory:(NSString *)rootDirectory;

@end

NS_ASSUME_NONNULL_END
