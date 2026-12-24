shader_type canvas_item;

// O avatar saindo da bolacha: embaixo ele é cortado pelo círculo dela; em cima,
// cabeça e mãos passam da borda.

uniform float radius = 0.4;

void fragment() {
	vec2 from_center = UV - vec2(0.5);
	float reach = length(from_center);
	float soft = fwidth(reach);
	if (from_center.y > 0.0) {
		COLOR.a *= 1.0 - smoothstep(radius - soft, radius + soft, reach);
	}
}
