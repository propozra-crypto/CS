class_name Effects
extends RefCounted
## Effects — процедурные эффекты: трассеры пуль, попадания, дырки, кровь,
## дульное пламя, взрывы, дым. Все текстуры генерируются через ProcTextures.

const TEX := preload("res://scripts/proc_textures.gd")

static var _bulletholes: Array = []
static var _max_holes := 40


static func tracer(parent: Node3D, from: Vector3, to: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.86, 0.5, 0.9)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = false
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	im.surface_add_vertex(from)
	im.surface_add_vertex(to)
	im.surface_end()
	mi.mesh = im
	parent.add_child(mi)
	# MeshInstance3D не имеет свойства transparency — убираем трассер таймером.
	var tw := mi.create_tween()
	tw.tween_interval(0.05)
	tw.tween_callback(mi.queue_free)


static func impact(parent: Node3D, pos: Vector3, normal: Vector3, material_kind: String = "concrete") -> void:
	# Дырка от пули
	var hole := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.11, 0.11)
	hole.mesh = quad
	var m := StandardMaterial3D.new()
	m.albedo_texture = TEX.bullet_hole(32)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	hole.material_override = m
	hole.position = pos + normal * 0.012
	var up := Vector3.UP if absf(normal.dot(Vector3.UP)) < 0.95 else Vector3.FORWARD
	hole.basis = Basis.looking_at(-normal, up)
	parent.add_child(hole)
	_bullet_holes_append(hole)
	# Искры/пыль
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 8
	p.lifetime = 0.45
	p.mesh = QuadMesh.new()
	(p.mesh as QuadMesh).size = Vector2(0.06, 0.06)
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	match material_kind:
		"wood":
			pm.albedo_texture = TEX.speck(16)
			pm.albedo_color = Color(0.55, 0.4, 0.22)
		"sand":
			pm.albedo_texture = TEX.speck(16)
			pm.albedo_color = Color(0.8, 0.7, 0.5)
		_:
			pm.albedo_texture = TEX.speck(16)
			pm.albedo_color = Color(0.85, 0.82, 0.75)
	p.material_override = pm
	p.position = pos + normal * 0.05
	p.direction = normal
	p.spread = 55.0
	p.initial_velocity_min = 1.2
	p.initial_velocity_max = 3.4
	p.gravity = Vector3(0, -6, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.5
	p.color = Color(1, 1, 1, 0.9)
	parent.add_child(p)
	p.emitting = true
	var tw := p.create_tween()
	tw.tween_interval(1.0)
	tw.tween_callback(p.queue_free)
	# если накопилось много дырок — удаляем старые
	while _bulletholes.size() > _max_holes:
		var old: Node = _bulletholes.pop_front()
		if is_instance_valid(old):
			old.queue_free()


static func _bullet_holes_append(n: Node3D) -> void:
	_bulletholes.append(n)


static func blood(parent: Node3D, pos: Vector3, dir: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 12
	p.lifetime = 0.4
	p.mesh = QuadMesh.new()
	(p.mesh as QuadMesh).size = Vector2(0.07, 0.07)
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.albedo_texture = TEX.speck(16)
	pm.albedo_color = Color(0.55, 0.04, 0.03, 0.9)
	p.material_override = pm
	p.position = pos
	p.direction = dir
	p.spread = 40.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 4.0
	p.gravity = Vector3(0, -9.8, 0)
	p.emitting = true
	parent.add_child(p)
	var tw := p.create_tween()
	tw.tween_interval(1.0)
	tw.tween_callback(p.queue_free)


static func muzzle_flash(parent: Node3D, pos: Vector3, dir: Vector3, scale_k: float = 1.0) -> void:
	var mi := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.55, 0.55) * scale_k
	mi.mesh = quad
	var m := StandardMaterial3D.new()
	m.albedo_texture = TEX.muzzle_flash(64)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.no_depth_test = false
	mi.material_override = m
	mi.position = pos + dir * 0.1
	parent.add_child(mi)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.8, 0.45)
	l.light_energy = 2.4 * scale_k
	l.omni_range = 6.0
	l.omni_attenuation = 1.6
	l.position = pos + dir * 0.2
	parent.add_child(l)
	# MeshInstance3D не имеет modulate — гасим через альфу материала.
	m.albedo_color = Color(1, 1, 1, 1)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3(1.6, 1.6, 1.6), 0.05)
	tw.tween_callback(mi.queue_free)
	var tw2 := l.create_tween()
	tw2.tween_property(l, "light_energy", 0.0, 0.07)
	tw2.tween_callback(l.queue_free)


static func explosion(parent: Node3D, pos: Vector3) -> void:
	# Огненный шар
	var sphere := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 16
	sm.rings = 8
	sphere.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = TEX.muzzle_flash(64)
	m.albedo_color = Color(1.0, 0.62, 0.2, 0.9)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	sphere.material_override = m
	sphere.position = pos + Vector3(0, 0.6, 0)
	parent.add_child(sphere)
	var tw := sphere.create_tween()
	tw.tween_property(sphere, "scale", Vector3(4.5, 3.2, 4.5), 0.5)
	tw.parallel().tween_property(m, "albedo_color:a", 0.0, 0.5)
	tw.tween_callback(sphere.queue_free)
	# Частицы пыли и обломков
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 46
	p.lifetime = 1.6
	p.mesh = QuadMesh.new()
	(p.mesh as QuadMesh).size = Vector2(0.5, 0.5)
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.albedo_texture = TEX.smoke_puff(64)
	pm.albedo_color = Color(0.45, 0.4, 0.34, 0.75)
	p.material_override = pm
	p.position = pos + Vector3(0, 0.5, 0)
	p.spread = 90.0
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 11.0
	p.gravity = Vector3(0, -4.5, 0)
	p.damping_min = 1.0
	p.damping_max = 2.0
	p.scale_amount_min = 2.0
	p.scale_amount_max = 5.0
	p.emitting = true
	parent.add_child(p)
	var tw2 := p.create_tween()
	tw2.tween_interval(2.2)
	tw2.tween_callback(p.queue_free)
	# Вспышка света
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.6, 0.25)
	l.light_energy = 8.0
	l.omni_range = 16.0
	l.position = pos + Vector3(0, 1.0, 0)
	parent.add_child(l)
	var tw3 := l.create_tween()
	tw3.tween_property(l, "light_energy", 0.0, 0.45)
	tw3.tween_callback(l.queue_free)


static func smoke_cloud(parent: Node3D, pos: Vector3) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	parent.add_child(root)
	# Облако: несколько пересекающихся спрайтов/частиц
	var particles := GPUParticles3D.new()
	particles.amount = 64
	particles.lifetime = 6.0
	particles.local_coords = false
	particles.emitting = true
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.6
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.2
	pm.initial_velocity_max = 0.9
	pm.gravity = Vector3(0, 0.08, 0)
	pm.scale_min = 2.4
	pm.scale_max = 4.6
	pm.color = Color(0.88, 0.88, 0.86, 0.55)
	pm.particle_flag_align_y = false
	particles.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(1.4, 1.4)
	var sm2 := StandardMaterial3D.new()
	sm2.albedo_texture = TEX.smoke_puff(128)
	sm2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm2.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	sm2.albedo_color = Color(0.9, 0.9, 0.88, 0.5)
	quad.material = sm2
	particles.draw_pass_1 = quad
	root.add_child(particles)
	# Плотное ядро облака (показывается сразу)
	for i in 7:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(2.6, 2.6)
		mi.mesh = q
		var mm := StandardMaterial3D.new()
		mm.albedo_texture = TEX.smoke_puff(128)
		mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mm.albedo_color = Color(0.86, 0.87, 0.86, 0.62)
		mm.no_depth_test = false
		mi.material_override = mm
		var ang := TAU * float(i) / 7.0
		mi.position = Vector3(cos(ang) * 0.7, 0.9 + sin(ang * 2.0) * 0.7, sin(ang) * 0.7)
		root.add_child(mi)
		var tw := mi.create_tween()
		tw.tween_property(mi, "scale", Vector3(1.8, 1.8, 1.8), 0.8)
	# маркер для ИИ/видимости
	var marker := Node3D.new()
	marker.name = "SmokeVolume"
	root.add_child(marker)
	root.set_meta("smoke_radius", 2.6)
	root.set_meta("smoke_timer", 14.0)
	return root


static func flash_world(parent: Node3D, pos: Vector3) -> void:
	var l := OmniLight3D.new()
	l.light_color = Color(1, 1, 1)
	l.light_energy = 16.0
	l.omni_range = 24.0
	l.position = pos
	parent.add_child(l)
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	mi.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1, 1, 1, 0.95)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.35)
	tw.tween_callback(l.queue_free)
	var tw2 := mi.create_tween()
	tw2.tween_property(mi, "scale", Vector3(6, 6, 6), 0.25)
	tw2.parallel().tween_property(m, "albedo_color:a", 0.0, 0.3)
	tw2.tween_callback(mi.queue_free)
