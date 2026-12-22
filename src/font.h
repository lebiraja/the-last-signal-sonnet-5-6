// font.h — a small geometric stroke typeface drawn for this film.
// Glyphs live on a 4 x 6 grid; each polyline is a run of "xy" digit pairs.
#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <string>
#include <vector>

namespace font {

inline const char *glyph(char c) {
    switch (c) {
        case 'A': return "00 04 16 36 44 40;02 42";
        case 'B': return "00 06 36 45 44 33 03;33 42 41 30 00";
        case 'C': return "45 36 16 05 01 10 30 41";
        case 'D': return "00 06 26 44 42 20 00";
        case 'E': return "46 06 00 40;03 33";
        case 'F': return "46 06 00;03 33";
        case 'G': return "45 36 16 05 01 10 30 41 43 23";
        case 'H': return "00 06;40 46;03 43";
        case 'I': return "20 26";
        case 'J': return "46 41 30 10 01";
        case 'K': return "00 06;46 03 40";
        case 'L': return "06 00 40";
        case 'M': return "00 06 23 46 40";
        case 'N': return "00 06 40 46";
        case 'O': return "10 01 05 16 36 45 41 30 10";
        case 'P': return "00 06 36 45 44 33 03";
        case 'Q': return "10 01 05 16 36 45 41 30 10;22 40";
        case 'R': return "00 06 36 45 44 33 03;23 40";
        case 'S': return "45 36 16 05 04 13 33 42 41 30 10 01";
        case 'T': return "06 46;26 20";
        case 'U': return "06 01 10 30 41 46";
        case 'V': return "06 20 46";
        case 'W': return "06 10 23 30 46";
        case 'X': return "00 46;06 40";
        case 'Y': return "06 23 46;23 20";
        case 'Z': return "06 46 00 40";
        case '0': return "10 01 05 16 36 45 41 30 10";
        case '1': return "15 26 20";
        case '2': return "05 16 36 45 44 00 40";
        case '3': return "06 46 23 33 42 41 30 10 01";
        case '4': return "30 36 02 42";
        case '5': return "46 06 03 33 42 41 30 00";
        case '6': return "36 14 01 10 30 41 42 33 03";
        case '7': return "06 46 10";
        case '8': return "13 04 05 16 36 45 44 33 13 02 01 10 30 41 42 33";
        case '9': return "10 32 45 36 16 05 04 13 43";
        case ',': return "21 1/";  // '/' is one unit below the baseline
        case '.': return "20 20";
        case '-': return "13 33";
        case '\'': return "26 25";
        default: return "";
    }
}
inline float advance(char c) {
    if (c == 'I' || c == '1') return 3.2f;
    if (c == ' ') return 3.6f;
    if (c == ',' || c == '.' || c == '\'') return 2.6f;
    if (c == 'M' || c == 'W') return 5.2f;
    return 4.6f;
}

struct Seg { float ax, ay, bx, by; };

// width in pixels of `s` at cap height `h`, letter spacing `track` (grid units)
inline float measure(const std::string &s, float h, float track) {
    float u = h / 6.f, w = 0;
    for (char c : s) w += (advance(c) + track) * u;
    return w - track * u;
}

inline std::vector<Seg> layout(const std::string &s, float x, float y, float h, float track) {
    std::vector<Seg> out;
    float u = h / 6.f;
    for (char c : s) {
        float adv = advance(c);
        float ox = x + ((c == 'I') ? (1.6f - 2.f) * u : (c == ',' || c == '.' || c == '\'') ? -0.7f * u : (c == '1' ? -0.4f * u : (c == 'M' || c == 'W' ? 0.3f * u : 0)));
        const char *g = glyph(c);
        float px = 0, py = 0;
        bool have = false;
        for (const char *p = g; *p;) {
            if (*p == ';') { have = false; ++p; continue; }
            if (*p == ' ') { ++p; continue; }
            float gx = float(p[0] - '0'), gy = float(p[1] - '0');
            p += 2;
            float nx = ox + gx * u, ny = y - gy * u;
            if (have) out.push_back({px, py, nx, ny});
            px = nx; py = ny; have = true;
        }
        x += (adv + track) * u;
    }
    return out;
}

// Composite a line of text, centred on (cx, baseline y), onto an RGB8 image.
inline void draw(uint8_t *img, int W, int H, const std::string &s, float cx, float y, float h, float track,
                 const float rgb[3], float alpha, float weight) {
    if (alpha <= 0.002f) return;
    float x = cx - measure(s, h, track) * 0.5f;
    std::vector<Seg> segs = layout(s, x, y, h, track);
    if (segs.empty()) return;
    float glow = h * 0.22f;
    std::vector<float> core((size_t)W * H, 0.f), halo((size_t)W * H, 0.f);
    int bx0 = W, bx1 = 0, by0 = H, by1 = 0;
    float reach = weight + glow * 3.f;
    for (const Seg &g : segs) {
        int x0 = std::max(0, int(std::min(g.ax, g.bx) - reach)), x1 = std::min(W - 1, int(std::max(g.ax, g.bx) + reach));
        int y0 = std::max(0, int(std::min(g.ay, g.by) - reach)), y1 = std::min(H - 1, int(std::max(g.ay, g.by) + reach));
        bx0 = std::min(bx0, x0); bx1 = std::max(bx1, x1); by0 = std::min(by0, y0); by1 = std::max(by1, y1);
        float dx = g.bx - g.ax, dy = g.by - g.ay, l2 = dx * dx + dy * dy + 1e-6f;
        for (int py = y0; py <= y1; py++)
            for (int px = x0; px <= x1; px++) {
                float qx = px + 0.5f - g.ax, qy = py + 0.5f - g.ay;
                float t = std::clamp((qx * dx + qy * dy) / l2, 0.f, 1.f);
                float d = std::hypot(qx - t * dx, qy - t * dy);
                size_t i = (size_t)py * W + px;
                core[i] = std::max(core[i], std::clamp(weight * 0.5f - d + 0.5f, 0.f, 1.f));
                halo[i] = std::max(halo[i], std::exp(-d / glow));
            }
    }
    for (int py = by0; py <= by1; py++)
        for (int px = bx0; px <= bx1; px++) {
            size_t i = (size_t)py * W + px;
            float a = core[i] * alpha, hl = halo[i] * alpha * 0.20f, shade = 1.f - halo[i] * alpha * 0.25f;
            for (int c = 0; c < 3; c++) {
                float v = img[i * 3 + c] / 255.f;
                v *= shade;
                v = v + hl * rgb[c] * (1.f - v);
                v = v * (1.f - a) + rgb[c] * a;
                img[i * 3 + c] = (uint8_t)(std::clamp(v, 0.f, 1.f) * 255.f + 0.5f);
            }
        }
}

}  // namespace font
