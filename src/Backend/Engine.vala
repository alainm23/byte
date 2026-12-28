/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public enum Byte.EngineState {
    STARTING,
    SIGNED_OUT,
    SIGNING_IN,
    READY,
    ERROR
}

/**
 * The session lives in the Chrome profile; MusicKit.isAuthorized is the source of truth.
 */
public class Byte.Engine : Object {
    public EngineState state { get; private set; default = EngineState.STARTING; }
    public string? error_message { get; private set; default = null; }
    public string? account_name { get; private set; default = null; }
    public string? account_avatar_url { get; private set; default = null; }

    public signal void bridge_event (string name, Json.Object? data);

    private static Engine? _instance;
    public static Engine get_default () {
        if (_instance == null) {
            _instance = new Engine ();
        }

        return _instance;
    }

    private ChromeProcess? chrome = null;
    private CdpClient? cdp = null;
    private string? page_session = null;
    private bool chrome_closed = false;
    private string profile_dir;

    construct {
        profile_dir = Path.build_filename (
            Environment.get_user_data_dir (), Byte.Config.APPLICATION_ID, "chrome-profile"
        );

        // The page needs seconds to render the account; the last known one is shown meanwhile.
        account_name = non_empty (Byte.Application.settings.get_string ("account-name"));
        account_avatar_url = non_empty (Byte.Application.settings.get_string ("account-avatar-url"));
    }

    private static string? non_empty (string value) {
        return value != "" ? value : null;
    }

    private void set_account (string? name, string? avatar_url) {
        if (name != account_name) {
            account_name = name;
            Byte.Application.settings.set_string ("account-name", name ?? "");
        }

        if (avatar_url != account_avatar_url) {
            account_avatar_url = avatar_url;
            Byte.Application.settings.set_string ("account-avatar-url", avatar_url ?? "");
        }
    }

    private static async void sleep_ms (uint ms) {
        Timeout.add (ms, sleep_ms.callback);
        yield;
    }

    public async void start () {
        state = EngineState.STARTING;
        error_message = null;
        try {
            var status = yield open (false);
            state = status.get_boolean_member ("authorized") ? EngineState.READY : EngineState.SIGNED_OUT;
        } catch (Error e) {
            yield close_chrome ();
            fail (e.message);
        }

        if (state == EngineState.READY) {
            load_account.begin ();
        } else if (state == EngineState.SIGNED_OUT) {
            set_account (null, null);
        }
    }

    public async void sign_out () {
        try {
            yield run_bridge ("window.__byteBridge.signout()");
        } catch (Error e) {
            warning ("Sign out failed: %s", e.message);
        }

        yield close_chrome ();
        yield start ();
    }

    // The account only exists in the page's DOM, which renders after MusicKit is ready.
    private async void load_account () {
        for (int i = 0; i < 10 && state == EngineState.READY; i++) {
            try {
                var node = yield run_bridge ("window.__byteBridge.account()");
                if (node != null && node.get_node_type () == Json.NodeType.OBJECT) {
                    var account = node.get_object ();
                    string? name = get_json_string (account, "name");
                    string? avatar = get_json_string (account, "avatar");

                    // Keep the cached values for whatever the page has not rendered yet.
                    set_account (name ?? account_name, avatar ?? account_avatar_url);

                    if (name != null && avatar != null) {
                        return;
                    }
                }
            } catch (Error e) {
            }

            yield sleep_ms (1000);
        }
    }

    private static string? get_json_string (Json.Object json, string member) {
        if (!json.has_member (member)) {
            return null;
        }

        var node = json.get_member (member);
        return node.get_value_type () == typeof (string) ? node.get_string () : null;
    }

    public async void sign_in () {
        state = EngineState.SIGNING_IN;
        error_message = null;

        try {
            yield close_chrome ();
            var status = yield open (true);
            bool authorized = status.get_boolean_member ("authorized");

            if (!authorized) {
                // Not awaited: the Apple ID popup can stay open for minutes, so status is polled instead.
                yield cdp.evaluate (page_session, "window.__byteBridge.signin().catch(() => false)", false);

                for (int i = 0; i < 300 && !authorized && !chrome_closed; i++) {
                    yield sleep_ms (2000);
                    try {
                        yield cdp.evaluate (page_session, BRIDGE_JS);
                        var node = yield cdp.evaluate (page_session, "window.__byteBridge.status()");
                        if (node != null) {
                            authorized = node.get_object ().get_boolean_member ("authorized");
                        }
                    } catch (Error e) {
                    }
                }
            }

            if (authorized) {
                // Chrome writes cookies lazily; closing right away loses the session.
                yield sleep_ms (3000);
            }
        } catch (Error e) {
            warning ("Sign in failed: %s", e.message);
        }

        yield close_chrome ();
        yield start ();
    }

    public async void shutdown () {
        yield close_chrome ();
    }

    public async Json.Array fetch_library_songs () throws Error {
        var node = yield run_bridge ("window.__byteBridge.librarySongs()", 180);

        if (node == null || node.get_node_type () != Json.NodeType.ARRAY) {
            throw new IOError.INVALID_DATA ("Unexpected library response");
        }

        return node.get_array ();
    }

    public async void play_songs (GenericArray<Objects.Song> songs, int start_index) throws Error {
        var builder = new Json.Builder ();
        builder.begin_array ();
        foreach (var song in songs) {
            builder.begin_object ();
            builder.set_member_name ("catalog");
            if (song.catalog_id != null) {
                builder.add_string_value (song.catalog_id);
            } else {
                builder.add_null_value ();
            }
            builder.set_member_name ("library");
            builder.add_string_value (song.id);
            builder.end_object ();
        }
        builder.end_array ();

        string items_json = Json.to_string (builder.get_root (), false);
        yield run_bridge ("window.__byteBridge.playSongs(%s, %d)".printf (items_json, start_index), 60);
    }

    public async Json.Array fetch_library_playlists () throws Error {
        var node = yield run_bridge ("window.__byteBridge.libraryPlaylists()", 60);

        if (node == null || node.get_node_type () != Json.NodeType.ARRAY) {
            throw new IOError.INVALID_DATA ("Unexpected playlists response");
        }

        return node.get_array ();
    }

    public async Json.Array fetch_playlist_tracks (string id) throws Error {
        var node = yield run_bridge ("window.__byteBridge.playlistTracks(%s)".printf (to_js_string (id)), 60);

        if (node == null || node.get_node_type () != Json.NodeType.ARRAY) {
            throw new IOError.INVALID_DATA ("Unexpected playlist tracks response");
        }

        return node.get_array ();
    }

    public async Json.Object fetch_song_links (string catalog_id) throws Error {
        var node = yield run_bridge ("window.__byteBridge.songLinks(%s)".printf (to_js_string (catalog_id)), 30);

        if (node == null || node.get_node_type () != Json.NodeType.OBJECT) {
            throw new IOError.INVALID_DATA ("Unexpected song links response");
        }

        return node.get_object ();
    }

    public async Json.Object fetch_artist_catalog (string id) throws Error {
        var node = yield run_bridge ("window.__byteBridge.artistCatalog(%s)".printf (to_js_string (id)), 60);

        if (node == null || node.get_node_type () != Json.NodeType.OBJECT) {
            throw new IOError.INVALID_DATA ("Unexpected artist response");
        }

        return node.get_object ();
    }

    public async Json.Array fetch_album_tracks (string id) throws Error {
        var node = yield run_bridge ("window.__byteBridge.albumTracks(%s)".printf (to_js_string (id)), 60);

        if (node == null || node.get_node_type () != Json.NodeType.ARRAY) {
            throw new IOError.INVALID_DATA ("Unexpected album tracks response");
        }

        return node.get_array ();
    }

    public async Json.Object fetch_home () throws Error {
        var node = yield run_bridge ("window.__byteBridge.home()", 60);

        if (node == null || node.get_node_type () != Json.NodeType.OBJECT) {
            throw new IOError.INVALID_DATA ("Unexpected home response");
        }

        return node.get_object ();
    }

    public async void play_item (string kind, string id) throws Error {
        yield run_bridge ("window.__byteBridge.playItem(%s, %s)".printf (to_js_string (kind), to_js_string (id)), 30);
    }

    private static string to_js_string (string value) {
        return Json.to_string (new Json.Node.alloc ().init_string (value), false);
    }

    public async Json.Object? fetch_queue () throws Error {
        var node = yield run_bridge ("window.__byteBridge.queue()");
        return node != null && node.get_node_type () == Json.NodeType.OBJECT ? node.get_object () : null;
    }

    public async bool is_favorite (string song_id) throws Error {
        var node = yield run_bridge ("window.__byteBridge.isFavorite(%s)".printf (to_js_string (song_id)));
        return node != null && node.get_value_type () == typeof (bool) && node.get_boolean ();
    }

    public async void set_favorite (string song_id, bool favorite) throws Error {
        yield run_bridge ("window.__byteBridge.setFavorite(%s, %s)".printf (
            to_js_string (song_id), favorite ? "true" : "false"
        ));
    }

    public async Json.Object search_catalog (string term) throws Error {
        var node = yield run_bridge ("window.__byteBridge.searchCatalog(%s)".printf (to_js_string (term)), 30);

        if (node == null || node.get_node_type () != Json.NodeType.OBJECT) {
            throw new IOError.INVALID_DATA ("Unexpected search response");
        }

        return node.get_object ();
    }

    public async string? fetch_lyrics (string song_id) throws Error {
        var node = yield run_bridge ("window.__byteBridge.lyrics(%s)".printf (to_js_string (song_id)), 30);

        if (node == null || node.get_node_type () != Json.NodeType.OBJECT) {
            throw new IOError.INVALID_DATA ("Unexpected lyrics response");
        }

        var lyrics = node.get_object ();
        if (!lyrics.has_member ("ttml") || lyrics.get_member ("ttml").get_value_type () != typeof (string)) {
            return null;
        }

        return lyrics.get_string_member ("ttml");
    }

    public async void add_song (string catalog_id) throws Error {
        yield run_bridge ("window.__byteBridge.addSong(%s)".printf (to_js_string (catalog_id)));
    }

    public async void remove_song (string library_id) throws Error {
        yield run_bridge ("window.__byteBridge.removeSong(%s)".printf (to_js_string (library_id)));
    }

    public async void queue_song (string id, bool next) throws Error {
        yield run_bridge ("window.__byteBridge.queueSong(%s, %s)".printf (to_js_string (id), next ? "true" : "false"));
    }

    public async void jump_to (int index) throws Error {
        yield run_bridge ("window.__byteBridge.jumpTo(%d)".printf (index));
    }

    public async void set_repeat (string mode) throws Error {
        yield run_bridge ("window.__byteBridge.setRepeat(%s)".printf (to_js_string (mode)));
    }

    public async void seek (int seconds) throws Error {
        yield run_bridge ("window.__byteBridge.seek(%d)".printf (seconds));
    }

    public async void control (string action) throws Error {
        string action_json = Json.to_string (new Json.Node.alloc ().init_string (action), false);
        yield run_bridge ("window.__byteBridge.control(%s)".printf (action_json));
    }

    private async Json.Node? run_bridge (string expression, uint timeout_seconds = 15) throws Error {
        if (state != EngineState.READY || cdp == null) {
            throw new IOError.NOT_CONNECTED ("Apple Music is not connected");
        }

        // The page can navigate on its own and drop the bridge.
        yield cdp.evaluate (page_session, BRIDGE_JS);
        return yield cdp.evaluate (page_session, expression, true, timeout_seconds);
    }

    private void handle_bridge_payload (string payload) {
        var parser = new Json.Parser ();
        try {
            parser.load_from_data (payload, -1);
        } catch (Error e) {
            warning ("Invalid bridge event: %s", e.message);
            return;
        }

        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
            return;
        }

        var event = root.get_object ();
        if (!event.has_member ("name")) {
            return;
        }

        Json.Object? data = null;
        if (event.has_member ("data") && event.get_member ("data").get_node_type () == Json.NodeType.OBJECT) {
            data = event.get_object_member ("data");
        }

        bridge_event (event.get_string_member ("name"), data);
    }

    private void fail (string message) {
        warning ("%s", message);
        error_message = message;
        state = EngineState.ERROR;
    }

    private async void close_chrome () {
        if (chrome == null) {
            return;
        }

        var old_chrome = chrome;
        var old_cdp = cdp;
        chrome = null;
        cdp = null;
        page_session = null;

        // A graceful Browser.close lets Chrome flush the session to disk; killing it does not.
        if (old_cdp != null && !chrome_closed) {
            try {
                yield old_cdp.send ("Browser.close", null, null, 5);
            } catch (Error e) {
            }
        }

        yield old_chrome.shutdown ();
    }

    private async Json.Object open (bool visible) throws Error {
        string? chrome_path = ChromeProcess.find_chrome ();
        if (chrome_path == null) {
            throw new IOError.NOT_FOUND (_("Google Chrome was not found. It is required to play Apple Music."));
        }

        DirUtils.create_with_parents (profile_dir, 0700);

        chrome_closed = false;
        chrome = ChromeProcess.launch (chrome_path, profile_dir, visible);
        var client = new CdpClient (chrome.from_chrome, chrome.to_chrome);
        cdp = client;
        // The previous Chrome's pipe can close late; it must not end the new one's sign in.
        client.closed.connect (() => {
            if (cdp == client) {
                chrome_closed = true;
            }
        });
        client.event_received.connect ((method, args, session_id) => {
            if (cdp == client && method == "Runtime.bindingCalled"
                && args.get_string_member ("name") == "__byteEvent") {
                handle_bridge_payload (args.get_string_member ("payload"));
            }
        });
        client.start ();

        string? session = null;
        for (int i = 0; i < 40 && session == null; i++) {
            var response = yield cdp.send ("Target.getTargets");
            var infos = response.get_array_member ("targetInfos");

            foreach (var element in infos.get_elements ()) {
                var info = element.get_object ();
                if (info.get_string_member ("type") == "page"
                    && info.get_string_member ("url").has_prefix ("https://music.apple.com")) {
                    var args = new Json.Object ();
                    args.set_string_member ("targetId", info.get_string_member ("targetId"));
                    args.set_boolean_member ("flatten", true);
                    var attached = yield cdp.send ("Target.attachToTarget", args);
                    session = attached.get_string_member ("sessionId");
                    break;
                }
            }

            if (session == null) {
                yield sleep_ms (500);
            }
        }

        if (session == null) {
            throw new IOError.FAILED ("%s", _("The Apple Music page did not load."));
        }

        page_session = session;

        yield cdp.send ("Runtime.enable", null, session);

        // Asks the page to skip its motion artwork; the bridge still stops any video that plays.
        try {
            var feature = new Json.Object ();
            feature.set_string_member ("name", "prefers-reduced-motion");
            feature.set_string_member ("value", "reduce");
            var features = new Json.Array ();
            features.add_object_element (feature);
            var media_args = new Json.Object ();
            media_args.set_array_member ("features", features);
            yield cdp.send ("Emulation.setEmulatedMedia", media_args, session);
        } catch (Error e) {
            warning ("Could not request reduced motion: %s", e.message);
        }
        var binding = new Json.Object ();
        binding.set_string_member ("name", "__byteEvent");
        yield cdp.send ("Runtime.addBinding", binding, session);

        // The page navigates while it boots and wipes window, so the bridge is injected on every attempt.
        for (int i = 0; i < 60; i++) {
            try {
                yield cdp.evaluate (session, BRIDGE_JS);
                var node = yield cdp.evaluate (session, "window.__byteBridge.status()");
                if (node != null && node.get_object ().get_boolean_member ("ready")) {
                    return node.get_object ();
                }
            } catch (Error e) {
            }

            yield sleep_ms (500);
        }

        throw new IOError.TIMED_OUT ("%s", _("Apple Music did not become ready in time."));
    }
}
