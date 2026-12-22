// scene_shaft.cuh — the kilometre-deep access shaft and the iris blast door at its head.
#pragma once
#include "sky.cuh"

static constexpr float SH_R = 7.0f;


HD float sdHex(V2 p, float r) {
    float kx = -0.8660254f, ky = 0.5f, kz = 0.57735027f;
    p = V2(fabsf(p.x), fabsf(p.y));
    float d = 2.f * fminf(kx * p.x + ky * p.y, 0.f);
    p = V2(p.x - d * kx, p.y - d * ky);
    p = V2(p.x - clampf(p.x, -kz * r, kz * r), p.y - r);
    return len(p) * (p.y > 0 ? 1.f : -1.f);
}

// signed distance to the door aperture edge: <0 inside the opening
__device__ inline float doorAperture(V2 q, float door) {
    float a = door * 1.15f;
    float c = cosf(a), s = sinf(a);
    V2 r(c * q.x - s * q.y, s * q.x + c * q.y);
    return sdHex(r, door * (SH_R + 1.0f) - 0.02f);
}

// wall distance (positive inside the shaft). mat: 1 wall, 2 rib, 3 lamp, 4 door
__device__ inline float shaftSDF(V3 p, float door, int &mat) {
    float rr = sqrtf(p.x * p.x + p.z * p.z);
    float a = atan2f(p.z, p.x);
    float seg = fabsf(fractf(a * (16.f / TAU)) - 0.5f);
    float depth = SH_R + 0.35f * smooth(0.40f, 0.36f, seg) * smooth(0.05f, 0.12f, fabsf(fractf(p.y / 3.2f) - 0.5f));
    float d = depth - rr;
    mat = 1;
    // heavy ring ribs
    float ym = (fractf(p.y / 12.8f) - 0.5f) * 12.8f;
    float rib = sdBox2(V2(rr - SH_R - 0.1f, ym), V2(0.75f, 0.45f)) - 0.05f;
    if (rib < d) { d = rib; mat = 2; }
    // vertical rails
    float ar = (fractf(a * (8.f / TAU)) - 0.5f) * (TAU / 8.f) * rr;
    float rail = sdBox2(V2(ar, rr - SH_R + 0.25f), V2(0.14f, 0.20f)) - 0.03f;
    if (rail < d) { d = rail; mat = 2; }
    // lamp blocks on every second rib
    float a4 = (fractf(a * (4.f / TAU) + 0.5f * 0.25f) - 0.5f) * (TAU / 4.f) * rr;
    float ym2 = (fractf(p.y / 12.8f + 0.25f) - 0.5f) * 12.8f;
    float lamp = sdBox3(V3(a4, ym2, rr - SH_R + 0.1f), V3(0.07f, 1.3f, 0.12f));
    if (lamp < d) { d = lamp; mat = 3; }
    // the iris door
    float slab = fabsf(p.y - SH_TOP) - 0.7f;
    if (slab < d) {
        float ap = -doorAperture(V2(p.x, p.z), door);
        float dd = fmaxf(slab, ap);
        if (dd < d) { d = dd; mat = 4; }
    }
    return d;
}

__device__ inline V3 shaftNormal(V3 p, float door) {
    const float e = 0.004f;
    int m;
    V3 k0(1, -1, -1), k1(-1, -1, 1), k2(-1, 1, -1), k3(1, 1, 1);
    return normalize(k0 * shaftSDF(p + k0 * e, door, m) + k1 * shaftSDF(p + k1 * e, door, m) +
                     k2 * shaftSDF(p + k2 * e, door, m) + k3 * shaftSDF(p + k3 * e, door, m));
}

__device__ inline V3 shaftSky(V3 rd) {
    float g = powf(sat(rd.y), 3.f);
    return mix(V3(0.45f, 0.62f, 0.85f), V3(2.6f, 2.9f, 3.2f), g);
}

__device__ inline V3 shadeShaft(V3 ro, V3 rd, const Frame &f, const CoreXf &core, float u1, float u2, float &depth) {
    float t = 0.f, tmax = 260.f;
    int mat = 0;
    bool hit = false;
    // skip the empty middle of the tube
    float c0, c1;
    if (rayCylY(ro, rd, SH_R - 0.7f, c0, c1) && c0 < 0.f && c1 > 0.f) {
        float tskip = c1;
        // ...but never past the door
        if (rd.y > 1e-4f && ro.y < SH_TOP - 0.8f) tskip = fminf(tskip, (SH_TOP - 0.8f - ro.y) / rd.y);
        t = fmaxf(0.f, tskip);
        tmax += t;
    }
    for (int i = 0; i < 220 && t < tmax; i++) {
        V3 p = ro + rd * t;
        float d = shaftSDF(p, f.door, mat);
        if (d < 0.0015f + t * 0.0004f) { hit = true; break; }
        t += d * 0.82f;
    }
    V3 col(0.f);
    float tHit = hit ? t : tmax;
    if (hit) {
        V3 p = ro + rd * t;
        V3 n = shaftNormal(p, f.door);
        float a = atan2f(p.z, p.x);
        float grime = fbm(V3(a * 9.f, p.y * 0.6f, len(V2(p.x, p.z))), 4);
        float streak = fbm(V3(a * 40.f, p.y * 0.08f, 0.f), 3);
        V3 alb = V3(0.11f, 0.11f, 0.115f) * (0.45f + grime) * (0.6f + 0.8f * streak);
        if (mat == 2) alb = V3(0.17f, 0.14f, 0.11f) * (0.4f + 1.1f * grime);
        if (mat == 4) {
            float ang = atan2f(p.z, p.x) + f.door * 1.15f + len(V2(p.x, p.z)) * 0.05f;
            float blade = smooth(0.47f, 0.495f, fabsf(fractf(ang * (6.f / TAU)) - 0.5f));
            alb = V3(0.16f, 0.15f, 0.14f) * (0.5f + grime) * (1.f - 0.75f * blade);
        }
        V3 amb = mix(V3(0.004f, 0.007f, 0.010f), V3(0.014f, 0.025f, 0.038f), n.y * 0.5f + 0.5f);
        col = alb * amb;
        if (mat == 4 && n.y < -0.5f) {
            float rr = len(V2(p.x, p.z));
            float ang = atan2f(p.z, p.x) + f.door * 1.15f + rr * 0.05f;
            float seam = gauss((fractf(ang * (6.f / TAU)) - 0.5f) * (TAU / 6.f) * fmaxf(rr, 0.5f), 0.045f);
            float lip = gauss(doorAperture(V2(p.x, p.z), f.door), 0.16f);
            float hub = gauss(rr - 0.9f, 0.05f) * (1.f - smooth(0.05f, 0.2f, f.door));
            float flick = 0.75f + 0.5f * vnoise(V3(rr * 1.7f, ang * 3.f, f.time * 3.f));
            col += V3(0.55f, 0.80f, 1.0f) * ((seam * flick + lip * 1.6f + hub) * 1.3f);
        }
        // skylight once the door parts
        if (f.door > 0.f) {
            float sp = smooth(0.f, 1.f, f.door);
            float dy = SH_TOP - p.y;
            V3 ld = normalize(V3(-p.x * 0.3f, fmaxf(dy, 3.f), -p.z * 0.3f));
            col += alb * V3(0.6f, 0.8f, 1.05f) * (fmaxf(dot(n, ld), 0.f) * sp * 9.f * expf(-fmaxf(dy, 0.f) / 30.f));
        }
        float dist; V3 l;
        V3 cl = coreLight(core, p, n, dist, l);
        col += alb * cl * 1.4f + cl * (powf(fmaxf(dot(reflect(rd, n), l), 0.f), 30.f) * 0.3f);
        if (mat == 3) {
            float id = floorf(p.y / 12.8f + 0.25f);
            V3 lc = hash1((int)id) < 0.72f ? V3(0.10f, 0.55f, 0.90f) : AMBER;
            col += lc * (2.4f * (hash1((int)id * 7 + (int)floorf(a * 2.f)) < 0.8f ? 1.f : 0.05f));
        }
        if (mat == 2) col += V3(0.05f, 0.35f, 0.55f) * (gauss(sqrtf(p.x * p.x + p.z * p.z) - (SH_R - 0.66f), 0.03f) * gauss((fractf(p.y / 12.8f) - 0.5f) * 12.8f + 0.38f, 0.06f) * 2.f);
        for (int i = 0; i < 2; i++) {
            float w = pulseAt(f.pulse[i], p);
            col += AMBER * (w * (mat == 2 ? 0.9f : 0.04f)) + alb * AMBER * (w * 3.f);
        }
    } else if (rd.y > 0) {
        col = shaftSky(rd) * smooth(0.f, 0.02f, f.door);
    }

    CoreHit ch;
    if (coreTrace(core, ro, rd, tHit, ch)) {
        float sky = smooth(0.f, 1.f, f.door);
        Env env{V3(0, 1, 0), V3(0.3f, 0.5f, 0.8f) * (0.3f + 2.f * sky), V3(0.02f, 0.04f, 0.06f), V3(0.005f, 0.008f, 0.012f)};
        for (int i = 0; i < 2; i++) env.ambUp += AMBER * (pulseAt(f.pulse[i], core.c) * 0.5f);
        col = coreShade(core, ch, rd, env, f.time);
        tHit = ch.t;
    }
    depth = tHit;

    float sigma = 0.008f;
    float T = expf(-sigma * tHit);
    col = col * T + V3(0.004f, 0.009f, 0.015f) * (1.f - T);
    col += coreHalo(core, ro, rd, tHit);
    for (int k = 0; k < 3; k++) col += coreVolume(core, ro, rd, fminf(tHit, 50.f), 0.030f, fractf(u1 + k / 3.f)) * 0.075f;

    // god rays falling through the opening door
    if (f.door > 0.001f) {
        float a, b;
        if (rayCylY(ro, rd, SH_R, a, b)) {
            a = fmaxf(a, 0.f); b = fminf(b, tHit);
            float ylo = SH_TOP - 75.f;
            if (rd.y > 1e-4f) { a = fmaxf(a, (ylo - ro.y) / rd.y); b = fminf(b, (SH_TOP - 0.8f - ro.y) / rd.y); }
            if (b > a) {
                const int N = 20;
                float dt = (b - a) / N, acc = 0.f;
                for (int i = 0; i < N; i++) {
                    V3 p = ro + rd * (a + (i + u2) * dt);
                    // sun slightly off axis, so the beams slant
                    float dy = SH_TOP - p.y;
                    V2 q(p.x + dy * 0.10f, p.z + dy * 0.06f);
                    float ap = doorAperture(q, f.door);
                    if (ap < 0.f) {
                        float dust = 0.35f + 1.3f * fbm(p * 0.45f + V3(0, -f.time * 0.6f, 0), 3);
                        acc += smooth(0.f, -0.5f, ap) * dust * expf(-fmaxf(dy, 0.f) / 42.f) * dt;
                    }
                }
                col += V3(0.55f, 0.72f, 0.95f) * (acc * 0.030f);
            }
        }
    }
    for (int i = 0; i < 2; i++) col += AMBER * (shellGlow(f.pulse[i], ro, rd, fminf(tHit, 120.f), 0.f) * 0.09f);
    return col;
}
