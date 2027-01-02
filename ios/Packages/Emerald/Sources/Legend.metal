#include <metal_stdlib>
using namespace metal;
#include "LegendLight.h"
// The storm of Sootopolis: its sea, rock, creatures, clouds and light. See LegendStage.swift.
// One unit is a tile of the town. Everything stands where the town stands.

struct Legend {
    float4x4 clip, back;
    float4 eye;        // w seconds
    float4 size;       // of the picture, and one over it
    float4 sea;        // height of the waves, radius of the calm disc, mean level, dawn 0..1
    float4 basin;      // centre x, z, radii
    float4 rings[4];   // on the water: x, z, radius, height
    float4 hole;       // in the clouds: x, z, radius, strength of the light through it
    float4 deck;       // of the clouds: lower side, upper side, cover, 1 seen from above
    float4 bolt;       // a discharge: where, strength
    float4 lava;       // where, strength
    float4 air;        // flash, rain, mist, wind
    float4 sun;        // direction, strength (over the clouds, and after the storm)
    float4 mass[3];    // Groudon, Kyogre, Rayquaza: where they touch the water, reach
    float4 steam[4];   // where, size with strength in its fraction: floor(w)/4 tiles, fract(w)
    float4 waves[6];   // direction x, z, waves a tile, height
    float4 lens[2];    // two rings of air: u, v, radius, strength
    float4 screen;     // speed lines, two inks, radial blur, vignette
    float4 from;       // u, v they run from, beat, aspect
    float4 flash;      // colour, amount
    float4 grade;      // colour, amount
};
constexpr sampler legendWrap(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(16));
constexpr sampler legendNear(filter::nearest, address::clamp_to_edge);
constexpr sampler legendClamp(filter::linear, mip_filter::linear, address::clamp_to_edge);
static float lgHash(float2 p) { p=fract(p*float2(.1031f,.1030f)); p+=dot(p,p.yx+33.33f); return fract((p.x+p.y)*p.x*7.13f); }
static float lgHash1(float n) { return fract(sin(n*127.1f+3.7f)*43758.5453f); }
static float lgWobble(float x) { float i=floor(x),t=x-i; t=t*t*(3-2*t); return mix(lgHash1(i),lgHash1(i+1),t); }

// ---- patterns, worked out once -------------------------------------------------
// The sheet is the one of Surf (Surf.metal): r broad noise, g fine, b walls of foam cells, a small ones.
static float lgCell(int2 c, int n, float k) { c=((c%n)+n)%n; return fract(sin(dot(float2(c),float2(127.1f,311.7f))+k*17.3f)*43758.5453f); }
static float lgWrap(float2 p, int n, float k) {
    int2 c=int2(floor(p)); float2 t=p-floor(p); t=t*t*(3-2*t);
    return mix(mix(lgCell(c,n,k),lgCell(c+int2(1,0),n,k),t.x),mix(lgCell(c+int2(0,1),n,k),lgCell(c+int2(1,1),n,k),t.x),t.y);
}
static float lgLace(float2 p, int n, float k) {
    int2 c=int2(floor(p)); float2 t=p-floor(p); float a=9, b=9;
    for(int y=-1;y<=1;++y) for(int x=-1;x<=1;++x) {
        int2 o=int2(x,y); float2 h=float2(lgCell(c+o,n,k),lgCell(c+o,n,k+5));
        float d=length(float2(o)+.1f+.8f*h-t);
        if(d<a){ b=a; a=d; } else b=min(b,d);
    }
    return b-a;
}
kernel void legendSheet(texture2d<float,access::write> out [[texture(0)]], uint2 at [[thread_position_in_grid]]) {
    float2 u=(float2(at)+.5f)/float2(out.get_width(),out.get_height());
    float broad=0, w=.5f;
    for(int i=0,n=6;i<4;++i,n*=2,w*=.5f) broad+=w*lgWrap(u*n,n,float(i));
    float fine=.5f*lgWrap(u*24,24,9)+.3f*lgWrap(u*48,48,10)+.2f*lgWrap(u*96,96,11);
    float2 bend=.11f*float2(lgWrap(u*7,7,12),lgWrap(u*7,7,13))+.045f*float2(lgWrap(u*19,19,14),lgWrap(u*19,19,15))+.018f*float2(lgWrap(u*43,43,16),lgWrap(u*43,43,17));
    float lace=1-saturate(lgLace((u+bend)*9,9,1)*1.6f), small=1-saturate(lgLace((u+bend*.6f)*22,22,2)*1.6f);
    out.write(float4(broad*1.07f,fine,lace,small),at);
}
static float lgCell3(int3 c, int n, float k) { c=((c%n)+n)%n; return fract(sin(dot(float3(c),float3(127.1f,311.7f,74.7f))+k*17.3f)*43758.5453f); }
static float lgNoise3(float3 p, int n, float k) {
    int3 c=int3(floor(p)); float3 t=p-floor(p); t=t*t*(3-2*t);
    float r=0;
    for(int i=0;i<8;i++){ int3 o=int3(i&1,(i>>1)&1,i>>2); float3 w=mix(1-t,t,float3(o)); r+=w.x*w.y*w.z*lgCell3(c+o,n,k); }
    return r;
}
static float lgBalls3(float3 p, int n, float k) {
    int3 c=int3(floor(p)); float3 t=p-floor(p); float a=9;
    for(int z=-1;z<=1;z++) for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++) {
        int3 o=int3(x,y,z); float3 h=float3(lgCell3(c+o,n,k),lgCell3(c+o,n,k+3),lgCell3(c+o,n,k+7));
        a=min(a,length_squared(float3(o)+h-t));
    }
    return 1-saturate(sqrt(a));
}
// r billows, g smaller billows, b smooth noise, a fine billows
kernel void legendSmoke(texture3d<float,access::write> out [[texture(0)]], uint3 at [[thread_position_in_grid]]) {
    float3 u=(float3(at)+.5f)/float3(out.get_width());
    float soft=.55f*lgNoise3(u*4,4,1)+.3f*lgNoise3(u*8,8,2)+.15f*lgNoise3(u*16,16,3);
    float big=.6f*lgBalls3(u*4,4,4)+.27f*lgBalls3(u*8,8,5)+.13f*lgBalls3(u*16,16,6);
    float mid=.65f*lgBalls3(u*8,8,7)+.35f*lgBalls3(u*16,16,8);
    float tiny=.6f*lgBalls3(u*16,16,9)+.4f*lgBalls3(u*28,28,10);
    out.write(float4(saturate(.45f*soft+.75f*big-.1f),mid,soft,tiny),at);
}

// ---- the sea ---------------------------------------------------------------------
// The same sum as Swell in LegendScript.swift: keep them alike, the camera floats on it.
static float seaShare(float2 p, constant Legend &f) { return 1-smoothstep(.70f,1.10f,length((p-f.basin.xy)/f.basin.zw)); }
static float seaHeight(float2 p, constant Legend &f, thread float2 &slope, thread float &lift) {
    float share=seaShare(p,f), r=length(p-f.hole.xy);
    float calm=1-.94f*(1-smoothstep(f.sea.y-3.5f,f.sea.y,r))*step(.01f,f.sea.y);
    float h=0; slope=0; float t=f.eye.w;
    for(int i=0;i<6;i++){
        float4 w=f.waves[i]; float2 d=w.xy; float k=w.z;
        float cross=dot(p,float2(-d.y,d.x));
        float a=k*dot(p,d)-sqrt(4.2f*k)*t+i*2.1f+.7f*sin(.23f*cross+.31f*t+i);
        float e=exp(1.35f*(sin(a)-1));
        h+=w.w*(2*e-.78f);
        float g=w.w*2*1.35f*e*cos(a);
        slope+=g*(k*d+.7f*.23f*cos(.23f*cross+.31f*t+i)*float2(-d.y,d.x));
    }
    float m=f.sea.x*calm*share;
    lift=h*calm;
    h*=m; slope*=m;
    for(int i=0;i<4;i++) if(f.rings[i].w!=0){
        float2 d=p-f.rings[i].xy; float q=length(d), x=(q-f.rings[i].z)/(.55f+.09f*f.rings[i].z), e=exp(-x*x);
        float a=f.rings[i].w*share;
        h+=a*e*(1-.55f*x);
        slope+=d/max(q,.01f)*(a*e*(-2*x*(1-.55f*x)-.55f)/(.55f+.09f*f.rings[i].z));
    }
    return h+f.sea.z*share+.012f;
}
struct SeaOut { float4 clip [[position]]; float3 p; float lift; };
vertex SeaOut legendSea(uint id [[vertex_id]], constant Legend &f [[buffer(0)]], constant uint2 &grid [[buffer(1)]]) {
    float2 u=float2(id%(grid.x+1),id/(grid.x+1))/float2(grid)*2-1;
    float2 p=f.basin.xy+u*f.basin.zw*1.14f, s; float lift;
    float h=seaHeight(p,f,s,lift);
    // Crests are pulled together, troughs are drawn wide.
    float2 q=p-s*.42f*f.sea.x;
    SeaOut o; o.p=float3(q.x,h,q.y); o.lift=lift; o.clip=f.clip*float4(o.p,1);
    return o;
}
static float3 legendSky(float3 d, constant Legend &f) { return legendHeaven(d,f.deck.w,f.sea.w,f.air.x,f.sun); }
static float3 legendFog(float3 c, float3 p, constant Legend &f) {
    return legendDistance(c,p,f.eye.xyz,f.deck.w,f.sea.w,f.air.x,f.air.z,f.sun);
}
fragment half4 legendWater(SeaOut in [[stage_in]], constant Legend &f [[buffer(0)]], texture2d<float> sheet [[texture(0)]]) {
    float2 s; float lift; seaHeight(in.p.xz,f,s,lift); float share=seaShare(in.p.xz,f);
    float3 to=f.eye.xyz-in.p; float range=length(to); float3 V=to/range;
    float t=f.eye.w; float2 p=in.p.xz;
    float close=exp2(-range*.07f), calm=1-smoothstep(f.sea.y-3.5f,f.sea.y,length(p-f.hole.xy))*1.f;
    calm*=step(.01f,f.sea.y);
    float rough=mix(1.f,.16f,calm)*mix(.35f,1.f,saturate(f.sea.x));
    // Wind on the skin: two drifting sheets.
    float2 wind=normalize(float2(.8f,.45f));
    float2 a=p*.17f+wind*t*.05f, b=p.yx*.41f-wind*t*.09f;
    float e=.006f;
    float2 g=float2(sheet.sample(legendWrap,a+float2(e,0)).r-sheet.sample(legendWrap,a-float2(e,0)).r,
                    sheet.sample(legendWrap,a+float2(0,e)).r-sheet.sample(legendWrap,a-float2(0,e)).r)*1.9f
            +float2(sheet.sample(legendWrap,b+float2(0,e)).g-sheet.sample(legendWrap,b-float2(0,e)).g,
                    sheet.sample(legendWrap,b+float2(e,0)).g-sheet.sample(legendWrap,b-float2(e,0)).g)*1.3f*close;
    float3 big=normalize(float3(-s.x,1,-s.y)), n=normalize(float3(-s.x-g.x*rough,1,-s.y-g.y*rough));
    if(dot(n,V)<.03f) n=normalize(n+V*(.05f-dot(n,V)));
    // The body of the water, in broad painted steps from the trough to the crest.
    float paint=sheet.sample(legendWrap,p*.055f+wind*t*.012f).r-.5f;
    float level=saturate(.42f+.42f*lift*f.sea.x+.30f*paint);
    float w=fwidth(level)*1.4f+.03f;
    float3 deep=float3(.002f,.020f,.048f), mid=float3(.006f,.070f,.108f), high=float3(.016f,.205f,.215f);
    float3 c=mix(deep,mid,smoothstep(.34f-w,.40f+w,level)); c=mix(c,high,smoothstep(.62f-w,.72f+w,level)*.85f);
    c=mix(c,float3(.012f,.22f,.30f),.55f*f.sea.w);
    float bright=.30f+.9f*f.air.x+.55f*f.hole.w+1.1f*f.sea.w;
    c*=.55f+bright;
    // Thin crests let the light behind them through.
    float thin=smoothstep(.55f,1.15f,lift*f.sea.x+.25f*paint)*(1-saturate(dot(big,V))*.55f);
    c+=float3(.03f,.50f,.42f)*thin*(.16f+.9f*f.air.x+.6f*f.hole.w+.3f*f.sea.w);
    float fres=.03f+.80f*pow(1-saturate(dot(n,V)),4.2f);
    float3 R=reflect(-V,n); R.y=abs(R.y);
    float3 sky=legendSky(R,f);
    // The light in the clouds and the opening lie on the water as paths.
    if(f.hole.w>0){
        float2 up=in.p.xz+R.xz/max(R.y,.05f)*(f.deck.x-in.p.y);
        float o=1-smoothstep(f.hole.z*.55f,f.hole.z*1.7f,length(up-f.hole.xy));
        sky+=mix(float3(.72f,1.05f,.80f),float3(1.1f,.92f,.62f),saturate(f.sea.w*6.f))*o*f.hole.w*1.25f;
    }
    c=mix(c,sky,fres*mix(1.f,.94f,calm));
    // Mirrors of the glowing rock and of the discharge.
    float3 L=f.lava.xyz-in.p; float ld=length(L); L/=ld;
    float path=pow(saturate(dot(R,normalize(float3(L.x,max(L.y,.02f),L.z)))),14.f);
    c+=float3(1.f,.22f,.03f)*f.lava.w*(path*1.5f+.20f/(1+.16f*ld*ld));
    float3 B=normalize(f.bolt.xyz-in.p);
    c+=float3(.55f,.72f,1.f)*f.bolt.w*(.9f*pow(saturate(dot(R,B)),24.f)+.10f*saturate(dot(n,B)));
    float3 H=normalize(V+f.sun.xyz);
    c+=float3(1.2f,1.05f,.75f)*f.sun.w*smoothstep(.25f,.6f,pow(saturate(dot(n,H)),160.f));
    if(f.hole.w>0){
        float d=length(p-f.hole.xy);
        float lit=1-smoothstep(f.hole.z*.55f,f.hole.z*1.05f,d+2.4f*paint);
        c+=float3(.10f,.42f,.30f)*lit*f.hole.w*(.55f+.8f*saturate(n.y*.5f+paint));
    }
    // Foam: lace torn off the crests and left lying behind them, boiling round bodies.
    float crest=smoothstep(.42f,1.25f,lift)*saturate(f.sea.x*1.25f)*(1-calm);
    float steep=saturate(length(s)*1.1f-.35f);
    float boil=0;
    for(int i=0;i<3;i++) if(f.mass[i].w>0){ float d=length(p-f.mass[i].xz)-f.mass[i].w; boil=max(boil,exp(-max(d,0.f)*max(d,0.f)*.9f)*step(-9.f,d)); }
    for(int i=0;i<4;i++) if(f.rings[i].w>0){ float x=(length(p-f.rings[i].xy)-f.rings[i].z)/(.7f+.08f*f.rings[i].z);
        boil=max(boil,saturate(f.rings[i].w*1.4f)*(exp(-x*x)+.42f*exp(-max(-x,0.f)*.6f)*step(x,0.f))); }
    float2 drag=wind*t*.10f;
    float4 l1=sheet.sample(legendWrap,p*.115f+drag*.4f+s*.03f), l2=sheet.sample(legendWrap,p*.31f+drag+s*.05f);
    float froth=mix(.45f,sheet.sample(legendWrap,p*1.05f+drag*2).a,close);
    float torn=smoothstep(.38f,.62f,sheet.sample(legendWrap,p*float2(.05f,.09f)+drag*.3f).r);
    float cover=saturate(1.05f*crest*(.45f+.75f*torn)+.35f*steep*torn*rough+1.05f*boil+.16f*torn*rough*f.sea.x);
    float wide=cover*(.55f+.9f*(l2.r-.2f)), thinly=saturate(cover*1.15f-.15f);
    float e1=l1.b+.30f*(froth-.45f), e2=mix(l2.a,l2.b,.4f);
    float s1=clamp(fwidth(e1)*1.3f,.02f,.3f), s2=clamp(fwidth(e2)*1.3f,.03f,.35f);
    float foam=max(smoothstep(1-wide-s1*.5f,1-wide+s1*.5f,e1),.85f*smoothstep(1-thinly*.6f-s2*.5f,1-thinly*.6f+s2*.5f,e2));
    foam*=smoothstep(.06f,.24f,cover);
    float shade=saturate(.55f+.45f*dot(big,normalize(float3(.3f,.8f,.4f)))+.5f*(l1.b-.5f));
    // Thick foam is a landscape of its own: heaps, hollows, and the light from one side.
    float2 hf=float2(sheet.sample(legendWrap,p*.23f+drag*.5f+float2(.012f,.006f)).r-sheet.sample(legendWrap,p*.23f+drag*.5f).r,sheet.sample(legendWrap,p*.9f+drag+float2(.012f,.006f)).g-sheet.sample(legendWrap,p*.9f+drag).g);
    shade=saturate(shade*.80f+4.2f*hf.x+1.6f*hf.y*close+.30f*(froth-.5f)*close);
    float3 white=mix(float3(.085f,.20f,.27f),float3(.60f,.75f,.78f),shade)*(.62f+1.1f*f.air.x+.75f*f.hole.w+.9f*f.sea.w);
    white+=float3(1.f,.25f,.05f)*f.lava.w*.55f/(1+.10f*ld*ld);
    c=mix(c,white,foam*.95f);
    c=legendFog(c,in.p,f);
    float alpha=smoothstep(.0f,.10f,share)*f.mass[2].x;
    c=min(c,.68f)+.32f*(1-exp(-max(c-.68f,0.f)/.32f));
    return half4(half3(c*alpha),half(alpha));
}

// ---- light on solid things -----------------------------------------------------
static float3 legendLit(float3 paint, float3 p, float3 n, constant Legend &f, float wet, float grip) {
    float3 V=normalize(f.eye.xyz-p);
    // Two planes of tone with a soft brush edge, as in a gouache, then the lamps.
    float key=dot(n,normalize(float3(-.35f,.8f,.45f)));
    float3 cool=mix(float3(.17f,.25f,.35f),float3(.46f,.55f,.56f),smoothstep(-.12f,.30f,key));
    cool=mix(cool,mix(float3(.46f,.52f,.60f),float3(1.05f,1.f,.88f),smoothstep(-.10f,.25f,dot(n,f.sun.xyz))),max(f.sea.w,.85f*f.deck.w));
    float3 c=paint*cool*(1+1.0f*f.air.x);
    if(f.hole.w>0){
        float d=length(p.xz-f.hole.xy), in=1-smoothstep(f.hole.z*.6f,f.hole.z*1.8f,d);
        c+=paint*float3(.62f,1.10f,.78f)*f.hole.w*in*(.10f+1.05f*smoothstep(.05f,.45f,n.y));
    }
    float3 L=f.lava.xyz-p; float ld=length(L); L/=max(ld,.01f);
    c+=(paint+.05f)*float3(1.6f,.40f,.06f)*f.lava.w*smoothstep(-.25f,.55f,dot(n,L))*1.9f/(1+.20f*ld*ld);
    float3 B=normalize(f.bolt.xyz-p); float edge=1-saturate(dot(n,V));
    c+=(paint*.8f+.10f)*float3(.62f,.80f,1.15f)*f.bolt.w*smoothstep(.05f,.35f,dot(n,B));
    // A rim from the brighter sky behind.
    float rim=smoothstep(.62f,.86f,edge)*saturate(.45f+.7f*n.y);
    c+=rim*(paint+.12f)*(float3(.24f,.42f,.50f)*(.7f+2.2f*f.bolt.w+f.air.x)+float3(.35f,.9f,.55f)*f.hole.w*.9f);
    float3 H=normalize(V+normalize(float3(-.3f,.8f,.5f)));
    c+=wet*smoothstep(.30f,.55f,pow(saturate(dot(n,H)),40.f))*float3(.35f,.46f,.50f)*(.6f+f.air.x+f.bolt.w+f.hole.w);
    return c*(1-.45f*grip);
}
struct BodyVertex { packed_short3 position; packed_short2 uv; uchar nx,ny,nz,wind; uchar r,g,b,tree; ushort base; };
struct BodySkin { uchar4 indices, weights; };
struct BodyOut { float4 clip [[position]]; float3 p, n, own; float2 uv; };
struct Body { float4x4 place; float4 kind; };  // kind: 0 Groudon 1 Kyogre 2 Rayquaza, glow, clearness, seed
vertex BodyOut legendBody(uint id [[vertex_id]], const device BodyVertex *mesh [[buffer(0)]], const device BodySkin *skin [[buffer(1)]],
                          constant Legend &f [[buffer(2)]], constant Body &b [[buffer(3)]], constant float4x4 *bones [[buffer(4)]]) {
    BodyVertex a=mesh[id]; BodySkin s=skin[id];
    float3 p=float3(short3(a.position))/768.f, n=float3(a.nx,a.ny,a.nz)-128;
    float4 w=float4(s.weights); w/=dot(w,float4(1));
    float4x4 m=bones[s.indices.x]*w.x+bones[s.indices.y]*w.y+bones[s.indices.z]*w.z+bones[s.indices.w]*w.w;
    float4 q=b.place*(m*float4(p,1));
    BodyOut o; o.p=q.xyz; o.own=p; o.n=(b.place*(m*float4(n,0))).xyz; o.uv=float2(short2(a.uv))/1024.f; o.clip=f.clip*q;
    return o;
}
fragment half4 legendSkin(BodyOut in [[stage_in]], bool front [[front_facing]], constant Legend &f [[buffer(2)]], constant Body &b [[buffer(3)]],
                          texture2d<float> map [[texture(0)]], texture2d<float> sheet [[texture(1)]]) {
    float3 paint=map.sample(legendWrap,in.uv,bias(-.5f)).rgb, n=normalize(in.n);
    if(dot(n,f.eye.xyz-in.p)<0 && !front) n=-n;
    float wet=1, close=smoothstep(22.f,6.f,length(f.eye.xyz-in.p)), groove=0;
    if(b.kind.x>1.5f){
        // Scales: rows laid over each other from the head back, in the body’s own measure.
        float green=smoothstep(.02f,.12f,paint.g-max(paint.r,paint.b));
        float3 q=in.own*float3(38,38,38), m=abs(normalize(cross(dfdx(in.own),dfdy(in.own))+1e-9f));
        float2 s=m.y>m.x&&m.y>m.z ? q.xz : m.x>m.z ? q.zy.yx : q.xy;
        s.x+=.5f*(int(floor(s.y))&1); float2 cell=floor(s), g=fract(s)-float2(.5f,0);
        float arc=length(g*float2(1.f,.86f)); float edge=smoothstep(.56f,.66f,arc)+smoothstep(.10f,.0f,g.y)*.0f;
        float aa=saturate(1.5f-2.2f*max(fwidth(s.x),fwidth(s.y)));
        float4 big=sheet.sample(legendWrap,s*.021f);
        float tone=.80f+.18f*lgHash(cell+7)+.16f*(.5f-g.y)+.34f*(big.r-.35f);
        groove=edge*green*close*aa;
        paint*=mix(1.f,tone,green*close*aa); paint*=1-.34f*groove;
        n=normalize(n+(.30f*(1-edge))*green*close*aa*(b.place[1].xyz/length(b.place[1].xyz)*(g.y-.4f)+b.place[0].xyz/length(b.place[0].xyz)*g.x));
        // The mouth: wet, ribbed, dark towards the throat.
        float flesh=smoothstep(.10f,.30f,paint.r-paint.g)*smoothstep(.12f,.02f,abs(paint.g-paint.b))*step(.12f,paint.g);
        float rib=sheet.sample(legendWrap,in.own.xz*float2(6,1.3f)).g;
        paint=mix(paint,paint*float3(.62f,.34f,.36f)*(.55f+.9f*rib),flesh);
        wet=mix(.75f,.25f,flesh);
    } else if(b.kind.x<.5f){
        // Hide like cooled rock: chipped tone and fine cracks.
        float3 m=abs(normalize(n)); float2 s=m.y>.6f ? in.own.xz : float2(in.own.x+in.own.z,in.own.y);
        float4 g=sheet.sample(legendWrap,s*.55f); float red=smoothstep(.05f,.2f,paint.r-paint.b);
        paint*=mix(1.f,.74f+.50f*g.r,red*close); paint*=1-.45f*red*close*smoothstep(.86f,.97f,g.b); wet=.7f;
    } else {
        // Wet hide, faintly streaked along the body.
        float4 g=sheet.sample(legendWrap,in.own.xz*float2(.9f,.22f)+in.own.y*.3f);
        paint*=mix(1.f,.80f+.40f*g.g,close); wet=1.5f;
    }
    float3 c=legendLit(paint,in.p,n,f,wet,groove*.4f);
    if(b.kind.x<.5f){
        // The furrows of its plates burn from inside.
        float dark=1-smoothstep(.05f,.14f,max3(paint.r,paint.g,paint.b));
        float vein=1.5f*dark*(.55f+.45f*sin(in.own.y*5-f.eye.w*2.4f+3*in.own.z));
        c+=float3(1.8f,.36f,.04f)*b.kind.y*vein;
    } else if(b.kind.x<1.5f){
        float red=saturate((paint.r-max(paint.g,paint.b))*2.2f);
        c+=float3(1.3f,.10f,.07f)*red*b.kind.y*(.6f+.4f*sin(f.eye.w*2.f+in.own.z*3));
    } else {
        float gold=saturate((min(paint.r,paint.g)-paint.b)*2.0f-.25f)*step(paint.g*.62f,paint.r);
        c+=float3(1.45f,1.05f,.16f)*gold*b.kind.y*(.62f+.38f*sin(f.eye.w*3.f-in.own.z*2));
        float3 V=normalize(f.eye.xyz-in.p); float rim=smoothstep(.55f,.95f,1-saturate(dot(n,V)));
        c+=rim*mix(float3(.20f,.75f,.45f),float3(1.0f,.62f,.30f),f.deck.w)*(.35f+.65f*saturate(n.y+.3f))*max(f.hole.w*.9f,f.deck.w);
    }
    c=legendFog(c,in.p,f);
    c=min(c,.68f)+.32f*(1-exp(-max(c-.68f,0.f)/.32f));
    return half4(half3(c),1);
}

// ---- the rock that Groudon raises ------------------------------------------------
struct RockVertex { packed_float3 p; float heat; packed_float3 n; float seed; packed_float3 cell; float delay; };
struct RockOut { float4 clip [[position]]; float3 p, n; float heat, seed; float3 own; };
vertex RockOut legendRock(uint id [[vertex_id]], const device RockVertex *mesh [[buffer(0)]], constant Legend &f [[buffer(2)]], constant float4 &rise [[buffer(3)]]) {
    RockVertex v=mesh[id];
    float u=saturate((rise.w-v.delay*.62f)/.38f), k=1-pow(1-u,3.f); k+=.16f*sin(u*3.14159f)*(1-u);
    float a=(1-k)*(.5f*lgHash1(v.seed*91)-.25f)*2;
    float3 c=float3(v.cell), q=float3(v.p)-c;
    float2x2 r=float2x2(cos(a),sin(a),-sin(a),cos(a)); q.xy=r*q.xy;
    float3 n=float3(v.n); n.xy=r*n.xy;
    float3 p=c+q; p.y-=(1-k)*(c.y+2.6f);
    RockOut o; o.p=p+rise.xyz; o.n=n; o.heat=v.heat; o.seed=v.seed; o.own=float3(v.p); o.clip=f.clip*float4(o.p,1);
    return o;
}
fragment half4 legendStone(RockOut in [[stage_in]], constant Legend &f [[buffer(2)]], constant float4 &rise [[buffer(3)]], texture2d<float> sheet [[texture(1)]]) {
    float3 n=normalize(in.n), w=abs(n); w/=w.x+w.y+w.z;
    float2 u=w.y>.6f ? in.own.xz : float2(in.own.x+in.own.z,in.own.y);
    float4 a=sheet.sample(legendWrap,u*.21f+in.seed), b=sheet.sample(legendWrap,u*.63f+in.seed*3);
    float chip=smoothstep(.40f,.56f,a.r)*.5f+smoothstep(.42f,.6f,b.r)*.5f;
    float3 paint=mix(float3(.038f,.040f,.056f),float3(.135f,.125f,.130f),chip)*(.75f+.5f*lgHash1(in.seed*37));
    float3 c=legendLit(paint,in.p,normalize(n+.35f*(float3(b.g,a.g,b.r)-.5f)),f,1.6f*w.y+.4f,0);
    float crack=smoothstep(.90f,.985f,a.b);
    float hot=saturate(in.heat*1.25f-.32f*b.r)+crack*.55f*saturate(1.2f-in.heat)*w.y;
    hot*=.75f+.35f*sin(f.eye.w*1.7f+in.seed*20+in.own.y*2);
    float3 lava=mix(float3(.55f,.018f,.004f),float3(1.5f,.30f,.03f),smoothstep(.25f,.55f,hot)); lava=mix(lava,float3(2.0f,1.15f,.30f),smoothstep(.72f,.9f,hot));
    c=mix(c,lava,smoothstep(.16f,.26f,hot)*saturate(f.lava.w*1.2f));
    c=legendFog(c,in.p,f);
    c=min(c,.68f)+.32f*(1-exp(-max(c-.68f,0.f)/.32f));
    return half4(half3(c),0);
}

// ---- sky, ribbons and flying things -----------------------------------------------
struct PaneOut { float4 clip [[position]]; float2 uv; };
vertex PaneOut legendPane(uint id [[vertex_id]]) {
    float2 uv=float2((id<<1)&2,id&2);
    return {float4(uv*float2(2,-2)+float2(-1,1),1,1),uv};
}
fragment half4 legendDome(PaneOut in [[stage_in]], constant Legend &f [[buffer(0)]]) {
    float4 q=f.back*float4(in.uv.x*2-1,1-in.uv.y*2,.9f,1);
    float3 d=normalize(q.xyz/q.w-f.eye.xyz), c=legendSky(d,f);
    // Between the clouds one looks up into the light it falls out of.
    if(f.hole.w>0 && f.deck.w<.5f) c=mix(c,mix(float3(.10f,.34f,.30f),float3(.84f,.92f,.64f),smoothstep(.45f,.98f,d.y)),smoothstep(4.f,12.f,f.eye.y)*smoothstep(-.3f,.5f,d.y)*(1-f.sea.w));
    // The clear sky behind the storm, seen through the opening.
    if(f.deck.w<.5f && f.sea.w>.1f && f.hole.w>0){
        float s=saturate(dot(d,f.sun.xyz));
        float3 blue=mix(float3(.040f,.26f,.52f),float3(.008f,.085f,.29f),smoothstep(.98f,.55f,s));
        blue+=f.sun.w*(float3(1.f,.66f,.26f)*(.55f*pow(s,26.f)+.9f*pow(s,190.f))+2*pow(s,900.f));
        c=mix(c,blue,smoothstep(.35f,.75f,d.y));
    }
    return half4(half3(min(c,1.f)),0);
}
struct RibbonVertex { packed_float3 p; float side; float4 color; };
struct RibbonOut { float4 clip [[position]]; float side; float4 color; };
vertex RibbonOut legendRibbon(uint id [[vertex_id]], const device RibbonVertex *v [[buffer(0)]], constant Legend &f [[buffer(2)]]) {
    return {f.clip*float4(float3(v[id].p),1),v[id].side,v[id].color};
}
fragment half4 legendGlow(RibbonOut in [[stage_in]]) {
    float a=1-abs(in.side), core=smoothstep(.62f,.80f,a);
    return half4(half3(mix(in.color.rgb*a*a*.55f,float3(1.0f,1.f,1.f),core)*in.color.a),0);
}
// Emitters: where, age in seconds; way they are thrown, kind 0 water 1 embers 2 rain; power, spread, size, seed
struct Emitter { float4 at, way, form; };
struct DropOut { float4 clip [[position]]; float2 uv; float4 color; float kind; };
vertex DropOut legendDrop(uint id [[vertex_id]], uint one [[instance_id]], constant Legend &f [[buffer(2)]], constant Emitter *list [[buffer(3)]]) {
    Emitter e=list[one/110]; float i=float(one%110)+e.form.w*131;
    float h1=lgHash1(i), h2=lgHash1(i+.31f), h3=lgHash1(i+.67f), h4=lgHash1(i+.83f), h5=lgHash1(i+.17f);
    float age=e.at.w-h4*.16f, life=(.7f+1.1f*h5)*(e.way.w>.5f ? 1.4f : 1.f)*sqrt(max(e.form.x,.2f)/4.f);
    float a=h1*6.2831853f; float3 out=float3(cos(a),0,sin(a));
    float3 v=e.way.xyz*(.35f+.9f*h2)+out*e.form.y*(.25f+.9f*h3)+float3(0,e.form.x*(.35f+.75f*h2*h5+.2f*h3),0);
    float g=e.way.w>.5f ? 3.2f : 7.5f, drag=e.way.w>.5f ? .5f : .25f;
    float s=(1-exp(-drag*max(age,0.f)))/drag;
    float3 p=e.at.xyz+out*e.form.y*.18f*h2+v*s-float3(0,.5f*g*age*age,0);
    float3 vel=v*exp(-drag*max(age,0.f))-float3(0,g*age,0);
    if(e.way.w>.5f) p+=float3(sin(age*5+i),.6f*age,cos(age*4+i*2))*.25f*age;
    float u=age/life; float on=step(0.f,age)*step(u,1.f);
    float size=e.form.z*(.35f+1.2f*h4*h4)*(1-u*u)*on;
    float3 V=normalize(f.eye.xyz-p), along=normalize(vel+.0001f), side=normalize(cross(along,V));
    float speed=length(vel), len=size*(1+min(speed*.34f,5.f));
    float2 q=float2(id&1 ? 1 : -1,id&2 ? 1 : -1);
    p+=side*q.x*size+along*q.y*len;
    DropOut o; o.clip=f.clip*float4(p,1); o.uv=q; o.kind=e.way.w;
    float near=smoothstep(1.6f,4.5f,length(f.eye.xyz-p));
    if(e.way.w>.5f) o.color=float4(mix(float3(1.8f,.28f,.03f),float3(2.f,1.2f,.35f),h3),near);
    else o.color=float4(mix(float3(.30f,.48f,.56f),float3(.72f,.86f,.88f),h3)*(.55f+f.air.x+.8f*f.hole.w+f.bolt.w+.6f*f.sea.w),near*(.55f+.4f*h2));
    return o;
}
vertex DropOut legendRain(uint id [[vertex_id]], uint one [[instance_id]], constant Legend &f [[buffer(2)]]) {
    float i=float(one); float3 h=float3(lgHash1(i),lgHash1(i+.31f),lgHash1(i+.67f)), box=float3(15,11,15);
    float3 fall=normalize(float3(.42f*f.air.w,-1,.20f*f.air.w));
    float3 p=h*box+fall*f.eye.w*(13+5*h.y);
    p=f.eye.xyz+(fract((p-f.eye.xyz)/box)-.5f)*box;
    float3 V=normalize(f.eye.xyz-p), side=normalize(cross(fall,V));
    float2 q=float2(id&1 ? 1 : -1,id&2 ? 1 : -1); float r=length(f.eye.xyz-p);
    p+=side*q.x*(.006f+.0011f*r)+fall*q.y*(.28f+.35f*h.x);
    DropOut o; o.clip=f.clip*float4(p,1); o.uv=q; o.kind=2;
    o.color=float4(float3(.46f,.60f,.68f)*(.7f+1.6f*f.air.x+f.hole.w),(.10f+.22f*h.z)*f.air.y*smoothstep(.5f,2.f,r)*step(i,1000*f.air.y));
    return o;
}
fragment half4 legendBead(DropOut in [[stage_in]]) {
    float a;
    if(in.kind>1.5f) a=(1-abs(in.uv.x))*(1-in.uv.y*in.uv.y);
    else { float2 q=float2(in.uv.x,in.uv.y>0 ? in.uv.y : in.uv.y); float d=length(float2(q.x/(1-.55f*max(0.f,-q.y)),q.y)); a=1-smoothstep(.78f,1.f,d); }
    a*=in.color.a;
    return half4(half3(in.color.rgb*a),half(in.kind>.5f&&in.kind<1.5f ? 0 : a));
}
// A crown of water thrown up around a blow. at.w age 0..1; form: radius, height, spread, seed
struct CrownOut { float4 clip [[position]]; float3 p; float2 uv; float age, seed; float3 n; };
vertex CrownOut legendCrown(uint id [[vertex_id]], constant Legend &f [[buffer(2)]], constant Emitter &e [[buffer(3)]]) {
    const uint across=120, up=10; uint quad=id/6, k=id%6; uint2 c=uint2(quad%across,quad/across);
    c+=uint2(k==1||k==3||k==4,k==2||k==4||k==5);
    float2 u=float2(c)/float2(across,up); float a=u.x*6.2831853f, t=e.at.w;
    float2 way=float2(cos(a),sin(a));
    float n=lgWobble(a*2.86479f+e.form.w), n2=lgWobble(a*8.594f+e.form.w*3);
    // Up fast, over the top, and down as a curtain.
    float tall=e.form.y*(1-pow(1-saturate(t*1.9f),2.4f))*(1-pow(saturate((t-.42f)/.58f),1.7f));
    float h=tall*(.55f+.65f*n+.35f*n2*u.y)*u.y;
    float r=e.form.x*(.55f+.75f*sqrt(t))+e.form.z*(u.y*u.y)*(.35f+t)*(.7f+.5f*n);
    float3 p=e.at.xyz+float3(way.x*r,h-.35f,way.y*r)+e.way.xyz*h;
    CrownOut o; o.p=p; o.clip=f.clip*float4(p,1); o.uv=float2(u.x,u.y); o.age=t; o.seed=e.form.w; o.n=normalize(float3(way.x,.35f,way.y));
    return o;
}
fragment half4 legendCurtain(CrownOut in [[stage_in]], bool front [[front_facing]], constant Legend &f [[buffer(2)]], texture2d<float> sheet [[texture(1)]]) {
    float2 u=float2(in.uv.x*3,in.uv.y*.55f-in.age*.55f+in.seed);
    float4 a=sheet.sample(legendWrap,u), b=sheet.sample(legendWrap,u*float2(2,1.7f)+.4f);
    float body=.60f*a.r+.40f*b.r, edge=mix(.18f,.60f,pow(in.uv.y,1.5f))+.42f*smoothstep(.35f,1.f,in.age);
    float cut=smoothstep(edge-.02f,edge+.02f,body+.10f*(b.b-.5f))*smoothstep(1.6f,3.4f,length(in.p-f.eye.xyz));
    if(cut<.02f) discard_fragment();
    float lace=smoothstep(.52f,.70f,max(a.b,b.b*.9f)+.35f*in.uv.y), rim=1-smoothstep(edge,edge+.07f,body);
    float light=.6f+1.2f*f.air.x+f.hole.w+f.bolt.w+.8f*f.sea.w;
    float3 c=mix(float3(.010f,.115f,.155f),float3(.05f,.36f,.38f),in.uv.y)*light;
    c=mix(c,mix(float3(.20f,.36f,.44f),float3(.74f,.87f,.88f),saturate(.35f*in.uv.y+1.5f*(b.r-.22f)))*light,max(lace,rim));
    float3 L=f.lava.xyz-in.p; c+=float3(1.f,.25f,.04f)*f.lava.w*.6f/(1+.15f*dot(L,L));
    c=legendFog(c,in.p,f);
    float al=cut*(front ? .93f : .85f)*smoothstep(0.f,.05f,in.age);
    c=min(c,.68f)+.32f*(1-exp(-max(c-.68f,0.f)/.32f));
    return half4(half3(c*al),half(al));
}

// ---- air: clouds, mist, steam and shafts of light, marched to the depth of the scene ------
static float2 lgTurn(float2 p, float a) { float c=cos(a), s=sin(a); return float2(c*p.x-s*p.y,s*p.x+c*p.y); }
static float cloudAt(float3 p, constant Legend &f, texture3d<float> smoke, bool fine) {
    float h=(p.y-f.deck.x)/(f.deck.y-f.deck.x);
    if(h<=0||h>=1) return 0;
    float2 d=p.xz-f.hole.xy; float r=length(d), R=f.hole.z;
    // The deck turns about the opening, faster near its rim.
    float2 q=lgTurn(d,mix(.8f,3.2f,smoothstep(0.f,4.f,R))*exp(-r*.075f)+f.eye.w*.05f*exp(-r*.06f)+f.mass[2].y*exp(-r*.05f));
    float3 u=float3(q.x,p.y*1.25f,q.y)*.030f+float3(f.eye.w*.006f*f.air.w,0,f.eye.w*.003f);
    float4 n=smoke.sample(legendWrap,u,level(0));
    float shape=n.r+.18f*(n.b-.5f);
    if(fine) shape-=.20f*(1-smoke.sample(legendWrap,u*3.7f+.3f,level(0)).g)-.05f;
    if(fine && R>0) shape-=.16f*(.62f-smoke.sample(legendWrap,u*float3(9,5,9)+.6f,level(0)).a);
    // Flat and heavy below, heaped above.
    float body=smoothstep(0.f,.18f,h)*(1-smoothstep(mix(.35f,.75f,n.b),1.f,h));
    if(f.deck.w>.5f){
        // Seen from over it: a floor with towers, cut hard by the light.
        float tall=smoothstep(.47f,.66f,smoke.sample(legendWrap,float3(q.x*.0105f+.37f,.2f,q.y*.0105f+.11f),level(0)).b);
        float near=smoothstep(9.f,26.f,r); tall*=near;
        float top=mix(.30f,.98f,tall)+.10f*(n.b-.5f);
        float d3=(top-h)*4.5f+(n.r-.52f)*3.0f;
        if(fine) d3-=.9f*(.62f-smoke.sample(legendWrap,u*3.1f+.3f,level(0)).g)+.45f*(.5f-smoke.sample(legendWrap,u*8.3f,level(0)).a);
        float open=R>0 ? smoothstep(R*.8f,R*1.25f+1.f,r+3.5f*(n.b-.5f)) : 1;
        return saturate(d3*2.2f)*open;
    }
    float open=R>0 ? smoothstep(R*.82f,R*1.22f+1.2f,r+4.5f*(n.b-.5f)+(h-.5f)*R*.35f) : 1;
    return saturate((shape-1+f.deck.z)*3.4f)*body*open;
}
struct AirOut { float4 color [[color(0)]]; };
fragment AirOut legendAir(PaneOut in [[stage_in]], constant Legend &f [[buffer(0)]], depth2d<float> depth [[texture(0)]],
                          texture3d<float> smoke [[texture(1)]], texture2d<float> sheet [[texture(2)]]) {
    float z=depth.sample(legendNear,in.uv);
    float4 q=f.back*float4(in.uv.x*2-1,1-in.uv.y*2,z,1);
    float3 o=f.eye.xyz, d=q.xyz/q.w-o; float far=length(d); d/=far;
    if(z>=1) far=400;
    float dither=fract(52.9829189f*fract(dot(in.clip.xy,float2(.06711056f,.00583715f))));
    float3 sum=0; float through=1;
    float up=f.deck.w, dawn=f.sea.w;
    float3 fogTone=mix(float3(.075f,.140f,.175f),float3(.70f,.82f,.82f),dawn);

    // Below the clouds: mist on the water, steam, and the light that falls through the opening.
    float t1=min(far,46.f);
    if(d.y>.001f) t1=min(t1,max(0.f,(f.deck.x-o.y)/d.y));
    bool shaft=f.hole.w>.001f;
    if(up<.5f && t1>0 && (f.air.z>0||shaft)){
        const int N=18; float before=0;
        for(int i=0;i<N;i++){
            float u=(i+dither)/N, t=t1*u*u; float step=t-before; before=t;
            float3 p=o+d*t;
            float n=smoke.sample(legendWrap,p*.055f+float3(f.eye.w*.035f*f.air.w,f.eye.w*.006f,f.eye.w*.02f),level(0)).r;
            float mist=f.air.z*exp(-max(p.y,0.f)*.42f)*smoothstep(.36f,.80f,n)*.15f*smoothstep(1.f,7.f,t);
            float3 lit=fogTone*(1+2.2f*f.air.x);
            // Rain far off hangs in curtains.
            float veil=f.air.y*.014f*smoothstep(.38f,.62f,smoke.sample(legendWrap,float3(p.x*.05f+p.y*.018f+f.eye.w*.03f,p.y*.006f+f.eye.w*.10f,p.z*.05f),level(0)).b)*smoothstep(5.f,14.f,t);
            float den=mist+veil; float3 col=lit*den;
            for(int k=0;k<4;k++) if(f.steam[k].w>0){
                float R=floor(f.steam[k].w)*.25f, a=fract(f.steam[k].w); float3 v=p-f.steam[k].xyz; v.y*=.62f;
                float g=exp(-dot(v,v)/(R*R)*1.6f);
                if(g>.02f){
                    float m=smoke.sample(legendWrap,p*.16f+float3(0,-f.eye.w*.13f,k*.3f),level(0)).r;
                    float s=a*g*smoothstep(.40f-.16f*g,.66f,m)*2.6f; den+=s;
                    float3 L=f.lava.xyz-p;
                    col+=s*(mix(float3(.20f,.27f,.32f),float3(.52f,.62f,.66f),smoothstep(.45f,.85f,m))*(.7f+1.4f*f.air.x+f.hole.w+f.bolt.w)+float3(1.f,.24f,.04f)*f.lava.w*1.1f/(1+.22f*dot(L,L)));
                }
            }
            if(shaft){
                float2 w=p.xz-f.hole.xy; float r=length(w), R=f.hole.z*mix(.80f,1.f,saturate(p.y/f.deck.x));
                float a=atan2(w.y,w.x);
                float ray=smoke.sample(legendWrap,float3(cos(a)*.35f,f.eye.w*.012f,sin(a)*.35f)+float3(r*.03f),level(0)).b;
                float in=(1-smoothstep(R*.55f,R,r+R*.5f*(ray-.5f)))*(.35f+1.1f*smoothstep(.40f,.62f,ray));
                col+=mix(float3(.40f,.78f,.50f),float3(.95f,.78f,.46f),saturate(dawn*6.f))*(1-.45f*saturate(dawn*2.f))*f.hole.w*in*(.021f+.08f*mist/max(f.air.z,.1f))*(1+.5f*n)*smoothstep(1.f,8.f,t);
                den+=in*f.hole.w*.004f;
            }
            float a=exp(-den*step);
            sum+=through*(den>1e-5f ? col/den*(1-a) : col*step); through*=a;
            if(through<.02f) break;
        }
    }
    // The clouds themselves.
    float a=(f.deck.x-o.y)/d.y, b=(f.deck.y-o.y)/d.y; float c0=max(0.f,min(a,b)), c1=min(far,max(a,b));
    if(abs(d.y)<.004f){ c0=0; c1=o.y>f.deck.x&&o.y<f.deck.y ? far : 0; }
    c1=min(c1,c0+mix(60.f,75.f,up));
    if(f.deck.z>0 && c1>c0 && c0<130){
        int N=up>.5f ? 72 : 26; float span=c1-c0;
        for(int i=0;i<N && through>.03f;i++){
            float g=(i+dither)/N, len=span/N*(up>.5f ? .35f+1.3f*g : 1.f), t=c0+span*(up>.5f ? .35f*g+.65f*g*g : g); float3 p=o+d*t;
            float m=cloudAt(p,f,smoke,true); if(m<.004f) continue;
            float h=(p.y-f.deck.x)/(f.deck.y-f.deck.x);
            float tone; float3 col;
            float n=smoke.sample(legendWrap,p*.09f,level(0)).b;
            if(up>.5f||dawn>.02f){
                float s=.8f*cloudAt(p+f.sun.xyz*.7f,f,smoke,true)+cloudAt(p+f.sun.xyz*2.2f,f,smoke,false)+.8f*cloudAt(p+f.sun.xyz*5.5f,f,smoke,false);
                tone=exp(-s*1.05f)*(.62f+.38f*h);
            } else tone=saturate(.75f*(1-m)+.35f*(n-.35f));
            // Laid on in steps, like paint.
            float steps=tone*4.5f+(n-.5f)*.9f; tone=mix(tone,(floor(steps)+smoothstep(.35f,.65f,fract(steps)))/4.5f,.7f);
            float3 storm=mix(float3(.012f,.020f,.042f),float3(.100f,.150f,.190f),tone);
            float3 over=mix(mix(float3(.040f,.085f,.185f),float3(.30f,.27f,.36f),smoothstep(0.f,.45f,tone)),float3(1.12f,.80f,.50f),smoothstep(.40f,.95f,tone));
            over=mix(over,mix(float3(.30f,.45f,.58f),float3(1.f,.98f,.92f),tone),dawn);
            col=mix(storm,over,max(up,dawn));
            float3 L=f.bolt.xyz-p; L.y*=1.5f;
            float near=exp(-dot(L,L)*.010f);
            col+=float3(.50f,.66f,1.f)*(f.bolt.w*near*(.35f+1.3f*tone)+f.air.x*.16f*(.4f+tone));
            if(f.hole.w>0){
                float bright=max(f.hole.w,f.sun.w*.95f), r=length(p.xz-f.hole.xy)-f.hole.z;
                col+=mix(float3(.66f,.95f,.62f),float3(1.05f,.86f,.55f),saturate(dawn*6.f))*bright*exp(-max(r,0.f)*.20f)*(.22f+.95f*tone);
            }
            col+=float3(.55f,.10f,.02f)*f.lava.w*exp(-length_squared(p.xz-f.lava.xz)*.012f)*(1-h)*.35f;
            float fade=smoothstep(26.f,mix(95.f,120.f,up),t)*mix(.75f,.8f,up);
            col=mix(col,legendSky(normalize(float3(d.x,max(d.y,0.f)*.6f+.03f,d.z)),f),fade);
            float al=1-exp(-m*len*mix(1.35f,1.6f,up));
            sum+=through*al*col; through*=1-al;
        }
    }
    return {float4(sum,through)};
}

// Takes the grain of the marching out again, without going over the edge of a body.
fragment AirOut legendSettle(PaneOut in [[stage_in]], texture2d<float> air [[texture(0)]], depth2d<float> depth [[texture(1)]]) {
    float2 px=1/float2(air.get_width(),air.get_height()); float4 sum=0; float all=0;
    float here=1/max(1-depth.sample(legendNear,in.uv),1e-5f);
    for(int y=-2;y<=2;y++) for(int x=-2;x<=2;x++){
        float2 u=in.uv+float2(x,y)*px; float there=1/max(1-depth.sample(legendNear,u),1e-5f);
        float w=exp(-.28f*(x*x+y*y))/(1+30*abs(here-there)/here);
        sum+=w*air.sample(legendNear,u); all+=w;
    }
    return {sum/all};
}

// ---- the finished picture ---------------------------------------------------------
fragment half4 legendFinish(PaneOut in [[stage_in]], constant Legend &f [[buffer(0)]], texture2d<float> scene [[texture(0)]],
                            texture2d<float> air [[texture(1)]], depth2d<float> depth [[texture(2)]]) {
    float2 uv=in.uv, metric=float2(f.from.w,1);
    // Air that is pressed together bends the light: a crest with a trough behind it.
    float glint=0; float2 split=0;
    for(int i=0;i<2;i++) if(f.lens[i].w>0){
        float2 o=(uv-f.lens[i].xy)*metric; float r=length(o), w=.030f+.13f*f.lens[i].z, x=(r-f.lens[i].z)/w;
        float e=exp(-x*x*1.3f); float2 push=o/max(r,.01f)/metric*(x*e*.085f*f.lens[i].w); uv-=push; split+=push*.16f;
        glint+=f.lens[i].w*(.34f*e*e*smoothstep(-.9f,.6f,x)+.10f*e);
    }
    uv=clamp(uv,.001f,.999f);
    float4 c=scene.sample(legendClamp,uv,level(0));
    if(any(split!=0)){ c.r=scene.sample(legendClamp,clamp(uv+split,.001f,.999f),level(0)).r; c.b=scene.sample(legendClamp,clamp(uv-split,.001f,.999f),level(0)).b; }
    if(f.screen.z>0){
        float2 way=(f.from.xy-uv)*f.screen.z*.16f; float4 s=c; float w=1;
        float j=fract(52.9829189f*fract(dot(in.clip.xy,float2(.06711056f,.00583715f))));
        for(int i=1;i<9;i++){ s+=scene.sample(legendClamp,uv+way*((i-j)/8),level(0)); w+=1; }
        c=s/w;
    }
    // The air was worked out small. Take the neighbours that lie at this depth.
    float z=depth.sample(legendNear,uv), near=1/max(1-z,1e-5f);
    float2 small=float2(air.get_width(),air.get_height()), g=uv*small-.5f, base=floor(g), t=g-base;
    float4 a=0; float sum=0;
    for(int i=0;i<4;i++){
        float2 o=float2(i&1,i>>1), s=(base+o+.5f)/small; float zi=1/max(1-depth.sample(legendNear,s),1e-5f);
        float w=(o.x>0?t.x:1-t.x)*(o.y>0?t.y:1-t.y)*(1/(.02f+abs(zi-near)/near))+1e-5f;
        a+=w*air.sample(legendClamp,s,level(0)); sum+=w;
    }
    a/=sum;
    float3 col=c.rgb*a.a+a.rgb;
    // Bright things bleed a little.
    float3 glow=scene.sample(legendClamp,uv,level(3)).rgb*.5f+scene.sample(legendClamp,uv,level(5)).rgb*.5f;
    col+=max(glow-.62f,0.f)*.75f*a.a;
    // A dark line round the creatures, on their own side of the edge.
    if(c.a>.5f){
        float2 px=1.9f/1870.f*max(f.size.x,f.size.y)*f.size.zw; float m=1;
        for(int i=0;i<4;i++) m=min(m,scene.sample(legendClamp,uv+px*float2(i&1?1:-1,i&2?1:-1),level(0)).a);
        col=mix(col*float3(.30f,.34f,.42f),col,smoothstep(.1f,.6f,m)*a.a+(1-a.a));
    }
    col+=glint*float3(.55f,.75f,.70f)*.5f;
    col=max(mix(float3(dot(col,float3(.3f,.55f,.15f))),col,1.12f),0.f);
    col=mix(col,col*f.grade.rgb,f.grade.w);
    if(f.screen.y>0){
        float body=step(.9f,c.a), l=dot(col,float3(.3f,.55f,.15f)), v=smoothstep(.98f,1.02f,l/(f.grade.w>0 ? mix(.55f,.20f,body) : mix(.26f,.42f,body)));
        float2 d=(uv-f.from.xy)*metric; float ang=atan2(d.y,d.x)*21, k=lgHash(float2(floor(ang),5));
        float ray=smoothstep(.16f+.5f*k,.2f+.9f*k,length(d))*step(abs(fract(ang)-.5f),.12f+.32f*k);
        v=mix(v,1-v,ray*(1-body));
        col=mix(col,mix(f.grade.w>0 ? float3(.012f,.045f,.040f) : float3(.020f,.018f,.050f),float3(.94f,1.f,.93f),v),f.screen.y);
    }
    if(f.screen.x>0){
        float2 d=(in.uv-f.from.xy)*metric; float r=length(d), ang=atan2(d.y,d.x), beat=floor(f.from.z*24), k=0;
        for(int i=0;i<2;i++){
            float n=ang*(34+27*i)*2/M_PI_F, id=floor(n), h=lgHash(float2(id,beat+i*17)), inner=.30f+.42f*lgHash(float2(id,beat+5));
            float wide=smoothstep(inner,1.15f,r)*.46f, soft=(34+27*i)*2/M_PI_F*fwidth(r)/max(r,.05f);
            k=max(k,step(.48f,h)*(1-smoothstep(wide,wide+soft,abs(fract(n)-.5f)))*smoothstep(inner,inner+.12f,r));
        }
        col=mix(col,float3(.90f,1.f,.94f),k*f.screen.x);
    }
    // A little more black under the storm.
    col=mix(col,col*col*(3-2*min(col,1.f))*1.12f,.30f*(1-f.sea.w));
    float2 v=(in.uv-.5f)*float2(1.05f,1.15f);
    col*=1-f.screen.w*smoothstep(.30f,.85f,length(v));
    col=mix(col,f.flash.rgb,f.flash.w);
    col=min(col,.72f)+.28f*(1-exp(-max(col-.72f,0.f)/.28f));
    return half4(half3(col),half(c.a));
}
