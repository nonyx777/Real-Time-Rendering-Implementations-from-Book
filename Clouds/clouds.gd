@tool
extends Node3D

@onready var directional_light: DirectionalLight3D = $DirectionalLight3D
@onready var volume_container: MeshInstance3D = $volume_container
var material: ShaderMaterial
var prev_light_direction: Vector3

# Compute shader related variables
const TEXTURE_WIDTH := 64
const TEXTURE_HEIGHT := 64
const TEXTURE_DEPTH := 64
const WORKGROUP_SIZE := 8

var rd: RenderingDevice
var write_texture_rid: RID
var read_texture_rid: RID
var display_texture_rid: RID
var display_texture: Texture3DRD
var hole_compute_shader: RID
var hole_compute_pipeline: RID
var blur_compute_shader: RID
var blur_compute_pipeline: RID
var hole_uniform_sets: Array[RID] = []
var blur_uniform_sets: Array[RID] = []
var params_buffer: RID

var init_gpu_tex_once: int = 0
var current_set: int = 1

var sphere_position: Vector3 = Vector3(0, 1, 0)
var sphere_speed: float = 0.4

func create_pingpong_textures() -> void:
	var read_write_format := RDTextureFormat.new()
	read_write_format.width = TEXTURE_WIDTH
	read_write_format.height = TEXTURE_HEIGHT
	read_write_format.depth = TEXTURE_DEPTH
	read_write_format.array_layers = 1
	read_write_format.mipmaps = 1
	read_write_format.texture_type = RenderingDevice.TEXTURE_TYPE_3D
	read_write_format.samples = RenderingDevice.TEXTURE_SAMPLES_1
	read_write_format.usage_bits = (
		RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
		| RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
		| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	)
	read_write_format.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT

	var view := RDTextureView.new()

	# Created on the global RenderingDevice, so rendering shaders can use it.
	write_texture_rid = rd.texture_create(read_write_format, view, [])
	read_texture_rid = rd.texture_create(read_write_format, view, [])
	
	# Display: sampling only plus copy-to.
	var display_format := RDTextureFormat.new()
	display_format.width = TEXTURE_WIDTH
	display_format.height = TEXTURE_HEIGHT
	display_format.depth = TEXTURE_DEPTH
	display_format.array_layers = 1
	display_format.mipmaps = 1
	display_format.texture_type = RenderingDevice.TEXTURE_TYPE_3D
	display_format.samples = RenderingDevice.TEXTURE_SAMPLES_1
	display_format.usage_bits = (
		RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
		)
	display_format.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT
	display_texture_rid = rd.texture_create(display_format, view, [])
	
	

func hole_create_set(p_read_texture_rd: RID, p_write_texture_rd: RID) -> RID:
	var read_texture_uniform := RDUniform.new()
	read_texture_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	read_texture_uniform.binding = 0
	read_texture_uniform.add_id(p_read_texture_rd)
	
	var write_texture_uniform := RDUniform.new()
	write_texture_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	write_texture_uniform.binding = 1
	write_texture_uniform.add_id(p_write_texture_rd)

	var params_uniform := RDUniform.new()
	params_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
	params_uniform.binding = 2
	params_uniform.add_id(params_buffer)
	
	return rd.uniform_set_create([read_texture_uniform, write_texture_uniform, params_uniform], hole_compute_shader, 0)

func blur_create_set(p_read_texture_rd: RID, p_write_texture_rd: RID) -> RID:
	var read_texture_uniform := RDUniform.new()
	read_texture_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	read_texture_uniform.binding = 0
	read_texture_uniform.add_id(p_read_texture_rd)
	
	var write_texture_uniform := RDUniform.new()
	write_texture_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	write_texture_uniform.binding = 1
	write_texture_uniform.add_id(p_write_texture_rd)
	
	return rd.uniform_set_create([read_texture_uniform, write_texture_uniform], blur_compute_shader, 0)

func create_compute_resources() -> void:
	var hole_shader_file: RDShaderFile = load("res://Clouds/compute_hole.glsl")
	hole_compute_shader = rd.shader_create_from_spirv(hole_shader_file.get_spirv())
	hole_compute_pipeline = rd.compute_pipeline_create(hole_compute_shader)
	
	var blur_shader_file: RDShaderFile = load("res://Clouds/compute_blur.glsl")
	blur_compute_shader = rd.shader_create_from_spirv(blur_shader_file.get_spirv())
	blur_compute_pipeline = rd.compute_pipeline_create(blur_compute_shader)
	
	# Small uniform buffer containing the sphere position.
	params_buffer = rd.uniform_buffer_create(16, PackedFloat32Array([sphere_position.x, sphere_position.y, sphere_position.z, 0.0]).to_byte_array())
	
	hole_uniform_sets.append(hole_create_set(read_texture_rid, write_texture_rid))
	hole_uniform_sets.append(hole_create_set(write_texture_rid, read_texture_rid))
	
	blur_uniform_sets.append(blur_create_set(write_texture_rid, read_texture_rid))
	blur_uniform_sets.append(blur_create_set(read_texture_rid, write_texture_rid))

func assign_texture_to_material() -> void:
	# Keep the wrapper alive for as long as the material can sample the RID.
	display_texture = Texture3DRD.new()
	display_texture.texture_rd_rid = display_texture_rid

	material.set_shader_parameter("hole_texture", display_texture)

func _ready() -> void:
	material = volume_container.get_active_material(0)

	rd = RenderingServer.get_rendering_device()

	if rd == null:
		push_error("Compute shaders require the Forward+ or Mobile renderer.")
		return

	create_pingpong_textures()
	create_compute_resources()
	assign_texture_to_material()

func _process(delta: float) -> void:
	var light_direction: Vector3 = directional_light.transform.basis.z
	if light_direction != prev_light_direction:
		material.set_shader_parameter("light_direction", light_direction)
	prev_light_direction = light_direction

	if rd == null:
		return

	rd.buffer_update(
		params_buffer,
		0,
		16,
		PackedFloat32Array([sphere_position.x, sphere_position.y, sphere_position.z, init_gpu_tex_once]).to_byte_array()
	)

	var compute_list := rd.compute_list_begin()
	
	rd.compute_list_bind_compute_pipeline(compute_list, hole_compute_pipeline)
	rd.compute_list_bind_uniform_set(compute_list, hole_uniform_sets[current_set], 0)
	rd.compute_list_dispatch(
		compute_list,
		ceili(TEXTURE_WIDTH / float(WORKGROUP_SIZE)),
		ceili(TEXTURE_HEIGHT / float(WORKGROUP_SIZE)),
		ceili(TEXTURE_DEPTH / float(WORKGROUP_SIZE))
	)
	rd.compute_list_add_barrier(compute_list)
	
	rd.compute_list_bind_compute_pipeline(compute_list, blur_compute_pipeline)
	rd.compute_list_bind_uniform_set(compute_list, blur_uniform_sets[current_set], 0)
	rd.compute_list_dispatch(
		compute_list,
		ceili(TEXTURE_WIDTH / float(WORKGROUP_SIZE)),
		ceili(TEXTURE_HEIGHT / float(WORKGROUP_SIZE)),
		ceili(TEXTURE_DEPTH / float(WORKGROUP_SIZE))
	)
	
	rd.compute_list_end()
	
	var result_rid: RID = write_texture_rid if current_set == 1 else read_texture_rid
	rd.texture_copy(
		result_rid,
		display_texture_rid,
		Vector3.ZERO,
		Vector3.ZERO,
		Vector3(TEXTURE_WIDTH, TEXTURE_HEIGHT, TEXTURE_DEPTH),
		0, 0, 0, 0
	)
	
	init_gpu_tex_once = 1
	current_set = 1 - current_set
	
	#sphere_position -= Vector3.UP * sphere_speed * delta

func _exit_tree() -> void:
	if rd == null:
		return

	# Detach the rendering-server wrapper before freeing its RenderingDevice RID.
	material.set_shader_parameter("hole_texture", null)
	display_texture.texture_rd_rid = RID()
	display_texture = null
	RenderingServer.force_sync()
	
	for i in range(blur_uniform_sets.size()):
		rd.free_rid(blur_uniform_sets[i])
	rd.free_rid(blur_compute_pipeline)
	rd.free_rid(blur_compute_shader)
	for i in range(hole_uniform_sets.size()):
		rd.free_rid(hole_uniform_sets[i])
	rd.free_rid(hole_compute_pipeline)
	rd.free_rid(hole_compute_shader)
	rd.free_rid(params_buffer)
	rd.free_rid(read_texture_rid)
	rd.free_rid(write_texture_rid)
	rd.free_rid(display_texture_rid)
