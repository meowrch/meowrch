// WATCHING · GLSL port for neowall (Shadertoy format)
// Original Python script by JIN2 (@jin_22ee)

const float LOOP = 18.0;

const vec3 COL_WHITE = vec3(0.941, 0.949, 0.973);
const vec3 COL_HI    = vec3(1.000, 1.000, 1.000);
const vec3 COL_GRAY  = vec3(0.667, 0.675, 0.714);

// --- Хеши ---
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

// --- Процедурный 5x7 ASCII-шрифт ---
float glyphPixel(int id, ivec2 p) {
    if (p.x < 0 || p.x > 4 || p.y < 0 || p.y > 6) return 0.0;
    int row = 0;
    int y = 6 - p.y;

    if (id == 0) return 0.0;
    else if (id == 1) { // '.'
        row = (y == 6) ? 4 : 0;
    } else if (id == 2) { // ':'
        row = (y == 2 || y == 5) ? 4 : 0;
    } else if (id == 3) { // '-'
        row = (y == 3) ? 14 : 0;
    } else if (id == 4) { // '+'
        if (y == 3) row = 14; else if (y == 2 || y == 4) row = 4;
    } else if (id == 5) { // 'i' / '!'
        if (y == 1 || (y >= 3 && y <= 5)) row = 4;
    } else if (id == 6) { // 'x'
        if (y == 2 || y == 5) row = 10; else if (y == 3 || y == 4) row = 4;
    } else if (id == 7) { // 'a' / 'e' / 'o'
        if (y == 2 || y == 5) row = 14; else if (y == 3 || y == 4) row = 17;
    } else if (id == 8) { // '#'
        if (y == 2 || y == 4) row = 31; else if (y >= 1 && y <= 5) row = 10;
    } else if (id == 9) { // '8'
        if (y == 1 || y == 3 || y == 5) row = 14; else if (y == 2 || y == 4) row = 17;
    } else if (id == 10) { // 'B'
        if (y == 1 || y == 3 || y == 5) row = 30; else if (y == 2 || y == 4) row = 17;
    } else if (id == 11) { // '%'
        if (y == 1) row = 25; else if (y == 2) row = 26; else if (y == 3) row = 4;
        else if (y == 4) row = 11; else if (y == 5) row = 19;
    }

    return float((row >> (4 - p.x)) & 1);
}

// --- Формы век (SHAPES из Python) ---
// Возвращает vec4(pl, pr, pt, pb) и vec4(low, hood, shear, rf)
void getShape(int idx, out vec4 p1, out vec4 p2) {
    int s = idx % 11;
    if      (s == 0)  { p1 = vec4(2.0, 2.0, 0.75, 0.85); p2 = vec4(0.75, 0.00,  0.00, 0.78); } // almond
    else if (s == 1)  { p1 = vec4(1.6, 1.6, 0.55, 0.55); p2 = vec4(0.95, 0.00,  0.00, 0.84); } // round
    else if (s == 2)  { p1 = vec4(2.6, 1.7, 0.85, 0.90); p2 = vec4(0.60, 0.22,  0.10, 0.74); } // hooded
    else if (s == 3)  { p1 = vec4(1.8, 3.0, 0.70, 0.90); p2 = vec4(0.55, 0.10, -0.12, 0.76); } // outer up
    else if (s == 4)  { p1 = vec4(3.0, 3.0, 1.00, 1.10); p2 = vec4(0.50, 0.00,  0.00, 0.70); } // narrow
    else if (s == 5)  { p1 = vec4(1.7, 2.3, 0.60, 0.70); p2 = vec4(0.90, 0.00,  0.06, 0.80); } // deep lower
    else if (s == 6)  { p1 = vec4(2.2, 1.5, 0.90, 0.60); p2 = vec4(0.80, 0.28, -0.05, 0.77); } // heavy lid
    else if (s == 7)  { p1 = vec4(1.3, 1.3, 0.45, 0.45); p2 = vec4(1.00, 0.00,  0.00, 0.88); } // circle
    else if (s == 8)  { p1 = vec4(3.2, 3.2, 1.10, 1.10); p2 = vec4(0.60, 0.00,  0.00, 0.80); } // narrow iris
    else if (s == 9)  { p1 = vec4(1.5, 3.4, 0.50, 1.00); p2 = vec4(0.45, 0.35,  0.18, 0.72); } // teardrop
    else              { p1 = vec4(3.4, 1.4, 1.20, 0.50); p2 = vec4(0.95, 0.00, -0.20, 0.80); } // heavy lower
}

// --- Случайные рывки взгляда (darts) ---
vec2 dartGaze(float seed, float t) {
    float stepIdx = floor(t * 4.5 + seed * 3.0);
    float side = (hash11(stepIdx * 13.7 + seed) > 0.5) ? 1.0 : -1.0;
    float gx = side * (0.45 + 0.55 * hash11(stepIdx * 7.3 + seed * 2.1));
    float gy = (hash11(stepIdx * 19.1 + seed * 4.7) - 0.5) * 1.1;
    return vec2(gx, gy);
}

// --- Отрисовка одного глаза ---
void paintEye(
    vec2 pos, vec2 ab, int shapeIdx, float tilt, float shakeAmt,
    float openVal, vec2 gaze, float pupilScale, float scaleVal,
    float t, vec2 XY, float rnd1, float rnd2,
    inout int outChar, inout float outLum, inout vec3 outCol
) {
    vec4 p1, p2;
    getShape(shapeIdx, p1, p2);
    float pl = p1.x, pr = p1.y, pt = p1.z, pb = p1.w;
    float low = p2.x, hood = p2.y, shear = p2.z, rf = p2.w;

    // Дрожание глаза (12 FPS как в оригинале)
    float ft = floor(t * 12.0);
    float jx = (mod(ft * 7919.0 + pos.x, 7.0) - 3.0) * shakeAmt;
    float jy = (mod(ft * 104729.0 + pos.y, 5.0) - 2.0) * shakeAmt;

    vec2 dxy = XY - pos - vec2(jx, jy);
    float c = cos(tilt), s = sin(tilt);
    float x = c * dxy.x + s * dxy.y;
    float y = -s * dxy.x + c * dxy.y;
    y -= shear * x;

    float a = ab.x * scaleVal;
    float b = ab.y * scaleVal;
    float u = x / a;
    if (abs(u) >= 1.02) return;

    float k = clamp(1.0 - pow(min(abs(u), 1.0), (u < 0.0) ? pl : pr), 0.0, 1.0);

    // Закрытое веко + ресницы
    if (openVal < 0.1) {
        float d = y - 0.30 * b * pow(k, 0.9);
        if (abs(u) < 1.0 && abs(d) < 6.0) {
            outChar = 3; // '-'
            outLum  = 0.45 + 0.12 * sin(t * 2.2);
            outCol  = COL_WHITE;
        } else if (abs(u) < 0.95 && d > 6.0 && d < 28.0 && rnd2 < 0.30 * (1.0 - (d - 6.0) / 22.0)) {
            outChar = 4; // '+'
            outLum  = 0.34;
            outCol  = COL_WHITE;
        }
        return;
    }

    float n = (rnd1 - 0.5) * 18.0;
    float top = b * openVal * (1.0 - hood) * pow(k, pt);
    float bot = b * openVal * low * pow(k, pb);
    bool inside = (abs(u) < 1.0) && (y > -top + n) && (y < bot + n);

    float r = rf * b * pupilScale;
    vec2 irisPos = vec2(gaze.x * 0.42 * a, gaze.y * 0.40 * b);
    float dist = length(vec2(x, y) - irisPos);
    bool isIris = inside && (dist < r);

    if (inside) {
        float anim = floor(rnd1 * 12.0 + t * 2.2);
        float pick = hash11(anim * 17.3 + rnd2 * 31.1);

        if (!isIris) {
            // Белок глаза
            float edgeD = min(y + top - n, bot + n - y);
            float shade = pow(clamp(edgeD / (0.4 * b), 0.0, 1.0), 0.55);
            float wl = clamp((0.6 + 0.45 * pow(k, 0.4)) * (0.55 + 0.45 * shade) + (rnd2 - 0.5) * 0.2, 0.18, 1.0);

            int ch = 5;
            if      (wl > 0.78) ch = (pick > 0.5) ? 9 : 10; // '8', 'B'
            else if (wl > 0.58) ch = (pick > 0.5) ? 8 : 11; // '#', '%'
            else if (wl > 0.38) ch = (pick > 0.5) ? 7 : 6;  // 'o', 'x'
            else                ch = (pick > 0.5) ? 5 : 2;  // 'i', ':'

            outChar = ch;
            outLum  = wl;
            outCol  = COL_WHITE;
        } else {
            // Радужка и зрачок
            float q = clamp((dist / r - 0.60) / 0.40, 0.0, 1.0);
            float rim = min(0.30 * q * q * (3.0 - 2.0 * q) * (1.0 + 1.3 * clamp((y - irisPos.y) / r, 0.0, 1.0)), 0.7);
            if (rim < 0.04) {
                outChar = 0;
                outLum  = 0.0;
            } else {
                outChar = (pick > 0.5) ? 7 : 6;
                outLum  = rim;
                outCol  = COL_GRAY;
            }

            // Два ярких блика '8'
            vec2 h1 = vec2(x, y) - irisPos - vec2(0.16, -0.42) * r;
            vec2 h2 = vec2(x, y) - irisPos - vec2(0.40, -0.40) * r;
            float r1 = max(0.085 * r / 7.0, 0.9);
            float r2 = max(0.055 * r / 7.0, 0.9);
            if (dot(h1 / vec2(8.0, 12.0), h1 / vec2(8.0, 12.0)) < r1 * r1 ||
                dot(h2 / vec2(8.0, 12.0), h2 / vec2(8.0, 12.0)) < r2 * r2) {
                outChar = 9; // '8'
                outLum  = 1.0;
                outCol  = COL_HI;
            }
        }
    } else if (abs(u) < 0.98) {
        // Ресницы снаружи век
        float dUp = -top + n - y;
        float dDn = y - bot - n;
        float fd = (dUp > 0.0) ? dUp : dDn;
        if (fd > 0.0 && fd < 30.0 && rnd2 < 0.5 * (1.0 - fd / 30.0)) {
            outChar = 4; // '+'
            outLum  = 0.42;
            outCol  = COL_WHITE;
        }
    }
}

// Моргание (длительность 0.20с)
float applyBlink(float o, float t, float tb) {
    float d = (t - tb) / 0.20;
    if (d >= 0.0 && d < 1.0) {
        o = min(o, floor(abs(2.0 * d - 1.0) * 4.0 + 0.5) / 4.0);
    }
    return o;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    float t = iTime;
    float aspect = iResolution.x / iResolution.y;

    // Сетка ASCII (как 8x12 при 960p)
    float cellH = max(10.0, floor(iResolution.y / 80.0));
    float cellW = floor(cellH * 0.667);
    vec2 cellSize = vec2(cellW, cellH);

    vec2 cellIdx = floor(fragCoord / cellSize);
    vec2 local   = fract(fragCoord / cellSize);
    ivec2 px     = ivec2(floor(local * vec2(5.0, 7.0)));

    // Глитч: случайный сдвиг полос по горизонтали (~7% кадров)
    float frameId = floor(t * 30.0);
    bool glitchActive = (t > 3.0) && (hash11(frameId * 13.37 + 99.0) < 0.07);
    if (glitchActive) {
        float band = floor(cellIdx.y / 5.0);
        if (hash11(band * 7.1 + frameId * 3.3) > 0.72) {
            float shift = floor((hash11(band * 19.7 + frameId) - 0.5) * 20.0);
            cellIdx.x += shift;
        }
    }

    // Координаты XY в виртуальном пространстве оригинала (960px по высоте, Y вниз)
    vec2 cellUV = (cellIdx + 0.5) * cellSize / iResolution.xy;
    vec2 XY = vec2((cellUV.x - 0.5) * 960.0 * aspect, (0.5 - cellUV.y) * 960.0);

    float rnd1 = hash21(cellIdx + 11.3);
    float rnd2 = hash21(cellIdx * 1.7 + 47.1);

    int   outChar = 0;
    float outLum  = 0.0;
    vec3  outCol  = vec3(0.0);

    // Редкий сбой кадра: разреженные полосы вместо полного чёрного кадра. A
    // hard 2.5% chance of drawing nothing read as the wallpaper disappearing,
    // so the glitch keeps the eyes and only shreds a few cells.
    bool flicker = (t > 3.0) && (hash11(frameId * 29.1 + 7.0) < 0.025);
    if (flicker && rnd1 < 0.06) {
        outChar = (rnd1 < 0.03) ? 6 : 4;
        outLum  = 0.22 + 0.25 * rnd2;
        outCol  = COL_WHITE;
    } else {
        // --- СЦЕНА 1: Закрытый глаз дёргается (0.0 - 3.0с) ---
        if (t < 3.0) {
            float o = 0.0;
            vec2 g = vec2(-0.6, 0.5);
            if (t >= 1.25 && t < 1.40) { o = 0.20; g = vec2(-0.9, 0.2); }
            else if (t >= 2.05 && t < 2.20) { o = 0.18; g = vec2(0.7, 0.3); }
            paintEye(vec2(0.0, -20.0), vec2(280.0, 160.0), 0, 0.0, 1.0, o, g, 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);
        }

        // --- СЦЕНА 2: Серия склеек (3.0 - 6.7с) ---
        if (t >= 3.0 && t < 4.0)
            paintEye(vec2(0.0, 10.0), vec2(216.0, 123.0), 0, -0.03, 1.0, applyBlink(1.0, t, 3.45), dartGaze(1.0, t), 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);
        if (t >= 3.9 && t < 4.8)
            paintEye(vec2(250.0, -70.0), vec2(136.0, 109.0), 7, 0.0, 1.0, applyBlink(1.0, t, 4.35), dartGaze(2.0, t), 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);
        if (t >= 4.6 && t < 5.5)
            paintEye(vec2(-240.0, 90.0), vec2(184.0, 96.0), 8, -0.10, 1.0, applyBlink(1.0, t, 5.05), dartGaze(3.0, t), 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);
        if (t >= 5.4 && t < 6.3)
            paintEye(vec2(30.0, 110.0), vec2(120.0, 74.0), 3, 0.15, 1.0, applyBlink(1.0, t, 5.85), dartGaze(4.0, t), 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);
        if (t >= 6.2 && t < 6.9)
            paintEye(vec2(-120.0, -120.0), vec2(160.0, 112.0), 9, -0.20, 1.0, 1.0, dartGaze(5.0, t), 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);

        // --- СЦЕНА 3: Крупный план (6.9 - 8.7с) ---
        if (t >= 6.9 && t < 8.7) {
            vec2 g = vec2(0.0);
            if (t >= 7.50 && t < 7.62) g = vec2(-0.8, -0.3);
            else if (t >= 8.00 && t < 8.12) g = vec2(0.9, 0.2);
            paintEye(vec2(0.0, 0.0), vec2(230.0, 162.0), 1, 0.0, 2.5, applyBlink(1.25, t, 8.2), g, 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);
        }

        // --- СЦЕНА 4: Быстрые взгляды (8.4 - 12.3с) ---
        if (t >= 8.4 && t < 9.2)
            paintEye(vec2(-250.0, -150.0), vec2(96.0, 67.0), 4, 0.0, 1.0, 1.0, dartGaze(6.0, t), 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);
        if (t >= 9.0 && t < 9.8)
            paintEye(vec2(230.0, 140.0), vec2(168.0, 84.0), 10, 0.20, 1.0, 1.0, dartGaze(7.0, t), 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);
        if (t >= 9.6 && t < 10.3)
            paintEye(vec2(-60.0, 170.0), vec2(112.0, 90.0), 2, -0.10, 1.0, 1.0, dartGaze(8.0, t), 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);
        if (t >= 10.1 && t < 10.8)
            paintEye(vec2(150.0, -170.0), vec2(144.0, 65.0), 6, 0.25, 1.0, 1.0, dartGaze(9.0, t), 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);
        if (t >= 10.6 && t < 11.3)
            paintEye(vec2(-200.0, 40.0), vec2(88.0, 62.0), 5, 0.0, 1.0, 1.0, dartGaze(10.0, t), 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);
        if (t >= 11.1 && t < 11.8)
            paintEye(vec2(0.0, 0.0), vec2(128.0, 70.0), 1, 0.08, 1.0, applyBlink(1.0, t, 11.45), dartGaze(11.0, t), 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);
        if (t >= 11.6 && t < 12.4)
            paintEye(vec2(100.0, -100.0), vec2(80.0, 60.0), 9, -0.10, 1.0, 1.0, dartGaze(12.0, t), 1.0, 1.0, t, XY, rnd1, rnd2, outChar, outLum, outCol);

        // --- СЦЕНА 5: Рой из 13 глаз, повторяющийся взгляд в душу ---
        // The swarm is permanent. The stare is a beat that swells and settles
        // on a fixed period instead of latching on at 16.4 s forever, so the
        // wallpaper keeps moving for as long as it runs.
        if (t >= 12.4) {
            float starePhase = mod(t - 16.4, 24.0);
            float stareAmt = smooth01(starePhase / 0.35) * (1.0 - smooth01((starePhase - 2.9) / 1.1));
            bool stare = stareAmt > 0.5;
            float sc  = 1.0 + 0.18 * stareAmt;
            float pup = 1.0 + 0.22 * stareAmt;
            float openBase = 1.0 + 0.20 * stareAmt;

            // Предрасчитанные непересекающиеся позиции для 13 глаз
            vec2 posArr[13];
            posArr[0]  = vec2(   0.0,   -10.0); posArr[1]  = vec2(-270.0, -165.0);
            posArr[2]  = vec2( 265.0,  -150.0); posArr[3]  = vec2(-260.0,  165.0);
            posArr[4]  = vec2( 250.0,   160.0); posArr[5]  = vec2(  15.0, -245.0);
            posArr[6]  = vec2( -20.0,   240.0); posArr[7]  = vec2(-355.0,   -5.0);
            posArr[8]  = vec2( 350.0,    10.0); posArr[9]  = vec2(-145.0, -260.0);
            posArr[10] = vec2( 165.0,  -255.0); posArr[11] = vec2(-140.0,  260.0);
            posArr[12] = vec2( 155.0,   255.0);

            float sizeArr[13];
            sizeArr[0] = 165.0; sizeArr[1] = 132.0; sizeArr[2] = 118.0; sizeArr[3] = 104.0;
            sizeArr[4] =  94.0; sizeArr[5] =  82.0; sizeArr[6] =  74.0; sizeArr[7] =  66.0;
            sizeArr[8] =  60.0; sizeArr[9] =  54.0; sizeArr[10]=  50.0; sizeArr[11]=  46.0;
            sizeArr[12]=  42.0;

            float revArr[13];
            revArr[0] = 0.00; revArr[1] = 0.40; revArr[2] = 0.70; revArr[3] = 0.95;
            revArr[4] = 1.20; revArr[5] = 1.40; revArr[6] = 1.60; revArr[7] = 1.75;
            revArr[8] = 1.90; revArr[9] = 2.05; revArr[10]= 2.20; revArr[11]= 2.35;
            revArr[12]= 2.50;

            for (int i = 0; i < 13; i++) {
                float showT = 12.4 + revArr[i];
                if (t < showT) continue;

                float fi = float(i);
                float a = sizeArr[i];
                float ratio = 0.46 + 0.34 * hash11(fi * 5.7 + 1.0);
                float tilt = (hash11(fi * 9.3 + 2.0) - 0.5) * 0.45;
                float o = openBase;
                if (!stare) {
                    o = applyBlink(o, t, showT + 0.6 + hash11(fi * 3.1) * 1.2);
                }
                vec2 g = stare ? vec2(0.0) : dartGaze(20.0 + fi * 3.7, t);

                paintEye(posArr[i], vec2(a, a * ratio), i, tilt, 1.6, o, g, pup, sc, t, XY, rnd1, rnd2, outChar, outLum, outCol);
            }
        }
    }

    // Финальный рендер символа + лёгкое свечение
    float mask = glyphPixel(outChar, px);
    vec3 color = outCol * outLum * mask;
    color += outCol * outLum * 0.14; // мягкий glow вокруг активных ячеек

    fragColor = vec4(color, 1.0);
}
