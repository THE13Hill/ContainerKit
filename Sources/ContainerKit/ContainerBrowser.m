//
//  ContainerBrowser.m
//  ContainerKit
//
//  Purpose: the browser - directory listing, navigation, inline search, and opening
//  the text, image, and FTP screens.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import "ContainerBrowser.h"
#import "CKUtilities.h"
#import "CKBrowserFileCell.h"
#import "CKFTPService.h"
#import "CKFTPServiceViewController.h"
#import "CKImageUtil.h"
#import "CKInfo.h"
// CKSimpleReadingVC is Swift; we instantiate via runtime to avoid importing the generated Swift header (build order).

@interface ContainerBrowser () <UITextFieldDelegate> {

#ifndef KEY_F_NAME
#define KEY_F_NAME    @"KEY_F_NAME"
#endif
#ifndef KEY_F_SIZE
#define KEY_F_SIZE    @"KEY_F_SIZE"
#endif
#ifndef KEY_F_DATE
#define KEY_F_DATE    @"KEY_F_DATE"
#endif
#ifndef KEY_F_DIR_TYPE
#define KEY_F_DIR_TYPE    @"KEY_F_DIR_TYPE"
#endif

    UIButton * closeBtn;
    UITextField * groupSpaceName;
    UIButton * refreshEntryBtn;
    UIButton * ftpEntryBtn;

    UIButton * invertSelBtn;
    UIButton * shareBtn;
    UIButton * tryPreviewBtn;
    UIButton * delBtn;
    UIButton * delFolderBtn;
    
    UIView * topCellRectView;

    UITableView * itemList;
    UIView * itemListHeader;
    UILabel * currentDirLbl;
    UIView * backParentView;
    UIButton * backParentLvl;

    NSMutableArray *_directItems;
    NSString *_currentPath;
    NSString *_currentFolder;
    NSDateFormatter *_dateFormatter;

    NSString *_currentGroupRoot;
    NSMutableSet *_selectedIndiices;
}

- (BOOL)_directoryAllowsWriteProbe:(NSString *)directoryPath;
- (void)_refreshFTPEntryButtonStyle;
- (void)_refreshFTPEntryButtonStyleAfterStopDelayWithRemainingAttempts:(NSUInteger)attempts;

@end

@implementation ContainerBrowser

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    return self;
}

# pragma mark - view setup

- (void)loadView {

    UIView *rootView = [[UIView alloc] init];
    rootView.backgroundColor = [UIColor clearColor];
    rootView.tintColor = [UIColor clearColor];
    self.view = rootView;

    UIView *topBar = [[UIView alloc] init];
    topBar.translatesAutoresizingMaskIntoConstraints = NO;
    topBar.backgroundColor = [UIColor colorWithRed:1 green:0.5781051517 blue:0 alpha:1];
    [rootView addSubview:topBar];

    closeBtn = [self _buttonWithTitle:@"Back" fontSize:15 action:@selector(closeClicked:)];
    [topBar addSubview:closeBtn];

    groupSpaceName = [[UITextField alloc] init];
    groupSpaceName.translatesAutoresizingMaskIntoConstraints = NO;
    groupSpaceName.enabled = YES;
    groupSpaceName.delegate = self;
    groupSpaceName.text = @"";
    groupSpaceName.textAlignment = NSTextAlignmentCenter;
    groupSpaceName.adjustsFontSizeToFitWidth = NO;
    groupSpaceName.font = [UIFont systemFontOfSize:14];
    groupSpaceName.backgroundColor = [UIColor blackColor];
    groupSpaceName.tintColor = [UIColor whiteColor];
    groupSpaceName.textColor = [UIColor systemGreenColor];
    groupSpaceName.inputView = [[UIView alloc] initWithFrame:CGRectZero];
    groupSpaceName.autocorrectionType = UITextAutocorrectionTypeNo;
    groupSpaceName.autocapitalizationType = UITextAutocapitalizationTypeNone;
    [topBar addSubview:groupSpaceName];

    NSString *versionTitle = [NSString stringWithFormat:@"v%@", [CKInfo version]];
    refreshEntryBtn = [self _buttonWithTitle:versionTitle fontSize:13 action:@selector(refreshEntryClicked:)];
    [topBar addSubview:refreshEntryBtn];

    ftpEntryBtn = [self _buttonWithTitle:@"FTP" fontSize:14 action:@selector(ftpClicked:)];
    [topBar addSubview:ftpEntryBtn];

    UIStackView *actionsStack = [[UIStackView alloc] init];
    actionsStack.translatesAutoresizingMaskIntoConstraints = NO;
    actionsStack.axis = UILayoutConstraintAxisHorizontal;
    actionsStack.alignment = UIStackViewAlignmentFill;
    actionsStack.distribution = UIStackViewDistributionFillEqually;
    actionsStack.spacing = 5;
    [topBar addSubview:actionsStack];

    invertSelBtn = [self _buttonWithTitle:@"Invert" fontSize:15 action:@selector(invertClicked:)];
    shareBtn = [self _buttonWithTitle:@"Share" fontSize:15 action:@selector(shareBtnClicked:)];
    tryPreviewBtn = [self _buttonWithTitle:@"Preview" fontSize:15 action:@selector(previewClicked:)];
    delBtn = [self _buttonWithTitle:@"Delete" fontSize:15 action:@selector(deleteClicked:)];
    delFolderBtn = [self _buttonWithTitle:@"DelFdr" fontSize:15 action:@selector(deleteFolderClicked:)];
    shareBtn.enabled = NO;
    tryPreviewBtn.enabled = NO;
    delBtn.enabled = NO;
    delFolderBtn.enabled = NO;

    [actionsStack addArrangedSubview:invertSelBtn];
    [actionsStack addArrangedSubview:shareBtn];
    [actionsStack addArrangedSubview:tryPreviewBtn];
    [actionsStack addArrangedSubview:delBtn];
    [actionsStack addArrangedSubview:delFolderBtn];

    itemList = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    itemList.translatesAutoresizingMaskIntoConstraints = NO;
    itemList.backgroundColor = [UIColor clearColor];
    itemList.separatorStyle = UITableViewCellSeparatorStyleNone;
    itemList.showsHorizontalScrollIndicator = NO;
    itemList.showsVerticalScrollIndicator = NO;
    itemList.sectionIndexColor = [UIColor clearColor];
    itemList.sectionIndexBackgroundColor = [UIColor clearColor];
    itemList.sectionIndexTrackingBackgroundColor = [UIColor clearColor];
    itemList.delegate = self;
    itemList.dataSource = self;
    [itemList registerClass:[CKBrowserFileCell class] forCellReuseIdentifier:@"CKBrowserFileCell"];
    [rootView addSubview:itemList];

    itemListHeader = [[UIView alloc] initWithFrame:CGRectMake(0, 0, [UIScreen mainScreen].bounds.size.width, 85)];
    itemListHeader.backgroundColor = [UIColor clearColor];
    itemListHeader.tintColor = [UIColor clearColor];

    topCellRectView = [[UIView alloc] init];
    topCellRectView.translatesAutoresizingMaskIntoConstraints = NO;
    topCellRectView.backgroundColor = [UIColor clearColor];
    [itemListHeader addSubview:topCellRectView];

    UIImageView *dirIcon = [[UIImageView alloc] initWithImage:[self _imageNamed:@"more_dir_file"]];
    dirIcon.translatesAutoresizingMaskIntoConstraints = NO;
    dirIcon.contentMode = UIViewContentModeScaleAspectFit;
    dirIcon.clipsToBounds = YES;
    [topCellRectView addSubview:dirIcon];

    currentDirLbl = [[UILabel alloc] init];
    currentDirLbl.translatesAutoresizingMaskIntoConstraints = NO;
    currentDirLbl.backgroundColor = [UIColor clearColor];
    currentDirLbl.font = [UIFont boldSystemFontOfSize:15];
    currentDirLbl.textColor = [UIColor colorWithRed:0.7865801454 green:0.9484493136 blue:0.9355281591 alpha:1];
    currentDirLbl.lineBreakMode = NSLineBreakByWordWrapping;
    currentDirLbl.numberOfLines = 2;
    currentDirLbl.minimumScaleFactor = 0.5;
    currentDirLbl.adjustsFontForContentSizeCategory = YES;
    [topCellRectView addSubview:currentDirLbl];

    backParentView = [[UIView alloc] init];
    backParentView.translatesAutoresizingMaskIntoConstraints = NO;
    backParentView.backgroundColor = [UIColor clearColor];
    [topCellRectView addSubview:backParentView];

    backParentLvl = [UIButton buttonWithType:UIButtonTypeCustom];
    backParentLvl.translatesAutoresizingMaskIntoConstraints = NO;
    backParentLvl.backgroundColor = [UIColor clearColor];
    UIImage *backParentImage = [[self _imageNamed:@"close_up"] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    [backParentLvl setImage:backParentImage forState:UIControlStateNormal];
    backParentLvl.imageView.contentMode = UIViewContentModeCenter;
    [backParentLvl addTarget:self action:@selector(backupParentClicked:) forControlEvents:UIControlEventTouchUpInside];
    [backParentView addSubview:backParentLvl];

    [NSLayoutConstraint activateConstraints:@[
        [topBar.topAnchor constraintEqualToAnchor:rootView.topAnchor],
        [topBar.leadingAnchor constraintEqualToAnchor:rootView.leadingAnchor],
        [topBar.trailingAnchor constraintEqualToAnchor:rootView.trailingAnchor],
        [topBar.heightAnchor constraintEqualToConstant:120],

        [closeBtn.topAnchor constraintEqualToAnchor:topBar.topAnchor constant:34],
        [closeBtn.leadingAnchor constraintEqualToAnchor:topBar.leadingAnchor constant:18],
        [closeBtn.widthAnchor constraintEqualToConstant:70],
        [closeBtn.heightAnchor constraintEqualToConstant:36],

        [ftpEntryBtn.topAnchor constraintEqualToAnchor:topBar.topAnchor constant:34],
        [ftpEntryBtn.trailingAnchor constraintEqualToAnchor:topBar.trailingAnchor constant:-18],
        [ftpEntryBtn.widthAnchor constraintEqualToConstant:52],
        [ftpEntryBtn.heightAnchor constraintEqualToConstant:36],

        [refreshEntryBtn.topAnchor constraintEqualToAnchor:topBar.topAnchor constant:34],
        [refreshEntryBtn.trailingAnchor constraintEqualToAnchor:ftpEntryBtn.leadingAnchor constant:-8],
        [refreshEntryBtn.widthAnchor constraintEqualToConstant:58],
        [refreshEntryBtn.heightAnchor constraintEqualToConstant:36],

        [groupSpaceName.topAnchor constraintEqualToAnchor:topBar.topAnchor constant:34],
        [groupSpaceName.leadingAnchor constraintEqualToAnchor:closeBtn.trailingAnchor constant:6],
        [groupSpaceName.trailingAnchor constraintEqualToAnchor:refreshEntryBtn.leadingAnchor constant:-8],
        [groupSpaceName.heightAnchor constraintEqualToConstant:34],

        [actionsStack.topAnchor constraintEqualToAnchor:topBar.topAnchor constant:79],
        [actionsStack.leadingAnchor constraintEqualToAnchor:topBar.leadingAnchor constant:18],
        [actionsStack.trailingAnchor constraintEqualToAnchor:topBar.trailingAnchor constant:-21],
        [actionsStack.heightAnchor constraintEqualToConstant:34],

        [itemList.topAnchor constraintEqualToAnchor:topBar.bottomAnchor],
        [itemList.leadingAnchor constraintEqualToAnchor:rootView.leadingAnchor],
        [itemList.trailingAnchor constraintEqualToAnchor:rootView.trailingAnchor],
        [itemList.bottomAnchor constraintEqualToAnchor:rootView.bottomAnchor],

        [topCellRectView.topAnchor constraintEqualToAnchor:itemListHeader.topAnchor constant:15],
        [topCellRectView.leadingAnchor constraintEqualToAnchor:itemListHeader.leadingAnchor constant:5],
        [topCellRectView.trailingAnchor constraintEqualToAnchor:itemListHeader.trailingAnchor constant:-5],
        [topCellRectView.heightAnchor constraintEqualToConstant:60],

        [dirIcon.leadingAnchor constraintEqualToAnchor:topCellRectView.leadingAnchor constant:6],
        [dirIcon.topAnchor constraintEqualToAnchor:topCellRectView.topAnchor constant:13],
        [dirIcon.widthAnchor constraintEqualToConstant:32],
        [dirIcon.heightAnchor constraintEqualToConstant:31],

        [backParentView.trailingAnchor constraintEqualToAnchor:topCellRectView.trailingAnchor constant:-5],
        [backParentView.topAnchor constraintEqualToAnchor:topCellRectView.topAnchor constant:9],
        [backParentView.widthAnchor constraintEqualToConstant:41],
        [backParentView.heightAnchor constraintEqualToConstant:39],

        [backParentLvl.topAnchor constraintEqualToAnchor:backParentView.topAnchor],
        [backParentLvl.leadingAnchor constraintEqualToAnchor:backParentView.leadingAnchor],
        [backParentLvl.trailingAnchor constraintEqualToAnchor:backParentView.trailingAnchor],
        [backParentLvl.bottomAnchor constraintEqualToAnchor:backParentView.bottomAnchor],

        [currentDirLbl.topAnchor constraintEqualToAnchor:topCellRectView.topAnchor constant:9],
        [currentDirLbl.leadingAnchor constraintEqualToAnchor:topCellRectView.leadingAnchor constant:40],
        [currentDirLbl.trailingAnchor constraintEqualToAnchor:backParentView.leadingAnchor],
        [currentDirLbl.heightAnchor constraintEqualToConstant:39]
    ]];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    [self _setupVars];
    [self _setupUI];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    CGRect headerFrame = itemListHeader.frame;
    CGFloat width = itemList.bounds.size.width > 0 ? itemList.bounds.size.width : self.view.bounds.size.width;
    if (fabs(headerFrame.size.width - width) > 0.5 || fabs(headerFrame.size.height - 85) > 0.5) {
        headerFrame.size.width = width;
        headerFrame.size.height = 85;
        itemListHeader.frame = headerFrame;
        [itemListHeader setNeedsLayout];
        [itemListHeader layoutIfNeeded];
        itemList.tableHeaderView = itemListHeader;
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear: animated];

    // Either back from the FTP panel or back from a preview: the sandbox may have changed on disk
    // while the browser was away (serving uploads is the point of that panel), so re-read the
    // folder on screen instead of trusting the listing cached before we left.
    if (_currentPath.length > 0) {
        [self _reloadCurrentFolder];
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear: animated];
    [self _refreshFTPEntryButtonStyle];
}

# pragma mark - UI Actions

- (IBAction)closeClicked:(id)sender {
    [self close];
}

- (IBAction)refreshEntryClicked:(id)sender {

    if (_isAppSpace) {
        groupSpaceName.text = @"Document Directory";
        [self _cleanListItems];

        NSString *documentFilePath = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) lastObject];
        _currentGroupRoot = documentFilePath;
        _currentPath = [documentFilePath copy];
        _currentFolder = [[_currentPath lastPathComponent] copy];
        currentDirLbl.text = _currentFolder;

        [self _loadFilesFromRoot:_currentPath];

        [itemList reloadData];

    } else {
        NSString *groupId = _appGroupIdentifier.length ? _appGroupIdentifier : @"";
        groupSpaceName.text = groupId;
        if (groupId.length) {

            [self _cleanListItems];

            NSFileManager *fileManager = [NSFileManager defaultManager];
            NSURL *containerUrl = [fileManager containerURLForSecurityApplicationGroupIdentifier:groupId];

            _currentGroupRoot = [containerUrl path];

            _currentPath = [_currentGroupRoot copy];

            _currentFolder = [[_currentPath lastPathComponent] copy];
            currentDirLbl.text = _currentFolder;

            [self _loadFilesFromRoot:_currentPath];

            [itemList reloadData];
        }
    }

    [self _refreshFTPEntryButtonStyle];
}

- (IBAction)ftpClicked:(id)sender {

    if (!_currentGroupRoot.length) {
        [self refreshEntryClicked:refreshEntryBtn];
    }

    CKFTPService *service = [CKFTPService sharedService];
    if ([service isServingRootDirectory:_currentGroupRoot]) {
        NSDictionary<NSString *, id> *status = [service statusSnapshot];
        NSString *message = [NSString stringWithFormat:@"FTP service is running on port %@.\nStop it now ?",
                             status[@"port"] ?: @"-"];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Stop FTP Service"
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        UIAlertAction *cancel = [UIAlertAction actionWithTitle:@"Cancel"
                                                         style:UIAlertActionStyleCancel
                                                       handler:nil];
        UIAlertAction *stop = [UIAlertAction actionWithTitle:@"Stop"
                                                       style:UIAlertActionStyleDestructive
                                                     handler:^(UIAlertAction * _Nonnull action) {
            [[CKFTPService sharedService] stop];
            [self _refreshFTPEntryButtonStyle];
            [self _refreshFTPEntryButtonStyleAfterStopDelayWithRemainingAttempts:6];
        }];
        [alert addAction:cancel];
        [alert addAction:stop];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }

    BOOL isDirectory = NO;
    BOOL rootExists = [[NSFileManager defaultManager] fileExistsAtPath:_currentGroupRoot isDirectory:&isDirectory];
    BOOL validRoot = _currentGroupRoot.length
        && rootExists
        && isDirectory
        && [self _directoryAllowsWriteProbe:_currentGroupRoot];
    if (!validRoot) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"FTP Unavailable"
                                                                       message:@"The browser root is not a writable directory."
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }

    CKFTPServiceViewController *ftpVC = [[CKFTPServiceViewController alloc] initWithRootDirectory:_currentGroupRoot];
    if (self.navigationController) {
        [self.navigationController pushViewController:ftpVC animated:YES];
    } else {
        ftpVC.modalPresentationStyle = UIModalPresentationFullScreen;
        [self presentViewController:ftpVC animated:YES completion:nil];
    }
}

- (IBAction)invertClicked:(id)sender {

    NSMutableSet *temp = [self _allCurrentFolderFilesIndices];
    [temp minusSet:_selectedIndiices];

    [_selectedIndiices setSet:[temp copy]];

    [itemList reloadData];
    [self _checkAvailableActions];
}

- (IBAction)shareBtnClicked:(id)sender {

    [self _shareSelectedFiles];
}

- (IBAction)previewClicked:(id)sender {

    @try {

        NSNumber *idx = [_selectedIndiices anyObject];
        if (idx) {

            NSDictionary *dict = [_directItems objectAtIndex:[idx unsignedIntegerValue]];
            NSString *fName = [dict objectForKey:KEY_F_NAME];
            NSString *fPath = [_currentPath stringByAppendingFormat:@"/%@", fName];

            if ([[NSFileManager defaultManager] isReadableFileAtPath:fPath]) {

                if ([CKBrowserFileCell maybeTextFilename:fPath]) {

                    [self _previewAction:fPath];
                }
                else if ([CKBrowserFileCell maybeImageFilename:fPath]) {

                    [self _previewImageAction:fPath];
                }
                else {

                    UIAlertAction *cancel = [UIAlertAction actionWithTitle:@"Cancel"
                                                                     style:UIAlertActionStyleCancel
                                                                   handler:^(UIAlertAction * _Nonnull action) { }];
                    UIAlertAction *action = [UIAlertAction actionWithTitle:@"Try Reading"
                                                                     style:UIAlertActionStyleDestructive
                                                                   handler:^(UIAlertAction * _Nonnull action) {
                        [self _previewAction:fPath];
                    }];

                    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Unknown File Type"
                                                                                   message:@"This file may not be TXT-based file, still wanna open ?"
                                                                            preferredStyle:UIAlertControllerStyleAlert];
                    [alert addAction:cancel];
                    [alert addAction:action];
                    [self presentViewController:alert animated:NO completion:^{ }];
                }
            }
        }

    } @catch (NSException *exception) {

    } @finally {

        [_selectedIndiices removeAllObjects];
        [itemList reloadData];
        [self _checkAvailableActions];
    }
}

- (IBAction)deleteClicked:(id)sender {

    UIAlertAction *cancel = [UIAlertAction actionWithTitle:@"Cancel"
                                                     style:UIAlertActionStyleCancel
                                                   handler:^(UIAlertAction * _Nonnull action) { }];
    UIAlertAction *action = [UIAlertAction actionWithTitle:@"Remove"
                                                     style:UIAlertActionStyleDestructive
                                                   handler:^(UIAlertAction * _Nonnull action) {

        NSFileManager *fileMgr = [NSFileManager defaultManager];
        for (NSNumber *idx in self->_selectedIndiices) {

            NSDictionary *dict = [self->_directItems objectAtIndex:[idx unsignedIntegerValue]];
            if (dict) {
                NSString *fName = [dict objectForKey:KEY_F_NAME];
                NSString *fPath = [self->_currentPath stringByAppendingFormat:@"/%@", fName];

                if ([fileMgr fileExistsAtPath:fPath]) {
                    [fileMgr removeItemAtPath:fPath error:nil];
                }
            }
        }

        [self _reloadCurrentFolder];
    }];

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Removing File(s)"
                                                                   message:@"Are you sure ?"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:cancel];
    [alert addAction:action];
    [self presentViewController:alert animated:NO completion:^{ }];
}

- (IBAction)deleteFolderClicked:(id)sender {

    UIAlertAction *cancel = [UIAlertAction actionWithTitle:@"Cancel"
                                                     style:UIAlertActionStyleCancel
                                                   handler:^(UIAlertAction * _Nonnull action) { }];
    UIAlertAction *action = [UIAlertAction actionWithTitle:@"Remove"
                                                     style:UIAlertActionStyleDestructive
                                                   handler:^(UIAlertAction * _Nonnull action) {

        NSString *tempPath = self->_currentPath;
        @try {
            [[NSFileManager defaultManager] removeItemAtPath:tempPath error:nil];
            [self _backupParentPath];
        } @catch (NSException *exception) {
            
        } @finally {
            
        }
    }];

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Removing Folder"
                                                                   message:@"Are you sure ?"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:cancel];
    [alert addAction:action];
    [self presentViewController:alert animated:NO completion:^{ }];
}

- (IBAction)backupParentClicked:(id)sender {

    [self _backupParentPath];
}

- (BOOL)textField:(UITextField *)textField shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
    if (textField == groupSpaceName) {
        return NO;
    }
    return YES;
}

- (void)close {
    if (self.navigationController) {
        [self.navigationController popViewControllerAnimated:YES];
    }
    if (self.presentingViewController) {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (BOOL)_directoryAllowsWriteProbe:(NSString *)directoryPath {

    if (!directoryPath.length) {
        return NO;
    }

    NSString *probeName = [NSString stringWithFormat:@".ck_ftp_write_probe_%@", [[NSUUID UUID] UUIDString]];
    NSString *probePath = [directoryPath stringByAppendingPathComponent:probeName];
    NSFileManager *fileManager = [NSFileManager defaultManager];
    BOOL created = [fileManager createDirectoryAtPath:probePath
                          withIntermediateDirectories:NO
                                           attributes:nil
                                                error:nil];
    if (created) {
        [fileManager removeItemAtPath:probePath error:nil];
    }
    return created;
}


# pragma mark - private

- (UIButton *)_buttonWithTitle:(NSString *)title fontSize:(CGFloat)fontSize action:(SEL)action {

    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    button.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    button.titleLabel.font = [UIFont boldSystemFontOfSize:fontSize];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitle:title forState:UIControlStateDisabled];
    [button setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    [button setTitleColor:[UIColor colorWithWhite:0.6666666667 alpha:1] forState:UIControlStateDisabled];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (UIImage *)_imageNamed:(NSString *)name {

    NSBundle *bundle = CKContainerKitBundle();
    return [UIImage imageNamed:name inBundle:bundle compatibleWithTraitCollection:nil];
}

- (void)_setupUI {
    self.title = @"共享空间";

    UIColor *highlightColor = [UIColor lightGrayColor];

    closeBtn.layer.borderWidth = 2;
    closeBtn.layer.borderColor = [UIColor blackColor].CGColor;
    closeBtn.layer.cornerRadius = 8;
    [closeBtn setBackgroundImage:[CKImageUtil highlightedBackgroundImageForButton:closeBtn color:highlightColor]
          forState:UIControlStateHighlighted];
    
    topCellRectView.layer.borderWidth = 0.5;
    topCellRectView.layer.borderColor = [UIColor cyanColor].CGColor;
    topCellRectView.layer.cornerRadius = 5;
    
    refreshEntryBtn.layer.borderColor = [UIColor blackColor].CGColor;
    refreshEntryBtn.layer.borderWidth = 2;
    refreshEntryBtn.layer.cornerRadius = 8;
    [refreshEntryBtn setBackgroundImage:[CKImageUtil highlightedBackgroundImageForButton:refreshEntryBtn color:highlightColor]
                 forState:UIControlStateHighlighted];

    ftpEntryBtn.layer.borderColor = [UIColor blackColor].CGColor;
    ftpEntryBtn.layer.borderWidth = 2;
    ftpEntryBtn.layer.cornerRadius = 8;
    [self _refreshFTPEntryButtonStyle];
    
    invertSelBtn.layer.borderColor = [UIColor blackColor].CGColor;
    invertSelBtn.layer.borderWidth = 2;
    invertSelBtn.layer.cornerRadius = 5;
    
    shareBtn.layer.borderColor = [UIColor lightGrayColor].CGColor;
    shareBtn.layer.borderWidth = 2;
    shareBtn.layer.cornerRadius = 5;
    
    tryPreviewBtn.layer.borderColor = [UIColor lightGrayColor].CGColor;
    tryPreviewBtn.layer.borderWidth = 2;
    tryPreviewBtn.layer.cornerRadius = 5;
    
    delBtn.layer.borderColor = [UIColor lightGrayColor].CGColor;
    delBtn.layer.borderWidth = 2;
    delBtn.layer.cornerRadius = 5;
    
    delFolderBtn.layer.borderColor = [UIColor lightGrayColor].CGColor;
    delFolderBtn.layer.borderWidth = 2;
    delFolderBtn.layer.cornerRadius = 5;
    
    [invertSelBtn setBackgroundImage:[CKImageUtil highlightedBackgroundImageForButton:invertSelBtn color:highlightColor]
              forState:UIControlStateHighlighted];
    [ftpEntryBtn setBackgroundImage:[CKImageUtil highlightedBackgroundImageForButton:ftpEntryBtn color:highlightColor]
             forState:UIControlStateHighlighted];
    [shareBtn setBackgroundImage:[CKImageUtil highlightedBackgroundImageForButton:shareBtn color:highlightColor]
          forState:UIControlStateHighlighted];
    [tryPreviewBtn setBackgroundImage:[CKImageUtil highlightedBackgroundImageForButton:tryPreviewBtn color:highlightColor]
               forState:UIControlStateHighlighted];
    [delBtn setBackgroundImage:[CKImageUtil highlightedBackgroundImageForButton:delBtn color:highlightColor]
        forState:UIControlStateHighlighted];
    [delFolderBtn setBackgroundImage:[CKImageUtil highlightedBackgroundImageForButton:delFolderBtn color:highlightColor]
              forState:UIControlStateHighlighted];

    [self.view setBackgroundColor:[UIColor colorWithRed:(0x10 / (CGFloat)0xFF) green:(0x10 / (CGFloat)0xFF) blue:(0x2b / (CGFloat)0xFF) alpha:1]];

}

- (void)_refreshFTPEntryButtonStyle {

    UIColor *titleColor = [[CKFTPService sharedService] isServingRootDirectory:_currentGroupRoot]
        ? [UIColor systemGreenColor]
        : [UIColor blackColor];
    [ftpEntryBtn setTitleColor:titleColor forState:UIControlStateNormal];
}

- (void)_refreshFTPEntryButtonStyleAfterStopDelayWithRemainingAttempts:(NSUInteger)attempts {

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self _refreshFTPEntryButtonStyle];
        if (attempts > 1 && [CKFTPService sharedService].state == CKFTPServiceStateStopping) {
            [self _refreshFTPEntryButtonStyleAfterStopDelayWithRemainingAttempts:attempts - 1];
        }
    });
}

- (void)_setupVars {

    if (_dateFormatter) {
        _dateFormatter = nil;
    }
    _dateFormatter = [[NSDateFormatter alloc] init];
    [_dateFormatter setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
    [_dateFormatter setLocale:[NSLocale localeWithLocaleIdentifier:@"en_US"]];

    if (_directItems) {
        [_directItems removeAllObjects];
        _directItems = nil;
    }

    _directItems = [[NSMutableArray alloc] init];
    _selectedIndiices = [[NSMutableSet alloc] init];

    [self refreshEntryClicked:refreshEntryBtn];
}


- (void)_cleanListItems {

    if (_directItems) {
        [_directItems removeAllObjects];
    }
}

- (void)_loadFilesFromRoot:(NSString *)rootPath {

    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSArray *originItems = [fileManager contentsOfDirectoryAtPath:rootPath error:nil];

    if (originItems) {

        [self _cleanListItems];

        NSArray *fileItems = [originItems sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
        NSMutableArray *tempFolders = [NSMutableArray array];
        NSMutableArray *tempFiles = [NSMutableArray array];

        [itemList setTableHeaderView:itemListHeader];

        if ([rootPath isEqualToString:_currentGroupRoot]) {
            [backParentView setHidden:YES];
        }
        else {
            [backParentView setHidden:NO];
        }

        for (NSString *fName in fileItems) {

            NSMutableDictionary *dict = [NSMutableDictionary dictionary];

            [dict setObject:fName forKey:KEY_F_NAME];
            NSString *probePath = [rootPath stringByAppendingFormat:@"/%@",fName];
            NSDictionary *fileAttributes = [fileManager attributesOfItemAtPath:probePath error:nil];

            if (fileAttributes != nil) {

                NSNumber *fileSize;
                NSDate *fileModDate;

                if ((fileSize = [fileAttributes objectForKey:NSFileSize])) {
                    [dict setObject:fileSize forKey:KEY_F_SIZE];
                }

                if ((fileModDate = [fileAttributes objectForKey:NSFileModificationDate])) {
                    [dict setObject:fileModDate forKey:KEY_F_DATE];
                }

                if ([fileAttributes objectForKey:NSFileType] == NSFileTypeDirectory) {
                    [dict setObject:@(YES) forKey:KEY_F_DIR_TYPE];
                    [tempFolders addObject:dict];
                }
                else {
                    [dict setObject:@(NO) forKey:KEY_F_DIR_TYPE];
                    [tempFiles addObject:dict];
                }
            }
            else {
                NSLog(@"+++++++ Path (%@) is invalid.", probePath);
            }
        }
        [_directItems addObjectsFromArray:tempFolders];
        [_directItems addObjectsFromArray: [tempFiles.reverseObjectEnumerator allObjects]];
    }
}

- (NSString *)_regularSize:(NSNumber *)fSize {

    NSString *result = nil;
    unsigned long long length = [fSize unsignedLongLongValue];

    if (length <= 1024) {
        result = [NSString stringWithFormat:@"%qi Byte", length];
    }
    else if (length <= 1024 * 1024) {
        double lenInKilo = length / 1024.0;
        result = [NSString stringWithFormat:@"%.2f KB", lenInKilo];
    }
    else {
        double lenInMega = length / (1024 * 1024.0);
        result = [NSString stringWithFormat:@"%.2f MB", lenInMega];
    }

    return result;
}


- (void)_previewAction:(NSString *)fPath {

    NSData *data = [NSData dataWithContentsOfFile:fPath];
    NSString *readStr = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (readStr) {
        Class swiftClass = CKContainerKitClass(@"CKSimpleReadingVC");
        if (swiftClass) {
            id textVC = [[swiftClass alloc] performSelector:@selector(initWithOriginalText:editable:) withObject:readStr withObject:@YES];
            if (textVC) {
                [self presentViewController:textVC animated:NO completion:^{ }];
            }
        }
    }
}

- (void)_previewImageAction:(NSString *)fPath {

    Class swiftClass = CKContainerKitClass(@"CKSimpleImageVC");
    if (swiftClass) {
        id imgVC = [[swiftClass alloc] performSelector:@selector(initWithImageFilePath:) withObject:fPath];
        if (imgVC) {
            [self presentViewController:imgVC animated:NO completion:^{ }];
        }
    }
}


- (void)_forwardToFolder:(NSString *)folder {

    if ([_currentPath length] > 0
        && [_currentFolder length] > 0) {

        _currentPath = [[_currentPath stringByAppendingFormat:@"/%@", folder] copy];
        _currentFolder = [folder copy];

        [self _reloadCurrentFolder];
    }
}

- (void)_backupParentPath {

    if ([_currentPath length]) {

        _currentPath = [[_currentPath stringByDeletingLastPathComponent] copy];
        _currentFolder = [[_currentPath lastPathComponent] copy];

        [self _reloadCurrentFolder];
    }
}


- (void)_reloadCurrentFolder {

    [_selectedIndiices removeAllObjects];

    [self _loadFilesFromRoot:_currentPath];
    currentDirLbl.text = _currentFolder;

    [self _checkAvailableActions];

    [itemList reloadData];
}

- (void)_checkAvailableActions {

    if ([_selectedIndiices count] <= 0) {

        [shareBtn setEnabled:NO];
        shareBtn.layer.borderColor = [UIColor lightGrayColor].CGColor;

        [tryPreviewBtn setEnabled:NO];
        tryPreviewBtn.layer.borderColor = [UIColor lightGrayColor].CGColor;

        [delBtn setEnabled:NO];
        delBtn.layer.borderColor = [UIColor lightGrayColor].CGColor;
    }
    else if ([_selectedIndiices count] == 1) {

        [shareBtn setEnabled:YES];
        shareBtn.layer.borderColor = [UIColor blackColor].CGColor;

        [tryPreviewBtn setEnabled:YES];
        tryPreviewBtn.layer.borderColor = [UIColor blackColor].CGColor;

        [delBtn setEnabled:YES];
        delBtn.layer.borderColor = [UIColor blackColor].CGColor;
    }
    else {
        [shareBtn setEnabled:YES];
        shareBtn.layer.borderColor = [UIColor blackColor].CGColor;

        [tryPreviewBtn setEnabled:NO];
        tryPreviewBtn.layer.borderColor = [UIColor lightGrayColor].CGColor;

        [delBtn setEnabled:YES];
        delBtn.layer.borderColor = [UIColor blackColor].CGColor;
    }

    if ([[self _allCurrentFolderFilesIndices] count] > 0) {

        [invertSelBtn setEnabled:YES];
        invertSelBtn.layer.borderColor = [UIColor blackColor].CGColor;
        [delFolderBtn setEnabled:NO];
        delFolderBtn.layer.borderColor = [UIColor lightGrayColor].CGColor;
    }
    else {
        [invertSelBtn setEnabled:NO];
        invertSelBtn.layer.borderColor = [UIColor lightGrayColor].CGColor;

        if ([_directItems count] > 0) {

            [delFolderBtn setEnabled:NO];
            delFolderBtn.layer.borderColor = [UIColor lightGrayColor].CGColor;
        }
        else {
            [delFolderBtn setEnabled:YES];
            delFolderBtn.layer.borderColor = [UIColor blackColor].CGColor;
        }
    }
}

- (NSMutableSet *)_allCurrentFolderFilesIndices {

    NSMutableSet *result = [[NSMutableSet alloc] init];
    for (int i = 0; i < _directItems.count; ++ i) {

        NSDictionary *dict = [_directItems objectAtIndex:i];
        if (dict != nil && [dict objectForKey:KEY_F_DIR_TYPE] != nil) {

            if (![[dict objectForKey:KEY_F_DIR_TYPE] boolValue]) {
                [result addObject:[NSNumber numberWithInteger:i]];
            }
        }
    }
    return result;
}


- (void)_shareSelectedFiles {

    NSMutableArray *activityItems = [NSMutableArray array];

    NSString *textToShare = @"GP导出";
    [activityItems addObject:textToShare];

    for (NSNumber *idx in _selectedIndiices) {

        NSDictionary *dict = [_directItems objectAtIndex:[idx unsignedIntegerValue]];
        NSString *fName = [dict objectForKey:KEY_F_NAME];
        NSString *fPath = [_currentPath stringByAppendingFormat:@"/%@", fName];
        NSURL *fUrl = [NSURL fileURLWithPath:fPath];

        if (fUrl) {
            [activityItems addObject:fUrl];
        }
    }

    UIActivityViewController *activityVC = [[UIActivityViewController alloc] initWithActivityItems:activityItems applicationActivities:nil];
    if ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPhone) {
        [self presentViewController:activityVC animated:YES completion:nil];
    } else {
#if __IPHONE_OS_VERSION_MIN_REQUIRED < __IPHONE_9_0
        UIPopoverController *popup = [[UIPopoverController alloc] initWithContentViewController:activityVC];
        [popup presentPopoverFromRect:CGRectMake(self.view.frame.size.width/2, self.view.frame.size.height, 0, 0)
                               inView:self.view permittedArrowDirections:UIPopoverArrowDirectionAny animated:YES];
#else
        activityVC.modalPresentationStyle = 5; // UIModalPresentationStylePopover
        activityVC.popoverPresentationController.sourceView = self.view;
        activityVC.popoverPresentationController.sourceRect = CGRectMake(self.view.frame.size.width/2, self.view.frame.size.height, 0, 0);
        [self presentViewController:activityVC animated:YES completion:nil];
#endif
    }
}

# pragma mark - public

- (void) selecteIndex: (NSInteger) selIndex {
    if (_directItems.count <= selIndex) {
        return;
    }
    NSDictionary *fileItem = [_directItems objectAtIndex: selIndex];

    NSNumber *fileDirType = [fileItem objectForKey:KEY_F_DIR_TYPE];
    NSString *fileName = [fileItem objectForKey:KEY_F_NAME];

    if (fileDirType) {
        if ([fileDirType boolValue]) {

            [self _forwardToFolder:fileName];
        }
        else {

            NSNumber *index = [NSNumber numberWithUnsignedInteger:selIndex];

            if ([_selectedIndiices containsObject:index]) {
                [_selectedIndiices removeObject:index];
            }
            else {
                [_selectedIndiices addObject:index];
            }

            [itemList reloadData];
            [self _checkAvailableActions];
        }
    }
}


# pragma mark - UITableViewProtocol

- (nonnull UITableViewCell *)tableView:(nonnull UITableView *)tableView cellForRowAtIndexPath:(nonnull NSIndexPath *)indexPath {

    CKBrowserFileCell *cell = [tableView dequeueReusableCellWithIdentifier:@"CKBrowserFileCell"];
    if (!cell) {
        cell = [[CKBrowserFileCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"CKBrowserFileCell"];
    }

    NSDictionary *fileItem = [_directItems objectAtIndex:indexPath.row];

    NSNumber *fileDirType;
    NSString *fileName;
    NSNumber *fileSize;
    NSDate *fileModDate;

    if ((fileName = [fileItem objectForKey:KEY_F_NAME])) {
        [cell setItemNameStr:fileName];
    }

    if ((fileSize = [fileItem objectForKey:KEY_F_SIZE])) {
        NSString *sizeStr = [self _regularSize:fileSize];
        [cell setItemSizeStr:sizeStr];
    }

    if ((fileModDate = [fileItem objectForKey:KEY_F_DATE])) {
        NSString *dateStr = [_dateFormatter stringFromDate:fileModDate];
        [cell setItemDateStr:dateStr];
    }

    if ((fileDirType = [fileItem objectForKey:KEY_F_DIR_TYPE])) {
        [cell setItemFolderType:[fileDirType boolValue]];
    }

    NSNumber *selIdx = [NSNumber numberWithInteger:indexPath.row];
    [cell customSetSelected:[_selectedIndiices containsObject:selIdx]];


    return cell;
}

- (NSInteger)tableView:(nonnull UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [_directItems count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {

    return 70;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {

    [tableView deselectRowAtIndexPath:indexPath animated:NO];

    [self selecteIndex: indexPath.row];
}


@end
