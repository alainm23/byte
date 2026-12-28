/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

public class Byte.Services.HomeFeed : Object {
    public const string RECENTLY_PLAYED = "recentlyPlayed";
    public const string RECOMMENDATIONS = "recommendations";
    public const string HEAVY_ROTATION = "heavyRotation";
    public const string RECENTLY_ADDED = "recentlyAdded";
    public const string TOP_ALBUMS = "topAlbums";
    public const string TOP_PLAYLISTS = "topPlaylists";

    public bool refreshing { get; private set; default = false; }

    public signal void changed ();

    private Json.Object data = new Json.Object ();
    private string cache_path;

    private static HomeFeed? _instance;
    public static HomeFeed get_default () {
        if (_instance == null) {
            _instance = new HomeFeed ();
        }

        return _instance;
    }

    construct {
        string cache_dir = Path.build_filename (Environment.get_user_cache_dir (), Byte.Config.APPLICATION_ID);
        DirUtils.create_with_parents (cache_dir, 0700);
        cache_path = Path.build_filename (cache_dir, "home.json");

        try {
            string contents;
            FileUtils.get_contents (cache_path, out contents);

            var parser = new Json.Parser ();
            parser.load_from_data (contents, -1);
            var root = parser.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.OBJECT) {
                data = root.get_object ();
            }
        } catch (Error e) {
        }
    }

    public async void refresh () {
        if (refreshing) {
            return;
        }

        refreshing = true;

        try {
            data = yield Byte.Engine.get_default ().fetch_home ();
            save ();
            changed ();
        } catch (Error e) {
            warning ("Home refresh failed: %s", e.message);
        }

        refreshing = false;
    }

    public void clear () {
        data = new Json.Object ();
        save ();
        changed ();
    }

    public GenericArray<Objects.MediaItem> get_shelf (string key) {
        var items = new GenericArray<Objects.MediaItem> ();
        if (!data.has_member (key) || data.get_member (key).get_node_type () != Json.NodeType.ARRAY) {
            return items;
        }

        var seen = new GenericSet<string> (str_hash, str_equal);
        foreach (var element in data.get_array_member (key).get_elements ()) {
            if (element.get_node_type () != Json.NodeType.OBJECT) {
                continue;
            }

            foreach (var resource in expand (element.get_object ())) {
                var item = Objects.MediaItem.from_json (resource);
                if (item != null && !seen.contains (item.id)) {
                    seen.add (item.id);
                    items.add (item);
                }
            }
        }

        return items;
    }

    private static GenericArray<Json.Object> expand (Json.Object resource) {
        var resources = new GenericArray<Json.Object> ();

        var contents = find_contents (resource);
        if (contents == null) {
            resources.add (resource);
            return resources;
        }

        foreach (var element in contents.get_elements ()) {
            if (element.get_node_type () == Json.NodeType.OBJECT) {
                resources.add (element.get_object ());
            }
        }

        return resources;
    }

    private static Json.Array? find_contents (Json.Object resource) {
        if (!resource.has_member ("relationships")) {
            return null;
        }

        var relationships = resource.get_member ("relationships");
        if (relationships.get_node_type () != Json.NodeType.OBJECT
            || !relationships.get_object ().has_member ("contents")) {
            return null;
        }

        var contents = relationships.get_object ().get_member ("contents");
        if (contents.get_node_type () != Json.NodeType.OBJECT || !contents.get_object ().has_member ("data")) {
            return null;
        }

        var list = contents.get_object ().get_member ("data");
        return list.get_node_type () == Json.NodeType.ARRAY ? list.get_array () : null;
    }

    private void save () {
        var node = new Json.Node (Json.NodeType.OBJECT);
        node.set_object (data);

        try {
            FileUtils.set_contents (cache_path, Json.to_string (node, false));
        } catch (Error e) {
            warning ("Could not cache the home feed: %s", e.message);
        }
    }
}
