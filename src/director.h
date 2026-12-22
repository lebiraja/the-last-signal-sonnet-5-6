// director.h — the film. Cameras, performance, signals and cuts, all as pure functions
// of time. The soundtrack reads its signal, broadcast and reply times from here.
#pragma once
#include <algorithm>
#include <cmath>
#include <initializer_list>
#include <vector>
#include "frame.h"
#include "particles.cuh"

namespace film {

constexpr float FPS = 24.f;
constexpr float DURATION = 60.f;
constexpr float SHUTTER = 0.5f / FPS;  // 180 degree shutter

// ---------------------------------------------------------------- curves
struct K  { float t; float v; };
struct K3 { float t; V3 v; };

// non-uniform Catmull-Rom (Hermite with finite-difference tangents)
template <class Key, class T>
inline T spline(float t, std::initializer_list<Key> keys, T) {
    std::vector<Key> k(keys);
    int n = (int)k.size();
    if (t <= k[0].t) return k[0].v;
    if (t >= k[n - 1].t) return k[n - 1].v;
    int i = 0;
    while (i < n - 2 && t > k[i + 1].t) i++;
    float h = k[i + 1].t - k[i].t, s = (t - k[i].t) / h;
    auto tangent = [&](int j) {
        int a = std::max(j - 1, 0), b = std::min(j + 1, n - 1);
        T d = (k[b].v - k[a].v) * (1.f / (k[b].t - k[a].t));
        if (j == 0 || j == n - 1) d = d * 0.35f;  // settle gently at the ends
        return d;
    };
    T m0 = tangent(i) * h, m1 = tangent(i + 1) * h;
    float s2 = s * s, s3 = s2 * s;
    return k[i].v * (2 * s3 - 3 * s2 + 1) + m0 * (s3 - 2 * s2 + s) + k[i + 1].v * (-2 * s3 + 3 * s2) + m1 * (s3 - s2);
}
inline float kf(float t, std::initializer_list<K> k) { return spline<K, float>(t, k, 0.f); }
inline V3 kv(float t, std::initializer_list<K3> k) { return spline<K3, V3>(t, k, V3()); }
// monotone version for values that must not overshoot (light levels, fades)
inline float ke(float t, std::initializer_list<K> keys) {
    std::vector<K> k(keys);
    if (t <= k.front().t) return k.front().v;
    for (size_t i = 0; i + 1 < k.size(); i++)
        if (t <= k[i + 1].t) return mixf(k[i].v, k[i + 1].v, smooth(k[i].t, k[i + 1].t, t));
    return k.back().v;
}
// integral of a speed curve, so that changing spin rates never jumps
inline float integrate(float t, float (*speed)(float)) {
    float acc = 0.f, step = 1.f / 96.f;
    for (float s = 0.f; s < t; s += step) acc += speed(s + 0.5f * step) * std::min(step, t - s);
    return acc;
}

// ---------------------------------------------------------------- cuts
struct Cut { float start, end; int scene; int id; };
enum { C_WAKE = 0, C_VAULT, C_ASCENT, C_DOOR, C_SURFACE, C_CITY, C_SUMMIT_WIDE, C_SUMMIT_TWO, C_SUMMIT_OLD,
       C_SUMMIT_CHARGE, C_BROADCAST, C_ORBIT, C_COUNT };

inline const std::vector<Cut> &cuts() {
    static const std::vector<Cut> c = {
        {0.0f, 7.0f, SC_VAULT, C_WAKE},        {7.0f, 14.0f, SC_VAULT, C_VAULT},
        {14.0f, 19.5f, SC_SHAFT, C_ASCENT},    {19.5f, 23.0f, SC_SHAFT, C_DOOR},
        {23.0f, 32.0f, SC_CITY, C_SURFACE},    {32.0f, 39.0f, SC_CITY, C_CITY},
        {39.0f, 42.5f, SC_SUMMIT, C_SUMMIT_WIDE}, {42.5f, 46.0f, SC_SUMMIT, C_SUMMIT_TWO},
        {46.0f, 48.6f, SC_SUMMIT, C_SUMMIT_OLD},  {48.6f, 50.75f, SC_SUMMIT, C_SUMMIT_CHARGE},
        {50.75f, 54.75f, SC_CITY, C_BROADCAST},   {54.75f, 60.0f, SC_ORBIT, C_ORBIT},
    };
    return c;
}
inline const Cut &cutAt(float t) {
    for (const Cut &c : cuts())
        if (t < c.end) return c;
    return cuts().back();
}

// ---------------------------------------------------------------- signals
constexpr float T_BROADCAST = 50.05f;
struct Sig { float t; int scene; V3 origin; float speed, amp, width, life; };
inline const std::vector<Sig> &signals() {
    static const std::vector<Sig> s = {
        {10.00f, SC_VAULT, V3(0, 30, -3), 19.f, 1.0f, 0.75f, 4.0f},
        {12.40f, SC_VAULT, V3(0, 30, -3), 22.f, 1.1f, 0.9f, 3.5f},
        {15.60f, SC_SHAFT, V3(0, 215, 0), 75.f, 1.0f, 2.2f, 2.6f},
        {17.90f, SC_SHAFT, V3(0, 320, 0), 80.f, 1.0f, 2.2f, 2.6f},
        {24.70f, SC_CITY, V3(0, 786, 0), 640.f, 1.1f, 26.f, 4.6f},
        {28.40f, SC_CITY, V3(0, 786, 0), 640.f, 1.1f, 26.f, 4.6f},
        {33.30f, SC_CITY, V3(0, 786, 0), 560.f, 0.9f, 14.f, 4.0f},
        {36.20f, SC_CITY, V3(0, 786, 0), 560.f, 1.0f, 14.f, 4.0f},
        {39.60f, SC_SUMMIT, V3(0, 782.8f, 0), 16.f, 0.55f, 0.45f, 3.0f},
        {41.90f, SC_SUMMIT, V3(0, 782.8f, 0), 15.f, 0.42f, 0.45f, 3.0f},
        {44.60f, SC_SUMMIT, V3(0, 782.8f, 0), 13.f, 0.25f, 0.45f, 2.5f},
        {T_BROADCAST, SC_SUMMIT, V3(0, 790, 0), 30.f, 1.7f, 0.9f, 3.0f},
        {T_BROADCAST, SC_CITY, V3(0, 790, 0), 430.f, 1.7f, 20.f, 5.0f},
        {52.20f, SC_CITY, V3(0, 790, 0), 430.f, 0.8f, 16.f, 3.0f},
    };
    return s;
}

// the answer from deep space: five notes, matched by the soundtrack
constexpr float REPLY_T[5] = {55.40f, 55.80f, 56.20f, 56.60f, 57.10f};

// ---------------------------------------------------------------- the machines
inline float spinSpeed(float t) {
    return ke(t, {{0, 0}, {2.9f, 0}, {4.6f, 1.0f}, {9.8f, 0.55f}, {11.6f, 0.4f}, {12.6f, 1.9f}, {14.f, 4.2f},
                  {19.f, 4.8f}, {22.f, 2.5f}, {24.5f, 1.5f}, {32.f, 1.8f}, {39.f, 1.4f}, {42.6f, 0.7f},
                  {46.f, 0.9f}, {48.6f, 1.3f}, {49.8f, 5.5f}, {50.6f, 1.2f}, {60.f, 1.0f}});
}
inline float oldSpin(float t) {
    return ke(t, {{0, 0.30f}, {43.f, 0.28f}, {46.f, 0.14f}, {48.f, 0.f}, {60, 0.f}});
}

// Angles are never wrapped: motion blur interpolates them, and a wrap between shutter
// open and close would sweep a ring through a whole turn. Each alignment therefore
// eases toward one fixed number of turns, chosen from the spin at `refSpin`.
inline void gimbals(CorePose &p, float spin, float settle, float yaw0, float pitch0, float refSpin) {
    // settle=1: the rings line up into a concentric iris facing (yaw0,pitch0)
    const float ys[3] = {0.83f, -0.61f, 0.47f}, ps[3] = {0.57f, 1.13f, -0.86f};
    const float yo[3] = {0.4f, 2.1f, 4.0f}, po[3] = {1.1f, 0.5f, 2.3f};
    for (int i = 0; i < 3; i++) {
        float y = yo[i] + spin * ys[i], q = po[i] + spin * ps[i];
        float ty = yaw0 + TAU * std::round((yo[i] + refSpin * ys[i] - yaw0) / TAU);
        float tq = pitch0 + TAU * std::round((po[i] + refSpin * ps[i] - pitch0) / TAU);
        p.yaw[i] = y + (ty - y) * settle;
        p.pitch[i] = q + (tq - q) * settle;
    }
}

inline CorePose blankPose() {
    CorePose p{};
    p.scale = 0.7f; p.look = V3(0, 0, 1); p.open = 0.45f; p.heart = 1.f;
    p.color = V3(0.20f, 0.70f, 1.0f); p.power = 10.f; p.visible = 1; p.broken = 0;
    return p;
}

// where the protagonist is (used by cameras too)
inline V3 heroPos(int cut, float t) {
    float bob = sinf(t * 1.7f) * 0.035f;
    switch (cut) {
        case C_WAKE:  return V3(0, 2.9f + bob * smooth(3.f, 6.f, t), 0);
        case C_VAULT: return V3(0, kf(t, {{7, 2.9f}, {12.2f, 3.0f}, {12.8f, 3.3f}, {13.4f, 6.0f}, {14.f, 13.f}}) + bob, 0);
        case C_ASCENT:return V3(0.25f * sinf(t * 1.9f), kf(t, {{14, 70.f}, {15.f, 100.f}, {16.f, 140.f}, {18.f, 236.f}, {19.5f, 310.f}}), 0.25f * cosf(t * 1.4f));
        case C_DOOR:  return V3(0, kf(t, {{19.5f, 352.f}, {20.4f, 378.f}, {21.3f, 388.f}, {22.0f, 394.f}, {22.6f, 405.f}, {23.f, 418.f}}), 0);
        case C_SURFACE: return kv(t, {{23.f, V3(16.f, 2.2f, 2336.f)}, {25.f, V3(17.5f, 4.5f, 2290.f)}, {27.f, V3(16.f, 9.f, 2130.f)}, {29.5f, V3(11.f, 66.f, 1810.f)}, {32.f, V3(6.f, 150.f, 1370.f)}}) + V3(0, bob * 3.f, 0);
        case C_CITY:  return kv(t, {{32.f, V3(-9.f, 86.f, 905.f)}, {34.f, V3(12.f, 92.f, 775.f)}, {36.f, V3(-6.f, 108.f, 640.f)}, {39.f, V3(3.f, 172.f, 438.f)}}) + V3(0, bob * 4.f, 0);
        case C_SUMMIT_WIDE: return kv(t, {{39.f, V3(-12.f, 776.f, 21.f)}, {40.2f, V3(-9.f, 783.5f, 13.f)}, {41.4f, V3(-5.4f, 783.6f, 5.5f)}, {42.5f, V3(-3.7f, 783.2f, 2.4f)}});
        case C_SUMMIT_TWO:  return V3(-3.1f, 783.0f + bob * 1.5f, 1.7f);
        case C_SUMMIT_OLD:  return V3(-3.1f, 783.0f + bob * 1.5f, 1.7f);
        case C_SUMMIT_CHARGE: return V3(kf(t, {{48.6f, -3.1f}, {49.7f, 0.f}, {50.75f, 0.f}}), kf(t, {{48.6f, 783.0f}, {49.7f, 788.6f}, {50.75f, 790.f}}), kf(t, {{48.6f, 1.7f}, {49.7f, 0.f}, {50.75f, 0.f}}));
        case C_BROADCAST: return V3(0, 791.f + (t - 50.75f) * 2.5f, 0);
        default: return V3(0, 791.f, 0);
    }
}

inline void performers(int cut, float t, CorePose &hero, CorePose &old) {
    hero = blankPose();
    old = blankPose();
    old.visible = 0;
    float spin = integrate(t, spinSpeed);
    hero.pos = heroPos(cut, t);
    float settle = ke(t, {{0, 1}, {2.7f, 1}, {4.8f, 0}, {11.5f, 0}, {12.1f, 0.96f}, {12.55f, 0.9f}, {13.6f, 0},
                          {48.6f, 0}, {49.9f, 1.f}, {50.2f, 1.f}, {51.f, 0}});
    // alignment plane: facing +z, or (when listening upward) facing the sky
    float pitch0 = PI * 0.5f;
    if (t > 8.f && t < 30.f) pitch0 = 0.f;
    float refT = t < 8.f ? 2.0f : t < 30.f ? 12.4f : 50.0f;
    gimbals(hero, spin, settle, 0.f, pitch0, integrate(refT, spinSpeed));

    hero.heart = ke(t, {{0, 0}, {1.55f, 0}, {1.72f, 0.55f}, {1.86f, 0.04f}, {2.2f, 0.10f}, {2.34f, 0.8f}, {2.48f, 0.18f}, {3.4f, 1.f}});
    hero.open = ke(t, {{0, 0.03f}, {3.1f, 0.03f}, {3.45f, 0.42f}, {3.7f, 0.05f}, {4.05f, 0.62f}, {10.8f, 0.55f}, {11.8f, 0.80f},
                       {42.5f, 0.6f}, {46.f, 0.75f}, {48.f, 0.55f}, {49.9f, 1.05f}, {60, 0.8f}});
    // what it is looking at
    V3 toCam = V3(0.10f, 0.03f, 1.f);
    if (cut == C_WAKE) hero.look = normalize(kv(t, {{0, toCam}, {4.3f, toCam}, {4.9f, V3(-0.8f, 0.0f, 0.6f)}, {5.6f, V3(0.75f, 0.2f, 0.62f)}, {6.4f, toCam}, {7.f, toCam}}));
    else if (cut == C_VAULT) hero.look = normalize(kv(t, {{7, toCam}, {8.4f, V3(0.7f, -0.1f, 0.7f)}, {9.6f, V3(-0.6f, 0.0f, 0.7f)}, {10.55f, V3(-0.4f, 0.1f, 0.8f)}, {11.15f, V3(0.02f, 1.f, 0.15f)}, {14.f, V3(0, 1, 0.05f)}}));
    else if (cut == C_ASCENT || cut == C_DOOR) hero.look = V3(0, 1, 0.08f);
    else if (cut == C_SURFACE) hero.look = normalize(kv(t, {{23.f, V3(0, 1, 0)}, {24.6f, V3(0.7f, 0.2f, 0.3f)}, {26.f, V3(-0.6f, 0.15f, -0.6f)}, {27.2f, V3(0, 0.25f, -1)}, {32.f, V3(0, 0.3f, -1)}}));
    else if (cut == C_CITY) hero.look = normalize(V3(0.25f * sinf(t * 1.1f), 0.12f, -1.f));

    hero.scale = (cut >= C_SURFACE && cut <= C_CITY) ? 0.95f : 0.7f;
    hero.power = cut == C_ASCENT ? 70.f : cut == C_DOOR ? 40.f : cut == C_SURFACE ? 60.f : cut == C_CITY ? 90.f : 11.f;

    // the inheritance: cyan becomes gold
    float g = ke(t, {{44.0f, 0.f}, {48.2f, 1.f}});
    hero.color = mix(V3(0.20f, 0.70f, 1.0f), V3(1.0f, 0.62f, 0.17f), g);

    if (cut >= C_SUMMIT_WIDE && cut <= C_SUMMIT_CHARGE) {
        hero.scale = 0.95f;
        hero.power = ke(t, {{39, 7.f}, {48.6f, 9.f}, {50.0f, 30.f}, {50.75f, 24.f}});
        V3 oldPos(0.f, 782.75f, 0.f);
        V3 toOld = normalize(oldPos - hero.pos);
        if (cut == C_SUMMIT_WIDE || cut == C_SUMMIT_TWO) hero.look = toOld;
        else if (cut == C_SUMMIT_OLD) hero.look = normalize(kv(t, {{46, toOld}, {47.9f, toOld}, {48.6f, V3(0.2f, 0.9f, 0.4f)}}));
        else hero.look = normalize(kv(t, {{48.6f, V3(0.2f, 0.7f, 0.7f)}, {49.8f, V3(0.2f, -0.35f, 0.9f)}, {50.75f, V3(0.15f, -0.3f, 0.9f)}}));

        old.visible = 1;
        old.broken = 1;
        old.pos = oldPos + V3(0, 0.05f * sinf(t * 0.9f) * ke(t, {{45, 1}, {47, 0}}), 0);
        old.scale = 1.2f;
        old.color = V3(1.0f, 0.40f, 0.09f);
        float flick = 0.80f + 0.20f * sinf(t * 23.f) * sinf(t * 7.3f) - 0.5f * gauss(t - 40.9f, 0.07f) - 0.6f * gauss(t - 42.1f, 0.05f);
        float life = ke(t, {{39, 0.62f}, {42.7f, 0.50f}, {43.3f, 0.95f}, {45.f, 0.62f}, {46.6f, 0.30f}, {47.5f, 0.10f}, {47.75f, 0.24f}, {48.15f, 0.f}});
        old.heart = life * flick;
        old.power = 7.f;
        gimbals(old, integrate(t, oldSpin), ke(t, {{46.4f, 0}, {48.3f, 0.85f}}), 0.35f, 0.25f, integrate(47.4f, oldSpin));
        V3 toHero = normalize(heroPos(C_SUMMIT_TWO, t) - oldPos);
        old.look = normalize(kv(t, {{39, V3(0.3f, -0.35f, 0.8f)}, {42.6f, V3(0.3f, -0.35f, 0.8f)}, {43.6f, toHero}, {46.6f, toHero}, {48.2f, V3(-0.5f, -0.65f, 0.6f)}}));
        old.open = ke(t, {{39, 0.20f}, {42.8f, 0.22f}, {43.8f, 0.62f}, {46.5f, 0.45f}, {48.2f, 0.06f}});
    } else {
        old.pos = V3(0, -1000, 0);
    }
}

// ---------------------------------------------------------------- cameras
// `upRef` must stay clear of the view direction for a whole cut: switching it mid-shot
// flips the picture. Shots that look up a shaft use (0,0,-1).
inline Cam lookAt(V3 pos, V3 target, float hfovDeg, float aperture, float focus, float rollDeg = 0.f, V3 upRef = V3(0, 1, 0)) {
    Cam c;
    c.pos = pos;
    c.fwd = normalize(target - pos);
    c.right = normalize(cross(c.fwd, upRef));
    c.up = cross(c.right, c.fwd);
    float r = rollDeg * PI / 180.f;
    V3 rr = c.right * cosf(r) + c.up * sinf(r);
    c.up = c.up * cosf(r) - c.right * sinf(r);
    c.right = rr;
    c.tanHalf = tanf(hfovDeg * PI / 360.f);
    c.aperture = aperture;
    c.focus = focus > 0 ? focus : len(target - pos);
    return c;
}

inline V3 handheld(float t, float amp) {
    return V3(sinf(t * 1.31f) + 0.5f * sinf(t * 2.87f + 1.f), sinf(t * 1.73f + 2.f) + 0.5f * sinf(t * 3.11f), sinf(t * 0.97f + 4.f)) * amp;
}

inline Cam camera(int cut, float t) {
    V3 h = heroPos(cut, t);
    switch (cut) {
        case C_WAKE: {
            V3 p = kv(t, {{0, V3(0.35f, 2.86f, 2.75f)}, {3.f, V3(0.55f, 2.9f, 3.1f)}, {7.f, V3(1.25f, 3.15f, 4.25f)}});
            V3 tg = kv(t, {{0, V3(0, 2.9f, 0)}, {7.f, V3(0, 2.92f, 0)}});
            return lookAt(p + handheld(t, 0.008f), tg, kf(t, {{0, 40}, {7, 45}}), 0.055f, len(p - h) - 0.35f);
        }
        case C_VAULT: {
            V3 p = kv(t, {{7, V3(1.9f, 3.5f, 6.2f)}, {9.f, V3(3.4f, 6.8f, 13.f)}, {11.5f, V3(3.9f, 10.2f, 19.5f)}, {14.f, V3(2.6f, 8.0f, 20.5f)}});
            V3 tg = kv(t, {{7, V3(0, 3.0f, -0.5f)}, {9.f, V3(0, 4.6f, -5.f)}, {11.0f, V3(0, 6.2f, -7.f)}, {12.6f, V3(0, 5.2f, -5.f)}, {14.f, V3(0, 10.5f, -3.f)}});
            return lookAt(p + handheld(t, 0.012f), tg, kf(t, {{7, 50}, {10.f, 72}, {14.f, 74}}), 0.02f, len(p - h));
        }
        case C_ASCENT: {
            V3 off = kv(t, {{14.f, V3(3.6f, 7.0f, 2.6f)}, {15.0f, V3(3.0f, 0.3f, 2.2f)}, {15.9f, V3(1.5f, -3.6f, 1.6f)}, {17.5f, V3(-1.1f, -4.4f, 1.1f)}, {19.5f, V3(-0.5f, -6.5f, 0.6f)}});
            V3 tg = h + kv(t, {{14.f, V3(0, 0, 0)}, {15.5f, V3(0, 1.2f, 0)}, {19.5f, V3(0, 6.f, 0)}});
            V3 p = h + off + handheld(t * 3.f, 0.03f);
            if (t < 14.9f) p = V3(p.x, kf(t, {{14, 87.f}, {14.9f, 97.f}}), p.z);  // wait for it to tear past
            return lookAt(p, tg, kf(t, {{14, 70}, {17, 84}, {19.5f, 78}}), 0.01f, len(h - p), kf(t, {{14, -8}, {19.5f, 34}}), V3(0, 0, -1));
        }
        case C_DOOR: {
            V3 p = kv(t, {{19.5f, V3(2.6f, 366.f, 2.0f)}, {21.0f, V3(2.3f, 374.f, 1.7f)}, {22.f, V3(1.3f, 384.f, 1.1f)}, {23.f, V3(0.3f, 399.f, 0.3f)}});
            V3 tg = V3(0, SH_TOP + 2.f, 0);
            if (p.y > SH_TOP - 3.f) tg = V3(0, p.y + 10.f, 0);
            V3 q = p + handheld(t * 6.f, 0.035f * smooth(19.9f, 20.5f, t) * smooth(22.3f, 21.4f, t));
            return lookAt(q, tg, 82.f, 0.01f, len(h - q), kf(t, {{19.5f, 34}, {23.f, 62}}), V3(0, 0, -1));
        }
        case C_SURFACE: {
            V3 p = kv(t, {{23.f, V3(17.5f, 1.3f, 2348.f)}, {25.f, V3(19.f, 2.6f, 2303.f)}, {27.f, V3(20.f, 8.f, 2147.f)}, {29.5f, V3(17.f, 74.f, 1836.f)}, {32.f, V3(9.f, 172.f, 1404.f)}});
            V3 tg = kv(t, {{23.f, V3(8.f, 70.f, 1900.f)}, {25.2f, V3(6.f, 90.f, 1800.f)}, {27.4f, V3(2.f, 280.f, 200.f)}, {32.f, V3(0.f, 340.f, 0.f)}});
            return lookAt(p + handheld(t, 0.03f), tg, kf(t, {{23, 76}, {26.5f, 70}, {32, 66}}), 0.015f, len(h - p), kf(t, {{23, 0}, {26.f, -4}, {28.5f, 7}, {30.5f, 2}, {32, 0}}));
        }
        case C_CITY: {
            V3 p = kv(t, {{32.f, V3(-2.f, 90.f, 920.f)}, {34.f, V3(4.f, 93.f, 787.f)}, {36.f, V3(1.f, 107.f, 653.f)}, {39.f, V3(-1.f, 170.f, 452.f)}});
            V3 tg = h + kv(t, {{32.f, V3(2.f, 5.f, -40.f)}, {35.f, V3(-2.f, 11.f, -45.f)}, {37.5f, V3(0.f, 55.f, -60.f)}, {39.f, V3(0.f, 120.f, -90.f)}});
            return lookAt(p + handheld(t * 1.5f, 0.12f), tg, 78.f, 0.02f, len(h - p), kf(t, {{32, -7}, {33.6f, 9}, {35.6f, -8}, {37.5f, 3}, {39, 0}}));
        }
        case C_SUMMIT_WIDE: {
            V3 p = kv(t, {{39.f, V3(21.f, 787.5f, 33.f)}, {42.5f, V3(11.5f, 785.2f, 21.f)}});
            V3 tg = kv(t, {{39.f, V3(-2.f, 785.0f, -3.f)}, {42.5f, V3(-1.6f, 783.6f, -1.f)}});
            return lookAt(p + handheld(t, 0.03f), tg, 58.f, 0.04f, len(p - V3(-1.f, 783.f, 1.f)));
        }
        case C_SUMMIT_TWO: {
            V3 p = kv(t, {{42.5f, V3(3.0f, 783.55f, 8.6f)}, {46.f, V3(0.2f, 783.25f, 8.0f)}});
            V3 tg = kv(t, {{42.5f, V3(-1.35f, 782.95f, 0.7f)}, {46.f, V3(-1.6f, 782.95f, 0.85f)}});
            return lookAt(p + handheld(t, 0.012f), tg, 42.f, 0.10f, len(tg - p));
        }
        case C_SUMMIT_OLD: {
            V3 p = kv(t, {{46.f, V3(2.9f, 783.1f, 4.1f)}, {48.6f, V3(2.2f, 783.3f, 3.6f)}});
            V3 tg = kv(t, {{46.f, V3(-0.35f, 782.75f, 0.2f)}, {47.8f, V3(-0.4f, 782.75f, 0.2f)}, {48.6f, V3(-0.9f, 782.95f, 0.6f)}});
            return lookAt(p + handheld(t, 0.008f), tg, 46.f, 0.11f, len(p - V3(0.3f, 782.9f, 0.6f)));
        }
        case C_SUMMIT_CHARGE: {
            V3 p = kv(t, {{48.6f, V3(2.5f, 782.6f, 10.5f)}, {50.f, V3(3.8f, 782.3f, 12.f)}, {50.75f, V3(4.4f, 782.7f, 14.f)}});
            V3 tg = h + V3(0, kf(t, {{48.6f, 0.2f}, {50.75f, 0.0f}}), 0);
            float shake = smooth(T_BROADCAST - 0.05f, T_BROADCAST + 0.05f, t) * expf(-(t - T_BROADCAST) * 3.f);
            return lookAt(p + handheld(t * 14.f, 0.10f * shake) + handheld(t, 0.01f), tg, kf(t, {{48.6f, 52}, {50.f, 58}, {50.75f, 76}}), 0.05f, len(p - h));
        }
        case C_BROADCAST: {
            V3 p = kv(t, {{50.75f, V3(120.f, 1040.f, 300.f)}, {52.f, V3(210.f, 1120.f, 560.f)}, {53.4f, V3(330.f, 1150.f, 900.f)}, {54.75f, V3(480.f, 1330.f, 1280.f)}});
            V3 tg = kv(t, {{50.75f, V3(0, 560.f, 0)}, {52.f, V3(0, 420.f, -50.f)}, {53.4f, V3(0, 300.f, -150.f)}, {54.75f, V3(0, 260.f, -260.f)}});
            return lookAt(p, tg, kf(t, {{50.75f, 70}, {54.75f, 76}}), 0.f, len(tg - p), kf(t, {{50.75f, 0}, {54.75f, -9}}));
        }
        default: {
            V3 p = kv(t, {{54.75f, V3(0.f, 0.30f, 2.25f)}, {56.3f, V3(0.f, 0.52f, 3.15f)}, {60.f, V3(0.f, 0.60f, 3.55f)}});
            V3 tg = kv(t, {{54.75f, V3(0.f, 0.55f, 0.f)}, {56.3f, V3(0.f, 0.96f, 0.f)}, {60.f, V3(0.f, 1.02f, 0.f)}});
            return lookAt(p, tg, 58.f, 0.f, len(tg - p));
        }
    }
}

// ---------------------------------------------------------------- frame assembly
inline void fillEmitters(int cut, float t, const CorePose &hero, const V3 &heroVel, const Cam &cam, std::vector<Emitter> &em) {
    em.clear();
    auto add = [&](int type, int count, V3 a, V3 b, float size, float gain, float spread, float t0, V3 col, uint32_t seed) {
        em.push_back(Emitter{type, count, a, b, size, gain, spread, t0, col, seed});
    };
    V3 cyan(0.35f, 0.75f, 1.f), amber(1.f, 0.48f, 0.13f), gold(1.f, 0.66f, 0.22f);
    switch (cut) {
        case C_WAKE:
            add(PT_DUST, 2600, V3(0, 3.f, 1.f), V3(10, 5, 9), 0.0055f, 1.0f, 0, 0, V3(0.20f, 0.30f, 0.40f), 11);
            break;
        case C_VAULT:
            add(PT_DUST, 2600, V3(0, 3.f, 1.f), V3(10, 5, 9), 0.0055f, 0.9f, 0, 0, V3(0.20f, 0.30f, 0.40f), 11);
            add(PT_DUST, 6000, V3(0, 9.f, 2.f), V3(40, 20, 44), 0.011f, 0.8f, 0, 0, V3(0.14f, 0.22f, 0.32f), 12);
            if (t > 13.f) add(PT_WAKE, 500, hero.pos, heroVel, 0.022f, 2.2f, 0.5f, 0, cyan * 2.f, 13);
            break;
        case C_ASCENT:
            add(PT_DUST, 3000, V3(0, hero.pos.y + 2.f, 0), V3(12, 26, 12), 0.012f, 1.4f, 0, 0, V3(0.25f, 0.4f, 0.55f), 14);
            add(PT_WAKE, 800, hero.pos, heroVel, 0.016f, 1.7f, 1.0f, 0, cyan * 2.2f, 15);
            break;
        case C_DOOR:
            add(PT_DUST, 3500, V3(0, SH_TOP - 14.f, 0), V3(13, 26, 13), 0.014f, 1.5f, 0, 0, V3(0.45f, 0.6f, 0.8f), 16);
            add(PT_WAKE, 700, hero.pos, heroVel, 0.020f, 2.5f, 0.8f, 0, cyan * 2.f, 17);
            break;
        case C_SURFACE:
            add(PT_WAKE, 700, hero.pos, heroVel, 0.028f, 0.9f, 1.4f, 0, cyan * 2.f, 18);
            add(PT_DUST, 900, cam.pos + cam.fwd * 26.f, V3(46, 22, 46), 0.022f, 0.6f, 0, 0, V3(0.3f, 0.45f, 0.65f), 19);
            break;
        case C_CITY:
            add(PT_WAKE, 900, hero.pos, heroVel, 0.038f, 1.0f, 1.6f, 0, cyan * 2.f, 20);
            add(PT_DUST, 1600, cam.pos + cam.fwd * 30.f, V3(60, 40, 60), 0.03f, 0.9f, 0, 0, V3(0.45f, 0.45f, 0.55f), 21);
            break;
        case C_SUMMIT_WIDE:
            add(PT_DUST, 2200, V3(0, 785.f, 4.f), V3(34, 12, 36), 0.018f, 1.2f, 0, 0, V3(0.35f, 0.30f, 0.30f), 22);
            add(PT_WAKE, 500, hero.pos, heroVel, 0.022f, 2.0f, 0.6f, 0, cyan * 2.f, 23);
            break;
        case C_SUMMIT_TWO:
        case C_SUMMIT_OLD: {
            add(PT_DUST, 1800, V3(0, 783.5f, 2.f), V3(14, 6, 14), 0.010f, 1.1f, 0, 0, V3(0.35f, 0.28f, 0.25f), 24);
            V3 from(0.f, 782.75f, 0.f);
            float flow = ke(t, {{43.1f, 0.f}, {43.8f, 1.f}, {46.9f, 1.f}, {47.9f, 0.f}});
            if (flow > 0.f) {
                add(PT_STREAM, 3600, from, hero.pos, 0.0095f, 2.6f * flow, 0.55f, 43.0f, amber * 2.4f, 25);
                add(PT_STREAM, 250, from, hero.pos, 0.034f, 2.0f * flow, 0.9f, 43.2f, gold * 3.0f, 26);
            }
            if (t > 47.9f) add(PT_EMBERS, 700, from, V3(), 0.014f, 3.0f, 2.2f, 48.0f, amber * 2.5f, 27);
            break;
        }
        case C_SUMMIT_CHARGE:
            add(PT_DUST, 1800, V3(0, 786.f, 4.f), V3(22, 12, 22), 0.014f, 1.1f, 0, 0, V3(0.4f, 0.3f, 0.2f), 28);
            add(PT_EMBERS, 700, V3(0.f, 782.75f, 0.f), V3(), 0.014f, 2.6f, 2.2f, 48.0f, amber * 2.5f, 27);
            add(PT_STREAM, 500, V3(0, 779.f, 0), hero.pos, 0.022f, 2.2f * ke(t, {{49.f, 0}, {49.6f, 1}, {50.05f, 0}}), 2.4f, 48.4f, gold * 2.6f, 29);
            if (t > T_BROADCAST) add(PT_BURST, 1600, hero.pos, V3(), 0.035f, 3.4f, 26.f, T_BROADCAST, gold * 3.f, 30);
            break;
        default: break;
    }
}

struct Shot {
    Frame frame;
    std::vector<Emitter> emitters;
};

inline void build(float t, int frameIndex, Shot &out) {
    const Cut &c = cutAt(t + 1e-4f);
    Frame &f = out.frame;
    f = Frame{};
    f.scene = c.scene;
    f.time = t;
    f.local = t - c.start;
    f.frameIndex = frameIndex;
    float ts[2] = {t, t + SHUTTER};
    CorePose hero[2], old[2];
    for (int k = 0; k < 2; k++) {
        performers(c.id, ts[k], hero[k], old[k]);
        f.cam[k] = camera(c.id, ts[k]);
        f.core[k] = hero[k];
        f.old[k] = old[k];
    }
    // signals: keep the three most recent ones of this set
    int n = 0;
    for (int i = 0; i < 3; i++) f.pulse[i] = Pulse{V3(), -1.f, 0.f, 1.f};
    const auto &sig = signals();
    for (int i = (int)sig.size() - 1; i >= 0 && n < 3; i--) {
        const Sig &s = sig[i];
        float age = t - s.t;
        if (s.scene != c.scene || age < 0 || age > s.life) continue;
        float fade = smooth(s.life, s.life * 0.55f, age);
        f.pulse[n++] = Pulse{s.origin, age * s.speed, s.amp * fade, s.width};
    }
    f.door = c.id == C_DOOR ? ke(t, {{19.95f, 0.f}, {20.15f, 0.06f}, {20.45f, 0.07f}, {22.0f, 1.f}}) : 0.f;
    f.wave = -1.f;
    if (t >= T_BROADCAST) f.wave = c.scene == SC_SUMMIT ? (t - T_BROADCAST) * 34.f : (t - T_BROADCAST) * 430.f;
    f.planetWave = ke(t, {{54.75f, 0.10f}, {55.5f, 0.75f}, {57.8f, 1.9f}, {60.f, 2.3f}});
    f.reply = 0.f;
    for (int i = 0; i < 5; i++) {
        float a = t - REPLY_T[i];
        if (a >= 0) f.reply = std::max(f.reply, expf(-a * (i == 4 ? 0.9f : 3.2f)) * smooth(0.f, 0.07f, a) * (i == 4 ? 1.4f : 1.f));
    }
    f.cityMoon = c.id == C_BROADCAST ? 0.85f : 1.f;
    f.canyon = c.id == C_CITY ? 1 : 0;

    // ------------ grade
    f.exposure = 1.f;
    f.bloom = 0.075f;
    f.warmth = -0.35f;
    switch (c.id) {
        case C_WAKE: f.exposure = 1.05f; f.bloom = 0.09f; break;
        case C_VAULT: f.exposure = ke(t, {{7.f, 1.1f}, {9.f, 1.45f}}); break;
        case C_ASCENT: f.exposure = 1.1f; break;
        case C_DOOR: f.exposure = ke(t, {{19.5f, 1.1f}, {22.f, 1.0f}, {22.9f, 2.2f}}); f.bloom = ke(t, {{20.f, 0.08f}, {22.8f, 0.22f}}); break;
        case C_SURFACE: f.exposure = ke(t, {{23.f, 1.9f}, {24.6f, 1.15f}}); f.bloom = 0.07f; f.warmth = -0.25f; break;
        case C_CITY: f.exposure = 1.2f; break;
        case C_SUMMIT_WIDE: f.exposure = 1.1f; f.warmth = -0.1f; break;
        case C_SUMMIT_TWO: f.warmth = ke(t, {{43.f, -0.1f}, {46.f, 0.4f}}); break;
        case C_SUMMIT_OLD: f.warmth = 0.25f; f.exposure = ke(t, {{47.5f, 1.f}, {48.3f, 0.9f}}); break;
        case C_SUMMIT_CHARGE: f.warmth = 0.6f; f.bloom = ke(t, {{49.f, 0.08f}, {50.05f, 0.16f}, {50.7f, 0.09f}}); break;
        case C_BROADCAST: f.warmth = 0.55f; f.exposure = 1.1f; break;
        case C_ORBIT: f.warmth = 0.2f; f.exposure = 1.1f; break;
    }
    f.fadeBlack = 0.f;
    f.fadeWhite = 0.f;
    f.fadeBlack = std::max(f.fadeBlack, 1.f - ke(t, {{0.f, 0.f}, {1.4f, 1.f}}));
    f.fadeBlack = std::max(f.fadeBlack, ke(t, {{59.45f, 0.f}, {59.97f, 1.f}}));
    f.fadeBlack = std::max(f.fadeBlack, ke(t, {{38.75f, 0.f}, {38.999f, 1.f}}) * (t < 39.f ? 1.f : 0.f));
    if (t >= 39.f && t < 39.5f) f.fadeBlack = 1.f - smooth(39.f, 39.5f, t);
    // out through the door into the light
    if (t < 23.f) f.fadeWhite = ke(t, {{22.45f, 0.f}, {22.99f, 1.f}});
    else f.fadeWhite = ke(t, {{23.f, 1.f}, {24.1f, 0.f}});
    // the broadcast flash
    if (t >= T_BROADCAST && t < 50.75f) {
        float k = expf(-(t - T_BROADCAST) * 6.f) * smooth(0.f, 0.04f, t - T_BROADCAST);
        f.exposure += 2.2f * k;
        f.bloom += 0.20f * k;
    }
    if (t >= 50.5f && t < 50.75f) f.fadeWhite = 0.75f * smooth(50.5f, 50.75f, t);
    if (t >= 50.75f && t < 51.2f) f.fadeWhite = 0.75f * (1.f - smooth(50.75f, 51.2f, t));
    if (t >= 54.35f && t < 54.75f) f.fadeBlack = smooth(54.35f, 54.75f, t);
    if (t >= 54.75f && t < 55.25f) f.fadeBlack = 1.f - smooth(54.75f, 55.25f, t);

    V3 vel = (heroPos(c.id, t + 0.02f) - heroPos(c.id, t - 0.02f)) * 25.f;
    fillEmitters(c.id, t, hero[0], vel, f.cam[0], out.emitters);
}

}  // namespace film
