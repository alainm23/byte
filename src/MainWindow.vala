/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.MainWindow : Adw.ApplicationWindow {
    private Byte.Engine engine;
    private Adw.ToastOverlay toast_overlay;
    private Adw.BottomSheet bottom_sheet;
    private Gtk.Stack root_stack;
    private Adw.BottomSheet player_sheet;
    private Byte.Widgets.HeaderTitle header_title;
    private Adw.ViewStack view_stack;
    private Adw.NavigationView navigation_view;
    private Adw.NavigationPage root_page;
    private Byte.SearchView search_view;
    private Byte.SongsView songs_page;
    private Byte.AlbumsView albums_page;
    private Byte.ArtistsView artists_page;
    private bool closing = false;

    public MainWindow (Byte.Application application) {
        Object (
            application: application,
            title: _("Byte"),
            width_request: 300,
            height_request: 400
        );
    }

    construct {
        engine = Byte.Engine.get_default ();

        if (Byte.Config.PROFILE == "development") {
            add_css_class ("devel");
        }

        Byte.Application.settings.bind ("window-width", this, "default-width", SettingsBindFlags.DEFAULT);
        Byte.Application.settings.bind ("window-height", this, "default-height", SettingsBindFlags.DEFAULT);
        if (Byte.Application.settings.get_boolean ("window-maximized")) {
            maximize ();
        }
        Byte.Application.settings.bind ("window-maximized", this, "maximized", SettingsBindFlags.SET);

        songs_page = new Byte.SongsView ();
        albums_page = new Byte.AlbumsView ();
        artists_page = new Byte.ArtistsView ();
        search_view = new Byte.SearchView ();

        view_stack = new Adw.ViewStack ();
        view_stack.add_titled_with_icon (new Byte.HomeView (), "home", _("Home"), "go-home-symbolic");
        view_stack.add_titled_with_icon (build_account_gate (new Byte.LibraryView (), "audio-x-generic-symbolic",
            _("Your Library")), "library", _("Library"), "audio-x-generic-symbolic");
        view_stack.add_titled_with_icon (build_account_gate (new Byte.PlaylistsView (), "view-list-bullet-symbolic",
            _("Your Playlists")), "playlists", _("Playlists"),
            "view-list-bullet-symbolic");
        view_stack.add_titled_with_icon (search_view, "search", _("Search"), "system-search-symbolic");

        header_title = new Byte.Widgets.HeaderTitle ();

        var header_bar = new Adw.HeaderBar () {
            title_widget = header_title
        };
        header_bar.pack_start (new Byte.Widgets.AccountButton ());

        var root_toolbar = new Adw.ToolbarView () {
            content = view_stack
        };
        root_toolbar.add_top_bar (header_bar);

        root_page = new Adw.NavigationPage (root_toolbar, _("Byte"));
        navigation_view = new Adw.NavigationView ();
        navigation_view.add (root_page);

        var player = Services.Player.get_default ();
        var now_playing = new Byte.NowPlayingView ();

        player_sheet = new Adw.BottomSheet () {
            content = navigation_view,
            bottom_bar = new Byte.Widgets.PlayerBar (),
            sheet = now_playing
        };
        player_sheet.notify["open"].connect (() => {
            if (!player_sheet.open) {
                now_playing.show_artwork ();
            }
        });
        player.bind_property ("has-track", player_sheet, "reveal-bottom-bar", BindingFlags.SYNC_CREATE);
        player.bind_property ("has-track", player_sheet, "can-open", BindingFlags.SYNC_CREATE);
        player.notify["has-track"].connect (() => {
            if (!player.has_track) {
                player_sheet.open = false;
            }
        });

        var switcher_bar = new Adw.ViewSwitcherBar () {
            stack = view_stack,
            reveal = true
        };

        var main_toolbar = new Adw.ToolbarView () {
            content = player_sheet
        };
        main_toolbar.add_bottom_bar (switcher_bar);

        var view_switcher = find_child (switcher_bar, typeof (Adw.ViewSwitcher));
        if (view_switcher != null) {
            view_switcher.margin_start = 0;
            view_switcher.margin_end = 0;
            view_switcher.margin_bottom = 6;
            view_switcher.margin_top = 3;
        }
        player_sheet.bind_property ("open", main_toolbar, "reveal-bottom-bars",
            BindingFlags.SYNC_CREATE | BindingFlags.INVERT_BOOLEAN);

        view_stack.notify["visible-child-name"].connect (on_tab_changed);
        on_tab_changed ();

        toast_overlay = new Adw.ToastOverlay () {
            child = main_toolbar
        };

        add_account_actions ();
        add_navigation_actions ();

        bottom_sheet = new Adw.BottomSheet () {
            content = toast_overlay,
            can_close = false,
            show_drag_handle = false
        };

        root_stack = new Gtk.Stack () {
            transition_type = Gtk.StackTransitionType.CROSSFADE
        };
        root_stack.add_named (bottom_sheet, "main");
        root_stack.add_named (build_chrome_missing_page (), "chrome-missing");

        content = root_stack;

        player.error.connect (show_toast);
        player.info.connect (show_toast);

        engine.notify["state"].connect (on_engine_state_changed);

        close_request.connect (() => {
            if (closing) {
                return false;
            }

            closing = true;
            visible = false;
            Services.Player.get_default ().save_session ();
            engine.shutdown.begin ((obj, res) => {
                engine.shutdown.end (res);
                close ();
            });

            return true;
        });
    }

    public void start () {
        if (Byte.Application.settings.get_boolean ("onboarding-completed")) {
            engine.start.begin ();
            return;
        }

        var onboarding = new Byte.OnboardingView ();

        onboarding.sign_in_requested.connect (() => {
            finish_onboarding ();
            engine.sign_in.begin ();
        });

        onboarding.explore_requested.connect (() => {
            finish_onboarding ();
            engine.start.begin ();
        });

        bottom_sheet.sheet = onboarding;
        bottom_sheet.open = true;
    }

    private void on_tab_changed () {
        header_title.title = view_stack.get_page (view_stack.visible_child).title;
        navigation_view.pop_to_page (root_page);

        if (view_stack.visible_child_name == "search") {
            search_view.focus_entry ();
        }
    }

    private void finish_onboarding () {
        Byte.Application.settings.set_boolean ("onboarding-completed", true);
        bottom_sheet.open = false;
    }

    private void on_engine_state_changed () {
        root_stack.visible_child_name = engine.state == Byte.EngineState.CHROME_MISSING ? "chrome-missing" : "main";

        switch (engine.state) {
            case Byte.EngineState.ERROR:
                show_toast (engine.error_message ?? _("Something went wrong"));
                break;
            case Byte.EngineState.READY:
                Services.LibrarySync.get_default ().sync.begin ();
                Services.HomeFeed.get_default ().refresh.begin ();
                break;
            case Byte.EngineState.SIGNED_OUT:
                Services.HomeFeed.get_default ().refresh.begin ();
                break;
            default:
                break;
        }
    }

    private Gtk.Widget build_chrome_missing_page () {
        var download_button = new Gtk.Button.with_label (_("Download Google Chrome")) {
            halign = Gtk.Align.CENTER
        };
        download_button.add_css_class ("pill");
        download_button.add_css_class ("suggested-action");
        download_button.clicked.connect (() => {
            new Gtk.UriLauncher ("https://www.google.com/chrome/").launch.begin (this, null);
        });

        var retry_button = new Gtk.Button.with_label (_("Try Again")) {
            halign = Gtk.Align.CENTER
        };
        retry_button.add_css_class ("pill");
        retry_button.clicked.connect (() => engine.start.begin ());

        var buttons_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12) {
            halign = Gtk.Align.CENTER
        };
        buttons_box.append (download_button);
        buttons_box.append (retry_button);

        var status_page = new Adw.StatusPage () {
            icon_name = "web-browser-symbolic",
            title = _("Google Chrome Is Required"),
            description = _("Apple protects its music with DRM that only Google Chrome can play on Linux. Install it, then try again."),
            child = buttons_box
        };
        status_page.add_css_class ("compact");

        var toolbar_view = new Adw.ToolbarView () {
            content = status_page
        };
        toolbar_view.add_top_bar (new Adw.HeaderBar () {
            show_title = false
        });

        return toolbar_view;
    }

    private Gtk.Widget build_account_gate (Gtk.Widget content, string icon_name, string title) {
        var sign_in_button = new Widgets.PillButton ("avatar-default-symbolic", _("Sign In")) {
            action_name = "win.sign-in",
            halign = Gtk.Align.CENTER
        };
        sign_in_button.add_css_class ("suggested-action");

        var status_page = new Adw.StatusPage () {
            icon_name = icon_name,
            title = title,
            description = _("Sign in to Apple Music to see your music here."),
            child = sign_in_button
        };
        status_page.add_css_class ("compact");

        var stack = new Gtk.Stack ();
        stack.add_named (content, "content");
        stack.add_named (status_page, "signed-out");

        engine.notify["state"].connect (() => {
            stack.visible_child_name = engine.state == Byte.EngineState.SIGNED_OUT ? "signed-out" : "content";
        });

        return stack;
    }

    private void show_shortcuts () {
        var section = new Adw.ShortcutsSection (_("General"));
        section.add (new Adw.ShortcutsItem (_("Search"), "<Control>f"));
        section.add (new Adw.ShortcutsItem (_("Sync Library"), "<Control>r"));
        section.add (new Adw.ShortcutsItem (_("Keyboard Shortcuts"), "<Control>question"));

        var dialog = new Adw.ShortcutsDialog ();
        dialog.add (section);
        dialog.present (this);
    }

    private void show_about () {
        Adw.AboutDialog dialog;
        if (Byte.Config.PROFILE == "development") {
            dialog = new Adw.AboutDialog () {
                application_name = "Byte",
                version = Byte.Config.VERSION,
                license_type = Gtk.License.GPL_3_0
            };
        } else {
            dialog = new Adw.AboutDialog.from_appdata ("/io/github/alainm23/byte/metainfo.xml", Byte.Config.VERSION);
        }

        dialog.application_icon = Byte.Config.APPLICATION_ID;
        dialog.developer_name = "Alain";
        dialog.developers = { "Alain" };
        dialog.website = "https://github.com/alainm23/byte";
        dialog.issue_url = "https://github.com/alainm23/byte/issues";
        dialog.present (this);
    }

    private void add_navigation_actions () {
        var show_library_action = new SimpleAction ("show-library", VariantType.STRING);
        show_library_action.activate.connect ((parameter) => {
            Adw.NavigationPage page;
            switch (parameter.get_string ()) {
                case "albums":
                    page = albums_page;
                    break;
                case "artists":
                    page = artists_page;
                    break;
                default:
                    page = songs_page;
                    break;
            }

            if (page.get_parent () == null) {
                navigation_view.push (page);
            }
        });
        add_action (show_library_action);

        var show_artist_action = new SimpleAction ("show-artist", VariantType.STRING);
        show_artist_action.activate.connect ((parameter) => {
            var artist = Services.Database.get_default ().get_artist (parameter.get_string ());
            if (artist != null) {
                player_sheet.open = false;
                navigation_view.push (new Byte.ArtistPage (artist));
            }
        });
        add_action (show_artist_action);

        var show_album_action = new SimpleAction ("show-album", new VariantType ("(ss)"));
        show_album_action.activate.connect ((parameter) => {
            string artist_name, album_title;
            parameter.get ("(ss)", out artist_name, out album_title);

            var album = Services.Database.get_default ().get_album (artist_name, album_title);
            if (album != null) {
                player_sheet.open = false;
                navigation_view.push (new Byte.AlbumPage (album));
            }
        });
        add_action (show_album_action);

        var show_remote_artist_action = new SimpleAction ("show-remote-artist", new VariantType ("(sss)"));
        show_remote_artist_action.activate.connect ((parameter) => {
            string id, name, artwork_url;
            parameter.get ("(sss)", out id, out name, out artwork_url);

            var artist = new Objects.Artist () {
                name = name,
                remote_id = id,
                artwork_url = artwork_url != "" ? artwork_url : null
            };

            player_sheet.open = false;
            navigation_view.push (new Byte.ArtistPage (artist));
        });
        add_action (show_remote_artist_action);

        var show_remote_album_action = new SimpleAction ("show-remote-album", new VariantType ("(ssss)"));
        show_remote_album_action.activate.connect ((parameter) => {
            string id, title, artist, artwork_url;
            parameter.get ("(ssss)", out id, out title, out artist, out artwork_url);

            var album = new Objects.Album () {
                title = title,
                artist = artist,
                artwork_url = artwork_url != "" ? artwork_url : null
            };

            player_sheet.open = false;
            navigation_view.push (new Byte.AlbumPage.remote (album, id));
        });
        add_action (show_remote_album_action);

        var show_playlist_action = new SimpleAction ("show-playlist", VariantType.STRING);
        show_playlist_action.activate.connect ((parameter) => {
            var playlist = Services.Database.get_default ().get_playlist (parameter.get_string ());
            if (playlist != null) {
                navigation_view.push (new Byte.PlaylistView (playlist));
            }
        });
        add_action (show_playlist_action);

        var show_remote_playlist_action = new SimpleAction ("show-remote-playlist", new VariantType ("(sss)"));
        show_remote_playlist_action.activate.connect ((parameter) => {
            string id, name, artwork_url;
            parameter.get ("(sss)", out id, out name, out artwork_url);

            var playlist = Services.Database.get_default ().get_playlist (id);
            player_sheet.open = false;

            if (playlist != null) {
                navigation_view.push (new Byte.PlaylistView (playlist));
                return;
            }

            playlist = new Objects.Playlist () {
                id = id,
                name = name,
                artwork_url = artwork_url != "" ? artwork_url : null
            };
            navigation_view.push (new Byte.PlaylistView.remote (playlist));
        });
        add_action (show_remote_playlist_action);

        var search_action = new SimpleAction ("search", null);
        search_action.activate.connect (() => {
            view_stack.visible_child_name = "search";
            search_view.focus_entry ();
        });
        add_action (search_action);
    }

    private void add_account_actions () {
        var about_action = new SimpleAction ("about", null);
        about_action.activate.connect (show_about);
        add_action (about_action);

        var sync_action = new SimpleAction ("sync", null);
        sync_action.activate.connect (() => {
            if (engine.state == Byte.EngineState.READY) {
                Services.LibrarySync.get_default ().sync.begin ();
            }
        });
        add_action (sync_action);

        var shortcuts_action = new SimpleAction ("show-shortcuts", null);
        shortcuts_action.activate.connect (show_shortcuts);
        add_action (shortcuts_action);

        var sign_in_action = new SimpleAction ("sign-in", null);
        sign_in_action.activate.connect (() => {
            engine.sign_in.begin ();
        });
        add_action (sign_in_action);

        var sign_out_action = new SimpleAction ("sign-out", null);
        sign_out_action.activate.connect (confirm_sign_out);
        add_action (sign_out_action);
    }

    private void confirm_sign_out () {
        var dialog = new Adw.AlertDialog (
            _("Sign Out of Apple Music?"),
            _("Your library will be removed from this computer. You can sign in again at any time.")
        );
        dialog.add_response ("cancel", _("Cancel"));
        dialog.add_response ("sign-out", _("Sign Out"));
        dialog.set_response_appearance ("sign-out", Adw.ResponseAppearance.DESTRUCTIVE);
        dialog.default_response = "cancel";
        dialog.close_response = "cancel";

        dialog.response.connect ((response) => {
            if (response != "sign-out") {
                return;
            }

            Services.Database.get_default ().clear_all ();
            Services.Player.get_default ().clear_session ();
            Services.HomeFeed.get_default ().clear ();
            Byte.Application.settings.set_int64 ("last-synced", 0);
            engine.sign_out.begin ();
        });

        dialog.present (this);
    }

    private void show_toast (string message) {
        toast_overlay.add_toast (new Adw.Toast (message) {
            use_markup = false
        });
    }

    private static Gtk.Widget? find_child (Gtk.Widget parent, Type type) {
        for (var child = parent.get_first_child (); child != null; child = child.get_next_sibling ()) {
            if (child.get_type ().is_a (type)) {
                return child;
            }

            var found = find_child (child, type);
            if (found != null) {
                return found;
            }
        }

        return null;
    }
}
