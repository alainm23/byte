/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Application : Adw.Application {
    public Byte.Engine engine { get; private set; }
    public Byte.Services.LibrarySync library_sync { get; private set; }
    public Byte.Services.Player player { get; private set; }

    private Byte.Services.Mpris mpris;
    private Byte.Services.Notifications notifications;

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

        mpris = new Byte.Services.Mpris (this, player);
        mpris.start ();

        notifications = new Byte.Services.Notifications (this, player);

        var provider = new Gtk.CssProvider ();
        provider.load_from_resource ("/io/github/alainm23/byte/stylesheet.css");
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
