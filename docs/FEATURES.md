# Features

## File Browsing

- Browse the app Documents directory or an App Group container.
- Browse down into folders and back up to parent directories.
- Sort directories first, followed by files.
- Show file name, modification date, and readable file size.

## File Actions

- Select and invert file selections.
- Share selected files through `UIActivityViewController`.
- Preview text-like files: `txt`, `log`, `xml`, `plist`, `json`.
- Preview common image files: `png`, `jpg`, `jpeg`, `bmp`, `tif`, `tiff`, `webp`, `gif`.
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
- Host apps can read version/build values through `AGBSDKInfo`.

## Public API List

AppGroupBrowserKit is intentionally a browser SDK with a small caller-facing surface. Host apps should present the browser and let it own internal file cells, preview controllers, FTP service state, and UI helpers.

### `AppGroupBrowser`

Main browser view controller that host apps present or push.

- `isAppSpace`: when `YES`, the browser starts from the host app Documents directory.
- `appGroupIdentifier`: App Group identifier used when `isAppSpace == NO`.
- `selecteIndex:`: selects a visible row programmatically.
- Internal ownership: browsing cells, preview controllers, action buttons, and the FTP panel/service are implementation details behind this view controller.

### `AGBSDKInfo`

Framework version/build information backed by the generated Info.plist.

- `version`: returns the framework marketing version, currently `0.9`.
- `build`: returns the framework build number, currently `1`.
- `versionText`: returns a display string like `AppGroupBrowserKit 0.9`.

## UI Style

The browser and FTP panel use the framework's existing debug-tool style:

- Orange top/action surfaces.
- Black text fields.
- Green text inside fields.
- Black text and button borders.
- Rounded buttons for actions.
- Dark browser content area with orange/gray file rows.
