# Space Desktop

A live wallpaper for your Mac that turns your desktop into a starship window.

Stars drift slowly past, and every couple of minutes something new floats by: a blue world under its clouds, a ringed giant, a black hole bending light, a comet, a glowing nebula, a lonely asteroid, a space station, an old probe, or a starship heading somewhere. Nothing loops. Leave it running and you'll keep seeing things you haven't seen before.

![Earth-like world drifting past](pictures/earth.jpg)

![Some of the visitors](pictures/visitors.jpg)

Everything is drawn live on your Mac's graphics chip. There are no videos or pictures. The planets, clouds, asteroids and ships are all made up on the spot.

## Get it running

You need a Mac with Apple silicon (M1 or later), macOS 15 or later, and Apple's free command line tools. If you don't have them, open Terminal and run `xcode-select --install`.

Then download this project, open Terminal in its folder and run:

```
./build.sh
```

It builds **Space Desktop** into your Applications folder and you can start it from there. A small icon appears in the menu bar with these options:

- **Pause / Resume**
- **Next Visitor**: skip to the next thing floating by
- **Keep Moving on Battery**: it rests on battery unless you tick this
- **Start at Login**
- **Quit**

It stops drawing whenever windows cover the desktop, so it stays light on your battery and graphics chip.

## How it works

- `space.ts` is the whole scene: stars, worlds, nebulae, comets and black holes.
- `worlds.metal`, `rocks.metal`, `gas.metal`, `craft.metal` and the other `.metal` files add the planets, asteroids, gas clouds and spacecraft.
- `crafts.py` describes each spacecraft as a list of simple shapes.
- `convert.py` turns it all into one Metal shader.
- `main.swift` is the app that sits behind your desktop icons and runs the shader.

Have fun, and feel free to change it. The spacecraft in `crafts.py` are a good place to start.

## Licence

MIT. See [LICENSE](LICENSE).
