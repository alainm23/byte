/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Objects.Song : Object {
    public string id { get; set; default = ""; }
    public string? catalog_id { get; set; default = null; }
    public string title { get; set; default = ""; }
    public string? artist { get; set; default = null; }
    public string? album { get; set; default = null; }
    public int64 duration_ms { get; set; default = 0; }
    public int track_number { get; set; default = 0; }
    public int disc_number { get; set; default = 0; }
    public string? artwork_url { get; set; default = null; }
    public string? date_added { get; set; default = null; }
    public string? release_date { get; set; default = null; }
    public int position { get; set; default = 0; }

    private string? _search_key = null;
    public string search_key {
        get {
            if (_search_key == null) {
                _search_key = normalize ("%s %s %s".printf (title, artist ?? "", album ?? ""));
            }

            return _search_key;
        }
    }

    public static string normalize (string text) {
        string decomposed = text.normalize (-1, NormalizeMode.NFKD).casefold ();

        var builder = new StringBuilder ();
        int index = 0;
        unichar character;
        while (decomposed.get_next_char (ref index, out character)) {
            if (character.type () != UnicodeType.NON_SPACING_MARK) {
                builder.append_unichar (character);
            }
        }

        return builder.str;
    }

    public string duration_text {
        owned get {
            int64 total_seconds = duration_ms / 1000;
            return "%d:%02d".printf ((int) (total_seconds / 60), (int) (total_seconds % 60));
        }
    }

    public static Song? from_json (Json.Object json, int position) {
        if (get_string (json, "id") == null || !json.has_member ("attributes")) {
            return null;
        }

        var attributes = json.get_object_member ("attributes");

        var song = new Song ();
        song.id = get_string (json, "id");
        song.title = get_string (attributes, "name") ?? "";
        song.artist = get_string (attributes, "artistName");
        song.album = get_string (attributes, "albumName");
        song.duration_ms = attributes.get_int_member_with_default ("durationInMillis", 0);
        song.track_number = (int) attributes.get_int_member_with_default ("trackNumber", 0);
        song.disc_number = (int) attributes.get_int_member_with_default ("discNumber", 0);
        song.date_added = get_string (attributes, "dateAdded") ?? album_date_added (json);
        song.release_date = get_string (attributes, "releaseDate");
        song.position = position;

        var artwork = get_object (attributes, "artwork");
        if (artwork != null) {
            song.artwork_url = get_string (artwork, "url");
        }

        var play_params = get_object (attributes, "playParams");
        if (play_params != null) {
            song.catalog_id = get_string (play_params, "catalogId");
        }

        return song;
    }

    private static string? album_date_added (Json.Object json) {
        var relationships = get_object (json, "relationships");
        var albums = relationships != null ? get_object (relationships, "albums") : null;
        if (albums == null || !albums.has_member ("data")) {
            return null;
        }

        var data = albums.get_member ("data");
        if (data.get_node_type () != Json.NodeType.ARRAY || data.get_array ().get_length () == 0) {
            return null;
        }

        var album = data.get_array ().get_element (0);
        if (album.get_node_type () != Json.NodeType.OBJECT) {
            return null;
        }

        var album_attributes = get_object (album.get_object (), "attributes");
        return album_attributes != null ? get_string (album_attributes, "dateAdded") : null;
    }

    private static string? get_string (Json.Object json, string member) {
        if (!json.has_member (member)) {
            return null;
        }

        var node = json.get_member (member);
        return node.get_value_type () == typeof (string) ? node.get_string () : null;
    }

    private static Json.Object? get_object (Json.Object json, string member) {
        if (!json.has_member (member)) {
            return null;
        }

        var node = json.get_member (member);
        return node.get_node_type () == Json.NodeType.OBJECT ? node.get_object () : null;
    }
}
