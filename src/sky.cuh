// sky.cuh — the world above: dusk gradient, stars, aurora and a broken moon.
#pragma once
#include "core.cuh"

static constexpr float MOON_R = 0.175f;  // angular radius

HD V3 moonDirection() { return normalize(V3(-0.16f, 0.235f, -1.0f)); }
HD V3 moonLightDir() { return normalize(V3(-0.55f, 0.45f, -0.7f)); }

__device__ inline V3 skyGradient(V3 d) {
    float y = fmaxf(d.y, 0.f);
    V3 zen(0.0035f, 0.0075f, 0.022f), mid(0.012f, 0.032f, 0.070f), hor(0.055f, 0.110f, 0.150f);
    V3 c = mix(hor, mid, smooth(0.f, 0.16f, y));
    c = mix(c, zen, smooth(0.12f, 0.75f, y));
    // the last of an old sunset under the moon
    V3 md = moonDirection();
    float az = fmaxf(dot(normalize(V3(d.x, 0, d.z)), normalize(V3(md.x, 0, md.z))), 0.f);
    c += V3(0.20f, 0.075f, 0.035f) * (powf(az, 6.f) * expf(-y * 22.f));
    c += V3(0.010f, 0.030f, 0.050f) * powf(fmaxf(dot(d, md), 0.f), 8.f);
    return c;
}

__device__ inline V3 stars(V3 d) {
    V3 c(0.f);
    for (int l = 0; l < 2; l++) {
        float sc = l == 0 ? 160.f : 420.f;
        V3 p = d * sc;
        int ix = (int)floorf(p.x), iy = (int)floorf(p.y), iz = (int)floorf(p.z);
        uint32_t h = hash3u(ix, iy, iz + l * 1000);
        if (u01(h) < (l == 0 ? 0.035f : 0.055f)) {
            V3 sp(ix + 0.25f + 0.5f * u01(hashu(h + 1)), iy + 0.25f + 0.5f * u01(hashu(h + 2)), iz + 0.25f + 0.5f * u01(hashu(h + 3)));
            float r = len(p - sp);
            float m = powf(u01(hashu(h + 4)), 5.f);
            V3 tint = mix(V3(0.65f, 0.78f, 1.f), V3(1.f, 0.85f, 0.7f), u01(hashu(h + 5)));
            c += tint * (smooth(0.34f, 0.0f, r) * (l == 0 ? 2.4f * m + 0.08f : 0.35f * m));
        }
    }
    return c;
}

// The moon, cracked along two great fractures, with its pieces drifting apart
// and a ring of rubble around it.
__device__ inline V3 moon(V3 d, float time, float &cover) {
    cover = 0.f;
    V3 md = moonDirection();
    float cd = dot(d, md);
    if (cd < 0.86f) return V3(0.f);
    V3 right = normalize(cross(md, V3(0, 1, 0)));
    V3 up = cross(right, md);
    V2 uv(dot(d, right) / cd / MOON_R, dot(d, up) / cd / MOON_R);
    V3 col(0.f);

    V3 sun = normalize(V3(-0.75f, 0.35f, -0.55f));  // in moon frame: x right, y up, z toward viewer
    // three fragments: offsets in disk units
    for (int f = 2; f >= 0; f--) {
        V2 off = f == 0 ? V2(0.f, 0.f) : (f == 1 ? V2(0.21f, 0.14f) : V2(0.06f, -0.27f));
        V2 q = uv - off;
        float jag = (fbm(V3(q.x * 4.f, q.y * 4.f, 2.f), 4) - 0.47f) * 0.34f;
        float c1 = dot(q, V2(0.80f, 0.60f)) - 0.30f + jag;
        float c2 = dot(q, V2(0.34f, -0.94f)) - 0.42f + jag * 0.8f;
        bool inside = f == 0 ? (c1 < 0.f && c2 < 0.f) : (f == 1 ? c1 >= 0.f : (c2 >= 0.f && c1 < 0.f));
        if (!inside) continue;
        float r2 = dot(q, q);
        if (r2 > 1.f) continue;
        V3 n(q.x, q.y, sqrtf(1.f - r2));
        float tex = fbm(n * 3.3f, 5);
        float maria = smooth(0.42f, 0.60f, fbm(n * 1.7f + V3(5.f), 4));
        float crater = 0.f;
        V3 cp = n * 9.f;
        int ix = (int)floorf(cp.x), iy = (int)floorf(cp.y), iz = (int)floorf(cp.z);
        uint32_t h = hash3u(ix, iy, iz);
        if (u01(h) < 0.45f) {
            V3 cc(ix + 0.5f, iy + 0.5f, iz + 0.5f);
            float rr = 0.18f + 0.22f * u01(hashu(h));
            float dd = len(cp - cc);
            crater = gauss(dd - rr, 0.05f) * 0.5f - smooth(rr, rr * 0.5f, dd) * 0.25f;
        }
        float lit = smooth(-0.08f, 0.35f, dot(n, sun));
        V3 alb = V3(0.62f, 0.60f, 0.57f) * (0.55f + 0.75f * tex) * (1.f - 0.45f * maria) * (1.f + crater);
        col = alb * (lit * 0.62f) + V3(0.006f, 0.010f, 0.018f);
        // hot, fresh fracture edges
        float edge = f == 0 ? fminf(-c1, -c2) : (f == 1 ? c1 : fminf(c2, -c1));
        float vein = smooth(0.022f, 0.0f, edge);
        float hot = smooth(0.42f, 0.70f, fbm(V3(q.x * 9.f, q.y * 9.f, time * 0.05f), 3));
        col = mix(col, col * 0.45f, smooth(0.09f, 0.0f, edge));
        col += V3(1.0f, 0.36f, 0.10f) * (vein * (0.08f + 0.75f * hot));
        cover = 1.f;
    }
    // rubble: an inclined ring of fragments
    float ca = cosf(0.42f), sa = sinf(0.42f);
    V2 e(uv.x * ca + uv.y * sa, (-uv.x * sa + uv.y * ca) * 3.6f);
    float er = len(e);
    if (er > 1.22f && er < 2.3f) {
        float ang = atan2f(e.y, e.x);
        bool behind = e.y > 0.f && cover > 0.f;
        if (!behind) {
            for (int l = 0; l < 2; l++) {
                float sc = l == 0 ? 34.f : 80.f;
                V2 g(ang * sc * 1.6f - time * (l == 0 ? 0.20f : 0.35f), er * sc * 0.55f);
                int gx = (int)floorf(g.x), gy = (int)floorf(g.y);
                uint32_t h = hash2u(gx, gy + l * 97);
                if (u01(h) < 0.28f) {
                    V2 o(g.x - gx - 0.2f - 0.6f * u01(hashu(h + 1)), g.y - gy - 0.2f - 0.6f * u01(hashu(h + 2)));
                    float sz = 0.10f + 0.28f * powf(u01(hashu(h + 3)), 3.f);
                    float m = smooth(sz, sz * 0.4f, len(o));
                    float band = smooth(1.22f, 1.40f, er) * smooth(2.3f, 1.9f, er);
                    col += V3(0.30f, 0.27f, 0.25f) * (m * band);
                }
            }
            float dust = fbm(V3(er * 14.f, ang * 2.f, 0.f), 4);
            col += V3(0.028f, 0.026f, 0.030f) * (dust * dust * smooth(1.22f, 1.5f, er) * smooth(2.3f, 1.8f, er));
        }
    }
    return col;
}

__device__ inline V3 aurora(V3 d, float time) {
    if (d.y < 0.04f) return V3(0.f);
    V3 c(0.f);
    for (int i = 0; i < 6; i++) {
        float h = 1.0f + i * 0.13f;
        float t = h / (d.y + 0.08f);
        V2 p(d.x * t, d.z * t);
        float w = fbm(V3(p.x * 0.55f + time * 0.02f, p.y * 0.25f, 0.f), 3);
        float band = gauss(fbm(V3(p.x * 0.23f + w * 1.7f, p.y * 0.23f, time * 0.015f), 4) - 0.50f, 0.028f);
        float fil = 0.55f + 0.9f * vnoise(V3(p.x * 9.f + w * 8.f, p.y * 1.2f, time * 0.3f));
        V3 tint = mix(V3(0.05f, 0.55f, 0.40f), V3(0.20f, 0.12f, 0.55f), i / 5.f);
        c += tint * (band * fil * (1.f - i / 7.f));
    }
    float side = smooth(-0.35f, 0.5f, -d.x * 0.8f - d.z * 0.3f + 0.2f);
    return c * (0.055f * smooth(0.05f, 0.25f, d.y) * smooth(0.95f, 0.4f, d.y) * (0.35f + 0.65f * side));
}

__device__ inline V3 skyColor(V3 d, float time, bool full) {
    V3 c = skyGradient(d);
    float cover = 0.f;
    V3 m = moon(d, time, cover);
    if (d.y > -0.02f) {
        float horizon = smooth(0.0f, 0.12f, d.y);
        if (full) c += stars(d) * (horizon * (1.f - cover));
        c += aurora(d, time) * (1.f - cover * 0.8f);
        // thin layered cloud near the horizon
        float t = 1.f / (fmaxf(d.y, 0.f) + 0.035f);
        V2 p(d.x * t, d.z * t);
        float cl = smooth(0.50f, 0.78f, fbm(V3(p.x * 0.22f + time * 0.006f, p.y * 0.55f, 0.f), 5));
        cl *= expf(-fmaxf(d.y, 0.f) * 7.5f) * smooth(0.0f, 0.02f, d.y);
        float toMoon = powf(fmaxf(dot(d, moonDirection()), 0.f), 14.f);
        V3 ccol = mix(V3(0.022f, 0.040f, 0.062f), V3(0.20f, 0.105f, 0.075f), toMoon);
        // the moon hangs behind the low clouds but in front of the glow
        c += m * horizon;
        c = mix(c, ccol, cl * 0.75f);
        float halo = fmaxf(dot(d, moonDirection()), 0.f);
        c += V3(0.028f, 0.030f, 0.040f) * powf(halo, 40.f);
    }
    return c;
}

// The signal: an expanding spherical shell. Returns its glow along a ray (and nothing
// behind the first surface). `flat` > 0 concentrates it into a horizontal wavefront.
__device__ inline float shellGlow(const Pulse &pl, V3 ro, V3 rd, float tmax, float flat) {
    if (pl.radius < 0.f || pl.amp <= 0.f) return 0.f;
    float t0, t1;
    float w = pl.width;
    if (!raySphere(ro, rd, pl.origin, pl.radius + w, t0, t1) || t1 < 0.f) return 0.f;
    float u0, u1;
    float g = 0.f;
    bool inner = raySphere(ro, rd, pl.origin, fmaxf(pl.radius - w, 0.f), u0, u1);
    float seg[2][2] = {{t0, inner ? u0 : t1}, {inner ? u1 : 1.f, inner ? t1 : 0.f}};
    for (int i = 0; i < 2; i++) {
        float a = fmaxf(seg[i][0], 0.f), b = fminf(seg[i][1], tmax);
        if (b <= a) continue;
        float tm = 0.5f * (a + b);
        V3 p = ro + rd * tm;
        float f = 1.f;
        if (flat > 0.f) f = gauss(p.y - pl.origin.y, flat * (0.15f + 0.02f * pl.radius / fmaxf(flat, 1e-3f)));
        g += f * fminf((b - a) / (2.f * w), 4.f);
    }
    return g * pl.amp;
}

// brightness of the wavefront crossing a surface point
HD float pulseAt(const Pulse &pl, V3 p) {
    if (pl.radius < 0.f) return 0.f;
    float d = len(p - pl.origin) - pl.radius;
    float front = gauss(d, pl.width);
    float tail = d < 0.f ? expf(d / (pl.width * 5.f)) * 0.22f : 0.f;
    return (front + tail) * pl.amp;
}

#define AMBER V3(1.0f, 0.46f, 0.12f)
