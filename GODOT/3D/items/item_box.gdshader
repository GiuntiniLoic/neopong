shader_type spatial;
// Translucent rainbow cube with bright edges (Mario Kart Wii item box look).
// Unshaded and simple so it stays cheap on the Quest (Compatibility renderer).
render_mode blend_mix, cull_disabled, depth_draw_never, unshaded, shadows_disabled;

uniform float half_size = 0.6;                              // half of the cube size, in meters
uniform float face_alpha : hint_range(0.0, 1.0) = 0.3;       // transparency of the faces
uniform float edge_width : hint_range(0.0, 0.5) = 0.12;      // width of the white edges (fraction)
uniform float rainbow_speed = 0.2;                           // color cycles per second

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

vec3 rainbow(float h) {
	return 0.5 + 0.5 * cos(6.28318 * (h + vec3(0.0, 0.33, 0.67)));
}

void fragment() {
	// On a face one coordinate equals 1; near an edge a second one gets close to 1 too
	vec3 a = abs(local_pos) / half_size;
	vec3 near_edge = smoothstep(vec3(1.0 - edge_width), vec3(1.0 - edge_width * 0.3), a);
	float edge = clamp(near_edge.x + near_edge.y + near_edge.z - 1.0, 0.0, 1.0);

	// Diagonal rainbow bands sliding over the cube
	float h = dot(local_pos, vec3(1.0)) / (half_size * 6.0) + TIME * rainbow_speed;
	float fresnel = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);

	ALBEDO = mix(rainbow(h), vec3(1.0), edge * 0.9);
	ALPHA = clamp(face_alpha + fresnel * 0.3 + edge, 0.0, 1.0);
}
