//
//  AGBKImageUtil.m
//  AppGroupBrowserKit
//

#import "AGBKImageUtil.h"

@implementation AGBKImageUtil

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

@end
