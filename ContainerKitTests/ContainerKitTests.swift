//
//  ContainerKitTests.swift
//  ContainerKitTests
//
//  Purpose: behavioural tests for the public API - version strings, root resolution,
//  row classification, and the image helpers.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

import XCTest
@testable import ContainerKit

// MARK: - CKInfo Tests

final class CKInfoTests: XCTestCase {

    func testVersion_returnsCurrentSDKVersion() {
        XCTAssertEqual(CKInfo.version(), "0.9.0")
    }

    func testVersionText_returnsDisplayString() {
        XCTAssertEqual(CKInfo.versionText(), "ContainerKit 0.9.0")
    }

    func testBuild_returnsCurrentBuildNumber() {
        XCTAssertEqual(CKInfo.build(), "1")
    }
}

// MARK: - UIImage+CK Tests

final class UIImageCKTests: XCTestCase {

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

    func testRoundedOfColor_bakesRadiusIntoCorners() {
        let image = UIImage.rounded(ofColor: .green, cornerRadius: 5)
        XCTAssertEqual(image.size, CGSize(width: 11, height: 11))
        XCTAssertEqual(image.capInsets, UIEdgeInsets(top: 5, left: 5, bottom: 5, right: 5))
        XCTAssertEqual(image.resizingMode, .stretch)
    }

    func testRoundedOfColor_fallsBackToPixelWhenRadiusIsZeroOrNegative() {
        XCTAssertEqual(UIImage.rounded(ofColor: .red, cornerRadius: 0).size, CGSize(width: 1, height: 1))
        XCTAssertEqual(UIImage.rounded(ofColor: .red, cornerRadius: -4).size, CGSize(width: 1, height: 1))
    }

    func testHighlightedBackground_shrinksRadiusByBorderWidth() {
        let button = UIButton(type: .system)
        button.layer.cornerRadius = 8
        button.layer.borderWidth = 2

        let image = UIImage.highlightedBackground(for: button, color: .lightGray)
        // Content radius 6 -> 6 * 2 + 1 pixel square, caps of 6 on every side.
        XCTAssertEqual(image.size, CGSize(width: 13, height: 13))
        XCTAssertEqual(image.capInsets, UIEdgeInsets(top: 6, left: 6, bottom: 6, right: 6))
    }

    func testHighlightedBackground_fallsBackToPixelWhenBorderCoversRadius() {
        let button = UIButton(type: .system)
        button.layer.cornerRadius = 2
        button.layer.borderWidth = 2

        XCTAssertEqual(UIImage.highlightedBackground(for: button, color: .lightGray).size,
                       CGSize(width: 1, height: 1))
    }
}

// MARK: - CKSimpleImageVC Tests

final class CKSimpleImageVCTests: XCTestCase {

    func testInitWithImageFilePath_setsModalPresentationStyle() {
        let vc = CKSimpleImageVC(imageFilePath: "/tmp/test.png")
        XCTAssertEqual(vc.modalPresentationStyle, .overFullScreen)
    }

    func testInitWithImageFilePath_canBeCreatedWithArbitraryPath() {
        let path = "/some/path/to/image.jpg"
        let vc = CKSimpleImageVC(imageFilePath: path)
        XCTAssertNotNil(vc)
        vc.loadViewIfNeeded()
        // Programmatic preview view should be loadable for arbitrary paths.
        XCTAssertNotNil(vc.view)
    }

    func testSingleImagePreview_expandsCanvasAboveControls() {
        let vc = CKSimpleImageVC(imageFilePath: "/tmp/ck-single-preview-no-folder/only-image.png")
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

final class ContainerBrowserTests: XCTestCase {
    /// Uploading over FTP happens while the browser is off screen, so coming back has to re-read
    /// the folder instead of showing the listing it cached before leaving.
    func testViewWillAppear_reloadsTheFolderOnScreen() throws {
        let documents = try XCTUnwrap(FileManager.default.urls(for: .documentDirectory,
                                                              in: .userDomainMask).first)
        let probe = documents.appendingPathComponent("refresh-probe.txt")
        try? FileManager.default.removeItem(at: probe)

        let browser = ContainerBrowser()
        browser.isAppSpace = true
        _ = browser.view

        let table = UITableView()
        let before = browser.tableView(table, numberOfRowsInSection: 0)

        try Data("x".utf8).write(to: probe)
        defer { try? FileManager.default.removeItem(at: probe) }

        browser.viewWillAppear(false)

        let after = browser.tableView(table, numberOfRowsInSection: 0)
        XCTAssertEqual(after, before + 1, "returning to the browser must list the uploaded file")
    }
}
