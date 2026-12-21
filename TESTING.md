# Testing

## Distributions

Test on every distribution nbfc-linux ships packages for:

- Arch Linux
- Debian Bookworm
- Debian Trixie
- Ubuntu Jammy
- Ubuntu Noble
- Ubuntu Resolute
- Linux Mint 21
- Linux Mint 22
- Fedora 43
- Fedora 44
- Fedora 45
- openSUSE Tumbleweed
- Void Linux
- Alpine Linux

## Fake daemon

The fake daemon `fake_nbfc_server.py` lives in the
[nbfc-lib](https://github.com/nbfc-linux/nbfc-lib) repository:

    python3 fake_nbfc_server.py --fan=cpu --fan=gpu

## Fan control

- The GUI shows the service state and one entry per fan the daemon reports.
- Setting a fan speed in the GUI reaches the daemon (verify with
  `nbfc status` or the fake daemon's state); the displayed speed follows.
- Toggling auto mode per fan reaches the daemon and is reflected in the UI.
- With the daemon unreachable the GUI reports the error instead of crashing,
  and recovers once the daemon is back.
- Root actions (starting/stopping the service, saving the configuration) go
  through the privileged helper (`pkexec`); as a fallback `sudo nbfc-qt` must
  work as well.

## Display servers

The GUI must work on both X11 (`QT_QPA_PLATFORM=xcb`) and Wayland
(`QT_QPA_PLATFORM=wayland`): window appears, is resizable, sliders and
checkboxes react, tray icon shows up (X11) or the app runs fine without one
(Wayland, where tray support depends on the desktop).

## Packaging

- Install the package on each distribution above; the GUI starts and all
  runtime dependencies (Qt, Polkit agent) resolve.
- `make install` from the source tree works on each distribution too.