---
title: Aviator
subtitle: macOS Native Edition, version 2.11
cover: ../04_bbc_climb.png
cover_alt: Climbing out over the suspension bridge, BBC Mode 5
palette: 1F3B5C 3C6E9F E4EDF6
---

A native macOS recreation of Geoff Crammond’s 1983 BBC Micro flight simulator Aviator, built in Swift with AppKit, AVFoundation, GameController and CoreHaptics — zero external dependencies.

You fly a Supermarine Spitfire Mk II from Runway 36 over Acornsville, score points for daring low flying, and defend the town in The Theme, the alien invasion hidden in the original game. Play on an authentic BBC Mode 5 split screen with CRT scanlines, or switch at any time to a Hi-Res vector cockpit.

# Background

## The Original Game

*Aviator* was written by **Geoff Crammond** and published by **Acornsoft** in 1983 for the BBC Micro Model B. It was one of the first home-computer flight simulators to model an aircraft properly in three dimensions, with real lift, drag, stalls and inertia, and it drew its world as wireframe lines on the BBC’s Mode 5 screen. Crammond went on to write *Revs*, *The Sentinel* and the *Grand Prix* series.

The aircraft is a Spitfire Mk II with a Rolls-Royce Merlin XII engine. The world holds an airfield, the town of Acornsville, a lake, a river with a suspension bridge, hills, trees and fields.

## The Theme

Hidden in the original was a second game. Fire your guns while parked on the runway with the engine off and the brakes on, and **The Theme** begins: eight aliens land around the countryside, feed on the fields and grow, then take off one by one and fly at Acornsville. Shoot them all down before one reaches the town.

## This Edition

This version is a reconstruction based on Mark Moxon’s fully documented disassembly of the original 6502 code (aviator.bbcelite.com). The cockpit graphic in BBC mode is decoded from the original 3,840-byte dashboard data. Earlier Python and Rust versions were released as v1.0; v2.0 is a native Mac app, checked frame for frame against the Rust version, with a number of fixes.

\pagebreak

# Gallery

| ![Title Screen](../00_title.png) | ![On Runway 36 (BBC Mode 5)](../01_bbc_runway.png) | ![On Runway 36 (Hi-Res)](../02_hires_runway.png) |
|---|---|---|

| ![Climbing Out (Hi-Res)](../03_hires_climb.png) | ![Climbing Out (BBC Mode 5)](../04_bbc_climb.png) | ![Green Phosphor](../05_bbc_green.png) |
|---|---|---|

| ![Amber Phosphor](../06_bbc_amber.png) | ![The Theme: Aliens on the Radar](../07_hires_theme.png) | ![Crash](../08_crash.png) |
|---|---|---|

# Getting Started

## Installing
1. Download **Aviator-v2.11-macOS-arm64.dmg** (or the **.zip**) from the GitHub Releases page.
2. Open the .dmg and drag **Aviator** onto **Applications**.
3. The app is signed for this Mac but not notarised by Apple. The first time, **right-click Aviator and choose Open**, then confirm. If macOS still refuses, open **System Settings › Privacy & Security** and click **Open Anyway**.

Aviator needs macOS 14 (Sonoma) or later on an Apple Silicon Mac.

## The Screen

The window shows the game screen with the **function-key strip** underneath. The strip shows what each of F1–F12 does and its current setting (in yellow); every button can be clicked with the mouse as well as pressed on the keyboard. **F12** turns blue while Hi-Res is on. Resize the window freely — the picture keeps its shape — or press **Cmd+Ctrl+F** for full screen.

The app opens on the runway, ready to fly. **Esc** shows the title page with a summary of the controls, and **Space** or **Return** returns to the cockpit.

![The title page](../00_title.png)

# Controls

## Keyboard

| Action                           | Keys                    |
|---|---|
| Nose down                        | L or ↑                  |
| Nose up                          | , . or ↓                |
| Roll left / right                | S / D, or ← / →         |
| Rudder left / right              | A / ; ' =               |
| Centre the rudder                | Shift+W                 |
| Throttle open / close            | E / W                   |
| Engine on / off                  | T (or F2)               |
| Undercarriage up / down          | U (or F3)               |
| Flaps                            | F (or F4)               |
| Brakes                           | B (or F5)               |
| Fire guns                        | Space or Return (or F6) |
| View: forward, left, right, rear | Tab (or F1)             |
| Gunsight on / off                | G                       |
| Pause / resume                   | P (or F9)               |
| Restart the flight               | R (or F10)              |
| Title page                       | Esc                     |

The pitch keys follow flight-sim convention: like a real control column, pushing forward (L or ↑) lowers the nose.

## Function Keys and Settings

| Key      | Does                                              |
|---|---|
| F1       | Cycle the view                                    |
| F2 – F6  | Engine, gear, flaps, brakes, fire                 |
| F7       | Turn the controller on or off                     |
| Shift+F7 | Controller stick sensitivity: Low, Medium, High   |
| F8       | Start or stop The Theme                           |
| F9       | Pause                                             |
| F10      | Restart                                           |
| F11      | Timing: authentic 12.5 fps or smooth 60 fps       |
| F12      | Display: BBC Mode 5 or Hi-Res                     |
| O        | Phosphor colour (BBC mode): Classic, Green, Amber |

The **View** menu also has the display, phosphor, stick sensitivity and full-screen options. On a Mac keyboard the F-keys may need the **fn** key held down, unless **Use F1, F2, etc. keys as standard function keys** is turned on in **System Settings › Keyboard**.

## Xbox and PlayStation Controllers

Connect a controller by Bluetooth or USB before or during play; a banner confirms it.

| Control                  | Action                               |
|---|---|
| Left stick               | Pitch and roll                       |
| Right stick              | Rudder                               |
| RT / R2                  | Throttle open (analogue)             |
| LT / L2                  | Throttle close (analogue)            |
| D-pad up / down          | Throttle open / close                |
| D-pad right              | Flaps                                |
| RB / R1                  | Fire guns                            |
| A / Cross                | Undercarriage                        |
| B / Circle               | Cycle the view                       |
| X / Square               | Centre the rudder                    |
| Y / Triangle             | Engine on / off                      |
| LB / L1                  | Brakes                               |
| Left-stick click         | Gunsight on / off                    |
| Right-stick click        | Start or stop The Theme              |
| Menu / Options           | Pause                                |
| View / Create / touchpad | Restart                              |

The controller rumbles when the guns fire, on touchdown, when stalling and when you crash.

**Stick sensitivity.** If the aircraft reacts too sharply, press Shift+F7 (or use the View menu) to change the sensitivity. **Medium**, the default, softens the centre of the stick so small movements make small corrections; **Low** is gentler still; **High** is the original v1.0 response. The setting is remembered.

# Flying the Spitfire

## The Instruments

![The Hi-Res cockpit on the runway](../02_hires_runway.png)

From left to right across the dashboard:
- **Throttle** — the tall bar on the far left.
- **ASI** (airspeed, top) and **altimeter** (below it) — the altimeter’s long hand shows hundreds of feet and the short hand thousands.
- **Artificial horizon** (top) and **compass** (below).
- **Controls box** — the dot shows the position of the control column, the bar beneath shows the rudder.
- **VSI** (rate of climb, top) and **turn and slip** indicator (below).
- **Fuel**, the heading-up **radar** (with `RWY`, `BRG`, `TWN`, rotating N/E/S/W bearings, and aliens), and the lamps **U** (gear down), **F** (flaps down), **B** (brakes on) and **T** (The Theme running). Hi-Res mode also shows top-right `NAV` compass bearings and distances.

The BBC Mode 5 screen has the same instruments in the original layout.

## Taking Off
1. You start on Runway 36, facing north, with the engine off, the brakes on and the gear down.
2. Press **T** to start the engine and **B** to release the brakes.
3. Hold **E** to open the throttle. Keep straight with the rudder.
4. At about **90–100 mph** on the ASI, ease the nose up with **,** (or pull back gently on the left stick).
5. Once you are climbing, press **U** to raise the undercarriage.

Do not press **Space** before starting the engine: firing the guns while parked starts The Theme.

## Climbing, Turning and Stalling

Climb at about 140–160 mph. To turn, roll into a gentle bank with **S** or **D** and hold the nose up a little.

If the airspeed falls too low for the angle you are flying at, the wing **stalls**: a warning sounds, “STALL” flashes, and one wing drops. To recover, lower the nose, open the throttle and level the wings once the speed builds. Pulling too hard also brings a **HIGH G** warning.

## Landing
1. Line up with the runway, heading north.
2. Close the throttle to below 160 mph, lower the gear (**U**) and the flaps (**F**).
3. Descend gently — under about 1,000 ft per minute on the VSI.
4. Flare just above the runway and touch down, then apply the brakes (**B**).

Landing with the gear up, too fast or too steeply is a crash. Park on the runway with the engine off and brakes on, and the fuel tank refills.

![A belly landing — the gear was up](../08_crash.png)

## Scoring

| Feat                                           | Points       |
|---|---|
| Fly under the suspension bridge                | 250          |
| Fly low down Acornsville High Street           | 200          |
| Land on the runway after climbing above 512 ft | 150          |
| Land in a field                                | 50           |
| Shoot down an alien                            | 100 to 1,000 |
| Clear a whole wave of aliens                   | 500 bonus    |

Your best score is kept as the **Station Record** on the title page.

# The Theme

![Aliens on the radar](../07_hires_theme.png)

1. Park on the runway with the engine off and the brakes on, and fire the guns (**Space**), or press **F8** at any time.
2. Eight aliens appear as red blips on the radar. They land, feed and grow in size, then take off one at a time and head for Acornsville.
3. Take off, find them with the radar and shoot them down. Aliens are worth more as they grow, and most of all in flight. Each explosion throws out a shockwave that buffets the aircraft if you are close.
4. Shoot all eight for a 500-point bonus; the next wave starts at once and is faster.
5. If an alien reaches Acornsville the game ends with **TOO LATE!** Press **Space** or **F10** to fly again.

Press **F8** again to call The Theme off.

From the moment The Theme starts, you have a little under two minutes before the first alien reaches the town, at either frame rate.

# Display and Sound

## BBC Mode 5 and Hi-Res

**F12** switches between the two displays during play.
- **BBC Mode 5** reproduces the original 160×256 screen: wireframe canopy view above, the original dashboard below, drawn with CRT scanlines. **O** changes the phosphor colour between **Classic**, **Green** (like a P31 monitor) and **Amber**.
- **Hi-Res** redraws everything at 1024×768 inside a Spitfire Mk II cockpit with round dials, a rolling sky/earth artificial horizon, graduated sky, countryside terrain, tarmac runway, solid 3D Acornsville and Suspension Bridge, filled Lake & River, top-right `NAV` aid, and a heading-up radar scope.

| ![BBC Mode 5](../04_bbc_climb.png) | ![Green Phosphor](../05_bbc_green.png) | ![Amber Phosphor](../06_bbc_amber.png) |
|---|---|---|

## Timing

**F11** switches between the BBC Micro’s authentic **12.5 frames a second** and smooth **60 frames a second**. The aircraft flies at the same speed either way.

## Sound

The Merlin engine note follows the throttle, with separate BBC-style and Hi-Res voices that change with the display. There are sounds for the guns, explosions, crashes, touchdown, the stall and high-g warnings, and a chime for points. The engine falls silent while the game is paused.

# Records and Settings
- The best score is saved in `~/Library/Application Support/Aviator/aviator_records.json`.
- The stick sensitivity is remembered by the app.
- Display, phosphor and timing choices start fresh each time.

# What’s New in v2.11
- **Restyled function-key strip**, matching the other games in the series: red bevelled keys, the setting in yellow, and **F12** in blue while Hi-Res is on. Flying is unchanged.

# What Was New in v2.1
- **Spitfire Mk II Hi-Res Cockpit & 3D World**: graduated sky, green countryside, asphalt Runway 36, filled Lake & River, and solid 3D Acornsville and Suspension Bridge landmarks.
- **Stable 6DOF Flight Handling**: fixed the inverted yaw rotation sign causing flat spins and stalls, smoothed cruise trim, and added high-speed control stiffening.
- **Heading-Up Radar & NAV Aid**: heading-up rotation on both Hi-Res and BBC radars (`RWY`, `BRG`, `TWN`) plus a top-right `NAV` bearing/distance display.
- **Controller & BBC Polish**: `LT`/`L2` closes throttle, `RB`/`R1` fires guns, `D-pad right` toggles flaps; BBC banners wrap cleanly inside 160 px; fixed the Bridge and Acornsville skill zones.

# What’s New in v2.0
- **Native Mac app** in place of the v1.0 Python and Rust versions: one small app, no runtime to install.
- **The Theme** now runs at the original pace at 60 fps (in v1.0 the town fell about 23 seconds after the aliens appeared), and **F8** can switch it off as well as on.
- **Controller stick sensitivity** settings (Low / Medium / High).
- **Smoother Hi-Res engine sound**, with no clicks as the throttle moves.
- Corrected key labels on the title page and function-key strip; tidier Hi-Res banners; **P** resumes from pause; the engine is silent while paused; the **Space** that restarts a flight no longer fires the guns.

# Known Issues
- The Hi-Res engine sound is a first attempt and will be tuned further.
