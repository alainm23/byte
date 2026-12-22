/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

int main (string[] args) {
    Intl.setlocale (LocaleCategory.ALL, "");
    Intl.bindtextdomain (Byte.Config.GETTEXT_PACKAGE, Byte.Config.LOCALEDIR);
    Intl.bind_textdomain_codeset (Byte.Config.GETTEXT_PACKAGE, "UTF-8");
    Intl.textdomain (Byte.Config.GETTEXT_PACKAGE);

    return new Byte.Application ().run (args);
}
