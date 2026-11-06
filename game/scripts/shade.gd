class_name Shade
extends Node2D
## v2: the scenery's shading blended. The C64 shades with patterns of two colours (lines
## that thicken towards the dark, checkers); with more colours (Shade.shades 32 or 64,
## the O key) those patterns become the colours in between: each pixel takes the mix of
## the two colours around it, weighted towards the nearest, so a run of thickening lines
## turns into a gradient. Only patterns are blended (two colours alternating at least
## three times within 7 pixels up and down: lines, or checkers when across too); edges,
## lone lines and patterns only across (a railing's posts) stay as they are.
## At 32 colours the mix is in quarters, at 64 in eighths, at 128 and 256 in sixteenths;
## from 64 up, walls also step down into deep black beside them (2, 3, 4 steps). Plain walls (one colour all
## round) and the blended shading get a little texture: soft, smooth patches. On screens
## in screens.json "plain_patterns", the walls' spots (dots, rivets, short dashes) are
## taken out first (DESPOT, into a picture of its own), then all is blended as anywhere.

## How many colours the scenery's shading is blended in: 6 (the C64's patterns), 32, 64,
## 128, 256.
static var shades := 32
## By colours: the patterns' mix in quarters, eighths, sixteenths (the 7-pixel pattern
## window tells no finer), and the steps of shadow where walls meet deep black.
const STEPS := {32: 4.0, 64: 8.0, 128: 16.0, 256: 16.0}
const RAMP := {64: 2, 128: 3, 256: 4}

const TILE := 32
const SIZE := Vector2i(320, 160)
const CELLS := Vector2i(10, 5)

var _cur := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
var _tex := ImageTexture.new()
var _shown := []
var _atlas: Image
var _atlas_of: TileSet

const SHADER := """
shader_type canvas_item;
uniform float steps = 4.0;
// steps of shadow where walls meet deep black (0: none, straight from colour to black)
uniform int ramp = 0;
uniform vec4 dark_wall;     // level 2's dark wall (plain_walls dark): its pillars' shadows soft
uniform bool blend = true;  // false: patterns are kept (screens.json "keep_patterns")
uniform bool fine = true;   // the scenery split into the game's own pixels (Smooth.fine)
// up to 4 boxes (x, y, w, h, map pixels) smoothed finer still, at the window's own pixels
// (screens.json "finest": the capsule tops)
uniform vec4 finest[4];
// up to 4 boxes whose bands of colour are blended into smooth gradients (rounded metal:
// screens.json "soften", level 4's big gun); their outline against black stays sharp
uniform vec4 soften[4];

vec4 at(sampler2D t, ivec2 p) {
	return texelFetch(t, clamp(p, ivec2(0), ivec2(319, 159)), 0);
}

bool same(vec4 a, vec4 b) { return distance(a.rgb, b.rgb) < 0.01; }

float bayer(vec2 p) {
	int x = int(mod(p.x, 4.0)), y = int(mod(p.y, 4.0));
	int m[16] = int[](0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
	return (float(m[y * 4 + x]) + 0.5) / 16.0;
}
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { return 0.5 * noise(p) + 0.3 * noise(p * 2.1) + 0.2 * noise(p * 4.3); }

bool dark(vec4 c) { return c.a < 0.5 || dot(c.rgb, vec3(1.0)) < 0.05; }

// how near deep black is (black at least 3 deep: a shadow or a gap, not an outline),
// up and down a pixel at a time, across a fat pixel at a time: 1 = next to it,
// ramp + 1 = not within reach. Only for a broad surface: the pixel's colour `e` runs on
// at least 2 more the other way, and all the way to the black (no detail in between).
int to_black(sampler2D t, ivec2 p, vec4 e) {
	int best = ramp + 1;
	ivec2 dirs[4] = ivec2[](ivec2(0, -1), ivec2(0, 1), ivec2(-2, 0), ivec2(2, 0));
	for (int k = 0; k < 4; k++) {
		ivec2 d = dirs[k];
		if (!same(at(t, p - d), e) || !same(at(t, p - d * 2), e))
			continue;
		for (int i = 1; i <= ramp && i < best; i++) {
			vec4 q = at(t, p + d * i);
			if (dark(q)) {
				if (dark(at(t, p + d * (i + 1))) && dark(at(t, p + d * (i + 2))))
					best = i;
				break;
			}
			if (!same(q, e))
				break;
		}
	}
	return best;
}

// the texture of the rocks and the monsters, in the wall's own colour: grain, soft
// patches, the odd crack with a lit lip, in eighths either side, dithered
float wall_texture(vec2 q) {
	float v = (fbm(q * vec2(0.14, 0.2)) - 0.5) * 0.3 + (fbm(q * vec2(0.04, 0.06)) - 0.5) * 0.25;
	float crack = 1.0 - abs(noise(q * vec2(0.07, 0.16) + vec2(5.0, 1.0)) * 2.0 - 1.0);
	if (crack > 0.95) v -= 0.18;
	else if (crack > 0.92) v += 0.05;
	if (hash(q) > 0.95) v += 0.06;
	return floor(v * 8.0 + bayer(q)) / 8.0;
}

// a line of a striped shadow: black, with the dark wall just above and below
bool stripe(sampler2D t, ivec2 p) {
	vec4 e = at(t, p);
	return e.a > 0.5 && dot(e.rgb, vec3(1.0)) < 0.05
		&& same(at(t, p - ivec2(0, 1)), dark_wall) && same(at(t, p + ivec2(0, 1)), dark_wall);
}

// a plain wall: the same colour (not black) all round, two fat pixels across, one up
bool plain(sampler2D t, ivec2 p, vec4 e) {
	if (e.a < 0.5 || dot(e.rgb, vec3(1.0)) < 0.05)
		return false;
	for (int dy = -1; dy <= 1; dy++)
		for (int dx = -4; dx <= 4; dx += 2)
			if (!same(at(t, p + ivec2(dx, dy)), e))
				return false;
	return true;
}

// v2: the game's own pixels: each double-wide C64 pixel split into its two halves, each
// taking the colour its shape runs into (Scale3x on the fat pixels, then the colour most
// of each half has), so curves and diagonals step half as far (as Hires does)
vec4 fpx(sampler2D t, ivec2 f) {
	f = clamp(f, ivec2(0), ivec2(159, 159));
	return texelFetch(t, ivec2(f.x * 2, f.y), 0);
}
bool same4(vec4 a, vec4 b) { return distance(a, b) < 0.01; }
// Scale3x at the window's pixels: which of the fat pixel's 3x3 parts `sub` is in
vec4 smooth3(sampler2D t, ivec2 f, ivec2 sub) {
	vec4 nE = fpx(t, f);
	vec4 nA = fpx(t, f + ivec2(-1, -1)), nB = fpx(t, f + ivec2(0, -1)), nC = fpx(t, f + ivec2(1, -1));
	vec4 nD = fpx(t, f + ivec2(-1, 0)), nF = fpx(t, f + ivec2(1, 0));
	vec4 nG = fpx(t, f + ivec2(-1, 1)), nH = fpx(t, f + ivec2(0, 1)), nI = fpx(t, f + ivec2(1, 1));
	if (same4(nB, nH) || same4(nD, nF))
		return nE;
	int k = sub.y * 3 + sub.x;
	if (k == 0) return same4(nD, nB) ? nD : nE;
	if (k == 1) return (same4(nD, nB) && !same4(nE, nC)) || (same4(nB, nF) && !same4(nE, nA)) ? nB : nE;
	if (k == 2) return same4(nB, nF) ? nF : nE;
	if (k == 3) return (same4(nD, nB) && !same4(nE, nG)) || (same4(nD, nH) && !same4(nE, nA)) ? nD : nE;
	if (k == 5) return (same4(nB, nF) && !same4(nE, nI)) || (same4(nH, nF) && !same4(nE, nC)) ? nF : nE;
	if (k == 6) return same4(nD, nH) ? nD : nE;
	if (k == 7) return (same4(nD, nH) && !same4(nE, nI)) || (same4(nH, nF) && !same4(nE, nG)) ? nH : nE;
	if (k == 8) return same4(nH, nF) ? nF : nE;
	return nE;
}

vec4 split(sampler2D t, ivec2 p) {
	ivec2 f = ivec2(p.x >> 1, p.y);
	int half = p.x & 1;
	vec4 nE = fpx(t, f);
	// a true hires pair (the two halves differ) is left as it is
	if (!same4(texelFetch(t, ivec2(f.x * 2, f.y), 0), texelFetch(t, ivec2(f.x * 2 + 1, f.y), 0)))
		return texelFetch(t, p, 0);
	vec4 nA = fpx(t, f + ivec2(-1, -1)), nB = fpx(t, f + ivec2(0, -1)), nC = fpx(t, f + ivec2(1, -1));
	vec4 nD = fpx(t, f + ivec2(-1, 0)), nF = fpx(t, f + ivec2(1, 0));
	vec4 nG = fpx(t, f + ivec2(-1, 1)), nH = fpx(t, f + ivec2(0, 1)), nI = fpx(t, f + ivec2(1, 1));
	vec4 c = nE;
	if (!same4(nB, nH) && !same4(nD, nF)) {
		vec4 e[9];
		e[0] = same4(nD, nB) ? nD : nE;
		e[1] = (same4(nD, nB) && !same4(nE, nC)) || (same4(nB, nF) && !same4(nE, nA)) ? nB : nE;
		e[2] = same4(nB, nF) ? nF : nE;
		e[3] = (same4(nD, nB) && !same4(nE, nG)) || (same4(nD, nH) && !same4(nE, nA)) ? nD : nE;
		e[4] = nE;
		e[5] = (same4(nB, nF) && !same4(nE, nI)) || (same4(nH, nF) && !same4(nE, nC)) ? nF : nE;
		e[6] = same4(nD, nH) ? nD : nE;
		e[7] = (same4(nD, nH) && !same4(nE, nI)) || (same4(nH, nF) && !same4(nE, nG)) ? nH : nE;
		e[8] = same4(nH, nF) ? nF : nE;
		int k[9] = half == 0 ? int[](0, 0, 1, 3, 3, 4, 6, 6, 7) : int[](1, 2, 2, 4, 5, 5, 7, 8, 8);
		int best = 0;
		for (int i = 0; i < 9; i++) {
			int n = 0;
			for (int j = 0; j < 9; j++)
				n += same4(e[k[i]], e[k[j]]) ? 1 : 0;
			if (n > best) { best = n; c = e[k[i]]; }
		}
	}
	return c;
}

// the pattern along `d` (7 samples, `d` apart) through `p`: x = how much of the other
// colour (0-1), y = 1 if it is a pattern; `other` gets that colour
vec2 pattern(sampler2D t, ivec2 p, ivec2 d, vec4 e, out vec4 other) {
	other = e;
	float w = 0.0, sum = 0.0;
	int flips = 0;
	vec4 last = at(t, p - d * 3);
	for (int i = -3; i <= 3; i++) {
		vec4 c = at(t, p + d * i);
		if (!same(c, e)) {
			if (same(other, e)) other = c;
			else if (!same(c, other)) return vec2(0.0);   // three colours: not a pattern
		}
		if (i > -3 && !same(c, last)) flips++;
		last = c;
		float k = 4.0 - abs(float(i));                     // nearer counts more
		w += k;
		sum += same(c, e) ? 0.0 : k;
	}
	return flips >= 3 ? vec2(sum / w, 1.0) : vec2(0.0);
}

void fragment() {
	ivec2 p = ivec2(floor(UV * vec2(320.0, 160.0)));
	vec4 e = at(TEXTURE, p);
	vec4 ov, oh;
	vec2 v = pattern(TEXTURE, p, ivec2(0, 1), e, ov);
	vec2 h = pattern(TEXTURE, ivec2(p.x & ~1, p.y), ivec2(2, 0), e, oh);   // fat pixels across
	vec4 c = e;
	float a = 0.0;
	if (!blend) {
	} else if (v.y > 0.0 && h.y > 0.0 && same(ov, oh)) {
		c = mix(e, ov, round((v.x + h.x) * 0.5 * steps) / steps);
		a = 1.0;
	} else if (v.y > 0.0) {
		c = mix(e, ov, round(v.x * steps) / steps);
		a = 1.0;
	}
	// patterns only across (posts of a railing, ribs) are detail, not shading: kept
	// plain walls get the rocks' texture in their own colour
	// (and so do the blended patterns: shading, then the same texture over it)
	// a shadow the C64 draws in stripes on the dark wall (a black line every other row,
	// beside the pillars): soft, darkest where the stripes are thickest, fading at its
	// edges, not a hard dark block
	if (dark_wall.a > 0.0 && (same(e, dark_wall) || stripe(TEXTURE, p))) {
		float s = 0.0, n = 0.0;
		for (int dy = -5; dy <= 5; dy++)
			for (int dx = -10; dx <= 10; dx += 2) {
				ivec2 q = p + ivec2(dx, dy);
				vec4 o = at(TEXTURE, q);
				if (same(o, dark_wall)) n += 1.0;
				else if (stripe(TEXTURE, q)) { s += 1.0; n += 1.0; }
			}
		if (n > 0.0) {
			float k = smoothstep(0.0, 0.45, s / n);
			k = floor(k * 8.0 + bayer(vec2(p))) / 8.0;
			c = vec4(dark_wall.rgb * (1.0 - 0.55 * k), 1.0);
			a = 1.0;
		}
	}
	if (a > 0.0 || plain(TEXTURE, p, e)) {
		vec2 q = vec2(p);
		float v = wall_texture(q);
		// (lighter colours less: white can only go darker, which looks like dirt)
		c = vec4(c.rgb * (1.0 + v * mix(0.7, 0.2, smoothstep(0.6, 0.95, dot(c.rgb, vec3(0.3, 0.59, 0.11))))), 1.0);
		a = 1.0;
	}
	bool soft = false;
	for (int i = 0; i < 4; i++)
		soft = soft || (vec2(p).x >= soften[i].x && vec2(p).y >= soften[i].y
			&& vec2(p).x < soften[i].x + soften[i].z && vec2(p).y < soften[i].y + soften[i].w);
	if (soft && e.a > 0.5 && dot(e.rgb, vec3(1.0)) > 0.06) {
		vec3 sum = vec3(0.0);
		float n = 0.0;
		for (int dy = -2; dy <= 2; dy++)
			for (int dx = -2; dx <= 2; dx++) {
				vec4 q = at(TEXTURE, p + ivec2(dx, dy));
				if (q.a > 0.5 && dot(q.rgb, vec3(1.0)) > 0.06) {
					float w = 3.0 - 0.5 * float(abs(dx) + abs(dy));
					sum += q.rgb * w;
					n += w;
				}
			}
		vec3 g = sum / n;
		// in 16 steps, with the highlight kept where the C64 had its brightest band
		g = floor(g * 16.0 + bayer(vec2(p)) * 0.6) / 16.0;
		c = vec4(mix(g, e.rgb, dot(e.rgb, vec3(0.3, 0.59, 0.11)) > 0.85 ? 0.5 : 0.2), 1.0);
		a = 1.0;
	}
	// the rest: in the game's own pixels, or finer still in the "finest" boxes
	bool finer = false;
	for (int i = 0; i < 4; i++)
		finer = finer || (vec2(p).x >= finest[i].x && vec2(p).y >= finest[i].y
			&& vec2(p).x < finest[i].x + finest[i].z && vec2(p).y < finest[i].y + finest[i].w);
	if (a == 0.0 && fine) {
		vec2 fu = UV * vec2(160.0, 160.0);
		vec4 f = finer ? smooth3(TEXTURE, ivec2(floor(fu)), ivec2(floor(fract(fu) * 3.0)))
			: split(TEXTURE, p);
		if (!same4(f, e)) {
			c = f.a < 0.5 ? vec4(0.0, 0.0, 0.0, 1.0) : f;   // (see-through shows black)
			a = 1.0;
		}
	}
	// the 64-256 colour looks: a surface darkens in whole steps into the deep black
	// beside it, instead of going straight from its colour to black
	if (ramp > 0 && !dark(e)) {
		int d = to_black(TEXTURE, p, e);
		if (d <= ramp) {
			c.rgb *= 1.0 - 0.7 * float(ramp + 1 - d) / float(ramp + 1);
			a = 1.0;
		}
	}
	COLOR = vec4(c.rgb, a * max(e.a, c.a));
}
"""


## The same split for LevelState's copy of the C64's foreground, so it matches.
const FOREGROUND := """
shader_type canvas_item;
// v2: the game's own pixels: each double-wide C64 pixel split into its two halves, each
// taking the colour its shape runs into (Scale3x on the fat pixels, then the colour most
// of each half has), so curves and diagonals step half as far (as Hires does)
vec4 fpx(sampler2D t, ivec2 f) {
	f = clamp(f, ivec2(0), ivec2(159, 159));
	return texelFetch(t, ivec2(f.x * 2, f.y), 0);
}
bool same4(vec4 a, vec4 b) { return distance(a, b) < 0.01; }
// Scale3x at the window's pixels: which of the fat pixel's 3x3 parts `sub` is in
vec4 smooth3(sampler2D t, ivec2 f, ivec2 sub) {
	vec4 nE = fpx(t, f);
	vec4 nA = fpx(t, f + ivec2(-1, -1)), nB = fpx(t, f + ivec2(0, -1)), nC = fpx(t, f + ivec2(1, -1));
	vec4 nD = fpx(t, f + ivec2(-1, 0)), nF = fpx(t, f + ivec2(1, 0));
	vec4 nG = fpx(t, f + ivec2(-1, 1)), nH = fpx(t, f + ivec2(0, 1)), nI = fpx(t, f + ivec2(1, 1));
	if (same4(nB, nH) || same4(nD, nF))
		return nE;
	int k = sub.y * 3 + sub.x;
	if (k == 0) return same4(nD, nB) ? nD : nE;
	if (k == 1) return (same4(nD, nB) && !same4(nE, nC)) || (same4(nB, nF) && !same4(nE, nA)) ? nB : nE;
	if (k == 2) return same4(nB, nF) ? nF : nE;
	if (k == 3) return (same4(nD, nB) && !same4(nE, nG)) || (same4(nD, nH) && !same4(nE, nA)) ? nD : nE;
	if (k == 5) return (same4(nB, nF) && !same4(nE, nI)) || (same4(nH, nF) && !same4(nE, nC)) ? nF : nE;
	if (k == 6) return same4(nD, nH) ? nD : nE;
	if (k == 7) return (same4(nD, nH) && !same4(nE, nI)) || (same4(nH, nF) && !same4(nE, nG)) ? nH : nE;
	if (k == 8) return same4(nH, nF) ? nF : nE;
	return nE;
}

vec4 split(sampler2D t, ivec2 p) {
	ivec2 f = ivec2(p.x >> 1, p.y);
	int half = p.x & 1;
	vec4 nE = fpx(t, f);
	// a true hires pair (the two halves differ) is left as it is
	if (!same4(texelFetch(t, ivec2(f.x * 2, f.y), 0), texelFetch(t, ivec2(f.x * 2 + 1, f.y), 0)))
		return texelFetch(t, p, 0);
	vec4 nA = fpx(t, f + ivec2(-1, -1)), nB = fpx(t, f + ivec2(0, -1)), nC = fpx(t, f + ivec2(1, -1));
	vec4 nD = fpx(t, f + ivec2(-1, 0)), nF = fpx(t, f + ivec2(1, 0));
	vec4 nG = fpx(t, f + ivec2(-1, 1)), nH = fpx(t, f + ivec2(0, 1)), nI = fpx(t, f + ivec2(1, 1));
	vec4 c = nE;
	if (!same4(nB, nH) && !same4(nD, nF)) {
		vec4 e[9];
		e[0] = same4(nD, nB) ? nD : nE;
		e[1] = (same4(nD, nB) && !same4(nE, nC)) || (same4(nB, nF) && !same4(nE, nA)) ? nB : nE;
		e[2] = same4(nB, nF) ? nF : nE;
		e[3] = (same4(nD, nB) && !same4(nE, nG)) || (same4(nD, nH) && !same4(nE, nA)) ? nD : nE;
		e[4] = nE;
		e[5] = (same4(nB, nF) && !same4(nE, nI)) || (same4(nH, nF) && !same4(nE, nC)) ? nF : nE;
		e[6] = same4(nD, nH) ? nD : nE;
		e[7] = (same4(nD, nH) && !same4(nE, nI)) || (same4(nH, nF) && !same4(nE, nG)) ? nH : nE;
		e[8] = same4(nH, nF) ? nF : nE;
		int k[9] = half == 0 ? int[](0, 0, 1, 3, 3, 4, 6, 6, 7) : int[](1, 2, 2, 4, 5, 5, 7, 8, 8);
		int best = 0;
		for (int i = 0; i < 9; i++) {
			int n = 0;
			for (int j = 0; j < 9; j++)
				n += same4(e[k[i]], e[k[j]]) ? 1 : 0;
			if (n > best) { best = n; c = e[k[i]]; }
		}
	}
	return c;
}

void fragment() {
	COLOR = split(TEXTURE, ivec2(floor(UV * vec2(320.0, 160.0))));
}
"""

## v2: FOREGROUND's shape filled with the screen as it was just before the sprites
## (LevelState.fg_copy, on screens whose walls are redrawn), so a sprite behind the
## scenery goes behind the very wall drawn round it.
static func foreground_cover() -> String:
	return FOREGROUND.replace("COLOR = split(", "COLOR = vec4(texture(screen, SCREEN_UV).rgb, split(") \
		.replace("160.0))));", "160.0)))).a);") \
		.replace("void fragment() {", "uniform sampler2D screen : hint_screen_texture, filter_nearest;\nvoid fragment() {")

const DESPOT := """
shader_type canvas_item;

vec4 at(sampler2D t, ivec2 p) {
	return texelFetch(t, clamp(p, ivec2(0), ivec2(319, 159)), 0);
}

bool same(vec4 a, vec4 b) { return distance(a.rgb, b.rgb) < 0.01; }

// a field of spots: the colour most of the area round about (5 fat pixels across, 7
// rows) is, if this one is under a third of it and near its brightness: that colour
bool sparse(sampler2D t, ivec2 p, vec4 e, out vec4 o, out bool major) {
	o = e;
	float best = 0.0, mine = 0.0;
	for (int cand = 0; cand < 6; cand++) {
		vec4 k = at(t, ivec2((p.x & ~1) + (cand % 3 - 1) * 4, p.y + (cand < 3 ? -2 : 2)));
		float n = 0.0;
		for (int dy = -3; dy <= 3; dy++)
			for (int dx = -4; dx <= 4; dx += 2)
				n += same(at(t, ivec2((p.x & ~1) + dx, p.y + dy)), k) ? 1.0 : 0.0;
		if (same(k, e)) mine = n;
		else if (n > best) { best = n; o = k; }
	}
	major = mine >= best && mine / 35.0 > 0.5;
	return !same(o, e) && best > mine && mine / 35.0 < 0.34 && dot(o.rgb, vec3(1.0)) > 0.05
		&& abs(dot(e.rgb - o.rgb, vec3(0.3, 0.59, 0.11))) < 0.3;
}

// spots out (screens.json "plain_patterns"): what Shade blends next has none
void fragment() {
	ivec2 p = ivec2(floor(UV * vec2(320.0, 160.0)));
	vec4 e = at(TEXTURE, p);
	vec4 c = e;
	if (e.a > 0.5) {
		// a spot: a dot or short dash (up to 3 fat pixels across, 2 rows) inside one
		// colour all round is filled in with that colour; longer lines (text) stay
		int run = 1;
		for (int k = 1; k <= 3; k++) {
			run += same(at(TEXTURE, ivec2((p.x & ~1) - k * 2, p.y)), e) ? 1 : 0;
			run += same(at(TEXTURE, ivec2((p.x & ~1) + k * 2, p.y)), e) ? 1 : 0;
		}
		int tall = 1 + (same(at(TEXTURE, p + ivec2(0, -1)), e) ? 1 : 0) + (same(at(TEXTURE, p + ivec2(0, 1)), e) ? 1 : 0);
		// the colour most of the ring round it (3 rows apart, 6 fat pixels each way) is
		vec4 o = e;
		bool major = false;
		float round_m = 0.0;
		for (int cand = 0; cand < 4; cand++) {
			ivec2 cp = ivec2((p.x & ~1) + (cand % 2 == 0 ? -6 : 6), p.y + (cand < 2 ? -2 : 2));
			vec4 k = at(TEXTURE, cp);
			if (same(k, e)) continue;
			float n = 0.0;
			for (int dy = -2; dy <= 2; dy += 2)
				for (int dx = -6; dx <= 6; dx += 2)
					if ((dy != 0 || abs(dx) > 2) && same(at(TEXTURE, ivec2((p.x & ~1) + dx, p.y + dy)), k))
						n += 1.0;
			if (n > round_m) { round_m = n; o = k; }
		}
		float others = round_m >= 8.0 ? 0.0 : 1.0;    // of the ring's 17, half or more are that colour
		// (only spots near the wall's own brightness: a bright or black detail is a detail)
		float near = abs(dot(e.rgb - o.rgb, vec3(0.3, 0.59, 0.11)));
		vec4 m;
		bool spotty = sparse(TEXTURE, p, e, m, major);
		// (a single dark dot, a rivet, goes too)
		bool dot1 = run == 1 && tall == 1 && others == 0.0;
		// dashes stacked every other row in a column are a shadow's pattern (beside level
		// 1 screen 2's pillars), not rivets (those are 4 rows apart, staggered): kept, so
		// Shade blends them
		bool stacked = same(at(TEXTURE, p + ivec2(0, 2)), e) || same(at(TEXTURE, p + ivec2(0, -2)), e);
		if (stacked) {
		} else if (dot1 || run <= 3 && tall <= 2 && others == 0.0 && dot(e.rgb, vec3(1.0)) > 0.05 && near < 0.3) {
			c = o;
		} else if (run <= 3 && tall <= 2 && spotty) {
			c = m;
		}
	}
	COLOR = c;
}
"""


func _ready() -> void:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = SHADER
	material = m
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# the spots taken out first, on screens that want it, into a picture of their own
	_despotted.size = SIZE
	_despotted.transparent_bg = true
	_despotted.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var dm := ShaderMaterial.new()
	dm.shader = Shader.new()
	dm.shader.code = DESPOT
	var sp := Sprite2D.new()
	sp.centered = false
	sp.texture = _tex
	sp.material = dm
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_despotted.add_child(sp)
	add_child(_despotted)
	queue_redraw()


var _keep := []             # screens whose patterns are detail, not shading: not blended
var _fill := []             # screens whose spotty walls are made plain (and textured)
var _despotted := SubViewport.new()
var _filling := false
var _finest := {}           # screen -> boxes smoothed at the window's pixels
var _soften := {}           # screen -> boxes whose colour bands are blended (rounded metal)
var _wall := Color.TRANSPARENT   # screens.json plain_walls: the wall's colour and its marks
var _marks := []
var _dots := []             # screens.json plain_walls "dots": the light green dashes, taken out
var _dark := Color.TRANSPARENT   # plain_walls "dark": the shaded wall, and its dashes ("dots")
var _dark_dots := []
var _plain := {}            # tile set -> [its atlas as the C64 has it, with plain walls, as a texture]


func setup(level: LevelData) -> void:
	var settings: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://v2/screens.json")).get(level.name, {})
	_keep = settings.get("keep_patterns", []).map(func(v): return int(v))
	_fill = settings.get("plain_patterns", []).map(func(v): return int(v))
	var f: Dictionary = settings.get("finest", {})
	for k in f:
		_finest[int(k)] = f[k]
	var sf: Dictionary = settings.get("soften", {})
	for k in sf:
		_soften[int(k)] = sf[k]
	var pw: Dictionary = settings.get("plain_walls", {})
	_wall = Color.html(pw.wall) if pw else Color.TRANSPARENT
	_marks = pw.get("marks", []).map(func(h): return Color.html(h))
	_dots = pw.get("dots", []).map(func(h): return Color.html(h))
	var dk: Dictionary = pw.get("dark", {}) if pw else {}
	_dark = Color.html(dk.wall) if dk else Color.TRANSPARENT
	_dark_dots = dk.get("dots", []).map(func(h): return Color.html(h))


## screens.json "plain_walls": every character cell (8x8) of the tiles that is only the
## wall's colour (most of it) and its marks (level 2's dashes) becomes plain wall, so
## it is shaded and textured like level 1's plain metal walls.
func _plain_walls(img: Image) -> void:
	if _wall.a == 0.0:
		return
	for by in range(0, img.get_height(), 8):
		for bx in range(0, img.get_width(), 8):
			var wall := 0
			var other := false
			for y in 8:
				for x in 8:
					var c := img.get_pixel(bx + x, by + y)
					if c.is_equal_approx(_wall):
						wall += 1
					elif not _marks.any(func(m): return c.is_equal_approx(m)):
						other = true
			if not other and wall >= 40 and wall < 64:
				img.fill_rect(Rect2i(bx, by, 8, 8), _wall)
	# then the light green dots left (beside pillars, at edges), and the dark wall's
	# black dashes (the grid in its shading): taken out, nothing else
	_take_dots(img, _wall, _dots, _marks)
	if _dark.a > 0.0:
		_take_dots(img, _dark, _dark_dots, [])
		_take_lines(img, _dark, _dark_dots)


## The dark wall's panel lines: a line of `dots` one pixel high, any length, with the
## wall two rows above and below it, becomes wall. (Not the stripes of a pillar's
## shadow, a line every other row.)
func _take_lines(img: Image, wall: Color, dots: Array) -> void:
	var is_dot := func(x: int, y: int) -> bool:
		var c := img.get_pixel(x, y)
		return dots.any(func(d): return c.is_equal_approx(d))
	for y in img.get_height():
		if y % TILE < 2 or y % TILE > TILE - 3:
			continue
		for x in img.get_width():
			if is_dot.call(x, y) and img.get_pixel(x, y - 1).is_equal_approx(wall) 					and img.get_pixel(x, y + 1).is_equal_approx(wall) 					and img.get_pixel(x, y - 2).is_equal_approx(wall) 					and img.get_pixel(x, y + 2).is_equal_approx(wall):
				img.set_pixel(x, y, wall)


## A dot: one pixel high, at most 4 across, `wall` (or `marks`) above or below it, in
## one of the `dots` colours. It becomes wall.
func _take_dots(img: Image, wall: Color, dots: Array, marks: Array) -> void:
	var is_dot := func(x: int, y: int) -> bool:
		var c := img.get_pixel(x, y)
		return dots.any(func(d): return c.is_equal_approx(d))
	var on_wall := func(x: int, y: int) -> bool:
		var c := img.get_pixel(x, y)
		return c.is_equal_approx(wall) or marks.any(func(m): return c.is_equal_approx(m))
	for y in img.get_height():
		var x := 0
		while x < img.get_width():
			if not is_dot.call(x, y):
				x += 1
				continue
			var end := x
			while end < img.get_width() and end / TILE == x / TILE and is_dot.call(end, y):
				end += 1
			var top := y % TILE > 0
			var bottom := y % TILE < TILE - 1
			var ok := end - x <= 4
			var walled := false
			for i in range(x, end):
				if (top and is_dot.call(i, y - 1)) or (bottom and is_dot.call(i, y + 1)):
					ok = false
				if (top and on_wall.call(i, y - 1)) or (bottom and on_wall.call(i, y + 1)):
					walled = true
			if ok and walled:
				img.fill_rect(Rect2i(x, y, end - x, 1), wall)
			x = end


## The tile set's atlas with plain walls (cached): [the C64's, the plain one, as a texture].
func _plained(ts: TileSet) -> Array:
	if not _plain.has(ts):
		var c64 := (ts.get_source(0) as TileSetAtlasSource).texture.get_image()
		c64.convert(Image.FORMAT_RGBA8)
		var img := c64.duplicate() as Image
		_plain_walls(img)
		_plain[ts] = [c64, img, ImageTexture.create_from_image(img)]
	return _plain[ts]


## The atlas to draw the scenery from in v2 (Foreground's pillars): the plain walls'.
func plain_texture(ts: TileSet) -> Texture2D:
	if _wall.a == 0.0 or not visible:
		return (ts.get_source(0) as TileSetAtlasSource).texture
	return _plained(ts)[2]


## Was map pixel `p` a mark the plain walls took out? LevelState's foreground leaves it.
func plained_at(map: TileMapLayer, p: Vector2i) -> bool:
	if _wall.a == 0.0 or not visible or map.tile_set == null:
		return false
	var at := map.get_cell_atlas_coords(p / TILE)
	if at.x < 0:
		return false
	var q := at * TILE + Vector2i(p.x % TILE, p.y % TILE)
	var pl := _plained(map.tile_set)
	return (pl[0] as Image).get_pixelv(q) != (pl[1] as Image).get_pixelv(q)


## The map under this drawn from the plain walls too (where Shade leaves gaps, by detail,
## the dots showed through); the C64's own with v2 off.
func _plain_map(map: TileMapLayer) -> void:
	if _wall.a == 0.0:
		return
	if not visible:
		map.material = null
		return
	if map.material == null:
		var m := ShaderMaterial.new()
		m.shader = Shader.new()
		m.shader.code = "shader_type canvas_item;
uniform sampler2D plain : filter_nearest;
" 			+ "void fragment() { COLOR = texture(plain, UV); }"
		map.material = m
	(map.material as ShaderMaterial).set_shader_parameter("plain", plain_texture(map.tile_set))


## Does this screen's spotty walls get made plain (screens.json plain_patterns)? Then
## LevelState doesn't draw the C64's foreground over them (its spots are in it).
func fills(screen: int) -> bool:
	return Smooth.enabled and shades > 6 and screen in _fill


func tick(map: TileMapLayer, screen: int) -> void:
	visible = Smooth.enabled and shades > 6 and map.tile_set != null
	_plain_map(map)
	if not visible:
		return
	position = map.position
	(material as ShaderMaterial).set_shader_parameter("blend", screen not in _keep)
	(material as ShaderMaterial).set_shader_parameter("dark_wall", _dark)
	(material as ShaderMaterial).set_shader_parameter("fine", true)
	var boxes: Array = _finest.get(screen, [])
	var packed := []
	for i in 4:
		var b: Array = boxes[i] if i < boxes.size() else [0, 0, 0, 0]
		packed.append(Vector4(b[0], b[1], b[2], b[3]))
	(material as ShaderMaterial).set_shader_parameter("finest", packed)
	var sboxes: Array = _soften.get(screen, [])
	var spacked := []
	for i in 4:
		var b: Array = sboxes[i] if i < sboxes.size() else [0, 0, 0, 0]
		spacked.append(Vector4(b[0], b[1], b[2], b[3]))
	(material as ShaderMaterial).set_shader_parameter("soften", spacked)
	_despotted.render_target_update_mode = SubViewport.UPDATE_ALWAYS if screen in _fill 		else SubViewport.UPDATE_DISABLED
	_filling = screen in _fill
	(material as ShaderMaterial).set_shader_parameter("steps", STEPS.get(shades, 4.0))
	(material as ShaderMaterial).set_shader_parameter("ramp", RAMP.get(shades, 0))
	var now := [map.tile_set]
	for y in CELLS.y:
		for x in CELLS.x:
			now.append(map.get_cell_atlas_coords(Vector2i(x, y)))
	if now == _shown:
		return
	if map.tile_set != _atlas_of:
		_atlas_of = map.tile_set
		_atlas = _plained(map.tile_set)[1] if _wall.a > 0.0 else 			(map.tile_set.get_source(0) as TileSetAtlasSource).texture.get_image()
		_atlas.convert(Image.FORMAT_RGBA8)
	for y in CELLS.y:
		for x in CELLS.x:
			var i := 1 + y * CELLS.x + x
			if _shown.size() == now.size() and _shown[0] == now[0] and _shown[i] == now[i]:
				continue
			var at: Vector2i = now[i]
			var r := Rect2i(Vector2i(x, y) * TILE, Vector2i(TILE, TILE))
			if at.x < 0:
				_cur.fill_rect(r, Color.TRANSPARENT)
			else:
				_cur.blit_rect(_atlas, Rect2i(at * TILE, Vector2i(TILE, TILE)), r.position)
	_shown = now
	_tex.set_image(_cur)
	queue_redraw()


func _draw() -> void:
	draw_texture_rect(_despotted.get_texture() if _filling else _tex, Rect2(Vector2.ZERO, Vector2(SIZE)), false)
