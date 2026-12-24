//
//  AGBInfo.h
//  AppGroupBrowserKit
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface AGBInfo : NSObject

+ (NSString *)version;
+ (NSString *)build;
+ (NSString *)versionText;

@end

NS_ASSUME_NONNULL_END
