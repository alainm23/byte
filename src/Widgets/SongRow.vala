/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.SongRow : Gtk.Box {
    private Gtk.Label title_label;
    private Gtk.Label subtitle_label;
    private Gtk.Label duration_label;
    private Artwork artwork;

    construct {
        artwork = new Artwork (40);

        orientation = Gtk.Orientation.HORIZONTAL;
        spacing = 12;
        margin_start = 12;
        margin_end = 12;
        margin_top = 6;
        margin_bottom = 6;

        title_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };

        subtitle_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        subtitle_label.add_css_class ("dim-label");
        subtitle_label.add_css_class ("caption");

        var labels_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) {
            hexpand = true,
            valign = Gtk.Align.CENTER
        };
        labels_box.append (title_label);
        labels_box.append (subtitle_label);

        duration_label = new Gtk.Label (null) {
            valign = Gtk.Align.CENTER
        };
        duration_label.add_css_class ("dim-label");
        duration_label.add_css_class ("caption");
        duration_label.add_css_class ("numeric");

        append (artwork);
        append (labels_box);
        append (duration_label);
    }

    public void bind (Objects.Song song) {
        artwork.load (song.artwork_url);
        title_label.label = song.title;
        subtitle_label.label = song.artist ?? "";
        duration_label.label = song.duration_text;
    }
}
