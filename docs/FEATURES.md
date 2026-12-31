# Boro for Mac: feature guide

The detailed reference for every feature. For installing, see the [README](../README.md).

Boro is a black pill at
the top centre of the screen, over the menu bar. Hover over it (or click it) and it springs open
into a wide panel with your media, weather, calendar, a focus timer, a clipboard and a shelf.
Small "peeks" drop down from the pill for things like charging, app launches, timers and Claude Code.

Native Swift and SwiftUI, built with Swift Package Manager (Command Line Tools only, no Xcode).
Everything it uses is free; no Apple developer account is needed.

## What it does

**Closed pill** (~200 × 32 pt): when something is playing, tiny album art on the left and a small
audio-bar visualiser on the right, tinted with the artwork's colour. While the focus timer runs and
nothing is playing, it shows the countdown instead.

**Expanded panel** (~640 × 236 pt; Clipboard tab is taller): opens with a spring animation that
morphs the pill's shape. It closes shortly after the pointer leaves.

- Top row: Settings, **Apps**, Volume, Tasks and Bots, then a **Home | Clipboard | Shelf** switch and
  quick-launch app icons (editable in Settings). Everything else is a tile on the Apps page (see below).
- **Home** cards:
  - **Now Playing**: artwork, title and artist, progress, previous / play-pause / next. Hidden when nothing is playing.
  - **Weather**: temperature, city, condition symbol, high and low (Open-Meteo).
  - **Calendar**: weekday and date, plus your next event today or tomorrow.
  - **Timer**: 25:00 focus timer (length set in Settings) with play/pause and reset; a peek and a sound when it finishes.
  - Under the cards: a karaoke-style lyrics line (current line bold, next line grey) and shortcut chips
    (YouTube, Messages, Clipboard, Recents, Downloads; Mail, Notes and Screenshot can be added).
- **Edit mode** (Apps › Edit Home): cards wiggle and get a "–" badge to hide them. Reorder with the
  arrows or by dragging one card onto another. **Add** brings back hidden cards and adds shortcut
  chips. The layout is saved in UserDefaults.
- **Volume** (speaker icon) and **Brightness** (Apps › Brightness) swap the cards for a large slider.
- **Theme** (Apps › Dark / Light): one click switches the boro between Dark Matte and White Matte
  and also switches macOS Light/Dark mode (through System Events; macOS asks once for Automation
  permission). It can also swap your wallpaper between two images you choose in Settings. That
  option is off by default, and Boro only changes which image is shown; it never deletes anything.

**Apps** (the grid icon in the top row; "Go to Apps" in the command palette):
- One page for everything that is not Home, Clipboard, Shelf, Tasks or Bots. Each thing is a tile with its icon and name:
  Today, Mirror, Teleprompter, Brightness, Keep Awake, Dark / Light, Edit Home and Mac Apps (Launchpad, or the Apps app on
  macOS 26); every tool (Calculator, Notes, Timer and the rest); Screenshots, Monitor, Mac Tools, Rings and Stocks; Claude
  Usage, Activity, Terminal and Homebrew.
- A tile opens the page that thing always had, on the right tool or tab. While such a page is open the Apps icon stays lit,
  and one click on it goes back to the grid. The grid is a way in, not a place to stay: the next time the boro opens it is on
  Home (or on the page you left).
- **Search** at the top: type a few letters of a name or of what the thing does ("cpu", "stripe", "pdf") and press Return to
  open the first match. **Recent** is one line of the tiles you opened last.
- **More apps** holds the tiles that are switched off, with a small plus. One click adds a tile and opens it; this flips the
  same switch Settings › Extras has (a tool comes with the other tools, a System or Developer tile with its group). Right-click
  a tile for **Remove from Apps**. A single tool can be removed by itself, which is the same as hiding it in Settings › Tools.
- Keep Awake is lit while the Mac is kept awake; right-click it for a duration. A tile for something this Mac cannot do
  (brightness on an unsupported display, Homebrew where it is not installed) is left out.
- The tiles, the palette's "Open …" entries and the switches of Settings › Extras read one list (`Apps.swift`).
  `Boro --apps-selftest` checks it: every tool and tab has a tile, a new install has only the essentials on, and a click
  switches the right thing on.

**Clipboard tab** (also opens with ⌃⌥V or the Clipboard chip):
- Keeps the last 50 things you copy: text, links, images, and file copies (as references to the
  files, not copies of them).
- **Saved** snippets sit at the top and stay until you delete them. Pin any history item, or make
  a new one with **New Snippet**. Saved snippets can be renamed, reordered and deleted.
- Click an item to copy it back (a "Copied" peek confirms). Optionally, Boro can also paste it
  into the front app; this needs Accessibility permission and is off by default.
- Search box, delete single items, and **Clear History** (asks for a second click; Saved items are not touched).
- Privacy: it never stores items marked concealed, transient or auto-generated
  (`org.nspasteboard.ConcealedType` / `TransientType` / `AutoGeneratedType`). It ignores anything
  copied while a password manager is the front app (1Password, Bitwarden, Keychain Access,
  Passwords, LastPass, Dashlane, Enpass, KeePassXC, Keeper, NordPass, Proton Pass). Data stays on
  this Mac in `~/Library/Application Support/Boro/` (folder 0700, files 0600). History can be
  paused in Settings. It checks the pasteboard's change counter every 0.5 s; that is one integer
  comparison, so the cost is negligible.

**Shelf tab** (a holding tray):
- Drag files, images, text or links near the boro: it opens and shows a drop zone. Drop them there.
- Items stay on the Shelf (also after restarts) until you remove them. Drag them back out into any
  app or folder. Click to open; right-click for Quick Look, Show in Finder, or Remove. **Clear All** asks for a second click.
- Files are kept as references (macOS bookmarks), not copies. If you move or rename the original,
  the Shelf follows it; if you delete it, the tile shows "Missing". Removing a tile never touches
  the original file. Images or text dropped without a file behind them (for example from a
  browser) are stored privately in `~/Library/Application Support/Boro/shelf-images`.

**Peeks** (~2.5 s drop-downs from the pill):
- "Notes opened" (with the app icon) when you launch a normal app. Rate-limited: at most one every
  4 s, and the same app at most once a minute.
- Charging / on battery with the percentage, plus low-battery warnings at 20% and 10% (IOKit power-source notifications).
- Focus / Do Not Disturb on and off, on a best-effort basis (see "Known limitations").
- Timer finished, Claude Code done, Claude waiting for input.

**Claude Code** (optional; nothing is installed for you; see `INSTALL-HOOKS.md`):
- When Claude Code needs permission, Boro shows "Claude needs your OK" with the full command or
  tool input (scrollable, never cut off), the project folder name, and **Allow (⌃⌥Y)** / **Deny (⌃⌥N)**.
- Never auto-allows. If you don't answer within about a minute, or if Boro isn't running, Claude
  Code asks in the terminal as usual.
- A green "Done" peek shows the project name and how long the turn took.

**Tasks** (sparkle icon in the top row, or ⌃⌥T; needs Claude Code installed and signed in):
- Hand work to Boro: drag files, text, links or pictures to the boro and drop them on **Drop to hand to Boro** (the right part
  of the drop zone; the rest still adds to the Shelf), or open the Tasks page and type. The paperclip attaches the clipboard or a
  Shelf item; right-clicking a Shelf item has **Give to Boro…**; the command palette has "Hand a task to Boro" and "Hand the
  clipboard to Boro". With something attached and nothing typed, three suggestions fit what you attached.
- Each task has a card: a short plan in plain words with the step it is on, one line about what is happening now, and a clock.
  When it is over the card has the answer (Copy), the files it made (click to open, drag them anywhere), one line about what
  it touched ("Read 3 files · wrote 1 · asked you once"), Reply to carry on in the same conversation, and Try again if it
  stopped early. Older finished tasks fold to one line. Clear finished moves their folders to the Trash.
- Files a task makes are put on the Shelf (more than six go as one folder). A green "Done" peek has a Show button. While
  tasks work, a capsule beside the closed boro names the task (or counts them), and the character is in its working pose.
- A task works in its own folder, `~/Library/Application Support/Boro/Tasks/<id>/work`: `in` holds **copies** of what you
  handed over (up to 2 GB), `out` what it hands back. Your originals are only read, to make the copies.
- What it may do without asking: read and write inside that folder, keep its plan, search the web, and run commands. Commands
  run in Claude Code's sandbox: they can write only inside the task's folder, cannot read Documents, Desktop, Downloads,
  Pictures, Movies, Music, Mail, Messages, Safari, iCloud Drive or Boro's own data, and have no network.
- What it must ask you about, on the same card as Claude Code's requests ("A task needs your OK", no countdown): reading or
  changing a file outside its folder, and opening a web page. **Always for this task** allows that kind of step until the task
  ends, never for other tasks. Deny is passed on with the reason; the task then says what it left undone. While the boro is
  hidden or in Game Mode a task cannot ask, so such a step is refused.
- The engine is Claude Code run headless (`claude -p`), found in the usual install places or through your login shell. It is
  started with a small, clean environment, signs in the way Claude Code does on this Mac, and does not load your Claude Code
  settings, plugins, hooks or connectors. Every tool call of a task passes through `boro-hook --task <id>` (set in the settings
  of that one run), which asks Boro over its user-only socket and refuses the call if Boro does not answer. Boro never edits
  your Claude Code settings, and tasks need none of the hooks in `INSTALL-HOOKS.md`.
- What leaves your Mac: what a task reads and writes goes to Claude through your own Claude Code account, as it would in
  Claude Code. Boro itself sends nothing anywhere and has no account. `task.json` in each task's folder holds what the card shows.
- Three tasks work at once; more wait. Stop ends a task (its whole process group). Nothing of a task keeps running after Boro
  quits; a task that was running then says so and can be tried again.
- Not there yet: your Claude connectors (mail, calendar and so on), speaking a task instead of typing it, and repeating tasks.
- `Boro --tasks-selftest` checks, without starting an engine, the rules that keep a task inside its folder and the reading
  of the engine's output.

**Bots** (the Bots button in the top row; ⌃⌥B; menu bar icon › Bots; Settings › Bots; the row of bots on the Tasks page):
- One app (`BotsNotch.swift`): the top row has a Bots button that opens the window. The row holds five icons, so the button
  fits beside a hardware notch as well.
  The Tasks page shows your bots by face (their pictures come from the server, with the notch's key) and one click picks
  who does the work. Opening Boro again shows the Bots window once the notch is connected, and Settings before that.
- What the bots did or need reaches the notch through one long-lived stream (`GET /api/v1/alerts`, the same alerts the
  server sends to phones, already filtered by each chat's mute setting). A peek names the bot and offers Show. Nothing is
  shown while the Bots window is in front, or for a task whose own card says it. The stream is only open while the notch is
  connected. With the notch connected, the server on this Mac starts with Boro (Settings › Bots › Start with Boro), so
  routines run on time and the stream has something to listen to.
- The Bots window is dark or light with Boro's theme, which the pages follow, and its title bar takes the page's own
  background colour.
- The notch connects by itself when you sign in in the Bots window: for a few minutes after a password sign-in the server
  counts the sign-in as the confirmation it wants before making a key. Later, Connect opens the API keys page asking for
  the key at once, and the page asks for your password.
- Bots live on Boro's server: chats, memory, routines, connected apps. The Bots window shows the server's own pages in a
  web view (`BotsWindow.swift`), so there is one app. Pages of the server stay in the window, anything else opens in your
  browser, and a file a page offers is saved to Downloads. Cookies and site data are the window's own.
- A task handed to a bot (`BotTasks.swift`) goes through the server's public API (`BotsAPI.swift`): start, follow as
  server-sent events, answer, stop. The card shows the bot's latest line, its question with a field to answer, and its reply.
  The work is the server's: with a server elsewhere it goes on while Boro is quit and the card picks it up at the next start.
- The notch's key is made on the server's API keys page after you confirm your password, and handed to Boro by that page.
  Boro listens only to the top page of the server's own address. The key is in the Keychain, is tied to that address, and is
  forgotten when the address changes. Boro talks to `https` addresses, and to plain `http` only on this Mac.
- The server on this Mac (`BotsServer.swift`) is started from its source folder with Node.js 24.24 or newer, in its own
  process group, when Boro starts with your bots connected, when the Bots window opens, or when a bot is handed a task.
  It stops when Boro quits. Its output is in
  `~/Library/Caches/Boro/server.log`. A server Boro did not start is never stopped.
- Bots' computers (`BotsRuntime.swift`): where the server is set to run them on this Mac, each bot gets a small Linux
  machine of its own from Apple's open-source `container` runtime (an Apple chip and macOS 26 are needed; no Docker).
  The runtime sits unpacked in `~/Library/Application Support/Boro/Runtime`; nothing is installed system-wide. Boro starts
  it before the server and stops it when Boro quits, which stops every bot's computer. A runtime you installed yourself
  is used as it is and never stopped. Setting it up is still done by hand (the server's `docs/setup-status.md`).
- A Boro that crashed leaves its server running. The next Boro finds it again (its process id is kept in
  `~/Library/Caches/Boro/server.pid`) and treats it as its own, so it stops with Boro as usual.
- Not there yet: files to a bot from the notch, a bot's plan steps and approvals on the card (approve in the Bots window),
  a server packed inside the app, and Boro's own characters and name on the server's pages (their look is still the
  server's own).
- `Boro --bots-selftest` checks, without a server, which addresses Boro will talk to and the reading of what the server
  says about a task.

**Developer page** (Apps › Claude Usage, Activity, Terminal or Homebrew; Settings › Developer):
- **Claude**: Claude Code usage for the current 5-hour session and the week (rolling 7 days, or a
  reset day and hour you choose), time until reset, an on-pace projection, input / output / cache
  write / cache read tokens, prompts, API calls and an estimated API-equivalent cost (Anthropic
  list prices). Plan limits are not stored on the Mac, so pick your plan (Pro, Max 5x, Max 20x) and
  adjust the token or prompt budgets in Settings; every percentage is labelled an estimate.
  Peeks at 80% and 95% (once per window). An optional Home card shows the same.
  Boro reads only `~/.claude/projects/**/*.jsonl` (the `usage` numbers and timestamps of
  assistant messages, and which lines are typed prompts), incrementally: it remembers each
  file's offset and parses only new lines on a background queue. It keeps numbers only (no message
  text) in `~/Library/Caches/Boro/claude-usage-cache.json`. It never reads
  `~/.claude/.credentials*` or the keychain. Refresh: every 60 s while a usage view is open or a
  threshold is near, otherwise every 15 minutes and a few seconds after each Claude Code turn
  (Stop hook); nothing while the screen sleeps or when it is turned off. The first read of a
  large history takes a few seconds (about 3 GB in 9 s on an M1); later reads take milliseconds.
- **Terminal**: one-line command runner (`zsh -lc`) with an output view, history (up / down),
  Ctrl-C or Stop to interrupt (a second press kills it) and a folder picker. It only runs when you
  press Return or Run, never automatically, and refuses while the boro is hidden or closed.
  No interactive input (stdin is empty); output is kept in memory only.
- **Homebrew**: lists `brew outdated` (only if `/opt/homebrew/bin/brew` exists; listing never
  auto-updates). Read-only by default. With "Allow Homebrew upgrades" on, you can upgrade one
  package or all, each after an explicit confirmation, with live progress.

**Long-command boros** (needs the `PreToolUse` hook, see `INSTALL-HOOKS.md`): when a Claude
Code Bash call runs longer than N seconds (Settings › Developer, default 30), a small capsule
with the command and a clock sits inside the pill; when it finishes, a peek shows the duration
and exit status. For normal terminal commands you can add this optional zsh snippet to
`~/.zshrc` yourself (Boro does not install it). It sends the same events through `boro-hook`:

```zsh
# Boro: long-command boros for normal terminal commands (optional).
zmodload zsh/datetime 2>/dev/null
autoload -Uz add-zsh-hook
typeset -g BORO_HOOK=${BORO_HOOK:-/Applications/Boro.app/Contents/MacOS/boro-hook}
typeset -g _boro_id="" _boro_cmd=""
_boro_esc() {
  local s=${1//\\/\\\\}; s=${s//\"/\\\"}; s=${s//$'\n'/\\n}; s=${s//$'\t'/\\t}; s=${s//$'\r'/}
  print -r -- "$s"
}
_boro_send() { [[ -x $BORO_HOOK ]] && print -r -- "$1" | "$BORO_HOOK" >/dev/null 2>&1 &! }
_boro_preexec() {
  _boro_id="zsh-$$-$EPOCHREALTIME"
  _boro_cmd=$(_boro_esc "$1")
  _boro_send "{\"hook_event_name\":\"PreToolUse\",\"session_id\":\"zsh-$$\",\"cwd\":\"$(_boro_esc "$PWD")\",\"tool_name\":\"Bash\",\"tool_use_id\":\"$_boro_id\",\"tool_input\":{\"command\":\"$_boro_cmd\"}}"
}
_boro_precmd() {
  local code=$?
  [[ -z $_boro_id ]] && return
  local ev=PostToolUse extra=""
  if (( code != 0 )); then ev=PostToolUseFailure; extra=",\"error\":\"Exit code $code\""; fi
  _boro_send "{\"hook_event_name\":\"$ev\",\"session_id\":\"zsh-$$\",\"cwd\":\"$(_boro_esc "$PWD")\",\"tool_name\":\"Bash\",\"tool_use_id\":\"$_boro_id\",\"tool_input\":{\"command\":\"$_boro_cmd\"}$extra}"
  _boro_id=""
}
add-zsh-hook preexec _boro_preexec
add-zsh-hook precmd _boro_precmd
```

**Look** (Settings › Look; each has its own toggle):
- **Glow edge**: a soft colour glow around the boro edge (Rainbow, Accent or Music colours).
  It rotates slowly while the boro is open. On the closed pill it is a subtle, still glow; it
  can be set to rotate there too (uses more GPU). Event states override it: amber pulse while
  Claude needs your OK, green flash when Claude is done, red flash on Deny, accent pulse when the
  timer finishes. Drawn with Core Animation (a conic gradient under a pre-blurred mask), so
  Boro does no per-frame work. It pauses while the screen sleeps or the boro is hidden, and
  stays still with Reduce Motion.
- **Colours from the music**: 2–3 dominant colours from the album art (cached per track) tint the
  panel wash, the visualiser bars, the progress bar and the lyric line, and blend smoothly
  between tracks. The accent colour is used when nothing plays.
- **Accent colour**: Coral, Ocean (default), Mint, Violet, Gold, or Match Wallpaper (dominant
  colour of the current desktop picture file, re-checked on Space changes, on wake and every
  10 minutes). Used for the timer ring and play button, selected tab, Done button, chip hover,
  search focus ring and badges. Tuned for both Dark Matte and White Matte.
  Note: Match Wallpaper reads the wallpaper file, so if your wallpaper is in Downloads, Desktop
  or Documents, macOS will ask once for access to that folder.
- **Glass & motion polish**: 1 px glassy top-edge highlight, two-layer depth shadow, slight
  lift when you rest on the closed pill, cards that stagger in, and hover highlights.
- **Trackpad haptics** on Allow/Deny, timer done and Shelf drops. **Soft UI sounds** (off by
  default) use built-in system sounds only (Pop, Tink).

**Cinema mode (Ambilight)** (Settings › Look, on by default; needs the Chrome extension below):
while a video plays in Chrome, the glow around the pill takes the colours of the picture, like LED
strips behind a TV. The left of the glow follows the left of the video, the right follows the
right, the top follows the top band and the bottom follows the centre. Colours are smoothed
(~200 ms) and boosted. **Glow strength** (Subtle / Normal / Rich, default Rich) controls how wide
and deep it is. The visualiser bars follow the video's sound when the page allows it (otherwise
they pulse gently). A short Cinema intro (colour ribbons that fan out and collapse into the glow)
plays when it starts. With **Touch Bar glow** on, the Touch Bar shows the same colours full width;
tap it to get the normal Touch Bar back. **No screen capture is used.**

**Cinema in the pill** (Settings › Look › Cinema; each can be turned off; the pill never grows):
progress line along the bottom edge (and "Ends 11:42 PM" on hover and every 10 minutes), a title
card when a video starts, "Intermission · paused 2 min" with popcorn when paused (up to 15 min),
video controls on hover (back 10 s, play/pause, forward 10 s, picture-in-picture, full screen;
a click elsewhere on the pill still opens the panel), "lit from inside" scene colours, and a faint
full-width sound wave with a bass thump. Boro follows one Chrome video at a time and sends
controls only to that video. Some pages refuse picture-in-picture or full screen from an
extension; full screen then makes the Chrome window full screen instead.

The boro hides itself during Mission Control and App Exposé, so it doesn't cover the Spaces bar.

**Boro Chrome extension** (Cinema mode) (`chrome-extension/`, Manifest V3):
- Reads the playing video directly at 32×18 pixels, about 10 times a second (also inside iframes).
- If a page doesn't allow that (a cross-origin video without CORS), it takes a snapshot of only that
  tab with `chrome.tabs.captureVisibleTab`, about twice a second, crops it to the video, computes
  the colours and throws the image away immediately.
- DRM-protected players (Netflix, Prime Video, Disney+) show black to the extension; it reports
  "protected" and Boro uses the accent colour.
- Sound levels come from Web Audio, only for media the page lets scripts read, and only when it
  can't affect the page's own audio.
- Sent to Boro (via Chrome native messaging and `boro-chrome-host`): colour numbers, four band
  levels, play state, full-screen flag and the site's domain. No images, no URLs beyond the
  domain, no page content. Nothing is stored.

**Load the extension:** see "Cinema mode" in the [README](../README.md#cinema-mode-chrome-extension).

**Touch Bar** (Settings › Touch Bar): a **Control Strip button** (capsule icon) shows or hides the
boro, and starts Boro if it isn't running. It comes from a tiny helper, `BoroBar.app`
(inside Boro.app, registered as a login item so it survives restarts). macOS may show a
"Login item added" notification, and lists it under System Settings › General › Login Items.
These use private Touch Bar APIs (as MTMR/Pock do), checked present on macOS 15.6.1.

**Football mode** (Settings › Football): pick a league and a team. Live scores (polled every 6 h, every 30 s only during a match), a live score in the pill, a Home card, a matchday theme in the team colours, a spoiler-free mode, and eleven celebration animations that play inside the pill. Each has a Preview button, and `open boro://play-goal` replays the last goal. Data comes from a pluggable source (`Sources/Boro/FootballSource.swift`); the default is ESPN's public site feed, which is unofficial. Club badges belong to their clubs; they are downloaded at runtime and cached on your Mac only, and none are in this repo.

**Desktop dials** (can be turned off in Settings): two round dials on the desktop for volume and
display brightness, with tick-mark rings. Drag around the ring, drag up and down, or scroll to change them.

**Settings window** (gear icon): toggles for each feature, launch at login, weather units and
manual city, theme options, wallpaper pair, timer length, quick-launch apps, clipboard and shelf options.

## Permissions it asks for

Each is asked once. Boro's code signature uses a fixed designated requirement
(`identifier "app.boroformac.boro"`), so permissions you grant stay valid after rebuilding.

| Permission | When | Why |
|---|---|---|
| Location | First launch | Local weather. If you deny it, type a city in Settings. |
| Calendars (full access) | First launch | Next event on the Calendar card. |
| Automation → System Events | First click on the theme button | Switch macOS Light/Dark mode. |
| Automation → Spotify / Music | Only if the system-wide media method stops working | Fallback media controls. |
| Accessibility | Only if you turn on "Paste into the front app", or for the character on the desktop to see your text cursor | Simulating ⌘V. Asking the front app where its text cursor is (never the text), so the character steps aside. |
| Files in Desktop / Documents / Downloads | Possibly, if Shelf files live there and you open them later | Re-resolving Shelf bookmarks after a restart. Dropping a file is fine. |
| Local Network, incoming connections | Only when you start Phone transfer | Your phone connects to this Mac over Wi-Fi. |
| Login Items approval | If you turn on Launch at login | macOS may ask you to approve it in System Settings › General › Login Items. |

Boro uses no screen-capture API at all; Cinema mode gets its colours from the Chrome extension.
The camera is used by the Mirror, only while the Mirror page is open, and by a call with a bot in the Bots window,
only when you turn the camera on there.

| Camera | First time you open the Mirror, or turn the camera on in a call with a bot | Live mirror preview: nothing is recorded. In the Bots window, only the call you started uses it |

## Data sources and credits

- **Now Playing**: [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van
  den Berg and contributors, **BSD 3-Clause** licence. Vendored unmodified in
  `Vendor/mediaremote-adapter` (licence included and also copied into the app bundle). macOS 15.4+
  blocks third-party apps from the private MediaRemote framework; this adapter runs it inside
  `/usr/bin/perl`, which macOS entitles to it. Boro launches the adapter under a tiny `sh`
  supervisor so it always exits when Boro exits, even after a crash. Fallback: Spotify and
  Apple Music distributed notifications plus AppleScript controls.
- **Lyrics**: [LRCLIB](https://lrclib.net) public API (`/api/get` with artist, track, album, duration).
  Synced LRC lyrics, cached in `~/Library/Caches/Boro/lyrics` (misses are cached too).
  Nothing is shown if there are no synced lyrics.
- **Weather**: [Open-Meteo](https://open-meteo.com) forecast API and geocoding API (free, no key),
  refreshed every 30 minutes. City name via Apple's CLGeocoder.
- **Calendar**: EventKit. **Location**: CoreLocation. **Volume**: CoreAudio (listener-based, no polling).
- **Brightness**: the private `DisplayServices` framework (`DisplayServicesGetBrightness` /
  `SetBrightness`), loaded with `dlopen`. Checked on a MacBookPro17,1: it works. If it ever
  fails, the brightness dial and icon are hidden automatically.
- SF Symbols and SF Pro are Apple system resources.

## Performance

Measured on an M1 MacBook Pro (8 GB), release build:

- Boro at idle: about 23–33 MB RSS and 0.0% CPU (`ps -o rss,%cpu`; physical footprint about 17 MB).
- Now Playing adapter (perl): about 5–10 MB RSS and 0.0% CPU at idle.
- No tight polling. Everything is event-driven (NSWorkspace, IOKit, CoreAudio, EventKit,
  distributed notifications, mouse-event monitors, a Unix socket). Timers: weather every 30 min,
  calendar at the next event boundary, clipboard change counter every 0.5 s, brightness every 3 s
  only while the desktop dials are shown, lyrics and progress only while the boro is open and music plays.
- The audio-bar visualiser is a Core Animation layer animation that runs in the system render
  server, so Boro itself does no per-frame work for it.

## Known limitations

- **Frosted glass**: with **Reduce transparency** turned on (System Settings ›
  Accessibility › Display). macOS then draws every translucent material as opaque, so Boro
  respects that and uses a matte gradient. Turn Reduce transparency off and the panel and dials
  become frosted glass automatically.
- **Focus / Do Not Disturb** has no public API. Boro watches
  `~/Library/DoNotDisturb/DB/Assertions.json`, which reliably shows Focus modes you turn on by
  hand. Scheduled or automatic Focus modes may not show up there. If the file can't be read,
  Settings says so, and the peek simply never appears.
- **Password-manager filtering** looks at which app is in front when something is copied.
  Browser-extension copies are only skipped if the extension marks them as concealed (1Password
  and Bitwarden normally do).
- **Shelf drag detection** watches the system drag pasteboard while you drag near the top centre
  of the screen. Dropping directly onto the open Shelf tab always works.
- **The character on the desktop** stands on the bottom of the screen's visible area (the top of the
  Dock). It does not climb onto windows, it is not shown in full-screen Spaces, and it stays in the
  notch in Low Power Mode and with Reduce Motion. Its eyes follow the pointer in three steps (left,
  ahead, right), not smoothly. Thrown, its thread is always fixed on the top edge of the screen, and
  it stays on the screen it was thrown on. Thrown down at the ground it only falls and bounces, as it
  does for every throw when "When thrown" is set to "Flies and bounces".
- **The character keeps clear of where you type** only as far as it can tell where that is, and it
  notices within about a second. With Accessibility allowed, it asks the front app where its text
  cursor is (never the text): Mac apps such as Notes, Messages, Mail, Terminal and Xcode say. Chrome
  and its relatives, and apps built on them (VS Code, Slack, Discord), are never asked: one question
  switches on their accessibility support, which costs them memory and speed. There, in an app that
  does not say, and without Accessibility, it goes by the pointer: it steps aside when the pointer
  rests beside it while you type. It costs nothing while you do not type: no timer and no key
  listener; once a second Boro reads how long ago the last key was pressed, and only asks an app
  after a fresh one. With a text field as wide as the screen and no cursor to go by, it stays.
- **The character's call and meeting looks** go by the app that has the microphone on; nothing
  is listened to and no permission is needed. FaceTime, your iPhone's calls and chat apps such as
  WhatsApp, Telegram and Signal count as a call. Zoom, Teams, Webex, Slack, Discord and every
  browser count as a meeting, which is how Google Meet and Cal.com are seen. Boro cannot see
  which page a browser is on, so anything in a browser that uses the microphone looks like a
  meeting. Dictation, recorders and voice assistants count as neither. If an app lets go of the
  microphone when you mute, the look ends after a few seconds, unless the camera is still on.
  Claude Code comes first: while it works or needs your OK, the character shows that instead.
- Boro shows on one display at a time: the main one, or the one your pointer is on (Settings › Boro and Notch).

## Project layout

```
Package.swift                 SwiftPM: Boro, boro-hook, boro-chrome-host, BoroBar
Sources/Boro/               app (SwiftUI + AppKit)
Sources/BoroHook/main.swift Claude Code hook helper (Unix-socket client)
Sources/BoroHook/TaskGateHook.swift  the same helper as the gate of a task Boro started (boro-hook --task)
Sources/Boro/Apps.swift     the Apps page: the list of tiles, the grid, search and recents, self-test
Sources/Boro/Task*.swift    hand-off tasks: model and store, engine, gate, views, self-test
Sources/Boro/Bot*.swift     bots: the Bots window, the server and the bots' computers on this Mac, the notch's key and API, tasks to a bot, the row of bots and alerts in the notch, settings, self-test
Sources/Boro/CallWatch.swift  which app has the microphone on: the character's call and meeting looks
Sources/Boro/DeskCharacter.swift  the character out on the desktop: its window, how it gets along, the pointer, its menu
Sources/Boro/DeskTyping.swift     where you type (the front app's text cursor), so the character on the desktop steps aside
Scripts/character-art/        draws the built-in characters' stills (make.py; the figures' shapes and poses are beside it)
Server/                       Boro's server for the bots (TypeScript). A repository of its own (boro-server), here as a git submodule
Vendor/mediaremote-adapter/   BSD-3 now-playing adapter (unmodified)
Resources/                    Info.plist, app icon, characters, translations (*.lproj)
Scripts/                      icon generator, debug command sender
build.sh                      builds and signs build/Boro.app (universal)
dev.sh                        development mode: quick debug build, run in place of the installed app
Scripts/install.sh             curl installer for GitHub Releases
Scripts/package-release.sh     builds dist/Boro.zip and its checksum
packaging/homebrew/            Homebrew cask draft
INSTALL-HOOKS.md              Claude Code hook snippet (not installed)
```

## Testing switches (development only)

- `--no-permissions` (or `BORO_NO_PERMISSIONS=1`): never asks for Calendar, Location, Automation
  or Accessibility; shows demo weather and calendar instead.
- `--debug`: enables a local test channel (`Scripts/boro-debug.swift`) used to drive states and
  render Boro's own views to PNG (in-process, no screen capture). It is off unless you pass the flag.
- `BORO_TEST_LANG=de` (isolated test instances only): starts in that language. It needs the app bundle, which holds the translations.
- `BORO_BOTS_URL=<address>`: the bots' server for this launch, for a test against a stand-in. `BORO_TEST_BOTS_KEY=<key>`
  (isolated test instances only) is the notch's key, since a test instance never reads the Keychain. `BORO_SERVER_DIR=<folder>`
  names the server's source folder, in place of `Server` inside this one.
- `Scripts/shelf-add.swift`: puts files on the Shelf as bookmarks. Run it only while Boro is quit.

## System and media

- **Live Activities**: small capsules beside the pill (never changing its shape) for the focus timer and a live match when the pill is busy, Claude runs, Clean keyboard, and anything else. Other code uses `ActivityCenter.start/update/end`. Scripts: `Scripts/boro-activity.sh "npm test" npm test` shows a long command (socket event `BoroActivity` through `boro-hook`).
- **Camera and microphone guard**: green (camera) / orange (microphone) dot on the pill and a peek. Camera state comes from `BoroContext`. Microphone clients come from CoreAudio process objects, so the app name is exact; camera names are a best guess (frontmost app) because macOS has no public per-app camera list.
- **Sound** (speaker icon): output and input pickers, volume, AirPods/Bluetooth connect peek with battery (from `system_profiler`), optional volume/brightness peeks (the macOS HUD may still appear), optional Caps Lock peek (Input Monitoring). No per-app volume.
- **System** (five tiles in Apps): Screenshots (watches the screencapture location, thumbnails, drag out, Quick Look, on-device OCR search, new-screenshot peek; files are never touched), Monitor (CPU, memory, disk, network, battery health/cycles/temperature, sampled every 2 s only while visible), Tools (display off, lock via Ctrl+Cmd+Q or screen saver, Clean keyboard 60 s with hold-Esc exit), Rings (opt-in counts only), Stocks (opt-in, Yahoo Finance).
- **Clipboard extras**: 1 to 9 quick paste, colour swatches, plain text, links without tracking (utm_*, fbclid, gclid...), AirDrop from Shelf, screenshots and clips.
- **Window snap zones** (opt-in, needs Accessibility) and an optional **desktop pet** (off by default).

## Tools, displays, looks and languages

Everything here that changes the boro, runs in the background or uses the network is off until you turn it on.
Each tool is a tile in Apps, and the bar on the tool's page switches between them; hide or reorder them in Settings › Tools.

**Tools**
- **Weather**: now, the next hours, the coming days, humidity, wind and UV, from the same Open-Meteo data as the Home card. °C / °F switch.
- **World Clock**: your time next to the cities you pick, with the time difference. Works offline.
- **Screen Time**: how long each app was in front today and on the last days, by hour, with an optional daily nudge.
  It keeps app names, bundle ids and minutes for 8 days in one owner-only file. No window titles, no web addresses, no permission needed.
- **Converter**: pictures to JPG, PNG, HEIC, PDF or ICO, optionally under a file size you choose, or several into one PDF. Originals are never changed or overwritten.
- **Phone**: scan a code and send files or text either way in the phone's browser. No app and no cloud. See "Phone transfer" below.
- **Message**: your own line on the closed boro ("Back at 3"), with a colour and optional movement.
- **Analytics**: visitors, page views, top pages and sources from Plausible (hosted or your own server) or DataFast, with an optional live count beside the boro.
- **Revenue**: income, refunds, fees and net from Stripe or Gumroad, and the Stripe balance. Boro only reads.
- API keys for these two are kept in the macOS Keychain on this Mac. Boro asks the service directly, only while the tool is open or the live count is on.

**Existing tools**
- **Calculator**: volume (litres, gallons, cups...) and speed (km/h, mph, knots...).
- **Search**: saved links above the search engines, and a Stack Overflow engine.
- **Calendar**: a New event form, public holidays for 13 countries worked out on this Mac, and read-only calendars by link (.ics or webcal, at most one check an hour while the tool is used). Settings › Calendar also has a countdown beside the boro for the last 10 minutes before an event. Holidays that follow a lunar calendar or a yearly announcement are left out.
- **Reminders**: due dates.
- **Notes**: show a note as a checklist. The note itself stays plain text.
- **Timer**: a water reminder. Pomodoro sessions with a long break at the end are in Settings › Tools.
- **Shelf**: more than one shelf, with names, and Copy All.
- **Developer page › Activity**: streak, active hours, tokens per day and tokens per model over the last 90 days, for Claude Code and Codex. It reads the session logs both tools keep on this Mac and stores numbers, dates and model names only.

**Home cards**: This Mac, Copied, Note and Screen Time can be added in edit mode. They stay hidden until you add them, also after an update.

**Look** (Settings › Boro and Notch)
- Colours: Graphite, Midnight, Forest, Plum and Espresso with Dark Matte; Sand and Mist with White Matte. Classic is the original.
- Closed boro opacity, 40 to 100%. It is solid again while you hover or a peek is showing.
- **Line** shape: a thin line until music, a timer, a match or a message needs the space.
- **Show the boro on**: the main display, or the display your pointer is on.

**Game Mode and Game Stats** (Settings › General): Game Mode hides the boro while a game is full screen and brings it back afterwards. The Game Stats bar shows CPU, GPU, memory, network and time in a corner, and clicks go through it. Games are recognised by their category or by Steam, and you can add others. The bar has no frame rate: macOS offers no way to read another app's without injecting code into it.

**Greeting** (Settings › General): good morning, afternoon or evening with your next event, once for each part of the day.

**Welcome tour**: opens once on a new install. Replay it from Settings › About. Its last page opens Settings › Extras.

**First install and Extras** (Settings › Extras, second in the sidebar):
- A Mac where Boro has never saved any settings starts with the essentials: Home (Now Playing, Weather, Calendar, a plain
  focus timer), Clipboard, Shelf, Tasks and the character. Apps then has Brightness, Keep Awake, Dark / Light, Edit Home and
  Mac Apps, with everything else under More apps, one click away.
- Extras lists everything else with one switch and one line each. In the open boro (tiles in Apps): Tools, Today, System,
  Developer, Mirror, Teleprompter. On and around the boro: Football, Celebrations, Cinema, Desktop dials, Game Mode, Screen Time, Greeting, Stocks.
  Switching one off puts it away and keeps its settings. **Essentials Only** switches them all off (it asks for a second click).
- The Settings sidebar leaves out the pages of things that are switched off (Football and Celebrations, Cinema, Teleprompter);
  switching the thing on in Extras brings its page back, and the row gets an "Its settings" link.
- On a new install these are off that used to start on: the tools, Today, System, the Developer page, the Mirror and the
  Teleprompter, Football mode, Celebrations, the focus timer as a match, Cinema mode, the desktop dials and the
  screenshot shelf (it comes back with System).
- No switch changes for anyone who already has settings: the app's own defaults are what they were, so an update keeps every
  page and switch as it is, and a newer switch that the saved settings do not know yet comes on, as before. What an update
  does change is where things are reached: the tabs and top-row icons of those pages are tiles in Apps now.
- `Boro --settings-selftest` checks both sides: what a new install gets, and that older saved settings still load with
  everything on.

**Language** (Settings › General): English, German, Spanish, French, Hindi and Portuguese (Brazil). Boro stays in English until you choose another one here or in System Settings › General › Language & Region, and changes after a restart. Buttons, titles and labels are translated; longer explanations, the command palette and texts with numbers in them are still English. The translations have not been checked by native speakers yet, so corrections are welcome: they are in `Resources/<language>.lproj/Localizable.strings`.

### Phone transfer

- Runs only while it is switched on, and switches itself off after 15 minutes without use.
- The link holds a random key, and a 6-digit PIN shown on the Mac unlocks it. Five wrong PINs switch it off. Every start makes a new link and a new PIN.
- The phone sees only the files you add. Uploads go to Downloads, never replace a file and are marked as coming from another device.
- It uses plain HTTP on your own network, so the transfer is not encrypted. Use it on a network you trust.
- macOS may ask for Local Network access or whether to accept incoming connections.

### Measuring idle CPU

Run Boro, close the panel, leave the machine quiet, then `Scripts/measure_idle_cpu.sh [pid] [seconds]`. It runs `top -l N -s 2 -pid PID`, drops the first sample and prints mean/max CPU and RSS. Budget: 0.0 to 0.3% idle.
