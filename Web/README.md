# Aviator on the web

The Mac game, running in a browser: the BBC picture and the Hi-Res one with its solid bridge and town, The Theme, and both frame rates, with keys or a controller.
The flying, screens, drawing and sound are the Mac game's own source, compiled to WebAssembly and drawn on a 2D canvas. The bridge, the town, the hills, the
trees and the Spitfire in the chase view are drawn with WebGL 2. The download is about 12.2 MB, most of it the bridge and town.

```zsh
./web.sh build                      # puts the site in ~/Developer/Builds/Aviator-Web/site
./web.sh serve                      # plays it on this Mac
./web.sh test <pictures folder>     # plays it in a hidden, silent copy of Chrome
```

The tools and the page are shared by all the games and are in [BBCGameKit](https://github.com/Redbreva/BBCGameKit/tree/main/Web),
which must be cloned to `~/Developer/BBCGameKit` first. Its README says what else is needed, how to put the site on a web server, and
how the web version differs from the Mac's.

| File | What |
|---|---|
| `game.sh` | The game's name, files, lettering and port, for the shared tools, which parts of `main.swift` to use, and the sums that need more than the web's 32 bits |
| `shaders.js` | The shaders of `SceneryRenderer.swift`, written again for WebGL. A change to one needs the same change in the other |
| `look.js` | How the sound is played, and the `=` key |
| `Join.swift` | Joins the game to the page: what `main.swift`'s window does on the Mac, and what the tests ask |
| `Export.swift` | Draws the Hi-Res title's lettering on the Mac, to be packed as a picture, and lays out the bridge and town to pack smaller |
| `test.mjs` | What the shared test needs to know about the game |

The keys are the Mac game's. These things are different:

- **The number keys** `1` to `9` and `0` do the same as `F1` to `F10`, and `-` the same as `F11`. `=` is right rudder, as on the Mac, so where a browser keeps `F12` for itself, click `F12` on the strip.
- **Pause** is `P` or `F9`, as on the Mac, or `Cmd+P` on a Mac and `Ctrl+P` on Windows and Linux. The game also pauses in flight when the page loses the keyboard.
- **Full screen** is `Cmd+Ctrl+F` or `Cmd+F` on a Mac, and `Ctrl+F` elsewhere. The browser uses `Esc` to leave full screen, so there it may need a second press to go back to the title page.
- **The best score and settings** are kept by the browser, for this site only. Clearing the site's data deletes them.
- **Without WebGL 2** the Hi-Res view has no bridge, town, hills or trees, and no aircraft in the chase view. The BBC picture doesn't need it.

`Join.swift` can also draw the pictures that the Mac's `--snapshot` saves, and run the Mac's `--trace`, in the browser (`test_picture` and `test_trace`).
Every line of the trace is the same as the Mac's, and the pictures are the same but for the smoothing of edges, lettering and scenery.
