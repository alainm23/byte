/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

/**
 * Backend proof of concept, no UI.
 *
 *   byte-poc                       headless, prints whether there is a session
 *   byte-poc --visible             visible Chrome, signs in if needed
 *   byte-poc --song 1234567890     also plays that catalog song
 *   byte-poc --listen 60           seconds to listen for events (default 30)
 */
public class Byte.Poc : Object {
    private static async void sleep_ms (uint ms) {
        Timeout.add (ms, sleep_ms.callback);
        yield;
    }

    private static async int flow (CdpClient cdp, bool visible, string? song, uint listen) throws Error {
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
            printerr ("The music.apple.com page did not show up\n");
            return 1;
        }

        print ("Attached to the page (session %s)\n", session);

        yield cdp.send ("Runtime.enable", null, session);
        var binding = new Json.Object ();
        binding.set_string_member ("name", "__byteEvent");
        yield cdp.send ("Runtime.addBinding", binding, session);

        // The page navigates while it boots and wipes window, so the bridge is injected on every attempt.
        Json.Object? status = null;
        for (int i = 0; i < 60 && status == null; i++) {
            try {
                yield cdp.evaluate (session, BRIDGE_JS);
                var node = yield cdp.evaluate (session, "window.__byteBridge.status()");
                if (node != null && node.get_object ().get_boolean_member ("ready")) {
                    status = node.get_object ();
                }
            } catch (Error e) {
            }

            if (status == null) {
                yield sleep_ms (500);
            }
        }

        if (status == null) {
            printerr ("MusicKit did not become ready in time\n");
            return 1;
        }

        print ("ready: true\n");
        print ("authorized: %s\n", status.get_boolean_member ("authorized").to_string ());
        print ("storefront: %s\n", status.get_string_member ("storefront"));

        bool authorized = status.get_boolean_member ("authorized");

        if (!authorized) {
            if (!visible) {
                print ("No session. Run with --visible to sign in.\n");
                return 2;
            }

            print ("Sign in in the Chrome window…\n");
            // Not awaited: the Apple ID popup can stay open for minutes, so status is polled instead.
            yield cdp.evaluate (session, "window.__byteBridge.signin().catch(() => false)", false);

            for (int i = 0; i < 300 && !authorized; i++) {
                yield sleep_ms (2000);
                try {
                    yield cdp.evaluate (session, BRIDGE_JS);
                    var node = yield cdp.evaluate (session, "window.__byteBridge.status()");
                    if (node != null) {
                        authorized = node.get_object ().get_boolean_member ("authorized");
                    }
                } catch (Error e) {
                }
            }

            if (!authorized) {
                printerr ("Timed out waiting for sign in\n");
                return 1;
            }

            print ("authorized: true\n");
            // Chrome writes cookies lazily; closing right away loses the session.
            yield sleep_ms (3000);
        }

        if (song != null) {
            yield cdp.evaluate (session, "window.__byteBridge.subscribe()");
            print ("Playing song %s…\n", song);
            yield cdp.evaluate (
                session,
                "window.__byteBridge.play('song', %s)".printf (Json.to_string (new Json.Node.alloc ().init_string (song), false)),
                true,
                30
            );
            print ("Listening for events for %u s…\n", listen);
            yield sleep_ms (listen * 1000);
        }

        return 0;
    }

    private static async int run (string[] args) {
        bool visible = false;
        string? song = null;
        uint listen = 30;

        for (int i = 1; i < args.length; i++) {
            switch (args[i]) {
                case "--visible":
                    visible = true;
                    break;
                case "--song":
                    if (i + 1 < args.length) {
                        song = args[++i];
                    }
                    break;
                case "--listen":
                    if (i + 1 < args.length) {
                        listen = (uint) int.parse (args[++i]);
                    }
                    break;
                default:
                    printerr ("Unknown argument: %s\n", args[i]);
                    return 64;
            }
        }

        string? chrome_path = ChromeProcess.find_chrome ();
        if (chrome_path == null) {
            printerr ("Google Chrome was not found (Widevine is required).\n");
            return 1;
        }

        string profile = Path.build_filename (
            Environment.get_user_data_dir (), "io.github.alainm23.byte", "poc-profile"
        );
        DirUtils.create_with_parents (profile, 0700);

        print ("Chrome: %s\nProfile: %s\n", chrome_path, profile);

        ChromeProcess chrome;
        try {
            chrome = ChromeProcess.launch (chrome_path, profile, visible);
        } catch (Error e) {
            printerr ("Could not launch Chrome: %s\n", e.message);
            return 1;
        }

        var cdp = new CdpClient (chrome.from_chrome, chrome.to_chrome);
        cdp.event_received.connect ((method, event_args, session_id) => {
            if (method == "Runtime.bindingCalled" && event_args.get_string_member ("name") == "__byteEvent") {
                print ("event: %s\n", event_args.get_string_member ("payload"));
            }
        });
        cdp.closed.connect (() => print ("Chrome closed the pipe\n"));
        cdp.start ();

        int code = 1;
        try {
            code = yield flow (cdp, visible, song, listen);
        } catch (Error e) {
            printerr ("Error: %s\n", e.message);
        }

        // A graceful Browser.close lets Chrome flush the session to disk; killing it does not.
        try {
            yield cdp.send ("Browser.close", null, null, 5);
        } catch (Error e) {
        }
        yield chrome.shutdown ();

        return code;
    }

    public static int main (string[] args) {
        var loop = new MainLoop ();
        int exit_code = 1;

        run.begin (args, (obj, res) => {
            exit_code = run.end (res);
            loop.quit ();
        });

        loop.run ();
        return exit_code;
    }
}
