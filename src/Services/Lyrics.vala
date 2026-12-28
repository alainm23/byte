/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public enum Byte.LyricsState {
    EMPTY,
    LOADING,
    READY,
    UNAVAILABLE,
    FAILED
}

public class Byte.Services.Lyrics : Object {
    public LyricsState state { get; private set; default = LyricsState.EMPTY; }
    public bool synced { get; private set; default = false; }
    public GenericArray<Objects.LyricLine> lines { get; private set; default = new GenericArray<Objects.LyricLine> (); }

    private string? song_id = null;

    private static Lyrics? _instance;
    public static Lyrics get_default () {
        if (_instance == null) {
            _instance = new Lyrics ();
        }

        return _instance;
    }

    public async void load (string? id) {
        if (id == song_id && state != LyricsState.FAILED) {
            return;
        }

        song_id = id;
        lines = new GenericArray<Objects.LyricLine> ();
        synced = false;

        if (id == null) {
            state = LyricsState.UNAVAILABLE;
            return;
        }

        state = LyricsState.LOADING;

        try {
            string? ttml = yield Byte.Engine.get_default ().fetch_lyrics (id);
            if (song_id != id) {
                return;
            }

            var parsed = ttml != null ? parse_ttml (ttml) : new GenericArray<Objects.LyricLine> ();
            bool parsed_synced = parsed.length > 0;
            foreach (var line in parsed) {
                if (line.begin < 0) {
                    parsed_synced = false;
                    break;
                }
            }

            synced = parsed_synced;
            lines = parsed;
            state = parsed.length > 0 ? LyricsState.READY : LyricsState.UNAVAILABLE;
        } catch (Error e) {
            if (song_id != id) {
                return;
            }

            warning ("Lyrics failed: %s", e.message);
            state = LyricsState.FAILED;
        }
    }

    public int line_at (double position) {
        int index = -1;
        for (int i = 0; i < lines.length; i++) {
            if (lines[i].begin > position) {
                break;
            }

            index = i;
        }

        return index;
    }

    private static GenericArray<Objects.LyricLine> parse_ttml (string ttml) {
        var parser = new TtmlParser ();

        try {
            parser.parse (ttml);
        } catch (MarkupError e) {
            warning ("Invalid lyrics TTML: %s", e.message);
        }

        return parser.lines;
    }

    internal static double parse_time (string value) {
        string time = value.has_suffix ("s") ? value.substring (0, value.length - 1) : value;
        double seconds = 0;

        foreach (string part in time.split (":")) {
            double number;
            if (!double.try_parse (part, out number)) {
                return -1;
            }

            seconds = seconds * 60 + number;
        }

        return seconds;
    }
}

internal class Byte.Services.TtmlParser : Object {
    public GenericArray<Objects.LyricLine> lines { get; private set; default = new GenericArray<Objects.LyricLine> (); }

    private StringBuilder text = new StringBuilder ();
    private bool in_line = false;
    private double begin = -1;

    private const MarkupParser CALLBACKS = { on_start, on_end, on_text, null, null };

    public void parse (string ttml) throws MarkupError {
        var context = new MarkupParseContext (CALLBACKS, 0, this, null);
        context.parse (ttml, -1);
        context.end_parse ();
    }

    private void on_start (MarkupParseContext context, string element_name,
                           string[] attribute_names, string[] attribute_values) throws MarkupError {
        if (element_name != "p") {
            return;
        }

        in_line = true;
        begin = -1;
        text.truncate ();

        for (int i = 0; attribute_names[i] != null; i++) {
            if (attribute_names[i] == "begin") {
                begin = Lyrics.parse_time (attribute_values[i]);
            }
        }
    }

    private void on_end (MarkupParseContext context, string element_name) throws MarkupError {
        if (element_name != "p" || !in_line) {
            return;
        }

        in_line = false;
        string line = text.str.strip ();
        if (line != "") {
            lines.add (new Objects.LyricLine (line, begin));
        }
    }

    private void on_text (MarkupParseContext context, string value, size_t value_length) throws MarkupError {
        if (in_line) {
            text.append_len (value, (ssize_t) value_length);
        }
    }
}
