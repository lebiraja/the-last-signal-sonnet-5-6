# Renderer

A single CUDA translation unit (`src/main.cu`) plus headers. About 3,000 lines.

## Why this design

The target GPU is a 6 GB laptop RTX 4050. Brute-force path tracing would have spent the
budget on noise, so the renderer is deterministic where it can be and random only where
randomness buys a photographic effect:

- geometry is intersected exactly (boxes, spheres, cylinders) or sphere-traced inside a
  tight bound;
- lighting is analytic (point lights, closed-form fog integrals, distance fields);
- random sampling is used for anti-aliasing, motion blur, depth of field, soft shadows
  and fog.

There are no scene assets in GPU memory, only the image, depth and post buffers: about
50 MB at full resolution, going by their sizes.

## Frame pipeline

```
director.h          CPU: build(t) → Frame + particle emitters
   │                (camera and machine poses at shutter open AND close)
renderKernel<SCENE> GPU: one sample per pixel per launch, repeated spp times
resolveKernel       GPU: average
particleKernel      GPU: splat each emitter into the HDR image
replyKernel         GPU: the distant answering light (orbit only)
downsample/upsample GPU: 7-level bloom pyramid
streakKernel ×3     GPU: horizontal anamorphic streaks
gradeKernel         GPU: lens, exposure, tone curve, grain → 8-bit
compose()           CPU: letterbox and titles
ffmpeg pipe         CPU: libx264, one file per cut
```

One launch per sample keeps every kernel short. The scene is a template parameter, so
each set compiles to its own kernel instead of one large divergent one.

`Frame` (`src/frame.h`) is a plain struct passed to the kernel by value. It holds two
cameras, two poses for each machine, three signal pulses and the grade settings.

## Sampling

Per pixel, each dimension (pixel x/y, time, lens radius/angle, two general-purpose) is an
additive recurrence sequence with a per-pixel, per-frame random offset. Samples cover
their domain more evenly than independent random numbers, so there is less noise.

- **Motion blur:** each sample picks a time in the shutter (180°) and interpolates camera
  and machine poses between the two states in `Frame`.
- **Depth of field:** thin lens with a focal plane.
- **Safety:** NaNs are zeroed and samples clamped to 40 to stop fireflies.

The film uses 96 samples per pixel.

## The protagonist (`core.cuh`)

Signed distance field in local coordinates:

| Part | Shape |
|---|---|
| Heart | Sphere, radius 0.25, animated noise plasma |
| Iris shell | Spherical shell, radius 0.40, with a conical aperture and 11 meridian slits |
| Rim | Torus around the aperture |
| Rings | Three tori with box cross-section, radii 0.60 / 0.79 / 0.98, jointed and notched; the keeper's are bitten |

It is traced only when a ray hits its bounding sphere.

**The light is a shutter.** `coreMask(direction)` returns how much of the heart's light
escapes that way: a cone out of the iris, thin beams out of the slits, and shadow bands
where each ring is, with light leaking at the joints. The same function shades surfaces,
dust and fog, so beams sweep when the rings turn.

**Fog from a point light** uses equiangular sampling: distances along the ray are drawn
in proportion to inverse-square falloff, which cancels it and leaves very little noise.

## Sets

### Archive (`scene_vault.cuh`)
- Monoliths on a 3.6 × 4.0 m grid, traced with a 2D DDA and ray/box tests. Gaps, pillars,
  a central aisle and a clearing are decided by cell hashes.
- Soft shadows by jittering the emitter.
- Wet floor: puddle mask, ripple normals, Fresnel reflection.
- Seven distant light columns. Their fog glow is a closed-form line integral of a
  Gaussian column (an `erf` difference), so it has no noise.
- Ceiling with the shaft mouth; a dust column of pale light beneath it.
- Status lamps, grooves and edge traces that light up as the signal passes.

### Shaft (`scene_shaft.cuh`)
- Sphere-traced tube, radius 7 m: heavy ribs every 12.8 m, vertical rails, lamp blocks.
- Hexagonal iris door at 400 m that rotates as it opens; light leaks through its seams
  before it moves.
- God rays: a 20-step march that asks whether each point can see through the aperture
  toward a slightly slanted sun.

### City (`scene_city.cuh`)
- 80 m blocks in a disc, towers between 190 m and 1,500 m from the spire, traced with a
  grid DDA. Each tower is up to four boxes; some have lost their crowns.
- Façades: floors and mullions, per-pane glass variation, ledges, fins, a few surviving
  lamps. After the broadcast, floors wake in bands behind a spreading front. Fine detail
  fades with pixel footprint to avoid shimmer.
- Spire: a 780 m sphere-traced form with six claws and three floating halos.
- Exponential height fog, integrated exactly along each ray.
- Flood water: ripple normals, wake rings under the machine, one reflection bounce,
  canals that glow once the city wakes, and outlying settlements beyond the city edge.
- Canyon shot only (`Frame::canyon`): narrow towers along the avenue and four sky bridges.

### Summit (`scene_summit.cuh`)
- Grooved dais, claws, cradle and a 15 m listening ring, with a soft distance-field
  shadow toward the moon.
- Cloud sea 85 m below: noise layers with a second lookup toward the moon for
  self-shading, and city lamps through the gaps.
- Both machines, each lighting the other.

### Orbit (`scene_orbit.cuh`)
- Analytic planet: noise continents, cloud layer, crescent sunlight, atmospheric rim.
- Night-side settlements from three scales of cellular noise, revealed by a spreading wave.
- Galaxy band, stars and what is left of the moon.

## Sky (`sky.cuh`)

Dusk gradient, two star layers, aurora, low cloud, and a moon split into three fragments
along noisy fracture lines, with glowing edges and a ring of rubble.

## Signals

A signal is an expanding spherical shell. `pulseAt(point)` lights surfaces as the front
crosses them; `shellGlow(ray)` computes the path length through the shell analytically to
give it a faint presence in the air.

## Particles (`particles.cuh`)

A particle is a pure function of (emitter, index, time), so there is no simulation state
and any frame renders on its own.

| Type | Use |
|---|---|
| `PT_DUST` | Drifting motes lit by the machines and the signal |
| `PT_WAKE` | Sparks shed behind the flying machine |
| `PT_STREAM` | Braided arcs from the keeper to the newcomer |
| `PT_EMBERS` | What rises when the keeper goes out |
| `PT_BURST` | The broadcast |

Each is splatted as a capsule from its position at shutter open to shutter close, sized
by projected radius and circle of confusion, with its energy spread over that area.
Occlusion uses a 9-tap filtered depth test.

## Post (`post.cuh`)

Bloom (7 levels, first downsample weighted against hot pixels) → blue anamorphic streaks
→ chromatic aberration → exposure and vignette → split toning → ACES fit → fades → sRGB
→ triangular film grain and dither.

## Titles (`font.h`)

Capitals, digits and punctuation as polylines on a 4 × 6 grid, drawn antialiased with a
soft glow on the CPU. Subtitles sit in the lower letterbox bar.
