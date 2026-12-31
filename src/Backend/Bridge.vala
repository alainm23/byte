/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

/**
 * Injected into music.apple.com, which already configures MusicKit with its own tokens.
 * Safe to inject more than once.
 */
namespace Byte {
    public const string BRIDGE_JS = """
(() => {
  const VERSION = 40;

  // The page loops decorative motion videos. Without a GPU, decoding them starves the renderer
  // and the song stalls with the whole track buffered. Byte never plays videos itself.
  if (!window.__byteVideosStopped) {
    window.__byteVideosStopped = true;
    const stopVideo = (video) => {
      video.pause();
      video.removeAttribute('src');
      video.load();
    };
    document.querySelectorAll('video').forEach(stopVideo);
    document.addEventListener('play', (event) => {
      if (event.target instanceof HTMLVideoElement) stopVideo(event.target);
    }, true);
  }

  if (window.__byteBridge && window.__byteBridge.version === VERSION) return true;

  const instance = () => {
    try { return window.MusicKit ? window.MusicKit.getInstance() : null; }
    catch (e) { return null; }
  };

  const emit = (name, data) => {
    try { window.__byteEvent(JSON.stringify({ name, data })); } catch (e) {}
  };

  // playbackState is a number; MusicKit.PlaybackStates maps names to those numbers.
  const stateName = (mk) => {
    const states = (window.MusicKit && window.MusicKit.PlaybackStates) || {};
    return Object.keys(states).find((key) => states[key] === mk.playbackState) || 'none';
  };

  // Where the {w}x{h} template lives differs between MusicKit versions.
  const artworkUrl = (item) => {
    const artwork = item.artwork || (item.attributes && item.attributes.artwork);
    return (artwork && artwork.url) || null;
  };

  // Only what follows the current track; index is the item's place in the whole queue,
  // which changeToMediaAtIndex expects.
  const queueSnapshot = (mk) => {
    const queue = mk.queue;
    const items = (queue && queue.items) || [];
    const position = queue ? queue.position : -1;
    const upcoming = [];
    for (let i = Math.max(position + 1, 0); i < items.length; i++) {
      const item = items[i];
      upcoming.push({
        index: i,
        id: String(item.id),
        title: item.title || (item.attributes && item.attributes.name) || '',
        artist: item.artistName || (item.attributes && item.attributes.artistName) || '',
        album: item.albumName || (item.attributes && item.attributes.albumName) || '',
        catalogId: item.playParams && item.playParams.catalogId ? String(item.playParams.catalogId) : null,
        durationMs: item.playbackDuration || (item.attributes && item.attributes.durationInMillis) || 0,
        artwork: artworkUrl(item)
      });
    }
    return { position, items: upcoming };
  };

  const snapshot = (mk) => {
    const item = mk.nowPlayingItem;
    return {
      state: stateName(mk),
      position: mk.currentPlaybackTime,
      duration: mk.currentPlaybackDuration,
      title: item ? item.title : null,
      artist: item ? item.artistName : null,
      album: item ? item.albumName : null,
      id: item ? String(item.id) : null,
      catalogId: item && item.playParams && item.playParams.catalogId
        ? String(item.playParams.catalogId) : null,
      artwork: item ? artworkUrl(item) : null
    };
  };

  // Depending on the MusicKit version, api.music() returns the body or wraps it in { data }.
  const responseBody = (response) =>
    response && response.data && !Array.isArray(response.data) ? response.data : response;

  // Pages in parallel when the answer carries meta.total, otherwise follows next one by one.
  const fetchAll = async (mk, path, params, progress) => {
    const page = async (offset) =>
      responseBody(await mk.api.music(path, Object.assign({ limit: PAGE_SIZE, offset }, params)));

    const first = await page(0);
    const items = (first.data || []).slice();
    const total = (first.meta && first.meta.total) || 0;
    const report = () => { if (progress) progress(items.length, total); };
    report();

    if (total) {
      const offsets = [];
      for (let offset = PAGE_SIZE; offset < total; offset += PAGE_SIZE) offsets.push(offset);
      for (let i = 0; i < offsets.length; i += PARALLEL_PAGES) {
        const pages = await Promise.all(offsets.slice(i, i + PARALLEL_PAGES).map(page));
        pages.forEach((p) => Array.prototype.push.apply(items, p.data || []));
        report();
      }
    } else {
      let next = first.next;
      while (next) {
        const p = responseBody(await mk.api.music(next));
        Array.prototype.push.apply(items, p.data || []);
        next = p.next;
        report();
      }
    }

    return items;
  };

  // Writes answer 202/204 with an empty body, which api.music() fails to parse as JSON, and
  // it caches reads. MusicKit's request builder signs the same way and leaves the body alone.
  const apiRequest = (mk, path, method, body) => {
    const client = mk.api && mk.api.client;
    if (!client || typeof client.createRequest !== 'function') {
      throw new Error('MusicKit request client unavailable');
    }
    const request = { params: {}, method };
    if (body !== undefined) request.body = body;
    return client.createRequest(path, request).send();
  };

  // Library ids (i.xxx) are rated under library-songs, catalog ids under songs.
  const ratingPath = (id) =>
    '/v1/me/ratings/' + (String(id).startsWith('i.') ? 'library-songs/' : 'songs/') + encodeURIComponent(id);

  let subscribed = false;
  const PAGE_SIZE = 100;
  const PARALLEL_PAGES = 5;
  const ACCOUNT_NAME_SELECTORS = [
    '.account-menu .user__name', '.user__name',
    '[data-testid="user-menu-name"]', '[data-testid="account-name"]'
  ];
  const ACCOUNT_AVATAR_SELECTORS = [
    'img[data-testid="account-menu-avatar"]', 'img.web-navigation__user-icon'
  ];

  window.__byteBridge = {
    version: VERSION,

    status() {
      const mk = instance();
      return {
        ready: !!mk && typeof mk.isAuthorized !== 'undefined',
        authorized: !!(mk && mk.isAuthorized),
        storefront: (mk && mk.storefrontId) || 'us'
      };
    },

    async signin() {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      await mk.authorize();
      return !!mk.isAuthorized;
    },

    subscribe() {
      const mk = instance();
      if (!mk || subscribed) return subscribed;
      subscribed = true;
      ['playbackStateDidChange', 'nowPlayingItemDidChange', 'playbackTimeDidChange']
        .forEach((name) => mk.addEventListener(name, () => emit(name, snapshot(mk))));
      ['queueItemsDidChange', 'queuePositionDidChange', 'nowPlayingItemDidChange']
        .forEach((name) => mk.addEventListener(name, () => emit('queueChanged', queueSnapshot(mk))));
      return true;
    },

    queue() {
      const mk = instance();
      return mk ? queueSnapshot(mk) : { position: -1, items: [] };
    },

    // A song without a rating answers 404.
    async isFavorite(id) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const response = await apiRequest(mk, ratingPath(id), 'GET');
      if (response.status === 404) return false;
      if (!response.ok) throw new Error('Reading the rating failed: HTTP ' + response.status);
      const body = await response.json();
      const rating = body && body.data && body.data[0];
      return !!(rating && rating.attributes && rating.attributes.value === 1);
    },

    // Favoriting is a rating of 1; removing it deletes the rating. A favorite song also
    // lands in the Favorite Songs playlist.
    async setFavorite(id, favorite) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const response = favorite
        ? await apiRequest(mk, ratingPath(id), 'PUT', { type: 'rating', attributes: { value: 1 } })
        : await apiRequest(mk, ratingPath(id), 'DELETE');
      if (!response.ok && !(response.status === 404 && !favorite)) {
        throw new Error('Rating failed: HTTP ' + response.status);
      }
      return true;
    },

    // Apple deletes by library id (i.xxx); a catalog id answers 500. The song also leaves every
    // library playlist that held it.
    async removeSong(id) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const response = await apiRequest(mk, '/v1/me/library/songs/' + encodeURIComponent(id), 'DELETE');
      if (!response.ok) throw new Error('Removing from the library failed: HTTP ' + response.status);
      return true;
    },

    // Takes a catalog id; Apple answers 202 and adds the song in the background.
    async addSong(id) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const response = await apiRequest(mk, '/v1/me/library?ids[songs]=' + encodeURIComponent(id), 'POST');
      if (!response.ok) throw new Error('Adding to the library failed: HTTP ' + response.status);
      return true;
    },

    async createPlaylist(name, description, songId) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const body = { attributes: { name, description: description || '' } };
      if (songId) {
        const type = songId.startsWith('i.') ? 'library-songs' : 'songs';
        body.relationships = { tracks: { data: [{ id: songId, type }] } };
      }
      const response = await apiRequest(mk, '/v1/me/library/playlists', 'POST', body);
      if (!response.ok) throw new Error('Creating the playlist failed: HTTP ' + response.status);
      const result = await response.json();
      return (result && result.data && result.data[0]) || null;
    },

    async updatePlaylist(id, name, description) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const response = await apiRequest(mk, '/v1/me/library/playlists/' + encodeURIComponent(id), 'PATCH',
        { attributes: { name, description } });
      if (!response.ok) throw new Error('Updating the playlist failed: HTTP ' + response.status);
      return true;
    },

    async deletePlaylist(id) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const response = await apiRequest(mk, '/v1/me/library/playlists/' + encodeURIComponent(id), 'DELETE');
      if (!response.ok) throw new Error('Deleting the playlist failed: HTTP ' + response.status);
      return true;
    },

    // Library songs are i.xxx; anything else is a catalog song.
    async addToPlaylist(playlistId, songId) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const type = songId.startsWith('i.') ? 'library-songs' : 'songs';
      const response = await apiRequest(mk,
        '/v1/me/library/playlists/' + encodeURIComponent(playlistId) + '/tracks', 'POST',
        { data: [{ id: songId, type }] });
      if (!response.ok) throw new Error('Adding to the playlist failed: HTTP ' + response.status);
      return true;
    },

    // The public API documents no way to remove tracks, so this endpoint is unverified; the
    // HTTP status is reported to tell whether Apple accepts it.
    async removeFromPlaylist(playlistId, songId) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const response = await apiRequest(mk,
        '/v1/me/library/playlists/' + encodeURIComponent(playlistId) + '/tracks?ids[library-songs]='
          + encodeURIComponent(songId) + '&mode=all', 'DELETE');
      if (!response.ok) throw new Error('Removing from the playlist failed: HTTP ' + response.status);
      return true;
    },

    async queueSong(id, next) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const descriptor = { songs: [id] };
      if (next) await mk.playNext(descriptor); else await mk.playLater(descriptor);
      return true;
    },

    async searchCatalog(term) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const storefront = mk.storefrontId || 'us';
      const response = responseBody(await mk.api.music('/v1/catalog/' + storefront + '/search', {
        term, types: 'songs,albums,artists,playlists', limit: 15
      }));
      const results = (response && response.results) || {};
      const data = (key) => (results[key] && results[key].data) || [];
      return {
        songs: data('songs'), albums: data('albums'), artists: data('artists'), playlists: data('playlists')
      };
    },

    // Uploaded songs (library ids start with "i.") have no lyrics. A song without lyrics
    // answers 404, which is reported as null rather than as an error.
    async lyrics(id) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      if (!id || id.startsWith('i.')) return { ttml: null };
      const storefront = mk.storefrontId || 'us';
      try {
        const response = responseBody(await mk.api.music('/v1/catalog/' + storefront + '/songs/' + id + '/lyrics'));
        const item = response && response.data && response.data[0];
        return { ttml: (item && item.attributes && item.attributes.ttml) || null };
      } catch (e) {
        if (e && (e.status === 404 || e.errorCode === 'NOT_FOUND')) return { ttml: null };
        throw e;
      }
    },
    // index is the item's place in the whole queue, as in queueSnapshot.
    async removeQueueItem(index) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const queue = mk.queue;
      if (!queue || typeof queue.remove !== 'function') throw new Error('The queue cannot remove items');
      queue.remove(index);
      return queueSnapshot(mk);
    },

    // playNext inserts right after the current item, which shifts the moved item down by one,
    // so it is removed afterwards: a failed playNext leaves the queue as it was.
    async moveQueueItemNext(index) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const queue = mk.queue;
      const item = queue && queue.items && queue.items[index];
      if (!item) throw new Error('No queue item at ' + index);
      if (typeof queue.remove !== 'function') throw new Error('The queue cannot remove items');
      const id = (item.playParams && item.playParams.catalogId) || item.id;
      await mk.playNext({ songs: [String(id)] });
      queue.remove(index + 1);
      return queueSnapshot(mk);
    },

    async jumpTo(index) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      await mk.changeToMediaAtIndex(index);
      return true;
    },

    // items: [{ catalog, library }]. setQueue fails as a whole when any id cannot be
    // resolved (e.g. not available in this storefront), so unresolved catalog ids are
    // retried with their library id and then dropped.
    // MusicKit has no account API; name and avatar are read from the page. Only selectors
    // that name the user: broader ones can match a "Sign In" label in the page's language.
    account() {
      if (document.querySelector('.signin')) return { name: null, avatar: null };

      let name = null;
      for (const selector of ACCOUNT_NAME_SELECTORS) {
        const element = document.querySelector(selector);
        const text = element && element.textContent.trim();
        if (text) { name = text; break; }
      }

      // The src ends in a fixed size such as 80x80cc.jpg; turning it into a {w}x{h}
      // template lets the app ask the CDN for the size it needs.
      let avatar = null;
      for (const selector of ACCOUNT_AVATAR_SELECTORS) {
        const element = document.querySelector(selector);
        if (element && element.src) {
          avatar = element.src.replace(/\/\d+x\d+(\w*)\.(jpg|jpeg|png|webp)$/, '/{w}x{h}$1.$2');
          break;
        }
      }

      return { name, avatar };
    },

    // unauthorize() revokes the session at Apple's end, not only in this profile.
    async signout() {
      const mk = instance();
      if (mk) await mk.unauthorize();
      return true;
    },

    async playSongs(items, startWith) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      this.subscribe();

      const fallback = new Map();
      let ids = items.map((item) => {
        const id = item.catalog || item.library;
        if (item.catalog && item.library) fallback.set(item.catalog, item.library);
        return id;
      });

      for (let attempt = 0; attempt < 4 && ids.length; attempt++) {
        try {
          await mk.setQueue({ songs: ids, startWith, startPlaying: true });
          await mk.play();
          return true;
        } catch (e) {
          const match = /could not be resolved:\s*([^\n]+)/i.exec(String(e && e.message || e));
          if (!match) throw e;

          const missing = new Set(match[1].split(',').map((id) => id.trim()).filter(Boolean));
          ids = ids
            .map((id) => (missing.has(id) ? fallback.get(id) : id))
            .filter(Boolean);
          missing.forEach((id) => fallback.delete(id));
        }
      }

      throw new Error('None of the songs could be played');
    },

    async seek(seconds) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      await mk.seekToTime(seconds);
      return true;
    },

    // kind is album, playlist or station.
    async playItem(kind, id) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      this.subscribe();
      const queue = { startPlaying: true };
      queue[kind] = id;
      await mk.setQueue(queue);
      await mk.play();
      return true;
    },

    // A shelf that fails comes back empty instead of failing the whole page.
    async home() {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');

      const read = async (path, limit) => {
        try {
          const response = responseBody(await mk.api.music(path, { limit }));
          return (response && response.data) || [];
        } catch (e) {
          return [];
        }
      };

      if (!mk.isAuthorized) {
        let results = {};
        try {
          const response = responseBody(await mk.api.music('/v1/catalog/' + (mk.storefrontId || 'us') + '/charts', {
            types: 'albums,playlists', limit: 15
          }));
          results = (response && response.results) || {};
        } catch (e) {}
        const chart = (key) => (results[key] && results[key][0] && results[key][0].data) || [];
        return { topAlbums: chart('albums'), topPlaylists: chart('playlists') };
      }

      const [recentlyPlayed, recommendations, heavyRotation, recentlyAdded] = await Promise.all([
        read('/v1/me/recent/played', 10),
        read('/v1/me/recommendations', 10),
        read('/v1/me/history/heavy-rotation', 10),
        read('/v1/me/library/recently-added', 25)
      ]);

      return { recentlyPlayed, recommendations, heavyRotation, recentlyAdded };
    },

    setRepeat(mode) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const modes = (window.MusicKit && window.MusicKit.PlayerRepeatMode) || { none: 0, one: 1, all: 2 };
      mk.repeatMode = modes[mode] !== undefined ? modes[mode] : modes.none;
      return true;
    },

    async control(action) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      this.subscribe();
      if (action === 'toggle') {
        if (mk.isPlaying) await mk.pause(); else await mk.play();
      } else if (action === 'next') {
        await mk.skipToNextItem();
      } else if (action === 'previous') {
        await mk.skipToPreviousItem();
      } else if (action === 'play') {
        await mk.play();
      } else if (action === 'pause') {
        await mk.pause();
      }
      return true;
    },

    async librarySongs() {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');

      const progress = (loaded, total) => emit('librarySyncProgress', { loaded, total });

      // Library songs carry no dateAdded; their included library albums do. inFavorites marks
      // the favorites in the same answer, and the plain listing is the fallback if Apple refuses it.
      try {
        return await fetchAll(mk, '/v1/me/library/songs', { include: 'albums', extend: 'inFavorites' }, progress);
      } catch (e) {
        return fetchAll(mk, '/v1/me/library/songs', { include: 'albums' }, progress);
      }
    },

    // Apple adds a song to the library in the background, so its library copy can take a few
    // seconds to exist. Reads go through apiRequest because api.music() caches them.
    async librarySong(catalogId) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const storefront = mk.storefrontId || 'us';
      const read = async (path) => {
        const response = await apiRequest(mk, path, 'GET');
        return response.ok ? response.json() : null;
      };

      for (let attempt = 0; attempt < 5; attempt++) {
        if (attempt > 0) await new Promise((resolve) => setTimeout(resolve, 2000));
        const catalog = await read('/v1/catalog/' + storefront + '/songs/' + encodeURIComponent(catalogId)
          + '?relate=library');
        const song = catalog && catalog.data && catalog.data[0];
        const library = song && song.relationships && song.relationships.library
          && song.relationships.library.data && song.relationships.library.data[0];
        if (!library) continue;

        const result = await read('/v1/me/library/songs/' + encodeURIComponent(library.id) + '?include=albums');
        const item = result && result.data && result.data[0];
        if (item) return item;
      }

      return null;
    },

    async libraryPlaylists() {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');

      return fetchAll(mk, '/v1/me/library/playlists', {}, null);
    },

    // Apple answers an empty playlist's tracks with a 404 instead of an empty list.
    // Home items can be library albums (l.xxx); search results are catalog albums.
    async artistCatalog(id) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const base = '/v1/catalog/' + (mk.storefrontId || 'us') + '/artists/' + encodeURIComponent(id);
      const [songs, albums] = await Promise.all([
        mk.api.music(base + '/view/top-songs', { limit: 20 }).then(responseBody),
        mk.api.music(base + '/albums', { limit: 100 }).then(responseBody)
      ]);
      return { songs: (songs && songs.data) || [], albums: (albums && albums.data) || [] };
    },

    // Catalog artist and album of a song, for songs whose artist or album is not in the library.
    async songLinks(id) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const path = '/v1/catalog/' + (mk.storefrontId || 'us') + '/songs/' + encodeURIComponent(id);
      const response = responseBody(await mk.api.music(path, { include: 'artists,albums' }));
      const song = response && response.data && response.data[0];
      const relationships = (song && song.relationships) || {};
      const first = (key) => relationships[key] && relationships[key].data && relationships[key].data[0];
      const describe = (item) => item ? {
        id: item.id,
        name: (item.attributes && item.attributes.name) || null,
        artist: (item.attributes && item.attributes.artistName) || null,
        artwork: (item.attributes && item.attributes.artwork && item.attributes.artwork.url) || null
      } : null;
      return { artist: describe(first('artists')), album: describe(first('albums')) };
    },

    async albumTracks(id) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');
      const path = id.startsWith('l.')
        ? '/v1/me/library/albums/' + encodeURIComponent(id) + '/tracks'
        : '/v1/catalog/' + (mk.storefrontId || 'us') + '/albums/' + encodeURIComponent(id) + '/tracks';
      return fetchAll(mk, path, {}, null);
    },

    async playlistTracks(id) {
      const mk = instance();
      if (!mk) throw new Error('MusicKit is not ready');

      try {
        // Library playlists are p.xxx; catalog playlists (search, Home) are pl.xxx.
        const path = id.startsWith('pl.')
          ? '/v1/catalog/' + (mk.storefrontId || 'us') + '/playlists/' + encodeURIComponent(id) + '/tracks'
          : '/v1/me/library/playlists/' + encodeURIComponent(id) + '/tracks';
        return await fetchAll(mk, path, {}, null);
      } catch (e) {
        if ((e && e.status === 404) || /404|NOT_FOUND/i.test(String(e && (e.message || e)))) return [];
        throw e;
      }
    }
  };

  return true;
})()
""";
}
