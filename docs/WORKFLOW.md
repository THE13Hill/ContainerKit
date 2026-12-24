# Working Flow

## Integration Flow

1. The host app links and embeds `AppGroupBrowserKit.framework`.
2. The host app creates `AppGroupBrowser`.
3. The host app sets `isAppSpace` and, when needed, `appGroupIdentifier`.
4. The host app presents the browser directly or wraps it in a `UINavigationController`.
5. `AppGroupBrowser` resolves the root directory and loads directory entries.

```mermaid
sequenceDiagram
    participant App as Host App
    participant Browser as AppGroupBrowser
    participant FS as File System

    App->>Browser: init + configure root mode
    App->>Browser: present / push
    Browser->>Browser: loadView + setup controls
    Browser->>FS: resolve Documents or App Group root
    Browser->>FS: read directory entries
    Browser->>Browser: render file/folder table
```

## User Flow

The browser opens at the configured starting directory. Users can refresh, enter folders, back out to the parent directory, select files, preview supported files, share selected files, delete selected files, delete empty folders, or open the FTP panel.

```mermaid
flowchart TD
    Start[Open Browser] --> Root[Load Starting Directory]
    Root --> Browse[Browse Folders]
    Browse --> Select[Select Files]
    Select --> Preview[Preview Text or Image]
    Select --> Share[Share Files]
    Select --> Delete[Delete Files]
    Browse --> FTP[Open FTP Panel]
    FTP --> Service[Start Binary FTP Service]
    Service --> Stop[Stop From Browser FTP Button]
```

## Root Selection

- `isAppSpace == YES`: root is the app's Documents directory.
- `isAppSpace == NO`: root is the App Group container resolved from `appGroupIdentifier`.
