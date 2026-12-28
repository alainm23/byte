/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.SearchView : Adw.Bin {
    private const int LIBRARY_SONGS_LIMIT = 50;
    private const int LIBRARY_GROUPS_LIMIT = 20;
    private const int RECENT_LIMIT = 8;
    private const int CAROUSEL_COVER_SIZE = 112;

    private Gtk.SearchEntry search_entry;
    private Gtk.ToggleButton library_chip;
    private Gtk.ToggleButton catalog_chip;
    private Gtk.Stack stack;
    private Adw.StatusPage empty_page;
    private Gtk.ListBox recent_list;

    private HashTable<string, Gtk.ToggleButton> filter_chips;
    private Adw.Bin top_result_bin;
    private Gtk.Box top_result_section;
    private Widgets.Shelf songs_shelf;
    private Gtk.Box albums_carousel_section;
    private Gtk.Box albums_carousel;
    private Widgets.Shelf albums_shelf;
    private Widgets.Shelf artists_shelf;
    private Widgets.Shelf playlists_shelf;
    private Gtk.ScrolledWindow results_window;

    private GLib.ListStore song_results;
    private GenericArray<Objects.Artist> artist_results = new GenericArray<Objects.Artist> ();
    private GenericArray<Objects.Album> album_results = new GenericArray<Objects.Album> ();
    private GenericArray<Objects.MediaItem> catalog_albums = new GenericArray<Objects.MediaItem> ();
    private GenericArray<Objects.MediaItem> catalog_playlists = new GenericArray<Objects.MediaItem> ();
    private string filter = "all";
    private uint search_serial = 0;

    private GenericArray<Objects.Song>? library_songs = null;
    private GenericArray<Objects.Artist>? library_artists = null;
    private GenericArray<Objects.Album>? library_albums = null;

    construct {
        song_results = new GLib.ListStore (typeof (Objects.Song));
        filter_chips = new HashTable<string, Gtk.ToggleButton> (str_hash, str_equal);

        search_entry = new Gtk.SearchEntry () {
            placeholder_text = _("Songs, artists, albums"),
            hexpand = true,
            search_delay = 250,
            margin_start = 12,
            margin_end = 12,
            margin_top = 6
        };
        search_entry.add_css_class ("search-entry-large");

        library_chip = build_chip (_("Library"));
        catalog_chip = build_chip (_("Apple Music"));
        catalog_chip.group = library_chip;

        var scope_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
            margin_start = 12,
            margin_end = 12,
            margin_top = 10,
            margin_bottom = 6
        };
        scope_box.append (library_chip);
        scope_box.append (catalog_chip);

        empty_page = new Adw.StatusPage () {
            icon_name = "system-search-symbolic",
            vexpand = true
        };
        empty_page.add_css_class ("compact");

        var no_results_page = new Adw.StatusPage () {
            icon_name = "system-search-symbolic",
            title = _("No Results"),
            description = _("Try a different search.")
        };
        no_results_page.add_css_class ("compact");

        stack = new Gtk.Stack () {
            vexpand = true
        };
        stack.add_named (empty_page, "empty");
        stack.add_named (build_recent_page (), "recent");
        stack.add_named (new Adw.Spinner () {
            width_request = 32,
            height_request = 32,
            halign = Gtk.Align.CENTER,
            valign = Gtk.Align.CENTER
        }, "loading");
        stack.add_named (no_results_page, "no-results");
        stack.add_named (build_results_page (), "results");

        var content_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        content_box.append (search_entry);
        content_box.append (scope_box);
        content_box.append (stack);

        child = content_box;

        library_chip.toggled.connect (on_scope_toggled);
        catalog_chip.toggled.connect (on_scope_toggled);
        Byte.Application.settings.changed["search-scope"].connect (() => {
            update_scope_chips ();
            search ();
        });
        Byte.Application.settings.changed["recent-searches"].connect (update_recent);
        Byte.Engine.get_default ().notify["state"].connect (() => {
            update_scope_chips ();
            search ();
        });
        update_scope_chips ();

        search_entry.search_changed.connect (search);
        search_entry.activate.connect (remember_search);
        search_entry.stop_search.connect (() => search_entry.text = "");
        Services.Database.get_default ().songs_changed.connect (invalidate_library);

        update_recent ();
        search ();
    }

    public void focus_entry () {
        search_entry.grab_focus ();
    }

    private Gtk.Widget build_recent_page () {
        var title_label = new Gtk.Label (_("Recent Searches")) {
            xalign = 0,
            hexpand = true,
            margin_start = 6
        };
        title_label.add_css_class ("heading");

        var clear_button = new Gtk.Button.with_label (_("Clear")) {
            valign = Gtk.Align.CENTER
        };
        clear_button.add_css_class ("flat");
        clear_button.add_css_class ("caption-heading");
        clear_button.add_css_class ("accent");
        clear_button.clicked.connect (() => {
            Byte.Application.settings.set_strv ("recent-searches", {});
        });

        var header = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        header.append (title_label);
        header.append (clear_button);

        recent_list = new Gtk.ListBox () {
            selection_mode = Gtk.SelectionMode.NONE
        };
        recent_list.add_css_class ("boxed-list");

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6) {
            margin_start = 12,
            margin_end = 12,
            margin_top = 12,
            margin_bottom = 64
        };
        box.append (header);
        box.append (recent_list);

        return new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            child = box
        };
    }

    private Gtk.Widget build_results_page () {
        var chips_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
            margin_start = 12,
            margin_end = 12,
            margin_top = 4,
            margin_bottom = 8
        };

        Gtk.ToggleButton? first_chip = null;
        string[] names = { "all", "songs", "albums", "artists", "playlists" };
        string[] labels = { _("All"), _("Songs"), _("Albums"), _("Artists"), _("Playlists") };
        for (int i = 0; i < names.length; i++) {
            var chip = build_chip (labels[i]);
            chip.group = first_chip;
            first_chip = first_chip ?? chip;

            if (i == 0) {
                chip.active = true;
            }

            string name = names[i];
            chip.toggled.connect (() => {
                if (chip.active) {
                    filter = name;
                    apply_filter ();
                }
            });

            filter_chips[name] = chip;
            chips_box.append (chip);
        }

        top_result_bin = new Adw.Bin ();

        var top_result_label = new Gtk.Label (_("Top Result")) {
            xalign = 0,
            margin_start = 6
        };
        top_result_label.add_css_class ("heading");

        top_result_section = new Gtk.Box (Gtk.Orientation.VERTICAL, 6) {
            margin_start = 12,
            margin_end = 12,
            margin_top = 12
        };
        top_result_section.append (top_result_label);
        top_result_section.append (top_result_bin);

        songs_shelf = new Widgets.Shelf (_("Songs")) {
            external_see_all = true
        };
        songs_shelf.see_all.connect (() => select_filter ("songs"));
        songs_shelf.row_activated.connect ((index) => {
            remember_search ();
            Services.Player.get_default ().play_from (song_results, index);
        });

        albums_shelf = new Widgets.Shelf (_("Albums")) {
            external_see_all = true
        };
        albums_shelf.collapsed = false;
        albums_shelf.row_activated.connect (() => remember_search ());

        artists_shelf = new Widgets.Shelf (_("Artists")) {
            external_see_all = true
        };
        artists_shelf.see_all.connect (() => select_filter ("artists"));
        artists_shelf.row_activated.connect ((index) => {
            remember_search ();
            open_artist (artist_results[index]);
        });

        playlists_shelf = new Widgets.Shelf (_("Playlists")) {
            external_see_all = true
        };
        playlists_shelf.see_all.connect (() => select_filter ("playlists"));
        playlists_shelf.row_activated.connect (() => remember_search ());

        var results_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
            margin_bottom = 64
        };
        results_box.append (top_result_section);
        results_box.append (songs_shelf);
        results_box.append (build_albums_carousel ());
        results_box.append (albums_shelf);
        results_box.append (artists_shelf);
        results_box.append (playlists_shelf);

        results_window = new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            child = results_box,
            vexpand = true
        };

        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        page.append (new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.EXTERNAL,
            vscrollbar_policy = Gtk.PolicyType.NEVER,
            child = chips_box
        });
        page.append (results_window);

        return page;
    }

    private Gtk.Widget build_albums_carousel () {
        var title_label = new Gtk.Label (_("Albums")) {
            xalign = 0,
            hexpand = true,
            margin_start = 6
        };
        title_label.add_css_class ("heading");

        var see_all_button = new Gtk.Button.with_label (_("See All")) {
            valign = Gtk.Align.CENTER
        };
        see_all_button.add_css_class ("flat");
        see_all_button.add_css_class ("caption-heading");
        see_all_button.add_css_class ("accent");
        see_all_button.clicked.connect (() => select_filter ("albums"));

        var header = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
            margin_start = 12,
            margin_end = 12
        };
        header.append (title_label);
        header.append (see_all_button);

        albums_carousel = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
            margin_start = 8,
            margin_end = 8
        };
        albums_carousel.add_css_class ("album-carousel");

        albums_carousel_section = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        albums_carousel_section.append (header);
        albums_carousel.halign = Gtk.Align.START;
        albums_carousel_section.append (new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.AUTOMATIC,
            vscrollbar_policy = Gtk.PolicyType.NEVER,
            child = new Gtk.Viewport (null, null) {
                hscroll_policy = Gtk.ScrollablePolicy.NATURAL,
                child = albums_carousel
            }
        });

        return albums_carousel_section;
    }

    private static Gtk.ToggleButton build_chip (string label) {
        var chip = new Gtk.ToggleButton.with_label (label);
        chip.add_css_class ("chip");
        return chip;
    }

    private void select_filter (string name) {
        filter_chips[name].active = true;
    }

    private void on_scope_toggled () {
        if (signed_out ()) {
            return;
        }

        string scope = catalog_chip.active ? "catalog" : "library";
        if (Byte.Application.settings.get_string ("search-scope") != scope) {
            Byte.Application.settings.set_string ("search-scope", scope);
        }
    }

    private void update_scope_chips () {
        library_chip.visible = !signed_out ();

        if (in_catalog ()) {
            catalog_chip.active = true;
        } else {
            library_chip.active = true;
        }
    }

    private void update_recent () {
        recent_list.remove_all ();

        foreach (string term in Byte.Application.settings.get_strv ("recent-searches")) {
            var row = new Adw.ActionRow () {
                title = Markup.escape_text (term),
                activatable = true
            };
            row.add_prefix (new Gtk.Image.from_icon_name ("document-open-recent-symbolic"));

            var remove_button = new Gtk.Button.from_icon_name ("window-close-symbolic") {
                valign = Gtk.Align.CENTER,
                tooltip_text = _("Remove")
            };
            remove_button.add_css_class ("flat");
            remove_button.add_css_class ("circular");
            remove_button.clicked.connect (() => remove_recent (term));
            row.add_suffix (remove_button);

            row.activated.connect (() => {
                search_entry.text = term;
                search_entry.set_position (-1);
            });

            recent_list.append (row);
        }

        if (search_entry.text.strip () == "") {
            show_idle_page ();
        }
    }

    private void remember_search () {
        string term = search_entry.text.strip ();
        if (term == "") {
            return;
        }

        string[] recent = { term };
        foreach (string item in Byte.Application.settings.get_strv ("recent-searches")) {
            if (recent.length >= RECENT_LIMIT) {
                break;
            }

            if (item.casefold () != term.casefold ()) {
                recent += item;
            }
        }

        Byte.Application.settings.set_strv ("recent-searches", recent);
    }

    private void remove_recent (string term) {
        string[] recent = {};
        foreach (string item in Byte.Application.settings.get_strv ("recent-searches")) {
            if (item != term) {
                recent += item;
            }
        }

        Byte.Application.settings.set_strv ("recent-searches", recent);
    }

    private void invalidate_library () {
        library_songs = null;
        library_artists = null;
        library_albums = null;

        if (!in_catalog () && search_entry.text.strip () != "") {
            search ();
        }
    }

    private bool in_catalog () {
        return signed_out () || Byte.Application.settings.get_string ("search-scope") == "catalog";
    }

    private static bool signed_out () {
        return Byte.Engine.get_default ().state == Byte.EngineState.SIGNED_OUT;
    }

    private void show_idle_page () {
        if (Byte.Application.settings.get_strv ("recent-searches").length > 0) {
            stack.visible_child_name = "recent";
            return;
        }

        empty_page.title = in_catalog () ? _("Search Apple Music") : _("Search Your Library");
        empty_page.description = in_catalog ()
            ? _("Find songs, albums and playlists.")
            : _("Find songs, artists and albums.");
        stack.visible_child_name = "empty";
    }

    private void search () {
        uint serial = ++search_serial;
        string term = search_entry.text.strip ();

        if (term == "") {
            show_idle_page ();
            return;
        }

        if (in_catalog ()) {
            stack.visible_child_name = "loading";
            search_catalog.begin (term, serial);
        } else {
            search_library (term);
        }
    }

    private void search_library (string term) {
        if (library_songs == null) {
            var database = Services.Database.get_default ();
            library_songs = database.get_songs_collection ();
            library_artists = database.get_artists ();
            library_albums = database.get_albums ();
        }

        string[] words = TextSearch.split_words (term);

        song_results.remove_all ();
        foreach (var song in library_songs) {
            if (song_results.get_n_items () >= LIBRARY_SONGS_LIMIT) {
                break;
            }

            if (TextSearch.matches (song.search_key, words)) {
                song_results.append (song);
            }
        }

        artist_results = new GenericArray<Objects.Artist> ();
        foreach (var artist in library_artists) {
            if (artist_results.length >= LIBRARY_GROUPS_LIMIT) {
                break;
            }

            if (TextSearch.matches (artist.search_key, words)) {
                artist_results.add (artist);
            }
        }

        album_results = new GenericArray<Objects.Album> ();
        foreach (var album in library_albums) {
            if (album_results.length >= LIBRARY_GROUPS_LIMIT) {
                break;
            }

            if (TextSearch.matches (album.search_key, words)) {
                album_results.add (album);
            }
        }

        catalog_albums = new GenericArray<Objects.MediaItem> ();
        catalog_playlists = new GenericArray<Objects.MediaItem> ();

        show_results ();
    }

    private async void search_catalog (string term, uint serial) {
        Json.Object results;
        try {
            results = yield Byte.Engine.get_default ().search_catalog (term);
        } catch (Error e) {
            warning ("Catalog search failed: %s", e.message);
            if (serial == search_serial) {
                stack.visible_child_name = "no-results";
            }
            return;
        }

        if (serial != search_serial) {
            return;
        }

        song_results.remove_all ();
        int position = 0;
        foreach (var element in array_member (results, "songs")) {
            var song = Objects.Song.from_json (element.get_object (), position++);
            if (song != null) {
                song_results.append (song);
            }
        }

        catalog_albums = media_items (results, "albums");
        catalog_playlists = media_items (results, "playlists");
        artist_results = new GenericArray<Objects.Artist> ();
        foreach (var element in array_member (results, "artists")) {
            var artist = Objects.Artist.from_catalog_json (element.get_object ());
            if (artist != null) {
                artist_results.add (artist);
            }
        }
        album_results = new GenericArray<Objects.Album> ();

        show_results ();
    }

    private void show_results () {
        var song_rows = new GenericArray<Gtk.Widget> ();
        for (uint i = 0; i < song_results.get_n_items (); i++) {
            var row = new Widgets.SongRow ();
            row.bind ((Objects.Song) song_results.get_item (i));
            song_rows.add (row);
        }

        var artist_rows = new GenericArray<Gtk.Widget> ();
        foreach (var artist in artist_results) {
            var row = new Widgets.ArtistRow ();
            row.bind (artist);
            artist_rows.add (row);
        }

        var album_rows = new GenericArray<Gtk.Widget> ();
        foreach (var album in album_results) {
            album_rows.add (new Widgets.AlbumRow (album));
        }
        foreach (var item in catalog_albums) {
            album_rows.add (new Widgets.MediaRow (item));
        }

        var playlist_rows = new GenericArray<Gtk.Widget> ();
        foreach (var item in catalog_playlists) {
            playlist_rows.add (new Widgets.MediaRow (item));
        }

        songs_shelf.set_rows (song_rows);
        artists_shelf.set_rows (artist_rows);
        albums_shelf.set_rows (album_rows);
        playlists_shelf.set_rows (playlist_rows);
        albums_shelf.collapsed = false;

        fill_albums_carousel ();
        fill_top_result ();

        int album_count = album_results.length + catalog_albums.length;
        filter_chips["songs"].visible = song_results.get_n_items () > 0;
        filter_chips["albums"].visible = album_count > 0;
        filter_chips["artists"].visible = artist_results.length > 0;
        filter_chips["playlists"].visible = catalog_playlists.length > 0;

        if (!filter_chips[filter].visible) {
            select_filter ("all");
        }

        int total = (int) song_results.get_n_items () + album_count + artist_results.length + catalog_playlists.length;
        stack.visible_child_name = total > 0 ? "results" : "no-results";
        apply_filter ();
    }

    private void apply_filter () {
        bool all = filter == "all";
        int album_count = album_results.length + catalog_albums.length;

        top_result_section.visible = all && top_result_bin.child != null;

        songs_shelf.visible = (all || filter == "songs") && song_results.get_n_items () > 0;
        songs_shelf.collapsed = all;

        albums_carousel_section.visible = all && album_count > 0;
        albums_shelf.visible = filter == "albums" && album_count > 0;

        artists_shelf.visible = (all || filter == "artists") && artist_results.length > 0;
        artists_shelf.collapsed = all;

        playlists_shelf.visible = (all || filter == "playlists") && catalog_playlists.length > 0;
        playlists_shelf.collapsed = all;

        results_window.vadjustment.value = 0;
    }

    private void fill_albums_carousel () {
        for (var child = albums_carousel.get_first_child (); child != null; child = albums_carousel.get_first_child ()) {
            albums_carousel.remove (child);
        }

        int count = album_results.length + catalog_albums.length;
        for (int i = 0; i < count; i++) {
            var cell = new Widgets.AlbumCell (CAROUSEL_COVER_SIZE);
            if (i < album_results.length) {
                cell.bind (album_results[i]);
            } else {
                var item = catalog_albums[i - album_results.length];
                cell.set_content (item.title, item.subtitle, item.artwork_url);
            }

            var button = new Gtk.Button () {
                child = cell
            };
            button.add_css_class ("flat");
            button.add_css_class ("album-card");

            int index = i;
            button.clicked.connect (() => activate_album (index));

            albums_carousel.append (button);
        }
    }

    private void open_artist (Objects.Artist artist) {
        if (artist.remote_id != null) {
            activate_action_variant ("win.show-remote-artist", artist.to_remote_variant ());
        } else {
            activate_action_variant ("win.show-artist", new Variant.string (artist.name));
        }
    }

    private void activate_album (int index) {
        remember_search ();

        if (index < album_results.length) {
            var album = album_results[index];
            activate_action_variant ("win.show-album", new Variant ("(ss)", album.artist, album.title));
        } else {
            activate_action_variant ("win.show-remote-album", catalog_albums[index - album_results.length].to_album_variant ());
        }
    }

    private void fill_top_result () {
        bool artist_wins = artist_results.length > 0 && (artist_results[0].remote_id == null
            || artist_results[0].name.casefold () == search_entry.text.strip ().casefold ());

        if (artist_wins) {
            var artist = artist_results[0];
            var avatar = new Adw.Avatar (56, artist.name, true);
            Services.ArtworkCache.get_default ().load_avatar (avatar, artist.artwork_url);

            string subtitle = artist.remote_id != null && artist.genre == null
                ? _("Artist")
                : _("Artist · %s").printf (artist.summary);

            set_top_result (avatar, artist.name, subtitle,
                () => {
                    open_artist (artist);
                },
                () => {
                    if (artist.remote_id != null) {
                        play_remote_artist.begin (artist.remote_id);
                    } else {
                        play_songs (Services.Database.get_default ().get_artist_songs (artist.name));
                    }
                });
        } else if (album_results.length > 0) {
            var album = album_results[0];
            set_top_result (build_artwork (album.artwork_url), album.title, _("Album · %s").printf (album.artist),
                () => {
                    activate_action_variant ("win.show-album", new Variant ("(ss)", album.artist, album.title));
                },
                () => {
                    play_songs (Services.Database.get_default ().get_album_songs (album.artist, album.title));
                });
        } else if (song_results.get_n_items () > 0) {
            var song = (Objects.Song) song_results.get_item (0);
            set_top_result (build_artwork (song.artwork_url), song.title, _("Song · %s").printf (song.artist),
                () => {
                    Services.Player.get_default ().play_from (song_results, 0);
                },
                () => {
                    Services.Player.get_default ().play_from (song_results, 0);
                });
        } else if (catalog_albums.length > 0) {
            var item = catalog_albums[0];
            set_top_result (build_artwork (item.artwork_url), item.title, _("Album · %s").printf (item.subtitle),
                () => {
                    activate_action_variant ("win.show-remote-album", item.to_album_variant ());
                },
                () => {
                    Services.Player.get_default ().play_item (item);
                });
        } else {
            top_result_bin.child = null;
        }
    }

    private static Gtk.Widget build_artwork (string? url) {
        var artwork = new Widgets.Artwork (56);
        artwork.load (url);
        return artwork;
    }

    private void set_top_result (Gtk.Widget artwork, string title, string subtitle,
                                 owned ActionCallback open, owned ActionCallback play) {
        var title_label = new Gtk.Label (title) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        title_label.add_css_class ("title-4");

        var subtitle_label = new Gtk.Label (subtitle) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        subtitle_label.add_css_class ("dimmed");
        subtitle_label.add_css_class ("caption");

        var labels_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) {
            hexpand = true,
            valign = Gtk.Align.CENTER
        };
        labels_box.append (title_label);
        labels_box.append (subtitle_label);

        var play_button = new Gtk.Button.from_icon_name ("media-playback-start-symbolic") {
            valign = Gtk.Align.CENTER,
            tooltip_text = _("Play")
        };
        play_button.add_css_class ("circular");
        play_button.add_css_class ("suggested-action");
        play_button.clicked.connect (() => {
            remember_search ();
            play ();
        });

        var card = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        card.add_css_class ("card");
        card.add_css_class ("activatable");
        card.add_css_class ("top-result");
        card.append (artwork);
        card.append (labels_box);
        card.append (play_button);

        var click = new Gtk.GestureClick ();
        click.released.connect (() => {
            remember_search ();
            open ();
        });
        card.add_controller (click);

        top_result_bin.child = card;
    }

    private delegate void ActionCallback ();

    private async void play_remote_artist (string id) {
        try {
            var catalog = yield Byte.Engine.get_default ().fetch_artist_catalog (id);
            var songs = new GenericArray<Objects.Song> ();
            int position = 0;
            foreach (var element in array_member (catalog, "songs")) {
                var song = Objects.Song.from_json (element.get_object (), position++);
                if (song != null) {
                    songs.add (song);
                }
            }

            play_songs (songs);
        } catch (Error e) {
            warning ("Loading artist %s failed: %s", id, e.message);
        }
    }

    private static void play_songs (GenericArray<Objects.Song> songs) {
        var store = new GLib.ListStore (typeof (Objects.Song));
        foreach (var song in songs) {
            store.append (song);
        }

        Services.Player.get_default ().play_from (store, 0);
    }

    private static GenericArray<Objects.MediaItem> media_items (Json.Object json, string member) {
        var items = new GenericArray<Objects.MediaItem> ();
        foreach (var element in array_member (json, member)) {
            var item = Objects.MediaItem.from_json (element.get_object ());
            if (item != null) {
                items.add (item);
            }
        }

        return items;
    }

    private static GenericArray<Json.Node> array_member (Json.Object json, string member) {
        var nodes = new GenericArray<Json.Node> ();
        if (!json.has_member (member) || json.get_member (member).get_node_type () != Json.NodeType.ARRAY) {
            return nodes;
        }

        foreach (var element in json.get_array_member (member).get_elements ()) {
            if (element.get_node_type () == Json.NodeType.OBJECT) {
                nodes.add (element);
            }
        }

        return nodes;
    }
}
