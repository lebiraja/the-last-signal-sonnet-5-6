# Production log

How the film was made, in order, including what went wrong.

## 1. Survey the machine

RTX 4050 Laptop (6 GB, 115 W), i7-13650HX (20 threads), 16 GB RAM, CUDA 13.5, GCC 16.2,
FFmpeg 9.1. A short CUDA test program confirmed that `nvcc` worked with this very new GCC.
Nothing needed installing.

## 2. Decisions

| Decision | Reason |
|---|---|
| Custom CUDA renderer instead of Blender or an engine | The brief rewarded building; the hardware suits compute |
| Exact intersection plus analytic light, not path tracing | Clean images on a small GPU |
| Procedural everything | No asset dependencies, reproducible from source |
| Film defined as functions of time | Any frame renders alone; motion blur is free |
| Own synthesizer in C++ | No SciPy available, and it allows time-varying filters and a custom reverb |
| Text, no voice | No good offline voice was installed, and silence suits the story |

## 3. First pass

All sets, the protagonist, particles, post and titles were written, then checked with
half-resolution stills from each shot. These took 0.01–0.13 s each at 8 samples, far
faster than expected, which left room for 96 samples in the final.

## 4. Iteration

Each round: render stills or contact sheets, look at them, fix, repeat.

| Seen | Change |
|---|---|
| Vault and shaft washed out white | Fixed an unaveraged volumetric sum |
| Wake trail looked like a laser beam | Finer, looser, shorter sparks |
| Archive too dark to show its size | Brighter fill and seven analytic light columns |
| Moon fractures looked like lightning | Wider rifts, dimmer embers |
| Orbit lights looked like cracked lava | Clustered settlements, fainter web |
| Door invisible while closed | Light leaking through its seams |
| Canyon flight open and plain | Near-side towers, sky bridges, façade detail |
| Signal shells looked like solid domes | Much weaker airborne glow |
| Broadcast camera too high to see the wave | Re-framed; flash made of light instead of a grey veil |
| Nine seconds of nearly the same view over the water | One continuous flight from the hatch to the city edge |
| Ending title fully visible for only 0.3 s | Reply and title moved earlier |
| Comma rendered as a full stop | Glyph given a descender |

A full low-resolution animatic (about 45 s to render) was used to judge pacing across the
whole film, not just sampled stills.

## 5. Bugs worth remembering

**The glass barrel.** A translucent barrel shape surrounded the young machine. It survived
96 samples, so it was not noise; switching off fog and halo left it, so it was not
lighting. It was one ring: angles were wrapped to ±π, and when a wrap fell between shutter
open and close, motion blur interpolated the long way round, smearing the ring through a
full turn. Angles are now never wrapped.

**Ragged ring edges.** Particles behind the keeper were tested against a depth buffer
holding one random lens sample. The test is now filtered over nine taps.

**The door flip.** The finished render had a one-frame picture flip at 21.33 s. The camera
swapped its "up" reference when it looked almost straight up. No still had happened to
land there; the verifier's frame-change check found it. Both shaft shots now use one fixed
reference, and only those two cuts were re-rendered.

## 6. Render cost

96 samples per pixel, 1920×800 active picture:

| Cut | Shot | Frames | s/frame |
|---|---|---|---|
| 0 | Ignition | 168 | 0.90 |
| 1 | Archive | 168 | 0.81 |
| 2 | Ascent | 132 | 0.37 |
| 3 | Blast door | 84 | 0.50 |
| 4 | Drowned city | 216 | 0.98 |
| 5 | Between the towers | 168 | 0.73 |
| 6 | Summit, wide | 84 | 3.54 |
| 7 | Summit, together | 84 | 8.45 |
| 8 | Summit, the keeper | 62 | 10.58 |
| 9 | Summit, the call | 52 | 4.80 |
| 10 | City wakes | 96 | 1.67 |
| 11 | Orbit | 126 | 0.45 |

About 47 minutes for 1,440 frames. The summit close-ups dominate: large sphere-traced
machines filling the frame, each casting light, shadow and fog.

## 7. Final verification

On the delivered file: 1440 frames, 60.000 s, no decode errors, no unintended black or
frozen stretches, -14.5 LUFS, -0.3 dBFS true peak. Sudden frame changes away from cuts
were inspected and are intentional. The copy on Google Drive was downloaded without
signing in and matches the rendered file byte for byte
(SHA-256 `7c0cf404f253cdba5285744718e280a2fb096163665adb0c3c34a868daacc80a`).

The film was reviewed through frames and automated checks. It was not watched in real
time or listened to by its maker.

## Known issues

- **Shaft rib thumps are early by roughly 0.1–0.2 s.** The synthesizer triggers them when
  the machine's height crosses a multiple of 12.8 m, but the ribs are centred half a
  spacing higher. It also interpolates that height linearly while the picture uses a spline. A fix
  means adding 6.4 m in `synth.cpp` and, ideally, exporting the heights from the director.
  The published video has the error, so the source is left matching it.
- **Most sound cues are hard-coded** rather than exported from the director.
- **Unused leftovers:** the `SC_BLACK` scene id, and `cut` lines in the events file that
  the synthesizer reads but does not use.
- **The mix has not been judged by ear.**
- **The canyon shot** shows the city's box geometry most plainly.

## Ideas for a next version

- Export every cue from the director so sound follows any edit.
- Give towers real setbacks, balconies and damage for close passes.
- Shadow the fog by scenery, not only by the machines' rings.
- Render 10-bit to remove banding.
