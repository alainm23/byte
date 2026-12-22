/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Widgets.Sidebar : Adw.Bin {
    public signal void section_activated (string name, string title);

    private class SectionRow : Gtk.ListBoxRow {
        public string section { get; construct; }
        public string title { get; construct; }
        public string group { get; construct; }

        public SectionRow (string section, string icon_name, string title, string group) {
            Object (section: section, title: title, group: group);

            var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            box.append (new Gtk.Image.from_icon_name (icon_name));
            box.append (new Gtk.Label (title) {
                xalign = 0,
                hexpand = true,
                ellipsize = Pango.EllipsizeMode.END
            });

            child = box;
        }
    }

    private Byte.Engine engine;
    private Adw.Avatar avatar;
    private Gtk.Label name_label;
    private Gtk.Label status_label;
    private GLib.Menu account_menu;

    public Sidebar (Byte.Engine engine) {
        this.engine = engine;

        avatar = new Adw.Avatar (32, null, false);

        name_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        name_label.add_css_class ("heading");

        status_label = new Gtk.Label (null) {
            xalign = 0,
            ellipsize = Pango.EllipsizeMode.END
        };
        status_label.add_css_class ("dim-label");
        status_label.add_css_class ("caption");

        var labels_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) {
            hexpand = true,
            valign = Gtk.Align.CENTER
        };
        labels_box.append (name_label);
        labels_box.append (status_label);

        var account_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        account_box.append (avatar);
        account_box.append (labels_box);
        account_box.append (new Gtk.Image.from_icon_name ("pan-down-symbolic"));

        account_menu = new GLib.Menu ();

        var account_button = new Gtk.MenuButton () {
            child = account_box,
            menu_model = account_menu,
            margin_start = 6,
            margin_end = 6,
            margin_bottom = 6
        };
        account_button.add_css_class ("flat");

        string apple_music = _("Apple Music");
        string library = _("Library");

        var sections = new Gtk.ListBox () {
            selection_mode = Gtk.SelectionMode.SINGLE
        };
        sections.add_css_class ("navigation-sidebar");
        sections.set_header_func (update_header);
        sections.append (new SectionRow ("home", "go-home-symbolic", _("Home"), apple_music));
        sections.append (new SectionRow ("radio", "audio-speakers-symbolic", _("Radio"), apple_music));
        sections.append (new SectionRow ("recently-added", "document-open-recent-symbolic", _("Recently Added"), library));
        sections.append (new SectionRow ("artists", "avatar-default-symbolic", _("Artists"), library));
        sections.append (new SectionRow ("albums", "media-optical-cd-audio-symbolic", _("Albums"), library));

        var songs_row = new SectionRow ("songs", "audio-x-generic-symbolic", _("Songs"), library);
        sections.append (songs_row);
        sections.select_row (songs_row);

        var content_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        content_box.append (account_button);
        content_box.append (new Gtk.ScrolledWindow () {
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            vexpand = true,
            child = sections
        });

        var toolbar_view = new Adw.ToolbarView () {
            content = content_box
        };
        toolbar_view.add_top_bar (new Adw.HeaderBar () {
            title_widget = new Adw.WindowTitle (_("Byte"), "")
        });

        child = toolbar_view;

        sections.row_activated.connect ((row) => {
            var section_row = (SectionRow) row;
            section_activated (section_row.section, section_row.title);
        });

        engine.notify["state"].connect (update_account);
        engine.notify["account-name"].connect (update_account);
        engine.notify["account-avatar-url"].connect (update_avatar_image);
        update_account ();
        update_avatar_image ();
    }

    private void update_header (Gtk.ListBoxRow row, Gtk.ListBoxRow? before) {
        var current = (SectionRow) row;
        if (before != null && ((SectionRow) before).group == current.group) {
            row.set_header (null);
            return;
        }

        var label = new Gtk.Label (current.group) {
            xalign = 0,
            margin_start = 12,
            margin_top = before == null ? 6 : 18,
            margin_bottom = 6
        };
        label.add_css_class ("heading");
        label.add_css_class ("dim-label");

        row.set_header (label);
    }

    private void update_avatar_image () {
        string? url = engine.account_avatar_url;
        if (url == null) {
            avatar.custom_image = null;
            return;
        }

        var cache = Services.ArtworkCache.get_default ();
        cache.load.begin (url, avatar.size * avatar.scale_factor, (obj, res) => {
            var texture = cache.load.end (res);
            if (engine.account_avatar_url == url) {
                avatar.custom_image = texture;
            }
        });
    }

    private void update_account () {
        bool signed_in = engine.state == Byte.EngineState.READY;

        if (signed_in) {
            name_label.label = engine.account_name ?? _("Apple Music");
            status_label.label = _("Signed In");
        } else if (engine.state == Byte.EngineState.STARTING || engine.state == Byte.EngineState.SIGNING_IN) {
            name_label.label = engine.account_name ?? _("Apple Music");
            status_label.label = _("Connecting…");
        } else {
            name_label.label = _("Not Signed In");
            status_label.label = _("Previews only");
        }

        avatar.text = engine.account_name;
        avatar.show_initials = engine.account_name != null;

        var app_section = new GLib.Menu ();
        app_section.append (_("About Byte"), "win.about");

        var account_section = new GLib.Menu ();
        if (signed_in) {
            account_section.append (_("Sign Out…"), "win.sign-out");
        } else {
            account_section.append (_("Sign In"), "win.sign-in");
        }

        account_menu.remove_all ();
        account_menu.append_section (null, app_section);
        account_menu.append_section (null, account_section);
    }
}
