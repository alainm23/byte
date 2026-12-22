/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Application : Adw.Application {
    public Byte.Engine engine { get; private set; }
    public Byte.Services.LibrarySync library_sync { get; private set; }
    public Byte.Services.Player player { get; private set; }

    public Application () {
        Object (
            application_id: Byte.Config.APPLICATION_ID,
            flags: ApplicationFlags.DEFAULT_FLAGS
        );
    }

    construct {
        engine = new Byte.Engine ();
        library_sync = new Byte.Services.LibrarySync ();
        player = new Byte.Services.Player (engine);
    }

    protected override void startup () {
        base.startup ();
        Services.Database.get_default ().init_database ();

        var provider = new Gtk.CssProvider ();
        provider.load_from_string ("""
            .artwork {
                border-radius: 6px;
                background-color: alpha(currentColor, 0.08);
            }

            .artwork.large {
                border-radius: 12px;
            }

            /* The darkening overlay keeps white text readable on any artwork color. */
            .now-playing.tinted {
                color: white;
                background-image: linear-gradient(to bottom, alpha(black, 0.15), alpha(black, 0.55));
                transition: background-color 400ms ease-out;
            }
        """);
        Gtk.StyleContext.add_provider_for_display (
            Gdk.Display.get_default (), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        );
    }

    protected override void activate () {
        var window = active_window;
        if (window != null) {
            window.present ();
            return;
        }

        var main_window = new MainWindow (this);
        main_window.present ();
        main_window.start ();
    }
}
