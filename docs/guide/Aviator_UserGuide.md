---
title: Aviator
subtitle: macOS Native Edition — Version 2.15
cover: ../03_hires_climb.png
cover_alt: Climbing out in Hi-Res mode
palette: 1F3B5C 3C6E9F E4EDF6
---

A native macOS recreation of Geoff Crammond’s 1983 BBC Micro flight simulator **Aviator**, built in Swift with AppKit, AVFoundation, GameController, and CoreHaptics — zero external dependencies.

You fly a Supermarine Spitfire Mk II from Runway 36 over Acornsville, score points for daring low flying, and defend the town in **The Theme**, the alien invasion hidden in the original game. Switch at any time (**F12**) between the modern **Hi-Res** vector cockpit and the authentic **1983 BBC Mode 5** split screen with CRT scanlines.

# Background

## The Original Game

*Aviator* was written by **Geoff Crammond** and published by **Acornsoft** in 1983 for the BBC Micro Model B. It was one of the first home-computer flight simulators to model an aircraft properly in three dimensions, with real lift, drag, stalls, and inertia, drawing its world as wireframe lines on the BBC’s Mode 5 screen. Crammond went on to write *Revs*, *The Sentinel*, and the *Grand Prix* series.

The aircraft is a Spitfire Mk II with a Rolls-Royce Merlin XII engine. The world holds an airfield, the town of Acornsville, a lake, a river with a suspension bridge, hills, trees, and fields.

## The Theme

Hidden in the original was a second game. Fire your guns while parked on the runway with the engine off and the brakes on (or press **F8**), and **The Theme** begins: eight aliens land around the countryside, feed on the fields and grow, then take off one by one and fly at Acornsville. Shoot them all down before one reaches the town.

## This Edition

This macOS Native Edition is reconstructed from Mark Moxon’s documented disassembly of the original 6502 code (`aviator.bbcelite.com`), with the BBC Mode 5 dashboard decoded directly from the original cockpit data. Alongside the authentic **12.5 fps** BBC Micro mode, it adds a **Hi-Res Spitfire Mk II cockpit** with graduated sky, countryside with solid hills and trees, a smooth-banked river and lake, asphalt Runway 36, a solid 3D Acornsville and suspension bridge, heading-up radar (`RWY`, `BRG`, `TWN`), top-right `NAV` compass bearings and distances, smooth **60 fps** timing, and full game controller support with rumble and adjustable stick sensitivity.

\pagebreak

# Gallery

| ![Title Page (BBC Mode 5)](../00_title.png) | ![On Runway 36 (BBC Mode 5)](../01_bbc_runway.png) | ![On Runway 36 (Hi-Res)](../02_hires_runway.png) |
|---|---|---|

| ![Climbing Out (Hi-Res)](../03_hires_climb.png) | ![Climbing Out (BBC Mode 5)](../04_bbc_climb.png) | ![Green Phosphor](../05_bbc_green.png) |
|---|---|---|

| ![Amber Phosphor](../06_bbc_amber.png) | ![The Theme: Aliens on the Radar](../07_hires_theme.png) | ![Crash](../08_crash.png) |
|---|---|---|

| ![Acornsville (Hi-Res)](../09_hires_acornsville.png) | ![The Suspension Bridge (Hi-Res)](../10_hires_bridge.png) | ![Title Page (Hi-Res)](../11_hires_title.png) |
|---|---|---|

# Playing Aviator

## The Instruments

![The Hi-Res cockpit on the runway](../02_hires_runway.png)

From left to right across the dashboard:

- **Throttle:** the tall bar on the far left.
- **ASI** (airspeed, top) and **altimeter** (below it) — the altimeter’s long hand shows hundreds of feet and the short hand thousands.
- **Artificial horizon** (top) and **compass** (below).
- **Controls box:** the dot shows the position of the control column; the bar beneath shows the rudder.
- **VSI** (rate of climb, top) and **turn and slip** indicator (below).
- **Fuel**, the heading-up **radar** (with `RWY`, `BRG`, `TWN`, rotating N/E/S/W bearings, and aliens), and the lamps **U** (gear down), **F** (flaps down), **B** (brakes on), and **T** (The Theme running). Hi-Res mode also shows top-right `NAV` compass bearings and distances.

The BBC Mode 5 screen has the same instruments in the original layout.

## Taking Off

1. Press **Space** or **F1** on the title page. You start on Runway 36, facing north, with the engine off, the brakes on, and the gear down.
2. Press **T** to start the engine and **B** to release the brakes.
3. Hold **E** to open the throttle. Keep straight with the rudder.
4. At about **90–100 mph** on the ASI, ease the nose up with **,** (or pull back gently on the left stick).
5. Once you are climbing, press **U** to raise the undercarriage.

Do not press **Space** before starting the engine: firing the guns while parked starts **The Theme**.

## Climbing, Turning, and Stalling

Climb at about 140–160 mph. To turn, roll into a gentle bank with **S** or **D** and hold the nose up a little.

If the airspeed falls too low for the angle you are flying at, the wing **stalls**: a warning sounds, “STALL” flashes, and one wing drops. To recover, lower the nose, open the throttle, and level the wings once the speed builds. Pulling too hard also brings a **HIGH G** warning.

## Landing

1. Line up with the runway, heading north.
2. Close the throttle to below 160 mph, lower the gear (**U**) and the flaps (**F**).
3. Descend gently — under about 1,000 ft per minute on the VSI.
4. Flare just above the runway and touch down, then apply the brakes (**B**).

Landing with the gear up, too fast, or too steeply is a crash. Park on the runway with the engine off and brakes on, and the fuel tank refills.

![A belly landing — the gear was up](../08_crash.png)

## Scoring

| Feat | Points |
|---|---|
| Fly under the suspension bridge | 250 |
| Fly low down Acornsville High Street | 200 |
| Land on the runway after climbing above 512 ft | 150 |
| Land in a field | 50 |
| Shoot down an alien | 100 to 1,000 |
| Clear a whole wave of aliens | 500 bonus |

Your best score is kept as the **Station Record** on the title page.

## The Theme

![Aliens on the radar](../07_hires_theme.png)

1. Park on the runway with the engine off and the brakes on, and fire the guns (**Space**), or press **F8** at any time.
2. Eight aliens appear as red blips on the radar. They land, feed and grow in size, then take off one at a time and head for Acornsville.
3. Take off, find them with the radar, and shoot them down. Aliens are worth more as they grow, and most of all in flight. Each explosion throws out a shockwave that buffets the aircraft if you are close.
4. Shoot all eight for a 500-point bonus; the next wave starts at once and is faster.
5. If an alien reaches Acornsville the game ends with **TOO LATE!** Press **Space** or **F10** to fly again.

Press **F8** again to call The Theme off. From the moment The Theme starts, you have a little under two minutes before the first alien reaches the town, at either frame rate.

\pagebreak

# The Screen & Function Keys

The window shows the game screen with the **red bevelled function-key strip** underneath. Each key displays what it does and its current setting in yellow (**F12** turns blue while Hi-Res is on); every button can be clicked with the mouse as well as pressed on the keyboard. Resize the window freely — the picture keeps its shape — or press **⌘⌃F** for full screen.

The app opens on the title page, over a flight that flies itself. Press **Space**, **Return** or **F1** to go to the runway (or **A / Cross** or **Menu / Options** on a controller). **F6** lists the controls and **F8** is a short briefing; the same key or **Esc** closes them. During a flight, **Esc** goes back to the title page, and **Esc** again returns to the flight you left; **Space** or **F1** starts a new one.

| ![The title page in Hi-Res](../11_hires_title.png) | ![The controls page (F6)](../13_controls.png) |
|---|---|

\pagebreak

## Function Keys

| Key | What It Does |
|---|---|
| F1 | Cycle the view (forward, left, right, rear) |
| F2 | Engine on / off |
| F3 | Undercarriage up / down |
| F4 | Flaps up / down |
| F5 | Brakes on / off |
| F6 | Fire guns |
| F7 | Fly with the keyboard or a controller |
| Shift+F7 | Controller stick sensitivity: Low, Medium, High |
| F8 | Start or stop The Theme |
| F9 | Pause / resume |
| F10 | Restart the flight |
| F11 | Timing: authentic 12.5 fps or smooth 60 fps |
| F12 | Display: BBC Mode 5 or Hi-Res |

On the title page **F1** starts a flight, **F6** opens the controls and **F8** the briefing. **F7**, **F11** and **F12** work as in flight, and the other keys are dimmed.

The **View** menu also has the display, chase view, phosphor, stick sensitivity, and full-screen options. On a Mac keyboard the F-keys may need the **fn** key held down, unless **Use F1, F2, etc. keys as standard function keys** is turned on in **System Settings › Keyboard**.

## The Chase View

In Hi-Res, press **C** for a picture of your Spitfire from behind, in the corner of the canopy, and **C** again to hide it. The game remembers whether you had it on. The BBC display has no chase view.

| ![The chase view on the runway](../15_chase_runway.png) | ![The chase view in a turn](../16_chase_turn.png) |
|---|---|

# Controls & Game Controllers

## Keyboard

The pitch keys follow flight-sim convention: like a real control column, pushing forward (**L** or **↑**) lowers the nose.

| Action | Keys |
|---|---|
| Nose down | L or ↑ |
| Nose up | , . or ↓ |
| Roll left / right | S / D, or ← / → |
| Rudder left / right | A / ; ' = |
| Centre the rudder | Shift+W |
| Throttle open / close | E / W |
| Engine on / off | T (or F2) |
| Undercarriage up / down | U (or F3) |
| Flaps | F (or F4) |
| Brakes | B (or F5) |
| Fire guns | Space or Return (or F6) |
| View: forward, left, right, rear | Tab (or F1) |
| Gunsight on / off | G |
| Chase view on / off (Hi-Res) | C |
| Phosphor colour (BBC mode) | O (Classic, Green, Amber) |
| Pause / resume | P (or F9) |
| Restart the flight | R (or F10) |
| Title page | Esc |

## Xbox and PlayStation Controllers

Connect a DualSense or Xbox controller by Bluetooth or USB before or during play; a banner confirms it. Use **F7** to turn controller input on or off. If a controller disconnects mid-flight, the game pauses and switches to the keyboard; press **P** to carry on.

| Control | Action |
|---|---|
| Left stick | Pitch and roll |
| Right stick | Rudder |
| RT / R2 | Throttle open (analogue) |
| LT / L2 | Throttle close (analogue) |
| D-pad up / down | Throttle open / close |
| D-pad right | Flaps |
| D-pad left | Chase view on / off (Hi-Res) |
| RB / R1 | Fire guns |
| A / Cross | Undercarriage |
| B / Circle | Cycle the view |
| X / Square | Centre the rudder |
| Y / Triangle | Engine on / off |
| LB / L1 | Brakes |
| Left-stick click | Gunsight on / off |
| Right-stick click | Start or stop The Theme |
| Menu / Options | Pause |
| View / Create / Touchpad | Restart |

The controller rumbles when the guns fire, on touchdown, when stalling, and when you crash.

**Stick sensitivity:** If the aircraft reacts too sharply, press **Shift+F7** (or use the **View** menu) to switch between **Low**, **Medium** (default, softened around the centre), and **High**. The setting is remembered between launches.

# Display, Audio & Saves

## BBC Mode 5 and Hi-Res

**F12** switches between the two displays during play. The first time you play, the game starts in the BBC picture; after that it starts in whichever you used last:

- **BBC Mode 5** reproduces the original 160 × 256 screen: wireframe canopy view above and the original dashboard below, drawn with CRT scanlines. Press **O** to cycle **Classic**, **Green** (P31 monitor), and **Amber** phosphor colours.
- **Hi-Res** redraws everything at 1024 × 768 inside a Spitfire Mk II cockpit with round dials, a rolling sky/earth artificial horizon, graduated sky, countryside terrain, tarmac runway, solid 3D Acornsville, suspension bridge, hills and trees, a smooth lake and river, top-right `NAV` aid, and a heading-up radar scope.

| ![BBC Mode 5](../04_bbc_climb.png) | ![Green Phosphor](../05_bbc_green.png) | ![Amber Phosphor](../06_bbc_amber.png) |
|---|---|---|

## Timing & Sound

- **Timing (F11):** Switch between the BBC Micro’s authentic **12.5 frames a second** and smooth **60 frames a second**. The aircraft flies at the same speed either way.
- **Sound:** The Merlin engine note follows the throttle, with separate BBC-style and Hi-Res voices that change with the display. There are sounds for the guns, explosions, crashes, touchdown, stall and high-g warnings, and point chimes. The engine falls silent while paused.

## Saved Records & Settings

- Your best score (Station Record) is saved in `~/Library/Application Support/Aviator/aviator_records.json`.
- The display, the chase view and the stick sensitivity are remembered between launches. Phosphor and timing choices start fresh each time.

# Credits

- **Original game:** *Aviator* (1983) by **Geoff Crammond**, published by **Acornsoft**.
- **Reference / Disassembly:** Mark Moxon’s documented 6502 disassembly (`aviator.bbcelite.com`).
- **macOS Edition:** Native Swift, AppKit, AVFoundation, GameController, and CoreHaptics build with zero external dependencies.
