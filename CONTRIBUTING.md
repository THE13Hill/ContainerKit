# Contributing

Thanks for helping improve AppGroupBrowserKit.

## Before opening a pull request

- Explain the user-visible or maintenance problem in the pull request description.
- Add or update tests when behaviour changes.
- Build the framework and run the `AppGroupBrowserKitTests` scheme on an iOS Simulator:

  ```sh
  xcodebuild -project AppGroupBrowserKit.xcodeproj \
    -scheme AppGroupBrowserKitTests \
    -destination 'platform=iOS Simulator,name=iPhone 15' \
    test
  ```

- Keep bundle identifiers, signing profiles, provisioning assets, credentials,
  and host-app data out of commits. The identifiers checked in here
  (`com.example.*`, `group.com.example.*`) are placeholders and must stay that
  way.
- Update the relevant documentation under [`docs/`](docs/) when behaviour or
  integration steps change.

## Pull requests

Keep each pull request focused. Include the validation command and its result,
and call out any limitation that could not be checked locally — simulator-only
verification is a common one, because the FTP listener and local-network
permissions behave differently on a device.
