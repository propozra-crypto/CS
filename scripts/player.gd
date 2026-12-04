class_name Player
extends CharacterBody3D
## Player — боец CS (человек или бот).
## Физика в духе Source: ускорение/трение, присед, бесшумная ходьба,
## инвентарь (нож/пистолет/автомат/AWP/гранаты), броня и шлем,
## установка/разминирование C4, хитбоксы голова/тело/ноги.

signal died(victim: Player, killer: Player, weapon_id: String, headshot: bool, wallbang: bool)
signal damaged(amount: int, attacker: Player, hit_part: String)
signal health_changed(hp: int, armor: int, helmet: bool)
signal ammo_changed()
signal weapon_changed(id: String)
signal hit_confirmed(headshot: bool, killed: bool)
signal money_changed(value: int)
signal planted()
signal defused()
signal killed_someone(victim_name: String, weapon_id: String, headshot: bool, wallbang: bool)
signal footstep(pos: Vector3, loud: bool)

const LAYER_WORLD := 1
const LAYER_CRATE := 4
const LAYER_PLAYER := 8

const SPEED_RUN := 5.3
const SPEED_WALK := 2.6
const SPEED_CROUCH := 2.15
const JUMP_VELOCITY := 5.0
const ACCEL := 11.0
const AIR_ACCEL := 2.2
const FRICTION := 8.0

var display_name: String = "PLAYER"
var team: String = "CT"
var is_bot: bool = false
var bot_index: int = 0

var health: int = 100
var armor: int = 0
var helmet: bool = false
var alive: bool = true
var money: int = 800
var kills: int = 0
var deaths: int = 0
var headshots: int = 0
var damage_done: int = 0
var round_kills: int = 0
var dead_last_round: bool = false

# Инвентарь
var primary: String = ""
var secondary: String = ""
var grenades: Dictionary = {"he": 0, "flash": 0, "smoke": 0}
var has_knife: bool = true
var defuse_kit: bool = false
var current_slot: int = 3          # 1 primary, 2 secondary, 3 knife, 4 grenade
var grenade_kind: String = "he"
var has_bomb: bool = false

# Ввод / движение
var move_intent: Vector2 = Vector2.ZERO   # x = strafe, y = вперёд
var walk_mode: bool = false
var want_crouch: bool = false
var input_enabled: bool = true
var yaw: float = 0.0
var pitch: float = 0.0
var sensitivity: float = 0.32
var scoped: bool = false
var jump_queued: bool = false

# Компоненты
var camera: Camera3D
var pitch_node: Node3D
var head_node: Node3D
var weapon_system: WeaponSystem
var bot_ai: BotAI
var collision: CollisionShape3D
var capsule: CapsuleShape3D
var model: Node3D
var label: Label3D
var muzzle_world: Node3D

# Состояния
var is_crouched: bool = false
var plant_progress: float = 0.0
var defuse_progress: float = 0.0
var flash_blind: float = 0.0
var last_attacker: Player = null
var footstep_timer: float = 0.0
var move_speed_now: float = 0.0
var spawn_position: Vector3 = Vector3.ZERO
var spawn_yaw: float = 0.0
var _crouch_lerp: float = 0.0
var _bob_time: float = 0.0
var _hud_crouch := false
var _hud_stick := false


func setup(p_name: String, p_team: String, p_is_bot: bool, idx: int = 0) -> void:
	display_name = p_name
	team = p_team
	is_bot = p_is_bot
	bot_index = idx
	name = "Player_" + p_name.replace(" ", "_")
	add_to_group("players")
	collision_layer = LAYER_PLAYER
	collision_mask = LAYER_WORLD | LAYER_CRATE
	floor_snap_length = 0.3
	_collision_setup()
	_build_body()
	# Локальный игрок смотрит из глаз собственной модели: если её оставить
	# видимой, камера оказывается ВНУТРИ головы и видно только изнутри.
	# Ботам модель нужна — их видят другие.
	if not is_bot:
		model.visible = false
		_setup_camera()
	weapon_system = WeaponSystem.new()
	weapon_system.name = "WeaponSystem"
	weapon_system.player = self
	add_child(weapon_system)
	if is_bot:
		bot_ai = BotAI.new()
		bot_ai.name = "BotAI"
		bot_ai.player = self
		add_child(bot_ai)
		# навигационный агент для поиска пути; сетка появляется позже (после MapBuilder)
		bot_ai.setup_nav(self)
	set_secondary("usp_s" if team == "CT" else "glock")
	current_slot = 2


func _collision_setup() -> void:
	collision = CollisionShape3D.new()
	collision.name = "Collision"
	capsule = CapsuleShape3D.new()
	capsule.radius = 0.36
	capsule.height = 1.75
	collision.shape = capsule
	collision.position = Vector3(0, 0.875, 0)
	add_child(collision)


func _build_body() -> void:
	model = Node3D.new()
	model.name = "Model"
	add_child(model)
	var is_ct := team == "CT"
	var cloth := Color(0.2, 0.26, 0.36) if is_ct else Color(0.3, 0.26, 0.2)
	var vest := Color(0.13, 0.16, 0.22) if is_ct else Color(0.24, 0.2, 0.15)
	var skin := Color(0.72, 0.58, 0.46)
	# ноги
	_add_part(model, Vector3(-0.13, 0.42, 0), Vector3(0.17, 0.84, 0.19), cloth, 2.0)
	_add_part(model, Vector3(0.13, 0.42, 0), Vector3(0.17, 0.84, 0.19), cloth, 2.0)
	# торс
	_add_part(model, Vector3(0, 1.12, 0), Vector3(0.44, 0.6, 0.26), vest, 2.4)
	# руки
	_add_part(model, Vector3(-0.28, 1.15, -0.05), Vector3(0.13, 0.58, 0.15), cloth, 2.0)
	_add_part(model, Vector3(0.28, 1.15, -0.05), Vector3(0.13, 0.58, 0.15), cloth, 2.0)
	# кисти
	_add_part(model, Vector3(-0.2, 0.95, -0.22), Vector3(0.1, 0.12, 0.16), skin, 1.0)
	_add_part(model, Vector3(0.2, 0.95, -0.22), Vector3(0.1, 0.12, 0.16), skin, 1.0)
	# голова (хитбокс)
	head_node = Node3D.new()
	head_node.name = "Head"
	head_node.position = Vector3(0, 1.62, 0)
	model.add_child(head_node)
	_add_part(head_node, Vector3.ZERO, Vector3(0.24, 0.26, 0.24), skin, 0.8)
	# шлем / кепка
	if is_ct:
		_add_part(head_node, Vector3(0, 0.1, 0), Vector3(0.28, 0.1, 0.28), Color(0.12, 0.14, 0.18), 0.6)
	else:
		_add_part(head_node, Vector3(0, 0.09, 0.02), Vector3(0.26, 0.08, 0.28), Color(0.35, 0.3, 0.2), 0.6)
	# маска
	_add_part(head_node, Vector3(0, -0.02, -0.12), Vector3(0.2, 0.12, 0.04), Color(0.1, 0.1, 0.1), 1.0)
	# надпись над ботом (только для союзников, управляется HUD)
	label = Label3D.new()
	label.text = display_name
	label.font_size = 48
	label.pixel_size = 0.0045
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color(0.6, 0.85, 1.0) if is_ct else Color(1.0, 0.78, 0.5)
	label.outline_size = 8
	label.no_depth_test = false
	label.position = Vector3(0, 2.15, 0)
	label.visible = false
	add_child(label)
	muzzle_world = Node3D.new()
	muzzle_world.position = Vector3(0.16, 1.25, -0.42)
	add_child(muzzle_world)


func _add_part(parent: Node3D, pos: Vector3, size: Vector3, col: Color, rough: float) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.rim_enabled = true
	m.rim = 0.15
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)


func _setup_camera() -> void:
	pitch_node = Node3D.new()
	pitch_node.name = "Pitch"
	pitch_node.position = Vector3(0, 1.62, 0)
	add_child(pitch_node)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = GameState.fov
	camera.near = 0.03
	camera.far = 260.0
	pitch_node.add_child(camera)
	camera.make_current()


# ---------------------------------------------------------------------------
# Позиционирование / раунд
# ---------------------------------------------------------------------------

func reset_for_round(pos: Vector3, look_yaw: float) -> void:
	global_position = pos
	yaw = look_yaw
	pitch = 0.0
	rotation.y = yaw
	if pitch_node:
		pitch_node.rotation.x = pitch
	velocity = Vector3.ZERO
	health = 100
	alive = true
	flash_blind = 0.0
	plant_progress = 0.0
	defuse_progress = 0.0
	round_kills = 0
	dead_last_round = false
	move_intent = Vector2.ZERO
	is_crouched = false
	want_crouch = false
	_crouch_lerp = 0.0
	capsule.height = 1.75
	collision.position = Vector3(0, 0.875, 0)
	scoped = false
	if camera:
		camera.fov = GameState.fov
	visible = true
	set_physics_process(true)
	health_changed.emit(health, armor, helmet)
	if weapon_system:
		weapon_system.on_round_start()
	if bot_ai:
		bot_ai.on_round_start()


func die(killer: Player, weapon_id: String, headshot: bool, wallbang: bool) -> void:
	if not alive:
		return
	alive = false
	deaths += 1
	dead_last_round = true
	health = 0
	has_bomb = false
	velocity = Vector3.ZERO
	set_physics_process(false)
	# падение модели
	if model:
		var tw := create_tween()
		tw.tween_property(model, "rotation:x", -PI * 0.5, 0.35)
		tw.parallel().tween_property(model, "position:y", 0.18, 0.35)
	label.visible = false
	if camera:
		camera.make_current()
	# оружие падает
	if weapon_system:
		weapon_system.drop_on_death()
	died.emit(self, killer, weapon_id, headshot, wallbang)
	if killer and killer != self:
		killer.kills += 1
		killer.round_kills += 1
		if headshot:
			killer.headshots += 1
		killer.killed_someone.emit(display_name, weapon_id, headshot, wallbang)
	if is_instance_valid(self):
		collision_layer = 0


func alive_health() -> int:
	return health if alive else 0


func eye_position() -> Vector3:
	return global_position + Vector3(0, 1.62 - _crouch_lerp * 0.45, 0)


func chest_position() -> Vector3:
	return global_position + Vector3(0, 1.15, 0)


func head_position() -> Vector3:
	return global_position + Vector3(0, 1.62 - _crouch_lerp * 0.45, 0)


func is_moving() -> bool:
	return velocity.length() > 0.6


# ---------------------------------------------------------------------------
# Физика
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not alive:
		return
	var was_on_floor := is_on_floor()
	if not is_on_floor():
		velocity.y -= ProjectSettings.get_setting("physics/3d/default_gravity", 16.0) * delta

	# Приседание
	var crouch_target := 1.0 if (want_crouch and input_enabled) else 0.0
	_crouch_lerp = move_toward(_crouch_lerp, crouch_target, delta * 8.0)
	is_crouched = _crouch_lerp > 0.5
	capsule.height = lerpf(1.75, 1.25, _crouch_lerp)
	collision.position = Vector3(0, capsule.height * 0.5, 0)
	if pitch_node:
		pitch_node.position.y = lerpf(1.62, 1.15, _crouch_lerp)
	if head_node:
		head_node.position.y = lerpf(1.62, 1.15, _crouch_lerp)
	if label:
		label.position.y = lerpf(2.15, 1.7, _crouch_lerp)

	# Скорость
	var target_speed := SPEED_RUN
	if is_crouched:
		target_speed = SPEED_CROUCH
	elif walk_mode:
		target_speed = SPEED_WALK
	if not input_enabled:
		move_intent = Vector2.ZERO

	var dir := Vector3(move_intent.x, 0, move_intent.y)
	if dir.length() > 1.0:
		dir = dir.normalized()
	var wish := (transform.basis * dir).normalized() * minf(move_intent.length(), 1.0) * target_speed

	if is_on_floor():
		var horiz := Vector3(velocity.x, 0, velocity.z)
		if wish.length() > 0.1:
			horiz = horiz.move_toward(wish, ACCEL * target_speed * delta * 0.55)
		else:
			horiz = horiz.move_toward(Vector3.ZERO, FRICTION * delta * 6.0)
		velocity.x = horiz.x
		velocity.z = horiz.z
	else:
		velocity.x = move_toward(velocity.x, wish.x, AIR_ACCEL * delta * 12.0)
		velocity.z = move_toward(velocity.z, wish.z, AIR_ACCEL * delta * 12.0)

	if jump_queued and is_on_floor() and input_enabled:
		velocity.y = JUMP_VELOCITY
		jump_queued = false
	else:
		jump_queued = false

	rotation.y = yaw
	if pitch_node:
		pitch_node.rotation.x = clampf(pitch, deg_to_rad(-88.0), deg_to_rad(88.0))

	move_and_slide()
	move_speed_now = Vector2(velocity.x, velocity.z).length()

	# Шаги
	if is_on_floor() and move_speed_now > 0.8:
		var loud := move_speed_now > 3.4
		footstep_timer -= delta
		if footstep_timer <= 0.0:
			footstep_timer = 0.44 if not walk_mode else 0.6
			footstep.emit(global_position, loud)
			if is_bot:
				Sfx.play_at("step", global_position, -16.0 if walk_mode else -6.0)
			else:
				Sfx.play_2d("step", -20.0 if walk_mode else -12.0)
	if not was_on_floor and is_on_floor():
		if is_bot:
			Sfx.play_at("step", global_position, -8.0)
		else:
			Sfx.play_2d("step", -14.0)
	# восстановление после флешки
	flash_blind = maxf(0.0, flash_blind - delta)


# ---------------------------------------------------------------------------
# Урон
# ---------------------------------------------------------------------------

## Возвращает true, если цель погибла.
func take_damage(amount: int, attacker: Player, hit_part: String, weapon_id: String,
		headshot: bool = false) -> bool:
	if not alive:
		return false
	var dmg := amount
	# Броня: шлем защищает голову
	if hit_part == "head" and not helmet:
		dmg = int(dmg * 1.0)
	if armor > 0:
		var absorbed := int(dmg * 0.5)
		absorbed = mini(absorbed, armor)
		armor = maxi(0, armor - absorbed)
		dmg = int(dmg * 0.51)
	health -= dmg
	if hit_part == "legs":
		health += 0 # ноги: множитель уже применён снаружи
	damage_done += 0
	if attacker and attacker != self:
		attacker.damage_done += mini(dmg, 100)
	last_attacker = attacker
	damaged.emit(dmg, attacker, hit_part)
	health_changed.emit(maxi(health, 0), armor, helmet)
	if attacker and attacker == GameState.player_ref() and attacker != self:
		hit_confirmed.emit(hit_part == "head", false)
	if health <= 0:
		die(attacker, weapon_id, headshot, false)
		return true
	return false


func heal_full() -> void:
	health = 100
	health_changed.emit(health, armor, helmet)


func give_armor(amount: int, with_helmet: bool) -> void:
	armor = clampi(armor + amount, 0, 100)
	if with_helmet:
		helmet = true
	health_changed.emit(health, armor, helmet)


# ---------------------------------------------------------------------------
# Инвентарь
# ---------------------------------------------------------------------------

func set_primary(id: String) -> void:
	primary = id
	if id != "":
		current_slot = 1
	weapon_changed.emit(current_weapon_id())
	if weapon_system:
		weapon_system.on_weapon_switch()
	ammo_changed.emit()


func set_secondary(id: String) -> void:
	secondary = id
	weapon_changed.emit(current_weapon_id())


func current_weapon_id() -> String:
	match current_slot:
		1: return primary
		2: return secondary if secondary != "" else "knife"
		3: return "knife"
		4: return "grenade_" + grenade_kind
	return "knife"


func switch_slot(slot: int) -> void:
	if slot == 1 and primary != "":
		current_slot = 1
	elif slot == 2 and secondary != "":
		current_slot = 2
	elif slot == 3:
		current_slot = 3
	elif slot == 4:
		# гранаты: циклический выбор типа
		if grenades.get("he", 0) > 0:
			grenade_kind = "he"
		if grenades.get("flash", 0) > 0:
			if grenade_kind == "he" and grenades.get("he", 0) > 0:
				grenade_kind = "flash"
			else:
				grenade_kind = "flash"
		if grenades.get("smoke", 0) > 0:
			if grenade_kind == "flash" or grenades.get("he", 0) == 0 and grenades.get("flash", 0) == 0:
				grenade_kind = "smoke"
		if grenades.get("he", 0) + grenades.get("flash", 0) + grenades.get("smoke", 0) <= 0:
			return
		current_slot = 4
	if weapon_system:
		weapon_system.on_weapon_switch()
	weapon_changed.emit(current_weapon_id())
	ammo_changed.emit()


func cycle_grenade() -> void:
	var order := ["he", "flash", "smoke"]
	var idx := order.find(grenade_kind)
	for i in 3:
		idx = (idx + 1) % 3
		var k: String = order[idx]
		if grenades.get(k, 0) > 0:
			grenade_kind = k
			break
	weapon_changed.emit(current_weapon_id())
	ammo_changed.emit()


func give_grenade(kind: String) -> void:
	grenades[kind] = grenades.get(kind, 0) + 1


func consume_grenade(kind: String) -> bool:
	if grenades.get(kind, 0) <= 0:
		return false
	grenades[kind] -= 1
	return true


func grenade_total() -> int:
	return grenades.get("he", 0) + grenades.get("flash", 0) + grenades.get("smoke", 0)


# ---------------------------------------------------------------------------
# Ввод (клавиатура/мышь для десктопа; тач приходит из HUD)
# ---------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if is_bot or not alive:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		add_look(event.relative * sensitivity * 0.12)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				jump_queued = true
			KEY_R:
				request_reload()
			KEY_1:
				switch_slot(1)
			KEY_2:
				switch_slot(2)
			KEY_3:
				switch_slot(3)
			KEY_4:
				switch_slot(4)
			KEY_B:
				var hud := get_tree().get_first_node_in_group("hud")
				if hud:
					hud.toggle_buy_menu()
			KEY_TAB:
				var hud := get_tree().get_first_node_in_group("hud")
				if hud:
					hud.set_scoreboard(true)
			KEY_ESCAPE:
				if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
					Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventKey and not event.pressed:
		if event.keycode == KEY_TAB:
			var hud := get_tree().get_first_node_in_group("hud")
			if hud:
				hud.set_scoreboard(false)
	elif event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				fire_down()
			MOUSE_BUTTON_RIGHT:
				aim_down()
	elif event is InputEventMouseButton and not event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				fire_up()
			MOUSE_BUTTON_RIGHT:
				aim_up()


func _process(delta: float) -> void:
	if is_bot or not alive:
		return
	# Клавиатура (десктоп)
	var mi := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		mi.y += 1.0
	if Input.is_physical_key_pressed(KEY_S):
		mi.y -= 1.0
	if Input.is_physical_key_pressed(KEY_A):
		mi.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		mi.x += 1.0
	if mi.length() > 0.0:
		move_intent = mi.normalized()
	elif not hud_active_stick():
		move_intent = Vector2.ZERO
	# На мобильном режим тихой ходьбы задаёт джойстик (малое отклонение),
	# поэтому клавиатура перебивает его только когда активна клавиатура.
	if not hud_active_stick():
		walk_mode = Input.is_physical_key_pressed(KEY_SHIFT)
	if Input.is_physical_key_pressed(KEY_CTRL):
		want_crouch = true
	elif not hud_active_crouch():
		want_crouch = false
	if Input.is_physical_key_pressed(KEY_E):
		use_pressed()
	if weapon_system:
		# Отдельный «десктопный» канал: не перебивает нажатие экранной кнопки Fire.
		weapon_system.desktop_trigger = input_enabled and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func hud_active_stick() -> bool:
	return _hud_stick

func hud_active_crouch() -> bool:
	return _hud_crouch

func set_hud_stick(active: bool) -> void:
	_hud_stick = active

func set_hud_crouch(active: bool) -> void:
	_hud_crouch = active


## Добавить поворот камеры (в радианах, уже с учётом сенсы).
func add_look(delta_xy: Vector2) -> void:
	yaw -= delta_xy.x
	pitch -= delta_xy.y
	pitch = clampf(pitch, deg_to_rad(-88.0), deg_to_rad(88.0))
	rotation.y = yaw
	if pitch_node:
		pitch_node.rotation.x = pitch


func fire_down() -> void:
	# пока идёт закладка/разминирование стрелять нельзя
	if weapon_system and input_enabled:
		weapon_system.trigger_pressed = true


func fire_up() -> void:
	if weapon_system:
		weapon_system.trigger_pressed = false


func aim_down() -> void:
	if weapon_system:
		weapon_system.set_aiming(true)


func aim_up() -> void:
	if weapon_system:
		weapon_system.set_aiming(false)


func request_reload() -> void:
	if weapon_system:
		weapon_system.try_reload()


func use_pressed() -> void:
	var main := get_tree().get_first_node_in_group("main")
	if main == null:
		return
	if team == "T" and has_bomb:
		main.start_plant(self)
	elif team == "CT":
		main.start_defuse(self)


func use_released() -> void:
	var main := get_tree().get_first_node_in_group("main")
	if main == null:
		return
	main.cancel_actions(self)


func jump() -> void:
	jump_queued = true


func toggle_crouch() -> void:
	want_crouch = not want_crouch
	_hud_crouch = want_crouch


func look_direction() -> Vector3:
	return -global_transform.basis.z


func sight_dir() -> Vector3:
	if camera:
		return -camera.global_transform.basis.z
	return -global_transform.basis.z


func camera_global() -> Vector3:
	if camera:
		return camera.global_position
	return eye_position()
