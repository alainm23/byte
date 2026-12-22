/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.SongsView : Adw.Bin {
    private GLib.ListStore store;
    private Gtk.Stack stack;

    public signal void song_activated (ListModel songs, uint position);

    construct {
        store = new GLib.ListStore (typeof (Objects.Song));

        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((object) => {
            ((Gtk.ListItem) object).child = new Widgets.SongRow ();
        });
        factory.bind.connect ((object) => {
            var list_item = (Gtk.ListItem) object;
            ((Widgets.SongRow) list_item.child).bind ((Objects.Song) list_item.item);
        });

        var list_view = new Gtk.ListView (new Gtk.NoSelection (store), factory) {
            single_click_activate = true
        };
        list_view.activate.connect ((position) => {
            song_activated (store, position);
        });

        var scrolled_window = new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            child = list_view
        };

        var empty_page = new Adw.StatusPage () {
            icon_name = "audio-x-generic-symbolic",
            title = _("No Songs Yet"),
            description = _("Songs in your Apple Music library will appear here.")
        };
        empty_page.add_css_class ("compact");

        stack = new Gtk.Stack ();
        stack.add_named (empty_page, "empty");
        stack.add_named (scrolled_window, "list");

        child = stack;

        Services.Database.get_default ().songs_changed.connect (reload);
        reload ();
    }

    private void reload () {
        var songs = Services.Database.get_default ().get_songs_collection ();

        Object[] items = new Object[songs.length];
        for (int i = 0; i < songs.length; i++) {
            items[i] = songs[i];
        }

        store.splice (0, store.get_n_items (), items);
        stack.visible_child_name = songs.length > 0 ? "list" : "empty";
    }
}
