/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.ChromeProcess : Object {
    public const string START_URL = "https://music.apple.com/";
    private const int FD_CLOEXEC = 1;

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

    private ChromeProcess (Subprocess subprocess, InputStream from_chrome, OutputStream to_chrome) {
        Object (subprocess: subprocess, from_chrome: from_chrome, to_chrome: to_chrome);
    }

    public static bool in_flatpak () {
        return FileUtils.test ("/.flatpak-info", FileTest.EXISTS);
    }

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

        string[] argv = {};
        if (in_flatpak ()) {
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
            argv += "--window-size=1280,800";
            argv += START_URL;
        }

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
