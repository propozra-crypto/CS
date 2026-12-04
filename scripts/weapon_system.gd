class_name WeaponSystem
extends Node3D
## WeaponSystem — оружие от первого лица, стрельба с трассировкой, отдача,
## разброс, прострелы дерева, гранаты, нож, AWP-оптика.
## Оружие собирается из примитивов (металл/дерево/пластик) с реалистичными пропорциями.

const TEX := preload("res://scripts/proc_textures.gd")
const FD := preload("res://scripts/weapon_data.gd")

var player: Player

# Состояние текущего оружия
var current_id: String = "usp_s"
var ammo: Dictionary = {}         # id -> патроны в магазине
var reserve: Dictionary = {}      # id -> запас
var fire_cd: float = 0.0
var reloading: float = 0.0
var trigger_pressed: bool = false      # нажатие экранной кнопки Fire / бота
var desktop_trigger: bool = false      # ЛКМ на десктопе (не влияет на мобильную кнопку)
var aiming: bool = false
var recoil_index: int = 0
var last_shot_time: float = -10.0
var knife_timer: float = 0.0
var throwing: bool = false

# Визуал
var view_root: Node3D
var weapon_model: Node3D
var muzzle: Node3D
var models: Dictionary = {}
var flash_timer: float = 0.0
var sway_t: float = 0.0

# AWP зум
var zoom_level: int = 0   # 0 - нет, 1 - первый, 2 - двойной

signal ammo_updated(mag: int, res: int)
signal shot_fired(weapon_id: String)
signal shot_noise(pos: Vector3)


func _ready() -> void:
	_build_view_model()
	if player:
		if player.secondary != "":
			_add_weapon_ammo(player.secondary)
		_equip(player.secondary if player.secondary != "" else "knife")


func _build_view_model() -> void:
	view_root = Node3D.new()
	view_root.name = "ViewModel"
	# Оружие должно ехать вместе с камерой, иначе при повороте головы оно
	# остаётся висеть в мире (и на мобильном часто оказывается за кадром).
	# Камера существует только у локального игрока; ботам view-model не нужен.
	if player and not player.is_bot and player.camera:
		player.camera.add_child(view_root)
		view_root.position = Vector3.ZERO
	else:
		add_child(view_root)
	weapon_model = Node3D.new()
	weapon_model.name = "Gun"
	view_root.add_child(weapon_model)
	_build_knife_model()
	_build_pistol_model("usp_s")
	_build_pistol_model("glock")
	_build_pistol_model("deagle")
	_build_rifle_model("ak47")
	_build_rifle_model("m4a4")
	_build_sniper_model("awp")
	_build_grenade_model()
	for k in models.keys():
		(models[k] as Node3D).visible = false
	muzzle = Node3D.new()
	muzzle.name = "Muzzle"
	weapon_model.add_child(muzzle)


func _mat_metal(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = 0.82
	m.roughness = rough
	return m


func _mat_col(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


func _part(parent: Node3D, pos: Vector3, size: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _cyl_part(parent: Node3D, pos: Vector3, radius: float, height: float, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = height
	cyl.radial_segments = 12
	cyl.rings = 1
	mi.mesh = cyl
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _register(id: String, root: Node3D) -> void:
	root.visible = false
	weapon_model.add_child(root)
	models[id] = root


func _build_pistol_model(id: String) -> void:
	var root := Node3D.new()
	root.name = "M_" + id
	var black := _mat_metal(Color(0.14, 0.14, 0.15), 0.42)
	var slide := _mat_metal(Color(0.22, 0.22, 0.23), 0.36)
	var grip := _mat_col(Color(0.1, 0.1, 0.1), 0.85)
	var silver := _mat_metal(Color(0.62, 0.6, 0.55), 0.3)
	match id:
		"deagle":
			black = _mat_metal(Color(0.35, 0.33, 0.3), 0.3)
			slide = _mat_metal(Color(0.55, 0.5, 0.42), 0.25)
		"usp_s":
			silver = _mat_metal(Color(0.3, 0.3, 0.32), 0.4)
	# рамка
	_part(root, Vector3(0, 0, -0.09), Vector3(0.045, 0.05, 0.2), black)
	# затвор
	_part(root, Vector3(0, 0.038, -0.1), Vector3(0.043, 0.042, 0.22), slide)
	# ствол
	if id == "usp_s":
		_cyl_part(root, Vector3(0, 0.04, -0.29), 0.013, 0.16, silver, Vector3(PI * 0.5, 0, 0))
		# глушитель
		_cyl_part(root, Vector3(0, 0.04, -0.4), 0.024, 0.19, _mat_metal(Color(0.08, 0.08, 0.09), 0.65), Vector3(PI * 0.5, 0, 0))
		_cyl_part(root, Vector3(0, 0.04, -0.3), 0.026, 0.02, silver, Vector3(PI * 0.5, 0, 0))
	else:
		_cyl_part(root, Vector3(0, 0.038, -0.25), 0.012, 0.1, slide, Vector3(PI * 0.5, 0, 0))
	# рукоять
	var g := _part(root, Vector3(0, -0.1, 0.02), Vector3(0.042, 0.16, 0.075), grip, Vector3(0.28, 0, 0))
	# магазин
	_part(root, Vector3(0, -0.165, 0.045), Vector3(0.038, 0.05, 0.06), black, Vector3(0.28, 0, 0))
	# прицельные
	_part(root, Vector3(0, 0.063, -0.19), Vector3(0.006, 0.016, 0.01), black)
	_part(root, Vector3(0, 0.07, 0.0), Vector3(0.022, 0.01, 0.012), black)
	# курок
	_part(root, Vector3(0, 0.062, 0.02), Vector3(0.02, 0.02, 0.02), silver)
	root.position = Vector3(0.16, -0.16, -0.33)
	root.rotation = Vector3(0.02, 0.04, 0.0)
	_register(id, root)
	if id == "usp_s":
		var mz := Marker3D.new()
		mz.position = Vector3(0, 0.04, -0.5)
		root.add_child(mz)
	elif id == "deagle":
		var mz2 := Marker3D.new()
		mz2.position = Vector3(0, 0.038, -0.31)
		root.add_child(mz2)
	else:
		var mz3 := Marker3D.new()
		mz3.position = Vector3(0, 0.038, -0.31)
		root.add_child(mz3)


func _build_rifle_model(id: String) -> void:
	var root := Node3D.new()
	root.name = "M_" + id
	var metal := _mat_metal(Color(0.2, 0.2, 0.21), 0.42)
	var dark_metal := _mat_metal(Color(0.12, 0.12, 0.13), 0.5)
	var wood := _mat_col(Color(0.38, 0.24, 0.12), 0.72)
	var polymer := _mat_col(Color(0.13, 0.13, 0.13), 0.78)
	if id == "ak47":
		# ствольная коробка
		_part(root, Vector3(0, 0, -0.05), Vector3(0.05, 0.07, 0.36), dark_metal)
		# деревянное цевьё
		_part(root, Vector3(0, -0.01, -0.34), Vector3(0.05, 0.06, 0.24), wood)
		# газовая трубка
		_cyl_part(root, Vector3(0, 0.055, -0.3), 0.016, 0.36, dark_metal, Vector3(PI * 0.5, 0, 0))
		# ствол
		_cyl_part(root, Vector3(0, 0.03, -0.55), 0.011, 0.3, metal, Vector3(PI * 0.5, 0, 0))
		# дульный тормоз
		_cyl_part(root, Vector3(0, 0.03, -0.71), 0.019, 0.07, dark_metal, Vector3(PI * 0.5, 0, 0))
		# магазин с изгибом
		_part(root, Vector3(0, -0.14, -0.13), Vector3(0.042, 0.2, 0.07), dark_metal, Vector3(-0.32, 0, 0))
		_part(root, Vector3(0, -0.25, -0.1), Vector3(0.04, 0.08, 0.06), dark_metal, Vector3(-0.6, 0, 0))
		# приклад
		_part(root, Vector3(0, -0.01, 0.29), Vector3(0.045, 0.07, 0.3), wood)
		_part(root, Vector3(0, -0.06, 0.22), Vector3(0.04, 0.2, 0.09), wood, Vector3(0.4, 0, 0))
		# пистолетная рукоять
		_part(root, Vector3(0, -0.1, 0.08), Vector3(0.036, 0.14, 0.05), dark_metal, Vector3(0.3, 0, 0))
		# мушка и целик
		_part(root, Vector3(0, 0.05, -0.66), Vector3(0.008, 0.03, 0.012), dark_metal)
		_part(root, Vector3(0, 0.06, -0.24), Vector3(0.03, 0.014, 0.014), dark_metal)
	else:
		# M4A4 — чёрный, с фурнитурой
		_part(root, Vector3(0, 0, -0.04), Vector3(0.05, 0.075, 0.38), polymer)
		_part(root, Vector3(0, -0.008, -0.33), Vector3(0.052, 0.062, 0.26), polymer)
		_cyl_part(root, Vector3(0, 0.03, -0.56), 0.011, 0.28, metal, Vector3(PI * 0.5, 0, 0))
		_cyl_part(root, Vector3(0, 0.03, -0.72), 0.015, 0.06, dark_metal, Vector3(PI * 0.5, 0, 0))
		_part(root, Vector3(0, 0.055, -0.3), Vector3(0.03, 0.02, 0.4), dark_metal)
		_part(root, Vector3(0, -0.14, -0.13), Vector3(0.042, 0.19, 0.065), dark_metal, Vector3(-0.15, 0, 0))
		_part(root, Vector3(0, -0.01, 0.3), Vector3(0.047, 0.07, 0.3), polymer)
		_part(root, Vector3(0, -0.1, 0.08), Vector3(0.036, 0.13, 0.05), polymer, Vector3(0.3, 0, 0))
		_part(root, Vector3(0, 0.055, -0.62), Vector3(0.03, 0.03, 0.06), dark_metal)
		_part(root, Vector3(0, 0.06, -0.24), Vector3(0.03, 0.014, 0.014), dark_metal)
		# планка
		_cyl_part(root, Vector3(0, 0.058, -0.25), 0.008, 0.34, dark_metal, Vector3(PI * 0.5, 0, 0))
	root.position = Vector3(0.15, -0.19, -0.3)
	root.rotation = Vector3(0.0, 0.03, 0.0)
	_register(id, root)
	var mz := Marker3D.new()
	mz.position = Vector3(0, 0.03, -0.76)
	root.add_child(mz)


func _build_sniper_model(id: String) -> void:
	var root := Node3D.new()
	root.name = "M_" + id
	var metal := _mat_metal(Color(0.18, 0.18, 0.19), 0.35)
	var dark := _mat_metal(Color(0.1, 0.1, 0.11), 0.45)
	var scope_mat := _mat_metal(Color(0.12, 0.14, 0.15), 0.22)
	var stock := _mat_col(Color(0.16, 0.2, 0.24), 0.6)
	# Корпус и ложа
	_part(root, Vector3(0, 0, -0.08), Vector3(0.05, 0.08, 0.44), stock)
	_part(root, Vector3(0, -0.03, -0.36), Vector3(0.05, 0.05, 0.28), dark)
	# длинный ствол
	_cyl_part(root, Vector3(0, 0.03, -0.7), 0.012, 0.5, metal, Vector3(PI * 0.5, 0, 0))
	_cyl_part(root, Vector3(0, 0.03, -0.97), 0.016, 0.08, dark, Vector3(PI * 0.5, 0, 0))
	# дульный тормоз-компенсатор
	_part(root, Vector3(0, 0.03, -1.0), Vector3(0.05, 0.03, 0.06), dark)
	# магазин
	_part(root, Vector3(0, -0.13, -0.1), Vector3(0.045, 0.12, 0.08), dark, Vector3(-0.12, 0, 0))
	# рукоять и приклад
	_part(root, Vector3(0, -0.1, 0.1), Vector3(0.036, 0.14, 0.05), stock, Vector3(0.3, 0, 0))
	_part(root, Vector3(0, -0.02, 0.34), Vector3(0.045, 0.08, 0.34), stock)
	_part(root, Vector3(0, -0.05, 0.24), Vector3(0.05, 0.06, 0.1), dark)
	# сошки
	_part(root, Vector3(0.04, -0.07, -0.6), Vector3(0.01, 0.16, 0.012), dark, Vector3(0, 0, 0.35))
	_part(root, Vector3(-0.04, -0.07, -0.6), Vector3(0.01, 0.16, 0.012), dark, Vector3(0, 0, -0.35))
	# Оптический прицел
	_cyl_part(root, Vector3(0, 0.105, -0.18), 0.031, 0.3, scope_mat, Vector3(PI * 0.5, 0, 0))
	_part(root, Vector3(0, 0.105, -0.35), Vector3(0.075, 0.075, 0.03), dark)
	_cyl_part(root, Vector3(0, 0.105, -0.05), 0.026, 0.05, dark, Vector3(PI * 0.5, 0, 0))
	# кольца крепления
	_cyl_part(root, Vector3(0, 0.085, -0.1), 0.018, 0.04, dark, Vector3(PI * 0.5, 0, 0))
	_cyl_part(root, Vector3(0, 0.085, -0.26), 0.018, 0.04, dark, Vector3(PI * 0.5, 0, 0))
	root.position = Vector3(0.17, -0.2, -0.24)
	root.rotation = Vector3(0.0, 0.03, 0.0)
	_register(id, root)
	var mz := Marker3D.new()
	mz.position = Vector3(0, 0.03, -1.03)
	root.add_child(mz)


func _build_knife_model() -> void:
	var root := Node3D.new()
	root.name = "M_knife"
	var steel := _mat_metal(Color(0.62, 0.64, 0.66), 0.22)
	var dark := _mat_col(Color(0.1, 0.1, 0.1), 0.7)
	var handle := _mat_col(Color(0.16, 0.13, 0.1), 0.8)
	# клинок (из двух наклонных боксов для ромбовидного профиля)
	_part(root, Vector3(0, 0.02, -0.12), Vector3(0.012, 0.045, 0.2), steel, Vector3(0.18, 0, 0))
	_part(root, Vector3(0, 0.03, -0.21), Vector3(0.006, 0.028, 0.06), steel, Vector3(0.18, 0, 0))
	# гарда
	_part(root, Vector3(0, -0.005, -0.02), Vector3(0.03, 0.055, 0.02), dark)
	# рукоять
	_part(root, Vector3(0, -0.012, 0.07), Vector3(0.024, 0.04, 0.16), handle)
	_part(root, Vector3(0, -0.012, 0.065), Vector3(0.03, 0.05, 0.03), dark)
	root.position = Vector3(0.2, -0.18, -0.3)
	root.rotation = Vector3(0.1, 0.2, -0.25)
	_register("knife", root)


func _build_grenade_model() -> void:
	var he := Node3D.new()
	he.name = "M_grenade_he"
	var olive := _mat_col(Color(0.25, 0.3, 0.18), 0.85)
	var metal := _mat_metal(Color(0.35, 0.35, 0.33), 0.5)
	var body := _cyl_part(he, Vector3.ZERO, 0.038, 0.09, olive)
	_part(he, Vector3(0, 0.055, 0), Vector3(0.03, 0.03, 0.03), metal)
	_part(he, Vector3(0.012, 0.075, 0), Vector3(0.03, 0.025, 0.012), metal)
	_cyl_part(he, Vector3(0, 0.062, 0), 0.012, 0.02, metal)
	he.position = Vector3(0.18, -0.16, -0.3)
	_register("grenade_he", he)
	var flash := Node3D.new()
	flash.name = "M_grenade_flash"
	var gray := _mat_metal(Color(0.55, 0.55, 0.55), 0.4)
	_cyl_part(flash, Vector3.ZERO, 0.034, 0.085, gray)
	_part(flash, Vector3(0, 0.055, 0), Vector3(0.028, 0.03, 0.028), metal)
	flash.position = Vector3(0.18, -0.16, -0.3)
	_register("grenade_flash", flash)
	var smoke := Node3D.new()
	smoke.name = "M_grenade_smoke"
	var green := _mat_metal(Color(0.3, 0.38, 0.26), 0.55)
	_cyl_part(smoke, Vector3.ZERO, 0.036, 0.09, green)
	_part(smoke, Vector3(0, 0.055, 0), Vector3(0.026, 0.028, 0.026), metal)
	smoke.position = Vector3(0.18, -0.16, -0.3)
	_register("grenade_smoke", smoke)


# ---------------------------------------------------------------------------
# Экипировка и патроны
# ---------------------------------------------------------------------------

func _add_weapon_ammo(id: String) -> void:
	if ammo.has(id):
		return
	var d := FD.get_data(id)
	ammo[id] = int(d["mag"])
	reserve[id] = int(d["reserve"])


func on_round_start() -> void:
	if player == null:
		return
	# Пополняем оружие, которое у бойца есть
	for id in ["usp_s", "glock", "deagle", "ak47", "m4a4", "awp"]:
		if ammo.has(id):
			pass
	if player.primary != "":
		_add_weapon_ammo(player.primary)
	if player.secondary != "":
		_add_weapon_ammo(player.secondary)
	if ammo.has(current_id) and reserve.has(current_id):
		var d := FD.get_data(current_id)
		reserve[current_id] = int(d["reserve"])
		ammo[current_id] = int(d["mag"])
	_equip(player.current_weapon_id())
	reloading = 0.0
	trigger_pressed = false
	desktop_trigger = false
	zoom_out()
	ammo_updated.emit(int(ammo.get(current_id, 0)), int(reserve.get(current_id, 0)))


func _equip(id: String) -> void:
	if id == "grenade":
		id = "grenade_" + player.grenade_kind
	if id == "":
		id = "knife"
	current_id = id
	if not id.begins_with("grenade_") and id != "knife":
		_add_weapon_ammo(id)
	for k in models.keys():
		(models[k] as Node3D).visible = (k == id)
	if not id.begins_with("grenade_") and id != "knife":
		_add_weapon_ammo(id)
	var m: Node3D = models.get(id)
	if m:
		weapon_model.transform = Transform3D.IDENTITY
		weapon_model.rotation = Vector3(0, 0, 0)
		var base_pos := m.position
		weapon_model.position = base_pos
	reloading = 0.0
	recoil_index = 0
	ammo_updated.emit(int(ammo.get(current_id, 0)), int(reserve.get(current_id, 0)))
	if player and player.team == GameState.player_team:
		pass


func on_weapon_switch() -> void:
	if player == null:
		return
	zoom_out()
	_equip(player.current_weapon_id())


func drop_on_death() -> void:
	visible = false


# ---------------------------------------------------------------------------
# Стрельба
# ---------------------------------------------------------------------------

func set_trigger(v: bool) -> void:
	trigger_pressed = v


func set_aiming(v: bool) -> void:
	aiming = v
	if current_id == "awp":
		if v:
			zoom_in()
		else:
			zoom_out()
	elif player and player.camera:
		player.camera.fov = _target_fov()


func _target_fov() -> float:
	return GameState.fov * (0.92 if aiming and current_id != "awp" else 1.0)


func zoom_in() -> void:
	zoom_level = mini(zoom_level + 1, 2)
	if player and player.camera:
		if zoom_level == 1:
			player.camera.fov = 38.0
		else:
			player.camera.fov = 16.0
	player.scoped = true


func zoom_out() -> void:
	zoom_level = 0
	if player:
		player.scoped = false
		if player.camera:
			player.camera.fov = GameState.fov


func _process(delta: float) -> void:
	# Оружие должно тикать всегда — иначе не стреляет, не перезаряжается и не
	# проигрывает анимацию ни у игрока, ни у ботов.
	if not player:
		return
	if player.is_bot:
		process_weapon(delta)
	elif player.alive:
		process_weapon(delta)


func process_weapon(delta: float) -> void:
	if player == null or not player.alive:
		trigger_pressed = false
		desktop_trigger = false
		return
	var want_fire := trigger_pressed or desktop_trigger
	fire_cd = maxf(0.0, fire_cd - delta)
	if reloading > 0.0:
		reloading -= delta
		if reloading <= 0.0:
			_finish_reload()
	var d := FD.get_data(current_id)
	# Анимация покачивания и отдачи
	_update_viewmodel(delta)
	if current_id == "grenade_he" or current_id == "grenade_flash" or current_id == "grenade_smoke":
		if want_fire and fire_cd <= 0.0:
			throw_grenade(current_id.replace("grenade_", ""))
		return
	if current_id == "knife":
		if want_fire and fire_cd <= 0.0:
			knife_attack()
		return
	if want_fire:
		if bool(d["auto"]):
			if fire_cd <= 0.0:
				try_shoot()
		else:
			# одиночный выстрел на нажатие
			if fire_cd <= 0.0 and not player.get_meta("trigger_consumed", false):
				try_shoot()
				player.set_meta("trigger_consumed", true)
	else:
		player.set_meta("trigger_consumed", false)
	# авто-перезарядка при пустом магазине
	if int(ammo.get(current_id, 0)) <= 0 and reloading <= 0.0 and want_fire:
		try_reload()


func _update_viewmodel(delta: float) -> void:
	if weapon_model == null:
		return
	var m: Node3D = models.get(current_id)
	var base := Vector3(0.16, -0.18, -0.3)
	if m:
		base = m.position
	sway_t += delta * (2.0 + player.move_speed_now * 1.4)
	var bob := Vector3.ZERO
	if player.is_on_floor():
		bob = Vector3(sin(sway_t) * 0.006, absf(cos(sway_t)) * 0.005, 0) * clampf(player.move_speed_now / 4.0, 0.2, 1.2)
	var kick := -recoil_index * 0.004
	var target := base + bob + Vector3(0, kick, kick * 1.5)
	if zoom_level > 0:
		target = base + Vector3(-0.16, 0.18, 0.0)
	weapon_model.position = weapon_model.position.lerp(target, clampf(delta * 14.0, 0.0, 1.0))
	var rot_target := Vector3(recoil_index * 0.01, 0, 0)
	weapon_model.rotation = weapon_model.rotation.lerp(rot_target, clampf(delta * 10.0, 0.0, 1.0))
	if zoom_level > 0 and m:
		m.visible = false
	else:
		for k in models.keys():
			(models[k] as Node3D).visible = (k == current_id)


func try_shoot() -> void:
	var d := FD.get_data(current_id)
	if int(ammo.get(current_id, 0)) <= 0:
		Sfx.play_2d("reload", -12.0)
		try_reload()
		return
	ammo[current_id] = int(ammo[current_id]) - 1
	fire_cd = 1.0 / float(d["rate"])
	last_shot_time = Time.get_ticks_msec() / 1000.0
	# AWP: отдача и выход из зума на выстрел
	if current_id == "awp" and zoom_level > 0:
		if zoom_level == 1:
			zoom_level = 2
			if player.camera:
				player.camera.fov = 16.0
		else:
			# временный выход
			pass
	_apply_recoil(d)
	# Звук
	var snd := String(d["sound"])
	if player.is_bot:
		Sfx.play_at(snd, player.global_position)
	else:
		Sfx.play_2d(snd, -2.0)
	# Дульное пламя
	var mz_world := _muzzle_position()
	var dir := player.sight_dir()
	if player.is_bot:
		Effects.muzzle_flash(player.get_parent(), mz_world, dir, 0.8)
	else:
		Effects.muzzle_flash(player.get_parent(), mz_world, dir, 1.0)
	# Трассировка
	_do_trace(d, dir, mz_world)
	ammo_updated.emit(int(ammo[current_id]), int(reserve.get(current_id, 0)))
	shot_fired.emit(current_id)
	# звук выстрела для ИИ (слышимость)
	shot_noise.emit(mz_world)
	# отметка на радаре союзников: враг, который стрелял, «засвечивается»
	if player:
		player.set_meta("radar_seen_at", Time.get_ticks_msec() / 1000.0)
		player.set_meta("last_shot_at", Time.get_ticks_msec() / 1000.0)


func _muzzle_position() -> Vector3:
	var origin := player.camera_global()
	var dir := player.sight_dir()
	return origin + dir * 0.55 + player.global_transform.basis * Vector3(0.12, -0.1, 0)


func _apply_recoil(d: Dictionary) -> void:
	recoil_index = mini(recoil_index + 1, 14)
	var kick := float(d["recoil"]) * 0.012
	var side := float(d["recoil_side"]) * 0.008 * (1.0 if randf() > 0.5 else -1.0)
	# Классическая отдача: уводит прицел вверх, к концу спрея — в стороны
	var pattern_x := sin(recoil_index * 0.9) * side * 1.6
	if player.is_bot:
		player.pitch += kick * 0.5
		player.yaw += pattern_x * 0.3
	else:
		player.pitch += kick * 0.85
		player.yaw += pattern_x
		if player.pitch_node:
			player.pitch_node.rotation.x = player.pitch
		player.rotation.y = player.yaw


func _current_spread(d: Dictionary) -> float:
	var base := float(d["spread"]) * 0.01
	var move_k := clampf(player.move_speed_now / 5.0, 0.0, 1.0)
	var s := base + float(d["spread_move"]) * 0.005 * move_k
	if not player.is_on_floor():
		s += float(d["spread_air"]) * 0.004
	if player.is_crouched:
		s *= 0.55
	if player.walk_mode:
		s *= 0.8
	if zoom_level > 0:
		s *= 0.12
	s += recoil_index * 0.0012
	return s


## Трассировка выстрела. `no_spread` используется автотестом: разброс
## случайный, и без него проверка урона иногда ловила промах.
func _do_trace(d: Dictionary, dir: Vector3, origin: Vector3, no_spread: bool = false) -> void:
	var space := player.get_world_3d().direct_space_state
	var spread := 0.0 if no_spread else _current_spread(d)
	var hit_dir := dir
	if spread > 0.0:
		var rnd := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * spread
		hit_dir = (dir + rnd).normalized()
	var max_range := float(d["range"])
	var from := origin
	# Пробиваемые материалы: дерево (слой 4) проходимо для мощного оружия
	var pen := float(d["penetration"])
	var total_damage := int(d["damage"])
	var traveled := 0.0
	var wallbanged := false
	var iterations := 0
	while iterations < 3:
		iterations += 1
		var q := PhysicsRayQueryParameters3D.create(from, from + hit_dir * (max_range - traveled))
		q.collision_mask = 1 | 4 | 8
		q.exclude = [player.get_rid()]
		var rel := player.get_world_3d().direct_space_state.intersect_ray(q)
		if rel.is_empty():
			Effects.tracer(player.get_parent(), from, from + hit_dir * (max_range - traveled))
			break
		var hit_pos: Vector3 = rel["position"]
		var normal: Vector3 = rel["normal"]
		var collider = rel["collider"]
		var collider_layer := 0
		if collider is CollisionObject3D:
			collider_layer = (collider as CollisionObject3D).collision_layer
		Effects.tracer(player.get_parent(), from, hit_pos)
		traveled += from.distance_to(hit_pos)
		# Попадание в игрока: капсула висит прямо на CharacterBody3D игрока,
		# но подстрахуемся и для случая отдельного StaticBody3D-хитбокса.
		var victim: Player = null
		if collider is Player:
			victim = collider as Player
		elif collider is StaticBody3D and (collider as StaticBody3D).get_parent() is Player:
			victim = (collider as StaticBody3D).get_parent() as Player
		if victim != null:
			_resolve_player_hit(victim, hit_pos, hit_dir, total_damage, d, wallbanged)
			break
		# Попадание в пробиваемый ящик
		var is_crate := (collider_layer & 4) != 0
		if is_crate:
			var main := player.get_tree().get_first_node_in_group("main")
			var mat_kind := "wood"
			if main and main.map:
				if main.map.is_inside_penetrable(hit_pos + hit_dir * 0.2):
					mat_kind = "wood"
			Effects.impact(player.get_parent(), hit_pos, normal, mat_kind)
			if pen >= 0.6 and total_damage * pen > 12.0:
				# прострел: продолжаем трассу с потерей урона
				total_damage = int(total_damage * pen * 0.75)
				wallbanged = true
				Sfx.play_at("whizz", hit_pos, -6.0)
				from = hit_pos + hit_dir * 0.35
				continue
			break
		# Прочие статические объекты
		Effects.impact(player.get_parent(), hit_pos, normal, "concrete")
		if pen >= 0.9 and total_damage > 40:
			total_damage = int(total_damage * 0.6)
			wallbanged = true
			from = hit_pos + hit_dir * 0.3
			continue
		break
	# статистика выстрела
	player.set_meta("shots_fired", int(player.get_meta("shots_fired", 0)) + 1)


func _resolve_player_hit(victim: Player, hit_pos: Vector3, dir: Vector3, damage: int,
		d: Dictionary, wallbanged: bool) -> void:
	if victim == player:
		return
	if victim.team == player.team:
		# friendly fire выключен, но эффект попадания показываем
		Effects.impact(player.get_parent(), hit_pos, -dir, "concrete")
		return
	# Определяем часть тела по высоте
	var local_y := hit_pos.y - victim.global_position.y
	var part := "chest"
	var mult := 1.0
	if local_y > 1.34 - (0.45 if victim.is_crouched else 0.0):
		part = "head"
		mult = 4.0
	elif local_y < 0.72:
		part = "legs"
		mult = 0.65
	# Falloff по дистанции
	var dist := player.camera_global().distance_to(hit_pos)
	var falloff := float(d["falloff"])
	var dfac := clampf(pow(falloff, dist / 30.0), 0.55, 1.0)
	var dmg := int(damage * mult * dfac)
	if wallbanged:
		dmg = int(dmg * 0.75)
		dmg = maxi(dmg, 1)
	var headshot := part == "head"
	# Защита шлемом
	if headshot and victim.helmet and victim.armor > 0:
		dmg = int(dmg * 0.62)
		Sfx.play_at("hit", hit_pos, 0.0)
	# Звук попадания в голову (шлем/кости)
	if headshot:
		Effects.blood(player.get_parent(), hit_pos, dir)
		if not victim.helmet:
			Sfx.play_at("headshot", hit_pos)
	else:
		Effects.blood(player.get_parent(), hit_pos, dir * 0.6)
		Sfx.play_at("hit", hit_pos, -6.0)
	var killed := victim.take_damage(dmg, player, part, current_id, headshot)
	if player.is_bot:
		if player.bot_ai:
			player.bot_ai.on_hit_confirmed(victim, headshot, killed)
	else:
		player.hit_confirmed.emit(headshot, killed)


func try_reload() -> void:
	if current_id == "knife" or current_id.begins_with("grenade_"):
		return
	if reloading > 0.0:
		return
	var d := FD.get_data(current_id)
	var mag := int(ammo.get(current_id, 0))
	var res := int(reserve.get(current_id, 0))
	if mag >= int(d["mag"]) or res <= 0:
		return
	reloading = float(d["reload"])
	if not player.is_bot:
		Sfx.play_2d("reload", -6.0)
	else:
		Sfx.play_at("reload", player.global_position, -10.0)


func _finish_reload() -> void:
	var d := FD.get_data(current_id)
	var mag := int(ammo.get(current_id, 0))
	var res := int(reserve.get(current_id, 0))
	var need := int(d["mag"]) - mag
	var take := mini(need, res)
	ammo[current_id] = mag + take
	reserve[current_id] = res - take
	reloading = 0.0
	ammo_updated.emit(int(ammo[current_id]), int(reserve[current_id]))


func knife_attack() -> void:
	fire_cd = 1.0 / float(FD.get_data("knife")["rate"])
	knife_timer = 0.25
	Sfx.play_at("knife", player.global_position) if player.is_bot else Sfx.play_2d("knife", -3.0)
	# выбор цели ножом
	var space := player.get_world_3d().direct_space_state
	var from := player.camera_global()
	var dir := player.sight_dir()
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 2.6)
	q.collision_mask = 1 | 4 | 8
	q.exclude = [player.get_rid()]
	var rel := space.intersect_ray(q)
	if rel.is_empty():
		return
	var collider = rel["collider"]
	# Ближайший игрок в конусе (проверка нескольких лучей)
	var best: Player = null
	var best_d := 999.0
	for other in player.get_tree().get_nodes_in_group("players"):
		var o := other as Player
		if o == null or not o.alive or o.team == player.team:
			continue
		var to := o.chest_position() - from
		var dist := to.length()
		if dist > 2.4:
			continue
		if to.normalized().dot(dir) > 0.6:
			if dist < best_d:
				best = o
				best_d = dist
	if best != null:
		var backstab := false
		# удар в спину: угол между направлением цели и направлением от цели на нас
		var victim_fwd := -best.global_transform.basis.z
		if victim_fwd.dot(-dir) > 0.35:
			backstab = true
		var dmg := 55
		if backstab:
			dmg = 180
		var killed := best.take_damage(dmg, player, "chest", "knife", false)
		Effects.blood(player.get_parent(), best.chest_position(), dir)
		Sfx.play_at("hit", best.chest_position())
		if not player.is_bot:
			player.hit_confirmed.emit(false, killed)
	elif collider != null:
		var normal: Vector3 = rel["normal"]
		Effects.impact(player.get_parent(), rel["position"], normal, "concrete")


func throw_grenade(kind: String) -> void:
	if not player.consume_grenade(kind):
		return
	fire_cd = 1.2
	var main := player.get_tree().get_first_node_in_group("main")
	if main == null:
		return
	var from := player.camera_global() + player.sight_dir() * 0.4
	var vel: Vector3
	if player.is_bot and player.bot_ai:
		vel = player.bot_ai.grenade_velocity(from)
	else:
		vel = player.sight_dir() * 16.0 + Vector3(0, 3.0, 0)
	main.spawn_grenade(kind, from, vel, player)
	# если гранат больше нет — переключиться на нож
	if player.grenade_total() <= 0:
		player.switch_slot(2 if player.secondary != "" else 3)
	else:
		player.cycle_grenade()
		_equip(player.current_weapon_id())



