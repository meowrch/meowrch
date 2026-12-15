// NIGHT TIDE · GLSL port for neowall (Shadertoy format)
// Original Python script by JIN2 (@jin_22ee)

const float PI      = 3.14159265;
const float TAU     = 6.28318530;
// Wave frequencies are quantised to a whole number of cycles per LOOP, so the
// swell repeats exactly and never drifts out of phase with itself.
const float LOOP    = 20.0;

// One ASCII cell is a few texels of the quarter-size Buffer A; the count is
// derived from the buffer so the grid keeps the original ~100 rows.
const float CELL_ROWS = 100.0;

vec2 cellTexels(vec2 bufRes) {
    float h = max(1.0, floor(bufRes.y / CELL_ROWS));
    float w = max(1.0, floor(h * 0.66 + 0.5));
    return vec2(w, h);
}

const float HORIZON = -0.28;
const float EYE     = 0.30;
const float SHORE   = 0.470222;
const float Z_FAR   = 2.400222;
const float Z_BREAK = 0.78;
const float T_SWELL = 4.000222;
const float T_BORE  = 2.0;
const float T_SWASH = 3.0;
const float PERIOD  = 2.5;
const float RISE    = 0.09;

// Палитра тегов (0..5 вода, 6 серебро, 7 блик, 8 пена, 9 песок, 10 звёзды)
vec3 tagColorImpl(int t) {
    if (t == 0)  return vec3(20.0,  34.0,  64.0) / 255.0;
    if (t == 1)  return vec3(28.0,  50.0,  92.0) / 255.0;
    if (t == 2)  return vec3(40.0,  72.0, 122.0) / 255.0;
    if (t == 3)  return vec3(62.0, 100.0, 152.0) / 255.0;
    if (t == 4)  return vec3(98.0, 136.0, 182.0) / 255.0;
    if (t == 5)  return vec3(146.0,176.0, 210.0) / 255.0;
    if (t == 6)  return vec3(196.0,206.0, 218.0) / 255.0; // SILVER
    if (t == 7)  return vec3(236.0,238.0, 240.0) / 255.0; // GLINT
    if (t == 8)  return vec3(222.0,230.0, 240.0) / 255.0; // FOAM
    if (t == 9)  return vec3(86.0,  84.0,  98.0) / 255.0; // SAND
    return vec3(170.0, 180.0, 205.0) / 255.0;             // STAR
}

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
    else if (id == 5)  { if (y == 2) row = 10; else if (y == 3) row = 21; }                     // '~'
    else if (id == 6)  { if (y == 1) row = 4; else if (y == 2) row = 10; }                      // '^'
    else if (id == 7)  { if (y == 3) row = 14; else if (y == 2 || y == 4) row = 4; }            // '+'
    else if (id == 8)  { if (y == 2 || y == 4) row = 10; else if (y == 3) row = 14; else if (y == 1 || y == 5) row = 4; } // '*'
    else if (id == 9)  { if (y == 1 || (y >= 3 && y <= 5)) row = 4; }                           // 'i'
    else if (id == 10) { if (y == 2 || y == 5) row = 10; else if (y == 3 || y == 4) row = 4; }  // 'x'
    else if (id == 11) { if (y == 2 || y == 5) row = 14; else if (y == 3 || y == 4) row = 17; } // 'o'
    else if (id == 12) { if (y == 2 || y == 4) row = 31; else if (y >= 1 && y <= 5) row = 10; } // '#'
    else if (id == 13) { if (y == 1 || y == 3 || y == 5) row = 14; else if (y == 2 || y == 4) row = 17; } // '8'
    else if (id == 14) { if (y == 1 || y == 3 || y == 5) row = 30; else if (y == 2 || y == 4) row = 17; } // 'B'
    else if (id == 15) { if (y == 1) row = 25; else if (y == 2) row = 26; else if (y == 3) row = 4; else if (y == 4) row = 11; else if (y == 5) row = 19; } // '%'

    return float((row >> (4 - p.x)) & 1);
}

int pickFill(int level, int idx) {
    int k = idx % 3;
    if (k < 0) k += 3;
    if (level == 0) return (k == 0) ? 9 : (k == 1) ? 3 : 1;    // i, :, .
    if (level == 1) return (k == 0) ? 10 : (k == 1) ? 7 : 4;   // x, +, -
    if (level == 2) return (k == 0) ? 11 : (k == 1) ? 12 : 10; // o, #, x
    return (k == 0) ? 13 : (k == 1) ? 14 : 15;                 // 8, B, %
}

float snoise(float x, float y, float s) {
    return (sin(7.1 * x + 3.3 * sin(5.3 * y + s) + s)
          + sin(11.3 * y - 4.7 * x + 2.0 * s)
          + 0.6 * sin(17.0 * x + 13.0 * y - s)) / 2.6;
}

float lace(float xw, float z, float seed, float age) {
    float warp = snoise(4.0 * xw, 15.0 * z, seed + 7.0);
    float n = snoise(9.0 * xw + 1.5 * warp, 60.0 * z + 3.0 * warp, seed)
            + 0.5 * snoise(23.0 * xw, 140.0 * z + warp, seed + 1.0);
    return smooth01((n / 1.5 + 0.55 - 0.7 * age) / 0.3);
}

void frontOf(float a, float xw, float seed, float zb, float ts, float tb, out float front, out float reach) {
    float b = clamp(a - ts, 0.0, tb);
    float u = clamp((a - ts - tb) / T_SWASH, 0.0, 1.0);
    reach = 0.09 + 0.025 * sin(2.3 * xw + seed);
    float swell = Z_FAR - (Z_FAR - zb) * max(a, 0.0) / ts;
    float bore  = zb - (zb - SHORE) * (1.0 - pow(1.0 - b / tb, 2.0));
    float swash = SHORE - reach * 4.0 * u * (1.0 - u);
    front = (a < ts) ? swell : (a < ts + tb) ? bore : swash;
}


vec3 tagColor(int t) { return tagColorImpl(t); }

// Everything below runs once per ASCII cell and packs
// (char, luminance, colour tag, glow) for the Image pass.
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

    float rnd = hash21(cellIdx + 9.17);
    int hsh   = int(floor(hash21(cellIdx * 1.3 + 4.7) * 12.0));

    float cw  = cellSize.x / iResolution.y;
    float row = cellSize.y / iResolution.y;

    // Y вниз, как в оригинале (-0.5 сверху .. +0.5 снизу)
    float X = (cellUV.x - 0.5) * aspect;
    float Y = 0.5 - cellUV.y;

    bool below = Y > HORIZON + 0.5 * row;
    float z = EYE / max(Y - HORIZON, 1e-3);
    float xw = X * z;
    bool water = below && (z >= SHORE);
    bool beach = below && (z < SHORE);

    // 1. 10 волн Герстнера (SWELLS)
    float sAmp[10]; float sLam[10]; float sAng[10];
    sAmp[0]=0.045;  sLam[0]=1.70;  sAng[0]=-0.05;
    sAmp[1]=0.032;  sLam[1]=1.10;  sAng[1]= 0.30;
    sAmp[2]=0.030;  sLam[2]=0.65;  sAng[2]= 0.10;
    sAmp[3]=0.020;  sLam[3]=0.43;  sAng[3]=-0.45;
    sAmp[4]=0.014;  sLam[4]=0.28;  sAng[4]= 0.60;
    sAmp[5]=0.009;  sLam[5]=0.18;  sAng[5]=-0.20;
    sAmp[6]=0.007;  sLam[6]=0.115; sAng[6]= 1.00;
    sAmp[7]=0.005;  sLam[7]=0.075; sAng[7]=-0.85;
    sAmp[8]=0.0028; sLam[8]=0.048; sAng[8]= 0.45;
    sAmp[9]=0.0018; sLam[9]=0.032; sAng[9]=-0.70;

    float sx = 0.0, sz = 0.0, hgt = 0.0;
    if (below) {
        for (int i = 0; i < 10; i++) {
            float k = TAU / sLam[i];
            float w = TAU * max(1.0, floor(LOOP * sqrt(9.8 * k) / 8.0 / TAU + 0.5)) / LOOP;
            float dx = sin(sAng[i]), dz = -cos(sAng[i]);
            float foot = k * length(vec2(dx * cw * z, dz * row * z * z / EYE));
            float keep = exp(-pow(foot / 1.4, 2.0));
            float ph = k * (dx * xw + dz * z) - w * t + 3.7 * sLam[i];
            float steep = sAmp[i] * k * keep;
            float sharp = 1.0 / (1.0 - 0.5 * steep * sin(ph));
            sx  += steep * dx * cos(ph) * sharp;
            sz  += steep * dz * cos(ph) * sharp;
            hgt += sAmp[i] * sin(ph) * keep;
        }
    }

    // 2. Прибой и накат волн (breakers)
    float foam = 0.0, face = 0.0, lip = 0.0, film = 0.0, wet = 0.0;
    bool spray = false;

    int nStart = int(floor((t - 12.0) / PERIOD));
    int nEnd   = int(floor(t / PERIOD));

    if (below) {
        for (int idx = 0; idx < 7; idx++) {
            int n = nStart + idx;
            if (n > nEnd) break;
            float nm = mod(float(n), 8.0);
            if (nm < 0.0) nm += 8.0;

            float size  = 0.5  + 0.65 * hash11(nm * 13.7 + 1.1);
            float angle = -0.9 + 1.80 * hash11(nm * 29.3 + 2.3);
            float bend  = -1.2 + 2.40 * hash11(nm * 41.1 + 3.7);
            float late  = -0.5 + 1.00 * hash11(nm * 53.9 + 4.9);
            float zb    = Z_BREAK + (1.15 - Z_BREAK) * (1.15 - size) / 0.65 + (hash11(nm * 71.3 + 5.5) - 0.5) * 0.1;
            float rise  = RISE * size;
            float ts    = T_SWELL * (Z_FAR - zb) / (Z_FAR - Z_BREAK);
            float tb    = T_BORE * (zb - SHORE) / pow(Z_BREAK - SHORE, 0.6);
            float seed  = nm * 2.39;

            float brk = (0.35 + 0.65 * size) * smooth01((snoise(1.7 * X + seed, seed, nm) + 0.45 * size + 0.2) / 0.9);
            brk = max(brk, 0.35);
            float peel = angle * X + bend * X * X + 0.15 * sin(2.0 * X + seed) + 0.06 * sin(5.3 * X - seed);
            float a = t - float(n) * PERIOD - late + peel;
            if (a < 0.0) continue;

            float front, reach;
            frontOf(a, xw, seed, zb, ts, tb, front, reach);
            float yf = HORIZON + EYE / max(front, 0.05);
            float since = a - ts;
            float g = pow(clamp(a / ts, 0.0, 1.0), 2.0);
            float wf = 0.0;

            // Горб волны
            float tall = rise * g * (1.0 - smooth01(since / 0.5));
            float d = z - front;
            float wd = (d < 0.0) ? 0.05 : 0.16;
            float bump = tall * exp(-pow(d / wd, 2.0));
            if (water) {
                sz  += bump * (-2.0 * d / (wd * wd));
                hgt += bump;
            }

            // Лицо и гребень волны
            float hs = tall / max(front, 0.05);
            if (Y < yf && Y > yf - hs && since < 0.5) {
                face = max(face, 0.25 + 0.5 * (yf - Y) / max(hs, 1e-4));
            }
            if (since < 0.5) {
                lip = max(lip, exp(-pow((Y - (yf - hs)) / (0.8 * row), 2.0)) * g);
            }

            // Обрушение (break)
            float peak = rise / zb;
            float burst = sin(PI * clamp(since / 1.3, 0.0, 1.0));
            float boil = snoise(19.0 * X + 0.4 * t, 23.0 * Y - 1.2 * t, float(n))
                       + 0.5 * snoise(41.0 * X, 47.0 * Y + 2.0 * t, float(n) + 2.0);
            float lumps = 0.55 + 0.45 * abs(sin(31.0 * X + 2.1 * snoise(5.0 * X, 0.4 * t, float(n)) + 1.5 * t));
            float hc = peak * (0.2 + 0.4 * burst) * lumps * zb / max(front, 0.05);

            if (Y < yf && Y > yf - hc && since > 0.0 && since < 1.4) {
                float depth = clamp((Y - (yf - hc)) / max(hc, 1e-4), 0.0, 1.0);
                wf = max(wf, (1.0 - 0.35 * depth) * smooth01((boil + 1.2 - 0.5 * depth) / 0.4));
            }
            if (Y < yf - hc && Y > yf - peak * 1.8 * burst * zb / max(front, 0.05) && brk > 0.5 && since > 0.1 && since < 1.3) {
                if (rnd > 0.75 + 0.25 * (yf - Y) / (peak * 1.8 * zb / max(front, 0.05) + 1e-3)) spray = true;
            }

            // Бурлящий вал и шлейф пены
            float roll = max(since, 0.0);
            float hr = 0.5 * peak * (1.0 - 0.75 * smooth01(roll / tb)) * lumps * zb / max(front, 0.05);
            if (Y < yf && Y > yf - hr && since > 0.8 && since < tb) {
                float rd = clamp((Y - (yf - hr)) / max(hr, 1e-4), 0.0, 1.0);
                wf = max(wf, (0.95 - 0.4 * rd) * smooth01((boil + 0.8 - 0.5 * rd) / 0.4));
            }
            float behind = z - front;
            float band = 0.04 + 0.15 * smooth01(roll / 1.5);
            if (water && behind > -0.005 && behind < band && since > 0.3 && since < tb + 0.3) {
                float fade = pow(1.0 - clamp(behind / band, 0.0, 1.0), 1.6);
                float edge = exp(-pow(behind / 0.012, 2.0));
                wf = max(wf, (0.35 + 0.65 * fade) * lace(xw, z, seed, roll / 3.5) + 0.9 * edge);
            }
            if (water && behind > band && z < zb + 0.3 && since > 0.5) {
                float clump = smooth01((snoise(3.0 * xw + seed, 12.0 * z, seed + 5.0) - 0.1) / 0.3);
                wf = max(wf, 0.6 * exp(-roll / 2.2) * clump * lace(xw, z, seed + 3.0, 0.1));
            }

            float join = smooth01((max(since, 0.0) - 0.1) / (0.35 * tb));
            foam = max(foam, wf * max(brk, join * (0.85 + 0.15 * size)));

            // Накат на песок (swash)
            float u = clamp((since - tb) / T_SWASH, 0.0, 1.0);
            bool sw = (since > tb) && (u < 1.0);
            if (beach) {
                float scallop = 0.008 * sin(31.0 * xw + seed) + 0.004 * sin(73.0 * xw - 2.0 * seed);
                float rim = sw ? exp(-pow((z - front - scallop) / 0.008, 2.0)) : 0.0;
                float left = (u > 0.5) ? exp(-pow((z - SHORE + reach - scallop) / 0.007, 2.0)) * exp(-max(since - tb - 0.5 * T_SWASH, 0.0) / 1.6) : 0.0;
                foam = max(foam, (rim * (1.0 - 0.4 * u) + 0.6 * left) * lace(xw, z * 2.0, seed + 1.0, 0.5 * u + 0.15));
                if (sw && z > front) film = 1.0;
                if (z > SHORE - reach && since > tb) wet = max(wet, exp(-max(since - tb - T_SWASH, 0.0) / 2.5));
            }
        }
    }

    // 3. Освещение (Френель + отражение ночного неба)
    int outChar = 0;
    float outLum = 0.0;
    int outTag = 0;

    if (below) {
        vec3 nrm = normalize(vec3(-sx, 1.0, -sz));
        vec3 v   = normalize(vec3(xw, -EYE, z));
        vec3 r   = reflect(v, nrm);
        float facing = clamp(-dot(v, nrm), 0.0, 1.0);
        float fresnel = 0.03 + 0.97 * pow(1.0 - facing, 5.0);
        float sky = 0.35 + 0.65 * pow(1.0 - clamp(r.y, 0.0, 1.0), 2.0);
        float dim = 0.45 + 0.55 * smooth01((Y - HORIZON) / 0.2);
        float glow = 0.06 + fresnel * sky * 0.75 * dim + 0.08 * smooth01(hgt / 0.06 + 0.5);
        float farF = 1.0 - smooth01((Y - HORIZON) / 0.25);
        glow = glow * (1.0 - 0.55 * farF) + farF * 0.42 * smooth01((-sz + 0.01) / 0.05);
        float shimmer = 0.07 * sin(rnd * 977.0 + t * (2.5 + 4.0 * rnd));
        float lum = clamp(glow * 1.2 + shimmer, 0.0, 1.0);
        if (face > 0.0) lum = 0.12 + 0.3 * face;
        lum *= 1.0 - 0.75 * smooth01(foam / 0.35);

        float hn = hgt / 0.05;
        float churn = snoise(2.2 * xw + 0.35 * t, 7.0 * z - 0.9 * t, 4.0)
                    + 0.5 * sin(1.7 * t + 9.0 * snoise(xw, 3.0 * z, 8.0));
        bool cap = water && (z > Z_BREAK + 0.3) && (foam < 0.1) && (rnd < 0.8)
                && (smooth01((hn - 0.5) / 0.3) * smooth01((churn - 0.35) / 0.3) > 0.4);

        lum *= smooth01((lum - 0.06) / 0.22);
        bool show = (water || face > 0.0) && (lum > 0.03);
        if (show) {
            int level = clamp(int(lum * 3.6), 0, 3);
            outChar = pickFill(level, hsh + int(floor(0.6 * t + 3.0 * hgt / 0.05)));
            if (lum > 0.8 && rnd < 0.4) outChar = 5; // '~'
            outTag = clamp(int(lum * 6.0), 0, 5);
            outLum = lum;
        }

        // Искры лунного света на гребнях
        float twinkle = sin(rnd * 431.0 + t * (3.0 + 7.0 * rnd) + 40.0 * hgt);
        float spec = smooth01((outLum - 0.2) / 0.25) * smooth01((twinkle - 0.68) / 0.15);
        if (water && spec > 0.2 && foam < 0.3) {
            outChar = (spec > 0.7) ? ((rnd < 0.5) ? 8 : 7) : ((rnd < 0.5) ? 6 : 1);
            outLum  = clamp(0.5 + 0.7 * spec, 0.0, 1.15);
            outTag  = (spec > 0.55) ? 7 : 6;
        }

        if (cap) {
            outChar = pickFill(1 + int(rnd * 2.0), hsh + int(3.0 * t));
            outLum  = 0.45 + 0.4 * dim;
            outTag  = 8;
        }

        if (lip > 0.4 && foam < 0.3) {
            outChar = 5; // '~'
            outLum  = 0.4 + 0.45 * lip;
            outTag  = 4;
        }

        bool fo = foam > 0.4 + 0.2 * rnd;
        if (fo) {
            int fl = clamp(int(3.2 * foam - 0.2), 1, 3);
            outChar = pickFill(fl, hsh + int(2.0 * t));
            outLum  = clamp(0.6 + 0.55 * foam, 0.0, 1.15);
            outTag  = 8;
        } else if (spray) {
            outChar = (rnd > 0.8) ? 8 : 1; // '*', '.'
            outLum  = 0.8;
            outTag  = 8;
        }

        // Песок
        if (beach && !fo) {
            if (film > 0.5 && rnd < 0.4) {
                outChar = 4; // '-'
                outLum  = 0.32;
                outTag  = 2;
            } else if (rnd < 0.08 + 0.15 * wet) {
                outChar = (rnd < 0.03) ? 3 : 2; // ':', ','
                outLum  = 0.2 + 0.2 * wet;
                outTag  = 9;
            }
        }
    } else {
        // Звёзды в небе
        if (rnd < 0.003 && Y < HORIZON - 0.04) {
            outChar = (rnd < 0.0008) ? 7 : 1; // '+', '.'
            outLum  = 0.4 + 0.3 * sin(0.9 * t + rnd * 7000.0);
            outTag  = 10;
        }
    }

    return vec4(float(outChar), outLum, float(outTag), 0.0);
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
    vec3 col = tagColor(int(floor(cell.b + 0.5)));

    float mask = glyphPixel(ch, px);
    vec3 color = col * lum * mask;
    color += col * lum * 0.18;

    fragColor = vec4(color, 1.0);
}
