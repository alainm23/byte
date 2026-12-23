/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.MainWindow : Adw.ApplicationWindow {
    private Byte.Engine engine;
    private Adw.ToastOverlay toast_overlay;
    private Adw.BottomSheet bottom_sheet;
    private Byte.SessionView session_view;
    private Adw.WindowTitle window_title;
    private Adw.OverlaySplitView split_view;
    private Gtk.Stack content_stack;
    private Adw.NavigationView navigation_view;
    private Adw.NavigationPage root_page;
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

        Byte.Application.settings.bind ("window-width", this, "default-width", SettingsBindFlags.DEFAULT);
        Byte.Application.settings.bind ("window-height", this, "default-height", SettingsBindFlags.DEFAULT);
        if (Byte.Application.settings.get_boolean ("window-maximized")) {
            maximize ();
        }
        Byte.Application.settings.bind ("window-maximized", this, "maximized", SettingsBindFlags.SET);

        var menu_button = new Gtk.ToggleButton () {
            icon_name = "open-menu-symbolic",
            tooltip_text = _("Main Menu")
        };

        var search_button = new Gtk.Button.from_icon_name ("system-search-symbolic") {
            tooltip_text = _("Search")
        };

        window_title = new Adw.WindowTitle (_("Songs"), "");

        var header_bar = new Adw.HeaderBar () {
            title_widget = window_title
        };
        header_bar.pack_start (menu_button);
        header_bar.pack_end (search_button);

        var player = Services.Player.get_default ();

        var songs_view = new Byte.SongsView ();
        songs_view.song_activated.connect ((songs, position) => {
            player.play_from (songs, position);
        });
        songs_view.play_requested.connect ((songs, shuffled) => {
            player.play_all (songs, shuffled);
        });

        var toolbar_view = new Adw.ToolbarView ();
        toolbar_view.add_top_bar (header_bar);
        content_stack = new Gtk.Stack () {
            transition_type = Gtk.StackTransitionType.CROSSFADE
        };
        content_stack.add_named (songs_view, "songs");
        content_stack.add_named (new Byte.HomeView (), "home");
        toolbar_view.content = content_stack;

        // Detail pages bring their own header; the sections share the one above.
        root_page = new Adw.NavigationPage (toolbar_view, _("Byte"));
        navigation_view = new Adw.NavigationView ();
        navigation_view.add (root_page);

        content_stack.add_named (new Byte.ArtistsView (), "artists");
        content_stack.add_named (new Byte.AlbumsView (), "albums");

        // Clicking or dragging up the bottom bar opens the now playing sheet.
        var player_sheet = new Adw.BottomSheet () {
            content = navigation_view,
            bottom_bar = new Byte.Widgets.PlayerBar (),
            sheet = new Byte.NowPlayingView ()
        };
        player.bind_property ("has-track", player_sheet, "reveal-bottom-bar", BindingFlags.SYNC_CREATE);
        player.bind_property ("has-track", player_sheet, "can-open", BindingFlags.SYNC_CREATE);
        player.notify["has-track"].connect (() => {
            if (!player.has_track) {
                player_sheet.open = false;
            }
        });

        var sidebar = new Byte.Widgets.Sidebar ();

        split_view = new Adw.OverlaySplitView () {
            sidebar = sidebar,
            content = player_sheet
        };
        split_view.bind_property ("show-sidebar", menu_button, "active",
            BindingFlags.SYNC_CREATE | BindingFlags.BIDIRECTIONAL);

        var breakpoint = new Adw.Breakpoint (Adw.BreakpointCondition.parse ("max-width: 600sp"));
        breakpoint.add_setter (split_view, "collapsed", true);
        breakpoint.add_setter (split_view, "show-sidebar", false);
        add_breakpoint (breakpoint);

        sidebar.section_activated.connect ((name, title) => {
            show_section (name, title);
            if (split_view.collapsed) {
                split_view.show_sidebar = false;
            }
        });

        toast_overlay = new Adw.ToastOverlay () {
            child = split_view
        };

        add_account_actions ();
        add_navigation_actions ();

        bottom_sheet = new Adw.BottomSheet () {
            content = toast_overlay,
            can_close = false,
            show_drag_handle = false
        };

        content = bottom_sheet;

        player.error.connect (show_toast);

        session_view = new Byte.SessionView ();

        engine.notify["state"].connect (on_engine_state_changed);

        var library_sync = Services.LibrarySync.get_default ();
        library_sync.notify["syncing"].connect (update_subtitle);
        library_sync.notify["loaded"].connect (update_subtitle);
        library_sync.notify["failed"].connect (update_subtitle);
        Services.Database.get_default ().songs_changed.connect (update_subtitle);
        update_subtitle ();

        // A graceful Chrome shutdown is needed for the session to be saved.
        close_request.connect (() => {
            if (closing) {
                return false;
            }

            closing = true;
            visible = false;
            engine.shutdown.begin ((obj, res) => {
                engine.shutdown.end (res);
                close ();
            });

            return true;
        });
    }

    public void start () {
        if (Byte.Application.settings.get_boolean ("onboarding-completed")) {
            show_session_sheet ();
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

    private void finish_onboarding () {
        Byte.Application.settings.set_boolean ("onboarding-completed", true);
        show_session_sheet ();
    }

    private void show_session_sheet () {
        session_view.update (engine.state);
        bottom_sheet.sheet = session_view;
        bottom_sheet.open = true;
    }

    private void on_engine_state_changed () {
        switch (engine.state) {
            case Byte.EngineState.STARTING:
            case Byte.EngineState.SIGNING_IN:
                if (bottom_sheet.sheet == session_view) {
                    session_view.update (engine.state);
                }
                break;
            case Byte.EngineState.ERROR:
                close_session_sheet ();
                show_toast (engine.error_message ?? _("Something went wrong"));
                break;
            case Byte.EngineState.READY:
                close_session_sheet ();
                Services.LibrarySync.get_default ().sync.begin ();
                Services.HomeFeed.get_default ().refresh.begin ();
                break;
            default:
                close_session_sheet ();
                break;
        }
    }

    private void show_section (string name, string title) {
        // Sections without a page yet share a placeholder until they are built.
        if (content_stack.get_child_by_name (name) == null) {
            var placeholder = new Adw.StatusPage () {
                icon_name = "applications-engineering-symbolic",
                title = _("Coming Soon"),
                description = _("This section is not available yet.")
            };
            placeholder.add_css_class ("compact");
            content_stack.add_named (placeholder, name);
        }

        navigation_view.pop_to_page (root_page);
        content_stack.visible_child_name = name;
        window_title.title = title;
        update_subtitle ();
    }

    private void show_about () {
        var dialog = new Adw.AboutDialog () {
            application_name = _("Byte"),
            application_icon = Byte.Config.APPLICATION_ID,
            developer_name = "Alain",
            developers = { "Alain" },
            version = Byte.Config.VERSION,
            license_type = Gtk.License.GPL_3_0,
            comments = _("A small and fast player for Apple Music. Byte is not affiliated with Apple.")
        };

        dialog.present (this);
    }

    // Detail pages are opened through actions so any row can do it without a reference to the window.
    private void add_navigation_actions () {
        var show_artist_action = new SimpleAction ("show-artist", VariantType.STRING);
        show_artist_action.activate.connect ((parameter) => {
            var artist = Services.Database.get_default ().get_artist (parameter.get_string ());
            if (artist != null) {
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
                navigation_view.push (new Byte.AlbumPage (album));
            }
        });
        add_action (show_album_action);
    }

    private void add_account_actions () {
        var about_action = new SimpleAction ("about", null);
        about_action.activate.connect (show_about);
        add_action (about_action);

        var sign_in_action = new SimpleAction ("sign-in", null);
        sign_in_action.activate.connect (() => {
            split_view.show_sidebar = !split_view.collapsed;
            show_session_sheet ();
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

            split_view.show_sidebar = !split_view.collapsed;
            show_session_sheet ();
            Services.Database.get_default ().replace_songs (new GenericArray<Objects.Song> ());
            engine.sign_out.begin ();
        });

        dialog.present (this);
    }

    private void show_toast (string message) {
        // Error messages are plain text and may contain characters that break markup.
        toast_overlay.add_toast (new Adw.Toast (message) {
            use_markup = false
        });
    }

    private void update_subtitle () {
        string section = content_stack.visible_child_name;
        if (section != "songs" && section != "artists" && section != "albums") {
            window_title.subtitle = "";
            return;
        }

        var library_sync = Services.LibrarySync.get_default ();

        if (library_sync.syncing) {
            if (library_sync.total > 0) {
                window_title.subtitle = _("Syncing… %d of %d").printf (library_sync.loaded, library_sync.total);
            } else {
                window_title.subtitle = _("Syncing…");
            }
            return;
        }

        if (library_sync.failed) {
            window_title.subtitle = _("Sync failed");
            return;
        }

        var database = Services.Database.get_default ();
        if (section == "albums") {
            int albums = database.get_albums_count ();
            window_title.subtitle = albums > 0 ? ngettext ("%d album", "%d albums", albums).printf (albums) : "";
            return;
        }

        if (section == "artists") {
            int artists = database.get_artists_count ();
            window_title.subtitle = artists > 0 ? ngettext ("%d artist", "%d artists", artists).printf (artists) : "";
            return;
        }

        int count = database.get_songs_count ();
        window_title.subtitle = count > 0 ? ngettext ("%d song", "%d songs", count).printf (count) : "";
    }

    private void close_session_sheet () {
        if (bottom_sheet.sheet == session_view) {
            bottom_sheet.open = false;
        }
    }
}
