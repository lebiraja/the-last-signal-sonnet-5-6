// synth.cpp — the soundtrack of "The Last Signal", synthesized from nothing.
// No samples, no libraries: oscillators, FM bells, state-variable filters, a feedback
// delay network reverb and a look-ahead limiter. Signal, broadcast and reply times come
// from the renderer's timeline (lastsignal events); the other cues are hard-coded here
// and matched to the picture by hand.
//
//   synth <events.txt> <out.wav>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <functional>
#include <sstream>
#include <string>
#include <vector>

static const int SR = 48000;
static const float PI = 3.14159265358979f, TAU = 6.28318530717959f;
static int N = 0;

struct Bus {
    std::vector<float> l, r;
    void init() { l.assign(N, 0.f); r.assign(N, 0.f); }
};
static Bus dry, hall, vast;

struct Rng {
    uint32_t s;
    explicit Rng(uint32_t seed) : s(seed * 2654435761u + 1u) {}
    float uni() { s ^= s << 13; s ^= s >> 17; s ^= s << 5; return (s >> 8) * (1.f / 16777216.f); }
    float bi() { return uni() * 2.f - 1.f; }
};

static float clamp01(float x) { return x < 0 ? 0 : x > 1 ? 1 : x; }
static float smooth(float a, float b, float x) { float t = clamp01((x - a) / (b - a)); return t * t * (3 - 2 * t); }

// piecewise-linear automation
struct Curve {
    std::vector<std::pair<float, float>> k;
    float operator()(float t) const {
        if (t <= k.front().first) return k.front().second;
        for (size_t i = 0; i + 1 < k.size(); i++)
            if (t <= k[i + 1].first) {
                float u = (t - k[i].first) / (k[i + 1].first - k[i].first);
                return k[i].second + (k[i + 1].second - k[i].second) * u;
            }
        return k.back().second;
    }
};

// zero-delay state-variable filter
struct SVF {
    float ic1 = 0, ic2 = 0, g = 0, k = 1, a1 = 0, a2 = 0, a3 = 0;
    void set(float fc, float q) {
        fc = std::min(std::max(fc, 15.f), SR * 0.45f);
        g = std::tan(PI * fc / SR);
        k = 1.f / q;
        a1 = 1.f / (1.f + g * (g + k));
        a2 = g * a1;
        a3 = g * a2;
    }
    void run(float v0, float &lp, float &bp, float &hp) {
        float v3 = v0 - ic2;
        float v1 = a1 * ic1 + a2 * v3;
        float v2 = ic2 + a2 * ic1 + a3 * v3;
        ic1 = 2 * v1 - ic1;
        ic2 = 2 * v2 - ic2;
        lp = v2; bp = v1; hp = v0 - k * v1 - v2;
    }
};

struct Send { float dry = 1.f, hall = 0.f, vast = 0.f; };

static inline void put(int i, float x, float pan, const Send &s) {
    if (i < 0 || i >= N) return;
    float a = (pan * 0.5f + 0.5f) * PI * 0.5f;
    float l = x * std::cos(a) * 1.4142f, r = x * std::sin(a) * 1.4142f;
    dry.l[i] += l * s.dry; dry.r[i] += r * s.dry;
    hall.l[i] += l * s.hall; hall.r[i] += r * s.hall;
    vast.l[i] += l * s.vast; vast.r[i] += r * s.vast;
}

// ------------------------------------------------------------------ instruments

// FM bell: the voice of the signal. `age` > 0 gives it the wear of a transmission
// that has been looping for millennia (wow, flutter, band limiting, dropouts).
static void bell(float t0, float f, float amp, float decay, float pan, Send s, float bright = 1.f, float age = 0.f,
                 float sag = 0.f) {
    Rng rng((uint32_t)(t0 * 1000 + f));
    SVF hp, lp;
    hp.set(350.f, 0.7f);
    lp.set(2600.f, 0.8f);
    float ph = 0, pm = 0, ph2 = 0;
    int n = (int)(decay * 3.5f * SR), i0 = (int)(t0 * SR);
    for (int i = 0; i < n; i++) {
        float t = (float)i / SR;
        float wow = 1.f + age * (0.006f * std::sin(TAU * 0.9f * (t + t0)) + 0.0025f * std::sin(TAU * 7.3f * (t + t0)));
        float fr = f * wow * (1.f - sag * smooth(0.f, decay * 1.5f, t));
        float env = std::exp(-t / decay) * smooth(0.f, 0.006f, t);
        float idx = bright * 2.4f * std::exp(-t / (decay * 0.28f)) + 0.15f;
        pm += TAU * fr * 3.0f / SR;
        ph += TAU * fr / SR;
        ph2 += TAU * fr * 2.001f / SR;
        float x = std::sin(ph + idx * std::sin(pm)) + 0.22f * std::sin(ph2) * std::exp(-t / (decay * 0.5f));
        x += 0.25f * std::sin(ph * 0.5f);
        if (age > 0.f) {
            float l1, b1, h1, l2, b2, h2;
            hp.run(x, l1, b1, h1);
            lp.run(h1, l2, b2, h2);
            float drop = 1.f - age * 0.55f * smooth(0.55f, 0.9f, std::sin(TAU * 3.1f * (t + t0)) * std::sin(TAU * 1.27f * t + 1.f));
            float crack = rng.uni() < age * 0.0009f ? rng.bi() * 2.2f : 0.f;
            x = l2 * 1.5f * drop + (crack + rng.bi() * 0.04f * age) * std::exp(-t / decay);
        }
        put(i0 + i, x * env * amp, pan, s);
    }
}

static const float CALL[5] = {587.33f, 880.00f, 698.46f, 783.99f, 659.25f};   // D A F G E  — asks
static const float ANSWER[5] = {587.33f, 880.00f, 739.99f, 783.99f, 587.33f}; // D A F# G D — answers

static void motif(float t0, const float *notes, int count, float gap, float amp, float decay, Send s, float bright,
                  float age, float octave = 1.f) {
    for (int i = 0; i < count; i++)
        bell(t0 + i * gap, notes[i] * octave, amp * (i == 0 ? 1.f : 0.82f), decay * (i == count - 1 ? 1.6f : 1.f),
             (i - count / 2.f) * 0.14f, s, bright, age);
}

static float polyblep(float t, float dt) {
    if (t < dt) { t /= dt; return t + t - t * t - 1.f; }
    if (t > 1.f - dt) { t = (t - 1.f) / dt; return t * t + t + t + 1.f; }
    return 0.f;
}

// detuned saw ensemble through a moving low-pass: strings / brass depending on settings
static void pad(float t0, float t1, const std::vector<float> &notes, float amp, float attack, float release,
                Curve cutoff, Send s, float res = 0.6f, float detune = 0.006f) {
    Rng rng((uint32_t)(t0 * 977) + 3u);
    const int V = 5;
    int i0 = (int)(t0 * SR), n = (int)((t1 - t0 + release) * SR);
    for (size_t k = 0; k < notes.size(); k++) {
        float ph[V], inc[V], pan[V];
        for (int v = 0; v < V; v++) {
            ph[v] = rng.uni();
            inc[v] = notes[k] * (1.f + detune * (v - 2) * (0.8f + 0.4f * rng.uni())) / SR;
            pan[v] = (v - 2) * 0.32f;
        }
        SVF fl, fr;
        for (int i = 0; i < n; i++) {
            float t = (float)i / SR, T = t0 + t;
            float env = smooth(0.f, attack, t) * (1.f - smooth(t1 - t0, t1 - t0 + release, t));
            if ((i & 31) == 0) {
                float fc = cutoff(T) * (1.f + 0.12f * std::sin(TAU * 0.13f * T + (float)k));
                fl.set(fc, res);
                fr.set(fc * 1.04f, res);
            }
            float l = 0, r = 0;
            for (int v = 0; v < V; v++) {
                ph[v] += inc[v];
                if (ph[v] >= 1.f) ph[v] -= 1.f;
                float x = 2.f * ph[v] - 1.f - polyblep(ph[v], inc[v]);
                l += x * (0.5f - pan[v] * 0.5f);
                r += x * (0.5f + pan[v] * 0.5f);
            }
            float ll, lb, lh, rl, rb, rh;
            fl.run(l, ll, lb, lh);
            fr.run(r, rl, rb, rh);
            float g = env * amp / (float)V;
            int j = i0 + i;
            if (j < 0 || j >= N) continue;
            dry.l[j] += ll * g * s.dry; dry.r[j] += rl * g * s.dry;
            hall.l[j] += ll * g * s.hall; hall.r[j] += rl * g * s.hall;
            vast.l[j] += ll * g * s.vast; vast.r[j] += rl * g * s.vast;
        }
    }
}

static void drone(float t0, float t1, float f, Curve amp, Send s) {
    float p1 = 0, p2 = 0, p3 = 0;
    for (int i = (int)(t0 * SR); i < (int)(t1 * SR) && i < N; i++) {
        float T = (float)i / SR;
        p1 += TAU * f / SR;
        p2 += TAU * f * 1.0045f / SR;
        p3 += TAU * f * 2.997f / SR;
        float x = std::sin(p1) * 1.25f + std::sin(p2) * 0.45f + std::sin(p3) * 0.10f * (0.5f + 0.5f * std::sin(TAU * 0.11f * T));
        x = std::tanh(x * 0.9f);
        put(i, x * amp(T), 0.f, s);
    }
}

// filtered noise: wind, rumble, whooshes, risers. mode 0 low, 1 band, 2 high
static void noise(float t0, float t1, int mode, Curve fc, Curve amp, float q, Send s, uint32_t seed,
                  float panRate = 0.f, float panDepth = 0.f) {
    Rng a(seed), b(seed + 911);
    SVF fl, fr;
    for (int i = (int)(t0 * SR); i < (int)(t1 * SR) && i < N; i++) {
        float T = (float)i / SR;
        if ((i & 31) == 0) { float f = fc(T); fl.set(f, q); fr.set(f * 1.07f, q); }
        float ll, lb, lh, rl, rb, rh;
        fl.run(a.bi(), ll, lb, lh);
        fr.run(b.bi(), rl, rb, rh);
        float l = mode == 0 ? ll : mode == 1 ? lb : lh;
        float r = mode == 0 ? rl : mode == 1 ? rb : rh;
        float g = amp(T);
        float pan = panDepth * std::sin(TAU * panRate * T);
        l *= g * (1.f - std::max(pan, 0.f));
        r *= g * (1.f + std::min(pan, 0.f));
        if (i < 0) continue;
        dry.l[i] += l * s.dry; dry.r[i] += r * s.dry;
        hall.l[i] += l * s.hall; hall.r[i] += r * s.hall;
        vast.l[i] += l * s.vast; vast.r[i] += r * s.vast;
    }
}

// pitch-dropping sub impact
static void boom(float t0, float f0, float f1, float amp, float decay, Send s, float grit = 0.3f) {
    Rng rng((uint32_t)(t0 * 3000) + 5u);
    SVF lp;
    lp.set(900.f, 0.7f);
    float ph = 0;
    int i0 = (int)(t0 * SR), n = (int)(decay * 5 * SR);
    for (int i = 0; i < n; i++) {
        float t = (float)i / SR;
        float f = f1 + (f0 - f1) * std::exp(-t / 0.11f);
        ph += TAU * f / SR;
        float l, b, h;
        lp.run(rng.bi(), l, b, h);
        float x = std::sin(ph) * std::exp(-t / decay) + l * grit * std::exp(-t / (decay * 0.22f));
        put(i0 + i, std::tanh(x * 1.4f) * amp * smooth(0.f, 0.004f, t), 0.f, s);
    }
}

// struck metal: inharmonic partials plus a contact transient
static void clank(float t0, float base, float amp, float decay, float pan, Send s) {
    Rng rng((uint32_t)(t0 * 5000) + 17u);
    const float ratio[7] = {1.f, 1.41f, 2.09f, 2.76f, 3.94f, 5.13f, 6.71f};
    float ph[7] = {0};
    SVF bp;
    bp.set(base * 9.f, 1.2f);
    int i0 = (int)(t0 * SR), n = (int)(decay * 5 * SR);
    for (int i = 0; i < n; i++) {
        float t = (float)i / SR, x = 0;
        for (int k = 0; k < 7; k++) {
            ph[k] += TAU * base * ratio[k] / SR;
            x += std::sin(ph[k]) * std::exp(-t / (decay / (1.f + 0.45f * k))) / (1.f + 0.35f * k);
        }
        float l, b, h;
        bp.run(rng.bi(), l, b, h);
        x = x * 0.34f + b * 1.6f * std::exp(-t / 0.018f);
        put(i0 + i, x * amp * smooth(0.f, 0.001f, t), pan, s);
    }
}

static void tick(float t0, float f, float amp, float pan, Send s) {
    float ph = 0;
    Rng rng((uint32_t)(t0 * 9000) + 1u);
    for (int i = 0; i < (int)(0.03f * SR); i++) {
        float t = (float)i / SR;
        ph += TAU * f / SR;
        float x = std::sin(ph) * std::exp(-t / 0.004f) + rng.bi() * std::exp(-t / 0.0012f) * 0.6f;
        put((int)(t0 * SR) + i, x * amp, pan, s);
    }
}

// small electric motor gliding between pitches
static void servo(float t0, float dur, float f0, float f1, float amp, float pan, Send s) {
    float ph = 0, pm = 0;
    SVF lp;
    lp.set(3200.f, 0.9f);
    for (int i = 0; i < (int)(dur * SR); i++) {
        float t = (float)i / SR, u = t / dur;
        float f = f0 + (f1 - f0) * smooth(0, 1, u);
        ph += TAU * f / SR;
        pm += TAU * f * 0.253f / SR;
        float x = std::sin(ph + 1.8f * std::sin(pm));
        float l, b, h;
        lp.run(x, l, b, h);
        float env = smooth(0, 0.15f, u) * (1 - smooth(0.7f, 1.f, u));
        put((int)(t0 * SR) + i, l * env * amp, pan, s);
    }
}

// electrical arcing
static void zap(float t0, float dur, float amp, float pan, Send s) {
    Rng rng((uint32_t)(t0 * 7000) + 23u);
    SVF bp;
    float hold = 0;
    for (int i = 0; i < (int)(dur * SR); i++) {
        float t = (float)i / SR;
        if ((i & 63) == 0) { bp.set(900.f + 5200.f * rng.uni() * rng.uni(), 3.5f); hold = rng.uni() < 0.55f ? 1.f : 0.15f; }
        float l, b, h;
        bp.run(rng.bi(), l, b, h);
        put((int)(t0 * SR) + i, b * hold * amp * std::exp(-t / (dur * 0.5f)), pan, s);
    }
}

// ------------------------------------------------------------------ reverb (8-line FDN)
struct FDN {
    static const int L = 8;
    std::vector<float> buf[L];
    int len[L], pos[L];
    float lpState[L], gain[L], damp;
    std::vector<float> ap[2][2];
    int apPos[2][2];
    FDN(float t60, float size, float dampHz) {
        const int primes[L] = {1423, 1777, 2137, 2543, 2999, 3469, 3947, 4421};
        for (int i = 0; i < L; i++) {
            len[i] = (int)(primes[i] * size);
            buf[i].assign(len[i], 0.f);
            pos[i] = 0;
            lpState[i] = 0;
            gain[i] = std::pow(10.f, -3.f * len[i] / (t60 * SR));
        }
        damp = 1.f - std::exp(-TAU * dampHz / SR);
        const int al[2][2] = {{221, 613}, {241, 577}};
        for (int c = 0; c < 2; c++)
            for (int k = 0; k < 2; k++) { ap[c][k].assign(al[c][k], 0.f); apPos[c][k] = 0; }
    }
    float allpass(int c, int k, float x) {
        float &d = ap[c][k][apPos[c][k]];
        float y = d - 0.6f * x;
        d = x + 0.6f * y;
        apPos[c][k] = (apPos[c][k] + 1) % (int)ap[c][k].size();
        return y;
    }
    void process(const Bus &in, Bus &out, float wet) {
        for (int n = 0; n < N; n++) {
            float il = allpass(0, 1, allpass(0, 0, in.l[n])), ir = allpass(1, 1, allpass(1, 0, in.r[n]));
            float s[L], sum = 0;
            for (int i = 0; i < L; i++) {
                float v = buf[i][pos[i]];
                lpState[i] += damp * (v - lpState[i]);
                s[i] = lpState[i] * gain[i];
                sum += s[i];
            }
            float ol = s[0] - s[2] + s[4] - s[6], orr = s[1] - s[3] + s[5] - s[7];
            for (int i = 0; i < L; i++) {
                float fb = s[i] - sum * (2.f / L);  // Householder mix
                buf[i][pos[i]] = fb + ((i & 1) ? ir : il) * 0.5f;
                pos[i] = (pos[i] + 1) % len[i];
            }
            out.l[n] += ol * wet;
            out.r[n] += orr * wet;
        }
    }
};

// ------------------------------------------------------------------ the score
struct Ev { float t, amp; int scene; };

int main(int argc, char **argv) {
    if (argc < 3) { fprintf(stderr, "usage: synth <events.txt> <out.wav>\n"); return 1; }
    std::ifstream in(argv[1]);
    if (!in) { perror(argv[1]); return 1; }
    float duration = 60.f, T_B = 50.05f;
    std::vector<Ev> sig;
    std::vector<float> reply, cuts;
    std::string line;
    while (std::getline(in, line)) {
        std::istringstream ss(line);
        std::string k;
        ss >> k;
        if (k == "duration") ss >> duration;
        else if (k == "broadcast") ss >> T_B;
        else if (k == "cut") { float t; ss >> t; cuts.push_back(t); }
        else if (k == "signal") { Ev e; ss >> e.t >> e.amp >> e.scene; sig.push_back(e); }
        else if (k == "reply") { float t; ss >> t; reply.push_back(t); }
    }
    if (reply.size() < 5) { fprintf(stderr, "events file is incomplete\n"); return 1; }
    N = (int)(duration * SR);
    dry.init(); hall.init(); vast.init();

    Send near_{1.f, 0.25f, 0.f}, room{0.8f, 0.6f, 0.f}, far_{0.45f, 0.1f, 0.85f}, space{0.3f, 0.f, 1.1f}, bed{1.f, 0.15f, 0.f};

    // ---- the vault (0 - 14 s): silence, then a machine remembering how to run
    drone(0.f, 14.f, 36.71f, Curve{{{0, 0}, {1.4f, 0.05f}, {3.4f, 0.11f}, {13.f, 0.13f}, {14.f, 0.03f}}}, bed);
    drone(2.5f, 14.f, 73.42f, Curve{{{2.5f, 0}, {5.f, 0.035f}, {10.f, 0.045f}, {13.5f, 0.06f}, {14.f, 0}}}, room);
    noise(0.f, 14.f, 0, Curve{{{0, 140.f}, {14.f, 240.f}}}, Curve{{{0, 0}, {1.2f, 0.10f}, {13.f, 0.14f}, {14.f, 0}}}, 0.7f, bed, 101);
    for (float t : {0.55f, 1.15f, 5.7f, 8.3f, 9.35f}) bell(t, 2093.f + 300.f * std::sin(t * 7), 0.028f, 0.10f, std::sin(t * 3), far_, 0.3f);
    // the ignition, on the same frames as the flickering light
    zap(1.55f, 0.22f, 0.22f, -0.2f, room);
    zap(2.22f, 0.34f, 0.30f, 0.2f, room);
    boom(2.34f, 90.f, 42.f, 0.26f, 0.35f, room);
    {
        float ph = 0;
        for (int i = (int)(2.45f * SR); i < (int)(4.6f * SR); i++) {
            float t = (float)i / SR;
            float f = 55.f * std::pow(8.f, smooth(2.45f, 3.5f, t));
            ph += TAU * f / SR;
            float env = smooth(2.45f, 3.35f, t) * std::exp(-std::max(t - 3.4f, 0.f) / 0.35f);
            put(i, (std::sin(ph) + 0.35f * std::sin(ph * 2.01f) + 0.2f * std::sin(ph * 3.02f)) * env * 0.11f, 0, room);
        }
    }
    boom(3.40f, 120.f, 36.7f, 0.55f, 0.9f, room);
    bell(3.40f, 293.66f, 0.10f, 1.3f, 0.f, room, 0.6f);
    // gimbals waking: ticks whose rate follows the spin of the rings
    {
        Curve spin{{{0, 0}, {2.9f, 0}, {4.6f, 1.0f}, {9.8f, 0.55f}, {11.6f, 0.4f}, {12.6f, 1.9f}, {14.f, 4.2f}}};
        float phase = 0, pan = 0;
        int n = 0;
        for (float t = 2.9f; t < 14.f; t += 0.002f) {
            phase += spin(t) * 0.002f * 9.f;
            if (phase >= 1.f) {
                phase -= 1.f;
                pan = (n % 3 - 1) * 0.35f;
                tick(t, 2400.f + 700.f * (n % 3), 0.055f * (1.f - smooth(6.f, 8.f, t) * 0.6f), pan, room);
                n++;
            }
        }
    }
    servo(2.95f, 1.6f, 140.f, 420.f, 0.055f, -0.3f, room);
    servo(3.38f, 0.22f, 500.f, 900.f, 0.07f, 0.1f, room);
    servo(3.70f, 0.40f, 420.f, 1000.f, 0.07f, 0.1f, room);
    servo(4.40f, 0.55f, 600.f, 420.f, 0.05f, -0.5f, room);
    servo(5.05f, 0.65f, 380.f, 640.f, 0.05f, 0.5f, room);
    servo(5.95f, 0.50f, 640.f, 460.f, 0.045f, 0.1f, room);
    pad(5.5f, 10.f, {146.83f, 220.f}, 0.055f, 2.5f, 1.5f, Curve{{{5.5f, 250.f}, {10.f, 700.f}}}, room);
    pad(9.8f, 14.f, {146.83f, 220.f, 293.66f, 349.23f}, 0.075f, 1.5f, 0.8f, Curve{{{9.8f, 400.f}, {14.f, 2600.f}}}, room);
    servo(10.95f, 0.8f, 260.f, 720.f, 0.07f, 0.f, room);
    servo(12.0f, 0.55f, 300.f, 500.f, 0.08f, 0.f, room);
    clank(12.55f, 190.f, 0.13f, 0.5f, 0.f, room);
    noise(12.4f, 14.3f, 1, Curve{{{12.4f, 150.f}, {14.3f, 2400.f}}}, Curve{{{12.4f, 0}, {13.9f, 0.55f}, {14.3f, 0.2f}}}, 1.1f, near_, 111);

    // ---- the ascent (14 - 19.5 s)
    boom(14.0f, 110.f, 40.f, 0.45f, 0.7f, near_);
    noise(14.0f, 19.7f, 1, Curve{{{14.f, 500.f}, {17.f, 900.f}, {19.5f, 2100.f}}}, Curve{{{14.f, 0.45f}, {15.f, 0.55f}, {19.f, 0.5f}, {19.7f, 0}}}, 0.8f, near_, 121, 0.7f, 0.35f);
    noise(14.0f, 19.7f, 0, Curve{{{14.f, 180.f}, {19.f, 320.f}}}, Curve{{{14.f, 0.30f}, {19.3f, 0.36f}, {19.7f, 0}}}, 0.8f, near_, 122);
    {   // each rib of the shaft thumps past exactly when the core reaches it
        Curve y{{{14, 70.f}, {15.f, 100.f}, {16.f, 140.f}, {18.f, 236.f}, {19.5f, 310.f}}};
        float prev = std::floor(y(14.f) / 12.8f);
        int n = 0;
        for (float t = 14.f; t < 19.5f; t += 0.002f) {
            float c = std::floor(y(t) / 12.8f);
            if (c != prev) {
                prev = c;
                float pan = (n++ % 2) ? 0.6f : -0.6f;
                noise(t - 0.05f, t + 0.14f, 1, Curve{{{t - 0.05f, 1400.f}, {t + 0.14f, 350.f}}}, Curve{{{t - 0.05f, 0}, {t, 0.55f}, {t + 0.14f, 0}}}, 2.f, near_, 130 + n, 0.f, 0.f);
                tick(t, 180.f, 0.09f, pan, room);
            }
        }
    }
    pad(14.f, 19.5f, {146.83f, 220.f, 349.23f, 440.f}, 0.075f, 1.0f, 0.6f, Curve{{{14.f, 500.f}, {19.5f, 3800.f}}}, room);
    drone(14.f, 23.f, 73.42f, Curve{{{14, 0}, {15, 0.08f}, {22.f, 0.10f}, {23.f, 0}}}, bed);

    // ---- the door (19.5 - 23 s)
    pad(19.5f, 22.4f, {116.54f, 174.61f, 293.66f}, 0.07f, 0.4f, 0.6f, Curve{{{19.5f, 600.f}, {22.4f, 2600.f}}}, room);
    clank(19.95f, 92.f, 0.45f, 0.9f, 0.f, room);
    boom(19.95f, 80.f, 33.f, 0.45f, 0.6f, room);
    clank(20.45f, 131.f, 0.30f, 0.6f, -0.4f, room);
    noise(20.45f, 22.1f, 1, Curve{{{20.45f, 260.f}, {22.0f, 520.f}}}, Curve{{{20.45f, 0}, {20.6f, 0.55f}, {21.9f, 0.45f}, {22.1f, 0}}}, 3.f, room, 141, 5.f, 0.2f);
    servo(20.45f, 1.55f, 62.f, 96.f, 0.12f, 0.f, room);
    for (float t = 20.55f; t < 21.95f; t += 0.17f) clank(t, 340.f + 60.f * std::sin(t * 40), 0.05f, 0.12f, std::sin(t * 11), room);
    clank(22.02f, 76.f, 0.40f, 1.2f, 0.f, far_);
    // light floods in: a reverse swell
    noise(21.2f, 23.6f, 2, Curve{{{21.2f, 5000.f}, {23.f, 900.f}, {23.6f, 500.f}}}, Curve{{{21.2f, 0}, {22.4f, 0.14f}, {23.0f, 0.42f}, {23.6f, 0}}}, 0.7f, room, 151);
    pad(21.4f, 23.0f, {587.33f, 880.f, 1174.66f}, 0.06f, 1.6f, 0.5f, Curve{{{21.4f, 900.f}, {23.f, 6000.f}}}, far_);

    // ---- the surface (23 - 32 s): the reveal
    boom(23.02f, 70.f, 36.7f, 0.50f, 1.6f, far_, 0.15f);
    noise(23.0f, 39.0f, 1, Curve{{{23, 420.f}, {26, 760.f}, {29, 1100.f}, {32, 700.f}, {35, 900.f}, {39, 600.f}}}, Curve{{{23, 0.05f}, {24, 0.22f}, {31, 0.20f}, {33, 0.30f}, {38.7f, 0.28f}, {39, 0.05f}}}, 0.9f, bed, 161, 0.11f, 0.4f);
    pad(23.0f, 25.6f, {73.42f, 146.83f, 220.f, 349.23f}, 0.11f, 1.2f, 1.4f, Curve{{{23, 700.f}, {25.6f, 1600.f}}}, far_);
    pad(25.5f, 28.0f, {58.27f, 116.54f, 233.08f, 293.66f, 349.23f}, 0.11f, 0.8f, 1.4f, Curve{{{25.5f, 900.f}, {28.f, 2200.f}}}, far_);
    pad(27.9f, 30.2f, {87.31f, 174.61f, 261.63f, 349.23f, 440.f}, 0.12f, 0.8f, 1.4f, Curve{{{27.9f, 1100.f}, {30.f, 2800.f}}}, far_);
    pad(30.1f, 32.0f, {65.41f, 130.81f, 261.63f, 329.63f, 392.f}, 0.11f, 0.7f, 0.8f, Curve{{{30.1f, 1400.f}, {32.f, 2200.f}}}, far_);
    boom(27.9f, 80.f, 43.65f, 0.42f, 1.4f, far_, 0.1f);

    // ---- the canyon (32 - 39 s): momentum
    {
        const float root[4] = {73.42f, 58.27f, 87.31f, 110.f};
        const float step = 0.15f;  // 100 bpm sixteenths
        int k = 0;
        for (float t = 32.0f; t < 38.7f; t += step, k++) {
            int bar = std::min(3, (int)((t - 32.f) / 1.8f));
            float f = root[bar] * ((k % 8 == 6) ? 2.f : (k % 8 == 3 ? 1.498f : 1.f));
            float a = (k % 4 == 0 ? 0.17f : 0.10f) * (0.6f + 0.4f * smooth(32, 37, t));
            pad(t, t + 0.07f, {f}, a, 0.005f, 0.07f, Curve{{{t, 500.f + 1800.f * smooth(32, 38.5f, t)}, {t + 0.14f, 180.f}}}, near_, 1.4f, 0.004f);
            if (k % 8 == 0) boom(t, 100.f, 45.f, 0.30f, 0.20f, near_, 0.1f);
        }
        const float pass[4] = {33.45f, 35.30f, 37.25f, 38.55f};  // the bridges going by
        for (int i = 0; i < 4; i++) {
            float t = pass[i];
            noise(t - 0.45f, t + 0.5f, 1, Curve{{{t - 0.45f, 500.f}, {t, 2600.f}, {t + 0.5f, 250.f}}}, Curve{{{t - 0.45f, 0}, {t, 0.65f}, {t + 0.5f, 0}}}, 1.3f, room, 170 + i);
        }
    }
    pad(32.f, 35.6f, {293.66f, 440.f, 587.33f}, 0.055f, 1.0f, 1.0f, Curve{{{32, 1200.f}, {35.6f, 2600.f}}}, far_);
    pad(35.4f, 39.f, {349.23f, 523.25f, 698.46f}, 0.065f, 1.0f, 0.4f, Curve{{{35.4f, 1500.f}, {39, 4200.f}}}, far_);
    boom(39.0f, 75.f, 34.f, 0.42f, 1.5f, far_, 0.2f);

    // ---- the summit (39 - 49 s): quiet, two machines
    noise(39.0f, 49.0f, 1, Curve{{{39, 900.f}, {43, 600.f}, {49, 750.f}}}, Curve{{{39, 0.03f}, {40, 0.09f}, {46.5f, 0.07f}, {48.4f, 0.02f}, {49, 0.02f}}}, 1.6f, bed, 181, 0.17f, 0.5f);
    pad(39.2f, 43.0f, {146.83f, 220.f, 349.23f}, 0.075f, 1.6f, 1.2f, Curve{{{39, 600.f}, {43, 1100.f}}}, far_);
    pad(42.8f, 45.2f, {98.f, 196.f, 293.66f, 466.16f}, 0.085f, 1.0f, 1.2f, Curve{{{42.8f, 900.f}, {45.2f, 2200.f}}}, far_);
    pad(45.0f, 46.8f, {116.54f, 233.08f, 349.23f, 587.33f}, 0.085f, 0.9f, 1.2f, Curve{{{45, 1800.f}, {46.8f, 1400.f}}}, far_);
    pad(46.6f, 48.1f, {110.f, 220.f, 329.63f, 440.f}, 0.055f, 0.6f, 0.6f, Curve{{{46.6f, 1000.f}, {48.1f, 250.f}}}, far_);
    // the old one's heartbeat
    for (float t = 39.3f; t < 47.3f; t += 1.15f + 0.05f * (t - 39.f)) {
        float a = 0.24f * (1.f - 0.6f * smooth(43.f, 47.3f, t));
        boom(t, 62.f, 40.f, a, 0.13f, room, 0.0f);
        boom(t + 0.24f, 55.f, 38.f, a * 0.6f, 0.11f, room, 0.0f);
    }
    // the transfer: a rising shower of small notes, travelling right to left
    {
        const float pent[8] = {587.33f, 698.46f, 783.99f, 880.f, 1046.5f, 1174.66f, 1396.91f, 1567.98f};
        Rng rng(77);
        for (float t = 43.15f; t < 47.0f; t += 0.055f + 0.05f * rng.uni()) {
            float u = (t - 43.15f) / 3.85f;
            int i = std::min(7, (int)(u * 5.f + rng.uni() * 3.f));
            float env = std::sin(PI * u);
            bell(t, pent[i], 0.030f * env + 0.006f, 0.16f, 0.6f - 1.2f * u + 0.3f * rng.bi(), far_, 0.35f);
        }
        noise(43.1f, 47.3f, 2, Curve{{{43.1f, 3000.f}, {45.f, 6500.f}, {47.3f, 4000.f}}}, Curve{{{43.1f, 0}, {44.5f, 0.05f}, {46.5f, 0.04f}, {47.3f, 0}}}, 0.8f, room, 191, 2.3f, 0.6f);
    }
    servo(43.0f, 0.9f, 150.f, 260.f, 0.04f, 0.4f, room);
    zap(40.9f, 0.18f, 0.09f, 0.35f, room);
    zap(42.1f, 0.14f, 0.08f, 0.35f, room);
    bell(47.75f, 659.25f, 0.17f, 1.1f, 0.25f, space, 0.5f, 0.9f, 0.055f);  // its last note, sinking
    servo(47.6f, 0.8f, 180.f, 48.f, 0.07f, 0.3f, room);

    // ---- the charge (48.6 - 50.05 s)
    {
        float ph = 0, ph2 = 0;
        for (int i = (int)(48.6f * SR); i < (int)((T_B - 0.07f) * SR); i++) {
            float t = (float)i / SR, u = (t - 48.6f) / (T_B - 48.6f);
            float f = 73.42f * std::pow(8.f, u * u);
            ph += TAU * f / SR;
            ph2 += TAU * f * 1.507f / SR;
            float x = std::sin(ph + 2.f * u * std::sin(ph2)) + 0.4f * std::sin(ph2);
            put(i, x * (0.03f + 0.15f * u * u) * (1.f - smooth(0.96f, 1.f, u)), 0.f, room);
        }
        noise(48.6f, T_B - 0.07f, 1, Curve{{{48.6f, 200.f}, {T_B, 6000.f}}}, Curve{{{48.6f, 0}, {T_B - 0.12f, 0.6f}, {T_B - 0.07f, 0}}}, 1.2f, room, 201);
        float t = 48.65f, gap = 0.16f;
        int k = 0;
        while (t < T_B - 0.12f) { tick(t, 1800.f + 90.f * k, 0.09f, (k % 2) ? 0.4f : -0.4f, room); t += gap; gap *= 0.90f; gap = std::max(gap, 0.028f); k++; }
    }

    // ---- the broadcast (50.05 - 54.75 s)
    boom(T_B, 160.f, 36.71f, 0.95f, 2.2f, Send{1.f, 0.3f, 0.5f}, 0.5f);
    clank(T_B, 146.83f, 0.18f, 1.6f, 0.f, far_);
    noise(T_B, T_B + 3.0f, 2, Curve{{{T_B, 1200.f}, {T_B + 3.f, 7000.f}}}, Curve{{{T_B, 0.45f}, {T_B + 0.5f, 0.16f}, {T_B + 3.f, 0}}}, 0.7f, far_, 211);
    pad(T_B, 52.3f, {73.42f, 146.83f, 220.f, 369.99f, 587.33f}, 0.17f, 0.05f, 1.0f, Curve{{{T_B, 5200.f}, {52.3f, 2400.f}}}, Send{1.f, 0.2f, 0.45f});
    pad(52.2f, 53.5f, {98.f, 196.f, 293.66f, 493.88f, 783.99f}, 0.15f, 0.25f, 0.8f, Curve{{{52.2f, 2600.f}, {53.5f, 3800.f}}}, far_);
    pad(53.4f, 54.8f, {110.f, 220.f, 329.63f, 554.37f, 880.f}, 0.14f, 0.25f, 1.6f, Curve{{{53.4f, 3200.f}, {54.8f, 2200.f}}}, far_);
    {   // districts lighting up, outward and upward
        const float maj[7] = {587.33f, 739.99f, 880.f, 1174.66f, 1479.98f, 1760.f, 2349.32f};
        Rng rng(99);
        for (float t = 50.5f; t < 54.4f; t += 0.075f) {
            float u = (t - 50.5f) / 3.9f;
            int i = std::min(6, (int)(rng.uni() * (2.f + u * 5.f)));
            bell(t, maj[i], 0.026f * (1.f - 0.4f * u), 0.22f, rng.bi() * (0.2f + 0.7f * u), far_, 0.3f);
        }
    }

    // ---- orbit (54.75 - 60 s)
    drone(54.6f, duration, 36.71f, Curve{{{54.6f, 0}, {55.6f, 0.085f}, {58.f, 0.10f}, {59.2f, 0.09f}, {60.f, 0}}}, bed);
    pad(54.7f, 57.6f, {146.83f, 220.f, 293.66f}, 0.05f, 1.2f, 1.5f, Curve{{{54.7f, 900.f}, {57.6f, 700.f}}}, space);
    noise(54.6f, 60.f, 1, Curve{{{54.6f, 5200.f}, {60.f, 4200.f}}}, Curve{{{54.6f, 0}, {55.5f, 0.012f}, {59.f, 0.010f}, {60.f, 0}}}, 2.f, space, 221, 0.2f, 0.6f);
    // and something, very far away, answers
    for (int i = 0; i < 5; i++)
        bell(reply[i], ANSWER[i] * 2.f, i == 4 ? 0.17f : 0.13f, i == 4 ? 1.1f : 0.42f, 0.55f - i * 0.04f, space, 0.12f);
    bell(reply[4], ANSWER[4], 0.10f, 1.6f, 0.f, far_, 0.4f);
    pad(57.3f, 59.45f, {73.42f, 146.83f, 220.f, 369.99f, 440.f, 659.25f}, 0.085f, 0.9f, 1.0f, Curve{{{57.3f, 700.f}, {59.45f, 2600.f}}}, far_);
    boom(57.6f, 70.f, 36.71f, 0.32f, 1.5f, far_, 0.05f);
    noise(57.5f, 58.7f, 2, Curve{{{57.5f, 4000.f}, {58.7f, 8000.f}}}, Curve{{{57.5f, 0}, {57.95f, 0.05f}, {58.7f, 0}}}, 0.8f, space, 231);

    // ---- the signal itself, following the picture's cue list
    for (const Ev &e : sig) {
        if (std::fabs(e.t - T_B) < 0.01f) {
            motif(T_B + 0.02f, ANSWER, 5, 0.34f, 0.20f, 0.9f, Send{0.9f, 0.2f, 0.6f}, 1.0f, 0.f);
            motif(T_B + 0.02f, ANSWER, 5, 0.34f, 0.08f, 0.9f, far_, 0.6f, 0.f, 0.5f);
            continue;
        }
        if (e.scene == 0) motif(e.t, CALL, 5, 0.34f, 0.12f * e.amp, 0.55f, far_, 0.9f, 0.85f);
        else if (e.scene == 1) motif(e.t, CALL + (e.t > 17.f ? 2 : 0), 2, 0.3f, 0.13f, 0.5f, room, 0.9f, 0.6f);
        else if (e.scene == 2 && e.t < 45.f) motif(e.t, CALL, 5, 0.40f, 0.13f * e.amp, 0.7f, far_, 0.8f, 0.45f);
        else if (e.scene == 3) {
            // the source, close up and failing: fewer notes each time
            int count = e.t < 41.f ? 4 : e.t < 43.f ? 3 : 2;
            float at = e.t > 44.f ? 2.f : 0.f;
            motif(e.t, CALL + (int)at, count, 0.55f, 0.20f * (0.45f + e.amp), 0.55f, room, 0.7f, 0.75f, 0.5f);
        } else motif(e.t, ANSWER, 5, 0.30f, 0.09f, 0.7f, far_, 0.7f, 0.f, 2.f);
        if (e.scene <= 2) noise(e.t, e.t + 1.6f, 1, Curve{{{e.t, 900.f}, {e.t + 1.6f, 120.f}}}, Curve{{{e.t, 0}, {e.t + 0.15f, 0.16f * e.amp}, {e.t + 1.6f, 0}}}, 1.4f, room, (uint32_t)(e.t * 10));
    }

    // ------------------------------------------------------------- master
    Bus out;
    out.init();
    for (int i = 0; i < N; i++) { out.l[i] = dry.l[i]; out.r[i] = dry.r[i]; }
    FDN h(2.1f, 0.9f, 5200.f), v(5.5f, 1.9f, 3600.f);
    h.process(hall, out, 0.20f);
    v.process(vast, out, 0.19f);

    // high-pass at 25 Hz, then a gentle glue saturation
    {
        SVF a, b;
        a.set(25.f, 0.707f);
        b.set(25.f, 0.707f);
        for (int i = 0; i < N; i++) {
            float l, bp, hp;
            a.run(out.l[i], l, bp, hp); out.l[i] = hp;
            b.run(out.r[i], l, bp, hp); out.r[i] = hp;
        }
    }
    // picture-locked fades and the breath before the broadcast
    for (int i = 0; i < N; i++) {
        float t = (float)i / SR;
        float g = smooth(0.f, 0.3f, t) * (1.f - smooth(59.35f, 59.99f, t));
        g *= 1.f - 0.92f * smooth(T_B - 0.09f, T_B - 0.05f, t) * (1.f - smooth(T_B - 0.004f, T_B, t));
        out.l[i] *= g;
        out.r[i] *= g;
    }
    // make-up gain into a look-ahead peak limiter
    const float makeup = 1.52f, ceiling = 0.74f;
    const int look = (int)(0.005f * SR);
    std::vector<float> need(N, 1.f);
    for (int i = 0; i < N; i++) {
        float p = std::max(std::fabs(out.l[i]), std::fabs(out.r[i])) * makeup;
        need[i] = p > ceiling ? ceiling / p : 1.f;
    }
    {
        std::vector<float> g(N, 1.f);
        float cur = 1.f;
        const float rel = std::exp(-1.f / (0.12f * SR));
        for (int i = 0; i < N; i++) {
            float m = 1.f;
            for (int j = i; j < std::min(N, i + look); j += 4) m = std::min(m, need[j]);
            m = std::min(m, need[i]);
            cur = m < cur ? cur + (m - cur) * 0.06f : m + (cur - m) * rel;
            g[i] = std::min(cur, need[i]);
        }
        for (int i = 0; i < N; i++) { out.l[i] *= makeup * g[i]; out.r[i] *= makeup * g[i]; }
    }

    FILE *fp = fopen(argv[2], "wb");
    if (!fp) { perror(argv[2]); return 1; }
    uint32_t data = (uint32_t)N * 2 * 3;
    auto u32 = [&](uint32_t x) { fwrite(&x, 4, 1, fp); };
    auto u16 = [&](uint16_t x) { fwrite(&x, 2, 1, fp); };
    fwrite("RIFF", 1, 4, fp); u32(36 + data); fwrite("WAVEfmt ", 1, 8, fp);
    u32(16); u16(1); u16(2); u32(SR); u32(SR * 6); u16(6); u16(24);
    fwrite("data", 1, 4, fp); u32(data);
    float peak = 0;
    for (int i = 0; i < N; i++)
        for (float x : {out.l[i], out.r[i]}) {
            peak = std::max(peak, std::fabs(x));
            int32_t v32 = (int32_t)std::lround(std::max(-1.f, std::min(1.f, x)) * 8388607.f);
            unsigned char b[3] = {(unsigned char)(v32 & 255), (unsigned char)((v32 >> 8) & 255), (unsigned char)((v32 >> 16) & 255)};
            fwrite(b, 1, 3, fp);
        }
    fclose(fp);
    printf("wrote %s: %.2f s, sample peak %.3f\n", argv[2], (float)N / SR, peak);
    return 0;
}
