# Changelog

What this fork changes over [Xfce Notes](https://gitlab.xfce.org/panel-plugins/xfce4-notes-plugin). Upstream's own history is in [NEWS](NEWS).

## [Unreleased]

Based on upstream master after 1.12.0.

### Added

- A notes folder that already has files is opened as it is. Each folder is a window named by its path, and loose files at the top go in a window named after the folder. Hidden files and folders are skipped.
- Notes in a legacy encoding (the locale's, Windows-1252, Latin-1) load, and are saved as UTF-8 once edited.
- Folders that a sync tool or a file manager adds later open as hidden windows.
- If a note changes on disk while you type in it, the other version is kept as a `(conflict …)` note.
- Scrolling over the title bar changes the note. Shift+scroll shades the window, Alt+scroll sets the transparency.
- `xfce4-popup-notes` gets Super+N on first start, unless it already has a key.

### Changed

- The window title shows only the note's name.
- The launcher only shows or hides the notes. It no longer raises them.
- The frame is wider (8 px top, 12 px sides, 10 px bottom) and shows with every colour, the theme's own too.

### Fixed

- Notes that Syncthing replaces with file versioning on no longer lose their tab.
- Changes that other programs make while a note is being saved are no longer missed.
- A change from another program no longer throws away what you were typing.
- The resize border no longer covers the close and arrow buttons.
- The autostart entry is written even when `~/.config/autostart` does not exist yet.
