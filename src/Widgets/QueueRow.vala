/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.QueueRow : Gtk.Box {
    private Artwork artwork;
    private Gtk.Label title_label;
    private Gtk.Label artist_label;
    private Gtk.Label duration_label;
    private Gtk.Revealer remove_revealer;
    private Objects.QueueItem? item = null;
    private SongMenu song_menu;

    construct {
        orientation = Gtk.Orientation.HORIZONTAL;
        spacing = 12;
        margin_top = 3;
        margin_bottom = 3;
        margin_start = 12;
        margin_end = 12;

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

        var remove_button = new Gtk.Button.from_icon_name ("window-close-symbolic") {
            tooltip_text = _("Remove from Queue"),
            valign = Gtk.Align.CENTER
        };
        remove_button.add_css_class ("remove-button");
        remove_button.clicked.connect (() => {
            if (item != null) {
                Services.Player.get_default ().remove_from_queue (item);
            }
        });

        remove_revealer = new Gtk.Revealer () {
            transition_type = Gtk.RevealerTransitionType.SLIDE_LEFT,
            child = remove_button
        };

        append (artwork);
        append (labels_box);
        append (duration_label);
        append (remove_revealer);

        var motion = new Gtk.EventControllerMotion ();
        motion.enter.connect (() => show_remove (true));
        motion.leave.connect (() => show_remove (false));
        add_controller (motion);

        // Touch has no hover, so a long press shows the button instead.
        var long_press = new Gtk.GestureLongPress () {
            touch_only = true
        };
        long_press.pressed.connect ((x, y) => {
            show_remove (true);
            show_menu (x, y);
        });
        add_controller (long_press);

        var secondary_click = new Gtk.GestureClick () {
            button = Gdk.BUTTON_SECONDARY
        };
        secondary_click.pressed.connect ((n_press, x, y) => show_menu (x, y));
        add_controller (secondary_click);

        song_menu = new SongMenu ();
        song_menu.attach (this);
        song_menu.popover.halign = Gtk.Align.START;
        song_menu.popover.set_parent (this);
    }

    private void show_menu (double x, double y) {
        if (item == null) {
            return;
        }

        song_menu.queue_item = item;
        song_menu.song = item.to_song ();
        song_menu.playlist = null;
        song_menu.rebuild ();
        song_menu.popover.set_pointing_to (Gdk.Rectangle () { x = (int) x, y = (int) y, width = 1, height = 1 });
        song_menu.popover.popup ();
    }

    public override void dispose () {
        if (song_menu != null && song_menu.popover.get_parent () == this) {
            song_menu.popover.unparent ();
        }

        base.dispose ();
    }

    private void show_remove (bool visible) {
        remove_revealer.reveal_child = visible;
        if (visible) {
            remove_revealer.child.add_css_class ("open");
        } else {
            remove_revealer.child.remove_css_class ("open");
        }
    }

    public void bind (Objects.QueueItem item) {
        this.item = item;
        show_remove (false);
        artwork.load (item.artwork_url);
        title_label.label = item.title;
        artist_label.label = item.artist;
        duration_label.label = item.duration_ms > 0 ? item.duration_text : "";
    }
}
