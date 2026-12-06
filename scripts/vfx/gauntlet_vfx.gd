class_name GauntletVFX
extends Node3D

## Magnetic Gauntlets pull VFX
## Purple-magenta: arc lines radiating outward, flash, contracting ring.
## Auto-frees after 0.9 s.

func _ready() -> void:
	_build()
	await get_tree().create_timer(0.95).timeout
	if is_instance_valid(self):
		queue_free()


func _build() -> void:
	# ── 1. Flash omni-light ──────────────────────────────────────────
	var light := OmniLight3D.new()
	light.light_color   = Color(0.85, 0.2, 1.0)
	light.light_energy  = 10.0
	light.omni_range    = 8.0
	add_child(light)
	var tl := create_tween()
	tl.tween_property(light, "light_energy", 0.0, 0.5)

	# ── 2. Large contracting ring (pulls inward) ─────────────────────
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius   = 0.4
	torus.outer_radius   = 0.6
	torus.rings          = 10
	torus.ring_segments  = 32
	ring.mesh = torus
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color              = Color(0.8, 0.2, 1.0, 0.8)
	rmat.emission_enabled          = true
	rmat.emission                  = Color(0.8, 0.2, 1.0)
	rmat.emission_energy_multiplier = 10.0
	rmat.shading_mode              = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency              = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = rmat
	ring.rotation_degrees  = Vector3(90, 0, 0)
	ring.scale             = Vector3(7, 7, 7)
	ring.position.y        = 1.0
	add_child(ring)
	var tw_ring := create_tween()
	tw_ring.tween_property(ring, "scale", Vector3(0.5, 0.5, 0.5), 0.5)
	tw_ring.parallel().tween_property(rmat, "emission_energy_multiplier", 0.0, 0.5)
	tw_ring.parallel().tween_property(rmat, "albedo_color:a", 0.0, 0.5)

	# ── 3. 6 magnetic arc lines (thin cylinders radiating → contracting) ─
	for i in 6:
		var arc := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius     = 0.025
		cyl.bottom_radius  = 0.025
		cyl.height         = 2.5
		cyl.radial_segments = 4
		arc.mesh = cyl
		var amat := StandardMaterial3D.new()
		amat.albedo_color              = Color(0.9, 0.3, 1.0, 0.9)
		amat.emission_enabled          = true
		amat.emission                  = Color(0.9, 0.3, 1.0)
		amat.emission_energy_multiplier = 8.0
		amat.shading_mode              = BaseMaterial3D.SHADING_MODE_UNSHADED
		amat.transparency              = BaseMaterial3D.TRANSPARENCY_ALPHA
		arc.material_override = amat

		var angle := deg_to_rad(60.0 * i)
		var dist  := 2.5
		arc.position = Vector3(cos(angle) * dist, 1.0, sin(angle) * dist)
		arc.look_at(Vector3.ZERO, Vector3.UP)
		arc.rotate_object_local(Vector3.RIGHT, deg_to_rad(90))
		add_child(arc)

		var ta := create_tween()
		ta.tween_property(arc, "position",
			Vector3(cos(angle) * 0.3, 1.0, sin(angle) * 0.3), 0.45)
		ta.parallel().tween_property(amat, "emission_energy_multiplier", 0.0, 0.45)
		ta.parallel().tween_property(amat, "albedo_color:a", 0.0, 0.5)

	# ── 4. Central burst particles (pulled inward, then burst) ───────
	var particles := GPUParticles3D.new()
	var pmat := ParticleProcessMaterial.new()
	pmat.direction             = Vector3(0, 0.5, 0)
	pmat.spread                = 180.0
	pmat.initial_velocity_min  = 3.0
	pmat.initial_velocity_max  = 8.0
	pmat.gravity               = Vector3(0, 0, 0)
	pmat.scale_min             = 0.05
	pmat.scale_max             = 0.12
	pmat.color                 = Color(0.8, 0.2, 1.0, 1.0)
	particles.process_material  = pmat

	var quad := QuadMesh.new()
	quad.size = Vector2(0.12, 0.12)
	var qmat := StandardMaterial3D.new()
	qmat.albedo_color              = Color(0.85, 0.3, 1.0)
	qmat.emission_enabled          = true
	qmat.emission                  = Color(0.85, 0.3, 1.0)
	qmat.emission_energy_multiplier = 7.0
	qmat.billboard_mode            = BaseMaterial3D.BILLBOARD_ENABLED
	qmat.shading_mode              = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad.material = qmat
	particles.draw_pass_1 = quad
	particles.amount      = 42
	particles.lifetime    = 0.5
	particles.one_shot    = true
	particles.emitting    = true
	particles.position.y  = 1.0
	add_child(particles)

	# ── 5. Pulsing core sphere ───────────────────────────────────────
	var core := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius           = 0.25
	sphere.height           = 0.5
	sphere.radial_segments  = 8
	sphere.rings            = 4
	core.mesh = sphere
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color              = Color(0.9, 0.4, 1.0, 1.0)
	cmat.emission_enabled          = true
	cmat.emission                  = Color(0.9, 0.4, 1.0)
	cmat.emission_energy_multiplier = 15.0
	cmat.shading_mode              = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.transparency              = BaseMaterial3D.TRANSPARENCY_ALPHA
	core.material_override = cmat
	core.position.y        = 1.0
	add_child(core)
	var tc := create_tween()
	tc.tween_property(core, "scale", Vector3(3.0, 3.0, 3.0), 0.15)
	tc.tween_property(core, "scale", Vector3(0.0, 0.0, 0.0), 0.3)
	tc.parallel().tween_property(cmat, "emission_energy_multiplier", 0.0, 0.3)
