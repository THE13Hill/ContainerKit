//
//  AGBKImageUtil.h
//  AppGroupBrowserKit
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface AGBKImageUtil : NSObject

/// Returns a 1x1 pixel image filled with the given color (e.g. for button highlighted state).
+ (UIImage *)pixelImageWithColor:(UIColor *)color;

@end

NS_ASSUME_NONNULL_END
