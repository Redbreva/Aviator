# Aviator (for macOS and the web) — v2.15

A recreation of **Geoff Crammond's 1983 BBC Micro flight simulator *Aviator*** (Acornsoft). There are two versions, made from the same source:

- **macOS:** a native app, built in Swift with **AppKit**, **Metal**, **AVFoundation**, **GameController** and **CoreHaptics**. [Download it](https://github.com/Redbreva/Aviator/releases/latest) (about 28 MB).
- **Web:** the same game in a browser, on a Mac, Windows or Linux computer. You build it yourself: see [Web/README.md](Web/README.md).

Fly a Supermarine Spitfire Mk II from Runway 36 over Acornsville, the lake, the river and the suspension bridge, score skill points for low flying, and take on **The Theme** — the alien invasion hidden in the original. Play in an authentic **BBC Mode 5** split screen with CRT scanlines and classic, green or amber phosphor, or switch to a **Hi-Res vector cockpit** at any time with `F12`.

The game logic is a reconstruction based on Mark Moxon's fully documented disassembly of the original 6502 code ([aviator.bbcelite.com](https://aviator.bbcelite.com/)); the 3,840-byte BBC dashboard graphic is decoded from the original `DASHBD` data.

## Gallery

| Title Page (BBC Mode 5) | On Runway 36 (BBC Mode 5) | On Runway 36 (Hi-Res) |
|---|---|---|
| ![Title Page](docs/00_title.png) | ![BBC runway](docs/01_bbc_runway.png) | ![Hi-Res runway](docs/02_hires_runway.png) |

| Climbing Out (Hi-Res) | Climbing Out (BBC Mode 5) | Green Phosphor |
|---|---|---|
| ![Hi-Res climb](docs/03_hires_climb.png) | ![BBC climb](docs/04_bbc_climb.png) | ![Green phosphor](docs/05_bbc_green.png) |

| Amber Phosphor | The Theme: Aliens on the Radar | Crash |
|---|---|---|
| ![Amber phosphor](docs/06_bbc_amber.png) | ![The Theme](docs/07_hires_theme.png) | ![Crash](docs/08_crash.png) |

| Acornsville Approach (Hi-Res) | Suspension Bridge & Lake (Hi-Res) | Wrapped BBC Banner |
|---|---|---|
| ![Acornsville Approach](docs/09_hires_acornsville.png) | ![Suspension Bridge](docs/10_hires_bridge.png) | ![Wrapped BBC Banner](docs/01b_bbc_banner.png) |

| Title Page (Hi-Res) | Controls (`F6` on the title page) |
|---|---|
| ![Hi-Res title page](docs/11_hires_title.png) | ![Controls page](docs/13_controls.png) |

| Chase View on the Runway (Hi-Res, `C`) | Chase View in a Turn |
|---|---|
| ![Chase view on the runway](docs/15_chase_runway.png) | ![Chase view in a turn](docs/16_chase_turn.png) |

## Downloads

| Release | What | Files |
|---|---|---|
| **v2.15** | Chase view of the Spitfire (this code) | `Aviator-v2.15-macOS-arm64.dmg` / `.zip` |
| **v2.14** | Solid 3D scenery and a new title page | `Aviator-v2.14-macOS-arm64.dmg` / `.zip` |
| **v2.13** | Standard window and a remembered display | `Aviator-v2.13-macOS-arm64.dmg` / `.zip` |
| **v2.12** | Controller pause and a new icon | `Aviator-v2.12-macOS-arm64.dmg` / `.zip` |
| **v2.11** | Restyled function-key strip | `Aviator-v2.11-macOS-arm64.dmg` / `.zip` |
| **v2.1** | Hi-Res Spitfire cockpit and 3D world | `Aviator-v2.1-macOS-arm64.dmg` / `.zip` |
| **v2.0** | Previous Swift release | `Aviator-v2.0-macOS-arm64.dmg` / `.zip` |
| **v1.0** | The earlier Python and Rust versions | `Aviator-v1.0-Python.zip`, `Aviator-v1.0-Rust-macOS-arm64.zip` |

Both are on the [Releases](../../releases) page. The app is ad hoc signed, not notarised: the first time, right-click **Aviator.app** and choose **Open** (or allow it in **System Settings › Privacy & Security**).

## What's New in v2.15

- **A chase view**: press `C` in Hi-Res for a picture of your Spitfire from behind, in the corner of the canopy. On a controller it is the D-pad's left, and it is in the View menu too. The game remembers whether you had it on.
- **The aircraft is a full 3D model**: its wheels swing up and down, the propeller turns, it sits on its tail when slow on the ground, and it casts a shadow.
- **The sky and ground stay in the picture** in Hi-Res when you point nearly straight up or down, where they used to go black.

Flying is unchanged.

## What Was New in v2.14

- **Solid scenery in Hi-Res**: Acornsville and the suspension bridge have been rebuilt as 3D models, lit and shadowed, and the hills and trees are solid too in place of wire outlines.
- **A smooth river and lake**: the water has curved banks and flows under the bridge.
- **Every tree and hill is there**, in both displays, and drawn from as far off as in the original. Before, only one of each kind appeared.
- **The side views are the right way round**: the left and right windows had been swapped.
- **A new title page**: the app opens on it, over a flight that flies itself. `Space`, `F1` or the controller's `A` / `Cross` takes you to the runway, `F6` lists the controls and `F8` is a short briefing.
- **Starting a flight no longer fires the guns**, which on the runway set off The Theme.
- **A clear gunsight**, with no square plate behind it.

## What Was New in v2.13

- **The window matches the other games in the series**: it opens at the same size, larger on a big screen, keeps its shape and stops shrinking at 640 × 520.
- **The game remembers your display**: it starts in the BBC picture the first time, then in whichever you last chose with `F12`.
- **Black bars** beside the picture in full screen, in place of dark grey ones.

Flying is unchanged.

## What Was New in v2.12

- **Losing the controller pauses the flight**, and a message says when it has reconnected; `P` carries on.
- **Low-battery warning** for the controller.
- **A Game menu** with Pause / Resume (`Cmd+P`) and Return to Title.
- **New app icon**, keeping the horizon dial.

## What Was New in v2.11

- **Restyled function-key strip**, to match the other games in the series (Manic Miner, Sentinel): red bevelled keys with rounded corners on a dark bar, the key name in cream, its title in white and its setting in yellow. **F12** is blue while Hi-Res is on. Flying is unchanged.

## What Was New in v2.1

- **Rebuilt Hi-Res Spitfire Mk.II Cockpit & 3D World**: brushed gunmetal & stitched leather glare-shield fascia, blind-flying Six-Pack with sky/earth Artificial Horizon, rotating compass rose, 3D throttle quadrant, graduated atmospheric sky, green English countryside, charcoal tarmac Runway 36, filled cerulean Lake & River, solid 3D Acornsville (Town Hall, Clock Tower & High Street), solid 3D Suspension Bridge, and solid hills and trees.
- **Fixed 6DOF Yaw Stability & Flight Handling**: corrected the inverted yaw rotation matrix sign that caused runaway flat spins and stalls, smoothed hands-off cruise trim, and added high-speed control stiffening.
- **Heading-Up Tactical Radar & NAV Aid**: both Hi-Res and BBC Mode 5 radars now rotate relative to aircraft heading (with `RWY`, `BRG`, `TWN` markers, rotating `N/E/S/W` ring, and a top-right `NAV` compass bearing & distance HUD).
- **Controller & BBC Polish**: `LT`/`L2` closes throttle symmetrically with `RT`/`R2`, `RB`/`R1` fires guns, `D-pad right` toggles flaps; BBC Mode 5 wraps long startup/controller/score banners cleanly inside 160 px; fixed the Suspension Bridge and Acornsville High Street skill zones.

## What's New in v2.0

- **Native Swift App**: one 868 KB app with no Python or Rust runtime; starts instantly, keeps its shape as the window is resized (`Cmd+Ctrl+F` for full screen), and remembers your best score in `~/Library/Application Support/Aviator/`.
- **Proven Against v1.0**: the flight model, the BBC screen and the sounds were checked frame for frame against the Rust version with a scripted 1,500-frame flight.
- **Fixes from v1.0**:
  - **The Theme ran about 5× too fast at 60 fps** — Acornsville fell about 23 seconds after the aliens appeared. The aliens now keep the original 12.5 fps pace (about 1 minute 50 seconds) at either frame rate.
  - **The Theme can be called off**: `F8`, its strip button or the right-stick click now switch it off as well as on.
  - **Controller stick sensitivity**: Low / Medium (default) / High (the v1.0 feel), changed with `Shift+F7` or the View menu and remembered between games.
  - **Smoother Hi-Res engine sound**, and the engine note now fades between RPM steps instead of clicking.
  - Corrected key labels on the title page and function-key strip; Hi-Res banners no longer overlap the mode label; `P` resumes from pause; the engine is silent while paused; the `Space` that restarts a flight no longer fires the guns.

## Key Features

- **Two Display Modes (`F12`)**:
  - **BBC Mode 5**: the 160×256 split screen of the original — wireframe canopy view above, the decoded dashboard below — with CRT scanlines and **Classic / Green / Amber** phosphor (`O`).
  - **Hi-Res Cockpit**: a 1024×768 Spitfire Mk.II cockpit with a graduated atmospheric sky, green countryside, asphalt Runway 36 tarmac, a solid 3D Acornsville and suspension bridge, hills and trees, a smooth river and lake, a blind-flying Six-Pack with sky/earth Artificial Horizon, rotating compass rose, VSI, turn & slip, 3D throttle lever, control-position monitor, fuel/RPM bars, and a 25-mile tactical radar.
- **Chase View (`C`, Hi-Res only)**: a picture in the corner of the canopy from a camera that flies behind the Spitfire. The aircraft is a full 3D model: its wheels go up and down, it sits on its tail when slow on the ground, and it casts a shadow. It is off until you ask for it, and the game remembers your choice. The flaps, rudder and other control surfaces don't move.
- **The Flight Model**: six degrees of freedom, air density falling with height, stalls with a wing drop, undercarriage and flaps drag, high-g warning, brakes, and refuelling when parked on the runway.
- **Skill Scoring**: under the suspension bridge (+250), down Acornsville High Street (+200), a runway landing after climbing above 512 ft (+150), or a landing in a field (+50).
- **The Theme**: fire your guns while parked on the runway (engine off, brakes on) and eight aliens land, feed and grow, then fly at Acornsville. Shoot them all for a wave bonus; each new wave is faster.
- **Timing (`F11`)**: the authentic 12.5 fps of the BBC Micro, or smooth 60 fps.
- **Sound**: synthesised Merlin engine (separate BBC and Hi-Res voices), twin .303 guns, crash, stall and high-g warnings, touchdown and score chimes.
- **Controllers**: Xbox and PlayStation (DualShock 4 / DualSense) controllers, with rumble.

## Controls

- **Pitch**: `L` / `↑` nose down, `,` `.` / `↓` nose up
- **Roll**: `S` / `←` left, `D` / `→` right
- **Rudder**: `A` left, `;` `'` `=` right, `Shift+W` centre
- **Throttle**: `E` open, `W` close
- **Engine / Gear / Flaps / Brakes**: `T` / `U` / `F` / `B`
- **Fire Guns**: `Space` or `Return`
- **View (forward, left, right, rear)**: `Tab` · **Gunsight on/off**: `G` · **Chase view on/off (Hi-Res)**: `C`
- **Pause**: `P` or `F9` · **Restart**: `R` or `F10` · **Title page**: `Esc`
- **On the title page**: `Space`, `Return` or `F1` starts a flight, `F6` controls, `F8` briefing
- **Display**: `F12` BBC / Hi-Res, `O` phosphor colour, `F11` 12.5 / 60 fps, `Cmd+Ctrl+F` full screen
- **Function-key strip**: every `F1`–`F12` action can also be clicked on the strip under the screen. `F7` turns the controller on or off; `Shift+F7` changes stick sensitivity.
- **Controllers (Xbox / PlayStation)**:
  - Left stick: pitch and roll · Right stick: rudder
  - `RT` / `R2`: throttle open · `LT` / `L2`: throttle close · D-pad up / down: throttle open / close
  - `RB` / `R1`: fire guns
  - `A` / `Cross`: gear · `B` / `Circle`: view · `X` / `Square`: centre rudder · `Y` / `Triangle`: engine
  - `LB` / `L1`: brakes · D-pad right: flaps · D-pad left: chase view
  - Left-stick click: gunsight · Right-stick click: The Theme
  - `Menu` / `Options`: pause · `View` / `Create` / touchpad: restart

## Taking Off

1. Press `Space` on the title page. You start on Runway 36 facing north: engine off, brakes on, gear down.
2. `T` starts the engine, `B` releases the brakes, hold `E` to open the throttle.
3. At about 90–100 mph on the ASI, ease the nose up with `,` (or pull back on the left stick).
4. Once climbing, `U` raises the gear.

Press `Space` before starting the engine and you start **The Theme** instead.

## Known Issues

v2.0 fixes the worst of v1.0, but Aviator still needs more work:

- The Hi-Res engine sound is a first attempt and still needs tuning.
- The v1.0 Python and Rust downloads still have the fast-Theme bug.

## User Guide

The illustrated user guide, `Aviator_UserGuide.pdf`, is packed beside the app in the release downloads (from the next release on).

It is built from `docs/guide/Aviator_UserGuide.md` by `python3 docs/guide/build_guide.py` (it needs `wordcraft-cli`, and Swift to check the page layout). Edit the Markdown, not the PDF: the PDF is not kept in the repository, and `./package_release.sh` rebuilds it.

## Building & Testing

```zsh
./run_tests.sh
./bundle_app.sh
open ~/Developer/Builds/Aviator/Aviator.app
```

Everything is built outside the repository, in `~/Developer/Builds/Aviator/` (set `AVIATOR_BUILD_DIR` to change it), so nothing is built inside iCloud Drive. `./package_release.sh 2.15` builds the release `.dmg` and `.zip` in `dist/` there. `AviatorApp --snapshot <dir>` renders the gallery screenshots above, and `AviatorApp --trace` prints the scripted flight used to check the Swift version against Rust.

The v1.0 Python and Rust source is kept at the [`v1.0`](../../tree/v1.0) tag.

## Project Structure

| Path | What |
|---|---|
| `Sources/AviatorCore/` | The game: flight model (`FlightModel.swift`), world (`WorldData.swift`), BBC screen, dashboard and font (`BBCRenderer.swift`, `DashboardROM.swift`, `BBCFont.swift`), sound (`SoundSynth.swift`), the session (`Session.swift`) and the scripted trace (`Trace.swift`) |
| `Sources/AviatorApp/` | The Mac app: window, Hi-Res view, input, audio and `--snapshot` |
| `Sources/AviatorApp/Resources/` | The Hi-Res bridge, town and Spitfire |
| `Web/` | The web version: how it is built, and the few files it adds |
| `Blender/` | The models of the bridge, town and Spitfire, and the scripts that build and export them |
| `Tests/AviatorCoreTests/` | The tests |
| `assets/` | The app icon |
| `docs/` | The gallery pictures, and `guide/` (the user guide's source) |
| `bundle_app.sh`, `run_tests.sh`, `package_release.sh` | Build the app, run the tests, make the release downloads |
