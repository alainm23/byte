/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.OnboardingView : Adw.Bin {
    public signal void sign_in_requested ();
    public signal void explore_requested ();

    private Adw.Carousel carousel;
    private Gtk.Stack actions_stack;

    construct {
        height_request = 460;

        carousel = new Adw.Carousel () {
            vexpand = true,
            allow_long_swipes = false
        };

        carousel.append (build_page (
            "audio-x-generic-symbolic",
            _("Welcome to Byte"),
            _("A small and fast player for Apple Music, made for the Linux desktop.")
        ));

        carousel.append (build_page (
            "audio-headphones-symbolic",
            _("Made for Apple Music"),
            _("Play your library, playlists and the full Apple Music catalog. Full songs require an active Apple Music subscription.")
        ));

        carousel.append (build_page (
            "web-browser-symbolic",
            _("Powered by Google Chrome"),
            _("Apple protects its music, so Byte plays it through a hidden Google Chrome window. Google Chrome must be installed.")
        ));

        carousel.append (build_page (
            "media-playback-start-symbolic",
            _("Ready to Listen"),
            _("Sign in with your Apple ID, or explore the catalog with 30-second previews.\n\nByte is not affiliated with Apple.")
        ));

        var dots = new Adw.CarouselIndicatorDots () {
            carousel = carousel
        };

        var next_button = new Gtk.Button.with_label (_("Next")) {
            halign = Gtk.Align.CENTER
        };
        next_button.add_css_class ("pill");
        next_button.add_css_class ("suggested-action");

        var sign_in_button = new Gtk.Button.with_label (_("Sign In")) {
            halign = Gtk.Align.CENTER
        };
        sign_in_button.add_css_class ("pill");
        sign_in_button.add_css_class ("suggested-action");

        var explore_button = new Gtk.Button.with_label (_("Explore with Previews")) {
            halign = Gtk.Align.CENTER
        };
        explore_button.add_css_class ("pill");

        var final_actions = new Gtk.Box (Gtk.Orientation.VERTICAL, 12) {
            halign = Gtk.Align.CENTER
        };
        final_actions.append (sign_in_button);
        final_actions.append (explore_button);

        actions_stack = new Gtk.Stack () {
            transition_type = Gtk.StackTransitionType.CROSSFADE,
            vhomogeneous = false
        };
        actions_stack.add_named (next_button, "next");
        actions_stack.add_named (final_actions, "final");

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
            margin_bottom = 24
        };
        box.append (carousel);
        box.append (dots);
        box.append (actions_stack);

        var toolbar_view = new Adw.ToolbarView () {
            content = box
        };
        toolbar_view.add_top_bar (new Adw.HeaderBar () {
            show_title = false,
            show_start_title_buttons = false,
            show_end_title_buttons = false
        });

        child = toolbar_view;

        next_button.clicked.connect (() => {
            uint next = (uint) carousel.position + 1;
            if (next < carousel.n_pages) {
                carousel.scroll_to (carousel.get_nth_page (next), true);
            }
        });

        carousel.page_changed.connect (update_actions);

        sign_in_button.clicked.connect (() => {
            sign_in_requested ();
        });

        explore_button.clicked.connect (() => {
            explore_requested ();
        });
    }

    private void update_actions (uint index) {
        actions_stack.visible_child_name = index == carousel.n_pages - 1 ? "final" : "next";
    }

    private Gtk.Widget build_page (string icon_name, string title, string description) {
        var page = new Adw.StatusPage () {
            icon_name = icon_name,
            title = title,
            description = description,
            hexpand = true,
            vexpand = true
        };
        page.add_css_class ("compact");

        return page;
    }
}
