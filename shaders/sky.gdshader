shader_type sky;

// WORD SHOT night sky: deep indigo-to-violet gradient, cyan/magenta horizon glow,
// hash-based star field and a soft glowing moon halo on the left.
uniform vec3 top_color : source_color = vec3(0.012, 0.016, 0.060);
uniform vec3 horizon_color : source_color = vec3(0.090, 0.035, 0.190);
uniform vec3 glow_color : source_color = vec3(0.500, 0.130, 0.680);
uniform vec3 glow2_color : source_color = vec3(0.100, 0.550, 0.780);
uniform float star_amount = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float h = clamp(dir.y, -1.0, 1.0);
	vec3 col = mix(horizon_color, top_color, smoothstep(0.0, 0.55, h));
	col += glow_color * exp(-abs(h) * 8.0) * 0.50;
	col += glow2_color * exp(-abs(h - 0.02) * 14.0) * 0.18 * smoothstep(-0.3, 0.3, dir.x);
	col = mix(vec3(0.006, 0.008, 0.022), col, smoothstep(-0.25, 0.0, h));
	if (h > 0.02) {
		vec2 sp = vec2(atan(dir.x, dir.z) * 38.0, asin(clamp(dir.y, -1.0, 1.0)) * 46.0);
		vec2 cell = floor(sp);
		vec2 f = fract(sp) - 0.5;
		float rnd = hash21(cell);
		vec2 off = vec2(hash21(cell + 3.1), hash21(cell + 7.7)) - 0.5;
		float d = length(f - off * 0.7);
		float star = smoothstep(0.20, 0.0, d) * step(0.86, rnd);
		float bright = 0.55 + 0.45 * hash21(cell + 11.0);
		col += vec3(0.76, 0.86, 1.0) * star * bright * 1.25 * star_amount * smoothstep(0.02, 0.18, h);
	}
	// Large soft moon on the front-left sky (the word gate sits front-centre).
	vec3 moon_dir = normalize(vec3(-0.36, 0.42, -0.83));
	float md = distance(dir, moon_dir);
	col += vec3(0.95, 0.88, 1.0) * smoothstep(0.105, 0.088, md) * 0.95;
	col += vec3(0.62, 0.52, 1.0) * exp(-md * 14.0) * 0.40;
	COLOR = col;
}
