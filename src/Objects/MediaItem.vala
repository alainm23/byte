/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Objects.MediaItem : Object {
    public string id { get; set; default = ""; }
    public string kind { get; set; default = ""; }
    public string title { get; set; default = ""; }
    public string subtitle { get; set; default = ""; }
    public string? artwork_url { get; set; default = null; }

    public Variant to_playlist_variant () {
        return new Variant ("(sss)", id, title, artwork_url ?? "");
    }

    public Variant to_album_variant () {
        return new Variant ("(ssss)", id, title, subtitle, artwork_url ?? "");
    }

    public static MediaItem? from_json (Json.Object json) {
        string? kind = kind_from_type (get_string (json, "type"));
        var attributes = get_object (json, "attributes");
        if (kind == null || attributes == null) {
            return null;
        }

        var play_params = get_object (attributes, "playParams");
        string? id = play_params != null ? get_string (play_params, "id") : null;
        id = id ?? get_string (json, "id");
        if (id == null) {
            return null;
        }

        var item = new MediaItem ();
        item.id = id;
        item.kind = kind;
        item.title = get_string (attributes, "name") ?? "";
        item.subtitle = get_string (attributes, "artistName") ?? get_string (attributes, "curatorName") ?? "";

        var artwork = get_object (attributes, "artwork");
        if (artwork != null) {
            item.artwork_url = get_string (artwork, "url");
        }

        return item;
    }

    private static string? kind_from_type (string? type) {
        if (type == null) {
            return null;
        }

        if (type.has_suffix ("albums")) {
            return "album";
        }

        if (type.has_suffix ("playlists")) {
            return "playlist";
        }

        if (type.has_suffix ("stations")) {
            return "station";
        }

        return null;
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
