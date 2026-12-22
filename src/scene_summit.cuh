// scene_summit.cuh — the top of the spire, above the cloud sea: where the call comes from.
#pragma once
#include "scene_city.cuh"

__device__ inline float summitSDF(V3 p, float time, int &mat) {
    float r = sqrtf(p.x * p.x + p.z * p.z);
    float y = p.y - SPIRE_TOP;
    // the dais: concentric steps with radial joints
    float top = -0.12f * smooth(0.45f, 0.49f, fabsf(fractf(r / 3.1f) - 0.5f));
    float d = fmaxf(r - 24.f, fmaxf(y - top, -y - 3.f));
    mat = 1;
    float stem = fmaxf(r - 11.f, y + 2.f);
    if (stem < d) d = stem;
    float c = crownSDF(p) * 0.8f;
    if (c < d) { d = c; mat = 2; }
    // cradle: three short fingers under the old machine
    float a = atan2f(p.z, p.x);
    float aa = (fractf(a * (3.f / TAU) + 0.25f) - 0.5f) * (TAU / 3.f) * r;
    V2 q(r - 2.3f, y - 1.7f);
    float ang = atan2f(q.y, q.x);
    float ca = clampf(ang, -2.9f, -1.25f);
    float arc = len(q - V2(1.7f * cosf(ca), 1.7f * sinf(ca)));
    float fing = sdBox2(V2(arc, aa), V2(0.07f, 0.16f)) - 0.04f;
    if (fing < d) { d = fing; mat = 2; }
    float ped = fmaxf(r - 1.5f, fabsf(y) - 0.22f) - 0.05f;
    if (ped < d) { d = ped; mat = 2; }
    // a great listening ring standing behind
    V3 g = p - V3(0.f, SPIRE_TOP + 11.f, -15.f);
    float tr = sqrtf(g.x * g.x + g.y * g.y);
    float big = sdBox2(V2(tr - 15.f, g.z), V2(0.45f, 0.35f)) - 0.1f;
    float ta = atan2f(g.y, g.x);
    float gap = (fractf(ta * (9.f / TAU) + time * 0.01f) - 0.5f) * (TAU / 9.f) * tr;
    big = fmaxf(big, 0.6f - (TAU / 9.f * 0.5f * tr - fabsf(gap)));
    if (big < d) { d = big; mat = 3; }
    return d;
}

__device__ inline V3 cloudSea(V3 ro, V3 rd, const Frame &f, float &tc) {
    const float Y = SPIRE_TOP - 85.f;
    V3 sky = skyColor(rd, f.time, false);
    if (rd.y >= -0.004f || ro.y <= Y) return V3(-1.f);
    tc = (Y - ro.y) / rd.y;
    V3 p = ro + rd * tc;
    float drift = f.time * 4.f;
    float d0 = fbm(V3((p.x + drift) * 0.0052f, p.z * 0.0052f, f.time * 0.012f), 5);
    float d1 = fbm(V3((p.x + drift + 40.f * moonLightDir().x) * 0.0052f, (p.z + 40.f * moonLightDir().z) * 0.0052f, f.time * 0.012f), 4);
    float billow = fbm(V3(p.x * 0.028f, p.z * 0.028f, 3.f), 4);
    float cover = smooth(0.33f, 0.56f, d0);
    float lit = sat(0.5f + (d0 - d1) * 5.f);
    V3 cc = mix(V3(0.010f, 0.018f, 0.033f), V3(0.10f, 0.15f, 0.24f), lit) * (0.55f + 0.9f * billow) * f.cityMoon;
    float rXZ = sqrtf(p.x * p.x + p.z * p.z);
    float woke = f.wave > 0.f ? smooth(rXZ - 80.f, rXZ + 80.f, f.wave) : 0.f;
    cc += V3(0.24f, 0.11f, 0.035f) * (woke * (0.25f + billow * cover));
    // the city glimpsed through the gaps
    V3 below(0.002f, 0.004f, 0.008f);
    float gx = fabsf(fractf(p.x / CC) - 0.5f), gz = fabsf(fractf(p.z / CC) - 0.5f);
    float blocks = hash2((int)floorf(p.x / 9.f), (int)floorf(p.z / 9.f));
    float lamp = blocks < (woke > 0 ? 0.20f : 0.004f) && rXZ < 1500.f && fminf(gx, gz) < 0.4f ? 1.f : 0.f;
    below += V3(1.0f, 0.55f, 0.20f) * (lamp * 0.35f);
    for (int i = 0; i < 2; i++) {
        float w = pulseAt(f.pulse[i], p);
        cc += AMBER * (w * 0.35f * cover);
    }
    V3 col = mix(below, cc, cover);
    float fog = 1.f - expf(-tc * 0.00032f);
    return mix(col, sky * 0.9f + V3(0.004f, 0.007f, 0.012f), fog);
}

__device__ inline V3 shadeSummit(V3 ro, V3 rd, const Frame &f, const CoreXf &core, const CoreXf &old, float u1, float u2, float &depth) {
    float tHit = 1e9f;
    int mat = 0;
    bool hit = false;
    float s0, s1;
    V3 centre(0.f, SPIRE_TOP + 8.f, -4.f);
    if (raySphere(ro, rd, centre, 36.f, s0, s1) && s1 > 0.f) {
        float t = fmaxf(s0, 0.f);
        for (int i = 0; i < 200 && t < s1; i++) {
            V3 p = ro + rd * t;
            float d = summitSDF(p, f.time, mat);
            if (d < 0.001f + t * 0.00025f) { hit = true; tHit = t; break; }
            t += d * 0.85f;
        }
    }
    V3 col;
    if (hit) {
        V3 p = ro + rd * tHit;
        const float e = fmaxf(0.004f, tHit * 0.0003f);
        int m;
        V3 k0(1, -1, -1), k1(-1, -1, 1), k2(-1, 1, -1), k3(1, 1, 1);
        V3 n = normalize(k0 * summitSDF(p + k0 * e, f.time, m) + k1 * summitSDF(p + k1 * e, f.time, m) +
                         k2 * summitSDF(p + k2 * e, f.time, m) + k3 * summitSDF(p + k3 * e, f.time, m));
        float grime = fbm(p * 0.9f, 5);
        float r = sqrtf(p.x * p.x + p.z * p.z);
        V3 alb = V3(0.12f, 0.11f, 0.10f) * (0.45f + 1.0f * grime);
        V3 key = moonLightDir();
        V3 keyCol = V3(0.24f, 0.34f, 0.52f) * f.cityMoon;
        float shadow = 1.f;
        {   // short soft shadow toward the moon
            float st = 0.15f;
            int sm;
            for (int i = 0; i < 40 && st < 30.f; i++) {
                float d = summitSDF(p + n * 0.02f + key * st, f.time, sm);
                shadow = fminf(shadow, 10.f * d / st);
                if (d < 0.01f) { shadow = 0.f; break; }
                st += clampf(d, 0.1f, 4.f);
            }
            shadow = sat(shadow);
        }
        col = alb * (cityAmbient(n) * 1.8f + keyCol * (fmaxf(dot(n, key), 0.f) * shadow));
        V3 rf = reflect(rd, n);
        float fres = powf(1.f - sat(-dot(rd, n)), 4.f);
        float wet = mat == 1 ? smooth(0.42f, 0.62f, fbm(V3(p.x * 0.3f, p.z * 0.3f, 0.f), 4)) : 0.2f;
        V3 up = rf; up.y = fabsf(up.y);
        col += skyColor(up, f.time, false) * ((0.05f + 0.9f * fres) * (0.3f + 0.7f * wet));
        const CoreXf *cs[2] = {&core, &old};
        for (int i = 0; i < 2; i++) {
            float dist; V3 l;
            V3 cl = coreLight(*cs[i], p, n, dist, l);
            col += alb * cl * 1.5f;
            col += cl * (powf(fmaxf(dot(rf, l), 0.f), 50.f) * (0.2f + wet));
        }
        // inlaid channels that carry the call
        if (mat == 1 && n.y > 0.5f) {
            float a = atan2f(p.z, p.x);
            float rays = gauss((fractf(a * (12.f / TAU)) - 0.5f) * (TAU / 12.f) * r, 0.05f) * smooth(2.0f, 3.0f, r);
            float rings = gauss(fabsf(fractf((r - 1.5f) / 6.2f) - 0.5f) * 6.2f, 0.05f);
            float g = fmaxf(rays, rings);
            float flow = 0.35f + gauss(fractf(r / 7.f - f.time * 0.9f) - 0.5f, 0.12f);
            float gold = f.wave > 0.f ? smooth(r - 1.f, r + 1.f, f.wave) : 0.f;
            float alive = old.heart;
            col += AMBER * (g * flow * (0.55f * alive + 2.2f * gold));
        }
        if (mat == 2) col += AMBER * (gauss(fractf((p.y - SPIRE_TOP) * 0.45f - f.time * 0.5f) - 0.5f, 0.05f) * 0.10f * old.heart * smooth(1.f, 3.f, p.y - SPIRE_TOP));
        if (mat == 3) {
            float tr = len(V2(p.x, p.y - SPIRE_TOP - 11.f));
            float line = gauss(tr - 15.f, 0.06f);
            float gold = f.wave > 0.f ? smooth(0.f, 25.f, f.wave) : 0.f;
            col += AMBER * (line * (0.35f * old.heart + 4.f * gold));
        }
        for (int i = 0; i < 2; i++) col += AMBER * (pulseAt(f.pulse[i], p) * (0.06f + 0.5f * fres));
        col = mix(col, V3(0.02f, 0.035f, 0.055f), 1.f - expf(-tHit * 0.0012f));
    } else {
        float tc = 0.f;
        V3 c = cloudSea(ro, rd, f, tc);
        if (c.x >= 0.f) { col = c; tHit = tc; }
        else col = skyColor(rd, f.time, true);
    }

    const CoreXf *cs[2] = {&core, &old};
    for (int i = 0; i < 2; i++) {
        CoreHit ch;
        if (coreTrace(*cs[i], ro, rd, tHit, ch)) {
            Env env{moonLightDir(), V3(0.35f, 0.5f, 0.75f) * f.cityMoon, V3(0.03f, 0.06f, 0.10f), V3(0.012f, 0.014f, 0.018f)};
            const CoreXf &other = *cs[1 - i];
            V3 to = other.c - cs[i]->c;
            float d2 = dot(to, to);
            col = coreShade(*cs[i], ch, rd, env, f.time);
            // each lights the other
            if (other.visible) col += other.col * (other.heart * other.power * 0.06f * fmaxf(dot(ch.n, normalize(to)), 0.f) / (1.f + d2 * 0.2f));
            tHit = ch.t;
        }
    }
    depth = tHit;
    for (int i = 0; i < 2; i++) {
        col += coreHalo(*cs[i], ro, rd, tHit);
        col += coreVolume(*cs[i], ro, rd, fminf(tHit, 50.f), 0.010f, i == 0 ? u1 : u2);
    }
    for (int i = 0; i < 3; i++) col += AMBER * (shellGlow(f.pulse[i], ro, rd, fminf(tHit, 6000.f), 3.f) * 0.045f);
    return col;
}
