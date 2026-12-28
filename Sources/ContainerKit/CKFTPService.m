//
//  CKFTPService.m
//  ContainerKit
//
//  Purpose: the embedded binary FTP server - a BSD socket listener, one detached
//  thread per control connection, a private passive data socket per session, and the
//  reply vocabulary every handler answers with.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import "CKFTPService.h"

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

NSString * const CKFTPServiceErrorDomain = @"com.example.ContainerKit.FTPService";

static const NSUInteger CKFTPMaxCommandLength = 8192;
static const NSUInteger CKFTPMaxConcurrentSessions = 5;
static const int CKFTPDataConnectionWaitMilliseconds = 5000;

typedef NS_ENUM(NSInteger, CKFTPServiceErrorCode) {
    CKFTPServiceErrorAlreadyRunning = 1,
    CKFTPServiceErrorInvalidRoot,
    CKFTPServiceErrorInvalidCredentials,
    CKFTPServiceErrorInvalidPort,
    CKFTPServiceErrorPortInUse,
    CKFTPServiceErrorSocket
};

#pragma mark - Protocol vocabulary

// Reply codes from RFC 959, plus 227/229 from RFC 2428. Each name says what the code
// tells the client rather than repeating the number, and the numbers live here only.
#define CODE_SERVICE_READY          220 // greeting, service available
#define CODE_CLOSING_CONTROL        221 // goodbye, control connection closing
#define CODE_COMMAND_OK             200 // command understood, nothing to add
#define CODE_FEATURES               211 // FEAT response
#define CODE_FILE_STATUS            213 // SIZE / MDTM payload
#define CODE_SYSTEM_TYPE            215 // SYST payload
#define CODE_FILE_READY             150 // about to open the data connection
#define CODE_CLOSING_DATA           226 // transfer done, data connection closing
#define CODE_PASSIVE_MODE           227 // PASV, h1,h2,h3,h4,p1,p2
#define CODE_EXTENDED_PASSIVE_MODE  229 // EPSV, |||port|
#define CODE_LOGGED_IN              230 // PASS accepted
#define CODE_FILE_ACTION_OK         250 // CWD / DELE / MKD / RMD done
#define CODE_PATHNAME_CREATED       257 // PWD / MKD payload
#define CODE_NEED_PASSWORD          331 // USER accepted, send PASS
#define CODE_NEED_MORE_INFO         350 // RNFR accepted, send RNTO
#define CODE_SERVICE_UNAVAILABLE    421 // shutting down or at the session cap
#define CODE_CANT_OPEN_DATA         425 // no usable data connection
#define CODE_TRANSFER_ABORTED       426 // data connection died mid transfer
#define CODE_LOCAL_ERROR            451 // request aborted by a local failure
#define CODE_OPTION_UNSUPPORTED     501 // OPTS named an option this server does not know
#define CODE_NOT_IMPLEMENTED        502 // unknown command
#define CODE_BAD_SEQUENCE           503 // command out of order
#define CODE_UNSUPPORTED_PARAMETER  504 // parameter we do not support
#define CODE_NOT_LOGGED_IN          530 // authentication required, or failed
#define CODE_FILE_UNAVAILABLE       550 // path rejected by the file system

// Command verbs. The parser upper-cases a line before comparing, so these are upper case
// as well, and call sites never spell a verb again.
static NSString * const CMD_USER = @"USER";
static NSString * const CMD_PASS = @"PASS";
static NSString * const CMD_QUIT = @"QUIT";
static NSString * const CMD_NOOP = @"NOOP";
static NSString * const CMD_SYST = @"SYST";
static NSString * const CMD_FEAT = @"FEAT";
static NSString * const CMD_PWD = @"PWD";
static NSString * const CMD_XPWD = @"XPWD";
static NSString * const CMD_CWD = @"CWD";
static NSString * const CMD_CDUP = @"CDUP";
static NSString * const CMD_TYPE = @"TYPE";
static NSString * const CMD_MODE = @"MODE";
static NSString * const CMD_STRU = @"STRU";
static NSString * const CMD_PASV = @"PASV";
static NSString * const CMD_EPSV = @"EPSV";
static NSString * const CMD_LIST = @"LIST";
static NSString * const CMD_NLST = @"NLST";
static NSString * const CMD_RETR = @"RETR";
static NSString * const CMD_STOR = @"STOR";
static NSString * const CMD_APPE = @"APPE";
static NSString * const CMD_DELE = @"DELE";
static NSString * const CMD_MKD = @"MKD";
static NSString * const CMD_RMD = @"RMD";
static NSString * const CMD_RNFR = @"RNFR";
static NSString * const CMD_RNTO = @"RNTO";
static NSString * const CMD_SIZE = @"SIZE";
static NSString * const CMD_MDTM = @"MDTM";
static NSString * const CMD_OPTS = @"OPTS";
static NSString * const CMD_MLSD = @"MLSD";

// Arguments for TYPE / MODE / STRU / OPTS.
static NSString * const PARAM_IMAGE_TYPE = @"I";
static NSString * const PARAM_LOCAL_BYTE_8 = @"L 8";
static NSString * const PARAM_ASCII_TYPE = @"A";
static NSString * const PARAM_ASCII_NON_PRINT = @"A N";
static NSString * const PARAM_STREAM_MODE = @"S";
static NSString * const PARAM_FILE_STRUCTURE = @"F";
static NSString * const PARAM_UTF8 = @"UTF8";
static NSString * const PARAM_ON = @"ON";
static NSString * const PARAM_OFF = @"OFF";

// RFC 3659 facts. `perm` is what the client is allowed to do with the entry, spelled with
// the letters the RFC defines: a=append c=create d=delete e=enter f=rename l=list
// m=mkdir p=delete-dir r=retrieve w=store.
static NSString * const FACT_DIRECTORY_TYPE = @"dir";
static NSString * const FACT_FILE_TYPE = @"file";
static NSString * const FACT_DIRECTORY_PERMISSIONS = @"cdeflmp";
static NSString * const FACT_FILE_PERMISSIONS = @"adfrw";

/// Formats one reply line the way RFC 959 wants it, so only `_sendReply:` and the early
/// refusals build wire text.
static NSString *CKFTPReplyLine(NSInteger code, NSString *message) {
    return [NSString stringWithFormat:@"%ld %@\r\n", (long)code, message ?: @""];
}

typedef NS_ENUM(NSInteger, CKFTPAdmissionResult) {
    CKFTPAdmissionAccepted = 0,
    CKFTPAdmissionBusy,
    CKFTPAdmissionNotServing
};

@class CKFTPClientSession;

@interface CKFTPService ()

@property (nonatomic, assign, readwrite) CKFTPServiceState state;
@property (nonatomic, copy, readwrite, nullable) NSString *serviceIdentifier;
@property (nonatomic, copy, readwrite, nullable) NSString *rootDirectory;
@property (nonatomic, copy, readwrite, nullable) NSString *username;
@property (nonatomic, copy, readwrite, nullable) NSString *password;
@property (nonatomic, assign, readwrite) NSUInteger port;
@property (nonatomic, assign, readwrite) uint64_t listenerThreadIdentifier;
@property (nonatomic, assign) int listenerSocket;
@property (nonatomic, strong) NSMutableSet<CKFTPClientSession *> *sessions;

- (void)_listenerThreadMain;
- (CKFTPAdmissionResult)_admitSession:(CKFTPClientSession *)session;
- (void)_sessionDidFinish:(CKFTPClientSession *)session;
- (void)_closeAllSessions;

@end

@interface CKFTPClientSession : NSObject

- (instancetype)initWithSocket:(int)socket
                 rootDirectory:(NSString *)rootDirectory
                      username:(NSString *)username
                      password:(NSString *)password
             serviceIdentifier:(NSString *)serviceIdentifier
                   peerAddress:(NSString *)peerAddress;
- (void)run;
- (void)requestClose;
- (void)refuseWithReply:(NSString *)reply;

// Weak on purpose: the service is the singleton that owns sessions, so a strong back
// pointer would close an owner cycle.
@property (nonatomic, weak) CKFTPService *service;

@end

static NSError *CKFTPError(CKFTPServiceErrorCode code, NSString *message) {
    return [NSError errorWithDomain:CKFTPServiceErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"FTP service error"}];
}

static NSString *CKFTPStringFromErrno(NSString *prefix) {
    NSString *systemMessage = [NSString stringWithUTF8String:strerror(errno)] ?: @"unknown socket error";
    return [NSString stringWithFormat:@"%@: %@", prefix, systemMessage];
}

static void CKFTPSetNoSigPipe(int socket) {
#ifdef SO_NOSIGPIPE
    int enabled = 1;
    setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &enabled, sizeof(enabled));
#endif
}

static void CKFTPCloseSocket(int *socket) {
    if (socket && *socket >= 0) {
        shutdown(*socket, SHUT_RDWR);
        close(*socket);
        *socket = -1;
    }
}

static BOOL CKFTPWriteAll(int socket, const void *bytes, size_t length) {
    const uint8_t *cursor = (const uint8_t *)bytes;
    size_t remaining = length;
    while (remaining > 0) {
        ssize_t sent = send(socket, cursor, remaining, 0);
        if (sent < 0) {
            if (errno == EINTR) {
                continue;
            }
            return NO;
        }
        if (sent == 0) {
            return NO;
        }
        cursor += sent;
        remaining -= (size_t)sent;
    }
    return YES;
}

static BOOL CKFTPWriteData(int socket, NSData *data) {
    if (!data.length) {
        return YES;
    }
    return CKFTPWriteAll(socket, data.bytes, data.length);
}

static BOOL CKFTPWriteString(int socket, NSString *string) {
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    return CKFTPWriteData(socket, data);
}

static NSString *CKFTPTrim(NSString *string) {
    return [string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *CKFTPNormalizedRootDirectory(NSString *rootDirectory) {
    return rootDirectory.length ? [rootDirectory stringByStandardizingPath] : @"";
}

static BOOL CKFTPServiceStateOccupiesListener(CKFTPServiceState state) {
    return state == CKFTPServiceStateStarting
        || state == CKFTPServiceStateRunning
        || state == CKFTPServiceStateStopping;
}

static BOOL CKFTPServiceStateIsServing(CKFTPServiceState state) {
    return state == CKFTPServiceStateStarting
        || state == CKFTPServiceStateRunning;
}

static BOOL CKFTPPathIsInsideRoot(NSString *path, NSString *root) {
    NSString *resolvedRoot = [[root stringByResolvingSymlinksInPath] stringByStandardizingPath];
    NSString *resolvedPath = [[path stringByResolvingSymlinksInPath] stringByStandardizingPath];
    if ([resolvedPath isEqualToString:resolvedRoot]) {
        return YES;
    }
    NSString *rootPrefix = [resolvedRoot stringByAppendingString:@"/"];
    return [resolvedPath hasPrefix:rootPrefix];
}

static NSString *CKFTPVirtualPathByNormalizing(NSString *cwd, NSString *path) {
    NSString *base = cwd.length ? cwd : @"/";
    NSString *candidate = path.length ? path : base;
    if (![candidate hasPrefix:@"/"]) {
        if ([base isEqualToString:@"/"]) {
            candidate = [@"/" stringByAppendingString:candidate];
        } else {
            candidate = [base stringByAppendingPathComponent:candidate];
        }
    }

    NSMutableArray<NSString *> *cleanComponents = [NSMutableArray array];
    for (NSString *component in [candidate componentsSeparatedByString:@"/"]) {
        if (!component.length || [component isEqualToString:@"."]) {
            continue;
        }
        if ([component isEqualToString:@".."]) {
            if (cleanComponents.count) {
                [cleanComponents removeLastObject];
            }
            continue;
        }
        [cleanComponents addObject:component];
    }

    if (!cleanComponents.count) {
        return @"/";
    }
    return [@"/" stringByAppendingString:[cleanComponents componentsJoinedByString:@"/"]];
}

static NSString *CKFTPFileSystemPathForVirtualPath(NSString *root, NSString *virtualPath) {
    if ([virtualPath isEqualToString:@"/"]) {
        return root;
    }
    NSString *relativePath = [virtualPath substringFromIndex:1];
    return [root stringByAppendingPathComponent:relativePath];
}

static NSString *CKFTPQuotedPath(NSString *path) {
    return [path stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""];
}

static BOOL CKFTPDirectoryAllowsWriteProbe(NSString *directoryPath) {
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

// A listener left behind by an earlier run, or by a second copy of the app, keeps the port
// bound while nobody drains its accept queue. Clients then finish the handshake, receive no
// greeting at all, and report "connection closed by server". bind() cannot tell that state
// from a healthy one, so probe the loopback address before binding: an answer means the port
// is already taken even though our own state is idle.
static BOOL CKFTPPortAcceptsLocalConnection(uint16_t port) {
    int probe = socket(AF_INET, SOCK_STREAM, 0);
    if (probe < 0) {
        return NO;
    }

    struct timeval timeout;
    timeout.tv_sec = 0;
    timeout.tv_usec = 200 * 1000;
    setsockopt(probe, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
    CKFTPSetNoSigPipe(probe);

    struct sockaddr_in address;
    memset(&address, 0, sizeof(address));
    address.sin_len = sizeof(address);
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    address.sin_port = htons(port);

    BOOL answered = connect(probe, (struct sockaddr *)&address, sizeof(address)) == 0;
    close(probe);
    return answered;
}

static void *CKFTPListenerThreadEntry(void *context) {    @autoreleasepool {
        CKFTPService *service = (__bridge_transfer CKFTPService *)context;
        [service _listenerThreadMain];
    }
    return NULL;
}

static void *CKFTPClientThreadEntry(void *context) {
    @autoreleasepool {
        CKFTPClientSession *session = (__bridge_transfer CKFTPClientSession *)context;
        [session run];
    }
    return NULL;
}

NSString *NSStringFromCKFTPServiceState(CKFTPServiceState state) {
    switch (state) {
        case CKFTPServiceStateIdle:
            return @"idle";
        case CKFTPServiceStateStarting:
            return @"starting";
        case CKFTPServiceStateRunning:
            return @"running";
        case CKFTPServiceStateStopping:
            return @"stopping";
        case CKFTPServiceStateFailed:
            return @"failed";
    }
    return @"unknown";
}

@implementation CKFTPService

+ (instancetype)sharedService {
    static CKFTPService *service = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        service = [[CKFTPService alloc] initPrivate];
    });
    return service;
}

- (instancetype)init {
    return [CKFTPService sharedService];
}

- (instancetype)initPrivate {
    self = [super init];
    if (self) {
        _state = CKFTPServiceStateIdle;
        _listenerSocket = -1;
        _port = 0;
        _sessions = [NSMutableSet set];
    }
    return self;
}

+ (NSString *)defaultUsername {
    return @"ck";
}

+ (NSString *)defaultPassword {
    return @"ck";
}

+ (NSUInteger)defaultPort {
    return 2121;
}

+ (NSArray<NSString *> *)availableIPAddresses {
    NSMutableOrderedSet<NSString *> *addresses = [NSMutableOrderedSet orderedSet];
    struct ifaddrs *interfaces = NULL;

    if (getifaddrs(&interfaces) == 0) {
        for (struct ifaddrs *interface = interfaces; interface != NULL; interface = interface->ifa_next) {
            if (interface->ifa_addr == NULL) {
                continue;
            }
            if ((interface->ifa_flags & IFF_UP) == 0 || (interface->ifa_flags & IFF_LOOPBACK) != 0) {
                continue;
            }
            if (interface->ifa_addr->sa_family != AF_INET) {
                continue;
            }

            char addressBuffer[INET_ADDRSTRLEN] = {0};
            struct sockaddr_in *address = (struct sockaddr_in *)interface->ifa_addr;
            const char *result = inet_ntop(AF_INET, &(address->sin_addr), addressBuffer, sizeof(addressBuffer));
            if (result == NULL || addressBuffer[0] == '\0') {
                continue;
            }

            NSString *interfaceName = interface->ifa_name ? [NSString stringWithUTF8String:interface->ifa_name] : @"if";
            NSString *entry = [NSString stringWithFormat:@"%@: %s", interfaceName, addressBuffer];
            [addresses addObject:entry];
        }
        freeifaddrs(interfaces);
    }

    if (addresses.count == 0) {
        [addresses addObject:@"lo0: 127.0.0.1"];
    }
    return addresses.array;
}

- (BOOL)isRunning {
    @synchronized (self) {
        return CKFTPServiceStateOccupiesListener(_state);
    }
}

- (NSUInteger)activeSessionCount {
    @synchronized (self) {
        return _sessions.count;
    }
}

- (BOOL)startWithRootDirectory:(NSString *)rootDirectory
                      username:(NSString *)username
                      password:(NSString *)password
                          port:(NSUInteger)port
                         error:(NSError * _Nullable __autoreleasing *)error {
    NSString *normalizedRoot = [CKFTPNormalizedRootDirectory(rootDirectory) copy];
    NSString *trimmedUsername = CKFTPTrim(username ?: @"");
    NSString *trimmedPassword = password ?: @"";

    @synchronized (self) {
        if (CKFTPServiceStateOccupiesListener(_state)) {
            if (error) {
                BOOL sameRoot = _rootDirectory.length && [_rootDirectory isEqualToString:normalizedRoot];
                NSString *message = sameRoot
                    ? @"FTP service is already running for this root."
                    : @"FTP service is already running for another browser root. Stop that service or switch roots before starting a new one.";
                if (_state == CKFTPServiceStateStopping) {
                    message = @"FTP service is stopping. Please try again in a moment.";
                }
                *error = CKFTPError(CKFTPServiceErrorAlreadyRunning, message);
            }
            return NO;
        }
        _state = CKFTPServiceStateStarting;
    }

    BOOL isDirectory = NO;
    NSFileManager *fileManager = [NSFileManager defaultManager];
    if (!normalizedRoot.length
        || ![fileManager fileExistsAtPath:normalizedRoot isDirectory:&isDirectory]
        || !isDirectory
        || !CKFTPDirectoryAllowsWriteProbe(normalizedRoot)) {
        @synchronized (self) {
            _state = CKFTPServiceStateIdle;
        }
        if (error) {
            *error = CKFTPError(CKFTPServiceErrorInvalidRoot, @"FTP root must be an existing writable directory.");
        }
        return NO;
    }

    if (!trimmedUsername.length || !trimmedPassword.length) {
        @synchronized (self) {
            _state = CKFTPServiceStateIdle;
        }
        if (error) {
            *error = CKFTPError(CKFTPServiceErrorInvalidCredentials, @"FTP username and password are required.");
        }
        return NO;
    }

    if (port == 0 || port > UINT16_MAX) {
        @synchronized (self) {
            _state = CKFTPServiceStateIdle;
        }
        if (error) {
            *error = CKFTPError(CKFTPServiceErrorInvalidPort, @"FTP port must be between 1 and 65535.");
        }
        return NO;
    }

    if (CKFTPPortAcceptsLocalConnection((uint16_t)port)) {
        @synchronized (self) {
            _state = CKFTPServiceStateIdle;
        }
        if (error) {
            *error = CKFTPError(CKFTPServiceErrorPortInUse,
                [NSString stringWithFormat:@"Port %lu already accepts connections, most likely an earlier run of this app that iOS has parked in the background. Terminate every copy of the app, or serve on another port.",
                 (unsigned long)port]);
        }
        return NO;
    }

    int listener = socket(AF_INET, SOCK_STREAM, 0);
    if (listener < 0) {
        @synchronized (self) {
            _state = CKFTPServiceStateIdle;
        }
        if (error) {
            *error = CKFTPError(CKFTPServiceErrorSocket, CKFTPStringFromErrno(@"Unable to create FTP listener socket"));
        }
        return NO;
    }

    CKFTPSetNoSigPipe(listener);
    int reuse = 1;
    setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));

    struct sockaddr_in address;
    memset(&address, 0, sizeof(address));
    address.sin_len = sizeof(address);
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_ANY);
    address.sin_port = htons((uint16_t)port);

    if (bind(listener, (struct sockaddr *)&address, sizeof(address)) < 0) {
        NSString *message = CKFTPStringFromErrno(@"Unable to bind FTP listener socket");
        close(listener);
        @synchronized (self) {
            _state = CKFTPServiceStateIdle;
        }
        if (error) {
            *error = CKFTPError(CKFTPServiceErrorSocket, message);
        }
        return NO;
    }

    if (listen(listener, 8) < 0) {
        NSString *message = CKFTPStringFromErrno(@"Unable to listen on FTP socket");
        close(listener);
        @synchronized (self) {
            _state = CKFTPServiceStateIdle;
        }
        if (error) {
            *error = CKFTPError(CKFTPServiceErrorSocket, message);
        }
        return NO;
    }

    socklen_t addressLength = sizeof(address);
    if (getsockname(listener, (struct sockaddr *)&address, &addressLength) == 0) {
        port = ntohs(address.sin_port);
    }

    NSString *identifier = [[NSUUID UUID] UUIDString];
    @synchronized (self) {
        _listenerSocket = listener;
        _rootDirectory = [normalizedRoot copy];
        _username = [trimmedUsername copy];
        _password = [trimmedPassword copy];
        _port = port;
        _serviceIdentifier = [identifier copy];
        _listenerThreadIdentifier = 0;
        _state = CKFTPServiceStateRunning;
    }

    pthread_t thread;
    void *threadContext = (__bridge_retained void *)self;
    int result = pthread_create(&thread, NULL, CKFTPListenerThreadEntry, threadContext);
    if (result != 0) {
        CFRelease(threadContext);
        CKFTPCloseSocket(&listener);
        @synchronized (self) {
            _listenerSocket = -1;
            _rootDirectory = nil;
            _username = nil;
            _password = nil;
            _port = 0;
            _serviceIdentifier = nil;
            _listenerThreadIdentifier = 0;
            _state = CKFTPServiceStateIdle;
        }
        if (error) {
            NSString *message = [NSString stringWithFormat:@"Unable to create FTP listener thread: %s", strerror(result)];
            *error = CKFTPError(CKFTPServiceErrorSocket, message);
        }
        return NO;
    }
    pthread_detach(thread);

    return YES;
}

- (void)stop {
    @synchronized (self) {
        if (_state == CKFTPServiceStateIdle) {
            return;
        }
        _state = CKFTPServiceStateStopping;
        CKFTPCloseSocket(&_listenerSocket);
    }

    // Stopping the service must also drop whoever is already connected; otherwise a
    // client that logged in before the stop keeps reading and writing the container.
    [self _closeAllSessions];
}

- (void)_closeAllSessions {
    NSArray<CKFTPClientSession *> *sessions = nil;
    @synchronized (self) {
        sessions = [_sessions allObjects];
    }

    for (CKFTPClientSession *session in sessions) {
        [session requestClose];
    }
}

- (CKFTPAdmissionResult)_admitSession:(CKFTPClientSession *)session {
    @synchronized (self) {
        if (_state != CKFTPServiceStateRunning) {
            return CKFTPAdmissionNotServing;
        }
        if (_sessions.count >= CKFTPMaxConcurrentSessions) {
            return CKFTPAdmissionBusy;
        }
        [_sessions addObject:session];
        return CKFTPAdmissionAccepted;
    }
}

- (void)_sessionDidFinish:(CKFTPClientSession *)session {
    @synchronized (self) {
        [_sessions removeObject:session];
    }
}

- (BOOL)isServingRootDirectory:(NSString *)rootDirectory {
    NSString *normalizedRoot = CKFTPNormalizedRootDirectory(rootDirectory);
    @synchronized (self) {
        return CKFTPServiceStateIsServing(_state)
            && normalizedRoot.length
            && [_rootDirectory isEqualToString:normalizedRoot];
    }
}

- (BOOL)isRunningForDifferentRootDirectory:(NSString *)rootDirectory {
    NSString *normalizedRoot = CKFTPNormalizedRootDirectory(rootDirectory);
    @synchronized (self) {
        if (!CKFTPServiceStateOccupiesListener(_state) || !_rootDirectory.length || !normalizedRoot.length) {
            return NO;
        }
        return ![_rootDirectory isEqualToString:normalizedRoot];
    }
}

- (NSDictionary<NSString *, id> *)statusSnapshot {
    @synchronized (self) {
        NSMutableDictionary<NSString *, id> *snapshot = [NSMutableDictionary dictionary];
        snapshot[@"state"] = NSStringFromCKFTPServiceState(_state);
        snapshot[@"isRunning"] = @([self isRunning]);
        snapshot[@"port"] = @(_port);
        snapshot[@"listenerThreadIdentifier"] = @(_listenerThreadIdentifier);
        snapshot[@"activeSessionCount"] = @(_sessions.count);
        if (_serviceIdentifier.length) {
            snapshot[@"serviceIdentifier"] = _serviceIdentifier;
        }
        if (_rootDirectory.length) {
            snapshot[@"rootDirectory"] = _rootDirectory;
        }
        if (_username.length) {
            snapshot[@"username"] = _username;
        }
        return [snapshot copy];
    }
}

- (void)_listenerThreadMain {
    uint64_t threadIdentifier = 0;
    pthread_threadid_np(NULL, &threadIdentifier);

    @synchronized (self) {
        _listenerThreadIdentifier = threadIdentifier;
    }

    while (YES) {
        int listener = -1;
        NSString *root = nil;
        NSString *username = nil;
        NSString *password = nil;
        NSString *identifier = nil;

        @synchronized (self) {
            if (_state != CKFTPServiceStateRunning || _listenerSocket < 0) {
                break;
            }
            listener = _listenerSocket;
            root = [_rootDirectory copy];
            username = [_username copy];
            password = [_password copy];
            identifier = [_serviceIdentifier copy];
        }

        struct sockaddr_in clientAddress;
        socklen_t clientAddressLength = sizeof(clientAddress);
        int client = accept(listener, (struct sockaddr *)&clientAddress, &clientAddressLength);
        if (client < 0) {
            if (errno == EINTR) {
                continue;
            }
            break;
        }

        CKFTPSetNoSigPipe(client);
        char peerText[INET_ADDRSTRLEN] = {0};
        inet_ntop(AF_INET, &clientAddress.sin_addr, peerText, sizeof(peerText));
        NSString *peer = [NSString stringWithUTF8String:peerText] ?: @"";
        CKFTPClientSession *session = [[CKFTPClientSession alloc] initWithSocket:client
                                                                     rootDirectory:root
                                                                          username:username
                                                                          password:password
                                                                 serviceIdentifier:identifier
                                                                       peerAddress:peer];
        session.service = self;

        CKFTPAdmissionResult admission = [self _admitSession:session];
        if (admission != CKFTPAdmissionAccepted) {
            NSString *message = admission == CKFTPAdmissionBusy
                ? [NSString stringWithFormat:@"Too many concurrent connections (max %lu). Try again later.",
                   (unsigned long)CKFTPMaxConcurrentSessions]
                : @"Service is shutting down.";
            [session refuseWithReply:CKFTPReplyLine(CODE_SERVICE_UNAVAILABLE, message)];
            continue;
        }

        pthread_t clientThread;
        void *clientContext = (__bridge_retained void *)session;
        int result = pthread_create(&clientThread, NULL, CKFTPClientThreadEntry, clientContext);
        if (result == 0) {
            pthread_detach(clientThread);
        } else {
            NSLog(@"[CKFTP] unable to start session thread: %s", strerror(result));
            [self _sessionDidFinish:session];
            CFRelease(clientContext);
        }
    }

    @synchronized (self) {
        if (_listenerSocket >= 0) {
            CKFTPCloseSocket(&_listenerSocket);
        }
        _rootDirectory = nil;
        _username = nil;
        _password = nil;
        _port = 0;
        _serviceIdentifier = nil;
        _listenerThreadIdentifier = 0;
        _state = CKFTPServiceStateIdle;
    }

    // The listener can also die from an unrecoverable accept error rather than from
    // -stop, so drain whatever sessions are still attached here as well.
    [self _closeAllSessions];
}

@end

@interface CKFTPClientSession ()

@property (nonatomic, assign) int controlSocket;
@property (nonatomic, assign) int passiveSocket;
@property (nonatomic, assign) int dataSocket;
@property (nonatomic, copy) NSString *rootDirectory;
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSString *password;
@property (nonatomic, copy) NSString *serviceIdentifier;
@property (nonatomic, copy) NSString *cwd;
@property (nonatomic, assign) BOOL userAccepted;
@property (nonatomic, assign) BOOL authenticated;
@property (nonatomic, assign) BOOL binaryMode;
@property (nonatomic, assign) BOOL utf8Enabled;
@property (nonatomic, assign) BOOL shouldClose;
@property (nonatomic, copy) NSString *peerAddress;
@property (nonatomic, assign) int lastReadError;
@property (nonatomic, copy, nullable) NSString *renameFromPath;

@end

@implementation CKFTPClientSession

- (instancetype)initWithSocket:(int)socket
                 rootDirectory:(NSString *)rootDirectory
                      username:(NSString *)username
                      password:(NSString *)password
             serviceIdentifier:(NSString *)serviceIdentifier
                   peerAddress:(NSString *)peerAddress {
    self = [super init];
    if (self) {
        _peerAddress = [peerAddress copy];
        _controlSocket = socket;
        _passiveSocket = -1;
        _dataSocket = -1;
        _rootDirectory = [[[rootDirectory stringByResolvingSymlinksInPath] stringByStandardizingPath] copy];
        _username = [username copy];
        _password = [password copy];
        _serviceIdentifier = [serviceIdentifier copy];
        _cwd = @"/";
        _binaryMode = YES;
        // RFC 2640 wants UTF-8 on by default; the flag exists so OPTS can report and flip it,
        // even though every name this service writes is UTF-8 regardless (see -_handleOPTS:).
        _utf8Enabled = YES;
    }
    return self;
}

- (void)dealloc {
    CKFTPCloseSocket(&_dataSocket);
    CKFTPCloseSocket(&_passiveSocket);
    CKFTPCloseSocket(&_controlSocket);
}

- (void)run {
    NSString *greeting = [NSString stringWithFormat:@"Welcome, ContainerKit FTP ready (%@)", _serviceIdentifier];
    BOOL greeted = CKFTPWriteString(_controlSocket, CKFTPReplyLine(CODE_SERVICE_READY, greeting));
    // One line per connection, carrying everything needed to tell a client that never reached
    // us from one whose flow was torn down the moment we answered.
    NSLog(@"[CKFTP] session open (fd=%d peer=%@ greeting=%d)", _controlSocket, _peerAddress, greeted);

    while (!_shouldClose) {
        NSString *line = [self _readLine];
        if (!line) {
            break;
        }
        [self _handleCommandLine:line];
    }

    NSLog(@"[CKFTP] session closed (fd=%d peer=%@ errno=%d %s)", _controlSocket, _peerAddress, _lastReadError, strerror(_lastReadError));

    // Release descriptors here rather than relying on -dealloc: a long-lived tool that
    // accepts and drops many connections must not accumulate open sockets.
    @synchronized (self) {
        CKFTPCloseSocket(&_dataSocket);
        CKFTPCloseSocket(&_passiveSocket);
        CKFTPCloseSocket(&_controlSocket);
    }

    // Deregister before the thread releases the last reference, so the service never
    // hands out a dangling session to -stop while this thread is tearing down.
    [self.service _sessionDidFinish:self];
}

// Safe to call from any thread: shutdown (not close) wakes a session parked in recv
// without pulling the descriptor out from under it. -dealloc still owns the close.
- (void)requestClose {
    @synchronized (self) {
        _shouldClose = YES;
        if (_controlSocket >= 0) {
            shutdown(_controlSocket, SHUT_RDWR);
        }
        // A transfer loops on send/recv; shutting the data channel down turns that loop
        // into a hard error instead of letting a multi-gigabyte copy finish first.
        if (_dataSocket >= 0) {
            shutdown(_dataSocket, SHUT_RDWR);
        }
        if (_passiveSocket >= 0) {
            shutdown(_passiveSocket, SHUT_RDWR);
        }
    }
}

- (void)refuseWithReply:(NSString *)reply {
    if (_controlSocket >= 0) {
        NSString *line = [reply hasSuffix:@"\r\n"] ? reply : [reply stringByAppendingString:@"\r\n"];
        CKFTPWriteString(_controlSocket, line);
    }
    _shouldClose = YES;
    @synchronized (self) {
        CKFTPCloseSocket(&_controlSocket);
    }
}

- (NSString *)_readLine {
    NSMutableData *data = [NSMutableData data];
    while (data.length < CKFTPMaxCommandLength) {
        char byte = 0;
        ssize_t readCount = recv(_controlSocket, &byte, 1, 0);
        if (readCount < 0) {
            if (errno == EINTR) {
                continue;
            }
            // Recorded, not swallowed: the difference between "the client hung up" (0) and
            // "the flow was reset under us" (ECONNRESET) is the whole diagnosis.
            _lastReadError = errno;
            return nil;
        }
        if (readCount == 0) {
            _lastReadError = 0;
            return nil;
        }
        if (byte == '\n') {
            break;
        }
        if (byte != '\r') {
            [data appendBytes:&byte length:1];
        }
    }

    NSString *line = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!line) {
        line = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    }
    return line ?: @"";
}

- (void)_sendReply:(NSInteger)code message:(NSString *)message {
    CKFTPWriteString(_controlSocket, CKFTPReplyLine(code, message));
}

- (void)_sendRaw:(NSString *)string {
    CKFTPWriteString(_controlSocket, string);
}

- (void)_handleCommandLine:(NSString *)line {
    NSString *trimmedLine = CKFTPTrim(line);
    if (!trimmedLine.length) {
        return;
    }
    
    NSLog(@"%@", trimmedLine);

    NSRange whitespaceRange = [trimmedLine rangeOfCharacterFromSet:[NSCharacterSet whitespaceCharacterSet]];
    NSString *command = nil;
    NSString *argument = @"";
    if (whitespaceRange.location == NSNotFound) {
        command = [trimmedLine uppercaseString];
    } else {
        command = [[trimmedLine substringToIndex:whitespaceRange.location] uppercaseString];
        argument = CKFTPTrim([trimmedLine substringFromIndex:NSMaxRange(whitespaceRange)]);
    }

    if ([command isEqualToString:CMD_QUIT]) {
        [self _sendReply:CODE_CLOSING_CONTROL message:@"Goodbye from ContainerKit."];
        _shouldClose = YES;
        return;
    }

    if ([command isEqualToString:CMD_NOOP]) {
        [self _sendReply:CODE_COMMAND_OK message:@"OK."];
        return;
    }

    if ([command isEqualToString:CMD_SYST]) {
        [self _sendReply:CODE_SYSTEM_TYPE message:@"UNIX Type: L8"];
        return;
    }

    if ([command isEqualToString:CMD_FEAT]) {
        // Advertise exactly the verbs implemented below, so the list cannot drift.
        NSString *features = [@[CMD_EPSV, CMD_PASV, CMD_SIZE,
                                CMD_MDTM, CMD_MLSD, PARAM_UTF8] componentsJoinedByString:@"\r\n "];
        [self _sendRaw:[NSString stringWithFormat:@"%ld-Features\r\n %@\r\n%ld End\r\n",
                        (long)CODE_FEATURES, features, (long)CODE_FEATURES]];
        return;
    }

    if ([command isEqualToString:CMD_USER]) {
        _userAccepted = [argument isEqualToString:_username];
        if (_userAccepted) {
            [self _sendReply:CODE_NEED_PASSWORD message:@"Password required."];
        } else {
            [self _sendReply:CODE_NOT_LOGGED_IN message:@"Invalid username."];
        }
        return;
    }

    if ([command isEqualToString:CMD_PASS]) {
        if (_userAccepted && [argument isEqualToString:_password]) {
            _authenticated = YES;
            [self _sendReply:CODE_LOGGED_IN message:@"Logged in."];
        } else {
            _authenticated = NO;
            [self _sendReply:CODE_NOT_LOGGED_IN message:@"Invalid password."];
        }
        return;
    }

    if (!_authenticated) {
        [self _sendReply:CODE_NOT_LOGGED_IN message:@"Please login with USER and PASS."];
        return;
    }

    if ([command isEqualToString:CMD_PWD] || [command isEqualToString:CMD_XPWD]) {
        [self _sendReply:CODE_PATHNAME_CREATED message:[NSString stringWithFormat:@"\"%@\" is the current directory.", CKFTPQuotedPath(_cwd)]];
    } else if ([command isEqualToString:CMD_CWD]) {
        [self _handleCWD:argument];
    } else if ([command isEqualToString:CMD_CDUP]) {
        [self _handleCWD:@".."];
    } else if ([command isEqualToString:CMD_TYPE]) {
        [self _handleTYPE:argument];
    } else if ([command isEqualToString:CMD_MODE]) {
        if ([[argument uppercaseString] isEqualToString:PARAM_STREAM_MODE]) {
            [self _sendReply:CODE_COMMAND_OK message:@"Stream mode accepted."];
        } else {
            [self _sendReply:CODE_UNSUPPORTED_PARAMETER message:@"Only stream mode is supported."];
        }
    } else if ([command isEqualToString:CMD_STRU]) {
        if ([[argument uppercaseString] isEqualToString:PARAM_FILE_STRUCTURE]) {
            [self _sendReply:CODE_COMMAND_OK message:@"File structure accepted."];
        } else {
            [self _sendReply:CODE_UNSUPPORTED_PARAMETER message:@"Only file structure is supported."];
        }
    } else if ([command isEqualToString:CMD_PASV]) {
        [self _openPassiveSocketUsingExtendedReply:NO];
    } else if ([command isEqualToString:CMD_EPSV]) {
        [self _openPassiveSocketUsingExtendedReply:YES];
    } else if ([command isEqualToString:CMD_LIST]) {
        [self _handleLIST:argument namesOnly:NO];
    } else if ([command isEqualToString:CMD_NLST]) {
        [self _handleLIST:argument namesOnly:YES];
    } else if ([command isEqualToString:CMD_MLSD]) {
        [self _handleMLSD:argument];
    } else if ([command isEqualToString:CMD_RETR]) {
        [self _handleRETR:argument];
    } else if ([command isEqualToString:CMD_STOR]) {
        [self _handleSTOR:argument append:NO];
    } else if ([command isEqualToString:CMD_APPE]) {
        [self _handleSTOR:argument append:YES];
    } else if ([command isEqualToString:CMD_DELE]) {
        [self _handleDELE:argument];
    } else if ([command isEqualToString:CMD_MKD]) {
        [self _handleMKD:argument];
    } else if ([command isEqualToString:CMD_RMD]) {
        [self _handleRMD:argument];
    } else if ([command isEqualToString:CMD_RNFR]) {
        [self _handleRNFR:argument];
    } else if ([command isEqualToString:CMD_RNTO]) {
        [self _handleRNTO:argument];
    } else if ([command isEqualToString:CMD_SIZE]) {
        [self _handleSIZE:argument];
    } else if ([command isEqualToString:CMD_MDTM]) {
        [self _handleMDTM:argument];
    } else if ([command isEqualToString:CMD_OPTS]) {
        [self _handleOPTS:argument];
    } else {
        [self _sendReply:CODE_NOT_IMPLEMENTED message:@"Command not implemented."];
    }
}

- (void)_handleTYPE:(NSString *)argument {
    NSString *type = [[argument uppercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([type isEqualToString:PARAM_IMAGE_TYPE] || [type isEqualToString:PARAM_LOCAL_BYTE_8]) {
        _binaryMode = YES;
        [self _sendReply:CODE_COMMAND_OK message:@"Binary mode accepted."];
    } else if ([type isEqualToString:PARAM_ASCII_TYPE] || [type isEqualToString:PARAM_ASCII_NON_PRINT]) {
        // ASCII has to be accepted: clients switch to it before a text upload and abort when the
        // reply is not 2xx - FileZilla sends `TYPE A` for a .txt file and gives up on a 504.
        // Nothing is translated, though: the bytes the client sends are the bytes that land in
        // the sandbox, which is the only sane behaviour for a file browser.
        _binaryMode = NO;
        [self _sendReply:CODE_COMMAND_OK message:@"ASCII mode accepted; bytes are transferred unchanged."];
    } else {
        _binaryMode = YES;
        [self _sendReply:CODE_UNSUPPORTED_PARAMETER message:@"Only binary and ASCII modes are supported."];
    }
}

- (void)_handleCWD:(NSString *)argument {
    NSString *virtualPath = nil;
    NSString *fileSystemPath = nil;
    if (![self _resolveFTPPath:argument
            requireExistingPath:YES
                 forWriteTarget:NO
                    virtualPath:&virtualPath
                 fileSystemPath:&fileSystemPath]) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Directory unavailable."];
        return;
    }

    BOOL isDirectory = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:fileSystemPath isDirectory:&isDirectory] && isDirectory) {
        _cwd = [virtualPath copy];
        [self _sendReply:CODE_FILE_ACTION_OK message:@"Directory changed."];
    } else {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Not a directory."];
    }
}

- (BOOL)_openPassiveSocketUsingExtendedReply:(BOOL)usesExtendedReply {
    CKFTPCloseSocket(&_passiveSocket);

    // PASV and EPSV use the same passive data listener here. This SDK is IPv4-only,
    // so the FTP command only changes whether the control reply is 227 or 229.
    int passive = socket(AF_INET, SOCK_STREAM, 0);
    if (passive < 0) {
        [self _sendReply:CODE_CANT_OPEN_DATA message:@"Unable to create passive socket."];
        return NO;
    }

    CKFTPSetNoSigPipe(passive);
    int reuse = 1;
    setsockopt(passive, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));

    struct sockaddr_in address;
    memset(&address, 0, sizeof(address));
    address.sin_len = sizeof(address);
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_ANY);
    address.sin_port = htons(0);

    if (bind(passive, (struct sockaddr *)&address, sizeof(address)) < 0
        || listen(passive, 1) < 0) {
        close(passive);
        [self _sendReply:CODE_CANT_OPEN_DATA message:@"Unable to open passive socket."];
        return NO;
    }

    socklen_t addressLength = sizeof(address);
    if (getsockname(passive, (struct sockaddr *)&address, &addressLength) != 0) {
        close(passive);
        [self _sendReply:CODE_CANT_OPEN_DATA message:@"Unable to inspect passive socket."];
        return NO;
    }

    _passiveSocket = passive;
    uint16_t port = ntohs(address.sin_port);
    if (usesExtendedReply) {
        [self _sendReply:CODE_EXTENDED_PASSIVE_MODE message:[NSString stringWithFormat:@"Entering Extended Passive Mode (|||%u|).", port]];
        return YES;
    }

    struct sockaddr_in localAddress;
    memset(&localAddress, 0, sizeof(localAddress));
    socklen_t localAddressLength = sizeof(localAddress);
    getsockname(_controlSocket, (struct sockaddr *)&localAddress, &localAddressLength);
    uint32_t ip = ntohl(localAddress.sin_addr.s_addr);
    if (ip == 0) {
        ip = 0x7F000001;
    }

    NSString *message = [NSString stringWithFormat:@"Entering Passive Mode (%u,%u,%u,%u,%u,%u).",
                         (ip >> 24) & 0xFF,
                         (ip >> 16) & 0xFF,
                         (ip >> 8) & 0xFF,
                         ip & 0xFF,
                         (port >> 8) & 0xFF,
                         port & 0xFF];
    [self _sendReply:CODE_PASSIVE_MODE message:message];
    return YES;
}

- (int)_acceptDataSocketAfterPreliminaryReply:(NSString *)reply {
    if (_passiveSocket < 0) {
        [self _sendReply:CODE_CANT_OPEN_DATA message:@"Use PASV or EPSV first."];
        return -1;
    }

    [self _sendReply:CODE_FILE_READY message:reply ?: @"Opening binary data connection."];

    // A client may announce PASV and then never connect the data channel (scanner,
    // half-open socket, network change). Blocking accept() forever would pin this
    // thread and descriptor, so wait with a deadline instead.
    struct pollfd descriptor;
    memset(&descriptor, 0, sizeof(descriptor));
    descriptor.fd = _passiveSocket;
    descriptor.events = POLLIN;

    int ready = 0;
    while (YES) {
        ready = poll(&descriptor, 1, CKFTPDataConnectionWaitMilliseconds);
        if (ready < 0 && errno == EINTR) {
            continue;
        }
        break;
    }

    if (ready <= 0) {
        NSString *message = (ready == 0)
            ? @"Data connection timed out."
            : CKFTPStringFromErrno(@"Unable to wait for data connection");
        CKFTPCloseSocket(&_passiveSocket);
        [self _sendReply:CODE_CANT_OPEN_DATA message:message];
        return -1;
    }

    struct sockaddr_in dataAddress;
    socklen_t dataAddressLength = sizeof(dataAddress);
    int dataSocket = accept(_passiveSocket, (struct sockaddr *)&dataAddress, &dataAddressLength);
    CKFTPCloseSocket(&_passiveSocket);
    if (dataSocket < 0) {
        [self _sendReply:CODE_CANT_OPEN_DATA message:@"Unable to accept data connection."];
        return -1;
    }

    CKFTPSetNoSigPipe(dataSocket);
    @synchronized (self) {
        _dataSocket = dataSocket;
    }
    return dataSocket;
}

- (void)_closeDataSocket {
    @synchronized (self) {
        CKFTPCloseSocket(&_dataSocket);
    }
}

- (void)_handleLIST:(NSString *)argument namesOnly:(BOOL)namesOnly {
    NSString *listArgument = [self _pathArgumentByRemovingListOptions:argument];
    NSString *virtualPath = nil;
    NSString *fileSystemPath = nil;
    if (![self _resolveFTPPath:listArgument
            requireExistingPath:YES
                 forWriteTarget:NO
                    virtualPath:&virtualPath
                 fileSystemPath:&fileSystemPath]) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Path unavailable."];
        return;
    }

    int dataSocket = [self _acceptDataSocketAfterPreliminaryReply:@"Opening binary directory listing."];
    if (dataSocket < 0) {
        return;
    }

    BOOL sent = [self _sendListingForFileSystemPath:fileSystemPath namesOnly:namesOnly dataSocket:dataSocket];
    [self _closeDataSocket];
    [self _sendReply:(sent ? CODE_CLOSING_DATA : CODE_LOCAL_ERROR) message:(sent ? @"Transfer complete." : @"Unable to send directory listing.")];
}

- (void)_handleRETR:(NSString *)argument {
    NSString *fileSystemPath = nil;
    if (![self _resolveFTPPath:argument
            requireExistingPath:YES
                 forWriteTarget:NO
                    virtualPath:nil
                 fileSystemPath:&fileSystemPath]) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"File unavailable."];
        return;
    }

    BOOL isDirectory = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:fileSystemPath isDirectory:&isDirectory] || isDirectory) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Not a readable file."];
        return;
    }

    int file = open([fileSystemPath fileSystemRepresentation], O_RDONLY);
    if (file < 0) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Unable to open file."];
        return;
    }

    int dataSocket = [self _acceptDataSocketAfterPreliminaryReply:@"Opening binary file transfer."];
    if (dataSocket < 0) {
        close(file);
        return;
    }

    BOOL ok = YES;
    uint8_t buffer[64 * 1024];
    while (YES) {
        ssize_t count = read(file, buffer, sizeof(buffer));
        if (count < 0) {
            if (errno == EINTR) {
                continue;
            }
            ok = NO;
            break;
        }
        if (count == 0) {
            break;
        }
        if (!CKFTPWriteAll(dataSocket, buffer, (size_t)count)) {
            ok = NO;
            break;
        }
    }

    close(file);
    [self _closeDataSocket];
    [self _sendReply:(ok ? CODE_CLOSING_DATA : CODE_TRANSFER_ABORTED) message:(ok ? @"Transfer complete." : @"Transfer aborted.")];
}

- (void)_handleSTOR:(NSString *)argument append:(BOOL)append {
    NSString *fileSystemPath = nil;
    if (![self _resolveFTPPath:argument
            requireExistingPath:NO
                 forWriteTarget:YES
                    virtualPath:nil
                 fileSystemPath:&fileSystemPath]) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"File target unavailable."];
        return;
    }

    int flags = O_WRONLY | O_CREAT | (append ? O_APPEND : O_TRUNC);
    int file = open([fileSystemPath fileSystemRepresentation], flags, S_IRUSR | S_IWUSR | S_IRGRP | S_IROTH);
    if (file < 0) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Unable to open target file."];
        return;
    }

    int dataSocket = [self _acceptDataSocketAfterPreliminaryReply:@"Opening binary upload."];
    if (dataSocket < 0) {
        close(file);
        return;
    }

    BOOL ok = YES;
    uint8_t buffer[64 * 1024];
    while (YES) {
        ssize_t count = recv(dataSocket, buffer, sizeof(buffer), 0);
        if (count < 0) {
            if (errno == EINTR) {
                continue;
            }
            ok = NO;
            break;
        }
        if (count == 0) {
            break;
        }
        const uint8_t *cursor = buffer;
        ssize_t remaining = count;
        while (remaining > 0) {
            ssize_t written = write(file, cursor, (size_t)remaining);
            if (written < 0) {
                if (errno == EINTR) {
                    continue;
                }
                ok = NO;
                break;
            }
            cursor += written;
            remaining -= written;
        }
        if (!ok) {
            break;
        }
    }

    close(file);
    [self _closeDataSocket];
    [self _sendReply:(ok ? CODE_CLOSING_DATA : CODE_TRANSFER_ABORTED) message:(ok ? @"Transfer complete." : @"Transfer aborted.")];
}

- (void)_handleDELE:(NSString *)argument {
    NSString *fileSystemPath = nil;
    if (![self _resolveFTPPath:argument
            requireExistingPath:YES
                 forWriteTarget:NO
                    virtualPath:nil
                 fileSystemPath:&fileSystemPath]) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"File unavailable."];
        return;
    }

    BOOL isDirectory = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:fileSystemPath isDirectory:&isDirectory] && !isDirectory
        && [[NSFileManager defaultManager] removeItemAtPath:fileSystemPath error:nil]) {
        [self _sendReply:CODE_FILE_ACTION_OK message:@"File deleted."];
    } else {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Unable to delete file."];
    }
}

- (void)_handleMKD:(NSString *)argument {
    NSString *virtualPath = nil;
    NSString *fileSystemPath = nil;
    if (![self _resolveFTPPath:argument
            requireExistingPath:NO
                 forWriteTarget:YES
                    virtualPath:&virtualPath
                 fileSystemPath:&fileSystemPath]) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Directory target unavailable."];
        return;
    }

    NSError *error = nil;
    if ([[NSFileManager defaultManager] createDirectoryAtPath:fileSystemPath
                                  withIntermediateDirectories:NO
                                                   attributes:nil
                                                        error:&error]) {
        [self _sendReply:CODE_PATHNAME_CREATED message:[NSString stringWithFormat:@"\"%@\" directory created.", CKFTPQuotedPath(virtualPath)]];
    } else {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Unable to create directory."];
    }
}

- (void)_handleRMD:(NSString *)argument {
    NSString *fileSystemPath = nil;
    if (![self _resolveFTPPath:argument
            requireExistingPath:YES
                 forWriteTarget:NO
                    virtualPath:nil
                 fileSystemPath:&fileSystemPath]) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Directory unavailable."];
        return;
    }

    BOOL isDirectory = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:fileSystemPath isDirectory:&isDirectory] && isDirectory
        && [[NSFileManager defaultManager] removeItemAtPath:fileSystemPath error:nil]) {
        [self _sendReply:CODE_FILE_ACTION_OK message:@"Directory removed."];
    } else {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Unable to remove directory."];
    }
}

- (void)_handleRNFR:(NSString *)argument {
    NSString *fileSystemPath = nil;
    if (![self _resolveFTPPath:argument
            requireExistingPath:YES
                 forWriteTarget:NO
                    virtualPath:nil
                 fileSystemPath:&fileSystemPath]) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Rename source unavailable."];
        return;
    }
    _renameFromPath = fileSystemPath;
    [self _sendReply:CODE_NEED_MORE_INFO message:@"Ready for RNTO."];
}

- (void)_handleRNTO:(NSString *)argument {
    if (!_renameFromPath.length) {
        [self _sendReply:CODE_BAD_SEQUENCE message:@"Use RNFR first."];
        return;
    }

    NSString *fileSystemPath = nil;
    if (![self _resolveFTPPath:argument
            requireExistingPath:NO
                 forWriteTarget:YES
                    virtualPath:nil
                 fileSystemPath:&fileSystemPath]) {
        _renameFromPath = nil;
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Rename target unavailable."];
        return;
    }

    if ([[NSFileManager defaultManager] moveItemAtPath:_renameFromPath toPath:fileSystemPath error:nil]) {
        [self _sendReply:CODE_FILE_ACTION_OK message:@"Rename complete."];
    } else {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Unable to rename item."];
    }
    _renameFromPath = nil;
}

- (void)_handleSIZE:(NSString *)argument {
    NSString *fileSystemPath = nil;
    if (![self _resolveFTPPath:argument
            requireExistingPath:YES
                 forWriteTarget:NO
                    virtualPath:nil
                 fileSystemPath:&fileSystemPath]) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"File unavailable."];
        return;
    }

    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:fileSystemPath error:nil];
    if ([attributes[NSFileType] isEqualToString:NSFileTypeRegular]) {
        [self _sendReply:CODE_FILE_STATUS message:[attributes[NSFileSize] stringValue]];
    } else {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Not a regular file."];
    }
}

- (void)_handleMDTM:(NSString *)argument {
    NSString *fileSystemPath = nil;
    if (![self _resolveFTPPath:argument
            requireExistingPath:YES
                 forWriteTarget:NO
                    virtualPath:nil
                 fileSystemPath:&fileSystemPath]) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"File unavailable."];
        return;
    }

    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:fileSystemPath error:nil];
    NSDate *date = attributes[NSFileModificationDate];
    if (!date) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Modification time unavailable."];
        return;
    }

    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    formatter.dateFormat = @"yyyyMMddHHmmss";
    [self _sendReply:CODE_FILE_STATUS message:[formatter stringFromDate:date]];
}

- (void)_handleOPTS:(NSString *)argument {
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (NSString *word in [argument componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]) {
        if (word.length) {
            [words addObject:[word uppercaseString]];
        }
    }

    NSString *option = words.firstObject ?: @"";
    if (![option isEqualToString:PARAM_UTF8]) {
        // RFC 2389 asks for 501 when the option itself is unknown; 504 is for a known option
        // with a value we cannot honour.
        [self _sendReply:CODE_OPTION_UNSUPPORTED
                 message:[NSString stringWithFormat:@"Option %@ is not supported.",
                          option.length ? option : @"(none)"]];
        return;
    }

    // Only the reported state is toggled: APFS stores names as UTF-8, so renaming the wire
    // encoding would mean transcoding to something lossy. OFF is accepted for symmetry and
    // so a client that insists on turning UTF-8 off still sees a valid reply.
    NSString *value = words.count > 1 ? words[1] : @"";
    if ([value isEqualToString:PARAM_ON]) {
        _utf8Enabled = YES;
        [self _sendReply:CODE_COMMAND_OK message:@"UTF8 mode enabled."];
    } else if ([value isEqualToString:PARAM_OFF]) {
        _utf8Enabled = NO;
        [self _sendReply:CODE_COMMAND_OK message:@"UTF8 mode disabled. Names stay UTF-8 on the wire."];
    } else if (!value.length) {
        [self _sendReply:CODE_COMMAND_OK message:(_utf8Enabled ? @"UTF8 is on." : @"UTF8 is off.")];
    } else {
        [self _sendReply:CODE_UNSUPPORTED_PARAMETER message:@"Use OPTS UTF8 ON or OPTS UTF8 OFF."];
    }
}

- (void)_handleMLSD:(NSString *)argument {
    // RFC 3659 §7.1: the optional path behaves like the LIST argument, so client-side
    // options such as "-a" are stripped the same way.
    NSString *listArgument = [self _pathArgumentByRemovingListOptions:argument];
    NSString *fileSystemPath = nil;
    if (![self _resolveFTPPath:listArgument
            requireExistingPath:YES
                 forWriteTarget:NO
                    virtualPath:nil
                 fileSystemPath:&fileSystemPath]) {
        [self _sendReply:CODE_FILE_UNAVAILABLE message:@"Path unavailable."];
        return;
    }

    int dataSocket = [self _acceptDataSocketAfterPreliminaryReply:@"Opening machine-readable directory listing."];
    if (dataSocket < 0) {
        return;
    }

    BOOL sent = [self _sendMLSDForFileSystemPath:fileSystemPath dataSocket:dataSocket];
    [self _closeDataSocket];
    [self _sendReply:(sent ? CODE_CLOSING_DATA : CODE_TRANSFER_ABORTED)
             message:(sent ? @"Transfer complete." : @"Directory listing aborted.")];
}

- (BOOL)_sendMLSDForFileSystemPath:(NSString *)fileSystemPath dataSocket:(int)dataSocket {
    BOOL isDirectory = NO;
    NSFileManager *fileManager = [NSFileManager defaultManager];
    if (![fileManager fileExistsAtPath:fileSystemPath isDirectory:&isDirectory]) {
        return NO;
    }

    // MLSD describes a directory, but a client that names a file still deserves an answer
    // rather than an empty transfer.
    if (!isDirectory) {
        return CKFTPWriteString(dataSocket, [self _mlsxLineForPath:fileSystemPath
                                                       displayName:[fileSystemPath lastPathComponent]]);
    }

    NSArray<NSString *> *items = [[fileManager contentsOfDirectoryAtPath:fileSystemPath error:nil]
                                  sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    for (NSString *item in items) {
        NSString *childPath = [fileSystemPath stringByAppendingPathComponent:item];
        if (!CKFTPPathIsInsideRoot(childPath, _rootDirectory)) {
            continue;
        }
        if (!CKFTPWriteString(dataSocket, [self _mlsxLineForPath:childPath displayName:item])) {
            return NO;
        }
    }
    return YES;
}

- (NSString *)_mlsxLineForPath:(NSString *)path displayName:(NSString *)displayName {
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil] ?: @{};
    BOOL isDirectory = [attributes[NSFileType] isEqualToString:NSFileTypeDirectory];
    NSDate *date = attributes[NSFileModificationDate];

    NSMutableString *line = [NSMutableString string];
    [line appendFormat:@"type=%@;", (isDirectory ? FACT_DIRECTORY_TYPE : FACT_FILE_TYPE)];
    if (!isDirectory) {
        [line appendFormat:@"size=%llu;", [attributes[NSFileSize] unsignedLongLongValue]];
    }
    if (date) {
        NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        formatter.dateFormat = @"yyyyMMddHHmmss";
        [line appendFormat:@"modify=%@;", [formatter stringFromDate:date]];
    }
    [line appendFormat:@"perm=%@; %@\r\n",
     (isDirectory ? FACT_DIRECTORY_PERMISSIONS : FACT_FILE_PERMISSIONS),
     displayName ?: @""];
    return line;
}

- (NSString *)_pathArgumentByRemovingListOptions:(NSString *)argument {    NSString *candidate = CKFTPTrim(argument ?: @"");
    while ([candidate hasPrefix:@"-"]) {
        NSRange space = [candidate rangeOfCharacterFromSet:[NSCharacterSet whitespaceCharacterSet]];
        if (space.location == NSNotFound) {
            return @"";
        }
        candidate = CKFTPTrim([candidate substringFromIndex:NSMaxRange(space)]);
    }
    return candidate;
}

- (BOOL)_sendListingForFileSystemPath:(NSString *)fileSystemPath namesOnly:(BOOL)namesOnly dataSocket:(int)dataSocket {
    BOOL isDirectory = NO;
    NSFileManager *fileManager = [NSFileManager defaultManager];
    if (![fileManager fileExistsAtPath:fileSystemPath isDirectory:&isDirectory]) {
        return NO;
    }

    if (!isDirectory) {
        NSString *name = [fileSystemPath lastPathComponent];
        NSString *line = namesOnly ? [name stringByAppendingString:@"\r\n"] : [self _listLineForPath:fileSystemPath displayName:name];
        return CKFTPWriteString(dataSocket, line);
    }

    NSArray<NSString *> *items = [[fileManager contentsOfDirectoryAtPath:fileSystemPath error:nil] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    for (NSString *item in items) {
        NSString *childPath = [fileSystemPath stringByAppendingPathComponent:item];
        if (!CKFTPPathIsInsideRoot(childPath, _rootDirectory)) {
            continue;
        }
        NSString *line = namesOnly ? [item stringByAppendingString:@"\r\n"] : [self _listLineForPath:childPath displayName:item];
        if (!CKFTPWriteString(dataSocket, line)) {
            return NO;
        }
    }
    return YES;
}

- (NSString *)_listLineForPath:(NSString *)path displayName:(NSString *)displayName {
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil] ?: @{};
    BOOL isDirectory = [attributes[NSFileType] isEqualToString:NSFileTypeDirectory];
    unsigned long long size = [attributes[NSFileSize] unsignedLongLongValue];
    NSDate *date = attributes[NSFileModificationDate] ?: [NSDate dateWithTimeIntervalSince1970:0];

    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"MMM dd HH:mm";

    NSString *permissions = isDirectory ? @"drwxr-xr-x" : @"-rw-r--r--";
    return [NSString stringWithFormat:@"%@ 1 owner group %12llu %@ %@\r\n",
            permissions,
            size,
            [formatter stringFromDate:date],
            displayName ?: @""];
}

- (BOOL)_resolveFTPPath:(NSString *)argument
    requireExistingPath:(BOOL)requireExistingPath
         forWriteTarget:(BOOL)forWriteTarget
            virtualPath:(NSString * _Nullable * _Nullable)virtualPathOut
         fileSystemPath:(NSString * _Nullable * _Nullable)fileSystemPathOut {
    NSString *virtualPath = CKFTPVirtualPathByNormalizing(_cwd, CKFTPTrim(argument ?: @""));
    NSString *fileSystemPath = CKFTPFileSystemPathForVirtualPath(_rootDirectory, virtualPath);
    NSFileManager *fileManager = [NSFileManager defaultManager];

    BOOL targetExists = [fileManager fileExistsAtPath:fileSystemPath];
    if (requireExistingPath && !targetExists) {
        return NO;
    }

    if (forWriteTarget) {
        NSString *parentPath = [fileSystemPath stringByDeletingLastPathComponent];
        BOOL parentIsDirectory = NO;
        if (![fileManager fileExistsAtPath:parentPath isDirectory:&parentIsDirectory] || !parentIsDirectory) {
            return NO;
        }
        if (!CKFTPPathIsInsideRoot(parentPath, _rootDirectory)) {
            return NO;
        }
        if (targetExists && !CKFTPPathIsInsideRoot(fileSystemPath, _rootDirectory)) {
            return NO;
        }
    } else if (!CKFTPPathIsInsideRoot(fileSystemPath, _rootDirectory)) {
        return NO;
    }

    if (virtualPathOut) {
        *virtualPathOut = virtualPath;
    }
    if (fileSystemPathOut) {
        *fileSystemPathOut = fileSystemPath;
    }
    return YES;
}

@end
