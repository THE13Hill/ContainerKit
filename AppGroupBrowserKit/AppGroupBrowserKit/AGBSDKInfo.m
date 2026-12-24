//
//  AGBSDKInfo.m
//  AppGroupBrowserKit
//

#import "AGBSDKInfo.h"

static NSString * const AGBSDKInfoFallbackVersion = @"0.9";

@interface AGBSDKInfo ()

+ (NSBundle *)_frameworkBundle;

@end

@implementation AGBSDKInfo

+ (NSString *)version {
    NSString *version = [[self _frameworkBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return version.length ? version : AGBSDKInfoFallbackVersion;
}

+ (NSString *)build {
    NSString *build = [[self _frameworkBundle] objectForInfoDictionaryKey:@"CFBundleVersion"];
    return build.length ? build : @"";
}

+ (NSString *)versionText {
    return [NSString stringWithFormat:@"AppGroupBrowserKit %@", [self version]];
}

+ (NSBundle *)_frameworkBundle {
    return [NSBundle bundleForClass:[AGBSDKInfo class]];
}

@end
