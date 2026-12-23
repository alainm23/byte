/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Services.LibrarySync : Object {
    public bool syncing { get; private set; default = false; }
    public bool failed { get; private set; default = false; }
    public int loaded { get; private set; default = 0; }
    public int total { get; private set; default = 0; }

    private static LibrarySync? _instance;
    public static LibrarySync get_default () {
        if (_instance == null) {
            _instance = new LibrarySync ();
        }

        return _instance;
    }

    public async void sync () {
        if (syncing) {
            return;
        }

        var engine = Byte.Engine.get_default ();

        loaded = 0;
        total = 0;
        failed = false;
        syncing = true;

        ulong handler = engine.bridge_event.connect ((name, data) => {
            if (name == "librarySyncProgress" && data != null) {
                total = (int) data.get_int_member_with_default ("total", 0);
                loaded = (int) data.get_int_member_with_default ("loaded", 0);
            }
        });

        try {
            var items = yield engine.fetch_library_songs ();

            var songs = new GenericArray<Objects.Song> ();
            int position = 0;
            foreach (var element in items.get_elements ()) {
                if (element.get_node_type () != Json.NodeType.OBJECT) {
                    continue;
                }

                var song = Objects.Song.from_json (element.get_object (), position++);
                if (song != null) {
                    songs.add (song);
                }
            }

            Database.get_default ().replace_songs (songs);
        } catch (Error e) {
            warning ("Library sync failed: %s", e.message);
            failed = true;
        }

        engine.disconnect (handler);
        syncing = false;
    }
}
