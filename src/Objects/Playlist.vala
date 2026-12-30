/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Objects.Playlist : Object {
    public string id { get; set; default = ""; }
    public string name { get; set; default = ""; }
    public string? description { get; set; default = null; }
    public string? artwork_url { get; set; default = null; }
    public string? date_added { get; set; default = null; }
    public int position { get; set; default = 0; }
    public bool can_edit { get; set; default = false; }
    public string? global_id { get; set; default = null; }

    private string? _search_key = null;
    public string search_key {
        get {
            if (_search_key == null) {
                _search_key = TextSearch.normalize ("%s %s".printf (name, description ?? ""));
            }

            return _search_key;
        }
    }

    public static Playlist? from_json (Json.Object json, int position) {
        string? id = get_string (json, "id");
        var attributes = get_object (json, "attributes");
        if (id == null || attributes == null) {
            return null;
        }

        var playlist = new Playlist ();
        playlist.id = id;
        playlist.name = get_string (attributes, "name") ?? "";
        playlist.date_added = get_string (attributes, "dateAdded");
        playlist.position = position;
        playlist.can_edit = attributes.get_boolean_member_with_default ("canEdit", false);

        var description = get_object (attributes, "description");
        if (description != null) {
            playlist.description = get_string (description, "standard");
        }

        var artwork = get_object (attributes, "artwork");
        if (artwork != null) {
            playlist.artwork_url = get_string (artwork, "url");
        }

        var play_params = get_object (attributes, "playParams");
        if (play_params != null) {
            playlist.global_id = get_string (play_params, "globalId");
        }

        return playlist;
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
