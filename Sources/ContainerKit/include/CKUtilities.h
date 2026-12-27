//
//  CKUtilities.h
//  ContainerKit
//
//  Purpose: resource bundle access and name-based class lookup for the Objective-C
//  sources, both of which have to behave the same in a framework build and under
//  SwiftPM.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Bundle that carries the framework's images (`CKAssets.xcassets`).
///
/// An Xcode framework target compiles the catalog straight into the `.framework`, while
/// SwiftPM copies declared resources into a sibling `ContainerKit_ContainerKit.bundle`.
/// This resolves whichever layout the host app was linked against, so callers never have
/// to care which one they got.
FOUNDATION_EXPORT NSBundle *CKContainerKitBundle(void);

/// Looks a class up by its bare Objective-C name, falling back to the module-qualified
/// spellings the compiler may emit (`ContainerKitUI.X`, `ContainerKit.X`).
FOUNDATION_EXPORT Class _Nullable CKContainerKitClass(NSString *name);

@interface CKUtilities : NSObject

/// Legacy helper: creates a class instance by name.
+ (nullable id)loadNibClass:(NSString *)name;

@end

NS_ASSUME_NONNULL_END
