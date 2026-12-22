/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.SessionView : Adw.Bin {
    private Adw.StatusPage status_page;

    construct {
        status_page = new Adw.StatusPage () {
            child = new Adw.Spinner () {
                width_request = 32,
                height_request = 32,
                halign = Gtk.Align.CENTER
            },
            margin_bottom = 24
        };
        status_page.add_css_class ("compact");

        var toolbar_view = new Adw.ToolbarView () {
            content = status_page
        };
        toolbar_view.add_top_bar (new Adw.HeaderBar () {
            show_title = false,
            show_start_title_buttons = false,
            show_end_title_buttons = false
        });

        child = toolbar_view;

        update (Byte.EngineState.STARTING);
    }

    public void update (Byte.EngineState state) {
        if (state == Byte.EngineState.SIGNING_IN) {
            status_page.title = _("Sign In");
            status_page.description = _("Finish signing in to Apple Music in the Chrome window.");
        } else {
            status_page.title = _("Connecting to Apple Music…");
            status_page.description = _("Checking your session.");
        }
    }
}
