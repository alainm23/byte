<div align="center">
  <img width="128" height="128" src="data/icons/hicolor/scalable/apps/io.github.alainm23.byte.svg" alt="Byte icon">
  <h1 align="center">Byte</h1>
  <h3 align="center">A small and fast Apple Music player for the Linux desktop</h3>
</div>

Byte is a compact Apple Music client built with Vala, GTK 4 and libadwaita. It is in early development.

> **Byte is not created by, affiliated with, or endorsed by Apple.** Apple Music is a trademark of Apple Inc. An active Apple Music subscription is required to play full songs.

<div align="center">
  <img src="data/screenshots/home.png" width="22%" alt="Home">
  <img src="data/screenshots/songs.png" width="22%" alt="Songs">
  <img src="data/screenshots/artist.png" width="22%" alt="Artist">
  <img src="data/screenshots/lyrics.png" width="22%" alt="Lyrics">
</div>

## Features

- Sign in with your Apple ID; the session is kept between launches
- Home with recently played, made for you and heavy rotation
- Your library songs, albums, artists and playlists, cached locally so they show up instantly
- Background library sync with progress in the header, plus Sync Now in the account menu
- Search your library or the Apple Music catalog, with recent searches, filters and a top result
- Album, artist and playlist pages, for your library and for the catalog
- Full player with shuffle, repeat, Up Next queue and synced lyrics
- Favorites, add to and remove from your library, play next and add to queue
- MPRIS media controls and track notifications
- Compact, mobile-first layout with bottom tabs

## How it works

Apple does not offer a streaming API for desktop apps, and Apple Music streams are protected with Widevine DRM, which on Linux only a browser can decrypt. Byte therefore runs Google Chrome in the background:

1. Byte launches Google Chrome headless with a private profile and loads `music.apple.com`. The Apple ID session lives in that profile's cookies.
2. Byte talks to Chrome over the Chrome DevTools Protocol through a pipe (`--remote-debugging-pipe`), so no network port is opened.
3. A small script injected into the page calls the MusicKit JS instance that Apple's page already sets up. Byte needs no developer or user tokens of its own.
4. Playback events from MusicKit are sent back to Byte, which updates the interface.
5. Library data is stored in a local SQLite database, and artwork is cached on disk, so the app opens without waiting for the network.

The first sign-in opens a visible Chrome window for the Apple ID login. After that, Chrome stays hidden.

Because Byte depends on how `music.apple.com` works, changes on Apple's side can break it.

## Requirements

- Google Chrome installed on the system (Chromium does not ship Widevine)
- An Apple Music subscription

## Building from source

Dependencies:

- `valac`
- `meson` >= 1.0
- `gtk4`
- `libadwaita-1` >= 1.8
- `json-glib-1.0`
- `sqlite3`
- `libsoup-3.0`
- `gdk-pixbuf-2.0`

Build and run without installing:

```sh
meson setup build
meson compile -C build
meson devenv -C build ./src/io.github.alainm23.byte
```

`meson devenv` points GSettings to the schema in the build directory. Running the binary directly fails unless the app is installed.

Install:

```sh
sudo meson install -C build
```

### Flatpak

```sh
flatpak-builder --user --install --force-clean build-flatpak build-aux/io.github.alainm23.byte.json
flatpak run io.github.alainm23.byte
```

Inside Flatpak, Byte starts the host's Google Chrome with `flatpak-spawn --host`.

## License

Byte is licensed under the GPL-3.0-or-later. See [LICENSE](LICENSE).
