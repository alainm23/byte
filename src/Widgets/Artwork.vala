/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.Artwork : Adw.Bin {
    public int size { get; set construct; }
    // Resolution requested from the CDN when it differs from `size`; it keeps a resizable
    // artwork from downloading a new image for every size it takes.
    public int load_size { get; set; default = 0; }
    // When the parent sets `size` from its own width, a minimum equal to `size` would feed
    // back into that width and make the window grow without end.
    public bool shrinkable { get; set; default = false; }

    private Gtk.Stack stack;
    private Gtk.Image placeholder;
    private Gtk.Picture picture;
    private string? current_url = null;

    public Artwork (int size) {
        Object (size: size);
    }

    construct {
        layout_manager = new Gtk.CustomLayout (
            null,
            (widget, orientation, for_size, out minimum, out natural, out minimum_baseline, out natural_baseline) => {
                var artwork = (Artwork) widget;
                // Only the width must be free to shrink; the height is what the row is built from.
                minimum = artwork.shrinkable && orientation == Gtk.Orientation.HORIZONTAL ? 1 : artwork.size;
                natural = artwork.size;
                minimum_baseline = -1;
                natural_baseline = -1;
            },
            (widget, width, height, baseline) => {
                var child_widget = widget.get_first_child ();
                if (child_widget != null) {
                    child_widget.allocate (width, height, baseline, null);
                }
            }
        );

        halign = Gtk.Align.CENTER;
        valign = Gtk.Align.CENTER;
        overflow = Gtk.Overflow.HIDDEN;
        add_css_class ("artwork");

        placeholder = new Gtk.Image.from_icon_name ("audio-x-generic-symbolic") {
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

        notify["size"].connect (() => {
            placeholder.pixel_size = size / 2;
            queue_resize ();
        });
    }


    public void load (string? url_template) {
        current_url = url_template;

        if (url_template == null || url_template == "") {
            show_texture (null);
            return;
        }

        var cache = Services.ArtworkCache.get_default ();
        int pixels = (load_size > 0 ? load_size : size) * scale_factor;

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
