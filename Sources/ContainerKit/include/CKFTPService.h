//
//  CKFTPService.h
//  ContainerKit
//
//  Purpose: public surface of the embedded FTP server - state, limits, credentials,
//  and the singleton the browser panel drives.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString * const CKFTPServiceErrorDomain;

typedef NS_ENUM(NSInteger, CKFTPServiceState) {
    CKFTPServiceStateIdle = 0,
    CKFTPServiceStateStarting,
    CKFTPServiceStateRunning,
    CKFTPServiceStateStopping,
    CKFTPServiceStateFailed
};

FOUNDATION_EXPORT NSString *NSStringFromCKFTPServiceState(CKFTPServiceState state);

@interface CKFTPService : NSObject

@property (nonatomic, assign, readonly) CKFTPServiceState state;
@property (nonatomic, assign, readonly) BOOL isRunning;
@property (nonatomic, copy, readonly, nullable) NSString *serviceIdentifier;
@property (nonatomic, copy, readonly, nullable) NSString *rootDirectory;
@property (nonatomic, copy, readonly, nullable) NSString *username;
@property (nonatomic, assign, readonly) NSUInteger port;
@property (nonatomic, assign, readonly) uint64_t listenerThreadIdentifier;

/// Number of client sessions currently attached, across all control connections.
@property (nonatomic, assign, readonly) NSUInteger activeSessionCount;

+ (instancetype)sharedService;
+ (NSString *)defaultUsername;
+ (NSString *)defaultPassword;
+ (NSUInteger)defaultPort;
+ (NSArray<NSString *> *)availableIPAddresses;

- (BOOL)startWithRootDirectory:(NSString *)rootDirectory
                      username:(NSString *)username
                      password:(NSString *)password
                          port:(NSUInteger)port
                         error:(NSError * _Nullable * _Nullable)error;

- (void)stop;

- (BOOL)isServingRootDirectory:(NSString *)rootDirectory;
- (BOOL)isRunningForDifferentRootDirectory:(NSString *)rootDirectory;

- (NSDictionary<NSString *, id> *)statusSnapshot;

@end

NS_ASSUME_NONNULL_END
