/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.AccountButton : Adw.Bin {
    private Byte.Engine engine;
    private Adw.Avatar button_avatar;
    private Adw.Avatar popover_avatar;
    private Gtk.Label name_label;
    private Gtk.Label detail_label;
    private Gtk.Label sync_label;
    private Gtk.Button sync_button;
    private Gtk.Button sign_in_button;
    private Gtk.Button sign_out_button;
    private Gtk.Popover popover;

    construct {
        engine = Byte.Engine.get_default ();

        button_avatar = new Adw.Avatar (28, null, false);
        popover_avatar = new Adw.Avatar (40, null, false);

        name_label = new Gtk.Label (null) {
            halign = Gtk.Align.START,
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        name_label.add_css_class ("heading");

        detail_label = new Gtk.Label (null) {
            halign = Gtk.Align.START,
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        detail_label.add_css_class ("caption");
        detail_label.add_css_class ("dim-label");

        var identity_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) {
            valign = Gtk.Align.CENTER,
            hexpand = true
        };
        identity_box.append (name_label);
        identity_box.append (detail_label);

        var header_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12) {
            margin_start = 12,
            margin_end = 12,
            margin_top = 6,
            margin_bottom = 6
        };
        sign_out_button = new Gtk.Button.from_icon_name ("system-log-out-symbolic") {
            action_name = "win.sign-out",
            valign = Gtk.Align.CENTER,
            tooltip_text = _("Sign Out…")
        };
        sign_out_button.add_css_class ("flat");
        sign_out_button.add_css_class ("circular");
        sign_out_button.add_css_class ("error");
        sign_out_button.clicked.connect (() => popover.popdown ());

        header_box.append (popover_avatar);
        header_box.append (identity_box);
        header_box.append (sign_out_button);

        sync_label = new Gtk.Label (null) {
            halign = Gtk.Align.START,
            xalign = 0
        };
        sync_label.add_css_class ("caption");
        sync_label.add_css_class ("dim-label");

        var sync_text_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) {
            hexpand = true
        };
        sync_text_box.append (new Gtk.Label (_("Sync Now")) {
            halign = Gtk.Align.START
        });
        sync_text_box.append (sync_label);

        var sync_content = create_row ("view-refresh-symbolic", sync_text_box);

        sync_button = create_item (sync_content, "win.sync");
        sign_in_button = create_item (create_row ("avatar-default-symbolic", new Gtk.Label (_("Sign In")) {
            halign = Gtk.Align.START
        }), "win.sign-in");

        var content_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) {
            width_request = 260,
            margin_start = 6,
            margin_end = 6,
            margin_top = 6,
            margin_bottom = 6
        };
        content_box.append (header_box);
        content_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL) {
            margin_top = 4,
            margin_bottom = 4
        });
        content_box.append (sync_button);
        content_box.append (sign_in_button);
        content_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL) {
            margin_top = 4,
            margin_bottom = 4
        });
        content_box.append (create_item (create_row ("input-keyboard-symbolic", new Gtk.Label (_("Keyboard Shortcuts")) {
            halign = Gtk.Align.START
        }, "Ctrl+?"), "win.show-shortcuts"));
        content_box.append (create_item (create_row ("help-about-symbolic", new Gtk.Label (_("About Byte")) {
            halign = Gtk.Align.START
        }), "win.about"));

        popover = new Gtk.Popover () {
            child = content_box
        };

        var menu_button = new Gtk.MenuButton () {
            child = button_avatar,
            popover = popover,
            tooltip_text = _("Account")
        };
        menu_button.add_css_class ("flat");
        menu_button.add_css_class ("circular");

        child = menu_button;

        popover.notify["visible"].connect (update_sync_label);

        engine.notify["state"].connect (update);
        engine.notify["account-name"].connect (update);
        engine.notify["account-avatar-url"].connect (update);

        var library_sync = Services.LibrarySync.get_default ();
        library_sync.notify["syncing"].connect (update_sync_label);

        update ();
    }

    private Gtk.Button create_item (Gtk.Widget content, string action_name) {
        var button = new Gtk.Button () {
            child = content,
            action_name = action_name
        };
        button.add_css_class ("flat");
        button.clicked.connect (() => popover.popdown ());
        return button;
    }

    private Gtk.Widget create_row (string icon_name, Gtk.Widget text, string? shortcut = null) {
        text.hexpand = true;

        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        box.append (new Gtk.Image.from_icon_name (icon_name));
        box.append (text);

        if (shortcut != null) {
            var shortcut_label = new Gtk.Label (shortcut);
            shortcut_label.add_css_class ("caption");
            shortcut_label.add_css_class ("dim-label");
            box.append (shortcut_label);
        }

        return box;
    }

    private void update () {
        bool signed_in = engine.state == Byte.EngineState.READY;
        bool connecting = engine.state == Byte.EngineState.STARTING || engine.state == Byte.EngineState.SIGNING_IN;

        if (signed_in || connecting) {
            name_label.label = engine.account_name ?? _("Apple Music");
            detail_label.label = _("Apple Music");
        } else {
            name_label.label = _("Not Signed In");
            detail_label.label = _("Sign in to use your library");
        }

        button_avatar.text = engine.account_name;
        button_avatar.show_initials = engine.account_name != null;
        popover_avatar.text = engine.account_name;
        popover_avatar.show_initials = engine.account_name != null;
        Services.ArtworkCache.get_default ().load_avatar (button_avatar, engine.account_avatar_url);
        Services.ArtworkCache.get_default ().load_avatar (popover_avatar, engine.account_avatar_url);

        sync_button.visible = signed_in;
        sign_out_button.visible = signed_in;
        sign_in_button.visible = !signed_in && !connecting;

        update_sync_label ();
    }

    private void update_sync_label () {
        var library_sync = Services.LibrarySync.get_default ();

        sync_button.sensitive = !library_sync.syncing;
        sync_label.label = library_sync.syncing ? _("Syncing…") : format_last_synced ();
    }

    private string format_last_synced () {
        int64 last_synced = Byte.Application.settings.get_int64 ("last-synced");
        if (last_synced == 0) {
            return _("Never synced");
        }

        int64 elapsed = new DateTime.now_utc ().to_unix () - last_synced;
        if (elapsed < 60) {
            return _("Last synced just now");
        }

        if (elapsed < 3600) {
            int minutes = (int) (elapsed / 60);
            return ngettext ("Last synced %d minute ago", "Last synced %d minutes ago", minutes).printf (minutes);
        }

        if (elapsed < 86400) {
            int hours = (int) (elapsed / 3600);
            return ngettext ("Last synced %d hour ago", "Last synced %d hours ago", hours).printf (hours);
        }

        int days = (int) (elapsed / 86400);
        return ngettext ("Last synced %d day ago", "Last synced %d days ago", days).printf (days);
    }
}
