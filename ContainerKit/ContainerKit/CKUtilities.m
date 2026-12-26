//
//  CKUtilities.m
//  ContainerKit
//

#import "CKUtilities.h"
#import "ContainerBrowser.h"

@implementation CKUtilities

+ (nullable id)loadNibClass:(NSString *)name {
    Class targetClass = NSClassFromString(name);
    if (!targetClass) {
        NSString *moduleName = [[NSBundle bundleForClass:[ContainerBrowser class]] objectForInfoDictionaryKey:@"CFBundleExecutable"] ?: @"ContainerKit";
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
