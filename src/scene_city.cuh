// scene_city.cuh — the drowned city and its beacon spire.
// Towers live on a grid and are traced exactly (ray/box), so they stay razor sharp at
// any distance; only the spire is sphere-traced, inside its own bounding cylinder.
#pragma once
#include "sky.cuh"

static constexpr float CC = 80.f;       // city block size
static constexpr float SPIRE_TOP = 780.f;

struct Tower { float cx, cz, H, wx, wz; uint32_t id; };

__device__ inline bool cityTower(int ix, int iz, int canyon, Tower &t) {
    float cx = (ix + 0.5f) * CC, cz = (iz + 0.5f) * CC;
    float d = sqrtf(cx * cx + cz * cz);
    bool inner = fabsf(cx) < 60.f;
    if (d < 190.f || d > 1500.f || (inner && !(canyon && cz > 330.f && cz < 980.f))) return false;
    uint32_t h = hash2u(ix + 311, iz - 77);
    float keep = u01(h);
    if (keep < 0.12f + 0.55f * smooth(900.f, 1500.f, d)) return false;
    float h1 = u01(hashu(h + 1)), h2 = u01(hashu(h + 2));
    t.cx = cx; t.cz = cz; t.id = h;
    t.H = 28.f + 130.f * h1 * h1 + 300.f * expf(-d / 430.f) * h2;
    t.wx = 13.f + 15.f * u01(hashu(h + 3));
    t.wz = 13.f + 15.f * u01(hashu(h + 4));
    if (inner) { t.wx = 8.f + 6.f * u01(hashu(h + 3)); t.H = 60.f + 190.f * h2; }
    return true;
}

struct TowerHit { Tower t; V3 c, h, n; float dist; int tier; };

__device__ inline bool towerIntersect(const Tower &t, V3 ro, V3 rd, float tmax, TowerHit &out) {
    bool any = false;
    float best = tmax;
    // the broken ones have lost their crown
    bool broken = u01(hashu(t.id + 9)) < 0.18f;
    for (int k = 0; k < 4; k++) {
        float y0, y1, s;
        if (k == 0) { y0 = 0.f; y1 = t.H * 0.66f; s = 1.f; }
        else if (k == 1) { y0 = t.H * 0.66f; y1 = t.H * 0.88f; s = 0.70f; }
        else if (k == 2) { if (broken) continue; y0 = t.H * 0.88f; y1 = t.H; s = 0.42f; }
        else { if (broken || u01(hashu(t.id + 11)) > 0.35f) continue; y0 = t.H; y1 = t.H * 1.16f; s = 0.05f; }
        V3 c(t.cx, 0.5f * (y0 + y1), t.cz);
        V3 h(t.wx * s, 0.5f * (y1 - y0), t.wz * s);
        V3 n;
        float d = rayBox(ro, rd, c, h, n);
        if (d >= 0.f && d < best) {
            best = d; any = true;
            out.t = t; out.c = c; out.h = h; out.n = n; out.dist = d; out.tier = k;
        }
    }
    return any;
}

__device__ inline bool cityWalk(V3 ro, V3 rd, float tmax, TowerHit &out, int maxSteps, int canyon) {
    // clip to the city's bounding box
    float enter = 0.f, leave = tmax;
    const float lo[3] = {-1520.f, 0.f, -1520.f}, hi[3] = {1520.f, 560.f, 1520.f};
    float o[3] = {ro.x, ro.y, ro.z}, d[3] = {rd.x, rd.y, rd.z};
    for (int a = 0; a < 3; a++) {
        float dv = fabsf(d[a]) > 1e-7f ? d[a] : 1e-7f;
        float t0 = (lo[a] - o[a]) / dv, t1 = (hi[a] - o[a]) / dv;
        enter = fmaxf(enter, fminf(t0, t1));
        leave = fminf(leave, fmaxf(t0, t1));
    }
    if (enter >= leave) return false;
    V3 p = ro + rd * (enter + 0.001f);
    int ix = (int)floorf(p.x / CC), iz = (int)floorf(p.z / CC);
    int sx = rd.x > 0 ? 1 : -1, sz = rd.z > 0 ? 1 : -1;
    float dx = fabsf(rd.x) > 1e-6f ? CC / fabsf(rd.x) : 1e12f;
    float dz = fabsf(rd.z) > 1e-6f ? CC / fabsf(rd.z) : 1e12f;
    float tx = fabsf(rd.x) > 1e-6f ? (((ix + (sx > 0 ? 1 : 0)) * CC) - ro.x) / rd.x : 1e12f;
    float tz = fabsf(rd.z) > 1e-6f ? (((iz + (sz > 0 ? 1 : 0)) * CC) - ro.z) / rd.z : 1e12f;
    float t = enter;
    for (int i = 0; i < maxSteps && t < leave; i++) {
        Tower tw;
        if (cityTower(ix, iz, canyon, tw) && towerIntersect(tw, ro, rd, tmax, out)) return true;
        if (tx < tz) { t = tx; tx += dx; ix += sx; }
        else { t = tz; tz += dz; iz += sz; }
    }
    return false;
}

// ---------------------------------------------------------------- the spire
// six claws cupping the summit, shared with the summit set
__device__ inline float crownSDF(V3 p) {
    float r = sqrtf(p.x * p.x + p.z * p.z);
    float a = atan2f(p.z, p.x);
    float aa = (fractf(a * (6.f / TAU)) - 0.5f) * (TAU / 6.f) * r;
    V2 q(r - 11.f, p.y - SPIRE_TOP);
    float ang = atan2f(q.y, q.x);
    float ca = clampf(ang, -0.25f, 1.28f);
    V2 on(15.f * cosf(ca), 15.f * sinf(ca));
    float darc = len(q - on);
    float taper = 1.f - 0.75f * sat(ca / 1.28f);
    return sdBox2(V2(darc, aa), V2(0.55f * taper + 0.08f, 1.5f * taper + 0.1f)) - 0.12f;
}

__device__ inline float spireSDF(V3 p, float time, int &mat) {
    float r = sqrtf(p.x * p.x + p.z * p.z);
    float a = atan2f(p.z, p.x);
    float yy = clampf(p.y / SPIRE_TOP, 0.f, 1.f);
    float rad = mixf(74.f, 13.f, powf(yy, 0.52f));
    float c3 = cosf(3.f * a);
    float fin = c3 * c3; fin *= fin; fin *= fin;
    float d = r - rad * (0.82f + 0.36f * fin);
    d += 1.2f * smooth(0.44f, 0.48f, fabsf(fractf(p.y / 31.f) - 0.5f));
    d = fmaxf(d, p.y - (SPIRE_TOP - 9.f)) * 0.55f;
    mat = 1;
    float dais = fmaxf(r - 24.f, fabsf(p.y - (SPIRE_TOP - 4.f)) - 4.f);
    if (dais < d) { d = dais; mat = 2; }
    if (p.y > SPIRE_TOP - 22.f) { float c = crownSDF(p); if (c < d) { d = c; mat = 2; } }
    // three halos still keeping station
    const float hy[3] = {330.f, 530.f, 680.f}, hr[3] = {128.f, 92.f, 58.f};
    for (int i = 0; i < 3; i++) {
        float tilt = 0.09f * sinf(time * 0.21f + i * 2.1f);
        float py = p.y - hy[i] - p.x * tilt - p.z * 0.06f * cosf(time * 0.17f + i);
        float q = r - hr[i];
        float th = sdBox2(V2(q, py), V2(4.6f, 1.6f)) - 0.6f;
        float seg = (fractf(a * ((10.f - 2 * i) / TAU) + time * (i == 1 ? -0.008f : 0.008f)) - 0.5f) * (TAU / (10.f - 2 * i)) * r;
        th = fmaxf(th, 3.0f - fabsf(fabsf(seg) - (TAU / (10.f - 2 * i)) * 0.5f * r));
        if (th < d) { d = th; mat = 3; }
    }
    return d;
}

__device__ inline bool spireTrace(V3 ro, V3 rd, float tmax, float time, float &tOut, int &mat, V3 &n) {
    float t0, t1;
    if (!rayCylY(ro, rd, 138.f, t0, t1) || t1 < 0.f) return false;
    float t = fmaxf(t0, 0.f), end = fminf(t1, tmax);
    if (rd.y > 1e-5f) end = fminf(end, (SPIRE_TOP + 20.f - ro.y) / rd.y);
    else if (rd.y < -1e-5f) t = fmaxf(t, (SPIRE_TOP + 20.f - ro.y) / rd.y);
    for (int i = 0; i < 190 && t < end; i++) {
        V3 p = ro + rd * t;
        float d = spireSDF(p, time, mat);
        if (d < 0.02f + t * 0.00035f) {
            tOut = t;
            const float e = fmaxf(0.03f, t * 0.0004f);
            int m;
            V3 k0(1, -1, -1), k1(-1, -1, 1), k2(-1, 1, -1), k3(1, 1, 1);
            n = normalize(k0 * spireSDF(p + k0 * e, time, m) + k1 * spireSDF(p + k1 * e, time, m) +
                          k2 * spireSDF(p + k2 * e, time, m) + k3 * spireSDF(p + k3 * e, time, m));
            return true;
        }
        t += d * 0.95f;
    }
    return false;
}

// ---------------------------------------------------------------- shading
__device__ inline V3 cityAmbient(V3 n) {
    return mix(V3(0.006f, 0.010f, 0.016f), V3(0.016f, 0.030f, 0.052f), n.y * 0.5f + 0.5f);
}

__device__ inline V3 facadeShade(V3 p, V3 rd, const TowerHit &h, const Frame &f, float footprint) {
    V3 n = h.n;
    V3 key = moonLightDir();
    float ndl = fmaxf(dot(n, key), 0.f);
    V3 keyCol = V3(0.16f, 0.23f, 0.36f) * f.cityMoon;
    V3 lp = p - h.c;
    bool side = fabsf(n.y) < 0.5f;
    float u = fabsf(n.x) > 0.5f ? p.z : p.x;
    float hu = fabsf(n.x) > 0.5f ? h.h.z : h.h.x;
    float eu = hu - fabsf(fabsf(n.x) > 0.5f ? lp.z : lp.x);
    float ev = h.h.y - fabsf(lp.y);
    float var = u01(hashu(h.t.id + 21));
    V3 alb = V3(0.075f, 0.080f, 0.090f) * (0.6f + 0.9f * var);
    float detail = sat(1.6f - footprint * 0.45f);
    float floorLine = smooth(0.38f, 0.48f, fabsf(fractf(p.y / 4.2f) - 0.5f));
    float mull = smooth(0.40f, 0.47f, fabsf(fractf(u / 3.2f) - 0.5f));
    float glass = side ? (1.f - fmaxf(floorLine, mull)) : 0.f;
    glass = mixf(0.62f, glass, detail);
    V3 col = alb * (cityAmbient(n) * 2.0f + keyCol * ndl) * (1.f - 0.35f * glass);
    V3 r = reflect(rd, n);
    float fres = 0.04f + 0.96f * powf(1.f - sat(-dot(rd, n)), 5.f);
    V3 rr = r; rr.y = fabsf(rr.y);
    V3 refl = skyGradient(rr) + V3(0.10f, 0.14f, 0.22f) * powf(fmaxf(dot(r, key), 0.f), 40.f);
    // every pane sits a little differently in its frame, and many are gone
    float pane = u01(hash3u((int)floorf(u / 3.2f), (int)floorf(p.y / 4.2f), (int)h.t.id + 7));
    float tilt = mixf(1.f, pane < 0.12f ? 0.05f : 0.35f + 1.5f * pane, detail);
    col += refl * (fres * glass * tilt * (r.y > 0 ? 1.0f : 0.35f));
    col += skyGradient(normalize(V3(r.x, 0.25f, r.z))) * (glass * 0.16f * tilt * (0.3f + fbm(V3(u * 0.05f, p.y * 0.03f, 1.f), 3)));
    // rim of moonlight down the edges
    float rim = smooth(0.9f, 0.3f, eu) + (side ? smooth(1.0f, 0.3f, ev) : 0.f);
    col += (V3(0.004f, 0.008f, 0.015f) + keyCol * (ndl * 0.20f)) * rim * detail * (0.4f + 1.2f * fbm(p * 0.09f, 3));
    col *= 0.6f + 0.8f * fbm(V3(u * 0.11f, p.y * 0.045f, (float)(h.t.id & 255u)), 3);

    if (side && detail > 0.f) {
        // service ledges every seventh floor catch the moonlight
        float ledge = gauss((fractf(p.y / 29.4f) - 0.5f) * 29.4f, 0.55f);
        float shade = gauss((fractf(p.y / 29.4f) - 0.5f) * 29.4f + 1.4f, 0.7f);
        col = col * (1.f - 0.55f * shade * detail) + (V3(0.005f, 0.009f, 0.016f) + keyCol * 0.06f) * (ledge * detail);
        float fin = smooth(0.44f, 0.49f, fabsf(fractf(u / 12.8f) - 0.5f));
        col += (V3(0.006f, 0.011f, 0.019f) + keyCol * (ndl * 0.12f)) * (fin * detail);
        float strip = u01(hash2u((int)floorf(p.y / 29.4f), (int)h.t.id + 5));
        if (strip < 0.07f) col += (strip < 0.025f ? AMBER : V3(0.12f, 0.55f, 0.85f)) * (gauss((fractf(p.y / 29.4f) - 0.5f) * 29.4f + 0.9f, 0.16f) * 0.55f * detail);
    }
    // windows
    float dXZ = sqrtf(h.t.cx * h.t.cx + h.t.cz * h.t.cz);
    float woke = f.wave > 0.f ? smooth(dXZ - 30.f, dXZ + 30.f, f.wave) : 0.f;
    float front = f.wave > 0.f ? gauss(dXZ - f.wave, 45.f) : 0.f;
    if (side && h.tier < 3) {
        int wx = (int)floorf(u / 3.2f), wy = (int)floorf(p.y / 4.2f);
        uint32_t hh = hash3u(wx, wy, (int)h.t.id + (fabsf(n.x) > 0.5f ? 1 : 2));
        float win = (1.f - floorLine) * (1.f - mull);
        float pick = u01(hh);
        V3 warm = mix(V3(1.0f, 0.50f, 0.16f), V3(1.0f, 0.78f, 0.45f), u01(hashu(hh + 1)));
        if (u01(hashu(hh + 2)) < 0.08f) warm = V3(0.55f, 0.80f, 1.0f);
        // a few lamps that never went out
        float base = pick < 0.007f ? 0.35f + u01(hashu(hh + 6)) : 0.f;
        // floors wake in bands, so towers read as inhabited rather than noisy
        float floorOn = u01(hash2u(wy, (int)h.t.id));
        float thresh = floorOn < 0.45f ? 0.62f : 0.14f;
        float delay = u01(hashu(hh + 3));
        float lit = fmaxf(base, woke > delay * 0.9f && pick < thresh ? (0.35f + 1.2f * u01(hashu(hh + 4))) : 0.f);
        float fine = win * lit;
        float coarse = woke * 0.24f * (floorOn < 0.45f ? 1.6f : 0.5f);
        float e = mixf(coarse, fine, detail);
        col += mix(warm, V3(1.0f, 0.48f, 0.13f), 0.35f) * (e * (0.45f + 0.65f * var));
        col += AMBER * (front * (0.35f * glass + 0.05f));
    }
    // vertical light seams that answer the wave
    if (side && var > 0.55f) {
        float seam = smooth(1.5f, 0.5f, fabsf(eu - 2.0f));
        col += mix(AMBER, V3(1.f, 0.8f, 0.5f), 0.4f) * (seam * (woke * 1.1f + front * 2.f));
    }
    if (!side) col += AMBER * (rim * (woke * 0.35f + front));
    for (int i = 0; i < 2; i++) {
        float w = pulseAt(f.pulse[i], p);
        col += AMBER * (w * (rim * 1.4f + (1.f - glass) * 0.18f + 0.025f));
    }
    return col;
}

__device__ inline V3 spireShade(V3 p, V3 rd, V3 n, int mat, const Frame &f, float footprint) {
    V3 key = moonLightDir();
    V3 keyCol = V3(0.20f, 0.29f, 0.45f) * f.cityMoon;
    float ndl = fmaxf(dot(n, key), 0.f);
    float grime = fbm(p * 0.21f, 4);
    V3 alb = V3(0.11f, 0.10f, 0.095f) * (0.55f + grime);
    V3 col = alb * (cityAmbient(n) * 2.f + keyCol * ndl);
    float fres = powf(1.f - sat(-dot(rd, n)), 4.f);
    V3 r = reflect(rd, n); r.y = fabsf(r.y);
    col += skyGradient(r) * (fres * 0.6f) + keyCol * (fres * 0.10f);
    float beat = 0.35f;
    for (int i = 0; i < 2; i++)
        if (f.pulse[i].radius >= 0.f) beat += f.pulse[i].amp * gauss(f.pulse[i].radius, 160.f) * 2.f;
    float woke = f.wave > 0.f ? 1.f : 0.f;
    if (mat == 1) {
        float a = atan2f(p.z, p.x);
        float s3 = fabsf(cosf(3.f * a));
        float seam = smooth(0.10f, 0.03f, s3) + smooth(0.985f, 0.998f, s3) * 0.5f;
        float run = 0.25f + gauss(fractf(p.y / 130.f - f.time * 0.55f) - 0.5f, 0.09f) * 1.6f;
        col += AMBER * (seam * run * beat * 1.7f);
        float win = smooth(0.30f, 0.45f, fabsf(fractf(p.y / 6.2f) - 0.5f));
        float wu = floorf(a * 26.f), wv = floorf(p.y / 6.2f);
        if (hash2((int)wu, (int)wv) < (woke > 0 ? 0.35f : 0.006f))
            col += V3(1.0f, 0.62f, 0.28f) * ((1.f - win) * (footprint < 3.f ? 0.8f : 0.25f));
    } else {
        float edge = mat == 3 ? smooth(0.6f, 0.95f, -n.y) : 0.f;
        col += AMBER * (edge * (0.5f * beat + woke * 1.2f));
        if (mat == 2) col += AMBER * (gauss(p.y - (SPIRE_TOP - 1.5f), 0.7f) * beat * 1.2f);
    }
    for (int i = 0; i < 2; i++) col += AMBER * (pulseAt(f.pulse[i], p) * (0.10f + fres));
    return col;
}

__device__ inline V3 cityFog(V3 col, V3 ro, V3 rd, float t, const Frame &f) {
    // exponential height fog, integrated exactly along the ray
    const float a = 0.00042f, b = 0.0105f;
    float k = rd.y * b;
    float integral = fabsf(k) > 1e-6f ? (1.f - expf(-t * k)) / k : t;
    float od = a * expf(-fmaxf(ro.y, 0.f) * b) * integral + 0.000035f * t;
    float T = expf(-fmaxf(od, 0.f));
    V3 flatd = normalize(V3(rd.x, fmaxf(rd.y, 0.f) * 0.3f + 0.015f, rd.z));
    V3 fc = skyGradient(flatd) * 0.85f;
    float woke = f.wave > 0.f ? smooth(100.f, 1400.f, f.wave) : 0.f;
    fc += V3(0.085f, 0.040f, 0.014f) * woke;  // the city's own glow in the haze
    return col * T + fc * (1.f - T);
}

__device__ inline V3 cityRadiance(V3 ro, V3 rd, float tmax, const Frame &f, float pixAngle, float &tHit, int steps) {
    TowerHit th;
    float t = tmax;
    bool hitT = cityWalk(ro, rd, tmax, th, steps, f.canyon);
    if (hitT) t = th.dist;
    // sky bridges across the avenue
    bool bridge = false;
    V3 bn, bp;
    if (f.canyon) {
        const float bz[4] = {828.f, 702.f, 566.f, 470.f}, by[4] = {60.f, 139.f, 80.f, 118.f};
        for (int i = 0; i < 4; i++) {
            V3 nn;
            V3 c(0.f, by[i], bz[i]);
            float d = rayBox(ro, rd, c, V3(115.f, 2.2f, 4.5f), nn);
            if (d >= 0.f && d < t) { t = d; bridge = true; bn = nn; bp = ro + rd * d - c; }
        }
    }
    float ts; int mat; V3 n;
    bool hitS = spireTrace(ro, rd, t, f.time, ts, mat, n);
    V3 col;
    if (hitS) {
        t = ts;
        col = spireShade(ro + rd * ts, rd, n, mat, f, ts * pixAngle);
    } else if (bridge) {
        V3 key = moonLightDir();
        V3 alb = V3(0.085f, 0.085f, 0.095f) * (0.6f + fbm((ro + rd * t) * 0.6f, 3));
        col = alb * (cityAmbient(bn) * 2.2f + V3(0.16f, 0.23f, 0.36f) * fmaxf(dot(bn, key), 0.f));
        float truss = smooth(0.34f, 0.44f, fabsf(fractf((bp.x + bp.y * (fractf(bp.x / 9.f) < 0.5f ? 1.f : -1.f)) / 9.f) - 0.5f));
        if (fabsf(bn.z) > 0.5f) col *= 1.f - 0.6f * truss;
        float lamps = smooth(0.42f, 0.47f, fabsf(fractf(bp.x / 6.f) - 0.5f));
        col += AMBER * (lamps * gauss(bp.y + 1.7f, 0.25f) * 0.9f);
        col += V3(0.15f, 0.55f, 0.8f) * (gauss(fabsf(bp.z) - 4.1f, 0.18f) * (bn.y < -0.5f ? 0.35f : 0.f));
        for (int i = 0; i < 2; i++) col += AMBER * (pulseAt(f.pulse[i], ro + rd * t) * 0.6f);
    } else if (hitT) {
        col = facadeShade(ro + rd * t, rd, th, f, t * pixAngle / fmaxf(fabsf(dot(rd, th.n)), 0.2f));
    } else {
        col = skyColor(rd, f.time, true);
    }
    tHit = t;
    return col;
}

__device__ inline V3 waterNormal(V3 p, float t, const Frame &f, const CoreXf &core) {
    float fade = 1.f / (1.f + t * 0.006f);
    float e = 0.06f;
    auto hgt = [&](float x, float z) {
        return vnoise(V3(x * 0.55f, z * 0.55f, f.time * 0.45f)) * 0.55f + vnoise(V3(x * 1.7f + 7.f, z * 1.7f, f.time * 0.9f)) * 0.22f;
    };
    float h0 = hgt(p.x, p.z);
    float gx = (hgt(p.x + e, p.z) - h0) / e, gz = (hgt(p.x, p.z + e) - h0) / e;
    float calm = 0.10f * smooth(0.35f, 0.7f, vnoise(V3(p.x * 0.018f, p.z * 0.018f, 0.f))) + 0.012f;
    gx *= calm; gz *= calm;
    // wake rings under the flying core
    if (core.visible && core.c.y < 40.f) {
        float dx = p.x - core.c.x, dz = p.z - core.c.z;
        float r = sqrtf(dx * dx + dz * dz) + 1e-3f;
        float amp = 0.20f * sat(1.f - core.c.y / 40.f) * expf(-r * 0.07f);
        float s = cosf(r * 2.3f - f.time * 11.f) * amp;
        gx += s * dx / r; gz += s * dz / r;
    }
    return normalize(V3(-gx * fade, 1.f, -gz * fade));
}

__device__ inline V3 shadeCity(V3 ro, V3 rd, const Frame &f, const CoreXf &core, float u1, float u2, float pixAngle, float &depth) {
    float tWater = rd.y < -1e-5f ? -ro.y / rd.y : 1e9f;
    float tHit;
    V3 col;
    float tmax = fminf(tWater, 1e8f);
    col = cityRadiance(ro, rd, tmax, f, pixAngle, tHit, 64);
    bool water = tWater < 1e8f && tHit >= tWater - 1e-3f;
    if (water) {
        tHit = tWater;
        V3 p = ro + rd * tWater;
        V3 n = waterNormal(p, tWater, f, core);
        V3 r = reflect(rd, n);
        r.y = fmaxf(r.y, 0.001f);
        r = normalize(r);
        float tr;
        V3 rc = cityRadiance(p + V3(0, 0.02f, 0), r, 1e8f, f, pixAngle * 2.f, tr, 44);
        rc = cityFog(rc, p, r, fminf(tr, 9000.f), f);
        CoreHit chr;
        if (coreTrace(core, p, r, tr, chr)) {
            Env env{moonLightDir(), V3(0.3f, 0.45f, 0.7f), V3(0.03f, 0.06f, 0.10f), V3(0.01f, 0.015f, 0.02f)};
            rc = coreShade(core, chr, r, env, f.time);
        }
        rc += coreHalo(core, p, r, tr);
        float fres = 0.03f + 0.97f * powf(1.f - sat(-dot(rd, n)), 5.f);
        V3 deep(0.0018f, 0.0045f, 0.0065f);
        col = mix(deep, rc, fmaxf(fres, 0.10f));
        float dist; V3 l;
        V3 cl = coreLight(core, p, n, dist, l);
        col += V3(0.02f, 0.03f, 0.04f) * cl;
        // canals between the blocks carry the light outward
        float rXZ = sqrtf(p.x * p.x + p.z * p.z);
        if (f.wave > 0.f && rXZ >= 1500.f && rXZ < 7000.f && rXZ < f.wave) {
            int gx = (int)floorf(p.x / 46.f), gz = (int)floorf(p.z / 46.f);
            float clus = vnoise(V3(p.x * 0.0021f, p.z * 0.0021f, 0.f));
            if (hash2(gx, gz) < 0.30f * smooth(0.45f, 0.8f, clus)) {
                float dx = p.x - (gx + 0.5f) * 46.f, dz = p.z - (gz + 0.5f) * 46.f;
                float rad = 2.0f + tWater * pixAngle * 0.8f;
                col += V3(1.0f, 0.52f, 0.17f) * (gauss(sqrtf(dx * dx + dz * dz), rad) * 0.9f);
            }
        }
        if (rXZ < 1560.f) {
            float lx = fabsf(fractf(p.x / CC + 0.5f) - 0.5f) * CC, lz = fabsf(fractf(p.z / CC + 0.5f) - 0.5f) * CC;
            float line = gauss(fminf(lx, lz), 0.9f + tWater * pixAngle);
            float ringl = gauss(fabsf(fractf(rXZ / 190.f) - 0.5f) * 190.f, 1.2f + tWater * pixAngle);
            float g = fmaxf(line, ringl);
            if (f.wave > 0.f) {
                float woke = smooth(rXZ - 20.f, rXZ + 20.f, f.wave);
                float run = 0.6f + 0.6f * gauss(fractf(rXZ / 140.f - f.time * 1.6f) - 0.5f, 0.12f);
                col += V3(1.0f, 0.55f, 0.18f) * (g * woke * run * 0.55f + gauss(rXZ - f.wave, 14.f) * 1.4f);
            }
            for (int i = 0; i < 2; i++) {
                float w = pulseAt(f.pulse[i], p);
                col += AMBER * (w * (g * 0.8f + 0.02f));
            }
        }
    }
    depth = tHit;

    CoreHit ch;
    bool hitCore = coreTrace(core, ro, rd, tHit, ch);
    col = cityFog(col, ro, rd, fminf(tHit, 9000.f), f);
    if (hitCore) {
        Env env{moonLightDir(), V3(0.3f, 0.45f, 0.7f), V3(0.03f, 0.06f, 0.10f), V3(0.01f, 0.015f, 0.02f)};
        col = coreShade(core, ch, rd, env, f.time);
        depth = ch.t;
    }
    col += coreHalo(core, ro, rd, depth);
    for (int k = 0; k < 3; k++) col += coreVolume(core, ro, rd, fminf(depth, 80.f), 0.006f, fractf(u1 + k / 3.f)) * 0.24f;

    // the beacon burning at the summit, and the calls going out from it
    {
        V3 b(0.f, SPIRE_TOP + 6.f, 0.f);
        float tc = dot(b - ro, rd);
        if (tc > 0.f) {
            float vis = tc < depth + 60.f ? 1.f : 0.15f;
            float h = len(ro + rd * tc - b);
            float beat = 0.45f;
            for (int i = 0; i < 2; i++)
                if (f.pulse[i].radius >= 0.f) beat += f.pulse[i].amp * gauss(f.pulse[i].radius, 200.f) * 2.5f;
            col += AMBER * (vis * beat * (16.f / (60.f + h * h) + 0.016f * gauss(h, 70.f)));
            // thin column into the sky
            float axis = fabsf((ro.x + rd.x * tc) - 0.f);
            V2 hz(rd.x, rd.z);
            float hl = dot(hz, hz);
            if (hl > 1e-6f) {
                float ta = -(ro.x * rd.x + ro.z * rd.z) / hl;
                float ax = len(V2(ro.x + rd.x * ta, ro.z + rd.z * ta));
                float y = ro.y + rd.y * ta;
                if (ta > 0.f && ta < depth && y > SPIRE_TOP + 8.f)
                    col += AMBER * (0.16f * beat * gauss(ax, 2.5f + ta * pixAngle) * expf(-(y - SPIRE_TOP) / 700.f));
            }
            (void)axis;
        }
    }
    for (int i = 0; i < 3; i++) {
        float g = shellGlow(f.pulse[i], ro, rd, fminf(depth, 20000.f), 30.f);
        col += AMBER * (g * 0.16f);
    }
    return col;
}
