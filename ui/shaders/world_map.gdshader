shader_type canvas_item;

// The world map, drawn entirely here.
//
// Every region is the ground nearer to its own town than to any other, with the
// test run on a warped copy of the plane so borders wander the way borders do.
// The land is a continent that reaches out toward every town; past it is sea,
// with the shallows hatched in the manner of an old chart. Each region is tinted
// by whatever the map is currently showing — who holds it, what it believes,
// how angry it is — and the animated parts (unrest, calamities) run on the GPU
// so the phone does none of that work on its own time.

const int MAX_SITES = 16;

uniform int site_count = 0;
uniform vec2 sites[16];
uniform vec4 site_tint[16];
uniform float site_unrest[16];
uniform int selected_site = -1;

// The rectangle this is drawn on never moves: it covers the whole view, and the
// pan and zoom are handed in instead, so the land can never slide a frame
// behind the towns drawn over it. Anything outside the map is open sea.
uniform vec2 canvas_size = vec2(720.0, 1100.0);
uniform vec2 view_offset = vec2(0.0);
uniform float view_zoom = 1.0;
uniform vec2 map_size = vec2(1000.0, 1450.0);
uniform vec2 aspect = vec2(1.0, 1.45);
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec2 noise_shift = vec2(0.0);

uniform float tint_strength = 0.55;
uniform vec4 vellum : source_color = vec4(0.30, 0.26, 0.19, 1.0);
uniform vec4 vellum_light : source_color = vec4(0.42, 0.37, 0.28, 1.0);
uniform vec4 ink : source_color = vec4(0.09, 0.075, 0.055, 1.0);
uniform vec4 sea : source_color = vec4(0.055, 0.09, 0.12, 1.0);
uniform vec4 sea_light : source_color = vec4(0.12, 0.19, 0.24, 1.0);
uniform vec4 gold : source_color = vec4(0.83, 0.65, 0.28, 1.0);

// The world-wide calamity in progress, if any: 0 none, 1 drought, 2 plague,
// 3 fire, 4 monsters, 5 blessing. And the ones laid on a single region each.
uniform int fx_kind = 0;
uniform float fx_strength = 0.0;
uniform int site_fx_kind[16];
uniform float site_fx_strength[16];

float noise_at(vec2 uv) {
	return texture(noise_tex, uv + noise_shift).r;
}

// A calamity, drawn on the ground it is on. The colour of the ground is what the
// map is being asked — whose land, which faith, how angry — so a calamity is
// told in marks on it (cracks, spots, burning lines, shadow) and in light and
// dark, and leaves the hue alone. `closing` is where the wild comes in from.
// Two readings of the noise at scales and angles that never line up, so that
// marks scattered by it do not fall into rows.
float scattered(vec2 uv, float scale) {
	vec2 turned = mat2(vec2(0.819, 0.574), vec2(-0.574, 0.819)) * uv;
	return 0.5 * (noise_at(uv * scale) + noise_at(turned * scale * 0.73 + vec2(0.31, 0.17)));
}

vec3 struck(vec3 ground, int kind, float strength, vec2 map_uv, float closing) {
	if (kind == 1) {
		// Drought: bleached a little, and cracked.
		float lum = dot(ground, vec3(0.33));
		ground = mix(ground, vec3(lum) * vec3(1.1, 1.0, 0.86), strength * 0.16);
		float crack = abs(scattered(map_uv, 11.0) - 0.5);
		ground *= 1.0 + 0.22 * strength * (1.0 - smoothstep(0.014, 0.045, crack));
		ground = mix(ground, ink.rgb, (1.0 - smoothstep(0.003, 0.016, crack)) * strength * 0.8);
	} else if (kind == 2) {
		// Plague: a shadow that drifts, and sickly spots where it lies.
		float miasma = smoothstep(0.40, 0.72, noise_at(map_uv * 2.6 + vec2(TIME * 0.02, TIME * 0.013)));
		ground *= 1.0 - 0.42 * miasma * strength;
		float spot = scattered(map_uv + vec2(TIME * 0.0006, -TIME * 0.0004), 17.0);
		ground = mix(ground, vec3(0.56, 0.68, 0.26),
			smoothstep(0.585, 0.625, spot) * (0.35 + 0.65 * miasma) * strength * 0.6);
	} else if (kind == 3) {
		// Fire: burning lines that crawl, scorched behind them, and sparks.
		float along = abs(noise_at(map_uv * 5.0 + vec2(TIME * 0.012, -TIME * 0.02)) - 0.5);
		float flick = 0.7 + 0.3 * sin(TIME * 7.0 + map_uv.x * 60.0);
		ground *= 1.0 - 0.38 * (1.0 - smoothstep(0.02, 0.12, along)) * strength;
		ground = mix(ground, vec3(1.0, 0.52, 0.14),
			(1.0 - smoothstep(0.004, 0.026, along)) * strength * 0.9 * flick);
		float spark = noise_at(map_uv * 40.0 + vec2(TIME * 0.03, -TIME * 0.12));
		ground += vec3(1.0, 0.6, 0.2) * smoothstep(0.80, 0.92, spark) * strength * 0.8;
	} else if (kind == 4) {
		// Monsters: the dark closes in from the edges.
		float wild = clamp(closing + 0.7 * (noise_at(map_uv * 4.0 + vec2(TIME * 0.03)) - 0.5), 0.0, 1.0);
		float pulse = 0.8 + 0.2 * sin(TIME * 3.1);
		ground = mix(ground, vec3(0.10, 0.02, 0.03), wild * strength * 0.72 * pulse);
	} else if (kind == 5) {
		// Blessing: gold catches the light here and there.
		float glint = scattered(map_uv + vec2(sin(TIME * 0.4) * 0.0008, TIME * 0.0006), 29.0);
		ground += gold.rgb * smoothstep(0.615, 0.67, glint) * strength * (0.5 + 0.2 * sin(TIME * 1.7 + map_uv.y * 30.0));
		ground *= 1.0 + 0.12 * strength;
	}
	return ground;
}

vec3 colour_of(int kind) {
	if (kind == 1) { return vec3(0.86, 0.70, 0.42); }
	if (kind == 2) { return vec3(0.56, 0.68, 0.26); }
	if (kind == 3) { return vec3(1.0, 0.50, 0.14); }
	if (kind == 4) { return vec3(0.72, 0.16, 0.16); }
	return gold.rgb;
}

void fragment() {
	vec2 world = (UV * canvas_size - view_offset) / view_zoom;
	vec2 map_uv = world / map_size;
	vec2 p = map_uv * aspect;

	// Warp the plane so borders and coasts wander instead of running straight.
	vec2 warp = vec2(noise_at(map_uv * 1.7) - 0.5, noise_at(map_uv * 1.7 + vec2(0.37, 0.61)) - 0.5);
	vec2 q = p + warp * 0.16;

	float d1 = 1e5;
	float d2 = 1e5;
	int nearest = -1;
	for (int i = 0; i < MAX_SITES; i++) {
		if (i >= site_count) {
			break;
		}
		float d = distance(q, sites[i] * aspect);
		if (d < d1) {
			d2 = d1;
			d1 = d;
			nearest = i;
		} else if (d < d2) {
			d2 = d;
		}
	}

	// The continent: one body over the middle of the map reaching out toward
	// every town, with a coast roughened by noise.
	vec2 centred = (map_uv - vec2(0.5)) * vec2(1.55, 1.32);
	float body = 1.0 - length(centred);
	float reach = 1.0 - d1 / 0.45;
	// Two scales of roughness: a slow one that shapes bays and headlands, and a
	// faint quick one for the crinkle of the shore. Too much of the quick one
	// and the land breaks into gravel.
	float shape = noise_at(map_uv * 1.6 + vec2(0.11, 0.9)) - 0.5;
	float crinkle = noise_at(map_uv * 5.0 + vec2(0.7, 0.2)) - 0.5;
	float field = max(body, reach) + shape * 0.30 + crinkle * 0.06;
	float coast = 0.5;
	float land = smoothstep(coast - 0.012, coast + 0.012, field);

	// --- the sea: dark water, the shallows hatched in rings off the coast.
	float grain = noise_at(map_uv * 9.0);
	vec3 water = mix(sea.rgb, sea_light.rgb, smoothstep(0.1, 0.5, field) * 0.85);
	water *= 0.9 + grain * 0.2;
	float shallows = smoothstep(0.1, 0.48, field);
	float rings = abs(fract(field * 14.0 - TIME * 0.04) - 0.5);
	water = mix(water, sea_light.rgb * 1.25, (1.0 - smoothstep(0.0, 0.06, rings)) * shallows * 0.35);

	// --- the land: vellum, darker at the edges of each region like an old map
	// coloured by hand, tinted by whatever the map is showing.
	float paper = noise_at(map_uv * 6.0) * 0.6 + noise_at(map_uv * 22.0) * 0.4;
	vec3 ground = mix(vellum.rgb, vellum_light.rgb, paper);
	float edge = d2 - d1;
	vec4 tint = nearest >= 0 ? site_tint[nearest] : vec4(0.0);
	ground = mix(ground, tint.rgb * (0.75 + paper * 0.35), tint.a * tint_strength);
	ground *= mix(0.72, 1.0, smoothstep(0.0, 0.11, edge));

	// Unrest smoulders: a red cast that breathes, and embers that rise.
	float unrest = nearest >= 0 ? site_unrest[nearest] : 0.0;
	if (unrest > 0.05) {
		float breath = 0.55 + 0.45 * sin(TIME * 2.4 + float(nearest) * 1.7);
		vec3 heat = vec3(0.78, 0.25, 0.16);
		ground = mix(ground, heat, unrest * 0.18 * breath);
		float ember = noise_at(map_uv * 30.0 + vec2(0.0, TIME * 0.05));
		ground += heat * smoothstep(0.82, 0.95, ember) * unrest * 0.8 * breath;
	}

	// The chosen region is lit, as if the lamp had been brought over to it.
	if (nearest == selected_site && selected_site >= 0) {
		ground = mix(ground, ground * 1.35 + vec3(0.04, 0.03, 0.0), 0.65);
	}

	// Borders in ink, the selected one in gold.
	float border = 1.0 - smoothstep(0.004, 0.012, edge);
	vec3 border_ink = ink.rgb;
	ground = mix(ground, border_ink, border * 0.85);

	// --- calamities: one over the whole land, and one of its own on any region
	// the god has pointed at, which is also rimmed so its bounds can be seen.
	if (fx_kind != 0) {
		ground = struck(ground, fx_kind, fx_strength, map_uv, smoothstep(0.95, 0.35, field));
	}
	if (nearest >= 0 && site_fx_kind[nearest] != 0) {
		int kind = site_fx_kind[nearest];
		float strength = site_fx_strength[nearest];
		ground = struck(ground, kind, strength, map_uv, 1.0 - smoothstep(0.0, 0.15, edge));
		float rim = smoothstep(0.010, 0.016, edge) * (1.0 - smoothstep(0.022, 0.042, edge));
		ground = mix(ground, colour_of(kind), rim * strength * (0.62 + 0.18 * sin(TIME * 2.0)));
	}

	vec3 colour = mix(water, ground, land);

	// The coast, inked.
	float coastline = 1.0 - smoothstep(0.0, 0.02, abs(field - coast));
	colour = mix(colour, ink.rgb, coastline * 0.9);

	// A soft vignette, so the map reads as a sheet lying on the table.
	vec2 v = UV - vec2(0.5);
	colour *= 1.0 - dot(v, v) * 0.9;

	COLOR = vec4(colour, 1.0);
}
