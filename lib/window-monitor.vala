/*
 *  Notes - panel plugin for Xfce Desktop Environment
 *  Copyright (c) 2009-2010  Mike Massonnet <mmassonnet@xfce.org>
 *  Copyright (c) 2024-2025  Arthur Demchenkov <spinal.by@gmail.com>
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

namespace Xnp {

	/*
	 * Watches one notes folder. Events are not interpreted one by one: sync tools
	 * replace files in many ways (write a temporary file and rename it, move the old
	 * copy away first, delete and create), so once the folder has been quiet for a
	 * moment the application compares the window with what is on disk.
	 */
	public class WindowMonitor : GLib.Object {

		private GLib.FileMonitor monitor;
		private uint src_settle = 0;
		private string[] renamed_from = {};
		private string[] renamed_to = {};

		/* A file was renamed inside the folder; lets a tab keep its place */
		public signal void note_renamed (string note_name, string new_name);
		/* The folder has been quiet for SETTLE_MS: compare the window with the disk */
		public signal void changed ();

		private const uint SETTLE_MS = 150;

		public WindowMonitor (GLib.File path) {
			try {
				monitor = path.monitor_directory (GLib.FileMonitorFlags.WATCH_MOVES, null);
				monitor.changed.connect (monitor_change_cb);
			}
			catch (Error e) {
				message ("Unable to create a directory monitor: %s", e.message);
			}
		}

		~WindowMonitor () {
			if (src_settle != 0)
				Source.remove (src_settle);
			if (monitor != null)
				monitor.cancel ();
		}

		private void monitor_change_cb (File file, File? other_file, FileMonitorEvent event) {
			if (event == FileMonitorEvent.RENAMED && other_file != null) {
				renamed_from += file.get_basename ();
				renamed_to += other_file.get_basename ();
			}
			settle ();
		}

		/*
		 * Called before the application changes the folder itself. Nothing is
		 * dropped: the comparison just waits until the change is complete.
		 */
		public void internal_change () {
			settle ();
		}

		private void settle () {
			if (src_settle != 0)
				Source.remove (src_settle);
			src_settle = Timeout.add (SETTLE_MS, () => {
				src_settle = 0;
				var from = renamed_from;
				var to = renamed_to;
				renamed_from = {};
				renamed_to = {};
				for (int i = 0; i < from.length; i++)
					note_renamed (from[i], to[i]);
				changed ();
				return Source.REMOVE;
			});
		}

	}

}
