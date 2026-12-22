// scene_vault.cuh — the underground archive: rows of dead memory monoliths on a
// flooded floor. Geometry is traced exactly with a 2D grid walk (no ray-march steps).
#pragma once
#include "sky.cuh"

static constexpr float VCW = 3.6f;   // cell width  (x)
static constexpr float VCD = 4.0f;   // cell depth  (z)
static constexpr float VCEIL = 24.f;
static constexpr float VHOLE = 6.0f; // shaft mouth radius in the ceiling

struct Slab { V3 c, h; int pillar; uint32_t id; };

__device__ inline bool vaultSlab(int ix, int iz, Slab &s) {
    float cx = (ix + 0.5f) * VCW, cz = (iz + 0.5f) * VCD;
    if (cx * cx + cz * cz < 78.f) return false;
    if (fabsf(cx) < 4.8f) return false;
    if (cx * cx > 3600.f || cz < -130.f || cz > 90.f) return false;
    uint32_t h = hash2u(ix, iz);
    s.id = h;
    int mx = ((ix % 5) + 5) % 5, mz = ((iz % 5) + 5) % 5;
    if (mx == 2 && mz == 0) {
        s.pillar = 1;
        s.c = V3(cx, VCEIL * 0.5f, cz);
        s.h = V3(0.85f, VCEIL * 0.5f, 0.85f);
        return true;
    }
    if (u01(h) < 0.07f) return false;
    float ht = 4.2f + 2.6f * u01(hashu(h + 3)) * u01(hashu(h + 4)) + (u01(hashu(h + 9)) < 0.05f ? 2.5f : 0.f);
    s.pillar = 0;
    s.c = V3(cx, ht * 0.5f, cz);
    s.h = V3(0.55f, ht * 0.5f, 1.35f);
    return true;
}

__device__ inline float vaultWalk(V3 ro, V3 rd, float tmax, Slab &hit, V3 &n, int maxSteps) {
    int ix = (int)floorf(ro.x / VCW), iz = (int)floorf(ro.z / VCD);
    int sx = rd.x > 0 ? 1 : -1, sz = rd.z > 0 ? 1 : -1;
    float dx = fabsf(rd.x) > 1e-6f ? VCW / fabsf(rd.x) : 1e12f;
    float dz = fabsf(rd.z) > 1e-6f ? VCD / fabsf(rd.z) : 1e12f;
    float tx = fabsf(rd.x) > 1e-6f ? (((ix + (sx > 0 ? 1 : 0)) * VCW) - ro.x) / rd.x : 1e12f;
    float tz = fabsf(rd.z) > 1e-6f ? (((iz + (sz > 0 ? 1 : 0)) * VCD) - ro.z) / rd.z : 1e12f;
    float t = 0.f;
    for (int i = 0; i < maxSteps && t < tmax; i++) {
        Slab s;
        if (vaultSlab(ix, iz, s)) {
            V3 nn;
            float th = rayBox(ro, rd, s.c, s.h, nn);
            if (th >= 0.f && th < tmax) { hit = s; n = nn; return th; }
        }
        if (tx < tz) { t = tx; tx += dx; ix += sx; }
        else { t = tz; tz += dz; iz += sz; }
    }
    return -1.f;
}

struct VaultLights {
    CoreXf core;
    const Frame *f;
};

__device__ inline V3 vaultAmbient(V3 n) {
    return mix(V3(0.008f, 0.014f, 0.020f), V3(0.035f, 0.060f, 0.088f), n.y * 0.5f + 0.5f);
}

// Cracks in the ceiling far down the hall let thin columns of light through.
static constexpr int NCOL = 7;
__device__ inline V3 vaultColumnPos(int i) {
    const float x[NCOL] = {-12.6f, 16.2f, -27.f, 9.0f, -16.2f, 30.6f, 1.8f};
    const float z[NCOL] = {-22.f, -38.f, -54.f, -70.f, -94.f, -86.f, -118.f};
    return V3(x[i], 0.f, z[i]);
}
__device__ inline V3 vaultColumnLight(V3 p, V3 n) {
    V3 sum(0.f);
    for (int i = 0; i < NCOL; i++) {
        V3 c = vaultColumnPos(i);
        V3 d(c.x - p.x, 0.f, c.z - p.z);
        float r2 = dot(d, d);
        float k = expf(-r2 / 46.f);
        if (k < 0.004f) continue;
        V3 l = normalize(d + V3(0, 7.f, 0));
        sum += V3(0.16f, 0.34f, 0.52f) * (k * (0.15f + fmaxf(dot(n, l), 0.f)) * 3.2f);
    }
    return sum;
}
// exact line integral of a gaussian column of lit dust: no noise at all
__device__ inline float vaultColumnAir(V3 ro, V3 rd, float tmax, V3 c, float w) {
    float vx = rd.x, vz = rd.z, v2 = vx * vx + vz * vz;
    if (v2 < 1e-6f) return 0.f;
    float v = sqrtf(v2);
    float ox = ro.x - c.x, oz = ro.z - c.z;
    float t0 = -(ox * vx + oz * vz) / v2;
    float dx = ox + vx * t0, dz = oz + vz * t0;
    float k = expf(-(dx * dx + dz * dz) / (w * w));
    if (k < 0.002f) return 0.f;
    float integ = k * w * 0.886227f / v * (erff(v * (tmax - t0) / w) - erff(-v * t0 / w));
    float tm = clampf(t0, 0.f, tmax);
    float y = ro.y + rd.y * tm;
    return integ * smooth(-1.f, 16.f, y) * expf(-tm * 0.010f);
}

// Light arriving from the mouth of the shaft above: the only daylight down here.
__device__ inline V3 vaultShaftLight(V3 p, V3 n) {
    V3 src(0.f, VCEIL + 6.f, -1.5f);
    V3 d = src - p;
    float r2 = dot(d, d);
    d = normalize(d);
    float cone = smooth(0.90f, 0.985f, d.y);
    return V3(0.30f, 0.52f, 0.75f) * (cone * fmaxf(dot(n, d), 0.f) * 330.f / (20.f + r2));
}

__device__ inline V3 vaultSurface(V3 p, V3 n, V3 rd, const Slab &s, const VaultLights &L, float jit) {
    const Frame &f = *L.f;
    V3 lp = p - s.c;
    // coordinates across the face
    float u = fabsf(n.x) > 0.5f ? lp.z : lp.x;
    float hu = fabsf(n.x) > 0.5f ? s.h.z : s.h.x;
    float v = p.y;
    float top = fabsf(n.y) > 0.5f ? 1.f : 0.f;
    float edge = fminf(hu - fabsf(u), s.h.y - fabsf(lp.y));
    float frame = smooth(0.10f, 0.085f, edge);
    float groove = 0.f, panel = 1.f;
    V3 bump = n;
    if (!s.pillar) {
        float row = v / 0.22f;
        groove = smooth(0.36f, 0.46f, fabsf(fractf(row) - 0.5f));
        float bay = floorf(row / 6.f);
        float col = floorf((u + 4.f) / 0.9f);
        panel = 0.55f + 0.7f * hash3((int)bay, (int)col, (int)s.id);
        bump = normalize(n + V3(0, (fractf(row) > 0.5f ? 0.5f : -0.5f) * groove, 0));
    } else {
        float row = v / 1.5f;
        groove = smooth(0.46f, 0.49f, fabsf(fractf(row) - 0.5f));
        panel = 0.75f + 0.4f * hash2((int)floorf(row), (int)s.id);
    }
    float grime = fbm(p * 2.3f, 4);
    V3 alb = V3(0.11f, 0.115f, 0.125f) * panel * (0.55f + 0.9f * grime) * (1.f - 0.6f * groove);
    if (frame > 0.f) { alb = mix(alb, V3(0.22f, 0.21f, 0.20f) * (0.6f + grime), frame); bump = n; }

    V3 col = alb * (vaultAmbient(bump) * 1.3f + vaultShaftLight(p, bump) + vaultColumnLight(p, bump));
    col += vaultColumnLight(p, bump) * (frame * 0.035f);
    // the core's light, with soft shadows from a jittered emitter
    float dist; V3 l;
    V3 cl = coreLight(L.core, p, bump, dist, l);
    if (cl.x + cl.y + cl.z > 0.0006f) {
        V3 jp = L.core.c + V3(hash1((int)(jit * 65535.f)) - 0.5f, hash1((int)(jit * 65535.f) + 7) - 0.5f,
                              hash1((int)(jit * 65535.f) + 13) - 0.5f) * 0.6f;
        V3 ld = jp - p;
        float ldist = len(ld);
        ld = ld * (1.f / ldist);
        Slab sh; V3 sn;
        if (vaultWalk(p + n * 0.01f, ld, ldist, sh, sn, 24) < 0.f) {
            col += alb * cl;
            float spec = powf(fmaxf(dot(reflect(rd, bump), l), 0.f), 40.f);
            col += cl * (spec * (0.25f + frame));
        }
    }
    // status lamps: a few still remember how to blink
    if (!s.pillar && top < 0.5f) {
        V2 g(u / 0.11f, v / 0.22f);
        int gx = (int)floorf(g.x), gy = (int)floorf(g.y);
        uint32_t h = hash3u(gx, gy, (int)s.id);
        if (u01(h) < 0.022f && edge > 0.12f) {
            V2 q(g.x - gx - 0.5f, (g.y - gy - 0.5f) * 2.f);
            float dotm = smooth(0.30f, 0.16f, len(q));
            float blink = smooth(0.2f, 0.8f, sinf(f.time * (0.7f + 2.f * u01(hashu(h + 1))) + 40.f * u01(hashu(h + 2))));
            V3 lc = u01(hashu(h + 3)) < 0.8f ? V3(0.1f, 0.7f, 0.9f) : AMBER;
            float woke = L.core.heart * smooth(0.f, 6.f, 34.f - len(p - L.core.c));
            col += lc * (dotm * (0.10f + 0.9f * blink * woke) * 1.3f);
        }
    }
    // the signal sweeping through
    for (int i = 0; i < 2; i++) {
        float w = pulseAt(f.pulse[i], p);
        if (w > 0.001f) {
            float trace = frame * 3.2f + groove * 0.55f + 0.05f + top * 0.6f;
            V2 g(u / 0.45f, v / 0.66f);
            float circuit = hash3((int)floorf(g.x), (int)floorf(g.y), (int)s.id) < 0.10f ? 0.8f : 0.f;
            col += AMBER * (w * (trace + circuit * smooth(0.45f, 0.35f, fabsf(fractf(g.y) - 0.5f))));
            col += alb * AMBER * (w * 1.6f);
        }
    }
    return col;
}

__device__ inline V3 vaultCeiling(V3 p, const VaultLights &L) {
    const Frame &f = *L.f;
    float r = sqrtf(p.x * p.x + p.z * p.z);
    if (r < VHOLE) {
        // looking up the shaft: a long dark tube ending in a small pale light
        float a = atan2f(p.z, p.x);
        float rim = smooth(VHOLE - 1.6f, VHOLE, r);
        V3 c = V3(0.55f, 0.85f, 1.15f) * (smooth(2.6f, 0.5f, r) * 1.6f);
        c += V3(0.02f, 0.035f, 0.05f) * (1.f - rim) * (0.6f + 0.4f * smooth(0.4f, 0.5f, fabsf(fractf(r * 1.6f) - 0.5f)));
        c += V3(0.01f, 0.02f, 0.03f) * rim * (0.5f + 0.5f * sinf(a * 24.f));
        for (int i = 0; i < 2; i++)
            if (f.pulse[i].radius >= 0.f)
                c += AMBER * (f.pulse[i].amp * 2.5f * gauss(r - VHOLE * fractf(f.pulse[i].radius / 14.f), 0.35f) * gauss(f.pulse[i].radius, 25.f));
        return c;
    }
    float gx = fabsf(fractf(p.x / 7.2f) - 0.5f), gz = fabsf(fractf(p.z / 8.f) - 0.5f);
    float beam = fmaxf(smooth(0.40f, 0.42f, gx), smooth(0.40f, 0.42f, gz));
    float rib = gauss(r - VHOLE - 0.5f, 0.35f) + gauss(r - VHOLE - 2.2f, 0.12f);
    V3 alb = V3(0.09f, 0.095f, 0.10f) * (0.5f + fbm(p * 0.8f, 3)) * (0.6f + 0.7f * beam + rib);
    float dist; V3 l;
    V3 cl = coreLight(L.core, p, V3(0, -1, 0), dist, l);
    V3 col = alb * (vaultAmbient(V3(0, -1, 0)) * 2.f + cl * 1.3f);
    for (int i = 0; i < NCOL; i++) {
        V3 c = vaultColumnPos(i);
        float d = sqrtf(sqr(p.x - c.x) + sqr(p.z - c.z));
        col += V3(0.35f, 0.65f, 0.95f) * (smooth(2.6f, 1.6f, d + 0.7f * fbm(p * 1.1f, 3)) * 1.8f);
    }
    col += V3(0.25f, 0.5f, 0.75f) * (gauss(r - VHOLE, 0.06f) * 0.7f);
    for (int i = 0; i < 2; i++) col += AMBER * (pulseAt(f.pulse[i], p) * (beam * 0.25f + rib * 1.2f));
    return col;
}

// Everything except the floor's own reflection.
__device__ inline V3 vaultRadiance(V3 ro, V3 rd, const VaultLights &L, float jit, float &tHit, int steps) {
    float tmax = 220.f;
    int kind = 0;
    if (rd.y > 1e-5f) { float t = (VCEIL - ro.y) / rd.y; if (t > 0 && t < tmax) { tmax = t; kind = 2; } }
    Slab s; V3 n;
    float ts = vaultWalk(ro, rd, tmax, s, n, steps);
    V3 col(0.f);
    if (ts >= 0.f) {
        tmax = ts;
        col = vaultSurface(ro + rd * ts, n, rd, s, L, jit);
    } else if (kind == 2) {
        col = vaultCeiling(ro + rd * tmax, L);
    }
    CoreHit ch;
    if (coreTrace(L.core, ro, rd, tmax, ch)) {
        Env env{normalize(V3(0.1f, 1.f, -0.25f)), V3(0.20f, 0.36f, 0.52f), V3(0.018f, 0.030f, 0.045f), V3(0.004f, 0.006f, 0.008f)};
        float amber = 0.f;
        for (int i = 0; i < 2; i++) amber += pulseAt(L.f->pulse[i], L.core.c);
        env.ambUp += AMBER * (amber * 0.35f);
        col = coreShade(L.core, ch, rd, env, L.f->time);
        tmax = ch.t;
    }
    tHit = tmax;
    return col;
}

__device__ inline V3 shadeVault(V3 ro, V3 rd, const Frame &f, const CoreXf &core, float u1, float u2, float &depth) {
    VaultLights L{core, &f};
    float tFloor = rd.y < -1e-5f ? -ro.y / rd.y : 1e9f;
    float tHit;
    V3 col = vaultRadiance(ro, rd, L, u2, tHit, 90);
    if (tFloor < tHit) {
        tHit = tFloor;
        V3 p = ro + rd * tFloor;
        // flooded floor: still water with broad puddle boundaries over worn tiles
        float wet = smooth(0.38f, 0.56f, fbm(V3(p.x * 0.23f, p.z * 0.23f, 0.f), 4));
        float rip = 0.004f + (1.f - wet) * 0.07f;
        V3 n = normalize(V3((vnoise(V3(p.x * 3.1f, p.z * 3.1f, f.time * 0.35f)) - 0.5f) * rip * 2.f, 1.f,
                            (vnoise(V3(p.x * 3.1f + 19.f, p.z * 3.1f, f.time * 0.35f)) - 0.5f) * rip * 2.f));
        float gx = fabsf(fractf(p.x / 1.8f) - 0.5f), gz = fabsf(fractf(p.z / 1.8f) - 0.5f);
        float joint = fmaxf(smooth(0.485f, 0.495f, gx), smooth(0.485f, 0.495f, gz));
        V3 alb = V3(0.055f, 0.058f, 0.062f) * (0.5f + fbm(p * 1.7f, 4)) * (1.f - 0.6f * joint) * (1.f - 0.5f * wet);
        V3 c = alb * (vaultAmbient(V3(0, 1, 0)) + vaultShaftLight(p, V3(0, 1, 0)) + vaultColumnLight(p, V3(0, 1, 0)));
        float dist; V3 l;
        V3 cl = coreLight(core, p, V3(0, 1, 0), dist, l);
        Slab sh; V3 sn;
        if (cl.x + cl.y + cl.z > 0.0006f && vaultWalk(p + V3(0, 0.01f, 0), l, dist, sh, sn, 20) < 0.f) c += alb * cl;
        // centre line of the aisle
        float lane = gauss(fabsf(p.x) - 3.7f, 0.035f) * smooth(0.25f, 0.6f, vnoise(V3(p.z * 0.35f, p.x, 0)));
        float ring = gauss(sqrtf(p.x * p.x + p.z * p.z) - 3.0f, 0.03f) + gauss(sqrtf(p.x * p.x + p.z * p.z) - 3.35f, 0.015f);
        c += V3(0.05f, 0.45f, 0.65f) * ((lane * 0.12f + ring * 0.5f) * core.heart);
        for (int i = 0; i < 2; i++) {
            float w = pulseAt(f.pulse[i], p);
            c += AMBER * (w * (joint * 1.4f + 0.04f + lane + ring));
        }
        V3 r = reflect(rd, n);
        r.y = fabsf(r.y);
        float tr;
        V3 rc = vaultRadiance(p + V3(0, 0.005f, 0), r, L, u2, tr, 50);
        rc += coreHalo(core, p, r, tr);
        float cosv = sat(-dot(rd, n));
        float fres = 0.05f + 0.95f * powf(1.f - cosv, 4.f);
        c += rc * fres * (0.25f + 0.75f * wet) * (1.f - 0.5f * joint);
        col = c;
    }
    depth = tHit;

    // ---- air ----
    float sigma = 0.012f;
    float T = expf(-sigma * fminf(tHit, 200.f));
    V3 fog = V3(0.012f, 0.023f, 0.035f);
    col = col * T + fog * (1.f - T);
    col += coreHalo(core, ro, rd, tHit);
    for (int k = 0; k < 3; k++) col += coreVolume(core, ro, rd, fminf(tHit, 60.f), 0.022f, fractf(u1 + k / 3.f)) * 0.24f;
    for (int i = 0; i < NCOL; i++) {
        float k = vaultColumnAir(ro, rd, fminf(tHit, 200.f), vaultColumnPos(i), 2.3f);
        col += V3(0.20f, 0.42f, 0.66f) * (k * 0.020f);
    }
    // the column of pale light under the shaft mouth
    float a, b;
    if (rayCylY(ro, rd, VHOLE * 0.9f, a, b)) {
        a = fmaxf(a, 0.f); b = fminf(b, tHit);
        if (b > a) {
            float acc = 0.f, am = 0.f;
            const int N = 6;
            float dt = (b - a) / N;
            for (int i = 0; i < N; i++) {
                V3 p = ro + rd * (a + (i + u2) * dt);
                float r = sqrtf(p.x * p.x + p.z * p.z) / VHOLE;
                float dust = fbm(p * 0.55f + V3(0, -f.time * 0.25f, 0), 3);
                float streak = 0.35f + 1.3f * smooth(0.35f, 0.7f, vnoise(V3(p.x * 1.3f, p.z * 1.3f, 0.f)));
                float k = smooth(0.95f, 0.15f, r) * dust * streak * dt * expf(-sigma * len(p - ro));
                acc += k;
                for (int j = 0; j < 2; j++) am += k * pulseAt(f.pulse[j], p);
            }
            col += V3(0.20f, 0.40f, 0.62f) * (acc * 0.020f) + AMBER * (am * 0.09f);
        }
    }
    for (int i = 0; i < 2; i++) col += AMBER * (shellGlow(f.pulse[i], ro, rd, fminf(tHit, 150.f), 0.f) * 0.014f);
    return col;
}
