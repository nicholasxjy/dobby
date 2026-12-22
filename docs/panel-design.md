# Dobby panel design review

The panel keeps four system totals visible while you inspect a process. In the CPU example below, selecting Xcode leaves six full process rows visible, up from four at the same 648 pt panel height. The original is on the left and the new panel is on the right.

![CPU history, process list and inspector before and after](images/panel/cpu.webp)

## Design decisions

| Choice | What the prototypes showed | Decision |
| --- | --- | --- |
| Density | The compact prototype fit seven full rows with details open by removing the meters and reducing row height to 30 pt. The 464 pt version fit six at 32 pt and kept the meters. | Keep 32 pt targets and the visual comparison of CPU, memory, ports and traffic. Increase width from 448 to 464 pt. |
| Material | A glass shape behind the selected control obscured its contents in live window captures. Applying glass to the label and its backing together kept the numbers visible. | Use the native glass panel and an interactive selected control. Give the chart, toolbar, list and inspector a shared reading surface. |
| Data | The old 62 pt column wrapped `1005.9 MB` onto two lines. Large port counts also compete for space with protocol totals. | Reserve 72 pt for usage and 70 pt per rate. Keep values on one line. Move the protocol totals below the filters when needed. |
| History | The original plot drew nothing until a second sample arrived. Scale labels could overlap data. | Show a collecting state, draw the first sample as a point and move the labels outside the plot. Keep the original time scale. |
| Focus and safety | Returning from Settings initially left the field unfocused. The field editor can also send Escape through AppKit. | Restore search focus on return and use the same back-navigation rules from both key paths. Offer quit shortcuts only for eligible selections. |

[Compare the compact and selected prototypes](images/panel/prototypes.webp). The compact version is on the left. The final choice favors visible context and the original row height. This is a design judgment, without a user preference study.

The visual constants live in `Palette`, `PanelType`, `PanelMotion` and `PanelChrome` in [Components.swift](../Sources/Dobby/Components.swift). `Column` in [Rows.swift](../Sources/Dobby/Rows.swift) controls table geometry. The panel uses a 24 pt outer radius, a 10 pt inset and a 14 pt content radius. Hover feedback takes 120 ms and the inspector fades over 180 ms. Both respect Reduce Motion. Live values update directly.

The design follows Apple's guidance on [materials](https://developer.apple.com/design/human-interface-guidelines/materials), [Liquid Glass for custom controls](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views) and [charts](https://developer.apple.com/design/human-interface-guidelines/charts).

## Window captures

Each comparison uses the same sample data and desktop pattern in native windows. A temporary test host supplied 450 simulated processes, 18 port bindings and 90 history samples. The left side shows the original panel and the right side shows the redesign. The menu bar comparison stacks the original above the redesign.

| View | What to inspect |
| --- | --- |
| [Memory](images/panel/memory.webp) | Single-line values, pressure text and graph scale |
| [Ports](images/panel/ports.webp) | Reach, protocol, process identity and the consequence of closing a port |
| [Network](images/panel/network.webp) | Aligned upload and download rates and combined sorting |
| [All users](images/panel/access.webp) | Helper lifetime and cancel action without pushing the inspector out of view |
| [Settings](images/panel/settings.webp) | Group headings, back control, labels and footer |
| [Menu bar](images/panel/menubar.png) | Symbol proportions and pressure and port alerts |
| [Additional states](images/panel/states.webp) | Force-quit confirmation, empty search and six-digit port counts |
| [Accessibility previews](images/panel/accessibility.webp) | Reduced transparency, increased contrast and the menu bar settings preview |

## Verification

Tested on Apple Silicon with macOS 27.3 and Swift 6.4.4, targeting macOS 26. The production app and its helper passed ad-hoc signature verification. `./scripts/test.sh` passed 28 app tests and 110 core tests. New coverage checks column widths, text contrast, opaque surfaces and shortcut eligibility for process and port selections.

- A separately named copy of the packaged app ran with live data. The original installation remained running. The menu bar opened the panel. Typing a query and pressing Down selected the matching process. Two presses of Escape cleared the selection and then the query. Switching to Ports and choosing LAN still took two clicks. Settings returned focus to search. The All users explanation was dismissed before authorization.
- In the isolated window, selecting a LAN binding exposed Copy Port. The accessibility tree distinguished the metric buttons from the sortable headers and reported ascending and descending order. Moving to row twelve with the keyboard scrolled its full 32 pt height into view.
- Light and dark windows were inspected over white, black and multicolor backdrops. The accessibility previews used isolated overrides of the view inputs, leaving system preferences unchanged. The hover pause state and force-quit confirmation used simulated state. No interactive test terminated a user process. The release executable also produced six offscreen panel snapshots. Offscreen rendering uses a fallback for glass.

## Performance observations

The live checks used separate copies of each release build with the CPU panel open after the navigation checks. CPU is process time divided by elapsed wall time, as a percentage of one core. RSS is the median resident size across 11 readings over about 10 seconds. Live process lists varied between runs.

| Live CPU panel | Original | Redesign |
| --- | ---: | ---: |
| CPU | 3.03% | 3.21% |
| Resident memory | 138.7 MiB | 139.3 MiB |

A second check used six runs per version in alternating order in an optimized test host. Each run updated CPU history and the highest-ranked process 80 times, pausing 35 ms between updates. The table shows the median of the six runs. Update time covers ranking, layout, display requests and transaction flush on the main thread. A display refresh can finish later.

| Simulated load, 450 processes | Original | Redesign |
| --- | ---: | ---: |
| Total process CPU time over 80 updates | 981.57 ms | 992.23 ms |
| Peak resident memory | 95.84 MiB | 97.00 MiB |
| Median update time | 15.69 ms | 17.30 ms |
| 95th percentile update time | 28.64 ms | 30.04 ms |

The redesign showed a small increase in CPU time and memory in these samples. Timing varied widely. The median update time across individual runs ranged from 5.15 to 18.35 ms for the original and 6.14 to 19.28 ms for the redesign. The measurements support the visibility improvement at a modest observed cost. Human task times and GPU frame delivery remain unmeasured.
