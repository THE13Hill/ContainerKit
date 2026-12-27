//
//  ContainerKitInternalTests.m
//  ContainerKitTests
//
//  Purpose: tests that need headers the public umbrella does not export.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import <XCTest/XCTest.h>
#import <UIKit/UIKit.h>
#import "CKBrowserFileCell.h"
#import "CKImageUtil.h"
#import "CKUtilities.h"

@interface CKBrowserFileCellInternalTests : XCTestCase
@end

@implementation CKBrowserFileCellInternalTests

- (void)testMaybeTextFilenameReturnsTrueForTextTypes {
    XCTAssertTrue([CKBrowserFileCell maybeTextFilename:@"file.txt"]);
    XCTAssertTrue([CKBrowserFileCell maybeTextFilename:@"/path/to/file.TXT"]);
    XCTAssertTrue([CKBrowserFileCell maybeTextFilename:@"debug.log"]);
    XCTAssertTrue([CKBrowserFileCell maybeTextFilename:@"config.xml"]);
    XCTAssertTrue([CKBrowserFileCell maybeTextFilename:@"Info.plist"]);
    XCTAssertTrue([CKBrowserFileCell maybeTextFilename:@"data.json"]);
    XCTAssertTrue([CKBrowserFileCell maybeTextFilename:@"archive.backup.JSON"]);
    XCTAssertTrue([CKBrowserFileCell maybeTextFilename:@"/tmp/crash.latest.LOG"]);
}

- (void)testMaybeTextFilenameReturnsFalseForOtherTypes {
    XCTAssertFalse([CKBrowserFileCell maybeTextFilename:@"photo.png"]);
    XCTAssertFalse([CKBrowserFileCell maybeTextFilename:@"image.jpg"]);
    XCTAssertFalse([CKBrowserFileCell maybeTextFilename:@"noextension"]);
    XCTAssertFalse([CKBrowserFileCell maybeTextFilename:@""]);
}

- (void)testMaybeImageFilenameReturnsTrueForImageTypes {
    XCTAssertTrue([CKBrowserFileCell maybeImageFilename:@"image.png"]);
    XCTAssertTrue([CKBrowserFileCell maybeImageFilename:@"photo.PNG"]);
    XCTAssertTrue([CKBrowserFileCell maybeImageFilename:@"photo.jpg"]);
    XCTAssertTrue([CKBrowserFileCell maybeImageFilename:@"photo.jpeg"]);
    XCTAssertTrue([CKBrowserFileCell maybeImageFilename:@"bitmap.bmp"]);
    XCTAssertTrue([CKBrowserFileCell maybeImageFilename:@"scan.tif"]);
    XCTAssertTrue([CKBrowserFileCell maybeImageFilename:@"scan.tiff"]);
    XCTAssertTrue([CKBrowserFileCell maybeImageFilename:@"graphic.webp"]);
    XCTAssertTrue([CKBrowserFileCell maybeImageFilename:@"anim.gif"]);
    XCTAssertTrue([CKBrowserFileCell maybeImageFilename:@"screenshot.final.WEBP"]);
    XCTAssertTrue([CKBrowserFileCell maybeImageFilename:@"/tmp/scan.large.TIFF"]);
}

- (void)testMaybeImageFilenameReturnsFalseForOtherTypes {
    XCTAssertFalse([CKBrowserFileCell maybeImageFilename:@"readme.txt"]);
    XCTAssertFalse([CKBrowserFileCell maybeImageFilename:@"data.json"]);
    XCTAssertFalse([CKBrowserFileCell maybeImageFilename:@"noextension"]);
    XCTAssertFalse([CKBrowserFileCell maybeImageFilename:@""]);
}

@end

@interface CKImageUtilInternalTests : XCTestCase
@end

@implementation CKImageUtilInternalTests

- (void)testPixelImageWithColorReturnsOneByOneImage {
    UIImage *image = [CKImageUtil pixelImageWithColor:[UIColor blueColor]];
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
        XCTAssertNotNil([CKImageUtil pixelImageWithColor:color]);
    }
}

- (void)testRoundedImageWithColorBakesRadiusIntoCorners {
    UIImage *image = [CKImageUtil roundedImageWithColor:[UIColor grayColor] cornerRadius:5];
    XCTAssertEqualWithAccuracy(image.size.width, 11.0, 0.01);
    XCTAssertEqualWithAccuracy(image.size.height, 11.0, 0.01);
    XCTAssertEqual(image.capInsets.top, 5.0);
    XCTAssertEqual(image.capInsets.left, 5.0);
    XCTAssertEqual(image.capInsets.bottom, 5.0);
    XCTAssertEqual(image.capInsets.right, 5.0);
    XCTAssertEqual(image.resizingMode, UIImageResizingModeStretch);
}

- (void)testRoundedImageWithColorFallsBackToPixelForNonPositiveRadius {
    XCTAssertEqualWithAccuracy([CKImageUtil roundedImageWithColor:[UIColor grayColor] cornerRadius:0].size.width, 1.0, 0.01);
    XCTAssertEqualWithAccuracy([CKImageUtil roundedImageWithColor:[UIColor grayColor] cornerRadius:-3].size.width, 1.0, 0.01);
}

- (void)testHighlightedBackgroundImageUsesContentRadius {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.layer.cornerRadius = 8;
    button.layer.borderWidth = 2;

    UIImage *image = [CKImageUtil highlightedBackgroundImageForButton:button color:[UIColor lightGrayColor]];
    // Content radius 6 -> a 13pt square with 6pt caps.
    XCTAssertEqualWithAccuracy(image.size.width, 13.0, 0.01);
    XCTAssertEqual(image.capInsets.top, 6.0);
    XCTAssertEqual(image.capInsets.left, 6.0);
}

@end

@interface CKUtilitiesInternalTests : XCTestCase
@end

@implementation CKUtilitiesInternalTests

- (void)testLoadNibClassReturnsBrowserCell {
    id cell = [CKUtilities loadNibClass:@"CKBrowserFileCell"];
    XCTAssertNotNil(cell);
    XCTAssertTrue([cell isKindOfClass:[CKBrowserFileCell class]]);
}

- (void)testLoadNibClassReturnsNilForInvalidName {
    XCTAssertNil([CKUtilities loadNibClass:@"NonExistentNibName"]);
}

@end
