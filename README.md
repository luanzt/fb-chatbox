# ChatBox

<img src="Resources/AppIcon-preview.png" width="96" alt="ChatBox icon">

A native macOS window for Facebook Messenger chats, without the rest of Facebook.
Meta shut down the Messenger desktop app (December 2025) and messenger.com
(April 2026); chats now live at facebook.com/messages. This app shows that page
in the system WebKit, keeps the window on the chats, and paints it with omp's
`graphite-amber` theme.

Unofficial; not affiliated with Meta. You sign in on Facebook's own page; the
app has no server and sees no password.

## Install

Download `ChatBox-<version>.dmg` from
[Releases](https://github.com/luanzt/fb-chatbox/releases) and drag ChatBox into
Applications. It is not notarized: the first time, right-click the app and
choose Open. Later versions install themselves (ChatBox ▸ Check for Updates…,
and a daily check through Sparkle).

## Build and run

```bash
./scripts/package.sh 0.1.0   # → build/ChatBox.app + build/ChatBox-0.1.0.dmg
open build/ChatBox.app     # or copy it to /Applications
swift test                   # link routing and user-agent rules
swift scripts/make-icon.swift  # redraws Resources/AppIcon.icns
```

Requires macOS 15+ and Xcode 26+ (Swift 6.2).

## Why it is lighter than a browser tab

- Only the chats load. The feed, reels and other Facebook pages never run here:
  links to them open in the default browser, and Facebook's post-login landing
  on the feed is sent to `/messages/` instead.
- Facebook's analytics batches (Banzai, Quick Metrics, Pixel, JS error reports)
  are answered in the page without touching the network.
- Messenger's always-running AudioContexts are suspended while no sound plays
  (they keep coreaudiod busy and stop the Mac from idle sleeping).
- A WebKit layout trap in shared-post previews (100%-height images in
  aspect-ratio boxes, seconds per layout) is defused with CSS.
- Resource-timing entries are capped so long sessions don't hoard them.

## Features

- Native notifications for new messages (Messenger's own, enabled for an
  unfocused window); clicking one opens the chat. Delivered ones clear when you
  come back to the window.
- Unread count on the Dock icon and in the title: Facebook's own count, the
  "(N)" a browser tab shows.
- Closing the window hides it; the app keeps receiving. ⌘Q quits.
- Downloads (photo viewer, files sent in chats) go to ~/Downloads.
- Calls open in their own window (camera and microphone are asked once).
- Reloads by itself after a sleep longer than 30 minutes, after a web content
  crash, and while offline.

| Shortcut | Action |
| --- | --- |
| ⌘K | Search chats |
| ⌘N | New message |
| ⌘1 … ⌘9 | Open the 1st … 9th chat |
| ⇧⌘] / ⇧⌘[ | Next / previous chat |
| ⌘R | Reload |
| ⌘+ / ⌘− / ⌘0 | Zoom (remembered) |
| ⌥⌘1 | Show the ChatBox window |

Web Inspector: `defaults write dev.luan.fbchat inspectable -bool true`, then
relaunch and right-click → Inspect Element.

## Layout

| Path | Role |
| --- | --- |
| `Sources/FBChatCore/LinkPolicy.swift` | Which loads stay in the window, open in the browser, or download |
| `Sources/FBChatCore/UserAgent.swift` | Identifies as the Safari release of the running WebKit (Facebook treats WKWebView's own UA as unsupported) |
| `Sources/FBChat/MessengerWindowController.swift` | Window, WKWebView, navigation/UI delegates, page messages, sleep/offline recovery |
| `Sources/FBChat/PopupWindowController.swift` | Call windows opened by the page |
| `Sources/FBChat/Notifier.swift`, `Downloads.swift` | Notification Center and ~/Downloads |
| `Resources/inject/page.js` | Page script: Facebook module patches, Notification bridge, telemetry blocking, routes and links, unread count, menu commands |
| `Resources/inject/theme.css` | graphite-amber over Messenger's CSS variables; hides Facebook's top bar |
| `Resources/inject/audio-idle.js` | Suspends idle AudioContexts (every frame) |

Facebook changes its web app often; when something breaks, the selectors and
module names in `page.js` and `theme.css` are the place to look.

## Releases

`.claude/skills/release-app/SKILL.md` is the checklist: `scripts/package.sh`
builds the DMG, `scripts/generate-appcast.sh` signs it with the Sparkle EdDSA key
(Keychain account `fbchat-ed25519`), then the tag, GitHub Release and root
`appcast.xml` are published in that order.

## Credits

Approach, Facebook module names, the notification rewrite, telemetry list and
several layout fixes come from two MIT-licensed Messenger apps:
[fMess](https://github.com/toanbku/fmess) and
[Chatpane](https://github.com/kristofferR/Chatpane).
