# Architecture

## Targets

```mermaid
flowchart TB
    Project[ContainerKit.xcodeproj]
    Project --> Framework[ContainerKit.framework]
    Project --> Tests[ContainerKitTests.xctest]
    Project --> TestApp[CKTestApp.app]
    Tests -->|hosted by| TestApp
    TestApp -->|embeds| Framework

    Package[Package.swift]
    Package --> ObjCTarget["ContainerKit target<br/>(Objective-C)"]
    Package --> SwiftTarget["ContainerKitUI target<br/>(Swift)"]
    Product["ContainerKit product<br/>(library)"] --> ObjCTarget
    Product --> SwiftTarget
```

## Source Layout

The same files feed both the Xcode project and the SwiftPM package, so the on-disk layout has
to satisfy both tools:

```
Sources/
├── ContainerKit/            # Objective-C target
│   ├── include/             # public headers (publicHeadersPath)
│   │   ├── ContainerKit.h   # umbrella header
│   │   └── CK*.h
│   ├── *.m
│   └── Resources/CKAssets.xcassets
└── ContainerKitUI/          # Swift target
    ├── CKContainerKitUI.swift   # link anchor
    ├── CKSimpleReadingVC.swift
    ├── CKSimpleImageVC.swift
    └── UIImage+CK.swift
```

Three constraints shaped it:

- **One language per target.** SwiftPM refuses a target that mixes `.m` and `.swift`, so the
  three Swift files live in their own target. The Xcode framework target stays mixed, which is
  why `CKUtilities.h` exposes `CKContainerKitUILink()` as an ordinary C symbol: the
  Objective-C code references it, and the reference is what keeps the Swift target linked.
- **Headers in `include/`.** With `publicHeadersPath: "."` the resources directory sits next
  to the umbrella header, and SwiftPM rejects that layout
  (`umbrella header found at … but directories exist next to it`). So headers moved into
  `include/`, and the Xcode target gained a matching `HEADER_SEARCH_PATHS` entry.
- **Resources in their own bundle.** `actool` in an Xcode framework compiles the catalog into
  the `.framework`; SwiftPM copies it to `ContainerKit_ContainerKit.bundle` instead.
  `CKContainerKitBundle()` probes the class bundle, then the main bundle, then falls back to
  the class bundle.

## Framework Modules

| Module | Language | Responsibility |
| --- | --- | --- |
| `ContainerBrowser` | Objective-C | Main themed file browser view controller and user actions. |
| `CKBrowserFileCell` | Objective-C | File/folder row rendering, type icons, selection state. |
| `CKSimpleReadingVC` | Swift | Text preview and search UI. |
| `CKSimpleImageVC` | Swift | Image preview UI. |
| `CKImageUtil` / `UIImage+CK` | ObjC / Swift | Tiny pixel image helpers used for button states and styling. |
| `CKUtilities` | Objective-C | Legacy class loading helper. |
| `CKFTPService` | Objective-C + C sockets | Browser-internal singleton binary FTP listener and status surface. |
| `CKFTPServiceViewController` | Objective-C | Themed full-screen FTP configuration panel. |
| `CKInfo` | Objective-C | Public framework version/build API backed by the generated Info.plist. |

## Browser Composition

```mermaid
flowchart TD
    Browser[ContainerBrowser]
    Browser --> TopBar[Orange Top Bar]
    TopBar --> Close[Close]
    TopBar --> RootName[Root Name Field]
    TopBar --> Refresh[Refresh]
    TopBar --> FTPButton[FTP]
    TopBar --> Actions[Invert / Share / Preview / Delete / DelFdr]
    Browser --> Table[UITableView]
    Table --> Header[Current Directory Header]
    Table --> Cells[CKBrowserFileCell]
```

## FTP Runtime

The FTP service is a process-local singleton. It exposes a stable status API so host code can discover whether the listener already exists after the framework is re-entered from the main thread.

```mermaid
flowchart LR
    UI[FTP Panel] -->|startWithRootDirectory| Service[CKFTPService Singleton]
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
