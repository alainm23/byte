/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Objects.LyricLine : Object {
    public string text { get; construct; }
    public double begin { get; construct; }

    public LyricLine (string text, double begin) {
        Object (text: text, begin: begin);
    }
}
