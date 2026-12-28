/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Objects.QueueItem : Object {
    public int index { get; set; default = 0; }
    public string id { get; set; default = ""; }
    public string title { get; set; default = ""; }
    public string artist { get; set; default = ""; }
    public int64 duration_ms { get; set; default = 0; }
    public string? artwork_url { get; set; default = null; }

    public string duration_text {
        owned get {
            int64 total_seconds = duration_ms / 1000;
            return "%d:%02d".printf ((int) (total_seconds / 60), (int) (total_seconds % 60));
        }
    }

    public static QueueItem from_json (Json.Object json) {
        var item = new QueueItem ();
        item.index = (int) json.get_int_member_with_default ("index", 0);
        item.id = json.get_string_member_with_default ("id", "");
        item.title = json.get_string_member_with_default ("title", "");
        item.artist = json.get_string_member_with_default ("artist", "");
        item.duration_ms = json.get_int_member_with_default ("durationMs", 0);

        if (json.has_member ("artwork") && json.get_member ("artwork").get_value_type () == typeof (string)) {
            item.artwork_url = json.get_string_member ("artwork");
        }

        return item;
    }
}
