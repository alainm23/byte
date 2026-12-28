/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.SongsView : Adw.NavigationPage {
    private GLib.ListStore store;
    private Gtk.SortListModel sort_model;
    private Gtk.CustomSorter sorter;
    private Gtk.CustomFilter filter;
    private Gtk.ListView list_view;
    private Gtk.MenuButton sort_button;
    private Gtk.Stack stack;
    private Gtk.Stack results_stack;
    private Widgets.CollectionBar bar;
    private string[] query_words = {};
    private Services.Player player;
    private string sort_by = "date-added";
    private bool descending = true;

    construct {
        title = _("Songs");
        player = Services.Player.get_default ();

        store = new GLib.ListStore (typeof (Objects.Song));
        filter = new Gtk.CustomFilter ((item) => matches ((Objects.Song) item));
        sorter = new Gtk.CustomSorter ((a, b) => compare ((Objects.Song) a, (Objects.Song) b));
        sort_model = new Gtk.SortListModel (new Gtk.FilterListModel (store, filter), sorter);

        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((object) => {
            ((Gtk.ListItem) object).child = new Widgets.SongRow ();
        });
        factory.bind.connect ((object) => {
            var list_item = (Gtk.ListItem) object;
            ((Widgets.SongRow) list_item.child).bind ((Objects.Song) list_item.item);
        });

        list_view = new Gtk.ListView (new Gtk.NoSelection (sort_model), factory) {
            single_click_activate = true
        };
        list_view.activate.connect ((position) => {
            player.play_from (sort_model, position);
        });

        var no_results_page = new Adw.StatusPage () {
            icon_name = "system-search-symbolic",
            title = _("No Results"),
            description = _("Try a different search.")
        };
        no_results_page.add_css_class ("compact");

        results_stack = new Gtk.Stack () {
            vexpand = true
        };
        results_stack.add_named (new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            child = list_view
        }, "results");
        results_stack.add_named (no_results_page, "no-results");

        bar = new Widgets.CollectionBar ();
        bar.entry.placeholder_text = _("Filter songs");
        bar.entry.search_changed.connect (update_filter);

        var shuffle_button = new Gtk.Button.from_icon_name ("media-playlist-shuffle-symbolic") {
            tooltip_text = _("Shuffle"),
            valign = Gtk.Align.CENTER
        };
        shuffle_button.add_css_class ("flat");
        shuffle_button.add_css_class ("circular");
        shuffle_button.clicked.connect (() => player.play_all (sort_model, true));

        var play_button = new Widgets.PillButton ("media-playback-start-symbolic", _("Play")) {
            valign = Gtk.Align.CENTER
        };
        play_button.add_css_class ("suggested-action");
        play_button.clicked.connect (() => player.play_all (sort_model, false));

        bar.add_action (shuffle_button);
        bar.add_action (play_button);

        var list_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        list_box.append (bar);
        list_box.append (results_stack);

        var empty_page = new Adw.StatusPage () {
            icon_name = "audio-x-generic-symbolic",
            title = _("No Songs Yet"),
            description = _("Songs in your Apple Music library will appear here.")
        };
        empty_page.add_css_class ("compact");

        stack = new Gtk.Stack ();
        stack.add_named (empty_page, "empty");
        stack.add_named (list_box, "list");

        sort_button = new Gtk.MenuButton () {
            icon_name = "view-sort-descending-symbolic",
            tooltip_text = _("Sort"),
            menu_model = build_sort_menu ()
        };

        var header_bar = new Adw.HeaderBar () {
            title_widget = new Widgets.HeaderTitle (title)
        };
        header_bar.pack_end (sort_button);

        var toolbar_view = new Adw.ToolbarView () {
            content = stack
        };
        toolbar_view.add_top_bar (header_bar);

        child = toolbar_view;

        var actions = new SimpleActionGroup ();
        actions.add_action (Byte.Application.settings.create_action ("songs-sort-by"));
        actions.add_action (Byte.Application.settings.create_action ("songs-sort-order"));
        insert_action_group ("songs", actions);

        sort_model.items_changed.connect (() => {
            results_stack.visible_child_name = sort_model.get_n_items () > 0 ? "results" : "no-results";
            update_count ();
        });

        Byte.Application.settings.changed["songs-sort-by"].connect (update_sort);
        Byte.Application.settings.changed["songs-sort-order"].connect (update_sort);
        update_sort ();

        Services.Database.get_default ().songs_changed.connect (reload);
        reload ();

        player.track_changed.connect (scroll_to_current);
    }

    private void scroll_to_current () {
        if (!get_mapped ()) {
            return;
        }

        uint count = sort_model.get_n_items ();
        for (uint i = 0; i < count; i++) {
            if (player.is_current ((Objects.Song) sort_model.get_item (i))) {
                list_view.scroll_to (i, Gtk.ListScrollFlags.NONE, null);
                return;
            }
        }
    }

    private void update_count () {
        uint total = store.get_n_items ();
        uint shown = sort_model.get_n_items ();

        string text;
        if (query_words.length > 0) {
            text = _("%u of %u songs").printf (shown, total);
        } else {
            text = ngettext ("%u song", "%u songs", (ulong) total).printf (total);
        }

        bar.count_text = text.up ();
    }

    private void update_sort () {
        sort_by = Byte.Application.settings.get_string ("songs-sort-by");
        descending = Byte.Application.settings.get_string ("songs-sort-order") == "descending";
        sort_button.icon_name = descending ? "view-sort-descending-symbolic" : "view-sort-ascending-symbolic";
        sorter.changed (Gtk.SorterChange.DIFFERENT);
        scroll_to_top ();
    }

    private void update_filter () {
        query_words = TextSearch.split_words (bar.entry.text);
        filter.changed (Gtk.FilterChange.DIFFERENT);
        update_count ();
        scroll_to_top ();
    }

    private bool matches (Objects.Song song) {
        return TextSearch.matches (song.search_key, query_words);
    }

    private void scroll_to_top () {
        if (sort_model.get_n_items () > 0) {
            list_view.scroll_to (0, Gtk.ListScrollFlags.NONE, null);
        }
    }

    private int compare (Objects.Song a, Objects.Song b) {
        if (sort_by == "date-added" && (a.date_added == null) != (b.date_added == null)) {
            return a.date_added == null ? 1 : -1;
        }

        int result = compare_field (sort_by, a, b);
        if (result != 0) {
            return descending ? -result : result;
        }

        switch (sort_by) {
            case "artist":
                result = compare_field ("album", a, b);
                break;
            case "title":
            case "duration":
                result = compare_text (a.artist, b.artist);
                break;
            case "date-added":
                return a.position - b.position;
        }

        if (result != 0) {
            return result;
        }

        result = a.disc_number - b.disc_number;
        if (result != 0) {
            return result;
        }

        result = a.track_number - b.track_number;
        return result != 0 ? result : compare_text (a.title, b.title);
    }

    private static int compare_field (string field, Objects.Song a, Objects.Song b) {
        switch (field) {
            case "title":
                return compare_text (a.title, b.title);
            case "artist":
                return compare_text (a.artist, b.artist);
            case "album":
                return compare_text (a.album, b.album);
            case "duration":
                return a.duration_ms < b.duration_ms ? -1 : (a.duration_ms > b.duration_ms ? 1 : 0);
            default:
                return strcmp (a.date_added ?? "", b.date_added ?? "");
        }
    }

    private static int compare_text (string? a, string? b) {
        return (a ?? "").casefold ().collate ((b ?? "").casefold ());
    }

    private GLib.Menu build_sort_menu () {
        var sort_by = new GLib.Menu ();
        sort_by.append (_("Date Added"), "songs.songs-sort-by::date-added");
        sort_by.append (_("Title"), "songs.songs-sort-by::title");
        sort_by.append (_("Artist"), "songs.songs-sort-by::artist");
        sort_by.append (_("Album"), "songs.songs-sort-by::album");
        sort_by.append (_("Duration"), "songs.songs-sort-by::duration");

        var order = new GLib.Menu ();
        order.append (_("Ascending"), "songs.songs-sort-order::ascending");
        order.append (_("Descending"), "songs.songs-sort-order::descending");

        var menu = new GLib.Menu ();
        menu.append_section (_("Sort By"), sort_by);
        menu.append_section (_("Order"), order);

        return menu;
    }

    private void reload () {
        var songs = Services.Database.get_default ().get_songs_collection ();

        Object[] items = new Object[songs.length];
        for (int i = 0; i < songs.length; i++) {
            items[i] = songs[i];
        }

        store.splice (0, store.get_n_items (), items);
        stack.visible_child_name = songs.length > 0 ? "list" : "empty";
        update_count ();
    }
}
