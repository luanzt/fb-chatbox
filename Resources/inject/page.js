// FBChat page script: runs in facebook.com's main frame at document start,
// before the page's own scripts. The native side puts `window.__fbchatCSS`
// (theme.css) in front of it and listens on `webkit.messageHandlers.fbchat`.
//
// Facebook module names, the notification rewrite and several layout fixes
// come from fMess (github.com/toanbku/fmess, MIT) and Chatpane
// (github.com/kristofferR/Chatpane, MIT).
(() => {
  if (window.top !== window || window.__fbchatInstalled) return;
  window.__fbchatInstalled = true;

  const post = (message) => {
    try {
      window.webkit.messageHandlers.fbchat.postMessage(message);
    } catch {}
  };

  // Facebook swaps window.setInterval and its kin for its scheduler once its
  // scripts load, and that clearInterval can't stop a timer made before it.
  const setTimeout = window.setTimeout.bind(window);
  const setInterval = window.setInterval.bind(window);
  const clearInterval = window.clearInterval.bind(window);

  const withRoot = (use) => {
    if (document.documentElement) return use(document.documentElement);
    const wait = new MutationObserver(() => {
      if (!document.documentElement) return;
      wait.disconnect();
      use(document.documentElement);
    });
    wait.observe(document, { childList: true });
  };

  /* ------------------------- Facebook's modules ------------------------- */
  // Adjusted as Facebook's loader (window.__d) defines them. Each patch checks
  // the module's shape first and leaves it alone if Facebook changed it.

  // Calls in encrypted chats need WebKit's RTCRtpScriptTransform, which
  // Facebook ships behind gatekeeper 16078.
  const FORCED_GATES = { 16078: true };
  const MODULE_PATCHES = {
    gkx(exports) {
      const gkx = exports.default;
      if (typeof gkx?.add !== 'function') return false;
      exports.default = Object.assign((id) => (Object.hasOwn(FORCED_GATES, id) ? FORCED_GATES[id] : gkx(id)), gkx);
      return true;
    },
    // Facebook's own toasts (group posts, likes) over the chats.
    useHideNotificationsToasts(exports) {
      if (typeof exports.default !== 'function') return false;
      exports.default = () => true;
      return true;
    },
  };

  // Messenger raises a Web Notification only when it runs as the installed
  // messenger.com app and the page is hidden. Rewriting exactly those two
  // checks makes it notify whenever the window isn't the active one, like the
  // old desktop app. Each pattern must match once, else the original runs.
  const FACTORY_REWRITES = {
    useMWLSChatPopperUpper: [
      [/(\w+)\("VisibilityAPI"\)\.isVisibilityHidden\(\)===!0/, '($1("VisibilityAPI").isVisibilityHidden()===!0||!document.hasFocus())'],
      [/\w+\("isMessengerPWA"\)\(\)&&\w+\("justknobx"\)\._\("1465"\)/, '!0'],
    ],
  };
  const rewrittenFactories = {};
  // The page forbids eval but allows blob: scripts. Modules run only when
  // first required, by which time the rewritten factory has loaded.
  const rewriteFactory = (name, factory) => {
    let source = factory.toString();
    for (const [pattern, replacement] of FACTORY_REWRITES[name]) {
      if (source.match(new RegExp(pattern.source, 'g'))?.length !== 1) return;
      source = source.replace(pattern, replacement);
    }
    const key = `fbchat:${name}`;
    const script = document.createElement('script');
    script.src = URL.createObjectURL(new Blob([`window[${JSON.stringify(key)}] = (${source});`], { type: 'text/javascript' }));
    script.onload = () => {
      rewrittenFactories[name] = window[key];
      delete window[key];
      URL.revokeObjectURL(script.src);
      script.remove();
    };
    (document.head || document.documentElement).append(script);
  };
  let defineModule;
  Object.defineProperty(window, '__d', {
    configurable: true,
    get: () => defineModule,
    set(loaderDefine) {
      defineModule = function (name, deps, factory, ...rest) {
        if (typeof factory === 'function' && Object.hasOwn(FACTORY_REWRITES, name)) {
          const original = factory;
          rewriteFactory(name, original);
          factory = function (...args) {
            return (rewrittenFactories[name] ?? original).apply(this, args);
          };
        } else if (typeof factory === 'function' && Object.hasOwn(MODULE_PATCHES, name)) {
          const patch = MODULE_PATCHES[name];
          const original = factory;
          factory = function (...args) {
            const result = original.apply(this, args);
            args.some((arg) => arg && typeof arg === 'object' && arg !== window && patch(arg));
            return result;
          };
          // The loader passes extra arguments only to factories that declare them.
          Object.defineProperty(factory, 'length', { value: original.length });
        }
        return loaderDefine.call(this, name, deps, factory, ...rest);
      };
    },
  });

  /* --------------------------- Notifications ---------------------------- */
  // Web notifications become macOS notifications. A click on one comes back
  // through window.__fbchatClicked and runs the page's own click handler,
  // which opens the chat.
  const shown = new Map();
  const told = new Set();
  let nextId = 1;
  class FBChatNotification extends EventTarget {
    static get permission() {
      return 'granted';
    }
    // Strict-mode code assigning it must not throw.
    static set permission(_) {}
    static requestPermission(callback) {
      callback?.('granted');
      return Promise.resolve('granted');
    }
    constructor(title, options = {}) {
      super();
      this.title = String(title ?? '');
      this.body = String(options.body ?? '');
      this.tag = String(options.tag ?? '');
      this.icon = typeof options.icon === 'string' ? options.icon : '';
      this.data = options.data ?? null;
      this.silent = Boolean(options.silent);
      this.onclick = this.onshow = this.onclose = this.onerror = null;
      // One notification per tag, as in a browser; Messenger's tag is the message id.
      if (this.tag) {
        if (told.has(this.tag)) return;
        told.add(this.tag);
        if (told.size > 200) told.delete(told.values().next().value);
      }
      this.fbchatId = nextId++;
      shown.set(this.fbchatId, this);
      if (shown.size > 100) shown.delete(shown.keys().next().value);
      post({ type: 'notify', id: this.fbchatId, title: this.title, body: this.body, icon: this.icon });
      setTimeout(() => this.fbchatFire('show'));
    }
    // Messenger closes its notifications after a while; the macOS one stays
    // in Notification Center until the window is used again.
    close() {
      if (shown.delete(this.fbchatId)) this.fbchatFire('close');
    }
    fbchatFire(type) {
      const event = new Event(type);
      try {
        this[`on${type}`]?.call(this, event);
      } catch {}
      this.dispatchEvent(event);
    }
  }
  window.Notification = FBChatNotification;
  if (window.ServiceWorkerRegistration) {
    ServiceWorkerRegistration.prototype.showNotification = function (title, options) {
      new FBChatNotification(title, options);
      return Promise.resolve();
    };
  }
  const queryPermission = navigator.permissions?.query?.bind(navigator.permissions);
  if (queryPermission) {
    navigator.permissions.query = (descriptor) =>
      descriptor?.name === 'notifications'
        ? Promise.resolve({ name: 'notifications', state: 'granted', onchange: null, addEventListener() {}, removeEventListener() {} })
        : queryPermission(descriptor);
  }
  Object.defineProperty(window, '__fbchatClicked', {
    value: (id) => {
      const notification = shown.get(id);
      if (!notification) return false;
      notification.fbchatFire('click');
      return true;
    },
  });

  /* ----------------------------- Telemetry ------------------------------ */
  // Messenger batches analytics (Banzai, Quick Metrics, Pixel) into POSTs
  // every few seconds, forever: answered here without touching the network.
  // Anchored to pure logging sinks only; GraphQL, the bootloader, uploads and
  // the realtime sockets must stay reachable (Chatpane, lib/telemetry.ts).
  const TELEMETRY = /^\/(ajax\/bz|a\/bz|ajax\/bnzai)(\/|$)|^\/ajax\/qm(\.php)?(\/|$)|^\/common\/scribe_endpoint(\.php)?$|^\/security\/hsts-pixel\.gif$|^\/tr(\/|$)|^\/ajax\/error\//;
  const isTelemetry = (raw) => {
    try {
      const url = new URL(raw, location.href);
      if (!/(^|\.)(facebook\.com|messenger\.com)$/.test(url.hostname)) return false;
      return url.hostname === 'pixel.facebook.com' || TELEMETRY.test(url.pathname);
    } catch {
      return false;
    }
  };
  const nativeFetch = window.fetch;
  window.fetch = function (...args) {
    try {
      const input = args[0];
      const raw = typeof input === 'string' ? input : input?.url ?? String(input);
      if (isTelemetry(raw)) return Promise.resolve(new Response(null, { status: 204 }));
    } catch {}
    return nativeFetch.apply(this, args);
  };
  const xhr = XMLHttpRequest.prototype;
  const nativeOpen = xhr.open;
  const nativeSend = xhr.send;
  xhr.open = function (...args) {
    try {
      this.__fbchatBlocked = isTelemetry(args[1]);
    } catch {
      this.__fbchatBlocked = false;
    }
    // Always open: Facebook sets headers next, which throws on an unopened request.
    return nativeOpen.apply(this, args);
  };
  xhr.send = function (...args) {
    if (!this.__fbchatBlocked) return nativeSend.apply(this, args);
    // A clean empty 200: a dropped batch would only be queued and sent again.
    setTimeout(() => {
      try {
        for (const [key, value] of [['readyState', 4], ['status', 200], ['statusText', 'OK'], ['responseText', ''], ['response', ''], ['responseURL', '']]) {
          Object.defineProperty(this, key, { value, configurable: true });
        }
        this.dispatchEvent(new Event('readystatechange'));
        this.dispatchEvent(new ProgressEvent('load'));
        this.dispatchEvent(new ProgressEvent('loadend'));
      } catch {}
    });
  };
  const nativeBeacon = Navigator.prototype.sendBeacon;
  Navigator.prototype.sendBeacon = function (...args) {
    try {
      if (isTelemetry(args[0])) return true;
    } catch {}
    return nativeBeacon.apply(this, args);
  };
  // Long sessions otherwise keep thousands of resource timing entries alive.
  try {
    const nativeBufferSize = Performance.prototype.setResourceTimingBufferSize;
    Performance.prototype.setResourceTimingBufferSize = function (size) {
      return nativeBufferSize.call(this, Math.min(Number(size) >>> 0, 150));
    };
    performance.setResourceTimingBufferSize(150);
    // WebKit is still draining entries during the event; clear right after.
    performance.addEventListener('resourcetimingbufferfull', () => setTimeout(() => performance.clearResourceTimings()));
  } catch {}

  /* ------------------------- Route and links ---------------------------- */
  // Facebook moves between pages through the History API, not real loads.
  const CHATS = 'data-fbchat-chats';
  const onChatsPage = () => /^\/(messages|messenger_media)(\/|$)/.test(location.pathname);
  const composer = () => document.querySelector('[role="main"] [contenteditable="true"][role="textbox"]');
  const fieldWithCursor = () => document.activeElement?.closest?.('input, textarea, [contenteditable="true"]') ?? null;
  // Opening a chat puts the cursor in its message box. The old chat's box is
  // on screen for a moment, so wait for a different one; a field clicked
  // meanwhile (the search, say) keeps the cursor.
  let focusTimer;
  const focusComposer = () => {
    clearInterval(focusTimer);
    const previous = composer();
    const startedIn = fieldWithCursor();
    let tries = 0;
    const timer = (focusTimer = setInterval(() => {
      tries += 1;
      const box = composer();
      const field = fieldWithCursor();
      if (field && field !== box && field !== previous && field !== startedIn) return clearInterval(timer);
      if ((box && (box !== previous || tries > 10)) || tries > 60) {
        clearInterval(timer);
        if (box && document.activeElement !== box) box.focus();
      }
    }, 50));
  };
  // Messenger draws dark only while the account's dark mode follows the
  // system; the chats are always dark here.
  const forceDark = () => {
    const root = document.documentElement;
    if (!root || !onChatsPage()) return;
    if (!root.classList.contains('__fb-dark-mode')) root.classList.add('__fb-dark-mode');
    if (root.classList.contains('__fb-light-mode')) root.classList.remove('__fb-light-mode');
  };
  // A chat theme's wallpaper is an inline background-image on an element
  // between the message log and the chat's drop zone (Chatpane, MIT). They
  // are marked for theme.css, which takes the image off; a CSS :has(log)
  // selector would make WebKit recheck it as messages scroll in.
  const WALLPAPER = 'data-fbchat-wallpaper';
  let wallpapers = [];
  setInterval(() => {
    if (document.hidden) return;
    const log = onChatsPage() ? document.querySelector('[role="main"] [role="log"]') : null;
    const zone = log?.parentElement?.closest('[data-mw-file-dropzone]');
    const next = [];
    for (let el = zone && log.parentElement; el && el !== zone; el = el.parentElement) {
      if (el.style.backgroundImage) next.push(el);
    }
    for (const el of wallpapers) if (!next.includes(el)) el.removeAttribute(WALLPAPER);
    for (const el of next) if (!el.hasAttribute(WALLPAPER)) el.setAttribute(WALLPAPER, '');
    wallpapers = next;
  }, 400);
  // Your bubbles: pencilYellow to amber, left to right. Messenger colors them
  // through atomic classes (`.x… { background-color:
  // var(--chat-outgoing-message-bubble-background-color) }`) whose names
  // change between builds, so they are read from Facebook's own stylesheets,
  // which it keeps extending as it renders (Chatpane, MIT).
  const BUBBLE_COLOR = /^var\(--chat-outgoing-message-bubble-background-color[,)]/;
  const bubbleClasses = new Set();
  const rulesRead = new WeakMap();
  const bubbleStyle = document.createElement('style');
  const collectBubbles = (rules) => {
    for (const rule of rules) {
      if (rule.cssRules && !rule.selectorText) {
        collectBubbles(rule.cssRules);
        continue;
      }
      if (!/^\.[\w-]+$/.test(rule.selectorText ?? '')) continue;
      const color = rule.style?.getPropertyValue('background-color').replace(/\s/g, '') ?? '';
      if (BUBBLE_COLOR.test(color)) bubbleClasses.add(rule.selectorText);
    }
  };
  setInterval(() => {
    if (document.hidden || !onChatsPage()) return;
    const known = bubbleClasses.size;
    for (const sheet of document.styleSheets) {
      let rules;
      try {
        rules = sheet.cssRules;
      } catch {
        continue; // cross-origin
      }
      if (rulesRead.get(sheet) === rules.length) continue;
      rulesRead.set(sheet, rules.length);
      collectBubbles(rules);
    }
    if (bubbleClasses.size === known) return;
    bubbleStyle.textContent = `html[data-fbchat-chats] [role="main"] :is(${[...bubbleClasses].join(', ')}) {
  background-image: linear-gradient(90deg, #f0d050, #f0b27a) !important;
}`;
    if (!bubbleStyle.isConnected) document.documentElement.append(bubbleStyle);
  }, 1000);
  // /t/<id> and /e2ee/t/<id> are the same chat.
  const chatOf = (path) => path?.match(/^\/messages\/(?:e2ee\/)?t\/([^/]+)/)?.[1] ?? null;
  let lastPath = null;
  const syncRoute = () => {
    const root = document.documentElement;
    if (!root) return;
    root.toggleAttribute(CHATS, onChatsPage());
    forceDark();
    if (location.pathname === lastPath) return;
    const opened = chatOf(location.pathname);
    const another = opened && opened !== chatOf(lastPath);
    lastPath = location.pathname;
    if (another) focusComposer();
  };
  for (const method of ['pushState', 'replaceState']) {
    const original = history[method];
    history[method] = function (...args) {
      const result = original.apply(this, args);
      syncRoute();
      return result;
    };
  }
  window.addEventListener('popstate', syncRoute);
  withRoot((root) => {
    const style = document.createElement('style');
    style.id = 'fbchat-theme';
    style.textContent = window.__fbchatCSS ?? '';
    root.append(style);
    syncRoute();
    new MutationObserver(forceDark).observe(root, { attributes: true, attributeFilter: ['class'] });
  });

  // Links in a chat to the rest of Facebook (reels, posts, profiles) or the
  // web open in the browser; files from Facebook's CDN are downloaded. Keep
  // IN_APP_PATHS in step with chatPaths in LinkPolicy.swift.
  const IN_APP_PATHS = ['/messages', '/messenger_media', '/groupcall', '/videocall'];
  const isHost = (host, domains) => domains.some((domain) => host === domain || host.endsWith(`.${domain}`));
  document.addEventListener(
    'click',
    (event) => {
      if (!onChatsPage() || event.button !== 0) return;
      const link = event.target instanceof Element ? event.target.closest('a[href]') : null;
      if (!link) return;
      let url;
      try {
        url = new URL(link.href, location.href);
      } catch {
        return;
      }
      if (!/^https?:$/.test(url.protocol)) return;
      const facebook = isHost(url.hostname, ['facebook.com', 'messenger.com']);
      if (facebook && IN_APP_PATHS.some((path) => url.pathname === path || url.pathname.startsWith(`${path}/`))) return;
      event.preventDefault();
      event.stopImmediatePropagation();
      post({ type: isHost(url.hostname, ['fbcdn.net']) ? 'download' : 'open', url: url.href });
    },
    true,
  );

  /* ---------------------------- Unread chats ---------------------------- */
  const chatLinks = () => {
    const seen = new Set();
    const links = [];
    for (const link of document.querySelectorAll('[role="navigation"] [role="row"] a[href*="/t/"], [role="grid"] [role="row"] a[href*="/t/"]')) {
      const href = link.getAttribute('href');
      if (!href || seen.has(href)) continue;
      seen.add(href);
      links.push(link);
    }
    return links;
  };
  // Facebook's own unread count: the "(N)" it puts in front of the page title,
  // the number a browser tab shows. Guessing from the chat rows' markup
  // miscounted read chats.
  let lastUnread = -1;
  setInterval(() => {
    // While the page (re)loads the title has no "(N)" yet; keep the last count
    // instead of blinking the badge off.
    if (document.readyState !== 'complete' || !document.title.trim()) return;
    const count = Number(/^\s*\((\d+)\)/.exec(document.title)?.[1] ?? 0);
    if (count === lastUnread) return;
    lastUnread = count;
    post({ type: 'unread', count });
  }, 2000);

  /* ------------------------ Commands from the menu ---------------------- */
  const openIndex = (links) =>
    links.findIndex((link) => link.getAttribute('aria-current') === 'page' || chatOf(new URL(link.href, location.href).pathname) === chatOf(location.pathname));
  Object.defineProperty(window, '__fbchatCommand', {
    value: (name, argument) => {
      const links = chatLinks();
      switch (name) {
        case 'search': {
          const field = document.querySelector('[role="navigation"] input[type="search"]') ?? document.querySelector('input[type="search"]');
          field?.focus();
          field?.select?.();
          return Boolean(field);
        }
        case 'new': {
          const link = document.querySelector('a[href="/messages/new/"]');
          link?.click();
          return Boolean(link);
        }
        case 'open':
          links[argument - 1]?.click();
          return Boolean(links[argument - 1]);
        case 'step': {
          const index = Math.min(Math.max(openIndex(links) + argument, 0), links.length - 1);
          links[index]?.click();
          return Boolean(links[index]);
        }
        default:
          return false;
      }
    },
  });
})();
