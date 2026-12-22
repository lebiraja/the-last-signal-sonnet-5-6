// math.cuh — small vector/noise/SDF library shared by host (director) and device (renderer).
#pragma once
#include <cuda_runtime.h>
#include <math.h>
#include <stdint.h>

#define HD __host__ __device__ inline

static constexpr float PI = 3.14159265358979f;
static constexpr float TAU = 6.28318530717959f;

struct V2 {
    float x, y;
    HD V2() : x(0), y(0) {}
    HD V2(float a, float b) : x(a), y(b) {}
};
struct V3 {
    float x, y, z;
    HD V3() : x(0), y(0), z(0) {}
    HD explicit V3(float a) : x(a), y(a), z(a) {}
    HD V3(float a, float b, float c) : x(a), y(b), z(c) {}
};

HD V3 operator+(V3 a, V3 b) { return V3(a.x + b.x, a.y + b.y, a.z + b.z); }
HD V3 operator-(V3 a, V3 b) { return V3(a.x - b.x, a.y - b.y, a.z - b.z); }
HD V3 operator-(V3 a) { return V3(-a.x, -a.y, -a.z); }
HD V3 operator*(V3 a, V3 b) { return V3(a.x * b.x, a.y * b.y, a.z * b.z); }
HD V3 operator*(V3 a, float s) { return V3(a.x * s, a.y * s, a.z * s); }
HD V3 operator*(float s, V3 a) { return a * s; }
HD V3 operator/(V3 a, float s) { return a * (1.f / s); }
HD V3 &operator+=(V3 &a, V3 b) { a = a + b; return a; }
HD V3 &operator*=(V3 &a, float s) { a = a * s; return a; }
HD V3 &operator*=(V3 &a, V3 b) { a = a * b; return a; }
HD V2 operator+(V2 a, V2 b) { return V2(a.x + b.x, a.y + b.y); }
HD V2 operator-(V2 a, V2 b) { return V2(a.x - b.x, a.y - b.y); }
HD V2 operator*(V2 a, float s) { return V2(a.x * s, a.y * s); }

HD float dot(V3 a, V3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
HD float dot(V2 a, V2 b) { return a.x * b.x + a.y * b.y; }
HD float len(V3 a) { return sqrtf(dot(a, a)); }
HD float len(V2 a) { return sqrtf(dot(a, a)); }
HD V3 normalize(V3 a) { float l = len(a); return l > 1e-12f ? a * (1.f / l) : V3(0, 1, 0); }
HD V3 cross(V3 a, V3 b) { return V3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x); }
HD V3 reflect(V3 d, V3 n) { return d - n * (2.f * dot(d, n)); }

HD float clampf(float x, float a, float b) { return x < a ? a : (x > b ? b : x); }
HD float sat(float x) { return clampf(x, 0.f, 1.f); }
HD float mixf(float a, float b, float t) { return a + (b - a) * t; }
HD V3 mix(V3 a, V3 b, float t) { return a + (b - a) * t; }
HD float smooth(float a, float b, float x) { float t = sat((x - a) / (b - a)); return t * t * (3.f - 2.f * t); }
HD float fractf(float x) { return x - floorf(x); }
HD float sqr(float x) { return x * x; }
HD float gauss(float x, float w) { float q = x / w; return expf(-q * q); }
HD float lum(V3 c) { return 0.2126f * c.x + 0.7152f * c.y + 0.0722f * c.z; }
HD V3 vexp(V3 c) { return V3(expf(c.x), expf(c.y), expf(c.z)); }

// 3x3 matrix stored as rows; mul() maps a vector into the frame the rows describe.
struct M3 {
    V3 r0, r1, r2;
};
HD V3 mul(const M3 &m, V3 v) { return V3(dot(m.r0, v), dot(m.r1, v), dot(m.r2, v)); }
HD V3 tmul(const M3 &m, V3 v) { return m.r0 * v.x + m.r1 * v.y + m.r2 * v.z; }
HD M3 basisFromDir(V3 fwd) {
    V3 f = normalize(fwd);
    V3 up = fabsf(f.y) > 0.98f ? V3(0, 0, 1) : V3(0, 1, 0);
    V3 r = normalize(cross(up, f));
    V3 u = cross(f, r);
    return M3{r, u, f};
}
// world->local for an object rotated by yaw then pitch
HD M3 rotYX(float yaw, float pitch) {
    float cy = cosf(yaw), sy = sinf(yaw), cx = cosf(pitch), sx = sinf(pitch);
    return M3{V3(cy, 0, -sy), V3(sy * sx, cx, cy * sx), V3(sy * cx, -sx, cy * cx)};
}

// ---------------------------------------------------------------- hashing / noise
HD uint32_t hashu(uint32_t x) {
    x ^= x >> 16; x *= 0x7feb352dU;
    x ^= x >> 15; x *= 0x846ca68bU;
    x ^= x >> 16; return x;
}
HD uint32_t hash2u(int a, int b) { return hashu(hashu((uint32_t)a) ^ ((uint32_t)b * 0x9e3779b9U)); }
HD uint32_t hash3u(int a, int b, int c) { return hashu(hash2u(a, b) ^ ((uint32_t)c * 0x85ebca6bU)); }
HD float u01(uint32_t h) { return (h >> 8) * (1.f / 16777216.f); }
HD float hash1(int a) { return u01(hashu((uint32_t)a * 0x9e3779b9U + 17u)); }
HD float hash2(int a, int b) { return u01(hash2u(a, b)); }
HD float hash3(int a, int b, int c) { return u01(hash3u(a, b, c)); }

HD float vnoise(V3 p) {
    float fx = floorf(p.x), fy = floorf(p.y), fz = floorf(p.z);
    int ix = (int)fx, iy = (int)fy, iz = (int)fz;
    float x = p.x - fx, y = p.y - fy, z = p.z - fz;
    x = x * x * (3 - 2 * x); y = y * y * (3 - 2 * y); z = z * z * (3 - 2 * z);
    float a = mixf(hash3(ix, iy, iz), hash3(ix + 1, iy, iz), x);
    float b = mixf(hash3(ix, iy + 1, iz), hash3(ix + 1, iy + 1, iz), x);
    float c = mixf(hash3(ix, iy, iz + 1), hash3(ix + 1, iy, iz + 1), x);
    float d = mixf(hash3(ix, iy + 1, iz + 1), hash3(ix + 1, iy + 1, iz + 1), x);
    return mixf(mixf(a, b, y), mixf(c, d, y), z);
}
HD float fbm(V3 p, int oct) {
    float a = 0.5f, s = 0.f;
    for (int i = 0; i < oct; i++) {
        s += a * vnoise(p);
        p = V3(p.x * 2.03f + 11.7f, p.y * 2.01f + 3.1f, p.z * 2.02f + 7.9f);
        a *= 0.5f;
    }
    return s;
}

// ---------------------------------------------------------------- SDF / intersections
HD float sdBox2(V2 p, V2 b) {
    V2 q(fabsf(p.x) - b.x, fabsf(p.y) - b.y);
    V2 o(fmaxf(q.x, 0.f), fmaxf(q.y, 0.f));
    return len(o) + fminf(fmaxf(q.x, q.y), 0.f);
}
HD float sdBox3(V3 p, V3 b) {
    V3 q(fabsf(p.x) - b.x, fabsf(p.y) - b.y, fabsf(p.z) - b.z);
    V3 o(fmaxf(q.x, 0.f), fmaxf(q.y, 0.f), fmaxf(q.z, 0.f));
    return len(o) + fminf(fmaxf(q.x, fmaxf(q.y, q.z)), 0.f);
}
// ray/AABB: returns entry distance or -1. n receives the face normal.
HD float rayBox(V3 ro, V3 rd, V3 c, V3 h, V3 &n) {
    V3 inv(1.f / (fabsf(rd.x) > 1e-8f ? rd.x : 1e-8f), 1.f / (fabsf(rd.y) > 1e-8f ? rd.y : 1e-8f),
           1.f / (fabsf(rd.z) > 1e-8f ? rd.z : 1e-8f));
    V3 o = ro - c;
    V3 t0 = (-h - o) * inv, t1 = (h - o) * inv;
    V3 tn(fminf(t0.x, t1.x), fminf(t0.y, t1.y), fminf(t0.z, t1.z));
    V3 tf(fmaxf(t0.x, t1.x), fmaxf(t0.y, t1.y), fmaxf(t0.z, t1.z));
    float a = fmaxf(tn.x, fmaxf(tn.y, tn.z));
    float b = fminf(tf.x, fminf(tf.y, tf.z));
    if (a > b || b < 0.f || a < 0.f) return -1.f;
    if (a == tn.x) n = V3(rd.x > 0 ? -1.f : 1.f, 0, 0);
    else if (a == tn.y) n = V3(0, rd.y > 0 ? -1.f : 1.f, 0);
    else n = V3(0, 0, rd.z > 0 ? -1.f : 1.f);
    return a;
}
// ray/sphere: both roots; returns false when missed.
HD bool raySphere(V3 ro, V3 rd, V3 c, float r, float &t0, float &t1) {
    V3 o = ro - c;
    float b = dot(o, rd), q = dot(o, o) - r * r, d = b * b - q;
    if (d < 0.f) return false;
    d = sqrtf(d);
    t0 = -b - d; t1 = -b + d;
    return true;
}
// infinite vertical cylinder around the y axis
HD bool rayCylY(V3 ro, V3 rd, float r, float &t0, float &t1) {
    float a = rd.x * rd.x + rd.z * rd.z;
    if (a < 1e-8f) { if (ro.x * ro.x + ro.z * ro.z > r * r) return false; t0 = -1e9f; t1 = 1e9f; return true; }
    float b = ro.x * rd.x + ro.z * rd.z, c = ro.x * ro.x + ro.z * ro.z - r * r, d = b * b - a * c;
    if (d < 0.f) return false;
    d = sqrtf(d);
    t0 = (-b - d) / a; t1 = (-b + d) / a;
    return true;
}
