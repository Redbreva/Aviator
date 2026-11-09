# Supermarine Spitfire Mk II — Pilot's Operating Handbook & Flight Manual
### Acornsoft AVIATOR (1983 BBC Model B Edition)

---

## 1. Aircraft Specifications & Systems

The **Supermarine Spitfire Mk II** was the principal fighter aircraft defending Britain in the Royal Air Force during 1940–1941. In *Acornsoft Aviator*, Geoff Crammond created the world's first true 6-degrees-of-freedom aerodynamic model for a personal computer to simulate this aircraft.

| Parameter | Specification |
|---|---|
| **Wingspan** | 36 ft 10 in (11.23 m) |
| **Length** | 29 ft 11 in (9.12 m) |
| **Powerplant** | Rolls-Royce Merlin XII liquid-cooled V12 engine (1,175 hp at 12,000 ft) |
| **Armament** | Twin wing-mounted .303 in (7.7 mm) Browning machine guns |
| **Maximum Airspeed** | 357 mph (575 km/h) at 17,000 ft |
| **Service Ceiling** | 34,400 ft (10,500 m) |
| **Fuel Capacity** | 65 units (internal tank, indicated on dashboard column) |
| **Landing Gear** | Retractable narrow-track undercarriage with tail-skid / tailwheel |
| **Flaps** | Pneumatic two-position split flaps (UP or FULL DOWN at 85°) |

---

## 2. Cockpit Instruments & Dashboard Interpretation

The lower 96 scanlines of the display represent the Spitfire Mk II instrument panel, decoded directly from the original 1983 `DASHBD.bin` ROM image:

```
+--------------------------------------------------------------------------+
|                       CANOPY 3D WIREFRAME VIEW                           |
|                    (Windscreen, Gunsight & Horizon)                      |
+--------------------------------------------------------------------------+
| [FUEL]  (AIRSPEED)    [HORIZON]      (JOYSTICK)    (VSI)      [RADAR]    |
|   ||       (21,183)    (54,185)       (80,216)   (106,184)   (140,200)   |
|   ||                                                                     |
| [T]     (ALTIMETER)   (COMPASS)      [RUDDER]   (TURN/SLIP) [U] [F] [B]  |
|          (22,228)      (54,232)       (80,232)   (106,230)               |
+--------------------------------------------------------------------------+
```

### Instrument Descriptions & Operating Limits
1. **Airspeed Indicator (ASI)** (`x=21, y=183`):
   - Measures forward airspeed rushing past the fuselage (`zVelocityP`).
   - Range: **0 to 400 mph**.
   - **Stall Speed**: ~65 mph (clean) / ~58 mph (flaps down).
   - **Recommended Climb Speed**: 140–160 mph.
   - **Cruising Speed**: 200–240 mph.
   - **Never Exceed Speed ($V_{NE}$)**: 400 mph.
2. **Altimeter** (`x=22, y=228`):
   - Features dual hands:
     - **Small Hand**: Registers altitude in thousands of feet (0..10,000 ft).
     - **Large Hand**: Registers altitude in hundreds of feet (one full sweep = 1,000 ft).
   - *Scoring Note*: You must climb above **512 ft** before a landing qualifies for landing bonus points (+150 pts on runway, +50 pts in field).
3. **Compass Dial** (`x=54, y=232`):
   - Gyro-magnetic compass showing heading from 0° to 360°.
   - North (0°) is straight up. Runway 36 is aligned North-South; flying heading North aligns you directly with the runway.
4. **Artificial Horizon** (`x=54, y=185`):
   - Features a central reference pip and a gyroscopically stabilized horizon bar that tilts with bank angle and moves vertically with pitch angle.
   - **Inverted Flight Flasher**: If you roll past 90° of bank into inverted flight, an emergency warning bar flashes at the top of the dial!
5. **Vertical Speed Indicator (VSI)** (`x=106, y=184`):
   - Indicates rate of climb or descent up to $\pm 2,000\text{ ft/min}$.
   - Horizontal needle indicates level flight. Needle pointing up indicates climb; pointing down indicates descent.
   - *Touchdown Limit*: Maximum survivable descent rate at touchdown is **1,200 ft/min**. Any harder impact will collapse the undercarriage and destroy the aircraft!
6. **Turn & Slip Indicator** (`x=106, y=230`):
   - Upper needle shows rate of turn (yaw velocity); lower pip shows lateral slip (side-slip velocity). Keep the pip centered for coordinated flight.
7. **Joystick Crosshair Display** (`x=80, y=216`):
   - Displays real-time control column deflection: vertical crosshair moves up/down with elevator stick position; horizontal bar moves left/right with ailerons.
8. **Rudder Bar** (`x=80, y=232`):
   - Located below the joystick display; deflects left or right with rudder pedal inputs. On the runway, the rudder controls tailwheel ground steering.
9. **Fuel Level Column** (`x=2`):
   - Vertical column holding up to 65 units of aviation fuel.
   - If fuel drops to zero, the engine cuts out immediately.
   - Refuel by coming to a complete stop on Runway 36 with engine switched off and wheel brakes engaged!
10. **25-Mile Tactical Radar** (`x=140, y=200`):
    - Displays a top-down tactical overview:
      - Center cross: Spitfire position.
      - Runway line: Location and orientation of the landing strip.
      - Red blips: Alien invaders during The Theme.
11. **Status Lamps**:
    - **`U` (Undercarriage)** (`x=128, y=242`): Lit green when landing gear is DOWN and locked.
    - **`F` (Flaps)** (`x=138, y=242`): Lit green when split flaps are DOWN.
    - **`B` (Brakes)** (`x=148, y=242`): Lit amber when wheel brakes are ENGAGED.
    - **`T` (The Theme)** (`x=4, y=242`): Lit red when the Alien Defense Mission is active.

---

## 3. Standard Operating Procedures (SOP)

### A. Pre-Flight & Engine Start
1. Confirm parking brakes are **ON** (`B` lamp lit).
2. Confirm undercarriage is **DOWN** (`U` lamp lit).
3. Confirm fuel tank is full (65 units).
4. Press **`E`** (or **`Y` on Xbox / `Triangle` on PlayStation**) to crank the Rolls-Royce Merlin XII engine. The starter will fire and the engine will settle into an idle hum.

### B. Take-Off & Climb
1. Release wheel brakes: press **`B`** (or **`LB` / `L1`**).
2. Smoothly advance throttle to maximum by holding **`S`** (or depressing **`RT` / `R2`**).
3. Maintain directional control down the runway centerline using rudder (**`D` / `+`** or controller right stick).
4. As airspeed passes **90 mph**, pull the stick back gently (**`L`** or left stick back) to rotate. The Spitfire will lift cleanly into the air.
5. Retract undercarriage by pressing **`U`** (or **`A` / `Cross`**). Extending gear creates significant parasitic drag; raising it increases climb performance by over 25%.
6. Climb at **140–160 mph** on the ASI until reaching cruise altitude (2,000–5,000 ft).

### C. Stalling & Aerodynamic Recovery
- Stalling in *Aviator* occurs when forward airspeed drops below 4 times the vertical descent speed ($z\text{VelocityP} \le |y\text{VelocityP}| \times 4$).
- As the stall begins, an audible stall horn sounds, high-frequency shudder shakes the controller, and **asymmetric wing drop roll** twists the aircraft to one side.
- **Recovery Procedure**:
  1. **Do not pull back on the stick** (this deepens the stall!).
  2. Push the stick forward (**`<`** or push forward left stick) to drop the nose and reduce the wing's angle of attack.
  3. Apply full throttle (**`S`**).
  4. Once airspeed exceeds 110 mph, level the wings using ailerons and gently ease out of the dive.

### D. Approach & Landing
1. Position the aircraft on a long final approach heading North (0°) toward Runway 36.
2. Reduce throttle (**`A`**) to decelerate below 160 mph.
3. Lower undercarriage: press **`U`** (verify green `U` lamp is lit).
4. Deploy split flaps: press **`F`** (verify green `F` lamp is lit). Split flaps create substantial drag and pitch the nose down, providing an excellent view of the runway while lowering stall speed.
5. Maintain a glide speed of **85–95 mph** and a steady descent rate on the VSI of **400–600 ft/min**.
6. At 20 ft above the ground, ease the stick back to flare and touch down gently on the main gear.
7. Apply wheel brakes (**`B`**) to roll out to a stop.
8. If you have reached 512 ft altitude, a successful runway landing awards **150 points**.

---

## 4. Precision Flying Stunts

Geoff Crammond programmed special skill zones into the world map:

1. **The Suspension Bridge (+250 Points)**:
   - Located across the river valley.
   - Fly underneath the main suspension cable span below deck height (between 40 and 320 ft altitude).
   - Precision stunt requiring steady hands and accurate altitude control.
2. **Acornsville High Street (+200 Points)**:
   - Located in the center of town.
   - Fly low down the main street between the building rooftops (between 40 and 250 ft altitude).
   - Beware of building collisions!

---

## 5. Tactical Defense Manual: The Theme

**The Theme** is *Aviator's* secret combat mission against an extra-terrestrial incursion:

### Triggering The Theme
- Sit stationary on Runway 36 with engine switched off and wheel brakes engaged.
- Press **`RETURN`** or **`SPACE`** to fire a burst from the machine guns.
- The red `T` lamp will illuminate, and the radar will track 8 alien pods scattered across the landscape.

### Alien Life Cycle & Scoring
1. **Dormant Pods (State 0)**:
   - Aliens rest dormant in the fields. Destroying a dormant pod awards **100 points**.
2. **Feeding Stage (States 1–22)**:
   - Two aliens feed simultaneously in slots 31 and 32.
   - At states 6, 12, and 18, the feeding alien **doubles in size**!
   - Destroying a feeding alien awards **200 to 800 points** depending on size.
3. **Flying Invader (States 23–24)**:
   - Once fully grown, the alien takes to the air in slot 33 and accelerates directly toward Acornsville at high speed.
   - Intercept and destroy the flying alien before it arrives! Destroying a flying alien awards **1,000 points**.
4. **Mission Failure ("TOO LATE!")**:
   - If a flying alien reaches Acornsville, the town is destroyed, the siren sounds, and the game ends with the message **"TOO LATE! ACORNSVILLE DESTROYED"**.
5. **Wave Bonus**:
   - Destroying all 8 aliens in a wave awards a **500-point bonus**, advances the wave counter, and increases alien speed for the next wave (`alienSpeed += 4`).
6. **Explosion Turbulence**:
   - Exploding an alien unleashes a powerful shockwave. The closer you are to the explosion, the more severe the turbulence applied to your flight controls. Maintain a safe standoff distance when firing!
