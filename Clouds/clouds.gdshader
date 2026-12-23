shader_type spatial;
render_mode unshaded;

#define STEP_SIZE 0.01
#define NUM_LIGHT_STEPS 6
#define LIGHT_STEP_SIZE 0.05
#define MAX_LIGHT_DISTANCE 0.6

uniform sampler3D base_tex: repeat_disable;
uniform vec3 color_light: source_color;
uniform vec3 color_shadow: source_color;
uniform vec3 light_direction;

uniform sampler3D hole_texture: repeat_disable;
uniform sampler3D noise_texture: repeat_enable;

const vec3 BOX_MIN = vec3(-1.5, -0.15, -1.5);
const vec3 BOX_MAX = vec3(1.5, 0.15, 1.5);

vec2 intersect_box(vec3 origin, vec3 dir) {
	vec3 t1 = (BOX_MIN - origin) / dir;
	vec3 t2 = (BOX_MAX - origin) / dir;
	vec3 lo = min(t1, t2);
	vec3 hi = max(t1, t2);
	return vec2(max(lo.x, max(lo.y, lo.z)), min(hi.x, min(hi.y, hi.z)));
}

vec3 ray_marching(
	vec3 ray_origin,
	vec3 ray_direction,
	vec3 light_dir,
	float darkness,
	float transmittance,
	float light_absorb
	)
{
	float density = 0.0;
	float transmission = 0.0;
	float light_accumulation = 0.0;
	float final_light = 0.0;
	
	//ray entry and exit..................................
	float x_min = -1.5;
	float y_min = -0.15;
	float z_min = -1.5;
	float x_max = 1.5;
	float y_max = 0.15;
	float z_max = 1.5;
	
	vec3 xyz_min = vec3(x_min, y_min, z_min);
	vec3 t_xyz1 = (xyz_min - ray_origin) / ray_direction;
	vec3 xyz_max = vec3(x_max, y_max, z_max);
	vec3 t_xyz2 = (xyz_max - ray_origin) / ray_direction;
	
	vec3 t_xyz_enter = min(t_xyz1, t_xyz2);
	vec3 t_xyz_exit = max(t_xyz1, t_xyz2);
	
	float t_enter = max(t_xyz_enter.x, max(t_xyz_enter.y, t_xyz_enter.z));
	float t_exit = min(t_xyz_exit.x, min(t_xyz_exit.y, t_xyz_exit.z));
	
	//.......................................................
	
	for (float t_current = max(t_enter, 0); t_current < t_exit; t_current += STEP_SIZE)
	{
		ray_origin += (ray_direction * STEP_SIZE);
		vec3 sampled_position = ray_origin / 3.0;
		float sample_density = texture(noise_texture, sampled_position).r;
		float sample_mask = texture(hole_texture, sampled_position).r;
		density += sample_density * sample_mask;

		//vec3 light_ray_origin = sampled_position;
		light_accumulation = 0.0;
		
		float dist = clamp(intersect_box(sampled_position, light_dir).y, 0.0, MAX_LIGHT_DISTANCE);
		float light_step = dist / float(NUM_LIGHT_STEPS);
		for (int j = 0; j < NUM_LIGHT_STEPS; j++)
		{
			vec3 light_ray_origin = sampled_position + (light_dir * light_step) * (float(j) + 0.5);
			float light_density = texture(noise_texture, light_ray_origin).r;
			float light_mask = texture(hole_texture, light_ray_origin).r;
			light_accumulation += light_density * light_step; //* light_mask;
		}

		float light_transmission = exp(-light_accumulation);
		float shadow = darkness * light_transmission * (1.0 - darkness);
		final_light += density * transmittance * shadow;
		transmittance *= exp(-density * light_absorb);
	}

	transmission = exp(-density);

	return vec3(final_light, transmission, transmittance);
}

void vertex() {
	// Called for every vertex the material is visible on.
}

void fragment() {
	vec3 ray_origin_ws = (INV_VIEW_MATRIX * vec4(VERTEX.xyz, 1.0)).xyz;
	vec3 ray_direction = normalize(ray_origin_ws - CAMERA_POSITION_WORLD);

	const float darkness = 0.19;
	const float transmittance = 1.0;
	const float light_absorb = 0.3;

	vec3 render = ray_marching(
		ray_origin_ws,
		ray_direction,
		light_direction,
		darkness,
		transmittance,
		light_absorb
	);

	float gradient = clamp(render.x, 0.0, 1.0);
	vec3 albedo = mix(color_shadow, color_light, gradient);
	float alpha = (1.0 - render.y);

	ALBEDO = albedo;
	ALPHA = alpha;
}