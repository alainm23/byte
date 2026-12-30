/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Dialogs.NewPlaylist : Adw.Dialog {
    public Objects.Song? song { get; construct; default = null; }
    public Objects.Playlist? playlist { get; construct; default = null; }

    private Adw.EntryRow name_row;
    private Adw.EntryRow description_row;
    private Adw.SwitchRow? add_song_row = null;
    private Gtk.Button create_button;
    private Gtk.Stack create_stack;

    public NewPlaylist (Objects.Song? song = null) {
        Object (song: song);
    }

    public NewPlaylist.edit (Objects.Playlist playlist) {
        Object (playlist: playlist);
    }

    construct {
        title = playlist != null ? _("Edit Playlist") : _("New Playlist");
        content_width = 360;

        name_row = new Adw.EntryRow () {
            title = _("Name")
        };

        description_row = new Adw.EntryRow () {
            title = _("Description (optional)")
        };

        var group = new Adw.PreferencesGroup ();
        group.add (name_row);
        group.add (description_row);

        var content_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
            margin_start = 12,
            margin_end = 12,
            margin_top = 12,
            margin_bottom = 18
        };
        content_box.append (group);

        if (playlist != null) {
            name_row.text = playlist.name;
            description_row.text = playlist.description ?? "";
        }

        if (song != null && playlist == null) {
            add_song_row = new Adw.SwitchRow () {
                title = _("Add “%s”").printf (song.title),
                active = true
            };

            var song_group = new Adw.PreferencesGroup ();
            song_group.add (add_song_row);
            content_box.append (song_group);
        }

        create_stack = new Gtk.Stack ();
        create_stack.add_named (new Gtk.Label (playlist != null ? _("Save") : _("Create")), "label");
        create_stack.add_named (new Adw.Spinner (), "spinner");

        create_button = new Gtk.Button () {
            child = create_stack,
            hexpand = true,
            sensitive = playlist_name () != ""
        };
        create_button.add_css_class ("pill");
        create_button.add_css_class ("suggested-action");
        create_button.clicked.connect (() => create.begin ());
        content_box.append (create_button);

        var toolbar_view = new Adw.ToolbarView () {
            content = content_box
        };
        toolbar_view.add_top_bar (new Adw.HeaderBar ());

        child = toolbar_view;
        default_widget = create_button;
        focus_widget = name_row;

        name_row.changed.connect (() => {
            create_button.sensitive = playlist_name () != "";
        });
        name_row.entry_activated.connect (() => {
            if (create_button.sensitive) {
                create.begin ();
            }
        });
    }

    private string playlist_name () {
        return name_row.text.strip ();
    }

    private async void create () {
        create_button.sensitive = false;
        name_row.sensitive = false;
        description_row.sensitive = false;
        create_stack.visible_child_name = "spinner";

        var player = Services.Player.get_default ();
        if (playlist != null) {
            yield player.update_playlist (playlist, playlist_name (), description_row.text.strip ());
            close ();
            return;
        }

        var with_song = add_song_row != null && add_song_row.active ? song : null;
        var created = yield player.create_playlist (playlist_name (), description_row.text.strip (), with_song);

        if (created != null) {
            activate_action_variant ("win.show-playlist", new Variant.string (created.id));
        }

        close ();
    }
}
