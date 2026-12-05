# Unreel

Instagram and YouTube without Reels and Shorts, as one iOS app.

Unreel opens the mobile websites full screen, with no browser bars, and blocks
short-form video at three levels:

1. **Page loads.** Navigation to `/reels/`, `/reel/…`, `/shorts/…` and profile
   Reels/Shorts tabs is cancelled before it starts.
2. **In-page navigation.** Both sites change pages without reloading. An
   injected script catches taps on blocked links, `history.pushState`, and
   back/forward, and sends you back.
3. **Elements.** CSS hides the Reels and Shorts tabs, Shorts shelves, reel posts
   in the feed and grids, and "Open app" buttons.

Shorts links open in the normal YouTube player instead (`/shorts/ID` becomes
`/watch?v=ID`), so a video a friend sends still works without the swipe feed.
Links to other sites open in a Safari sheet. Links that would jump into the
real Instagram or YouTube app are dropped.

## Install on your iPhone

You need a Mac with Xcode 26 or later and an Apple developer account (a free
account works too, but you'll need to reinstall every 7 days).

1. Create `Config/Local.xcconfig`:
   ```
   DEVELOPMENT_TEAM = YOURTEAMID
   BUNDLE_ID_PREFIX = com.yourname
   ```
   Your team ID is on https://developer.apple.com/account under Membership.
2. Open `Unreel.xcodeproj`, choose your iPhone as the run destination, and press Run.
3. On first install, trust the developer in Settings > General > VPN & Device Management.

## Filters

Each site has its own filters page (the slider button on its card), grouped
the way you'd expect:

- **Instagram:** DMs only mode, Block Reels (with options to allow reels sent in
  DMs, hide reels in the feed and grids, and hide video posts), hide the main
  feed, block the Following feed, hide ads and suggested posts, hide the
  Explore grid, hide Stories.
- **YouTube:** Hide Shorts (with an option to allow Shorts from direct
  links), hide the main feed, hide the Subscriptions tab, hide suggestions on
  videos, hide comments.

Under **Advanced > Custom rules** you can add your own CSS selectors to hide
and URL patterns to block, without rebuilding the app.

## When a site changes

All built-in filters live in [`Unreel/Resources/Rules.json`](Unreel/Resources/Rules.json).
Each feature can use any of these:

| Field | What it does |
| --- | --- |
| `blockPaths` | Regexes matched against the URL path and query (`/explore/`, `/?variant=following`). Matching pages never open. |
| `hideSelectors` | CSS selectors hidden with `display: none`. `:has()` works. `html[data-unreel-path='/']` limits a rule to one page. |
| `hideIfText` | Hides each `selector` element that contains a `within` element whose text matches `text`. Used for labels like "Sponsored". |
| `redirects` | A `from` regex and a `to` template (`$1` etc.), applied to the path. |
| `exceptions` | Allows a blocked `path` when you arrive from a page matching `from`. Only that one page; swiping on is still blocked. |
| `homePath` | Replaces the start page while the feature is on. |
| `parent` | Makes it a sub-option that only applies while the parent feature is on. |

Platform-level fields are `cleanupCSS` (always applied) and `inAppHosts`
(domains that stay in the app, such as the login pages; anything else opens
in Safari).

To find new selectors, run a Debug build. Then on your Mac open Safari >
Develop > *your iPhone or simulator* > the page. Debug builds also accept
launch arguments, so you can test from the command line:

```sh
# Open a page with a filter forced on, and print what a JS snippet returns.
xcrun simctl launch booted sh.shen.unreel -open youtube \
  -url "https://m.youtube.com/watch?v=aqz-KE-bpKQ" \
  -feature.youtube.comments '<true/>' \
  -probe64 "$(echo 'document.title' | base64)"
```

`-filters instagram` opens a site's filters page on launch.

## Limits

- This is the mobile web version, so features the sites keep for their apps
  are missing (YouTube background play, for example).
- Selectors break when Instagram or YouTube ship a redesign. Page-load and
  route blocking keep working because they only look at URLs.
- Apple doesn't accept apps that wrap other companies' websites, so this is
  meant to be built from source.

## License

MIT

Instagram and YouTube are trademarks of their owners. Unreel is not
affiliated with either; the icons in the picker are simple drawings so you
can tell the two apart.
