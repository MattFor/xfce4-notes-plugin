/*
 *  Notes - panel plugin for Xfce Desktop Environment
 *  Copyright (c) 2009-2010  Mike Massonnet <mmassonnet@xfce.org>
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.
 *
 *  This program is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU Library General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with this program; if not, write to the Free Software
 *  Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301, USA
 */

using Gtk;
using Xfconf;

namespace Xnp {

	public class Application : GLib.Object {

		private const int SAVE_TEMP_AGE_MS = 2000;
		public string notes_path { get; set construct; }
		public string config_file { get; construct; }
		public bool system_tray_mode = false;
		public bool external_event = false;

		private SList<Xnp.Window> window_list;
		private SList<Xnp.Window> focus_order;
		private Xfconf.Channel xfconf_channel;
		private bool lock_focus_order = false;
		private uint save_config_timeout = 0;
		private string default_notes_path;
		private Xnp.Window? root_window = null;
		private Xnp.Theme theme;
		private HashTable<string, Xnp.WindowMonitor> folder_monitors = new HashTable<string, Xnp.WindowMonitor> (str_hash, str_equal);

		private bool main_instance {
			get {
				if (this.system_tray_mode) {
					return true;
				}

				Gtk.Application app = new Gtk.Application ("org.xfce.Notes", 0);
				app.activate.connect (() => {;});
				try {
					app.register ();
				} catch (GLib.Error e) {
				}

				if (app.is_remote) {
					return false;
				}

				app.run ();
				app.quit ();

				return true;
			}
		}

		private bool _skip_taskbar_hint = true;
		public bool skip_taskbar_hint {
			get {
				return this._skip_taskbar_hint;
			}
			set {
				if (this._skip_taskbar_hint == value)
					return;
				this._skip_taskbar_hint = value;
				foreach (var win in this.window_list)
					win.skip_taskbar_hint = value;
			}
		}

		public Xnp.Window? next_focus {
			get {
				if (this.lock_focus_order)
					return null;
				var win_count = this.focus_order.length ();
				if (win_count < 2)
					return null;
				var window = this.focus_order.nth_data (win_count - 2);
				return window.get_visible () ? window : null;
			}
		}

		construct {
			try {
				Xfce.posix_signal_handler_init ();
				Xfce.posix_signal_handler_set_handler(ProcessSignal.TERM, quit);
				Xfce.posix_signal_handler_set_handler(ProcessSignal.INT, quit);
			}
			catch (GLib.Error e) {
				critical ("Unable to connect to UNIX signals. %s", e.message);
			}

			try {
				Xfconf.init ();
			}
			catch (GLib.Error e) {
				critical ("%s", e.message);
			}

			xfconf_channel = new Xfconf.Channel.with_property_base ("xfce4-panel", "/plugins/notes");
			update_version ();

			theme = new Xnp.Theme ();
			update_color ();
			xfconf_channel.property_changed["/global/background-color"].connect (() => {
				update_color ();
			});

			Xfconf.property_bind (xfconf_channel, "/global/skip-taskbar-hint",
				typeof (bool), this, "skip-taskbar-hint");

			default_notes_path = "%s/notes".printf (GLib.Environment.get_user_data_dir ());
			if (notes_path == null) {
				notes_path = xfconf_channel.get_string ("/global/notes-path", default_notes_path);
			}
			xfconf_channel.property_changed["/global/notes-path"].connect (() => {
				update_notes_path ();
			});

			add_default_shortcut ();
			load_windows ();

			Gtk.Window.set_default_icon_name ("org.xfce.notes");
		}

		public Application (string config_file) {
			GLib.Object (config_file: config_file);
		}

		public Application.with_notes_path (string config_file, string notes_path) {
			GLib.Object (config_file: config_file, notes_path: notes_path);
		}

		~Application () {
			xfconf_channel = null;
			Xfconf.shutdown ();
			if (this.save_config_timeout != 0) {
				Source.remove (this.save_config_timeout);
			}
			foreach (var win in this.window_list) {
				win.destroy ();
				win = null;
			}
		}

		private void update_version () {
			var version = xfconf_channel.get_string ("/global/version", "0");
			if (version == Config.VERSION_FULL)
				return;
			if (version < "1.11") {
				try {
					var css = Xfce.resource_save_location (Xfce.ResourceType.CONFIG, "xfce4/xfce4-notes.css", false);
					var css_file = File.new_for_path (css);
					css_file.delete ();
					var old_save_location = Xfce.resource_save_location (Xfce.ResourceType.CONFIG, "xfce4/xfce4-notes.rc", false);
					var old_save_location_file = File.new_for_path (old_save_location);
					if (old_save_location_file.query_exists ()) {
						var save_location = Xfce.resource_save_location (Xfce.ResourceType.CONFIG, "xfce4/notes/xfce4-notes.rc", true);
						var save_location_file = File.new_for_path (save_location);
						old_save_location_file.move (save_location_file, FileCopyFlags.NONE);
					}
				} catch (GLib.Error e) {
				}
			}
			xfconf_channel.set_string ("/global/version", Config.VERSION_FULL);
		}

		private void update_notes_path () {
			var new_notes_path = xfconf_channel.get_string ("/global/notes-path", this.default_notes_path);
			if (this.notes_path == new_notes_path) {
				return;
			}

			/*
			 * Handle the case when panel plugin and system tray
			 * application are running at the same time
			 */
			if (!this.main_instance) {
				this.notes_path = new_notes_path;
				return;
			}

			/* A folder that already holds notes is opened as it is */
			if (has_visible_entries (new_notes_path)) {
				save_notes ();
				save_windows_configuration ();
				foreach (var win in this.window_list.copy ())
					destroy_window (win);
				this.folder_monitors.remove_all ();
				this.notes_path = new_notes_path;
				load_windows ();
				return;
			}

			/* Create/move to the new path */
			var dirname = Path.get_dirname (new_notes_path);
			if (GLib.DirUtils.create_with_parents (dirname, 0700) != 0) {
				notes_path_error (_("Unable to select directory for new notes path: %s").printf (strerror (errno)));
				return;
			}
			save_notes ();
			if (GLib.FileUtils.rename (this.notes_path, new_notes_path) != 0) {
				var rename_error = strerror (errno);
				/* rename(2) stops at a filesystem boundary: copy the notes, then remove the old folder.
				 * Never into the notes folder itself, where the copy would copy itself. */
				var target = GLib.FileUtils.test (new_notes_path, GLib.FileTest.EXISTS) ? new_notes_path : dirname;
				var old_dir = File.new_for_path (this.notes_path);
				if (File.new_for_path (new_notes_path).has_prefix (old_dir)
				    || same_filesystem (this.notes_path, target)) {
					notes_path_error (_("Unable to select directory for new notes path: %s").printf (rename_error));
					return;
				}
				SList<File> created = null;
				try {
					/* A notes folder that is a link is copied as the folder it points to */
					copy_tree (old_dir, File.new_for_path (new_notes_path), ref created, true);
				} catch (GLib.Error e) {
					/* Take back what was copied: newest first, so files go before their folders */
					foreach (var f in created) {
						try {
							f.delete ();
						} catch (GLib.Error e2) {
						}
					}
					notes_path_error (_("Unable to select directory for new notes path: %s").printf (e.message));
					return;
				}
				try {
					delete_tree (File.new_for_path (this.notes_path));
				} catch (GLib.Error e) {
					warning ("%s", e.message);
				}
			}

			this.notes_path = new_notes_path;
			foreach (var win in this.window_list)
				set_window_monitor (win);
			this.folder_monitors.remove_all ();
			watch_folders ();
		}

		private static bool same_filesystem (string a, string b) {
			try {
				var id_a = File.new_for_path (a).query_info (FileAttribute.ID_FILESYSTEM, FileQueryInfoFlags.NONE)
					.get_attribute_string (FileAttribute.ID_FILESYSTEM);
				var id_b = File.new_for_path (b).query_info (FileAttribute.ID_FILESYSTEM, FileQueryInfoFlags.NONE)
					.get_attribute_string (FileAttribute.ID_FILESYSTEM);
				return id_a == id_b;
			} catch (GLib.Error e) {
				return true;
			}
		}

		/* Every file and folder it creates goes to the front of created */
		private static void copy_tree (File src, File dest, ref SList<File> created, bool follow = false) throws GLib.Error {
			var flags = follow ? FileQueryInfoFlags.NONE : FileQueryInfoFlags.NOFOLLOW_SYMLINKS;
			if (src.query_file_type (flags) != FileType.DIRECTORY) {
				try {
					src.copy (dest, FileCopyFlags.NOFOLLOW_SYMLINKS | FileCopyFlags.ALL_METADATA);
				}
				catch (IOError.EXISTS e) {
					throw e;
				}
				catch (GLib.Error e) {
					/* A copy that fails partway can leave part of the file behind */
					try {
						dest.delete ();
					}
					catch (GLib.Error e2) {
					}
					throw e;
				}
				created.prepend (dest);
				return;
			}
			try {
				dest.make_directory ();
				created.prepend (dest);
			} catch (IOError.EXISTS e) {
			}
			var children = src.enumerate_children (FileAttribute.STANDARD_NAME, FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
			FileInfo? info;
			while ((info = children.next_file ()) != null)
				copy_tree (src.get_child (info.get_name ()), dest.get_child (info.get_name ()), ref created);
		}

		private static void delete_tree (File file) throws GLib.Error {
			if (file.query_file_type (FileQueryInfoFlags.NOFOLLOW_SYMLINKS) == FileType.DIRECTORY) {
				var children = file.enumerate_children (FileAttribute.STANDARD_NAME, FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
				FileInfo? info;
				while ((info = children.next_file ()) != null)
					delete_tree (file.get_child (info.get_name ()));
			}
			file.delete ();
		}

		/* Every folder holding notes is a window named by its path; loose files go in a window named after the notes folder */
		private void load_windows () {
			if (!GLib.FileUtils.test (this.notes_path, GLib.FileTest.IS_DIR))
				GLib.DirUtils.create_with_parents (this.notes_path, 0700);

			var groups = new SList<string> ();
			bool loose = false;
			collect_groups (this.notes_path, null, ref groups, ref loose);

			string? root_name = null;
			if (loose) {
				root_name = Path.get_basename (this.notes_path);
				while (groups.find_custom (root_name, strcmp) != null)
					root_name = _("%s (top)").printf (root_name);
				groups.prepend (root_name);
			}

			if (groups.length () == 0)
				create_window ();
			else {
				sort_groups_by_focus_order (ref groups);
				foreach (var group_name in groups)
					create_window (group_name, group_name == root_name);
			}
			watch_folders ();
		}

		private void collect_groups (string dir_path, string? prefix, ref SList<string> groups, ref bool loose) {
			try {
				var dir = Dir.open (dir_path, 0);
				string? name;
				while ((name = dir.read_name ()) != null) {
					if (name.has_prefix ("."))
						continue;
					var path = Path.build_filename (dir_path, name);
					var group = prefix == null ? name : Path.build_filename (prefix, name);
					if (GLib.FileUtils.test (path, GLib.FileTest.IS_DIR)) {
						if (prefix == null || has_note_files (path))
							groups.prepend (group);
						/* Symlinked folders are not followed, so a link loop cannot recurse forever */
						if (!GLib.FileUtils.test (path, GLib.FileTest.IS_SYMLINK))
							collect_groups (path, group, ref groups, ref loose);
					}
					else if (prefix == null && GLib.FileUtils.test (path, GLib.FileTest.IS_REGULAR)) {
						loose = true;
					}
				}
			}
			catch (FileError e) {
			}
		}

		private bool has_note_files (string dir_path) {
			try {
				var dir = Dir.open (dir_path, 0);
				string? name;
				while ((name = dir.read_name ()) != null) {
					if (!name.has_prefix (".") && GLib.FileUtils.test (Path.build_filename (dir_path, name), GLib.FileTest.IS_REGULAR))
						return true;
				}
			}
			catch (FileError e) {
			}
			return false;
		}

		private bool has_visible_entries (string dir_path) {
			try {
				var dir = Dir.open (dir_path, 0);
				string? name;
				while ((name = dir.read_name ()) != null) {
					if (!name.has_prefix ("."))
						return true;
				}
			}
			catch (FileError e) {
			}
			return false;
		}

		/* The root window holds the loose files of the notes folder itself */
		public string window_dir (Xnp.Window window) {
			return window == this.root_window ? this.notes_path : Path.build_filename (this.notes_path, window.name);
		}

		/* Binds Super+N to show/hide the notes once, unless xfce4-popup-notes already has a key */
		private void add_default_shortcut () {
			if (xfconf_channel.get_bool ("/global/shortcut-added", false))
				return;
			xfconf_channel.set_bool ("/global/shortcut-added", true);

			var shortcuts = new Xfconf.Channel ("xfce4-keyboard-shortcuts");
			var custom = shortcuts.get_properties ("/commands/custom");
			bool bound = false;
			bool taken = false;
			if (custom != null) {
				custom.foreach ((key, val) => {
					if (val != null && val.holds (typeof (string)) && val.get_string () == "xfce4-popup-notes")
						bound = true;
					if (key.down () == "/commands/custom/<super>n")
						taken = true;
				});
			}
			if (!bound && !taken)
				shortcuts.set_string ("/commands/custom/<Super>n", "xfce4-popup-notes");
		}

		private void notes_path_error (string message) {
			var error_dialog = new Gtk.MessageDialog (null, 0, Gtk.MessageType.ERROR, Gtk.ButtonsType.CLOSE, _("Notes path is unacceptable"));
			error_dialog.format_secondary_text ("%s", message);
			error_dialog.icon_name = "dialog-error";
			error_dialog.title = _("Error");
			error_dialog.run ();
			error_dialog.destroy ();
			if (this.notes_path == this.default_notes_path) {
				xfconf_channel.reset_property ("/global/notes-path", false);
			} else {
				xfconf_channel.set_string ("/global/notes-path", this.notes_path);
			}
		}

		private void update_color () {
			string color = xfconf_channel.get_string ("/global/background-color", "#F7EB96");
			if (color == "GTK+")
				theme.use_gtk_style ();
			else
				theme.use_color (color);
		}

		/**
		 * sort_groups_by_focus_order:
		 *
		 * Sort groups by last memorized windows focus order.
		 */
		private void sort_groups_by_focus_order (ref SList<string> groups) {
			try {
				var last_focus_order = new SList<string> ();
				var keyfile = new GLib.KeyFile ();
				unowned SList<string> entry;
				keyfile.load_from_file (this.config_file, GLib.KeyFileFlags.NONE);
				foreach (var name in keyfile.get_groups ()) {
					last_focus_order.prepend (name);
				}
				foreach (var name in last_focus_order) {
					if ((entry = groups.find_custom (name, (a, b) => { return strcmp (config_group (a), b); })) != null) {
						groups.prepend (entry.data);
						groups.remove_link (entry);
					}
				}
			}
			catch (GLib.Error e) {
			}
		}

		/* GKeyFile refuses [ and ] in group names, and a folder may have them */
		private static string config_group (string window_name) {
			/* A key file group cannot hold [ ] or control characters. Such a name, or one that looks
			 * escaped already, is percent-escaped, % included: no two names share a group, and every
			 * other name keeps its group as it was. */
			bool plain = true;
			for (int i = 0; i < window_name.length && plain; i++) {
				char c = window_name[i];
				if (c == '[' || c == ']' || (c >= 0 && c < 0x20) || c == 0x7f
				    || (c == '%' && i + 2 < window_name.length
				        && window_name[i + 1].isxdigit () && window_name[i + 2].isxdigit ()))
					plain = false;
			}
			if (plain)
				return window_name;

			var group = new StringBuilder ();
			for (int i = 0; i < window_name.length; i++) {
				char c = window_name[i];
				if (c == '%' || c == '[' || c == ']' || (c >= 0 && c < 0x20) || c == 0x7f)
					group.append_printf ("%%%02X", (uchar) c);
				else
					group.append_c (c);
			}
			return group.str;
		}

		public void quit () {
			// Save notes before leaving the main loop since it works with GObject signals
			save_notes ();
			save_windows_configuration ();
			Gtk.main_quit ();
		}

		/*
		 * Window management
		 */

		/**
		 * create_window:
		 *
		 * Creates a new Xnp.Window and stores it inside window_list.
		 * If a name is given, it assumes it can load existing notes.
		 */
		public Xnp.Window? create_window (string? name = null, bool root = false, bool show_new = true) {
			var window = new Xnp.Window (this);
			if (root)
				this.root_window = window;

			/* Default settings */
			if (name == null) {
				window.above = xfconf_channel.get_bool ("/new-window/always-on-top", false);
				window.sticky = xfconf_channel.get_bool ("/new-window/sticky", true);
				int width = xfconf_channel.get_int ("/new-window/width", 0);
				int height = xfconf_channel.get_int ("/new-window/height", 0);
				if (width > 0 && height > 0) {
					window.resize (width, height);
				}
			}

			/* Set window name */
			if (name == null) {
				string window_name = _("Notes");
				/* Count on until a name is free: windows and folders both take names */
				for (int id = 1; ; id++) {
					if (id > 1) {
						window_name = _("Notes %d").printf (id);
					}
					/* A folder that exists already, for example one a sync tool just added, is not taken over */
					var path = Path.build_filename (this.notes_path, window_name);
					if (!window_name_exists (window_name)
					    && !GLib.FileUtils.test (path, GLib.FileTest.EXISTS)
					    && !GLib.FileUtils.test (path, GLib.FileTest.IS_SYMLINK)) {
						break;
					}
				}
				window.name = window_name;
			}
			else {
				window.name = name;
			}

			/* Add to window_list */
			this.window_list.insert_sorted (window, (GLib.CompareFunc)window.compare_func);
			this.focus_order.append (window);

			/* Insert initial notes */
			string window_path = window_dir (window);
			if (name == null || !GLib.FileUtils.test (window_path, GLib.FileTest.IS_DIR)) {
				try {
					GLib.DirUtils.create_with_parents (window_path, 0700);
					string note_path = "%s/%s".printf (window_path, _("Note %d").printf (1));
					GLib.FileUtils.set_contents_full (note_path, "", -1,
						GLib.FileSetContentsFlags.CONSISTENT | GLib.FileSetContentsFlags.DURABLE,
						0600);
					this.load_window_data (window, show_new);
				}
				catch (FileError e) {
					window.popup_error (e.message);
					destroy_window (window);
					return null;
				}
			}
			else {
				this.load_window_data (window, show_new);
			}

			/* Window monitor */
			set_window_monitor (window);

			/* Global settings */
			Xfconf.property_bind (xfconf_channel, "/global/tabs-position",
				typeof (int), window, "tabs-position");

			window.skip_taskbar_hint = this.skip_taskbar_hint;

			/* Connect signals */
			window.action.connect ((win, action) => {
				if (action == "hide") {
					if (this.lock_focus_order)
						return;
					int hidden_windows = 0;
					foreach (var w in this.focus_order) {
						if (!w.get_visible ()) {
							hidden_windows++;
						}
					}
					this.focus_order.remove (window);
					this.focus_order.insert (window, hidden_windows - 1);
				}
				else if (action == "rename") {
					rename_window (win);
				}
				else if (action == "delete") {
					delete_window (win);
				}
				else if (action == "create-new-window") {
					var new_win = create_window ();
					if (new_win == null)
						return;
					new_win.show ();
				}
				else if (action == "properties") {
					open_settings_dialog ();
				}
				else if (action == "about") {
					open_about_dialog ();
				}
			});
			window.save_data.connect ((win, note) => {
				win.monitor.internal_change ();
				save_note (win, note);
			});
			window.note_inserted.connect ((win, note) => {
				if (external_event) return;
				Xfconf.property_bind (xfconf_channel, "/global/font-description",
					typeof (string), note.text_view, "font");

				try {
					note.backed = false;
					win.monitor.internal_change ();
					var file = File.new_build_filename (window_dir (win), note.name);
					file.create (FileCreateFlags.NONE);
					/* Known as ours: typing before the folder settles is no conflict */
					note.disk_sum = Xnp.FileUtils.checksum ("");
					note.backed = true;
				}
				catch (GLib.Error e) {
					win.popup_error (e.message);
				}
			});
			window.note_deleted.connect ((win, note) => {
				try {
					var file = File.new_build_filename (window_dir (win), note.name);
					win.monitor.internal_change ();
					file.delete ();
					note.backed = false;
				}
				catch (GLib.Error e) {
					win.popup_error (e.message);
				}
			});
			window.note_renamed.connect ((win, note, name) => {
				if (!name_is_valid (name)) {
					return;
				}
				try {
					var file = File.new_build_filename (window_dir (win), note.name);
					win.monitor.internal_change ();
					file.set_display_name (name);
					note.name = name;
				}
				catch (GLib.Error e) {
					win.popup_error (e.message);
				}
			});
			/*
			 * When working in system tray mode, save windows configuration
			 * two seconds after going to the background
			 */
			window.notify["is-active"].connect (() => {
				if (this.save_config_timeout > 0) {
					Source.remove (this.save_config_timeout);
					this.save_config_timeout = 0;
				}

				if (window.is_active) {
					this.focus_order.remove (window);
					this.focus_order.append (window);
				}
				else if (this.system_tray_mode) {
					this.save_config_timeout = Timeout.add_seconds (2, save_windows_configuration);
				}
			});
			/* Handle exchange of tabs between windows */
			window.note_moved.connect ((to_win, from_win, note) => {
				try {
					var from_file = File.new_build_filename (window_dir (from_win), note.name);
					var to_file = File.new_build_filename (window_dir (to_win), note.name);
					from_win.monitor.internal_change ();
					to_win.monitor.internal_change ();
					from_file.move (to_file, FileCopyFlags.NONE);
					var tab_evbox = from_win.get_tab_evbox (note);
					from_win.disconnect_note_signals (note, tab_evbox);
					to_win.connect_note_signals (note, tab_evbox);
					return true;
				}
				catch (GLib.Error e) {
					to_win.popup_error (e.message);
					return false;
				}
			});

			return window;
		}

		/**
		 * load_window_data:
		 *
		 * Load existing notes and configuration inside the window.
		 */
		private void load_window_data (Xnp.Window window, bool show_new = true) {
			/* Load notes */
			string name;
			string path = window_dir (window);
			try {
				var dir = GLib.Dir.open (path, 0);
				while ((name = dir.read_name ()) != null) {
					if (GLib.FileUtils.test (Path.build_filename (path, name), GLib.FileTest.IS_REGULAR))
						load_note (window, name);
				}
			}
			catch (FileError e) {
			}

			/* Load window configuration */
			var keyfile = new GLib.KeyFile ();
			try {
				keyfile.load_from_file (config_file, GLib.KeyFileFlags.NONE);
				var group = config_group (window.name);
				int winx = keyfile.get_integer (group, "PosX");
				int winy = keyfile.get_integer (group, "PosY");
				int width = keyfile.get_integer (group, "Width");
				int height = keyfile.get_integer (group, "Height");
				string[] tabs_order = keyfile.get_string_list (group, "TabsOrder");
				int last_page = keyfile.get_integer (group, "LastTab");
				bool above = keyfile.get_boolean (group, "Above");
				bool sticky = keyfile.get_boolean (group, "Sticky");
				double opacity = 1 - (double)keyfile.get_integer (group, "Transparency") / 100;
				bool visible = keyfile.get_boolean (group, "Visible");

				window.move (winx, winy);
				window.resize (width, height);
				for (int i = 0; i < tabs_order.length; i++)
					window.move_note (tabs_order[i], i);
				window.set_current_page (last_page);
				window.above = above;
				window.sticky = sticky;
				window.opacity = opacity;
				if (visible)
					window.show ();
			}
			catch (GLib.Error e) {
				window.above = xfconf_channel.get_bool ("/new-window/always-on-top", false);
				window.sticky = xfconf_channel.get_bool ("/new-window/sticky", true);
				int width = xfconf_channel.get_int ("/new-window/width", 0);
				int height = xfconf_channel.get_int ("/new-window/height", 0);
				if (width > 0 && height > 0) {
					window.resize (width, height);
				}
				if (show_new)
					window.show ();
			}
		}

		/**
		 * load_note:
		 *
		 * Load existing note to the window.
		 */
		private void load_note (Xnp.Window window, string note_name) {
			if (note_name.has_prefix ("."))
				return;
			string contents, sum;
			var file = File.new_build_filename (window_dir (window), note_name);
			if (Xnp.FileUtils.read_text_sum (file, out contents, out sum)) {
				var note = window.insert_note (note_name);
				note.text = contents;
				note.disk_sum = sum;
				Xfconf.property_bind (xfconf_channel, "/global/font-description",
						      typeof (string), note.text_view, "font");
				note.backed = true;
			}
		}

		/*
		 * reconcile_window:
		 *
		 * Brings the window in line with its folder once the folder is quiet:
		 * new files become tabs, changed files reload, removed files close.
		 * Comparing with the disk, instead of reading each monitor event, also
		 * covers sync tools that move the old copy away before they rename the
		 * new one into place.
		 */
		private void reconcile_window (Xnp.Window window) {
			if (this.window_list.find (window) == null)
				return;
			var path = window_dir (window);
			var on_disk = new GenericSet<string> (str_hash, str_equal);
			string[] new_names = {};
			bool look_again = false;
			try {
				var dir = Dir.open (path, 0);
				string? name;
				while ((name = dir.read_name ()) != null) {
					if (name.has_prefix (".")
					    || !GLib.FileUtils.test (Path.build_filename (path, name), GLib.FileTest.IS_REGULAR))
						continue;
					on_disk.add (name);
					if (window.note_name_exists (name))
						continue;
					/* A save in progress is no new note: look again once it is renamed into place */
					if (is_save_temp (window, name) && is_recent (Path.build_filename (path, name))) {
						look_again = true;
						continue;
					}
					new_names += name;
				}
			}
			catch (FileError e) {
				/* The folder is gone: every note in it is gone too */
			}

			foreach (var note_name in window.get_note_names ()) {
				var note = window.find_note_by_name (note_name);
				if (note == null)
					continue;
				/* A file that is no longer text is handled like a removed one */
				if (on_disk.contains (note_name) && refresh_note (window, note))
					continue;
				/* Unsaved typing wins: the pending save writes the file back */
				if (note.dirty)
					continue;
				window.externally_removed (note_name);
				/* Closing the last note can delete the window */
				if (this.window_list.find (window) == null)
					return;
			}

			GLib.qsort_with_data<string> (new_names, sizeof (string), (a, b) => { return strcmp (a, b); });
			foreach (var name in new_names) {
				external_event = true;
				load_note (window, name);
				external_event = false;
			}

			if (look_again) {
				GLib.Timeout.add (SAVE_TEMP_AGE_MS + 100, () => {
					reconcile_window (window);
					return GLib.Source.REMOVE;
				});
			}
		}

		/* Written within the last SAVE_TEMP_AGE_MS: a save temp lives for less */
		private static bool is_recent (string path) {
			try {
				var info = File.new_for_path (path).query_info (FileAttribute.TIME_MODIFIED + "," + FileAttribute.TIME_MODIFIED_USEC,
					FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
				var modified = info.get_modification_date_time ();
				if (modified == null)
					return false;
				var age = new DateTime.now_utc ().difference (modified);
				return age >= 0 && age < SAVE_TEMP_AGE_MS * TimeSpan.MILLISECOND;
			}
			catch (GLib.Error e) {
				return false;
			}
		}

		/*
		 * refresh_note:
		 *
		 * Reloads a note another program changed. If the note also has
		 * unsaved changes, the file's version is kept as a note of its own
		 * and the pending save writes ours: no side is lost.
		 */
		private bool refresh_note (Xnp.Window window, Xnp.Note note) {
			string contents, sum;
			var file = File.new_build_filename (window_dir (window), note.name);
			if (!Xnp.FileUtils.read_text_sum (file, out contents, out sum))
				return false;
			if (sum == note.disk_sum)
				return true;

			if (note.dirty) {
				/* The copy holds the file's own bytes, not the text converted from them */
				uint8[] raw;
				try {
					GLib.FileUtils.get_data (file.get_path (), out raw);
				}
				catch (FileError e) {
					raw = contents.data;
				}
				keep_conflict_copy (window, note.name, raw);
				note.disk_sum = sum;
				return true;
			}

			var adjustment = note.adjustment;
			var cursor = note.cursor;
			external_event = true;
			note.text = contents;
			external_event = false;
			note.cursor = cursor;
			note.adjustment = adjustment;
			note.disk_sum = sum;
			note.backed = true;
			return true;
		}

		/* Saves the other side of a conflict next to the note, as "Name (conflict 2026-12-12 171510)" */
		private void keep_conflict_copy (Xnp.Window window, string note_name, uint8[] contents) {
			var stamp = new DateTime.now_local ().format ("%Y-%m-%d %H%M%S");
			var base_name = _("%s (conflict %s)").printf (note_name, stamp);
			var name = base_name;
			for (int i = 2; window.note_name_exists (name) || window.note_file_exists (name); i++)
				name = "%s %d".printf (base_name, i);
			try {
				/* Byte for byte: the file may hold anything */
				GLib.FileUtils.set_contents_full (Path.build_filename (window_dir (window), name), (string) contents, contents.length,
					GLib.FileSetContentsFlags.CONSISTENT | GLib.FileSetContentsFlags.DURABLE, 0600);
			}
			catch (FileError e) {
				warning ("Unable to keep the conflicting copy of '%s': %s", note_name, e.message);
			}
		}

		/* g_file_set_contents () writes "<note>.XXXXXX" next to the note before renaming it into place */
		private bool is_save_temp (Xnp.Window window, string name) {
			MatchInfo info;
			if (!/^(.+)\.[A-Za-z0-9]{6}\z/.match (name, 0, out info))
				return false;
			return window.note_name_exists (info.fetch (1));
		}

		/**
		 * save_windows_configuration:
		 *
		 * Save window configuration inside rc file.
		 */
		public bool save_windows_configuration () {
			var keyfile = new GLib.KeyFile ();
			string old_contents;
			try {
				GLib.FileUtils.get_contents (config_file, out old_contents);
			}
			catch (FileError e) {
			}
			try {
				foreach (var win in this.focus_order) {
					int winx, winy, width, height;
					win.get_geometry (out winx, out winy, out width, out height);
					string[] tabs_order = win.get_note_names ();
					int last_page = win.get_current_page ();
					/* GTK keeps the opacity in 1/255 steps: truncating can lose a point each time it is read and saved */
					int transparency = (int) ((1 - win.opacity) * 100 + 0.5);
					var group = config_group (win.name);
					bool visible = win.get_visible ();

					keyfile.set_integer (group, "PosX", winx);
					keyfile.set_integer (group, "PosY", winy);
					keyfile.set_integer (group, "Width", width);
					keyfile.set_integer (group, "Height", height);
					keyfile.set_string_list (group, "TabsOrder", tabs_order);
					keyfile.set_integer (group, "LastTab", last_page);
					keyfile.set_boolean (group, "Above", win.above);
					keyfile.set_boolean (group, "Sticky", win.sticky);
					keyfile.set_double (group, "Transparency", transparency);
					keyfile.set_boolean (group, "Visible", visible);
				}
				string contents = keyfile.to_data (null);
				if (contents != old_contents)
					GLib.FileUtils.set_contents_full (config_file, contents, -1,
						GLib.FileSetContentsFlags.CONSISTENT | GLib.FileSetContentsFlags.DURABLE,
						0600);
			}
			catch (FileError e) {
				message ("Unable to save window configuration from %s: %s", config_file, e.message);
			}
			if (this.save_config_timeout > 0) {
				Source.remove (this.save_config_timeout);
				this.save_config_timeout = 0;
			}
			return false;
		}

		/**
		 * save_notes:
		 *
		 * Save the contents of every existing notes.
		 */
		public void save_notes () {
			foreach (var win in this.window_list) {
				win.save_notes ();
			}
		}

		/**
		 * save_note:
		 *
		 * Save the contents of the given note.
		 */
		private void save_note (Xnp.Window window, Xnp.Note note) {
			string path = Path.build_filename (window_dir (window), note.name);
			uint8[]? old_data = null;
			string? old_sum = null;
			try {
				GLib.FileUtils.get_data (path, out old_data);
				old_sum = GLib.Checksum.compute_for_data (GLib.ChecksumType.SHA256, old_data);
			}
			catch (FileError e) {
			}
			try {
				string contents = note.text;
				if (Xnp.FileUtils.checksum (contents) != old_sum) {
					/* The file changed on disk since we last read it and that was not seen yet: keep it */
					if (old_sum != null && note.disk_sum != null && old_sum != note.disk_sum)
						keep_conflict_copy (window, note.name, old_data);
					GLib.FileUtils.set_contents_full (path, contents, -1,
						GLib.FileSetContentsFlags.CONSISTENT | GLib.FileSetContentsFlags.DURABLE,
						0600);
				}
				note.disk_sum = Xnp.FileUtils.checksum (contents);
				note.dirty = false;
				note.backed = true;
			}
			catch (FileError e) {
				window.popup_error (e.message);
			}
		}

		/**
		 * rename_window:
		 *
		 * Rename the window.
		 */
		private void rename_window (Xnp.Window window) {
			if (window == this.root_window) {
				window.popup_error (_("This group is the notes folder itself, rename the folder instead"));
				return;
			}
			var parent = Path.get_dirname (window.name);
			var dialog = new Gtk.Dialog.with_buttons (_("Rename group"), window,
					Gtk.DialogFlags.DESTROY_WITH_PARENT,
					"gtk-cancel", Gtk.ResponseType.CANCEL, "gtk-ok", Gtk.ResponseType.OK);
			Gtk.Box content_area = (Gtk.Box)dialog.get_content_area ();
			dialog.set_default_response (Gtk.ResponseType.OK);
			dialog.resizable = false;
			dialog.icon_name = "document-edit";
			dialog.border_width = 4;

			var entry = new Gtk.Entry ();
			entry.text = Path.get_basename (window.name);
			entry.activates_default = true;
			content_area.add (entry);
			content_area.show_all ();

			int res = dialog.run ();
			window.dialog_hide (dialog);
			if (res == Gtk.ResponseType.OK) {
				weak string base_name = entry.text;
				string name = parent == "." ? base_name : Path.build_filename (parent, base_name);
				if (name == window.name) {
					/* Unchanged */
				}
				else if (window_name_exists (name)) {
					window.popup_error (_("The name %s is already in use").printf (name));
				}
				else {
					if (!name_is_valid (base_name)) {
						dialog.destroy ();
						return;
					}
					try {
						var group_dir = File.new_for_path (window_dir (window));
						group_dir.set_display_name (base_name);
						var old_prefix = window.name + "/";
						window.name = name;
						/* Windows of subfolders move with their parent */
						foreach (var win in this.window_list) {
							if (win.name.has_prefix (old_prefix)) {
								win.name = name + "/" + win.name.substring (old_prefix.length);
								set_window_monitor (win);
							}
						}
						this.window_list.sort ((GLib.CompareFunc)window.compare_func);

						set_window_monitor (window);
					} catch (GLib.Error e) {
						window.popup_error (e.message);
					}
				}
			}
			dialog.destroy ();
		}

		/**
		 * delete_window:
		 *
		 * Delete the window.
		 */
		private void delete_window (Xnp.Window window) {
			if (!window.empty) {
				var dialog = new Gtk.MessageDialog (window, Gtk.DialogFlags.DESTROY_WITH_PARENT,
						Gtk.MessageType.QUESTION, Gtk.ButtonsType.YES_NO, _("Are you sure you want to delete this group?"));
				dialog.icon_name = "edit-delete";
				dialog.title = window.name;
				int res = dialog.run ();
				window.dialog_destroy (dialog);
				if (res != Gtk.ResponseType.YES)
					return;
			}

			string name;
			var path = File.new_for_path (window_dir (window));
			if (path.query_exists ()) {
				try {
					window.monitor.internal_change ();
					var dir = GLib.Dir.open (path.get_path (), 0);
					name = dir.read_name ();
					if (window.n_pages == 0) {
						/* From the user's point of view, it looks like the directory is empty.
						   So we don't want to delete any files here, as this is not expected
						   behavior. */
						if (name != null || window == this.root_window) {
							return;
						}
						path.delete ();
					} else if (window == this.root_window) {
						/* The notes folder itself stays, only its loose notes go */
						foreach (var note_name in window.get_note_names ())
							path.get_child (note_name).delete ();
					} else {
						/* The user clearly wants to delete a group of notes; subfolders are groups of their own */
						bool has_subfolder = false;
						if (name != null) {
							do {
								var child = path.get_child (name);
								if (GLib.FileUtils.test (child.get_path (), GLib.FileTest.IS_DIR))
									has_subfolder = true;
								else
									child.delete ();
							} while ((name = dir.read_name ()) != null);
						}
						if (!has_subfolder)
							path.delete ();
					}
				}
				catch (GLib.Error e) {
					window.popup_error (e.message);
					name = window.name;
					bool root = window == this.root_window;
					destroy_window (window);
					var win = create_window (name, root);
					if (win != null)
						win.show ();
					return;
				}
			}

			if (this.window_list.length () < 2) {
				destroy_window (window);
				var new_win = create_window ();
				if (new_win != null)
					new_win.show ();
			} else {
				var new_focus = this.next_focus;
				if (new_focus != null) {
					new_focus.skip_taskbar_hint = false;
					destroy_window (window);
					new_focus.skip_taskbar_hint = this.skip_taskbar_hint;
				} else {
					destroy_window (window);
				}
			}
		}

		/**
		 * destroy_window:
		 *
		 * Destroy window and forget it exists.
		 */
		private void destroy_window (Xnp.Window window) {
			if (window == this.root_window)
				this.root_window = null;
			this.window_list.remove (window);
			this.focus_order.remove (window);
			/* The monitor's handlers hold the window: drop it, or both live on and keep watching */
			window.monitor = null;
			window.destroy ();
		}

		/**
		 * get_window_list:
		 *
		 * Get the window_list property value.
		 */
		public unowned SList<Xnp.Window> get_window_list () {
			return window_list;
		}

		/*
		 * Window monitor management
		 */

		/**
		 * set_window_monitor:
		 *
		 * Creates an Xnp.WindowMonitor object and stores it inside window.
		 */
		private void set_window_monitor (Xnp.Window window) {
			var path = File.new_for_path (window_dir (window));
			window.monitor = new Xnp.WindowMonitor (path);

			/* A plain rename keeps the tab where it is; everything else is settled by reconcile_window */
			window.monitor.note_renamed.connect ((note_name, new_name) => {
				if (this.window_list.find (window) == null)
					return;
				if (window.note_name_exists (note_name) && !window.note_name_exists (new_name)
				    && !window.note_file_exists (note_name) && !new_name.has_prefix (".")
				    && GLib.FileUtils.test (Path.build_filename (window_dir (window), new_name), GLib.FileTest.IS_REGULAR))
					window.rename_note (note_name, new_name);
			});

			window.monitor.changed.connect (() => {
				reconcile_window (window);
			});
		}

		/*
		 * rescan_groups:
		 *
		 * Opens a window, hidden, for each folder with notes that another
		 * program (a sync tool, a file manager) added since the notes were
		 * loaded, and keeps a monitor on every folder so the next one is seen.
		 */
		private void rescan_groups () {
			if (!GLib.FileUtils.test (this.notes_path, GLib.FileTest.IS_DIR))
				return;
			var groups = new SList<string> ();
			bool loose = false;
			collect_groups (this.notes_path, null, ref groups, ref loose);
			groups.reverse ();
			foreach (var group_name in groups) {
				if (!window_name_exists (group_name)
				    && has_note_files (Path.build_filename (this.notes_path, group_name)))
					create_window (group_name, false, false);
			}
			if (loose && this.root_window == null) {
				var root_name = Path.get_basename (this.notes_path);
				while (window_name_exists (root_name))
					root_name = _("%s (top)").printf (root_name);
				create_window (root_name, true, false);
			}
			watch_folders ();
		}

		/* One monitor per folder of the tree; windows watch their own notes */
		private void watch_folders () {
			var seen = new GenericSet<string> (str_hash, str_equal);
			watch_folder (this.notes_path, seen);
			string[] gone = {};
			foreach (var dir_path in this.folder_monitors.get_keys ()) {
				if (!seen.contains (dir_path))
					gone += dir_path;
			}
			foreach (var dir_path in gone)
				this.folder_monitors.remove (dir_path);
		}

		private void watch_folder (string dir_path, GenericSet<string> seen) {
			seen.add (dir_path);
			if (!this.folder_monitors.contains (dir_path)) {
				var monitor = new Xnp.WindowMonitor (File.new_for_path (dir_path));
				monitor.changed.connect (rescan_groups);
				this.folder_monitors.insert (dir_path, monitor);
			}
			try {
				var dir = Dir.open (dir_path, 0);
				string? name;
				while ((name = dir.read_name ()) != null) {
					var path = Path.build_filename (dir_path, name);
					if (!name.has_prefix (".") && GLib.FileUtils.test (path, GLib.FileTest.IS_DIR)
					    && !GLib.FileUtils.test (path, GLib.FileTest.IS_SYMLINK))
						watch_folder (path, seen);
				}
			}
			catch (FileError e) {
			}
		}

		/*
		 * Utility functions
		 */

		/**
		 * window_name_exists:
		 *
		 * Verify if the given name already exists in the window list.
		 */
		private bool window_name_exists (string name) {
			foreach (var win in this.window_list) {
				if (win.name == name) {
					return true;
				}
			}
			return false;
		}

		/**
		 * name_is_valid:
		 *
		 * Verify if the given name is valid for window and notes.
		 */
		private bool name_is_valid (string name) {
			if (name.has_prefix (".")) {
				/* Hidden names are skipped when the notes are read: the note or group would vanish */
				var dot_dialog = new Gtk.MessageDialog (null, 0,
					Gtk.MessageType.ERROR, Gtk.ButtonsType.CLOSE, _("The name \"%s\" is invalid."), name);
				dot_dialog.format_secondary_text (_("A name cannot start with a dot."));
				dot_dialog.icon_name = "dialog-error";
				dot_dialog.title = _("Error");
				dot_dialog.run ();
				dot_dialog.destroy ();
				return false;
			}
			bool res = GLib.Regex.match_simple ("^[^*|/\\:\"<>?]+$", name);
			if (!res) {
				var error_dialog = new Gtk.MessageDialog (null, 0,
					Gtk.MessageType.ERROR, Gtk.ButtonsType.CLOSE, _("The name \"%s\" is invalid."), name);
				error_dialog.format_secondary_markup (_("The invalid characters are: %s").printf ("<tt>*|/\\:\"&lt;&gt;?</tt>"));
				error_dialog.icon_name = "dialog-error";
				error_dialog.title = _("Error");
				error_dialog.run ();
				error_dialog.destroy ();
			}
			return res;
		}

		/**
		 * show_hide_notes:
		 *
		 * Show all the notes or hide them if they are all shown.
		 * With raise, unfocused visible notes are raised instead of hidden.
		 */
		public void show_hide_notes (bool raise = true) {
			bool invisible_found = false;
			bool visible_found = false;
			bool active_found = false;
			foreach (var win in this.window_list) {
				if (win.is_active) {
					active_found = true;
				}
				if (!win.get_visible ()) {
					invisible_found = true;
				}
				else {
					visible_found = true;
				}
			}

			if (raise && !active_found && visible_found) {
				present_windows ();
			}
			else if (invisible_found) {
				show_windows ();
			}
			else {
				hide_windows ();
			}
		}

		/**
		 * present_windows:
		 *
		 * Present visible notes windows.
		 */
		private void present_windows () {
			foreach (var win in this.focus_order) {
				if (win.get_visible ()) {
					win.present ();
				}
			}
		}

		/**
		 * show_windows:
		 *
		 * Show all notes windows.
		 */
		private void show_windows () {
			var focus = this.focus_order.last ().data;
			foreach (var win in this.focus_order) {
				if (win != focus) {
					win.focus_on_map = false;
					win.show ();
					win.focus_on_map = true;
				} else {
					win.show ();
					win.present ();
				}
			}
		}

		/**
		 * hide_windows:
		 *
		 * Hide all notes windows.
		 */
		private void hide_windows () {
			this.lock_focus_order = true;
			foreach (var win in this.focus_order.copy ()) {
				win.hide ();
			}
			this.lock_focus_order = false;
		}

		/**
		 * open_settings_dialog:
		 *
		 * Open the settings dialog.
		 */
		public void open_settings_dialog () {
			try {
				GLib.Process.spawn_command_line_async ("xfce4-notes-settings");
			}
			catch (GLib.Error e) {
				var error_dialog = new Gtk.MessageDialog (null, Gtk.DialogFlags.DESTROY_WITH_PARENT,
						Gtk.MessageType.ERROR, Gtk.ButtonsType.CLOSE, _("Unable to open the settings dialog"));
				error_dialog.format_secondary_text ("%s", e.message);
				error_dialog.icon_name = "dialog-error";
				error_dialog.title = _("Error");
				error_dialog.run ();
				error_dialog.destroy ();
			}
		}

		/**
		 * open_about_dialog:
		 *
		 * Open the about dialog.
		 */
		public void open_about_dialog () {
			string[] authors = {
					"© 2003 Jakob Henriksson",
					"© 2006 Mike Massonnet",
					"© 2023 Arthur Demchenkov",
					null
				};

#if HAVE_LIBXFCE4PANEL_4_21_4
			Xfce.panel_gtk_show_about_dialog (
#else
			Gtk.show_about_dialog (null,
#endif
				"program-name", _("Notes"),
				"logo-icon-name", "org.xfce.notes.logo",
				"comments", _("Ideal for your quick notes"),
				"version", Config.VERSION_FULL,
				"copyright", "Copyright © 2003-" + Config.COPYRIGHT_YEAR + " The Xfce development team",
				"license", Xfce.get_license_text (Xfce.LicenseTextType.GPL),
				"website", "https://docs.xfce.org/panel-plugins/xfce4-notes-plugin",
				"authors", authors,
				"translator-credits", _("translator-credits"),
				null);
		}

		/**
		 * context_menu:
		 *
		 * Provides a GtkMenu to be used for right click context menus
		 * like in trayicons. Its items are destroyed/refreshed every
		 * time the menu is shown.
		 */
		public Gtk.Menu context_menu () {
			var menu = new Gtk.Menu ();

			menu.show.connect (() => {
				// Clean up menu
				menu.@foreach ((w) => {
					w.destroy ();
				});

				// Add fresh items
				foreach (var win in this.window_list) {
					var mi = new Gtk.MenuItem.with_label (win.name);
					mi.set_data ("window", (void*)win);
					mi.activate.connect ((i) => {
						// Jump to win
						var w = i.get_data<Xnp.Window> ("window");
						w.present ();
					});
					menu.insert (mi as Gtk.Widget, -1);
				}

				// New group menu item
				var mi_sep = new Gtk.SeparatorMenuItem ();
				menu.insert (mi_sep as Gtk.Widget, -1);
				var mi_add = new Gtk.ImageMenuItem.with_mnemonic (_("_Add a new group"));
				mi_add.activate.connect (() => {
					var new_win = create_window ();
					if (new_win != null)
						new_win.show ();
				});
				var image = new Gtk.Image.from_icon_name ("list-add", Gtk.IconSize.MENU);
				mi_add.set_image (image);
				menu.insert (mi_add as Gtk.Widget, -1);

				// Show all items
				menu.show_all ();
			});

			return menu;
		}

	}

}

/*static int main (string[] args) {
	Gtk.init (ref args);
	var app = new Xnp.Application ("/tmp/notes-conf.rc");
	Gtk.main ();
	app.unref ();
	return 0;
}*/

