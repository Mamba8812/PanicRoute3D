shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 tile_color_a : source_color = vec4(0.53, 0.52, 0.50, 1.0);
uniform vec4 tile_color_b : source_color = vec4(0.47, 0.46, 0.44, 1.0);
uniform vec4 grout_color : source_color = vec4(0.22, 0.21, 0.21, 1.0);
uniform float tile_size = 0.9;
uniform float grout_width = 0.035;
uniform float tile_roughness = 0.58;
uniform float grout_roughness = 0.92;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = v_world_pos.xz / max(tile_size, 0.05);
	vec2 cell = floor(uv);
	vec2 f = fract(uv);

	float edge_x = min(f.x, 1.0 - f.x);
	float edge_y = min(f.y, 1.0 - f.y);
	float edge = min(edge_x, edge_y);
	float tile_mask = smoothstep(grout_width * 0.7, grout_width * 1.3, edge);

	float checker = mod(cell.x + cell.y, 2.0);
	float rand_var = (hash21(cell) - 0.5) * 0.045;
	vec3 base_tile = mix(tile_color_a.rgb, tile_color_b.rgb, checker) + vec3(rand_var);

	ALBEDO = mix(grout_color.rgb, clamp(base_tile, 0.0, 1.0), tile_mask);
	ROUGHNESS = mix(grout_roughness, tile_roughness, tile_mask);
	SPECULAR = mix(0.2, 0.52, tile_mask);
}
