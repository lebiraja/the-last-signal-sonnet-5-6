// post.cuh — the "camera": bloom, anamorphic streaks, lens, film curve, grain.
#pragma once
#include "frame.h"

static constexpr int BLOOM_LEVELS = 7;

__device__ inline V3 fetchBilinear(const float4 *b, int w, int h, float x, float y) {
    x = clampf(x - 0.5f, 0.f, w - 1.001f);
    y = clampf(y - 0.5f, 0.f, h - 1.001f);
    int ix = (int)x, iy = (int)y;
    float fx = x - ix, fy = y - iy;
    int ix1 = min(ix + 1, w - 1), iy1 = min(iy + 1, h - 1);
    const float4 &a = b[iy * w + ix], &c = b[iy * w + ix1], &d = b[iy1 * w + ix], &e = b[iy1 * w + ix1];
    V3 top = mix(V3(a.x, a.y, a.z), V3(c.x, c.y, c.z), fx);
    V3 bot = mix(V3(d.x, d.y, d.z), V3(e.x, e.y, e.z), fx);
    return mix(top, bot, fy);
}

__global__ void downsampleKernel(const float4 *src, int sw, int sh, float4 *dst, int dw, int dh, int first) {
    int x = blockIdx.x * blockDim.x + threadIdx.x, y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= dw || y >= dh) return;
    float cx = (x + 0.5f) * sw / dw, cy = (y + 0.5f) * sh / dh;
    V3 s(0.f);
    float wsum = 0.f;
    const float off[5][3] = {{0, 0, 4}, {-1, -1, 1}, {1, -1, 1}, {-1, 1, 1}, {1, 1, 1}};
    for (int i = 0; i < 5; i++) {
        V3 c = fetchBilinear(src, sw, sh, cx + off[i][0], cy + off[i][1]);
        float w = off[i][2];
        if (first) w /= 1.f + lum(c) * 0.15f;  // tame single hot pixels before they bloom
        s += c * w;
        wsum += w;
    }
    s = s * (1.f / wsum);
    dst[y * dw + x] = make_float4(s.x, s.y, s.z, 1.f);
}

__global__ void upsampleKernel(const float4 *small, int sw, int sh, float4 *big, int bw, int bh, float keep) {
    int x = blockIdx.x * blockDim.x + threadIdx.x, y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= bw || y >= bh) return;
    float cx = (x + 0.5f) * sw / bw, cy = (y + 0.5f) * sh / bh;
    V3 s(0.f);
    for (int j = -1; j <= 1; j++)
        for (int i = -1; i <= 1; i++) {
            float w = (i ? 1.f : 2.f) * (j ? 1.f : 2.f);
            s += fetchBilinear(small, sw, sh, cx + i, cy + j) * w;
        }
    s = s * (1.f / 16.f);
    float4 &d = big[y * bw + x];
    V3 r = mix(V3(d.x, d.y, d.z), s, keep);
    d = make_float4(r.x, r.y, r.z, 1.f);
}

// horizontal streak pass with a growing stride
__global__ void streakKernel(const float4 *src, float4 *dst, int w, int h, int stride, int first) {
    int x = blockIdx.x * blockDim.x + threadIdx.x, y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= w || y >= h) return;
    V3 s(0.f);
    float wsum = 0.f;
    for (int i = -4; i <= 4; i++) {
        int xx = x + i * stride;
        float wt = expf(-fabsf((float)i) * 0.45f);
        wsum += wt;
        if (xx < 0 || xx >= w) continue;
        const float4 &c = src[y * w + xx];
        V3 v(c.x, c.y, c.z);
        if (first) v = v * sat((lum(v) - 3.0f) / 6.f);
        s += v * wt;
    }
    s = s * (1.f / wsum);
    dst[y * w + x] = make_float4(s.x, s.y, s.z, 1.f);
}

HD V3 acesFit(V3 v) {
    // Stephen Hill's fit of the ACES RRT+ODT
    V3 a(0.59719f * v.x + 0.35458f * v.y + 0.04823f * v.z, 0.07600f * v.x + 0.90834f * v.y + 0.01566f * v.z,
         0.02840f * v.x + 0.13383f * v.y + 0.83777f * v.z);
    V3 n = a * (a + V3(0.0245786f)) - V3(0.000090537f);
    V3 d = a * (a * 0.983729f + V3(0.4329510f)) + V3(0.238081f);
    V3 r(n.x / d.x, n.y / d.y, n.z / d.z);
    return V3(1.60475f * r.x - 0.53108f * r.y - 0.07367f * r.z, -0.10208f * r.x + 1.10813f * r.y - 0.00605f * r.z,
              -0.00327f * r.x - 0.07276f * r.y + 1.07602f * r.z);
}
HD float toSRGB(float c) { return c <= 0.0031308f ? 12.92f * c : 1.055f * powf(c, 1.f / 2.4f) - 0.055f; }

__global__ void gradeKernel(const float4 *hdr, const float4 *bloom, int bw, int bh, const float4 *streak, int stw, int sth,
                            uint8_t *out, int W, int H, const Frame f) {
    int x = blockIdx.x * blockDim.x + threadIdx.x, y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= W || y >= H) return;
    float u = (x + 0.5f) / W - 0.5f, v = (y + 0.5f) / H - 0.5f;
    float r2 = u * u + v * v * (float)(H * H) / (W * W);
    // lateral chromatic aberration grows toward the edges
    float k = 0.0022f * r2 * 4.f;
    V3 col;
    V3 sr = fetchBilinear(hdr, W, H, (u * (1.f - k) + 0.5f) * W, (v * (1.f - k) + 0.5f) * H);
    V3 sg = fetchBilinear(hdr, W, H, x + 0.5f, y + 0.5f);
    V3 sb = fetchBilinear(hdr, W, H, (u * (1.f + k) + 0.5f) * W, (v * (1.f + k) + 0.5f) * H);
    col = V3(sr.x, sg.y, sb.z);
    V3 bl = fetchBilinear(bloom, bw, bh, (x + 0.5f) * bw / W, (y + 0.5f) * bh / H);
    col = mix(col, bl, f.bloom);
    V3 st = fetchBilinear(streak, stw, sth, (x + 0.5f) * stw / W, (y + 0.5f) * sth / H);
    col += st * V3(0.25f, 0.45f, 1.0f) * 0.22f;
    col *= f.exposure * (1.f - 0.55f * smooth(0.05f, 0.34f, r2));

    // split toning: shadows lean cool, highlights follow the story's warmth
    float L = lum(col);
    V3 shadow = mix(V3(0.93f, 1.0f, 1.10f), V3(1.02f, 0.99f, 0.98f), sat(f.warmth));
    V3 high = mix(V3(0.97f, 1.0f, 1.04f), V3(1.07f, 1.0f, 0.90f), sat(f.warmth * 0.5f + 0.5f));
    col *= mix(shadow, high, smooth(0.02f, 0.9f, L));

    col = acesFit(col * 1.25f);
    col = V3(sat(col.x), sat(col.y), sat(col.z));
    col = mix(col, V3(1.0f, 0.99f, 0.97f), f.fadeWhite);
    col *= 1.f - f.fadeBlack;
    V3 s(toSRGB(col.x), toSRGB(col.y), toSRGB(col.z));

    uint32_t h = hash3u(x, y, f.frameIndex);
    float g = u01(h) + u01(hashu(h)) - 1.f;  // triangular noise
    float Ls = lum(s);
    float grain = g * 0.018f * (1.f - 0.7f * Ls) * (1.f - f.fadeBlack);
    for (int c = 0; c < 3; c++) {
        float val = (c == 0 ? s.x : c == 1 ? s.y : s.z) + grain + (u01(hashu(h + 7 + c)) - 0.5f) / 255.f;
        out[(y * W + x) * 3 + c] = (uint8_t)(sat(val) * 255.f + 0.5f);
    }
}
