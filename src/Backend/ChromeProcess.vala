/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.ChromeProcess : Object {
    public const string START_URL = "https://music.apple.com/";
    private const int FD_CLOEXEC = 1;

    // Only browsers that ship Widevine; Chromium without it cannot play Apple Music.
    private const string[] CANDIDATES = {
        "google-chrome-stable",
        "google-chrome",
        "/opt/google/chrome/chrome",
        "microsoft-edge-stable",
        "brave-browser"
    };

    public Subprocess subprocess { get; construct; }
    public InputStream from_chrome { get; construct; }
    public OutputStream to_chrome { get; construct; }

    // Spawning can fail and a construct block cannot throw, so launch () does it first.
    private ChromeProcess (Subprocess subprocess, InputStream from_chrome, OutputStream to_chrome) {
        Object (subprocess: subprocess, from_chrome: from_chrome, to_chrome: to_chrome);
    }

    public static bool in_flatpak () {
        return FileUtils.test ("/.flatpak-info", FileTest.EXISTS);
    }

    // Chrome cannot run inside the sandbox, so under Flatpak the host's Chrome is used.
    private static string? find_on_host (string candidate) {
        string[] argv = {
            "flatpak-spawn", "--host", "sh", "-c", "command -v \"$1\"", "sh", candidate
        };

        string output;
        int status;
        try {
            Process.spawn_sync (null, argv, null, SpawnFlags.SEARCH_PATH | SpawnFlags.STDERR_TO_DEV_NULL,
                null, out output, null, out status);
        } catch (SpawnError e) {
            warning ("Could not query the host for %s: %s", candidate, e.message);
            return null;
        }

        output = output.strip ();
        return status == 0 && output != "" ? output : null;
    }

    public static string? find_chrome () {
        bool sandboxed = in_flatpak ();

        foreach (unowned string candidate in CANDIDATES) {
            string? path = null;
            if (sandboxed) {
                path = find_on_host (candidate);
            } else if (candidate.has_prefix ("/")) {
                if (FileUtils.test (candidate, FileTest.IS_EXECUTABLE)) {
                    path = candidate;
                }
            } else {
                path = Environment.find_program_in_path (candidate);
            }

            // Snap builds lack Widevine and cannot use a profile inside a hidden directory.
            if (path != null && !path.contains ("/snap/")) {
                return path;
            }
        }

        return null;
    }

    public static ChromeProcess launch (string chrome_binary, string profile_dir, bool visible) throws Error {
        int[] commands = new int[2];
        int[] answers = new int[2];
        Unix.open_pipe (commands, FD_CLOEXEC);
        Unix.open_pipe (answers, FD_CLOEXEC);

        // A string[] built with += stays NULL-terminated, which spawnv requires.
        string[] argv = {};
        if (in_flatpak ()) {
            // --watch-bus ends the host Chrome if Byte dies without closing it.
            argv += "flatpak-spawn";
            argv += "--host";
            argv += "--watch-bus";
            argv += "--forward-fd=3";
            argv += "--forward-fd=4";
        }
        argv += chrome_binary;
        argv += "--user-data-dir=" + profile_dir;
        argv += "--remote-debugging-pipe";
        argv += "--autoplay-policy=no-user-gesture-required";
        argv += "--disable-features=HardwareMediaKeyHandling";
        argv += "--no-first-run";
        argv += "--no-default-browser-check";
        argv += "--hide-crash-restore-bubble";

        if (visible) {
            argv += "--app=" + START_URL;
        } else {
            argv += "--headless=new";
            // Wide enough for the page to render its sidebar, where the account name lives.
            argv += "--window-size=1280,800";
            argv += START_URL;
        }

        // --remote-debugging-pipe reads commands from fd 3 and writes replies to fd 4.
        var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE);
        launcher.take_fd (commands[0], 3);
        launcher.take_fd (answers[1], 4);

        return new ChromeProcess (
            launcher.spawnv (argv),
            new UnixInputStream (answers[0], true),
            new UnixOutputStream (commands[1], true)
        );
    }

    public async void shutdown (uint timeout_seconds = 10) {
        uint timer = 0;
        timer = Timeout.add_seconds (timeout_seconds, () => {
            timer = 0;
            subprocess.force_exit ();
            return false;
        });

        try {
            yield subprocess.wait_async ();
        } catch (Error e) {
            warning ("Waiting for Chrome failed: %s", e.message);
        }

        if (timer != 0) {
            Source.remove (timer);
        }
    }
}
