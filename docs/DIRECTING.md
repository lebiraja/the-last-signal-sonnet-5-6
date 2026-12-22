# Editing the film

Almost everything creative lives in `src/director.h`. It is ordinary code: every value is
a function of time, so any frame can be rendered alone.

## Fast iteration

```sh
make
mkdir -p stills
./build/lastsignal stills stills 4.5,28,44.5 --scale 0.5 --spp 8   # well under a second each
SCALE=0.3334 SPP=6 ./render.sh                                     # whole film, about 45 s
```

## Command reference

| Command | Does |
|---|---|
| `lastsignal stills <dir> <t,t,...>` | Render frames at those times as PPM files |
| `lastsignal video <cut> <file>` | Render one cut to a video file (needs `ffmpeg`) |
| `lastsignal cuts` | List cut number, start and end |
| `lastsignal events <file>` | Export cue times for the synthesizer |

`--scale S` (default 1.0 = 1920×1080) and `--spp N` (samples per pixel, default 24; the
film uses 96) apply to `stills` and `video`.

`render.sh` reads `SCALE`, `SPP`, `CUTS`, `OUT` and `NAME` from the environment.

## Curves

| Helper | Use it for |
|---|---|
| `kf(t, {{time, value}, ...})` | Smooth motion (Catmull-Rom; may overshoot) |
| `kv(t, {{time, V3}, ...})` | The same for positions |
| `ke(t, {{time, value}, ...})` | Lights, fades, doors: eases between keys, never overshoots |
| `integrate(t, speed)` | Turning a speed curve into an angle without jumps |

## Where to change things

| To change | Edit |
|---|---|
| Cut boundaries | `cuts()` |
| A camera | the matching `case` in `camera()`; `lookAt(position, target, horizontal fov, aperture, focus, roll, up)` |
| Where the machine flies | `heroPos()` |
| Iris, gaze, light, colour, rings | `performers()`, `spinSpeed()`, `oldSpin()` |
| Signal waves | `signals()`: start, set, origin, speed, strength, width, lifetime |
| The distant reply | `REPLY_T` |
| Door, fades, exposure, warmth, bloom | `build()` |
| Particles | `fillEmitters()` |
| Titles and their timing | `Renderer::compose()` in `src/main.cu` |

## Things that bite

- **Camera up vector.** It must never line up with the view direction during a cut. Shots
  looking up the shaft pass `(0,0,-1)`. Swapping it mid-shot flips the picture.
- **Never wrap angles.** Motion blur interpolates between shutter open and close; a wrap
  from +π to −π sweeps a ring through a full turn.
- **Sound.** Signal and reply times follow automatically; other cues are hard-coded in
  `audio/synth.cpp` ([details](AUDIO.md#following-the-picture)).
- **Cuts are rendered separately.** After changing one, `CUTS="4" ./render.sh`
  re-renders it and reassembles, assuming the other cuts are already in `out/cuts`.
