/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.ChromeProcess : Object {
    public const string START_URL = "https://music.apple.com/";
    private const int FD_CLOEXEC = 1;
    private const string FLATPAK_PREFIX = "flatpak:";
    private const string[] FLATPAK_CANDIDATES = {
        "com.google.Chrome",
        "com.microsoft.Edge",
        "com.brave.Browser"
    };

    private const string[] CANDIDATES = {
        "google-chrome-stable",
        "google-chrome",
        "/opt/google/chrome/chrome",
        "microsoft-edge-stable",
        "microsoft-edge-beta",
        "microsoft-edge-dev",
        "microsoft-edge-canary",
        "microsoft-edge",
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

    private static bool has_flatpak_app (string app_id) {
        string[] argv = {};
        if (in_flatpak ()) {
            argv += "flatpak-spawn";
            argv += "--host";
        }
        argv += "flatpak";
        argv += "info";
        argv += app_id;

        int status;
        try {
            Process.spawn_sync (null, argv, null,
                SpawnFlags.SEARCH_PATH | SpawnFlags.STDOUT_TO_DEV_NULL | SpawnFlags.STDERR_TO_DEV_NULL,
                null, null, null, out status);
        } catch (SpawnError e) {
            return false;
        }

        return status == 0;
    }

    private static bool is_available (string browser) {
        if (browser.has_prefix (FLATPAK_PREFIX)) {
            return has_flatpak_app (browser.substring (FLATPAK_PREFIX.length));
        }

        if (in_flatpak ()) {
            return find_on_host (browser) != null;
        }

        return FileUtils.test (browser, FileTest.IS_EXECUTABLE);
    }

    public static string? find_chrome () {
        string saved = Byte.Application.settings.get_string ("browser");
        if (saved != "" && is_available (saved)) {
            return saved;
        }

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

        foreach (unowned string app_id in FLATPAK_CANDIDATES) {
            if (has_flatpak_app (app_id)) {
                return FLATPAK_PREFIX + app_id;
            }
        }

        return null;
    }

    public const string[] PROFILE_NAMES = { "chrome-profile", "edge-profile", "brave-profile" };

    private static string system_profile (string chrome_binary, string data_dir) {
        string name = Path.get_basename (chrome_binary);
        if (name.contains ("brave")) {
            return Path.build_filename (data_dir, PROFILE_NAMES[2]);
        }

        if (name.contains ("edge")) {
            return Path.build_filename (data_dir, PROFILE_NAMES[1]);
        }

        return Path.build_filename (data_dir, PROFILE_NAMES[0]);
    }

    public static ChromeProcess launch (string chrome_binary, string data_dir, bool visible) throws Error {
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
        message ("Launching browser: %s (%s)", chrome_binary, visible ? "visible" : "headless");

        string user_data_dir = system_profile (chrome_binary, data_dir);
        if (chrome_binary.has_prefix (FLATPAK_PREFIX)) {
            string app_id = chrome_binary.substring (FLATPAK_PREFIX.length);
            argv += "flatpak";
            argv += "run";
            argv += app_id;

            user_data_dir = Path.build_filename (
                Environment.get_home_dir (), ".var", "app", app_id, "data", Byte.Config.APPLICATION_ID
            );
        } else {
            argv += chrome_binary;
        }
        DirUtils.create_with_parents (user_data_dir, 0700);
        argv += "--user-data-dir=" + user_data_dir;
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
