/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.ArtistRow : Gtk.Box {
    private Adw.Avatar avatar;
    private Gtk.Label name_label;
    private Gtk.Label summary_label;

    construct {
        orientation = Gtk.Orientation.HORIZONTAL;
        spacing = 12;
        margin_start = 12;
        margin_end = 12;
        margin_top = 6;
        margin_bottom = 6;

        avatar = new Adw.Avatar (40, null, true);

        name_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };

        summary_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        summary_label.add_css_class ("dimmed");
        summary_label.add_css_class ("caption");

        var labels_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) {
            hexpand = true,
            valign = Gtk.Align.CENTER
        };
        labels_box.append (name_label);
        labels_box.append (summary_label);

        append (avatar);
        append (labels_box);
    }

    public void bind (Objects.Artist artist) {
        name_label.label = artist.name;
        summary_label.label = artist.summary;
        avatar.text = artist.name;
        Services.ArtworkCache.get_default ().load_avatar (avatar, artist.artwork_url);
    }
}
