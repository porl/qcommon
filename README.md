# qcommon

Shared [Quickshell](https://quickshell.org) QML components for
[qshell](../qshell) (the session shell) and [qmlgreetd](../qmlgreetd) (the
greeter). The bar, its blocks and popouts, the session menu, the calendar and
the icon set live here once and are consumed by both.

The package is a QML tree at `share/qcommon/qml`. A consumer copies it into its
own QML root, so the components resolve by name through QML's implicit
directory import — there is no module path or import statement to keep in step.

## Consumers

- **qshell** merges this tree with its own `qml/` (`shell.qml`, `Launcher.qml`,
  `Notifications.qml`) and runs the bar.
- **qmlgreetd** merges it with its greeter UI, so the login screen shares the
  bar's power block, session menu and popouts.

## Components

- Primitives: `Theme` (its colours are the Mocha palette by default; pass a
  `palette` object to override the roles a consumer deploys), `Glyph`
  (hand-drawn icons), `Toggle`, `PopoutState`, `Tooltip`, `MenuRow`,
  `MenuColumn`.
- Pure JS (unit-tested): `NightSkySim` (the wallpaper's simulation and mode
  policy), `FuzzyMatch` (fuzzy scoring and best-index used by type-to-select),
  `CalendarAgenda` (the calendar's `{date}`/`{start}`/`{end}` substitution,
  output cleanup and event-dot map), `PreviewLayout` (the workspace preview's
  column grouping, geometry, mode policy and wheel stepping).
- Bar and blocks: `Bar` (`showWorkspaces` hides the Hyprland workspace strip),
  `Workspaces`, `WorkspacePreview` (live window thumbnails at their Hyprland
  geometry; Hyprland-hidden windows such as a swallowed parent or an inactive
  group tab are left out, while windows the scrolling layout has moved off the
  monitor stay reachable, with the on-screen region outlined —
  `QSHELL_PREVIEW_MODE` is `fit` to shrink everything into the card, `scroll`
  to show `QSHELL_PREVIEW_FIT_MAX` columns (default 5) at a fixed scale and
  slide one column per wheel notch, or `auto` (default), which fits up to that many
  columns and slides beyond; with nothing off the monitor both show it as is),
  `Media`, `NetworkBlock`/`NetworkPopout`,
  `BluetoothBlock`/`BluetoothPopout`, `BrightnessBlock`/`BrightnessPopout`,
  `Volume`/`VolumePopout`, `Battery`, `Power`, `Tray`/`TrayItem`/`TrayMenu`/
  `TrayOverflow`, `Calendar` and `MonthGrid` (the calendar's weekday header and
  day cells; seven columns by construction, so a fractional cell width cannot
  drop a day, a dot per day the agenda command marks, and ISO week numbers in a
  left gutter when enabled).
- Overlays: `SessionMenu` (actions are supplied by the host, so the greeter can
  omit Lock/Log out; typing fuzzy-selects a row — Enter still activates, and the
  search resets after a pause).

## Building

```
nix build
```
