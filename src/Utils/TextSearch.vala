/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.TextSearch : Object {
    public static string normalize (string text) {
        string decomposed = text.normalize (-1, NormalizeMode.NFKD).casefold ();

        var builder = new StringBuilder ();
        int index = 0;
        unichar character;
        while (decomposed.get_next_char (ref index, out character)) {
            if (character.type () != UnicodeType.NON_SPACING_MARK) {
                builder.append_unichar (character);
            }
        }

        return builder.str;
    }

    public static string[] split_words (string text) {
        string[] words = {};
        foreach (unowned string word in normalize (text).split (" ")) {
            if (word != "") {
                words += word;
            }
        }

        return words;
    }

    public static bool matches (string key, string[] words) {
        foreach (unowned string word in words) {
            if (!key.contains (word)) {
                return false;
            }
        }

        return true;
    }
}
