/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.SongRow : Gtk.Box {
    private delegate void ActionCallback ();

    public bool numbered { get; construct; default = false; }
    public bool go_to_artist { get; set; default = true; }
    public bool go_to_album { get; set; default = true; }

    public Objects.Playlist? playlist { get; set; default = null; }

    private Gtk.Label title_label;
    private Gtk.Label subtitle_label;
    private Gtk.Label duration_label;
    private Gtk.Stack trailing;
    private Gtk.Image favorite_icon;
    private Artwork? artwork = null;
    private Gtk.Label? number_label = null;
    private Gtk.Overlay leading_overlay;
    private Gtk.Box? indicator = null;
    private Gtk.PopoverMenu? menu_popover = null;
    private Services.Player player;
    private Objects.Song? song = null;
    private ulong[] player_handlers = {};
    private ulong favorites_handler = 0;

    public SongRow (bool numbered = false) {
        Object (numbered: numbered);
    }

    construct {
        player = Services.Player.get_default ();

        add_css_class ("song-row");
        orientation = Gtk.Orientation.HORIZONTAL;
        spacing = 12;
        margin_start = 12;
        margin_end = 12;
        margin_top = 6;
        margin_bottom = 6;

        Gtk.Widget leading;
        if (numbered) {
            number_label = new Gtk.Label (null) {
                width_chars = 2,
                xalign = 1
            };
            number_label.add_css_class ("dimmed");
            number_label.add_css_class ("caption");
            number_label.add_css_class ("numeric");
            leading = number_label;
        } else {
            artwork = new Artwork (40);
            leading = artwork;
        }

        leading_overlay = new Gtk.Overlay () {
            child = leading,
            valign = Gtk.Align.CENTER
        };

        title_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        title_label.add_css_class ("title");

        subtitle_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END,
            visible = !numbered
        };
        subtitle_label.add_css_class ("dimmed");
        subtitle_label.add_css_class ("caption");

        favorite_icon = new Gtk.Image.from_icon_name ("starred-symbolic") {
            pixel_size = 12,
            visible = false
        };
        favorite_icon.add_css_class ("accent");

        var title_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        title_box.append (title_label);
        title_box.append (favorite_icon);

        var labels_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) {
            hexpand = true,
            valign = Gtk.Align.CENTER
        };
        labels_box.append (title_box);
        labels_box.append (subtitle_label);

        duration_label = new Gtk.Label (null) {
            valign = Gtk.Align.CENTER
        };
        duration_label.add_css_class ("dimmed");
        duration_label.add_css_class ("caption");
        duration_label.add_css_class ("numeric");

        var more_button = new Gtk.Button.from_icon_name ("view-more-symbolic") {
            tooltip_text = _("More"),
            valign = Gtk.Align.CENTER
        };
        more_button.add_css_class ("flat");
        more_button.add_css_class ("circular");
        more_button.clicked.connect (() => show_menu (get_width () - 24, get_height () / 2.0));

        trailing = new Gtk.Stack () {
            valign = Gtk.Align.CENTER
        };
        trailing.add_named (duration_label, "duration");
        trailing.add_named (more_button, "more");

        append (leading_overlay);
        append (labels_box);
        append (trailing);

        var motion = new Gtk.EventControllerMotion ();
        motion.enter.connect (() => trailing.visible_child_name = "more");
        motion.leave.connect (() => trailing.visible_child_name = "duration");
        add_controller (motion);

        var secondary_click = new Gtk.GestureClick () {
            button = Gdk.BUTTON_SECONDARY
        };
        secondary_click.pressed.connect ((n_press, x, y) => show_menu (x, y));
        add_controller (secondary_click);

        var long_press = new Gtk.GestureLongPress () {
            touch_only = true
        };
        long_press.pressed.connect ((x, y) => show_menu (x, y));
        add_controller (long_press);

        add_song_actions ();

        player_handlers += player.notify["current-id"].connect (update_playing);
        player_handlers += player.notify["has-track"].connect (update_playing);
        player_handlers += player.notify["playing"].connect (update_playing);
        favorites_handler = Services.Database.get_default ().favorites_changed.connect (update_favorite);
    }

    public void bind (Objects.Song song) {
        this.song = song;
        title_label.label = song.title;
        subtitle_label.label = song.artist ?? "";
        duration_label.label = song.duration_text;

        if (artwork != null) {
            artwork.load (song.artwork_url);
        }

        if (number_label != null) {
            number_label.label = song.track_number > 0 ? song.track_number.to_string () : "";
        }

        update_favorite ();
        update_playing ();
    }

    private void add_song_actions () {
        var actions = new SimpleActionGroup ();

        add_song_action (actions, "play", () => player.play_song (song));
        add_song_action (actions, "play-next", () => player.play_next (song));
        add_song_action (actions, "add-to-queue", () => player.add_to_queue (song));
        add_song_action (actions, "toggle-favorite", () => player.set_song_favorite (song, !is_favorite ()));
        add_song_action (actions, "add-to-library", () => player.add_to_library (song));
        add_song_action (actions, "remove-from-library", confirm_remove);
        add_song_action (actions, "remove-from-playlist", () => {
            if (playlist != null) {
                player.remove_from_playlist (song, playlist);
            }
        });
        add_song_action (actions, "copy-link", () => {
            string? link = player.song_link (song);
            if (link != null) {
                get_clipboard ().set_text (link);
                player.info (_("Link Copied"));
            }
        });

        var add_to_playlist_action = new SimpleAction ("add-to-playlist", VariantType.STRING);
        add_to_playlist_action.activate.connect ((parameter) => {
            var playlist = Services.Database.get_default ().get_playlist (parameter.get_string ());
            if (song != null && playlist != null) {
                add_to_playlist.begin (song, playlist);
            }
        });
        actions.add_action (add_to_playlist_action);

        add_song_action (actions, "go-artist", () => {
            activate_action_variant ("win.show-artist", new Variant.string (song.artist));
        });
        add_song_action (actions, "go-album", () => {
            activate_action_variant ("win.show-album", new Variant ("(ss)", song.artist ?? "", song.album));
        });

        insert_action_group ("song", actions);
    }

    private void add_song_action (SimpleActionGroup actions, string name, owned ActionCallback callback) {
        var action = new SimpleAction (name, null);
        action.activate.connect (() => {
            if (song != null) {
                callback ();
            }
        });
        actions.add_action (action);
    }

    private GLib.Menu build_menu () {
        var play_section = new GLib.Menu ();
        play_section.append (_("Play"), "song.play");
        play_section.append (_("Play Next"), "song.play-next");
        play_section.append (_("Add to Queue"), "song.add-to-queue");

        bool signed_in = Byte.Engine.get_default ().state == Byte.EngineState.READY;

        var library_section = new GLib.Menu ();
        if (signed_in && !Services.Database.get_default ().in_library (song)) {
            library_section.append (_("Add to Library"), "song.add-to-library");
        }
        if (signed_in) {
            library_section.append (is_favorite () ? _("Remove from Favorites") : _("Favorite"),
                "song.toggle-favorite");

            var playlists = Services.Database.get_default ().get_editable_playlists ();
            if (playlists.length > 0) {
                var playlists_menu = new GLib.Menu ();
                foreach (var playlist in playlists) {
                    var item = new GLib.MenuItem (playlist.name, null);
                    item.set_action_and_target_value ("song.add-to-playlist", new Variant.string (playlist.id));
                    playlists_menu.append_item (item);
                }

                library_section.append_submenu (_("Add to Playlist"), playlists_menu);
            }
        }

        var go_section = new GLib.Menu ();
        if (go_to_artist && song.artist != null && song.artist != "") {
            go_section.append (_("Go to Artist"), "song.go-artist");
        }
        if (go_to_album && song.artist != null && song.album != null && song.album != "") {
            go_section.append (_("Go to Album"), "song.go-album");
        }

        var menu = new GLib.Menu ();
        menu.append_section (null, play_section);
        if (library_section.get_n_items () > 0) {
            menu.append_section (null, library_section);
        }
        if (go_section.get_n_items () > 0) {
            menu.append_section (null, go_section);
        }

        if (player.song_link (song) != null) {
            var share_section = new GLib.Menu ();
            share_section.append (_("Copy Link"), "song.copy-link");
            menu.append_section (null, share_section);
        }

        var remove_section = new GLib.Menu ();
        if (signed_in && playlist != null) {
            remove_section.append (_("Remove from Playlist"), "song.remove-from-playlist");
        }
        if (signed_in && song.id.has_prefix ("i.")) {
            remove_section.append (_("Remove from Library"), "song.remove-from-library");
        }
        if (remove_section.get_n_items () > 0) {
            menu.append_section (null, remove_section);
        }

        return menu;
    }

    private async void add_to_playlist (Objects.Song target, Objects.Playlist playlist) {
        if (!yield player.playlist_contains (target, playlist)) {
            player.add_to_playlist (target, playlist);
            return;
        }

        var dialog = new Adw.AlertDialog (
            _("Already in Playlist"),
            _("“%s” is already in “%s”. Add it again?").printf (target.title, playlist.name)
        );
        dialog.add_response ("skip", _("Skip"));
        dialog.add_response ("add", _("Add Anyway"));
        dialog.set_response_appearance ("add", Adw.ResponseAppearance.SUGGESTED);
        dialog.default_response = "skip";
        dialog.close_response = "skip";

        dialog.response.connect ((response) => {
            if (response == "add") {
                player.add_to_playlist (target, playlist);
            }
        });

        dialog.present (this);
    }

    private void confirm_remove () {
        var target = song;

        var dialog = new Adw.AlertDialog (
            _("Remove from Library?"),
            _("“%s” will be removed from your Apple Music library and from your playlists, on all your devices.")
                .printf (target.title)
        );
        dialog.add_response ("cancel", _("Cancel"));
        dialog.add_response ("remove", _("Remove"));
        dialog.set_response_appearance ("remove", Adw.ResponseAppearance.DESTRUCTIVE);
        dialog.default_response = "cancel";
        dialog.close_response = "cancel";

        dialog.response.connect ((response) => {
            if (response == "remove") {
                player.remove_from_library (target);
            }
        });

        dialog.present (this);
    }

    private void show_menu (double x, double y) {
        if (song == null) {
            return;
        }

        if (menu_popover == null) {
            menu_popover = new Gtk.PopoverMenu.from_model (null) {
                has_arrow = false,
                halign = Gtk.Align.START
            };
            menu_popover.set_parent (this);
        }

        menu_popover.menu_model = build_menu ();
        menu_popover.set_pointing_to (Gdk.Rectangle () { x = (int) x, y = (int) y, width = 1, height = 1 });
        menu_popover.popup ();
    }

    private bool is_favorite () {
        return song != null && Services.Database.get_default ().is_favorite (song);
    }

    private void update_favorite () {
        favorite_icon.visible = is_favorite ();
    }

    private void update_playing () {
        bool current = song != null && player.is_current (song);

        if (number_label != null) {
            number_label.opacity = current ? 0 : 1;
        }

        if (!current) {
            remove_css_class ("playing");
            if (indicator != null) {
                leading_overlay.remove_overlay (indicator);
                indicator = null;
            }
            return;
        }

        add_css_class ("playing");
        if (indicator == null) {
            indicator = build_indicator ();
            if (numbered) {
                indicator.add_css_class ("plain");
            }
            leading_overlay.add_overlay (indicator);
        }

        if (player.playing) {
            indicator.remove_css_class ("paused");
        } else {
            indicator.add_css_class ("paused");
        }
    }

    private static Gtk.Box build_indicator () {
        var bars = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2) {
            halign = Gtk.Align.CENTER,
            valign = Gtk.Align.CENTER,
            vexpand = true,
            height_request = 16
        };
        foreach (unowned string position in new string[] { "first", "second", "third" }) {
            var bar = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) {
                valign = Gtk.Align.END
            };
            bar.add_css_class ("bar");
            bar.add_css_class (position);
            bars.append (bar);
        }

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        box.add_css_class ("now-playing-indicator");
        box.append (bars);

        return box;
    }

    public override void dispose () {
        foreach (ulong handler in player_handlers) {
            player.disconnect (handler);
        }
        player_handlers = {};

        if (favorites_handler != 0) {
            Services.Database.get_default ().disconnect (favorites_handler);
            favorites_handler = 0;
        }

        if (menu_popover != null) {
            menu_popover.unparent ();
            menu_popover = null;
        }

        base.dispose ();
    }
}
