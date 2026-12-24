//
//  UIImage+AGBK.swift
//  AppGroupBrowserKit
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
}
