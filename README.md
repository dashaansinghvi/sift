# Sift

Choose photos by moment, not one by one.

Sift is a free, open-source Mac app for picking photos and videos before you edit. One screen, mostly one hand.

Photos taken within 2 seconds of each other are one **moment**. Most moments hold nothing you want, or only one shot worth keeping, so Sift makes "none of these" and "only this one" single keys. No AI, no account, nothing leaves your Mac.

[Download Sift for Mac](https://github.com/dashaansinghvi/sift/releases/latest/download/Sift.zip) · [Read the tutorial](docs/tutorial.md) · [Project page](https://dashaansinghvi.github.io/sift/) · [Report a bug or send feedback](https://github.com/dashaansinghvi/sift/issues/new/choose)

[![Sift showing a burst as one moment. Click to watch the 28 second film.](docs/moment.jpg)](https://dashaansinghvi.github.io/sift/#film)

[Watch the 28 second film](https://dashaansinghvi.github.io/sift/#film) · [Watch the 79 second tutorial](https://dashaansinghvi.github.io/sift/tutorial.html)

Photos: [Daniel Ramirez](https://commons.wikimedia.org/wiki/File:South_Swell_Surf_%286-4-13-6-5-13%29_-_Bowls_%289178903979%29.jpg), [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/), via Wikimedia Commons, scaled and cropped.

## Install and first open

Download the zip from [Releases](https://github.com/dashaansinghvi/sift/releases/latest), unzip it, and drag `Sift.app` into `/Applications`.

Sift is ad-hoc signed and not notarized by Apple, so macOS blocks it the first time. The right-click trick from older macOS versions no longer works on macOS 15 and later. Use Apple's steps for your version ([Apple Support](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac) and [Safely open apps on your Mac](https://support.apple.com/en-us/102445)):

### macOS 15 Sequoia and later

1. Double-click `Sift.app` once so macOS shows the warning, then close the warning.
2. Open **Apple menu > System Settings**, click **Privacy & Security** in the sidebar, and scroll down to **Security**.
3. Click **Open Anyway** next to the note about Sift (the button stays there for about an hour after you try to open the app).
4. Click **Open** (or **Open Anyway**) when the warning appears again, enter your Mac login password if asked, and click **OK**.

After that, double-clicking opens Sift as usual.

### macOS 14 Sonoma

1. Find `Sift.app` in **Finder** (not Launchpad).
2. Control-click (or right-click) `Sift.app` and pick **Open** from the shortcut menu.
3. Click **Open** in the dialog. You can also use **Open Anyway** in **System Settings > Privacy & Security > Security** within about an hour of trying to open the app.

After that, double-clicking opens Sift as usual.

### Terminal alternative (macOS 14 and 15+)

If `Sift.app` is in `/Applications`:

```sh
xattr -dr com.apple.quarantine /Applications/Sift.app
```

## Keys

Folders open in **Moment** view so you see a burst side by side (up to four frames at once).

| Key | In Moment view | In One view |
| --- | --- | --- |
| ↓ | None of these. Next moment. (If you already kept a shot in this moment, drops only the rest.) | Reject. Next photo. |
| Return | Only this one. Drop the rest, next moment. | Only this one. Drop the rest of the moment, next moment. |
| ↑ | Keep this one and stay in the moment. | Pick. Next photo. |
| ← → | Move between frames (`Shift + ← / →` jumps by moment). | Move between frames (`Shift + ← / →` jumps by moment). |
| ⌘Z | Undo (`⇧⌘Z` redoes). | Undo (`⇧⌘Z` redoes). |

See [docs/tutorial.md](docs/tutorial.md) for the full walkthrough, or press `?` inside Sift to open the keys sheet.

![All view](docs/all.png)
![Keys](docs/keys.png)

## What it does

- Three views: **Moment** side by side (`C`), **One** (`E`), and **All** (`G`).
- `Space` or `Z` switches between fit and 100% pixels on photos. Moment view shares the pan position across the visible tiles.
- `1` to `5` sets stars (`0` clears) and `Shift + 1` to `5` rates and advances. The **Photos** menu can turn on auto-advance for plain ratings. `Option + 1` to `9` picks an album.
- Checks (`O` grids, `⇧O` turns the golden spiral, `R` crop previews, `W` exposure marks, `S` focus marks) and the Info panel (`I`) with histogram and EXIF.
- The **Show** menu filters by mark, stars, photo or video, and album. `Control-0` clears all filters.
- Picks are copied (default) or moved to a folder next to the source. On a camera card (`DCIM`), only Copy is available and nothing on the card is moved or deleted.
- RAW + JPEG pairs, sidecars (`xmp`, `aae`, `thm`), and iPhone Live Photos (`heic` + `mov`) travel together. Videos (`mp4`, `mov`, `m4v`) play inline in One view (`J`, `K`, `L`, `Space`, `,`, `.`, `M`).
- Everything stays on your Mac. No account, no cloud, no analytics. Clicking the optional **Map** button in Info for a GPS-tagged photo opens Apple Maps in your browser.

## Limits

- Prebuilt zip is Apple Silicon (`arm64`) only.
- Needs macOS 14 Sonoma or later. Release 1.0 only opened on macOS 27; use 1.0.1 or later. So far 1.0.1 is tested only on macOS 27, so please report it if it does not open on your Mac.
- Not notarized by Apple, so macOS requires the one-time first-open steps above.
- Sift does not open by itself when you plug in a camera card. Open Sift and any mounted card with a `DCIM` folder shows up at the top of the Welcome list.
- No AI picking. On one real shoot of 832 photos (274 moments), AI scoring found the chosen frame in 17 of 41 moments, where chance was 15, so it was left out.
- Unsupported video types (`avi`, `mts`, `m2ts`, `mkv`, `crm`, `braw`, `wmv`, `webm`) are skipped; Sift counts them and tells you how many were left out.

## Build and run

Needs macOS 14 Sonoma or later and Apple's command line tools (`xcode-select --install`). No Xcode project, no dependencies.

```sh
git clone https://github.com/dashaansinghvi/sift.git
cd sift
./build.sh            # builds build/Sift.app (signed ad hoc)
./build.sh install    # builds and copies it to /Applications
open -a /Applications/Sift.app /path/to/folder
```

Opening a folder this way loads its saved session without replaying file operations.

Ad-hoc builds get a fresh signature each time, so macOS asks for folder access again after a rebuild. (`./setup-signing.sh` only migrates an existing local signing certificate whose SHA-1 matches `build.sh`; it does not create a new certificate.)

## Tests

```sh
./build.sh test
build/SiftTest.app/Contents/MacOS/Sift --selftest <empty folder> <folder of 24 JPGs with bursts> [mounted test card folder]
```

The self-test checks culling, keys, undo/redo, and file safety on copies. `Sources/Engine.swift` is the only code that touches your photo files. Choices stay in `~/Library/Application Support/Sift`.

## Feedback

Tried Sift on a real shoot or hit a bug? Open a [bug report or feedback issue](https://github.com/dashaansinghvi/sift/issues/new/choose).

## License

MIT. See [LICENSE](LICENSE).
