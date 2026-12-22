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
    public int position { get; set; default = 0; }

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
        song.date_added = get_string (attributes, "dateAdded");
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
