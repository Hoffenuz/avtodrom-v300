shader_type spatial;
// A mirror's glass seen from the seat: sky above, road below, by the reflected ray.
render_mode unshaded, cull_back, shadows_disabled, ambient_light_disabled;

uniform vec3 light : source_color = vec3(1.0);

void fragment() {
	vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
	vec3 sky = mix(vec3(0.62, 0.72, 0.82), vec3(0.30, 0.46, 0.70), clamp(r.y * 2.0, 0.0, 1.0));
	vec3 road = mix(vec3(0.40, 0.42, 0.43), vec3(0.20, 0.21, 0.22), clamp(-r.y * 2.5, 0.0, 1.0));
	ALBEDO = mix(road, sky, smoothstep(-0.02, 0.02, r.y)) * light * 0.8;
}
