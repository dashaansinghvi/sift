# Sift Tutorial

How to install Sift, open your first folder, sort bursts by moment, and get your picks out. Every detail here was checked directly in `Sources/`.

## 1. Install and first open

Download the latest zip (`Sift.zip`) from [GitHub Releases](https://github.com/dashaansinghvi/sift/releases/latest), unzip it, and drag `Sift.app` into `/Applications`.

Sift is ad-hoc signed and not notarized by Apple, so macOS blocks the first launch until you allow it once.

### macOS 15 Sequoia and later

Control-click > Open no longer works on macOS 15 and later ([Apple Support](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac)):

1. Double-click `Sift.app` once so macOS shows the warning, then close the warning.
2. Open **Apple menu > System Settings**, click **Privacy & Security** in the sidebar, and scroll down to **Security**.
3. Click **Open Anyway** next to the note about Sift (the button stays available for about an hour after you try to open the app).
4. Click **Open** (or **Open Anyway**) when the prompt returns, enter your Mac login password if asked, and click **OK**.

### macOS 14 Sonoma

From Apple's macOS 14 steps ([Apple Support](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unidentified-developer-mh40616/14.0/mac/14.0)):

1. Find `Sift.app` in **Finder** (not Launchpad).
2. Control-click (or right-click) `Sift.app` and pick **Open**.
3. Click **Open** in the dialog. You can also use **Open Anyway** in **System Settings > Privacy & Security > Security** within about an hour of trying to open the app.

### Terminal alternative (macOS 14 and 15+)

If `Sift.app` is in `/Applications`:

```sh
xattr -dr com.apple.quarantine /Applications/Sift.app
```

> The prebuilt zip is for Apple Silicon Macs (`arm64`). Needs macOS 14 Sonoma or later. Release 1.0 only opened on macOS 27; use 1.0.2 or later. So far it is tested only on macOS 27, so please report it if it does not open on your Mac.

## 2. Open a folder

The Welcome screen gives you four ways to open a shoot:

- Click **Open folder** or press `⌘O`.
- Drag a folder or mounted camera card onto the Sift window.
- Pick a mounted camera card or recent folder from the list with `↑` and `↓`, then press `Return`. Sift keeps up to 8 recent folders, putting unfinished ones first. Press `Delete` to drop a recent folder from the list, or right-click it to **Put everything back** or **Remove from this list**.
- Open from Finder or Terminal: `open -a /Applications/Sift.app /path/to/folder`.

Sift walks the folder and its subfolders, skipping hidden files, macOS packages, your picks folder, and your rejects folder. Press `Esc` to cancel a scan.

What Sift reads:

- Photos: `jpg`, `jpeg`, `heic`, `heif`, `hif`, `png`, `tif`, `tiff`, `webp`, `gif`, `bmp`.
- RAW: `cr3`, `cr2`, `crw`, `nef`, `nrw`, `arw`, `sr2`, `raf`, `dng`, `orf`, `rw2`, `pef`, `srw`, `3fr`, `iiq`.
- Videos: `mp4`, `mov`, `m4v`.
- Companions: RAW + JPEG/HEIC pairs with the same base name count as one photo. Sidecars (`xmp`, `aae`, `thm`) and iPhone Live Photo `.mov` files travel with their photo.
- Skipped videos: `avi`, `mts`, `m2ts`, `mkv`, `crm`, `braw`, `wmv`, and `webm` are left out and counted in a message when the folder opens.

### Setup and the 3-step guide

Your first local folder (and every new camera card) opens on a short **Setup** card showing how many photos, videos, and moments were found, where picks will go, and whether picks are copied or moved. Press `Return` or click **Start** to begin.

After that first local folder, later local folders skip Setup and open straight into culling with your last settings. You can change the picks folder, Copy/Move, Move rejects, or subfolder sorting any time from the **Picks → ...** pill in the top bar or bottom-right status line.

On your very first run, Sift shows a 3-step guide for moments, the five keys, and the picks folder. Step through with `→`, try `↓` or `Return` on step 2, or skip with `Esc`. You can replay it later from **Help > Show the guide again** or inside `?`.

## 3. What a moment is

Photos taken within **2 seconds** of each other (from EXIF capture time, or file modified time when EXIF is missing) become one **moment**.

A 6-shot burst is 1 moment. A lone photo more than 2 seconds from its neighbors is a 1-photo moment. Videos are always 1-item moments. A gap of **60 seconds or more** starts a new **scene**, which **All** view uses for sections.

## 4. Down, Return, Up, arrows, Undo

Sift starts in **Moment** view so bursts show up side by side. Five keys do almost everything:

| Key | In Moment view | In One view |
| --- | --- | --- |
| `↓` (Down) | **None of these:** rejects every undecided frame in this moment and jumps to the next moment. If you already kept a frame with `↑`, leaves your picks alone and drops only the rest ("Drop the rest"). On a 1-photo moment, rejects it (or moves on if already kept). | Rejects the current photo and moves to the next photo. |
| `Return` | **Only this one:** picks the current frame, rejects the rest of this moment, and jumps to the next moment. On a 1-photo moment, keeps it and moves on. When viewing the Picked filter, moves on without changing marks. | Keeps this photo, rejects the rest of its moment, and jumps to the next moment. |
| `↑` (Up) | **Keep, stay:** picks the current frame and stays in the moment (focusing the next undecided frame if one is left). Never unpicks an already-picked shot. | Picks the current photo and moves to the next photo. |
| `←` `→` | Steps across frames in the moment and moves to the previous or next moment at the edges. `Shift + ← / →` jumps straight between moments. | Moves to the previous or next photo (`Shift + ← / →` jumps by moment). |
| `⌘Z` | Undoes the last decision (up to 500 steps in a session), putting marks, stars, albums, selection, and files back. `⇧⌘Z` redoes. | Same. |

Holding down a decision key does nothing on repeat, so a stuck finger cannot wipe out a shoot. Navigation keys (`←`, `→`, grid `↑`/`↓`, and video stepping) do repeat.

### Other keys

Press `?` or `/` for the full list inside Sift:

- Single-frame marks in any view: `P` picks, `X` rejects (in Moment view, `X` drops just that one tile and reflows the rest), `U` clears the mark, and `Delete` (`⌫` or `⌦`) drops the rest of the moment.
- Stars: `1` to `5` rates and stays; `0` clears stars. `Shift + 1` to `5` rates and advances. Turn on **Photos > Auto-advance after rating** in the menu bar if you want plain `1` to `5` to advance too.
- Albums: add albums from the **Album** button in the bottom bar, then press `Option + 1` to `9` (`⌥1` to `⌥9`) to toggle them.
- Zoom: `Space` or `Z` switches between fit and 100% pixels on photos. Clicking the selected photo zooms to 100%, dragging or scrolling pans, pinching magnifies up to 10x, and `Esc` returns to fit.
- Video (in One view): videos loop so you have time to decide. `Space` or `K` plays or pauses, `J` jumps back 3 s, `L` jumps forward 3 s, `,` and `.` step single frames, and `M` mutes.
- Checks and Info: `O` cycles grids (`⇧O` turns the golden spiral), `R` cycles crop preview frames (preview only, never crops files), `W` marks blown whites and lost blacks, `S` marks sharp edges, and `I` opens Info (histogram, camera/lens/exposure EXIF, file size, Show in Finder, and an optional Apple Maps link when GPS is in the file).
- Filters: `⌃A` All, `⌃U` Left, `⌃P` Picked, `⌃X` Rejected, `⌃1` to `⌃5` minimum stars, `⌃V` cycle photos/videos, `⌃0` clear filters.
- Bars and window: top and bottom bars hide when you press keys and come back when the pointer moves. Press `Tab` or `B` to pin or unpin them, and `F` for full screen.

## 5. The three views

Switch views with `C`, `E`, and `G`, or click the switcher in the top bar.

**Moment (`C`)** is the default view. It shows up to **4 frames** of the current moment side by side. If a burst has more than 4 frames, a **+N more →** pill appears and pressing `→` pages through the rest. At 100% zoom (`Space` or click), pan stays linked across the tiles on screen so you can compare sharpness across shots at once.

**One (`E`)** shows one photo or video large on screen, with a horizontal filmstrip along the bottom divided by moments. At 100% zoom, a small Navigator appears in the bottom-right corner. Videos play inline here with a scrubber.

**All (`G`)** is a grid of the whole folder. Arrow keys move around, `-` and `=` (or `⌘-` and `⌘=`) resize thumbnails from 120 to 320 pt, `P` and `X` mark photos, and `Return`, `Space`, or a double-click opens the photo in **One** view. `Esc` goes back to your previous photo view. New folders start grouped by **Scene** (60-second breaks) with a **Reject the N undecided** button on each scene header. Use the **Show** menu to switch sections (Day, Hour, Moment, Shape, Photo / video, Stars, Album, or No sections) or sort order (Time taken, Newest first, File name, Most stars).

## 6. Finishing

Going past the last photo opens the finish screen (**All done** if every item is decided, or **End of the list** if some are still undecided). It shows counts (kept, rejected, not decided, active deciding minutes) and live file transfer progress.

Pressing `Return` runs the main button:
- If photos are still undecided: **Go through the N left** (switches to Left and jumps to the first undecided photo).
- If everything is decided and you kept picks: **Show picks in Finder**.
- If everything is decided and you kept none: **Done** (back to Welcome).

When you have picks, extra keys appear: `P` looks at your picks in All view, `L` opens picks in Lightroom (shown only if Lightroom or Lightroom Classic is installed), `A` shares picks with AirDrop, `F` opens Finder, and `Esc` or `←` goes back to the photos. If Photoshop is installed, the **Picks → ...** popover also offers **This photo in Photoshop**.

If you quit (`⌘Q`) or leave a folder while files are still copying or moving, Sift waits for the pending files to finish and saves the session before closing.

## 7. Where picks go, Copy vs Move, and camera cards

Default picks folder:

- Folder on your Mac with a writable parent: `<Folder name> picks` next to the source folder.
- External disk or read-only parent: `~/Pictures/<Folder name> YYYY-MM-DD picks`.
- Camera card: `~/Pictures/<Shoot name>/Picks` (Setup defaults to `Shoot d MMM`, like `Shoot 22 Dec`, and lets you rename it).

Click **Change…** in Setup or the **Picks → ...** popover to pick another destination (you cannot choose the source folder itself or a folder on the camera card). Under **More options**, you can sort picks into subfolders: **No folders**, **Day** (only makes date folders on multi-day shoots), **Album**, **Stars**, **Photo / video**, or **Shape**.

**Copy vs Move:**
- **Copy** (default) copies picks and their RAW/sidecar/Live Photo companions to the picks folder and leaves originals untouched.
- **Move** moves the original files into the picks folder (instant on the same volume; to another disk, Sift copies the file, compares the copy with the original byte by byte, then puts the original in the Trash of the old disk). If the original changed meanwhile, or its disk has no Trash, it stays and Sift says so. A sidecar file that two photos share stays where it is. Rejects stay put unless you turn on **Move rejects**, which sends them to `<Folder name> rejected`.
- You can switch destination, Copy/Move, Move rejects, or subfolder sorting mid-session from the **Picks → ...** pill. Sift re-files earlier picks to match.

**Camera cards:**
Sift treats any mounted volume with a real `DCIM` folder as a camera card. Plugging in a card does **not** launch Sift on its own; open Sift and the card shows up at the top of the Welcome list. Cards always run in Copy-only mode so nothing on the card is moved or deleted, and using a card never changes your Copy/Move preference for normal folders on your Mac. If you unplug the card mid-session, Sift puts up a warning banner and pauses decisions until the card is plugged back in.

**File safety (`Sources/Engine.swift`):**
`Engine.swift` is the only file in Sift that writes, moves, or trashes photos. It never overwrites an existing different file (it appends ` 2`, ` 3`, sharing one suffix across a RAW + JPEG pair). If an identical file is already in the picks folder in Copy mode, Sift adopts it without duplicating and never removes it later. Copies write to a hidden file of Sift's own, check that it is complete, and only then rename it into place. Unpicking a copied photo moves Sift's copy to the **Bin (Trash)** only while it is byte for byte the same as the original. An edited copy, or the last one left, stays. Choosing **Put everything back** in the **Picks → ...** popover (or right-clicking a recent folder on Welcome) returns every file and clears all marks; one `⌘Z` reverses it.

## 8. Reopening a folder

Sessions and recent folders are saved in `~/Library/Application Support/Sift`.

Reopening a folder brings back your marks, stars, albums, destination settings, sort/section settings, and the exact photo you left on, including photos moved out in Move mode.

- **Reused camera cards:** each item stores its file size and modified timestamp, so if a formatted card reuses `IMG_0001.JPG` on a later shoot, Sift starts fresh for that photo instead of reapplying old marks.
- **Moved files put back by hand:** if you moved files back into the source folder outside Sift and reopen from inside Sift, Sift asks whether to **Start fresh** or **Keep my choices** (which moves them out again). Opening via Finder or `open -a` loads the session without replaying file moves.
- **Missing picks:** if files were deleted or moved out of the picks folder outside Sift, Sift keeps your marks, shows a banner, and lets you click **Send again** (`⌘R`).
- **Crash recovery:** if your Mac stops mid-move, Sift finds files that already landed in the picks folder when you reopen.

## 9. Common problems

- **macOS blocks opening Sift:** follow [Section 1](#1-install-and-first-open) for your macOS version. On macOS 15+, try opening Sift once, then use **System Settings > Privacy & Security > Security > Open Anyway**.
- **"Sift isn't allowed to read this folder":** click **Open Privacy Settings** in the banner (or **Sift > Turn On Full Disk Access…** in the menu bar), switch Sift on under **Full Disk Access**, quit and reopen Sift, then open the folder again.
- **"Sift can't write to…" or "Not enough space":** your marks stay safe. Click **Choose folder…** for a writable folder, or free up disk space and click **Try again** (`⌘R`).
- **"X picks are no longer in the picks folder":** happens if you renamed, moved, or deleted the picks folder outside Sift. Click **Send again** (`⌘R`) or **Dismiss**.
- **"The card was removed":** plug the camera card back in to keep going.
- **Missing videos:** Sift skips formats macOS cannot play natively (`avi`, `mts`, `m2ts`, `mkv`, `crm`, `braw`, `wmv`, `webm`) and reports how many were left out.
- **Folder access asks again after rebuilding from source:** ad-hoc builds via `./build.sh` get a new signature each time, resetting macOS folder permissions.
- **Sift 1.0 will not launch on macOS 14 to 26:** that release was built for macOS 27 only. Download 1.0.2 or later.

## 10. How to send feedback

- Bug report: [open a bug report on GitHub](https://github.com/dashaansinghvi/sift/issues/new?template=bug_report.yml) with your macOS version, Mac model, whether you used a folder or camera card, and what happened.
- General feedback: [open the feedback form on GitHub](https://github.com/dashaansinghvi/sift/issues/new?template=feedback.yml) to say what worked, what felt awkward or slow, and whether you would use Sift on your next shoot.
