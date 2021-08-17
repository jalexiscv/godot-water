shader_type canvas_item;

// Postproceso submarino (tinte, distorsion y desenfoque)
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;

uniform float screen_coverage : hint_range(0.0, 1.2) = 0.0;
uniform float waterline_tilt : hint_range(-0.5, 0.5) = 0.0;
uniform float depth_factor : hint_range(0.0, 1.0) = 0.0;
uniform float transition_height : hint_range(0.005, 0.08) = 0.025;
uniform vec3 water_tint : source_color = vec3(0.14, 0.48, 0.58);
uniform vec3 deep_tint : source_color = vec3(0.03, 0.16, 0.25);
uniform float blur_amount : hint_range(0.0, 3.0) = 1.4;
uniform float distortion_amount : hint_range(0.0, 0.015) = 0.0045;
uniform float effect_time = 0.0;

void fragment() {
	// UV.y = 0 arriba, UV.y = 1 abajo. La linea de agua sube desde abajo (1.0) hacia arriba (0.0)
	float water_y = 1.0 - screen_coverage + (SCREEN_UV.x - 0.5) * waterline_tilt;
	float under_mask = smoothstep(water_y - transition_height, water_y + transition_height, SCREEN_UV.y);

	if (under_mask <= 0.001) {
		COLOR = texture(screen_texture, SCREEN_UV);
	} else {
		// Distorsion suave de fluido
		vec2 wave_uv = SCREEN_UV;
		wave_uv.x += sin(SCREEN_UV.y * 28.0 + effect_time * 3.1) * distortion_amount * under_mask;
		wave_uv.y += cos(SCREEN_UV.x * 22.0 + effect_time * 2.5) * distortion_amount * 0.7 * under_mask;
		wave_uv = clamp(wave_uv, vec2(0.002), vec2(0.998));

		// Desenfoque multi-tap
		vec2 px = SCREEN_PIXEL_SIZE * blur_amount * (1.0 + depth_factor * 1.2);
		vec3 col = texture(screen_texture, wave_uv).rgb * 0.36;
		col += texture(screen_texture, clamp(wave_uv + vec2(px.x, px.y), vec2(0.001), vec2(0.999))).rgb * 0.16;
		col += texture(screen_texture, clamp(wave_uv + vec2(-px.x, px.y), vec2(0.001), vec2(0.999))).rgb * 0.16;
		col += texture(screen_texture, clamp(wave_uv + vec2(px.x, -px.y), vec2(0.001), vec2(0.999))).rgb * 0.16;
		col += texture(screen_texture, clamp(wave_uv + vec2(-px.x, -px.y), vec2(0.001), vec2(0.999))).rgb * 0.16;

		// Absorcion y niebla segun profundidad
		vec3 tint = mix(water_tint, deep_tint, depth_factor);
		vec3 tinted = mix(col * mix(vec3(1.0), tint * 1.5, 0.65), tint, 0.25 + depth_factor * 0.45);

		// Menisco brillante en la interfaz aire/agua
		float meniscus = exp(-pow((SCREEN_UV.y - water_y) / max(transition_height * 0.65, 0.004), 2.0));
		tinted += vec3(0.45, 0.75, 0.85) * meniscus * 0.25 * step(0.01, screen_coverage) * step(screen_coverage, 0.99);

		// Vineta submarina sutil
		float vig = length((SCREEN_UV - 0.5) * vec2(1.2, 1.0));
		tinted *= 1.0 - smoothstep(0.45, 0.95, vig) * (0.25 + depth_factor * 0.25);

		vec3 orig = texture(screen_texture, SCREEN_UV).rgb;
		COLOR = vec4(mix(orig, tinted, under_mask), 1.0);
	}
}
