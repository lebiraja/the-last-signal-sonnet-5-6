// scene_orbit.cuh — the planet at night, waking; and, far away, an answer.
#pragma once
#include "sky.cuh"

HD V3 replyDirection() { return normalize(V3(0.34f, 0.20f, -1.0f)); }

// cellular distances on the sphere: returns (F1, F2-F1)
__device__ inline V2 cell3(V3 p) {
    int ix = (int)floorf(p.x), iy = (int)floorf(p.y), iz = (int)floorf(p.z);
    float a = 9.f, b = 9.f;
    for (int z = -1; z <= 1; z++)
        for (int y = -1; y <= 1; y++)
            for (int x = -1; x <= 1; x++) {
                uint32_t h = hash3u(ix + x, iy + y, iz + z);
                V3 c(ix + x + u01(h), iy + y + u01(hashu(h + 1)), iz + z + u01(hashu(h + 2)));
                float d = len(p - c);
                if (d < a) { b = a; a = d; } else if (d < b) b = d;
            }
    return V2(a, b - a);
}

__device__ inline V3 shadeOrbit(V3 ro, V3 rd, const Frame &f, float &depth) {
    V3 sun = normalize(V3(-0.85f, 0.28f, -0.50f));
    V3 origin = normalize(V3(-0.10f, 0.42f, 0.90f));  // where the city stands
    float t0, t1;
    bool hit = raySphere(ro, rd, V3(0.f), 1.0f, t0, t1) && t0 > 0.f;
    V3 col(0.f);
    depth = 1e9f;
    if (!hit) {
        col = stars(rd) * 0.8f;
        // the plane of the galaxy
        float band = gauss(dot(rd, normalize(V3(0.35f, 0.9f, 0.25f))), 0.17f);
        float neb = fbm(rd * 7.f, 5);
        col += V3(0.010f, 0.012f, 0.020f) * (band * neb * neb * 2.2f) + V3(0.0008f, 0.0012f, 0.0025f);
        // what is left of the moon
        float cover;
        V3 md = moonDirection();
        V3 right = normalize(cross(md, V3(0, 1, 0)));
        V3 up = cross(right, md);
        V3 mdir = normalize(V3(-0.43f, 0.13f, -1.0f));
        float cd = dot(rd, mdir);
        if (cd > 0.9f) {
            V3 rr = normalize(cross(mdir, V3(0, 1, 0))), uu = cross(rr, mdir);
            float sx = dot(rd, rr) / cd * 3.6f, sy = dot(rd, uu) / cd * 3.6f;
            V3 remap = normalize(md + right * sx + up * sy);
            col += moon(remap, f.time, cover) * 0.8f;
        }
    } else {
        depth = t0;
        V3 p = ro + rd * t0;
        V3 n = normalize(p);
        float land = fbm(n * 2.3f + V3(4.f, 1.f, 7.f), 6);
        float lm = smooth(0.485f, 0.505f, land);
        float day = smooth(-0.08f, 0.35f, dot(n, sun));
        V3 ocean(0.006f, 0.016f, 0.038f), ground(0.050f, 0.048f, 0.036f);
        V3 alb = mix(ocean, ground * (0.5f + fbm(n * 14.f, 4)), lm);
        float cloud = smooth(0.48f, 0.72f, fbm(n * 4.2f + V3(fbm(n * 3.f, 3) * 2.2f, f.time * 0.008f, 0.f), 6));
        col = alb * (day * 2.2f + 0.05f);
        col = mix(col, V3(0.55f, 0.58f, 0.62f) * (day * 1.1f + 0.012f), cloud * 0.75f);
        float spec = powf(fmaxf(dot(reflect(rd, n), sun), 0.f), 60.f);
        col += V3(1.0f, 0.65f, 0.4f) * (spec * (1.f - lm) * (1.f - cloud) * 1.5f);
        // the wave of waking light
        float ang = acosf(clampf(dot(n, origin), -1.f, 1.f));
        float wake = smooth(ang - 0.05f, ang + 0.05f, f.planetWave);
        float night = 1.f - day;
        if (wake > 0.f && night > 0.f) {
            V2 c1 = cell3(n * 11.f);
            V2 c2 = cell3(n * 34.f + V3(3.f));
            float cluster = smooth(0.36f, 0.68f, fbm(n * 6.5f + V3(2.f, 9.f, 4.f), 5));
            float web = gauss(c1.y, 0.012f) * 0.20f + gauss(c2.y, 0.035f) * 0.55f * cluster;
            V2 c3 = cell3(n * 95.f);
            float nodes = gauss(c3.x, 0.22f) * cluster * cluster * 2.6f + gauss(c2.x, 0.13f) * cluster * 1.2f + gauss(c1.x, 0.07f) * 2.5f;
            float run = 0.65f + 0.7f * gauss(fractf(ang * 3.0f - f.time * 0.9f) - 0.5f, 0.10f);
            float mask = 0.16f + 0.84f * lm;
            col += V3(1.0f, 0.56f, 0.18f) * ((web * run + nodes) * mask * wake * night * (1.f - 0.45f * cloud) * 0.85f);
        }
        col += AMBER * (gauss(ang - f.planetWave, 0.018f) * night * 1.1f);
        col += AMBER * (gauss(ang, 0.018f) * 3.f);
        // limb haze
        float mu = sat(-dot(rd, n));
        V3 atm = mix(V3(1.0f, 0.42f, 0.18f), V3(0.18f, 0.45f, 0.95f), smooth(-0.05f, 0.4f, dot(n, sun)));
        col += atm * (powf(1.f - mu, 3.5f) * smooth(-0.35f, 0.3f, dot(n, sun)) * 1.6f);
        col += V3(0.02f, 0.05f, 0.10f) * powf(1.f - mu, 5.f);
    }
    // thin atmosphere shell beyond the limb
    {
        float b = dot(ro, rd);
        float h = sqrtf(fmaxf(dot(ro, ro) - b * b, 0.f));
        if (!hit && b < 0.f) {
            V3 q = normalize(ro + rd * (-b));
            float s = dot(q, sun);
            V3 atm = mix(V3(1.0f, 0.40f, 0.16f), V3(0.20f, 0.50f, 1.0f), smooth(-0.1f, 0.35f, s));
            col += atm * (expf(-fmaxf(h - 1.f, 0.f) / 0.018f) * smooth(-0.35f, 0.35f, s) * 1.3f);
            col += V3(0.012f, 0.030f, 0.07f) * expf(-fmaxf(h - 1.f, 0.f) / 0.03f);
        }
    }
    return col;
}
