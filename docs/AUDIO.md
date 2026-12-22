# Soundtrack

`audio/synth.cpp` synthesizes the whole 60 s track (48 kHz, stereo, 24-bit WAV) with no
samples or libraries, in about 2 seconds.

```sh
g++ -O3 -ffast-math -std=c++17 audio/synth.cpp -o build/synth
./build/lastsignal events build/events.txt
./build/synth build/events.txt build/soundtrack.wav
```

## Instruments

| Function | Sound |
|---|---|
| `bell` | Two-operator FM. With `age` > 0 it gains wow, flutter, band limiting, dropouts and crackle: the ancient transmission |
| `pad` | Detuned band-limited saws through a moving low-pass: strings, brass, pulse bass |
| `drone` | Detuned sine sub-bass |
| `noise` | Filtered noise with automated cutoff: wind, rumble, fly-bys, risers |
| `boom` | Pitch-dropping sub impact |
| `clank` | Inharmonic partials plus a contact transient: the blast door |
| `tick` | Ring mechanics |
| `servo` | Small motors |
| `zap` | Electrical arcing at ignition |

## Mix

Each voice feeds a dry bus and two reverb sends. Both reverbs are 8-line feedback delay
networks with damping: a hall (2.1 s) and a vast space (5.5 s). The master chain is a
25 Hz high-pass, picture-locked fades, a short near-silence just before the broadcast, and
a look-ahead limiter.

Delivered file: **-14.5 LUFS integrated, -0.3 dBFS true peak** (measured with FFmpeg's
`ebur128`).

## The motif

| Version | Notes | Meaning |
|---|---|---|
| Call | D A F G E | Ends on the second degree: a question |
| Answer | D A F♯ G D | Comes home to D major: the reply |

The keeper plays fewer notes each time it calls (4, then 3, then 2), an octave down, then
a single last note that sags in pitch as it dies.

## Following the picture

`lastsignal events` writes the signal times, the broadcast time and the five reply-note
times from `src/director.h`. The synthesizer places the motif and its wavefront sweeps at
those times, so moving a signal in the director moves its sound.

```
duration 60.000
broadcast 50.050
cut 0.000            # written, not currently used by the synthesizer
signal 10.000 1.000 0   # time, strength, set
reply 55.400
```

**All other cues are hard-coded times in `synth.cpp`**, matched by hand to the picture:
ignition, ring ticks, the door, rib thumps, bridge fly-bys, heartbeats, the transfer. If
you retime those moments in the director, update them here too.

## Cue sheet

| Time | Sound |
|---|---|
| 0–2 s | Sub drone rising from silence, distant drips |
| 1.55–3.4 | Arcing, power-up sweep and impact, in step with the flickering light |
| 2.9–14 | Ring ticks at the rate the rings spin; servos for blinks and glances |
| 10.0, 12.4 | The call, worn and far away |
| 14–19.5 | Rising rush of air, rib thumps |
| 19.95–22 | Door unlock, grinding motor, final clank; reverse swell into the light |
| 23–32 | Wide chords (Dm, B♭, F, C) over wind |
| 32–39 | Sixteenth-note pulse at 100 bpm; four bridge fly-bys |
| 39–48 | Wind, a failing heartbeat, soft chords |
| 43–47 | A shower of small bells travelling from one side to the other |
| 47.75 | The keeper's last note |
| 48.6–50 | Riser and accelerating ticks, then a gap |
| 50.05 | Impact, D major, the answer in two octaves |
| 50.5–54.4 | Small bells multiplying as districts light |
| 55.4–57.1 | The reply: five pure notes from very far away |
| 57.3–60 | Final D major swell and fade |
