// GOLDFISH · GLSL port for neowall (Shadertoy format)
// Original Python script by JIN2 (@jin_22ee)
//
// The six fish and the bubbles are evaluated once per ASCII cell in Buffer A
// at a quarter of the screen; Image only stamps the glyphs. Every fish rides
// a closed Lissajous orbit, so the shoal never teleports and never restarts.

const float PI   = 3.14159265;
const float TAU  = 6.28318530;

// One ASCII cell is a few texels of the quarter-size Buffer A; the count is
// derived from the buffer so the grid keeps the original ~92 rows.
const float CELL_ROWS = 92.0;

vec2 cellTexels(vec2 bufRes) {
    float h = max(1.0, floor(bufRes.y / CELL_ROWS));
    float w = max(1.0, floor(h * 0.62 + 0.5));
    return vec2(w, h);
}

// Цвета тегов
const vec3 COL_RED    = vec3(236.0,  64.0,  14.0) / 255.0;
const vec3 COL_BODY   = vec3(255.0, 112.0,  20.0) / 255.0;
const vec3 COL_GOLD   = vec3(255.0, 196.0,  64.0) / 255.0;
const vec3 COL_BELLY  = vec3(255.0, 206.0, 128.0) / 255.0;
const vec3 COL_FIN1   = vec3(255.0, 124.0,  32.0) / 255.0;
const vec3 COL_FIN2   = vec3(255.0, 182.0, 100.0) / 255.0;
const vec3 COL_FIN3   = vec3(252.0, 242.0, 222.0) / 255.0;
const vec3 COL_IRIS   = vec3(255.0, 196.0,  80.0) / 255.0;
const vec3 COL_PUPIL  = vec3( 40.0,  24.0,  20.0) / 255.0;
const vec3 COL_SHINE  = vec3(255.0, 255.0, 255.0) / 255.0;
const vec3 COL_LIP    = vec3(255.0, 150.0, 110.0) / 255.0;
const vec3 COL_BUBBLE = vec3(196.0, 226.0, 255.0) / 255.0;
const vec3 COL_GLINT  = vec3(255.0, 250.0, 220.0) / 255.0;
const vec3 COL_HILITE = vec3(255.0, 238.0, 150.0) / 255.0;

// Packed colour ids. Keeping a number instead of a vec3 lets the cell pass
// carry the whole result in one RGBA16F texel.
const int CID_NONE   = 0;
const int CID_BODY   = 1;
const int CID_RED    = 2;
const int CID_GOLD   = 3;
const int CID_BELLY  = 4;
const int CID_FIN1   = 5;
const int CID_FIN2   = 6;
const int CID_FIN3   = 7;
const int CID_IRIS   = 8;
const int CID_PUPIL  = 9;
const int CID_SHINE  = 10;
const int CID_LIP    = 11;
const int CID_BUBBLE = 12;
const int CID_GLINT  = 13;
const int CID_HILITE = 14;

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float smooth01(float x) {
    x = clamp(x, 0.0, 1.0);
    return x * x * (3.0 - 2.0 * x);
}

vec3 rotY(vec3 p, float a) {
    float c = cos(a), s = sin(a);
    return vec3(c * p.x + s * p.z, p.y, -s * p.x + c * p.z);
}

vec3 rotZ(vec3 p, float a) {
    float c = cos(a), s = sin(a);
    return vec3(c * p.x - s * p.y, s * p.x + c * p.y, p.z);
}

// Процедурный 5x7 ASCII-шрифт
float glyphPixel(int id, ivec2 p) {
    if (p.x < 0 || p.x > 4 || p.y < 0 || p.y > 6) return 0.0;
    int row = 0;
    int y = 6 - p.y;

    if (id == 0) return 0.0;
    else if (id == 1)  { row = (y == 6) ? 4 : 0; }                                              // '.'
    else if (id == 2)  { row = (y == 2 || y == 5) ? 4 : 0; }                                    // ':'
    else if (id == 3)  { row = (y == 3) ? 14 : 0; }                                             // '-'
    else if (id == 4)  { row = (y >= 1 && y <= 5) ? 4 : 0; }                                    // '|'
    else if (id == 5)  { if (y == 1) row = 1; else if (y == 2) row = 2; else if (y == 3) row = 4; else if (y == 4) row = 8; else if (y == 5) row = 16; } // '/'
    else if (id == 6)  { if (y == 1) row = 16; else if (y == 2) row = 8; else if (y == 3) row = 4; else if (y == 4) row = 2; else if (y == 5) row = 1; } // '\'
    else if (id == 7)  { if (y == 3) row = 14; else if (y == 2 || y == 4) row = 4; }            // '+'
    else if (id == 8)  { if (y == 2 || y == 4) row = 10; else if (y == 3) row = 14; else if (y == 1 || y == 5) row = 4; } // '*'
    else if (id == 9)  { if (y == 2 || y == 5) row = 10; else if (y == 3 || y == 4) row = 4; }  // 'x'
    else if (id == 10) { if (y == 2 || y == 5) row = 14; else if (y == 3 || y == 4) row = 17; } // 'o'
    else if (id == 11) { if (y == 2 || y == 4) row = 31; else if (y >= 1 && y <= 5) row = 10; } // '#'
    else if (id == 12) { if (y == 1 || y == 3 || y == 5) row = 14; else if (y == 2 || y == 4) row = 17; } // '8'
    else if (id == 13) { if (y == 1 || y == 3 || y == 5) row = 30; else if (y == 2 || y == 4) row = 17; } // 'B'
    else if (id == 14) { if (y == 1) row = 25; else if (y == 2) row = 26; else if (y == 3) row = 4; else if (y == 4) row = 11; else if (y == 5) row = 19; } // '%'

    return float((row >> (4 - p.x)) & 1);
}

int pickFill(int level, float pick) {
    if (level == 0) return (pick > 0.5) ? 2 : 1;
    if (level == 1) return (pick > 0.5) ? 9 : 7;
    if (level == 2) return (pick > 0.5) ? 10 : 11;
    return (pick > 0.5) ? 12 : (pick > 0.25) ? 13 : 14;
}

// --- Closed orbits for the six fish ---
// A Lissajous path returns exactly to where it started, so the shoal can run
// forever with no jump. Vel is the analytic derivative, which also makes the
// heading smoother than sampling the position twice. The lanes are explicit:
// with hashed centres the fish drifted together into one blob.
vec3 fishCentre(int i) {
    if (i == 0) return vec3(-0.45, 0.10,  0.25); // big, close to the camera
    if (i == 1) return vec3( 1.55, 0.72, -1.35);
    if (i == 2) return vec3(-1.70, -0.62, -0.85);
    if (i == 3) return vec3( 0.35, -0.55, -2.15);
    if (i == 4) return vec3( 2.05, -0.35, -1.85);
    return vec3(-1.85, 0.62, -2.05);              // i == 5
}

vec3 fishAmp(int i) {
    if (i == 0) return vec3(1.55, 0.32, 0.55);
    if (i == 1) return vec3(0.85, 0.22, 0.40);
    if (i == 2) return vec3(0.70, 0.26, 0.35);
    if (i == 3) return vec3(0.90, 0.20, 0.30);
    if (i == 4) return vec3(0.65, 0.24, 0.45);
    return vec3(0.75, 0.22, 0.38);
}

float fishOmega(int i) {
    if (i == 0) return 0.17;
    if (i == 1) return 0.24;
    if (i == 2) return 0.21;
    if (i == 3) return 0.28;
    if (i == 4) return 0.19;
    return 0.23;
}

vec3 fishPos(int i, float t) {
    float fi = float(i);
    vec3 c = fishCentre(i);
    vec3 a = fishAmp(i);
    float w = fishOmega(i);
    vec3 ph = TAU * vec3(
        hash11(fi * 3.7 + 1.0),
        hash11(fi * 5.9 + 2.0),
        hash11(fi * 8.3 + 3.0)
    );
    return c + vec3(
        a.x * sin(w * t + ph.x),
        a.y * sin(2.0 * w * t + ph.y),
        a.z * sin(w * t + ph.z)
    );
}

vec3 fishVel(int i, float t) {
    float fi = float(i);
    vec3 a = fishAmp(i);
    float w = fishOmega(i);
    vec3 ph = TAU * vec3(
        hash11(fi * 3.7 + 1.0),
        hash11(fi * 5.9 + 2.0),
        hash11(fi * 8.3 + 3.0)
    );
    return vec3(
        a.x * w * cos(w * t + ph.x),
        2.0 * a.y * w * cos(2.0 * w * t + ph.y),
        a.z * w * cos(w * t + ph.z)
    );
}

float fishSize(int i) {
    if (i == 0) return 1.00;
    if (i == 1) return 0.55;
    if (i == 2) return 0.80;
    if (i == 3) return 0.50;
    if (i == 4) return 0.55;
    return 1.05;
}

// --- 3D SDF одной золотой рыбки (в локальных координатах, морда смотрит в +X) ---
// Возвращает vec2(dist, partId): 0=body, 1=eye, 2=tail, 3=dorsal, 4=ventral/pectoral, 5=lip
vec2 sdFish(vec3 p, float t, float tailPhase, float bend, out float finR) {
    finR = 0.0;
    // Изгиб позвоночника по Z
    float kWave = clamp((0.40 - p.x) / 0.80, 0.0, 1.8);
    float zWave = (0.045 * kWave * kWave * sin(tailPhase - 3.2 * kWave) + bend * 0.07 * kWave * kWave);
    vec3 q = vec3(p.x, p.y, p.z - zWave);

    // 1. Тело (обтекаемый эллипсоид с округлым животом и сужением к хвосту)
    float bx = clamp((q.x + 0.38) / 0.78, 0.0, 1.0);
    float hh = 0.24 * sin(PI * pow(bx, 0.75)) + 0.025;
    float midY = 0.02 * sin(PI * bx) - 0.02;
    float hw = 0.78 * hh * pow(clamp((0.40 - q.x) / 0.14, 0.0, 1.0), 0.45) + 0.01;
    vec3 bq = vec3((q.x - 0.01) / 0.41, (q.y - midY) / max(hh, 0.02), q.z / max(hw, 0.015));
    float dBody = (length(bq) - 1.0) * 0.14;

    // 2. Губы (открываются и закрываются)
    float gulp = 0.5 + 0.5 * sin(t * 4.2);
    float dLip = length(vec2(length(q.yz - vec2(0.05, 0.0)) - (0.016 + 0.012 * gulp), q.x - 0.39)) - 0.012;

    // 3. Глаза (выпуклые с двух сторон)
    vec3 eq = vec3(q.x - 0.27, q.y - 0.06, abs(q.z) - 0.105);
    float dEye = length(eq) - 0.048;

    // 4. Вуалевый хвост (раздвоенный, плавно колышется)
    vec3 tq = q - vec3(-0.36, -0.06, 0.0);
    float tLen = length(tq.xy);
    float tAng = atan(tq.y, -tq.x);
    float tailReach = 0.56 * (0.72 + 0.28 * cos(tAng * 2.2 - 0.4));
    float tailZ = tq.z - 0.025 * tLen * sin(t * 3.5 + tAng * 6.0);
    float dTail = max(max(tLen - tailReach, tq.x - 0.02), abs(tailZ) - 0.012);
    dTail = max(dTail, abs(tAng + 0.2) - 1.15);

    // 5. Спинной плавник (Dorsal)
    vec3 dq = q - vec3(-0.18, 0.24, 0.0);
    float dDorsal = max(length(vec2(dq.x / 0.24, dq.y / 0.19)) - 1.0, abs(dq.z - 0.018 * sin(t * 2.3 - dq.x * 16.0)) - 0.01);
    dDorsal = max(dDorsal, -q.y + 0.12);

    // 6. Брюшные и грудные плавники
    vec3 vq = vec3(q.x + 0.08, q.y + 0.27, abs(q.z) - 0.08 - 0.04 * sin(t * 2.2));
    float dPelv = max(length(vec2(vq.x / 0.11, vq.y / 0.19)) - 1.0, abs(vq.z) - 0.012);

    float d = dBody;
    float pid = 0.0;
    if (dEye < d)    { d = dEye;    pid = 1.0; }
    if (dLip < d)    { d = dLip;    pid = 5.0; }
    if (dTail < d)   { d = dTail;   pid = 2.0; finR = clamp(tLen / max(tailReach, 0.1), 0.0, 1.0); }
    if (dDorsal < d) { d = dDorsal; pid = 3.0; finR = clamp(length(dq.xy) / 0.26, 0.0, 1.0); }
    if (dPelv < d)   { d = dPelv;   pid = 4.0; finR = clamp(length(vq.xy) / 0.22, 0.0, 1.0); }

    return vec2(d, pid);
}

vec3 calcFishNormal(vec3 p, float t, float tp, float bend) {
    float dummy;
    vec2 e = vec2(0.004, 0.0);
    return normalize(vec3(
        sdFish(p + e.xyy, t, tp, bend, dummy).x - sdFish(p - e.xyy, t, tp, bend, dummy).x,
        sdFish(p + e.yxy, t, tp, bend, dummy).x - sdFish(p - e.yxy, t, tp, bend, dummy).x,
        sdFish(p + e.yyx, t, tp, bend, dummy).x - sdFish(p - e.yyx, t, tp, bend, dummy).x
    ));
}

vec3 projectPoint(vec3 p, vec3 eye, vec3 right, vec3 up, vec3 fwd, float aspect) {
    vec3 rel = p - eye;
    float z = dot(rel, fwd);
    float zz = max(z, 0.2);
    float F = 2.9;
    float sx = 0.5 + (dot(rel, right) / zz) * F * 0.5 / aspect;
    float sy = 0.5 + (dot(rel, up)    / zz) * F * 0.5;
    return vec3(sx, sy, z);
}

// Everything below runs once per ASCII cell and packs
// (char, luminance, colour id, glow) for the Image pass.
vec4 cellScene(vec2 fragCoord, vec2 cellTexels) {
    float t = iTime;
    float aspect = iResolution.x / iResolution.y;

    vec2 cellSize = cellTexels;
    vec2 cellIdx = floor(fragCoord / cellSize);

    // Only the top-left texel of a cell does the work.
    ivec2 ip = ivec2(fragCoord);
    ivec2 ct = ivec2(cellSize);
    if (ip.x - ct.x * (ip.x / ct.x) != 0 || ip.y - ct.y * (ip.y / ct.y) != 0) return vec4(0.0);

    vec2 cellUV = (cellIdx + 0.5) * cellSize / iResolution.xy;
    float h = hash21(cellIdx);

    vec3 eye    = vec3(0.0, 0.05, 4.2);
    vec3 target = vec3(0.0, 0.0, 0.0);
    vec3 fwd    = normalize(target - eye);
    vec3 right  = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up     = cross(right, fwd);

    float F = 2.9;
    vec2 ndc = (cellUV - 0.5) * 2.0;
    vec3 rd = normalize(fwd * F + right * (ndc.x * aspect) + up * ndc.y);

    vec3 LIGHT = normalize(vec3(-0.55, 0.70, 0.45));
    vec3 HALF  = normalize(LIGHT + vec3(0.0, 0.0, 1.0));

    int   outChar = 0;
    float outLum  = 0.0;
    int   outColorId = CID_NONE;
    float bestZ   = 99.0;
    float glowAmt = 0.0;

    // 1. Реймаршинг 6 золотых рыбок
    for (int i = 0; i < 6; i++) {
        vec3 pos = fishPos(i, t);
        vec3 vel = fishVel(i, t);
        float sz = fishSize(i);

        // Быстрая проверка пересечения со сферой рыбки
        vec3 oc = pos - eye;
        float bProj = dot(oc, rd);
        if (bProj < 0.2) continue;
        float distSq = dot(oc, oc) - bProj * bProj;
        float boundR = 1.05 * sz;
        if (distSq > boundR * boundR) continue;

        // Analytic velocity: smooth heading, no sampling jitter.
        float yaw   = atan(-vel.z, vel.x + 1e-4);
        float pitch = clamp(atan(vel.y, length(vel.xz) + 0.15), -0.35, 0.35);
        float speed = length(vel) * 4.0;
        float tailPhase = t * (4.2 + 2.5 * clamp(speed, 0.0, 1.0)) + float(i) * 1.7;
        float bend = clamp(sin(t * 0.9 + float(i)), -0.4, 0.4);

        float tStart = max(0.2, bProj - boundR);
        float tEnd   = min(bestZ, bProj + boundR);
        float marchT = tStart;

        for (int s = 0; s < 32; s++) {
            vec3 wp = eye + rd * marchT;
            vec3 lp = rotZ(rotY(wp - pos, -yaw), -pitch) / sz;
            float finR;
            vec2 res = sdFish(lp, t, tailPhase, bend, finR);
            if (res.x < 0.005) {
                bestZ = marchT;
                vec3 nLocal = calcFishNormal(lp, t, tailPhase, bend);
                vec3 nWorld = rotY(rotZ(nLocal, pitch), yaw);

                float lit = max(dot(nWorld, LIGHT), 0.0);
                float pid = res.y;
                vec3 col = COL_BODY;
                float sh = 0.70 + 0.32 * lit;
                bool sparkle = false;

                if (pid < 0.5) {
                    // Тело с чешуёй и бликами
                    float yLoc = clamp(lp.y / 0.22, -1.0, 1.0);
                    float sr = lp.x / 0.032;
                    float sc = atan(lp.y, lp.z) / TAU * 36.0 + 0.5 * mod(floor(sr), 2.0);
                    float scaleEdge = clamp(1.0 - length(vec2(fract(sr) - 0.5, fract(sc) - 0.5)) * 1.8, 0.0, 1.0);
                    float scaleId = mod(floor(sr) * 131.0 + floor(sc) * 17.0, 97.0);

                    if (yLoc > 0.52) col = COL_RED;
                    else if (yLoc < -0.58) col = COL_BELLY;
                    else if (scaleEdge > 0.35 && abs(lp.x) < 0.35) col = COL_GOLD;

                    sh = (0.70 + 0.32 * lit + 0.12 * scaleEdge) * (0.74 + 0.26 * max(nWorld.z, 0.0));
                    float spec = pow(max(dot(nWorld, HALF), 0.0), 22.0) * (0.3 + 0.7 * scaleEdge);
                    bool flash = (sin(t * 5.0 + scaleId * 2.3) > 0.96) && (nWorld.z > 0.25);

                    if (flash) {
                        col = COL_GLINT; sh = 1.0; sparkle = true;
                    } else if (spec > 0.35) {
                        col = (spec > 0.75) ? COL_GLINT : COL_HILITE;
                        sh += 0.6 * spec;
                    }
                } else if (pid < 1.5) {
                    // Глаз: радужка, зрачок, блик
                    vec2 ep = lp.xy - vec2(0.27, 0.06);
                    float er = length(ep) / 0.048;
                    if (length(ep - vec2(0.015, 0.015)) < 0.012) { col = COL_SHINE; sh = 1.0; }
                    else if (er < 0.55) { col = COL_PUPIL; sh = 0.25; }
                    else { col = COL_IRIS; sh = 0.95; }
                } else if (pid > 4.5) {
                    col = COL_LIP; sh = 0.95;
                } else {
                    // Полупрозрачные вуалевые плавники с лучами
                    float ray = pow(max(cos(atan(lp.y, lp.x) * 28.0), 0.0), 6.0);
                    col = (finR < 0.45) ? COL_FIN1 : (finR < 0.75) ? COL_FIN2 : COL_FIN3;
                    if (ray > 0.5) col = mix(col, COL_FIN3, 0.5);
                    sh = (0.85 - 0.32 * finR + 0.18 * ray);
                }

                float fresnel = abs(dot(nWorld, -rd));
                bool isEdge = (pid < 0.5) && (fresnel < 0.26);
                int level = clamp(int(sh * 3.2), 0, 3);
                float anim = floor(t * 4.0 + h * 11.0);
                int ch = pickFill(level, hash11(h * 71.0 + anim));
                if (isEdge) {
                    ch = (abs(nWorld.x) > 2.0 * abs(nWorld.y)) ? 4 :
                         (abs(nWorld.y) > 2.0 * abs(nWorld.x)) ? 3 :
                         (nWorld.x * nWorld.y > 0.0) ? 5 : 6;
                }
                if (sparkle) ch = 8; // '*'
                if (pid >= 2.0 && pid <= 4.0 && finR > 0.72) {
                    ch = (sh > 0.45) ? 7 : (sh > 0.30) ? 2 : 1; // '+', ':', '.'
                }

                outChar = ch;
                outLum  = isEdge ? max(0.6, sh) : clamp(0.2 + 0.85 * sh, 0.15, 1.0);
                outColorId = (col == COL_RED) ? CID_RED :
                             (col == COL_GOLD) ? CID_GOLD :
                             (col == COL_BELLY) ? CID_BELLY :
                             (col == COL_IRIS) ? CID_IRIS :
                             (col == COL_PUPIL) ? CID_PUPIL :
                             (col == COL_SHINE) ? CID_SHINE :
                             (col == COL_LIP) ? CID_LIP :
                             (col == COL_GLINT) ? CID_GLINT :
                             (col == COL_HILITE) ? CID_HILITE :
                             (col == COL_FIN1) ? CID_FIN1 :
                             (col == COL_FIN2) ? CID_FIN2 :
                             (col == COL_FIN3) ? CID_FIN3 : CID_BODY;
                glowAmt = sparkle ? 0.55 : 0.20;
                break;
            }
            marchT += res.x * sz * 0.85;
            if (marchT > tEnd) break;
        }
    }

    // 2. Всплывающие пузырьки воздуха ('o')
    for (int j = 0; j < 26; j++) {
        float fj = float(j);
        float bx = hash11(fj * 11.3 + 1.0);
        float by = hash11(fj * 17.7 + 2.0);
        float bz = hash11(fj * 23.1 + 3.0);
        float sp = hash11(fj * 29.9 + 4.0);
        vec3 bp = vec3(
            (bx - 0.5) * 3.2 + 0.05 * sin(t * 2.3 + fj),
            -1.35 + fract(by + t * (0.05 + 0.06 * sp)) * 2.8,
            -1.0 + bz * 1.8
        );
        vec3 pr = projectPoint(bp, eye, right, up, fwd, aspect);
        if (pr.z > 0.2 && pr.z < bestZ) {
            vec2 dd = abs(cellUV - pr.xy);
            if (dd.x < 0.6 * cellSize.x / iResolution.x &&
                dd.y < 0.6 * cellSize.y / iResolution.y) {
                outChar = 10; // 'o'
                outLum  = 0.80;
                outColorId = CID_BUBBLE;
                glowAmt = 0.22;
            }
        }
    }

    return vec4(float(outChar), outLum, float(outColorId), glowAmt);
}

vec3 packedColor(int id) {
    if (id == CID_RED)    return COL_RED;
    if (id == CID_GOLD)   return COL_GOLD;
    if (id == CID_BELLY)  return COL_BELLY;
    if (id == CID_FIN1)   return COL_FIN1;
    if (id == CID_FIN2)   return COL_FIN2;
    if (id == CID_FIN3)   return COL_FIN3;
    if (id == CID_IRIS)   return COL_IRIS;
    if (id == CID_PUPIL)  return COL_PUPIL;
    if (id == CID_SHINE)  return COL_SHINE;
    if (id == CID_LIP)    return COL_LIP;
    if (id == CID_BUBBLE) return COL_BUBBLE;
    if (id == CID_GLINT)  return COL_GLINT;
    if (id == CID_HILITE) return COL_HILITE;
    if (id == CID_BODY)   return COL_BODY;
    return vec3(0.0);
}

// ===== Buffer A =====
void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    fragColor = cellScene(fragCoord, cellTexels(iResolution.xy));
}

// ===== Image =====
void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 bufRes = iChannelResolution[0].xy;
    vec2 cellTex = cellTexels(bufRes);
    vec2 cellScreen = iResolution.xy / bufRes * cellTex;

    vec2 cellIdx = floor(fragCoord / cellScreen);
    vec2 local   = fract(fragCoord / cellScreen);
    ivec2 px     = ivec2(floor(local * vec2(5.0, 7.0)));

    ivec2 corner = clamp(ivec2(cellIdx * cellTex), ivec2(0), ivec2(bufRes) - 1);
    vec4 cell = texelFetch(iChannel0, corner, 0);

    int ch = int(floor(cell.r + 0.5));
    float lum = cell.g;
    int colorId = int(floor(cell.b + 0.5));
    vec3 col = packedColor(colorId);

    float mask = glyphPixel(ch, px);
    vec3 color = col * lum * mask;
    color += col * cell.a * 0.35;

    fragColor = vec4(color, 1.0);
}
