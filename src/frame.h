// frame.h — everything the GPU needs to draw one frame. The director (CPU) fills it in,
// once for shutter-open and once for shutter-close, so motion blur comes for free.
#pragma once
#include "math.cuh"

enum SceneId { SC_VAULT = 0, SC_SHAFT, SC_CITY, SC_SUMMIT, SC_ORBIT, SC_BLACK };

static constexpr float SH_TOP = 400.f;  // height of the blast door in the shaft set

struct Cam {
    V3 pos, right, up, fwd;
    float tanHalf;   // tan(horizontal fov / 2)
    float aperture;  // lens radius (world units)
    float focus;     // focus distance
};

struct CorePose {
    V3 pos;
    float scale;
    float yaw[3], pitch[3];  // gimbal ring angles
    V3 look;                 // direction the eye faces
    float open;              // iris aperture, radians
    float heart;             // 0..1 ignition of the central light
    V3 color;
    float power;             // light output
    int broken;              // the old machine has damaged rings
    int visible;
};

struct Pulse {
    V3 origin;
    float radius;  // <0 = inactive
    float amp;
    float width;
};

struct Frame {
    int scene;
    float time;    // global seconds
    float local;   // seconds into the current cut
    Cam cam[2];
    CorePose core[2];
    CorePose old[2];
    Pulse pulse[3];
    float door;       // blast door opening 0..1
    float wave;       // radius of the city-relighting wave (m), <0 = dark city
    float planetWave; // angular radius of the planetary relighting
    float reply;      // brightness of the answering light in deep space
    float cityMoon;   // key light strength outdoors
    int canyon;       // flying between the towers: the avenue closes in, with sky bridges
    // grade / post
    float exposure;
    float fadeBlack;  // 1 = fully black
    float fadeWhite;  // 1 = fully white
    float bloom;
    float warmth;     // -1 cool .. +1 warm grade
    int frameIndex;
};
