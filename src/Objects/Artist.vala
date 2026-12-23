/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Objects.Artist : Object {
    public string name { get; set; default = ""; }
    public int song_count { get; set; default = 0; }
    public int album_count { get; set; default = 0; }
    public string? artwork_url { get; set; default = null; }

    public string summary {
        owned get {
            return "%s · %s".printf (
                ngettext ("%d song", "%d songs", song_count).printf (song_count),
                ngettext ("%d album", "%d albums", album_count).printf (album_count)
            );
        }
    }

    private string? _search_key = null;
    public string search_key {
        get {
            if (_search_key == null) {
                _search_key = Song.normalize (name);
            }

            return _search_key;
        }
    }
}
