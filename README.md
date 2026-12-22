NBFC-Qt - GUI for NBFC-Linux
============================

**nbfc-qt** is a simple Qt-based graphical user interface for [nbfc-linux](https://github.com/nbfc-linux/nbfc-linux).

**nbfc-qt-tray** is a simple system tray application for controlling fan speeds.

**nbfc-qt-config** is a GUI for creating and editing model configuration files. (**Alpha, not yet released in packages**)

All programs support both PyQt5 and PyQt6.

Installation
------------

| Operating System        | Download                       | Command                                                                            |
|-------------------------|--------------------------------|------------------------------------------------------------------------------------
| Arch Linux              | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/arch-linux-nbfc-qt-git-1.2.0-1-any.pkg.tar.zst)       | `sudo pacman -U ./arch-linux-nbfc-qt-git-1.2.0-1-any.pkg.tar.zst`                                             |
| Debian Trixie           | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/debian-trixie-nbfc-qt_1.2.0_amd64.deb)   | `sudo apt install ./debian-trixie-nbfc-qt_1.2.0_amd64.deb`                                       |
| Debian Bookworm         | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/debian-bookworm-nbfc-qt_1.2.0_amd64.deb) | `sudo apt install ./debian-bookworm-nbfc-qt_1.2.0_amd64.deb`                                     |
| Ubuntu Resolute         | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/ubuntu-resolute-nbfc-qt_1.2.0_amd64.deb) | `sudo apt install ./ubuntu-resolute-nbfc-qt_1.2.0_amd64.deb`                                     |
| Ubuntu Noble            | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/ubuntu-noble-nbfc-qt_1.2.0_amd64.deb)    | `sudo apt install ./ubuntu-noble-nbfc-qt_1.2.0_amd64.deb`                                        |
| Ubuntu Jammy            | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/ubuntu-jammy-nbfc-qt_1.2.0_amd64.deb)    | `sudo apt install ./ubuntu-jammy-nbfc-qt_1.2.0_amd64.deb`                                        |
| Linux Mint 22 (Wilma)   | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/linux-mint-22-nbfc-qt_1.2.0_amd64.deb)   | `sudo apt install ./linux-mint-22-nbfc-qt_1.2.0_amd64.deb`                                       |
| Linux Mint 21 (Vanessa) | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/linux-mint-21-nbfc-qt_1.2.0_amd64.deb)   | `sudo apt install ./linux-mint-21-nbfc-qt_1.2.0_amd64.deb`                                       |
| Fedora 45               | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/fedora-45-nbfc-qt-1.2.0-1.noarch.rpm)       | `sudo dnf install ./fedora-45-nbfc-qt-1.2.0-1.noarch.rpm`                                           |
| Fedora 44               | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/fedora-44-nbfc-qt-1.2.0-1.noarch.rpm)       | `sudo dnf install ./fedora-44-nbfc-qt-1.2.0-1.noarch.rpm`                                           |
| Fedora 43               | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/fedora-43-nbfc-qt-1.2.0-1.noarch.rpm)       | `sudo dnf install ./fedora-43-nbfc-qt-1.2.0-1.noarch.rpm`                                           |
| OpenSuse (Tumbleweed)   | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/opensuse-nbfc-qt-1.2.0-1.noarch.rpm)        | `sudo zypper install ./opensuse-nbfc-qt-1.2.0-1.noarch.rpm`                                         |
| Void Linux              | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/void-nbfc-qt-1.2.0_1.x86_64.xbps)            | `sudo xbps-rindex -a ./void-nbfc-qt-1.2.0_1.x86_64.xbps && sudo xbps-install -y -R . void-nbfc-qt-1.2.0_1.x86_64.xbps` |
| Alpine Linux            | [1.2.0](https://github.com/nbfc-linux/nbfc-qt/releases/download/1.2.0/alpine-nbfc-qt-1.2.0-r0.apk)          | `sudo apk add --allow-untrusted ./alpine-nbfc-qt-1.2.0-r0.apk`                                |

- Arch Linux: Package is available via the Arch User Repository: `yay -S nbfc-qt`

- In general:
  - make && sudo make install

Usage
-----

Run `nbfc-qt` as a normal user. Actions that require root privileges
(starting/stopping the service, saving the configuration, updating model
configurations) are carried out by a privileged helper process that is started
once via `pkexec`, so you only need to enter your password the first time you
trigger such an action.

This requires `polkit` and a running Polkit authentication agent in your
desktop session. If authentication fails, install your distribution's Polkit
agent (e.g. `polkit-gnome`), or as a fallback run `sudo nbfc-qt`.

For **controlling** the fans using the system tray app, run `nbfc-qt-tray`. This does not required root privileges.

For **editing** model configuration files, use `nbfc-qt-config`.

Screenshots
-----------

## NBFC-Qt

![Screenshot NBFC-Qt Service control](http://nbfc-linux.github.io/img/nbfc-qt/nbfc-qt-service.png)

![Screenshot NBFC-Qt Fan Control](http://nbfc-linux.github.io/img/nbfc-qt/nbfc-qt-fans.png)

![Screenshot NBFC-Qt Basic Configuration](http://nbfc-linux.github.io/img/nbfc-qt/nbfc-qt-basic.png)

![Screenshot NBFC-Qt Sensor Configuration](http://nbfc-linux.github.io/img/nbfc-qt/nbfc-qt-sensors.png)

![Screenshot NBFC-Qt Update](http://nbfc-linux.github.io/img/nbfc-qt/nbfc-qt-update.png)

## NBFC-Qt-Config

![Screenshot of NBFC-Qt-Config Basic Configuration](http://nbfc-linux.github.io/img/nbfc-qt-config/nbfc-qt-config-basic.png)

![Screenshot of NBFC-Qt-Config Basic Fan Configuration](http://nbfc-linux.github.io/img/nbfc-qt-config/nbfc-qt-config-fan-basic.png)

![Screenshot of NBFC-Qt-Config Fan Temperature Thresholds](http://nbfc-linux.github.io/img/nbfc-qt-config/nbfc-qt-config-fan-temperature-thresholds.png)

![Screenshot of NBFC-Qt-Config Fan Speed Overrides](http://nbfc-linux.github.io/img/nbfc-qt-config/nbfc-qt-config-fan-speed-overrides.png)

![Screenshot of NBFC-Qt-Config Register Write Configurations](http://nbfc-linux.github.io/img/nbfc-qt-config/nbfc-qt-config-register-write-configurations.png)



