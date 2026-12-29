shader_type canvas_item;
// Отпечаток колеса на карте следов: полоса от прошлого места до нынешнего.
// UV.x - метры от середины колеса, цвет вершины: r - глубина в долях DEEP, g - половина ширины колеса, м.
render_mode unshaded, blend_mix;

varying vec2 mark;

void vertex() {
	mark = COLOR.rg;
}

void fragment() {
	float away = abs(UV.x) - mark.y;
	float wall = 1.0 - smoothstep(-0.05, 0.03, away);
	float rim = smoothstep(0.0, 0.07, away) * min(mark.x * 1.3, 1.0);
	COLOR = vec4(mark.x * wall, rim, 0.0, 1.0 - smoothstep(0.08, 0.2, away));
}
