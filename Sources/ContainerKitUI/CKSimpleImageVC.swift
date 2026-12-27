//
//  CKSimpleImageVC.swift
//  ContainerKit
//
//  Purpose: image viewer - full screen, paged horizontally with a page control, and
//  re-laid out whenever the bounds change.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

import UIKit

private let ckImageStaticTextColor3 = UIColor(red: 150/255.0, green: 150/255.0, blue: 150/255.0, alpha: 1)
private let ckImageFrameColor = UIColor(red: 1, green: 0.58431372549019611, blue: 0, alpha: 1)
private let ckSupportedImageExtensions: Set<String> = ["png", "jpg", "jpeg", "bmp", "tif", "tiff", "webp", "gif"]

private final class CKPreviewImageView: UIImageView {

    override func layoutSubviews() {
        super.layoutSubviews()
        updateContentModeForCurrentBounds()
    }

    func updateContentModeForCurrentBounds() {
        guard let image = image, bounds.width > 0, bounds.height > 0 else {
            contentMode = .center
            return
        }

        if image.size.width > bounds.width || image.size.height > bounds.height {
            contentMode = .scaleAspectFit
        } else {
            contentMode = .center
        }
    }
}

// The Objective-C side looks this class up by its bare name, which stays the same
// whether the compiler emits it into the `ContainerKit` framework module or into the
// separate `ContainerKitUI` target that SwiftPM builds.
@objc(CKSimpleImageVC)
class CKSimpleImageVC: UIViewController {

    var imageView: UIImageView!
    var filePathLabel: UILabel!
    var okayBtn: UIButton!

    private let scrollView = UIScrollView()
    private let pagesStackView = UIStackView()
    private let pageControl = UIPageControl()
    private let previousBtn = UIButton(type: .system)
    private let shareBtn = UIButton(type: .system)
    private let nextBtn = UIButton(type: .system)
    private var _imageViews = [UIImageView]()

    private var _imagePath = ""
    private var _imagePaths = [String]()
    private var _currentImageIndex = 0

    @objc convenience init(imageFilePath: String) {
        self.init(nibName: nil, bundle: nil)
        _imagePath = imageFilePath
        _imagePaths = CKSimpleImageVC._siblingImagePaths(for: imageFilePath)
        _currentImageIndex = _imagePaths.firstIndex(of: imageFilePath) ?? 0
        modalPresentationStyle = .overFullScreen
    }

    @objc(initWithImageFilePath:imageFilePaths:)
    convenience init(imageFilePath: String, imageFilePaths: [String]) {
        self.init(nibName: nil, bundle: nil)
        _imagePath = imageFilePath
        _imagePaths = imageFilePaths.isEmpty ? [imageFilePath] : imageFilePaths
        if !_imagePaths.contains(imageFilePath) {
            _imagePaths.insert(imageFilePath, at: 0)
        }
        _currentImageIndex = _imagePaths.firstIndex(of: imageFilePath) ?? 0
        modalPresentationStyle = .overFullScreen
    }

    override func loadView() {
        let rootView = UIView()
        rootView.backgroundColor = .clear
        view = rootView

        let contentView = UIView()
        contentView.translatesAutoresizingMaskIntoConstraints = false
        contentView.backgroundColor = ckImageFrameColor
        rootView.addSubview(contentView)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.backgroundColor = .black
        scrollView.clipsToBounds = true
        scrollView.delegate = self
        scrollView.isPagingEnabled = true
        scrollView.alwaysBounceHorizontal = true
        scrollView.alwaysBounceVertical = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        contentView.addSubview(scrollView)

        imageView = UIImageView()

        pagesStackView.translatesAutoresizingMaskIntoConstraints = false
        pagesStackView.axis = .horizontal
        pagesStackView.alignment = .fill
        pagesStackView.distribution = .fill
        pagesStackView.spacing = 0
        scrollView.addSubview(pagesStackView)

        let controlsStack = UIStackView()
        controlsStack.translatesAutoresizingMaskIntoConstraints = false
        controlsStack.axis = .vertical
        controlsStack.alignment = .fill
        controlsStack.spacing = 8
        controlsStack.setContentHuggingPriority(.required, for: .vertical)
        controlsStack.setContentCompressionResistancePriority(.required, for: .vertical)
        contentView.addSubview(controlsStack)

        filePathLabel = UILabel()
        filePathLabel.translatesAutoresizingMaskIntoConstraints = false
        filePathLabel.numberOfLines = 2
        filePathLabel.textAlignment = .center
        filePathLabel.lineBreakMode = .byTruncatingMiddle
        filePathLabel.font = UIFont.boldSystemFont(ofSize: 13)
        filePathLabel.textColor = .green
        filePathLabel.adjustsFontSizeToFitWidth = true
        filePathLabel.minimumScaleFactor = 0.75
        controlsStack.addArrangedSubview(filePathLabel)

        pageControl.translatesAutoresizingMaskIntoConstraints = false
        pageControl.hidesForSinglePage = true
        pageControl.currentPageIndicatorTintColor = .black
        pageControl.pageIndicatorTintColor = UIColor.black.withAlphaComponent(0.35)
        pageControl.addTarget(self, action: #selector(pageControlChanged), for: .valueChanged)
        controlsStack.addArrangedSubview(pageControl)

        let buttonRow = UIStackView()
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        buttonRow.axis = .horizontal
        buttonRow.alignment = .center
        buttonRow.distribution = .equalCentering
        controlsStack.addArrangedSubview(buttonRow)

        previousBtn.translatesAutoresizingMaskIntoConstraints = false
        _styleNavigationButton(previousBtn, title: "<")
        previousBtn.addTarget(self, action: #selector(previousBtnClicked), for: .touchUpInside)
        buttonRow.addArrangedSubview(previousBtn)

        shareBtn.translatesAutoresizingMaskIntoConstraints = false
        _styleActionButton(shareBtn, title: "Share")
        shareBtn.addTarget(self, action: #selector(shareBtnClicked), for: .touchUpInside)
        buttonRow.addArrangedSubview(shareBtn)

        okayBtn = UIButton(type: .system)
        okayBtn.translatesAutoresizingMaskIntoConstraints = false
        okayBtn.setTitle("Okay", for: .normal)
        okayBtn.titleLabel?.font = UIFont.boldSystemFont(ofSize: 15)
        okayBtn.setTitleColor(.black, for: .normal)
        okayBtn.addTarget(self, action: #selector(okayBtnClicked), for: .touchUpInside)
        buttonRow.addArrangedSubview(okayBtn)

        nextBtn.translatesAutoresizingMaskIntoConstraints = false
        _styleNavigationButton(nextBtn, title: ">")
        nextBtn.addTarget(self, action: #selector(nextBtnClicked), for: .touchUpInside)
        buttonRow.addArrangedSubview(nextBtn)

        NSLayoutConstraint.activate([
            contentView.topAnchor.constraint(equalTo: rootView.topAnchor),
            contentView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            contentView.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),

            scrollView.topAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.topAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: controlsStack.topAnchor, constant: -8),

            pagesStackView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            pagesStackView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            pagesStackView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            pagesStackView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            pagesStackView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),

            controlsStack.leadingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            controlsStack.trailingAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            controlsStack.bottomAnchor.constraint(equalTo: contentView.safeAreaLayoutGuide.bottomAnchor, constant: -8),

            filePathLabel.heightAnchor.constraint(equalToConstant: 36),
            pageControl.heightAnchor.constraint(equalToConstant: 24),
            buttonRow.heightAnchor.constraint(equalToConstant: 38),
            previousBtn.widthAnchor.constraint(equalToConstant: 44),
            previousBtn.heightAnchor.constraint(equalToConstant: 38),
            shareBtn.widthAnchor.constraint(equalToConstant: 78),
            shareBtn.heightAnchor.constraint(equalToConstant: 38),
            okayBtn.widthAnchor.constraint(equalToConstant: 104),
            okayBtn.heightAnchor.constraint(equalToConstant: 38),
            nextBtn.widthAnchor.constraint(equalToConstant: 44),
            nextBtn.heightAnchor.constraint(equalToConstant: 38)
        ])

    }

    override func viewDidLoad() {
        super.viewDidLoad()
        _setupUI()
        _loadImagePages()
        _setCurrentImageIndex(_currentImageIndex, animated: false)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if !scrollView.isTracking && !scrollView.isDragging && !scrollView.isDecelerating {
            _scrollToCurrentImage(animated: false)
        }
    }

    private func _setupUI() {
        _styleActionButton(okayBtn, title: "Okay")
    }

    private func _styleNavigationButton(_ button: UIButton, title: String) {
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = UIFont.boldSystemFont(ofSize: 20)
        button.setTitleColor(.black, for: .normal)
        button.layer.borderColor = UIColor.black.cgColor
        button.layer.cornerRadius = 5
        button.layer.borderWidth = 2
        button.setBackgroundImage(UIImage.highlightedBackground(for: button, color: ckImageStaticTextColor3), for: .highlighted)
    }

    private func _styleActionButton(_ button: UIButton, title: String) {
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = UIFont.boldSystemFont(ofSize: 15)
        button.setTitleColor(.black, for: .normal)
        button.layer.borderColor = UIColor.black.cgColor
        button.layer.cornerRadius = 5
        button.layer.borderWidth = 2
        button.setBackgroundImage(UIImage.highlightedBackground(for: button, color: ckImageStaticTextColor3), for: .highlighted)
    }

    private func _loadImagePages() {
        for pageView in pagesStackView.arrangedSubviews {
            pagesStackView.removeArrangedSubview(pageView)
            pageView.removeFromSuperview()
        }
        _imageViews.removeAll()

        guard !_imagePaths.isEmpty else {
            _imagePaths = _imagePath.isEmpty ? [] : [_imagePath]
            return
        }

        for imagePath in _imagePaths {
            let pageView = UIView()
            pageView.translatesAutoresizingMaskIntoConstraints = false
            pageView.backgroundColor = .black
            pagesStackView.addArrangedSubview(pageView)

            let pageImageView = CKPreviewImageView()
            pageImageView.translatesAutoresizingMaskIntoConstraints = false
            pageImageView.backgroundColor = .black
            pageImageView.clipsToBounds = true
            pageImageView.image = UIImage(contentsOfFile: imagePath)
            pageImageView.updateContentModeForCurrentBounds()
            pageView.addSubview(pageImageView)

            NSLayoutConstraint.activate([
                pageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
                pageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
                pageImageView.topAnchor.constraint(equalTo: pageView.topAnchor),
                pageImageView.leadingAnchor.constraint(equalTo: pageView.leadingAnchor),
                pageImageView.trailingAnchor.constraint(equalTo: pageView.trailingAnchor),
                pageImageView.bottomAnchor.constraint(equalTo: pageView.bottomAnchor)
            ])

            _imageViews.append(pageImageView)
        }
    }

    private func _setCurrentImageIndex(_ index: Int, animated: Bool) {
        guard !_imagePaths.isEmpty else { return }

        _currentImageIndex = max(0, min(index, _imagePaths.count - 1))
        _imagePath = _imagePaths[_currentImageIndex]
        if _imageViews.indices.contains(_currentImageIndex) {
            imageView = _imageViews[_currentImageIndex]
        }

        _updateControls()
        _scrollToCurrentImage(animated: animated)
    }

    private func _updateControls() {
        pageControl.numberOfPages = _imagePaths.count
        pageControl.currentPage = _currentImageIndex

        let imageName = (_imagePath as NSString).lastPathComponent
        if _imagePaths.count > 1 {
            filePathLabel.text = "\(imageName)  \(_currentImageIndex + 1)/\(_imagePaths.count)\n\(_imagePath)"
        } else {
            filePathLabel.text = _imagePath
        }

        let hasMultipleImages = _imagePaths.count > 1
        previousBtn.alpha = hasMultipleImages ? 1 : 0
        nextBtn.alpha = hasMultipleImages ? 1 : 0
        previousBtn.isEnabled = hasMultipleImages
        nextBtn.isEnabled = hasMultipleImages
        pageControl.isHidden = !hasMultipleImages
        scrollView.isScrollEnabled = hasMultipleImages
    }

    private func _scrollToCurrentImage(animated: Bool) {
        guard scrollView.bounds.width > 0, !_imagePaths.isEmpty else { return }

        let targetOffset = CGPoint(x: CGFloat(_currentImageIndex) * scrollView.bounds.width, y: 0)
        if scrollView.contentOffset != targetOffset {
            scrollView.setContentOffset(targetOffset, animated: animated)
        }
    }

    private func _updateCurrentImageFromScrollPosition() {
        guard scrollView.bounds.width > 0, !_imagePaths.isEmpty else { return }

        let rawIndex = scrollView.contentOffset.x / scrollView.bounds.width
        let index = Int(round(rawIndex))
        _setCurrentImageIndex(index, animated: false)
    }

    @objc private func showPreviousImage() {
        guard _imagePaths.count > 1 else { return }
        _setCurrentImageIndex((_currentImageIndex - 1 + _imagePaths.count) % _imagePaths.count, animated: true)
    }

    @objc private func showNextImage() {
        guard _imagePaths.count > 1 else { return }
        _setCurrentImageIndex((_currentImageIndex + 1) % _imagePaths.count, animated: true)
    }

    @objc private func previousBtnClicked() {
        showPreviousImage()
    }

    @objc private func nextBtnClicked() {
        showNextImage()
    }

    @objc private func shareBtnClicked() {
        guard FileManager.default.isReadableFile(atPath: _imagePath) else { return }

        let imageURL = URL(fileURLWithPath: _imagePath)
        let activityVC = UIActivityViewController(activityItems: [imageURL], applicationActivities: nil)
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = shareBtn
            popover.sourceRect = shareBtn.bounds
        }

        present(activityVC, animated: true, completion: nil)
    }

    @objc private func pageControlChanged() {
        _setCurrentImageIndex(pageControl.currentPage, animated: true)
    }

    func selfDismiss() {
        view.endEditing(true)
        if presentingViewController != nil {
            dismiss(animated: false, completion: nil)
        }
    }

    @IBAction @objc private func okayBtnClicked() {
        selfDismiss()
    }

    private static func _siblingImagePaths(for imageFilePath: String) -> [String] {
        guard !imageFilePath.isEmpty else { return [] }

        let fileManager = FileManager.default
        let folderPath = (imageFilePath as NSString).deletingLastPathComponent
        guard let fileNames = try? fileManager.contentsOfDirectory(atPath: folderPath) else {
            return [imageFilePath]
        }

        let imagePaths = fileNames
            .filter { ckSupportedImageExtensions.contains(($0 as NSString).pathExtension.lowercased()) }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .map { (folderPath as NSString).appendingPathComponent($0) }

        if imagePaths.contains(imageFilePath) {
            return imagePaths
        }

        return [imageFilePath] + imagePaths
    }
}

extension CKSimpleImageVC: UIScrollViewDelegate {

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            _updateCurrentImageFromScrollPosition()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        _updateCurrentImageFromScrollPosition()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        _updateCurrentImageFromScrollPosition()
    }
}
