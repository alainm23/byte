/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.LibraryView : Adw.Bin {
    private const int RECENT_LIMIT = 20;

    private Gtk.Label songs_count;
    private Gtk.Label albums_count;
    private Gtk.Label artists_count;
    private Widgets.Shelf recent_shelf;
    private GLib.ListStore recent_songs;

    construct {
        songs_count = build_count ();
        albums_count = build_count ();
        artists_count = build_count ();

        var entries = new Gtk.ListBox () {
            selection_mode = Gtk.SelectionMode.NONE,
            margin_start = 12,
            margin_end = 12
        };
        entries.add_css_class ("boxed-list");
        entries.append (build_entry ("audio-x-generic-symbolic", _("Songs"), "songs", songs_count));
        entries.append (build_entry ("media-optical-cd-audio-symbolic", _("Albums"), "albums", albums_count));
        entries.append (build_entry ("avatar-default-symbolic", _("Artists"), "artists", artists_count));

        recent_songs = new GLib.ListStore (typeof (Objects.Song));
        recent_shelf = new Widgets.Shelf (_("Recently Added"));
        recent_shelf.row_activated.connect ((index) => {
            Services.Player.get_default ().play_from (recent_songs, index);
        });

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 24) {
            margin_top = 12,
            margin_bottom = 64
        };
        box.append (entries);
        box.append (recent_shelf);

        child = new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            child = box
        };

        Services.Database.get_default ().songs_changed.connect (refresh);
        refresh ();
    }

    private static Gtk.Label build_count () {
        var label = new Gtk.Label (null);
        label.add_css_class ("dimmed");
        label.add_css_class ("caption");
        label.add_css_class ("monospace");

        return label;
    }

    private Adw.ActionRow build_entry (string icon_name, string title, string section, Gtk.Label count) {
        var icon = new Gtk.Image.from_icon_name (icon_name);
        icon.add_css_class ("accent");

        var arrow = new Gtk.Image.from_icon_name ("go-next-symbolic");
        arrow.add_css_class ("dimmed");

        var row = new Adw.ActionRow () {
            title = title,
            activatable = true
        };
        row.add_prefix (icon);
        row.add_suffix (count);
        row.add_suffix (arrow);
        row.activated.connect (() => {
            activate_action_variant ("win.show-library", new Variant.string (section));
        });

        return row;
    }

    private void refresh () {
        var database = Services.Database.get_default ();
        songs_count.label = format_count (database.get_songs_count ());
        albums_count.label = format_count (database.get_albums_count ());
        artists_count.label = format_count (database.get_artists_count ());

        recent_songs.remove_all ();
        var rows = new GenericArray<Gtk.Widget> ();
        foreach (var song in database.get_recent_songs (RECENT_LIMIT)) {
            recent_songs.append (song);

            var row = new Widgets.SongRow ();
            row.bind (song);
            rows.add (row);
        }

        recent_shelf.set_rows (rows);
    }

    private static string format_count (int count) {
        return count > 0 ? count.to_string () : "";
    }
}
