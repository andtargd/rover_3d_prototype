shader_type canvas_item;
// Отпечаток колеса на карте следов: полоса от прошлого места до нынешнего.
// UV.x - метры от середины колеса, цвет вершины: r - глубина в долях DEEP, g - половина ширины колеса, м,
// b - какой глубины след был сначала, если это песок; 0 - грязь, она держит отвесную стенку.
render_mode unshaded, blend_mix;

const float DEEP = 0.32;      // то же, что в furrows.gd
const float SLOPE = 0.67;     // тангенс 34 градусов: круче сухой песок не лежит
const float LUMP = 2.0;       // точек: такими кусками сползает край
const float SIZE = 512.0;     // карта следов лежит плиткой, и рваный край продолжается с другой её стороны

varying vec3 mark;
varying vec2 spot;

void vertex() {
	mark = COLOR.rgb;
	spot = VERTEX;
}

float grit(vec2 cell) {
	return fract(sin(dot(mod(cell, SIZE / LUMP), vec2(12.9, 78.2))) * 4375.5);
}

float ragged(vec2 at) {
	vec2 cell = floor(at);
	vec2 part = smoothstep(0.0, 1.0, at - cell);
	return mix(mix(grit(cell), grit(cell + vec2(1.0, 0.0)), part.x), mix(grit(cell + vec2(0.0, 1.0)), grit(cell + 1.0), part.x), part.y) - 0.5;
}

void fragment() {
	float away = abs(UV.x) - mark.y;
	if (mark.z > 0.0) {
		// Песок: откос шириной по первой глубине. Осыпаясь, след мельчает, но не сужается.
		float run = mark.z * DEEP / SLOPE;
		float bottom = -min(run * 0.45, mark.y * 0.8);
		float top = bottom + run;
		away += ragged(spot / LUMP) * (0.03 + run * 0.35);
		float wall = 1.0 - smoothstep(bottom, top, away);
		float rim = smoothstep(top - 0.06, top + 0.07, away) * (1.0 - smoothstep(top + 0.07, top + 0.24, away)) * min(mark.x * 1.3, 1.0);
		COLOR = vec4(mark.x * wall, rim, 0.0, 1.0 - smoothstep(top + 0.16, top + 0.26, away));
	} else {
		float wall = 1.0 - smoothstep(-0.05, 0.03, away);
		float rim = smoothstep(0.0, 0.07, away) * min(mark.x * 1.3, 1.0);
		COLOR = vec4(mark.x * wall, rim, 0.0, 1.0 - smoothstep(0.08, 0.2, away));
	}
}
