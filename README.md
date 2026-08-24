# Service Switcher

A KDE Plasma 6 system tray widget to monitor and toggle custom systemd services.

- Shows the running state of each service (green = active, red = failed, orange = unknown, grey = inactive)
- One-click start/stop with a switch per service
- Add and remove services directly from the popup
- User services are managed via `systemctl --user`; system services prompt via `pkexec` (polkit)
- The tray icon shows an aggregate status dot and a tooltip with the running count
- Services are stored in `~/.config/serviceswitcher.conf` (plain JSON), so they survive widget reinstalls
- Status is refreshed automatically every 10 seconds

## Install

```sh
kpackagetool6 --type Plasma/Applet --install .
```

Then add the widget:

- System tray: right-click the tray → *Configure System Tray…* → enable **Service Switcher**, or
- *Add Widgets* → drag **Service Switcher** onto a panel or the desktop.

## Uninstall

```sh
kpackagetool6 --type Plasma/Applet --remove org.tsfreddie.serviceswitcher
```

## Configuration

The list of services lives in `~/.config/serviceswitcher.conf`:

```ini
[General]
services=[{"name":"nginx","user":false},{"name":"pipewire","user":true}]
```

- `user: true` → managed with `systemctl --user`
- `user: false` → system service; start/stop goes through `pkexec` (polkit prompt)

## Development

Formatting/linting:

```sh
qmlformat -i contents/ui/*.qml contents/config/*.qml
qmllint contents/ui/*.qml contents/config/*.qml
```

After editing, upgrade the installed package (stop the shell first so the running
tray doesn't restart the applet and wipe its state):

```sh
kquitapp6 plasmashell
kpackagetool6 --type Plasma/Applet --upgrade .
plasmashell &
```
