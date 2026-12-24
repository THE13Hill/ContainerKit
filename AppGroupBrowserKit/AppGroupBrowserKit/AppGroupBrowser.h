//
//  AppGroupBrowser.h
//  AppGroupBrowserKit
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface AppGroupBrowser : UIViewController <UITableViewDelegate, UITableViewDataSource>

@property (nonatomic, assign) BOOL isAppSpace;

/// App Group identifier for shared container (e.g. "group.com.example.app"). Set before presenting when isAppSpace == NO. Ignored when isAppSpace == YES.
@property (nonatomic, copy, nullable) NSString *appGroupIdentifier;

- (void)selecteIndex:(NSInteger)selIndex;

@end

NS_ASSUME_NONNULL_END
