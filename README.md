<p align="center">
  <img src="docs/images/icon.png" width="128" alt="ContainerKit icon">
</p>

# ContainerKit

[![CI](https://github.com/THE13Hill/ContainerKit/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/THE13Hill/ContainerKit/actions/workflows/ci.yml)
[![license](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![platform](https://img.shields.io/badge/platform-iOS_13%2B-lightgrey.svg)](#requirements)
[![SPM](https://img.shields.io/badge/SPM-compatible-brightgreen.svg)](#install)

**An embeddable, zero-dependency FTP server for an iOS app's App Group container.**
Apple gives you no way to look inside one, so Finder mounts it instead.

Drop it into an app you already ship, point it at the app's `Documents` directory or an
App Group container, and browse, preview, rename and delete those files from Finder (`⌘K`),
Windows Explorer, FileZilla or Transmit. No Xcode container download, no cable, no extra
app installed on the device.

None of the parts are new — FTP is decades old, in-app file browsers are everywhere. That is
the point: the pieces are deliberately ordinary because the gap they fill is real and
narrow, and every other route (Xcode → *Download Container*, the Files app, printed paths)
misses an App Group container completely.

- **Embeddable** — one view controller plus one service, linked into the host app. No helper
  app, no daemon, nothing to launch beside it.
- **Zero-dependency** — BSD sockets and `pthread` only: no `Network.framework`, no library
  for the host to resolve, no build setting to add.
- **Any app** — the root is a parameter, not a build: the app's own `Documents` directory, or
  any App Group container the app already belongs to.

The name is deliberate: an App Group is only one of the containers worth opening,
so `ContainerBrowser` takes either root (`isAppSpace` for the host app's own
sandbox, an `appGroupIdentifier` for a group) and the FTP service serves whichever
one you are looking at.

![The browser, the FTP panel, a FileZilla upload, previews for text and images, and the folder re-read on return](docs/images/demo.gif)

*A four-minute run sped up 10×: browse `Documents`, start the FTP service, mount it in
FileZilla on the Mac, drop files in, come back and find them already listed, then preview a
text file with highlighting and page through a folder of images.*

## The gap this fills

Apple gives you no direct way to browse an App Group container on a device:

| Option | Where it falls short |
|---|---|
| Xcode → Devices → **Download Container** | Whole `.xcappdata` bundle, hundreds of MB, and the App Group container is not in it |
| Files app | Documents only, and only when the app opts into file sharing; App Groups are unreachable |
| Console / printed paths | Read only, nothing to copy in or out |

The App Group container is exactly where shared state lives for extensions,
widgets, and watch apps — which makes it the place you most need to inspect when
something breaks.

This kit ships two ways to get at it:

1. **`ContainerBrowser`** — a built-in view controller: file list, previews
   (text and images), share, delete, rename, new folder.
2. **A built-in FTP service** — start it in the browser and mount the same
   directory from Finder (`⌘K`), Windows Explorer, FileZilla, Transmit, or
   Cyberduck. That is the part that makes it usable on a device you are holding
   in your hand rather than next to your laptop.

## Features

- Browse a host app's `Documents` directory or any App Group container
- Text viewer for `txt`, `log`, `xml`, `plist`, `json` — keyword **highlight**, and
  a keyword-only **filter** that keeps just the matching lines (computed off the
  main thread, so a 50 MB log stays responsive). This is the fastest way to find
  the one failing request or the one wrong value in a config
- Image viewer for `png`, `jpg`, `jpeg`, `bmp`, `tif`, `tiff`, `webp`, `gif` —
  full screen, horizontal paging with a page control, so a folder of screenshots
  or rendered fixtures is one swipe apart
- File sizes and dates, share, delete, rename, create folder
- Embedded FTP server so the visible root can be mounted as a filesystem
- No third-party dependencies: BSD sockets and `pthread` only, no `Network.framework`
- 29 FTP commands including `PASV` and `EPSV` passive data channels

## Requirements

- iOS 13.0+
- An App Group already configured for the host app (the framework does not create
  or grant one)
- Local Network permission when the host is subject to the prompt on iOS 14+:
  declare `NSLocalNetworkUsageDescription` in the host app's Info.plist, and allow
  the prompt the first time the phone is reached from another device. Denying it
  leaves the TCP handshake completing and the connection closing without a byte,
  which clients report as `Connection closed by server`. The demo app ships the key;
  the grant is stored per bundle identifier, so changing the bundle id asks again.

### Running the demo in the Simulator on a Mac

The phone side is only half of it; the Mac has two gates of its own, and both fail the
same way — `Connection established, waiting for welcome message` then an immediate
`Connection closed by server` with zero bytes received:

- **Application Firewall.** The first time the demo's executable listens, macOS asks
  *"Do you want the application CKTestApp.app to accept incoming network connections?"*
  Until that dialog is answered, incoming connections to the Mac's LAN address are
  dropped. Simulator binaries are ad-hoc signed, so a rebuild can bring the question back.
  `socketfilterfw --getglobalstate` may still report the firewall as disabled while this
  prompt is pending, so trust the dialog rather than the setting.

  The dialog names `CKTestApp.app`, not `Simulator`, because the Simulator is not a virtual
  machine: each app it hosts is a separate native process under
  `~/Library/Developer/CoreSimulator/Devices/<UDID>/data/Containers/Bundle/Application/…`,
  calling the host's socket APIs directly. The firewall keys its decision on one executable
  and its signature, so there is no "the Simulator as a whole" to grant. Signing the demo
  with a real development identity keeps the entry stable across rebuilds; an ad-hoc
  signature changes on every build and re-asks.
- **Local Network privacy (macOS 15+).** macOS gates traffic to and from non-loopback local
  addresses per application. Grant it under System Settings → Privacy & Security →
  Local Network.

Both gates exempt `127.0.0.1`, which is why a loopback test passes while the same build is
unreachable at `192.168.x.x`. Test the address you intend to hand out.

## Install

### Swift Package Manager

```swift
dependencies: [
    .package(url: "https://github.com/THE13Hill/ContainerKit.git", from: "0.9.0")
]
```

`from: "0.9.0"` resolves against the release tags. Keep `from:` rather than `branch: "main"`,
since a branch dependency always takes the newest commit and is not reproducible.

Then add the `ContainerKit` product to your target. The package publishes one product made of
two targets — `ContainerKit` (Objective-C) and `ContainerKitUI` (Swift) — because SwiftPM does
not allow a single target to mix the two languages. You still `import ContainerKit`; the split
is invisible to the caller.

`CKAssets.xcassets` ships as `ContainerKit_ContainerKit.bundle` under SwiftPM, so an embedded
binary must copy that bundle into the app. `CKContainerKitBundle()` finds it either way, so
code that loads images through the framework keeps working in both layouts.

### Xcode project

1. Add `ContainerKit.xcodeproj` to your workspace, or drag it into your
   app project.
2. In the app target: **General → Frameworks, Libraries, and Embedded Content**
   → **+** → add **ContainerKit.framework**, set to **Embed & Sign**.

Both routes compile the same sources under `Sources/`; the Xcode project is kept because it
carries the demo app and the XCTest targets.

## Versions

The framework's version has exactly one home: `MARKETING_VERSION` of the `ContainerKit`
target, which lands in `ContainerKit.framework/Info.plist` and is what `CKInfo` reads at
runtime. `CKTestApp` is a separate product and carries its own `1.0.0`.

Under SwiftPM the kit is linked statically: no framework bundle exists, and the resource bundle
SwiftPM generates carries no version keys, so there is nothing to read at runtime. That one
layout is covered by `CKStaticLinkVersion` in `CKInfo.m` — a constant that is reported **only**
when there is no framework bundle, and that has to be kept in step with `MARKETING_VERSION`.
A framework build never reaches it.

## Usage

Swift:

```swift
import ContainerKit

let browser = ContainerBrowser()
browser.isAppSpace = false
browser.appGroupIdentifier = "group.com.your.app"
present(browser, animated: true)
```

Objective-C:

```objc
@import ContainerKit;

ContainerBrowser *browser = [[ContainerBrowser alloc] init];
browser.isAppSpace = NO;
browser.appGroupIdentifier = @"group.com.your.app";
[self presentViewController:browser animated:YES completion:nil];
```

### Public API

| Member | Meaning |
|---|---|
| `isAppSpace` | `YES` shows the app's Documents directory; `NO` uses the App Group container |
| `appGroupIdentifier` | Required when `isAppSpace == NO` |
| `selecteIndex:` | Selects a visible row programmatically |
| `CKInfo` | `version` / `build` / `versionText` from the framework's Info.plist |

## Mounting it from the desktop

1. Present the browser, tap the **FTP** button, then **Start**.
2. Note the address shown in the panel.
3. On macOS: Finder → `⌘K` → `ftp://<device-ip>:2121`.
   On Windows: paste the same URL into File Explorer's address bar.
4. Log in with the credentials shown in the panel.

| Setting | Default |
|---|---|
| Port | `2121` (not `21`, which is privileged) |
| Username / password | `ck` / `ck` |
| Root | Whatever root the browser is showing — Documents or the App Group container |

The FTP service is owned by the browser: host apps never call its API directly.
Leaving the browser stops the service.

### Finder and Explorer mount FTP read-only

macOS Finder (`⌘K` → `ftp://…`) and Windows Explorer (Add a network location, or Map network
drive) both mount FTP as a **read-only** view. They list the tree and copy files down
correctly, and that is the whole of it: upload, rename, delete, and new folder are unavailable
— the menu item is greyed out, or the copy fails at the client before any command reaches the
service. Nothing in the app can lift this, because the restriction is in the client, not the
server: `STOR`, `APPE`, `DELE`, `RMD`, `MKD`, and `RNFR`/`RNTO` are implemented and enabled by
default.

| Client | Browse | Download | Upload, rename, delete |
|---|---|---|---|
| Finder `⌘K` (`ftp://`) | yes | yes | **no** — read-only mount |
| Windows Explorer network location | yes | yes | **no** — read-only view |
| FileZilla, Cyberduck, Transmit, Forklift | yes | yes | yes |
| `ftp` command line | yes | yes | yes |

When a write has to land in the container, use one of the clients in the lower rows, or drag
the file in through the browser's own UI on the device.

## Security warning

The FTP service is a **debugging tool**, not a product feature:

- Traffic is plain FTP. Credentials and file contents travel unencrypted.
- The listener binds **all interfaces**, and the default credentials are public.
- Write operations (`STOR`, `APPE`, `DELE`, `RMD`, `RNFR`/`RNTO`) are enabled.

Anyone on the same network can read and modify the exposed container once the
service is started. Ship it only in debug/internal builds, stop it when you are
done, and change the credentials if the network is not trusted. Read-only mode
and per-launch generated credentials are the obvious next steps — see
[`docs/FTP_SERVICE.md`](docs/FTP_SERVICE.md) for the current design.

## Building

Open `ContainerKit.xcodeproj`, select the **ContainerKit**
scheme, build. The output is `ContainerKit.framework`.

## Testing

The tests live in `ContainerKitTests` and run inside the **CKTestApp**
host application, because a framework is not executable. Select the
`ContainerKitTests` scheme, pick an iOS Simulator destination, and press
⌘U. From the command line:

```sh
xcodebuild -project ContainerKit.xcodeproj \
  -scheme ContainerKitTests \
  -destination 'platform=iOS Simulator,name=iPhone 15' \
  test
```

Use a simulator name and runtime that exist on your machine.

## Documentation

- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — module layout and ownership
- [`docs/WORKFLOW.md`](docs/WORKFLOW.md) — root resolution, navigation, and lifecycle
- [`docs/FEATURES.md`](docs/FEATURES.md) — feature-level behaviour
- [`docs/FTP_SERVICE.md`](docs/FTP_SERVICE.md) — the embedded server's design
- [`docs/LAYOUT_NOTES.md`](docs/LAYOUT_NOTES.md) — why some views use struts and springs
- [`docs/SPM_AND_MLSD.md`](docs/SPM_AND_MLSD.md) — step-by-step record of the SwiftPM package and the `MLSD`/`OPTS` work

## Contributing

See [`CONTRIBUTING.md`](CONTRIBUTING.md) for the build and test commands a pull
request is expected to pass, [`SECURITY.md`](SECURITY.md) for how to report a
problem privately, and [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md) for the
behaviour expected in issues and reviews.

## License

MIT — see [`LICENSE`](LICENSE).

The icon is an original design by the maintainer: a vessel with a siphon straddling its
rim, which is what the kit does to a container — draws its contents out to somewhere you
can look at them. It was drawn for this project, is released under the same MIT terms as
the code, and no third-party artwork is bundled.
