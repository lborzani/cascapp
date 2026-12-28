shader_type spatial;

// O kit do Metrópole: a cor vem dos vértices, em linear, como saiu do Blender.
// O `gl_compatibility` (celular e navegador) trata a cor de vértice como sRGB, e a
// moldura de madeira virava vinho. Aqui ela é convertida só lá.

void vertex() {
	if (OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(
			pow(COLOR.rgb, vec3(1.0 / 2.4)) * 1.055 - 0.055,
			COLOR.rgb * 12.92,
			lessThan(COLOR.rgb, vec3(0.0031308))
		);
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.75;
	SPECULAR = 0.25;
}
