//
//  UIImage+CK.swift
//  ContainerKit
//
//  Purpose: Swift mirror of CKImageUtil - pixel fills and rounded stretchable backs,
//  kept in step so both languages produce the same button artwork.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

import UIKit

extension UIImage {

    /// Returns a 1x1 pixel image filled with the given color (e.g. for button highlighted state).
    static func pixel(ofColor color: UIColor) -> UIImage {
        let pixel = CGRect(x: 0, y: 0, width: 1, height: 1)
        UIGraphicsBeginImageContext(pixel.size)
        defer { UIGraphicsEndImageContext() }
        guard let context = UIGraphicsGetCurrentContext() else { return UIImage() }
        context.setFillColor(color.cgColor)
        context.fill(pixel)
        return UIGraphicsGetImageFromCurrentImageContext() ?? UIImage()
    }

    /// Returns a stretchable image whose corners follow the given radius.
    ///
    /// Mirrors `+[CKImageUtil roundedImageWithColor:cornerRadius:]`: the 1x1 pixel
    /// above is painted as a button's contents, which `layer.cornerRadius` does not
    /// clip, so a highlighted button would show square corners inside a rounded border.
    /// Baking the radius into the bitmap and stretching only the middle pixel keeps the
    /// shape correct without any masking, hence no offscreen pass.
    static func rounded(ofColor color: UIColor, cornerRadius: CGFloat) -> UIImage {
        let radius = floor(max(cornerRadius, 0))
        guard radius > 0 else { return pixel(ofColor: color) }

        let side = radius * 2 + 1
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        let path = UIBezierPath(roundedRect: bounds, cornerRadius: radius)

        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: bounds.size, format: format)
        let image = renderer.image { _ in
            color.setFill()
            path.fill()
        }

        let caps = UIEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        return image.resizableImage(withCapInsets: caps, resizingMode: .stretch)
    }

    /// Returns the highlighted background image for `button`, derived from the button's own
    /// layer style so the fill sits flush inside its border.
    ///
    /// Mirrors `+[CKImageUtil highlightedBackgroundImageForButton:color:]`: Core Animation
    /// draws the border inset, so the content radius has to shrink by the border width.
    static func highlightedBackground(for button: UIButton, color: UIColor) -> UIImage {
        let layer = button.layer
        return rounded(ofColor: color, cornerRadius: layer.cornerRadius - layer.borderWidth)
    }
}
