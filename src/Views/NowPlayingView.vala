/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.NowPlayingView : Adw.Bin {
    private const int ARTWORK_SIZE = 240;
    // The CDN scales the artwork down for us, so averaging a tiny copy is cheap.
    private const int COLOR_SAMPLE_SIZE = 16;
    private const uint SEEK_DELAY_MS = 150;
    // Position events keep arriving while MusicKit seeks; without a hold the knob jumps back.
    private const int64 SEEK_HOLD_USEC = 1000000;

    private Services.Player player;
    private Gtk.Scale progress_scale;
    private Gtk.Label elapsed_label;
    private Gtk.Label remaining_label;
    private Gtk.Label album_label;
    private Gtk.Button play_button;
    private Gtk.Image play_icon;
    private Gtk.Stack play_stack;
    private uint seek_timeout_id = 0;
    private int64 hold_position_until = 0;
    private Gtk.CssProvider color_provider;
    private string? color_url = null;

    public NowPlayingView (Services.Player player) {
        this.player = player;

        add_css_class ("now-playing");
        color_provider = new Gtk.CssProvider ();
        Gtk.StyleContext.add_provider_for_display (
            Gdk.Display.get_default (), color_provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1
        );

        var artwork = new Widgets.Artwork (ARTWORK_SIZE);
        artwork.add_css_class ("large");

        var title_label = new Gtk.Label (null) {
            ellipsize = Pango.EllipsizeMode.END
        };
        title_label.add_css_class ("title-3");

        var artist_label = new Gtk.Label (null) {
            ellipsize = Pango.EllipsizeMode.END
        };
        artist_label.add_css_class ("dim-label");

        album_label = new Gtk.Label (null) {
            ellipsize = Pango.EllipsizeMode.END
        };
        album_label.add_css_class ("dim-label");
        album_label.add_css_class ("caption");

        var labels_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        labels_box.append (title_label);
        labels_box.append (artist_label);
        labels_box.append (album_label);

        progress_scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 1, 1) {
            draw_value = false,
            hexpand = true
        };

        elapsed_label = new Gtk.Label (null) {
            xalign = 0,
            hexpand = true
        };
        remaining_label = new Gtk.Label (null) {
            xalign = 1
        };
        foreach (var label in new Gtk.Label[] { elapsed_label, remaining_label }) {
            label.add_css_class ("dim-label");
            label.add_css_class ("caption");
            label.add_css_class ("numeric");
        }

        var time_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
            margin_start = 6,
            margin_end = 6
        };
        time_box.append (elapsed_label);
        time_box.append (remaining_label);

        var progress_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        progress_box.append (progress_scale);
        progress_box.append (time_box);

        var previous_button = build_control_button ("media-skip-backward-symbolic", _("Previous"), 24);

        play_icon = new Gtk.Image () {
            pixel_size = 32
        };

        play_stack = new Gtk.Stack ();
        play_stack.add_named (play_icon, "icon");
        play_stack.add_named (new Adw.Spinner (), "loading");

        play_button = new Gtk.Button () {
            child = play_stack,
            width_request = 64,
            height_request = 64
        };
        play_button.add_css_class ("flat");
        play_button.add_css_class ("circular");

        var next_button = build_control_button ("media-skip-forward-symbolic", _("Next"), 24);

        var controls_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 24) {
            halign = Gtk.Align.CENTER
        };
        controls_box.append (previous_button);
        controls_box.append (play_button);
        controls_box.append (next_button);

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
            margin_start = 24,
            margin_end = 24,
            margin_bottom = 24
        };
        box.append (artwork);
        box.append (labels_box);
        box.append (progress_box);
        box.append (controls_box);

        var toolbar_view = new Adw.ToolbarView () {
            content = box
        };
        toolbar_view.add_top_bar (new Adw.HeaderBar () {
            show_title = false,
            show_start_title_buttons = false,
            show_end_title_buttons = false
        });

        child = toolbar_view;

        player.bind_property ("title", title_label, "label", BindingFlags.SYNC_CREATE);
        player.bind_property ("artist", artist_label, "label", BindingFlags.SYNC_CREATE);
        player.bind_property ("album", album_label, "label", BindingFlags.SYNC_CREATE);
        player.notify["album"].connect (update_album);
        player.notify["artwork-url"].connect (() => {
            artwork.load (player.artwork_url);
            update_background ();
        });
        player.notify["position"].connect (update_progress);
        player.notify["duration"].connect (update_progress);
        player.notify["playing"].connect (update_play_button);
        player.notify["loading"].connect (update_play_button);

        artwork.load (player.artwork_url);
        update_background ();
        update_album ();
        update_progress ();
        update_play_button ();

        progress_scale.change_value.connect (on_seek);
        play_button.clicked.connect (() => player.toggle ());
        previous_button.clicked.connect (() => player.previous ());
        next_button.clicked.connect (() => player.next ());
    }

    private Gtk.Button build_control_button (string icon_name, string tooltip, int pixel_size) {
        var button = new Gtk.Button () {
            child = new Gtk.Image.from_icon_name (icon_name) {
                pixel_size = pixel_size
            },
            tooltip_text = tooltip,
            valign = Gtk.Align.CENTER,
            width_request = 48,
            height_request = 48
        };
        button.add_css_class ("flat");
        button.add_css_class ("circular");

        return button;
    }

    private bool on_seek (Gtk.ScrollType scroll, double value) {
        double target = value.clamp (0, double.max (player.duration, 0));
        hold_position_until = get_monotonic_time () + SEEK_HOLD_USEC;
        update_time_labels (target);

        // Dragging emits many values; only the last one is sent to MusicKit.
        if (seek_timeout_id != 0) {
            Source.remove (seek_timeout_id);
        }

        seek_timeout_id = Timeout.add (SEEK_DELAY_MS, () => {
            seek_timeout_id = 0;
            player.seek (target);
            return false;
        });

        return false;
    }

    private void update_progress () {
        progress_scale.set_range (0, double.max (player.duration, 1));

        if (get_monotonic_time () < hold_position_until) {
            return;
        }

        progress_scale.set_value (player.position);
        update_time_labels (player.position);
    }

    private void update_time_labels (double position) {
        elapsed_label.label = format_time (position);
        remaining_label.label = "-" + format_time (double.max (player.duration - position, 0));
    }

    private void update_album () {
        album_label.visible = player.album != "";
    }

    private void update_play_button () {
        play_stack.visible_child_name = player.loading ? "loading" : "icon";
        play_icon.icon_name = player.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic";
        play_button.tooltip_text = player.playing ? _("Pause") : _("Play");
    }

    private void update_background () {
        string? url = player.artwork_url;
        color_url = url;

        if (url == null) {
            apply_color (null);
            return;
        }

        var cache = Services.ArtworkCache.get_default ();
        cache.load.begin (url, COLOR_SAMPLE_SIZE, (obj, res) => {
            var texture = cache.load.end (res);
            if (color_url != url) {
                return;
            }

            if (texture != null) {
                apply_color (average_color (texture));
            } else {
                apply_color (null);
            }
        });
    }

    private void apply_color (Gdk.RGBA? color) {
        if (color == null) {
            remove_css_class ("tinted");
            color_provider.load_from_string ("");
            return;
        }

        color_provider.load_from_string (".now-playing.tinted { background-color: %s; }".printf (color.to_string ()));
        add_css_class ("tinted");
    }

    private static Gdk.RGBA average_color (Gdk.Texture texture) {
        int width = texture.width;
        int height = texture.height;
        size_t stride = width * 4;
        var data = new uint8[stride * height];
        texture.download (data, stride);

        // download () writes native-endian ARGB32, which is B, G, R, A in memory on little-endian.
        uint64 red = 0, green = 0, blue = 0;
        for (int i = 0; i + 3 < data.length; i += 4) {
            blue += data[i];
            green += data[i + 1];
            red += data[i + 2];
        }

        double count = (double) (width * height) * 255.0;
        return Gdk.RGBA () {
            red = (float) (red / count),
            green = (float) (green / count),
            blue = (float) (blue / count),
            alpha = 1
        };
    }

    private static string format_time (double seconds) {
        int total = (int) seconds;
        return "%d:%02d".printf (total / 60, total % 60);
    }

    public override void dispose () {
        if (seek_timeout_id != 0) {
            Source.remove (seek_timeout_id);
            seek_timeout_id = 0;
        }

        if (color_provider != null) {
            Gtk.StyleContext.remove_provider_for_display (Gdk.Display.get_default (), color_provider);
            color_provider = null;
        }

        base.dispose ();
    }
}
