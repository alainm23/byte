/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Objects.Artist : Object {
    public string name { get; set; default = ""; }
    public int song_count { get; set; default = 0; }
    public int album_count { get; set; default = 0; }
    public string? artwork_url { get; set; default = null; }
    public string? remote_id { get; set; default = null; }
    public string? genre { get; set; default = null; }

    public string summary {
        owned get {
            if (remote_id != null) {
                return genre ?? _("Artist");
            }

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
                _search_key = TextSearch.normalize (name);
            }

            return _search_key;
        }
    }

    public Variant to_remote_variant () {
        return new Variant ("(sss)", remote_id ?? "", name, artwork_url ?? "");
    }

    public static Artist? from_catalog_json (Json.Object json) {
        if (!json.has_member ("id") || !json.has_member ("attributes")) {
            return null;
        }

        var attributes = json.get_object_member ("attributes");
        var artist = new Artist () {
            remote_id = json.get_string_member_with_default ("id", ""),
            name = attributes.get_string_member_with_default ("name", "")
        };

        if (attributes.has_member ("genreNames")) {
            var genres = attributes.get_array_member ("genreNames");
            if (genres.get_length () > 0) {
                artist.genre = genres.get_string_element (0);
            }
        }

        if (attributes.has_member ("artwork")
            && attributes.get_member ("artwork").get_node_type () == Json.NodeType.OBJECT) {
            artist.artwork_url = attributes.get_object_member ("artwork").get_string_member_with_default ("url", "");
            if (artist.artwork_url == "") {
                artist.artwork_url = null;
            }
        }

        return artist.remote_id != "" && artist.name != "" ? artist : null;
    }
}
