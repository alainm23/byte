/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Application : Adw.Application {
    public static GLib.Settings settings;

    private Byte.Services.Mpris mpris;
    private Byte.Services.Notifications notifications;

    static construct {
        settings = new GLib.Settings (Byte.Config.APPLICATION_ID);
    }

    public Application () {
        Object (
            application_id: Byte.Config.APPLICATION_ID,
            flags: ApplicationFlags.DEFAULT_FLAGS
        );
    }

    protected override void startup () {
        base.startup ();
        Adw.StyleManager.get_default ().color_scheme = Adw.ColorScheme.FORCE_DARK;
        set_accels_for_action ("win.search", { "<Control>f" });
        set_accels_for_action ("win.sync", { "<Control>r" });
        set_accels_for_action ("win.show-shortcuts", { "<Control>question" });
        Services.Database.get_default ().init_database ();

        mpris = new Byte.Services.Mpris (this);
        mpris.start ();

        notifications = new Byte.Services.Notifications (this);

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
