//
//  CKImageUtil.m
//  ContainerKit
//
//  Purpose: tiny imaging helpers - flat 1x1 fills, and rounded stretchable backs for
//  buttons whose corner radius has to survive a coloured fill.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import "CKImageUtil.h"

@implementation CKImageUtil

+ (UIImage *)pixelImageWithColor:(UIColor *)color {
    CGRect pixel = CGRectMake(0, 0, 1, 1);
    UIGraphicsBeginImageContext(pixel.size);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx) {
        CGContextSetFillColorWithColor(ctx, color.CGColor);
        CGContextFillRect(ctx, pixel);
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img ?: [[UIImage alloc] init];
}

+ (UIImage *)roundedImageWithColor:(UIColor *)color cornerRadius:(CGFloat)cornerRadius {
    CGFloat radius = floor(MAX(cornerRadius, 0));
    if (radius <= 0) {
        return [self pixelImageWithColor:color];
    }

    // One pixel wide in the middle so the stretchable slice is a straight line; the
    // radius sized caps on every side hold the quarter circles intact.
    CGFloat side = radius * 2 + 1;
    CGRect bounds = CGRectMake(0, 0, side, side);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:radius];

    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:bounds.size
                                                                              format:format];
    UIImage *rounded = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        UIColor *fill = color ?: [UIColor clearColor];
        [fill setFill];
        [path fill];
    }];

    UIEdgeInsets caps = UIEdgeInsetsMake(radius, radius, radius, radius);
    return [rounded resizableImageWithCapInsets:caps resizingMode:UIImageResizingModeStretch];
}

+ (UIImage *)highlightedBackgroundImageForButton:(UIButton *)button color:(UIColor *)color {
    CALayer *layer = button.layer;
    return [self roundedImageWithColor:color cornerRadius:layer.cornerRadius - layer.borderWidth];
}

@end
