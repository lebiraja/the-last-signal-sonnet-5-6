# Reproducing the film

## Requirements

| Need | Developed with |
|---|---|
| NVIDIA GPU | RTX 4050 Laptop, 6 GB |
| CUDA toolkit (`nvcc` on `PATH`) | 13.5 |
| C++17 compiler | GCC 16.2 |
| FFmpeg with libx264 and AAC | 9.1 |
| Python 3 with NumPy (verifier only) | 3.14 / 2.5.5 |

Also used: Linux (CachyOS), Intel i7-13650HX, 16 GB RAM. Other setups are untested.

## Build and render

```sh
./render.sh                      # 1920×1080, 96 samples per pixel
SCALE=0.3334 SPP=6 ./render.sh   # quick animatic
CUTS="7 8" ./render.sh           # re-render two cuts, then reassemble
make clean                       # remove build/ and out/
```

`render.sh` builds both programs, renders each cut to `out/cuts/`, synthesizes the sound
and muxes `out/the_last_signal.mp4`. The full render took about 47 minutes of frame time,
mostly in the close shots of the two machines
([per-cut numbers](PRODUCTION_LOG.md#6-render-cost)).

The build targets the GPU in your machine (`-arch=native`). For another one:

```sh
ARCH=sm_75 make
```

A rebuild should look the same as the published video but need not be bit-identical:
particle splatting accumulates with atomic additions whose order varies.

## Verify

```sh
tools/verify.py                      # checks out/the_last_signal.mp4
tools/verify.py path/to/video.mp4
```

It reads the cut times from `build/events.txt`, created by `render.sh`. To check a
downloaded copy without rendering:

```sh
make && ./build/lastsignal events build/events.txt
```

Checks: 1920×1080, 24 fps, 1440 frames, 60 s, audio present, clean decode, no unintended
black or frozen stretches, loudness between -17 and -11 LUFS, true peak ≤ 0 dBFS. It also
lists sudden frame changes that are not cuts, for you to inspect. It expects the
full-resolution file, so an animatic fails the resolution check.

On the published file it reports changes at about 2.3 s, 18.5 s and 50.1 s: the ignition
flicker, a signal wave passing the camera, and the broadcast flash.

## Troubleshooting

| Symptom | Likely fix |
|---|---|
| `nvcc: command not found` | Add CUDA's `bin` directory to `PATH` (often `/opt/cuda/bin` or `/usr/local/cuda/bin`), or `make NVCC=/path/to/nvcc` |
| `nvcc` rejects your compiler version | `make NVCCFLAGS="-std=c++17 -O3 --use_fast_math -arch=native -allow-unsupported-compiler -Isrc"` |
| `-arch=native` not recognised | `ARCH=sm_XX make` with your GPU's compute capability |
| Encoder pipe errors | Check that `ffmpeg -encoders` lists `libx264` |
| Display stutters while rendering | Expected if the same GPU drives the screen; lower `SPP` |
