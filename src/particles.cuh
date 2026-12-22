// particles.cuh — dust, wakes, the memory stream and embers.
// Every particle is a pure function of (index, time): no state, so any frame can be
// rendered on its own. Each is splatted as a motion-blurred, depth-of-field streak.
#pragma once
#include "sky.cuh"

enum EmitterType { PT_DUST = 0, PT_WAKE, PT_STREAM, PT_EMBERS, PT_BURST };

struct Emitter {
    int type, count;
    V3 a, b;        // meaning depends on type
    float size;     // world radius
    float gain;
    float spread;
    float t0;       // start time
    V3 color;
    uint32_t seed;
};

HD V3 particleRand(uint32_t h) { return V3(u01(hashu(h + 1)), u01(hashu(h + 2)), u01(hashu(h + 3))); }

__device__ inline bool particleAt(const Emitter &e, int i, float time, V3 &p, float &alpha) {
    uint32_t h = hashu(e.seed * 7919u + (uint32_t)i);
    V3 r = particleRand(h);
    float ph = u01(hashu(h + 9)), sp = u01(hashu(h + 10));
    alpha = 1.f;
    if (e.type == PT_DUST) {
        // a box of drifting motes centred on `a`, extent `b`
        V3 drift(sinf(time * 0.21f + ph * TAU) * 0.25f, time * 0.035f * (sp - 0.35f), cosf(time * 0.17f + ph * 11.f) * 0.25f);
        V3 q = r + V3(drift.x / e.b.x, drift.y / e.b.y, drift.z / e.b.z);
        q = V3(fractf(q.x), fractf(q.y), fractf(q.z));
        p = e.a + (q - V3(0.5f)) * e.b;
        float edge = fminf(fminf(fminf(q.x, 1 - q.x), fminf(q.y, 1 - q.y)), fminf(q.z, 1 - q.z));
        alpha = sat(edge * 12.f) * (0.35f + 0.65f * sp * sp);
        return true;
    }
    if (e.type == PT_WAKE) {
        // sparks shed behind a mover at `a` travelling with velocity `b`
        float life = 0.5f + 1.1f * sp;
        float age = fractf(time / life + ph) * life;
        V3 jitter = (r - V3(0.5f)) * e.spread;
        float sw = age * 5.f + ph * TAU;
        p = e.a - e.b * (age * 0.55f) + jitter * (0.35f + 2.2f * age) + V3(cosf(sw), sinf(sw * 0.7f), sinf(sw)) * (0.12f * age);
        alpha = sqr(1.f - age / life);
        return true;
    }
    if (e.type == PT_STREAM) {
        // memory flowing from `a` to `b` on braided arcs
        float life = 1.5f + 1.2f * sp;
        float tt = time - e.t0 - ph * 2.2f;
        if (tt < 0.f) return false;
        float s = fractf(tt / life);
        V3 ab = e.b - e.a;
        V3 up(0, 1, 0);
        V3 side = normalize(cross(ab, up));
        float tw = s * 7.f + floorf(r.x * 3.f) * (TAU / 3.f) + time * 1.3f;
        float rad = e.spread * sinf(PI * s) * (0.45f + 0.75f * r.y);
        V3 lift = up * (sinf(PI * s) * 0.45f);
        p = e.a + ab * s + lift + (side * cosf(tw) + up * sinf(tw)) * rad + (r - V3(0.5f)) * (0.22f * sinf(PI * s));
        alpha = smooth(0.f, 0.12f, s) * smooth(1.f, 0.85f, s);
        return true;
    }
    if (e.type == PT_EMBERS) {
        // what is left of a light, rising and dispersing from `a`
        float tt = time - e.t0 - ph * 1.6f;
        if (tt < 0.f) return false;
        V3 dir = normalize(r - V3(0.5f));
        p = e.a + dir * (0.4f + (1.f - expf(-tt * 0.8f)) * e.spread * sp) + V3(0, tt * tt * 0.12f + tt * 0.25f, 0);
        p += V3(sinf(tt * 1.7f + ph * 30.f), cosf(tt * 1.1f + sp * 20.f), sinf(tt * 1.3f + r.z * 25.f)) * (0.18f * tt);
        alpha = smooth(0.f, 0.25f, tt) * expf(-tt * 0.45f);
        return true;
    }
    if (e.type == PT_BURST) {
        float tt = time - e.t0;
        if (tt < 0.f) return false;
        V3 dir = normalize(r - V3(0.5f));
        dir.y *= 0.25f;
        float v = e.spread * (0.35f + 0.65f * sp);
        p = e.a + dir * (v * (1.f - expf(-tt * 1.6f)) / 1.6f + 1.0f);
        alpha = expf(-tt * 1.4f);
        return true;
    }
    return false;
}

__global__ void particleKernel(float4 *hdr, const float *depth, const Emitter e, const Frame f, int W, int H) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= e.count) return;
    V3 pw0, pw1;
    float a0, a1;
    float shutter = 0.5f / 24.f;
    if (!particleAt(e, i, f.time, pw0, a0)) return;
    Emitter e1 = e;
    if (e.type == PT_WAKE) e1.a = e.a + e.b * shutter;
    if (!particleAt(e1, i, f.time + shutter, pw1, a1)) return;
    if (len(pw1 - pw0) > 6.f) { pw1 = pw0; }

    float sx[2], sy[2], z[2];
    for (int k = 0; k < 2; k++) {
        const Cam &c = f.cam[k];
        V3 d = (k ? pw1 : pw0) - c.pos;
        z[k] = dot(d, c.fwd);
        if (z[k] < 0.15f) return;
        sx[k] = (dot(d, c.right) / (z[k] * c.tanHalf) + 1.f) * 0.5f * W;
        sy[k] = 0.5f * H - dot(d, c.up) / (z[k] * c.tanHalf) * 0.5f * W;
    }
    const Cam &c = f.cam[0];
    float zm = 0.5f * (z[0] + z[1]);
    float pxPerUnit = 0.5f * W / c.tanHalf;
    float rGeom = e.size * pxPerUnit / zm;
    float coc = c.aperture * fabsf(zm - c.focus) / fmaxf(c.focus, 0.01f) * pxPerUnit / zm;
    float rr = clampf(sqrtf(rGeom * rGeom + coc * coc), 0.85f, 0.022f * W);
    // energy is conserved as a mote defocuses or streaks
    float lenPx = sqrtf(sqr(sx[1] - sx[0]) + sqr(sy[1] - sy[0]));
    float energy = fminf(rGeom * rGeom, 16.f) / (rr * rr) / (1.f + lenPx / (2.5f * rr));
    float gain = e.gain * a0 * fmaxf(energy, 0.f);
    if (gain < 0.002f) return;

    V3 color = e.color;
    if (e.type == PT_DUST) {
        CoreXf cores[2] = {makeCore(f.core[0], f.core[1], 0.f), makeCore(f.old[0], f.old[1], 0.f)};
        V3 lit = e.color * 0.05f;
        for (int k = 0; k < 2; k++) {
            if (!cores[k].visible) continue;
            V3 d = pw0 - cores[k].c;
            float r2 = dot(d, d);
            lit += cores[k].col * (coreMask(cores[k], normalize(d)) * cores[k].heart * cores[k].power * 0.55f / (1.f + r2));
        }
        for (int k = 0; k < 2; k++) lit += V3(1.f, 0.46f, 0.12f) * (pulseAt(f.pulse[k], pw0) * 1.4f);
        color = lit;
    }
    V3 v = color * gain;

    float ax = sx[0], ay = sy[0], bx = sx[1], by = sy[1];
    int x0 = max(0, (int)floorf(fminf(ax, bx) - rr - 1)), x1 = min(W - 1, (int)ceilf(fmaxf(ax, bx) + rr + 1));
    int y0 = max(0, (int)floorf(fminf(ay, by) - rr - 1)), y1 = min(H - 1, (int)ceilf(fmaxf(ay, by) + rr + 1));
    if ((x1 - x0) * (y1 - y0) > 40000) return;
    float dx = bx - ax, dy = by - ay, l2 = dx * dx + dy * dy + 1e-4f;
    bool bokeh = coc > rGeom * 1.5f && rr > 3.f && lenPx < rr;
    for (int y = y0; y <= y1; y++)
        for (int x = x0; x <= x1; x++) {
            int idx = y * W + x;
            // percentage-closer test: scene depth is one jittered lens sample, so filter it
            float vis = 0.f;
            for (int ky = -2; ky <= 2; ky += 2)
                for (int kx = -2; kx <= 2; kx += 2) {
                    int qx = min(W - 1, max(0, x + kx)), qy = min(H - 1, max(0, y + ky));
                    vis += zm <= depth[qy * W + qx] + 0.3f ? (1.f / 9.f) : 0.f;
                }
            if (vis <= 0.f) continue;
            float px = x + 0.5f - ax, py = y + 0.5f - ay;
            float t = sat((px * dx + py * dy) / l2);
            float q = sqrtf(sqr(px - t * dx) + sqr(py - t * dy)) / rr;
            float w = bokeh ? smooth(1.05f, 0.8f, q) * (0.75f + 0.35f * q * q) : expf(-q * q * 2.2f);
            w *= vis;
            if (w < 0.003f) continue;
            atomicAdd(&hdr[idx].x, v.x * w);
            atomicAdd(&hdr[idx].y, v.y * w);
            atomicAdd(&hdr[idx].z, v.z * w);
        }
}
