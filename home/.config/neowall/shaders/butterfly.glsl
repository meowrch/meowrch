// BUTTERFLY · GLSL port for neowall (Shadertoy format)
// Original Python script by JIN2 (@jin_22ee)
//
// The scene is evaluated once per ASCII cell in Buffer A (a quarter-size
// pass), and the Image pass only stamps glyphs. The glass breaks once when
// the wallpaper is first shown, then dissolves and the swarm flies forever.

const float PI  = 3.14159265;
const float TAU = 6.28318530;
const float LOOP = 20.0;

// Intro: the pane breaks shortly after the wallpaper appears, then the
// shards fade out and only the butterflies remain.
const float GLASS_FADE_START = 6.0;
const float GLASS_FADE_END = 10.0;

// One ASCII cell is a few texels of the quarter-size Buffer A. The count is
// derived from the buffer resolution so the character grid keeps the original
// ~85 rows on any screen instead of growing with the display.
const float CELL_ROWS = 85.0;

vec2 cellTexels(vec2 bufRes) {
    float h = max(1.0, floor(bufRes.y / CELL_ROWS));
    float w = max(1.0, floor(h * 0.6 + 0.5));
    return vec2(w, h);
}

// Цвета тегов из оригинала
const vec3 COL_BODY  = vec3(0.965, 0.988, 1.000);
const vec3 COL_WING  = vec3(0.698, 0.894, 1.000);
const vec3 COL_GLASS = vec3(0.839, 0.941, 0.957);

// --- Хеши и вспомогательная математика ---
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

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

// --- Процедурный 5x7 ASCII-шрифт (битовые маски) ---
// Возвращает 1.0, если пиксель (px, py) в [0..4, 0..6] закрашен
float glyphPixel(int id, ivec2 p) {
    if (p.x < 0 || p.x > 4 || p.y < 0 || p.y > 6) return 0.0;
    int row = 0;
    int y = 6 - p.y; // сверху вниз

    if (id == 0) return 0.0; // пробел
    else if (id == 1) { // '.'
        row = (y == 6) ? 4 : 0;
    } else if (id == 2) { // ':'
        row = (y == 2 || y == 5) ? 4 : 0;
    } else if (id == 3) { // '-'
        row = (y == 3) ? 14 : 0;
    } else if (id == 4) { // '|'
        row = (y >= 1 && y <= 5) ? 4 : 0;
    } else if (id == 5) { // '/'
        if (y == 1) row = 1; else if (y == 2) row = 2; else if (y == 3) row = 4;
        else if (y == 4) row = 8; else if (y == 5) row = 16;
    } else if (id == 6) { // '\'
        if (y == 1) row = 16; else if (y == 2) row = 8; else if (y == 3) row = 4;
        else if (y == 4) row = 2; else if (y == 5) row = 1;
    } else if (id == 7) { // '+'
        if (y == 3) row = 14; else if (y == 2 || y == 4) row = 4;
    } else if (id == 8) { // '*'
        if (y == 2 || y == 4) row = 10; else if (y == 3) row = 14; else if (y == 1 || y == 5) row = 4;
    } else if (id == 9) { // 'x'
        if (y == 2 || y == 5) row = 10; else if (y == 3 || y == 4) row = 4;
    } else if (id == 10) { // '#'
        if (y == 2 || y == 4) row = 31; else if (y >= 1 && y <= 5) row = 10;
    } else if (id == 11) { // '8'
        if (y == 1 || y == 3 || y == 5) row = 14; else if (y == 2 || y == 4) row = 17;
    } else if (id == 12) { // 'B'
        if (y == 1 || y == 3 || y == 5) row = 30; else if (y == 2 || y == 4) row = 17;
    } else if (id == 13) { // '%'
        if (y == 1) row = 25; else if (y == 2) row = 26; else if (y == 3) row = 4;
        else if (y == 4) row = 11; else if (y == 5) row = 19;
    }

    int bit = (row >> (4 - p.x)) & 1;
    return float(bit);
}

// --- Тайминги ударов по стеклу ---
float thud(float t) {
    float v = 0.0;
    if (t >= 0.20) v = max(v, 0.4 * exp(-(t - 0.20) * 10.0));
    if (t >= 0.72) v = max(v, exp(-(t - 0.72) * 8.0));
    if (t >= 1.32) v = max(v, exp(-(t - 1.32) * 8.0));
    if (t >= 1.92) v = max(v, exp(-(t - 1.92) * 8.0));
    if (t >= 2.52) v = max(v, exp(-(t - 2.52) * 8.0));
    return v;
}

float jolts(float t) {
    float level = 0.0;
    float run = 0.045;
    if (t >= 0.72) level = mix(0.00, 0.30, 1.0 - pow(1.0 - min((t - 0.72) / run, 1.0), 3.0));
    if (t >= 1.32) level = mix(0.30, 0.52, 1.0 - pow(1.0 - min((t - 1.32) / run, 1.0), 3.0));
    if (t >= 1.92) level = mix(0.52, 0.75, 1.0 - pow(1.0 - min((t - 1.92) / run, 1.0), 3.0));
    if (t >= 2.52) level = mix(0.75, 1.00, 1.0 - pow(1.0 - min((t - 2.52) / run, 1.0), 3.0));
    return level;
}

// --- Форма крыла бабочки (верхнее + нижнее крыло в 2D) ---
float wingMask(vec2 p) {
    // p.x >= 0 (правое крыло, левое симметрично через abs)
    float x = abs(p.x);
    float y = p.y;
    // Верхнее крыло (forewing)
    vec2 f = vec2((x - 0.48) / 0.54, (y - 0.26) / 0.36);
    float d1 = length(f - vec2(0.15 * f.y, 0.0)) - 1.0;
    // Нижнее крыло (hindwing)
    vec2 h = vec2((x - 0.32) / 0.36, (y + 0.32) / 0.34);
    float d2 = length(h) - 1.0;
    // Плавное объединение
    float d = min(d1, d2);
    return step(d, 0.0);
}

// --- Позиция бабочки #i в момент времени t ---
vec3 butterflyPos(int i, float t, out float born, out float beatFreq, out float size, out float ph0) {
    float fi = float(i);
    float gold = 0.618034;

    float depth = -5.0 + 7.0 * pow(fract(fi * gold), 1.6);
    float d = 6.0 - depth;
    float reach = d * 0.345 * 0.7;

    vec3 home = vec3(
        (fract(fi * gold * 2.3) - 0.5) * 2.0 * reach,
        0.4 + (fract(fi * 0.37 + 0.2) - 0.62) * 2.0 * d * 0.307 * 0.7,
        depth
    );
    if (d < 5.0) home.y = max(home.y, 0.4 - d * 0.307 * 0.25);
    if (i == 7) { home = vec3(0.55, 0.45, 2.6); reach = 0.7; }

    // The whole swarm leaves the broken pane during the intro; after that
    // every butterfly simply roams on its own sine path forever.
    born = 1.0 + fi * 0.24 + 0.12 * sin(fi * 3.1);
    vec3 w  = 0.25 + 0.30 * vec3(hash11(fi * 1.3 + 1.0), hash11(fi * 2.7 + 2.0), hash11(fi * 4.1 + 3.0));
    vec3 ph = TAU  * vec3(hash11(fi * 5.3 + 4.0), hash11(fi * 6.7 + 5.0), hash11(fi * 8.1 + 6.0));
    ph0 = ph.x;
    beatFreq = 2.6 + 1.0 * hash11(fi * 9.7 + 7.0);
    size = 0.17 + 0.07 * hash11(fi * 11.3 + 8.0);

    float a = max(0.0, t - born);
    vec3 roam = home + vec3(
        sin(w.x * t + ph.x) * reach * 1.6 + sin(w.y * 2.3 * t) * reach * 0.2,
        sin(w.y * t + ph.y) * reach * 0.75 + sin(w.z * 3.1 * t + ph.z) * 0.1,
        sin(w.z * t + ph.z) * 1.3
    );

    float u = smooth01(a / 2.8);
    vec3 swirl = vec3(cos(a * 2.2 + ph.x), 0.0, sin(a * 2.2 + ph.x)) * 0.5 * sin(PI * u);
    vec3 gate = vec3(1.7, 0.55, 0.0);

    return mix(gate, roam, u) + swirl;
}

// Проекция 3D -> UV экрана (как в camera() из Python)
vec3 project3D(vec3 p, float aspect) {
    vec3 rel = p - vec3(0.0, 0.4, 6.0);
    float z = -rel.z; // камера смотрит вдоль -Z
    float zz = max(z, 0.2);
    float F = 2.9;
    float sx = 0.5 + (rel.x / zz) * F * 0.5 / aspect;
    float sy = 0.5 + (rel.y / zz) * F * 0.5;
    return vec3(sx, sy, z);
}

// One ASCII cell -> packed (char, luminance, colour id, glow). Everything
// here only depends on the cell, which is why the pass runs at cell size.
// Colour id: 0 = empty, 1 = body, 2 = wing, 3 = glass.
vec4 cellScene(vec2 fragCoord, vec2 cellTexels) {
    float t = iTime;
    float aspect = iResolution.x / iResolution.y;

    vec2 cellSize = cellTexels;
    vec2 fc = fragCoord;
    vec2 cellIdx = floor(fc / cellSize);

    // Only the top-left texel of a cell carries the result; the rest of the
    // cell leaves early, which is what makes the quarter-size pass cheap.
    ivec2 ip = ivec2(fc);
    ivec2 cellTex = ivec2(cellSize);
    if (ip.x - cellTex.x * (ip.x / cellTex.x) != 0 ||
        ip.y - cellTex.y * (ip.y / cellTex.y) != 0) return vec4(0.0);

    vec2 cellUV  = (cellIdx + 0.5) * cellSize / iResolution.xy;

    float cellHash = hash21(cellIdx);

    int   outChar = 0;
    float outLum  = 0.0;
    int   outColorId = 0;
    float bestZ   = 99.0;
    float softGlow = 0.0;

    // The glass is part of the intro only: once it has played, it fades out
    // and never comes back.
    float glassOn = 1.0 - smooth01((t - GLASS_FADE_START) / (GLASS_FADE_END - GLASS_FADE_START));

    // =========================================================================
    // 1. РАЗБИТОЕ СТЕКЛО (GATE)
    // =========================================================================
    vec3 gateProj = project3D(vec3(1.7, 0.55, 0.0), aspect);
    vec2 dGate = (cellUV - gateProj.xy) * vec2(aspect, 1.0);
    float rad = length(dGate);
    float ang = atan(dGate.y, dGate.x);

    float holeR = 0.028 * (1.0 + 0.22 * sin(5.0 * ang + 1.0) + 0.12 * sin(11.0 * ang));
    bool inHole = (rad < holeR) && (t >= 2.54);

    if (t >= 0.20 && glassOn > 0.001) {
        float ring = thud(t);
        float reach = jolts(t);

        // Первая тонкая трещина (hairline)
        float hairLen = 0.10 * (1.0 - pow(1.0 - min((t - 0.20) / 0.14, 1.0), 3.0));
        float hairDist = abs(dGate.y + sin(dGate.x * 28.0) * 0.005);
        if (rad < hairLen && hairDist < 0.004 && !inHole) {
            outChar = 3; // '-'
            outLum = (0.7 + 0.3 * ring) * glassOn;
            outColorId = 3;
        }

        // 10 радиальных трещин
        if (t >= 0.72 && !inHole) {
            float sector = floor((ang + PI) / TAU * 10.0);
            float sAng = (sector + 0.5) / 10.0 * TAU - PI + (hash11(sector * 7.1) - 0.5) * 0.22;
            float wiggle = sin(rad * 45.0 + sector * 3.0) * 0.04;
            float da = abs(mod(ang - sAng + wiggle + PI, TAU) - PI);
            float crackMaxLen = (0.18 + 0.20 * hash11(sector * 3.7)) * reach;
            float crackW = 0.0045 / max(rad, 0.03);

            if (rad > holeR * 0.85 && rad < crackMaxLen && da < crackW) {
                float fade = clamp(1.1 - 0.9 * pow(rad / max(crackMaxLen, 0.01), 0.8) + 0.35 * ring, 0.1, 1.0);
                // Подбираем символ по наклону трещины
                vec2 dir = vec2(cos(ang), sin(ang));
                int slash = (abs(dir.y) < abs(dir.x) * 0.4) ? 3 :
                            (abs(dir.x) < abs(dir.y) * 0.4) ? 4 :
                            (dir.x * dir.y > 0.0) ? 5 : 6;
                if (cellHash > 0.94) slash = 8; // '*' блик
                outChar = slash;
                outLum = fade * glassOn;
                outColorId = 3;
            }
        }

        // Концентрические кольца трещин
        float ringsT[3]; ringsT[0] = 1.92; ringsT[1] = 2.52; ringsT[2] = 2.60;
        float ringsR[3]; ringsR[0] = 0.042; ringsR[1] = 0.075; ringsR[2] = 0.120;
        for (int r = 0; r < 3; r++) {
            if (t >= ringsT[r] && !inHole) {
                float rr = ringsR[r] * (1.0 + 0.08 * sin(ang * 7.0 + float(r) * 2.0));
                if (abs(rad - rr) < 0.0045 && hash11(floor(ang * 3.0) + float(r) * 11.0) > 0.25) {
                    float l = clamp(0.85 - 0.15 * float(r) + 0.3 * ring, 0.0, 1.0) * glassOn;
                    if (l > outLum) {
                        outChar = (abs(sin(ang)) < 0.45) ? 4 : 3;
                        outLum = l;
                        outColorId = 3;
                    }
                }
            }
        }

        // Рваный светящийся край дыры после пробития
        if (t >= 2.54 && !inHole && rad < holeR + 0.018 && cellHash < 0.78) {
            float rimLum = mix(1.0, 0.55, (rad - holeR) / 0.018);
            rimLum *= 0.8 + 0.2 * sin(t * 3.0 + cellHash * 13.0);
            outChar = (cellHash < 0.25) ? 10 : (cellHash < 0.5) ? 11 : (cellHash < 0.75) ? 12 : 13;
            outLum = rimLum * glassOn;
            outColorId = 3;
            softGlow += 0.25 * rimLum * glassOn;
        }

        // Мелкие осколки и стеклянная пыль
        if (!inHole && rad < 0.28 * reach && cellHash > 0.985 && outChar == 0) {
            outChar = 1; // '.'
            outLum = 0.35 * glassOn;
            outColorId = 3;
        }
        // Падающая пыль из-под дыры
        if (t >= 2.54 && dGate.y < 0.0 && abs(dGate.x) < holeR * 1.4 && dGate.y > -0.35 && outChar == 0) {
            float dustSeed = hash21(vec2(cellIdx.x, floor((cellUV.y + t * 0.25) * 40.0)));
            if (dustSeed > 0.96) {
                outChar = (dustSeed > 0.98) ? 2 : 1;
                outLum = 0.45 * (1.0 - abs(dGate.y) / 0.35) * glassOn;
                outColorId = 3;
            }
        }
    }

    // =========================================================================
    // 2. СТАЯ ИЗ 22 3D-БАБОЧЕК + БЛЁСТКИ
    // =========================================================================
    for (int i = 0; i < 22; i++) {
        float born, beatFreq, size, ph0;
        vec3 pos = butterflyPos(i, t, born, beatFreq, size, ph0);
        float a = t - born;
        if (a < 0.0) continue;

        float bDummy, fDummy, sDummy, pDummy;
        vec3 posNext = butterflyPos(i, t + 0.25, bDummy, fDummy, sDummy, pDummy);
        vec3 vel = posNext - pos;
        float yaw = clamp(vel.x * 1.6, -0.75, 0.75);

        float beat = beatFreq * t + ph0;
        float flap = 0.5 + 0.5 * sin(beat * TAU);
        pos.y -= 0.035 * cos(beat * TAU); // покачивание тела

        float curSize = size * (0.15 + 0.85 * smooth01(a / 1.0));
        vec3 proj = project3D(pos, aspect);

        // Быстрая отсечка по экрану (чтобы GPU не напрягался зря)
        vec2 dp = (cellUV - proj.xy) * vec2(aspect, 1.0);
        float screenScale = 2.9 * 0.5 / max(proj.z, 0.2);
        float bound = curSize * screenScale * 1.6;

        // Мягкое свечение вокруг бабочки
        float glowDist = length(dp);
        float glowFactor = smooth01(a / 0.5) * clamp(1.4 - proj.z / 16.0, 0.6, 1.0);
        softGlow += exp(-glowDist * glowDist / (bound * bound * 0.8 + 0.0005)) * 0.12 * glowFactor;

        if (glowDist < bound && proj.z > 0.2 && proj.z < bestZ) {
            // Переводим экранное смещение в локальные координаты бабочки
            vec2 localP = dp / (curSize * screenScale);
            localP = rot2(-yaw * 0.6) * localP;

            // Имитация взмаха крыльев (перспективное сжатие по X)
            float lift = -0.3 + 1.55 * flap;
            float wingScaleX = max(0.18, abs(cos(lift)));
            vec2 wp = vec2(localP.x / wingScaleX, localP.y);

            bool isBody = abs(localP.x) < 0.09 && abs(localP.y) < 0.36;
            bool isWing = wingMask(wp) > 0.5;

            if (isBody || isWing) {
                bestZ = proj.z;
                float core = exp(-((abs(wp.x) - 0.1) * (abs(wp.x) - 0.1) + wp.y * wp.y) * 3.0);
                float lum = (isBody ? 1.0 : (0.62 + 0.38 * core)) * glowFactor * 1.15;
                lum = clamp(lum, 0.0, 1.0);

                // Выбор ASCII-символа по яркости + лёгкое мерцание
                float anim = floor(t * 4.0 + cellHash * 11.0);
                float pick = hash11(cellHash * 97.0 + anim);
                int ch = 1;
                if (lum > 0.82) ch = (pick > 0.5) ? 11 : 12;      // '8', 'B'
                else if (lum > 0.62) ch = (pick > 0.5) ? 10 : 13; // '#', '%'
                else if (lum > 0.42) ch = (pick > 0.5) ? 9 : 7;   // 'x', '+'
                else ch = (pick > 0.5) ? 2 : 1;                   // ':', '.'

                if (isBody) ch = 4; // '|'
                outChar = ch;
                outLum  = lum;
                outColorId = isBody ? 1 : 2;
            }
        }

        // Блёстки (шлейф из 6 точек позади каждой бабочки)
        for (int g = 1; g <= 6; g++) {
            float age = float(g) * 0.18;
            if (a - age < 0.3) continue;
            vec3 gPos = butterflyPos(i, t - age, bDummy, fDummy, sDummy, pDummy);
            float seed = hash11(float(i * 19 + g * 7));
            gPos += (vec3(seed, fract(seed * 13.7), fract(seed * 29.3)) - 0.5) * 0.25 * age;
            gPos.y -= 0.09 * age * age;

            vec3 gProj = project3D(gPos, aspect);
            if (gProj.z > 0.2 && gProj.z < bestZ) {
                vec2 gDist = abs(cellUV - gProj.xy) * iResolution.xy;
                if (gDist.x < cellSize.x * 0.6 && gDist.y < cellSize.y * 0.6) {
                    float twinkle = 0.55 + 0.45 * pow(sin(age * 14.0 + float(g) * 2.1), 2.0);
                    float gLum = pow(clamp(1.0 - age / 1.5, 0.0, 1.0), 1.3) * twinkle * glowFactor;
                    if (gLum > outLum) {
                        outChar = (gLum > 0.65) ? 8 : (gLum > 0.35) ? 7 : 1; // '*', '+', '.'
                        outLum  = gLum;
                        outColorId = 2;
                    }
                }
            }
        }
    }

    return vec4(float(outChar), outLum, float(outColorId), softGlow);
}

vec3 packedColor(float id) {
    if (id < 0.5) return vec3(0.0);
    if (id < 1.5) return COL_BODY;
    if (id < 2.5) return COL_WING;
    return COL_GLASS;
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

    // The fists on the pane shake the whole character grid.
    float kShake = thud(iTime);
    vec2 shake = vec2(sin(iTime * 90.0) * 2.0, cos(iTime * 70.0) * 1.0) * kShake * cellScreen;

    vec2 fc = fragCoord + shake;
    vec2 cellIdx = floor(fc / cellScreen);
    vec2 local = fract(fc / cellScreen);
    ivec2 px = ivec2(floor(local * vec2(5.0, 7.0)));

    // Buffer A holds one cell per cellTex block, so the cell corner is its
    // texel; the clamp keeps the shaken border inside the texture.
    ivec2 corner = clamp(ivec2(cellIdx * cellTex), ivec2(0), ivec2(bufRes) - 1);
    vec4 cell = texelFetch(iChannel0, corner, 0);
    int ch = int(floor(cell.r + 0.5));
    float lum = cell.g;
    vec3 col = packedColor(floor(cell.b + 0.5));

    float mask = glyphPixel(ch, px);
    vec3 color = col * lum * mask + COL_WING * cell.a * 0.55;

    fragColor = vec4(color, 1.0);
}
