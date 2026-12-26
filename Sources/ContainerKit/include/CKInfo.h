//
//  CKInfo.h
//  ContainerKit
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface CKInfo : NSObject

+ (NSString *)version;
+ (NSString *)build;
+ (NSString *)versionText;

@end

NS_ASSUME_NONNULL_END
