# Sift

A Mac app for choosing photos and videos before you edit. One screen, mostly one hand.

Photos taken within 2 seconds of each other are one **moment**. Most moments hold nothing you want, so Sift makes "none of these" and "only this one" single keys:

| Key | What it does |
| --- | --- |
| ↓ | None of these. Next moment. |
| Return | Only this one. Drop the rest, next moment. |
| ↑ | Keep this one and stay in the moment. |
| ← → | Move between frames. |
| ⌘Z | Undo, as far back as you like. |

![One view](docs/one.png)
![All view](docs/all.png)
![Keys](docs/keys.png)

## What it does

- Three views: **One** (E), **Moment** side by side (C) and **All** (G).
- Space switches between fit and 100% on photos. Moment view shares the pan position across up to four photos.
- Shift + 1–5 rates and advances. The Photos menu can also turn on auto-advance for plain ratings.
- The Show menu filters by picked, rejected, stars and type; Control-0 clears filters.
- Picks are copied or moved to a folder next to the source. On a camera card, only Copy is available.
- Raw + JPEG pairs move together. Videos play inline (J K L).
- Everything stays on your Mac. No account, no network.

## Requirements

- macOS 14 Sonoma or later.
- To build: Apple's command line tools (`xcode-select --install`). No Xcode project, no dependencies.

## Build and run

```sh
git clone https://github.com/dashaansinghvi/sift.git
cd sift
./build.sh            # builds build/Sift.app (signed ad hoc)
./build.sh install    # builds and copies it to /Applications
open -a /Applications/Sift.app /path/to/folder
```

Opening a folder this way loads its session without replaying file operations.

### Prebuilt app

The [Releases](https://github.com/dashaansinghvi/sift/releases) page has a zipped `Sift.app` (Apple Silicon, ad-hoc signed, not notarized). The first time, right-click the app and choose **Open**, or run `xattr -dr com.apple.quarantine /Applications/Sift.app`.

### Optional: a stable local signature

Ad-hoc builds get a new signature every build, so macOS asks for folder access again after each one. `./setup-signing.sh` creates a local signing identity in its own keychain once; `build.sh` then signs with it.

## Tests

```sh
./build.sh test
build/SiftTest.app/Contents/MacOS/Sift --selftest <empty folder> <folder of 24 JPGs with bursts> [mounted test card folder]
```

The self-test checks culling and file safety on copies. `Sources/Engine.swift` is the only code that touches your files. Choices are kept in `~/Library/Application Support/Sift`.

## Notes

AI scoring was tried and left out: on a real 800-photo shoot it found the chosen frame in 17 of 41 moments, where chance is 15.

## License

MIT. See [LICENSE](LICENSE).
