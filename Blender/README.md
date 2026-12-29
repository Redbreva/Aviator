# Aviator's scenery

The suspension bridge and Acornsville in the Hi-Res view.

- `Scenery.blend`: both models, one scene each (`Town` and `Bridge`).
- `scenery_models.py`: builds them. Footprints and heights marked `# BBC` are the original's.
- `export_scenery.py`: works out the light and shadows and writes the game's files, `Town.jpg`, `Bridge.jpg` and
  `Scenery.mesh` in `Sources/AviatorApp/Resources`.

The export builds the models afresh, so make changes in `scenery_models.py`, not by hand in the `.blend`:

    /Applications/Blender.app/Contents/MacOS/Blender -b Blender/Scenery.blend --python Blender/export_scenery.py

It takes about three minutes on an M3 Mac.

The Spitfire in the chase view is a separate model: see `SPITFIRE_README.md`.
