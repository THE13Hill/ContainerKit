//
//  AGBKUtilities.h
//  AppGroupBrowserKit
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface AGBKUtilities : NSObject

/// Legacy helper: creates a class instance by name.
+ (nullable id)loadNibClass:(NSString *)name;

@end

NS_ASSUME_NONNULL_END
