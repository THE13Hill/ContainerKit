//
//  ContainerBrowser.h
//  ContainerKit
//
//  Purpose: the public entry point - a view controller that lists an app sandbox or
//  an App Group container.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface ContainerBrowser : UIViewController <UITableViewDelegate, UITableViewDataSource>

@property (nonatomic, assign) BOOL isAppSpace;

/// App Group identifier for shared container (e.g. "group.com.example.app"). Set before presenting when isAppSpace == NO. Ignored when isAppSpace == YES.
@property (nonatomic, copy, nullable) NSString *appGroupIdentifier;

- (void)selecteIndex:(NSInteger)selIndex;

@end

NS_ASSUME_NONNULL_END
