//
//  AppGroupBrowserKitInternalTests.m
//  AppGroupBrowserKitTests
//

#import <XCTest/XCTest.h>
#import <UIKit/UIKit.h>
#import "../AppGroupBrowserKit/AppGroupBrowserKit/AGBBrowserFileCell.h"
#import "../AppGroupBrowserKit/AppGroupBrowserKit/AGBKImageUtil.h"
#import "../AppGroupBrowserKit/AppGroupBrowserKit/AGBKUtilities.h"

@interface AGBBrowserFileCellInternalTests : XCTestCase
@end

@implementation AGBBrowserFileCellInternalTests

- (void)testMaybeTextFilenameReturnsTrueForTextTypes {
    XCTAssertTrue([AGBBrowserFileCell maybeTextFilename:@"file.txt"]);
    XCTAssertTrue([AGBBrowserFileCell maybeTextFilename:@"/path/to/file.TXT"]);
    XCTAssertTrue([AGBBrowserFileCell maybeTextFilename:@"debug.log"]);
    XCTAssertTrue([AGBBrowserFileCell maybeTextFilename:@"config.xml"]);
    XCTAssertTrue([AGBBrowserFileCell maybeTextFilename:@"Info.plist"]);
    XCTAssertTrue([AGBBrowserFileCell maybeTextFilename:@"data.json"]);
    XCTAssertTrue([AGBBrowserFileCell maybeTextFilename:@"archive.backup.JSON"]);
    XCTAssertTrue([AGBBrowserFileCell maybeTextFilename:@"/tmp/crash.latest.LOG"]);
}

- (void)testMaybeTextFilenameReturnsFalseForOtherTypes {
    XCTAssertFalse([AGBBrowserFileCell maybeTextFilename:@"photo.png"]);
    XCTAssertFalse([AGBBrowserFileCell maybeTextFilename:@"image.jpg"]);
    XCTAssertFalse([AGBBrowserFileCell maybeTextFilename:@"noextension"]);
    XCTAssertFalse([AGBBrowserFileCell maybeTextFilename:@""]);
}

- (void)testMaybeImageFilenameReturnsTrueForImageTypes {
    XCTAssertTrue([AGBBrowserFileCell maybeImageFilename:@"image.png"]);
    XCTAssertTrue([AGBBrowserFileCell maybeImageFilename:@"photo.PNG"]);
    XCTAssertTrue([AGBBrowserFileCell maybeImageFilename:@"photo.jpg"]);
    XCTAssertTrue([AGBBrowserFileCell maybeImageFilename:@"photo.jpeg"]);
    XCTAssertTrue([AGBBrowserFileCell maybeImageFilename:@"bitmap.bmp"]);
    XCTAssertTrue([AGBBrowserFileCell maybeImageFilename:@"scan.tif"]);
    XCTAssertTrue([AGBBrowserFileCell maybeImageFilename:@"scan.tiff"]);
    XCTAssertTrue([AGBBrowserFileCell maybeImageFilename:@"graphic.webp"]);
    XCTAssertTrue([AGBBrowserFileCell maybeImageFilename:@"anim.gif"]);
    XCTAssertTrue([AGBBrowserFileCell maybeImageFilename:@"screenshot.final.WEBP"]);
    XCTAssertTrue([AGBBrowserFileCell maybeImageFilename:@"/tmp/scan.large.TIFF"]);
}

- (void)testMaybeImageFilenameReturnsFalseForOtherTypes {
    XCTAssertFalse([AGBBrowserFileCell maybeImageFilename:@"readme.txt"]);
    XCTAssertFalse([AGBBrowserFileCell maybeImageFilename:@"data.json"]);
    XCTAssertFalse([AGBBrowserFileCell maybeImageFilename:@"noextension"]);
    XCTAssertFalse([AGBBrowserFileCell maybeImageFilename:@""]);
}

@end

@interface AGBKImageUtilInternalTests : XCTestCase
@end

@implementation AGBKImageUtilInternalTests

- (void)testPixelImageWithColorReturnsOneByOneImage {
    UIImage *image = [AGBKImageUtil pixelImageWithColor:[UIColor blueColor]];
    XCTAssertNotNil(image);
    XCTAssertEqualWithAccuracy(image.size.width, 1.0, 0.01);
    XCTAssertEqualWithAccuracy(image.size.height, 1.0, 0.01);
}

- (void)testPixelImageWithColorWorksWithVariousColors {
    NSArray<UIColor *> *colors = @[
        [UIColor blackColor],
        [UIColor whiteColor],
        [UIColor redColor],
        [UIColor greenColor],
        [UIColor blueColor]
    ];
    for (UIColor *color in colors) {
        XCTAssertNotNil([AGBKImageUtil pixelImageWithColor:color]);
    }
}

- (void)testRoundedImageWithColorBakesRadiusIntoCorners {
    UIImage *image = [AGBKImageUtil roundedImageWithColor:[UIColor grayColor] cornerRadius:5];
    XCTAssertEqualWithAccuracy(image.size.width, 11.0, 0.01);
    XCTAssertEqualWithAccuracy(image.size.height, 11.0, 0.01);
    XCTAssertEqual(image.capInsets.top, 5.0);
    XCTAssertEqual(image.capInsets.left, 5.0);
    XCTAssertEqual(image.capInsets.bottom, 5.0);
    XCTAssertEqual(image.capInsets.right, 5.0);
    XCTAssertEqual(image.resizingMode, UIImageResizingModeStretch);
}

- (void)testRoundedImageWithColorFallsBackToPixelForNonPositiveRadius {
    XCTAssertEqualWithAccuracy([AGBKImageUtil roundedImageWithColor:[UIColor grayColor] cornerRadius:0].size.width, 1.0, 0.01);
    XCTAssertEqualWithAccuracy([AGBKImageUtil roundedImageWithColor:[UIColor grayColor] cornerRadius:-3].size.width, 1.0, 0.01);
}

- (void)testHighlightedBackgroundImageUsesContentRadius {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.layer.cornerRadius = 8;
    button.layer.borderWidth = 2;

    UIImage *image = [AGBKImageUtil highlightedBackgroundImageForButton:button color:[UIColor lightGrayColor]];
    // Content radius 6 -> a 13pt square with 6pt caps.
    XCTAssertEqualWithAccuracy(image.size.width, 13.0, 0.01);
    XCTAssertEqual(image.capInsets.top, 6.0);
    XCTAssertEqual(image.capInsets.left, 6.0);
}

@end

@interface AGBKUtilitiesInternalTests : XCTestCase
@end

@implementation AGBKUtilitiesInternalTests

- (void)testLoadNibClassReturnsBrowserCell {
    id cell = [AGBKUtilities loadNibClass:@"AGBBrowserFileCell"];
    XCTAssertNotNil(cell);
    XCTAssertTrue([cell isKindOfClass:[AGBBrowserFileCell class]]);
}

- (void)testLoadNibClassReturnsNilForInvalidName {
    XCTAssertNil([AGBKUtilities loadNibClass:@"NonExistentNibName"]);
}

@end
