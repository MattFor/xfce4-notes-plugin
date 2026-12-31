# Xfce4 Notes Plugin

[![CI](https://github.com/MattFor/xfce4-notes-plugin/actions/workflows/ci.yml/badge.svg)](https://github.com/MattFor/xfce4-notes-plugin/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/MattFor/xfce4-notes-plugin)](https://github.com/MattFor/xfce4-notes-plugin/releases)
[![License: GPL v2+](https://img.shields.io/badge/license-GPL--2.0--or--later-blue.svg)](COPYING)

Fork of the Xfce sticky notes app that opens a plain folder of notes as it is and keeps up with Syncthing.

![Two note folders open as two windows with a tab for each note, in yellow and in the colours of a dark GTK theme; the conflict note that keeps the version from another machine; and the same files on disk](docs/images/showcase.png)

## Features

- Each folder of text files is a window named by its path, and each file in it is a tab. The app does not move or rename anything.
- Notes that another machine changes reload, new ones open and deleted ones close. When both sides change a note, the app keeps the other version as a `(conflict …)` note.
- Files in the locale's charset, Windows-1252 or Latin-1 load, and are saved as UTF-8 once you edit them.
- Every side and corner of the frame resizes the window, in every colour mode, and the frame stays clear of the buttons.
- Super+N shows or hides all notes. Scroll over the title bar to change notes, Shift+scroll to shade, Alt+scroll for transparency.

## Install

```sh
git clone https://github.com/MattFor/xfce4-notes-plugin
cd xfce4-notes-plugin
meson setup build --prefix="$HOME/.local" && meson install -C build
xfce4-notes &
```

`~/.local/bin` must be on `PATH`. The app adds itself to the session autostart.

It needs Meson, Vala, and the Xfce 4.18 development files with their Vala bindings (`.vapi` files). On Void Linux: `xbps-install meson vala gettext xfce4-panel-devel libxfce4ui-devel xfconf-devel gtksourceview4-devel`. Debian and Ubuntu leave the bindings out of their packages, so the build stops there with "Package `libxfce4ui-2` not found".

## Usage

```sh
xfce4-notes &              # tray icon: click it to show or hide the notes
xfce4-popup-notes          # show or hide every note window (Super+N)
xfce4-notes-settings       # colour, font, tabs and the notes folder
# open an existing folder, for example one Syncthing shares
xfconf-query -c xfce4-panel -p /plugins/notes/global/notes-path -s ~/sync/notes
```

Ctrl+N adds a note, F2 renames it and Ctrl+W deletes it. Ctrl+Shift+N adds a window, which is a new folder.

### Frame width

Set it in `~/.config/gtk-3.0/gtk.css`. It works with every colour:

```css
window#notes-window frame { padding: 8px 12px 10px 12px; }
```

### Updating

`git pull && meson install -C build`, then restart `xfce4-notes`. `fork/update` also lists the newest upstream commits first and merges them when you answer `y`.

## Removal

```sh
ninja -C build uninstall
```

## Contributing

Report bugs in this fork on [GitHub](https://github.com/MattFor/xfce4-notes-plugin/issues). A bug that stock Xfce Notes has too belongs on [Xfce's GitLab](https://gitlab.xfce.org/panel-plugins/xfce4-notes-plugin/-/issues). Translations come from upstream, through Transifex.

## License

GPL-2.0-or-later, see [COPYING](COPYING). Upstream [Xfce Notes](https://docs.xfce.org/panel-plugins/xfce4-notes-plugin) by the [Xfce developers](https://www.xfce.org), this fork by [MattFor](https://github.com/MattFor).
