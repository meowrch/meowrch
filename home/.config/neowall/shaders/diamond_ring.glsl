// DIAMOND RING · GLSL port for neowall (Shadertoy format)
// Original Python script by JIN2 (@jin_22ee)

const float PI    = 3.14159265;
const float TAU   = 6.28318530;
const float BUILD = 3.2;
const float TURN  = 12.000222;
const float FLOOR = -0.780222;

// One ASCII cell is a few texels of the quarter-size Buffer A; the count is
// derived from the buffer so the grid keeps the original ~96 rows.
const float CELL_ROWS = 96.0;

vec2 cellTexels(vec2 bufRes) {
    float h = max(1.0, floor(bufRes.y / CELL_ROWS));
    float w = max(1.0, floor(h * 0.66 + 0.5));
    return vec2(w, h);
}

// Packed colour ids: the cell pass carries one float instead of a vec3.
const int CID_NONE  = 0;
const int CID_BAND  = 1;
const int CID_PRONG = 2;
const int CID_GEM   = 3;
const int CID_GLINT = 4;
const int CID_FIRE_R= 5;
const int CID_FIRE_B= 6;
const int CID_FIRE_G= 7;
const int CID_DUST  = 8;
const int CID_REFL  = 9;
const int CID_STAR  = 10;

const float R_BAND   = 0.55;
const float TUBE     = 0.065;
const float GIRDLE_Y = 0.88;
const float GIRDLE_R = 0.25;
const float TABLE_Y  = 1.00;
const float TABLE_R  = 0.135;
const float CULET_Y  = 0.66;

const vec3 COL_BAND   = vec3(0.839, 0.863, 0.910);
const vec3 COL_PRONG  = vec3(0.910, 0.925, 0.957);
const vec3 COL_GEM    = vec3(0.886, 0.933, 1.000);
const vec3 COL_GLINT  = vec3(1.000, 1.000, 1.000);
const vec3 COL_FIRE_R = vec3(1.000, 0.667, 0.784);
const vec3 COL_FIRE_B = vec3(0.627, 0.824, 1.000);
const vec3 COL_FIRE_G = vec3(1.000, 0.902, 0.627);
const vec3 COL_DUST   = vec3(1.000, 0.839, 0.549);
const vec3 COL_REFL   = vec3(0.588, 0.588, 0.647);
const vec3 COL_STAR   = vec3(0.471, 0.471, 0.549);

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

float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

// 16-гранный бриллиант (пересечение плоскостей короны, павильона и площадки)
float sdDiamond(vec3 p, out int facetId) {
    float ang = mod(atan(p.z, p.x) + TAU, TAU);
    float sector = floor(ang / (TAU / 16.0));
    float aMid = (sector + 0.5) * (TAU / 16.0);
    vec2 radDir = vec2(cos(aMid), sin(aMid));
    float r = dot(p.xz, radDir);

    // Площадка (table)
    float dTable = p.y - TABLE_Y;
    // Корона (от GIRDLE до TABLE)
    vec2 crownN = normalize(vec2(TABLE_Y - GIRDLE_Y, GIRDLE_R - TABLE_R));
    float dCrown = dot(vec2(r - GIRDLE_R, p.y - GIRDLE_Y), crownN);
    // Павильон (от CULET до GIRDLE)
    vec2 pavN = normalize(vec2(GIRDLE_Y - CULET_Y, -GIRDLE_R));
    float dPav = dot(vec2(r - GIRDLE_R, p.y - GIRDLE_Y), pavN);

    float d = max(dTable, max(dCrown, dPav));
    if (d == dTable) facetId = 0;
    else if (d == dCrown) facetId = 1 + int(sector);
    else facetId = 17 + int(sector);
    return d;
}

// SDF всего кольца в локальных координатах
// Возвращает vec2(dist, kind): kind 0=band, 1=prong, 2=gem
vec2 mapRing(vec3 p, out int facetId) {
    // 1. Ободок кольца (тор в плоскости XY, чуть тоньше под камнем)
    float a = atan(p.y, p.x);
    float rr = TUBE * (1.0 - 0.350222 * pow(max(sin(a), 0.0), 6.0));
    vec2 q = vec2(length(p.xy) - R_BAND, p.z / 1.5);
    float dBand = (length(q) - rr) * 0.85;

    // 2. 4 лапки (prongs)
    float dProng = 1e5;
    for (int i = 0; i < 4; i++) {
        float pa = TAU * (float(i) + 0.5) / 4.0;
        vec3 base = vec3(0.08 * cos(pa), R_BAND + 0.02, 0.08 * sin(pa));
        vec3 tip  = vec3((GIRDLE_R + 0.015) * cos(pa), TABLE_Y - 0.03, (GIRDLE_R + 0.015) * sin(pa));
        dProng = min(dProng, sdCapsule(p, base, tip, 0.022));
    }

    // 3. Бриллиант
    int fid = 0;
    float dGem = sdDiamond(p, fid);

    float d = dBand;
    float kind = 0.0;
    facetId = 0;
    if (dProng < d) { d = dProng; kind = 1.0; }
    if (dGem < d)   { d = dGem;   kind = 2.0; facetId = fid; }
    return vec2(d, kind);
}

vec3 calcNormal(vec3 p) {
    int dummy;
    vec2 e = vec2(0.002, 0.0);
    return normalize(vec3(
        mapRing(p + e.xyy, dummy).x - mapRing(p - e.xyy, dummy).x,
        mapRing(p + e.yxy, dummy).x - mapRing(p - e.yxy, dummy).x,
        mapRing(p + e.yyx, dummy).x - mapRing(p - e.yyx, dummy).x
    ));
}

float drawOrder(vec3 p, float kind) {
    if (kind < 0.5) {
        float ang = atan(p.y, p.x) + PI * 0.5;
        ang = mod(ang + PI, TAU) - PI;
        return abs(ang) / PI;
    } else if (kind < 1.5) {
        return 1.0 + (p.y - R_BAND) / (TABLE_Y - R_BAND) * 0.25;
    }
    return 1.25 + (p.y - CULET_Y) / (TABLE_Y - CULET_Y) * 0.45;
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

    vec2 cellUV  = (cellIdx + 0.5) * cellSize / iResolution.xy;
    float h = hash21(cellIdx);

    // Камера (как в look() оригинала)
    vec3 eye = vec3(0.0, 0.85, 4.7);
    vec3 target = vec3(0.0, 0.22, 0.0);
    vec3 fwd = normalize(target - eye);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);

    float F = 2.9;
    vec2 ndc = (cellUV - 0.5) * 2.0;
    vec3 rd = normalize(fwd * F + right * (ndc.x * aspect) + up * ndc.y);

    // The ring is built once and then turns forever: TURN is the period of a
    // full revolution, and the angle wraps smoothly because the geometry is
    // rotationally symmetric about Y.
    float yaw = TAU * max(t - 5.6 - 0.6, 0.0) / TURN;
    float head = (t - 0.3) / (5.6 - 0.3) * 1.7;
    float flash = exp(-pow((t - 5.75) / 0.18, 2.0));

    vec3 keyL = normalize(vec3(0.0, 0.8, 0.6));
    vec3 rimL = normalize(vec3(cos(t * 0.9), 0.5, sin(t * 0.9)));
    vec3 viewDir = -fwd;

    int   outChar = 0;
    float outLum  = 0.0;
    int   outColorId = CID_NONE;
    float bestZ   = 99.0;
    float glowAmt = 0.0;

    // 1. Звёзды на фоне
    if (h < 0.0022) {
        outChar = 1; // '.'
        outLum  = 0.12 + 0.10 * sin(t * 2.0 + h * 900.0);
        outColorId = CID_STAR;
    }

    // 2. Реймаршинг кольца
    float distT = 1.5;
    bool hit = false;
    vec3 hitP = vec3(0.0);
    float hitKind = 0.0;
    int hitFacet = 0;

    for (int i = 0; i < 64; i++) {
        vec3 p = eye + rd * distT;
        vec3 lp = rotY(p, -yaw);
        int fid;
        vec2 res = mapRing(lp, fid);
        if (res.x < 0.003) {
            hit = true;
            hitP = lp;
            hitKind = res.y;
            hitFacet = fid;
            break;
        }
        distT += res.x;
        if (distT > 8.0) break;
    }

    if (hit) {
        float ord = drawOrder(hitP, hitKind);
        float vis = smooth01((head - ord) / 0.06);
        bool isTip = abs(head - ord) < 0.045 && (t >= 0.3 && t <= 5.8);

        if (vis >= 0.92 || isTip) {
            bestZ = distT;
            vec3 nLocal = calcNormal(hitP);
            vec3 nWorld = rotY(nLocal, yaw);

            float diff = max(dot(nWorld, keyL), 0.0);
            vec3 halfK = normalize(keyL + viewDir);
            vec3 halfR = normalize(rimL + viewDir);
            float spec = pow(max(dot(nWorld, halfK), 0.0), 30.0)
                       + 0.9 * pow(max(dot(nWorld, halfR), 0.0), 24.0);

            bool isMetal = hitKind < 1.5;
            float shade = isMetal ? (0.5 + 0.35 * diff + 0.9 * spec) : (0.8 + 0.2 * diff + 1.4 * spec);
            shade *= 1.0 + 0.8 * flash;

            int cid = (hitKind < 0.5) ? CID_BAND : (hitKind < 1.5) ? CID_PRONG : CID_GEM;
            bool sparkle = false;

            if (!isMetal && spec > 0.18) {
                sparkle = true;
                int fire = (hitFacet + int(t * 7.0)) % 4;
                cid = (fire == 0) ? CID_GLINT : (fire == 1) ? CID_FIRE_R : (fire == 2) ? CID_FIRE_B : CID_FIRE_G;
            } else if (isMetal && spec > 0.5) {
                sparkle = true;
                cid = CID_GLINT;
            }

            if (isTip && vis < 0.92) {
                shade = 1.2;
                cid = CID_GLINT;
                sparkle = true;
            }

            // Контур по углу Френеля
            float fresnel = abs(dot(nWorld, -rd));
            bool isEdge = fresnel < 0.28;

            int level = clamp(int(shade * 3.2), 0, 3);
            float anim = floor(t * 4.0 + h * 11.0);
            int ch = pickFill(level, hash11(h * 73.0 + anim));
            if (isEdge) {
                ch = (abs(nWorld.x) > 2.0 * abs(nWorld.y)) ? 4 :
                     (abs(nWorld.y) > 2.0 * abs(nWorld.x)) ? 3 :
                     (nWorld.x * nWorld.y > 0.0) ? 5 : 6;
            }
            if (sparkle) ch = 8; // '*'

            outChar = ch;
            outLum  = isEdge ? max(0.75, shade) : clamp(shade, 0.3, 1.0);
            outColorId = cid;
            glowAmt = sparkle ? 0.55 : 0.18;
        }
    }

    // 3. Отражение на полу (FLOOR = -0.78)
    if (bestZ > 50.0 && rd.y < -0.02) {
        float tFloor = (FLOOR - eye.y) / rd.y;
        if (tFloor > 0.0 && tFloor < 12.0) {
            vec3 fp = eye + rd * tFloor;
            vec3 rrd = reflect(rd, vec3(0.0, 1.0, 0.0));
            float rt = 0.05;
            for (int i = 0; i < 36; i++) {
                vec3 rp = fp + rrd * rt;
                vec3 rlp = rotY(rp, -yaw);
                int dummy;
                vec2 res = mapRing(rlp, dummy);
                if (res.x < 0.006) {
                    float ord = drawOrder(rlp, res.y);
                    if (smooth01((head - ord) / 0.06) >= 0.95) {
                        outChar = (h > 0.5) ? 2 : 1; // ':', '.'
                        outLum  = 0.24 * exp(-rt * 0.4);
                        outColorId = CID_REFL;
                        bestZ   = tFloor;
                    }
                    break;
                }
                rt += res.x;
                if (rt > 4.0) break;
            }
        }
    }

    // 4. Вспышка-кольцо после завершения прорисовки (t = 5.7 .. 7.9)
    float bk = t - 5.7;
    if (bk > 0.0 && bk < 2.2 && bestZ > 10.0) {
        vec3 cProj = projectPoint(vec3(0.0, 0.42, -0.4), eye, right, up, fwd, aspect);
        vec2 dp = (cellUV - cProj.xy) * vec2(aspect, 1.0);
        float br = length(dp) * (cProj.z / (F * 0.5));
        float targetR = 0.85 + 2.4 * (1.0 - exp(-bk * 2.0));
        if (abs(br - targetR) < 0.10 && h > 0.45) {
            float bLum = pow(clamp(1.0 - bk / 2.2, 0.0, 1.0), 1.5);
            outChar = (h > 0.75) ? 12 : 14; // '8', '%'
            outLum  = bLum;
            outColorId = (h < 0.58) ? CID_FIRE_R : (h < 0.70) ? CID_FIRE_B : (h < 0.82) ? CID_FIRE_G : CID_GLINT;
            glowAmt = max(glowAmt, bLum * 0.35);
        }
    }

    // 5. Две наклонные орбиты (halos) и парящая золотая пыль (dust)
    float haloOn = smooth01((t - 5.9) / 1.5);
    if (haloOn > 0.01) {
        for (int i = 0; i < 28; i++) {
            float fi = float(i);
            float tilt = (i < 14) ? 0.55 : -0.55;
            float spd  = (i < 14) ? 0.9 : -0.7;
            float a = (fi / 14.0) * TAU + t * spd + hash11(fi * 3.1);
            vec3 hp = vec3(cos(a) * 1.05, sin(a) * 0.32, sin(a) * 0.95);
            float ct = cos(tilt), st = sin(tilt);
            hp = vec3(hp.x * ct - hp.y * st, hp.x * st + hp.y * ct + 0.42, hp.z);
            vec3 pr = projectPoint(hp, eye, right, up, fwd, aspect);
            if (pr.z > 0.2 && pr.z < bestZ) {
                vec2 dd = abs(cellUV - pr.xy);
                if (dd.x < 0.65 * cellSize.x / iResolution.x &&
                    dd.y < 0.65 * cellSize.y / iResolution.y) {
                    float gLum = haloOn * (0.4 + 0.6 * sin(t * 6.0 + fi));
                    if (gLum > outLum) {
                        outChar = (gLum > 0.65) ? 8 : 7; // '*', '+'
                        outLum  = gLum;
                        outColorId = (mod(fi, 2.0) < 1.0) ? CID_DUST : CID_GLINT;
                        glowAmt = max(glowAmt, gLum * 0.3);
                    }
                }
            }
        }
    }

    float dustOn = smooth01((t - BUILD + 0.5) / 1.5);
    if (dustOn > 0.01) {
        for (int i = 0; i < 24; i++) {
            float fi = float(i);
            float a = hash11(fi * 7.3) * TAU + t * (0.3 + 0.5 * hash11(fi * 2.1));
            float r = 0.9 + 0.8 * hash11(fi * 4.7);
            // The motes rise on a closed vertical band: the modulo is on their
            // own cycle so the wrap happens off-screen, not mid-frame.
            float y = mod(hash11(fi * 9.1) + t * (0.08 + 0.04 * hash11(fi * 6.3)), 2.4) - 0.8;
            vec3 dp = vec3(cos(a) * r, y, sin(a) * r * 0.7);
            vec3 pr = projectPoint(dp, eye, right, up, fwd, aspect);
            if (pr.z > 0.2 && pr.z < bestZ) {
                vec2 dd = abs(cellUV - pr.xy);
                if (dd.x < 0.6 * cellSize.x / iResolution.x &&
                    dd.y < 0.6 * cellSize.y / iResolution.y) {
                    float tw = 0.25 + 0.75 * pow(max(sin(t * (2.0 + 3.0 * hash11(fi * 2.1)) + fi * 4.0), 0.0), 4.0);
                    // Fade the mote out as it re-enters the band.
                    float bandEdge = smooth01((y + 0.8) / 0.45) * smooth01((1.6 - y) / 0.45);
                    float dLum = tw * dustOn * bandEdge;
                    if (dLum > outLum) {
                        outChar = (dLum > 0.65) ? 8 : (dLum > 0.35) ? 7 : 1;
                        outLum  = dLum;
                        outColorId = CID_DUST;
                    }
                }
            }
        }
    }

    // 6. Лучи-звёздочки от бриллианта (после прорисовки)
    if (t > 5.4) {
        vec3 gemCenter = projectPoint(vec3(0.0, 0.90, 0.0), eye, right, up, fwd, aspect);
        for (int s = 0; s < 3; s++) {
            float fs = float(s);
            vec2 off = vec2(sin(yaw * 2.0 + fs * 2.1) * 0.035, cos(yaw * 1.5 + fs * 1.7) * 0.025);
            vec2 dRay = (cellUV - (gemCenter.xy + off)) * iResolution.xy / cellSize;
            float pulse = 0.5 + 0.5 * sin(t * 7.0 + fs * 1.7);
            float reach = 5.0 + 8.0 * pulse;
            if (abs(dRay.y) < 0.5 && abs(dRay.x) > 0.5 && abs(dRay.x) < reach * 1.6) {
                float fade = 1.0 - abs(dRay.x) / (reach * 1.6);
                if (fade > outLum) { outChar = 3; outLum = fade; outColorId = CID_GLINT; }
            }
            if (abs(dRay.x) < 0.5 && abs(dRay.y) > 0.5 && abs(dRay.y) < reach) {
                float fade = 1.0 - abs(dRay.y) / reach;
                if (fade > outLum) { outChar = 4; outLum = fade; outColorId = CID_GLINT; }
            }
        }
    }

    return vec4(float(outChar), outLum, float(outColorId), glowAmt);
}

vec3 packedColor(int id) {
    if (id == CID_BAND)   return COL_BAND;
    if (id == CID_PRONG)  return COL_PRONG;
    if (id == CID_GEM)    return COL_GEM;
    if (id == CID_GLINT)  return COL_GLINT;
    if (id == CID_FIRE_R) return COL_FIRE_R;
    if (id == CID_FIRE_B) return COL_FIRE_B;
    if (id == CID_FIRE_G) return COL_FIRE_G;
    if (id == CID_DUST)   return COL_DUST;
    if (id == CID_REFL)   return COL_REFL;
    if (id == CID_STAR)   return COL_STAR;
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
    vec3 col = packedColor(int(floor(cell.b + 0.5)));

    float mask = glyphPixel(ch, px);
    vec3 color = col * lum * mask;
    color += col * cell.a * 0.4;

    fragColor = vec4(color, 1.0);
}
