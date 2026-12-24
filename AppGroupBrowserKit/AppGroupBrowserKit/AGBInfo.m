//
//  AGBInfo.m
//  AppGroupBrowserKit
//

#import "AGBInfo.h"

static NSString * const AGBInfoFallbackVersion = @"0.9";

@interface AGBInfo ()

+ (NSBundle *)_frameworkBundle;

@end

@implementation AGBInfo

+ (NSString *)version {
    NSString *version = [[self _frameworkBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return version.length ? version : AGBInfoFallbackVersion;
}

+ (NSString *)build {
    NSString *build = [[self _frameworkBundle] objectForInfoDictionaryKey:@"CFBundleVersion"];
    return build.length ? build : @"";
}

+ (NSString *)versionText {
    return [NSString stringWithFormat:@"AppGroupBrowserKit %@", [self version]];
}

+ (NSBundle *)_frameworkBundle {
    return [NSBundle bundleForClass:[AGBInfo class]];
}

@end
