/*
 *  Notes - panel plugin for Xfce Desktop Environment
 *  Copyright (c) 2024       Arthur Demchenkov <spinal.by@gmail.com>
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

	namespace FileUtils {

		public string checksum (string data) {
			return GLib.Checksum.compute_for_string (GLib.ChecksumType.SHA256, data, data.length);
		}

		public bool read_text (File file, out string text) {
			string sum;
			return read_text_sum (file, out text, out sum);
		}

		/*
		 * UTF-8 text, or legacy text converted from the locale's charset, then Windows-1252, then Latin-1.
		 * sum is the checksum of the bytes on disk, before any conversion.
		 */
		public bool read_text_sum (File file, out string text, out string sum) {
			text = "";
			sum = "";
			uint8[] data;
			try {
				/* A NUL byte in the first 4 KB means binary: a large binary file is not read further */
				var head = new uint8[4096];
				size_t head_length;
				file.read ().read_all (head, out head_length);
				for (size_t i = 0; i < head_length; i++) {
					if (head[i] == 0)
						return false;
				}
				file.load_contents (null, out data, null);
			}
			catch (GLib.Error e) {
				return false;
			}
			sum = GLib.Checksum.compute_for_data (GLib.ChecksumType.SHA256, data);

			/* A NUL byte anywhere means binary: as text, everything after it would be lost */
			unowned string raw = (string) data;
			if (raw.length != data.length)
				return false;

			if (raw.validate (data.length)) {
				text = raw.ndup (data.length);
				return true;
			}

			/* Legacy text holds no control characters but tab, line breaks, form feed and escape */
			foreach (var c in data) {
				if (c < 0x20 && c != 0x09 && c != 0x0a && c != 0x0c && c != 0x0d && c != 0x1b)
					return false;
			}

			string charset;
			string[] charsets = { "WINDOWS-1252", "ISO-8859-1" };
			if (!GLib.get_charset (out charset))
				charsets = { charset, "WINDOWS-1252", "ISO-8859-1" };
			foreach (var from in charsets) {
				try {
					text = GLib.convert (raw, data.length, "UTF-8", from);
					return true;
				}
				catch (ConvertError e) {
				}
			}
			return false;
		}

		public bool path_exists (string path) {
			return GLib.FileUtils.test (path, FileTest.EXISTS);
		}

	}

}
