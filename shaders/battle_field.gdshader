// The tactical battlefield, painted like the campaign map it comes from.
// The ground colours are the map's own painted relief around the province,
// magnified and blurred, with brush strokes laid over them; then the features
// of each sector (hill, wood, marsh, river with its ford, town) are painted in.
//
// UV runs over the whole field rect: x across the three sectors, y from the
// enemy's reserve strip (top) to ours (bottom).
shader_type canvas_item;

uniform sampler2D terrain_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool has_terrain = false;
uniform vec2 map_uv = vec2(0.5);          // the province on the map, 0..1
uniform vec2 span = vec2(0.008, 0.012);   // how much of the map the field shows
uniform vec4 land : source_color = vec4(0.56, 0.60, 0.37, 1.0);  // fallback, and where the map shows sea
uniform vec2 field_px = vec2(1196.0, 764.0);
uniform float band = 0.10;                // reserve strip height, fraction of the field
uniform ivec3 feat = ivec3(0, 0, 0);      // per sector: 0 open, 1 hill, 2 forest, 3 marsh, 4 river, 5 town
uniform int ford = -1;
uniform bool def_top = true;              // the defender stands at the top
uniform float seed = 0.0;

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x),
			mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += vnoise(p) * a;
		p = p * 2.03 + vec2(17.1, 9.7);
		a *= 0.5;
	}
	return v;
}

// short brush strokes running along a slowly turning direction (p in pixels)
float strokes(vec2 p) {
	float a = vnoise(p * 0.006 + seed) * 6.2831;
	mat2 r = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
	vec2 q = r * p;
	return vnoise(q * vec2(0.07, 0.55)) * 0.6 + vnoise(p * 0.03) * 0.4;
}

int feat_at(int s) {
	return s == 0 ? feat.x : (s == 1 ? feat.y : feat.z);
}

vec3 grade(vec3 c) {
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, vec3(l), 0.22);
	c = mix(c, c * vec3(1.06, 1.0, 0.86), 0.5);   // old varnish
	return c;
}

// centre line of the river, in uv
float river_y(float x) {
	return 0.5 + 0.022 * sin(x * 9.0 + seed) + 0.010 * sin(x * 23.0 + seed * 2.0);
}

void fragment() {
	vec2 uv = UV;
	vec2 px = uv * field_px;
	float aspect = field_px.x / field_px.y;
	int s = clamp(int(floor(uv.x * 3.0)), 0, 2);
	float cx = (float(s) + 0.5) / 3.0;          // centre of this sector
	float lx = (uv.x - float(s) / 3.0) * 3.0;   // 0..1 across this sector
	int f = feat_at(s);

	// ground: the map's paint around the province
	vec2 warp = vec2(fbm(px * 0.004 + seed), fbm(px * 0.004 + seed + 5.2)) - 0.5;
	vec3 col = land.rgb;
	if (has_terrain) {
		vec2 tuv = map_uv + (uv - 0.5 + warp * 0.18) * span;
		vec2 o = span / vec2(46.0, 30.0) * 1.5;
		vec3 t = (textureLod(terrain_tex, tuv + vec2(o.x, 0.0), 3.5).rgb + textureLod(terrain_tex, tuv - vec2(o.x, 0.0), 3.5).rgb
				+ textureLod(terrain_tex, tuv + vec2(0.0, o.y), 3.5).rgb + textureLod(terrain_tex, tuv - vec2(0.0, o.y), 3.5).rgb) * 0.25;
		// the sea and lakes on the map become land here
		float wet = smoothstep(0.02, 0.10, t.b - max(t.r, t.g) * 0.92);
		col = mix(t, land.rgb, wet);
		col = mix(col, land.rgb, 0.40);
	}
	// meadow patches and brushwork
	float patches = fbm(px * 0.006 + seed * 3.0);
	col *= 0.80 + 0.40 * patches;
	col = mix(col, col * vec3(1.16, 1.06, 0.74), smoothstep(0.52, 0.72, fbm(px * 0.010 - seed)) * 0.6);
	col = mix(col, col * vec3(0.80, 0.92, 0.80), smoothstep(0.55, 0.75, fbm(px * 0.016 + 4.0 + seed)) * 0.5);
	float st = strokes(px);
	col *= 0.92 + 0.14 * st;
	// flecks of paint: short tilted dabs, scattered
	vec2 gg = px / vec2(7.0, 11.0);
	vec2 gi2 = floor(gg);
	vec2 off = vec2(hash2(gi2 + 2.7), hash2(gi2 + 9.1)) - 0.5;
	vec2 gf = fract(gg) - 0.5 - off * 0.5;
	float hh = hash2(gi2 + seed);
	float tilt = (hash2(gi2 + 5.5) - 0.5) * 1.2;
	float blade = (1.0 - smoothstep(0.0, 0.12, abs(gf.x - gf.y * tilt))) * (1.0 - smoothstep(0.22, 0.34, abs(gf.y)));
	col *= 1.0 + blade * (hh < 0.22 ? -0.12 : (hh > 0.84 ? 0.10 : 0.0));
	// scattered shrubs and stones, with their shadows
	{
		vec2 cg = px / 52.0;
		vec2 ci = floor(cg);
		float pick = hash2(ci + 31.0 + seed);
		if (pick < 0.16) {
			vec2 c = vec2(hash2(ci + 1.7), hash2(ci + 6.3)) * 0.7 + 0.15;
			vec2 d = (cg - ci - c) * 52.0;
			float r = 4.0 + 4.0 * hash2(ci + 3.3);
			float sh = length(d - vec2(2.5, 2.0)) / r;
			col *= 1.0 - (1.0 - smoothstep(0.8, 1.2, sh)) * 0.22;
			float dd = length(d * vec2(1.0, 1.25)) / r;
			if (dd < 1.0) {
				vec3 bush = pick < 0.11 ? vec3(0.24, 0.32, 0.17) : vec3(0.58, 0.55, 0.47);
				bush *= 0.85 + 0.35 * clamp(dot(normalize(d + 0.001), vec2(-0.7, -0.7)) * dd, 0.0, 1.0);
				col = mix(col, bush, 1.0 - smoothstep(0.85, 1.0, dd));
			}
		}
	}

	// trampled lanes down the middle of each sector, where the blocks stand
	float lane = 1.0 - smoothstep(0.26, 0.40, abs(lx - 0.5));
	float inner = step(band, uv.y) * step(uv.y, 1.0 - band);
	col = mix(col, col * vec3(1.08, 1.03, 0.86), lane * inner * 0.28 * (0.7 + 0.3 * vnoise(px * 0.05)));

	// a hill on the defender's side: shaded mound with contour lines
	if (f == 1) {
		float hy = def_top ? 0.27 : 0.73;
		vec2 d = vec2((lx - 0.5) / 0.44, (uv.y - hy) / 0.23);
		d += (vec2(fbm(px * 0.01 + 3.0), fbm(px * 0.01 + 8.0)) - 0.5) * 0.35;
		float h = clamp(1.0 - dot(d, d), 0.0, 1.0);
		h = h * h * (3.0 - 2.0 * h);
		// light from the upper left
		vec2 e = vec2(1.5, 0.0);
		float hx = clamp(1.0 - dot(d + vec2(0.02, 0.0), d + vec2(0.02, 0.0)), 0.0, 1.0);
		float hyy = clamp(1.0 - dot(d + vec2(0.0, 0.03), d + vec2(0.0, 0.03)), 0.0, 1.0);
		float shade = (hx - h) * 18.0 + (hyy - h) * 12.0;
		col *= 1.0 + h * 0.16 + clamp(shade, -0.22, 0.22);
		col = mix(col, col * vec3(1.05, 1.02, 0.86), h * 0.4);
		// contour lines, like the hachures of an old staff map
		float c = abs(fract(h * 4.0 + 0.5) - 0.5);
		float w = fwidth(h * 4.0);
		col = mix(col, vec3(0.16, 0.11, 0.06), (1.0 - smoothstep(w * 0.6, w * 1.6, c)) * step(0.04, h) * step(h, 0.93) * 0.42);
	}

	// a wood: round crowns, lit on the upper left
	if (f == 2) {
		vec2 g = px / 34.0;
		vec2 gi = floor(g);
		float best = 9.0;
		vec2 bc = vec2(0.0);
		float br = 0.0;
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec2 cell = gi + vec2(float(i), float(j));
				float keep = hash2(cell + 11.0 + seed);
				float dens = smoothstep(0.35, 0.65, fbm(cell * 0.18 + seed));
				if (keep > 0.12 + (1.0 - dens) * 0.6) {
					continue;
				}
				vec2 c = cell + vec2(hash2(cell + 1.3), hash2(cell + 7.9)) * 0.8 + 0.1;
				float r = 0.45 + 0.30 * hash2(cell + 3.1);
				float dd = length(g - c) / r;
				if (dd < best) {
					best = dd;
					bc = g - c;
					br = r;
				}
			}
		}
		// shadow cast to the lower right first
		if (best < 1.15) {
			float sh = 1.0 - smoothstep(0.85, 1.15, best);
			col *= 1.0 - sh * 0.25;
		}
		if (best < 1.0) {
			vec3 leaf = vec3(0.24, 0.34, 0.17) * (0.85 + 0.3 * vnoise(px * 0.2));
			float lit = clamp(dot(normalize(bc + vec2(0.001)), vec2(-0.7, -0.7)) * (best), 0.0, 1.0);
			leaf *= 0.85 + lit * 0.6;
			leaf = mix(leaf, leaf * 0.6, smoothstep(0.75, 1.0, best));
			col = mix(col, leaf, 1.0 - smoothstep(0.92, 1.0, best));
			col = mix(col, vec3(0.10, 0.08, 0.05), smoothstep(0.88, 0.97, best) * (1.0 - smoothstep(0.97, 1.0, best)) * 0.7);
		}
	}

	// a marsh: murky pools with dark rims, reeds between them
	if (f == 3) {
		float m = fbm(px * 0.012 + seed * 5.0);
		vec3 water = vec3(0.30, 0.38, 0.36) * (0.9 + 0.2 * vnoise(px * vec2(0.02, 0.2)));
		col = mix(col, col * vec3(0.85, 0.95, 0.88), 0.5);
		col = mix(col, water, smoothstep(0.55, 0.58, m));
		col = mix(col, vec3(0.14, 0.12, 0.08), smoothstep(0.53, 0.55, m) * (1.0 - smoothstep(0.55, 0.575, m)) * 0.7);
		// reeds: short dark strokes in small tufts
		vec2 rg = px / vec2(9.0, 14.0);
		vec2 ri = floor(rg);
		vec2 rf = fract(rg);
		float tuft = step(0.55, hash2(ri + seed)) * step(m, 0.54) * step(0.62, vnoise(px * 0.035 + seed));
		float stem = 1.0 - smoothstep(0.0, 0.12, abs(rf.x - 0.5 - (rf.y - 0.5) * 0.3));
		col = mix(col, vec3(0.18, 0.16, 0.08), tuft * stem * step(0.45, rf.y) * 0.75);
	}

	// a road and trodden ground before the town gate
	if (f == 5) {
		float ty = def_top ? 0.12 : 0.88;
		float near = 1.0 - smoothstep(0.10, 0.22, length(vec2((lx - 0.5) * 0.7, (uv.y - ty) * 1.6)));
		float road = 1.0 - smoothstep(0.035, 0.05, abs(lx - 0.5 + (uv.y - ty) * 0.05));
		vec3 dirt = vec3(0.62, 0.52, 0.36) * (0.9 + 0.2 * vnoise(px * 0.08));
		col = mix(col, dirt, max(near * 0.8, road * 0.65 * inner));
	}

	// the river: across every river sector, with banks, and a ford where it can be waded
	if (f == 4) {
		float ry = river_y(uv.x);
		float half_w = 0.028 + 0.004 * sin(uv.x * 31.0 + seed);
		float d = abs(uv.y - ry);
		// ends taper where the next sector has no river
		int ls = s > 0 ? feat_at(s - 1) : -1;
		int rs = s < 2 ? feat_at(s + 1) : -1;
		float taper = 1.0;
		if (ls != 4) {
			taper = min(taper, smoothstep(0.0, 0.18, lx));
		}
		if (rs != 4) {
			taper = min(taper, smoothstep(0.0, 0.18, 1.0 - lx));
		}
		half_w *= mix(0.25, 1.0, taper);
		bool at_ford = s == ford && abs(lx - 0.5) < 0.22;
		float fordw = s == ford ? 1.0 - smoothstep(0.14, 0.24, abs(lx - 0.5)) : 0.0;
		float bank = half_w + 0.012;
		if (d < bank) {
			vec3 mud = vec3(0.45, 0.38, 0.26) * (0.9 + 0.2 * vnoise(px * 0.1));
			col = mix(col, mud, 1.0 - smoothstep(bank - 0.004, bank, d));
		}
		if (d < half_w) {
			float depth = 1.0 - d / half_w;
			vec3 deep = vec3(0.20, 0.36, 0.42);
			vec3 shallow = vec3(0.42, 0.55, 0.52);
			vec3 w = mix(shallow, deep, depth * (1.0 - fordw * 0.85));
			// a ford: sand and stepping stones showing through
			w = mix(w, vec3(0.62, 0.58, 0.46), fordw * 0.45 * (0.6 + 0.4 * vnoise(px * 0.15)));
			// current: light strokes running along the stream
			float cur = vnoise(vec2(px.x * 0.05 - TIME * 0.6, px.y * 0.5));
			w += vec3(0.10, 0.12, 0.12) * smoothstep(0.72, 0.85, cur) * (1.0 - fordw * 0.6);
			col = mix(col, w, 1.0 - smoothstep(half_w - 0.003, half_w, d));
			// ink edge of the water
			col = mix(col, vec3(0.12, 0.10, 0.07), smoothstep(half_w - 0.006, half_w - 0.002, d) * (1.0 - smoothstep(half_w - 0.002, half_w, d)) * 0.8);
			if (at_ford) {
				vec2 sg = px / 13.0;
				vec2 si = floor(sg);
				float stone = step(0.55, hash2(si + 4.0)) * (1.0 - smoothstep(0.18, 0.30, length(fract(sg) - 0.5)));
				col = mix(col, vec3(0.70, 0.66, 0.56), stone * 0.85);
			}
		}
	}

	// sector boundaries: a low ditch with stones, painted, not ruled
	for (int k = 1; k <= 2; k++) {
		float bx = float(k) / 3.0 + 0.004 * sin(uv.y * 40.0 + float(k));
		float dx = abs(uv.x - bx) * field_px.x;
		float ditch = 1.0 - smoothstep(1.0, 3.0, dx);
		col = mix(col, col * 0.70, ditch * inner * 0.5 * (0.6 + 0.4 * vnoise(px * 0.08)));
		float stones = step(0.82, hash2(floor(px / 6.0) + float(k) * 13.0)) * (1.0 - smoothstep(1.5, 3.0, dx));
		col = mix(col, col * 1.25, stones * inner * 0.35);
	}

	// reserve strips: the edge of the field, in shade
	float rb = smoothstep(band - 0.004, band + 0.004, uv.y) * (1.0 - smoothstep(1.0 - band - 0.004, 1.0 - band + 0.004, uv.y));
	col *= mix(0.72, 1.0, rb);
	float edge_line = (1.0 - smoothstep(0.0, 0.003, abs(uv.y - band))) + (1.0 - smoothstep(0.0, 0.003, abs(uv.y - (1.0 - band))));
	col = mix(col, vec3(0.88, 0.80, 0.62), edge_line * 0.45);

	col = grade(col);
	// canvas weave and vignette
	col *= 0.97 + 0.03 * (0.5 + 0.25 * sin(px.x * 1.9) + 0.25 * sin(px.y * 1.9));
	vec2 v = (uv - 0.5) * vec2(1.0, 1.15);
	col *= 1.0 - smoothstep(0.35, 0.80, length(v)) * 0.35;
	COLOR = vec4(col, 1.0);
}
