//
//  AGBKUtilities.m
//  AppGroupBrowserKit
//

#import "AGBKUtilities.h"
#import "AppGroupBrowser.h"

@implementation AGBKUtilities

+ (nullable id)loadNibClass:(NSString *)name {
    Class targetClass = NSClassFromString(name);
    if (!targetClass) {
        NSString *moduleName = [[NSBundle bundleForClass:[AppGroupBrowser class]] objectForInfoDictionaryKey:@"CFBundleExecutable"] ?: @"AppGroupBrowserKit";
        targetClass = NSClassFromString([NSString stringWithFormat:@"%@.%@", moduleName, name]);
    }
    if (targetClass) {
        if ([targetClass isSubclassOfClass:[UITableViewCell class]]) {
            return [[targetClass alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:name];
        }
        return [[targetClass alloc] init];
    }
    return nil;
}

@end
