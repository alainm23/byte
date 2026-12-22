/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Services.Notifications : Object {
    // A fixed id makes each notification replace the previous one instead of piling up.
    private const string NOTIFICATION_ID = "now-playing";
    private const int ARTWORK_SIZE = 128;

    private GLib.Application application;
    private Player player;
    private uint request = 0;

    public Notifications (GLib.Application application, Player player) {
        this.application = application;
        this.player = player;

        player.track_changed.connect (on_track_changed);
    }

    private void on_track_changed () {
        // The player is already on screen, so a notification would only repeat it.
        var window = ((Gtk.Application) application).active_window;
        if (window != null && window.is_active) {
            return;
        }

        uint current = ++request;
        string title = player.title;
        string body = build_body ();
        string? artwork_url = player.artwork_url;

        if (artwork_url == null) {
            send (title, body, null);
            return;
        }

        var cache = ArtworkCache.get_default ();
        cache.load.begin (artwork_url, ARTWORK_SIZE, (obj, res) => {
            var texture = cache.load.end (res);
            if (current != request) {
                return;
            }

            send (title, body, texture != null ? new BytesIcon (texture.save_to_png_bytes ()) : null);
        });
    }

    private string build_body () {
        if (player.artist != "" && player.album != "") {
            return "%s — %s".printf (player.artist, player.album);
        }

        return player.artist != "" ? player.artist : player.album;
    }

    private void send (string title, string body, Icon? icon) {
        var notification = new GLib.Notification (title);
        notification.set_body (body);
        if (icon != null) {
            notification.set_icon (icon);
        }

        application.send_notification (NOTIFICATION_ID, notification);
    }
}
