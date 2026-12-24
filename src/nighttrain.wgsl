struct Uniforms {
    res: vec2f,
    time: f32,
    fade: f32,
    seed: f32,
    // 1 on the main monitor (and in the preview), 0 on the others.
    main_screen: f32,
    // Where this screen's centre sits from the main one's, in main screen heights (y up), its
    // height relative to it, and a seed that all screens share.
    offset: vec2f,
    scale: f32,
    world: f32,
    // How fast things move; 1 is as designed.
    pace: f32,
    rain: f32,
    villages: f32,
}

@group(0) @binding(0) var<uniform> u: Uniforms;
@group(0) @binding(1) var<storage, read> data: array<f32>;

@vertex
fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
    return vec4f(uv * 2.0 - 1.0, 0.0, 1.0);
}

fn hash(n: f32) -> f32 {
    var x = bitcast<u32>(n + 1.5);
    x = (x ^ (x >> 16u)) * 0x45d9f3bu;
    x = (x ^ (x >> 16u)) * 0x45d9f3bu;
    x = x ^ (x >> 16u);
    return f32(x >> 8u) / 16777216.0;
}

fn hash2(a: f32, b: f32) -> f32 {
    return hash(a + hash(b) * 4099.0);
}

// Smooth 1D value noise.
fn noise(x: f32) -> f32 {
    let i = floor(x);
    let f = x - i;
    return mix(hash(i), hash(i + 1.0), f * f * (3.0 - 2.0 * f));
}

const WARM = vec3f(1.0, 0.72, 0.36);

fn ridge(x: f32, k: f32) -> f32 {
    return noise(x + k) * 0.65 + noise(x * 2.7 + k) * 0.25 + noise(x * 7.1 + k) * 0.1;
}

fn sky(p: vec2f) -> vec3f {
    var col = mix(vec3f(0.13, 0.17, 0.27), vec3f(0.008, 0.012, 0.035), smoothstep(0.35, 1.0, p.y));
    let cell = floor(p * 90.0);
    let h = hash2(cell.x, cell.y);
    if (h > 0.985) {
        let d = length(fract(p * 90.0) - 0.5);
        let twinkle = 0.7 + 0.3 * sin(u.time * (1.0 + h * 3.0) + h * 900.0);
        col += vec3f(0.6, 0.65, 0.75) * smoothstep(0.18, 0.02, d) * twinkle * smoothstep(0.4, 0.7, p.y);
    }
    let path = fract(u.time / 1500.0 + 0.7);
    let moon = vec2f((path * 1.2 - 0.1) * u.res.x / u.res.y, 0.7 + 0.14 * sin(path * 3.14159));
    let d = length(p - moon);
    let m = (p - moon) * 55.0;
    let face = 0.8 + 0.2 * mix(mix(hash2(floor(m.x), floor(m.y)), hash2(floor(m.x) + 1.0, floor(m.y)), smoothstep(0.0, 1.0, fract(m.x))),
        mix(hash2(floor(m.x), floor(m.y) + 1.0), hash2(floor(m.x) + 1.0, floor(m.y) + 1.0), smoothstep(0.0, 1.0, fract(m.x))), smoothstep(0.0, 1.0, fract(m.y)));
    col += vec3f(0.12, 0.14, 0.19) * exp(-d * 9.0);
    col = mix(col, vec3f(0.82, 0.83, 0.76) * face, smoothstep(0.047, 0.044, d));
    return col;
}

// One row of houses; some windows are lit.
fn village(p: vec2f, x: f32, ground: f32, size: f32, base: vec3f) -> vec4f {
    let i = floor(x / size);
    let f = fract(x / size);
    // Houses cluster into villages with open country between.
    if (noise(i * 0.13 + 40.0) < u.villages || hash(i + 7.0) < 0.3) {
        return vec4f(0.0);
    }
    let h = size * (0.35 + 0.4 * hash(i));
    let roof = h + size * 0.28 * max(0.0, 1.0 - abs(f - 0.5) / 0.42);
    let y = p.y - ground;
    if (f < 0.1 || f > 0.9 || y > roof || y < -0.02) {
        return vec4f(0.0);
    }
    var col = base;
    let w = vec2f((f - 0.18) / 0.22, y / (size * 0.26));
    let id = floor(w);
    let in_w = fract(w);
    if (id.x >= 0.0 && id.x < 3.0 && id.y >= 0.0 && y < h - size * 0.08
        && in_w.x > 0.25 && in_w.x < 0.75 && in_w.y > 0.3 && in_w.y < 0.8
        && hash2(i * 3.0 + id.x, id.y) > 0.66) {
        col = WARM * (0.65 + 0.35 * hash2(i, id.x));
    }
    return vec4f(col, 1.0);
}

fn pines(x: f32, size: f32) -> f32 {
    let i = floor(x / size);
    let f = fract(x / size) - 0.5;
    if (noise(i * 0.09 + 3.0) < 0.42) {
        return 0.0;
    }
    let h = size * (1.0 + 1.8 * hash(i));
    let taper = 1.0 - abs(f) * 2.4;
    return max(0.0, h * taper - fract(taper * 4.0) * size * 0.18);
}

fn outside(at: vec2f) -> vec3f {
    let t = u.time * u.pace + u.seed;
    var col = sky(at);
    let p = at - vec2f(0.0, 0.09);

    // Far mountains, then nearer and faster layers.
    var h = 0.34 + 0.2 * ridge(p.x * 1.3 + t * 0.012, 11.0);
    if (p.y < h) { col = mix(vec3f(0.085, 0.115, 0.19), vec3f(0.06, 0.085, 0.14), (h - p.y) * 5.0); }
    h = 0.27 + 0.13 * ridge(p.x * 1.8 + t * 0.045, 27.0);
    if (p.y < h) { col = mix(vec3f(0.05, 0.072, 0.115), vec3f(0.085, 0.105, 0.15), smoothstep(h - 0.02, 0.18, p.y)); }

    let mid = p.x + t * 0.07;
    h = 0.23 + 0.07 * ridge(mid * 2.0, 5.0);
    if (p.y < h + pines(mid, 0.021)) { col = vec3f(0.028, 0.047, 0.07); }
    let far_house = village(p, mid, 0.235, 0.055, vec3f(0.06, 0.065, 0.09));
    col = mix(col, far_house.rgb, far_house.a);

    let near = p.x + t * 0.19;
    h = 0.13 + 0.07 * ridge(near * 1.6, 61.0);
    if (p.y < h + pines(near + 17.0, 0.05)) { col = vec3f(0.012, 0.022, 0.033); }
    let house = village(p, near + 9.0, h - 0.015, 0.12, vec3f(0.035, 0.034, 0.047));
    col = mix(col, house.rgb, house.a);
    if (p.y < 0.09 + 0.02 * noise(near * 9.0)) { col = vec3f(0.005, 0.008, 0.012); }

    // Telegraph poles and sagging wires rush past.
    let line = p.x + t * 0.62;
    let span = 0.95;
    let f = fract(line / span);
    let sag = 0.09 * f * (1.0 - f);
    for (var k = 0; k < 3; k++) {
        let y = 0.56 - f32(k) * 0.035 - sag;
        col = mix(col, vec3f(0.004), smoothstep(0.0022, 0.0006, abs(p.y - y)) * 0.85);
    }
    let dx = min(f, 1.0 - f) * span;
    if ((dx < 0.006 && p.y < 0.59) || (dx < 0.03 && abs(p.y - 0.565) < 0.005)) {
        col = vec3f(0.004, 0.005, 0.008);
    }

    // Now and then a lone station lamp sweeps by.
    let lamp_span = 9.0;
    let l = p.x + t * 0.62;
    let i = floor(l / lamp_span);
    if (hash(i + 90.0) > 0.45) {
        let q = vec2f(l - (i + 0.5) * lamp_span, p.y - 0.42);
        col += WARM * (0.3 * exp(-length(q) * 11.0) + smoothstep(0.014, 0.008, length(q)));
        if (abs(q.x) < 0.005 && q.y < -0.012) { col = vec3f(0.012, 0.01, 0.01); }
    }
    return col;
}

// Raindrops on the glass bend the view behind them. Showers come and go.
fn rain(p: vec2f) -> vec3f {
    // 0 is dry, 1 comes and goes, 2 never stops.
    let showers = smoothstep(0.45, 0.7, noise(u.time / 45.0 + u.seed + 1.0)) * min(u.rain, 1.0);
    let wet = max(showers, u.rain - 1.0);
    var offset = vec2f(0.0);
    var glint = 0.0;
    for (var layer = 0; layer < 2; layer++) {
        let n = 16.0 + f32(layer) * 13.0;
        // Drops creep backwards and down in the slipstream.
        var q = p * n;
        q += vec2f(u.time * 0.25, u.time * (0.35 + 0.2 * f32(layer)));
        let cell = floor(q);
        let h = hash2(cell.x + f32(layer) * 57.0, cell.y);
        if (h < 0.3 * wet) {
            let c = 0.3 + 0.4 * vec2f(hash(h * 91.0), hash(h * 57.0));
            let d = (fract(q) - c) * vec2f(1.0, 0.8);
            let r = 0.09 + 0.2 * hash(h * 33.0);
            let m = smoothstep(r, r * 0.7, length(d));
            offset -= d / n * 2.2 * m;
            glint += m * smoothstep(0.3, 0.9, dot(d / r, vec2f(-0.5, 0.8))) * 0.16;
        }
    }
    return outside(p + offset) + glint;
}

fn scene(p: vec2f) -> vec3f {
    let aspect = u.res.x / u.res.y;
    // The carriage sways a little.
    let sway = vec2f(0.0, 0.0016 * sin(u.time * 7.0) * noise(u.time * 0.7));
    // The whole carriage creeps about so the frame never rests on the same pixels.
    let creep = vec2f(0.025 * sin(u.time / 47.0), 0.018 * sin(u.time / 31.0));
    let q = p - vec2f(aspect * 0.5, 0.53) - creep - sway;

    // Rounded window opening.
    let half = vec2f(aspect * 0.5 - 0.09, 0.39);
    let r = 0.09;
    let e = abs(q) - half + r;
    let d = length(max(e, vec2f(0.0))) + min(max(e.x, e.y), 0.0) - r;

    if (d < 0.0) {
        var col = rain(p);
        // Faint reflection of the compartment lamp.
        col += WARM * 0.035 * exp(-length((p - vec2f(aspect * 0.2, 0.72)) * vec2f(1.0, 2.2)) * 6.0);
        return col * smoothstep(0.0, -0.035, d) * 0.3 + col * 0.7;
    }

    // Wooden wall, brass trim and sill.
    let grain = noise(p.x * 60.0 + noise(p.y * 3.0) * 8.0) * 0.5 + noise(p.x * 220.0) * 0.5;
    var col = vec3f(0.055, 0.028, 0.017) * (0.75 + 0.45 * grain);
    col *= 0.55 + 0.6 * exp(-length(p - vec2f(aspect * 0.2, 1.0)) * 1.4);
    let trim = smoothstep(0.016, 0.012, d);
    col = mix(col, vec3f(0.15, 0.105, 0.045) * (0.6 + 0.6 * smoothstep(-0.2, 0.5, q.y)), trim);
    let ledge = p.y - creep.y;
    if (ledge < 0.135 && ledge > 0.095 && abs(q.x) < half.x + 0.03) {
        col = vec3f(0.11, 0.063, 0.034) * (0.8 + 0.3 * grain) * smoothstep(0.09, 0.135, ledge);
    }
    return col;
}

// p: y runs 0 (bottom) to 1 (top), x runs 0 to the aspect ratio.
@fragment
fn fs(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let p = vec2f(pos.x, u.res.y - pos.y) / u.res.y;
    var col = scene(p);
    col += (fract(52.9829189 * fract(dot(pos.xy, vec2f(0.06711056, 0.00583715)))) - 0.5) / 255.0;
    return vec4f(col * u.fade, 1.0);
}
