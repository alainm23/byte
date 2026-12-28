/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.HeaderTitle : Adw.Bin {
    public string title { get; set; default = ""; }
    public string subtitle { get; set; default = ""; }

    private Adw.WindowTitle window_title;
    private ulong[] sync_handlers = {};
    private ulong engine_handler = 0;

    public HeaderTitle (string title = "", string subtitle = "") {
        Object (title: title, subtitle: subtitle);
    }

    construct {
        window_title = new Adw.WindowTitle ("", "");
        child = window_title;

        var library_sync = Services.LibrarySync.get_default ();
        sync_handlers += library_sync.notify["syncing"].connect (update);
        sync_handlers += library_sync.notify["loaded"].connect (update);
        sync_handlers += library_sync.notify["failed"].connect (update);

        var engine = Byte.Engine.get_default ();
        engine_handler = engine.notify["state"].connect (update);

        notify["title"].connect (update);
        notify["subtitle"].connect (update);
        update ();
    }

    private void update () {
        var library_sync = Services.LibrarySync.get_default ();

        window_title.title = title;

        var engine = Byte.Engine.get_default ();
        if (engine.state == Byte.EngineState.STARTING) {
            window_title.subtitle = _("Connecting to Apple Music…");
        } else if (engine.state == Byte.EngineState.SIGNING_IN) {
            window_title.subtitle = _("Finish signing in in the Chrome window");
        } else if (library_sync.syncing) {
            bool counting = library_sync.total > 0 && library_sync.loaded < library_sync.total;
            window_title.subtitle = counting
                ? _("Syncing… %d of %d songs").printf (library_sync.loaded, library_sync.total)
                : _("Syncing…");
        } else if (library_sync.failed) {
            window_title.subtitle = _("Sync failed");
        } else {
            window_title.subtitle = subtitle;
        }
    }

    public override void dispose () {
        var library_sync = Services.LibrarySync.get_default ();
        foreach (ulong handler in sync_handlers) {
            library_sync.disconnect (handler);
        }
        sync_handlers = {};

        Byte.Engine.get_default ().disconnect (engine_handler);

        base.dispose ();
    }
}
