# Architecture

## Targets

```mermaid
flowchart TB
    Project[AppGroupBrowserKit.xcodeproj]
    Project --> Framework[AppGroupBrowserKit.framework]
    Project --> Tests[AppGroupBrowserKitTests.xctest]
    Project --> TestApp[AGBTestApp.app]
    Tests -->|hosted by| TestApp
    TestApp -->|embeds| Framework
```

## Framework Modules

| Module | Language | Responsibility |
| --- | --- | --- |
| `AppGroupBrowser` | Objective-C | Main themed file browser view controller and user actions. |
| `AGBBrowserFileCell` | Objective-C | File/folder row rendering, type icons, selection state. |
| `AGBSimpleReadingVC` | Swift | Text preview and search UI. |
| `AGBSimpleImageVC` | Swift | Image preview UI. |
| `AGBKImageUtil` / `UIImage+AGBK` | ObjC / Swift | Tiny pixel image helpers used for button states and styling. |
| `AGBKUtilities` | Objective-C | Legacy class loading helper. |
| `AGBFTPService` | Objective-C + C sockets | Browser-internal singleton binary FTP listener and status surface. |
| `AGBFTPServiceViewController` | Objective-C | Themed full-screen FTP configuration panel. |
| `AGBInfo` | Objective-C | Public framework version/build API backed by the generated Info.plist. |

## Browser Composition

```mermaid
flowchart TD
    Browser[AppGroupBrowser]
    Browser --> TopBar[Orange Top Bar]
    TopBar --> Close[Close]
    TopBar --> RootName[Root Name Field]
    TopBar --> Refresh[Refresh]
    TopBar --> FTPButton[FTP]
    TopBar --> Actions[Invert / Share / Preview / Delete / DelFdr]
    Browser --> Table[UITableView]
    Table --> Header[Current Directory Header]
    Table --> Cells[AGBBrowserFileCell]
```

## FTP Runtime

The FTP service is a process-local singleton. It exposes a stable status API so host code can discover whether the listener already exists after the framework is re-entered from the main thread.

```mermaid
flowchart LR
    UI[FTP Panel] -->|startWithRootDirectory| Service[AGBFTPService Singleton]
    Service -->|pthread_create| Listener[Unique Listener Thread]
    Listener -->|accept| Control[Control Connection]
    Control -->|PASV/EPSV| Data[Passive Data Socket]
    Control -->|pthread_create per client| Client[Short-lived Client Thread]
    Client -->|LIST/RETR/STOR/etc.| Root[(Browser Root)]
```

## Threading Model

- One listener thread is active at most once.
- The listener has a generated `serviceIdentifier` and a `listenerThreadIdentifier`.
- Accepted FTP sessions run on detached short-lived pthreads.
- At most five sessions are admitted at a time; the service keeps them in a registry so `statusSnapshot` and `activeSessionCount` can report them.
- Stopping the service closes the listener socket and shuts down every registered session, including its control, passive, and active data descriptors. An in-flight transfer fails instead of running to completion.

## Memory Model

The framework target compiles with ARC, so ordinary objects need no manual retain/release. Two places still cross the ARC boundary deliberately:

- A listener/session handed to a detached pthread leaves ARC ownership through `__bridge_retained` and the thread entry takes it back with `__bridge_transfer`; the failure path releases it with `CFRelease`.
- File descriptors are plain `int`s, so each session closes its own descriptors in `-run` (before it deregisters) and again defensively in `-dealloc`.
