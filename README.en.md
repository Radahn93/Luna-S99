# Luna

[中文](README.md) · **English**

A native macOS driver for the VGN S99 Pro keyboard. This is an unofficial project. It is not affiliated with VGN, nor with [LUNA](https://www.uaudio.com/products/luna), the recording software by Universal Audio.

**Created by [Radahn93](https://github.com/Radahn93), Tuned by Claude, with neon (Antigravity)**

![Overview page](docs/说明书图片/概览.png)

> The app itself and the [user guide](docs/使用说明.md) are in Simplified Chinese. Where this page names something you will see in the app, the Chinese label is given as well.
>
> Coding agents should start with [`AGENTS.md`](AGENTS.md). The device protocol is documented in machine-readable form in [`spec/s99-protocol.json`](spec/s99-protocol.json).

```yaml
name: Luna
version: 1.0.0
bundle_id: com.s99studio.app
platform: macOS >= 14.0        # the Liquid Glass look needs macOS 26
architectures: [x86_64, arm64]
device:
  vendor_id: 0x320F
  product_ids: { usb_wired: 0x5055, dongle_2_4g: 0x5088 }
  product_name_contains: S99   # the vendor's other keyboards share these product ids
  tested_firmware: "1.14"
dependencies: none             # system frameworks only
network: [www.vgnlab.com.cn]   # only when checking for a firmware update
license: PolyForm-Noncommercial-1.0.0   # noncommercial use only; for the icon and pictures see NOTICE.md
notarized: false
```

**Contents:** [Screenshots](#screenshots) · [How it got better](#how-it-got-better) · [How the keyboard picture was made](#how-the-keyboard-picture-was-made) · [What has been verified](#what-has-been-verified) · [Installation](#installation) · [Features](#features) · [Who did what](#who-did-what) · [Protocol](#protocol) · [Code structure](#code-structure) · [Building and testing](#building-and-testing) · [Privacy](#privacy) · [Known limitations](#known-limitations) · [License](#license)

---

## Screenshots

The screenshots use demo data. Click one to enlarge it.

| Key map: see every change before it is written | Macros: the length of a bar is how long the key is held |
|---|---|
| ![Key map page](docs/说明书图片/键位.png) | ![Macro page](docs/说明书图片/宏.png) |
| **Lighting: small keyboards preview the effects** | **Overview in light mode** |
| ![Lighting page](docs/说明书图片/灯光.png) | ![Overview page in light mode](docs/说明书图片/概览-浅色.png) |

Showcase: nothing but the keyboard on the whole screen, on a background that follows the system appearance.

| Dark | Light |
|---|---|
| ![Showcase in dark mode](docs/说明书图片/沉浸展示.png) | ![Showcase in light mode](docs/说明书图片/沉浸展示-浅色.png) |

<p align="center">
  <img src="docs/说明书图片/菜单栏.png" width="340" alt="Menu bar panel"><br>
  Menu bar panel: the same Liquid Glass as Control Center
</p>

---

## How it got better

| Found through | Meaning |
|---|---|
| Keyboard | Comparing with the real keyboard |
| Use | Using the app |
| Checks | Reading the code, tests or automated checks |

The numbers 1.4 to 1.9 in the headings and the text are internal versions from before the public release, when the app was called S99 Studio. The first public version is 1.0.0.

### 1. First, do no harm to the keyboard

| Symptom | Found through | Cause | Fix |
|---|---|---|---|
| Changing one key before the keyboard had been read reset the whole key map to defaults | Checks | The first draft started from a default table and wrote all of it back | Read the current table first, change only the edited keys, read back and compare after writing. Without a successful read, writing is not allowed |
| N-key and 6-key rollover were swapped | Checks | The flag was read the wrong way round | Corrected to match the official driver |
| Ctrl, Shift and Command were encoded wrongly | Checks | On the keyboard, modifiers are a bit mask, not ordinary key codes | Switched to the bit mask and added tests |

### 2. The real keyboard has the last word

Both the official script and the manual differ from the keyboard in places. Everything below was seen on the real device.

| Item | What the sources suggest | What the keyboard does |
|---|---|---|
| Light bar mode numbers | 2 constant, 3 breathing | 2 breathing, 3 constant |
| Switching the light bar off | Write mode 4 | The animation stops but the bar stays lit. It has to be written as "constant, brightness 0" |
| Light bar "flow" | Top to bottom, one section lit | Bottom to top, the whole bar lit |
| Default direction of Wave (随波逐流) | Left to right | Right to left |
| Endless Flow (川流不息) | Row by row, left to right | Spreads from the middle, then gathers again |
| White key backlight | White | Pink: the LEDs are nearly white, but the plate they light up is rose pink |
| An Fn layer of all zeros | No action | The keyboard's built-in Fn functions |

The white backlight is a good example. The swatches and the keyboard picture show it in pink, as on the real keyboard, while the value written to the keyboard is still white:

<img src="docs/说明书图片/白光.png" width="640" alt="White backlight appears pink on the keyboard">

**One feature was given up.** The colour changes on screen are not in step with the keyboard. The keyboard does not report how far its animation has got, and command 27 only returns a fixed table of LED numbers. There used to be a button for lining the two up by hand. It was tried and removed, because each side keeps its own time and the error keeps growing. The app now matches the effect, its speed and its direction, but not the exact colour at a given moment.

### 3. From sluggish to smooth clicks

**Symptom (use):** every click on a keycap in the picture caused a noticeable hitch.

**Measurement:** `--time-clicks` clicks 12 keys in a row in the full window and records the longest time the main thread is blocked.

| Step | Average longest stall | Notes |
|---|---:|---|
| Before | 157.7 ms | |
| Only cropping the small keycap image | 159.6 ms | **No effect. The first guess was wrong** |
| Glow and shadow drawn in advance; mask no longer redrawn | 70.8 ms | Sampling showed the main thread waiting for the GPU to compute blurs |
| Selection kept separate from the rest of the window | about 50 ms | Clicking a key no longer refreshes the whole window |
| 99 buttons replaced by one touch layer; ripple moved to its own thread | about 25 ms | |
| Animation applied only to the clicked key | 22–28 ms | The hundred or so small keys next to it are no longer redrawn every frame |
| Glass moved behind the content; left and right columns laid out separately (1.9.0) | about 18 ms | Changes to the content no longer affect the whole pane of glass |

Test machine: Intel Core i5-8259U, integrated graphics, 4K display, macOS 26.7. The last two rows are the result of several runs. A frame at 60 Hz lasts 16.7 ms, so a dropped frame is still possible.

**Conclusion:** the failed first step was the most useful one. It showed that sampling has to come before changing anything.

### 4. Bugs fixed

| Symptom | Found through | Cause | Fix |
|---|---|---|---|
| After selecting one key, clicking another did nothing | Use | The keycap close-up was cut out of the large picture. Clipping only affects what is drawn, so the transparent large picture still covered the window and swallowed clicks | Use an image that really is that small, and keep it from receiving clicks |
| The app crashed after deleting a macro | Use (with a crash report) | The timeline looked macros up by position, which was no longer valid right after a deletion | Pass the macro itself and find it by its unique ID when editing. The same crash was reproduced first, then the fix confirmed |
| A key pressed right after clicking "choose a key" was sometimes missed | Checks | Listening only started after the interface had refreshed | Start listening at the moment of the click |
| After the menu bar component was replaced, the main window sometimes did not appear at launch | Checks | With only one window scene left, the system does not guarantee to open it | Check after launch and open it if needed |

The existing automated tests had missed the first two. Since then `--check-clicks` works through the full window the way a person would: three spots on every key, 297 clicks in all, followed by recording, binding, writing and deleting macros.

### 5. What changed in the design

| Part | At first | Now |
|---|---|---|
| Overall | Settings panels in a grid | The keyboard picture takes the lead, with macOS 26 Liquid Glass |
| Selection effect | A halo with four-pointed stars, later a crescent moon | A Liquid Glass ripple whose waves follow the shape of the keycap |
| Macro page | A table of steps | Keyboard picture plus timeline; trigger key and macro are written together |
| Segmented control | Hand-drawn reflections | No hand-drawn effects, only system glass |
| Menu bar | A column of switches; the second version used darkish glass tiles; in the third the glass was too white and the blur covered the menu bar | Found out which kind of glass Control Center uses, adopted the same one, and adjusted it side by side with real screenshots |

The macro page before and after, showing the same macro:

| Before | After |
|---|---|
| ![The old macro page: a table of steps with large empty areas on both sides](docs/说明书图片/宏-改版前.png) | ![The new macro page: keyboard picture plus timeline](docs/说明书图片/宏.png) |

### 6. Five pages reworked from design drafts (1.9.0)

Each page started as a drawing with notes on what to change. The pages were then built to match and compared with the drawings side by side.

| Page | Problem | Solution |
|---|---|---|
| Lighting | 19 abstract icons said nothing about the effects; browsing wrote to the keyboard over and over | Thumbnails in the shape of small keyboards that play on hover and switch on click; custom colours are previewed first and written only after "Apply" (应用) |
| Key map | Hard to see what would change before writing; search covered only one category | Current and new value on separate lines, the bottom bar spells out F → ⌘C, several changes can be reviewed one by one; search covers all categories; key combinations can be entered by pressing them |
| Overview | Battery level shown three times, four scattered cards | One control strip: arrows open the details, switches act directly |
| Macros | Bar length did not stand for time; the overwrite warning was hidden in a tooltip | New "Time" view (时间) on a real time scale, with ends that can be dragged and undone; the warning is always visible, and writing asks first |
| Showcase | Only ordinary full screen | A view with nothing but the keyboard, which hides all controls when idle |

**One difference from the drafts:** the thumbnails there were only sketches (Meteor, for example, was a slanted line). The thumbnails in the app play what the keyboard really does. Since 1.9.1 they replay filmed recordings, as described in the next section.

Checks after the rework caught two problems:

| Symptom | Cause | Fix |
|---|---|---|
| Thumbnails did not play on hover | SwiftUI only tracks state that has been read. At rest the start time was not read, so a later change did not trigger a refresh | Read it every time |
| Clicking keycaps became slow again | The whole panel shared one layer of glass, so any change inside meant compositing all of it again; the two columns waited for each other's layout | The glass sits behind the content on its own, and each column is laid out separately |

### 7. Thumbnails replayed from film (1.9.1)

The earlier thumbnails were drawn from the manual and from memory, and only roughly resembled the real motion. So 17 backlight and light bar effects were filmed with a phone (4K, 120 fps, brightness 4, speed 4). When each key lights up, and for how long, was measured frame by frame and is now replayed.

1. **Straighten the picture.** Hand-held film shakes, so every frame is aligned by the legends on the keycaps and mapped onto the same keyboard picture.
2. **Read the brightness of every key.** All 99 keys are read once per frame, relative to the brightness with the whole keyboard lit.
3. **Find the length of one cycle.** Many cycles are laid on top of each other. The noise cancels out, leaving the moment at which each key lights up.
4. **Turn it into data, then compare side by side.** Thumbnail and film are viewed at the same moment.

| Measured | Drawn before |
|---|---|
| Wings Spread (大鹏展翅) is a zigzag line opening from the middle, with the upper three rows and the lower three alternating | Two blurry bands of light |
| Endless Flow (川流不息) first swells and shrinks twice around the O key, then rushes to both ends, and finally gathers from two corners | A circle growing and shrinking |
| Meteor (流星赶月) has one colour per row, scrolls upwards as a whole and stays fully lit | One row lighting up after another |
| Ripple (泛起涟漪) is a solid area that covers the keyboard in about 0.2 seconds | A thin ring |
| United (众志成城) is always red, even while typing | Filed under "reacts to typing" |

The data is in `Sources/S99Core/S99EffectRecordings.swift`. The large keyboard at the top still uses the earlier way of drawing. The recordings themselves are not published.

### 8. The key list uses the lettering of the keycaps (1.9.2)

![The key list in the keycap font](docs/说明书图片/键帽字体.png)

The key list should look like the keyboard. The legends on the keycaps were laid over each of the 641 fonts that come with the Mac. The closest one overlapped by only 65%, so none of them was a match. The shapes on the keycaps were therefore turned into a small font:

1. Take the outline of each character from the keyboard picture, which is 7924 pixels wide.
2. Remove the grain of the matte keycaps while keeping the sharp corners of the strokes.
3. Bring everything to one size, set the spacing according to the gaps between the shapes, and write the font file.

The keycaps only have capital letters, digits and punctuation, so the list uses capitals only. Arrows and symbols such as ⌘ still use the system font. The script is `Scripts/keycap_font.swift`.

### 9. A characteristic picture at rest, film on hover (1.9.4)

![The characteristic pictures of the 18 effects at rest](docs/说明书图片/特征图.png)

A single frame of film does not always explain an effect. Light Trial (光之审判) changes the colour of the whole keyboard in turn, so one frame of it looks just like Constant (常亮). Several rainbow effects also made the wall of thumbnails look messy. Rest and playback were therefore separated: at rest, a thumbnail shows only what is characteristic; the film plays on hover. The pictures at rest stay within one family of colours.

- Light Trial was first tried in light and dark shades of one colour, but that looked like Wave (随波逐流). It now shows four related colours side by side.
- Wave and Winding Path (峰回路转) got more contrast between light and dark. Breathing (呼吸) rests at half brightness to set it apart from Constant.
- Meteor, Blooming (百花齐放) and Fast & Furious (速度激情) keep their own patterns, with the rainbow replaced by a gradient from mint to indigo.
- United only exists in red on the keyboard, so it stays red: paler at rest, the true red while playing.
- The picture and the film fade into each other over 0.2 seconds.

A test compares all the characteristic pictures with each other and fails if any two look too much alike.

For the protocol analysis and the choice of icon, see the [research notes](docs/研究笔记.md) (in Chinese). For the changes in each version, see the [changelog](CHANGELOG.md) (in Chinese).

---

## How the keyboard picture was made

The keyboard in the interface is neither a rendering nor an enlarged small image. It was rebuilt from photographs of the real one. All there was to start with was a blurry picture of 1981 × 742 pixels that no amount of sharpening could save.

| Starting point | Rebuilt |
|---|---|
| ![The blurry original](docs/说明书图片/制图-原图.png) | ![The same spot after rebuilding](docs/说明书图片/制图-重建后.png) |

| 1. Photograph the keyboard | 2. Straighten each key |
|---|---|
| ![Photograph of the keyboard](docs/说明书图片/制图1-实拍.png) | ![Top row: straightened photo; bottom row: original](docs/说明书图片/制图2-校正.png) |
| **3. Extract the artwork** | **4. Redraw the picture** |
| ![Keycap artwork extracted from the photo](docs/说明书图片/制图3-提取.png) | ![The redrawn keyboard](docs/说明书图片/制图4-成图.png) |

1. **Photograph the keyboard.** One photo of the whole keyboard, plus a close-up of the two Ranni keys.
2. **Straighten each key.** Photographs have perspective, so each of the 99 keys was turned to face the viewer and aligned with the original. In the picture above, the top row is the photo and the bottom row the original.
3. **Extract the artwork.** Reflections on the matte keycaps were removed, and legends and artwork traced as vector outlines that stay sharp at any size.
4. **Redraw the picture.** The case and the keycaps were drawn anew and the artwork put back in place. The result is 7924 × 2968 pixels, four times the original in each direction.
5. **Merge the close-ups.** The Ranni artwork is combined from two photos: what appears in both is brushwork, what appears in only one is a reflection.
6. **Check against the real keyboard.** This revealed mistakes in the original, such as `PGDN` printed as `PGDP` and missing homing bars on F and J.

Two lessons worth passing on: **a clear photograph helps more than any editing afterwards**, and the coordinates of the 99 keycaps measured along the way later became the click areas in the interface.

---

## What has been verified

"Confirmed on the keyboard" means the result was seen on one S99 Pro (firmware 1.14, connected over 2.4G).

| Feature | Status |
|---|---|
| Reading battery level, firmware version, settings and key map | Confirmed on the keyboard |
| Writing key backlight and light bar | Confirmed on the keyboard |
| Lighting the Num lamp, following the Caps Lock lamp | Confirmed on the keyboard |
| Mac enhancements (remapping at system level) | Used on a real Mac, not every option checked |
| Writing keys on the main layer | Confirmed on the keyboard: one key changed and changed back, matching when read back |
| Writing macros and main-layer trigger keys | Confirmed on the keyboard: one macro written and played with the Insert key |
| Writing the Fn layer | Implemented, with automated tests; **effect on the keyboard not confirmed** |
| Stopping when something goes wrong (incomplete answers, another keyboard, lost replies and so on) | Tested with a simulated keyboard; **never tried on a real one** |
| Writing per-key colours | Implemented; **effect on the keyboard not confirmed** |
| Performance options (polling rate, sleep and so on) | Implemented after the official driver, not confirmed one by one |
| Reading and writing over USB | Implemented, not tested |
| Factory reset | Implemented, not tested |
| Apple silicon | Compiled and signed, never actually run |
| macOS 14 and 15 | Not tested |

---

## Installation

**You need:** macOS 14 or later; a VGN S99 Pro; its 2.4G receiver or a USB cable. Over Bluetooth the keyboard can only type, and its settings can be neither read nor written.

1. Download `Luna-1.0.0.dmg` from the [Releases page](../../releases), open it and drag Luna to Applications.
2. Open the app. It is not notarized by Apple, so macOS will block it the first time: click Done, go to System Settings → Privacy & Security, and click Open Anyway further down the page.
3. Click the keyboard card in the lower left corner of the window, allow Input Monitoring, then open the app again.
4. Accessibility permission is only needed for Mac enhancements (Mac 增强).

To check the download, compare the result with `SHA256SUMS.txt`:

```bash
shasum -a 256 Luna-1.0.0.dmg
```

How to use the app is described in the [user guide](docs/使用说明.md) (in Chinese, with pictures).

---

## Features

| Page | What it offers |
|---|---|
| Overview (概览) | Battery level, connection, current effect, layout switch, Mac enhancements switch, Caps and Num lamps |
| Showcase (沉浸展示) | Only the keyboard, full screen, with moonlight, the current effect or another one; a preview on the Mac only |
| Key map (键位) | Main and Fn layer: keys, combinations, media, mouse, macros, rapid fire; search across all categories, entering a combination by pressing it, reviewing changes one by one, drafts, undo, automatic backups |
| Lighting (灯光) | 18 backlight effects, per-key colours, five light bar modes; thumbnail previews and categories |
| Macros (宏) | Recording, a one-line summary of what a macro types, editing by step or by time, undo and redo, preview on the picture, choosing the trigger key |
| Performance (性能) | System layout, polling rate, sleep, N-key rollover, Win key lock and more |
| Mac enhancements (Mac 增强) | Remapping at system level, which also works over Bluetooth and can be limited to one app |
| Diagnostics (诊断) | List of interfaces, communication log, sending read commands by hand |
| Menu bar | Battery level, backlight switch, brightness of keys and light bar, layout switch, Mac enhancements |

---

## Who did what

**Created by [Radahn93](https://github.com/Radahn93), Tuned by Claude, with neon (Antigravity)**

| | Responsible for |
|---|---|
| **Radahn93** | The idea and the direction; the first draft; photographs and films of the keyboard; testing on the real device; design decisions; the problems marked "Keyboard" and "Use" under [How it got better](#how-it-got-better) |
| **Claude** | Writing and restructuring code as requested; analysing the protocol; processing the keyboard picture; measuring performance; writing tests and documentation |
| **neon** (Antigravity) | Early protocol exploration and first attempts at the keyboard picture |

---

## Protocol

The full description is in [`spec/s99-protocol.json`](spec/s99-protocol.json). Every command and every settings byte has an `evidence` field:

| Value | Meaning |
|---|---|
| `hardware` | Seen on the real keyboard |
| `official-software` | From static analysis of the official web driver, not confirmed separately |
| `inferred` | Our own inference, at present only found in notes |

`S99SpecTests` compares this file with the code item by item and fails if they disagree.

**In short**

- Interface: usage page `0xFF1C`, usage `0x0092`, report ID 4, 64 bytes at a time.
- Packet: `04 00 00 <command> <length> <address low> <address high> 00 <data…>`
- Chunks: 24 bytes each over 2.4G; up to 56 bytes each over USB, where a start and an end command enclose the transfer of a whole table.
- Settings: 48 bytes, read with command 5 and written with 6. Key map: 128 slots × 3 bytes, commands 8 / 9 for the main layer and 38 / 39 for the Fn layer.

Example: reading the battery level

```text
Send      04 00 00 1A 06 00 00 00 …
Receive   first data byte 5B, which is 91%
```

---

## Code structure

```text
Sources/S99Core/         Protocol, data model and HID communication, no interface
Sources/S99StudioApp/    Interface
  Keyboard/              Keyboard picture, click detection, ripple
  Views/                 Pages, showcase and menu bar panel
  Design/                Colours and glass styles; checking tools for debug builds only
Shaders/                 Metal shader for the ripple
spec/                    Machine-readable protocol description
Tests/                   Unit tests; SimulatedKeyboard is a simulated keyboard that can misbehave on purpose
Scripts/                 Packaging of app and DMG, shaders, keycap font
docs/                    User guide and research notes (in Chinese)
```

Writing to the keyboard always follows the same steps: read what is there → back up the key map → change only the intended bytes → write → read back and compare the whole table. All of this is one operation. No other reading or writing comes in between, and it never moves on to another keyboard. If something does not match, the app says which layer and which keys, and changes that were not written stay in the draft. No command for reading macros back was found, so macros cannot be compared.

---

## Building and testing

Xcode 26 (Swift 6.2) is required. There are no third-party dependencies.

```bash
swift test
```

```bash
./Scripts/build_app.sh
```

```bash
./Scripts/build_dmg.sh release
```

- `build_app.sh` runs the tests first, then builds the universal app `build/Luna.app`. If there is no certificate named "S99 Studio Local Signing" in the keychain, the app is signed ad hoc, and permissions have to be granted again after every build.
- To see the interface without touching a keyboard: `swift run S99Studio --demo`.
- After changing the shader, run `Scripts/build_shaders.sh`, which needs the Metal Toolchain for Xcode.

| Check | What it covers |
|---|---|
| `swift test` | 159 tests: a simulated keyboard with faulty answers, another keyboard, lost replies and partial writes, chunk by chunk; protocol encoding and decoding, key map drafts, search, light bar, thumbnails and film data, firmware list, macro timeline, agreement between protocol description and code |
| `S99Studio --check-clicks` | 594 clicks at normal and minimum window size; recording, binding, writing, deleting, dragging and undoing macros; entering combinations; on the lighting page, that the selected card and the status line are in view at many window sizes and proportions |
| `S99Studio --demo --check-front <folder>` | Takes the foreground for about 25 seconds: dragging the divider, entering combinations, reviewing changes, confirming a write, playing thumbnails, showcase |
| `S99Studio --demo --show-full-screen <folder>` | Enters full screen briefly and saves every page in dark and light mode |
| `S99Studio --time-clicks` | How long clicks take, and the frame rate of the ripple |

The last four exist in debug builds only. The commands are listed in [`AGENTS.md`](AGENTS.md).

---

## Privacy

- No data is collected. There are no analytics and no accounts.
- The only network access is reading the public firmware list at `https://www.vgnlab.com.cn/api/drive/list`. Nothing about your keyboard is sent.
- Input Monitoring is used to open the keyboard's settings interface. Accessibility is used for Mac enhancements only.
- Settings, macros and key map backups are stored as plain text in `~/Library/Application Support/S99Studio/`. Do not record a password as a macro.

---

## Known limitations

- The colours of the animations on screen are not in step with the keyboard. The reason is given under [How it got better](#how-it-got-better).
- No command for reading macros back from the keyboard was found. Macros written by other software are not visible here and are overwritten when you write macros.
- While a macro is being recorded, macOS takes shortcuts such as ⌘Tab and ⌘Space for itself. Mouse actions cannot be recorded either.
- The keyboard's firmware cannot be updated from here. The official updater runs on Windows only.
- The menu bar panel uses two undocumented parts of macOS 26: the glass made for Control Center (the `controlCenter` variant of `NSGlassEffectView`) and a layer with a graduated blur (`CABackdropLayer`). The public interface offers only two general kinds of glass, which look too white next to Control Center. On other versions of macOS, or if these parts are missing, the app falls back to public materials. For this reason it is not suitable for the App Store.
- The app is not notarized by Apple.

---

## License

The source is available for noncommercial use only, under [PolyForm Noncommercial 1.0.0](LICENSE). The license text is what counts; the following is a summary.

- **Allowed:** personal use, study, research, modification, and passing on the original or a modified version for noncommercial purposes.
- **Not allowed:** commercial use, such as selling it or including it in paid products or services.
- When you pass it on, include the full license text or [its URL](https://polyformproject.org/licenses/noncommercial/1.0.0), and keep the Required Notice line at the top of [LICENSE](LICENSE).

Because it restricts commercial use, it is not an "open source" license as defined by the OSI.

The app icon, the keyboard picture and the fonts are not covered by this license; see [NOTICE.md](NOTICE.md) (in Chinese). The icon is original work; the letters VGN in it are the vendor's trademark.

This project is not affiliated with or endorsed by VGN. Writing settings carries some risk. Please make sure first that you can restore your keyboard by official means.
