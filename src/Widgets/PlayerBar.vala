/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.PlayerBar : Adw.Bin {
    private Services.Player player;
    private Gtk.Button play_button;
    private Gtk.Image play_icon;
    private Gtk.Stack play_stack;

    construct {
        player = Services.Player.get_default ();

        var title_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        title_label.add_css_class ("heading");

        var artist_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        artist_label.add_css_class ("dim-label");
        artist_label.add_css_class ("caption");

        var labels_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) {
            hexpand = true,
            valign = Gtk.Align.CENTER
        };
        var artist_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        artist_box.append (Byte.NowPlayingView.build_preview_badge ());
        artist_box.append (artist_label);

        labels_box.append (title_label);
        labels_box.append (artist_box);

        play_icon = new Gtk.Image ();

        play_stack = new Gtk.Stack ();
        play_stack.add_named (play_icon, "icon");
        play_stack.add_named (new Adw.Spinner (), "loading");

        play_button = new Gtk.Button () {
            child = play_stack,
            valign = Gtk.Align.CENTER
        };
        play_button.add_css_class ("flat");
        play_button.add_css_class ("circular");

        var next_button = new Gtk.Button.from_icon_name ("media-skip-forward-symbolic") {
            tooltip_text = _("Next"),
            valign = Gtk.Align.CENTER
        };
        next_button.add_css_class ("flat");
        next_button.add_css_class ("circular");

        var artwork = new Artwork (40) {
            margin_end = 6
        };

        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
            margin_start = 12,
            margin_end = 6,
            margin_top = 6,
            margin_bottom = 6
        };
        box.append (artwork);
        box.append (labels_box);
        box.append (play_button);
        box.append (next_button);

        child = box;

        player.bind_property ("title", title_label, "label", BindingFlags.SYNC_CREATE);
        player.bind_property ("artist", artist_label, "label", BindingFlags.SYNC_CREATE);
        player.notify["artwork-url"].connect (() => artwork.load (player.artwork_url));
        artwork.load (player.artwork_url);
        player.notify["playing"].connect (update_play_button);
        player.notify["loading"].connect (update_play_button);
        update_play_button ();

        play_button.clicked.connect (() => player.toggle ());
        next_button.clicked.connect (() => player.next ());
    }

    private void update_play_button () {
        play_stack.visible_child_name = player.loading ? "loading" : "icon";
        play_icon.icon_name = player.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic";
        play_button.tooltip_text = player.playing ? _("Pause") : _("Play");
    }
}
