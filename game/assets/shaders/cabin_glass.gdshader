shader_type spatial;
// A window seen from inside: clear, with a faint sheen that grows at grazing
// angles and two soft reflections fixed in the world (they slide as the car turns).
render_mode unshaded, cull_back, shadows_disabled, depth_draw_never, ambient_light_disabled;

uniform vec3 light : source_color = vec3(1.0);

void fragment() {
	vec3 v = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
	float graze = pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0);
	float streak = smoothstep(0.80, 1.0, sin(v.x * 5.0 - v.z * 3.0 + v.y * 9.0));
	ALBEDO = mix(vec3(0.60, 0.70, 0.78), vec3(0.90, 0.95, 1.0), streak) * light;
	ALPHA = 0.025 + 0.16 * graze + 0.045 * streak;
}
