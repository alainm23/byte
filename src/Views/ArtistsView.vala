/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.ArtistsView : Adw.NavigationPage {
    private GLib.ListStore store;
    private Gtk.SortListModel sort_model;
    private Gtk.CustomSorter sorter;
    private Gtk.CustomFilter filter;
    private Gtk.ListView list_view;
    private Widgets.CollectionBar bar;
    private Gtk.MenuButton sort_button;
    private Gtk.Stack stack;
    private Gtk.Stack results_stack;
    private string[] query_words = {};
    private bool by_songs = false;
    private bool descending = false;

    construct {
        title = _("Artists");
        store = new GLib.ListStore (typeof (Objects.Artist));
        filter = new Gtk.CustomFilter ((item) => matches ((Objects.Artist) item));
        sorter = new Gtk.CustomSorter ((a, b) => compare ((Objects.Artist) a, (Objects.Artist) b));
        sort_model = new Gtk.SortListModel (new Gtk.FilterListModel (store, filter), sorter);

        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((object) => {
            ((Gtk.ListItem) object).child = new Widgets.ArtistRow ();
        });
        factory.bind.connect ((object) => {
            var list_item = (Gtk.ListItem) object;
            ((Widgets.ArtistRow) list_item.child).bind ((Objects.Artist) list_item.item);
        });

        list_view = new Gtk.ListView (new Gtk.NoSelection (sort_model), factory) {
            single_click_activate = true
        };
        list_view.activate.connect ((position) => {
            var artist = (Objects.Artist) sort_model.get_item (position);
            activate_action_variant ("win.show-artist", new Variant.string (artist.name));
        });

        var scrolled_window = new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            child = list_view
        };

        var no_results_page = new Adw.StatusPage () {
            icon_name = "system-search-symbolic",
            title = _("No Results"),
            description = _("Try a different search.")
        };
        no_results_page.add_css_class ("compact");

        results_stack = new Gtk.Stack () {
            vexpand = true
        };
        results_stack.add_named (scrolled_window, "results");
        results_stack.add_named (no_results_page, "no-results");

        bar = new Widgets.CollectionBar ();
        bar.entry.placeholder_text = _("Filter artists");
        bar.entry.search_changed.connect (update_filter);

        sort_button = new Gtk.MenuButton () {
            icon_name = "view-sort-ascending-symbolic",
            tooltip_text = _("Sort"),
            menu_model = build_sort_menu ()
        };

        var list_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        list_box.append (bar);
        list_box.append (results_stack);

        var empty_page = new Adw.StatusPage () {
            icon_name = "avatar-default-symbolic",
            title = _("No Artists Yet"),
            description = _("Artists in your Apple Music library will appear here.")
        };
        empty_page.add_css_class ("compact");

        stack = new Gtk.Stack ();
        stack.add_named (empty_page, "empty");
        stack.add_named (list_box, "list");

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
        actions.add_action (Byte.Application.settings.create_action ("artists-sort-by"));
        actions.add_action (Byte.Application.settings.create_action ("artists-sort-order"));
        insert_action_group ("artists", actions);

        sort_model.items_changed.connect (() => {
            results_stack.visible_child_name = sort_model.get_n_items () > 0 ? "results" : "no-results";
            update_count ();
        });

        Byte.Application.settings.changed["artists-sort-by"].connect (update_sort);
        Byte.Application.settings.changed["artists-sort-order"].connect (update_sort);
        update_sort ();

        Services.Database.get_default ().songs_changed.connect (reload);
        reload ();
    }

    private GLib.Menu build_sort_menu () {
        var sort_by = new GLib.Menu ();
        sort_by.append (_("Name"), "artists.artists-sort-by::name");
        sort_by.append (_("Songs"), "artists.artists-sort-by::songs");

        var order = new GLib.Menu ();
        order.append (_("Ascending"), "artists.artists-sort-order::ascending");
        order.append (_("Descending"), "artists.artists-sort-order::descending");

        var menu = new GLib.Menu ();
        menu.append_section (_("Sort By"), sort_by);
        menu.append_section (_("Order"), order);

        return menu;
    }

    private void reload () {
        var artists = Services.Database.get_default ().get_artists ();

        Object[] items = new Object[artists.length];
        for (int i = 0; i < artists.length; i++) {
            items[i] = artists[i];
        }

        store.splice (0, store.get_n_items (), items);
        stack.visible_child_name = artists.length > 0 ? "list" : "empty";
        update_count ();
    }

    private void update_count () {
        uint total = store.get_n_items ();
        uint shown = sort_model.get_n_items ();

        string text = query_words.length > 0
            ? _("%u of %u artists").printf (shown, total)
            : ngettext ("%u artist", "%u artists", (ulong) total).printf (total);
        bar.count_text = text.up ();
    }

    private void update_sort () {
        by_songs = Byte.Application.settings.get_string ("artists-sort-by") == "songs";
        descending = Byte.Application.settings.get_string ("artists-sort-order") == "descending";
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

    private bool matches (Objects.Artist artist) {
        return TextSearch.matches (artist.search_key, query_words);
    }

    private int compare (Objects.Artist a, Objects.Artist b) {
        int result = by_songs ? a.song_count - b.song_count : compare_text (a.name, b.name);
        if (result != 0) {
            return descending ? -result : result;
        }

        return compare_text (a.name, b.name);
    }

    private static int compare_text (string a, string b) {
        return a.casefold ().collate (b.casefold ());
    }

    private void scroll_to_top () {
        if (sort_model.get_n_items () > 0) {
            list_view.scroll_to (0, Gtk.ListScrollFlags.NONE, null);
        }
    }
}
