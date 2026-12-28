/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.NowPlayingView : Adw.Bin {
    private const int ARTWORK_SIZE = 240;
    private const int COLOR_SAMPLE_SIZE = 16;
    private const uint SEEK_DELAY_MS = 150;
    private const int64 SEEK_HOLD_USEC = 1000000;

    private Services.Player player;
    private Gtk.Scale progress_scale;
    private Gtk.Label elapsed_label;
    private Gtk.Label remaining_label;
    private GLib.Menu track_menu;
    private Gtk.Button play_button;
    private Gtk.Image play_icon;
    private Gtk.Stack play_stack;
    private Gtk.Button shuffle_button;
    private Gtk.Button repeat_button;
    private Gtk.Stack top_stack;
    private Gtk.ToggleButton queue_button;
    private Gtk.ToggleButton lyrics_button;
    private Byte.LyricsView lyrics_view;
    private Gtk.Label queue_label;
    private Gtk.Stack queue_stack;
    private Gtk.Button favorite_button;
    private uint seek_timeout_id = 0;
    private int64 hold_position_until = 0;
    private Gtk.CssProvider color_provider;
    private string? color_url = null;

    construct {
        player = Services.Player.get_default ();
        add_css_class ("now-playing");
        color_provider = new Gtk.CssProvider ();
        Gtk.StyleContext.add_provider_for_display (
            Gdk.Display.get_default (), color_provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1
        );

        var artwork = new Widgets.Artwork (ARTWORK_SIZE);
        artwork.add_css_class ("large");

        var title_label = new Gtk.Label (null) {
            halign = Gtk.Align.START,
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        title_label.add_css_class ("title-3");

        var artist_label = new Gtk.Label (null) {
            halign = Gtk.Align.START,
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        artist_label.add_css_class ("dim-label");

        var labels_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4) {
            hexpand = true,
            valign = Gtk.Align.CENTER
        };
        labels_box.append (title_label);
        labels_box.append (artist_label);
        labels_box.append (build_preview_badge ());

        favorite_button = new Gtk.Button.from_icon_name ("non-starred-symbolic") {
            valign = Gtk.Align.CENTER
        };
        favorite_button.add_css_class ("flat");
        favorite_button.add_css_class ("circular");
        favorite_button.clicked.connect (() => player.toggle_favorite ());

        var info_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        info_box.append (labels_box);
        info_box.append (favorite_button);

        progress_scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 1, 1) {
            draw_value = false,
            hexpand = true
        };

        elapsed_label = new Gtk.Label (null) {
            xalign = 0,
            hexpand = true
        };
        remaining_label = new Gtk.Label (null) {
            xalign = 1
        };
        foreach (var label in new Gtk.Label[] { elapsed_label, remaining_label }) {
            label.add_css_class ("dim-label");
            label.add_css_class ("caption");
            label.add_css_class ("numeric");
        }

        var time_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
            margin_start = 6,
            margin_end = 6
        };
        time_box.append (elapsed_label);
        time_box.append (remaining_label);

        var progress_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        progress_box.append (progress_scale);
        progress_box.append (time_box);

        var previous_button = build_control_button ("media-skip-backward-symbolic", _("Previous"), 24);

        play_icon = new Gtk.Image () {
            pixel_size = 32
        };

        play_stack = new Gtk.Stack ();
        play_stack.add_named (play_icon, "icon");
        play_stack.add_named (new Adw.Spinner (), "loading");

        play_button = new Gtk.Button () {
            child = play_stack,
            width_request = 64,
            height_request = 64
        };
        play_button.add_css_class ("flat");
        play_button.add_css_class ("circular");

        var next_button = build_control_button ("media-skip-forward-symbolic", _("Next"), 24);

        shuffle_button = build_control_button ("media-playlist-consecutive-symbolic", _("Shuffle"), 16);
        repeat_button = build_control_button ("media-playlist-repeat-symbolic", _("Repeat"), 16);

        var controls_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
            halign = Gtk.Align.CENTER
        };
        controls_box.append (shuffle_button);
        controls_box.append (previous_button);
        controls_box.append (play_button);
        controls_box.append (next_button);
        controls_box.append (repeat_button);

        var artwork_page = new Gtk.Box (Gtk.Orientation.VERTICAL, 18);
        artwork_page.append (artwork);
        artwork_page.append (info_box);

        // Homogeneous, so the queue takes exactly the room the artwork had and the
        // controls below do not move when switching.
        top_stack = new Gtk.Stack () {
            transition_type = Gtk.StackTransitionType.CROSSFADE,
            vhomogeneous = true,
            vexpand = true
        };
        top_stack.add_named (artwork_page, "artwork");
        top_stack.add_named (build_queue_page (), "queue");
        top_stack.add_named (build_lyrics_page (), "lyrics");

        queue_button = new Gtk.ToggleButton () {
            child = new Adw.ButtonContent () {
                icon_name = "view-list-bullet-symbolic",
                label = _("Up Next")
            },
            tooltip_text = _("Up Next")
        };
        queue_button.add_css_class ("flat");

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
            margin_start = 18,
            margin_end = 18,
            margin_top = 12,
            margin_bottom = 18
        };

        track_menu = new GLib.Menu ();
        var more_button = new Gtk.MenuButton () {
            icon_name = "view-more-symbolic",
            menu_model = track_menu,
            halign = Gtk.Align.END,
            tooltip_text = _("More")
        };
        more_button.add_css_class ("flat");
        more_button.add_css_class ("circular");
        // Rebuilt on every open, so "Add to Library" disappears once the song is added.
        more_button.set_create_popup_func (() => update_track_menu ());

        var actions = new SimpleActionGroup ();
        var add_to_library_action = new SimpleAction ("add-to-library", null);
        add_to_library_action.activate.connect (() => {
            var song = current_song ();
            if (song != null) {
                player.add_to_library (song);
            }
        });
        actions.add_action (add_to_library_action);

        var go_artist_action = new SimpleAction ("go-artist", null);
        go_artist_action.activate.connect (go_to_artist);
        actions.add_action (go_artist_action);

        var go_album_action = new SimpleAction ("go-album", null);
        go_album_action.activate.connect (go_to_album);
        actions.add_action (go_album_action);
        insert_action_group ("now-playing", actions);

        lyrics_button = new Gtk.ToggleButton () {
            child = new Adw.ButtonContent () {
                icon_name = "note-symbolic",
                label = _("Lyrics")
            },
            tooltip_text = _("Lyrics")
        };
        lyrics_button.add_css_class ("flat");

        // Only one of the two pages can be shown over the artwork.
        queue_button.toggled.connect (() => {
            if (queue_button.active) {
                lyrics_button.active = false;
            }
            update_top_page ();
        });
        lyrics_button.toggled.connect (() => {
            if (lyrics_button.active) {
                queue_button.active = false;
            }
            update_top_page ();
        });

        // Homogeneous and centered as a group, so both buttons get the same width
        // and sit symmetric under the play button whatever their label lengths.
        var extras_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 24) {
            halign = Gtk.Align.CENTER,
            homogeneous = true
        };
        extras_box.append (queue_button);
        extras_box.append (lyrics_button);

        box.append (more_button);
        box.append (top_stack);
        box.append (progress_box);
        box.append (controls_box);
        box.append (extras_box);

        player.notify["favorite"].connect (update_favorite_button);
        player.notify["can-favorite"].connect (update_favorite_button);
        Byte.Engine.get_default ().notify["state"].connect (update_favorite_button);
        update_favorite_button ();

        child = box;

        player.bind_property ("title", title_label, "label", BindingFlags.SYNC_CREATE);
        player.bind_property ("artist", artist_label, "label", BindingFlags.SYNC_CREATE);
        player.notify["artwork-url"].connect (() => {
            artwork.load (player.artwork_url);
            update_background ();
        });
        player.notify["position"].connect (update_progress);
        player.notify["duration"].connect (update_progress);
        player.notify["playing"].connect (update_play_button);
        player.notify["loading"].connect (update_play_button);

        artwork.load (player.artwork_url);
        update_background ();
        update_track_menu ();
        update_progress ();
        update_play_button ();

        progress_scale.change_value.connect (on_seek);
        play_button.clicked.connect (() => player.toggle ());
        previous_button.clicked.connect (() => player.previous ());
        next_button.clicked.connect (() => player.next ());
        shuffle_button.clicked.connect (() => player.shuffle = !player.shuffle);
        repeat_button.clicked.connect (() => player.cycle_repeat ());

        player.notify["shuffle"].connect (update_mode_buttons);
        player.notify["repeat-mode"].connect (update_mode_buttons);
        update_mode_buttons ();
    }

    private void update_favorite_button () {
        favorite_button.visible = Byte.Engine.get_default ().state == Byte.EngineState.READY;
        favorite_button.sensitive = player.can_favorite;
        favorite_button.icon_name = player.favorite ? "starred-symbolic" : "non-starred-symbolic";
        favorite_button.tooltip_text = player.favorite ? _("Remove from Favorites") : _("Favorite");

        if (player.favorite) {
            favorite_button.add_css_class ("accent");
        } else {
            favorite_button.remove_css_class ("accent");
        }
    }

    public void show_artwork () {
        queue_button.active = false;
        lyrics_button.active = false;
    }

    private void update_top_page () {
        if (queue_button.active) {
            top_stack.visible_child_name = "queue";
        } else if (lyrics_button.active) {
            top_stack.visible_child_name = "lyrics";
        } else {
            top_stack.visible_child_name = "artwork";
        }

        lyrics_view.active = lyrics_button.active;
    }

    private Gtk.Widget build_lyrics_page () {
        lyrics_view = new Byte.LyricsView ();

        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        page.append (build_compact_header ());
        page.append (lyrics_view);

        return page;
    }

    private Gtk.Widget build_compact_header () {
        var compact_artwork = new Widgets.Artwork (48);
        player.notify["artwork-url"].connect (() => compact_artwork.load (player.artwork_url));
        compact_artwork.load (player.artwork_url);

        var compact_title = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        compact_title.add_css_class ("heading");

        var compact_artist = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        compact_artist.add_css_class ("dimmed");
        compact_artist.add_css_class ("caption");

        player.bind_property ("title", compact_title, "label", BindingFlags.SYNC_CREATE);
        player.bind_property ("artist", compact_artist, "label", BindingFlags.SYNC_CREATE);

        var compact_labels = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) {
            hexpand = true,
            valign = Gtk.Align.CENTER
        };
        compact_labels.append (compact_title);
        compact_labels.append (compact_artist);

        var compact_header = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        compact_header.append (compact_artwork);
        compact_header.append (compact_labels);

        return compact_header;
    }

    private Gtk.Widget build_queue_page () {
        queue_label = new Gtk.Label (null) {
            xalign = 0,
            margin_top = 6
        };
        queue_label.add_css_class ("overline");
        queue_label.add_css_class ("dimmed");

        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((object) => {
            ((Gtk.ListItem) object).child = new Widgets.QueueRow ();
        });
        factory.bind.connect ((object) => {
            var list_item = (Gtk.ListItem) object;
            ((Widgets.QueueRow) list_item.child).bind ((Objects.QueueItem) list_item.item);
        });

        var list_view = new Gtk.ListView (new Gtk.NoSelection (player.queue), factory) {
            single_click_activate = true
        };
        list_view.add_css_class ("queue-list");
        list_view.activate.connect ((position) => {
            player.jump_to ((Objects.QueueItem) player.queue.get_item (position));
        });

        var empty_label = new Gtk.Label (_("Nothing up next")) {
            valign = Gtk.Align.START,
            margin_top = 24
        };
        empty_label.add_css_class ("dimmed");

        queue_stack = new Gtk.Stack () {
            vexpand = true
        };
        queue_stack.add_named (new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            child = list_view
        }, "list");
        queue_stack.add_named (empty_label, "empty");

        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        page.append (build_compact_header ());
        page.append (queue_label);
        page.append (queue_stack);

        player.queue.items_changed.connect (update_queue_label);
        update_queue_label ();

        return page;
    }

    private void update_queue_label () {
        uint count = player.queue.get_n_items ();
        queue_label.label = ngettext ("Up Next · %u Song", "Up Next · %u Songs", count).printf (count).up ();
        queue_stack.visible_child_name = count > 0 ? "list" : "empty";
    }

    private void update_mode_buttons () {
        set_mode_button (shuffle_button,
            player.shuffle ? "media-playlist-shuffle-symbolic" : "media-playlist-consecutive-symbolic",
            player.shuffle ? _("Shuffle On") : _("Shuffle Off"),
            player.shuffle);

        bool repeating = player.repeat_mode != "none";
        string tooltip;
        switch (player.repeat_mode) {
            case "all":
                tooltip = _("Repeat All");
                break;
            case "one":
                tooltip = _("Repeat One");
                break;
            default:
                tooltip = _("Repeat Off");
                break;
        }

        set_mode_button (repeat_button,
            player.repeat_mode == "one" ? "media-playlist-repeat-song-symbolic" : "media-playlist-repeat-symbolic",
            tooltip,
            repeating);
    }

    private static void set_mode_button (Gtk.Button button, string icon_name, string tooltip, bool active) {
        ((Gtk.Image) button.child).icon_name = icon_name;
        button.tooltip_text = tooltip;

        if (active) {
            button.add_css_class ("accent");
            button.remove_css_class ("dimmed");
        } else {
            button.add_css_class ("dimmed");
            button.remove_css_class ("accent");
        }
    }

    private Gtk.Button build_control_button (string icon_name, string tooltip, int pixel_size) {
        // Small icons get a smaller button so the five controls fit in the minimum window width.
        int button_size = pixel_size >= 24 ? 48 : 36;

        var button = new Gtk.Button () {
            child = new Gtk.Image.from_icon_name (icon_name) {
                pixel_size = pixel_size
            },
            tooltip_text = tooltip,
            valign = Gtk.Align.CENTER,
            width_request = button_size,
            height_request = button_size
        };
        button.add_css_class ("flat");
        button.add_css_class ("circular");

        return button;
    }

    private bool on_seek (Gtk.ScrollType scroll, double value) {
        double target = value.clamp (0, double.max (player.duration, 0));
        hold_position_until = get_monotonic_time () + SEEK_HOLD_USEC;
        update_time_labels (target);

        // Dragging emits many values; only the last one is sent to MusicKit.
        if (seek_timeout_id != 0) {
            Source.remove (seek_timeout_id);
        }

        seek_timeout_id = Timeout.add (SEEK_DELAY_MS, () => {
            seek_timeout_id = 0;
            player.seek (target);
            return false;
        });

        return false;
    }

    private void update_progress () {
        progress_scale.set_range (0, double.max (player.duration, 1));

        if (get_monotonic_time () < hold_position_until) {
            return;
        }

        progress_scale.set_value (player.position);
        update_time_labels (player.position);
    }

    private void update_time_labels (double position) {
        elapsed_label.label = format_time (position);
        remaining_label.label = "-" + format_time (double.max (player.duration - position, 0));
    }

    private Objects.Song? current_song () {
        if (player.current_id == null) {
            return null;
        }

        return new Objects.Song () {
            id = player.current_id,
            catalog_id = player.current_catalog_id,
            title = player.title,
            artist = player.artist,
            album = player.album
        };
    }

    // Library songs open the local pages; anything else is looked up in the catalog.
    private void go_to_artist () {
        var database = Services.Database.get_default ();
        if (database.get_artist (player.artist) != null) {
            activate_action_variant ("win.show-artist", new Variant.string (player.artist));
            return;
        }

        open_catalog_link.begin ("artist");
    }

    private void go_to_album () {
        var database = Services.Database.get_default ();
        if (database.get_album (player.artist, player.album) != null) {
            activate_action_variant ("win.show-album", new Variant ("(ss)", player.artist, player.album));
            return;
        }

        open_catalog_link.begin ("album");
    }

    private async void open_catalog_link (string kind) {
        string? catalog_id = player.current_catalog_id;
        if (catalog_id == null && player.current_id != null && !player.current_id.has_prefix ("i.")) {
            catalog_id = player.current_id;
        }

        if (catalog_id == null) {
            player.error (_("Not available in Apple Music"));
            return;
        }

        Json.Object? link = null;
        try {
            var links = yield Byte.Engine.get_default ().fetch_song_links (catalog_id);
            if (links.has_member (kind) && links.get_member (kind).get_node_type () == Json.NodeType.OBJECT) {
                link = links.get_object_member (kind);
            }
        } catch (Error e) {
            warning ("Loading the %s of %s failed: %s", kind, player.title, e.message);
        }

        if (link == null) {
            player.error (kind == "artist" ? _("Could not open the artist") : _("Could not open the album"));
            return;
        }

        string id = json_string (link, "id") ?? "";
        string name = json_string (link, "name") ?? (kind == "artist" ? player.artist : player.album);
        string artwork = json_string (link, "artwork") ?? "";

        if (kind == "artist") {
            activate_action_variant ("win.show-remote-artist", new Variant ("(sss)", id, name, artwork));
        } else {
            string artist = json_string (link, "artist") ?? player.artist;
            activate_action_variant ("win.show-remote-album", new Variant ("(ssss)", id, name, artist, artwork));
        }
    }

    private static string? json_string (Json.Object json, string member) {
        if (!json.has_member (member) || json.get_member (member).get_value_type () != typeof (string)) {
            return null;
        }

        return json.get_string_member (member);
    }

    private void update_track_menu () {
        track_menu.remove_all ();

        var section = new GLib.Menu ();
        if (player.artist != "") {
            section.append (_("Go to Artist"), "now-playing.go-artist");
        }

        if (player.artist != "" && player.album != "") {
            section.append (_("Go to Album"), "now-playing.go-album");
        }

        var song = current_song ();
        bool signed_in = Byte.Engine.get_default ().state == Byte.EngineState.READY;
        if (signed_in && song != null && !Services.Database.get_default ().in_library (song)) {
            var library_section = new GLib.Menu ();
            library_section.append (_("Add to Library"), "now-playing.add-to-library");
            track_menu.append_section (null, library_section);
        }

        track_menu.append_section (null, section);
    }

    private void update_play_button () {
        play_stack.visible_child_name = player.loading ? "loading" : "icon";
        play_icon.icon_name = player.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic";
        play_button.tooltip_text = player.playing ? _("Pause") : _("Play");
    }

    private void update_background () {
        string? url = player.artwork_url;
        color_url = url;

        if (url == null) {
            apply_color (null);
            return;
        }

        var cache = Services.ArtworkCache.get_default ();
        cache.load.begin (url, COLOR_SAMPLE_SIZE, (obj, res) => {
            var texture = cache.load.end (res);
            if (color_url != url) {
                return;
            }

            if (texture != null) {
                apply_color (average_color (texture));
            } else {
                apply_color (null);
            }
        });
    }

    private void apply_color (Gdk.RGBA? color) {
        if (color == null) {
            remove_css_class ("tinted");
            color_provider.load_from_string ("");
            return;
        }

        color_provider.load_from_string (".now-playing.tinted { background-color: %s; }".printf (color.to_string ()));
        add_css_class ("tinted");
    }

    private static Gdk.RGBA average_color (Gdk.Texture texture) {
        int width = texture.width;
        int height = texture.height;
        size_t stride = width * 4;
        var data = new uint8[stride * height];
        texture.download (data, stride);

        // download () writes native-endian ARGB32, which is B, G, R, A in memory on little-endian.
        uint64 red = 0, green = 0, blue = 0;
        for (int i = 0; i + 3 < data.length; i += 4) {
            blue += data[i];
            green += data[i + 1];
            red += data[i + 2];
        }

        double count = (double) (width * height) * 255.0;
        return Gdk.RGBA () {
            red = (float) (red / count),
            green = (float) (green / count),
            blue = (float) (blue / count),
            alpha = 1
        };
    }

    private static string format_time (double seconds) {
        int total = (int) seconds;
        return "%d:%02d".printf (total / 60, total % 60);
    }

    public override void dispose () {
        if (seek_timeout_id != 0) {
            Source.remove (seek_timeout_id);
            seek_timeout_id = 0;
        }

        if (color_provider != null) {
            Gtk.StyleContext.remove_provider_for_display (Gdk.Display.get_default (), color_provider);
            color_provider = null;
        }

        base.dispose ();
    }

    public static Gtk.Widget build_preview_badge () {
        var badge = new Gtk.Label (_("Preview")) {
            halign = Gtk.Align.START
        };
        badge.add_css_class ("preview-badge");

        var engine = Byte.Engine.get_default ();
        engine.bind_property ("state", badge, "visible", BindingFlags.SYNC_CREATE,
            (binding, from_value, ref to_value) => {
                to_value.set_boolean ((Byte.EngineState) from_value.get_enum () == Byte.EngineState.SIGNED_OUT);
                return true;
            });

        return badge;
    }
}
