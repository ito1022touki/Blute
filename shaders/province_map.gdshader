// Province map shader (HOI-style).
// id_map: province ID texture, id = R + G*256 + B*65536 (0 = water).
// color_lookup / owner_lookup: one texel per province id, laid out LOOKUP_WIDTH wide.
// The node draws a quad from x = -W to 2W in map texel units; x wraps around the world.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D id_map : filter_nearest, repeat_disable;
uniform sampler2D color_lookup : filter_nearest, repeat_disable;
uniform sampler2D owner_lookup : filter_nearest, repeat_disable;
uniform ivec2 map_size = ivec2(8192, 3277);
uniform int lookup_width = 256;

uniform int selected_id = 0;
uniform int hovered_id = 0;
uniform bool show_nation_borders = true;

uniform vec4 sea_color : source_color = vec4(0.20, 0.29, 0.36, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.33, 0.43, 0.47, 1.0);
uniform vec4 coast_color : source_color = vec4(0.16, 0.14, 0.11, 1.0);
uniform vec4 province_border_color : source_color = vec4(0.12, 0.10, 0.08, 0.45);
uniform vec4 nation_border_color : source_color = vec4(0.10, 0.07, 0.05, 0.95);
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
	for (int i = 0; i < 8; i++) {
		int n1 = id_at(p + dirs[i] * pd);
		if (n1 != id) {
			if (n1 != 0 && id != 0) {
				prov_edge = true;
			}
		}
		int nc = id_at(p + dirs[i] * cd);
		if ((nc == 0) != (id == 0)) {
			coast = true;
		}
		int n2 = id_at(p + dirs[i] * nd);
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
	if (id == 0) {
		col = coast ? shallow_color.rgb : sea_color.rgb;
	} else {
		col = lookup(color_lookup, id).rgb;
		col *= 0.97 + 0.03 * grain(p);
		if (id == hovered_id) {
			col = mix(col, vec3(1.0), 0.18);
		}
		if (id == selected_id) {
			col = mix(col, select_color.rgb, 0.35);
		}
		float fade = 1.0 - smoothstep(province_border_fade_start, province_border_fade_end, tpp);
		if (prov_edge) {
			col = mix(col, province_border_color.rgb, province_border_color.a * fade);
		}
		if (nation_edge) {
			col = mix(col, nation_border_color.rgb, nation_border_color.a);
		}
		if (coast) {
			col = mix(col, coast_color.rgb, 0.75);
		}
		if (sel_edge) {
			col = select_color.rgb;
		}
	}
	COLOR = vec4(col, 1.0);
}
