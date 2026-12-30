/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.PlaylistsView : Adw.Bin {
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
    private string sort_by = "name";
    private bool descending = false;
    private bool only_editable = false;
    private Widgets.PlaylistMenu playlist_menu;

    construct {
        playlist_menu = new Widgets.PlaylistMenu ();
        playlist_menu.attach (this);
        playlist_menu.popover.halign = Gtk.Align.START;
        playlist_menu.popover.set_parent (this);

        store = new GLib.ListStore (typeof (Objects.Playlist));
        filter = new Gtk.CustomFilter ((item) => matches ((Objects.Playlist) item));
        sorter = new Gtk.CustomSorter ((a, b) => compare ((Objects.Playlist) a, (Objects.Playlist) b));
        sort_model = new Gtk.SortListModel (new Gtk.FilterListModel (store, filter), sorter);

        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((object) => {
            var cell = new Widgets.AlbumCell (artwork_size);
            cells.add (cell);
            ((Gtk.ListItem) object).child = cell;

            var secondary_click = new Gtk.GestureClick () {
                button = Gdk.BUTTON_SECONDARY
            };
            secondary_click.pressed.connect ((n_press, x, y) => show_menu (cell, x, y));
            cell.add_controller (secondary_click);

            var long_press = new Gtk.GestureLongPress () {
                touch_only = true
            };
            long_press.pressed.connect ((x, y) => show_menu (cell, x, y));
            cell.add_controller (long_press);
        });
        factory.teardown.connect ((object) => {
            cells.remove ((Widgets.AlbumCell) ((Gtk.ListItem) object).child);
        });
        factory.bind.connect ((object) => {
            var list_item = (Gtk.ListItem) object;
            var playlist = (Objects.Playlist) list_item.item;
            list_item.child.set_data<Objects.Playlist> ("playlist", playlist);
            ((Widgets.AlbumCell) list_item.child).set_content (
                playlist.name, playlist.can_edit ? _("Made by You") : _("Playlist"), playlist.artwork_url
            );
        });

        grid_view = new Gtk.GridView (new Gtk.NoSelection (sort_model), factory) {
            single_click_activate = true,
            min_columns = 2,
            max_columns = 2,
            margin_start = GRID_MARGIN,
            margin_end = GRID_MARGIN
        };
        grid_view.activate.connect ((position) => {
            var playlist = (Objects.Playlist) sort_model.get_item (position);
            activate_action_variant ("win.show-playlist", new Variant.string (playlist.id));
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

        sort_button = new Gtk.MenuButton () {
            icon_name = "view-sort-ascending-symbolic",
            tooltip_text = _("Sort and Filter"),
            menu_model = build_sort_menu (),
            valign = Gtk.Align.CENTER
        };
        sort_button.add_css_class ("flat");
        sort_button.add_css_class ("circular");

        bar = new Widgets.CollectionBar ();
        bar.entry.placeholder_text = _("Filter playlists");
        bar.entry.search_changed.connect (update_filter);
        bar.add_action (sort_button);

        var new_button = new Gtk.Button.from_icon_name ("list-add-symbolic") {
            tooltip_text = _("New Playlist"),
            valign = Gtk.Align.CENTER
        };
        new_button.add_css_class ("flat");
        new_button.add_css_class ("circular");
        new_button.clicked.connect (() => new Dialogs.NewPlaylist ().present (this));
        bar.prepend_action (new_button);

        var list_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        list_box.append (bar);
        list_box.append (results_stack);

        var empty_new_button = new Widgets.PillButton ("list-add-symbolic", _("New Playlist")) {
            halign = Gtk.Align.CENTER
        };
        empty_new_button.add_css_class ("suggested-action");
        empty_new_button.clicked.connect (() => new Dialogs.NewPlaylist ().present (this));

        var empty_page = new Adw.StatusPage () {
            icon_name = "view-list-bullet-symbolic",
            title = _("No Playlists Yet"),
            description = _("Your Apple Music playlists will appear here."),
            child = empty_new_button
        };
        empty_page.add_css_class ("compact");

        stack = new Gtk.Stack ();
        stack.add_named (empty_page, "empty");
        stack.add_named (list_box, "list");

        child = stack;

        var actions = new SimpleActionGroup ();
        actions.add_action (Byte.Application.settings.create_action ("playlists-sort-by"));
        actions.add_action (Byte.Application.settings.create_action ("playlists-sort-order"));
        actions.add_action (Byte.Application.settings.create_action ("playlists-filter"));
        insert_action_group ("playlists", actions);

        sort_model.items_changed.connect (() => {
            results_stack.visible_child_name = sort_model.get_n_items () > 0 ? "results" : "no-results";
            update_count ();
        });

        Byte.Application.settings.changed["playlists-sort-by"].connect (update_sort);
        Byte.Application.settings.changed["playlists-sort-order"].connect (update_sort);
        Byte.Application.settings.changed["playlists-filter"].connect (update_filter);
        update_sort ();
        update_filter ();

        Services.Database.get_default ().playlists_changed.connect (reload);
        reload ();
    }

    private void show_menu (Widgets.AlbumCell cell, double x, double y) {
        var playlist = cell.get_data<Objects.Playlist> ("playlist");
        if (playlist == null) {
            return;
        }

        if (!playlist.can_edit && Services.Player.get_default ().playlist_link (playlist) == null) {
            return;
        }

        Graphene.Point point;
        if (!cell.compute_point (this, Graphene.Point () { x = (float) x, y = (float) y }, out point)) {
            return;
        }

        playlist_menu.playlist = playlist;
        playlist_menu.popover.set_pointing_to (Gdk.Rectangle () {
            x = (int) point.x, y = (int) point.y, width = 1, height = 1
        });
        playlist_menu.popover.popup ();
    }

    public override void dispose () {
        if (playlist_menu != null && playlist_menu.popover.get_parent () == this) {
            playlist_menu.popover.unparent ();
        }

        base.dispose ();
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
        var show = new GLib.Menu ();
        show.append (_("All Playlists"), "playlists.playlists-filter::all");
        show.append (_("Made by You"), "playlists.playlists-filter::editable");

        var sort_by = new GLib.Menu ();
        sort_by.append (_("Name"), "playlists.playlists-sort-by::name");
        sort_by.append (_("Date Added"), "playlists.playlists-sort-by::date-added");

        var order = new GLib.Menu ();
        order.append (_("Ascending"), "playlists.playlists-sort-order::ascending");
        order.append (_("Descending"), "playlists.playlists-sort-order::descending");

        var menu = new GLib.Menu ();
        menu.append_section (_("Show"), show);
        menu.append_section (_("Sort By"), sort_by);
        menu.append_section (_("Order"), order);

        return menu;
    }

    private void reload () {
        var playlists = Services.Database.get_default ().get_playlists ();

        Object[] items = new Object[playlists.length];
        for (int i = 0; i < playlists.length; i++) {
            items[i] = playlists[i];
        }

        store.splice (0, store.get_n_items (), items);
        stack.visible_child_name = playlists.length > 0 ? "list" : "empty";
        update_count ();
    }

    private void update_count () {
        uint total = store.get_n_items ();
        uint shown = sort_model.get_n_items ();

        string text = shown != total
            ? _("%u of %u playlists").printf (shown, total)
            : ngettext ("%u playlist", "%u playlists", (ulong) total).printf (total);
        bar.count_text = text.up ();
    }

    private void update_sort () {
        sort_by = Byte.Application.settings.get_string ("playlists-sort-by");
        descending = Byte.Application.settings.get_string ("playlists-sort-order") == "descending";
        sort_button.icon_name = descending ? "view-sort-descending-symbolic" : "view-sort-ascending-symbolic";
        sorter.changed (Gtk.SorterChange.DIFFERENT);
        scroll_to_top ();
    }

    private void update_filter () {
        query_words = TextSearch.split_words (bar.entry.text);
        only_editable = Byte.Application.settings.get_string ("playlists-filter") == "editable";
        filter.changed (Gtk.FilterChange.DIFFERENT);
        update_count ();
        scroll_to_top ();
    }

    private bool matches (Objects.Playlist playlist) {
        if (only_editable && !playlist.can_edit) {
            return false;
        }

        return TextSearch.matches (playlist.search_key, query_words);
    }

    private int compare (Objects.Playlist a, Objects.Playlist b) {
        int result;
        if (sort_by == "date-added") {
            if ((a.date_added == null) != (b.date_added == null)) {
                return a.date_added == null ? 1 : -1;
            }

            result = strcmp (a.date_added ?? "", b.date_added ?? "");
        } else {
            result = compare_text (a.name, b.name);
        }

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
            grid_view.scroll_to (0, Gtk.ListScrollFlags.NONE, null);
        }
    }
}
