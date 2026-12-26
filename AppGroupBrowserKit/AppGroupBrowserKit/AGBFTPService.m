//
//  AGBFTPService.m
//  AppGroupBrowserKit
//

#import "AGBFTPService.h"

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

NSString * const AGBFTPServiceErrorDomain = @"com.example.AppGroupBrowserKit.FTPService";

static const NSUInteger AGBFTPMaxCommandLength = 8192;
static const NSUInteger AGBFTPMaxConcurrentSessions = 5;
static const int AGBFTPDataConnectionWaitMilliseconds = 5000;

typedef NS_ENUM(NSInteger, AGBFTPServiceErrorCode) {
    AGBFTPServiceErrorAlreadyRunning = 1,
    AGBFTPServiceErrorInvalidRoot,
    AGBFTPServiceErrorInvalidCredentials,
    AGBFTPServiceErrorInvalidPort,
    AGBFTPServiceErrorSocket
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

// Arguments for TYPE / MODE / STRU.
static NSString * const PARAM_IMAGE_TYPE = @"I";
static NSString * const PARAM_LOCAL_BYTE_8 = @"L 8";
static NSString * const PARAM_STREAM_MODE = @"S";
static NSString * const PARAM_FILE_STRUCTURE = @"F";

/// Formats one reply line the way RFC 959 wants it, so only `_sendReply:` and the early
/// refusals build wire text.
static NSString *AGBFTPReplyLine(NSInteger code, NSString *message) {
    return [NSString stringWithFormat:@"%ld %@\r\n", (long)code, message ?: @""];
}

typedef NS_ENUM(NSInteger, AGBFTPAdmissionResult) {
    AGBFTPAdmissionAccepted = 0,
    AGBFTPAdmissionBusy,
    AGBFTPAdmissionNotServing
};

@class AGBFTPClientSession;

@interface AGBFTPService ()

@property (nonatomic, assign, readwrite) AGBFTPServiceState state;
@property (nonatomic, copy, readwrite, nullable) NSString *serviceIdentifier;
@property (nonatomic, copy, readwrite, nullable) NSString *rootDirectory;
@property (nonatomic, copy, readwrite, nullable) NSString *username;
@property (nonatomic, copy, readwrite, nullable) NSString *password;
@property (nonatomic, assign, readwrite) NSUInteger port;
@property (nonatomic, assign, readwrite) uint64_t listenerThreadIdentifier;
@property (nonatomic, assign) int listenerSocket;
@property (nonatomic, strong) NSMutableSet<AGBFTPClientSession *> *sessions;

- (void)_listenerThreadMain;
- (AGBFTPAdmissionResult)_admitSession:(AGBFTPClientSession *)session;
- (void)_sessionDidFinish:(AGBFTPClientSession *)session;
- (void)_closeAllSessions;

@end

@interface AGBFTPClientSession : NSObject

- (instancetype)initWithSocket:(int)socket
                 rootDirectory:(NSString *)rootDirectory
                      username:(NSString *)username
                      password:(NSString *)password
             serviceIdentifier:(NSString *)serviceIdentifier;
- (void)run;
- (void)requestClose;
- (void)refuseWithReply:(NSString *)reply;

// Weak on purpose: the service is the singleton that owns sessions, so a strong back
// pointer would close an owner cycle.
@property (nonatomic, weak) AGBFTPService *service;

@end

static NSError *AGBFTPError(AGBFTPServiceErrorCode code, NSString *message) {
    return [NSError errorWithDomain:AGBFTPServiceErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"FTP service error"}];
}

static NSString *AGBFTPStringFromErrno(NSString *prefix) {
    NSString *systemMessage = [NSString stringWithUTF8String:strerror(errno)] ?: @"unknown socket error";
    return [NSString stringWithFormat:@"%@: %@", prefix, systemMessage];
}

static void AGBFTPSetNoSigPipe(int socket) {
#ifdef SO_NOSIGPIPE
    int enabled = 1;
    setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &enabled, sizeof(enabled));
#endif
}

static void AGBFTPCloseSocket(int *socket) {
    if (socket && *socket >= 0) {
        shutdown(*socket, SHUT_RDWR);
        close(*socket);
        *socket = -1;
    }
}

static BOOL AGBFTPWriteAll(int socket, const void *bytes, size_t length) {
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

static BOOL AGBFTPWriteData(int socket, NSData *data) {
    if (!data.length) {
        return YES;
    }
    return AGBFTPWriteAll(socket, data.bytes, data.length);
}

static BOOL AGBFTPWriteString(int socket, NSString *string) {
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    return AGBFTPWriteData(socket, data);
}

static NSString *AGBFTPTrim(NSString *string) {
    return [string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *AGBFTPNormalizedRootDirectory(NSString *rootDirectory) {
    return rootDirectory.length ? [rootDirectory stringByStandardizingPath] : @"";
}

static BOOL AGBFTPServiceStateOccupiesListener(AGBFTPServiceState state) {
    return state == AGBFTPServiceStateStarting
        || state == AGBFTPServiceStateRunning
        || state == AGBFTPServiceStateStopping;
}

static BOOL AGBFTPServiceStateIsServing(AGBFTPServiceState state) {
    return state == AGBFTPServiceStateStarting
        || state == AGBFTPServiceStateRunning;
}

static BOOL AGBFTPPathIsInsideRoot(NSString *path, NSString *root) {
    NSString *resolvedRoot = [[root stringByResolvingSymlinksInPath] stringByStandardizingPath];
    NSString *resolvedPath = [[path stringByResolvingSymlinksInPath] stringByStandardizingPath];
    if ([resolvedPath isEqualToString:resolvedRoot]) {
        return YES;
    }
    NSString *rootPrefix = [resolvedRoot stringByAppendingString:@"/"];
    return [resolvedPath hasPrefix:rootPrefix];
}

static NSString *AGBFTPVirtualPathByNormalizing(NSString *cwd, NSString *path) {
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

static NSString *AGBFTPFileSystemPathForVirtualPath(NSString *root, NSString *virtualPath) {
    if ([virtualPath isEqualToString:@"/"]) {
        return root;
    }
    NSString *relativePath = [virtualPath substringFromIndex:1];
    return [root stringByAppendingPathComponent:relativePath];
}

static NSString *AGBFTPQuotedPath(NSString *path) {
    return [path stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""];
}

static BOOL AGBFTPDirectoryAllowsWriteProbe(NSString *directoryPath) {
    if (!directoryPath.length) {
        return NO;
    }

    NSString *probeName = [NSString stringWithFormat:@".agb_ftp_write_probe_%@", [[NSUUID UUID] UUIDString]];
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

static void *AGBFTPListenerThreadEntry(void *context) {
    @autoreleasepool {
        AGBFTPService *service = (__bridge_transfer AGBFTPService *)context;
        [service _listenerThreadMain];
    }
    return NULL;
}

static void *AGBFTPClientThreadEntry(void *context) {
    @autoreleasepool {
        AGBFTPClientSession *session = (__bridge_transfer AGBFTPClientSession *)context;
        [session run];
    }
    return NULL;
}

NSString *NSStringFromAGBFTPServiceState(AGBFTPServiceState state) {
    switch (state) {
        case AGBFTPServiceStateIdle:
            return @"idle";
        case AGBFTPServiceStateStarting:
            return @"starting";
        case AGBFTPServiceStateRunning:
            return @"running";
        case AGBFTPServiceStateStopping:
            return @"stopping";
        case AGBFTPServiceStateFailed:
            return @"failed";
    }
    return @"unknown";
}

@implementation AGBFTPService

+ (instancetype)sharedService {
    static AGBFTPService *service = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        service = [[AGBFTPService alloc] initPrivate];
    });
    return service;
}

- (instancetype)init {
    return [AGBFTPService sharedService];
}

- (instancetype)initPrivate {
    self = [super init];
    if (self) {
        _state = AGBFTPServiceStateIdle;
        _listenerSocket = -1;
        _port = 0;
        _sessions = [NSMutableSet set];
    }
    return self;
}

+ (NSString *)defaultUsername {
    return @"agb";
}

+ (NSString *)defaultPassword {
    return @"agb";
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
        return AGBFTPServiceStateOccupiesListener(_state);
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
    NSString *normalizedRoot = [AGBFTPNormalizedRootDirectory(rootDirectory) copy];
    NSString *trimmedUsername = AGBFTPTrim(username ?: @"");
    NSString *trimmedPassword = password ?: @"";

    @synchronized (self) {
        if (AGBFTPServiceStateOccupiesListener(_state)) {
            if (error) {
                BOOL sameRoot = _rootDirectory.length && [_rootDirectory isEqualToString:normalizedRoot];
                NSString *message = sameRoot
                    ? @"FTP service is already running for this root."
                    : @"FTP service is already running for another browser root. Stop that service or switch roots before starting a new one.";
                if (_state == AGBFTPServiceStateStopping) {
                    message = @"FTP service is stopping. Please try again in a moment.";
                }
                *error = AGBFTPError(AGBFTPServiceErrorAlreadyRunning, message);
            }
            return NO;
        }
        _state = AGBFTPServiceStateStarting;
    }

    BOOL isDirectory = NO;
    NSFileManager *fileManager = [NSFileManager defaultManager];
    if (!normalizedRoot.length
        || ![fileManager fileExistsAtPath:normalizedRoot isDirectory:&isDirectory]
        || !isDirectory
        || !AGBFTPDirectoryAllowsWriteProbe(normalizedRoot)) {
        @synchronized (self) {
            _state = AGBFTPServiceStateIdle;
        }
        if (error) {
            *error = AGBFTPError(AGBFTPServiceErrorInvalidRoot, @"FTP root must be an existing writable directory.");
        }
        return NO;
    }

    if (!trimmedUsername.length || !trimmedPassword.length) {
        @synchronized (self) {
            _state = AGBFTPServiceStateIdle;
        }
        if (error) {
            *error = AGBFTPError(AGBFTPServiceErrorInvalidCredentials, @"FTP username and password are required.");
        }
        return NO;
    }

    if (port == 0 || port > UINT16_MAX) {
        @synchronized (self) {
            _state = AGBFTPServiceStateIdle;
        }
        if (error) {
            *error = AGBFTPError(AGBFTPServiceErrorInvalidPort, @"FTP port must be between 1 and 65535.");
        }
        return NO;
    }

    int listener = socket(AF_INET, SOCK_STREAM, 0);
    if (listener < 0) {
        @synchronized (self) {
            _state = AGBFTPServiceStateIdle;
        }
        if (error) {
            *error = AGBFTPError(AGBFTPServiceErrorSocket, AGBFTPStringFromErrno(@"Unable to create FTP listener socket"));
        }
        return NO;
    }

    AGBFTPSetNoSigPipe(listener);
    int reuse = 1;
    setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));

    struct sockaddr_in address;
    memset(&address, 0, sizeof(address));
    address.sin_len = sizeof(address);
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_ANY);
    address.sin_port = htons((uint16_t)port);

    if (bind(listener, (struct sockaddr *)&address, sizeof(address)) < 0) {
        NSString *message = AGBFTPStringFromErrno(@"Unable to bind FTP listener socket");
        close(listener);
        @synchronized (self) {
            _state = AGBFTPServiceStateIdle;
        }
        if (error) {
            *error = AGBFTPError(AGBFTPServiceErrorSocket, message);
        }
        return NO;
    }

    if (listen(listener, 8) < 0) {
        NSString *message = AGBFTPStringFromErrno(@"Unable to listen on FTP socket");
        close(listener);
        @synchronized (self) {
            _state = AGBFTPServiceStateIdle;
        }
        if (error) {
            *error = AGBFTPError(AGBFTPServiceErrorSocket, message);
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
        _state = AGBFTPServiceStateRunning;
    }

    pthread_t thread;
    void *threadContext = (__bridge_retained void *)self;
    int result = pthread_create(&thread, NULL, AGBFTPListenerThreadEntry, threadContext);
    if (result != 0) {
        CFRelease(threadContext);
        AGBFTPCloseSocket(&listener);
        @synchronized (self) {
            _listenerSocket = -1;
            _rootDirectory = nil;
            _username = nil;
            _password = nil;
            _port = 0;
            _serviceIdentifier = nil;
            _listenerThreadIdentifier = 0;
            _state = AGBFTPServiceStateIdle;
        }
        if (error) {
            NSString *message = [NSString stringWithFormat:@"Unable to create FTP listener thread: %s", strerror(result)];
            *error = AGBFTPError(AGBFTPServiceErrorSocket, message);
        }
        return NO;
    }
    pthread_detach(thread);

    return YES;
}

- (void)stop {
    @synchronized (self) {
        if (_state == AGBFTPServiceStateIdle) {
            return;
        }
        _state = AGBFTPServiceStateStopping;
        AGBFTPCloseSocket(&_listenerSocket);
    }

    // Stopping the service must also drop whoever is already connected; otherwise a
    // client that logged in before the stop keeps reading and writing the container.
    [self _closeAllSessions];
}

- (void)_closeAllSessions {
    NSArray<AGBFTPClientSession *> *sessions = nil;
    @synchronized (self) {
        sessions = [_sessions allObjects];
    }

    for (AGBFTPClientSession *session in sessions) {
        [session requestClose];
    }
}

- (AGBFTPAdmissionResult)_admitSession:(AGBFTPClientSession *)session {
    @synchronized (self) {
        if (_state != AGBFTPServiceStateRunning) {
            return AGBFTPAdmissionNotServing;
        }
        if (_sessions.count >= AGBFTPMaxConcurrentSessions) {
            return AGBFTPAdmissionBusy;
        }
        [_sessions addObject:session];
        return AGBFTPAdmissionAccepted;
    }
}

- (void)_sessionDidFinish:(AGBFTPClientSession *)session {
    @synchronized (self) {
        [_sessions removeObject:session];
    }
}

- (BOOL)isServingRootDirectory:(NSString *)rootDirectory {
    NSString *normalizedRoot = AGBFTPNormalizedRootDirectory(rootDirectory);
    @synchronized (self) {
        return AGBFTPServiceStateIsServing(_state)
            && normalizedRoot.length
            && [_rootDirectory isEqualToString:normalizedRoot];
    }
}

- (BOOL)isRunningForDifferentRootDirectory:(NSString *)rootDirectory {
    NSString *normalizedRoot = AGBFTPNormalizedRootDirectory(rootDirectory);
    @synchronized (self) {
        if (!AGBFTPServiceStateOccupiesListener(_state) || !_rootDirectory.length || !normalizedRoot.length) {
            return NO;
        }
        return ![_rootDirectory isEqualToString:normalizedRoot];
    }
}

- (NSDictionary<NSString *, id> *)statusSnapshot {
    @synchronized (self) {
        NSMutableDictionary<NSString *, id> *snapshot = [NSMutableDictionary dictionary];
        snapshot[@"state"] = NSStringFromAGBFTPServiceState(_state);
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
            if (_state != AGBFTPServiceStateRunning || _listenerSocket < 0) {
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

        AGBFTPSetNoSigPipe(client);
        AGBFTPClientSession *session = [[AGBFTPClientSession alloc] initWithSocket:client
                                                                     rootDirectory:root
                                                                          username:username
                                                                          password:password
                                                                 serviceIdentifier:identifier];
        session.service = self;

        AGBFTPAdmissionResult admission = [self _admitSession:session];
        if (admission != AGBFTPAdmissionAccepted) {
            NSString *message = admission == AGBFTPAdmissionBusy
                ? [NSString stringWithFormat:@"Too many concurrent connections (max %lu). Try again later.",
                   (unsigned long)AGBFTPMaxConcurrentSessions]
                : @"Service is shutting down.";
            [session refuseWithReply:AGBFTPReplyLine(CODE_SERVICE_UNAVAILABLE, message)];
            continue;
        }

        pthread_t clientThread;
        void *clientContext = (__bridge_retained void *)session;
        int result = pthread_create(&clientThread, NULL, AGBFTPClientThreadEntry, clientContext);
        if (result == 0) {
            pthread_detach(clientThread);
        } else {
            [self _sessionDidFinish:session];
            CFRelease(clientContext);
        }
    }

    @synchronized (self) {
        if (_listenerSocket >= 0) {
            AGBFTPCloseSocket(&_listenerSocket);
        }
        _rootDirectory = nil;
        _username = nil;
        _password = nil;
        _port = 0;
        _serviceIdentifier = nil;
        _listenerThreadIdentifier = 0;
        _state = AGBFTPServiceStateIdle;
    }

    // The listener can also die from an unrecoverable accept error rather than from
    // -stop, so drain whatever sessions are still attached here as well.
    [self _closeAllSessions];
}

@end

@interface AGBFTPClientSession ()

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
@property (nonatomic, assign) BOOL shouldClose;
@property (nonatomic, copy, nullable) NSString *renameFromPath;

@end

@implementation AGBFTPClientSession

- (instancetype)initWithSocket:(int)socket
                 rootDirectory:(NSString *)rootDirectory
                      username:(NSString *)username
                      password:(NSString *)password
             serviceIdentifier:(NSString *)serviceIdentifier {
    self = [super init];
    if (self) {
        _controlSocket = socket;
        _passiveSocket = -1;
        _dataSocket = -1;
        _rootDirectory = [[[rootDirectory stringByResolvingSymlinksInPath] stringByStandardizingPath] copy];
        _username = [username copy];
        _password = [password copy];
        _serviceIdentifier = [serviceIdentifier copy];
        _cwd = @"/";
        _binaryMode = YES;
    }
    return self;
}

- (void)dealloc {
    AGBFTPCloseSocket(&_dataSocket);
    AGBFTPCloseSocket(&_passiveSocket);
    AGBFTPCloseSocket(&_controlSocket);
}

- (void)run {
    [self _sendReply:CODE_SERVICE_READY message:[NSString stringWithFormat:@"Welcome, AppGroupBrowserKit FTP ready (%@)", _serviceIdentifier]];

    while (!_shouldClose) {
        NSString *line = [self _readLine];
        if (!line) {
            break;
        }
        [self _handleCommandLine:line];
    }

    // Release descriptors here rather than relying on -dealloc: a long-lived tool that
    // accepts and drops many connections must not accumulate open sockets.
    @synchronized (self) {
        AGBFTPCloseSocket(&_dataSocket);
        AGBFTPCloseSocket(&_passiveSocket);
        AGBFTPCloseSocket(&_controlSocket);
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
        AGBFTPWriteString(_controlSocket, line);
    }
    _shouldClose = YES;
    @synchronized (self) {
        AGBFTPCloseSocket(&_controlSocket);
    }
}

- (NSString *)_readLine {
    NSMutableData *data = [NSMutableData data];
    while (data.length < AGBFTPMaxCommandLength) {
        char byte = 0;
        ssize_t readCount = recv(_controlSocket, &byte, 1, 0);
        if (readCount < 0) {
            if (errno == EINTR) {
                continue;
            }
            return nil;
        }
        if (readCount == 0) {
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
    AGBFTPWriteString(_controlSocket, AGBFTPReplyLine(code, message));
}

- (void)_sendRaw:(NSString *)string {
    AGBFTPWriteString(_controlSocket, string);
}

- (void)_handleCommandLine:(NSString *)line {
    NSString *trimmedLine = AGBFTPTrim(line);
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
        argument = AGBFTPTrim([trimmedLine substringFromIndex:NSMaxRange(whitespaceRange)]);
    }

    if ([command isEqualToString:CMD_QUIT]) {
        [self _sendReply:CODE_CLOSING_CONTROL message:@"Goodbye from AGB."];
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
                                CMD_MDTM, @"UTF8"] componentsJoinedByString:@"\r\n "];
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
        [self _sendReply:CODE_PATHNAME_CREATED message:[NSString stringWithFormat:@"\"%@\" is the current directory.", AGBFTPQuotedPath(_cwd)]];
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
        [self _sendReply:CODE_COMMAND_OK message:@"OK."];
    } else {
        [self _sendReply:CODE_NOT_IMPLEMENTED message:@"Command not implemented."];
    }
}

- (void)_handleTYPE:(NSString *)argument {
    NSString *type = [[argument uppercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([type isEqualToString:PARAM_IMAGE_TYPE] || [type isEqualToString:PARAM_LOCAL_BYTE_8]) {
        _binaryMode = YES;
        [self _sendReply:CODE_COMMAND_OK message:@"Binary mode accepted."];
    } else {
        _binaryMode = YES;
        [self _sendReply:CODE_UNSUPPORTED_PARAMETER message:@"Only binary mode is supported."];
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
    AGBFTPCloseSocket(&_passiveSocket);

    // PASV and EPSV use the same passive data listener here. This SDK is IPv4-only,
    // so the FTP command only changes whether the control reply is 227 or 229.
    int passive = socket(AF_INET, SOCK_STREAM, 0);
    if (passive < 0) {
        [self _sendReply:CODE_CANT_OPEN_DATA message:@"Unable to create passive socket."];
        return NO;
    }

    AGBFTPSetNoSigPipe(passive);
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
        ready = poll(&descriptor, 1, AGBFTPDataConnectionWaitMilliseconds);
        if (ready < 0 && errno == EINTR) {
            continue;
        }
        break;
    }

    if (ready <= 0) {
        NSString *message = (ready == 0)
            ? @"Data connection timed out."
            : AGBFTPStringFromErrno(@"Unable to wait for data connection");
        AGBFTPCloseSocket(&_passiveSocket);
        [self _sendReply:CODE_CANT_OPEN_DATA message:message];
        return -1;
    }

    struct sockaddr_in dataAddress;
    socklen_t dataAddressLength = sizeof(dataAddress);
    int dataSocket = accept(_passiveSocket, (struct sockaddr *)&dataAddress, &dataAddressLength);
    AGBFTPCloseSocket(&_passiveSocket);
    if (dataSocket < 0) {
        [self _sendReply:CODE_CANT_OPEN_DATA message:@"Unable to accept data connection."];
        return -1;
    }

    AGBFTPSetNoSigPipe(dataSocket);
    @synchronized (self) {
        _dataSocket = dataSocket;
    }
    return dataSocket;
}

- (void)_closeDataSocket {
    @synchronized (self) {
        AGBFTPCloseSocket(&_dataSocket);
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
        if (!AGBFTPWriteAll(dataSocket, buffer, (size_t)count)) {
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
        [self _sendReply:CODE_PATHNAME_CREATED message:[NSString stringWithFormat:@"\"%@\" directory created.", AGBFTPQuotedPath(virtualPath)]];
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

- (NSString *)_pathArgumentByRemovingListOptions:(NSString *)argument {
    NSString *candidate = AGBFTPTrim(argument ?: @"");
    while ([candidate hasPrefix:@"-"]) {
        NSRange space = [candidate rangeOfCharacterFromSet:[NSCharacterSet whitespaceCharacterSet]];
        if (space.location == NSNotFound) {
            return @"";
        }
        candidate = AGBFTPTrim([candidate substringFromIndex:NSMaxRange(space)]);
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
        return AGBFTPWriteString(dataSocket, line);
    }

    NSArray<NSString *> *items = [[fileManager contentsOfDirectoryAtPath:fileSystemPath error:nil] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    for (NSString *item in items) {
        NSString *childPath = [fileSystemPath stringByAppendingPathComponent:item];
        if (!AGBFTPPathIsInsideRoot(childPath, _rootDirectory)) {
            continue;
        }
        NSString *line = namesOnly ? [item stringByAppendingString:@"\r\n"] : [self _listLineForPath:childPath displayName:item];
        if (!AGBFTPWriteString(dataSocket, line)) {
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
    NSString *virtualPath = AGBFTPVirtualPathByNormalizing(_cwd, AGBFTPTrim(argument ?: @""));
    NSString *fileSystemPath = AGBFTPFileSystemPathForVirtualPath(_rootDirectory, virtualPath);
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
        if (!AGBFTPPathIsInsideRoot(parentPath, _rootDirectory)) {
            return NO;
        }
        if (targetExists && !AGBFTPPathIsInsideRoot(fileSystemPath, _rootDirectory)) {
            return NO;
        }
    } else if (!AGBFTPPathIsInsideRoot(fileSystemPath, _rootDirectory)) {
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
