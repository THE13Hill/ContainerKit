# Features

## File Browsing

- Browse the app Documents directory or an App Group container.
- Browse down into folders and back up to parent directories.
- Sort directories first, followed by files.
- Show file name, modification date, and readable file size.

## File Actions

- Select and invert file selections.
- Share selected files through `UIActivityViewController`.
- View text-like files: `txt`, `log`, `xml`, `plist`, `json`.
- Keyword **highlight**: every occurrence of the typed keyword is marked in place.
- Keyword **filter**: the viewer keeps only the lines containing the keyword, and
  marks the hits inside them. Both operations run on a background queue and are
  cancelled when a newer request arrives, so a large log does not freeze the UI.
- Clear the current view without touching the file on disk.
- View common image files: `png`, `jpg`, `jpeg`, `bmp`, `tif`, `tiff`, `webp`, `gif`.
- Image viewer pages horizontally through the file with a page control, and
  re-fits the image when the bounds change (rotation, split view).

The text viewer is read only today: edits are not written back to the file. Writes
from another device are supported over FTP (`STOR` / `APPE`).
- Delete selected files.
- Delete the current folder when it is empty and not the root.

## FTP Service

- Open a themed FTP panel from the main browser's top-right `FTP` button.
- Start one binary FTP listener for the browser root directory.
- Stop a running listener from the main browser's `FTP` button confirmation alert.
- Service lifecycle and status are owned by the browser UI; no caller-facing FTP API is exposed.

## SDK Version

- Framework marketing version is set to `0.9` through generated Info.plist build settings.
- Browser main UI and the testing app show the current SDK version.
- Host apps can read version/build values through `CKInfo`.

## Public API List

ContainerKit is intentionally a browser SDK with a small caller-facing surface. Host apps should present the browser and let it own internal file cells, preview controllers, FTP service state, and UI helpers.

### `ContainerBrowser`

Main browser view controller that host apps present or push.

- `isAppSpace`: when `YES`, the browser starts from the host app Documents directory.
- `appGroupIdentifier`: App Group identifier used when `isAppSpace == NO`.
- `selecteIndex:`: selects a visible row programmatically.
- Internal ownership: browsing cells, preview controllers, action buttons, and the FTP panel/service are implementation details behind this view controller.

### `CKInfo`

Framework version/build information read from the framework's own `Info.plist`.

- `version`: returns the framework marketing version, currently `0.9.0`.
- `build`: returns the framework build number, currently `1`.
- `versionText`: returns a display string like `ContainerKit 0.9.0`.

The value comes from `MARKETING_VERSION` of the `ContainerKit` target, which lands in the
framework's `Info.plist`. A static SwiftPM link has no framework bundle to read, so that layout
alone is covered by `CKStaticLinkVersion` in `CKInfo.m`; a framework build never uses it. See the
Versions section of the README.

## UI Style

The browser and FTP panel use the framework's existing debug-tool style:

- Orange top/action surfaces.
- Black text fields.
- Green text inside fields.
- Black text and button borders.
- Rounded buttons for actions.
- Dark browser content area with orange/gray file rows.
