/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.Artwork : Adw.Bin {
    public int size { get; construct; }

    private Gtk.Stack stack;
    private Gtk.Picture picture;
    private string? current_url = null;

    public Artwork (int size) {
        Object (size: size);
    }

    construct {
        width_request = size;
        height_request = size;
        halign = Gtk.Align.CENTER;
        valign = Gtk.Align.CENTER;
        overflow = Gtk.Overflow.HIDDEN;
        add_css_class ("artwork");

        var placeholder = new Gtk.Image.from_icon_name ("audio-x-generic-symbolic") {
            pixel_size = size / 2
        };
        placeholder.add_css_class ("dim-label");

        picture = new Gtk.Picture () {
            content_fit = Gtk.ContentFit.COVER,
            can_shrink = true
        };

        stack = new Gtk.Stack ();
        stack.add_named (placeholder, "placeholder");
        stack.add_named (picture, "picture");

        child = stack;
    }

    // Uploaded covers have a plain URL instead of a {w}x{h} template, so the full-size image
    // arrives and Gtk.Picture would request its natural size. The widget always asks for `size`.
    public override void measure (Gtk.Orientation orientation, int for_size, out int minimum, out int natural,
                                  out int minimum_baseline, out int natural_baseline) {
        minimum = size;
        natural = size;
        minimum_baseline = -1;
        natural_baseline = -1;
    }

    public void load (string? url_template) {
        current_url = url_template;

        if (url_template == null || url_template == "") {
            show_texture (null);
            return;
        }

        var cache = Services.ArtworkCache.get_default ();
        int pixels = size * scale_factor;

        // Rows are recycled while scrolling; a cached texture avoids a placeholder flash.
        var cached = cache.lookup (url_template, pixels);
        if (cached != null) {
            show_texture (cached);
            return;
        }

        show_texture (null);
        cache.load.begin (url_template, pixels, (obj, res) => {
            var texture = cache.load.end (res);
            if (current_url == url_template) {
                show_texture (texture);
            }
        });
    }

    private void show_texture (Gdk.Texture? texture) {
        picture.paintable = texture;
        stack.visible_child_name = texture != null ? "picture" : "placeholder";
    }
}
