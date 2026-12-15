// BLACK HOLE · GLSL port for neowall (Shadertoy format)
// Original Python script by JIN2 (@jin_22ee)
//
// The collapse and the flash play once when the wallpaper appears. Afterwards
// the accretion disk keeps orbiting forever: wrapping iTime instead replayed
// the whole formation every 20 seconds, which is the seam this removes.
//
// The scene is evaluated once per ASCII cell in Buffer A at a quarter of the
// screen; Image only stamps the glyphs.

const float PI    = 3.14159265;
const float TAU   = 6.28318530;

const float R0    = 0.11;
const float TILT  = 0.29670597; // radians(17.0)
const float INC   = 0.12;
const float R_IN  = 1.55 * R0;
const float R_OUT = 5.40 * R0;
const float FLASH = 7.800222;

const vec3 COL_DEEP   = vec3(0.745, 0.149, 0.047);
const vec3 COL_RED    = vec3(0.949, 0.306, 0.078);
const vec3 COL_ORANGE = vec3(1.000, 0.486, 0.133);
const vec3 COL_AMBER  = vec3(1.000, 0.675, 0.306);
const vec3 COL_HOT    = vec3(1.000, 0.871, 0.659);
const vec3 COL_STAR   = vec3(0.863, 0.894, 1.000);
const vec3 COL_DUST   = vec3(0.510, 0.282, 0.188);

// One ASCII cell is a few texels of the quarter-size Buffer A; the count is
// derived from the buffer so the grid keeps the original ~86 rows.
const float CELL_ROWS = 86.0;

vec2 cellTexels(vec2 bufRes) {
    float h = max(1.0, floor(bufRes.y / CELL_ROWS));
    float w = max(1.0, floor(h * 0.64 + 0.5));
    return vec2(w, h);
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

// Процедурный 5x7 ASCII-шрифт
float glyphPixel(int id, ivec2 p) {
    if (p.x < 0 || p.x > 4 || p.y < 0 || p.y > 6) return 0.0;
    int row = 0;
    int y = 6 - p.y;

    if (id == 0) return 0.0; // ' '
    else if (id == 1)  { row = (y == 6) ? 4 : 0; }                                              // '.'
    else if (id == 2)  { row = (y == 5) ? 4 : (y == 6) ? 8 : 0; }                               // ','
    else if (id == 3)  { row = (y == 2 || y == 5) ? 4 : 0; }                                    // ':'
    else if (id == 4)  { row = (y == 3) ? 14 : 0; }                                             // '-'
    else if (id == 5)  { row = (y >= 1 && y <= 5) ? 4 : 0; }                                    // '|'
    else if (id == 6)  { if (y == 1) row = 1; else if (y == 2) row = 2; else if (y == 3) row = 4; else if (y == 4) row = 8; else if (y == 5) row = 16; } // '/'
    else if (id == 7)  { if (y == 1) row = 16; else if (y == 2) row = 8; else if (y == 3) row = 4; else if (y == 4) row = 2; else if (y == 5) row = 1; } // '\'
    else if (id == 8)  { if (y == 3) row = 14; else if (y == 2 || y == 4) row = 4; }            // '+'
    else if (id == 9)  { if (y == 2 || y == 4) row = 10; else if (y == 3) row = 14; else if (y == 1 || y == 5) row = 4; } // '*'
    else if (id == 10) { if (y == 1 || (y >= 3 && y <= 5)) row = 4; }                           // 'i'
    else if (id == 11) { if (y == 2 || y == 5) row = 10; else if (y == 3 || y == 4) row = 4; }  // 'x'
    else if (id == 12) { if (y == 2 || y == 5) row = 14; else if (y == 3 || y == 4) row = 17; } // 'o'
    else if (id == 13) { if (y == 2 || y == 4) row = 31; else if (y >= 1 && y <= 5) row = 10; } // '#'
    else if (id == 14) { if (y == 1 || y == 3 || y == 5) row = 14; else if (y == 2 || y == 4) row = 17; } // '8'
    else if (id == 15) { if (y == 1 || y == 3 || y == 5) row = 30; else if (y == 2 || y == 4) row = 17; } // 'B'
    else if (id == 16) { if (y == 1) row = 25; else if (y == 2) row = 26; else if (y == 3) row = 4; else if (y == 4) row = 11; else if (y == 5) row = 19; } // '%'

    return float((row >> (4 - p.x)) & 1);
}

int pickFillChar(int level, int idx) {
    int k = idx % 3;
    if (k < 0) k += 3;
    if (level == 0) return (k == 0) ? 10 : (k == 1) ? 3 : 1;   // i, :, .
    if (level == 1) return (k == 0) ? 11 : (k == 1) ? 8 : 4;   // x, +, -
    if (level == 2) return (k == 0) ? 12 : (k == 1) ? 13 : 11; // o, #, x
    return (k == 0) ? 14 : (k == 1) ? 15 : 16;                 // 8, B, %
}

int tangentLetter(float dx, float dy) {
    float s = mod(degrees(atan(-dy, dx)), 180.0);
    if (s < 22.5 || s >= 157.5) return 4; // '-'
    if (s < 67.5)  return 6;              // '/'
    if (s < 112.5) return 5;              // '|'
    return 7;                             // '\'
}

float spinFunc(float t) {
    float s = max(t - FLASH, 0.0);
    return 0.060222 * t + 0.28 * (s - 0.8 * (1.0 - exp(-s / 0.8)));
}

float ripple(float a, float b, float t) {
    return sin(a + 0.900222 * sin(b + 1.3 * t)) * 0.5
         + sin(2.3 * a - b + 0.7 * t) * 0.3
         + sin(4.1 * a + 1.7 * b - 1.1 * t) * 0.2;
}

vec3 gas(float phi, float rho, float t, float w) {
    float safeRho = max(rho, 1e-4);
    float phase = phi - pow(safeRho / R_IN, -1.5) * w;
    float lr = log(safeRho / R0);
    float a = 46.0 * lr + 0.9 * sin(phase + 3.0 * lr);
    float streak = 0.55 + 0.3 * sin(a) + 0.15 * sin(2.3 * a + 2.0 * phase) + 0.12 * sin(3.0 * phase - 7.0 * lr + 0.3 * t);

    float pulses = 0.0;
    float rR[3]; rR[0] = 1.8; rR[1] = 2.4; rR[2] = 3.2;
    float rS[3]; rS[0] = 0.0; rS[1] = 2.1; rS[2] = 4.2;
    float rV[3]; rV[0] = 0.95; rV[1] = 0.80; rV[2] = 0.65;
    float since = t - FLASH;
    // The comet pulses are an intro flourish; they stop once it is over so the
    // steady state is a plain rotating disk.
    float pulseGain = (since > 0.0) ? exp(-since / 6.0) : 0.0;
    for (int i = 0; i < 3; i++) {
        float d = mod(phi - rS[i] - rV[i] * t + PI, TAU) - PI;
        float comet = (d > 0.0) ? exp(-pow(d / 0.18, 2.0)) : exp(d / 0.9);
        pulses += comet * exp(-pow((lr - log(rR[i])) / 0.07, 2.0));
    }
    streak += 0.9 * smooth01((t - FLASH) / 1.0) * pulses * pulseGain;
    return vec3(streak, phase, lr);
}

void accretionDisk(float X, float Y, float t, float w, float inc,
                   out float heat, out float u, out float v, out float phase, out float lr) {
    float ct = cos(TILT), st = sin(TILT);
    u =  X * ct + Y * st;
    v = -X * st + Y * ct;
    float rho = length(vec2(u, v / inc));
    float phi = atan(v / inc, u);
    vec3 g = gas(phi, rho, t, w);
    float streak = g.x;
    phase = g.y;
    lr = g.z;
    float edge = smooth01((rho - R_IN) / (0.25 * R0)) * smooth01((R_OUT - rho) / (2.2 * R0));
    heat = 1.5 * edge * streak * (R_IN / max(rho, 1e-4));
    heat *= 1.0 - 0.25 * u / max(rho, 1e-5);
}

float lensedHalo(float r, float ang, float t, float w) {
    float top = 0.5 - 0.5 * sin(ang - TILT);
    float side = pow(abs(cos(ang - TILT)), 10.0);
    float outR = max(r - 1.1 * R0, 0.0);
    float band = exp(-pow(outR / (0.2 * R0 + 0.24 * R0 * top + 0.45 * R0 * side), 2.0))
               * exp(-pow(min(r - 1.1 * R0, 0.0) / (0.2 * R0), 2.0));
    float rho = (1.0 - side) * (R_IN + max(r - R0, 0.0) * 2.6) + side * max(r, R_IN);
    float flow = gas(ang - TILT, rho, t, w).x;
    return 1.2 * band * flow * (0.5 + 0.8 * top) * (1.0 - 0.25 * cos(ang - TILT));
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

    float rnd = hash21(cellIdx + 7.13);
    int hsh = int(floor(hash21(cellIdx * 1.7 + 3.1) * 12.0));

    // Координаты (Y вниз, как в оригинале)
    float X = (cellUV.x - 0.5) * aspect;
    float Y = 0.5 - cellUV.y;

    float cam = smooth01(smooth01((t - FLASH + 0.3) / 2.6));
    float zoom = 1.0 + 0.28 * cam;
    float inc  = INC + 0.09 * cam;
    X = X / zoom;
    Y = (Y + 0.02 * cam) / zoom;

    float r = length(vec2(X, Y));
    float ang = atan(Y, X);
    float w = spinFunc(t);
    float flash = exp(-pow((t - FLASH) / 0.22, 2.0));

    // 1. Рисуется фотонное кольцо
    float ringK = smooth01((t - 0.3) / 2.2);
    float around = mod(ang + PI * 0.5, TAU) / TAU;
    float ring = exp(-pow((r - 1.02 * R0) / (0.045 * R0), 2.0)) * smooth01((ringK * 1.08 - around) / 0.08);

    // 2. Дышащая аура
    float diskOn = smooth01((t - 5.0) / 2.8);
    float auraK  = smooth01((t - 2.2) / 1.8) * (1.0 - 0.65 * diskOn);
    float rings  = gas(ang - TILT, R_IN + max(r - R0, 0.0) * 2.6, t, w).x;
    float puff   = 0.5 + 0.5 * ripple(2.0 * ang, 5.0 * r - 0.45 * t, 0.35 * t);
    puff = mix(puff, rings, diskOn);
    float reach = 0.32 * R0 * (0.7 + 0.6 * puff);
    float aura = auraK * exp(-pow(max(r - R0, 0.0) / max(reach, 1e-4), 1.6)) * (0.6 + 0.4 * puff);

    // 3. Аккреционный диск и гравитационное линзирование
    float disk, u, v, phase, lr;
    accretionDisk(X, Y, t, w, inc, disk, u, v, phase, lr);
    float span = R0 + diskOn * (R_OUT * 1.1 - R0);
    disk *= smooth01((t - 5.0) / 0.8) * smooth01((span - abs(u)) / (0.6 * R0)) * (0.55 + 0.45 * smooth01((t - FLASH + 0.3) / 0.4));
    float halo = lensedHalo(r, ang, t, w) * smooth01((t - 5.0) / 2.2);

    float shock = 0.0;
    if (t > FLASH) {
        float front = R0 + (t - FLASH) * 0.55;
        shock = exp(-pow((r - front) / 0.02, 2.0)) * exp(-(t - FLASH) / 0.5) * 0.9;
    }

    // Screen blend
    float soft = 1.0 - (1.0 - clamp(aura * 0.55, 0.0, 1.0)) * (1.0 - clamp(halo, 0.0, 1.0)) * (1.0 - clamp(disk, 0.0, 1.0));
    soft = max(soft, max(disk, halo));
    float heat = max(ring * (0.9 + 0.3 * smooth01((t - 5.0) / 2.0)), max(soft, shock));
    heat *= 1.0 + 1.4 * flash;

    bool inside = r < R0 * 0.97;
    bool frontSide = v > 0.0;
    if (inside && !frontSide) heat = 0.0;
    if (inside && frontSide)  heat = (disk > 0.2) ? disk : 0.0;

    bool on = heat > 0.07;
    int outChar = 0;
    float outLum = 0.0;
    int outColorId = 2; // 0 none, 1 deep, 2 red, 3 orange, 4 amber, 5 hot, 6 star, 7 dust

    if (on) {
        int level = clamp(int(heat * 3.6), 0, 3);
        int animIdx = hsh + int(floor(phase * 2.0 + lr * 6.0));
        outChar = pickFillChar(level, animIdx);
        bool isRing = (ring > aura * 0.8) && (ring > disk) && (ring > halo) && (ring > 0.25);
        if (isRing) outChar = tangentLetter(-sin(ang), cos(ang));

        if      (heat < 0.10) outColorId = 1;
        else if (heat < 0.20) outColorId = 2;
        else if (heat < 0.45) outColorId = 3;
        else if (heat < 0.75) outColorId = 4;
        else                  outColorId = 5;

        outLum = clamp(0.42 + 0.85 * heat, 0.0, 1.3) * (0.35 + 0.65 * smooth01((heat - 0.07) / 0.15));
    } else if (!inside) {
        // Звёзды и космическая пыль на фоне
        if (rnd < 0.0025) {
            outChar = (rnd < 0.0005) ? 8 : (rnd < 0.0012) ? 9 : 1; // '+', '*', '.'
            outColorId = 6;
            outLum  = 0.75 + 0.2 * sin(0.8 * t + rnd * 9000.0);
        } else if (t > 4.0) {
            float ct = cos(TILT), st = sin(TILT);
            float lane = exp(-pow(((-X * st + Y * ct) - 0.02) / 0.09, 2.0));
            if (rnd > 1.0 - 0.035 * lane) {
                outChar = (rnd > 1.0 - 0.01 * lane) ? 3 : 2; // ':', ','
                outColorId = 7;
                outLum  = 0.3 * smooth01((t - 4.0) / 3.0);
            }
        }
    }

    return vec4(float(outChar), outLum, float(outColorId), on ? clamp(heat, 0.0, 1.2) : 0.0);
}

vec3 packedColor(int id) {
    if (id == 1) return COL_DEEP;
    if (id == 2) return COL_RED;
    if (id == 3) return COL_ORANGE;
    if (id == 4) return COL_AMBER;
    if (id == 5) return COL_HOT;
    if (id == 6) return COL_STAR;
    if (id == 7) return COL_DUST;
    return COL_HOT;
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

    // Мягкий неоновый glow от горячего газа
    color += col * clamp(cell.a, 0.0, 1.2) * 0.22;

    fragColor = vec4(color, 1.0);
}
