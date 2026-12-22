// lastsignal — the renderer for "The Last Signal".
//
//   lastsignal stills <dir> <t,t,...>   [--scale S] [--spp N]
//   lastsignal video  <cutIndex> <out>  [--scale S] [--spp N]
//   lastsignal cuts                      (list cut index, start, end)
//   lastsignal events <out.txt>          (timeline for the soundtrack)
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <chrono>
#include <string>
#include <vector>

#include "director.h"
#include "font.h"
#include "particles.cuh"
#include "post.cuh"
#include "scene_orbit.cuh"
#include "scene_shaft.cuh"
#include "scene_summit.cuh"
#include "scene_vault.cuh"

#define CK(x) do { cudaError_t e_ = (x); if (e_ != cudaSuccess) { fprintf(stderr, "CUDA %s at %s:%d\n", cudaGetErrorString(e_), __FILE__, __LINE__); exit(1); } } while (0)

template <int SCENE>
__global__ void renderKernel(float4 *accum, float *depth, const Frame f, int s, int spp, int W, int H) {
    int x = blockIdx.x * blockDim.x + threadIdx.x, y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= W || y >= H) return;
    uint32_t h = hash3u(x, y, f.frameIndex);
    // low-discrepancy sequences, decorrelated per pixel
    auto seq = [&](int dim, double a) {
        double v = u01(hashu(h + dim)) + a * (double)s;
        return (float)(v - floor(v));
    };
    float jx = seq(1, 0.7548776662466927), jy = seq(2, 0.5698402909980532);
    float tm = seq(3, 0.6180339887498949);
    float l1 = seq(4, 0.3819660112501051), l2 = seq(5, 0.2451223337533073);
    float u1 = seq(6, 0.4142135623730950), u2 = seq(7, 0.7320508075688772);

    const Cam &a = f.cam[0], &b = f.cam[1];
    V3 pos = mix(a.pos, b.pos, tm);
    V3 fwd = normalize(mix(a.fwd, b.fwd, tm)), right = normalize(mix(a.right, b.right, tm)), up = normalize(mix(a.up, b.up, tm));
    float th = mixf(a.tanHalf, b.tanHalf, tm);
    float sx = ((x + jx) / W * 2.f - 1.f) * th;
    float sy = (0.5f * H - (y + jy)) / (0.5f * W) * th;
    V3 dir = fwd + right * sx + up * sy;
    V3 ro = pos, rd = normalize(dir);
    float ap = mixf(a.aperture, b.aperture, tm);
    if (ap > 0.f) {
        float r = sqrtf(l1) * ap, an = TAU * l2;
        V3 off = right * (r * cosf(an)) + up * (r * sinf(an));
        V3 focal = pos + dir * mixf(a.focus, b.focus, tm);
        ro = pos + off;
        rd = normalize(focal - ro);
    }

    Frame local = f;
    CoreXf core = makeCore(local.core[0], local.core[1], tm);
    CoreXf old = makeCore(local.old[0], local.old[1], tm);
    // the wavefronts move during the exposure too
    float d = 1e9f;
    V3 c(0.f);
    if constexpr (SCENE == SC_VAULT) c = shadeVault(ro, rd, local, core, u1, u2, d);
    else if constexpr (SCENE == SC_SHAFT) c = shadeShaft(ro, rd, local, core, u1, u2, d);
    else if constexpr (SCENE == SC_CITY) c = shadeCity(ro, rd, local, core, u1, u2, 2.f * th / W, d);
    else if constexpr (SCENE == SC_SUMMIT) c = shadeSummit(ro, rd, local, core, old, u1, u2, d);
    else c = shadeOrbit(ro, rd, local, d);

    if (!(c.x == c.x && c.y == c.y && c.z == c.z)) c = V3(0.f);
    c = V3(clampf(c.x, 0.f, 40.f), clampf(c.y, 0.f, 40.f), clampf(c.z, 0.f, 40.f));
    int i = y * W + x;
    if (s == 0) {
        accum[i] = make_float4(c.x, c.y, c.z, 0.f);
        depth[i] = d;
    } else {
        accum[i].x += c.x; accum[i].y += c.y; accum[i].z += c.z;
    }
}

__global__ void resolveKernel(float4 *accum, float inv, int n) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= n) return;
    accum[i].x *= inv; accum[i].y *= inv; accum[i].z *= inv;
}

struct Renderer {
    int W, H, OW, OH;
    float4 *accum = nullptr;
    float *depth = nullptr;
    float4 *lv[BLOOM_LEVELS];
    int lw[BLOOM_LEVELS], lh[BLOOM_LEVELS];
    float4 *stA = nullptr, *stB = nullptr;
    uint8_t *dev = nullptr;
    std::vector<uint8_t> host, canvas;

    explicit Renderer(float scale) {
        W = ((int)(1920 * scale) / 2) * 2;
        H = ((int)(800 * scale) / 2) * 2;
        OW = W;
        OH = ((int)(1080 * scale) / 2) * 2;
        CK(cudaMalloc(&accum, sizeof(float4) * W * H));
        CK(cudaMalloc(&depth, sizeof(float) * W * H));
        int w = W, h = H;
        for (int i = 0; i < BLOOM_LEVELS; i++) {
            w = (w + 1) / 2; h = (h + 1) / 2;
            lw[i] = w; lh[i] = h;
            CK(cudaMalloc(&lv[i], sizeof(float4) * w * h));
        }
        CK(cudaMalloc(&stA, sizeof(float4) * lw[1] * lh[1]));
        CK(cudaMalloc(&stB, sizeof(float4) * lw[1] * lh[1]));
        CK(cudaMalloc(&dev, (size_t)W * H * 3));
        host.resize((size_t)W * H * 3);
        canvas.resize((size_t)OW * OH * 3);
    }

    static dim3 grid2(int w, int h) { return dim3((w + 15) / 16, (h + 7) / 8); }

    void render(const film::Shot &shot, int spp) {
        const Frame &f = shot.frame;
        dim3 block(16, 8), grid = grid2(W, H);
        bool blackout = f.fadeBlack >= 0.999f;
        int n = blackout ? 1 : spp;
        for (int s = 0; s < n; s++) {
            switch (f.scene) {
                case SC_VAULT: renderKernel<SC_VAULT><<<grid, block>>>(accum, depth, f, s, n, W, H); break;
                case SC_SHAFT: renderKernel<SC_SHAFT><<<grid, block>>>(accum, depth, f, s, n, W, H); break;
                case SC_CITY: renderKernel<SC_CITY><<<grid, block>>>(accum, depth, f, s, n, W, H); break;
                case SC_SUMMIT: renderKernel<SC_SUMMIT><<<grid, block>>>(accum, depth, f, s, n, W, H); break;
                default: renderKernel<SC_ORBIT><<<grid, block>>>(accum, depth, f, s, n, W, H); break;
            }
            CK(cudaGetLastError());
            CK(cudaDeviceSynchronize());
        }
        resolveKernel<<<(W * H + 255) / 256, 256>>>(accum, 1.f / n, W * H);

        for (const Emitter &e : shot.emitters) {
            Emitter es = e;
            es.size = e.size;
            particleKernel<<<(e.count + 255) / 256, 256>>>(accum, depth, es, f, W, H);
        }
        // the answer from deep space
        if (f.scene == SC_ORBIT && f.reply > 0.001f) drawReply(f);
        CK(cudaGetLastError());

        // bloom pyramid
        downsampleKernel<<<grid2(lw[0], lh[0]), block>>>(accum, W, H, lv[0], lw[0], lh[0], 1);
        for (int i = 1; i < BLOOM_LEVELS; i++)
            downsampleKernel<<<grid2(lw[i], lh[i]), block>>>(lv[i - 1], lw[i - 1], lh[i - 1], lv[i], lw[i], lh[i], 0);
        // streaks come from the quarter-res level, before it is blurred wider
        streakKernel<<<grid2(lw[1], lh[1]), block>>>(lv[1], stA, lw[1], lh[1], 1, 1);
        streakKernel<<<grid2(lw[1], lh[1]), block>>>(stA, stB, lw[1], lh[1], 4, 0);
        streakKernel<<<grid2(lw[1], lh[1]), block>>>(stB, stA, lw[1], lh[1], 14, 0);
        for (int i = BLOOM_LEVELS - 1; i > 0; i--)
            upsampleKernel<<<grid2(lw[i - 1], lh[i - 1]), block>>>(lv[i], lw[i], lh[i], lv[i - 1], lw[i - 1], lh[i - 1], 0.55f);
        gradeKernel<<<grid2(W, H), block>>>(accum, lv[0], lw[0], lh[0], stA, lw[1], lh[1], dev, W, H, f);
        CK(cudaGetLastError());
        CK(cudaMemcpy(host.data(), dev, (size_t)W * H * 3, cudaMemcpyDeviceToHost));
    }

    void drawReply(const Frame &f);

    // letterbox + titles
    void compose(float t) {
        memset(canvas.data(), 0, canvas.size());
        int top = (OH - H) / 2;
        memcpy(canvas.data() + (size_t)top * OW * 3, host.data(), host.size());
        float s = OW / 1920.f;
        auto fade = [&](float a, float b, float in, float out) { return smooth(a, a + in, t) * smooth(b, b - out, t); };
        auto line = [&](const char *txt, float alpha, float y, float h, float track, float r, float g, float b, float cx = 960.f) {
            float rgb[3] = {r, g, b};
            font::draw(canvas.data(), OW, OH, txt, cx * s, y * s, h * s, track, rgb, alpha, std::max(1.2f, h * s * 0.085f));
        };
        line("4,112 YEARS OF SILENCE", fade(0.35f, 3.9f, 0.7f, 0.7f) * 0.9f, 1017, 22, 4.2f, 0.68f, 0.82f, 0.90f);
        line("SIGNAL DETECTED", fade(11.0f, 13.5f, 0.25f, 0.5f) * (0.78f + 0.22f * (fractf(t * 3.f) < 0.6f)), 1017, 23, 4.6f, 1.0f, 0.66f, 0.30f);
        line("SOMEONE NEVER STOPPED CALLING", fade(43.2f, 45.85f, 0.6f, 0.45f) * 0.95f, 1017, 22, 4.2f, 0.96f, 0.90f, 0.82f);

        float ta = fade(56.0f, 59.97f, 0.7f, 0.5f);
        if (ta > 0.f) {
            const float h = 58, track = 3.4f;
            float u = h / 6.f, gap = (3.6f + track * 2) * u;
            float swap = smooth(57.55f, 58.25f, t);
            float wT = font::measure("THE", h, track), wS = font::measure("SIGNAL", h, track);
            float wL = font::measure("LAST", h, track), wF = font::measure("FIRST", h, track);
            float wMid = mixf(wL, wF, swap);
            float total = wT + gap + wMid + gap + wS;
            float x = 960.f - total * 0.5f;
            line("THE", ta, 352, h, track, 0.95f, 0.95f, 0.96f, x + wT * 0.5f);
            float mx = x + wT + gap + wMid * 0.5f;
            line("LAST", ta * (1.f - smooth(57.5f, 57.85f, t)), 352, h, track, 0.95f, 0.95f, 0.96f, mx);
            line("FIRST", ta * smooth(57.8f, 58.25f, t), 352, h, track, 1.0f, 0.72f, 0.32f, mx);
            line("SIGNAL", ta, 352, h, track, 0.95f, 0.95f, 0.96f, x + wT + gap + wMid + gap + wS * 0.5f);
        }
    }
};

__global__ void replyKernel(float4 *hdr, int W, int H, float px, float py, float k) {
    int x = blockIdx.x * blockDim.x + threadIdx.x, y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x >= W || y >= H) return;
    float dx = (x + 0.5f - px) * 1920.f / W, dy = (y + 0.5f - py) * 1920.f / W;
    float r = sqrtf(dx * dx + dy * dy);
    float core = expf(-r * r / 30.f) * 18.f;
    float halo = expf(-r / 24.f) * 0.9f + expf(-r / 130.f) * 0.09f;
    float cross = (expf(-fabsf(dy) / 1.8f) * expf(-fabsf(dx) / 130.f) + expf(-fabsf(dx) / 1.8f) * expf(-fabsf(dy) / 70.f)) * 1.2f;
    // an expanding ring for each note
    float v = (core + halo + cross) * k;
    int i = y * W + x;
    hdr[i].x += v * 0.62f; hdr[i].y += v * 0.86f; hdr[i].z += v * 1.0f;
}

void Renderer::drawReply(const Frame &f) {
    const Cam &c = f.cam[0];
    V3 d = replyDirection();
    float z = dot(d, c.fwd);
    if (z < 0.1f) return;
    float px = (dot(d, c.right) / (z * c.tanHalf) + 1.f) * 0.5f * W;
    float py = 0.5f * H - dot(d, c.up) / (z * c.tanHalf) * 0.5f * W;
    replyKernel<<<grid2(W, H), dim3(16, 8)>>>(accum, W, H, px, py, f.reply);
}

static void writePPM(const std::string &path, const std::vector<uint8_t> &img, int w, int h) {
    FILE *fp = fopen(path.c_str(), "wb");
    if (!fp) { perror(path.c_str()); exit(1); }
    fprintf(fp, "P6\n%d %d\n255\n", w, h);
    fwrite(img.data(), 1, img.size(), fp);
    fclose(fp);
}

// plain "key values..." lines, read by the soundtrack synthesizer
static void writeEvents(const char *path) {
    FILE *fp = fopen(path, "w");
    if (!fp) { perror(path); exit(1); }
    fprintf(fp, "duration %.3f\nbroadcast %.3f\n", film::DURATION, film::T_BROADCAST);
    for (const auto &c : film::cuts()) fprintf(fp, "cut %.3f\n", c.start);
    float last = -10.f;
    for (const auto &s : film::signals()) {
        if (s.t - last < 0.01f) continue;
        last = s.t;
        fprintf(fp, "signal %.3f %.3f %d\n", s.t, s.amp, s.scene);
    }
    for (int i = 0; i < 5; i++) fprintf(fp, "reply %.3f\n", film::REPLY_T[i]);
    fclose(fp);
}

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: lastsignal stills|video|cuts|events ...\n"); return 1; }
    std::string cmd = argv[1];
    float scale = 1.0f;
    int spp = 24;
    std::vector<std::string> pos;
    for (int i = 2; i < argc; i++) {
        if (!strcmp(argv[i], "--scale") && i + 1 < argc) scale = atof(argv[++i]);
        else if (!strcmp(argv[i], "--spp") && i + 1 < argc) spp = atoi(argv[++i]);
        else pos.push_back(argv[i]);
    }
    if (cmd == "cuts") {
        for (const auto &c : film::cuts()) printf("%d %.3f %.3f\n", c.id, c.start, c.end);
        return 0;
    }
    if (cmd == "events") {
        if (pos.size() < 1) { fprintf(stderr, "events needs an output path\n"); return 1; }
        writeEvents(pos[0].c_str());
        return 0;
    }
    if (pos.size() < 2 || spp < 1 || scale <= 0.05f || scale > 2.f) { fprintf(stderr, "bad arguments\n"); return 1; }

    using clk = std::chrono::steady_clock;
    Renderer r(scale);
    film::Shot shot;
    if (cmd == "stills") {
        std::string dir = pos[0], list = pos[1];
        size_t at = 0;
        while (at < list.size()) {
            size_t end = list.find(',', at);
            if (end == std::string::npos) end = list.size();
            float t = atof(list.substr(at, end - at).c_str());
            at = end + 1;
            auto t0 = clk::now();
            film::build(t, (int)lroundf(t * film::FPS), shot);
            r.render(shot, spp);
            r.compose(t);
            char name[64];
            snprintf(name, sizeof name, "/t%06.2f.ppm", t);
            writePPM(dir + name, r.canvas, r.OW, r.OH);
            printf("t=%.2f  %.2f s\n", t, std::chrono::duration<double>(clk::now() - t0).count());
            fflush(stdout);
        }
        return 0;
    }
    if (cmd == "video") {
        int ci = atoi(pos[0].c_str());
        if (ci < 0 || ci >= (int)film::cuts().size()) { fprintf(stderr, "no such cut\n"); return 1; }
        const film::Cut &c = film::cuts()[ci];
        int f0 = (int)lroundf(c.start * film::FPS), f1 = (int)lroundf(c.end * film::FPS);
        char enc[1024];
        snprintf(enc, sizeof enc,
                 "ffmpeg -loglevel error -y -f rawvideo -pix_fmt rgb24 -s %dx%d -r %d -i - "
                 "-vf scale=out_color_matrix=bt709:out_range=tv,format=yuv420p "
                 "-c:v libx264 -preset slow -crf 17 -color_primaries bt709 -color_trc bt709 -colorspace bt709 '%s'",
                 r.OW, r.OH, (int)film::FPS, pos[1].c_str());
        FILE *pipe = popen(enc, "w");
        if (!pipe) { perror("ffmpeg"); return 1; }
        auto t0 = clk::now();
        for (int fr = f0; fr < f1; fr++) {
            float t = fr / film::FPS;
            film::build(t, fr, shot);
            r.render(shot, spp);
            r.compose(t);
            if (fwrite(r.canvas.data(), 1, r.canvas.size(), pipe) != r.canvas.size()) { fprintf(stderr, "encoder pipe broke\n"); return 1; }
            if ((fr - f0) % 24 == 23 || fr == f1 - 1) {
                double el = std::chrono::duration<double>(clk::now() - t0).count();
                printf("cut %d  frame %d/%d  %.2f s/frame\n", ci, fr - f0 + 1, f1 - f0, el / (fr - f0 + 1));
                fflush(stdout);
            }
        }
        int rc = pclose(pipe);
        if (rc != 0) { fprintf(stderr, "ffmpeg exit %d\n", rc); return 1; }
        return 0;
    }
    fprintf(stderr, "unknown command\n");
    return 1;
}
