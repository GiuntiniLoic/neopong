shader_type spatial;
// Unshaded radial ring shader for PunchCooldownUI (compatible with GL Compatibility).
// Fills clockwise from 12 o'clock as `progress` goes from 0.0 to 1.0.
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never;

uniform float progress : hint_range(0.0, 1.0) = 1.0;
uniform float inner_radius : hint_range(0.0, 1.0) = 0.68;
uniform float outer_radius : hint_range(0.0, 1.0) = 0.94;
uniform float edge_softness : hint_range(0.001, 0.15) = 0.03;
uniform vec4 fill_color : source_color = vec4(1.0, 0.85, 0.25, 0.95);
uniform vec4 bg_color : source_color = vec4(0.08, 0.08, 0.12, 0.55);

void fragment() {
	// Remap quad UV to [-1, 1] with +Y pointing up
	vec2 p = vec2((UV.x - 0.5) * 2.0, (0.5 - UV.y) * 2.0);
	float dist = length(p);
	float ring = smoothstep(outer_radius, outer_radius - edge_softness, dist)
			* smoothstep(inner_radius - edge_softness, inner_radius, dist);

	// Mirror X when viewed from the back so fill stays clockwise in VR
	float px = FRONT_FACING ? p.x : -p.x;
	float angle = atan(px, p.y);
	float t = angle < 0.0 ? (angle + TAU) / TAU : angle / TAU;

	float filled = (progress >= 0.999) ? 1.0 : ((progress <= 0.001) ? 0.0 : step(t, progress));
	vec4 col = mix(bg_color, fill_color, filled);

	ALBEDO = col.rgb;
	ALPHA = ring * col.a;
}
