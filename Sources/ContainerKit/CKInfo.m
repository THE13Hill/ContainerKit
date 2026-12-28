//
//  CKInfo.m
//  ContainerKit
//
//  Purpose: version and build strings. A framework build reads them from its own Info.plist;
//  a static SwiftPM build has no such plist and falls back to one constant written here.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import "CKInfo.h"
#import "CKUtilities.h"

/// Version reported by a *static* SwiftPM build, and by nothing else.
///
/// A static link has no framework bundle, and the resource bundle SwiftPM generates carries no
/// version keys, so there is nothing at runtime to read. This constant covers only that layout;
/// a framework build always takes `MARKETING_VERSION` from its own Info.plist and never reaches
/// this line. Two homes, two purposes - keep this number in step with the ContainerKit target.
static NSString * const CKStaticLinkVersion = @"0.9.0";

@interface CKInfo ()

+ (NSBundle *)_frameworkBundle;
+ (BOOL)_isStaticLink;

@end

@implementation CKInfo

+ (NSString *)version {
    NSString *version = [[self _frameworkBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    if (version.length) {
        return version;
    }
    return [self _isStaticLink] ? CKStaticLinkVersion : @"";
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

/// YES when the kit was linked statically, i.e. there is no `.framework` bundle of our own.
+ (BOOL)_isStaticLink {
    NSString *path = [self _frameworkBundle].bundlePath;
    return ![[path pathExtension] isEqualToString:@"framework"];
}

@end
