shader_type canvas_item;
render_mode unshaded;

uniform vec4 ground_color : source_color = vec4(0.04, 0.12, 0.18, 1.0);
uniform vec4 band_color : source_color = vec4(0.30, 0.91, 0.76, 1.0);
uniform float band_center : hint_range(0.0, 1.0) = 0.5;
uniform float half_width : hint_range(0.01, 0.25) = 0.10;
uniform float feather : hint_range(0.001, 0.15) = 0.04;

void fragment() {
	float distance_from_band = abs(UV.x - band_center);
	float band = 1.0 - smoothstep(half_width, half_width + feather, distance_from_band);
	COLOR = mix(ground_color, band_color, band);
}
