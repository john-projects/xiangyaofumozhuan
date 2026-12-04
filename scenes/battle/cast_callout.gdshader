shader_type canvas_item;
render_mode unshaded;

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float wave = sin(p.x * 10.0 - TIME * 6.0 + p.y * 4.0);
	float cap = max(abs(p.x) - 0.50, 0.0);
	float distance_to_rim = length(vec2(cap / 0.35, p.y / 0.52)) - 1.0;
	float body = 1.0 - smoothstep(-0.08, 0.09, distance_to_rim);
	float rim = 1.0 - smoothstep(0.01, 0.20, abs(distance_to_rim + wave * 0.06));
	float haze = 1.0 - smoothstep(0.03, 0.66, distance_to_rim + wave * 0.045);

	float ribbon_y = 0.58 + 0.10 * sin(p.x * 7.0 - TIME * 6.0);
	float ribbon = 1.0 - smoothstep(0.008, 0.047, abs(abs(p.y) - ribbon_y));
	ribbon *= (1.0 - smoothstep(0.66, 0.95, abs(p.x))) * (0.38 + 0.28 * wave);

	vec3 amber = vec3(1.0, 0.35, 0.045);
	vec3 gold = vec3(1.0, 0.73, 0.22);
	vec3 cream = vec3(1.0, 0.96, 0.71);
	float core = 1.0 - smoothstep(0.06, 0.56, abs(p.y));
	vec3 color = mix(amber, mix(gold, cream, core), body);
	color = mix(color, vec3(1.0, 0.88, 0.41), max(rim * 0.86, ribbon));
	float edge = 1.0 - smoothstep(0.86, 1.0, max(abs(p.x), abs(p.y)));
	float alpha = max(body, max(rim * 0.9, max(haze * 0.47, ribbon))) * edge;
	COLOR = vec4(color, alpha) * tint;
}
