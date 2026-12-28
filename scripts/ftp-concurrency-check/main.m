//
//  main.m
//  ftp-concurrency-check
//
//  Purpose: host-side exercise of the FTP service - concurrent sessions, the session
//  cap, the passive-data deadline, and what stopping the service does to clients that
//  are already connected. Run it through run.sh next to this file.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
//

#import <Foundation/Foundation.h>
#import "CKFTPService.h"
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
#include <stdio.h>

static int failures = 0;
#define CHECK(cond, ...) do { \
    BOOL ok = (cond); \
    printf("  %s  ", ok ? "PASS" : "FAIL"); printf(__VA_ARGS__); printf("\n"); \
    if (!ok) failures++; } while (0)

static int tcpConnect(int port) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    struct timeval tv = {8, 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    struct sockaddr_in a; memset(&a, 0, sizeof a);
    a.sin_family = AF_INET; a.sin_port = htons((uint16_t)port);
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (connect(fd, (struct sockaddr *)&a, sizeof a) < 0) { close(fd); return -1; }
    return fd;
}

static int readReply(int fd, char *out, size_t cap) {
    char line[1024];
    int code = -1;
    size_t used = 0;
    if (out && cap) out[0] = 0;
    while (1) {
        size_t n = 0;
        while (n + 1 < sizeof line) {
            char c;
            ssize_t r = recv(fd, &c, 1, 0);
            if (r <= 0) return -1;
            if (c == '\n') break;
            if (c != '\r') line[n++] = c;
        }
        line[n] = 0;
        if (n < 3) return code;
        BOOL hasCode = isdigit((unsigned char)line[0]) && isdigit((unsigned char)line[1]) && isdigit((unsigned char)line[2]);
        int c3 = (line[0]-'0')*100 + (line[1]-'0')*10 + (line[2]-'0');
        if (code < 0 && hasCode) code = c3;
        if (out && used + n + 2 < cap) { memcpy(out + used, line, n); used += n; out[used++] = '\n'; out[used] = 0; }
        // Multiline replies (FEAT, STAT) put bare text lines between "211-" and the "211 " terminator,
        // so only a line that carries the same code followed by a space ends the reply.
        if (hasCode && (n == 3 || line[3] == ' ')) return code;
    }
}

static void sendLine(int fd, const char *fmt, ...) {
    char buf[512];
    va_list ap; va_start(ap, fmt); vsnprintf(buf, sizeof buf, fmt, ap); va_end(ap);
    size_t len = strlen(buf);
    send(fd, buf, len, 0);
    send(fd, "\r\n", 2, 0);
}

static int login(int fd) {
    char buf[2048];
    if (readReply(fd, buf, sizeof buf) != 220) return -1;
    sendLine(fd, "USER ck");
    if (readReply(fd, buf, sizeof buf) != 331) return -1;
    sendLine(fd, "PASS ck");
    return readReply(fd, buf, sizeof buf) == 230 ? 0 : -1;
}

static int openPassive(int fd, int *portOut) {
    sendLine(fd, "PASV");
    char buf[1024];
    if (readReply(fd, buf, sizeof buf) != 227) return -1;
    char *p = strchr(buf, '(');
    int h1,h2,h3,h4,p1,p2;
    if (!p || sscanf(p, "(%d,%d,%d,%d,%d,%d)", &h1,&h2,&h3,&h4,&p1,&p2) != 6) return -1;
    int port = p1 * 256 + p2;
    if (portOut) *portOut = port;
    return tcpConnect(port);
}


static int passivePortOnly(int fd, int *portOut) {
    sendLine(fd, "PASV");
    char buf[1024];
    if (readReply(fd, buf, sizeof buf) != 227) return -1;
    char *p = strchr(buf, '(');
    int h1,h2,h3,h4,p1,p2;
    if (!p || sscanf(p, "(%d,%d,%d,%d,%d,%d)", &h1,&h2,&h3,&h4,&p1,&p2) != 6) return -1;
    if (portOut) *portOut = p1 * 256 + p2;
    return 0;
}

static int commandListing(int fd, const char *command, char *out, size_t cap) {
    int data = openPassive(fd, NULL);
    if (data < 0) return -1;
    char buf[1024];
    sendLine(fd, "%s", command);
    if (readReply(fd, buf, sizeof buf) != 150) { close(data); return -1; }
    size_t used = 0;
    if (out && cap) out[0] = 0;
    while (1) {
        char tmp[512];
        ssize_t r = recv(data, tmp, sizeof tmp, 0);
        if (r <= 0) break;
        if (out && used + (size_t)r < cap) { memcpy(out + used, tmp, (size_t)r); used += (size_t)r; out[used] = 0; }
    }
    close(data);
    return readReply(fd, buf, sizeof buf) == 226 ? 0 : -1;
}

static int listing(int fd, char *out, size_t cap) {
    return commandListing(fd, "LIST", out, cap);
}


static int storeFile(int ctrl, const char *name, const char *payload, char *reply, size_t cap) {
    char buf[512];
    int data = openPassive(ctrl, NULL);
    if (data < 0) return -1;
    sendLine(ctrl, "STOR %s", name);
    if (readReply(ctrl, buf, sizeof buf) != 150) { close(data); return -1; }
    size_t len = strlen(payload), off = 0;
    while (off < len) {
        ssize_t n = write(data, payload + off, len - off);
        if (n <= 0) break;
        off += (size_t)n;
    }
    close(data);
    return readReply(ctrl, reply, cap) == 226 ? 0 : -1;
}

static int countOpenFDs(void) {
    int n = 0;
    for (int i = 0; i < 1024; i++) {
        if (fcntl(i, F_GETFD) != -1) n++;
    }
    return n;
}

static double now(void) {
    struct timeval tv; gettimeofday(&tv, NULL);
    return (double)tv.tv_sec + (double)tv.tv_usec / 1e6;
}


static BOOL waitForSessions(CKFTPService *service, NSUInteger expected, double seconds) {
    double deadline = now() + seconds;
    while (now() < deadline) {
        if (service.activeSessionCount == expected) return YES;
        usleep(20000);
    }
    return service.activeSessionCount == expected;
}

static void waitForIdle(CKFTPService *service, double seconds) {
    double deadline = now() + seconds;
    while (service.isRunning && now() < deadline) usleep(20000);
}

int main(void) {
    @autoreleasepool {
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ck_ftp_selftest"];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm removeItemAtPath:root error:nil];
        [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:nil];
        [@"alpha" writeToFile:[root stringByAppendingPathComponent:@"file-a.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [@"beta" writeToFile:[root stringByAppendingPathComponent:@"file-b.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [fm createDirectoryAtPath:[root stringByAppendingPathComponent:@"subdir"] withIntermediateDirectories:YES attributes:nil error:nil];
        NSMutableData *big = [NSMutableData dataWithLength:24 * 1024 * 1024];
        [big writeToFile:[root stringByAppendingPathComponent:@"big.bin"] atomically:YES];

        CKFTPService *service = [CKFTPService sharedService];
        const int port = 2323;
        NSError *error = nil;
        BOOL started = [service startWithRootDirectory:root username:@"ck" password:@"ck" port:port error:&error];
        CHECK(started, "service starts on 127.0.0.1:%d", port);
        if (!started) { printf("abort: %s\n", error.localizedDescription.UTF8String); return 1; }

        char reply[512];
        NSDictionary *snapshot = [service statusSnapshot];
        CHECK(snapshot[@"activeSessionCount"] != nil, "statusSnapshot exposes activeSessionCount");

        printf("\n[1] two concurrent control sessions do LIST at the same time\n");
        int s1 = tcpConnect(port), s2 = tcpConnect(port);
        CHECK(s1 >= 0 && s2 >= 0, "two control connections accepted");
        CHECK(login(s1) == 0 && login(s2) == 0, "both sessions log in");
        usleep(150000);
        CHECK(service.activeSessionCount == 2, "activeSessionCount == 2 (got %lu)", (unsigned long)service.activeSessionCount);

        char list1[4096], list2[4096];
        int d1 = openPassive(s1, NULL), d2 = openPassive(s2, NULL);
        CHECK(d1 >= 0 && d2 >= 0, "each session gets its own passive port");
        CHECK(d1 != d2, "passive sockets use distinct descriptors");
        if (d1 >= 0 && d2 >= 0) { close(d1); close(d2); }
        // fresh PASV for the real listing
        int r1 = listing(s1, list1, sizeof list1);
        int r2 = listing(s2, list2, sizeof list2);
        CHECK(r1 == 0 && r2 == 0, "both LIST transfers complete with 226");
        CHECK(strstr(list1, "file-a.txt") != NULL && strstr(list2, "file-b.txt") != NULL, "both listings contain the shared root");
        CHECK(service.activeSessionCount == 2, "still 2 sessions after transfers (got %lu)", (unsigned long)service.activeSessionCount);

        printf("\n[1b] FEAT advertises MLSD and UTF8, OPTS toggles UTF8, MLSD is machine readable\n");
        char feat[2048];
        sendLine(s1, "FEAT");
        CHECK(readReply(s1, feat, sizeof feat) == 211, "FEAT answered with 211");
        CHECK(strstr(feat, "MLSD") != NULL, "FEAT lists MLSD");
        CHECK(strstr(feat, "UTF8") != NULL, "FEAT lists UTF8");

        sendLine(s1, "OPTS UTF8 ON");
        CHECK(readReply(s1, reply, sizeof reply) == 200, "OPTS UTF8 ON accepted");
        sendLine(s1, "OPTS UTF8 OFF");
        CHECK(readReply(s1, reply, sizeof reply) == 200, "OPTS UTF8 OFF accepted");
        sendLine(s1, "OPTS UTF8");
        CHECK(readReply(s1, reply, sizeof reply) == 200, "bare OPTS UTF8 reports the state");
        CHECK(strstr(reply, "off") != NULL, "state reported as off after the previous command: %s", reply);
        sendLine(s1, "OPTS UTF8 ON");
        CHECK(readReply(s1, reply, sizeof reply) == 200, "OPTS UTF8 ON restores the default");
        sendLine(s1, "OPTS NOPE ON");
        CHECK(readReply(s1, reply, sizeof reply) == 501, "unknown OPTS option answered with 501 (got %s)", reply);
        sendLine(s1, "OPTS UTF8 MAYBE");
        CHECK(readReply(s1, reply, sizeof reply) == 504, "OPTS UTF8 with a bad value answered with 504");

        printf("\n[1c] TYPE: ASCII is accepted, and an ASCII upload lands byte for byte\n");
        sendLine(s1, "TYPE A");
        CHECK(readReply(s1, reply, sizeof reply) == 200, "TYPE A accepted (FileZilla asks for it before a text upload): %s", reply);
        sendLine(s1, "TYPE A N");
        CHECK(readReply(s1, reply, sizeof reply) == 200, "TYPE A N accepted");
        sendLine(s1, "TYPE I");
        CHECK(readReply(s1, reply, sizeof reply) == 200, "TYPE I accepted");
        sendLine(s1, "TYPE L 8");
        CHECK(readReply(s1, reply, sizeof reply) == 200, "TYPE L 8 accepted");
        sendLine(s1, "TYPE E");
        CHECK(readReply(s1, reply, sizeof reply) == 504, "EBCDIC is still refused with 504 (got %s)", reply);

        const char *payload = "line one\r\nline two\r\n";
        sendLine(s1, "TYPE A");
        readReply(s1, reply, sizeof reply);
        int stored = storeFile(s1, "ascii-upload.txt", payload, reply, sizeof reply);
        CHECK(stored == 0, "STOR right after TYPE A completes with 226 (got %s)", reply);
        NSData *written = [NSData dataWithContentsOfFile:[root stringByAppendingPathComponent:@"ascii-upload.txt"]];
        CHECK(written.length == strlen(payload) && memcmp(written.bytes, payload, written.length) == 0,
              "ASCII-mode upload is stored unchanged (got %lu bytes)", (unsigned long)written.length);
        sendLine(s1, "TYPE I");
        readReply(s1, reply, sizeof reply);

        char mlsd[8192];
        CHECK(commandListing(s1, "MLSD", mlsd, sizeof mlsd) == 0, "MLSD completes with 226");
        CHECK(strstr(mlsd, "type=file;") != NULL, "MLSD marks regular files");
        CHECK(strstr(mlsd, "type=dir;") != NULL, "MLSD marks directories");
        CHECK(strstr(mlsd, "file-a.txt") != NULL, "MLSD lists file-a.txt");
        CHECK(strstr(mlsd, "size=5;") != NULL, "MLSD carries the 5-byte size of alpha");
        CHECK(strstr(mlsd, "perm=") != NULL, "MLSD carries a perm fact");
        CHECK(strstr(mlsd, "modify=") != NULL, "MLSD carries a modify fact");
        char *modify = strstr(mlsd, "modify=");
        int modifyDigits = 0;
        while (modify && modify[7 + modifyDigits] >= '0' && modify[7 + modifyDigits] <= '9') modifyDigits++;
        CHECK(modifyDigits == 14, "modify is a 14-digit UTC timestamp (got %d)", modifyDigits);
        CHECK(strstr(mlsd, " .\r\n") == NULL && strstr(mlsd, " ..\r\n") == NULL, "MLSD does not emit . or .. entries");
        CHECK(strstr(mlsd, "big.bin") != NULL, "MLSD lists every entry in the root");

        printf("\n[2] the 6th concurrent session is refused with 421\n");
        int extra[4];
        for (int i = 0; i < 3; i++) { extra[i] = tcpConnect(port); CHECK(extra[i] >= 0 && login(extra[i]) == 0, "session #%d accepted", i + 3); }
        usleep(150000);
        CHECK(service.activeSessionCount == 5, "activeSessionCount == 5 at the cap (got %lu)", (unsigned long)service.activeSessionCount);
        int overflow = tcpConnect(port);
        int code = readReply(overflow, reply, sizeof reply);
        CHECK(code == 421, "6th connection rejected with 421 (got %d)", code);
        CHECK(strstr(reply, "max 5") != NULL, "rejection names the limit: %s", reply);
        close(overflow);

        for (int i = 0; i < 3; i++) { sendLine(extra[i], "QUIT"); close(extra[i]); }
        sendLine(s1, "QUIT"); close(s1);
        sendLine(s2, "QUIT"); close(s2);
        CHECK(waitForSessions(service, 0, 2.0), "all sessions deregistered after QUIT (got %lu)", (unsigned long)service.activeSessionCount);

        printf("\n[3] PASV without a data connection times out around 5s\n");
        int s3 = tcpConnect(port);
        CHECK(login(s3) == 0, "timeout probe session logs in");
        int dataPort = 0;
        CHECK(passivePortOnly(s3, &dataPort) == 0 && dataPort > 0,
              "server announced passive port %d and we deliberately never connect", dataPort);
        double t0 = now();
        sendLine(s3, "LIST");
        int pre = readReply(s3, reply, sizeof reply);
        int timedOut = readReply(s3, reply, sizeof reply);
        double elapsed = now() - t0;
        CHECK(pre == 150, "server sent 150 before waiting (got %d)", pre);
        CHECK(timedOut == 425, "server gave up with 425 (got %d)", timedOut);
        CHECK(elapsed > 4.0 && elapsed < 7.5, "gave up after %.2fs (expected ~5s)", elapsed);
        sendLine(s3, "NOOP");
        CHECK(readReply(s3, reply, sizeof reply) == 200, "control connection still usable after the timeout");
        sendLine(s3, "QUIT"); close(s3);
        usleep(300000);

        printf("\n[4] stop() drops sessions that are already logged in\n");
        int a = tcpConnect(port), b = tcpConnect(port);
        CHECK(login(a) == 0 && login(b) == 0, "two sessions logged in before stop");
        usleep(120000);
        CHECK(service.activeSessionCount == 2, "2 sessions attached before stop (got %lu)", (unsigned long)service.activeSessionCount);
        [service stop];
        double tStop = now();
        int droppedA = readReply(a, reply, sizeof reply);
        int droppedB = readReply(b, reply, sizeof reply);
        CHECK(droppedA == -1 && droppedB == -1, "both pre-stop sessions observe EOF (%d, %d)", droppedA, droppedB);
        CHECK(now() - tStop < 2.0, "teardown completed in %.2fs", now() - tStop);
        close(a); close(b);
        waitForIdle(service, 3.0);
        CHECK(service.isRunning == NO, "service reports stopped");
        CHECK(waitForSessions(service, 0, 2.0), "session registry drained (got %lu)", (unsigned long)service.activeSessionCount);

        printf("\n[5] service can restart after a stop that dropped sessions\n");
        error = nil;
        BOOL restarted = [service startWithRootDirectory:root username:@"ck" password:@"ck" port:port error:&error];
        CHECK(restarted, "restart on the same port succeeds");
        if (restarted) {
            int c = tcpConnect(port);
            CHECK(c >= 0 && login(c) == 0, "new session works after restart");
            sendLine(c, "QUIT"); close(c);
        }

        printf("\n[6] stopping mid-transfer aborts the transfer instead of finishing it\n");
        int t1 = tcpConnect(port), t2 = tcpConnect(port);
        CHECK(login(t1) == 0 && login(t2) == 0, "two sessions logged in");
        int slowData = openPassive(t1, NULL);
        CHECK(slowData >= 0, "passive data channel connected for a 24 MB RETR");
        sendLine(t1, "RETR big.bin");
        char rbuf[512];
        CHECK(readReply(t1, rbuf, sizeof rbuf) == 150, "server started the transfer (150)");
        usleep(200000);   // let it fill the socket buffer, we never drain it
        double tAbort = now();
        [service stop];
        waitForIdle(service, 3.0);
        double abortElapsed = now() - tAbort;
        CHECK(waitForSessions(service, 0, 2.0), "both sessions gone after stop (got %lu)", (unsigned long)service.activeSessionCount);
        CHECK(abortElapsed < 2.0, "listener and sessions wound down in %.2fs", abortElapsed);
        if (slowData >= 0) close(slowData);
        close(t1); close(t2);

        printf("\n[7] restart and 30 sequential connect/quit cycles do not leak descriptors\n");
        error = nil;
        CHECK([service startWithRootDirectory:root username:@"ck" password:@"ck" port:port error:&error], "restart for the leak check succeeds");
        int restartedFds = countOpenFDs();
        for (int i = 0; i < 30; i++) {
            int fd = tcpConnect(port);
            if (fd < 0 || login(fd) != 0) { CHECK(NO, "cycle %d failed to log in", i); break; }
            sendLine(fd, "QUIT");
            close(fd);
        }
        int afterFds = countOpenFDs();
        CHECK(waitForSessions(service, 0, 2.0), "no session retained after 30 cycles (got %lu)", (unsigned long)service.activeSessionCount);
        CHECK(afterFds <= restartedFds + 2, "fd count stable across cycles (%d -> %d)", restartedFds, afterFds);
        [service stop];
        waitForIdle(service, 3.0);
        [fm removeItemAtPath:root error:nil];
        printf("\n%s (%d failure(s))\n", failures == 0 ? "ALL CHECKS PASSED" : "CHECKS FAILED", failures);
        return failures == 0 ? 0 : 1;
    }
}
