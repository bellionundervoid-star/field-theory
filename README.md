# Field Theory

Four powers and a city you can break.

**[Play it in your browser](https://bellionundervoid-star.github.io/field-theory/)** on a computer with a mouse and a keyboard.

[![Blue goes off in the middle of the city](preview.jpg)](https://bellionundervoid-star.github.io/field-theory/)

## Start

Open [the game](https://bellionundervoid-star.github.io/field-theory/) in an up-to-date Chrome or Edge, or in Safari 26 or newer (Safari needs about 25 seconds to start). Click once and the mouse is yours. Esc opens the menu.

It also works without internet: download `index.html` and open it with a double-click.

**Strong flashes and shaking. Don't play if flashing lights can give you seizures.** The menu has a slider for each: Flashes and Camera shake.

## Controls

| Keys | What it does |
|---|---|
| Hold left mouse or `1` | **Blue** pulls everything in for as long as you hold it. Let go and it blows up. The mouse steers it, the wheel moves it nearer or farther. |
| Hold right mouse or `2` | **Red** charges. Let go to throw it. |
| Hold both, or `3`, or `E` | **Purple**: Blue and Red merge. Let go to fire. |
| `Q` or `4` | **Infinity** on and off. Whatever flies at you never arrives. |
| `T`, `G` | Throws rubble, or a car, at you |
| `W A S D`, Shift, Space | Walk, run, jump |
| `V` | See through your own eyes, or from behind |
| `R` | Rebuild the city |
| `N` | Rainy night, sunset, day |
| `X` or the mouse wheel | Slow motion |
| `M` | Sound on and off |
| Esc, `H` or Tab | Menu |

## Try this

- Hold Blue next to a building, charge Red at the same time, then throw Red into Blue. You get a giant Purple.
- Turn on Infinity, press `G`, and switch Infinity off again while the car hangs in front of you.
- Press `V` and do all of it in first person.

## How real is it?

- **Checked against the exact answer:** falling, crashes, orbits around Blue, how things slow down inside Infinity, how fast a blast front travels, how light bends around Blue, and how a building's weight rests on its columns.
- **Estimated:** how hard a blast pushes each piece.
- **Bent for the show:** Blue pulls with one mass and bends light with a far bigger one, because a real mass that bent light this much would tear the Earth apart. The rubble around Blue is packed into a neat ball on purpose, and pieces that would block your view shrink away.
- **Simulated, but simplified:** the air. Dust, smoke and glowing gas flow on a grid of about 500,000 cells around walls and rubble.
- **Follows the destruction, but is there for the look:** steel bars stick out exactly where concrete tore. Dust, grit and soot stay where they fell, and rain slowly washes the dust away. Burn marks glow and cool down. Your eyes get used to the dark.
- **Invented:** Purple and Infinity. Infinity does follow one strict rule, though: the distance keeps shrinking and never reaches zero.

## Files

- `index.html` is the whole game in one file.
- `src/` is the source. `node src/build.mjs` builds the file again.
- To run the built-in physics checks, add this to the end of the address: `?test=fall,crash,stack,chunk,orbit,blast,light,infinity,crowd,pile,tower,speed`

## Credits

The body and its movements come from *Universal Base Characters* and *Universal Animation Library* by [Quaternius](https://quaternius.com), CC0 1.0 (public domain). The coat, hair, city and effects were made for this project.

The sounds are cut from 73 recordings on [freesound.org](https://freesound.org), all CC0 (public domain). The surface photos are from [Poly Haven](https://polyhaven.com), CC0. 3D sound: [Resonance Audio](https://github.com/resonance-audio/resonance-audio-web-sdk) by Google, [Apache License 2.0](licenses/Apache-2.0.txt).
