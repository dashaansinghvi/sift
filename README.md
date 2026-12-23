# Sift

**Keep the one.**

A free Mac app for choosing photos. One key keeps the best frame of a burst. One key drops them all.

[Download for Mac](https://github.com/dashaansinghvi/sift/releases/latest/download/Sift.zip). Free. Apple Silicon. macOS 14 or later.

[![The app showing three photos of one burst side by side](docs/img/moment-1280.webp)](https://dashaansinghvi.github.io/sift/)

## A burst is one moment.

Photos taken within two seconds are shown together, so you decide once.

## Two keys do the work.

Down drops the whole burst. Return keeps the frame you are on and drops the rest.

| Key | In the app |
| --- | --- |
| ↓ | None of these |
| Return | Only this one |

## Compare any photos.

V pins one and the arrows change the other. In All, choose up to four and press C.

Every other key and view is in [docs/tutorial.md](docs/tutorial.md).

## Originals stay where they are.

By default, picks are copied to a folder next to your shoot. Nothing leaves your Mac.

When you are done, T moves the dropped photos to the Trash. The app asks first, and Command-Z brings them back while the folder is open.

## Open it the first time.

Apple has not notarized this app, so macOS asks you once.

1. Drag the app into Applications and open it. macOS blocks it. Click Done.
2. Open System Settings, then Privacy & Security. Scroll to Security and click Open Anyway.
3. Confirm with your password. From now on it opens like any app.

On macOS 14: Control-click the app in Finder, choose Open, then click Open.

With Terminal, if the app is in Applications:

```sh
xattr -dr com.apple.quarantine /Applications/Sift.app
```

## What it does not do.

No AI picking. We tested it: right in 17 of 41 moments, where chance was 15. No account. It does not write to your photos or XMP files: stars stay in the app. Apple Silicon only. Version 1.1.0 is tested so far only on macOS 27, and not yet with a real camera card or real RAW files.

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
build/SiftTest.app/Contents/MacOS/Sift --selftest <empty folder> <folder of 24 JPGs with bursts> [mounted test card folder] [HFS+ test disk]
```

The self-test checks culling, keys, undo/redo, compare, the Trash and file safety on copies. The full count, 1,295 checks, also needs three more test disks: set `SIFT_CASED` (case-sensitive APFS), `SIFT_FAT` and `SIFT_EXFAT` to where they are mounted. Tests use a Trash of their own, never yours.

`Sources/Disk.swift` is the only code that changes files, and the test build stops if another file tries. `Sources/Family.swift` decides which sidecar belongs to which photo. Choices stay in `~/Library/Application Support/Sift`.

## Feedback

[Site](https://dashaansinghvi.github.io/sift/) · [Send feedback](https://github.com/dashaansinghvi/sift/issues/new?template=feedback.yml) · [Report a bug](https://github.com/dashaansinghvi/sift/issues/new/choose)

## License

MIT. See [LICENSE](LICENSE).

Photos by [Daniel Ramirez](https://commons.wikimedia.org/wiki/File:South_Swell_Surf_(6-4-13-6-5-13)_-_Bowls_(9178903979).jpg), "South Swell Surf", [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/), via Wikimedia Commons. Scaled and cropped. The app's and the site's fonts are Instrument Sans and Geist Mono, both under the SIL Open Font License ([Fonts](Fonts), [docs/fonts](docs/fonts)).
