# Notes for automated readers and coding agents

Read `spec/s99-protocol.json` for the device protocol. It is the machine-readable source; `Tests/S99CoreTests/S99SpecTests.swift` fails when it and the code disagree.

## Facts

- Language and UI: Swift 6.2 toolchain in Swift 5 mode, SwiftUI + AppKit, IOKit HID, Metal. No third-party packages.
- The app is called Luna. Targets, the program file, the bundle id `com.s99studio.app` and the settings folder keep the working name S99 Studio, because permissions and saved settings hang on them.
- Targets: `S99Core` (protocol, models, no UI), `S99StudioApp` (the app, product `S99Studio`), `S99CoreTests`, `S99StudioAppTests`, and `SimulatedKeyboard` (a keyboard in memory that can be told to misbehave; used by both test targets).
- Layers: `S99HIDManager` finds and opens the keyboard, `S99Session` exchanges packets with one opened interface, `S99KeyboardLink` runs whole operations (read, check, back up, write, read again, compare) one at a time. The app only talks to the link.
- Minimum system: macOS 14. Liquid Glass needs macOS 26; older systems get plain materials.
- `S99EffectRecordings.swift` is measured from films of the keyboard; do not tune it by hand. It drives the small keyboards (`S99EffectMotion`): `atRest` is the picture of a still card, one colour family, no two alike; `lights` is the film, played under the pointer. The large picture uses `S99LightingPreview`.
- UI language: Simplified Chinese. Code and comments: English.

## Commands

| Purpose | Command |
|---|---|
| Unit tests | `swift test` |
| Debug build | `swift build` |
| Run without touching a keyboard | `.build/debug/S99Studio --demo` |
| Click every key, record, bind and delete macros | `.build/debug/S99Studio --check-clicks` |
| Drag, capture, confirm and showcase in the frontmost window (takes the screen for about 25 s) | `.build/debug/S99Studio --demo --check-front <folder>` |
| Time clicks | `swift build -c release -Xswiftc -DDEBUG --scratch-path /tmp/s99-perf && /tmp/s99-perf/release/S99Studio --time-clicks` |
| Render every page to PNG | `.build/debug/S99Studio --render-stills <folder>` |
| Universal app | `Scripts/build_app.sh` |
| Disk image | `Scripts/build_dmg.sh <folder>` |

`--check-clicks`, `--check-front`, `--time-clicks`, `--render-stills`, `--show-menu-bar` and `--show-full-screen` exist in debug builds only.

## Rules

1. Never write a settings block or key matrix that was not read from the same keyboard in the same operation. Change only the bytes you mean to, read the result back and compare all of it. Go through `S99KeyboardLink`; do not add another way to send.
2. Every operation takes the `S99SessionID` its data came from. Do not look up the current one in the middle.
3. Only `S99DetectedDevice.isControl` interfaces may be opened. The product ids alone also match other keyboards.
4. Treat `evidence: "official-software"` and `"inferred"` in the spec as unconfirmed on hardware. Do not present them as confirmed.
5. Do not send `restoreFactory` (13) to a real keyboard in tests. Faults are tried on `SimulatedKeyboard`.
6. Use `--demo` for automated runs. It keeps its data in a temporary folder.
7. When a byte or command changes in code, change the spec in the same commit.
8. See `NOTICE.md` before redistributing images or the icon.
