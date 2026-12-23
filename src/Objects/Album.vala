/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Objects.Album : Object {
    public string title { get; set; default = ""; }
    public string artist { get; set; default = ""; }
    public int song_count { get; set; default = 0; }
    public string? artwork_url { get; set; default = null; }
    public string? date_added { get; set; default = null; }
    public string? release_date { get; set; default = null; }
    public int64 duration_ms { get; set; default = 0; }

    // releaseDate is YYYY-MM-DD, or just YYYY for some albums.
    public string? year {
        owned get {
            return release_date != null && release_date.length >= 4 ? release_date.substring (0, 4) : null;
        }
    }

    public string songs_text {
        owned get {
            return ngettext ("%d song", "%d songs", song_count).printf (song_count);
        }
    }

    public string summary {
        owned get {
            int minutes = (int) ((duration_ms + 30000) / 60000);
            string text = "%s · %s".printf (songs_text, ngettext ("%d min", "%d min", minutes).printf (minutes));
            return year != null ? "%s · %s".printf (year, text) : text;
        }
    }

    private string? _search_key = null;
    public string search_key {
        get {
            if (_search_key == null) {
                _search_key = Song.normalize ("%s %s".printf (title, artist));
            }

            return _search_key;
        }
    }
}
