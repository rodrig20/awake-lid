# Awake Lid

Awake Lid keeps a laptop running in the background when its lid is closed and turns the internal display off immediately. Opening the lid restores the brightness that was active before the display was turned off, which is useful for long running builds, downloads and agents.

## Plugin

| Field | Value |
| --- | --- |
| ID | `rodrig20/awake-lid` |
| Entries | Bar widget: `awake-lid`; service: `awake-lid-service` |

## Requirements

Install `brightnessctl` on `PATH`.

Requires systemd with `systemd-logind`, plus `systemctl`, `systemd-run`, `systemd-inhibit` and `busctl` on `PATH`. No compositor specific integration is needed.

## Usage

Add the `awake-lid` widget to a bar in Noctalia settings, or configure it directly with:

```toml
[widget.awake-lid]
type = "rodrig20/awake-lid:awake-lid"
```

Left click toggles the mode. Right click refreshes the detected state. The active bar icon is `moon` and the inactive icon is `sun`.

The optional Control Center shortcut is added from Settings, then Control Center, then Shortcuts. It uses the same toggle as the bar widget.

When the mode is active, closing the lid keeps background jobs running and sets the backlight to `0%` on the next one second poll. Opening the lid restores the saved brightness. Disabling the mode also restores it.

## IPC

```sh
noctalia msg plugin rodrig20/awake-lid:awake-lid-service all enable
noctalia msg plugin rodrig20/awake-lid:awake-lid-service all disable
noctalia msg plugin rodrig20/awake-lid:awake-lid-service all toggle
noctalia msg plugin rodrig20/awake-lid:awake-lid-service all refresh
```

`enable` starts the inhibitor, `disable` stops it, `toggle` switches between the two and `refresh` rereads the current unit state.

## Notes

The plugin owns the transient user unit `noctalia-awake-lid.service`. It also stops the older `noctalia-lid-guard.service` left by previous versions so only one lid inhibitor stays active.

Lid state is read from logind over D-Bus through the `LidClosed` property. `acpid` is not needed.

The saved raw backlight value is written only to `$XDG_RUNTIME_DIR/noctalia-awake-lid-brightness` and is removed after restoration. There are no plugin settings and no network access.

If Noctalia is unavailable, restore normal lid behavior with:

```sh
systemctl --user stop noctalia-awake-lid.service noctalia-lid-guard.service
```
