/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.HomeView : Adw.Bin {
    construct {
        child = new Adw.StatusPage () {
            icon_name = "go-home-symbolic",
            title = _("Home"),
            vexpand = true
        };
    }
}
