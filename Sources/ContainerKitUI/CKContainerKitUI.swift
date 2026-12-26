//
//  CKContainerKitUI.swift
//  ContainerKit
//
//  Link anchor for the Swift half of the package.
//

import UIKit

/// Keeps the Swift view controllers in the binary when the package is consumed as a
/// static library.
///
/// SwiftPM builds `ContainerKit` (Objective-C) and `ContainerKitUI` (Swift) as two
/// separate targets, and the Objective-C side reaches the Swift view controllers only
/// through `NSClassFromString`, which leaves no link-time reference behind. Without a
/// real symbol pointing at the Swift objects, the linker is free to drop them while
/// dead-stripping an app binary, and the browser then silently refuses to open a file.
///
/// `CKUtilities` calls this once before it starts looking classes up, so the reference
/// is forced and the classes are always present.
@_cdecl("CKContainerKitUILink")
public func CKContainerKitUILink() {
    _ = CKSimpleReadingVC.self
    _ = CKSimpleImageVC.self
}
