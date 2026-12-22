# The Last Signal

A 60-second cinematic short, rendered and scored entirely by code in this repository.

[![Watch The Last Signal](docs/images/04-city.jpg)](https://drive.google.com/file/d/11bSB2HJRU0M5hDvHfgDnoAr7mmXGXNr-/view?usp=sharing)

## ▶ [Watch the film (Google Drive)](https://drive.google.com/file/d/11bSB2HJRU0M5hDvHfgDnoAr7mmXGXNr-/view?usp=sharing)

1920×1080 (2.40:1 picture), 24 fps, stereo, 60.000 s, H.264 + AAC, about 100 MB.
The video is not stored in this repository; the link is the finished output.

No Blender, game engine, 3D assets, textures, font files or audio samples. A custom
CUDA renderer draws every frame and a custom C++ synthesizer makes every sound.

Built by Claude (Claude Sonnet 5.6, in Claude Code) from an open creative brief: an AI
wakes in an abandoned underground facility after humanity has disappeared and finds a
transmission from a forgotten city. Story, design, code and sound were all left open.

## Frames

| | |
|---|---|
| ![Ignition](docs/images/01-ignition.jpg) | ![The archive](docs/images/02-archive.jpg) |
| ![The ascent](docs/images/03-ascent.jpg) | ![The drowned city](docs/images/04-city.jpg) |
| ![Between the towers](docs/images/05-canyon.jpg) | ![The summit](docs/images/06-summit.jpg) |
| ![The broadcast](docs/images/07-broadcast.jpg) | ![The answer](docs/images/08-title.jpg) |

## The story

A machine wakes in a flooded archive, hears five notes that end on a question, and goes
to find who is asking. **[Full script and shot list →](docs/STORY.md)** (spoilers)

## Quick start

Needs an NVIDIA GPU, CUDA (`nvcc`), `g++` and `ffmpeg` with libx264.

```sh
SCALE=0.3334 SPP=6 ./render.sh   # low-resolution animatic, about 45 s
./render.sh                      # the full film, about 50 minutes
tools/verify.py                  # check the result (needs numpy)
```

Output lands in `out/the_last_signal.mp4`. Timings are from an RTX 4050 Laptop GPU.
More in **[Reproducing the film](docs/REPRODUCING.md)**.

## What was built

| Piece | Where | What it does |
|---|---|---|
| Renderer | `src/` | CUDA ray tracer and sphere tracer with analytic volumetrics, motion blur, depth of field |
| Particle system | `src/particles.cuh` | Stateless dust, sparks, memory stream and embers |
| Post chain | `src/post.cuh` | Bloom, anamorphic streaks, lens, split toning, ACES curve, grain |
| Typeface | `src/font.h` | Stroke lettering for the titles |
| Director | `src/director.h` | Every cut, camera move, performance and signal, as functions of time |
| Synthesizer | `audio/synth.cpp` | Oscillators, FM bells, filters, reverb, limiter and the score |
| Verifier | `tools/verify.py` | Checks every frame and the audio of the finished file |

Outside tools used: CUDA and C++ compilers, FFmpeg (encode, concatenate, mux) and NumPy
(verifier only).

## Documentation

| Document | Contents |
|---|---|
| [Story and shot list](docs/STORY.md) | Premise, motifs, every shot with timings and on-screen text |
| [Renderer](docs/RENDERER.md) | Pipeline, sampling, each set, the protagonist, particles, post |
| [Soundtrack](docs/AUDIO.md) | Instruments, mix, cue sheet, how sound follows picture |
| [Editing the film](docs/DIRECTING.md) | Change cameras, timing, signals and titles; command reference |
| [Reproducing](docs/REPRODUCING.md) | Requirements, commands, verification, troubleshooting |
| [Production log](docs/PRODUCTION_LOG.md) | Decisions, iterations, bugs found, measurements, known issues |

## Limitations

- **Not full global illumination.** Direct light, one reflection bounce on water and
  floor, and hand-tuned fill. The machines' light in fog is shadowed by their own rings,
  not by scenery.
- **The city is stylised.** Towers are stacked boxes with procedural façades. The close
  canyon flight (0:32–0:39) is the plainest shot.
- **Stage tricks.** Each location is its own set. The towers lining the flight path exist
  only for that shot, and the moon is part of the sky, not an object in the world.
- **Sound was checked by measurement, not by ear** (loudness, peak, spectrogram).
- **A small sync error:** the shaft rib thumps trigger roughly 0.1–0.2 s early
  ([details](docs/PRODUCTION_LOG.md#known-issues)).
- 8-bit H.264 output; very dark gradients can band on some displays.
