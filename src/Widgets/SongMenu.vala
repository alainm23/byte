/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

// The song menu shared by the song rows and the full player. The owner attaches it once,
// places the popover, and calls rebuild () with the current song before each popup.
public class Byte.Widgets.SongMenu : Object {
    private delegate void ActionCallback ();

    public Objects.Song? song { get; set; default = null; }
    public Objects.Playlist? playlist { get; set; default = null; }
    public bool show_play { get; set; default = true; }
    public Objects.QueueItem? queue_item { get; set; default = null; }
    public bool go_to_artist { get; set; default = true; }
    public bool go_to_album { get; set; default = true; }

    public Gtk.Popover popover { get; private set; }

    private Services.Player player;
    private Gtk.Stack stack;
    private Gtk.Box main_box;
    private Gtk.Box playlists_box;
    private unowned Gtk.Widget? widget = null;

    construct {
        player = Services.Player.get_default ();

        main_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        playlists_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);

        var back_item = new MenuItem (_("Add to Playlist"), "go-previous-symbolic") {
            autohide = false
        };
        back_item.activate_item.connect (() => stack.visible_child_name = "main");

        var playlists_page = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        playlists_page.append (back_item);
        playlists_page.append (new MenuSeparator ());
        playlists_page.append (new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            propagate_natural_height = true,
            child = playlists_box
        });

        stack = new Gtk.Stack () {
            width_request = 250,
            transition_type = Gtk.StackTransitionType.SLIDE_LEFT_RIGHT,
            vhomogeneous = false,
            hhomogeneous = false,
            interpolate_size = true
        };
        stack.add_named (main_box, "main");
        stack.add_named (playlists_page, "playlists");

        popover = new Gtk.Popover () {
            has_arrow = false,
            child = stack
        };
        popover.add_css_class ("song-menu");
        popover.closed.connect (() => stack.visible_child_name = "main");
    }

    public void attach (Gtk.Widget owner) {
        widget = owner;
    }

    public void rebuild () {
        clear (main_box);
        clear (playlists_box);
        stack.visible_child_name = "main";

        if (song == null) {
            return;
        }

        var database = Services.Database.get_default ();
        bool signed_in = Byte.Engine.get_default ().state == Byte.EngineState.READY;
        var sections = new GenericArray<GenericArray<Gtk.Widget>> ();

        if (show_play) {
            var play_section = new GenericArray<Gtk.Widget> ();
            var queue_target = queue_item;
            play_section.add (item (_("Play"), "media-playback-start-symbolic", () => {
                if (queue_target != null) {
                    player.jump_to (queue_target);
                } else {
                    player.play_song (song);
                }
            }));
            play_section.add (item (_("Play Next"), "media-skip-forward-symbolic", () => {
                if (queue_target != null) {
                    player.move_to_next (queue_target);
                } else {
                    player.play_next (song);
                }
            }));
            play_section.add (item (_("Add to Queue"), "view-list-bullet-symbolic",
                () => player.add_to_queue (song)));
            sections.add (play_section);
        }

        var library_section = new GenericArray<Gtk.Widget> ();
        if (signed_in) {
            if (!database.in_library (song)) {
                library_section.add (item (_("Add to Library"), "list-add-symbolic",
                    () => player.add_to_library (song)));
            }

            bool favorite = is_favorite ();
            library_section.add (item (
                favorite ? _("Remove from Favorites") : _("Favorite"),
                favorite ? "starred-symbolic" : "non-starred-symbolic",
                () => player.set_song_favorite (song, !favorite)
            ));

            var target_song = song;
            playlists_box.append (item (_("New Playlist…"), "list-add-symbolic", () => {
                new Dialogs.NewPlaylist (target_song).present (widget);
            }));

            var playlists = database.get_editable_playlists ();
            if (playlists.length > 0) {
                playlists_box.append (new MenuSeparator ());
            }

            foreach (var target in playlists) {
                playlists_box.append (item (target.name, null, () => add_to_playlist.begin (song, target)));
            }

            var playlists_item = new MenuItem (_("Add to Playlist"), "view-list-symbolic") {
                arrow = true,
                autohide = false
            };
            playlists_item.activate_item.connect (() => stack.visible_child_name = "playlists");
            library_section.add (playlists_item);
        }
        sections.add (library_section);

        var go_section = new GenericArray<Gtk.Widget> ();
        if (go_to_artist && has_text (song.artist)) {
            go_section.add (item (_("Go to Artist"), "avatar-default-symbolic", () => open_artist.begin (song)));
        }
        if (go_to_album && has_text (song.artist) && has_text (song.album)) {
            go_section.add (item (_("Go to Album"), "media-optical-cd-audio-symbolic",
                () => open_album.begin (song)));
        }
        sections.add (go_section);

        var share_section = new GenericArray<Gtk.Widget> ();
        if (player.song_link (song) != null) {
            share_section.add (item (_("Copy Link"), "edit-copy-symbolic", copy_link));
        }
        sections.add (share_section);

        var remove_section = new GenericArray<Gtk.Widget> ();
        if (queue_item != null) {
            var queue_target = queue_item;
            var remove_item = item (_("Remove from Queue"), "list-remove-symbolic",
                () => player.remove_from_queue (queue_target));
            remove_item.destructive = true;
            remove_section.add (remove_item);
        }
        if (signed_in && playlist != null && playlist.can_edit) {
            var target = playlist;
            var remove_item = item (_("Remove from Playlist"), "list-remove-symbolic",
                () => player.remove_from_playlist (song, target));
            remove_item.destructive = true;
            remove_section.add (remove_item);
        }
        if (signed_in && song.id.has_prefix ("i.")) {
            var remove_item = item (_("Remove from Library"), "user-trash-symbolic", confirm_remove_from_library);
            remove_item.destructive = true;
            remove_section.add (remove_item);
        }
        sections.add (remove_section);

        bool first = true;
        foreach (var section in sections) {
            if (section.length == 0) {
                continue;
            }

            if (!first) {
                main_box.append (new MenuSeparator ());
            }
            first = false;

            foreach (var widget_item in section) {
                main_box.append (widget_item);
            }
        }
    }

    private MenuItem item (string title, string? icon_name, owned ActionCallback callback) {
        var menu_item = new MenuItem (title, icon_name);
        menu_item.activate_item.connect (() => {
            if (song != null && widget != null) {
                callback ();
            }
        });
        return menu_item;
    }

    private static void clear (Gtk.Box box) {
        for (var child = box.get_first_child (); child != null; child = box.get_first_child ()) {
            box.remove (child);
        }
    }

    private void copy_link () {
        string? link = player.song_link (song);
        if (link != null) {
            widget.get_clipboard ().set_text (link);
            player.info (_("Link Copied"));
        }
    }

    private bool is_favorite () {
        return song != null && Services.Database.get_default ().is_favorite (song);
    }

    private static bool has_text (string? value) {
        return value != null && value != "";
    }

    private async void add_to_playlist (Objects.Song target, Objects.Playlist target_playlist) {
        if (!yield player.playlist_contains (target, target_playlist)) {
            player.add_to_playlist (target, target_playlist);
            return;
        }

        var dialog = new Adw.AlertDialog (
            _("Already in Playlist"),
            _("“%s” is already in “%s”. Add it again?").printf (target.title, target_playlist.name)
        );
        dialog.add_response ("skip", _("Skip"));
        dialog.add_response ("add", _("Add Anyway"));
        dialog.set_response_appearance ("add", Adw.ResponseAppearance.SUGGESTED);
        dialog.default_response = "skip";
        dialog.close_response = "skip";

        dialog.response.connect ((response) => {
            if (response == "add") {
                player.add_to_playlist (target, target_playlist);
            }
        });

        dialog.present (widget);
    }

    private void confirm_remove_from_library () {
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

        dialog.present (widget);
    }

    private async void open_artist (Objects.Song target) {
        if (Services.Database.get_default ().get_artist (target.artist) != null) {
            widget.activate_action_variant ("win.show-artist", new Variant.string (target.artist));
            return;
        }

        var link = yield fetch_link (target, "artist");
        if (link != null) {
            widget.activate_action_variant ("win.show-remote-artist", new Variant ("(sss)",
                json_string (link, "id") ?? "",
                json_string (link, "name") ?? target.artist,
                json_string (link, "artwork") ?? ""
            ));
        }
    }

    private async void open_album (Objects.Song target) {
        if (Services.Database.get_default ().get_album (target.artist, target.album) != null) {
            widget.activate_action_variant ("win.show-album", new Variant ("(ss)", target.artist, target.album));
            return;
        }

        var link = yield fetch_link (target, "album");
        if (link != null) {
            widget.activate_action_variant ("win.show-remote-album", new Variant ("(ssss)",
                json_string (link, "id") ?? "",
                json_string (link, "name") ?? target.album,
                json_string (link, "artist") ?? target.artist,
                json_string (link, "artwork") ?? ""
            ));
        }
    }

    private async Json.Object? fetch_link (Objects.Song target, string kind) {
        string? catalog_id = target.catalog_id;
        if (catalog_id == null && !target.id.has_prefix ("i.")) {
            catalog_id = target.id;
        }

        if (catalog_id == null) {
            player.error (_("Not available in Apple Music"));
            return null;
        }

        try {
            var links = yield Byte.Engine.get_default ().fetch_song_links (catalog_id);
            if (links.has_member (kind) && links.get_member (kind).get_node_type () == Json.NodeType.OBJECT) {
                return links.get_object_member (kind);
            }
        } catch (Error e) {
            warning ("Loading the %s of %s failed: %s", kind, target.title, e.message);
        }

        player.error (kind == "artist" ? _("Could not open the artist") : _("Could not open the album"));
        return null;
    }

    private static string? json_string (Json.Object json, string member) {
        if (!json.has_member (member) || json.get_member (member).get_value_type () != typeof (string)) {
            return null;
        }

        return json.get_string_member (member);
    }
}
