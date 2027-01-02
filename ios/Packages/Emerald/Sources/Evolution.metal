#include <metal_stdlib>
using namespace metal;

// The metamorphosis. Everything an evolution shows is drawn here: the hill,
// its grass and sky, the two bodies, and the flakes that carry one into the other.
// Swift mirror: EvolutionFrame in EvolutionScene.swift. All members are float4.
struct Body {
    float4 fit;    // scale, center x, center z, lift
    float4 pose;   // yaw, height stretch, width stretch, height in world units
    float4 look;   // dissolve front (0 whole, >1.2 gone), flash, rim, turned upside (1 = front falls from the head)
};
struct Frame {
    float4x4 clip;
    float4 eye;     // xyz, seconds
    float4 right, up, ahead; // camera basis; right.w = lens x, up.w = lens y
    float4 lens;    // clip offset xy, clip per unit at focal length xy
    float4 cue;     // dissolve front, growth, bud closed, frames since the burst (<0 before)
    float4 mood;    // dawn, hush, glow, letting go (cancel, 0...1)
    float4 beat;    // pulse, swirl, ink, wind phase
    float4 style;   // kind, seed, reduced, flake length
    float4 screen;  // width, height, exposure, vignette
    float4 focus;   // middle of the body, xyz, radius
    float4 rings[4];// radius, strength, height, breadth
    float4 accent, second, ground, tip, night, dusk; // linear colours
    Body body[2];
};
struct Vertex { packed_short3 position; packed_short2 uv; uchar nx, ny, nz, wind, r, g, b, tree; ushort pad; };
struct Skin { uchar4 joints, weights; };
// One flake: where it sits on the old skin and where on the new.
struct Mote {
    packed_float3 p0, n0, p1, n1;
    uchar4 c0, c1, j0, w0, j1, w1;
    float order, seed;
};

static inline float hash(float2 p) {
    float3 q = fract(p.xyx * float3(.1217, .1321, .0973));
    q += dot(q, q.yzx + 19.19);
    return fract((q.x + q.y) * q.z);
}
static inline float noise(float2 p) {
    float2 a = floor(p), b = fract(p);
    b = b * b * (3 - 2 * b);
    return mix(mix(hash(a), hash(a + float2(1, 0)), b.x), mix(hash(a + float2(0, 1)), hash(a + 1), b.x), b.y);
}
static inline float fbm(float2 p) {
    float v = 0, a = .5;
    for (int i = 0; i < 4; ++i) { v += a * noise(p); p = float2(p.x * 1.62 - p.y * 1.18, p.x * 1.18 + p.y * 1.62) + 3.1; a *= .5; }
    return v;
}
static inline float bell(float v) { return exp2(-v * v); }
static inline float2 spin(float2 p, float a) { float c = cos(a), s = sin(a); return float2(c * p.x - s * p.y, s * p.x + c * p.y); }
static inline float3 aboutY(float3 p, float a) { p.xz = spin(p.xz, -a); return p; }

static inline float3 sun(constant Frame &f) { return normalize(float3(-.62, mix(-.05f, .19f, f.mood.x), -.78)); }
static inline float3 sunlight(constant Frame &f) {
    return mix(float3(.22, .34, .58) * .55, float3(1.55, 1.06, .62), f.mood.x) * (1 - .72 * f.mood.y);
}
static inline float3 skylight(constant Frame &f) {
    return mix(f.night.rgb * 2.6 + float3(.05, .08, .13), float3(.46, .54, .66), f.mood.x) * (1 - .66 * f.mood.y);
}
static inline float hill(float2 p, constant Frame &f) {
    float r = dot(p, p);
    // Water finds its level.
    if (f.style.x > 1.5 && f.style.x < 2.5) return -.0009 * r * r;
    return -.028 * r + .16 * (noise(p * .55 + 4) - .5) * smoothstep(.3f, 4.f, r) + .02 * noise(p * 3.1);
}
// Every ring of air pushes what stands in its way.
static inline float2 shove(float2 p, constant Frame &f) {
    float r = max(length(p), .001);
    float s = 0;
    for (int i = 0; i < 4; ++i) {
        float x = (r - f.rings[i].x) / f.rings[i].w;
        s += f.rings[i].y * (exp(-x * x * (x > 0 ? 5.f : 1.1f)));
    }
    return p / r * s;
}
static inline float3 seat(float3 p, constant Body &b) {
    p.xz -= b.fit.yz;
    p *= b.fit.x;
    p *= float3(b.pose.z, b.pose.y, b.pose.z);
    p = aboutY(p, b.pose.x);
    p.y += b.fit.w;
    return p;
}
static inline float4x4 blend(uchar4 joints, uchar4 weights, constant float4x4 *bones) {
    float4 w = float4(weights);
    w /= max(1.f, dot(w, float4(1)));
    return bones[joints.x] * w.x + bones[joints.y] * w.y + bones[joints.z] * w.z + bones[joints.w] * w.w;
}
// Soft shade of the body, cast from the sun onto the hill.
static inline float shade(float3 p, constant Frame &f) {
    float3 l = sun(f);
    float2 to = f.focus.xz - p.xz;
    float along = dot(to, normalize(l.xz)), across = length(to - along * normalize(l.xz));
    float w = min(.5f, f.focus.w * .62);
    float cast = (1 - smoothstep(w * .15, w * (.75 + .3 * abs(along)), across)) * smoothstep(-.12f, .1f, along) * (1 - smoothstep(.5f, 2.3f, along));
    float under = exp(-dot(to, to) / (w * w * .8)) * exp(-3.4 * max(0.f, f.focus.y - f.focus.w * 1.1));
    return (1 - .62 * cast * f.mood.x) * (1 - .66 * under);
}
// Light that the charged flakes give to the meadow and to the skin.
static inline float3 lamp(float3 p, constant Frame &f) {
    float3 d = p - f.focus.xyz;
    float g = f.mood.z / (1 + 2.6 * dot(d, d));
    return mix(f.accent.rgb, f.second.rgb, .35) * g;
}

// Cloud: few octaves, each turned against the last so that no grid shows through.
static inline float billow(float2 p, float2 bend) {
    float v = .52 * noise(p);
    p = float2(p.x * 1.60 - p.y * 1.36, p.x * 1.36 + p.y * 1.60) + bend * 1.3 + 7.1;
    v += .30 * noise(p);
    p = float2(p.x * 1.22 - p.y * 1.75, p.x * 1.75 + p.y * 1.22) + bend + 3.7;
    v += .13 * noise(p);
    p = float2(p.x * 1.94 - p.y * .92, p.x * .92 + p.y * 1.94);
    return v + .05 * noise(p);
}
static inline float3 sky(float3 d, constant Frame &f, bool detail) {
    float day = f.mood.x, hush = f.mood.y;
    float3 l = sun(f);
    float e = d.y, a = atan2(d.x, d.z);
    float s = max(0.f, dot(d, normalize(float3(l.x, max(l.y, .02), l.z))));
    float3 top = mix(f.night.rgb * .55, float3(.075, .31, .56), day);
    float3 low = mix(f.night.rgb * 2.0 + f.accent.rgb * .02, mix(float3(1.30, .66, .20), f.dusk.rgb, .20), day);
    float3 c = mix(low, top, pow(saturate(e * 1.55 + .03), mix(.62f, .50f, day)));
    c += float3(1.0, .60, .26) * (day * (.62 * pow(s, 7.f) + .55 * pow(s, 60.f) + 2.4 * smoothstep(.9984f, .9990f, s)) + .05 * pow(s, 3.f));
    if (detail) {
        float t = f.eye.w;
        // Soft banks of cloud in three depths, each bent by the wind. No line anywhere, only light and shade.
        float2 lean = normalize(l.xz);
        for (int i = 0; i < 3; ++i) {
            // Laid on a ceiling, so that they run away to the skyline without a seam.
            float2 p = d.xz / (max(e, 0.f) + .30 + .10 * i) * (.95 + .55 * i) + float2(t * (.012 + .009 * i), 11.3 * i + 40);
            p = float2(p.x * .82 + p.y * .57, (p.y * .82 - p.x * .57) * 1.45);
            float2 turned = float2(p.x * .47 - p.y * .65, p.x * .65 + p.y * .47);
            float2 bend = float2(noise(turned + 3), noise(turned + 11));
            float2 w = p + bend * 1.9;
            float n = billow(w, bend), m = billow(w + lean * .45, bend);
            float mass = smoothstep(.36f, .82f, n) * smoothstep(1.05f, .25f, e) * smoothstep(-.02f, .16f, e);
            float glowing = saturate(.42 + (n - m) * 1.9) * (1 - .35 * smoothstep(.5f, .9f, n));
            float3 dark = mix(f.night.rgb * 1.25, float3(.44, .31, .44), day);
            float3 lit = mix(f.night.rgb * 3.4 + .012, float3(1.22, .74, .44) + float3(.75, .30, .02) * pow(s, 4.f), day);
            c = mix(c, mix(dark, lit, smoothstep(0.f, 1.f, glowing)), mass * (.82 - .16 * i));
        }
        float2 q = float2(a * 60, e * 60);
        float star = step(.985f, hash(floor(q))) * bell(5 * length(fract(q) - .5));
        c += star * float3(.7, .85, 1) * (1 - day) * smoothstep(.15f, .5f, e) * (.6 + .4 * sin(t * 2 + 40 * hash(floor(q) + 3)));
        // Three ranges of hills sinking into the mist, one after another.
        for (int i = 0; i < 3; ++i) {
            float h = .085 - .052 * i + (.095 - .022 * i) * (noise(float2(sin(a), cos(a)) * (1.9 + 1.5 * i) + 11 * i + 30) - .32)
                    + .018 * noise(float2(sin(a), cos(a)) * (11 + 6 * i) + 60 + i);
            float m = smoothstep(h + .004, h - .004, e);
            float3 far = mix(f.night.rgb * (1.55 - .38 * i), mix(float3(.72, .47, .43), float3(.23, .28, .37), .38 * i + .1), day);
            far = mix(far, low * .9, saturate((h - e) * 6.5));
            c = mix(c, far, m);
        }
    }
    c *= 1 - .74 * hush;
    return c;
}

struct Point { float4 clip [[position]]; float2 p; };
vertex Point evoScreen(uint i [[vertex_id]]) {
    float2 q = float2(i == 1 ? 3 : -1, i == 2 ? 3 : -1);
    return {float4(q, .99999, 1), q};
}
static inline float3 ray(float2 q, constant Frame &f) {
    float2 v = (q - f.lens.xy) / f.lens.zw;
    return normalize(f.ahead.xyz + f.right.xyz * v.x + f.up.xyz * v.y);
}
fragment half4 evoSky(Point v [[stage_in]], constant Frame &f [[buffer(1)]]) {
    float3 c = sky(ray(v.p, f), f, true);
    float r = f.cue.w;
    if (r >= 0 && r < 110) {
        // The first light of the day leaves from the creature itself, in broad brushed shafts.
        float4 m = f.clip * float4(f.focus.xyz, 1);
        float2 d = (v.p - m.xy / m.w) * float2(f.screen.x / f.screen.y, 1);
        float a = atan2(d.y, d.x), l = length(d);
        float2 way = d / max(l, .001);
        float shaft = noise(way * 3.1 + .01 * r) * .6 + noise(way * 9 - .02 * r + 20) * .5;
        shaft = smoothstep(.42f, .74f, shaft + .06 * sin(a * 3));
        float reach = exp(-l * (.7 + .012 * r));
        c += mix(f.second.rgb, float3(1, .74, .40), .55) * exp(-r / 34) * (1.15 * exp(-l * l * 5) + 1.0 * shaft * reach);
    }
    return half4(half3(c), 1);
}

struct Land { float4 clip [[position]]; float3 p, n; float4 tint; };
vertex Land evoHill(uint i [[vertex_id]], uint j [[instance_id]], constant Frame &f [[buffer(1)]]) {
    // Rings of a fan, finer near the middle.
    float u = float(i / 2) / 72 * 2 * M_PI_F;
    float k = float(j + i % 2) / 40;
    float r = 13 * k * k + .0001;
    float2 p = r * float2(cos(u), sin(u));
    float2 e = float2(.03, 0);
    float h = hill(p, f);
    float3 n = normalize(float3(h - hill(p + e, f), .03, h - hill(p + e.yx, f)));
    float3 w = float3(p.x, h, p.y);
    return {f.clip * float4(w, 1), w, n, float4(0)};
}
static inline float3 haze(float3 c, float3 p, constant Frame &f) {
    float d = distance(p, f.eye.xyz);
    float3 v = (p - f.eye.xyz) / max(d, .001);
    float m = 1 - exp(-.0032 * d * d);
    return mix(c, sky(normalize(float3(v.x, .035, v.z)), f, false), m);
}
fragment half4 evoGround(Land v [[stage_in]], constant Frame &f [[buffer(1)]]) {
    float3 l = sun(f);
    float n = fbm(v.p.xz * 2.3), m = noise(v.p.xz * 9);
    int kind = int(f.style.x + .5);
    float3 c = f.ground.rgb * (.55 + .7 * n + .16 * m);
    float2 push = shove(v.p.xz, f);
    float lit = saturate(dot(normalize(v.n + float3(-push.x, 0, -push.y) * .4), l) * .8 + .32);
    float3 col = c * (skylight(f) + sunlight(f) * lit * shade(v.p, f));
    col += c * lamp(v.p, f) * 3.2;
    float3 view = normalize(f.eye.xyz - v.p);
    if (kind == 2) {
        // Ankle deep and clear. Ripples lean on the rings of air.
        float t = f.eye.w;
        float2 w = v.p.xz * 4.2;
        float a = noise(w + float2(t * .5, 0)) + noise(w * 1.7 - float2(0, t * .6));
        float b = noise(w + float2(t * .5, .13)) + noise(w * 1.7 - float2(-.13, t * .6));
        float2 r2 = v.p.xz / max(length(v.p.xz), .01);
        float wave = sin(21 * length(v.p.xz) - 5 * t) * .05 * exp(-length(v.p.xz) * .9) * (1 + 3 * f.beat.x);
        float3 wn = normalize(float3((a - 1) * .16, 1, (b - 1) * .16) + float3(r2.x, 0, r2.y) * (wave + .6 * length(push)));
        float3 rd = reflect(-view, wn);
        rd.y = abs(rd.y);
        float fres = .05 + .95 * pow(1 - saturate(dot(view, wn)), 4.f);
        float caustic = pow(saturate(1 - abs(a - b) * 5), 5.f);
        float3 deep = c * .42 * (skylight(f) + .5 * sunlight(f)) + f.accent.rgb * (.03 + .10 * caustic) * (skylight(f) + lamp(v.p, f));
        deep *= .55 + .45 * shade(v.p, f);
        col = mix(deep, sky(normalize(rd), f, true), saturate(fres));
        col += sunlight(f) * pow(saturate(dot(normalize(view + l), wn)), 240.f) * 3;
        float foam = saturate(length(push) * 1.4) * smoothstep(.52f, .74f, noise(v.p.xz * 15 + a));
        col += foam * (skylight(f) + sunlight(f)) * .7;
    } else if (kind == 1) {
        // Cooled rock over fire: the cracks answer the heartbeat.
        float crack = abs(noise(v.p.xz * 3.2 + 1.3 * n) - .5);
        float heat = exp(-crack * 42) * (.35 + 1.6 * f.beat.x + 1.1 * f.mood.z) * exp(-length(v.p.xz) * .55);
        col += mix(f.accent.rgb, f.second.rgb, saturate(heat)) * heat * 1.7;
    }
    return half4(half3(haze(col, v.p, f)), 1);
}

// Grass, reeds, charred stalks, ice needles or pebbles' dry straw: one blade, dressed by kind.
struct Blade { float4 clip [[position]]; float3 p, n; float4 look; };
vertex Blade evoBlade(uint i [[vertex_id]], uint j [[instance_id]], constant Frame &f [[buffer(1)]]) {
    float a = hash(float2(j, 3)), b = hash(float2(j, 11)), c = hash(float2(j, 29));
    int kind = int(f.style.x + .5);
    float r = .10 + 7.6 * pow(float(j) / 15000, .64);
    float ang = j * 2.39996 + a * .5;
    float2 root = r * float2(cos(ang), sin(ang)) + .1 * float2(b - .5, c - .5);
    float patch = noise(root * 1.35 + 7);
    float tall = (.13 + .17 * b) * (.55 + .9 * patch) * mix(.42f, 1.f, smoothstep(.2f, .95f, length(root)));
    float wide = .0085 + .007 * c + .0016 * r;
    if (kind == 2) { tall *= patch > .60 && r > 1.9 ? 2.0 * smoothstep(1.4f, 2.6f, distance(float3(root.x, 0, root.y), f.eye.xyz)) : 0; wide *= .8; }
    if (kind == 1) { tall *= patch > .42 ? .9 : .25; wide *= .9; }
    if (kind == 4) { tall *= patch > .52 ? 1.1 : .14; }
    if (kind == 5) { tall *= patch > .50 ? 1.15 : .16; wide *= 2.1; }
    float3 q = float3(root.x, hill(root, f), root.y);
    tall *= smoothstep(.30f, .95f, distance(q, f.eye.xyz));
    float u = float(i / 2) / 3;
    float side = i == 6 ? 0 : float(i % 2) * 2 - 1;
    float t = f.eye.w * (f.style.z > .5 ? 0.f : 1.f);
    float2 wind = float2(.8, .35) * (.20 + .60 * noise(root * .8 - float2(1.1, .5) * t) + .1 * sin(3.4 * t + 9 * a));
    float2 push = shove(root, f) * 1.5;
    float2 whirl = float2(-root.y, root.x) / max(length(root), .1) * f.beat.y * exp(-.55 * length(root)) * 1.15;
    float2 lean = wind * (kind == 5 ? .1 : 1.) + push + whirl + .45 * float2(a - .5, b - .5);
    float bend = min(1.35f, length(lean));
    float2 dir = lean / max(length(lean), .001);
    float th = bend * u;
    float3 p = q + float3(dir.x * sin(th) * tall * u, cos(th) * tall * u, dir.y * sin(th) * tall * u);
    float3 face = normalize(cross(float3(0, 1, 0), f.eye.xyz - q));
    p += face * side * wide * (1 - .82 * u);
    float3 n = normalize(float3(dir.x * .35, 1, dir.y * .35) + face * side * .32);
    return {f.clip * float4(p, 1), p, n, float4(u, c, patch, saturate(length(push) * .8))};
}
fragment half4 evoGrass(Blade v [[stage_in]], constant Frame &f [[buffer(1)]]) {
    int kind = int(f.style.x + .5);
    float3 l = sun(f), view = normalize(v.p - f.eye.xyz);
    float u = v.look.x;
    float3 base = mix(f.ground.rgb * .86, mix(f.ground.rgb, f.tip.rgb, .25 + .75 * v.look.z), u);
    base *= .80 + .42 * v.look.y;
    float sh = shade(v.p, f);
    float lit = saturate(.30 + .7 * dot(v.n, l));
    float through = pow(saturate(dot(view, l)), 3.f) * u;
    float3 col = base * (skylight(f) * (.62 + .38 * u) + sunlight(f) * sh * (lit * (.55 + .45 * u) + 1.5 * through));
    col += base * lamp(v.p, f) * (1.2 + 3.6 * u);
    // The pressed blades flash their pale undersides as a ring goes through.
    col += v.look.w * u * (skylight(f) + .5 * sunlight(f) + lamp(v.p, f)) * mix(f.tip.rgb, float3(1), .3) * .55;
    if (kind == 1) col += mix(f.accent.rgb, f.second.rgb, u) * pow(u, 3.f) * (.12 + .8 * f.beat.x + .5 * f.mood.z) * step(.45f, v.look.y);
    if (kind == 5) col += pow(1 - abs(dot(view, v.n)), 3.f) * skylight(f) * .5;
    return half4(half3(haze(col, v.p, f)), 1);
}

// The cocoon: an egg on the grass, built of flakes from the ground up while the whirl closes.
// focus.w is its radius, style.y its height, cue.z how much of the whirl has come to rest.
static inline float budProfile(float u) { return pow(saturate(sin(M_PI_F * pow(saturate(u) * .93 + .045, .62))), .85); }
static inline float3 budAt(float u, float th, constant Frame &f) {
    float r = f.focus.w * budProfile(u);
    return float3(r * sin(th), f.style.y * u, r * cos(th));
}
static inline float3 budNormal(float u, float th, constant Frame &f) {
    float slope = f.focus.w * (budProfile(u + .02) - budProfile(u - .02)) / (.04 * f.style.y);
    return normalize(float3(sin(th), -clamp(slope, -3.f, 3.f), cos(th)));
}
// Up to here the wall stands. Called off, it sinks back into the grass.
static inline float wall(constant Frame &f) { return smoothstep(.50f, 1.f, f.cue.z) * 1.05 - 1.6 * f.mood.w; }
// Whoever is inside folds wings, tail and horns in.
static inline float3 fold(float3 p, constant Frame &f) {
    float shut = smoothstep(.40f, .95f, f.cue.z) * (1 - smoothstep(0.f, .5f, f.mood.w));
    if (f.cue.w >= 0 || shut <= 0) return p;
    p.y = min(p.y, mix(p.y, f.style.y * .84, shut));
    float room = f.focus.w * budProfile(p.y / f.style.y) * .86, wide = max(length(p.xz), .001);
    p.xz *= mix(1.f, min(1.f, max(room, .03f) / wide), shut);
    return p;
}

struct Surface { float4 clip [[position]]; float3 p, n, color; float2 uv; float h; };
vertex Surface evoBody(uint i [[vertex_id]], device const Vertex *mesh [[buffer(0)]], constant Frame &f [[buffer(1)]],
                       device const Skin *skins [[buffer(2)]], constant float4x4 *bones [[buffer(3)]],
                       constant uint2 &who [[buffer(4)]]) {
    Vertex v = mesh[i];
    float3 p = float3(short3(v.position)) / 768, n = float3(v.nx, v.ny, v.nz) - 128;
    if (who.y) {
        float4x4 m = blend(skins[i].joints, skins[i].weights, bones);
        p = (m * float4(p, 1)).xyz;
        n = (m * float4(n, 0)).xyz;
    }
    constant Body &b = f.body[who.x];
    p = seat(p, b);
    n = aboutY(n, b.pose.x);
    float h = (p.y - b.fit.w - b.look.z) / max(b.pose.w - b.look.z, .01);
    if (f.style.z < .5 && f.cue.w < 0) {
        // Under its flakes the body is a little thinner, so that they lie on something solid.
        float under = smoothstep(-.04f, .08f, b.look.x * 1.25 - .1 - h);
        p = fold(p - normalize(n + .0001) * .013 * under, f);
    }
    float3 pigment = float3(v.r, v.g, v.b) / 160;
    return {f.clip * float4(p, 1), p, normalize(n + float3(0, .0001, 0)), pigment * pigment, float2(short2(v.uv)) / 1024, h};
}
fragment half4 evoSkin(Surface v [[stage_in]], constant Frame &f [[buffer(1)]], constant uint2 &who [[buffer(4)]],
                       texture2d<half> atlas [[texture(0)]]) {
    constexpr sampler painted(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(16));
    half4 texel = atlas.sample(painted, v.uv, bias(-0.45f));
    if (texel.a < .45h) discard_fragment();
    constant Body &b = f.body[who.x];
    float2 around = float2(atan2(v.p.x, v.p.z) * 2.2, v.p.y * 6);
    float ragged = .17 * (noise(around * 2) - .5) + .07 * (noise(around * 7) - .5);
    float bare = b.look.x * 1.25 - .1 - (v.h + ragged);
    if (b.look.w > 0) bare = v.h + ragged - (b.look.w * 1.25 - .1);
    // What the flakes cover stays there as a dark ground between them.
    float under = 0;
    if (f.style.z < .5 && f.cue.w < 0) { if (bare > 0) under = 1 - smoothstep(.1f, .7f, f.mood.w * 1.9 - .9 * (1 - v.h)); }
    else if (bare > 0) discard_fragment();
    float3 n = normalize(v.n), eye = normalize(f.eye.xyz - v.p), l = sun(f);
    // A fixed soft key from the camera's left keeps every face readable against the light.
    float3 key = normalize(f.right.xyz * -.55 + float3(0, .75, 0) - f.ahead.xyz * .55);
    float direct = smoothstep(-.35f, .8f, dot(n, key));
    float back = saturate(dot(n, l) * .8 + .2);
    float up = n.y * .5 + .5;
    float3 albedo = float3(texel.rgb) * v.color;
    float3 amb = mix(f.ground.rgb * .7 * (skylight(f) + .4 * sunlight(f)), skylight(f) * 1.15, up);
    float3 fill = mix(f.night.rgb * 5 + float3(.17, .24, .34), float3(.98, .84, .66), f.mood.x) * (1 - .6 * f.mood.y);
    float3 col = albedo * (amb + fill * direct + sunlight(f) * back * .62);
    col += albedo * lamp(float3(v.p.x, .1, v.p.z), f) * (.45 + 1.7 * saturate(-n.y * .7 + .4));
    float rim = pow(1 - saturate(dot(n, eye)), 3.f);
    col += rim * (sunlight(f) * (.18 + .9 * saturate(dot(n, l))) + f.accent.rgb * (.10 + f.mood.z * .7)) * (.75 + (who.x == 1 ? 1.1 * f.mood.x * smoothstep(.75f, .97f, dot(f.ahead.xyz, l)) : 0.));
    col += pow(saturate(dot(n, normalize(key + eye))), 34.f) * fill * .055;
    // Where the skin lets go it is thin and full of light.
    float seam = exp(min(bare, 0.f) * 26) * step(.001f, max(b.look.x, b.look.w)) * (1 - under);
    col = mix(col, albedo * (who.x == 1 ? 2.2 : 1.) * (.16 * fill + .10 * amb) + albedo * f.accent.rgb * f.mood.z * .10, under);
    col += seam * mix(f.accent.rgb, f.second.rgb, seam) * 2.6;
    col = mix(col, mix(f.accent.rgb, f.second.rgb, .5) * (1 + 1.2 * rim), b.look.y);
    return half4(half3(col), 1);
}

// ---- the flakes -------------------------------------------------------------------------
struct Flake { float4 clip [[position]]; float3 p, n, tint; float2 uv; float2 heat; float shell, wide; };

static inline float breadth(int kind, float u) {
    switch (kind) {
    case 1: return .62 * pow(saturate(sin(M_PI_F * pow(u, .55))), .9);          // tongue of fire
    case 2: return .60 * pow(saturate(sin(M_PI_F * pow(u, .72))), .6);          // drop
    case 3: return .34 * (u < .5 ? .35 + u : 1.15 - u) + .02;                  // spark
    case 4: return u < .5 ? .52 : .34;                                          // chip of stone
    case 5: return .46 * (1 - abs(2 * u - 1)) + .03;                            // ice
    case 6: return .40 * sin(M_PI_F * pow(u, .45)) * (1 - .4 * u);              // wisp
    case 7: return .12 + .02 * sin(9 * u);                                      // silk
    case 8: return .34 * pow(saturate(sin(M_PI_F * pow(u, .8))), .55);          // feather
    case 9: return .60 * (u < .62 ? .72 + .45 * u : 2.63 * (1 - u));            // scale
    default: return .40 * pow(saturate(sin(M_PI_F * pow(u, .66))), 1.1);          // leaf
    }
}
struct Seat { float3 p, n; float flight; };
static inline Seat journey(float m, float3 a, float3 na, float u, float th, Mote k, constant Frame &f) {
    // Off the skin, out into the whirl, once round and down on to the wall.
    float air = sin(M_PI_F * saturate(m));
    float turn = th - atan2(a.x, a.z);
    turn -= 2 * M_PI_F * floor(turn / (2 * M_PI_F));
    float3 b = budAt(u, th, f);
    float t = atan2(a.x, a.z) + (turn + (turn < 2.4 ? 6.283 : 0)) * m;
    float r = mix(length(a.xz), length(b.xz), smoothstep(0.f, .8f, m)) + air * (.10 + .62 * k.seed * k.seed);
    float y = mix(a.y, b.y, m) + air * (.40 * (fract(k.seed * 11.3) - .35));
    return {float3(r * sin(t), y, r * cos(t)), normalize(mix(na, budNormal(u, th, f), smoothstep(.2f, .9f, m)) + .001), air};
}
vertex Flake evoFlake(uint i [[vertex_id]], uint j [[instance_id]], device const Mote *motes [[buffer(0)]],
                      constant Frame &f [[buffer(1)]], constant float4x4 *from [[buffer(2)]], constant float4x4 *to [[buffer(3)]]) {
    Mote k = motes[j];
    int kind = int(f.style.x + .5);
    bool leaves = j & 1; // every other flake flies, the rest stay on the skin
    float4x4 m0 = blend(k.j0, k.w0, from);
    float3 a = seat((m0 * float4(k.p0, 1)).xyz, f.body[0]), na = normalize((m0 * float4(k.n0, 0)).xyz + 1e-5);
    na = aboutY(na, f.body[0].pose.x);
    float t = f.eye.w;
    float h0 = saturate((a.y - f.body[0].fit.w - f.body[0].look.z) / max(f.body[0].pose.w - f.body[0].look.z, .01));
    // Its place on the wall, spread evenly.
    float2 even = fract(float2(j / 2) * float2(.7548777, .5698403) + .5);
    float u = (pow(acos(1 - 2 * even.x) / M_PI_F, 1.613f) - .045) / .93, th = 6.283 * even.y;
    float leave = .40 * h0 + .10 * k.seed, land = max(.52 + .46 * u, leave + .40);
    float m = leaves ? saturate((f.cue.z - leave) / (land - leave)) : 0;
    m = mix(m, m * m * (3 - 2 * m), .6f);
    if (f.cue.w >= 0) m = 1;
    Seat s = journey(m, a, na, u, th, k, f), e = journey(min(1.f, m + .02), a, na, u, th, k, f);
    float shell = smoothstep(.72f, 1.f, m), worn = 1 - smoothstep(0.f, .16f, m);
    // Skin turns to flake just ahead of the front.
    float born = smoothstep(-.07f, .06f, f.cue.x * 1.25 - .1 - h0 + .10 * (k.seed - .5));
    // Every heartbeat lifts the flakes, and light comes out between them.
    float beat = f.beat.x * (.55 + .45 * sin(u * 9 - 2 * f.beat.x));
    float ruffle = .35 + .9 * f.beat.x + .25 * sin(t * 5 + 30 * k.seed) * (1 - f.mood.y);
    float3 p = s.p + s.n * mix(.004f + .05f * f.beat.x * (.4f + k.seed), .006f + .045f * k.seed + .040f * beat, shell);
    // Lengthwise axis: down along the skin, along the flight, up round the wall.
    float3 down = float3(0, -1, 0) - s.n * -s.n.y;
    down = normalize(down + .001 * float3(1, 0, 0) + .16 * float3(sin(40 * k.seed), 0, cos(40 * k.seed)));
    if (kind == 1 || kind == 6 || kind == 5) down = -down;
    float3 round = float3(cos(th), 0, -sin(th));
    float3 rise = normalize(cross(round, s.n) * (cross(round, s.n).y < 0 ? -1.f : 1.f) + round * (.42 + .8 * u * u + .50 * (k.seed - .5)));
    float3 run = e.p - s.p;
    float3 fly = length(run) > 1e-5 ? normalize(run) : down;
    float3 axis = normalize(mix(mix(down, fly, smoothstep(.05f, .5f, s.flight)), rise, shell) + 1e-4);
    float3 n = s.n;
    float tumble = s.flight * (1 - shell) * (5 * t + 40 * k.seed);
    float size = f.style.w * (.74 + .5 * fract(k.seed * 7.7)) * born;
    size *= mix(mix(1.05f, mix(1.95f, 1.1f, smoothstep(.16f, .02f, h0)), worn), (kind == 0 || kind == 8 ? 3.3f : 2.5f) - 1.5f * u, shell);
    if (!leaves && f.cue.z >= 1) size *= f.cue.w < 0 ? 0 : 1;
    float3 tint = float3(k.c0.rgb) / 255;
    // The creature's own colour, full and uneven like a tree's. On the wall it settles into one coat.
    float grey = dot(tint, float3(.3, .59, .11));
    tint = saturate(mix(float3(grey), tint, 1 + .55 * worn)) * mix(1.f, .74f + .36f * fract(k.seed * 23.3), worn);
    float glow = s.flight * (1 - shell);
    tint = mix(tint, sqrt(f.tip.rgb), .22 * glow);
    float3 coat = sqrt(mix(f.ground.rgb * 1.1, f.tip.rgb, .15 + .55 * fract(k.seed * 23.3)));
    tint = mix(tint, mix(coat, tint, .22), shell);
    float r = f.cue.w;
    if (!leaves) p = fold(p, f);
    if (r >= 0) {
        // Thrown off all at once, then the air catches them.
        float3 out = normalize(float3(p.x, .35 * (p.y - f.focus.y), p.z) + .55 * (float3(k.seed, fract(k.seed * 13), fract(k.seed * 31)) - .5));
        float q5 = fract(k.seed * 5.3), speed = 1.9 + 3.8 * q5 * q5;
        float go = speed * (1 - exp(-r * .055)) * 1.15;
        float fall = max(0.f, r - 18) / 60;
        p += out * go + float3(.13 * sin(t * 2.1 + 40 * k.seed), .55 * (1 - exp(-r * .05)) - .30 * fall - .10 * fall * fall, .13 * cos(t * 1.7 + 31 * k.seed));
        p.y = max(p.y, hill(p.xz, f) + .012);
        axis = normalize(mix(axis, out, .7) + .8 * float3(sin(t * 3 + 50 * k.seed), sin(t * 2.3 + 20 * k.seed) * .6, cos(t * 2.7 + 70 * k.seed)) * saturate(r / 25));
        tumble = r * (.08 + .16 * k.seed);
        size *= (f.style.x > .5 ? .62f : 1.f) * (1 + .8 * fract(k.seed * 3.9)) * smoothstep(.5f, 1.5f, distance(p, f.eye.xyz)) * (fract(k.seed * 17.7) < .80 ? 1 - smoothstep(8.f + 14 * k.seed, 24.f + 22 * k.seed, r) : 1 - smoothstep(60.f + 150 * k.seed, 110.f + 210 * k.seed, r));
        size *= 1 - smoothstep(.45f, .80f, dot(out, normalize(f.eye.xyz - f.focus.xyz))) * smoothstep(5.f, 13.f, r);
        glow = .85 * exp(-r * .08);
        tint = mix(tint, sqrt(f.tip.rgb), .75 * smoothstep(0.f, 12.f, r));
    } else if (f.mood.w > 0) {
        // Let go. The coat drops like autumn and the old skin is there underneath.
        float d = saturate(f.mood.w * 1.9 - .9 * (1 - h0));
        float3 out = normalize(float3(p.x, .1, p.z) + 1e-4);
        p += out * (.42 * sqrt(d) * (.4 + k.seed)) + .06 * float3(sin(5 * d + 40 * k.seed), 0, cos(5 * d + 30 * k.seed));
        p.y = max(hill(p.xz, f) + .01, p.y - 1.5 * d * d);
        tumble = d * (4 + 9 * k.seed);
        size *= 1 - smoothstep(.72f, 1.f, d);
        glow *= 1 - d;
        shell *= 1 - smoothstep(0.f, .3f, d);
        ruffle += 2 * d;
    }
    float3 side = normalize(cross(n, axis) + 1e-5);
    float ct = cos(tumble), st = sin(tumble);
    float3 up = normalize(cross(axis, side));
    float3 s2 = side * ct + up * st, u2 = up * ct - side * st;
    float v = float(i / 2) / 7, w = float(i % 2) * 2 - 1;
    float bend = kind == 4 ? 0 : .32;
    float lift = r >= 0 ? 0 : mix((.20 + .10 * fract(k.seed * 3.7) + .06 * ruffle) * (1 - smoothstep(0.f, .3f, s.flight)), .10 + .22 * fract(k.seed * 3.7) + .50 * beat, shell);
    float3 q = p + axis * size * (v - .18) + s2 * w * size * breadth(kind, v)
             + u2 * size * (lift * v + bend * (v * v - v) * 1.2 + .10 * abs(w));
    float3 nn = normalize(u2 + s2 * w * .42 - axis * (lift + bend * (2 * v - 1)) * .6);
    return {f.clip * float4(q, 1), q, nn, tint * tint, float2(w * breadth(kind, v), v), float2(glow, fract(k.seed * 9.1)), r >= 0 ? 0 : shell, breadth(kind, v)};
}
// Who is inside, as the light sees it: the old body's points on their way to the new one.
struct Speck { float4 clip [[position]]; float2 uv; };
vertex Speck evoShade(uint i [[vertex_id]], uint j [[instance_id]], device const Mote *motes [[buffer(0)]],
                      constant Frame &f [[buffer(1)]], constant float4x4 *from [[buffer(2)]], constant float4x4 *to [[buffer(3)]]) {
    Mote k = motes[j];
    float3 a = seat((blend(k.j0, k.w0, from) * float4(k.p0, 1)).xyz, f.body[0]);
    float3 b = seat((blend(k.j1, k.w1, to) * float4(k.p1, 1)).xyz, f.body[1]);
    float g = f.cue.y, bulge = sin(M_PI_F * saturate(g));
    // Both stand upright in the middle of the light, whole and as large as there is room.
    float fitA = min(.80f * f.style.y / max(f.body[0].pose.w, .01), 1.05f * f.focus.w / max(f.up.w, .01));
    float fitB = min(.88f * f.style.y / max(f.body[1].pose.w, .01), 1.10f * f.focus.w / max(f.right.w, .01));
    float3 p = mix(a * min(fitA, 1.25f), b * min(fitB, 1.2f), g) + .02 * bulge * float3(sin(40 * k.seed), 0, cos(40 * k.seed));
    p = mix(fold(mix(a, b, g), f), p + float3(0, .04 * f.style.y, 0), smoothstep(.80f, 1.f, f.cue.z));
    float2 q = float2(float(i % 2) * 2 - 1, float(i / 2) * 2 - 1);
    p += (f.right.xyz * q.x + f.up.xyz * q.y) * (.020 + .014 * bulge);
    return {f.clip * float4(p, 1), q};
}
fragment half4 evoSpeck(Speck v [[stage_in]]) {
    if (dot(v.uv, v.uv) > 1) discard_fragment();
    return half4(0, 0, 0, 1);
}
static inline float shadow(float2 q, texture2d<half> inside) {
    constexpr sampler soft(filter::linear, address::clamp_to_edge);
    float s = inside.sample(soft, q).a;
    for (int i = 0; i < 8; ++i) s += inside.sample(soft, q + float2(cos(i * .785), 1.42 * sin(i * .785)) * (i % 2 ? .0035 : .0065)).a;
    return smoothstep(.22f, .78f, s / 9);
}
// Fourteen currents of air wind in towards the body. Light and flakes both travel on them.
static inline float3 current(uint j, float u, constant Frame &f, thread float &taper) {
    float t = f.beat.w, a = hash(float2(j, 7)), b = hash(float2(j, 71));
    float life = fract(t * (.23 + .1 * a) + b);
    float s = life * 1.7 - .55 + u * .5;
    float th = 6.283 * (a + (1.05 + .5 * b) * s) + t * .4;
    float r = mix(1.75f, .62f + .2 * b, saturate(s)) * mix(1.f, f.focus.w / .7, .5f);
    taper = sin(M_PI_F * u) * sin(M_PI_F * life) * smoothstep(-.1f, .1f, s) * smoothstep(1.15f, .9f, s);
    return float3(r * sin(th), .10 + 2.0 * pow(saturate(s), 1.5) + .14 * a, r * cos(th));
}
// Loose flakes that ride the wind long before and long after.
vertex Flake evoDrift(uint i [[vertex_id]], uint j [[instance_id]], constant Frame &f [[buffer(1)]]) {
    float a = hash(float2(j, 17)), b = hash(float2(3, j)), c = hash(float2(j, 91));
    int kind = int(f.style.x + .5);
    float t = f.beat.w;
    float gather = saturate(f.beat.y);
    float age = fract(c + t * (.035 + .05 * b));
    float3 calm = float3(-4 + 8 * fract(a + t * .035), .15 + 1.9 * b + .22 * sin(t * 1.1 + 9 * c), 4.4 * (c - .5) * 2);
    float th = t * (1.1 + .7 * b) + 6.283 * a;
    float r = mix(2.7f, .62f + .3 * a, pow(age, .7f));
    float3 funnel = float3(r * sin(th), .05 + 2.3 * age * age + .15 * b, r * cos(th));
    float3 p = mix(calm, funnel, smoothstep(0.f, 1.f, saturate(gather * 1.6 - .6 * a)));
    float there = sin(M_PI_F * age);
    // Nothing crosses its face while all is still.
    there *= mix(smoothstep(.55f, .8f, length(cross(p - f.eye.xyz, normalize(f.focus.xyz + float3(0, .15, 0) - f.eye.xyz)))), 1.f, saturate(gather * 2));
    if (j >= 220) {
        // These keep to a current, in swarms where the light is, thinning out between.
        uint lane = j % 14;
        float taper, along = fract(a + .21 * b);
        p = current(lane, along, f, taper);
        float swarm = smoothstep(.34f, .70f, noise(float2((along + 7 * lane) * 13, 5)));
        p += (float3(b, c, fract(a * 7.3)) - .5) * mix(.30f, .09f, swarm);
        there = smoothstep(.02f, .4f, taper) * mix(.35f, .85f, swarm) * gather;
    }
    p.y = max(p.y, hill(p.xz, f) + .03);
    float size = f.style.w * (.65 + .8 * a) * there * smoothstep(.8f, 1.7f, distance(p, f.eye.xyz)) * (1 - f.style.z);
    float w1 = t * (1.6 + a) + 20 * b;
    float3 axis = normalize(float3(cos(w1), .5 * sin(w1 * .7), sin(w1)));
    float3 side = normalize(cross(axis, float3(.2, 1, .1)));
    float3 up = cross(side, axis);
    float ct = cos(w1 * 1.7), st = sin(w1 * 1.7);
    float3 s2 = side * ct + up * st, u2 = up * ct - side * st;
    float u = float(i / 2) / 7, w = float(i % 2) * 2 - 1;
    float3 q = p + axis * size * (u - .4) + s2 * w * size * breadth(kind, u) + u2 * size * .38 * (u * u - u);
    return {f.clip * float4(q, 1), q, normalize(u2 + s2 * w * .3), mix(f.tip.rgb, f.second.rgb, c * .35), float2(w * breadth(kind, u), u), float2(.10 + .5 * gather + (j >= 220 ? .3 : 0.), a), 0, breadth(kind, u)};
}
fragment half4 evoLeaf(Flake v [[stage_in]], constant Frame &f [[buffer(1)]], texture2d<half> inside [[texture(1)]]) {
    int kind = int(f.style.x + .5);
    float3 view = normalize(v.p - f.eye.xyz), n = normalize(v.n), l = sun(f);
    if (dot(n, view) > 0) n = -n;
    float x = clamp(v.uv.x / max(v.wide, 1e-4f), -1.f, 1.f), u = v.uv.y; // straight across a tapering blade
    float3 key = normalize(f.right.xyz * -.55 + float3(0, .75, 0) - f.ahead.xyz * .45);
    float3 charge = mix(f.accent.rgb, f.second.rgb, saturate(v.heat.x * (kind == 0 ? .30 : .55) + .25 * v.heat.y));
    float glow = f.mood.z;
    float3 base = v.tint;
    bool inner = dot(v.n, view) > 0;
    float rib = 0, gloss = .05;
    if (kind == 0 || kind == 8) {
        // Midrib, side veins and a lighter half where the blade folds.
        float vein = abs(fract(u * 5 + abs(x) * 1.5) - .5);
        rib = bell(9 * x) + (kind == 0 ? .32 : .55) * bell(vein * 14) * (1 - abs(x));
        base *= x > 0 ? 1.15 : .74;
        // Each blade shades the root of the next one and is thinner, paler at its rim.
        base *= mix(mix(.10f, .40f, saturate(v.heat.x)), 1.16f, smoothstep(.08f, .74f, u));
        base = mix(base, base * 1.5 + f.tip.rgb * .10, smoothstep(.80f, .98f, abs(x)));
    } else if (kind == 1) {
        base = mix(f.accent.rgb, f.second.rgb, smoothstep(.55f, .1f, u + .35 * abs(x)));
        glow = glow * .8 + .75;
    } else if (kind == 2) {
        gloss = .9;
        base = mix(v.tint, f.accent.rgb, .5) * .55;
        float2 c = float2(x * .8, u * 2 - 1.1);
        n = normalize(n + (f.right.xyz * c.x + f.up.xyz * c.y) * .9);
    } else if (kind == 3) { glow = glow * .9 + .22; base = mix(v.tint, f.accent.rgb * (u < .5 ? 1.f : .62f), .72); }
    else if (kind == 4) { base *= u < .5 ? 1.15 : .72; rib = .5 * bell(16 * (u - .5)); }
    else if (kind == 5) { gloss = .8; base = mix(base, float3(.75, .92, 1.0), .6) * (x > 0 ? 1.2 : .75); }
    else if (kind == 6) { base = mix(base, f.accent.rgb, .55); glow = glow + .25 * (1 - u); }
    else if (kind == 7) { base = mix(base, float3(.95, .93, .86), .55); rib = .35; }
    else if (kind == 9) { gloss = .35; rib = .5 * bell(5 * (abs(x) - .9)); base *= .75 + .5 * u; }
    float direct = smoothstep(-.4f, .8f, dot(n, key));
    float through = pow(saturate(dot(view, l) * .5 + .5), 3.f);
    float3 fill = mix(f.night.rgb * 5 + float3(.15, .22, .30), float3(.98, .84, .66), f.mood.x) * (1 - .6 * f.mood.y);
    float3 col = base * (skylight(f) * (.55 + .45 * n.y) + fill * direct * .95 + sunlight(f) * (.35 * saturate(dot(n, l)) + .55 * through));
    col += base * lamp(v.p, f) * 1.6 * saturate(v.heat.x) * (1 - v.shell);
    // Light lives inside the body: it shows through the blades, strongest at their roots.
    float root = 1 - smoothstep(.05f, .85f, u);
    float awake = mix(.16f, 1.f, saturate(v.heat.x * 1.3 + .5 * f.beat.x));
    col += charge * glow * (.30 * root * awake + .34 * rib * awake + (inner ? .10 + .85 * saturate(v.heat.x) : 0.) + (kind == 0 ? .30 : .62) * v.heat.x * (.22 + .8 * rib + .5 * root));
    col += pow(saturate(dot(n, normalize(key - view))), 40.f) * gloss * (fill + sunlight(f));
    float rim = pow(1 - abs(dot(n, view)), 3.f);
    col += rim * (.10 * sunlight(f) + gloss * .4 * skylight(f));
    if (v.shell > .001) {
        // On the wall it is a lantern's shade: light from inside, and in front of the light, somebody.
        float who = shadow(v.clip.xy / f.screen.xy, inside);
        float3 out = normalize(float3(v.p.x, .3 * (v.p.y - f.focus.y), v.p.z));
        float face = saturate(-dot(out, view));
        float light = glow * (.10 + 1.15 * face * face) * (1 - .97 * who);
        float3 shine = mix(f.accent.rgb, f.second.rgb, .15 + .55 * face);
        col *= mix(1.f, .62f - .34f * who * face, v.shell);
        col += v.shell * shine * light * (.10 + .95 * smoothstep(.12f, .85f, u) + .55 * rib) * mix(sqrt(base), float3(1), .18) * (x > 0 ? 1.12 : .80);
    }
    return half4(half3(col), 1);
}

// ---- the bud ----------------------------------------------------------------------------
// Behind the flakes stands a thin skin of light, so that every gap between them glows.
struct Petal { float4 clip [[position]]; float3 p, n; float2 uv; };
vertex Petal evoPetal(uint i [[vertex_id]], uint j [[instance_id]], constant Frame &f [[buffer(1)]]) {
    uint cell = i / 6, k = i % 6;
    uint2 c = uint2(cell % 4, cell / 4) + uint2(k == 1 || k == 3 || k == 4 ? 1 : 0, k == 2 || k == 4 || k == 5 ? 1 : 0);
    float u = float(c.y) / 14, th = 6.2832 * (float(j) + float(c.x) / 4) / 15;
    float3 p = budAt(u, th, f), n = budNormal(u, th, f);
    p -= n * .012;
    return {f.clip * float4(p, 1), p, n, float2(th, u)};
}
fragment half4 evoBud(Petal v [[stage_in]], constant Frame &f [[buffer(1)]], texture2d<half> inside [[texture(1)]]) {
    float ragged = .10 * (noise(float2(v.uv.x * 3, 4)) - .5) + .05 * (noise(float2(v.uv.x * 11, v.uv.y * 20)) - .5);
    if (v.uv.y > wall(f) + ragged - .04) discard_fragment();
    float3 view = normalize(v.p - f.eye.xyz);
    float face = saturate(-dot(normalize(v.n), view)), who = shadow(v.clip.xy / f.screen.xy, inside);
    float fibre = .7 + .6 * noise(float2(v.uv.x * 26, v.uv.y * 9));
    float3 col = f.ground.rgb * skylight(f) * .25;
    col += mix(f.accent.rgb, f.second.rgb, .25 + .6 * face) * f.mood.z * (.5 + 4.2 * face * face) * fibre * (1 - .96 * who);
    return half4(half3(col), 1);
}
fragment half4 evoInside(Surface v [[stage_in]]) { return half4(0, 0, 0, 1); }

// ---- strokes of wind --------------------------------------------------------------------
struct Stroke { float4 clip [[position]]; float2 uv; float3 tint; };
vertex Stroke evoWind(uint i [[vertex_id]], uint j [[instance_id]], constant Frame &f [[buffer(1)]]) {
    float u = float(i / 2) / 48, side = float(i % 2) * 2 - 1, taper;
    float3 p = current(j, u, f, taper);
    // A brush that is pressed and lifted, never a line.
    float press = noise(float2(u * 5 + 9 * j, 3.7 * j));
    p.y += side * taper * (.03 + .13 * press * press);
    taper *= smoothstep(.7f, 1.8f, distance(p, f.eye.xyz));
    return {f.clip * float4(p, 1), float2(u + 7 * j, side), mix(f.accent.rgb, f.second.rgb, .35 + .4 * press) * taper * smoothstep(.22f, .62f, press) * saturate(f.beat.y)};
}
fragment half4 evoStroke(Stroke v [[stage_in]]) {
    float broken = smoothstep(.40f, .72f, noise(float2(v.uv.x * 13, 5)));
    float hair = noise(float2(v.uv.x * 34, v.uv.y * 2.6 + 9));
    return half4(half3(v.tint * bell(1.6 * v.uv.y) * broken * smoothstep(.25f, .9f, hair) * .10), 0);
}

// ---- lens -------------------------------------------------------------------------------
fragment half4 evoBright(Point v [[stage_in]], constant Frame &f [[buffer(1)]], texture2d<half> image [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 q = v.p * float2(.5, -.5) + .5, d = 1 / float2(image.get_width(), image.get_height());
    half3 c = 0;
    for (int x = -1; x <= 1; x += 2) for (int y = -1; y <= 1; y += 2) c += min(image.sample(s, q + d * float2(x, y)).rgb, 6.h);
    c *= .25h;
    half k = max(max(c.r, c.g), c.b);
    return half4(c * smoothstep(.85h, 1.7h, k), 1);
}
fragment half4 evoBlur(Point v [[stage_in]], constant float2 &d [[buffer(0)]], texture2d<half> image [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 q = v.p * float2(.5, -.5) + .5;
    half3 c = image.sample(s, q).rgb * .227h;
    c += (image.sample(s, q + d * 1.385).rgb + image.sample(s, q - d * 1.385).rgb) * .316h;
    c += (image.sample(s, q + d * 3.231).rgb + image.sample(s, q - d * 3.231).rgb) * .070h;
    return half4(c, 1);
}
fragment half4 evoLens(Point v [[stage_in]], constant Frame &f [[buffer(1)]], texture2d<half> image [[texture(0)]],
                       texture2d<half> tight [[texture(1)]], texture2d<half> wide [[texture(2)]],
                       texture2d<half> inside [[texture(3)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 aspect = float2(f.screen.x / f.screen.y, 1);
    float4 c4 = f.clip * float4(f.focus.xyz, 1);
    float2 middle = c4.xy / c4.w;
    float unit = f.lens.w / c4.w;            // one world unit in clip height at the body
    float2 p = v.p, off = 0;
    float shine = 0;
    for (int i = 0; i < 4; ++i) {
        // A sphere of pressed air. Its skin bends whatever is behind it.
        float2 d = (p - middle) * aspect;
        float r = length(d), R = f.rings[i].x * unit, w = max(.02f, f.rings[i].w * unit * .55);
        float x = (r - R) / w;
        float ridge = exp(-x * x * 1.6);
        off -= d / max(r, .001) / aspect * ridge * x * f.rings[i].y * w * .85;
        shine += f.rings[i].y * (exp(-pow(x - .7, 2) * 5) - .7 * exp(-pow(x + .7, 2) * 5));
    }
    p += off;
    float2 q = p * float2(.5, -.5) + .5;
    float3 c = float3(image.sample(s, q).rgb);
    float2 fringe = off * float2(.5, -.5) * .16;
    if (dot(off, off) > 1e-7) { c.r = image.sample(s, q + fringe).r; c.b = image.sample(s, q - fringe).b; }
    c *= 1 + .16 * shine;
    c += float3(tight.sample(s, q).rgb) * .42 + float3(wide.sample(s, q).rgb) * .40;
    c *= f.screen.z;
    // Filmic shoulder that leaves the middle of the paint alone.
    c = c * (1 + c * .16) / (1 + c * .62);
    float2 e = v.p * float2(.62, .72);
    c *= 1 - f.screen.w * smoothstep(.25f, 1.35f, dot(e, e));
    if (f.beat.z > 0) {
        // One drawn frame at the burst: ink, paper and lines that shoot out of the middle.
        float2 d = (v.p - middle) * aspect;
        float a = atan2(d.y, d.x), r = length(d);
        float lum = dot(c, float3(.3, .55, .15));
        float line = noise(float2(a * 26, 2 + f.beat.z)) * .6 + noise(float2(a * 71, 7)) * .4;
        float cut = smoothstep(.50f, .54f, line + .30 * smoothstep(.25f, 1.5f, r) - .22 * smoothstep(.8f, .2f, r));
        float mask = smoothstep(.4f, .6f, float(inside.sample(s, q).a));
        float paper = max(step(.62f, lum) * step(.5f, r), max(cut, 1 - smoothstep(.55f, .62f, r + .10 * noise(float2(a * 9, 3)))));
        paper *= 1 - mask;
        float3 ink = f.night.rgb * .35, page = mix(float3(1, .965, .86), f.second.rgb, .18);
        if (f.beat.z > 1.5) paper = 1 - paper;
        c = mix(ink, page, paper);
    }
    c += (hash(v.clip.xy + fract(f.eye.w) * 91) - .5) / 255;
    return half4(half3(c), 1);
}
