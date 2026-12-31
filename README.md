# Boro for Mac

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/boro-logo-dark.svg">
  <img src="docs/images/boro-logo-light.svg" alt="boro" width="200">
</picture>

Boro sits at the top of your Mac's screen as a small black pill, called the boro. You look up and everything is there.

Hover over it and it opens into a panel with your music, weather, calendar, a focus timer, a clipboard history and a Shelf for files. Small peeks drop down for charging, timers and Claude Code. It is free and open source.

<!-- Demo GIF or video goes here, for example: ![Boro demo](docs/demo.gif) -->
*Demo GIF coming soon.*

## New in 1.1

**A character in your notch.** Wisp is there from the start. Pick Dot, Bloom, Tot, Pip the pup or Kit the kitten instead, or switch the character off, in Settings › Character. It naps when you are away, moves to your music, slips away when a video goes full screen and waits beside Claude Code when it needs your OK. On a phone call it holds a phone to its ear, and in a meeting (Zoom, Google Meet, Teams, Cal.com and the like) it puts a headset on. You can also add your own character packs.

**Out on the desktop.** The character can leave the notch: it comes down on a thread, stands on the Dock and wanders. Each one gets along in its own way: Wisp floats, Dot toddles, Bloom turns cartwheels, Tot walks, Pip and Kit trot. Its eyes follow the pointer. Pat it, pick it up, throw it: it throws an arm up for a thread and swings on it where you threw it, as hard as you threw it, kicks off a side of the screen on a new thread, and lets itself down by its hand. Wisp, Dot, Bloom and Tot hold the thread with one long arm; Pip and Kit hang by the scruff, legs going as if they ran. If you would sooner have it fly and bounce off the edges like a ball, choose that under "When thrown" in Settings › Character. Catch it in the air to throw it again. The screen's edges are walls, all four. Type in a text field down by the Dock and it steps out of the way, and keeps to its side until you stop. Double-click it to open the notch; right-click it for its menu. Drag it out of the notch to let it out, and drop it on the notch to put it back. It goes back in by itself for a full-screen video and for a meeting. The switch is "Out on the desktop" in Settings › Character.

<img src="docs/images/1.1/characters.png" alt="The six characters: Wisp, Dot, Bloom, Tot, Pip and Kit" width="560">

**Shadow Clones.** While Claude Code runs helper agents, a small clone appears for each one with its name and status. It waves when that helper needs your OK and vanishes in a puff when it finishes. The clones also show in the closed boro and on the Touch Bar.

<img src="docs/images/1.1/shadow-clones.png" alt="Shadow Clones beside Wisp, Dot and Bloom: working, needs you and done" width="720">

<img src="docs/images/1.1/shadow-clones-pill.png" alt="Shadow Clones as small faces in the closed boro, with the count" width="300">

**Touch Bar.** On Macs with a Touch Bar, the character, Claude's status, the clones and Approve and Deny buttons show there too.

<img src="docs/images/1.1/touch-bar.png" alt="The character on the Touch Bar of a 13-inch MacBook Pro" width="720">

**A quieter clipboard.** Dictation, password managers and apps you choose are left out of Clipboard history. New switches ignore copies from terminals (Terminal, Ghostty, iTerm, Warp and others) and file copies from Finder.

<img src="docs/images/1.1/clipboard-switches.png" alt="Settings, Clipboard, with the switches for terminals and Finder file copies" width="560">

**Never lose the boro.** When the boro is hidden, Settings says so at the top of every page, with a button to bring it back.

<img src="docs/images/1.1/hidden-boro-banner.png" alt="Settings showing the banner: The boro is hidden, with a Show the boro button" width="560">

The Shelf also tidies itself (a file you drag out leaves it, with Undo), and Boro uses less CPU while idle. Full notes are in [packaging/release-notes/1.1.0.md](packaging/release-notes/1.1.0.md).

## What it does

- **Tasks**: drop files or text on the boro, say what you want done, and Boro does it in the background. A card shows the plan and the step it is on, it asks before it touches anything outside the task's own folder, and the result comes back on your Shelf. The work is done by Claude Code, signed in as you already are. See [Tasks](#tasks).
- **Now Playing** with artwork, controls, synced lyrics and a visualiser in the pill.
- **Cinema mode**: while a video plays in Chrome, the glow around the boro takes the colours of the picture, like LED strips behind a TV. It can also light the Touch Bar.
- **Teleprompter** that sits under the camera and can follow your voice. Recognition runs on your Mac.
- **Football mode**: pick a team and get live scores in the pill, a Home card and a goal celebration.
- **Claude Code**: approve or deny Claude Code permission requests from the boro, and see when a task is done.
- **Tools**: notes, reminders, timers, a calculator, weather, a world clock, a file converter, phone transfer, screen time, and website and sales numbers. Hide the ones you do not use.
- **Your look**: eight boro colours, three shapes, closed-boro opacity, and six languages.
- Clipboard history, Shelves for files, a command palette, Keep Mac awake, a webcam mirror, system stats, Game Mode and more.
- **Apps**: one grid for all of it. The open boro's top row is Settings, Apps, Volume, Tasks and Bots, with Home, Clipboard and Shelf beside it. Everything else is a tile in Apps, with a search box and the ones you opened last on top.

**A new install starts with the essentials**: music, weather, calendar, a timer, the clipboard, the Shelf, Tasks and the character. Everything else (Tools, Today, System, the Developer page, Mirror, Teleprompter, Football, Celebrations, Cinema, the desktop dials and more) waits in **Settings › Extras**, one switch each. The ones that are pages are also under **More apps** on the Apps page: one click adds a tile and opens it. If you already use Boro, an update switches nothing off: you keep what you have.

Everything is listed in the [feature guide](docs/FEATURES.md).

## Install

Boro needs macOS 14 (Sonoma) or later.

Boro has no download page yet, so build it from source (see below): `./build.sh install` builds it, copies it to /Applications, sets up the Chrome connection for Cinema mode and opens it.

`Scripts/install.sh` and the Homebrew cask in `packaging/homebrew/` install a packed release instead. They are ready for the day Boro has a place to download from:

```sh
BORO_REPO=<owner>/<repo> Scripts/install.sh      # latest release of that GitHub repository
Scripts/install.sh --local dist/Boro.zip          # a zip you packed with Scripts/package-release.sh
Scripts/install.sh --uninstall                    # your settings stay unless you delete them
```

The script checks the SHA-256 checksum, copies Boro to /Applications, sets up the Chrome connection for Cinema mode and opens Boro. Read it first if you like: it is short.

### Why there is no notarisation

Boro is built without a paid Apple Developer account. So it is signed ad hoc and not notarised by Apple. The install script and the Homebrew cask remove the download quarantine flag from Boro.app only, so macOS opens it. If you download the zip by hand, right-click Boro.app and choose Open the first time, or run:

```sh
xattr -dr com.apple.quarantine /Applications/Boro.app
```

## Build from source

You need the Xcode Command Line Tools with Swift 6 (`xcode-select --install`). Full Xcode is not needed.

Get the source, with the bots' server in it:

```sh
git clone --recurse-submodules https://github.com/tanzil7890/boro.git
```

The server is a repository of its own, [`boro-server`](https://github.com/tanzil7890/boro-server), and sits in the `Server` folder as a git submodule. If you cloned without `--recurse-submodules` the `Server` folder is empty: run `git submodule update --init` in the project folder. Boro itself builds and runs without it; only the bots need the server.

Both repositories are public. To have every push checked for secret-shaped strings (a key, a password, a token), turn on the hook once in each clone: `git config core.hooksPath .githooks` in the project folder and again in `Server`. It needs [gitleaks](https://github.com/gitleaks/gitleaks#installing) and stops the push on a finding.

In the project folder:

```sh
./build.sh            # builds build/Boro.app for Apple silicon and Intel
./build.sh install    # also replaces /Applications/Boro.app and opens it
./dev.sh              # while you work on Boro: a quick build, run in place of the installed app
./dev.sh stop         # back to the installed Boro
./dev.sh quit         # quit Boro altogether (both copies), open nothing
```

`./dev.sh` is for development. It builds only what changed (a debug build for this Mac's chip, usually a few seconds), puts it in `build/dev/Boro.app` and runs that copy with your own settings and permissions. It never changes /Applications and never takes over the login item or the Touch Bar helper, so run it after every change and use `./build.sh install` once the work is done.

`ARCH=arm64 ./build.sh` builds for Apple silicon only, which is faster. `Scripts/package-release.sh 1.1.0` makes the release zip and checksum in `dist/`. Once an update feed is set up (see Updates), it also signs the zip and adds it to `dist/appcast.xml`.

### Updates

In-app updates are switched off in this build: Settings › Updates says so, and Boro never contacts an update server. The updater ([Sparkle](https://sparkle-project.org)) is still built in. To turn it on, create your own EdDSA key (see `Scripts/make-appcast.sh`), then add `SUFeedURL` (the https address of your `appcast.xml`) and `SUPublicEDKey` to `Resources/Info.plist`. Boro then checks once a day, Settings and the menu bar icon get **Check for Updates…**, and it refuses a download whose signature does not match the key built into the app.

## Cinema mode (Chrome extension)

Cinema mode needs a small Chrome extension. It sends only colour numbers, sound levels and play state to Boro on your Mac. It sends no images, no page content and nothing to the internet.

1. Install Boro. The install script, the Homebrew cask and `./build.sh install` all copy the extension to `~/Library/Application Support/Boro/Chrome Extension` and connect it to Boro.
   If you copied Boro.app by hand, run `/Applications/Boro.app/Contents/Resources/install-chrome-host.sh` once.
2. Open `chrome://extensions` and turn on **Developer mode** (top right).
3. Click **Load unpacked**. Press Cmd+Shift+G, paste the folder path above and choose **Select**.
4. Play a video. If the extension popup says Boro is not reachable, restart Chrome once.

Chrome gives the extension an ID based on that folder, and the setup script allows exactly that ID. If you load the extension from another folder, run the setup script again with `--extension-id <the id Chrome shows>`.

Chromium, Brave, Edge and Vivaldi work the same way if they are installed.

## Tasks

Hand work to Boro and get it back done.

1. **Hand it over.** Drag files, text or a link to the boro and drop them on **Drop to hand to Boro**, or press ⌃⌥T (or the sparkle icon in the open boro) and type. You can also attach the clipboard or something from the Shelf, or right-click a Shelf item and choose **Give to Boro…**.
2. **Say what you want.** Type it, or click one of the suggestions that appear for what you attached.
3. **Watch, or don't.** A card shows a short plan and the step the task is on. While it works, a small capsule sits beside the closed boro.
4. **Get it back.** The files it made land on your Shelf, and its answer is on the card. Reply on the card to ask for a change.

What you need: [Claude Code](https://code.claude.com) installed and signed in on this Mac (run `claude` once in Terminal). Boro has no account of its own and stores no key. Tasks use your Claude plan, and what a task reads is sent to Claude the same way Claude Code sends it.

What a task can touch:

- It works on **copies** in a folder of its own (`~/Library/Application Support/Boro/Tasks`). Your originals are never changed.
- Its commands run in Claude Code's sandbox: they can write only inside that folder, cannot read Documents, Desktop, Downloads and the like, and have no network.
- To read or change a file anywhere else, or to open a web page, it has to ask you. The card says what it wants in plain words, with **Allow**, **Always for this task** and **Deny**. Not answering is never a yes.
- Your own Claude Code settings, plugins and connectors are not used by tasks, and Boro does not change them. Tasks need none of the hooks below.
- Stop ends a task at once. Nothing of a task keeps running after Boro quits. Removing a task moves its folder to the Trash.

Up to three tasks work at the same time; more wait their turn. Details are in the [feature guide](docs/FEATURES.md).

## Bots

A bot is an assistant that keeps going: it has its own chat with you, a memory, routines that run on a schedule, and the apps you connect to it. Bots live on Boro's server. The notch is the quick way to hand them something; the Bots window is where you work with them.

The notch and the window are one app:

- **The Bots window** is Boro's big window. Open it with the speech-bubbles button in the open boro's top row, with ⌃⌥B from anywhere, from the menu bar icon, or by opening Boro again once your bots are connected. Chat with a bot, make one, connect a model and set things up. It is dark or light with Boro's theme. While it is open Boro has a Dock icon, like Settings. The server's pages stay in the window; links to anywhere else open in your browser.
- **Your bots are in the notch.** The Tasks page (⌃⌥T) shows them by face in a row above the composer. Click one and what you type goes to that bot; click **This Mac** and Claude Code does it, as above. A bot's card shows what the bot is saying, puts its question to you with a field to answer, and ends with its reply. Stop does what Stop in the bot's chat does. Text and links go along; files cannot be handed to a bot from the notch yet, so give those in the Bots window.
- **The notch tells you what your bots did.** When a bot finishes, fails or needs you, a peek says so with a **Show** button that opens its chat, wherever the work was started: in the window, by a routine, from your phone. The Bots button carries an orange dot while a bot is waiting on you and a green one for something finished that you have not looked at. Chats you muted stay quiet.
- **Signing in connects the notch.** Sign in in the Bots window and the notch is connected by itself: the server makes a key for this Mac and hands it straight to Boro, which keeps it in the Keychain. The key is never shown and is sent only to the server it was made on. Signed in earlier? **Set up your bots** on the Tasks page (or Settings › Bots › **Connect…**) asks for your password once. **Disconnect** in Settings forgets the key on this Mac and stops Boro connecting again by itself; delete it on the API keys page to end it everywhere.

Bots can have a computer of their own: a small Linux machine each, run on this Mac by Apple's `container` runtime (Apple chip, macOS 26 or newer, no Docker). Boro starts the runtime with the server and stops it, and every bot's computer, when Boro quits. Setting it up is still done by hand.

Where the server runs: for now, from its source folder on this Mac, `Server` inside Boro's own folder (a repository of its own, `boro-server`, included here as a git submodule: see Build from source). Once your bots are connected Boro starts it when Boro starts, so routines run on time (Settings › Bots › **Start with Boro** turns that off); otherwise when you open the Bots window or hand a bot a task. Boro stops it when Boro quits; a server you started yourself is left alone. Settings › Bots has its folder, its address and its log. A server on another machine works too: enter its `https` address there. Plain `http` is accepted only for this Mac itself, so a password or a key never crosses a network unencrypted.

## Claude Code hooks

Boro can show Claude Code permission requests with Allow and Deny buttons, and a Done peek when a turn ends. Boro never edits your Claude Code settings. You add the hooks yourself.

1. Open [INSTALL-HOOKS.md](INSTALL-HOOKS.md) and copy the JSON.
2. Merge it into `~/.claude/settings.json`. If the file already has a `"hooks"` key, add these events to it.
3. The hooks call `/Applications/Boro.app/Contents/MacOS/boro-hook`. Change the path if Boro lives somewhere else.

Boro never allows anything on its own. If you do not answer within about a minute, or Boro is not running, Claude Code asks in the terminal as usual.

## Permissions it asks for

Boro asks only when a feature needs it, and each prompt says why.

| Permission | When | Why |
|---|---|---|
| Location | First launch | Local weather. You can type a city instead. |
| Calendars | First launch | Your next event on the Calendar card. |
| Reminders | When you open Reminders in Tools | Show and tick your reminders. |
| Automation (System Events, Spotify, Music) | First theme switch, or if media control falls back | Switch Light and Dark mode, and control music. |
| Camera | When you open the Mirror, or turn the camera on in a call with a bot | A live mirror: nothing is recorded. In the Bots window, only the call you started uses it. |
| Microphone and Speech Recognition | When you turn on Voice follow in the Teleprompter, or press the microphone in the Bots window | Follow your voice: that runs on your Mac only. What you say to a bot goes to your Boro server. |
| Accessibility | Only for optional features (paste into the front app, window snap zones, Knock, Clean keyboard, the character keeping clear of your text cursor) | Read modifier keys, move windows, or ask the front app where its text cursor is: never the text. |
| Input Monitoring | Only for optional Caps Lock peeks and activity rings | Count key presses. It never records which keys. |
| Local Network | When you start Phone transfer | Your phone connects to this Mac over Wi-Fi. |
| Login Items | If you turn on Launch at login or the Touch Bar button | Start Boro or its Touch Bar helper at login. |

Boro never uses screen capture. GitHub activity and the local git folder watch are off until you turn them on in Settings.

## Private APIs

Some features use macOS frameworks that Apple does not document. They work today but could break in a future macOS update.

- **Touch Bar**: the Control Strip button and the Touch Bar glow use the private DFRFoundation framework and private NSTouchBar methods.
- **Now Playing**: macOS 15.4 and later block apps from the private MediaRemote framework. Boro uses the vendored [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter), which runs it through `/usr/bin/perl`. If it stops working, Boro falls back to Spotify and Music.
- **Brightness**: the private DisplayServices framework. If it is missing, the brightness control hides itself.

Because of these, Boro cannot be on the Mac App Store.

## Football mode data

Scores come from ESPN's public site feed. It is unofficial and undocumented, it is not affiliated with ESPN, and it may change or stop working at any time. Use it for personal use. The data source is pluggable: see `Sources/Boro/FootballSource.swift` to add another provider.

Club names and badges belong to their clubs. Boro ships no club badges. They are downloaded when shown and cached on your Mac only.

## Tested hardware

- 13 inch MacBook Pro, M1, 2020 (MacBookPro17,1), with a Touch Bar and no notch, on macOS 15.6.1.

Not yet tested on real hardware:

- MacBooks with a notch. Boro sizes itself around the notch it reads from macOS, but this needs checking on a real notch Mac.
- Intel Macs. The app is built for Intel too, but nobody has run it on one yet.
- External displays. The boro sits on one display at a time: the main one, or the one your pointer is on.

Reports from other Macs are very welcome. Please open an issue.

## Licence

Boro is released under the [MIT licence](LICENSE). The vendored mediaremote-adapter keeps its BSD 3-Clause licence. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
