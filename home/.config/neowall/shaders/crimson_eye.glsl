// CRIMSON EYE / Curious — NeoWall 0.11.1, fullscreen wallpaper.
// A visual reconstruction inspired by @heidi.ascii / redcorn.ascii.
// https://www.tiktok.com/@heidi.ascii/video/7716236877635915029
// Install this file AND crimson_eye_curious.neowall beside it.
// No external textures, Python, global input capture, or helper process.

const float CE_COLUMNS = 110.0;
const float CE_GLITCH_GAIN = 0.85; // set 0.0 to disable tearing/RGB split
// #define CE_ENABLE_ANGER  // Uncomment to restore the old pounce instead.
#ifdef CE_ENABLE_ANGER
const float CE_HOVER_SECONDS = 0.16;
#else
const float CE_HOVER_SECONDS = 1.10;
const float CE_SETTLE_RADIUS = 0.025; // small hand jitter does not reset dwell
const float CE_HOLD_RADIUS = 0.046;   // stay near the point at which hover began
const float CE_LOOK_BEAT = 0.91;
const vec2 ceLooks[6] = vec2[6](vec2(-0.34,0.074),vec2(0.33,-0.057),
    vec2(0.086,0.269),vec2(-0.27,-0.161),vec2(0.22,0.068),vec2(0.0));
#endif
const float CE_HIT_CORE = 0.64; // hover only in the central part of the pupil
const float CE_RELEASE_RADIUS = 1.02; // hysteresis: move farther out to re-arm
const float CE_END = 1.43;
const float CE_STATE_SCALE = 0.125; // same scale as the .neowall sidecar
const float CE_RADIUS = 0.637;
const float CE_WIDTH = 0.548;
const float CE_IRIS_ANGLE = 0.421;
const vec3 CE_BONE = vec3(1.00, 0.912, 0.800);
const vec3 CE_RED = vec3(1.00, 0.059, 0.090);

// Renders alone can opt into drawing a pointer: --set uCeShowPointer=1.
// The desktop never draws a second cursor.
uniform float uCeShowPointer;

const uvec2 ceGlyphs[24] = uvec2[24](
    uvec2(0x00000u, 0x0000u), // space
    uvec2(0x00000u, 0x3180u), // .
    uvec2(0x00000u, 0x098cu), // ,
    uvec2(0x03180u, 0x018cu), // :
    uvec2(0x70000u, 0x0000u), // -
    uvec2(0x03180u, 0x098cu), // ;
    uvec2(0x03800u, 0x000eu), // =
    uvec2(0xf9080u, 0x0084u), // +
    uvec2(0x22a20u, 0x022au), // x
    uvec2(0x8edc0u, 0x3b71u), // o
    uvec2(0xfbaa0u, 0x02aeu), // *
    uvec2(0x22633u, 0x6632u), // %
    uvec2(0x57d4au, 0x295fu), // #
    uvec2(0xb1526u, 0x5b2bu), // &
    uvec2(0xef62eu, 0x782du), // @
    uvec2(0xdeffbu, 0x4631u), // M
    uvec2(0x21084u, 0x1084u), // |
    uvec2(0x22210u, 0x0422u), // /
    uvec2(0x20821u, 0x4208u), // backslash
    uvec2(0x4436eu, 0x1004u), // ?
    uvec2(0xae76eu, 0x3b73u), // 0
    uvec2(0x210c4u, 0x3884u), // 1
    uvec2(0x41041u, 0x0444u), // >
    uvec2(0x70fc4u, 0x11f8u)  // $
);

struct CeScene {
    float t;
    float lid;
    float pupil;
    float slit;
    float pulse;
    float zoom;
    float panic;
    float stare;
    float tear;
    float flicker;
    vec2 cursor;
    vec2 shake;
    vec2 irisCenter;
    vec4 gaze;
};

float ceSat(float x) { return clamp(x, 0.0, 1.0); }
float ceSq(float x) { return x*x; }
float ceBell(float t, float center, float width) { return exp(-ceSq((t-center)/width)); }
float ceHash(vec2 p) {
    vec3 h = fract(vec3(p.xyx)*vec3(0.1031,0.11369,0.13787));
    h += dot(h,h.yzx+19.19);
    return fract((h.x+h.y)*h.z);
}

float ceNoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f*f*(3.0-2.0*f);
    return mix(mix(ceHash(i),ceHash(i+vec2(1,0)),f.x),
               mix(ceHash(i+vec2(0,1)),ceHash(i+1.0),f.x),f.y);
}

struct CeControl {
    vec2 aim;
    vec2 anchor; // hover origin, or strike point in the legacy mode
    float age;
    float dwell;
    float locked;
    float outsideFor;
    float button;
    float curious;
    float lookTime;
};

float ceFit(vec2 size) { return max(1.0,min(size.y,0.88*size.x)); }
vec2 cePivot(vec2 size) { return size*vec2(0.50,0.54); }

bool ceTrackable(vec2 mouse, vec2 size) {
    // NeoWall uses (w/2,h/2) before tracking/on other X11 outputs; the
    // offline CLI defaults to (0,0). Do not attack these fallback positions.
    // Reconstructed buffer sizes round by at most half a scaled pixel.
    return max(mouse.x,mouse.y)>0.5 && distance(mouse,size*0.5)>3.0
        && all(greaterThanEqual(mouse,vec2(0.0))) && all(lessThanEqual(mouse,size+4.0));
}

vec2 cePointer(vec2 mouse, vec2 size) {
    // NeoWall's Wayland and X11 backends report Y down; GLSL Y goes up.
    return (vec2(mouse.x,size.y-mouse.y)-cePivot(size))/ceFit(size);
}

vec4 ceOrientation(vec2 aim) {
    float yaw = clamp(atan(aim.x*1.24),-0.72,0.72);
    float pitch = clamp(atan(aim.y*0.92),-0.31,0.31);
    return vec4(cos(yaw),sin(yaw),cos(pitch),sin(pitch));
}

vec2 ceProjectedPupil(vec4 gaze) {
    return CE_RADIUS*vec2(gaze.y*gaze.z,gaze.w);
}

float ceRestPupil(float t) {
    return 0.395+0.034*sin(t*1.31)+0.019*sin(t*3.17);
}

float ceRestLid(float t) {
    float blink = ceBell(mod(t,7.37),5.14,0.101);
    return (0.96+0.035*sin(t*0.81))*(1.0-0.96*blink);
}

vec2 ceLids(float x, float openness);

float ceCoreDistance(vec2 pos, vec4 gaze, float t) {
    vec2 center = ceProjectedPupil(gaze);
    float radius = CE_RADIUS*sin(CE_IRIS_ANGLE*ceRestPupil(t));
    vec2 axes = radius*vec2(max(0.66,gaze.x),max(0.76,gaze.z));
    return length((pos-center)/axes);
}

CeControl ceRestState(vec2 aim) {
    return CeControl(aim,vec2(0.0),CE_END,0.0,0.0,0.0,0.0,0.0,0.0);
}

CeControl ceUnpack(vec4 a, vec4 b, vec4 c) {
    return CeControl(a.xy,b.xy,a.z,a.w,b.z,b.w,c.y,c.z,c.w);
}

#ifdef CE_ENABLE_ANGER
// Legacy aggression: excluded by the commented-out define at the top.
CeControl ceUpdate(CeControl ctl, vec2 pointer, bool valid, bool pressed, float dt, float t) {
    ctl.aim = mix(ctl.aim,valid ? pointer : vec2(0.0),1.0-exp(-dt*12.0));
    ctl.age = min(ctl.age+dt,CE_END);
    vec4 gaze = ceOrientation(ctl.aim);
    float coreDistance = ceCoreDistance(pointer,gaze,t);
    float restLid = ceRestLid(t);
    vec2 lids = ceLids(pointer.x/CE_WIDTH,restLid);
    bool onPupil = valid && coreDistance<CE_HIT_CORE && restLid>0.54
                      && pointer.y<lids.x && pointer.y>lids.y;
    // Record the edge even while busy, so a held button cannot queue another
    // attack. Current stock NeoWall provides 0, so this branch stays dormant.
    bool pressEdge = pressed && ctl.button<0.5;
    ctl.button = pressed ? 1.0 : 0.0;
    if (ctl.age<CE_END) return ctl;

    if (ctl.locked>0.5) {
        bool left = !valid || coreDistance>CE_RELEASE_RADIUS;
        ctl.outsideFor = left ? ctl.outsideFor+dt : 0.0;
        if (ctl.outsideFor>=0.09) ctl.locked = 0.0;
    }
    ctl.dwell = onPupil && ctl.locked<0.5 ? min(ctl.dwell+dt,CE_HOVER_SECONDS) : 0.0;
    if (onPupil && (ctl.dwell>=CE_HOVER_SECONDS || pressEdge)) {
        ctl.age = 0.0;
        ctl.dwell = 0.0;
        ctl.anchor = pointer;
        ctl.locked = 1.0;
        ctl.outsideFor = 0.0;
    }
    return ctl;
}

CeScene cePose(float t, CeControl ctl) {
    CeScene s;
    s.t = t;
    float a = ctl.age;
    float pounce = smoothstep(0.06,0.38,a)*(1.0-smoothstep(0.60,CE_END,a));
    float recoil = ceBell(a,0.66,0.16);
    float alarm = smoothstep(0.0,0.18,a)*(1.0-smoothstep(0.52,1.08,a));
    float focus = 0.24*smoothstep(0.02,CE_HOVER_SECONDS,ctl.dwell);
    vec2 aim = mix(ctl.aim,ctl.anchor*0.81,0.86*pounce);
    s.gaze = ceOrientation(aim);
    s.irisCenter = ceProjectedPupil(s.gaze);
    s.cursor = aim;
    s.pulse = 0.85*ceBell(mod(t,1.04),0.24,0.10)+0.55*alarm;
    s.lid = mix(ceRestLid(t),1.19,alarm);
    s.pupil = clamp(mix(ceRestPupil(t),0.91,alarm)+0.043*focus,0.25,0.95);
    s.slit = 0.0;
    s.zoom = 1.0+1.12*pounce+0.17*recoil;
    s.panic = 0.87*pounce;
    s.stare = 0.92*alarm;
    float tremor = 0.025*pounce+0.010*recoil;
    // Anchor the projected pupil to the cursor position at peak zoom.
    s.shake = (ctl.anchor-s.irisCenter*s.zoom)*pounce
            + tremor*vec2(sin(a*71.0),0.57*sin(a*52.0));
    s.tear = CE_GLITCH_GAIN*(0.91*ceBell(a,0.33,0.155)+0.55*ceBell(a,0.59,0.10));
    s.flicker = 1.0-0.31*CE_GLITCH_GAIN*ceBell(a,0.37,0.062);
    return s;
}

#else
// Lock to the original hover location, not the iris: a glance must not cancel itself.
CeControl ceUpdate(CeControl ctl, vec2 pointer, bool valid, bool pressed, float dt, float t) {
    ctl.aim = mix(ctl.aim,valid ? pointer : vec2(0.0),1.0-exp(-dt*12.0));
    if (ctl.locked>0.5 && (!valid || distance(pointer,ctl.anchor)>CE_HOLD_RADIUS)) {
        ctl.locked = 0.0;
        ctl.dwell = 0.0;
    }
    if (ctl.locked<0.5) {
        vec4 trackingGaze = ceOrientation(ctl.aim);
        bool inCore = valid && ceCoreDistance(pointer,trackingGaze,t)<CE_HIT_CORE;
        if (!inCore) {
            ctl.dwell = 0.0;
        } else {
            if (ctl.dwell<=0.0 || distance(pointer,ctl.anchor)>CE_SETTLE_RADIUS) {
                ctl.anchor = pointer;
                ctl.dwell = 0.0;
            }
            float lid = ceRestLid(t);
            vec2 opening = ceLids(pointer.x/CE_WIDTH,lid);
            // A natural blink temporarily pauses acquisition; an active look persists.
            if (lid>0.54 && pointer.y<opening.x && pointer.y>opening.y) {
                ctl.dwell = min(CE_HOVER_SECONDS,ctl.dwell+dt);
                if (ctl.dwell>=CE_HOVER_SECONDS) ctl.locked = 1.0;
            }
        }
    }
    bool holding = ctl.locked>0.5;
    ctl.curious = clamp(ctl.curious + dt*(holding ? 4.3 : -4.8),0.0,1.0);
    if (holding) ctl.lookTime = mod(ctl.lookTime+dt,6.0*CE_LOOK_BEAT);
    else if (ctl.curious<=0.0) ctl.lookTime = 0.0;
    return ctl;
}

vec2 ceLookAround(float lookTime) {
    int target = int(floor(lookTime/CE_LOOK_BEAT))%6;
    int source = (target+5)%6;
    float arc = smoothstep(0.030,0.245,mod(lookTime,CE_LOOK_BEAT));
    return mix(ceLooks[source],ceLooks[target],arc);
}

CeScene cePose(float t, CeControl ctl) {
    CeScene s;
    s.t = t;
    float curiosity = smoothstep(0.0,1.0,ctl.curious);
    vec2 idleGlance = clamp(0.30*ctl.anchor,vec2(-0.12,-0.09),vec2(0.12,0.09));
    vec2 aim = mix(ctl.aim,idleGlance+ceLookAround(ctl.lookTime),curiosity);
    s.gaze = ceOrientation(aim);
    s.irisCenter = ceProjectedPupil(s.gaze);
    s.cursor = ctl.aim;
    s.pulse = 0.85*ceBell(mod(t,1.04),0.24,0.10);
    s.lid = ceRestLid(t);
    s.pupil = mix(ceRestPupil(t),0.445+0.022*sin(ctl.lookTime*6.2831853/(6.0*CE_LOOK_BEAT)),curiosity);
    s.slit = curiosity;
    s.zoom = 1.0;
    s.panic = 0.0;
    s.stare = 0.0;
    s.shake = vec2(0.0);
    // Short spatial tearing/RGB pulses, mostly as the gaze settles. No dimming.
    float beat = mod(ctl.lookTime,CE_LOOK_BEAT);
    float split = 0.82*ceBell(beat,0.24,0.085) + 0.27*ceBell(beat,0.40,0.046);
    s.tear = CE_GLITCH_GAIN*curiosity*split;
    s.flicker = 1.0;
    return s;
}
#endif

vec2 ceLids(float x, float openness) {
    float arc = pow(max(0.0,1.0-x*x),0.83);
    float skew = 0.042*x-0.053*x*x;
    float seam = skew-0.022*arc;
    return vec2(seam+0.298*arc*openness,seam-0.221*arc*openness);
}

float ceDrip(vec2 p, float t, float x, float birth, float limit, float size) {
    float elapsed = t-birth;
    if (elapsed <= 0.0 || abs(p.x-x)>0.076) return 0.0;
    float lidY = ceLids(x/CE_WIDTH,0.94).y;
    float y = lidY-p.y;
    float extent = min(limit,elapsed*(0.125+0.017*sin(elapsed*1.5)));
    float width = size*(0.50+0.50*exp(-13.0*max(0.0,y)));
    float xTip = p.x-x-0.013*sin(y*17.0)-0.009*sin(y*6.0);
    float thread = (1.0-smoothstep(0.29*width,width,abs(xTip)))*smoothstep(-0.013,0.017,y)
                 *(1.0-smoothstep(extent-0.014,extent+0.003,y));
    float head = exp(-dot(vec2(xTip/size,(y-extent)/(size*1.27)),vec2(xTip/size,(y-extent)/(size*1.27)))*2.1);
    return max(thread*(0.50+0.31*sin(35.0*y+0.7)),head)*smoothstep(0.0,0.18,elapsed);
}

float ceAtan(vec2 p) {
    return atan(p.y,abs(p.x)<0.000001 ? 0.000001 : p.x);
}

// RGB pigment plus ink density (used to select the actual ASCII glyph).
vec4 ceField(vec2 p, float seed, CeScene s) {
    float x = p.x/CE_WIDTH;
    vec2 lid = ceLids(x,s.lid);
    float top = lid.x, bottom = lid.y;
    float rim = min(abs(p.y-top),abs(p.y-bottom));
    float corner = 1.0-smoothstep(0.93,1.02,abs(x));
    float aperture = smoothstep(-0.007,0.012,min(top-p.y,p.y-bottom))*corner;
    aperture *= smoothstep(0.023,0.14,s.lid);

    vec2 relief = (p+vec2(0,0.02))*vec2(1.48,2.04);
    float face = exp(-2.02*dot(relief,relief));
    float small = ceNoise(p*vec2(27,36)+vec2(41.0,-1.0));
    float large = ceNoise(p*vec2(7.0,9.0)+vec2(-13.0,13.0));
    float faintPore = smoothstep(0.56,0.96,seed)*0.125;
    float squirm = 0.006*sin(23.0*p.x+0.73*s.t)+0.005*sin(13.0*p.x-16.0*p.y);
    float foldSource = p.y-(p.y>0.0 ? top*0.59 : bottom*0.83) + squirm;
    float folds = pow(0.5+0.5*cos(91.0*abs(foldSource)+3.0*large),9.0);
    float skin = face*(0.074+0.17*large+0.07*small+faintPore);
    skin *= 0.78+0.22*smoothstep(0.01,0.095,rim);
    skin -= 0.097*folds*face*smoothstep(0.02,0.11,rim);
    float fracture = abs(small-0.49);
    float crackFade = face*smoothstep(0.37,0.74,large)*smoothstep(0.025,0.12,rim);
    float cracks = (1.0-smoothstep(0.015,0.065,fracture))*crackFade;
    float rimLine = corner*exp(-99.0*rim);
    skin = skin*(1.0-0.84*cracks) + rimLine*(0.09+0.11*small);
    // The curved lashes cut irregular holes in the lifted pencil fold.
    float above = p.y-top;
    if (above>0.0 && above<0.082 && abs(x)<0.97) {
        float lashX = p.x*47.0 - above*(22.0*x+7.0*sin(x*2.7));
        float blade = 1.0-smoothstep(0.053,0.17,abs(fract(lashX)-0.53));
        float reach = (0.025+0.053*ceHash(vec2(floor(lashX),11.0)))*sqrt(max(0.0,1.0-x*x));
        skin *= 1.0-0.85*blade*(1.0-smoothstep(0.65*reach,reach+0.001,above));
    }
    float wax = ceSat(0.28+0.30*rimLine+0.24*cracks+0.17*folds);
    vec3 pigment = mix(vec3(0.86,0.76,0.71),vec3(0.95,0.073,0.125),wax);
    float lum = max(0.0,skin);

    if (aperture > 0.001) {
        vec2 xy = p/CE_RADIUS;
        float nz = sqrt(max(0.0,1.0-dot(xy,xy)));
        vec2 rotatedX = vec2(xy.x*s.gaze.x-nz*s.gaze.y, xy.x*s.gaze.y+nz*s.gaze.x);
        vec2 rotatedY = vec2(xy.y*s.gaze.z-rotatedX.y*s.gaze.w, xy.y*s.gaze.w+rotatedX.y*s.gaze.z);
        float theta = acos(clamp(rotatedY.y,-1.0,1.0));
        float phi = ceAtan(vec2(rotatedX.x,rotatedY.x));
        float fibreA = 0.5+0.5*sin(phi*67.0+3.8*sin(phi*11.0)+theta*31.0-s.pupil*6.0);
        float fibreB = 0.5+0.5*sin(phi*31.0-theta*26.0+sin(phi*6.0)*2.9);
        float irisR = CE_IRIS_ANGLE;
        float radius = theta/irisR;
        float irisMix = 1.0-smoothstep(0.94,1.045,radius);
        float iris = (0.37+0.50*fibreA+0.13*fibreB)*(0.97-0.76*smoothstep(0.87,1.015,radius));
        iris += 0.28*exp(-28.0*abs(radius-(s.pupil*0.91+0.22+0.04*sin(phi*12.0))));

        float vesselWarp = 0.13*sin(12.0*theta+4.2*phi)+0.075*sin(31.0*theta-3.0*phi);
        float thin = abs(sin(16.0*(phi+vesselWarp)+1.7*sin(6.0*phi)));
        float fork = abs(sin(23.0*phi-18.0*theta+2.4*sin(5.0*phi+12.0*theta)));
        float veins = max(1.0-smoothstep(0.015,0.26,thin),
                         0.54*(1.0-smoothstep(0.025,0.18,fork)));
        veins *= smoothstep(0.44,0.79,theta)*(0.72+0.28*s.pulse);
        float sclera = (0.52+0.39*sqrt(nz))*(0.79+0.21*seed)*(1.0-0.50*veins);
        float shade = 0.58+0.42*smoothstep(0.006,0.141,top-p.y);
        vec3 whiteInk = mix(CE_BONE,vec3(1.0,0.084,0.160),0.87*veins);
        vec3 irisInk = mix(vec3(0.64,0.012,0.039),vec3(1.0,0.178,0.130),0.3+0.55*fibreB);

        vec2 pupilAxes = max(vec2(0.032),sin(irisR*s.pupil)*mix(vec2(1.0),vec2(0.31,1.80),s.slit));
        float wobble = 1.0+0.045*sin(phi*5.0+s.t*6.3)+0.028*sin(phi*9.0-s.t*9.1);
        vec2 pupilUv = vec2(rotatedX.x,rotatedY.x)/pupilAxes;
        pupilUv.x *= 1.0+0.57*s.slit*ceSq(ceSat(abs(pupilUv.y))); // taper the ends
        float hole = length(pupilUv)/wobble;
        float pupil = 1.0-smoothstep(0.92,1.045,hole);
        float rimFire = exp(-ceSq((hole-1.085)/0.143))*irisMix;
        float abyss = smoothstep(0.24,0.83,s.panic) * pupil;
        float inside = mix(sclera,iris,irisMix)*shade;
        inside = inside*(1.0-pupil)+rimFire*(0.23+0.31*s.panic);
        inside += abyss*(0.03+0.125*ceSq(0.5+0.5*sin(hole*15.2+s.t*10.2)))*smoothstep(0.10,0.74,hole);

        vec2 glint = (p-vec2(-0.119,0.115))/vec2(0.049,0.0285);
        vec2 pinpoint = (p-0.19*s.cursor-vec2(0.010,0.037))/vec2(0.018,0.021);
        float reflected = (0.91*exp(-dot(glint,glint))+0.50*exp(-dot(pinpoint,pinpoint)))
                        *(1.0-0.68*s.panic)*(1.0-0.63*s.stare);
        reflected *= 1.0-0.86*s.slit*pupil; // preserve the dark slit under highlights
        vec3 eyeInk = mix(mix(whiteInk,irisInk,irisMix),vec3(0.87,0.022,0.050),pupil);
        eyeInk = mix(eyeInk,vec3(1.0,0.227,0.125),rimFire*0.46);
        eyeInk = mix(eyeInk,vec3(1.0,0.979,0.905),ceSat(reflected*1.55));
        pigment = mix(pigment,eyeInk,aperture);
        lum = mix(lum,inside+reflected,aperture);
    }
    float drip = max(ceDrip(p,s.t,-0.164,3.40,0.30,0.014),
                 max(ceDrip(p,s.t,0.140,6.90,0.37,0.013),ceDrip(p,s.t,-0.053,10.30,0.22,0.014)));
    pigment = mix(pigment,vec3(1.0,0.028,0.061),ceSat(drip*1.55));
    pigment = mix(pigment,CE_RED,0.88*s.stare);
    lum = max(lum,drip*0.78);
    lum *= mix(1.0,1.19,s.stare);
    return vec4(pigment,clamp(lum,0.0,1.2));
}

float cePrint(int index, vec2 cellUv) {
    vec2 xy = vec2(cellUv.x,1.0-cellUv.y)*vec2(6.20,8.80)-vec2(0.60,0.90);
    ivec2 dotXY = ivec2(floor(xy));
    if (dotXY.x<0 || dotXY.x>=5 || dotXY.y<0 || dotXY.y>=7) return 0.0;
    uvec2 word = ceGlyphs[clamp(index,0,23)];
    uint bit = uint(5*dotXY.y+dotXY.x);
    uint hit = bit<20u ? (word.x>>bit)&1u : (word.y>>(bit-20u))&1u;
    vec2 fractDot = abs(fract(xy)-0.5);
    return float(hit)*(0.91+0.09*(1.0-2.0*max(fractDot.x,fractDot.y)));
}

vec3 ceImpression(vec2 px, vec2 cellSize, float fit, float rowSlip, float corrupt, CeScene s) {
    vec2 grid = (px+vec2(rowSlip,0.0))/cellSize;
    vec2 id = floor(grid);
    vec2 uv = (id+0.5)*cellSize/fit;
    vec2 world = (uv-s.shake)/s.zoom;
    float rnd = ceHash(id+vec2(69.0,7.0));
    vec4 ink = ceField(world,rnd,s);
    float inkWell = clamp(ink.a+(rnd-0.5)*0.14*min(1.0,ink.a*4.0),0.0,1.0);
    int glyph = inkWell<0.075 ? 0 : int(floor(1.0+inkWell*14.99));
    if (ink.a>0.105 && rnd<corrupt*0.39) {
        glyph = 16+int(floor(8.0*ceHash(id+vec2(floor(s.t*22.0),173.0))));
    }
    float inkMask = cePrint(glyph,fract(grid));
    float density = pow(ink.a,0.84);
    // A little ink fill between letters keeps the iris and shadows legible.
    float trace = density*(inkMask*1.17+0.112*ceSat(density*1.15));
    return ink.rgb*trace;
}

float ceArrowShape(vec2 p) {
    const vec2 poly[7] = vec2[7](vec2(0,0),vec2(0,34),vec2(9,26),vec2(15,40),vec2(21,37),vec2(15,23),vec2(27,23));
    float d2 = 1e6, signD = 1.0;
    for (int i=0; i<7; ++i) {
        vec2 a = poly[i], b = poly[(i+6)%7];
        vec2 edge = b-a, rel = p-a;
        vec2 closest = rel-edge*ceSat(dot(rel,edge)/dot(edge,edge));
        d2 = min(d2,dot(closest,closest));
        bvec3 w = bvec3(p.y>=a.y,p.y<b.y,edge.x*rel.y>edge.y*rel.x);
        if (all(w)||all(not(w))) signD = -signD;
    }
    return signD*sqrt(d2);
}

vec3 ceRenderPointer(vec3 color, vec2 pos, float fit) {
    float scale = clamp(fit/960.0,0.52,1.28);
    if (dot(pos,pos)>ceSq(49.0*scale)) return color;
    float edge = ceArrowShape(vec2(pos.x,-pos.y)/scale)*scale;
    float border = 1.0-smoothstep(0.65,1.65,edge);
    float inside = 1.0-smoothstep(-0.65,0.48,edge);
    color = mix(color,vec3(0.008),0.98*border);
    return mix(color,vec3(0.98,0.95,0.88),inside);
}

// ===== Buffer A =====
void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    ivec2 cell = ivec2(fragCoord);
    if (cell.y!=0 || cell.x>2 || iResolution.x<3.0) {
        fragColor = vec4(0.0);
        return;
    }
    vec2 size = max(iResolution.xy/CE_STATE_SCALE,vec2(1.0));
    bool valid = ceTrackable(iMouse.xy,size);
    vec2 pos = cePointer(iMouse.xy,size);
    bool down = iMouse.z>0.0; // active only on a runtime that actually supplies it
    vec4 a = texelFetch(iChannel0,ivec2(0,0),0);
    vec4 b = texelFetch(iChannel0,ivec2(1,0),0);
    vec4 c = texelFetch(iChannel0,ivec2(2,0),0);
    CeControl ctl;
    if (iFrame<1 || c.x<0.5) {
        ctl = ceRestState(valid ? pos : vec2(0.0));
        ctl.button = down ? 1.0 : 0.0;
    } else {
        ctl = ceUnpack(a,b,c);
    }
    // The cap also avoids a spurious trigger on the first frame after resume.
    ctl = ceUpdate(ctl,pos,valid,down,clamp(iTimeDelta,0.0,0.067),mod(iTime,491.0));
    if (cell.x==0) fragColor = vec4(ctl.aim,ctl.age,ctl.dwell);
    else if (cell.x==1) fragColor = vec4(ctl.anchor,ctl.locked,ctl.outsideFor);
    else fragColor = vec4(1.0,ctl.button,ctl.curious,ctl.lookTime);
}

// ===== Image =====
void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 size = max(vec2(1.0),iResolution.xy);
    float fit = ceFit(size);
    vec2 px = fragCoord-cePivot(size);
    vec2 mouse = cePointer(iMouse.xy,size);
    bool valid = ceTrackable(iMouse.xy,size);
    CeControl ctl = ceRestState(valid ? mouse : vec2(0.0));
    vec2 stateSize = iChannelResolution[0].xy;
    vec2 expected = max(vec2(1.0),floor(size*CE_STATE_SCALE+0.5));
    if (stateSize.x>=3.0 && distance(stateSize,expected)<0.6) {
        vec4 a = texelFetch(iChannel0,ivec2(0,0),0);
        vec4 b = texelFetch(iChannel0,ivec2(1,0),0);
        vec4 c = texelFetch(iChannel0,ivec2(2,0),0);
        if (c.x>0.5) ctl = ceUnpack(a,b,c);
    }
    float t = iTime;
    CeScene s = cePose(t,ctl);
    float cellW = max(5.0,floor(fit/CE_COLUMNS+0.5));
    vec2 cell = vec2(cellW,max(8.0,floor(cellW*1.61+0.5)));
    float row = floor(px.y/cell.y);
#ifdef CE_ENABLE_ANGER
    float frameTick = floor(ctl.age*27.0);
#else
    float frameTick = floor(ctl.lookTime*27.0);
#endif
    float kick = step(1.0-0.54*s.tear,ceHash(vec2(row,frameTick)))*s.tear;
    float slip = floor((ceHash(vec2(row-31.0,frameTick))-0.5)*10.0*kick+0.5)*cell.x;
    vec3 col = ceImpression(px,cell,fit,slip,kick,s);
    if (s.tear>0.15) {
        float sep = min(17.0,cellW*(0.55+2.1*s.tear));
        vec3 shifted = ceImpression(px+vec2(sep,0.0),cell,fit,slip,kick,s);
        col = mix(col,vec3(col.r,shifted.g,shifted.b*1.18),smoothstep(0.11,0.66,s.tear)*0.72);
    }
    vec2 scenePoint = (px/fit-s.shake)/s.zoom;
    vec2 corona = (scenePoint-s.irisCenter)*vec2(5.1,5.8);
#ifdef CE_ENABLE_ANGER
    float charge = smoothstep(0.0,CE_HOVER_SECONDS,ctl.dwell);
#else
    float charge = 0.30*s.slit;
#endif
    float glow = exp(-dot(corona,corona)*2.05)*(0.055+0.22*s.panic+0.028*charge);
    col += vec3(0.82,0.021,0.055)*glow*smoothstep(0.07,0.53,s.lid)*(0.67+0.33*s.pupil);
    float scan = 0.955+0.045*cos(fragCoord.y*2.0943951);
    float vignette = 1.0-0.48*smoothstep(0.41,1.02,length((fragCoord/size-0.5)*vec2(1.37,1.11)));
    col *= vignette*scan*s.flicker;
    if (uCeShowPointer>0.5 && valid) col = ceRenderPointer(col,px-mouse*fit,fit);
    fragColor = vec4(clamp(col,0.0,1.0),1.0);
}
