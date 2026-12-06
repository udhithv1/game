class_name HammerVFX
extends Node3D

## Titan Hammer shockwave VFX
## Orange-gold ground slam: expanding ring, debris chunks, flash light, radial cracks.
## Auto-frees after 1.0 s.

func _ready() -> void:
	_build()
	await get_tree().create_timer(1.1).timeout
	if is_instance_valid(self):
		queue_free()


func _build() -> void:
	# ── 1. Flash omni-light ──────────────────────────────────────────
	var light := OmniLight3D.new()
	light.light_color   = Color(1.0, 0.65, 0.1)
	light.light_energy  = 14.0
	light.omni_range    = 7.0
	add_child(light)
	var tl := create_tween()
	tl.tween_property(light, "light_energy", 0.0, 0.5)

	# ── 2. Ground shockwave ring ─────────────────────────────────────
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius   = 0.3
	torus.outer_radius   = 0.55
	torus.rings          = 10
	torus.ring_segments  = 32
	ring.mesh = torus
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color              = Color(1.0, 0.6, 0.1, 0.9)
	rmat.emission_enabled          = true
	rmat.emission                  = Color(1.0, 0.6, 0.1)
	rmat.emission_energy_multiplier = 12.0
	rmat.shading_mode              = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency              = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = rmat
	ring.rotation_degrees  = Vector3(90, 0, 0)
	ring.position.y        = -0.85
	add_child(ring)
	var tw_ring := create_tween()
	tw_ring.tween_property(ring, "scale", Vector3(10, 10, 10), 0.55)
	tw_ring.parallel().tween_property(rmat, "emission_energy_multiplier", 0.0, 0.55)
	tw_ring.parallel().tween_property(rmat, "albedo_color:a", 0.0, 0.55)

	# ── 3. Second inner ring (slight delay, brighter) ────────────────
	var ring2 := MeshInstance3D.new()
	var torus2 := TorusMesh.new()
	torus2.inner_radius   = 0.2
	torus2.outer_radius   = 0.4
	torus2.rings          = 8
	torus2.ring_segments  = 24
	ring2.mesh = torus2
	var rmat2 := StandardMaterial3D.new()
	rmat2.albedo_color              = Color(1.0, 0.85, 0.3, 1.0)
	rmat2.emission_enabled          = true
	rmat2.emission                  = Color(1.0, 0.85, 0.3)
	rmat2.emission_energy_multiplier = 18.0
	rmat2.shading_mode              = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat2.transparency              = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring2.material_override = rmat2
	ring2.rotation_degrees  = Vector3(90, 0, 0)
	ring2.position.y        = -0.85
	add_child(ring2)
	var tw_ring2 := create_tween()
	tw_ring2.tween_interval(0.05)
	tw_ring2.tween_property(ring2, "scale", Vector3(6, 6, 6), 0.45)
	tw_ring2.parallel().tween_property(rmat2, "emission_energy_multiplier", 0.0, 0.45)
	tw_ring2.parallel().tween_property(rmat2, "albedo_color:a", 0.0, 0.45)

	# ── 4. Radial ground cracks (4 flat box fins) ────────────────────
	for i in 4:
		var crack := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.08, 0.04, 2.0)
		crack.mesh = box
		var cmat := StandardMaterial3D.new()
		cmat.albedo_color              = Color(0.9, 0.5, 0.1, 1.0)
		cmat.emission_enabled          = true
		cmat.emission                  = Color(0.9, 0.5, 0.1)
		cmat.emission_energy_multiplier = 5.0
		cmat.shading_mode              = BaseMaterial3D.SHADING_MODE_UNSHADED
		cmat.transparency              = BaseMaterial3D.TRANSPARENCY_ALPHA
		crack.material_override = cmat
		crack.position.y        = -0.84
		crack.rotation.y        = deg_to_rad(45.0 * i)
		add_child(crack)
		var tc := create_tween()
		tc.tween_property(crack, "scale", Vector3(1, 1, 3.5), 0.4)
		tc.parallel().tween_property(cmat, "emission_energy_multiplier", 0.0, 0.4)
		tc.parallel().tween_property(cmat, "albedo_color:a", 0.0, 0.5)

	# ── 5. Upward debris particles ───────────────────────────────────
	var particles := GPUParticles3D.new()
	var pmat := ParticleProcessMaterial.new()
	pmat.direction             = Vector3(0, 1, 0)
	pmat.spread                = 60.0
	pmat.initial_velocity_min  = 5.0
	pmat.initial_velocity_max  = 14.0
	pmat.gravity               = Vector3(0, -12, 0)
	pmat.scale_min             = 0.08
	pmat.scale_max             = 0.22
	pmat.color                 = Color(0.9, 0.55, 0.1, 1.0)
	particles.process_material  = pmat

	var quad := QuadMesh.new()
	quad.size = Vector2(0.2, 0.2)
	var qmat := StandardMaterial3D.new()
	qmat.albedo_color              = Color(1.0, 0.6, 0.15)
	qmat.emission_enabled          = true
	qmat.emission                  = Color(1.0, 0.6, 0.15)
	qmat.emission_energy_multiplier = 5.0
	qmat.billboard_mode            = BaseMaterial3D.BILLBOARD_ENABLED
	qmat.shading_mode              = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad.material = qmat
	particles.draw_pass_1 = quad
	particles.amount      = 55
	particles.lifetime    = 0.7
	particles.one_shot    = true
	particles.emitting    = true
	particles.position.y  = 0.0
	add_child(particles)

	# ── 6. Upward dust column ────────────────────────────────────────
	var dust := GPUParticles3D.new()
	var dmat := ParticleProcessMaterial.new()
	dmat.direction             = Vector3(0, 1, 0)
	dmat.spread                = 25.0
	dmat.initial_velocity_min  = 2.0
	dmat.initial_velocity_max  = 6.0
	dmat.gravity               = Vector3(0, -2, 0)
	dmat.scale_min             = 0.3
	dmat.scale_max             = 0.8
	dmat.color                 = Color(0.7, 0.55, 0.3, 0.6)
	dust.process_material       = dmat

	var dquad := QuadMesh.new()
	dquad.size = Vector2(0.5, 0.5)
	var dm := StandardMaterial3D.new()
	dm.albedo_color              = Color(0.75, 0.6, 0.35, 0.5)
	dm.billboard_mode            = BaseMaterial3D.BILLBOARD_ENABLED
	dm.shading_mode              = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency              = BaseMaterial3D.TRANSPARENCY_ALPHA
	dquad.material = dm
	dust.draw_pass_1 = dquad
	dust.amount      = 30
	dust.lifetime    = 0.9
	dust.one_shot    = true
	dust.emitting    = true
	add_child(dust)
