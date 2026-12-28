/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.AlbumsView : Adw.NavigationPage {
    private const int GRID_MARGIN = 6;
    private const int MIN_COLUMN_WIDTH = 160;
    private const int CELL_PADDING = 12;
    private const int MAX_COLUMNS = 6;

    private GLib.ListStore store;
    private Gtk.SortListModel sort_model;
    private Gtk.CustomSorter sorter;
    private Gtk.CustomFilter filter;
    private Gtk.GridView grid_view;
    private Gtk.ScrolledWindow scrolled_window;
    private GenericArray<Widgets.AlbumCell> cells = new GenericArray<Widgets.AlbumCell> ();
    private int artwork_size = 148;
    private Widgets.CollectionBar bar;
    private Gtk.MenuButton sort_button;
    private Gtk.Stack stack;
    private Gtk.Stack results_stack;
    private string[] query_words = {};
    private string sort_by = "date-added";
    private bool descending = true;

    construct {
        title = _("Albums");
        store = new GLib.ListStore (typeof (Objects.Album));
        filter = new Gtk.CustomFilter ((item) => matches ((Objects.Album) item));
        sorter = new Gtk.CustomSorter ((a, b) => compare ((Objects.Album) a, (Objects.Album) b));
        sort_model = new Gtk.SortListModel (new Gtk.FilterListModel (store, filter), sorter);

        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((object) => {
            var cell = new Widgets.AlbumCell (artwork_size);
            cells.add (cell);
            ((Gtk.ListItem) object).child = cell;
        });
        factory.teardown.connect ((object) => {
            cells.remove ((Widgets.AlbumCell) ((Gtk.ListItem) object).child);
        });
        factory.bind.connect ((object) => {
            var list_item = (Gtk.ListItem) object;
            ((Widgets.AlbumCell) list_item.child).bind ((Objects.Album) list_item.item);
        });

        grid_view = new Gtk.GridView (new Gtk.NoSelection (sort_model), factory) {
            single_click_activate = true,
            min_columns = 2,
            max_columns = 2,
            margin_start = GRID_MARGIN,
            margin_end = GRID_MARGIN
        };
        grid_view.activate.connect ((position) => {
            var album = (Objects.Album) sort_model.get_item (position);
            activate_action_variant ("win.show-album", new Variant ("(ss)", album.artist, album.title));
        });

        scrolled_window = new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            child = grid_view
        };
        scrolled_window.hadjustment.notify["page-size"].connect (update_columns);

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
        bar.entry.placeholder_text = _("Filter albums");
        bar.entry.search_changed.connect (update_filter);

        sort_button = new Gtk.MenuButton () {
            icon_name = "view-sort-descending-symbolic",
            tooltip_text = _("Sort"),
            menu_model = build_sort_menu ()
        };

        var list_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        list_box.append (bar);
        list_box.append (results_stack);

        var empty_page = new Adw.StatusPage () {
            icon_name = "media-optical-cd-audio-symbolic",
            title = _("No Albums Yet"),
            description = _("Albums in your Apple Music library will appear here.")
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
        actions.add_action (Byte.Application.settings.create_action ("albums-sort-by"));
        actions.add_action (Byte.Application.settings.create_action ("albums-sort-order"));
        insert_action_group ("albums", actions);

        sort_model.items_changed.connect (() => {
            results_stack.visible_child_name = sort_model.get_n_items () > 0 ? "results" : "no-results";
            update_count ();
        });

        Byte.Application.settings.changed["albums-sort-by"].connect (update_sort);
        Byte.Application.settings.changed["albums-sort-order"].connect (update_sort);
        update_sort ();

        Services.Database.get_default ().songs_changed.connect (reload);
        reload ();
    }

    private void update_columns () {
        int available = (int) scrolled_window.hadjustment.page_size - 2 * GRID_MARGIN;
        if (available <= 0) {
            return;
        }

        int columns = (available / MIN_COLUMN_WIDTH).clamp (2, MAX_COLUMNS);
        int size = available / columns - CELL_PADDING;
        if (size == artwork_size && columns == grid_view.min_columns) {
            return;
        }

        artwork_size = size;
        grid_view.min_columns = 1;
        grid_view.max_columns = columns;
        grid_view.min_columns = columns;

        foreach (var cell in cells) {
            cell.set_artwork_size (size);
        }
    }

    private GLib.Menu build_sort_menu () {
        var sort_by = new GLib.Menu ();
        sort_by.append (_("Date Added"), "albums.albums-sort-by::date-added");
        sort_by.append (_("Title"), "albums.albums-sort-by::title");
        sort_by.append (_("Artist"), "albums.albums-sort-by::artist");
        sort_by.append (_("Year"), "albums.albums-sort-by::year");

        var order = new GLib.Menu ();
        order.append (_("Ascending"), "albums.albums-sort-order::ascending");
        order.append (_("Descending"), "albums.albums-sort-order::descending");

        var menu = new GLib.Menu ();
        menu.append_section (_("Sort By"), sort_by);
        menu.append_section (_("Order"), order);

        return menu;
    }

    private void reload () {
        var albums = Services.Database.get_default ().get_albums ();

        Object[] items = new Object[albums.length];
        for (int i = 0; i < albums.length; i++) {
            items[i] = albums[i];
        }

        store.splice (0, store.get_n_items (), items);
        stack.visible_child_name = albums.length > 0 ? "list" : "empty";
        update_count ();
    }

    private void update_count () {
        uint total = store.get_n_items ();
        uint shown = sort_model.get_n_items ();

        string text = query_words.length > 0
            ? _("%u of %u albums").printf (shown, total)
            : ngettext ("%u album", "%u albums", (ulong) total).printf (total);
        bar.count_text = text.up ();
    }

    private void update_sort () {
        sort_by = Byte.Application.settings.get_string ("albums-sort-by");
        descending = Byte.Application.settings.get_string ("albums-sort-order") == "descending";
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

    private bool matches (Objects.Album album) {
        return TextSearch.matches (album.search_key, query_words);
    }

    private int compare (Objects.Album a, Objects.Album b) {
        string? a_date = sort_by == "year" ? a.release_date : a.date_added;
        string? b_date = sort_by == "year" ? b.release_date : b.date_added;
        bool by_date = sort_by == "year" || sort_by == "date-added";
        if (by_date && (a_date == null) != (b_date == null)) {
            return a_date == null ? 1 : -1;
        }

        int result;
        switch (sort_by) {
            case "title":
                result = compare_text (a.title, b.title);
                break;
            case "artist":
                result = compare_text (a.artist, b.artist);
                break;
            default:
                result = strcmp (a_date ?? "", b_date ?? "");
                break;
        }

        if (result != 0) {
            return descending ? -result : result;
        }

        result = compare_text (a.artist, b.artist);
        return result != 0 ? result : compare_text (a.title, b.title);
    }

    private static int compare_text (string a, string b) {
        return a.casefold ().collate (b.casefold ());
    }

    private void scroll_to_top () {
        if (sort_model.get_n_items () > 0) {
            grid_view.scroll_to (0, Gtk.ListScrollFlags.NONE, null);
        }
    }
}
