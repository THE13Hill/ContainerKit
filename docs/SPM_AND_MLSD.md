# SwiftPM Packaging and the MLSD / OPTS Round

This is the record of one work session: adding `MLSD` + `OPTS UTF8` to the FTP service and
turning the framework into a SwiftPM package, in the order it actually happened, including the
wrong turns. Every command below was run on macOS 15.3.1 with Xcode 16.2 (Swift 6.0.3) against
`/Users/raintan/LocalDocuments/ContainerKit`.

## Part 1 — `MLSD` and `OPTS UTF8`

### 1.1 Constants first

The FTP literal conventions for this repo say every reply code and command verb lives at the
top of `CKFTPService.m`. So the new surface was added there before any handler:

```objc
#define CODE_OPTION_UNSUPPORTED     501 // OPTS named an option this server does not know
#define CMD_MLSD                    @"MLSD"
#define PARAM_UTF8                  @"UTF8"
#define PARAM_ON                    @"ON"
#define PARAM_OFF                   @"OFF"
#define FACT_DIRECTORY_TYPE         @"type=dir;"
#define FACT_FILE_TYPE              @"type=file;"
```

`501` exists because RFC 2389 distinguishes "I do not know that option" (`501`) from "that
option exists but the value is wrong" (`504`). The old code answered `504` to both.

### 1.2 Session state

`CKFTPClientSession` gained `utf8Enabled` (default `YES`). It changes nothing on the wire:
APFS names are always UTF-8, so `OPTS UTF8 OFF` only stops the server from advertising the
feature and reports the new state. Faking a legacy codepage would be worse than useless.

### 1.3 Handlers

`FEAT` now advertises `EPSV PASV SIZE MDTM MLSD UTF8`. Dispatch sends `CMD_MLSD` to
`_handleMLSD:` and `CMD_OPTS` to `_handleOPTS:`, replacing the stub that answered every `OPTS`
with `200`.

`_handleMLSD:` strips `LIST`-style options (`-a` and friends) with the existing helper,
resolves the path against the virtual root, opens the data socket through
`_acceptDataSocketAfterPreliminaryReply:`, and finishes with `226` or `426`.

`_mlsxLineForPath:displayName:` builds one line:

```
type=dir;modify=20261227051800;perm=cdeflmp; Development
type=file;size=5;modify=20261227051800;perm=adfrw; file-a.txt
```

Directories omit `size`; `modify` uses an `en_US_POSIX` UTC formatter so the value does not
follow the device locale; `.` and `..` are deliberately not emitted.

### 1.4 The client harness had a real bug

Adding assertions exposed a defect in `scripts/ftp-concurrency-check/main.m`, not in the
service. Its `readReply` treated "first line whose 4th character is not `-`" as the end of a
reply, so a multilayer `FEAT` answer (`211-Features:`, ` MLSD`, ` UTF8`, `211 End`) returned
after ` MLS`, and every later assertion read the previous reply. The fixed rule is the RFC one:
only a line that repeats the opening code followed by a space terminates the reply.

```c
BOOL hasCode = isdigit(line[0]) && isdigit(line[1]) && isdigit(line[2]);
if (hasCode && (n == 3 || line[3] == ' ')) return code;
```

`listing()` was generalised into `commandListing(fd, command, out, cap)` so `MLSD` could reuse
the `PASV → command → drain → 226` sequence.

### 1.5 Verified

```console
$ ./scripts/ftp-concurrency-check/run.sh
...
ALL CHECKS PASSED (0 failure(s))
```

60 checks, including the 21 new ones for `FEAT`, `OPTS`, and `MLSD`.

## Part 2 — SwiftPM

### 2.1 Two targets, because one cannot hold both languages

SwiftPM rejects a target that mixes Objective-C and Swift. The framework therefore became:

| Target | Contents |
| --- | --- |
| `ContainerKit` | every `.h`/`.m`, plus `Resources/CKAssets.xcassets` |
| `ContainerKitUI` | `CKSimpleReadingVC.swift`, `CKSimpleImageVC.swift`, `UIImage+CK.swift`, `CKContainerKitUI.swift` |

One product ships both:

```swift
.library(name: "ContainerKit", targets: ["ContainerKit", "ContainerKitUI"])
```

so callers still write `import ContainerKit`.

### 2.2 Moving the files

```console
$ mkdir -p Sources/ContainerKit Sources/ContainerKitUI
$ git mv ContainerKit/ContainerKit/*.h ContainerKit/ContainerKit/*.m Sources/ContainerKit/
$ git mv ContainerKit/ContainerKit/*.swift Sources/ContainerKitUI/
$ git mv ContainerKit/Resources Sources/ContainerKit/Resources
```

`git mv` keeps the rename history, which matters for a repository that will be read.

### 2.3 `Package.swift`, and an argument-order trap

First attempt:

```swift
.target(name: "ContainerKit",
        path: "Sources/ContainerKit",
        publicHeadersPath: ".",
        resources: [.process("Resources")])
```

```console
error: incorrect argument labels in call
  (have 'name:path:publicHeadersPath:resources:',
   expected 'name:dependencies:path:exclude:sources:publicHeadersPath:')
error: type 'Array<String>.ArrayLiteralElement' (aka 'String') has no member 'process'
```

Swift requires the labels in declaration order, and `resources` is declared *before*
`publicHeadersPath`. The misleading second error (an array of `String` with no `.process`) is
just fallout from the first. Correct order:

```swift
.target(name: "ContainerKit",
        path: "Sources/ContainerKit",
        resources: [.process("Resources")],
        publicHeadersPath: "include")
```

### 2.4 Headers had to move into `include/`

With `publicHeadersPath: "."`:

```console
xcodebuild: error: Could not resolve package dependencies:
  target 'ContainerKit' has invalid header layout:
  umbrella header found at '.../Sources/ContainerKit/ContainerKit.h',
  but directories exist next to it: '.../Sources/ContainerKit/Resources';
  consider removing them
```

SwiftPM requires the public headers directory to contain nothing but headers. The fix, and the
conventional layout anyway:

```
Sources/ContainerKit/include/   ← all public headers, umbrella first
Sources/ContainerKit/*.m
Sources/ContainerKit/Resources/CKAssets.xcassets
```

### 2.5 The Xcode project had to follow

Moving files on disk without touching `ContainerKit.xcodeproj/project.pbxproj` breaks every
scheme. The edits:

- top group `ContainerKit` → `Sources` (`path = Sources`);
- the ObjC group keeps `path = ContainerKit`, loses its `.swift` children;
- a new `include` group (`path = include`) holds the eight headers, and a new
  `ContainerKitUI` group (`path = ContainerKitUI`) holds the four Swift files;
- the `Resources` group's path became `ContainerKit/Resources`;
- a `PBXFileReference` + `PBXBuildFile` for `CKContainerKitUI.swift`, added to the framework's
  `PBXSourcesBuildPhase`;
- the framework target gained `HEADER_SEARCH_PATHS = ("$(inherited)",
  "$(SRCROOT)/Sources/ContainerKit/include", …)` in both configurations, because `CKInfo.m`
  now finds `CKInfo.h` through a search path instead of the old same-directory lookup.

One detour worth recording: setting *both* the group `path = include` and each file reference
`path = include/CKInfo.h` resolves to `include/include/CKInfo.h`. File references are relative
to their parent group, so only the group carries the directory.

### 2.6 Three places that assumed a single module

Splitting the target changed what the runtime sees, so three lookups were replaced with
tolerant helpers in `CKUtilities`:

1. **Class lookup.** `NSClassFromString(@"ContainerKit.CKSimpleReadingVC")` compiled into the
   framework module; under SwiftPM the class is `ContainerKitUI.CKSimpleReadingVC`. The Swift
   classes now declare `@objc(CKSimpleReadingVC)` / `@objc(CKSimpleImageVC)`, so the bare name
   is stable, and `CKContainerKitClass(name)` falls back to `ContainerKitUI.` and then
   `ContainerKit.` for anything that still needs the qualified spelling.

2. **Resources.** `[NSBundle bundleForClass:]` is the `.framework` in an Xcode build and the
   app or test bundle under SwiftPM, where the catalog lands in
   `ContainerKit_ContainerKit.bundle`. `CKContainerKitBundle()` checks the class bundle, then
   `[NSBundle mainBundle]`, for that nested bundle and falls back to the class bundle. Verified
   against the build product: `/…/Debug-iphoneos/ContainerKit_ContainerKit.bundle`.

3. **Dead stripping.** `NSClassFromString` creates no link-time reference, so an app that uses
   only the Objective-C API could be linked with the Swift objects dropped, and the browser
   would silently refuse to open text or images. `CKContainerKitUI.swift` declares

   ```swift
   @_cdecl("CKContainerKitUILink")
   public func CKContainerKitUILink() {
       _ = CKSimpleReadingVC.self
       _ = CKSimpleImageVC.self
   }
   ```

   and `CKUtilities.m` references it (`extern void CKContainerKitUILink(void);` plus a call in
   `CKContainerKitBundle()` and in `CKContainerKitClass()`). Confirmed with `nm`:
   `CKUtilities.o` has undefined `_CKContainerKitUILink`, and the Swift object defines it.

### 2.7 Verification

Xcode project (all three schemes, simulator SDK):

```console
$ for s in ContainerKit CKTestApp ContainerKitTests; do
    xcodebuild -project ContainerKit.xcodeproj -scheme $s \
      -sdk iphonesimulator -configuration Debug \
      -derivedDataPath /tmp/ck_spm6 CODE_SIGNING_ALLOWED=NO build
  done
** BUILD SUCCEEDED **   (×3)
```

SwiftPM package, built in a scratch copy so the local `.xcodeproj` does not shadow the package
scheme:

```console
$ mkdir -p /tmp/ckpkg5 && cp Package.swift /tmp/ckpkg5/ && cp -R Sources /tmp/ckpkg5/
$ cd /tmp/ckpkg5
$ xcodebuild -scheme ContainerKit -destination 'generic/platform=iOS' \
    -derivedDataPath /tmp/ck_spm_dd5 CODE_SIGNING_ALLOWED=NO build
** BUILD SUCCEEDED **
```

Consumer check — the part a package build alone cannot prove (module map, umbrella header,
`import ContainerKit` from Swift):

```console
$ xcodebuild -scheme Probe-Package -destination 'generic/platform=iOS' build
** BUILD SUCCEEDED **
```

with `/tmp/ckconsumer/Sources/Probe/Probe.swift` doing

```swift
import ContainerKit

public func probe(from vc: UIViewController, group: String) {
    let browser = ContainerBrowser()
    browser.isAppSpace = false
    browser.appGroupIdentifier = group
    vc.present(browser, animated: true)
    _ = CKInfo.versionText()
}
```

Host-side FTP checks still pass after the move, once `run.sh` pointed at the new paths
(`src="$root/Sources/ContainerKit"`, `-I"$src/include"`).

## What this round changed for consumers

- Installable through SwiftPM, one product, no separate module to import.
- `MLSD` for machine-readable listings; `LIST` unchanged for humans.
- `OPTS UTF8 ON` answers `200` instead of `502`, which several clients send before anything
  else.

## Traps worth remembering

| Symptom | Cause |
| --- | --- |
| `incorrect argument labels` on a `Package` manifest | Swift needs labels in declaration order; `resources` precedes `publicHeadersPath` |
| `invalid header layout: umbrella header … but directories exist next to it` | something inside `publicHeadersPath` is not a header; move the catalog to `Sources/<Target>/Resources` and headers to `include/` |
| `include/include/X.h: No such file or directory` | directory prefix set on both the group and the file reference |
| text/image viewer opens nothing after switching to SwiftPM | Swift objects dead-stripped; keep the `CKContainerKitUILink` reference |
| test client replies read one line late | a multiline reply is only finished by a line repeating the code plus a space |
