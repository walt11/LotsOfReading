# LotsOfReading

A native SwiftUI RSS reader for iPhone and iPad (iOS 17+), with a standalone local account and support for FreshRSS and Nextcloud News. Inspired by the reading workflow of [Nextcloud News for Android](https://github.com/nextcloud/news-android), with native iOS navigation.

## Connect

Choose an account type on the welcome screen:

- **On this device:** choose Start reading. No server, username, or password is needed. Add RSS/Atom/JSON feed URLs, discover feeds from a website, or import OPML. Existing users can add the local account from Settings → account card → Add account.
- **FreshRSS:** enable API access, set an API password in your FreshRSS profile, and enter the installation URL or full `/api/greader.php` address.
- **Nextcloud News:** enable the News server app and enter the Nextcloud installation URL, username, and app password. Include any installation subfolder, not the News page URL.

The server connection requires HTTPS with a trusted certificate. Credentials use the device-only Keychain. Explore a demo without connecting to a server.

## Reading and settings

- Unread-first reading with All, Today, Starred, feed, and folder views; thumbnails and feed favicons.
- Five list layouts and exactly five full themes: Light, Dark, Paper, Slate, Editorial. Theme changes update open settings immediately.
- A custom accent color picker, quick color choices, and reset to blue. Your accent applies to controls, back arrows, sidebar icons, unread markers, feed placeholders, and article links, and is saved independently of the theme.
- Search at the top right; mark-read and options at the bottom right. Immediate bulk-read with a six-second Undo banner.
- Selection-based bulk-read, mark above/below an article, and mark before a chosen date.
- Configurable left and right article-list swipes in Settings → Article list → Swipe actions: read/unread, star/unstar, read later, or none. Optional full-swipe activation and a reset to the original right-to-read/left-to-star behavior. Changes apply immediately across all list layouts and persist across launches.
- Full-article extraction on the device using Mozilla Readability and libxml2. Per-feed choice of feed text, full article, or original website.
- Previous/next buttons, horizontal article swiping, keyboard navigation, reading-position restoration, Recently read, and Continue reading.
- Read later, external saved webpages, and article tags.
- Article options at the top right; star, read/unread, save, and share at the bottom.
- Must Read, Short reads, editable saved searches, keyword/author mute filters, and duplicate URL grouping. Hidden items can be revealed without changing server read status.
- Settings organized into account management, theme, accent color, article list, reading, subscriptions/OPML, searches/filters, sync/offline, and notifications.

## Subscriptions and accounts

Add, rename, move, and unsubscribe from feeds. Pasted `feed:` links and line-wrapped URLs are normalized without changing case-sensitive feed identifiers. Reeder shared-page links resolve to their advertised JSON feed. FreshRSS subscription failures include JSON-feed setup guidance; JSON format support on server accounts depends on the server version. Rename/delete folders while preserving their feeds. FreshRSS creates a new folder by assigning a feed to it; Nextcloud can also create empty folders.

The local account supports the same reading, folder, read-later, favorite, tagging, and offline tools. It fetches RSS 2, RSS 1, Atom, and JSON Feed 1/1.1 directly from publishers, using ETag/Last-Modified conditional requests. Article IDs are stable per feed; refreshes preserve read status, favorites, and articles that have rolled out of the publisher's feed. One broken feed does not prevent the others from updating. Feed settings shows its last refresh error. Both HTTP and HTTPS publisher URLs are supported; authenticated server accounts still require HTTPS. Local subscriptions, articles, read state, and tags do not sync to other devices.

OPML import previews new subscriptions, skips duplicate URLs (local accounts also normalize URL host, default port, and fragment), preserves folders (nested folders use the innermost name), and reports partial failures. OPML export preserves subscription titles, addresses, and folders. Neither operation includes passwords, articles, read state, or tags.

The local account and multiple FreshRSS and Nextcloud accounts have separate offline libraries, pending changes, tags, searches, and reading history. Credentials use the device-only Keychain. The old single-account cache migrates on first launch; unreadable caches are preserved rather than overwritten. Choosing On this device again reopens its existing library.

## Offline and sync

Feed-provided text and queued read/star edits are saved automatically. Optional downloads add full article text and images for unread, starred, and saved items, with Wi-Fi-only downloads, retention, storage limits, progress, cancellation, and cache clearing.

FreshRSS refresh reconciles lightweight article ID/state lists and downloads only missing bodies after the initial sync. Nextcloud refresh requests articles changed since the server modification cursor. Pull-to-refresh and configurable refresh on opening/return remain available.

Background refresh and selected-feed/topic notifications are opt-in. Notifications are generated for new matching articles discovered by a refresh of the active account. iOS controls background execution and delivery timing; this is not a push service. Server accounts depend on their server's feed crawling; the local account fetches publishers directly.

## Feed links from other apps

LotsOfReading registers the `feed:` URL scheme. A browser’s Allow/Open prompt can launch it with the feed address filled in. Choose an account and folder, then tap Add. If no account is set up, the link stays available while you create a local account or connect a server. Cancel leaves subscriptions unchanged.

Explicit links can use `lotsofreading://subscribe?url=` followed by a percent-encoded HTTP/HTTPS feed address. Existing widget article links continue to work. iOS chooses the handler when multiple apps register `feed:`; LotsOfReading cannot override that choice.

## Widget and Safari extension

- A configurable Home Screen widget shows recent headlines and counts for an account, feed, or folder. Tapping a story opens it in the correct account.
- The share extension saves external webpages or discovers RSS/Atom/JSON feeds to subscribe to. Requests are queued in the App Group and imported the next time LotsOfReading opens with the chosen account.
- Both extensions require signing profiles supporting `group.net.jwalter.LotsOfReading` for the app and both extension targets.

## Practical limits

Tags, read-later links, filters, and saved searches are local to this device and account; they are not synced through FreshRSS or Nextcloud. Full-text extraction depends on accessible server-rendered HTML and falls back to feed text when extraction fails. It does not bypass login or subscription requirements. There are no AI features, summaries, or translation services.

The app icon is a pure-white (#FFFFFF) folded newspaper with heavy sans-serif “LoR” lettering on pure black (#000000). Its production asset is `LotsOfReading/Assets.xcassets/AppIconFolded.appiconset/AppIcon.png`.

## Build and test

Open `LotsOfReading.xcodeproj`, choose a simulator or connected device, and Run. Select your development team for device signing. The project is generated by XcodeGen from `project.yml`; run `xcodegen generate` after changing that specification. No package downloads are required at build time. Mozilla Readability 0.6.0 and its standalone DOM parser are bundled with their Apache 2.0 notice; libxml2 repairs HTML before extraction. All three targets use automatic signing and the same App Group.

```sh
xcodebuild -scheme LotsOfReading -sdk iphonesimulator -configuration Debug CODE_SIGNING_ALLOWED=NO build
xcodebuild -scheme LotsOfReading -destination 'platform=iOS Simulator,name=<installed simulator>' CODE_SIGNING_ALLOWED=NO test
```

The tests include URLProtocol-based API checks, isolated store concurrency tests, persistence/model tests, and UI flows for bulk read/undo, reader navigation/content/rotation, all five themes, all five list layouts, and maximum accessibility text size. UI tests use demo data or an isolated local library with a deterministic feed transport; they do not modify a live account. Local-account tests cover RSS/Atom parsing, conditional requests, persistence, OPML import/export, partial failures, and edits made during refresh.

The app and both extensions use the `net.jwalter.LotsOfReading` identifier family and `group.net.jwalter.LotsOfReading` App Group. Device builds require signing profiles with this capability.

## API references

- [FreshRSS Google Reader API](https://freshrss.github.io/FreshRSS/en/developers/06_GoogleReader_API.html)
- [FreshRSS endpoint implementation](https://github.com/FreshRSS/FreshRSS/blob/edge/p/api/greader.php)
- [Nextcloud News API v1.3](https://nextcloud.github.io/news/development/api/api-v1-3/)
- [RSS 2.0 specification](https://www.rssboard.org/rss-specification)
- [Atom specification (RFC 4287)](https://www.rfc-editor.org/rfc/rfc4287)

## Support and privacy

- [Support](https://walt11.github.io/LotsOfReading/support/)
- [Privacy policy](https://walt11.github.io/LotsOfReading/privacy/)
- Email: [LotsOfReading@jwalter.net](mailto:LotsOfReading@jwalter.net)

The public pages are static HTML in `docs/`, published from `main` using GitHub Pages. They use no analytics scripts, external fonts, or contact forms.

LotsOfReading is not affiliated with, endorsed by, or sponsored by the FreshRSS or Nextcloud projects.

© 2026 John Walter. All rights reserved. Bundled third-party components retain their own licenses and notices.
