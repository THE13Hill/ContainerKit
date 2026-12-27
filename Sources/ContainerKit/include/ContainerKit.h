//
//  ContainerKit.h
//  ContainerKit
//
//  Purpose: umbrella header. Import this header, or the module, to reach the public
//  API; the rest of include/ is supporting surface.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import <Foundation/Foundation.h>

//! Project version number for ContainerKit.
FOUNDATION_EXPORT double ContainerKitVersionNumber;

//! Project version string for ContainerKit.
FOUNDATION_EXPORT const unsigned char ContainerKitVersionString[];

// Quoted so the same umbrella header works both inside the .framework and inside a SwiftPM
// module map, where the headers are addressed relative to this directory.
#import "ContainerBrowser.h"
#import "CKBrowserFileCell.h"
#import "CKFTPService.h"
#import "CKFTPServiceViewController.h"
#import "CKImageUtil.h"
#import "CKInfo.h"
#import "CKUtilities.h"
