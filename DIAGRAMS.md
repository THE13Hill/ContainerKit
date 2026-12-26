# Diagrams

Three views of the same idea: a container on a phone, a file manager somewhere
else, and nothing in between except the network you already have.

1. **Topology** — who talks to whom, and which container each path reaches.
2. **End-to-end walk-through** — one FTP session, from `220` to `221`.
3. **Who benefits, and how** — the same operations, local and remote.

## 1. Topology

```mermaid
flowchart LR
  subgraph Phone["Mobile device — host app process"]
    direction TB

    subgraph KitUI["ContainerKit UI"]
      Browser["ContainerBrowser<br/>list, text viewer with keyword filter and highlight,<br/>image viewer with swiping pages, share, delete, rename, new folder"]
      FTPPanel["FTP panel<br/>start / stop, credentials, live client count"]
    end

    subgraph KitCore["ContainerKit services"]
      FS["Container file access<br/>NSFileManager over one root"]
      FTP["CKFTPService<br/>BSD sockets + pthread, no Network.framework"]
    end

    subgraph Containers["Containers the host app may open"]
      Docs[("App sandbox<br/>Documents")]
      Group[("App Group container<br/>shared with extensions / widgets")]
      Library[("Any other root<br/>Library, tmp, a subdirectory")]
    end

    Person(("Person holding<br/>the phone"))
  end

  subgraph Link["Same Wi-Fi or LAN"]
    TCP["TCP 2121 control channel<br/>+ one ephemeral passive data port per session"]
  end

  subgraph Remote["Any device running an FTP client"]
    Finder["macOS Finder ⌘K<br/>Windows Explorer"]
    Desktop["FileZilla / Transmit / Cyberduck"]
    OtherPhone["Another phone or tablet"]
  end

  Person --> Browser
  Person --> FTPPanel
  Browser --> FS
  FTPPanel --> FTP
  FS --> Docs
  FS --> Group
  FS --> Library
  FTP --> FS
  FTP --> TCP
  TCP --> Finder
  TCP --> Desktop
  TCP --> OtherPhone

  Finder -. "same listing, same bytes" .- Desktop
  Desktop -. "same listing, same bytes" .- OtherPhone
```

The point of the last three edges: the remote side is not a mirror or a sync
daemon. Every client is a first-class view of the container that is open at that
moment, so a laptop and a tablet can both hold the same session list and see the
same files.

## 2. End-to-end walk-through

```mermaid
sequenceDiagram
  autonumber
  actor Person as Person on the phone
  participant UI as ContainerBrowser
  participant Srv as CKFTPService
  participant Disk as Container root
  participant Client as FTP client on another device

  Person->>UI: open container (App sandbox or App Group)
  Person->>UI: start FTP service
  UI->>Srv: start with root, username, password, port
  Srv-->>Person: state becomes serving, address shown

  Client->>Srv: TCP connect to 2121
  Srv-->>Client: 220 service ready
  Client->>Srv: USER / PASS
  Srv-->>Client: 331 then 230, or 530 when the session is over the cap

  Client->>Srv: PASV or EPSV
  Srv-->>Client: 227 host,port or 229 port
  Client->>Srv: LIST
  Srv->>Disk: read the directory
  Srv-->>Client: 150, listing over the data channel, 226

  Client->>Srv: RETR file
  Srv->>Disk: read
  Srv-->>Client: 150, bytes, 226

  Client->>Srv: STOR / APPE / DELE / MKD / RMD / RNFR+RNTO
  Srv->>Disk: write, unlink, mkdir, rmdir, rename
  Srv-->>Client: 226 or 250, or 550 when the file system refuses

  Note over Srv,Client: A stalled data connection times out after 5 s.<br/>At most 5 sessions are admitted - the 6th one gets 421.

  Client->>Srv: QUIT
  Srv-->>Client: 221
```

## 3. Who benefits, and how

```mermaid
flowchart TB
  subgraph Roles["Who is on the phone"]
    Dev["Developer<br/>reads a log, checks a plist or JSON config,<br/>looks at cached images, seeds fixtures"]
    QA["Tester / support<br/>finds the failing line in a log,<br/>exports screenshots for a bug report"]
    EndUser["Power user<br/>moves files in or out of a sandboxed app"]
  end

  subgraph Local["Local path — in-app UI"]
    LView["Browse with sizes and dates"]
    LText["Text viewer: keyword filter keeps matching lines,<br/>keyword highlight marks every hit"]
    LImage["Image viewer: full screen, swipeable pages"]
    LModify["Delete, rename, new folder"]
    LShare["Share out via the system share sheet"]
    LFTP["Start the FTP service"]
  end

  subgraph RemotePath["Remote path — any FTP client"]
    RView["LIST / NLST, SIZE, MDTM"]
    RModify["STOR, APPE, DELE, MKD, RMD, RNFR + RNTO"]
    RFetch["RETR — pull bytes to a desktop"]
    RPush["STOR — push bytes back, no cable, no rebuild"]
  end

  Containers["Same container root<br/>App sandbox Documents or App Group"]

  Dev --> Local
  QA --> Local
  EndUser --> Local
  Dev --> RemotePath
  QA --> RemotePath
  EndUser --> RemotePath

  LView --> Containers
  LText --> Containers
  LImage --> Containers
  LModify --> Containers
  LShare --> Containers
  LFTP --> Containers
  RView --> Containers
  RModify --> Containers
  RFetch --> Containers
  RPush --> Containers
```

### Capability matrix

| Operation | On the phone (in-app) | From another device (FTP) | Why it matters |
|---|---|---|---|
| List a container | File list with sizes and dates | `LIST` / `NLST` | Read the state a widget or extension actually wrote |
| Read a log | Text viewer; keyword filter keeps only the matching lines, highlight marks every hit | `RETR`, then grep locally | Find the one failing request in a 50 MB log without Xcode or a cable |
| Check a config | Same viewer for `plist` / `json` / `xml`, filter by key name | `RETR` | See the value the extension actually wrote, not the one in your repo |
| Review images | Image viewer, swipeable pages with a page control | `RETR` per file | Flip through screenshots or rendered fixtures on the phone itself |
| Write a file | Not in the UI by design | `STOR` / `APPE` | Seed fixtures, fix a corrupted plist, drop in a test asset |
| Delete / rename | Delete, rename, new folder | `DELE`, `RNFR` + `RNTO`, `MKD`, `RMD` | Clean up between runs without wiping the whole container |
| Share out | System share sheet | `RETR` into Finder or Explorer | Hand a file to whoever asked for it |
| Reach App Group data | Yes, the whole point | Yes, same root | ***The container Apple gives you no tool for*** |

The two paths are deliberately unequal in one respect: destructive writes stay
off the on-device UI (a stray tap in a demo is expensive) but are available over
FTP, where the client shows you a real file manager and a real confirmation
dialog.
