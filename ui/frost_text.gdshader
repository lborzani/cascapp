// O nome Geada do Natal (`Cosmetics`, item `name_frost`) num `Label`: branco no
// alto das letras descendo para azul gelo, com um brilho que passa de tempos em
// tempos. O alfa do glifo continua o do texto.
shader_type canvas_item;

// Onde a linha do texto começa no `Label` e a altura dela, em px: quem põe é o
// `ProfileStyle.paint_name`.
uniform vec2 line = vec2(0.0, 30.0);

varying vec2 at;

void vertex() {
	at = VERTEX;
}

void fragment() {
	vec3 ice = mix(vec3(1.0), vec3(0.52, 0.83, 1.0), smoothstep(0.38, 0.78, (at.y - line.x) / line.y));
	// O mesmo passo do nome dos testadores: 160 px por segundo, a cada 5 s.
	float glint = exp(-pow((at.x - (mod(TIME, 5.0) * 160.0 - 60.0)) / 14.0, 2.0));
	COLOR.rgb = mix(ice, vec3(1.0), glint * 0.9);
}
