#include "Meadow.h"
#include "MeadowNature.h"

namespace meadow {

void bendGrass(thread float3 &p, Vertex a, constant Frame &f, bool raised) {
    // Short and tall blades share the same rooted bend. Work only
    // within reach of a foot or an actual encounter, never a global gust.
    float2 push=0;
    float pressure=0;
    int nTracks=min(8,int(-f.direction.w));
    for(int i=0;i<nTracks;i++){
        float4 t=f.tracks[i];
        float2 v=p.xz-t.xy;
        float r2=dot(v,v);
        if(r2>=t.w*t.w)continue;
        float dist=sqrt(r2);
        float strength=t.z*(1-smoothstep(.046f,t.w,dist));
        float weight=max(0.f,strength-pressure);
        push+=v*(weight/max(.065f,dist));
        pressure=max(pressure,strength);
    }
    float4 pulse=f.fronts[0];
    if(pulse.w>0){
        float2 v=p.xz-pulse.xy;
        float r=length(v);
        float strip=pulse.w*(1-smoothstep(.01f,.36f,abs(r-pulse.z)));
        push+=v/max(.06f,r)*strip;
        pressure=max(pressure,strip);
    }
    float flex=raised ? float(a.wind)/255 : smoothstep(.004f,.13f,p.y);
    float base=raised ? float(a.base)*(1.f/768) : 0.f;
    p.xz+=clamp(push,float2(-1),float2(1))*min(.32f,(p.y-base)*.88f)*flex;
    p.y=base+(p.y-base)*(1-.68*saturate(pressure)*flex);
}

void gust(thread float3 &p, constant Frame &f, bool active) {
    float2 push=float2(0);
    float flatten=0;
    if(active){
        for(int i=0;i<8;i++){
            float4 track=f.tracks[i];
            float2 diff=p.xz-track.xy;
            float r=length(diff);
            float force=track.z*(1-smoothstep(.04f,max(.05f,track.w),r));
            push+=diff/max(.02f,r)*max(0.f,force-flatten);
            flatten=max(force,flatten);
        }
        if(f.direction.w>0){
            for(int i=0;i<3;i++){
                float2 diff=p.xz-f.fronts[i].xz;
                float x=dot(diff,f.direction.xz);
                float2 side=diff-x*f.direction.xz;
                float phase=x+.32*dot(side,side);
                float gust=f.fronts[i].w*exp2(-10*phase*phase-dot(side,side));
                push+=gust*(1.85*f.direction.xz+side);
                flatten=max(flatten,.78f*gust);
            }
        }
    }
    p.xz+=p.y*push;
    p.y*=1-.84*flatten;
}

void kick(thread float3 &p, constant Frame &f) {
    float2 outwards=p.xz-f.source.xz;
    float r=length(outwards);
    float t=f.source.w-1-7*r;
    float kick=smoothstep(0.f,3.f,t)*exp2(-max(t,0.f)*.18);
    float bend=kick*(1-smoothstep(.38f,1.67f,r))*f.impulse.w;
    p.xz+=outwards/max(.06f,r)*p.y*bend*1.34;
    p.y*=1-.58*bend;
}

// A tent of constant width on the ground, whatever area the map covers.
static inline float softSun(depth2d<float> depth,float2 st,float z,constant float4x4 &light) {
    constexpr sampler cmp(coord::normalized,filter::linear,compare_func::less_equal,address::clamp_to_edge);
    float texel=1.f/depth.get_width();
    float2 span=.5f*float2(length(float3(light[0].x,light[1].x,light[2].x)),
                           length(float3(light[0].y,light[1].y,light[2].y)));
    float2 o=clamp(span*.017f,texel,2.f*texel);
    float s=4.f*depth.sample_compare(cmp,st,z);
    s+=2.f*(depth.sample_compare(cmp,st+float2(o.x,0),z)+depth.sample_compare(cmp,st-float2(o.x,0),z)
           +depth.sample_compare(cmp,st+float2(0,o.y),z)+depth.sample_compare(cmp,st-float2(0,o.y),z));
    s+=depth.sample_compare(cmp,st+o,z)+depth.sample_compare(cmp,st-o,z)
      +depth.sample_compare(cmp,st+float2(o.x,-o.y),z)+depth.sample_compare(cmp,st+float2(-o.x,o.y),z);
    return s*(1.f/16.f);
}

float sunlight(depth2d<float> depth, float3 p, bool person, constant Frame &f) {
    // People take the sun test from a point half a unit toward the light, so a nose or cap never shadows its own face.
    float3 lift=person && f.eye.w<=1 ? normalize(float3(1.62,1,.43))*.5 : float3(0,.017,0);
    float3 sc=(f.sun*float4(p+lift,1)).xyz;
    float2 st=sc.xy*float2(.5,-.5)+.5;
    float sun=softSun(depth,st,sc.z-.00048,f.sun);
    if(any(st<0)||any(st>1))sun=1;
    return sun;
}

// Integrate an emissive core up to the visible surface on this camera ray.
// Nearby skin, fur and soil also receive a separate normal-dependent light.
float3 impactLight(float3 base, float3 p, float3 n, constant Frame &f) {
    float age=f.source.w-1;
    float3 delta=f.source.xyz-p;
    float3 ray=normalize(f.eye.xyz-p);
    float along=dot(delta,ray);
    float3 lateral=delta-ray*along;
    float d2=dot(lateral,lateral);
    float radius2=dot(delta,delta);
    float3 amber=f.tint.rgb;
    float flash=.86*exp2(-age*.39f)*min(f.impulse.w,1.25f);
    float light=0.21+0.79*saturate(dot(n,delta*rsqrt(.0001f+radius2)));
    float3 bounce=amber*(.21+base)*light*flash*(1.64/(.29+radius2*4.7));
    float3 color=base+bounce;
    // Grazing rays cross a longer section of the expanding pressure shell.
    float u=saturate(age/13);
    float radius=(.165+.68*u*(2-u))*f.impulse.w;
    float r=sqrt(d2+.000001);
    float shell=r-radius;
    float fade=(1-u)*(1-u)*smoothstep(-.15f,.03f,along);
    float facing=dot(lateral/r,f.impulse.xyz);
    float arc=smoothstep(.13f,.91f,abs(facing));
    float rim=exp2(-abs(shell)*84)*.83+exp2(-abs(shell+.033)*21)*.21;
    color+=float3(1,.87,.49)*fade*rim*arc;
    float glow=flash*smoothstep(-.36f,-.025f,along);
    color+=glow*(amber*(.49*exp2(-d2*12)+2.21*exp2(-d2*58))
                +float3(2.6,2.1,1.34)*exp2(-d2*112));
    return color;
}

void brush(thread float3 &c, thread float3 &light, thread float &fade, float3 p) {
    // Match the meadow's stepped sunlight and keep a broad pigment
    // variation on soil. Finer waves read as woven cloth.
    float brush=sin(p.x*9+p.z*5)*cos(p.z*13-p.x*4);
    c*=1+.032*brush;
    light=float3(.91,.91,0);
    fade=1;
}

float3 ground(float3 c, float3 p, float3 n, float3 light, float fade, float sun,
              float4 gi, float skyLight, uint kind, constant Frame &f) {
    if(f.eye.w==1){
      float speckle=sin(p.x*2.84+p.z)*cos(p.z*3.9)+.37*sin(p.z*9.0+p.x*7.8);
      c*=.93+.07*speckle;
      light.x*=.78+.22*smoothstep(-1.f,.6f,speckle);
    }
    float2 delta=p.xz-f.player.xy;
    delta-=float2(-1.62,-.43)*clamp(dot(delta,float2(-1.62,-.43))/2.8093f,0.f,1.6f);
    float foot=f.eye.w>0 ? 0 : 1-smoothstep(.009f,.056f,dot(delta,delta));
    float visibility=mix(light.x,min(light.x,sun),mix(.42f,.93f,fade))*(1-.79*foot);
    float sunlight=.83*smoothstep(.381f,.606f,visibility)+.17*visibility;
    // Shade keeps the hue of the ground: skylight from above, plus warm
    // light bounced back off sunlit soil and grass. No lifted blue floor.
    float3 cool=c*(float3(.30,.41,.50)+float3(.12,.045,.01)*light.x)+c*c*float3(.05,.04,.02);
    float3 gold=c*float3(1.113,1.031,.778)+float3(.04,.03,.012);
    if(kind==10){
        sunlight=sun;
        cool=c*float3(.19,.45,.69)*skyLight+float3(.005,.017,.039)+gi.g*c*float3(.12,.12,.03);
        gold=c*float3(1.39,1.14,.69)*(.78+.31*saturate(n.y)) + cool*.27;
    }
    c=mix(cool*(.675+.36*light.y),gold,sunlight);
    float occlusion=outdoors::standing(p.xz,f.contacts);
    c*=1-occlusion*float3(1,.92,.73);
    return c;
}

float3 actor(float3 c, float3 p, float3 n, float sun, float4 gi, float skyLight,
             constant Frame &f, constant Draw &d) {
    // Soft diffuse wrap preserves the face in canopy shadow. The lower hemisphere
    // picks up the meadow, while the silhouette catches both warm key & cool sky rim.
    float3 V=normalize(f.eye.xyz-p);
    float3 L=normalize(f.eye.w>1 ? float3(9,19,-10):float3(1.62,1,.43));
    float3 H=normalize(V+L);
    float NdotL=dot(n,L);
    float NdotH=saturate(dot(n,H));
    float wrap=smoothstep(-.52f,.78f,NdotL);
    float sky=n.y*.5+.5;
    float3 ambient=mix(float3(.23,.25,.24),float3(.52,.67,.96)*skyLight,sky);
    ambient+=gi.g*float3(.39,.46,.13)*(1-sky);
    float direct=sun*(.13+.87*wrap);
    float3 key=float3(1.38,1.11,.70)*direct;
    float3 diffuse=c*(ambient+key);
    if(d.action.w>0)diffuse*=.82+.21*smoothstep(-.15f,.29f,NdotL);
    float edge=pow(saturate(1-dot(n,V)),3.f);
    float rim=edge*smoothstep(-.31f,.74f,NdotL)*(.46+.54*sun);
    float coolRim=edge*smoothstep(.24f,-.62f,NdotL)*(.32f+.68f*sky)*skyLight;
    // Dual-lobe Switch-2 sheen: broad satin body luster + crisp clearcoat highlight
    float broadSheen=pow(NdotH,18.f)*sun;
    float crispGlint=pow(NdotH,64.f)*(.45f+.55f*edge)*sun;
    float localY=max(0.f,(p.y-d.motion.x)/max(.001f,d.motion.y));
    float low=1-smoothstep(.01f,.38f,localY);
    c=diffuse*(1-.26*low)+float3(.032,.054,.017)*low
        +float3(.46,.34,.16)*rim
        +float3(.13,.22,.35)*coolRim*(.38f+.62f*c)
        +float3(.085,.072,.050)*broadSheen
        +float3(.16,.145,.115)*crispGlint;
    return c;
}

float3 litSurface(float3 c, float3 p, float3 n, float sun, float4 gi, float skyLight,
                  constant Frame &f, half3 unshaded, uint kind, bool person) {
    float3 V=normalize(f.eye.xyz-p);
    float3 L=f.eye.w>1?normalize(float3(9,19,-10)):normalize(float3(1.62,1,.43));
    float l=dot(n,L);
    float lit=smoothstep(.04f,.16f,l*sun);
    float top=smoothstep(.56f,.99f,l);
    float edge=saturate(1-abs(dot(n,V)));
    float rim=smoothstep(.64f,.81f,edge);
    float3 fill=c*float3(.52,.57,.70)+float3(.006,.008,.016);
    // Skin in shade stays warm.
    float skin=person ? saturate((c.r-c.b*1.15f)*2.2f)*saturate(c.g*5-.6f) : 0;
    fill=mix(fill,c*float3(.78,.60,.54)+float3(.010,.008,.012),skin);
    float3 bright=c*mix(float3(1.17,.96,.76),float3(1.56,1.29,.99),top);
    float3 shaded=mix(fill,bright,lit);
    float spec=pow(saturate(dot(n,normalize(V+L))),person?30.f:40.f)*sun;
    if(kind==2||kind==5)shaded=mix(shaded,c,.39f);
    else {
        shaded+=rim*lit*float3(.26,.155,.080);
        if(person){
            // Toy-chibi satin luster on hair/outfit (softened on skin) + cool sky back-rim
            shaded+=float3(.14,.125,.105)*spec*(1.f-.60f*skin);
            shaded+=pow(edge,3.f)*smoothstep(.20f,-.55f,l)*float3(.11,.18,.30)*skyLight;
        } else if(kind==3||kind==4){
            shaded+=float3(.075,.068,.052)*spec;
        }
    }
    c=shaded;
    if(f.eye.w>1) {
        float3 ambient=float3(.38,.47,.67)*skyLight*(.73+.27*n.y);
        ambient+=float3(.24,.32,.09)*gi.g*(.5-.5*n.y);
        float3 key=float3(1.56,1.24,.83)*sun*smoothstep(-.35f,.75f,l);
        c=float3(unshaded)*(ambient+key)+float3(.013,.017,.027);
        c+=float3(.29,.21,.11)*rim*sun*saturate(l+.41);
        if(person)c+=float3(.13,.115,.095)*spec*(1.f-.60f*skin);
    }
    return c;
}

float3 pressureWave(float3 c, float3 p, constant Frame &f) {
    for(int i=0;i<3;i++){
        float3 delta=p-f.fronts[i].xyz;
        float axial=dot(delta,f.direction.xyz);
        float lateral=max(0.f,dot(delta,delta)-axial*axial);
        float band=axial+.32*lateral;
        float energy=f.fronts[i].w*exp2(-16*band*band-1.7*lateral);
        c+=energy*(f.tint.w>0 ? f.tint.rgb:float3(.12,.42,.64));
    }
    return c;
}

half4 inkPaint(InkOut in) {
    // Premultiplied coverage for debris, additive radiance for trails.
    if(in.brush.z<.5) return half4(in.color.rgb*in.color.a,in.color.a);
    float u=in.brush.x,v=in.brush.y;
    float3 hue=float3(in.color.rgb);
    float power=in.color.a;
    float3 emission;
    if(in.brush.z==12.f) {
        float2 p=in.brush.xy;
        float r=dot(p,p);
        float shell=1.f-smoothstep(.72f,1.f,r);
        float edge=smoothstep(.27f,.83f,r);
        float2 glint=p-float2(-.36f,.43f);
        float shine=exp2(-36.f*dot(glint,glint));
        float arc=smoothstep(.22f,.62f,-p.y)*edge;
        float alpha=power*shell*saturate(.047f+.56f*edge+shine+.28f*arc);
        return half4(half3(mix(hue,float3(1),shine)*alpha),half(alpha));
    }
    if(in.brush.z==11.f) {
        float2 p=in.brush.xy;
        float age=in.brush.w;
        float rolling=stoneGrain(1.7f*p+age)+.38f*stoneGrain(4.7f*p-age);
        float density=1.f-smoothstep(.04f,1.f,dot(p,p)+.43f*(rolling-.68f));
        density*=power;
        float rim=.91f+.16f*rolling+.14f*p.y;
        return half4(half3(hue*(rim*density)),half(density));
    }
    if(in.brush.z<1.5) {
        float d=v-.23;
        float edge=exp2(-d*d*88);
        float bed=exp2(-v*v*4);
        float end=smoothstep(0.f,.28f,u)*(1-smoothstep(.88f,1.f,u));
        emission=(float3(.91,1,.94)*edge*.86+hue*bed*.48)*end;
    } else {
        float2 dist=float2((u-.79)*5,v);
        float core=exp2(-dot(dist,dist)*6);
        float streak=exp2(-v*v*24)*smoothstep(.0f,.71f,u)*(1-smoothstep(.77f,1.f,u));
        float halo=exp2(-dot(dist,dist)*1.35);
        emission=float3(1,1,.83)*core+hue*(streak*1.62+halo*.82);
    }
    return half4(half3(emission*power),0);
}
} // namespace meadow

// Default pipelines for meshes using the base material set. A title can
// extend the vertex and fragment stages while sharing the functions above.
using geometry::Vertex;
using geometry::Skin;
using geometry::Draw;

struct Varyings {
    float4 clip [[position]];
    float3 world;
    // Evaluate inside the triangle, even where it covers only the rim of a pixel.
    half3 n [[centroid_perspective]];
    half3 color [[centroid_perspective]];
    float2 uv;
    half tree;
};
vertex Varyings meadowVertex(const device Vertex* frameA [[buffer(0)]],
                           const device Vertex* frameB [[buffer(1)]],
                           constant meadow::Frame &f [[buffer(2)]],constant Draw &d [[buffer(3)]],
                           const device Skin *skin [[buffer(4)]],
                           constant float4x4 *palette [[buffer(5)]],
                           uint id [[vertex_id]]) {
    Vertex a=frameA[id];
    uint kind=d.flags.x;
    float3 p=geometry::position(a);
    float3 n=geometry::normal(a);
    if(d.flags.z){
        geometry::blend(p,n,frameB[id],d.pose.w);
        if(d.action.w>0)geometry::deform(p,n,skin[id],palette);
        geometry::place(p,n,d);
    } else if(kind>=41 && kind<48){
        natureVertex(p,kind,float2(short2(a.uv))/1024.f,float(a.wind),f.player.z,d.flags.w!=0);
    } else if(!d.flags.w){
        if(kind==6 && a.wind && f.direction.w<0 && all(abs(p.xz-f.player.xy)<float2(11)))
            meadow::bendGrass(p,a,f,d.action.z==1);
        if(kind==10 && p.y>.001)meadow::gust(p,f,true);
        if((kind==10 || kind==1) && f.source.w>0 && p.y>.001)meadow::kick(p,f);
    }
    Varyings o;
    o.world=p;
    o.clip=(d.flags.w?f.sun:f.clip)*float4(p,1);
    if (d.flags.x == 41) o.clip.z = o.clip.w*.99999f;
    o.n=half3(normalize(n+float3(0,.0001,0)));
    o.color=geometry::color(a);
    o.uv=geometry::uv(a,d);
    o.tree=a.tree;
    return o;
}

fragment void meadowShadow() {}

fragment half4 meadowNormals(Varyings in [[stage_in]]) {
    return half4(normalize(in.n)*.5h+.5h,1.h);
}

constexpr sampler surfaced(filter::linear,mip_filter::linear,address::clamp_to_edge,max_anisotropy(16));
fragment half4 meadowShade(Varyings in [[stage_in]],constant meadow::Frame &f [[buffer(2)]],
                           constant Draw &d [[buffer(3)]],texture2d<half> paint [[texture(0)]],
                           depth2d<float> depth [[texture(2)]]) {
    uint kind=d.flags.x;
    float3 p=in.world, n=normalize(float3(in.n));
    bool actor=kind==8;
    float3 c;
    if(kind>=41 && kind<48){
        c=natureSurface(kind,p,n,float3(in.color),in.uv,float(in.tree),f.eye.xyz,f.player.z,
                        f.sun,f.contacts,paint,depth);
    } else {
        half3 pigment=in.color;
        if(d.flags.y) pigment*=actor ? paint.sample(surfaced,in.uv,bias(-0.40f)).rgb : paint.sample(surfaced,in.uv).rgb;
        c=float3(pigment);
        float sun=meadow::sunlight(depth,p,false,f);
        const float4 gi=float4(1,0,1,0);
        const float skyLight=1.36f;
        if(kind==1 || kind==6 || kind==7 || kind==10){
            float3 light;
            float fade;
            meadow::brush(c,light,fade,p);
            c=meadow::ground(c,p,n,light,fade,sun,gi,skyLight,kind,f);
        } else if(actor){
            c=meadow::actor(c,p,n,sun,gi,skyLight,f,d);
        } else {
            c=meadow::litSurface(c,p,n,sun,gi,skyLight,f,pigment,kind,false);
        }
        if(f.direction.w>0 && (kind==10 || actor))c=meadow::pressureWave(c,p,f);
    }
    if(f.source.w>0 && f.source.w<15)c=meadow::impactLight(c,p,n,f);
    if(kind<41)c=meadow::farAir(c,p,f);
    return half4(half3(meadow::grade(c)),actor?1.h:0.h);
}

vertex InkOut inkVertex(const device InkVertex *vertices [[buffer(0)]],
                        constant meadow::Frame &f [[buffer(2)]],uint id [[vertex_id]]) {
    InkVertex v=vertices[id];
    return {f.clip*float4(v.position,1),half4(v.color),v.brush};
}
