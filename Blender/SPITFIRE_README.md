# Spitfire Mk IIa (Aviator)

A full 3D model of a **Supermarine Spitfire Mk IIa** in flight, saved in `Spitfire.blend` and built procedurally by `spitfire_model.py` using Aviator's axis convention.

## Files

- `Spitfire.blend`: Complete scene (with all 4 textures packed inside).
- `spitfire_model.py`: Rebuilds the entire model, textures, sky lighting, and preview renders.
- `export_spitfire.py`: Writes the game's files for the chase view, `Spitfire.mesh` and `Spitfire.jpg` in `Sources/AviatorApp/Resources`.
- `spitfire_textures/`: Generated RAF Temperate Land Scheme liveries (`spitfire_top.png`, `spitfire_bottom.png`, `spitfire_side_port.png`, `spitfire_side_starboard.png`).
- `spitfire_renders/`: Six rendered inspection angles (`01_hero_front_34.png`, `02_side_port.png`, `03_side_stbd.png`, `04_top_plan.png`, `05_rear_34.png`, `06_belly_34.png`).

## Rebuilding on Screen

```zsh
/Applications/Blender.app/Contents/MacOS/Blender --python Blender/spitfire_model.py
```

Set `SPITFIRE_RENDER_PREVIEWS=0` to skip rendering the six preview PNGs.

## Exporting to the Game

```zsh
/Applications/Blender.app/Contents/MacOS/Blender -b Blender/Spitfire.blend --python Blender/export_spitfire.py
```

It reads the `.blend` and doesn't change it. The model flies with its wheels up, so the script adds the legs and wheels that the game swings down. The game works out the light itself, as the aircraft turns in it.

## Coordinate Convention & Aviator Scale

- **Axes**: `+X` = east / starboard, `+Y` = north / forward (nose), `+Z` = up (matches `scenery_models.py`).
- **Units**: real-world metres (wingspan 11.23 m, length ~9.36 m).
- **Aviator conversion**: `1 m = 4 / 0.3048 ≈ 13.1234` game units (`GAME_UNITS_PER_METRE` in `spitfire_model.py`).

## Hierarchy (`Spitfire` collection)

- `Spitfire_Root`: Empty parent at the origin. Currently pitched `4.5°` nose-up and banked `13.5°` left in a gentle in-flight turn. Zero `rotation_euler` to put the aircraft into exact level flight along `+Y` (thrust axis at local `Z = 0`).
- `Spitfire_Propeller`: Empty pivot on the thrust axis (`Y = 3.92 m`) containing `Spitfire_Spinner`, `Spitfire_SpinnerBackplate`, `Spitfire_PropBlades`, `Spitfire_PropTips`, and the subtle spinning motion-blur disc `Spitfire_PropBlur` — rotate around local `Y` to spin the propeller.
- `Spitfire_Fuselage`, `Spitfire_Wings`, `Spitfire_WingFillets`, `Spitfire_BellyFairing`, `Spitfire_Tailplane`, `Spitfire_FinAndRudder`
- `Spitfire_Radiator`, `Spitfire_RadiatorCore`, `Spitfire_OilCooler`, `Spitfire_OilCoolerCore`, `Spitfire_CarbIntakeCore`
- `Spitfire_WheelWellRim_L`, `Spitfire_WheelWellRim_R` (flush rim rings matching the open circular wheel wells, tyres, and alloy hubs painted in `spitfire_bottom.png`)
- `Spitfire_Exhaust_L`, `Spitfire_Exhaust_R`, `Spitfire_GunPorts`
- `Spitfire_CockpitInterior`, `Spitfire_Headrest`, `Spitfire_Gunsight`, `Spitfire_CanopyGlass`, `Spitfire_CanopyFrame`
- `Spitfire_TailStrut`, `Spitfire_TailWheel`
- `Spitfire_AerialMast`, `Spitfire_AerialWire`, `Spitfire_Pitot`, `Spitfire_NavLight_Port/Starboard/Tail`

The sky lighting and camera live in the separate `Environment` collection so they can be hidden or excluded when exporting just the aircraft.
