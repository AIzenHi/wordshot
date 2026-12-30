shader_type canvas_item;
// WORD SHOT v2 — ultimate active overlay shader (canvas item, full-screen ColorRect).
// Used for LUNA's "星月时停": drifting starfield + soft violet nebula + crescent tint,
// plus a light tint edge for other heroes. Renders fine under SwiftShader.

uniform vec4 tint : source_color = vec4(0.66, 0.40, 1.0, 1.0);
uniform float intensity : hint_range(0.0, 1.5) = 0.8;
uniform float time = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float star_layer(vec2 uv, float scale, float speed, float seed) {
	vec2 g = floor(uv * scale);
	vec2 f = fract(uv * scale) - 0.5;
	float r = hash21(g + seed);
	float tw = 0.5 + 0.5 * sin(time * (1.5 + r * 3.0) + r * 40.0);
	vec2 off = vec2(hash21(g + seed + 3.1), hash21(g + seed + 7.7)) - 0.5;
	float d = length(f - off * 0.6);
	float star = smoothstep(0.055, 0.0, d) * step(0.93, r);
	return star * tw;
}

void fragment() {
	vec2 uv = UV;
	vec2 c = uv - 0.5;
	float r = length(c * vec2(1.0, 1.25));
	// sparse drifting starfields (parallax scroll) — subtle so the stage stays readable
	float s1 = star_layer(uv + vec2(time * 0.010, time * 0.005), 11.0, 1.0, 1.0);
	float s2 = star_layer(uv * 1.6 + vec2(-time * 0.016, time * 0.008), 19.0, 1.5, 17.0);
	float stars = clamp(s1 + s2 * 0.7, 0.0, 1.0);
	// violet nebula band + soft edge
	float neb = 0.5 + 0.5 * sin(uv.x * 4.0 + time * 0.35 + sin(uv.y * 3.0 - time * 0.25) * 1.1);
	float band = smoothstep(0.55, 0.0, abs(uv.y - 0.5 + sin(uv.x * 2.5 + time * 0.2) * 0.15));
	vec3 col = mix(tint.rgb * 0.25, tint.rgb, neb * 0.55);
	float edge = smoothstep(0.30, 0.78, r);
	// translucent center, darker violet rim
	float a = 0.05 + 0.10 * band + 0.05 * neb + edge * 0.30;
	col = mix(col, tint.rgb * 0.35, edge * 0.5);
	vec3 star_col = mix(vec3(1.0, 0.95, 0.78), vec3(0.90, 0.80, 1.0), 0.5);
	col = mix(col, star_col, clamp(stars * 0.9, 0.0, 1.0) * (0.35 + 0.65 * edge + 0.25 * band));
	a = clamp(a + stars * (0.35 + 0.5 * edge), 0.0, 0.85);
	COLOR = vec4(col * intensity, a * min(intensity, 1.0));
}
