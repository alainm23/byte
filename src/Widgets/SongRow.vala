/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.SongRow : Gtk.Box {
    // Album track lists show the track number instead of the artwork and the artist.
    public bool numbered { get; construct; default = false; }

    private Gtk.Label title_label;
    private Gtk.Label subtitle_label;
    private Gtk.Label duration_label;
    private Artwork? artwork = null;
    private Gtk.Label? number_label = null;
    private Gtk.Overlay leading_overlay;
    private Gtk.Box? indicator = null;
    private Services.Player player;
    private Objects.Song? song = null;
    private ulong[] player_handlers = {};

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

        var labels_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) {
            hexpand = true,
            valign = Gtk.Align.CENTER
        };
        labels_box.append (title_label);
        labels_box.append (subtitle_label);

        duration_label = new Gtk.Label (null) {
            valign = Gtk.Align.CENTER
        };
        duration_label.add_css_class ("dimmed");
        duration_label.add_css_class ("caption");
        duration_label.add_css_class ("numeric");

        append (leading_overlay);
        append (labels_box);
        append (duration_label);

        player_handlers += player.notify["current-id"].connect (update_playing);
        player_handlers += player.notify["has-track"].connect (update_playing);
        player_handlers += player.notify["playing"].connect (update_playing);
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

        update_playing ();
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

        base.dispose ();
    }
}
