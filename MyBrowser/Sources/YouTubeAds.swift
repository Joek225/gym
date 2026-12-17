import WebKit

/// YouTube's video ads come from the same servers as the videos, so a blocklist can't stop
/// them (and YouTube stops playing when it notices one). Instead, on youtube.com only, this
/// removes the ads from each video's data before the player sees them; any that still slip
/// through are muted, skipped to the end and closed. It also hides banner ads and the
/// "ad blockers aren't allowed" box. Settings → Skip YouTube ads turns it off.
@MainActor
enum YouTubeAds {
    static func install(in controller: WKUserContentController) {
        guard Preferences.skipYouTubeAds else { return }
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart,
                                              forMainFrameOnly: true, in: .page))
    }

    private static let script = #"""
    (() => {
      if (!/(^|\.)youtube\.com$/.test(location.hostname)) return;

      // 1. Take the ads out of the video's data before the player reads it (as uBlock does),
      //    so no ad ever starts and YouTube's ad servers aren't blocked (which it notices).
      const AD_KEYS = ['adPlacements', 'adSlots', 'playerAds', 'adBreakHeartbeatParams'];
      const prune = (o) => {
        if (!o || typeof o !== 'object') return o;
        try {
          for (const target of [o, o.playerResponse, o.response]) {
            if (target && typeof target === 'object') for (const k of AD_KEYS) if (k in target) delete target[k];
          }
          if (Array.isArray(o)) o.forEach(prune);
        } catch (e) {}
        return o;
      };
      const parse = JSON.parse;
      JSON.parse = function () { return prune(parse.apply(this, arguments)); };
      const json = Response.prototype.json;
      Response.prototype.json = function () { return json.apply(this, arguments).then(prune); };
      let initial;
      try {
        Object.defineProperty(window, 'ytInitialPlayerResponse', {
          configurable: true,
          get: () => initial,
          set: (v) => { initial = prune(v); },
        });
      } catch (e) {}

      // 2. Banner, overlay and sidebar ads, and the "ad blockers aren't allowed" box: hidden.
      const css = `ytd-ad-slot-renderer, ytd-in-feed-ad-layout-renderer, ytd-promoted-sparkles-web-renderer,
        ytd-display-ad-renderer, ytd-companion-slot-renderer, ytd-action-companion-ad-renderer,
        ytd-player-legacy-desktop-watch-ads-renderer, #player-ads, #masthead-ad, .ytp-ad-overlay-container,
        ytd-banner-promo-renderer, ytd-statement-banner-renderer, ytd-rich-item-renderer:has(ytd-ad-slot-renderer),
        ytd-enforcement-message-view-model, tp-yt-paper-dialog:has(ytd-enforcement-message-view-model)
        { display: none !important; }`;
      const addStyle = () => {
        if (document.getElementById('bb-yt-ads')) return;
        const s = document.createElement('style'); s.id = 'bb-yt-ads'; s.textContent = css;
        (document.head || document.documentElement).appendChild(s);
      };
      addStyle(); document.addEventListener('DOMContentLoaded', addStyle);

      // 3. Backup for any ad that still gets through: mute it, jump to its end, press Skip.
      //    Also closes the ad-blocker warning and restarts the video it paused.
      let muted = false;
      const tick = () => {
        const warning = document.querySelector('ytd-enforcement-message-view-model');
        const video = document.querySelector('video.html5-main-video') || document.querySelector('#movie_player video');
        if (warning) {
          warning.closest('tp-yt-paper-dialog')?.remove();
          warning.remove();
          document.querySelectorAll('tp-yt-iron-overlay-backdrop').forEach(b => b.remove());
          if (video && video.paused) video.play().catch(() => {});
        }
        const player = document.querySelector('.html5-video-player');
        const skip = document.querySelector('.ytp-skip-ad-button, .ytp-ad-skip-button, .ytp-ad-skip-button-modern, button[class*="skip-ad"]');
        if (skip) skip.click();
        if (player && video && player.classList.contains('ad-showing')) {
          if (!video.muted) { video.muted = true; muted = true; }
          if (isFinite(video.duration) && video.duration > 0 && video.currentTime < video.duration - 0.1) {
            video.currentTime = video.duration - 0.05;
          }
        } else if (video && muted) {
          video.muted = false; muted = false;
        }
      };
      setInterval(tick, 500);
    })();
    """#
}
