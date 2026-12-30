/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Application : Adw.Application {
    public static GLib.Settings settings;

    private Byte.Services.Mpris mpris;
    private Byte.Services.Notifications notifications;

    private static bool reset = false;

    private const OptionEntry[] OPTIONS = {
        { "reset", 'r', 0, OptionArg.NONE, ref reset, "Reset Byte", null },
        { null }
    };

    static construct {
        settings = new GLib.Settings (Byte.Config.SCHEMA_ID);
    }

    public Application () {
        Object (
            application_id: Byte.Config.APPLICATION_ID,
            resource_base_path: "/io/github/alainm23/byte",
            flags: ApplicationFlags.DEFAULT_FLAGS
        );
    }

    construct {
        add_main_option_entries (OPTIONS);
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
        if (reset) {
            reset = false;
            stdout.printf ("This removes your library, settings and Apple Music session. Continue? (y/n): ");
            string? option = stdin.read_line ();

            if (option != null && (option.down () == "y" || option.down () == "yes")) {
                reset_all ();
            }

            return;
        }

        var window = active_window;
        if (window != null) {
            window.present ();
            return;
        }

        var main_window = new MainWindow (this);
        main_window.present ();
        main_window.start ();
    }

    private static void reset_all () {
        Services.Database.get_default ().clear_all ();
        Services.Player.get_default ().clear_session ();
        Services.HomeFeed.get_default ().clear ();
        Byte.Engine.get_default ().delete_profile ();

        foreach (string key in settings.settings_schema.list_keys ()) {
            settings.reset (key);
        }
        GLib.Settings.sync ();

        stdout.printf ("Byte has been reset.\n");
    }
}
