// Province map shader (HOI-style).
// id_map: province ID texture, id = R + G*256 + B*65536 (0 = water).
// color_lookup / owner_lookup: one texel per province id, laid out LOOKUP_WIDTH wide.
// The node draws a quad from x = -W to 2W in map texel units; x wraps around the world.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D id_map : filter_nearest, repeat_disable;
uniform sampler2D color_lookup : filter_nearest, repeat_disable;
uniform sampler2D owner_lookup : filter_nearest, repeat_disable;
// rgb = colour of whoever occupies the province, a = 1 when it is occupied (war)
uniform sampler2D ctrl_lookup : filter_nearest, repeat_disable;
// 0..1: how strongly the oil-painting treatment is applied
uniform float paint = 1.0;
// painted relief under everything (assets/map/terrain.webp, same projection as id_map)
uniform sampler2D terrain_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool has_terrain = false;
// painted ground layers (plains, forest, hills, mountains, desert, steppe, jungle, tundra, marsh)
// repeated across each province by its terrain; kind_lookup.r = layer index
uniform sampler2DArray ground_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D kind_lookup : filter_nearest, repeat_disable;
uniform bool has_ground = false;
uniform float ground_scale = 0.0078125;
uniform float ground_mix = 0.55;
uniform float equator_y = 1911.5;
// average colour of each ground layer: the texture brings its brushwork and
// only part of its own colour, so neighbouring provinces of different
// terrain do not jump in colour at the border
uniform vec3 ground_mean[9];
uniform float ground_colour = 0.35;
// 0 = realm: relief with a light wash of each nation's colour and coloured borders
// 1 = flat: opaque province colours (data maps), relief only as light and shade
// 2 = land: the relief alone
uniform int map_style = 0;
uniform float realm_tint = 0.40;
// slow glints on open water (off on weak machines)
uniform bool animate_water = true;
// colour grade for the painted terrain: less saturated, softer, warmer, like an old atlas
uniform float grade_desat = 0.30;
uniform float grade_soft = 0.16;
uniform float relief_soften = 0.35;
uniform float cloud_shadow = 0.13;
// 0 low, 1 normal, 2 high: how many neighbours each pixel looks at for edges,
// sea ripples and border washes. Low drops the brush texture and clouds too.
uniform int quality = 1;
// baked distances (see map_field.gdshader): r = to another realm, b = to the coast
uniform sampler2D field_tex : filter_linear, repeat_enable;
uniform bool has_field = false;
uniform ivec2 map_size = ivec2(8192, 3277);
uniform int lookup_width = 256;

uniform int selected_id = 0;
// the player's nation: a gilt band runs just inside its border and coast
uniform int player_owner = 0;
uniform vec4 gilt_color : source_color = vec4(0.92, 0.74, 0.30, 1.0);
uniform float gilt_px = 3.2;
uniform int hovered_id = 0;
uniform bool show_nation_borders = true;

uniform vec4 sea_color : source_color = vec4(0.11, 0.19, 0.22, 1.0);
uniform vec4 parchment : source_color = vec4(0.80, 0.72, 0.55, 1.0);
// how far (screen px) the inner colour wash along nation borders reaches
uniform float border_wash_px = 5.0;
// coastal ripple lines drawn into the sea, at these distances (screen px)
uniform vec3 ripple_px = vec3(5.0, 10.0, 17.0);
uniform vec4 shallow_color : source_color = vec4(0.24, 0.34, 0.33, 1.0);
uniform vec4 varnish : source_color = vec4(0.62, 0.50, 0.30, 1.0);
uniform vec4 coast_color : source_color = vec4(0.16, 0.14, 0.11, 1.0);
uniform vec4 province_border_color : source_color = vec4(0.12, 0.10, 0.08, 0.45);
uniform vec4 nation_border_color : source_color = vec4(0.07, 0.05, 0.03, 0.95);
uniform vec4 select_color : source_color = vec4(1.0, 0.93, 0.62, 1.0);
uniform float province_border_px = 1.0;
uniform float nation_border_px = 2.2;
uniform float coast_px = 1.4;
// Province borders fade out between these zoom levels (texels per screen pixel).
uniform float province_border_fade_start = 1.6;
uniform float province_border_fade_end = 3.2;

varying vec2 map_pos;

void vertex() {
	map_pos = VERTEX;
}

int decode_id(vec4 c) {
	ivec3 b = ivec3(round(c.rgb * 255.0));
	return b.r + b.g * 256 + b.b * 65536;
}

int id_at(vec2 p) {
	ivec2 ip = ivec2(floor(p));
	ip.x = ip.x - map_size.x * int(floor(float(ip.x) / float(map_size.x)));
	ip.y = clamp(ip.y, 0, map_size.y - 1);
	return decode_id(texelFetch(id_map, ip, 0));
}

vec4 lookup(sampler2D tex, int id) {
	return texelFetch(tex, ivec2(id % lookup_width, id / lookup_width), 0);
}

int owner_of(int id) {
	return decode_id(lookup(owner_lookup, id));
}

float grain(vec2 p) {
	return fract(sin(dot(floor(p * 2.0), vec2(12.9898, 78.233))) * 43758.5453);
}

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

// Brush strokes: noise stretched along a slowly turning direction.
float strokes(vec2 p) {
	float a = vnoise(p * 0.004) * 6.2831;
	mat2 r = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
	vec2 q = r * p;
	return vnoise(q * vec2(0.05, 0.6)) * 0.6 + vnoise(p * 0.02) * 0.4;
}

// Canvas weave, fixed to the screen so it stays fine at every zoom.
// Slow cloud shadows drifting east over land and sea.
float clouds(vec2 p) {
	vec2 q = p * 0.0016 + vec2(TIME * 0.006, TIME * 0.0022);
	float c = vnoise(q) * 0.6 + vnoise(q * 2.3 + 7.1) * 0.3 + vnoise(q * 5.1 - 3.3) * 0.1;
	return smoothstep(0.52, 0.78, c);
}

float weave(vec2 sp) {
	return 0.5 + 0.25 * sin(sp.x * 1.9) + 0.25 * sin(sp.y * 1.9);
}

// The ground texture for a province's terrain at this point. Plains lean toward
// forest (jungle near the equator) where the relief is dark green and toward
// steppe where it is pale and dry. The terrain is read a few texels off, by
// noise, so the change between two provinces is ragged instead of a ruler line.
vec3 ground_at(vec2 p, int id, vec3 relief) {
	vec2 j = vec2(vnoise(p * 0.07), vnoise(p * 0.07 + 17.3)) - 0.5;
	int kid = id_at(p + j * 7.0);
	if (kid == 0) {
		kid = id;
	}
	float k = round(lookup(kind_lookup, kid).r * 255.0);
	vec2 uv = p * ground_scale;
	vec3 g = texture(ground_tex, vec3(uv, k)).rgb;
	vec3 m = ground_mean[int(k)];
	if (k < 0.5 && quality > 0) {
		float ll = dot(relief, vec3(0.299, 0.587, 0.114));
		float green = relief.g - 0.5 * (relief.r + relief.b);
		float wf = smoothstep(0.015, 0.06, green) * smoothstep(0.60, 0.38, ll);
		float wd = smoothstep(0.01, -0.03, green) * smoothstep(0.42, 0.60, ll);
		if (wf > 0.02) {
			float lat = abs(p.y - equator_y) * 0.0439453125;
			int lf = lat < 15.0 ? 6 : 1;
			g = mix(g, texture(ground_tex, vec3(uv, float(lf))).rgb, wf);
			m = mix(m, ground_mean[lf], wf);
		}
		if (wd > 0.02) {
			g = mix(g, texture(ground_tex, vec3(uv, 5.0)).rgb, wd * 0.85);
			m = mix(m, ground_mean[5], wd * 0.85);
		}
	}
	// brushwork on the relief's own colour, plus some of the texture's colour
	vec3 detail = relief * g / max(m, vec3(0.05));
	g = mix(detail, g, ground_colour);
	// large slow light and dark patches so the repeat does not read as a grid
	g *= 0.9 + 0.2 * vnoise(p * 0.012);
	return g;
}

// How far, in screen pixels, this pixel lies inside the edge of a 0/1 mask
// given at the four texels around it (f = position between them). The
// bilinear blend of the mask crosses one half on a smooth curve; dividing by
// its slope turns that into a distance. Far from any edge it is large.
float edge_px(float m[4], vec2 f, float tpp) {
	float s = mix(mix(m[0], m[1], f.x), mix(m[2], m[3], f.x), f.y);
	if (s >= 0.999) {
		return 99.0;
	}
	vec2 g = vec2(mix(m[1] - m[0], m[3] - m[2], f.y), mix(m[2] - m[0], m[3] - m[1], f.x));
	return max(s - 0.5, 0.0) / max(length(g), 0.001) / max(tpp, 0.001);
}

// Cubic B-spline weights and their slopes for the four texels around t.
vec4 bsw(float t) {
	float u = 1.0 - t;
	return vec4(u * u * u, 3.0 * t * t * t - 6.0 * t * t + 4.0, -3.0 * t * t * t + 3.0 * t * t + 3.0 * t + 1.0, t * t * t) / 6.0;
}
vec4 bsd(float t) {
	float u = 1.0 - t;
	return vec4(-0.5 * u * u, 1.5 * t * t - 2.0 * t, -1.5 * t * t + t + 0.5, 0.5 * t * t);
}

// Screen pixels from here to the half-way contour of a 0/1 mask over the 4x4
// texels around the pixel, smoothed with a cubic B-spline. The raster's long
// stair steps melt into an even curve; a lone texel fades out.
float edge16(float m[16], vec4 wx, vec4 wy, vec4 dx, vec4 dy, float tpp) {
	float s = 0.0;
	vec2 g = vec2(0.0);
	for (int j = 0; j < 4; j++) {
		for (int i = 0; i < 4; i++) {
			float v = m[j * 4 + i];
			s += v * wx[i] * wy[j];
			g += v * vec2(dx[i] * wy[j], wx[i] * dy[j]);
		}
	}
	if (s >= 0.999) {
		return 99.0;
	}
	return max(s - 0.5, 0.0) / max(length(g), 0.001) / max(tpp, 0.001);
}

// how much of a line of width w covers a pixel at distance d (soft 1 px edge)
float cover(float d, float w) {
	return clamp(w + 0.5 - d, 0.0, 1.0);
}

void fragment() {
	vec2 p = map_pos;
	// how many map texels one screen pixel covers
	float tpp = max(length(dFdx(p)), length(dFdy(p)));
	int id = id_at(p);
	int own = id == 0 ? -1 : owner_of(id);

	vec2 dirs[8] = vec2[8](vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0),
			vec2(0.707, 0.707), vec2(-0.707, 0.707), vec2(0.707, -0.707), vec2(-0.707, -0.707));
	bool prov_edge = false;
	bool nation_edge = false;
	bool coast = false;
	bool sel_edge = false;
	float pd = province_border_px * tpp;
	float nd = nation_border_px * tpp;
	float cd = coast_px * tpp;
	int ndirs = quality == 0 ? 4 : 8;
	// Close up a map texel covers several screen pixels and the raster shows
	// as stairs. There the 4x4 texels around the pixel are read and smoothed
	// (cubic B-spline), and every shape and line follows the half-way contour
	// of that blend: stair steps become even curves, lines keep one width and
	// get a soft one-pixel edge.
	// low (built-in laptop graphics): the smoothing reads 16 texels and runs
	// a 16x16 vote per pixel; there the plain four-direction test is kept
	bool smooth_px = quality > 0 && tpp < 1.25;
	float d_rim = 99.0;
	float k_prov = 1.0;
	float k_nat = 1.0;
	float k_coast = 1.0;
	float k_sel = 1.0;
	if (smooth_px) {
		vec2 q = p - 0.5;
		vec2 f = fract(q);
		vec2 b0 = floor(q) - 0.5;
		vec4 wx = bsw(f.x);
		vec4 wy = bsw(f.y);
		vec4 dx = bsd(f.x);
		vec4 dy = bsd(f.y);
		int c[16];
		bool same = true;
		for (int j = 0; j < 4; j++) {
			for (int i = 0; i < 4; i++) {
				c[j * 4 + i] = id_at(b0 + vec2(float(i), float(j)));
				same = same && c[j * 4 + i] == c[0];
			}
		}
		if (same) {
			id = c[0];
		} else {
			// the province that holds most of the blend owns this pixel
			float best = -1.0;
			for (int i = 0; i < 16; i++) {
				float sw = 0.0;
				for (int j = 0; j < 16; j++) {
					sw += c[j] == c[i] ? wx[j % 4] * wy[j / 4] : 0.0;
				}
				if (sw > best) {
					best = sw;
					id = c[i];
				}
			}
		}
		own = id == 0 ? -1 : owner_of(id);
		if (!same) {
			float m_same[16];
			float m_land[16];
			float m_own[16];
			float m_sel[16];
			float m_rim[16];
			for (int i = 0; i < 16; i++) {
				int co = c[i] == 0 ? -1 : (c[i] == id ? own : owner_of(c[i]));
				m_rim[i] = (c[i] != 0 && co == own) ? 1.0 : 0.0;
				m_same[i] = (c[i] == id || c[i] == 0 || id == 0) ? 1.0 : 0.0;
				m_land[i] = (c[i] != 0) == (id != 0) ? 1.0 : 0.0;
				m_own[i] = (c[i] == 0 || id == 0 || co == own) ? 1.0 : 0.0;
				m_sel[i] = (c[i] == selected_id) ? 1.0 : 0.0;
			}
			float d_same = edge16(m_same, wx, wy, dx, dy, tpp);
			d_rim = edge16(m_rim, wx, wy, dx, dy, tpp);
			float d_land = edge16(m_land, wx, wy, dx, dy, tpp);
			float d_own = edge16(m_own, wx, wy, dx, dy, tpp);
			float d_sel = (selected_id != 0 && id == selected_id) ? edge16(m_sel, wx, wy, dx, dy, tpp) : 99.0;
			k_prov = cover(d_same, province_border_px);
			k_coast = cover(d_land, coast_px * 0.75);
			k_nat = cover(d_own, nation_border_px);
			k_sel = cover(d_sel, nation_border_px);
			prov_edge = k_prov > 0.0;
			coast = k_coast > 0.0;
			nation_edge = show_nation_borders && k_nat > 0.0;
			sel_edge = k_sel > 0.0;
		}
	}
	for (int i = 0; i < (smooth_px ? 0 : ndirs); i++) {
		int n2 = id_at(p + dirs[i] * nd);
		// high looks at each line's own width; lower settings share one sample
		int n1 = quality >= 2 ? id_at(p + dirs[i] * pd) : n2;
		int nc = quality >= 2 ? id_at(p + dirs[i] * cd) : n2;
		if (n1 != id) {
			if (n1 != 0 && id != 0) {
				prov_edge = true;
			}
		}
		if ((nc == 0) != (id == 0)) {
			coast = true;
		}
		if (id != 0 && n2 != 0 && n2 != id) {
			if (show_nation_borders && owner_of(n2) != own) {
				nation_edge = true;
			}
		}
		if (selected_id != 0 && id == selected_id && n2 != selected_id) {
			sel_edge = true;
		}
	}

	vec3 col;
	float st = quality == 0 ? 0.5 : strokes(p);
	int rings = quality == 0 ? 0 : (quality == 1 ? 2 : 3);
	int rdirs = quality >= 2 ? 8 : 4;   // the four straight directions first
	if (id == 0) {
		// distance to the nearest land, in rings of screen pixels
		float near = 99.0;
		float near_px = 99.0;
		if (has_field) {
			near_px = texture(field_tex, p / vec2(map_size)).b * 64.0 / tpp;
			near = near_px <= ripple_px.z ? near_px : 99.0;
		} else {
			for (int r = 0; r < rings; r++) {
				float rad = ripple_px[r];
				for (int i = 0; i < rdirs; i++) {
					if (near > 90.0 && id_at(p + dirs[i] * rad * tpp) != 0) {
						near = rad;
					}
				}
			}
		}
		float shallow = near < 90.0 ? 1.0 - near / (ripple_px.z * 1.4) : 0.0;
		if (has_terrain) {
			col = texture(terrain_tex, p / vec2(map_size)).rgb;
			// a lighter, slightly greyed sea, as on a printed atlas
			col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))) * vec3(0.86, 1.0, 1.12), 0.18);
			col = col * 1.16 + vec3(0.02, 0.035, 0.05);
			col = mix(col, col * 1.18, shallow * 0.35);
			if (coast) {
				col = mix(col, vec3(0.80, 0.86, 0.80), 0.35);
			}
			if (animate_water && quality > 0) {
				float g = vnoise(p * 0.035 + vec2(TIME * 0.6, TIME * 0.25)) * vnoise(p * 0.05 - vec2(TIME * 0.3, -TIME * 0.4));
				col += vec3(0.55, 0.65, 0.70) * smoothstep(0.42, 0.62, g) * 0.10 * (1.0 - shallow * 0.5);
			}
			col = mix(col, col * (0.90 + 0.20 * st), paint);
		} else {
			col = mix(sea_color.rgb, shallow_color.rgb, shallow * 0.8);
			if (coast) {
				col = shallow_color.rgb * 1.1;
			}
			col = mix(col, col * (0.78 + 0.44 * st), paint);
		}
		// engraved ripple lines that follow the coast, like an old chart
		float ring_at = 0.0;
		if (has_field) {
			for (int r = 0; r < rings; r++) {
				float w = 1.0 - smoothstep(0.35, 0.95, abs(near_px - ripple_px[r]));
				ring_at = max(ring_at, w * (1.0 - float(r) * 0.28));
			}
		}
		for (int r = 0; r < (has_field ? 0 : rings); r++) {
			float rad = ripple_px[r];
			float inside = 0.0;
			float outside = 0.0;
			for (int i = 0; i < 4; i++) {
				inside += id_at(p + dirs[i] * (rad - 0.7) * tpp) != 0 ? 1.0 : 0.0;
				outside += id_at(p + dirs[i] * (rad + 0.7) * tpp) != 0 ? 1.0 : 0.0;
			}
			if (inside == 0.0 && outside > 0.0) {
				ring_at = 1.0 - float(r) * 0.28;
			}
		}
		col = mix(col, coast_color.rgb * 1.6, ring_at * (has_terrain ? 0.18 : 0.45) * paint);
	} else {
		vec3 ncol = lookup(color_lookup, id).rgb;
		bool near_other = false;
		vec4 fld = has_field ? texture(field_tex, p / vec2(map_size)) : vec4(1.0);
		if (show_nation_borders && has_field) {
			// half-size bake: never thinner than about one and a half texels
			near_other = fld.r * 64.0 < max(border_wash_px * tpp, 1.6);
		} else if (show_nation_borders && quality == 0) {
			near_other = nation_edge;
		} else if (show_nation_borders) {
			for (int i = 0; i < rdirs; i++) {
				int nw = id_at(p + dirs[i] * border_wash_px * tpp);
				if (nw != 0 && nw != id && owner_of(nw) != own) {
					near_other = true;
				}
			}
		}
		if (has_terrain && map_style != 1) {
			vec3 land = texture(terrain_tex, p / vec2(map_size)).rgb;
			// soften the relief: blend toward a blurrier level of the same picture
			vec3 soft = textureLod(terrain_tex, p / vec2(map_size), 3.5).rgb;
			if (has_ground) {
				// painted ground, lit by the relief: hills keep their light and shadow
				vec3 g = ground_at(p, id, soft);
				float lr = dot(land, vec3(0.299, 0.587, 0.114));
				float lb = dot(textureLod(terrain_tex, p / vec2(map_size), 5.5).rgb, vec3(0.299, 0.587, 0.114));
				float shade = clamp(lr / max(lb, 0.05), 0.72, 1.3);
				land = mix(mix(land, soft, relief_soften), g * shade, ground_mix);
			} else {
				land = mix(land, soft, relief_soften);
			}
			float ll = dot(land, vec3(0.299, 0.587, 0.114));
			land = mix(land, vec3(ll) * vec3(1.07, 1.0, 0.84), grade_desat);
			land = mix(vec3(0.46, 0.43, 0.34), land, 1.0 - grade_soft);
			land *= mix(1.0, 0.92 + 0.14 * st, paint);
			col = land;
			if (map_style == 0) {
				// the nation's colour as a thin glaze, strong only along its border
				// a painted map: the land shows through, a nation is a faint glaze and a coloured edge
				if (own > 0) {
					// a richer pigment so neighbours read apart: a little more saturation
					float nl = dot(ncol, vec3(0.299, 0.587, 0.114));
					vec3 rich = clamp(mix(vec3(nl), ncol, 1.3), 0.0, 1.0);
					col = mix(land, land * 0.5 + rich * 0.62, realm_tint);
					if (near_other) {
						col = mix(col, rich * 1.02, 0.58);
					}
				}
			}
		} else {
			col = ncol;
			// pigment, not screen colour: pull toward the parchment ground
			float luma = dot(col, vec3(0.299, 0.587, 0.114));
			col = mix(col, vec3(luma), 0.22 * paint);
			col = mix(col, col * parchment.rgb * 1.35, 0.30 * paint);
			if (near_other) {
				col = mix(col, col * 0.62, 0.55);
			}
			// glaze: a varnish tint and uneven paint thickness
			col = mix(col, col * varnish.rgb * 1.55, 0.25 * paint);
			col *= mix(1.0, 0.86 + 0.24 * st, paint);
			if (has_terrain) {
				// keep the mountains readable under data colours
				vec3 land = texture(terrain_tex, p / vec2(map_size)).rgb;
				float l = dot(land, vec3(0.299, 0.587, 0.114));
				col *= 0.62 + 0.75 * l;
			}
		}
		vec4 ctrl = lookup(ctrl_lookup, id);
		if (ctrl.a > 0.5) {
			// held by someone else in war: a plain wash of the holder's colour.
			// (Hatching here covered whole fronts in busy stripes; the front
			// line drawn over the map already shows where the fighting is.)
			col = mix(col, ctrl.rgb, 0.30);
		}
		if (id == hovered_id) {
			col = mix(col, vec3(1.0), 0.18);
		}
		if (id == selected_id) {
			col = mix(col, select_color.rgb, 0.35);
		}
		float fade = 1.0 - smoothstep(province_border_fade_start, province_border_fade_end, tpp);
		if (prov_edge) {
			col = mix(col, province_border_color.rgb, k_prov * province_border_color.a * fade * (has_terrain && map_style != 1 ? 0.55 : 1.0));
		}
		if (nation_edge) {
			col = mix(col, nation_border_color.rgb, k_nat * nation_border_color.a);
		}
		if (coast) {
			col = mix(col, coast_color.rgb, k_coast * (has_terrain ? 0.45 : 0.75));
		}
		if (player_owner > 0 && own == player_owner && k_nat * (nation_edge ? 1.0 : 0.0) < 0.99 && k_coast * (coast ? 1.0 : 0.0) < 0.99) {
			bool rim = false;
			// zoomed out the bake is fine enough; close up, look at the neighbours
			if (smooth_px && gilt_px * tpp < 1.6) {
				rim = d_rim < gilt_px;
			} else if (has_field && gilt_px * tpp > 2.0) {
				rim = min(fld.r, fld.b) * 64.0 < gilt_px * tpp;
			} else {
				for (int i = 0; i < 4; i++) {
					int ng = id_at(p + dirs[i] * gilt_px * tpp);
					if (ng == 0 || owner_of(ng) != own) {
						rim = true;
					}
				}
			}
			if (rim) {
				col = mix(col, gilt_color.rgb, 0.78);
			}
		}
		if (sel_edge) {
			col = mix(col, select_color.rgb, k_sel);
		}
	}
	if (animate_water && has_terrain && quality > 0) {
		col *= 1.0 - cloud_shadow * clouds(p);
	}
	col *= mix(1.0, 0.94 + 0.08 * weave(FRAGCOORD.xy), paint);
	COLOR = vec4(col, 1.0);
}
