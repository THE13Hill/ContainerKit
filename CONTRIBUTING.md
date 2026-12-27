# Contributing

Thanks for helping improve ContainerKit.

## Before opening a pull request

- Explain the user-visible or maintenance problem in the pull request description.
- Add or update tests when behaviour changes.
- Build the framework and run the `ContainerKitTests` scheme on an iOS Simulator:

  ```sh
  xcodebuild -project ContainerKit.xcodeproj \
    -scheme ContainerKitTests \
    -destination 'platform=iOS Simulator,name=iPhone 15' \
    test
  ```

- Artwork is original: the app icon and the small indicator tiles were made for this project.
  Do not add third-party icons, stock illustrations, or font-derived glyphs without a licence
  that permits redistribution.
- Keep bundle identifiers, signing profiles, provisioning assets, credentials,
  and host-app data out of commits. The identifiers checked in here
  (`com.example.*`, `group.com.example.*`) are placeholders and must stay that
  way.
- Update the relevant documentation under [`docs/`](docs/) when behaviour or
  integration steps change.
- `scripts/` is visible in the Xcode navigator for reading convenience but belongs to no
  target: nothing under it is compiled or packaged. Run `scripts/ftp-concurrency-check/run.sh`
  directly when you touch the socket code.
- Give every new source file the two-line header the rest of the tree carries, and let the
  check script verify it rather than reading diffs by eye:

  ```sh
  scripts/check-license-headers.sh        # silent on success
  scripts/check-license-headers.sh -v     # prints how many files were checked
  ```

  The header is `Purpose:` (one to three lines on what the file is responsible for),
  `Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.`, and
  `SPDX-License-Identifier: MIT`. `Package.swift` keeps `// swift-tools-version:5.9` as its
  first line; the header follows it.

## Commit messages

Use `[type]: content`, where `type` is exactly one of:

| Type | Use for |
|---|---|
| `feat` | New user-visible or public API capability |
| `fix` | Correcting wrong behaviour |
| `refactor` | Restructuring without changing behaviour |
| `docs` | Documentation only |
| `chore` | Build, tooling, identifiers, dependency housekeeping |
| `misc` | Anything that genuinely fits nothing above |

Keep `content` short, imperative, and lowercase after the colon. No trailing
period. Examples:

```
[fix]: keep listener alive across Wi-Fi handover
[refactor]: split root resolution out of the browser controller
[misc]: tidy comment wording in CKFTPService
```

## Pull requests

Keep each pull request focused. Include the validation command and its result,
and call out any limitation that could not be checked locally — simulator-only
verification is a common one, because the FTP listener and local-network
permissions behave differently on a device.
