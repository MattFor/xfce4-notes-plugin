# Changelog

What this fork changes over [Xfce Notes](https://gitlab.xfce.org/panel-plugins/xfce4-notes-plugin). Upstream's own history is in [NEWS](NEWS).

## [Unreleased]

### Changed

- `fork/update` lists new upstream commits and asks before it merges them. Without a terminal, it does not merge.

## [1.0.3] - 23:30 CET 12-12-2026

### Fixed

- A large binary file in a group is rejected after its first 4 KB instead of being read whole. A file that is not UTF-8 and holds control characters is taken for binary, not legacy text.
- The conflict copy made when a note changes on disk while you type is the file's exact bytes, also for legacy text.
- A file named like a save in progress (`todo.AbC123`) opens as a note after two seconds, measured to the microsecond.
- Moving the notes folder to another drive removes a half-copied file when the copy fails partway, follows a notes folder that is a symbolic link, and recognises a folder inside the notes folder however the path is written.

## [1.0.2] - 22:10 CET 12-12-2026

### Fixed

- A new group never takes the name of a folder that already exists, however many groups there are.
- Typing straight away in a new note no longer makes an empty conflict copy of it.
- A note such as `todo.backup` keeps its tab when a note `todo` sits beside it.
- A note file that turns into a binary file closes its tab and stays as it is on disk. A conflict copy is now an exact copy of the file.
- A note with a NUL byte in it is no longer opened, so typing in it can no longer cut it short or garble its accents.
- A literal checkbox or `<b>` after a zero-width space at the end of a line keeps its line break.
- Two groups whose names differ only in `[ ]` against `%5B %5D` keep their own window settings.
- When moving the notes folder to another drive fails partway, the copy made so far is taken back. An empty mounted drive can now be the new notes folder.
- A note or group name cannot start with a dot, because hidden names are never read back.

## [1.0.1] - 19:33 CET 12-12-2026

### Fixed

- The frame shows on dark themes, and when your own `gtk.css` recolours every frame.

## [1.0.0] - 19:18 CET 12-12-2026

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
- Text with a zero-width space in it (pasted from a web page, say) keeps all its words after a reload.
- A new group no longer takes the name of a folder that exists already and empties its first note.
- Windows of folders with `[` or `]` in the name keep their place, size and settings.
- The transparency no longer drops by one point on every restart.
- Renaming a group to the name it already has no longer reports that the name is in use.
- Links with quotes, backslashes or spaces open as written.
- A new notes folder on another disk or partition gets the notes copied over, instead of failing with "Invalid cross-device link".

[1.0.3]: https://github.com/MattFor/xfce4-notes-plugin/releases/tag/v1.0.3
[1.0.2]: https://github.com/MattFor/xfce4-notes-plugin/releases/tag/v1.0.2
[1.0.1]: https://github.com/MattFor/xfce4-notes-plugin/releases/tag/v1.0.1
[1.0.0]: https://github.com/MattFor/xfce4-notes-plugin/releases/tag/v1.0.0
