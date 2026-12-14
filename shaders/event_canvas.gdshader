// Placeholder painting for event windows: a brushy sky over a dark land,
// tinted per event, until public-domain paintings are added.
shader_type canvas_item;

uniform float seed = 1.0;
uniform vec4 sky : source_color = vec4(0.62, 0.50, 0.33, 1.0);
uniform vec4 land : source_color = vec4(0.16, 0.12, 0.08, 1.0);
// When an ink scene is laid on top, the canvas is only a lit sky: no land of its own,
// brighter low down so the silhouettes stand out against it, like a lantern behind a screen.
uniform bool ink_mode = false;

float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 17.0) * 43758.5453); }
float n(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { return n(p) * 0.5 + n(p * 2.1) * 0.25 + n(p * 4.3) * 0.125 + n(p * 8.7) * 0.0625; }

void fragment() {
	vec2 uv = UV;
	if (ink_mode) {
		float cl = fbm(vec2(uv.x * 3.5, uv.y * 7.0) + seed);
		vec3 top = sky.rgb * 0.95;
		vec3 low = mix(sky.rgb, vec3(0.96, 0.86, 0.64), 0.6) * 1.12;
		vec3 c = mix(top, low, smoothstep(0.0, 0.78, uv.y)) * (0.9 + 0.2 * cl);
		float v = smoothstep(0.95, 0.3, length((uv - vec2(0.5, 0.55)) * vec2(1.0, 1.3)));
		c *= 0.72 + 0.28 * v;
		COLOR = vec4(c, 1.0);
	} else {
	float horizon = 0.62 + (fbm(vec2(uv.x * 3.0, seed)) - 0.5) * 0.18;
	float clouds = fbm(vec2(uv.x * 4.0, uv.y * 9.0) + seed);
	vec3 s = mix(sky.rgb * 1.15, sky.rgb * 0.55, uv.y / horizon) * (0.8 + 0.4 * clouds);
	vec3 g = land.rgb * (0.7 + 0.6 * fbm(vec2(uv.x * 14.0, uv.y * 3.0) + seed * 3.0));
	vec3 col = uv.y < horizon ? s : g;
	col = mix(col, col * smoothstep(0.0, 0.03, abs(uv.y - horizon)) , 0.3);
	float vig = smoothstep(0.85, 0.25, length(uv - vec2(0.5, 0.45)));
	col *= 0.45 + 0.55 * vig;
	COLOR = vec4(col, 1.0);
	}
}
