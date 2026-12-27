//
//  CKFTPServiceViewController.m
//  ContainerKit
//
//  Purpose: the FTP panel - prints the reachable address and credentials, starts and
//  stops the singleton, and confirms before taking the port from another root.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import "CKFTPServiceViewController.h"
#import "CKFTPService.h"
#import "CKImageUtil.h"

@interface CKFTPServiceViewController ()

@property (nonatomic, copy) NSString *rootDirectory;
@property (nonatomic, strong) UITextField *usernameField;
@property (nonatomic, strong) UITextField *passwordField;
@property (nonatomic, strong) UITextField *portField;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *startButton;
@property (nonatomic, assign) BOOL previousNavigationBarHidden;
@property (nonatomic, strong, nullable) NSTimer *statusTicker;

@end

@implementation CKFTPServiceViewController

- (instancetype)initWithRootDirectory:(NSString *)rootDirectory {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _rootDirectory = [rootDirectory copy];
        self.modalPresentationStyle = UIModalPresentationFullScreen;
        self.navigationItem.hidesBackButton = YES;
    }
    return self;
}

- (void)loadView {
    UIColor *orange = [UIColor colorWithRed:1 green:0.5781051517 blue:0 alpha:1];

    UIView *rootView = [[UIView alloc] init];
    rootView.backgroundColor = orange;
    self.view = rootView;

    UITapGestureRecognizer *tapGesture = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(backgroundTapped:)];
    tapGesture.cancelsTouchesInView = NO;
    [rootView addGestureRecognizer:tapGesture];

    UIButton *backButton = [self _buttonWithTitle:@"Back" fontSize:15 action:@selector(backClicked:)];
    [rootView addSubview:backButton];

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = @"FTP";
    titleLabel.textColor = [UIColor blackColor];
    titleLabel.font = [UIFont boldSystemFontOfSize:30];
    titleLabel.textAlignment = NSTextAlignmentCenter;
    [rootView addSubview:titleLabel];

    UILabel *rootTitleLabel = [self _labelWithText:@"Root"];
    [rootView addSubview:rootTitleLabel];

    UILabel *rootValueLabel = [[UILabel alloc] init];
    rootValueLabel.translatesAutoresizingMaskIntoConstraints = NO;
    rootValueLabel.text = _rootDirectory ?: @"";
    rootValueLabel.textColor = [UIColor blackColor];
    rootValueLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    rootValueLabel.numberOfLines = 3;
    rootValueLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [rootView addSubview:rootValueLabel];

    UILabel *usernameLabel = [self _labelWithText:@"Username"];
    [rootView addSubview:usernameLabel];
    _usernameField = [self _textFieldWithText:[CKFTPService defaultUsername] secure:NO keyboard:UIKeyboardTypeDefault];
    [rootView addSubview:_usernameField];

    UILabel *passwordLabel = [self _labelWithText:@"Password"];
    [rootView addSubview:passwordLabel];
    _passwordField = [self _textFieldWithText:[CKFTPService defaultPassword] secure:NO keyboard:UIKeyboardTypeDefault];
    [rootView addSubview:_passwordField];

    UILabel *portLabel = [self _labelWithText:@"Port"];
    [rootView addSubview:portLabel];
    _portField = [self _textFieldWithText:[NSString stringWithFormat:@"%lu", (unsigned long)[CKFTPService defaultPort]]
                                   secure:NO
                                 keyboard:UIKeyboardTypeNumberPad];
    [rootView addSubview:_portField];

    _startButton = [self _buttonWithTitle:@"Start" fontSize:18 action:@selector(startClicked:)];
    [rootView addSubview:_startButton];

    _statusLabel = [[UILabel alloc] init];
    _statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _statusLabel.textColor = [UIColor blackColor];
    _statusLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    _statusLabel.numberOfLines = 0;
    _statusLabel.textAlignment = NSTextAlignmentCenter;
    [rootView addSubview:_statusLabel];

    UILayoutGuide *safeArea = rootView.safeAreaLayoutGuide;
    CGFloat fieldHeight = 42;

    [NSLayoutConstraint activateConstraints:@[
        [backButton.topAnchor constraintEqualToAnchor:safeArea.topAnchor constant:14],
        [backButton.leadingAnchor constraintEqualToAnchor:rootView.leadingAnchor constant:20],
        [backButton.widthAnchor constraintEqualToConstant:70],
        [backButton.heightAnchor constraintEqualToConstant:36],

        [titleLabel.centerYAnchor constraintEqualToAnchor:backButton.centerYAnchor],
        [titleLabel.centerXAnchor constraintEqualToAnchor:rootView.centerXAnchor],
        [titleLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:backButton.trailingAnchor constant:12],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:rootView.trailingAnchor constant:-20],

        [rootTitleLabel.topAnchor constraintEqualToAnchor:backButton.bottomAnchor constant:34],
        [rootTitleLabel.leadingAnchor constraintEqualToAnchor:rootView.leadingAnchor constant:28],
        [rootTitleLabel.trailingAnchor constraintEqualToAnchor:rootView.trailingAnchor constant:-28],

        [rootValueLabel.topAnchor constraintEqualToAnchor:rootTitleLabel.bottomAnchor constant:6],
        [rootValueLabel.leadingAnchor constraintEqualToAnchor:rootTitleLabel.leadingAnchor],
        [rootValueLabel.trailingAnchor constraintEqualToAnchor:rootTitleLabel.trailingAnchor],

        [usernameLabel.topAnchor constraintEqualToAnchor:rootValueLabel.bottomAnchor constant:24],
        [usernameLabel.leadingAnchor constraintEqualToAnchor:rootTitleLabel.leadingAnchor],
        [usernameLabel.trailingAnchor constraintEqualToAnchor:rootTitleLabel.trailingAnchor],

        [_usernameField.topAnchor constraintEqualToAnchor:usernameLabel.bottomAnchor constant:7],
        [_usernameField.leadingAnchor constraintEqualToAnchor:rootTitleLabel.leadingAnchor],
        [_usernameField.trailingAnchor constraintEqualToAnchor:rootTitleLabel.trailingAnchor],
        [_usernameField.heightAnchor constraintEqualToConstant:fieldHeight],

        [passwordLabel.topAnchor constraintEqualToAnchor:_usernameField.bottomAnchor constant:18],
        [passwordLabel.leadingAnchor constraintEqualToAnchor:rootTitleLabel.leadingAnchor],
        [passwordLabel.trailingAnchor constraintEqualToAnchor:rootTitleLabel.trailingAnchor],

        [_passwordField.topAnchor constraintEqualToAnchor:passwordLabel.bottomAnchor constant:7],
        [_passwordField.leadingAnchor constraintEqualToAnchor:rootTitleLabel.leadingAnchor],
        [_passwordField.trailingAnchor constraintEqualToAnchor:rootTitleLabel.trailingAnchor],
        [_passwordField.heightAnchor constraintEqualToConstant:fieldHeight],

        [portLabel.topAnchor constraintEqualToAnchor:_passwordField.bottomAnchor constant:18],
        [portLabel.leadingAnchor constraintEqualToAnchor:rootTitleLabel.leadingAnchor],
        [portLabel.trailingAnchor constraintEqualToAnchor:rootTitleLabel.trailingAnchor],

        [_portField.topAnchor constraintEqualToAnchor:portLabel.bottomAnchor constant:7],
        [_portField.leadingAnchor constraintEqualToAnchor:rootTitleLabel.leadingAnchor],
        [_portField.trailingAnchor constraintEqualToAnchor:rootTitleLabel.trailingAnchor],
        [_portField.heightAnchor constraintEqualToConstant:fieldHeight],

        [_startButton.topAnchor constraintEqualToAnchor:_portField.bottomAnchor constant:28],
        [_startButton.leadingAnchor constraintEqualToAnchor:rootTitleLabel.leadingAnchor],
        [_startButton.trailingAnchor constraintEqualToAnchor:rootTitleLabel.trailingAnchor],
        [_startButton.heightAnchor constraintEqualToConstant:46],

        [_statusLabel.topAnchor constraintEqualToAnchor:_startButton.bottomAnchor constant:18],
        [_statusLabel.leadingAnchor constraintEqualToAnchor:rootTitleLabel.leadingAnchor],
        [_statusLabel.trailingAnchor constraintEqualToAnchor:rootTitleLabel.trailingAnchor],
        [_statusLabel.bottomAnchor constraintLessThanOrEqualToAnchor:safeArea.bottomAnchor constant:-20],
    ]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.previousNavigationBarHidden = self.navigationController.navigationBarHidden;
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    [self _refreshStatus];
    [self _startStatusTicker];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self _stopStatusTicker];
    [self.navigationController setNavigationBarHidden:self.previousNavigationBarHidden animated:animated];
}

- (void)dealloc {
    [_statusTicker invalidate];
}

- (void)_startStatusTicker {
    if (_statusTicker) {
        return;
    }
    // The controller owns the timer and the timer owns this block, so capture self
    // weakly; the ticker is invalidated on disappear and in -dealloc.
    __weak typeof(self) weakSelf = self;
    _statusTicker = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                    repeats:YES
                                                      block:^(NSTimer *timer) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        [strongSelf _refreshStatus];
    }];
}

- (void)_stopStatusTicker {
    [_statusTicker invalidate];
    _statusTicker = nil;
}

- (UIButton *)_buttonWithTitle:(NSString *)title fontSize:(CGFloat)fontSize action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.titleLabel.font = [UIFont boldSystemFontOfSize:fontSize];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    [button setTitleColor:[UIColor colorWithWhite:0.45 alpha:1] forState:UIControlStateDisabled];
    button.layer.borderWidth = 2;
    button.layer.borderColor = [UIColor blackColor].CGColor;
    button.layer.cornerRadius = 8;
    [button setBackgroundImage:[CKImageUtil highlightedBackgroundImageForButton:button color:[UIColor lightGrayColor]]
                      forState:UIControlStateHighlighted];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (UILabel *)_labelWithText:(NSString *)text {
    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = text;
    label.textColor = [UIColor blackColor];
    label.font = [UIFont boldSystemFontOfSize:14];
    return label;
}

- (UITextField *)_textFieldWithText:(NSString *)text secure:(BOOL)secure keyboard:(UIKeyboardType)keyboard {
    UITextField *field = [[UITextField alloc] init];
    field.translatesAutoresizingMaskIntoConstraints = NO;
    field.text = text;
    field.secureTextEntry = secure;
    field.keyboardType = keyboard;
    field.backgroundColor = [UIColor blackColor];
    field.textColor = [UIColor systemGreenColor];
    field.tintColor = [UIColor systemGreenColor];
    field.font = [UIFont boldSystemFontOfSize:17];
    field.layer.cornerRadius = 7;
    field.layer.borderWidth = 1;
    field.layer.borderColor = [UIColor blackColor].CGColor;
    field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 1)];
    field.leftViewMode = UITextFieldViewModeAlways;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    return field;
}

- (NSString *)_availableIPText {
    NSArray<NSString *> *addresses = [CKFTPService availableIPAddresses];
    return addresses.count ? [addresses componentsJoinedByString:@"\n"] : @"No active IPv4 address";
}

- (NSString *)_normalizedRootDirectory {
    return self.rootDirectory.length ? [self.rootDirectory stringByStandardizingPath] : @"";
}

- (void)_setConfigurationFieldsEditable:(BOOL)editable {
    self.usernameField.enabled = editable;
    self.passwordField.enabled = editable;
    self.portField.enabled = editable;
}

- (BOOL)_statusMatchesCurrentRoot:(NSDictionary<NSString *, id> *)status {
    id root = status[@"rootDirectory"];
    if (![root isKindOfClass:[NSString class]]) {
        return NO;
    }
    NSString *normalizedStatusRoot = [(NSString *)root stringByStandardizingPath];
    return normalizedStatusRoot.length && [normalizedStatusRoot isEqualToString:[self _normalizedRootDirectory]];
}

- (IBAction)backgroundTapped:(id)sender {
    [self.view endEditing:YES];
}

- (IBAction)backClicked:(id)sender {
    [self.view endEditing:YES];
    if (self.navigationController && self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
    } else if (self.presentingViewController) {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (IBAction)startClicked:(id)sender {
    [self.view endEditing:YES];

    CKFTPService *service = [CKFTPService sharedService];
    NSDictionary<NSString *, id> *status = [service statusSnapshot];
    BOOL statusMatchesCurrentRoot = [self _statusMatchesCurrentRoot:status];
    if ([service isServingRootDirectory:self.rootDirectory]) {
        [self _showStopConfirmation];
        return;
    }
    if (service.state == CKFTPServiceStateStopping && statusMatchesCurrentRoot) {
        [self _refreshStatus];
        [self _showAlertWithTitle:@"FTP Stopping" message:@"FTP service is stopping. Please try again in a moment."];
        return;
    }

    NSUInteger port = (NSUInteger)[self.portField.text integerValue];
    if (port == 0 || port > UINT16_MAX) {
        [self _showAlertWithTitle:@"Invalid Port" message:@"Port must be between 1 and 65535."];
        return;
    }

    if ([service isRunningForDifferentRootDirectory:self.rootDirectory]) {
        [self _showSwitchRootConfirmationWithPort:port];
        return;
    }

    [self _showStartConfirmationWithPort:port];
}

- (void)_startServiceWithPort:(NSUInteger)port {
    CKFTPService *service = [CKFTPService sharedService];
    if ([service isRunningForDifferentRootDirectory:self.rootDirectory]) {
        [self _showSwitchRootConfirmationWithPort:port];
        [self _refreshStatus];
        return;
    }

    NSError *error = nil;
    BOOL started = [service startWithRootDirectory:self.rootDirectory
                                         username:self.usernameField.text ?: @""
                                         password:self.passwordField.text ?: @""
                                             port:port
                                            error:&error];
    if (!started) {
        [self _showAlertWithTitle:@"FTP Not Started" message:error.localizedDescription ?: @"Unable to start FTP service."];
        [self _refreshStatus];
        return;
    }

    NSDictionary<NSString *, id> *status = [[CKFTPService sharedService] statusSnapshot];
    NSString *message = [NSString stringWithFormat:@"Listening on port %@\nService ID: %@",
                         status[@"port"] ?: @(port),
                         status[@"serviceIdentifier"] ?: @"unknown"];
    [self _showAlertWithTitle:@"FTP Started" message:message];
    [self _refreshStatus];
}

- (void)_refreshStatus {
    CKFTPService *service = [CKFTPService sharedService];
    NSDictionary<NSString *, id> *status = [service statusSnapshot];
    BOOL statusMatchesCurrentRoot = [self _statusMatchesCurrentRoot:status];
    if ((service.state == CKFTPServiceStateRunning || service.state == CKFTPServiceStateStarting) && statusMatchesCurrentRoot) {
        [self _setConfigurationFieldsEditable:NO];
        id runningPort = status[@"port"];
        if ([runningPort respondsToSelector:@selector(stringValue)]) {
            self.portField.text = [runningPort stringValue];
        }
        if ([status[@"username"] isKindOfClass:[NSString class]]) {
            self.usernameField.text = status[@"username"];
        }
        [self.startButton setTitle:@"Stop" forState:UIControlStateNormal];
        self.startButton.enabled = YES;
        self.startButton.layer.borderColor = [UIColor blackColor].CGColor;
        self.statusLabel.textAlignment = NSTextAlignmentLeft;
        self.statusLabel.text = [NSString stringWithFormat:@"Status: %@\nIP(s):\n%@\nPort: %@\nClients: %@\nThread: %@",
                                 status[@"state"] ?: @"running",
                                 [self _availableIPText],
                                 status[@"port"] ?: @"-",
                                 status[@"activeSessionCount"] ?: @0,
                                 status[@"listenerThreadIdentifier"] ?: @"-"];
    } else if (service.state == CKFTPServiceStateStopping && statusMatchesCurrentRoot) {
        [self _setConfigurationFieldsEditable:NO];
        [self.startButton setTitle:@"Start" forState:UIControlStateNormal];
        self.startButton.enabled = NO;
        self.startButton.layer.borderColor = [UIColor colorWithWhite:0.45 alpha:1].CGColor;
        self.statusLabel.textAlignment = NSTextAlignmentCenter;
        self.statusLabel.text = @"Status: stopping";
    } else {
        [self _setConfigurationFieldsEditable:YES];
        [self.startButton setTitle:@"Start" forState:UIControlStateNormal];
        self.startButton.enabled = YES;
        self.startButton.layer.borderColor = [UIColor blackColor].CGColor;
        self.statusLabel.textAlignment = NSTextAlignmentCenter;
        self.statusLabel.text = @"Status: idle";
    }
}

- (void)_showStartConfirmationWithPort:(NSUInteger)port {
    NSString *message = [NSString stringWithFormat:@"Start FTP service for this root on port %lu ?",
                         (unsigned long)port];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Start FTP Service"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    UIAlertAction *cancel = [UIAlertAction actionWithTitle:@"Cancel"
                                                     style:UIAlertActionStyleCancel
                                                   handler:nil];
    UIAlertAction *start = [UIAlertAction actionWithTitle:@"Start"
                                                    style:UIAlertActionStyleDefault
                                                  handler:^(UIAlertAction * _Nonnull action) {
        [self _startServiceWithPort:port];
    }];
    [alert addAction:cancel];
    [alert addAction:start];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)_showSwitchRootConfirmationWithPort:(NSUInteger)port {
    NSDictionary<NSString *, id> *status = [[CKFTPService sharedService] statusSnapshot];
    NSString *activeRoot = [status[@"rootDirectory"] isKindOfClass:[NSString class]] ? status[@"rootDirectory"] : @"-";
    NSString *message = [NSString stringWithFormat:@"FTP service is already running for another root on port %@.\n\nActive root:\n%@\n\nStop it and start this root on port %lu ?",
                         status[@"port"] ?: @"-",
                         activeRoot,
                         (unsigned long)port];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Switch FTP Root"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    UIAlertAction *cancel = [UIAlertAction actionWithTitle:@"Cancel"
                                                     style:UIAlertActionStyleCancel
                                                   handler:nil];
    UIAlertAction *switchRoot = [UIAlertAction actionWithTitle:@"Stop & Start"
                                                         style:UIAlertActionStyleDestructive
                                                       handler:^(UIAlertAction * _Nonnull action) {
        [[CKFTPService sharedService] stop];
        [self _showSwitchingRootStatus];
        [self _startServiceWithPort:port afterDifferentRootStopWithRemainingAttempts:10];
    }];
    [alert addAction:cancel];
    [alert addAction:switchRoot];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)_showStopConfirmation {
    CKFTPService *service = [CKFTPService sharedService];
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
        [self _refreshStatus];
        [self _refreshStatusAfterStopDelayWithRemainingAttempts:6];
    }];
    [alert addAction:cancel];
    [alert addAction:stop];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)_showSwitchingRootStatus {
    [self _setConfigurationFieldsEditable:NO];
    [self.startButton setTitle:@"Start" forState:UIControlStateNormal];
    self.startButton.enabled = NO;
    self.startButton.layer.borderColor = [UIColor colorWithWhite:0.45 alpha:1].CGColor;
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.text = @"Status: switching root";
}

- (void)_startServiceWithPort:(NSUInteger)port afterDifferentRootStopWithRemainingAttempts:(NSUInteger)attempts {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        CKFTPService *service = [CKFTPService sharedService];
        if ([service isServingRootDirectory:self.rootDirectory]) {
            [self _refreshStatus];
            return;
        }
        if ([service isRunningForDifferentRootDirectory:self.rootDirectory]) {
            if (attempts > 1) {
                [self _startServiceWithPort:port afterDifferentRootStopWithRemainingAttempts:attempts - 1];
            } else {
                [self _refreshStatus];
                [self _showAlertWithTitle:@"FTP Not Started" message:@"The previous FTP service is still stopping. Please try again in a moment."];
            }
            return;
        }

        [self _startServiceWithPort:port];
    });
}

- (void)_refreshStatusAfterStopDelayWithRemainingAttempts:(NSUInteger)attempts {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self _refreshStatus];
        if (attempts > 1 && [CKFTPService sharedService].state == CKFTPServiceStateStopping) {
            [self _refreshStatusAfterStopDelayWithRemainingAttempts:attempts - 1];
        }
    });
}

- (void)_showAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
