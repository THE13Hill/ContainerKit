# FTP Service

## Overview

AppGroupBrowserKit includes a small built-in FTP service for moving files in and out of the same writable directory shown by `AppGroupBrowser`.

The implementation is intentionally framework-local:

- No third-party FTP library.
- No `Network.framework` dependency.
- BSD sockets for listener, control, and passive data channels.
- `pthread` for the unique listener and detached client sessions.

## User Flow

```mermaid
sequenceDiagram
    participant User
    participant Browser as AppGroupBrowser
    participant Panel as AGBFTPServiceViewController
    participant Service as AGBFTPService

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
| Username | `agb` |
| Password | `agb` |
| Port | `2121` |
| Root | The browser starting root: Documents or App Group container |

Port `2121` is used instead of port `21` because low-numbered ports are normally privileged.

## Internal Status Model

`AGBFTPService` is a browser-internal singleton. It is not exported as caller-facing SDK API; host apps should use `AppGroupBrowser` and let the browser own FTP lifecycle, status, and user prompts.

The snapshot contains:

- `state`: `idle`, `starting`, `running`, `stopping`, or `failed`.
- `isRunning`: whether the service is occupying the singleton listener slot.
- `serviceIdentifier`: UUID generated for the current listener.
- `listenerThreadIdentifier`: pthread thread identifier for the listener.
- `rootDirectory`, `username`, and `port` when running.

The browser UI uses root-aware status checks to decide whether the singleton belongs to the current browser root or another root.

When the service is running, the FTP panel shows active non-loopback IPv4 interface addresses in the status area above the running port, because the listener binds to all IPv4 interfaces instead of one selected network interface.
The panel action button changes from `Start` to `Stop` while running; tapping `Start` or `Stop` asks for confirmation before the listener is started or stopped.

The service is intentionally a singleton. Only one browser root can be served at a time. If a host app opens multiple `AppGroupBrowser` instances, only the instance whose root matches the active FTP root shows service status or a green browser FTP button. Starting FTP from a different root while the singleton is busy asks whether to stop the active root and start the current root directly.

## Protocol Support

The service supports a practical binary FTP subset:

| Area | Commands |
| --- | --- |
| Login | `USER`, `PASS`, `QUIT`, `NOOP` |
| Capability | `SYST`, `FEAT`, `OPTS` |
| Mode | `TYPE I`, `TYPE L 8`, `MODE S`, `STRU F` |
| Navigation | `PWD`, `XPWD`, `CWD`, `CDUP` |
| Passive data | `PASV`, `EPSV` |
| Listing | `LIST`, `NLST` |
| File transfer | `RETR`, `STOR`, `APPE` |
| File operations | `DELE`, `MKD`, `RMD`, `RNFR`, `RNTO`, `SIZE`, `MDTM` |

`PASV` and `EPSV` share the same IPv4 passive listener setup. The difference is the control response: `PASV` returns a `227` reply with host and port, while `EPSV` returns a `229` reply with only the port.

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
    Listener --> Stop[Stop closes listener socket]
```

## Root Safety

All FTP paths are normalized against a virtual `/` and mapped under the browser root. `.` and `..` components are collapsed, and resolved filesystem paths must remain inside the root. Upload targets also require a writable parent inside the root.

## Limitations

- Active FTP (`PORT`/`EPRT`) is not implemented.
- TLS/FTPS is not implemented.
- The service is intended for debug/development file movement inside an app sandbox or App Group container.
- On real devices, the host app owns any required local-network privacy usage strings in its Info.plist.
- Stopping the listener prevents new connections; already accepted short-lived sessions finish or fail naturally.
