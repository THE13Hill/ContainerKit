//
//  CKInfo.m
//  ContainerKit
//
//  Purpose: version and build strings read from the framework's own Info.plist, empty when
//  the running layout has no framework bundle to read them from.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import "CKInfo.h"
#import "CKUtilities.h"

@interface CKInfo ()

+ (NSBundle *)_frameworkBundle;

@end

@implementation CKInfo

+ (NSString *)version {
    // No fallback constant on purpose: the version is written once, in MARKETING_VERSION of the
    // framework target. A layout without a framework Info.plist (static SwiftPM link) simply has
    // no version to report, and saying so beats echoing a second copy that can drift.
    NSString *version = [[self _frameworkBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return version ?: @"";
}

+ (NSString *)build {
    NSString *build = [[self _frameworkBundle] objectForInfoDictionaryKey:@"CFBundleVersion"];
    return build ?: @"";
}

+ (NSString *)versionText {
    NSString *version = [self version];
    return version.length ? [NSString stringWithFormat:@"ContainerKit %@", version] : @"ContainerKit";
}

+ (NSBundle *)_frameworkBundle {
    return CKContainerKitBundle();
}

@end
