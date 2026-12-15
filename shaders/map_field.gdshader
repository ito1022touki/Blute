// Bakes, at half the map's resolution, how far each spot is from the things
// the map shader draws soft effects around, so the map shader reads one texel
// a pixel instead of searching dozens of neighbours every frame.
//   r = distance to land of another owner (on land), in map texels / 64
//   b = distance to the coast: to sea on land, to land at sea, in texels / 64
// Baked again only when borders change (once a turn at most).
shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D id_map : filter_nearest, repeat_disable;
uniform sampler2D owner_lookup : filter_nearest, repeat_disable;
uniform ivec2 map_size = ivec2(8192, 3277);
uniform int lookup_width = 256;

const float MAXD = 64.0;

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

int owner_of(int id) {
	return decode_id(texelFetch(owner_lookup, ivec2(id % lookup_width, id / lookup_width), 0));
}

void fragment() {
	vec2 p = UV * vec2(map_size);
	int id = id_at(p);
	int own = id == 0 ? -1 : owner_of(id);
	vec2 dirs[8] = vec2[8](vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0),
			vec2(0.707, 0.707), vec2(-0.707, 0.707), vec2(0.707, -0.707), vec2(-0.707, -0.707));
	float radii[14] = float[14](1.0, 2.0, 3.0, 4.0, 6.0, 8.0, 11.0, 15.0, 20.0, 26.0, 33.0, 42.0, 52.0, 64.0);
	float d_other = MAXD;
	float d_coast = MAXD;
	bool land = id != 0;
	for (int r = 0; r < 14; r++) {
		if (d_coast < MAXD && (!land || d_other < MAXD)) {
			break;
		}
		float rad = radii[r];
		for (int i = 0; i < 8; i++) {
			int n = id_at(p + dirs[i] * rad);
			if (d_coast >= MAXD && (n == 0) == land) {
				d_coast = rad;
			}
			if (land && d_other >= MAXD && n != 0 && n != id && owner_of(n) != own) {
				d_other = rad;
			}
		}
	}
	COLOR = vec4(d_other / MAXD, 0.0, d_coast / MAXD, 1.0);
}
