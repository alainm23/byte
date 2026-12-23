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
  const VERSION = 12;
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

      const [recentlyPlayed, recommendations, heavyRotation, recentlyAdded] = await Promise.all([
        read('/v1/me/recent/played', 10),
        read('/v1/me/recommendations', 10),
        read('/v1/me/history/heavy-rotation', 10),
        read('/v1/me/library/recently-added', 25)
      ]);

      return { recentlyPlayed, recommendations, heavyRotation, recentlyAdded };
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

      const body = responseBody;
      const page = async (offset) =>
        // Library songs carry no dateAdded; their included library albums do.
        body(await mk.api.music('/v1/me/library/songs', { limit: PAGE_SIZE, offset, include: 'albums' }));

      const first = await page(0);
      const songs = (first.data || []).slice();
      const total = (first.meta && first.meta.total) || 0;
      const progress = () => emit('librarySyncProgress', { loaded: songs.length, total });
      progress();

      if (total) {
        const offsets = [];
        for (let offset = PAGE_SIZE; offset < total; offset += PAGE_SIZE) offsets.push(offset);
        for (let i = 0; i < offsets.length; i += PARALLEL_PAGES) {
          const pages = await Promise.all(offsets.slice(i, i + PARALLEL_PAGES).map(page));
          pages.forEach((p) => Array.prototype.push.apply(songs, p.data || []));
          progress();
        }
      } else {
        let next = first.next;
        while (next) {
          const p = body(await mk.api.music(next));
          Array.prototype.push.apply(songs, p.data || []);
          next = p.next;
          progress();
        }
      }

      return songs;
    }
  };

  return true;
})()
""";
}
