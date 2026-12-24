//
//  AppGroupBrowserKitTests.swift
//  AppGroupBrowserKitTests
//

import XCTest
@testable import AppGroupBrowserKit

// MARK: - AGBSDKInfo Tests

final class AGBSDKInfoTests: XCTestCase {

    func testVersion_returnsCurrentSDKVersion() {
        XCTAssertEqual(AGBSDKInfo.version(), "0.9")
    }

    func testVersionText_returnsDisplayString() {
        XCTAssertEqual(AGBSDKInfo.versionText(), "AppGroupBrowserKit 0.9")
    }

    func testBuild_returnsCurrentBuildNumber() {
        XCTAssertEqual(AGBSDKInfo.build(), "1")
    }
}

// MARK: - UIImage+AGBK Tests

final class UIImageAGBKTests: XCTestCase {

    func testPixelOfColor_returnsNonNilImage() {
        let image = UIImage.pixel(ofColor: .red)
        XCTAssertNotNil(image)
    }

    func testPixelOfColor_returnsImageWithSizeOneByOne() {
        let image = UIImage.pixel(ofColor: .green)
        XCTAssertEqual(image.size.width, 1, accuracy: 0.01)
        XCTAssertEqual(image.size.height, 1, accuracy: 0.01)
    }

    func testPixelOfColor_worksWithCustomColor() {
        let color = UIColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)
        let image = UIImage.pixel(ofColor: color)
        XCTAssertNotNil(image)
        XCTAssertEqual(image.size, CGSize(width: 1, height: 1))
    }
}

// MARK: - AGBSimpleImageVC Tests

final class AGBSimpleImageVCTests: XCTestCase {

    func testInitWithImageFilePath_setsModalPresentationStyle() {
        let vc = AGBSimpleImageVC(imageFilePath: "/tmp/test.png")
        XCTAssertEqual(vc.modalPresentationStyle, .overFullScreen)
    }

    func testInitWithImageFilePath_canBeCreatedWithArbitraryPath() {
        let path = "/some/path/to/image.jpg"
        let vc = AGBSimpleImageVC(imageFilePath: path)
        XCTAssertNotNil(vc)
        vc.loadViewIfNeeded()
        // Programmatic preview view should be loadable for arbitrary paths.
        XCTAssertNotNil(vc.view)
    }

    func testSingleImagePreview_expandsCanvasAboveControls() {
        let vc = AGBSimpleImageVC(imageFilePath: "/tmp/agb-single-preview-no-folder/only-image.png")
        vc.loadViewIfNeeded()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        vc.view.setNeedsLayout()
        vc.view.layoutIfNeeded()

        let scrollView = firstSubview(of: UIScrollView.self, in: vc.view)
        XCTAssertNotNil(scrollView)
        XCTAssertGreaterThan(scrollView?.frame.height ?? 0, 600)
    }

    private func firstSubview<T: UIView>(of type: T.Type, in view: UIView) -> T? {
        if let match = view as? T {
            return match
        }
        for subview in view.subviews {
            if let match = firstSubview(of: type, in: subview) {
                return match
            }
        }
        return nil
    }
}
