# Acornsoft AVIATOR (1983 BBC Model B Edition) — Native Rust Port

A standalone, native Rust port of Geoff Crammond's legendary 1983 flight simulation **Acornsoft AVIATOR** for the BBC Model B Microcomputer.

Features zero external runtime dependencies on macOS, using `eframe 0.36`, OpenGL, and an Objective-C bridge directly accessing Apple's `AVFAudio`, `GameController`, and `CoreHaptics` frameworks.

---

## Key Features

- **Dual Graphics Modes (`F12` Toggle)**:
  - **Authentic 1983 BBC Model B Mode 5 (160×256)**: 4-colour double-buffered display with `DASHBD.bin` cockpit ROM unpacking, live analog dials (compass, altimeter, airspeed, vertical speed, turn & slip coordinator, artificial horizon), joystick crosshairs, 25-mile radar scope, status lamps, CRT scanlines, and selectable phosphor monitor tints (`CLASSIC`, `GREEN P31`, `AMBER P20`).
  - **Native Hi-Res Vector Mode (1024×768)**: Crisp anti-aliased OpenGL 3D wireframe vectors, high-precision glass cockpit dashboard with dual-hand altimeter, cardinal compass, center control console, illuminated reflector gunsight, and macOS system **Menlo Bold** monospace typography.
- **Geoff Crammond 6DOF Aerodynamic Engine**:
  - Faithful port of the original MOS 6502 assembly physics: dynamic air density, lift and drag scaling factors, undercarriage suspension springs, split flaps, pneumatic wheel brakes, stall inception with asymmetric wing drop, high G-force monitoring, and runway tailwheel steering.
- **Weapons & The Theme (Alien Invasion Defense)**:
  - Twin Browning .303 machine guns with high-velocity tracers and muzzle offsets.
  - Authentic alien invasion defense: dormant crop-feeding aliens that grow, double in size, and launch toward Acornsville.
- **Procedural Audio Synthesiser**:
  - Dual-mode Rolls-Royce Merlin XII Spitfire engine audio across 32 RPM bands (authentic SN76489 square/LFSR waves in BBC Mode, and deep multi-harmonic acoustic V12 in Hi-Res Mode).
  - Procedural gunfire, alien explosion chirp, crash crunch, stall warning horn, high G-force alarm, and touchdown tire squeal.
- **Universal Controls**:
  - Native Bluetooth & USB-C support for Xbox Wireless Controller and Sony PS5 DualSense / DualShock 4 with analog flight stick precision, analog triggers, and haptic force feedback.
  - Complete 1983 BBC Micro keyboard control layout.
  - Interactive 12-button red BBC Function Key strip (`F1`..`F12`) with full mouse clickability.

---

## Controls Summary

| Action | BBC Keyboard | Gamepad (Xbox / PS5) |
|---|---|---|
| **Elevator (Pitch)** | `L` (Dive) / `,` or `.` (Climb), or Arrow Keys | Left Stick Y (Push = Dive, Pull = Climb) |
| **Ailerons (Roll)** | `S` (Bank Left) / `D` (Bank Right), or Arrow Keys | Left Stick X |
| **Rudder (Yaw)** | `A` (Left) / `;` or `'` or `+` (Right) | Right Stick X |
| **Center Rudder** | `Shift + W` | `X` (Square) |
| **Throttle** | `E` (Open) / `W` (Close) | Right Trigger `RT` (R2) / `RB` (R1) |
| **Engine Ignition** | `T` or `E` | `Y` (Triangle) |
| **Undercarriage (Gear)**| `U` | `A` (Cross) |
| **Split Flaps** | `F` | `RB` (R1) |
| **Wheel Brakes** | `B` | `LB` (L1) |
| **Machine Guns** | `Space` / `Return` | Left Trigger `LT` (L2) |
| **Canopy View** | `Tab` | `B` (Circle) |
| **Illuminated Gunsights**| `G` | `LS` (L3) |
| **Start The Theme** | `T` (at rest on runway with guns) | `RS` (R3) |
| **Pause Simulation** | `P` | Menu / Options |
| **Restart Flight** | `R` / `F10` | View / Back / Touchpad |
| **Phosphor Mode** | `O` / `Shift + F12` | — |
| **Toggle Display Mode**| `F12` | — |

---

## Launching

- **Double-click**: `Launch Acornsoft AVIATOR.command` or `Acornsoft AVIATOR.app`.
- **Command Line**:
  ```bash
  cargo run --release --offline
  ```
