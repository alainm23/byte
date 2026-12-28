/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.QueueRow : Gtk.Box {
    private Artwork artwork;
    private Gtk.Label title_label;
    private Gtk.Label artist_label;
    private Gtk.Label duration_label;

    construct {
        orientation = Gtk.Orientation.HORIZONTAL;
        spacing = 12;
        margin_top = 4;
        margin_bottom = 4;

        artwork = new Artwork (32);

        title_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };

        artist_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        artist_label.add_css_class ("dimmed");
        artist_label.add_css_class ("caption");

        var labels_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) {
            hexpand = true,
            valign = Gtk.Align.CENTER
        };
        labels_box.append (title_label);
        labels_box.append (artist_label);

        duration_label = new Gtk.Label (null) {
            valign = Gtk.Align.CENTER
        };
        duration_label.add_css_class ("dimmed");
        duration_label.add_css_class ("caption");
        duration_label.add_css_class ("numeric");

        append (artwork);
        append (labels_box);
        append (duration_label);
    }

    public void bind (Objects.QueueItem item) {
        artwork.load (item.artwork_url);
        title_label.label = item.title;
        artist_label.label = item.artist;
        duration_label.label = item.duration_ms > 0 ? item.duration_text : "";
    }
}
