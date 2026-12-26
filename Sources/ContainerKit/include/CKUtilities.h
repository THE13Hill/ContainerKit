//
//  CKUtilities.h
//  ContainerKit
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
