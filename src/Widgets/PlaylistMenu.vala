/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

// Sort options for a playlist's songs, plus edit and delete for the user's own playlists. The
// owner attaches it, places the popover and sets playlist before each popup.
public class Byte.Widgets.PlaylistMenu : Object {

    public Objects.Playlist? playlist { get; set; default = null; }
    public bool show_sort { get; construct; default = false; }
    public Gtk.Popover popover { get; private set; }

    private Gtk.Box edit_section;
    private Gtk.Box share_section;
    private Gtk.Box delete_section;
    private Gtk.Box[] sections = {};
    private MenuPicker[] pickers = {};
    private unowned Gtk.Widget? widget = null;

    public PlaylistMenu (bool show_sort = false) {
        Object (show_sort: show_sort);
    }

    construct {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) {
            width_request = 250
        };

        var edit_item = new MenuItem (_("Edit…"), "document-edit-symbolic");
        edit_item.activate_item.connect (() => {
            if (playlist != null && widget != null) {
                new Dialogs.NewPlaylist.edit (playlist).present (widget);
            }
        });
        edit_section = add_section (box, edit_item);

        if (show_sort) {
            var sort_picker = new MenuPicker (_("Sort By"), "view-sort-ascending-symbolic");
            sort_picker.add_item (_("Playlist Order"), "playlist-order");
            sort_picker.add_item (_("Title"), "title");
            sort_picker.add_item (_("Artist"), "artist");
            sort_picker.add_item (_("Album"), "album");
            sort_picker.add_item (_("Release Date"), "release-date");
            sort_picker.add_item (_("Date Added"), "date-added");
            Byte.Application.settings.bind ("playlist-songs-sort-by", sort_picker, "selected",
                SettingsBindFlags.DEFAULT);

            var order_picker = new MenuPicker (_("Order"), "view-sort-descending-symbolic");
            order_picker.add_item (_("Ascending"), "ascending");
            order_picker.add_item (_("Descending"), "descending");
            Byte.Application.settings.bind ("playlist-songs-sort-order", order_picker, "selected",
                SettingsBindFlags.DEFAULT);

            pickers = { sort_picker, order_picker };
            add_section (box, sort_picker, order_picker);
        }

        var copy_item = new MenuItem (_("Copy Link"), "edit-copy-symbolic");
        copy_item.activate_item.connect (copy_link);
        share_section = add_section (box, copy_item);

        var delete_item = new MenuItem (_("Delete Playlist"), "user-trash-symbolic") {
            destructive = true
        };
        delete_item.activate_item.connect (confirm_delete);
        delete_section = add_section (box, delete_item);

        popover = new Gtk.Popover () {
            has_arrow = false,
            child = box
        };
        popover.add_css_class ("song-menu");
        popover.closed.connect (() => {
            foreach (var picker in pickers) {
                picker.collapse ();
            }
        });

        notify["playlist"].connect (update_edit);
        update_edit ();
    }

    public void attach (Gtk.Widget owner) {
        widget = owner;
    }

    private Gtk.Box add_section (Gtk.Box box, Gtk.Widget first, Gtk.Widget? second = null) {
        var section = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        section.append (new MenuSeparator ());
        section.append (first);
        if (second != null) {
            section.append (second);
        }

        sections += section;
        box.append (section);
        return section;
    }

    private void update_edit () {
        bool editable = playlist != null && playlist.can_edit;
        edit_section.visible = editable;
        delete_section.visible = editable;
        share_section.visible = playlist != null && Services.Player.get_default ().playlist_link (playlist) != null;

        bool first = true;
        foreach (var section in sections) {
            section.get_first_child ().visible = !first;
            if (section.visible) {
                first = false;
            }
        }
    }

    private void copy_link () {
        if (playlist == null || widget == null) {
            return;
        }

        string? link = Services.Player.get_default ().playlist_link (playlist);
        if (link != null) {
            widget.get_clipboard ().set_text (link);
            Services.Player.get_default ().info (_("Link Copied"));
        }
    }

    private void confirm_delete () {
        if (playlist == null || widget == null) {
            return;
        }

        var target = playlist;
        var dialog = new Adw.AlertDialog (
            _("Delete Playlist?"),
            _("“%s” will be deleted from your Apple Music library on all your devices.").printf (target.name)
        );
        dialog.add_response ("cancel", _("Cancel"));
        dialog.add_response ("delete", _("Delete"));
        dialog.set_response_appearance ("delete", Adw.ResponseAppearance.DESTRUCTIVE);
        dialog.default_response = "cancel";
        dialog.close_response = "cancel";

        dialog.response.connect ((response) => {
            if (response == "delete") {
                Services.Player.get_default ().delete_playlist.begin (target);
            }
        });

        dialog.present (widget);
    }
}
