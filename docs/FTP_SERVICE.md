# FTP Service

## Overview

ContainerKit includes a small built-in FTP service for moving files in and out of the same writable directory shown by `ContainerBrowser`.

The implementation is intentionally framework-local:

- No third-party FTP library.
- No `Network.framework` dependency.
- BSD sockets for listener, control, and passive data channels.
- `pthread` for the unique listener and detached client sessions.

## User Flow

```mermaid
sequenceDiagram
    participant User
    participant Browser as ContainerBrowser
    participant Panel as CKFTPServiceViewController
    participant Service as CKFTPService

    User->>Browser: Tap FTP
    alt Service is idle
        Browser->>Panel: Push/present full-screen panel
        User->>Panel: Edit username/password/port
        User->>Panel: Tap Start
        Panel->>Service: start(root, username, password, port)
        Service-->>Panel: Service ID + listener thread
    else Service is running
        Browser->>User: Confirm stop alert
        User->>Browser: Confirm
        Browser->>Service: stop()
    end
```

## Defaults

| Setting | Default |
| --- | --- |
| Username | `ck` |
| Password | `ck` |
| Port | `2121` |
| Root | The browser starting root: Documents or App Group container |

Port `2121` is used instead of port `21` because low-numbered ports are normally privileged.

## Desktop clients and write access

The service implements the write side of FTP — `STOR`, `APPE`, `DELE`, `RMD`, `MKD`,
`RNFR`/`RNTO` — and the container it serves is writable by the host app. What a client can do
is limited by the client, and the two operating-system built-ins stop at reading:

| Client | Browse | Download | Upload, rename, delete |
| --- | --- | --- | --- |
| macOS Finder, `⌘K` → `ftp://…` | yes | yes | no — FTP is mounted read-only by the OS |
| Windows Explorer, network location / mapped drive | yes | yes | no — FTP folders are read-only views |
| FileZilla, Cyberduck, Transmit, Forklift | yes | yes | yes |
| `ftp` command line | yes | yes | yes |

A user who reports "I can see and download but cannot write" from Finder or Explorer is
describing the client, not a missing server feature: no command is ever sent. Point them at a
real FTP client. Two related checks before blaming the server:

- The login succeeded, so credentials and the control channel are fine; a refused write shows
  up as `550` only when a client capable of writing is used.
- `MLSD` support matters for modern clients that prefer machine-readable listings; `LIST` and
  `NLST` are retained for the ones that do not.

## Internal Status Model

`CKFTPService` is a browser-internal singleton. It is not exported as caller-facing SDK API; host apps should use `ContainerBrowser` and let the browser own FTP lifecycle, status, and user prompts.

The snapshot contains:

- `state`: `idle`, `starting`, `running`, `stopping`, or `failed`.
- `isRunning`: whether the service is occupying the singleton listener slot.
- `serviceIdentifier`: UUID generated for the current listener.
- `listenerThreadIdentifier`: pthread thread identifier for the listener.
- `rootDirectory`, `username`, and `port` when running.

The browser UI uses root-aware status checks to decide whether the singleton belongs to the current browser root or another root.

When the service is running, the FTP panel shows active non-loopback IPv4 interface addresses in the status area above the running port, because the listener binds to all IPv4 interfaces instead of one selected network interface.
The panel action button changes from `Start` to `Stop` while running; tapping `Start` or `Stop` asks for confirmation before the listener is started or stopped.

The service is intentionally a singleton. Only one browser root can be served at a time. If a host app opens multiple `ContainerBrowser` instances, only the instance whose root matches the active FTP root shows service status or a green browser FTP button. Starting FTP from a different root while the singleton is busy asks whether to stop the active root and start the current root directly.

## Protocol Support

The service supports a practical FTP subset. Transfers are always byte-for-byte:

| Area | Commands |
| --- | --- |
| Login | `USER`, `PASS`, `QUIT`, `NOOP` |
| Capability | `SYST`, `FEAT`, `OPTS` |
| Mode | `TYPE I`, `TYPE A`, `TYPE A N`, `TYPE L 8`, `MODE S`, `STRU F` |
| Navigation | `PWD`, `XPWD`, `CWD`, `CDUP` |
| Passive data | `PASV`, `EPSV` |
| Listing | `LIST`, `NLST`, `MLSD` |
| File transfer | `RETR`, `STOR`, `APPE` |
| File operations | `DELE`, `MKD`, `RMD`, `RNFR`, `RNTO`, `SIZE`, `MDTM` |

`TYPE A` is accepted because clients such as FileZilla switch to ASCII before a text
upload and abort when the reply is not 2xx. It does not translate line endings - ASCII and
image transfers both move the original bytes, so an upload never rewrites the file.

`PASV` and `EPSV` share the same IPv4 passive listener setup. The difference is the control response: `PASV` returns a `227` reply with host and port, while `EPSV` returns a `229` reply with only the port.

`FEAT` advertises `EPSV PASV SIZE MDTM MLSD UTF8`, so clients pick the machine-readable
listing and the UTF-8 negotiation on their own.

### Machine-readable listings (`MLSD`)

`MLSD` answers with the RFC 3659 fact list instead of the `ls -l` style columns that `LIST`
prints. Every entry is one line of `fact=value;` pairs followed by a space and the name:

```
type=dir;modify=20261227051800;perm=cdeflmp; Development
type=file;size=5;modify=20261227051800;perm=adfrw; file-a.txt
```

| Fact | Applies to | Value |
| --- | --- | --- |
| `type` | both | `dir` or `file` |
| `size` | files only | byte count; directories omit it, because their size is meaningless to a client |
| `modify` | both | `yyyyMMddHHmmss` in UTC, always ASCII regardless of the current UTF-8 state |
| `perm` | both | `cdeflmp` for directories, `adfrw` for files |

`.` and `..` are not emitted: RFC 3659 leaves them to the client, and a listing that carries
them makes naive consumers try to open the parent directory.

Timestamps are formatted with an `en_US_POSIX` formatter, so the reply does not change with
the device locale. The panel's plain `LIST` remains the human view; `MLSD` is what a client
that needs to diff a directory (a sync tool, a GUI that sorts by date) should ask for.

### UTF-8 negotiation (`OPTS UTF8`)

`OPTS UTF8 ON` answers `200 UTF8 mode enabled.`, `OPTS UTF8 OFF` answers
`200 UTF8 mode disabled. Names stay UTF-8 on the wire.`, and a bare `OPTS UTF8` reports the
current state. An unknown option answers `501`, and a known option with a value that is
neither `ON` nor `OFF` answers `504`.

The switch is honest about what it can do: APFS stores names as UTF-8, and this service has no
way to transcode them into a legacy codepage, so `OFF` only stops claiming UTF-8 in `FEAT`
state reporting — names are always sent as UTF-8 bytes. Clients that issue `OPTS UTF8 ON`
(a very common pre-flight step) get the `200` they expect instead of a `502`.

ASCII transfer mode is rejected. Transfers always use binary bytes and do not perform newline conversion.

## Runtime Model

```mermaid
flowchart TD
    Start[Start Request] --> Validate[Validate writable root, credentials, port]
    Validate --> Bind[Create/bind/listen BSD socket]
    Bind --> Listener[Detached Listener pthread]
    Listener --> Accept[Accept control connection]
    Accept --> Client[Detached client pthread]
    Client --> Login[USER/PASS]
    Login --> Passive[PASV/EPSV opens data socket]
    Passive --> Transfer[LIST/RETR/STOR/APPE]
    Transfer --> Close[Close data socket]
    Listener --> Stop[Stop closes listener and shuts down attached sessions]
```

## Concurrency and Limits

Every accepted control connection gets its own `CKFTPClientSession` on a detached pthread, so several clients (or one client opening parallel connections) can work at once. All mutable state is per session — working directory, login state, pending rename source, and the passive data socket — and each `PASV`/`EPSV` binds an ephemeral port, so two sessions never fight over one data port.

| Limit | Value | Behaviour when hit |
| --- | --- | --- |
| Concurrent sessions | 5 | `421 Too many concurrent connections (max 5).` then the connection is closed |
| Waiting for the passive data connection | 5 s | `425 Data connection timed out.`; the control connection stays usable |
| Transfers per control connection | 1 | Commands sent during a transfer wait until it finishes |

Transfers run on the session thread, so a stalled download pins that session but never the listener or another session. Clients that want parallel transfers should open a second control connection, which the admission limit allows up to 5 in total.

`ActiveSessionCount` is observable through `CKFTPService.activeSessionCount` and `statusSnapshot[@"activeSessionCount"]`; the FTP panel renders it as `Clients:`.

## Root Safety

All FTP paths are normalized against a virtual `/` and mapped under the browser root. `.` and `..` components are collapsed, and resolved filesystem paths must remain inside the root. Upload targets also require a writable parent inside the root.

## Limitations

- Active FTP (`PORT`/`EPRT`) is not implemented.
- TLS/FTPS is not implemented.
- The service is intended for debug/development file movement inside an app sandbox or App Group container.
- If a client completes the TCP handshake and receives nothing at all — usually logged as
  `Connection established, waiting for welcome message` followed by
  `Connection closed by server` — work outwards in this order:
  1. `[CKFTP] session open …` missing from the host app's log: the connection never reached
     the service. The port is held by a listener that no longer drains its accept queue (an
     earlier run of the app that iOS parked in the background), or a host gate dropped the
     flow. `startWithRootDirectory:…` probes the loopback address before binding and fails
     with `… already accepts connections …` for the first case.
  2. `session open` immediately followed by `session closed` in the same millisecond with a
     non-zero errno: the flow was torn down outside the service. On a Mac running the demo
     in the Simulator this is the Application Firewall asking whether `CKTestApp.app` may
     accept incoming connections, or macOS 15 Local Network privacy. Both exempt loopback,
     so `127.0.0.1` works while the LAN address does not.
- On real devices, the host app owns any required local-network privacy usage strings in its Info.plist.
- If a client logs in and disconnects on its own right after the first listing, and every
  later attempt completes the TCP handshake but receives nothing, the service was never
  reached: iOS local-network privacy dropped the traffic. Check **Settings → Privacy &
  Security → Local Network**, allow the app, and make sure the host declares
  `NSLocalNetworkUsageDescription`. Reinstalling or changing the bundle id resets that grant.
  The log line `220 Welcome, ContainerKit FTP ready (…)` missing on the client side is the cue.
- Stopping the service closes the listener and shuts down every attached session; a client that logged in before the stop cannot keep reading or writing the container. Sessions parked in a passive-data wait are torn down as soon as that wait ends (at most 5 s later).

## Verifying the limits

`scripts/ftp-concurrency-check/run.sh` compiles the service for macOS, starts it on `127.0.0.1:2323` against a temporary root, and drives raw FTP over real sockets. It checks that two sessions can list at the same time on separate passive ports, that the sixth connection is refused with `421`, that a `PASV`-without-connect sequence fails with `425` after about five seconds, that `stop` drops logged-in sessions and aborts an in-flight transfer, and that thirty connect/quit cycles do not leak descriptors. It also covers the newer
protocol surface: `FEAT` lists `MLSD` and `UTF8`, `OPTS UTF8 ON`/`OFF` and the bare form all
answer `200`, an unknown option answers `501`, a bad value answers `504`, and `MLSD` returns
`type=dir;`/`type=file;` lines with a 14-digit `modify` stamp, a `perm` fact, no `.`/`..`
entries, and a final `226`.

Simulator XCTest cannot cover these paths, so this script is the practical way to re-check them after touching the socket code.
