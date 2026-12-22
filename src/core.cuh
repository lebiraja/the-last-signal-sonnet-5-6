// core.cuh — the protagonist: a gimballed, ring-caged point of light.
// Its rings are real geometry *and* a real shutter: the light it throws into the world
// is masked by the same ring orientations, so every gear movement sweeps beams
// across the sets and through the fog.
#pragma once
#include "frame.h"

struct CoreXf {
    V3 c;
    float s;
    M3 ring[3];
    M3 eye;
    float tanOpen;
    float heart;
    V3 col;
    float power;
    int broken;
    int visible;
};

HD float ringR(int i) { return 0.60f + 0.19f * (float)i; }
static constexpr float RING_HR = 0.040f;  // radial half thickness
static constexpr float RING_HA = 0.070f;  // axial half thickness

HD CoreXf makeCore(const CorePose &a, const CorePose &b, float t) {
    CoreXf x;
    x.c = mix(a.pos, b.pos, t);
    x.s = mixf(a.scale, b.scale, t);
    for (int i = 0; i < 3; i++) x.ring[i] = rotYX(mixf(a.yaw[i], b.yaw[i], t), mixf(a.pitch[i], b.pitch[i], t));
    x.eye = basisFromDir(mix(a.look, b.look, t));
    x.tanOpen = tanf(mixf(a.open, b.open, t));
    x.heart = mixf(a.heart, b.heart, t);
    x.col = mix(a.color, b.color, t);
    x.power = mixf(a.power, b.power, t);
    x.broken = a.broken;
    x.visible = a.visible;
    return x;
}

// Fraction of the heart's light escaping in world direction `d`.
__device__ inline float coreMask(const CoreXf &x, V3 d) {
    V3 q = mul(x.eye, d);
    // the eye: a bright cone forward, meridian slits elsewhere
    float rxy = sqrtf(q.x * q.x + q.y * q.y);
    float cone = q.z > 0 ? sat((x.tanOpen * q.z - rxy) * 7.f + 0.3f) : 0.f;
    float phi = atan2f(q.y, q.x);
    float a = fabsf(fractf(phi * (11.f / TAU)) - 0.5f);
    float slit = smooth(0.22f, 0.04f, a) * smooth(0.75f, 0.35f, fabsf(q.z));
    float m = fminf(1.f, 0.10f + cone + 0.85f * slit);
    for (int i = 0; i < 3; i++) {
        V3 r = mul(x.ring[i], d);
        float w = RING_HA / ringR(i);
        float occ = 1.f - smooth(w * 0.6f, w * 1.6f, fabsf(r.y));
        if (occ > 0.f) {
            float th = atan2f(r.z, r.x);
            float seg = fabsf(fractf(th * ((float)(3 + i) / TAU)) - 0.5f);
            occ *= smooth(0.485f, 0.47f, seg);  // the joints leak light
            if (x.broken && r.x > 0.25f * (float)(i - 1) && r.z > 0.15f) occ = 0.f;
            m *= 1.f - 0.93f * occ;
        }
    }
    return m;
}

// distance in core-local units; mat: 1 heart, 2 iris shell, 3 ring
__device__ inline float coreSDF(const CoreXf &x, V3 p, int &mat) {
    float l = len(p);
    float d = l - 0.25f;
    mat = 1;

    // iris shell with aperture and meridian slits
    float sh = fabsf(l - 0.40f) - 0.020f;
    V3 q = mul(x.eye, p);
    float rxy = sqrtf(q.x * q.x + q.y * q.y);
    float cn = rxy - x.tanOpen * q.z;  // <0 inside the aperture cone
    cn /= sqrtf(1.f + x.tanOpen * x.tanOpen);
    sh = fmaxf(sh, -cn);
    if (fabsf(q.z) < 0.27f) {
        float phi = atan2f(q.y, q.x);
        float a = fabsf(fractf(phi * (11.f / TAU)) - 0.5f) * (TAU / 11.f) * rxy;
        sh = fmaxf(sh, -(a - 0.022f));
    }
    // shallow latitude grooves
    sh += 0.004f * smooth(0.02f, 0.0f, fabsf(fractf(q.z * 9.f) - 0.5f) / 9.f);
    if (sh < d) { d = sh; mat = 2; }

    // aperture rim
    float rimZ = 0.40f / sqrtf(1.f + x.tanOpen * x.tanOpen), rimR = rimZ * x.tanOpen;
    float rim = len(V2(rxy - rimR, q.z - rimZ)) - 0.026f;
    if (rim < d) { d = rim; mat = 3; }

    for (int i = 0; i < 3; i++) {
        V3 r = mul(x.ring[i], p);
        float rad = sqrtf(r.x * r.x + r.z * r.z);
        V2 c2(rad - ringR(i), r.y);
        float bd = sdBox2(c2, V2(RING_HR - 0.008f, RING_HA - 0.008f)) - 0.008f;
        if (bd < d) {
            float th = atan2f(r.z, r.x);
            float k = (float)(3 + i);
            float arc = (fabsf(fractf(th * k / TAU) - 0.5f) - 0.5f) * (TAU / k) * ringR(i);  // 0 at the joint
            bd = fmaxf(bd, 0.014f - fabsf(arc));
            // notches along the outer lip
            float nt = fabsf(fractf(th * (24.f + 12.f * i) / TAU) - 0.5f) * (TAU / (24.f + 12.f * i)) * ringR(i);
            bd = fmaxf(bd, fminf(c2.x - 0.022f, 0.012f - fabsf(nt)) );
            if (x.broken) {  // a bite missing from each ring
                float cut = fminf(r.x - 0.25f * (float)(i - 1) * ringR(i), r.z - 0.15f * ringR(i) + 0.012f * sinf(r.x * 38.f));
                bd = fmaxf(bd, cut);
            }
            if (bd < d) { d = bd; mat = 3; }
        }
    }
    return d;
}

struct CoreHit { float t; V3 n; V3 p; int mat; };

__device__ inline bool coreTrace(const CoreXf &x, V3 ro, V3 rd, float tmax, CoreHit &h) {
    if (!x.visible) return false;
    float t0, t1;
    if (!raySphere(ro, rd, x.c, 1.10f * x.s, t0, t1) || t1 < 0.f) return false;
    float t = fmaxf(t0, 0.f);
    float end = fminf(t1, tmax);
    float inv = 1.f / x.s;
    for (int i = 0; i < 110 && t < end; i++) {
        V3 p = (ro + rd * t - x.c) * inv;
        int mat;
        float d = coreSDF(x, p, mat);
        if (d < 0.0009f) {
            h.t = t; h.mat = mat; h.p = p;
            const float e = 0.0015f;
            int m2;
            V3 k0(1, -1, -1), k1(-1, -1, 1), k2(-1, 1, -1), k3(1, 1, 1);
            h.n = normalize(k0 * coreSDF(x, p + k0 * e, m2) + k1 * coreSDF(x, p + k1 * e, m2) +
                            k2 * coreSDF(x, p + k2 * e, m2) + k3 * coreSDF(x, p + k3 * e, m2));
            return true;
        }
        t += d * x.s * 0.85f;
    }
    return false;
}

struct Env { V3 keyDir, keyCol, ambUp, ambDown; };

__device__ inline V3 envColor(const Env &e, V3 d) {
    float u = d.y * 0.5f + 0.5f;
    V3 c = mix(e.ambDown, e.ambUp, u);
    float k = fmaxf(dot(d, e.keyDir), 0.f);
    c += e.keyCol * (powf(k, 24.f) * 1.2f);
    return c;
}

__device__ inline V3 coreShade(const CoreXf &x, const CoreHit &h, V3 rd, const Env &env, float time) {
    V3 n = h.n, p = h.p;
    V3 v = -rd;
    float heart = x.heart;
    if (h.mat == 1) {
        float nz = fbm(mul(x.eye, p) * 14.f + V3(0, time * 0.7f, time * 0.3f), 4);
        float cell = smooth(0.34f, 0.62f, nz);
        float mu = sat(dot(n, v));
        V3 c = x.col * (2.0f + 9.f * cell) + V3(1.f) * (6.f * cell * cell * mu);
        return c * (heart * (0.35f + 0.65f * mu)) + V3(0.004f);
    }
    float brush = 0.8f + 0.4f * vnoise(p * 90.f);
    V3 albedo = (h.mat == 2 ? V3(0.10f, 0.11f, 0.13f) : V3(0.36f, 0.34f, 0.33f)) * brush;
    float f = powf(1.f - sat(dot(n, v)), 4.f);
    V3 F = mix(albedo, V3(1.f), f);
    V3 rfl = reflect(rd, n);
    V3 col = envColor(env, rfl) * F * 0.9f;
    col += albedo * envColor(env, n) * 0.5f;
    float kd = fmaxf(dot(n, env.keyDir), 0.f);
    col += albedo * env.keyCol * (kd * 0.25f);
    col += F * env.keyCol * (powf(fmaxf(dot(rfl, env.keyDir), 0.f), 60.f) * 0.8f);
    // lit from within by the heart
    V3 L = -p;
    float r2 = dot(L, L);
    L = normalize(L);
    float nd = sat(dot(n, L));
    V3 inner = x.col * (heart * 1.6f / (0.15f + r2 * 3.f));
    col += inner * (albedo * (nd * 1.4f) + F * powf(sat(dot(rfl, L)), 30.f) * 1.5f);
    // energy lines
    if (h.mat == 3) {
        float best = 1e9f;
        for (int i = 0; i < 3; i++) {
            V3 r = mul(x.ring[i], p);
            float rad = sqrtf(r.x * r.x + r.z * r.z);
            float onring = fabsf(rad - ringR(i));
            if (onring < best) {
                best = onring;
            }
            if (onring < RING_HR + 0.012f && fabsf(r.y) < RING_HA + 0.012f) {
                float line = smooth(0.011f, 0.004f, fabsf(fabsf(r.y) - 0.026f));
                float th = atan2f(r.z, r.x);
                float run = 0.45f + 0.55f * smooth(0.3f, 0.7f, vnoise(V3(th * 5.f - time * (1.6f + i), (float)i, 0.f)));
                col += x.col * (line * run * heart * 3.2f);
            }
        }
    }
    return col;
}

// direct light from the heart on a world surface point
__device__ inline V3 coreLight(const CoreXf &x, V3 p, V3 n, float &dist, V3 &L) {
    V3 d = x.c - p;
    float r2 = dot(d, d);
    dist = sqrtf(r2);
    L = d * (1.f / fmaxf(dist, 1e-4f));
    if (!x.visible) return V3(0.f);
    float nd = dot(n, L);
    if (nd <= 0.f) return V3(0.f);
    float m = coreMask(x, -L);
    return x.col * (x.heart * x.power * m * nd / (1.f + r2));
}

// In-scattering of the heart's light along a ray, one equiangular sample:
// the pdf cancels the inverse-square falloff, so even a few samples are clean.
__device__ inline V3 coreVolume(const CoreXf &x, V3 ro, V3 rd, float tmax, float sigma, float u) {
    if (!x.visible || x.heart <= 0.001f) return V3(0.f);
    float t0 = dot(x.c - ro, rd);
    float h = fmaxf(len(ro + rd * t0 - x.c), 0.45f * x.s);
    float th0 = atanf(-t0 / h), th1 = atanf((tmax - t0) / h);
    float th = mixf(th0, th1, u);
    float t = t0 + h * tanf(th);
    if (t < 0.f || t > tmax) return V3(0.f);
    V3 p = ro + rd * t;
    V3 d = p - x.c;
    float r = len(d);
    float nearFade = smooth(1.0f * x.s, 2.6f * x.s, r);
    if (nearFade <= 0.f) return V3(0.f);
    float m = coreMask(x, d * (1.f / r)) * nearFade;
    float trans = expf(-sigma * (t + r));
    return x.col * (x.heart * x.power * sigma * m * trans * (th1 - th0) / h);
}

// soft bloom-like halo immediately around the heart
__device__ inline V3 coreHalo(const CoreXf &x, V3 ro, V3 rd, float tmax) {
    if (!x.visible) return V3(0.f);
    float t = dot(x.c - ro, rd);
    if (t < 0.f || t - 0.9f * x.s > tmax) return V3(0.f);
    float h = len(ro + rd * t - x.c) / x.s;
    return x.col * (x.heart * 0.018f / (0.03f + h * h));
}
