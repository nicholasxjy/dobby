# Dobby

Dobby is a free macOS menu bar process monitor — a lighter, clearer take on Activity Monitor.

## Demo

<img src="docs/images/demo.png" width="464" alt="Dobby showing CPU history, ranked processes and details for a selected process">

[Compare the panel designs and review the interaction checks](docs/panel-design.md). The screenshots use sample data.

## Features

- **Vitals tiles.** CPU, Memory, Ports and Network sit side by side at the top with their totals, a meter and a one-line summary. Click a tile to switch views. CPU and Memory show iStat Menus–style history graphs (CPU split into user/system, memory colored by pressure) with a legend; Ports shows filters instead.
- **Readable, stable lists.** CPU and memory lists sort by usage, highest first. Helpers are listed under their app with their role ("Google Chrome · Renderer helper"). While the pointer is over a process list, a pause icon in the header indicates that ranking is frozen. Values continue to update.
- **Network traffic.** The Network tab shows each process's upload and download speed in B/s, KB/s or MB/s, sorted by combined traffic, with whole-Mac history and totals above. Totals count physical Ethernet, Wi-Fi and PPP interfaces, excluding loopback and virtual tunnels to avoid counting VPN traffic twice. Process traffic covers external TCP and UDP sockets; VPNs and proxies may also report traffic under their service processes, so the rows need not sum to the interface total. Process traffic is collected with macOS's `nettop` only while this tab is open.
- **Port exposure at a glance.** The Ports view lists listening TCP and bound UDP ports by port number and filters them by reach: **All**, **LAN** (reachable from the network, in orange) or **Local** (this Mac only).
- **Details card.** Selecting a row docks a card under the list: CPU, memory, owner, ports held (or, for a port, its reach, address and the other ports the same process holds), the executable path, and buttons to show it in Finder, copy the PID or port, or open a TCP port in the browser.
- **Quit or force quit.** Hover a row and click the **×** at its right edge, or select it and choose **Quit** — apps get a normal Quit, other processes get SIGTERM — or **Force Quit** — SIGKILL; the button turns into **Confirm Force Quit** and explains the consequence, so press it twice. Closing a port means ending the process that holds it. Protected processes show a lock instead. Actions retain the process start identity, so a recycled PID cannot redirect them. Dobby uses identity-safe SIGTERM/SIGKILL signals; if unavailable at runtime, normal app Quit remains available and Force Quit is disabled.
- **Keyboard first.** Type to search, `↑` / `↓` to select, `⌘⌫` to quit, `⌥⌘⌫` to force quit, `⌘R` to refresh, `⌘,` for settings, `Esc` to back out one step (settings, access explanation, force-quit confirmation, selection, search, then the panel), `⌘Q` to quit Dobby. The footer shows the shortcuts that apply right now, and the result of the last action.
- **Light on resources.** Processes are sampled only while the panel is open (and not while the settings view is showing). A process's path and name are read once and cached until it exits or execs, so a sample of ~700 processes takes about 2 ms. System totals for the graphs are sampled in the background with cheap host and network-interface counter calls.
- **Settings** (gear icon in the footer, or `⌘,`):
  - **Appearance**: System, Light or Dark, remembered across launches.
  - **Show live stats in menu bar**: replaces the menu bar icon with a compact color-coded readout — CPU %, memory used %, open ports count and stacked upload/download speeds — with a live preview and fixed column widths (0 pt horizontal jitter). Port counts of 1,000+ abbreviate to `1k+` / `12k` / `99k+` to prevent overlapping the icon; hover the readout or open the Ports tab for the exact count. Memory turns into an amber pill when pressure is high. While the ports item is shown, Dobby also counts ports in the background (a few milliseconds per refresh).
  - **Flag new LAN ports**: wraps the ports count in an amber pill when a process starts listening on the network, until you open the Ports view; the tooltip names the process and port.
  - **Launch at login**: starts Dobby automatically when you log in. macOS may ask you to allow it under *System Settings › General › Login Items*; Dobby opens that page for you, and **Open Login Items…** gets you back there. You can also turn it off there.
  - **Refresh every** 1, 2 or 5 seconds.
- **All users**: next to the search field, **Mine** / **All users** chooses whose processes and ports are listed. See below.

### All users

Choosing **All users** first explains what happens; **Continue…** asks for an administrator password, then starts `DobbyHelper` as root. The list header shows **Admin** while it runs. The helper:

- only reads process and port data and relays SIGTERM / SIGKILL;
- accepts requests only from the Dobby process that launched it;
- validates process start identity before signaling; requests run off the UI thread with a three-second deadline covering queueing, writes and reads;
- exits when Dobby quits or you switch back to **Mine**, so nothing stays installed.

`launchd`, `kernel_task`, `WindowServer` and `loginwindow` can never be ended from Dobby.

## Requirements

- macOS 26 or later (required for native Liquid Glass UI; breaking change dropping macOS 14/15 support compared to prior releases)
- Swift 6.2 or later (macOS 26 SDK / Command Line Tools; Xcode is not required)

## Build and run

```sh
./scripts/test.sh        # unit tests plus live process, socket and helper tests
./scripts/build-app.sh   # builds build/Dobby.app (ad-hoc signed)
open build/Dobby.app
```

The app icon is drawn in code: edit `scripts/make-icon.swift`, then run `swift scripts/make-icon.swift` to regenerate `Resources/AppIcon.icns`.

`scripts/test.sh` works around a Command Line Tools bug where SwiftPM sometimes fails to find the swift-testing macro plugin.

Launch at login and All users need the bundled app: run Dobby from `build/Dobby.app` (ideally moved to `/Applications`), not via `swift run`.

## State transitions

[The state-machine inventory](docs/state-machines.md) maps the panel, sampling, administrator helper, actions and settings, with their invariants, regression checks and remaining limitations.

## Snapshots

To render the panel to a PNG without opening it, run the following command. This mode uses an opaque fallback for native glass. Check the live panel to judge translucency and hover effects.

```sh
DOBBY_SNAPSHOT=out.png .build/debug/Dobby
```

Optional variables:

| Variable | Values |
| --- | --- |
| `DOBBY_SNAPSHOT_TAB` | `memory`, `ports`, `network`, `all-users` (the All users explanation), `settings`, `menubar` (the menu bar readout), `menubar-alert` (the readout with high memory pressure and a new LAN port), `menubar-highlight` (highlighted pressed state); default: CPU |
| `DOBBY_SNAPSHOT_THEME` | `system`, `light`, `dark` |
| `DOBBY_SNAPSHOT_SELECT` | row index, or text in the process name, to select |
| `DOBBY_SNAPSHOT_WAIT` | seconds to wait before capturing (default `2.6`) |

## License

MIT — see [LICENSE](LICENSE).
