class_name SpearVFX
extends Node3D

# Procedural Thunder Spear impact effect: blue sparks, expanding ring, flash light.
# Auto-frees itself after 0.6s.

func _ready() -> void:
	_build()
	await get_tree().create_timer(0.7).timeout
	if is_instance_valid(self):
		queue_free()


func _build() -> void:
	# --- 1. Spark particles (48 blue fragments radiating outward) ---
	var particles = GPUParticles3D.new()
	var mat = ParticleProcessMaterial.new()
	mat.direction = Vector3(0, 1, 0)
	mat.spread = 180.0
	mat.initial_velocity_min = 4.0
	mat.initial_velocity_max = 11.0
	mat.gravity = Vector3(0, -10, 0)
	mat.scale_min = 0.06
	mat.scale_max = 0.14
	mat.color = Color(0.35, 0.8, 1.0, 1.0)
	particles.process_material = mat

	var quad = QuadMesh.new()
	quad.size = Vector2(0.14, 0.14)
	var qmat = StandardMaterial3D.new()
	qmat.albedo_color = Color(0.4, 0.85, 1.0)
	qmat.emission_enabled = true
	qmat.emission = Color(0.4, 0.85, 1.0)
	qmat.emission_energy_multiplier = 6.0
	qmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad.material = qmat
	particles.draw_pass_1 = quad
	particles.amount = 48
	particles.lifetime = 0.5
	particles.one_shot = true
	particles.emitting = true
	add_child(particles)

	# --- 2. Flash light ---
	var light = OmniLight3D.new()
	light.light_color = Color(0.45, 0.8, 1.0)
	light.light_energy = 8.0
	light.omni_range = 5.0
	add_child(light)
	var t_light = create_tween()
	t_light.tween_property(light, "light_energy", 0.0, 0.35)

	# --- 3. Expanding ring on the ground ---
	var ring = MeshInstance3D.new()
	var torus = TorusMesh.new()
	torus.inner_radius = 0.4
	torus.outer_radius = 0.55
	torus.rings = 12
	torus.ring_segments = 32
	ring.mesh = torus
	var rmat = StandardMaterial3D.new()
	rmat.albedo_color = Color(0.4, 0.85, 1.0, 0.85)
	rmat.emission_enabled = true
	rmat.emission = Color(0.4, 0.85, 1.0)
	rmat.emission_energy_multiplier = 10.0
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = rmat
	ring.rotation_degrees = Vector3(90, 0, 0)
	ring.position.y = -0.8
	add_child(ring)

	var t_ring = create_tween()
	t_ring.tween_property(ring, "scale", Vector3(9, 9, 9), 0.35)
	t_ring.parallel().tween_property(rmat, "emission_energy_multiplier", 0.0, 0.35)
	t_ring.parallel().tween_property(rmat, "albedo_color:a", 0.0, 0.35)

	# --- 4. Small vertical bolt bolt (2 quick lightning streaks) ---
	for i in 2:
		var bolt = MeshInstance3D.new()
		var cyl = CylinderMesh.new()
		cyl.top_radius = 0.04
		cyl.bottom_radius = 0.04
		cyl.height = 2.2
		cyl.radial_segments = 4
		bolt.mesh = cyl
		var bmat = StandardMaterial3D.new()
		bmat.albedo_color = Color(0.5, 0.9, 1.0)
		bmat.emission_enabled = true
		bmat.emission = Color(0.5, 0.9, 1.0)
		bmat.emission_energy_multiplier = 8.0
		bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bolt.material_override = bmat
		bolt.position = Vector3(randf_range(-0.3, 0.3), 1.0, randf_range(-0.3, 0.3))
		bolt.rotation.z = randf_range(-0.3, 0.3)
		add_child(bolt)
		var t_bolt = create_tween()
		t_tween_bolt(t_bolt, bolt, bmat, 0.15 + i * 0.08)


func t_tween_bolt(tw: Tween, _bolt: MeshInstance3D, m: StandardMaterial3D, delay: float) -> void:
	tw.tween_interval(delay)
	tw.tween_property(m, "emission_energy_multiplier", 0.0, 0.15)
