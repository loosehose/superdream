#pragma once
#include "Mesh.h"

// Shared outdoor surfaces, NatureSurface.metal. Materials 41...47.
void natureVertex(thread float3 &p, uint kind, float2 uv, float wind, float time, bool casting);
float3 natureSurface(uint kind, float3 p, float3 n, float3 pigment, float2 uv, float extra,
                     float3 eye, float time, constant float4x4 &sun, constant float4 *contacts,
                     texture2d<half> tile, depth2d<float> depth);

namespace meadow {
using geometry::Vertex;
using geometry::Draw;

// A title can append fields after this block. Shared shaders access only
// the common prefix, including when consuming a title's larger buffer.
struct Frame {
    float4x4 clip;
    float4x4 sun;
    float4 player; // x,z,time,aspect
    float4 eye;
    float4 contacts[4];
    float4 source, impulse, tint;
    float4 tracks[8], fronts[3], direction;
};
static_assert(sizeof(Frame)==464,"Meadow frame layout mismatch");

void bendGrass(thread float3 &p, Vertex a, constant Frame &f, bool raised);
void gust(thread float3 &p, constant Frame &f, bool active);
void kick(thread float3 &p, constant Frame &f);

// Crowns open with a ragged, leafy rim around the player and the person beside
// them. contacts[3] is that person, its w how far their opening has grown.
static inline float rimNoise(float2 p) {
    float2 i=floor(p), f=p-i; f=f*f*(3.f-2.f*f);
    float4 h=fract(sin(float4(0,1,57,58)+i.x+57.f*i.y)*43758.55f);
    return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y);
}
static inline bool canopyGap(float3 p,float3 eye,float2 player,float4 other) {
    float2 q=p.xz+p.y*float2(.7f,.4f);
    float radius=1.02f+.62f*rimNoise(q*4.3f)+.24f*rimNoise(q*13.f+5.f);
    float open=saturate(1.5f*other.w)*(1.f-smoothstep(2.4f,3.2f,distance(other.xy,player)));
    for (int i=0;i<2;++i) {
        float2 who=i?other.xy:player;
        float reach=(eye.z-who.y)/(eye.y-1.f);
        if (length(float2(p.x-who.x,p.z-who.y-(p.y-1.f)*reach))<radius*(i?open:1.f)) return true;
    }
    return false;
}
// Share of the four samples under a cutout edge, one pixel wide at any distance.
static inline uint cutout(float a) {
    float covered=saturate((a-.45f)/max(fwidth(a),.004f)+.5f);
    const uint masks[5]={0u,1u,9u,11u,15u};
    return masks[uint(covered*4.f+.5f)];
}

float sunlight(depth2d<float> depth, float3 p, bool person, constant Frame &f);
float3 impactLight(float3 base, float3 p, float3 n, constant Frame &f);

// Air over open land. Measured along the ground from the hero, so portrait,
// landscape and the unfolded screen agree. Everything in play stays clear;
// (Arenas have their own coordinates, so they measure from the camera.)
// Beyond it two washes cool and lift the colour without ever covering it.
static inline float3 farAir(float3 c, float3 p, constant Frame &f) {
    float2 from=f.eye.w>=1 ? f.eye.xz : f.player.xy;
    float away=distance(p.xz,from);
    float wash=.20f*smoothstep(24.f,46.f,away)+.32f*smoothstep(52.f,120.f,away);
    return mix(c,float3(.40f,.66f,.95f),wash);
}

static inline float3 grade(float3 c) {
    return min(c,.68f)+.32*(1-exp(-max(c-.68,0.f)/.32));
}

// Scale-invariant screen-space luminance micro-relief normal perturbation
// (Mikkelsen unparametrized bump). Safe at grazing angles and silhouettes.
static inline float3 microBump(float3 n, float3 p, float luma, float strength) {
    float3 dpdx = dfdx(p);
    float3 dpdy = dfdy(p);
    float dldx = dfdx(luma);
    float dldy = dfdy(luma);
    float3 r1 = cross(dpdy, n);
    float3 r2 = cross(n, dpdx);
    float det = dot(dpdx, r1);
    float absDet = abs(det);
    if (absDet < 1e-8f) return n;
    float foot = sqrt(absDet);
    float fade = 1.f - smoothstep(.022f, .105f, foot);
    if (fade <= 1e-4f) return n;
    float3 g = (r1 * dldx + r2 * dldy) * ((det >= 0.f ? 1.f : -1.f) / max(foot, 1e-4f));
    float gLen = length(g);
    float3 gSafe = gLen > 1e-5f ? g * (min(gLen, .55f) / gLen) : float3(0.f);
    return normalize(n - gSafe * (strength * fade));
}

void brush(thread float3 &c, thread float3 &light, thread float &fade, float3 p);
float3 ground(float3 c, float3 p, float3 n, float3 light, float fade, float sun,
              float4 gi, float skyLight, uint kind, constant Frame &f);
float3 actor(float3 c, float3 p, float3 n, float sun, float4 gi, float skyLight,
             constant Frame &f, constant Draw &d);
float3 litSurface(float3 c, float3 p, float3 n, float sun, float4 gi, float skyLight,
                  constant Frame &f, half3 unshaded, uint kind, bool person);
float3 pressureWave(float3 c, float3 p, constant Frame &f);
} // namespace meadow

struct InkVertex { float3 position; float4 color; float4 brush; };
struct InkOut { float4 position [[position]]; half4 color; float4 brush; };
static_assert(sizeof(InkVertex)==48,"Ink vertex format mismatch");

namespace meadow {
half4 inkPaint(InkOut in);
} // namespace meadow
