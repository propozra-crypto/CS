class_name Grenade
extends RigidBody3D
## Граната: HE (осколочная), Flashbang (световая), Smoke (дымовая).
## Физика — RigidBody3D с отскоками; по истечении таймера — детонация.

var kind: String = "he"
var thrower: Player = null
var fuse: float = 2.2
var exploded: bool = false
var main: Node = null

var _mesh: MeshInstance3D


func setup(p_kind: String, p_thrower: Player, p_main: Node) -> void:
	kind = p_kind
	thrower = p_thrower
	main = p_main
	contact_monitor = true
	max_contacts_reported = 4
	collision_layer = 16
	collision_mask = 1 | 4 | 8
	_build_visual()


func _build_visual() -> void:
	_mesh = MeshInstance3D.new()
	var m := StandardMaterial3D.new()
	match kind:
		"he":
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.045
			cyl.bottom_radius = 0.045
			cyl.height = 0.11
			cyl.radial_segments = 12
			_mesh.mesh = cyl
			m.albedo_color = Color(0.25, 0.3, 0.18)
			m.roughness = 0.8
		"flash":
			var cyl2 := CylinderMesh.new()
			cyl2.top_radius = 0.04
			cyl2.bottom_radius = 0.04
			cyl2.height = 0.1
			cyl2.radial_segments = 12
			_mesh.mesh = cyl2
			m.albedo_color = Color(0.55, 0.55, 0.56)
			m.metallic = 0.4
			m.roughness = 0.4
		_:
			var cyl3 := CylinderMesh.new()
			cyl3.top_radius = 0.042
			cyl3.bottom_radius = 0.042
			cyl3.height = 0.11
			cyl3.radial_segments = 12
			_mesh.mesh = cyl3
			m.albedo_color = Color(0.3, 0.38, 0.26)
			m.roughness = 0.6
	_mesh.material_override = m
	add_child(_mesh)
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.06
	cs.shape = sphere
	add_child(cs)
	# метка для слежения
	fuse = 2.4 if kind != "smoke" else 2.0


func _physics_process(delta: float) -> void:
	if exploded:
		return
	fuse -= delta
	# пиканье HE перед взрывом
	if kind == "he" and fuse < 1.0 and int(fuse * 6.0) != int((fuse + delta) * 6.0):
		Sfx.play_at("beep", global_position, -6.0)
	if fuse <= 0.0:
		explode()


func explode() -> void:
	if exploded:
		return
	exploded = true
	var pos := global_position
	match kind:
		"he":
			_he_explode(pos)
		"flash":
			_flash_explode(pos)
		"smoke":
			_smoke_explode(pos)
	queue_free()


func _he_explode(pos: Vector3) -> void:
	Effects.explosion(get_parent(), pos)
	Sfx.play_at("explosion", pos, 4.0)
	_apply_damage(pos, 18.0, 98.0)
	# слышимость взрыва для ИИ
	_alert_bots(pos)


func _apply_damage(pos: Vector3, radius: float, max_dmg: float) -> void:
	for other in get_tree().get_nodes_in_group("players"):
		var o := other as Player
		if o == null or not o.alive:
			continue
		# проверка стен упрощённая: если нет прямой видимости — 40% урона
		var vis := true
		var q := PhysicsRayQueryParameters3D.create(pos, o.chest_position())
		q.collision_mask = 1
		q.exclude = [get_rid()]
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			vis = false
		var d := pos.distance_to(o.chest_position())
		if d > radius:
			continue
		var falloff := 1.0 - clampf(d / radius, 0.0, 1.0)
		var dmg := int(max_dmg * falloff * falloff)
		if not vis:
			dmg = int(dmg * 0.35)
		if dmg > 0:
			if thrower != null and o.team == thrower.team:
				continue  # без тимкилла
			var killer: Player = thrower if thrower != o else null
			o.take_damage(dmg, killer, "chest", "grenade_he")


func _flash_explode(pos: Vector3) -> void:
	Effects.flash_world(get_parent(), pos)
	Sfx.play_at("flashbang", pos, 5.0)
	for other in get_tree().get_nodes_in_group("players"):
		var o := other as Player
		if o == null or not o.alive:
			continue
		var d := pos.distance_to(o.eye_position())
		if d > 26.0:
			continue
		# смотрит ли на взрыв (реальный CS: яркость зависит от угла и дистанции)
		var to := (pos - o.eye_position()).normalized()
		var look := o.sight_dir()
		var dot := to.dot(look)
		var q := PhysicsRayQueryParameters3D.create(pos, o.eye_position())
		q.collision_mask = 1
		q.exclude = [get_rid()]
		var blocked := not get_world_3d().direct_space_state.intersect_ray(q).is_empty()
		var factor := 1.0
		if dot < 0.0:
			factor = 0.25
		else:
			factor = 0.45 + dot * 0.55
		if blocked:
			factor *= 0.35
		var blind_time := clampf(5.5 * factor * (1.0 - d / 30.0), 0.3, 5.5)
		if o.team == (thrower.team if thrower else "") and o != thrower:
			blind_time *= 0.6
		o.flash_blind = maxf(o.flash_blind, blind_time)
		if not o.is_bot:
			var hud := o.get_tree().get_first_node_in_group("hud")
			if hud:
				hud.flash_screen(blind_time, factor)
	_alert_bots(pos)


func _smoke_explode(pos: Vector3) -> void:
	var cloud := Effects.smoke_cloud(get_parent(), pos)
	if main:
		main.register_smoke(cloud)
	Sfx.play_at("explosion", pos, -8.0)
	_alert_bots(pos)


func _alert_bots(pos: Vector3) -> void:
	for other in get_tree().get_nodes_in_group("players"):
		var o := other as Player
		if o != null and o.is_bot and o.bot_ai:
			o.bot_ai.on_noise(pos, 1.0)
