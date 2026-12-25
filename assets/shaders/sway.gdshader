shader_type canvas_item;
// Trees lean with the wind from their roots; the sheet is one row, so UV.y runs
// from the crown (0) to the ground (1).
uniform float strength = 5.0;
uniform float mist = 1.0;
varying vec2 wp;
void vertex() {
	vec2 w = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	float up = 1.0 - UV.y;
	float gust = sin(TIME * 0.55 + w.x * 0.0011 + w.y * 0.0017);
	VERTEX.x += up * (sin(TIME * 1.7 + w.x * 0.013 + w.y * 0.021) * 0.55 + gust) * strength;
	wp = w;
}
void fragment() {
	vec4 c = texture(TEXTURE, UV) * COLOR;
	COLOR = c;
}
