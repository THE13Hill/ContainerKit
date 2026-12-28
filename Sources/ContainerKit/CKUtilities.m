//
//  CKUtilities.m
//  ContainerKit
//
//  Purpose: plumbing shared by the Objective-C sources - resource bundle resolution
//  across the two SwiftPM targets, name-based class lookup, and the call that keeps
//  the Swift half linked.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import "CKUtilities.h"
#import "CKInfo.h"

/// Defined by the Swift half of the package (`Sources/ContainerKitUI/CKContainerKitUI.swift`).
/// Calling it forces a link-time reference to the Swift classes that the Objective-C code
/// otherwise only reaches through `NSClassFromString`.
extern void CKContainerKitUILink(void);

NSBundle *CKContainerKitBundle(void) {
    static NSBundle *bundle = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CKContainerKitUILink();

        // The catalog lives either inside a real .framework (Xcode framework build, actool
        // compiles it in) or, when the kit is a static SwiftPM library, in the resource bundle
        // SwiftPM copies beside the host executable. Resolve to one of those two, never to the
        // host application bundle: the app is somebody else's bundle and, among other things,
        // carries somebody else's version number.
        NSBundle *ownerBundle = [NSBundle bundleForClass:[CKInfo class]];

        if ([ownerBundle.bundlePath.pathExtension isEqualToString:@"framework"]) {
            NSURL *nested = [ownerBundle URLForResource:@"ContainerKit_ContainerKit"
                                          withExtension:@"bundle"];
            bundle = nested ? [NSBundle bundleWithURL:nested] : ownerBundle;
            return;
        }

        // Static link: the kit's classes are compiled into the host app, so the only object of
        // ours at runtime is the SwiftPM resource bundle.
        for (NSBundle *candidate in @[ownerBundle, [NSBundle mainBundle]]) {
            NSURL *nested = [candidate URLForResource:@"ContainerKit_ContainerKit"
                                        withExtension:@"bundle"];
            if (nested) {
                bundle = [NSBundle bundleWithURL:nested];
                break;
            }
        }

        if (!bundle) {
            // Neither layout found: the host does not carry our resources at all. Leave the
            // result nil so callers see "nothing to load" instead of the app's own bundle.
            NSLog(@"ContainerKit: no ContainerKit_ContainerKit.bundle found; "
                  @"resources and version report unavailable.");
        }
    });
    return bundle;
}

Class CKContainerKitClass(NSString *name) {
    CKContainerKitUILink();

    Class targetClass = NSClassFromString(name);
    if (targetClass) {
        return targetClass;
    }
    // SwiftPM compiles the Swift files into their own module, and an Xcode framework target
    // compiles them into the framework's module; try both spellings before giving up.
    for (NSString *moduleName in @[@"ContainerKitUI", @"ContainerKit"]) {
        targetClass = NSClassFromString([NSString stringWithFormat:@"%@.%@", moduleName, name]);
        if (targetClass) {
            return targetClass;
        }
    }
    return nil;
}

@implementation CKUtilities

+ (nullable id)loadNibClass:(NSString *)name {
    Class targetClass = CKContainerKitClass(name);
    if (targetClass) {
        if ([targetClass isSubclassOfClass:[UITableViewCell class]]) {
            return [[targetClass alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:name];
        }
        return [[targetClass alloc] init];
    }
    return nil;
}

@end
