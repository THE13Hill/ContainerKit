# AppGroupBrowserKit

Look inside an iOS app's **App Group container** — or its Documents directory —
from a desktop file manager. No Xcode, no cable, no additional app to install on
the Mac or PC.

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

1. **`AppGroupBrowser`** — a built-in view controller: file list, previews
   (text and images), share, delete, rename, new folder.
2. **A built-in FTP service** — start it in the browser and mount the same
   directory from Finder (`⌘K`), Windows Explorer, FileZilla, Transmit, or
   Cyberduck. That is the part that makes it usable on a device you are holding
   in your hand rather than next to your laptop.

## Features

- Browse either the app's Documents directory or an App Group container
- Text preview with in-page search, image preview, file sizes and dates
- Share, delete, rename, create folder
- Embedded FTP server so the visible root can be mounted as a filesystem
- No third-party dependencies: BSD sockets and `pthread` only, no `Network.framework`
- 29 FTP commands including `PASV` and `EPSV` passive data channels

## Requirements

- iOS 13.0+
- An App Group already configured for the host app (the framework does not create
  or grant one)
- Local Network permission when the host is subject to the prompt on iOS 14+

## Install

1. Add `AppGroupBrowserKit.xcodeproj` to your workspace, or drag it into your
   app project.
2. In the app target: **General → Frameworks, Libraries, and Embedded Content**
   → **+** → add **AppGroupBrowserKit.framework**, set to **Embed & Sign**.

## Usage

Swift:

```swift
import AppGroupBrowserKit

let browser = AppGroupBrowser()
browser.isAppSpace = false
browser.appGroupIdentifier = "group.com.your.app"
present(browser, animated: true)
```

Objective-C:

```objc
@import AppGroupBrowserKit;

AppGroupBrowser *browser = [[AppGroupBrowser alloc] init];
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
| `AGBSDKInfo` | `version` / `build` / `versionText` from the framework bundle |

## Mounting it from the desktop

1. Present the browser, tap the **FTP** button, then **Start**.
2. Note the address shown in the panel.
3. On macOS: Finder → `⌘K` → `ftp://<device-ip>:2121`.
   On Windows: paste the same URL into File Explorer's address bar.
4. Log in with the credentials shown in the panel.

| Setting | Default |
|---|---|
| Port | `2121` (not `21`, which is privileged) |
| Username / password | `agb` / `agb` |
| Root | Whatever root the browser is showing — Documents or the App Group container |

The FTP service is owned by the browser: host apps never call its API directly.
Leaving the browser stops the service.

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

Open `AppGroupBrowserKit.xcodeproj`, select the **AppGroupBrowserKit**
scheme, build. The output is `AppGroupBrowserKit.framework`.

## Testing

The tests live in `AppGroupBrowserKitTests` and run inside the **AGBTestApp**
host application, because a framework is not executable. Select the
`AppGroupBrowserKitTests` scheme, pick an iOS Simulator destination, and press
⌘U. From the command line:

```sh
xcodebuild -project AppGroupBrowserKit.xcodeproj \
  -scheme AppGroupBrowserKitTests \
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

## Contributing

See [`CONTRIBUTING.md`](CONTRIBUTING.md) for the build and test commands a pull
request is expected to pass, [`SECURITY.md`](SECURITY.md) for how to report a
problem privately, and [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md) for the
behaviour expected in issues and reviews.

## License

MIT — see [`LICENSE`](LICENSE).
