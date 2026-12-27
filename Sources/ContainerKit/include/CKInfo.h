//
//  CKInfo.h
//  ContainerKit
//
//  Purpose: framework version accessors for host apps.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface CKInfo : NSObject

+ (NSString *)version;
+ (NSString *)build;
+ (NSString *)versionText;

@end

NS_ASSUME_NONNULL_END
