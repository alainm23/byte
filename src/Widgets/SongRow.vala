/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.SongRow : Gtk.Box {
    private Gtk.Label title_label;
    private Gtk.Label subtitle_label;
    private Gtk.Label duration_label;
    private Artwork artwork;
    private Gtk.Overlay artwork_overlay;
    private Gtk.Box? indicator = null;
    private Services.Player player;
    private Objects.Song? song = null;
    private ulong[] player_handlers = {};

    construct {
        player = ((Byte.Application) GLib.Application.get_default ()).player;

        add_css_class ("song-row");
        orientation = Gtk.Orientation.HORIZONTAL;
        spacing = 12;
        margin_start = 12;
        margin_end = 12;
        margin_top = 6;
        margin_bottom = 6;

        artwork = new Artwork (40);

        artwork_overlay = new Gtk.Overlay () {
            child = artwork,
            valign = Gtk.Align.CENTER
        };

        title_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        title_label.add_css_class ("title");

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

        append (artwork_overlay);
        append (labels_box);
        append (duration_label);

        player_handlers += player.notify["current-id"].connect (update_playing);
        player_handlers += player.notify["has-track"].connect (update_playing);
        player_handlers += player.notify["playing"].connect (update_playing);
    }

    public void bind (Objects.Song song) {
        this.song = song;
        artwork.load (song.artwork_url);
        title_label.label = song.title;
        subtitle_label.label = song.artist ?? "";
        duration_label.label = song.duration_text;
        update_playing ();
    }

    private void update_playing () {
        bool current = song != null && player.is_current (song);

        if (!current) {
            remove_css_class ("playing");
            if (indicator != null) {
                artwork_overlay.remove_overlay (indicator);
                indicator = null;
            }
            return;
        }

        add_css_class ("playing");
        if (indicator == null) {
            indicator = build_indicator ();
            artwork_overlay.add_overlay (indicator);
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

        base.dispose ();
    }
}
