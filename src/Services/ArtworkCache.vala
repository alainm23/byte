/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Services.ArtworkCache : Object {
    private const uint MEMORY_ENTRIES = 300;
    private const int MAX_DOWNLOADS = 6;

    private class Request : Object {
        public Gdk.Texture? texture = null;
        public bool done = false;
        public signal void finished ();
    }

    // Delegates lose their target inside generic containers, so they are boxed.
    private class Waiter {
        public SourceFunc callback;

        public Waiter (owned SourceFunc callback) {
            this.callback = (owned) callback;
        }
    }

    private Soup.Session session;
    private string cache_dir;
    private HashTable<string, Gdk.Texture> memory = new HashTable<string, Gdk.Texture> (str_hash, str_equal);
    private Queue<string> memory_order = new Queue<string> ();
    private HashTable<string, Request> in_flight = new HashTable<string, Request> (str_hash, str_equal);
    private Queue<Waiter> waiters = new Queue<Waiter> ();
    private int active_downloads = 0;

    private static ArtworkCache? _instance;
    public static ArtworkCache get_default () {
        if (_instance == null) {
            _instance = new ArtworkCache ();
        }

        return _instance;
    }

    construct {
        session = new Soup.Session () {
            user_agent = "Byte/" + Byte.Config.VERSION
        };

        cache_dir = Path.build_filename (Environment.get_user_cache_dir (), Byte.Config.APPLICATION_ID, "artwork");
        DirUtils.create_with_parents (cache_dir, 0700);
    }

    public static string build_url (string url_template, int size) {
        string pixels = size.to_string ();
        return url_template.replace ("{w}", pixels).replace ("{h}", pixels).replace ("{f}", "jpg");
    }

    public Gdk.Texture? lookup (string url_template, int size) {
        string url = build_url (url_template, size);
        var texture = memory.lookup (url);
        if (texture != null) {
            touch (url);
        }

        return texture;
    }

    public async Gdk.Texture? load (string url_template, int size) {
        string url = build_url (url_template, size);

        var cached = memory.lookup (url);
        if (cached != null) {
            touch (url);
            return cached;
        }

        var request = in_flight.lookup (url);
        if (request == null) {
            request = new Request ();
            in_flight[url] = request;
            fetch.begin (url, request);
        }

        if (!request.done) {
            ulong handler = request.finished.connect (() => {
                load.callback ();
            });
            yield;
            request.disconnect (handler);
        }

        return request.texture;
    }

    private async void fetch (string url, Request request) {
        var file = File.new_for_path (Path.build_filename (
            cache_dir, Checksum.compute_for_string (ChecksumType.SHA1, url)
        ));

        Bytes? bytes = null;
        try {
            string etag;
            bytes = yield file.load_bytes_async (null, out etag);
        } catch (Error e) {
        }

        if (bytes == null) {
            bytes = yield download (url);
            if (bytes != null) {
                try {
                    string new_etag;
                    yield file.replace_contents_async (
                        bytes.get_data (), null, false, FileCreateFlags.NONE, null, out new_etag
                    );
                } catch (Error e) {
                    warning ("Could not cache artwork: %s", e.message);
                }
            }
        }

        if (bytes != null) {
            try {
                request.texture = Gdk.Texture.from_bytes (bytes);
                remember (url, request.texture);
            } catch (Error e) {
                warning ("Could not decode artwork %s: %s", url, e.message);
            }
        }

        in_flight.remove (url);
        request.done = true;
        request.finished ();
    }

    private async Bytes? download (string url) {
        yield acquire_slot ();

        Bytes? bytes = null;
        try {
            var message = new Soup.Message ("GET", url);
            var body = yield session.send_and_read_async (message, Priority.LOW, null);
            if (message.status_code == Soup.Status.OK) {
                bytes = body;
            } else {
                debug ("Artwork %s returned HTTP %u", url, message.status_code);
            }
        } catch (Error e) {
            debug ("Artwork download failed %s: %s", url, e.message);
        }

        release_slot ();
        return bytes;
    }

    private async void acquire_slot () {
        if (active_downloads < MAX_DOWNLOADS) {
            active_downloads++;
            return;
        }

        waiters.push_tail (new Waiter (acquire_slot.callback));
        yield;
    }

    private void release_slot () {
        var waiter = waiters.pop_head ();
        if (waiter == null) {
            active_downloads--;
            return;
        }

        // The slot passes straight to the next waiter, so the counter stays the same.
        Idle.add ((owned) waiter.callback);
    }

    private void remember (string url, Gdk.Texture texture) {
        memory[url] = texture;
        touch (url);

        while (memory_order.length > MEMORY_ENTRIES) {
            memory.remove (memory_order.pop_head ());
        }
    }

    private void touch (string url) {
        // Queue.remove () compares pointers, not string contents.
        unowned List<string>? link = memory_order.find_custom (url, strcmp);
        if (link != null) {
            memory_order.delete_link (link);
        }

        memory_order.push_tail (url);
    }
}
