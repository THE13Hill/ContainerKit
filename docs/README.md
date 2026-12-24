# AppGroupBrowserKit Documentation

AppGroupBrowserKit is an embeddable iOS framework for browsing writable app storage from a themed file-browser view controller. It can inspect either the host app's Documents directory or an App Group container, preview common files, share and delete files, and now expose the same root over a small built-in binary FTP service.

## Documents

- [Working Flow](WORKFLOW.md) - how the host app presents the browser and how users move through the file workflow.
- [Architecture](ARCHITECTURE.md) - framework modules, target structure, and runtime relationships.
- [Features](FEATURES.md) - current user-facing capabilities and important behaviors.
- [FTP Service](FTP_SERVICE.md) - standalone FTP feature design, lifecycle, protocol support, and security notes.
- [Layout Notes](LAYOUT_NOTES.md) - why some views use struts and springs, and the present-vs-push symptom it explains.

## Runtime Map

```mermaid
flowchart LR
    HostApp[Host App] -->|presents or pushes| AGB[AppGroupBrowser]
    AGB -->|lists root| Storage[(Documents or App Group)]
    AGB -->|previews text| Reading[AGBSimpleReadingVC]
    AGB -->|previews images| Image[AGBSimpleImageVC]
    AGB -->|starts/stops| FTP[AGBFTPService]
    FTP -->|binary FTP operations| Storage
```
