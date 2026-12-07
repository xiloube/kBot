# kBot

![kBot](transparentkbotlogo.png)

**Human-like precision. Effortless macroing.**

Important!
This does NOT come with premade scripts!
I made this tool so you can start creating your own scripts within minutes!


kBot is a lightweight Windows macro recorder and editor built with AutoHotkey.
Record your mouse and keyboard, then treat the result as a script: every step is
editable and you can add your own – clicks, waits, key presses, typed text or
pixel-colour waits. Playback moves the cursor along human-like eased paths instead
of teleporting, and timing and click positions can be randomized.

## Features

- **Record & replay** – mouse moves, clicks, wheel and keyboard with per-event timing.
- **Fully editable steps** – change type, delay, coordinates, click box, key, colour
  or text of any step; add, duplicate, delete and reorder them.
- **Step types** – `click`, `move`, `mdown`, `mup`, `wheelup`, `wheeldown`,
  `keydown`, `keyup`, `key` (full press), `pixel`, `delay`, `text`.
- **Human-like movement** – clicks glide to their target along a randomly curved,
  eased Bézier path.
- **Randomization** – delay ranges (`300-800`), ± px click jitter, ± ms timing
  jitter, and box-targeted clicks that land on a random point inside a captured
  rectangle.
- **Click styles** – optionally control how long the mouse button is held
  (extremely fast → slow/deliberate, each with a randomized duration range).
- **Pixel tools** – pick any on-screen colour and add "wait until pixel matches"
  steps with a timeout.
- **Position capture** – press `F2` to drop the current cursor position into X/Y
  (works in the main editor and the step dialog).
- **Plain-text macros** – `.kbot` files are one readable line per step; edit them
  by hand or generate them with other tools.
- **Script library sidebar** – recently used macros plus every `.kbot`/`.kmr`/`.ahk`
  found under the kBot folder; double-click to load a macro or launch a script.


## Hotkeys

| Key | Action |
| --- | --- |
| `F2` | Capture the current mouse position into X/Y |
| `F9` | Start / stop recording |
| `F10` | Play the macro |
| `F11` | Stop playback |

## Getting started

1. Install [AutoHotkey v1.1.37.02+](https://www.autohotkey.com/) (v1, not v2).
2. Run `kBot.ahk` (double-click, or `AutoHotkey.exe kBot.ahk`).
3. Press **F9** and do something with the mouse/keyboard, press **F9** again.
4. Press **F10** to replay it – or edit the steps first.

Keep `kBot.ico` next to `kBot.ahk` for the window/tray icon.

## Building a macro without recording

The edit panel lets you author steps directly:

- **+ Click** adds a click step from the X/Y fields (or the current cursor position
  when they're empty). Drag a box with **Set Box** (press `Space` for the first corner,
  `Space` again for the opposite corner) and playback clicks a random point inside it.
- **+ Wait** adds a sleep step from the delay field. Delays accept a range:
  `1000` sleeps 1 s, `1000-2000` sleeps a random 1–2 s each loop.
- **+ Key** opens a key picker and adds a key press.
- Select any step in the list to load it into the editor, change it and press
  **Save**, or add a custom one with **Add**.

The **random value** and **timing +/-** fields apply extra jitter to every click
position and delay during playback. **Loops** repeats the macro, or tick **∞** to
run until you press F11.

## Macro format

`.kbot` files are plain text, one step per line:

```
type|x|y|key|delay|x2|y2|hold
```

Example:

```
click|512|384|left|250|0|0|80-120
delay|0|0||500-1200|0|0|
key|0|0|space|100|0|0|
pixel|512|384|E53935|5000|0|0|
```

- `delay` may be a single number or a `min-max` range (milliseconds).
- `x2`/`y2` define the click box (0 0 = click exactly at `x`,`y`).
- `hold` is the optional mouse-button hold range for click steps.
- Lines starting with `;` are comments; unknown lines are skipped on load.

## Troubleshooting

- **Recording captures nothing** – input going to an elevated window (a game run
  as administrator) is invisible to a non-elevated recorder. Run both normally or
  both elevated. kBot also ignores input over its own window by design.
- **Playback clicks the wrong thing** – use the box or `F2` to pin exact coordinates,
  and remember the first step's leading idle time is skipped.
- **Box select** – `Space` sets the corners; `Esc` cancels.

## Notes

- Requires AutoHotkey v1.1.37.02 or newer (Windows).
- Coordinates are screen coordinates; the layout is DPI-aware.
- No installation, no accounts, no cloud – everything stays local.

---

*Human-like precision. Effortless macroing.*
