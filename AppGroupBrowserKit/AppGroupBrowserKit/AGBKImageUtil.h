//
//  AGBKImageUtil.h
//  AppGroupBrowserKit
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface AGBKImageUtil : NSObject

/// Returns a 1x1 pixel image filled with the given color (e.g. for button highlighted state).
+ (UIImage *)pixelImageWithColor:(UIColor *)color;

/// Returns a stretchable image whose corners follow the given radius, so a highlighted
/// button background keeps the rounded shape set on `layer.cornerRadius`.
///
/// The 1x1 image from `pixelImageWithColor:` is painted as the button's contents, and
/// `cornerRadius` only rounds the layer background and border — the fill itself stays
/// square. This variant bakes the radius into the bitmap and uses cap insets so the
/// corners are never stretched. It clips nothing, so it introduces no offscreen pass.
+ (UIImage *)roundedImageWithColor:(UIColor *)color cornerRadius:(CGFloat)cornerRadius;

/// Returns the highlighted background image for `button`, derived from the button's own
/// layer style so the fill sits flush inside its border.
///
/// Core Animation draws a border inset from the layer edge, so the inner edge of a
/// `borderWidth` thick border runs at `cornerRadius - borderWidth`. Feeding the layer
/// radius directly would round the fill more than that edge and leave the page colour
/// showing through at the four corners.
+ (UIImage *)highlightedBackgroundImageForButton:(UIButton *)button color:(UIColor *)color;

@end

NS_ASSUME_NONNULL_END
