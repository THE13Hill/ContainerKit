//
//  CKInfo.m
//  ContainerKit
//
//  Purpose: version and build strings read from the framework's own Info.plist.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import "CKInfo.h"
#import "CKUtilities.h"

static NSString * const CKInfoFallbackVersion = @"0.9";

@interface CKInfo ()

+ (NSBundle *)_frameworkBundle;

@end

@implementation CKInfo

+ (NSString *)version {
    NSString *version = [[self _frameworkBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return version.length ? version : CKInfoFallbackVersion;
}

+ (NSString *)build {
    NSString *build = [[self _frameworkBundle] objectForInfoDictionaryKey:@"CFBundleVersion"];
    return build.length ? build : @"";
}

+ (NSString *)versionText {
    return [NSString stringWithFormat:@"ContainerKit %@", [self version]];
}

+ (NSBundle *)_frameworkBundle {
    return CKContainerKitBundle();
}

@end
