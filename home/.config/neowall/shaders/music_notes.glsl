// MUSIC NOTES · GLSL port for neowall (Shadertoy format)
// Original Python script by JIN2 (@jin_22ee)
//
// The scene (16 flying notes + the winding staff) is computed once per ASCII
// cell in Buffer A at a quarter of the screen. Image only stamps the glyphs.
// Both the notes and the staff ride continuous loops, so nothing ever jumps.

const float PI    = 3.14159265;
const float TAU   = 6.28318530;
const float LOOP  = 20.0;

const float BEAT  = 1.25;
const float HOP   = 2.6;
const float SNAKE = 0.16;
const float WAVE  = 0.45;
const float ROLL  = 0.45;
const float CAM_Y = 2.5;

const float FAR   = 32.0;
const float NEAR  = 1.4;
const float SP    = 0.42;
const float SPEED = (FAR + 1.0) / LOOP;
const float NOTE_SIZE = 0.75;

// One ASCII cell is a few texels of the quarter-size Buffer A; the count is
// derived from the buffer so the grid keeps the original ~110 rows.
const float CELL_ROWS = 110.0;

vec2 cellTexels(vec2 bufRes) {
    float h = max(1.0, floor(bufRes.y / CELL_ROWS));
    float w = max(1.0, floor(h * 0.62 + 0.5));
    return vec2(w, h);
}

const vec3 COL_NOTE  = vec3(0.965, 0.949, 0.980);
const vec3 COL_STAFF = vec3(0.965, 0.949, 0.980);

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float smooth01(float x) {
    x = clamp(x, 0.0, 1.0);
    return x * x * (3.0 - 2.0 * x);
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
    else if (id == 4)  { if (y == 3) row = 14; else if (y == 2 || y == 4) row = 4; }            // '+'
    else if (id == 5)  { if (y == 2 || y == 5) row = 10; else if (y == 3 || y == 4) row = 4; }  // 'x'
    else if (id == 6)  { if (y == 2 || y == 5) row = 14; else if (y == 3 || y == 4) row = 17; } // 'o'
    else if (id == 7)  { if (y == 2 || y == 4) row = 31; else if (y >= 1 && y <= 5) row = 10; } // '#'
    else if (id == 8)  { if (y == 1 || y == 3 || y == 5) row = 14; else if (y == 2 || y == 4) row = 17; } // '8'
    else if (id == 9)  { if (y == 1 || y == 3 || y == 5) row = 30; else if (y == 2 || y == 4) row = 17; } // 'B'
    else if (id == 10) { if (y == 1) row = 25; else if (y == 2) row = 26; else if (y == 3) row = 4; else if (y == 4) row = 11; else if (y == 5) row = 19; } // '%'

    return float((row >> (4 - p.x)) & 1);
}

int pickFill(int pool, int pick) {
    int k = pick % 3;
    if (k < 0) k += 3;
    if (pool == 0) return (k == 0) ? 2 : 1;
    if (pool == 1) return (k == 0) ? 5 : (k == 1) ? 4 : 3;
    if (pool == 2) return (k == 0) ? 6 : 7;
    return (k == 0) ? 8 : (k == 1) ? 9 : 10;
}

vec3 centre(float d, float t) {
    float x = SNAKE * (3.75 + d) * sin(0.2 * d - 0.7 * t + 0.6) * smooth01(d / 6.0);
    float y = WAVE * sin(0.22 * d - 0.9 * t + 2.0) * smooth01(d / 5.0);
    return vec3(x, y, -d);
}

void roadAxes(float d, float t, out vec3 C, out vec3 F, out vec3 A, out vec3 U) {
    C = centre(d, t);
    F = normalize(centre(d - 0.05, t) - centre(d + 0.05, t));
    A = normalize(cross(vec3(0.0, 1.0, 0.0), F));
    U = cross(F, A);
    float roll = ROLL * sin(0.17 * d - 1.1 * t) * smooth01(d / 4.0);
    float cr = cos(roll), sr = sin(roll);
    vec3 nA = A * cr + U * sr;
    vec3 nU = U * cr - A * sr;
    A = nA; U = nU;
}

float frontPos(float t) {
    return FAR - (FAR - NEAR) * (1.0 - pow(1.0 - clamp(0.55 + t / 3.2, 0.0, 1.0), 2.4));
}

float fogFunc(float d) {
    return clamp(1.1 - 0.014 * d, 0.35, 1.0);
}

// --- 2D SDF частей нот (измерено в шагах нотного стана) ---
float sdSeg(vec2 p, vec2 a, vec2 b, float r) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float sdHead(vec2 p, vec2 c, bool hollow) {
    vec2 q = p - c;
    float cs = cos(0.4), sn = sin(0.4);
    vec2 uv = vec2(q.x * cs - q.y * sn, q.x * sn + q.y * cs);
    float r = length(uv / vec2(0.62, 0.43));
    if (hollow) return abs(r - 0.83) * 0.45 - 0.10;
    return (r - 1.0) * 0.45;
}

float sdFlag(vec2 p, vec2 base) {
    float tx = base.x + 0.56, ty = base.y + 3.3;
    float d = sdSeg(p, vec2(tx, ty), vec2(tx + 0.35, ty - 0.6), 0.16);
    d = min(d, sdSeg(p, vec2(tx + 0.35, ty - 0.6), vec2(tx + 0.85, ty - 1.3), 0.13));
    d = min(d, sdSeg(p, vec2(tx + 0.85, ty - 1.3), vec2(tx + 0.70, ty - 2.0), 0.08));
    return d;
}

// kind: 0=quarter, 1=eighth, 2=pair, 3=half, 4=sixteenth, 5=triple
float sdNote(vec2 p, int kind) {
    if (kind == 2) p.x += 0.85;
    if (kind == 5) p.x += 1.60;

    float d = sdHead(p, vec2(0.0, 0.0), kind == 3);
    d = min(d, sdSeg(p, vec2(0.56, 0.15), vec2(0.56, 3.3), 0.09));

    if (kind == 1) { // eighth
        d = min(d, sdFlag(p, vec2(0.0, 0.0)));
    } else if (kind == 4) { // sixteenth
        d = min(d, sdFlag(p, vec2(0.0, 0.0)));
        d = min(d, sdFlag(p, vec2(0.0, -0.8)));
    } else if (kind == 2) { // pair
        d = min(d, sdHead(p, vec2(1.7, 0.5), false));
        d = min(d, sdSeg(p, vec2(2.26, 0.65), vec2(2.26, 3.4), 0.09));
        d = min(d, sdSeg(p, vec2(0.50, 3.3), vec2(2.32, 3.4), 0.19));
    } else if (kind == 5) { // triple
        d = min(d, sdHead(p, vec2(1.6, 1.0), false));
        d = min(d, sdSeg(p, vec2(2.16, 1.15), vec2(2.16, 3.5), 0.09));
        d = min(d, sdHead(p, vec2(3.2, 0.5), false));
        d = min(d, sdSeg(p, vec2(3.76, 0.65), vec2(3.76, 3.5), 0.09));
        d = min(d, sdSeg(p, vec2(0.50, 3.3), vec2(3.82, 3.5), 0.18));
        d = min(d, sdSeg(p, vec2(0.50, 2.75), vec2(3.82, 2.95), 0.18));
    }
    return d;
}

// Everything below runs once per ASCII cell, packed as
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

    vec3 LIGHT = normalize(vec3(-0.55, 0.75, 0.55));
    vec3 SHINE = normalize(LIGHT + vec3(0.0, 0.0, 1.0));

    // Камера (как в project() оригинала: FOCAL=330 при PH=480, HORIZON=0.2 сверху)
    float focalNorm = 330.0 / 480.0;
    vec3 ro = vec3(0.0, CAM_Y, 0.0);
    vec3 rd = normalize(vec3((cellUV.x - 0.5) * aspect / focalNorm, (cellUV.y - 0.8) / focalNorm, -1.0));

    float noteLum  = 0.0;
    float bestNoteD = 99.0;
    float staffLum = 0.0;

    // =========================================================================
    // 1. 16 ПРЫГАЮЩИХ НОТ В 3D
    // =========================================================================
    int kindLut[10];
    kindLut[0]=0; kindLut[1]=1; kindLut[2]=2; kindLut[3]=3; kindLut[4]=4;
    kindLut[5]=5; kindLut[6]=1; kindLut[7]=0; kindLut[8]=2; kindLut[9]=4;

    float fr0 = frontPos(0.0);
    float kScale = SP * NOTE_SIZE;

    for (int i = 0; i < 16; i++) {
        float fi = float(i);
        float off = (fi + (hash11(fi * 3.1 + 7.0) - 0.5) * 0.5) / 16.0 * (FAR + 1.0);
        float lane = floor(hash11(fi * 5.7 + 1.3) * 5.0) - 2.0;
        float ph = hash11(fi * 9.3 + 2.7);
        float mSel = hash11(fi * 11.1 + 4.1);
        float m = (mSel < 0.5) ? 1.0 : (mSel < 0.85) ? 2.0 : 3.0;
        float kFreq = 1.0 + floor(hash11(fi * 13.7 + 5.3) * 3.0);
        float amp = (0.3 + 0.5 * hash11(fi * 17.3 + 6.1)) * 0.6 * m * SPEED * LOOP / (TAU * kFreq);
        float q = hash11(fi * 19.9 + 8.3) * TAU;

        float rideT = m * SPEED * t + amp * sin(TAU * kFreq * t / LOOP + q) + off;
        float ride0 = amp * sin(q) + off;
        float d = FAR - mod(rideT, FAR + 1.0);
        float d0 = FAR - mod(ride0, FAR + 1.0);

        bool sameLap = floor(rideT / (FAR + 1.0)) == floor(ride0 / (FAR + 1.0));
        if (d < 0.5 || (sameLap && d0 < fr0)) continue;

        float grow = smooth01((FAR - d) / 3.0);
        if (grow <= 0.01) continue;

        float uBeat = fract(BEAT * t + ph);
        float hopH = 4.0 * uBeat * (1.0 - uBeat);
        float squash = exp(-pow(min(uBeat, 1.0 - uBeat) / 0.06, 2.0));

        vec3 C, F, A, U;
        roadAxes(d, t, C, F, A, U);
        float yaw = 0.45 * sin(TAU * (0.35 * t + ph));
        float cy = cos(yaw), sy = sin(yaw);
        vec3 nA = A * cy + F * sy;
        vec3 nF = F * cy - A * sy;
        A = nA; F = nF;

        vec3 basePos = C + A * (lane * SP) + U * (0.02 + (0.55 + HOP * hopH) * kScale);

        // Пересечение луча с плоскостью ноты
        float denom = dot(rd, F);
        if (abs(denom) < 0.05) continue;
        float rayT = dot(basePos - ro, F) / denom;
        if (rayT <= 0.2 || rayT > bestNoteD) continue;

        vec3 hit = ro + rd * rayT;
        vec3 rel = hit - basePos;
        float lx = dot(rel, A) / (kScale * (1.0 + 0.12 * squash) * grow);
        float ly = dot(rel, U) / (kScale * (1.0 - 0.20 * squash) * grow);

        if (abs(lx) > 3.2 || ly < -1.2 || ly > 4.2) continue;

        int kind = kindLut[i % 10];
        float sd = sdNote(vec2(lx, ly), kind);
        if (sd < 0.08) {
            // Приближённая 3D-нормаль для объёмного блика
            float e = 0.04;
            vec2 grad = vec2(
                sdNote(vec2(lx + e, ly), kind) - sdNote(vec2(lx - e, ly), kind),
                sdNote(vec2(lx, ly + e), kind) - sdNote(vec2(lx, ly - e), kind)
            );
            vec3 N = normalize(A * grad.x * 3.0 + U * grad.y * 3.0 + F * 0.85);
            float face = clamp(0.38 + 0.55 * max(dot(N, LIGHT), 0.0) + 0.5 * pow(max(dot(N, SHINE), 0.0), 30.0), 0.0, 1.0);
            float edgeSoft = smooth01((0.08 - sd) / 0.12);
            float lum = grow * face * fogFunc(d) * edgeSoft;
            if (lum > 0.05) {
                bestNoteD = rayT;
                noteLum = lum;
            }
        }
    }

    // =========================================================================
    // 2. ИЗВИВАЮЩИЙСЯ НОТНЫЙ СТАН (5 ЛИНИЙ)
    // =========================================================================
    float fr = frontPos(t);
    if (rd.z < -0.05) {
        // Идём по глубине d (обратный шаг 1/d для ровной перспективы)
        float invNear = 1.0 / max(NEAR, fr);
        float invFar  = 1.0 / FAR;
        float prevY = 0.0;
        bool hasPrev = false;

        for (int s = 0; s < 56; s++) {
            float f = float(s) / 55.0;
            float d = 1.0 / mix(invNear, invFar, f);
            if (d > bestNoteD + 0.3) break;

            float rayT = -d / rd.z;
            vec3 p = ro + rd * rayT;
            vec3 C, F, A, U;
            roadAxes(d, t, C, F, A, U);

            vec3 rel = p - C;
            float hAbove = dot(rel, U);
            float across = dot(rel, A);

            // Проверяем попадание в плоскость дороги (или пересечение между шагами)
            float thick = 0.045 * (1.0 + d * 0.09);
            bool hitPlane = abs(hAbove) < thick || (hasPrev && prevY * hAbove <= 0.0);

            if (hitPlane && abs(across) < 2.25 * SP) {
                float laneF = across / SP;
                float nearest = clamp(floor(laneF + 0.5), -2.0, 2.0);
                float lineDist = abs(across - nearest * SP);
                float lineW = 0.028 * (1.0 + d * 0.07);

                if (lineDist < lineW) {
                    float fade = (fr > NEAR + 0.1) ? clamp((d - fr) / 1.5, 0.0, 1.0) : 1.0;
                    float lit = 0.25 + 0.55 * pow(max(dot(U, LIGHT), 0.0), 2.0);
                    float g1 = exp(-pow((d - (FAR + 4.0 - mod(7.0 * t, FAR + 8.0)) - 0.9 * nearest) / 1.3, 2.0));
                    float g2 = exp(-pow((d - (FAR + 4.0 - mod(7.0 * t + 19.0, FAR + 8.0)) - 0.9 * nearest) / 1.3, 2.0));
                    float lum = fade * clamp(lit * (0.8 + 0.05 * nearest) + 0.75 * (g1 + g2), 0.0, 1.0) * fogFunc(d);
                    staffLum = max(staffLum, lum);
                }
            }
            prevY = hAbove;
            hasPrev = true;
        }
    }

    // =========================================================================
    // 3. СБОРКА ASCII-ЯЧЕЙКИ
    // =========================================================================
    int pick = int(cellIdx.y * 31.0 + cellIdx.x * 7.0 + floor(t * 3.0)) % 12;
    int outChar = 0;
    float outLum = 0.0;
    float colorId = 0.0;

    if (noteLum > 0.15) {
        int pool = clamp(int((noteLum - 0.15) / 0.8 * 4.0), 0, 3);
        outChar = pickFill(pool, pick);
        outLum  = clamp(0.3 + 0.75 * noteLum, 0.0, 1.0);
        colorId = 1.0;
    } else if (staffLum > 0.05) {
        int pool = (staffLum < 0.45) ? 0 : (staffLum < 0.80) ? 1 : (staffLum < 0.95) ? 2 : 3;
        outChar = pickFill(pool, pick);
        outLum  = clamp(0.12 + 0.85 * staffLum, 0.0, 1.0);
        colorId = 2.0;
    } else if (noteLum > 0.05) {
        outChar = 2; // ':'
        outLum  = 0.30;
        colorId = 1.0;
    }

    return vec4(float(outChar), outLum, colorId, 0.0);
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
    vec3 col = (cell.b < 1.5) ? COL_NOTE : COL_STAFF;

    float mask = glyphPixel(ch, px);
    vec3 color = col * lum * mask;
    color += col * lum * 0.18; // мягкий glow

    fragColor = vec4(color, 1.0);
}
