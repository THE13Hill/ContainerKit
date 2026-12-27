//
//  CKContainerKitUI.swift
//  ContainerKit
//
//  Purpose: link anchor. SwiftPM builds the Swift files as their own target while the
//  Objective-C side reaches them only through NSClassFromString, so this symbol is
//  what keeps the classes inside a dead-stripped binary.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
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
