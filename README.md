# Acornsoft AVIATOR (1983 BBC Model B Edition) — Native macOS Port

A standalone native macOS port of **Geoff Crammond's legendary 1983 flight simulation *AVIATOR*** for the BBC Micro Model B, built directly from **Mark Moxon's fully documented 6502 assembly source code** ([aviator.bbcelite.com](https://aviator.bbcelite.com/)).

This root folder holds the shared documentation, Pilot's Operating Handbook, keyboard/controller references, and the **[6502-to-Python Conversion & Architecture Guide](CRAMMOND_6502_TO_PYTHON_CONVERSION_GUIDE.md)** for both the **Python** implementation ([`PYTHON/`](PYTHON/)) and subsequent ports (such as Rust).

---

## Key Features

- **Dual Graphics Modes (`F12` Toggle)**:
  - **Authentic 1983 BBC Model B Mode 5 Split-Screen Display**:
    - **Canopy Wireframe View (Scanlines 0–159)**: Real-time 3D perspective wireframe world projected onto a 160×160 viewport. Features dynamic pitch/elevation horizon, runway with centerline dashes, Acornsville buildings, Lake, River, Suspension Bridge, Tree groups, Hill groups, windscreen rivets, illuminated reflector gunsight, bullet tracers, and alien meshes.
    - **Cockpit Dashboard (Scanlines 160–255)**: Bit-exact 3,840-byte ROM decoding of `DASHBD.bin` loaded at `&7100`, overlaid with dynamic analog dials, 1-pixel needles, and status lamps.
    - **Authentic CRT Scanlines & Phosphor Tints**: Selectable CRT phosphor modes (`CLASSIC` full-colour RGB, `GREEN` P31 monochrome CRT, `AMBER` P20 monochrome CRT) cycled via `O` or `Shift+F12`.
  - **Native Hi-Res Vector Mode (1024×768 Canvas)**:
    - **Crisp Anti-Aliased 3D Canopy (1024×480)**: Smooth sub-pixel vectors (`pygame.draw.aaline`) for all 3D geometry, runway dashes, ground horizon line, smooth concentric circular gunsight rings, bullet tracers, and TrueType monospace HUD alerts.
    - **Dedicated High-Precision Vector Cockpit Dashboard (1024×288)**: Hand-crafted high-resolution vector dials with circular bezels, primary/secondary graduation ticks, tapered sub-pixel analog needles, center hub caps, dual-hand altimeter (hundreds and thousands), smooth rolling artificial horizon with pitch ladder and aircraft miniature symbol, cardinal heading compass, vertical rate-of-climb pointer (VSI), turn/slip coordinator, center stick deflection console with rudder bar, graduated throttle lever, 65-gallon fuel capacity bar, and high-resolution 25-mile circular radar scope with range rings and glowing pulsed alien blips.
- **Geoff Crammond's Groundbreaking 6DOF Flight Dynamics (`ApplyFlightModel`)**:
  - 3 linear axes (`xVelocity`, `yVelocity`, `zVelocity`) and 3 rotational axes (`xRotation`, `yRotation`, `zRotation`).
  - Dynamic atmospheric density scaling with altitude: `airDensity = ~yPlaneHi * 2`.
  - Realistic aerodynamic stalling when `zVelocityP <= |yVelocityP| * 4`, with asymmetric wing drop roll induced upon stall inception: `zTurn = zTurn +/- (A 0) >> 5`.
  - Undercarriage spring simulation: wheels push back upwards proportionally to downward acceleration (`dyVelocity / 2 + 1`).
  - Realistic drag penalties: landing gear extension adds drag (`forceFactor+5 += 10`), split flaps add heavy drag (`+200`) and vertical lift (`yFlapsLift = 152`).
  - High G-force warning detection when aerodynamic load exceeds structural thresholds.
- **Full Analog Cockpit Instrumentation**:
  - **Compass Dial**: 360-degree heading pointer radiating from `(54, 232)`.
  - **Airspeed Indicator**: 0 to 400 mph analog needle at `(21, 183)`.
  - **Dual-Hand Altimeter**: Dual hands at `(22, 228)` indicating altitude in hundreds and thousands of feet.
  - **Vertical Speed Indicator (VSI)**: Rate-of-climb/descent needle at `(106, 184)`.
  - **Turn & Slip Indicator**: Deflecting turn bar and ball slip indicator at `(106, 230)`.
  - **Artificial Horizon**: Gyroscopic horizon bar with pitch displacement and roll bank at `(54, 185)`, plus an upside-down flashing warning bar when inverted!
  - **Joystick Crosshair Display**: Control column displacement box at `(80, 216)` showing elevator vs aileron stick position.
  - **Rudder Bar & Throttle Gauge**: Deflecting rudder bar and vertical engine throttle column.
  - **Fuel Gauge Column**: 65-unit vertical fuel tank at `x = 2`.
  - **25-Mile Top-Down Radar Display**: Center blip at `(140, 200)` for the Spitfire, runway orientation blip, and alien attack vectors.
  - **Status Lamps**: Authentic illuminated dashboard lamps for Undercarriage (`U`), Flaps (`F`), Brakes (`B`), and The Theme (`T`).
- **The Theme (Alien Invasion Defense Mission)**:
  - Triggered by firing machine guns while parked stationary on the runway with engine off and brakes engaged.
  - 8 alien invaders per wave: dormant on the ground (objects 16..29), feeding in slots 31 and 32, doubling in size across 4 growth stages, then taking off into slot 33 as a flying alien rushing toward Acornsville.
  - Defend Acornsville before the alien reaches the town: failure triggers the famous "TOO LATE! ACORNSVILLE DESTROYED" sequence.
  - Destroying aliens awards up to 1,000 points, produces an alien explosion chirp, and unleashes a turbulence shockwave proportional to proximity.
  - Clearing all 8 aliens awards a 500-point bonus and accelerates the next wave (`alienSpeed += 4`).
- **Precision Flying Stunt Scoring**:
  - Fly underneath the **Suspension Bridge** span below deck level (+250 points).
  - Fly low down **Acornsville High Street** between the rooftops (+200 points).
  - Touch down smoothly on Runway 36 after climbing above 512 ft (+150 points).
- **Modern Gamepad & Authentic Keyboard Controls**:
  - Full support for **Xbox Wireless Controllers** and **Sony PlayStation DualShock 4 / PS5 DualSense Controllers** via SDL2 GameController integration, featuring dual analog stick flight control, analog triggers, and force-feedback haptic rumble.
  - Authentic 1983 BBC Model B keyboard layout (`L`, `<`, `S`, `D`, `A`, `+`, `E`, `W`, `T`, `U`, `F`, `B`, `RETURN`, `TAB`).
  - Interactive **BBC Red Function Key Strip (`F1`..`F12`)** along the bottom of the window with full mouse clickability.
- **Display & Audio Options**:
  - Authentic BBC CRT scanline emulation or Modern High-Resolution anti-aliased vector mode (`F12`).
  - Authentic 12.5 FPS 6502 execution speed or silky-smooth 60 FPS mode (`F11`).
  - Pure procedural SN76489 sound synthesis: 32 Merlin XII engine RPM loops, Browning .303 twin gunfire, alien explosion chirp, touchdown tyre squeal, stall warning horn, g-force beep, and score chime.

---

## Launching on macOS

### Native Rust Implementation (Zero Runtime Dependencies)
1. **From Finder:** Open the [`RUST/`](RUST/) folder and double-click **`Acornsoft AVIATOR.app`** or **`Launch Acornsoft AVIATOR.command`**.
2. **From Terminal:**
   ```bash
   cd "RUST"
   cargo run --release --offline
   ```

### Python Implementation
1. **From Finder:** Open the [`PYTHON/`](PYTHON/) folder and double-click **`Acornsoft AVIATOR.app`** or **`Launch Acornsoft AVIATOR.command`**.
2. **From Terminal:**
   ```bash
   cd "PYTHON"
   ../.venv/bin/python main.py
   ```

### Command-Line Flags
```bash
../.venv/bin/python main.py --help
  --fps FPS         Force frame rate (e.g. 12.5 for authentic BBC, 60 for smooth)
  --hires           Launch in High-Resolution vector mode
  --no-scanlines    Disable CRT scanline simulation
  --no-sound        Mute all audio output
```

---

## Flight Training: Flying the Spitfire Mk II

1. **Pre-Flight Checks**:
   - The Spitfire starts sitting on Runway 36 facing North.
   - Brakes are **ON** (`B` lamp lit), Undercarriage is **DOWN** (`U` lamp lit), Flaps are **UP**, and Fuel tank is **FULL** (65 units).
2. **Engine Start & Take-off**:
   - Press **`E`** (or **`Y` on Xbox / `Triangle` on PlayStation**) to start the Rolls-Royce Merlin XII engine.
   - Disengage wheel brakes by pressing **`B`** (or **`LB` / `L1`**).
   - Advance throttle by holding **`S`** (or pressing **`RT` / `R2`**) until the throttle gauge rises to full power.
   - Maintain directional heading down the runway using rudder pedals (**`D` / `+`** or controller right stick).
   - As airspeed approaches **90–100 mph** on the ASI, ease the flight stick gently back (**`L`** or pull back Left Stick) to lift off.
3. **Climb & Cruise**:
   - Once safely airborne, raise the landing gear by pressing **`U`** (or **`A` / `Cross`**) to reduce drag and increase climb rate.
   - Trim pitch for a steady climb of **140–160 mph** on the Airspeed Indicator.
   - Watch the Altimeter hands rotate as you pass 512 ft (qualifying for landing points).
4. **Stall Recovery**:
   - If forward airspeed drops below 4 times the vertical descent speed, the airflow separates from the wings and the plane will **STALL**.
   - An audible stall horn sounds, the controller shudders, and one wing drops into an incipient roll.
   - **Recovery**: Push the flight stick forward (**`<`** or push forward Left Stick) to lower the nose, apply full throttle (**`S`**), and level the wings once airspeed climbs above 120 mph.
5. **The Theme (Alien Incursion)**:
   - While stationary on the runway with engine off and brakes on, press **`RETURN`** or **`SPACE`** to activate The Theme.
   - 8 alien pods will appear on the radar. Use the 25-mile radar display (`POS_RADAR`) to intercept feeding aliens before they mature into flying invaders.
   - Fire twin .303 Browning machine guns to destroy invaders. Beware of the turbulence shockwave following each explosion!
6. **Approach & Landing**:
   - Line up with Runway 36 heading North (Compass needle pointing to top 0°).
   - Reduce throttle (**`A`**) to decelerate below 160 mph.
   - Lower landing gear (**`U`**).
   - Deploy split flaps (**`F`**) to steepen the descent path and lower stall speed.
   - Maintain a gentle descent rate (**under 1,000 ft/min on the VSI**).
   - Flare over the runway threshold to touch down on main wheels. Press **`B`** to apply wheel brakes and bring the Spitfire to a stop.
   - Park on the runway with brakes on and engine off to automatically refuel!

---

## Folder Organization

| Folder / File | Description |
|---|---|
| [`README.md`](README.md) | Project overview, features, launch instructions, and flight training. |
| [`CONTROLS.md`](CONTROLS.md) | Complete Xbox/PlayStation controller mappings and BBC keyboard reference. |
| [`FLIGHT_MANUAL.md`](FLIGHT_MANUAL.md) | Pilot's Operating Handbook & Supermarine Spitfire Mk II combat manual. |
| [`SAVES/`](SAVES/) | High scores, records, and flight preferences (`aviator_records.json`). |
| [`RUST/`](RUST/) | Standalone Native Rust port (`eframe 0.36`, OpenGL, macOS `AVFAudio` & `GCController` bridge). |
| [`PYTHON/`](PYTHON/) | Standalone Python port containing all simulation code and assets. |
| [`PYTHON/aviator/data/DASHBD.bin`](PYTHON/aviator/data/DASHBD.bin) | Original 3,840-byte BBC Micro Mode 5 dashboard ROM graphic. |
