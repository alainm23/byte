/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.LyricsView : Adw.Bin {
    private const int64 USER_SCROLL_HOLD_USEC = 4000000;

    public bool active { get; set; default = false; }

    private Services.Player player;
    private Services.Lyrics lyrics;
    private Gtk.Stack stack;
    private Gtk.Label message_label;
    private Gtk.ScrolledWindow scrolled_window;
    private Gtk.Box lines_box;
    private Gtk.Widget[] line_widgets = {};
    private int current_line = -1;
    private int64 user_scrolled_at = 0;
    private Adw.TimedAnimation? scroll_animation = null;

    construct {
        player = Services.Player.get_default ();
        lyrics = Services.Lyrics.get_default ();

        lines_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4) {
            margin_top = 12,
            margin_bottom = 48
        };

        scrolled_window = new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            child = lines_box,
            vexpand = true
        };

        var scroll_controller = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
        scroll_controller.scroll.connect (() => {
            user_scrolled_at = get_monotonic_time ();
            return false;
        });
        scrolled_window.add_controller (scroll_controller);

        message_label = new Gtk.Label (null) {
            valign = Gtk.Align.START,
            margin_top = 24,
            wrap = true,
            justify = Gtk.Justification.CENTER
        };
        message_label.add_css_class ("dimmed");

        stack = new Gtk.Stack () {
            vexpand = true
        };
        stack.add_named (new Adw.Spinner () {
            width_request = 32,
            height_request = 32,
            halign = Gtk.Align.CENTER,
            valign = Gtk.Align.START,
            margin_top = 24
        }, "loading");
        stack.add_named (message_label, "message");
        stack.add_named (scrolled_window, "lines");

        add_css_class ("lyrics");
        child = stack;

        notify["active"].connect (load);
        player.notify["current-id"].connect (load);
        player.notify["position"].connect (update_current_line);
        lyrics.notify["state"].connect (update_state);

        update_state ();
    }

    private void load () {
        if (active) {
            lyrics.load.begin (player.current_catalog_id ?? player.current_id);
        }
    }

    private void update_state () {
        switch (lyrics.state) {
            case LyricsState.LOADING:
            case LyricsState.EMPTY:
                stack.visible_child_name = "loading";
                break;
            case LyricsState.READY:
                build_lines ();
                stack.visible_child_name = "lines";
                break;
            case LyricsState.FAILED:
                message_label.label = _("Could not load the lyrics");
                stack.visible_child_name = "message";
                break;
            default:
                message_label.label = _("No lyrics available");
                stack.visible_child_name = "message";
                break;
        }
    }

    private void build_lines () {
        for (var child = lines_box.get_first_child (); child != null; child = lines_box.get_first_child ()) {
            lines_box.remove (child);
        }

        line_widgets = {};
        current_line = -1;
        scrolled_window.vadjustment.value = 0;

        if (lyrics.synced) {
            add_css_class ("synced");
        } else {
            remove_css_class ("synced");
        }

        foreach (var line in lyrics.lines) {
            var label = new Gtk.Label (line.text) {
                xalign = 0,
                wrap = true,
                wrap_mode = Pango.WrapMode.WORD_CHAR
            };

            var button = new Gtk.Button () {
                child = label,
                can_target = lyrics.synced
            };
            button.add_css_class ("flat");
            button.add_css_class ("lyrics-line");

            double begin = line.begin;
            button.clicked.connect (() => player.seek (begin));

            lines_box.append (button);
            line_widgets += button;
        }

        update_current_line ();
    }

    private void update_current_line () {
        if (!lyrics.synced || lyrics.state != LyricsState.READY || line_widgets.length == 0) {
            return;
        }

        int index = lyrics.line_at (player.position);
        if (index == current_line) {
            return;
        }

        if (current_line >= 0 && current_line < line_widgets.length) {
            line_widgets[current_line].remove_css_class ("current");
        }

        current_line = index;
        if (index < 0) {
            return;
        }

        line_widgets[index].add_css_class ("current");

        if (get_monotonic_time () - user_scrolled_at > USER_SCROLL_HOLD_USEC) {
            scroll_to (line_widgets[index]);
        }
    }

    private void scroll_to (Gtk.Widget widget) {
        Graphene.Point point;
        if (!widget.compute_point (lines_box, Graphene.Point () { x = 0, y = 0 }, out point)) {
            return;
        }

        var adjustment = scrolled_window.vadjustment;
        double target = (point.y - adjustment.page_size * 0.3).clamp (
            adjustment.lower, double.max (adjustment.upper - adjustment.page_size, adjustment.lower)
        );

        if (scroll_animation != null) {
            scroll_animation.pause ();
        }

        scroll_animation = new Adw.TimedAnimation (
            scrolled_window, adjustment.value, target, 350,
            new Adw.PropertyAnimationTarget (adjustment, "value")
        );
        scroll_animation.play ();
    }
}
