shader_type spatial;
render_mode depth_test_disabled, skip_vertex_transform, unshaded, cull_disabled;

uniform vec4 color : source_color = vec4(0.85, 0.96, 1.0, 0.9);
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float inner_radius : hint_range(0.0, 1.5) = 0.32;
uniform float outer_radius : hint_range(0.1, 2.0) = 0.85;
uniform float line_count : hint_range(16.0, 256.0) = 72.0;
uniform float speed : hint_range(0.5, 20.0) = 8.0;

varying vec2 clip_pos;
varying vec2 eye_center;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	vec2 v = VERTEX.xy;
	float z = PROJECTION_MATRIX[2][2] < 0.0 ? 0.0 : 1.0;
	POSITION = vec4(v, z, 1.0);

	vec4 eye = PROJECTION_MATRIX * vec4(0.0, 0.0, 100.0, 1.0);
	eye_center = eye.xy / eye.w;
	clip_pos = v;
}

void fragment() {
	vec2 d = clip_pos - eye_center;
	float dist = length(d);
	float angle = atan(d.y, d.x);

	float sector_pos = (angle / TAU + 0.5) * line_count;
	float sector_id = floor(sector_pos);
	float sector_f = fract(sector_pos);

	float r1 = hash11(sector_id);
	float r2 = hash11(sector_id + 17.31);
	float anim_step = floor(TIME * speed + r1 * 10.0);
	float r_anim = hash11(sector_id * 1.37 + anim_step * 0.73);

	float radial_mask = smoothstep(inner_radius + r2 * 0.14, outer_radius, dist);
	float half_width = mix(0.08, 0.36, radial_mask) * (0.5 + 0.5 * r_anim);
	float line_shape = 1.0 - smoothstep(half_width * 0.35, half_width, abs(sector_f - 0.5));

	float active_line = step(0.42, r_anim);
	float streak = 0.65 + 0.35 * sin(dist * 18.0 - TIME * speed * 3.0 + r1 * TAU);

	float alpha = radial_mask * line_shape * active_line * streak * color.a * intensity;
	ALBEDO = color.rgb;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
