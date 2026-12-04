class_name BotAI
extends Node
## BotAI — тактический ИИ ботов на NavigationAgent3D.
## Закупка по бюджету, распределение позиций на A/B/мид, перестрелки из-за
## укрытий, гранаты, установка/разминирование C4, реакция на шум.

enum State { IDLE, ADVANCE, HOLD, ENGAGE, PLANT, DEFUSE, RETREAT, INVESTIGATE }

var player: Player
var main: Node = null
var map: Node = null

var state: int = State.IDLE
var target_point: Vector3 = Vector3.ZERO
var aim_target: Node3D = null
var visible_enemy: Player = null
var last_seen_enemy: Player = null
var last_seen_pos: Vector3 = Vector3.ZERO
var reaction_timer: float = 0.0
var aim_skill: float = 0.5              # 0..1
var aim_noise: float = 0.05
var think_timer: float = 0.0
var path_timer: float = 0.0
var strafe_dir: float = 1.0
var strafe_timer: float = 0.0
var burst_shots: int = 0
var burst_pause: float = 0.0
var aggressive: float = 0.5             # 0 - кемперит, 1 - рашит
var preferred_site: String = "A"
var role: String = "support"            # entry, support, awper, lurker
var has_plan: bool = false
var plan_point: Vector3 = Vector3.ZERO
var investigate_pos: Vector3 = Vector3.ZERO
var stuck_timer: float = 0.0
var last_pos: Vector3 = Vector3.ZERO
var noise_memory: float = 0.0
var noise_pos: Vector3 = Vector3.ZERO
var hold_yaw: float = 0.0
var peek_timer: float = 0.0
var peek_active: bool = false
var strafe_wall: float = 0.0

var _waypoints: Array = []
var _wp_index: int = 0

# Реальный поиск пути по запечённой навигационной сетке карты.
var nav_agent: NavigationAgent3D
var _nav_ready: bool = false
var _nav_repush: float = 0.0


## Создаётся Player'ом после того, как бот добавлен в дерево сцены.
func setup_nav(p_parent: Node3D) -> void:
	if nav_agent != null:
		return
	nav_agent = NavigationAgent3D.new()
	nav_agent.name = "NavAgent"
	nav_agent.path_desired_distance = 1.1
	nav_agent.target_desired_distance = 0.9
	nav_agent.path_max_distance = 4.0
	nav_agent.avoidance_enabled = false
	nav_agent.radius = 0.42
	nav_agent.height = 1.7
	p_parent.add_child(nav_agent)
	nav_agent.set_physics_process(true)


## Пересчитывает маршрут к dest; возвращает следующую точку пути.
func _nav_step_to(dest: Vector3, delta: float) -> Vector3:
	if nav_agent == null:
		return dest
	_nav_repush -= delta
	if _nav_repush <= 0.0 or nav_agent.is_navigation_finished():
		_nav_repush = 0.45
		nav_agent.target_position = dest
	if nav_agent.is_navigation_finished():
		return dest
	var next := nav_agent.get_next_path_position()
	if next.is_equal_approx(Vector3.ZERO):
		return dest
	return next


func _ready() -> void:
	think_timer = randf() * 0.3
	aim_skill = randf_range(0.35, 0.9)
	aim_noise = lerpf(0.12, 0.02, aim_skill)
	aggressive = randf_range(0.25, 0.9)
	role = ["entry", "support", "support", "awper", "lurker"][randi() % 5]
	if player:
		preferred_site = "A" if randf() > 0.45 else "B"


func on_round_start() -> void:
	main = player.get_tree().get_first_node_in_group("main")
	if main:
		map = main.map
	state = State.IDLE
	has_plan = false
	visible_enemy = null
	last_seen_enemy = null
	reaction_timer = 0.0
	noise_memory = 0.0
	think_timer = randf() * 0.5
	preferred_site = "A" if randf() > 0.45 else "B"
	# некоторая вариативность точки на A/B
	var site := preferred_site
	if player.team == "T":
		_waypoints = _route_for_t(site)
	else:
		_waypoints = _route_for_ct(site)
	_wp_index = 0
	if not _waypoints.is_empty():
		target_point = _waypoints[0]
	else:
		target_point = player.global_position
	_maybe_buy()


# ---------------------------------------------------------------------------
# Магазин / экономика
# ---------------------------------------------------------------------------

func _maybe_buy() -> void:
	if main == null:
		return
	var money := player.money
	var rifle_ct := "m4a4"
	var rifle_t := "ak47"
	if player.team == "CT":
		if money >= 4700 and role == "awper":
			main.bot_buy(player, "awp")
			main.bot_buy(player, "armor_helmet")
		elif money >= 3800:
			main.bot_buy(player, rifle_ct)
			main.bot_buy(player, "armor_helmet")
			main.bot_buy(player, "flashbang")
		elif money >= 2400 and role == "entry":
			main.bot_buy(player, "deagle")
			main.bot_buy(player, "armor")
		elif money >= 1900:
			main.bot_buy(player, "armor_helmet")
			main.bot_buy(player, "flashbang")
		elif money >= 1000:
			main.bot_buy(player, "deagle")
		if money >= 4500 and role == "support":
			main.bot_buy(player, "defuse_kit")
	else:
		if money >= 4700 and role == "awper":
			main.bot_buy(player, "awp")
			main.bot_buy(player, "armor_helmet")
		elif money >= 3800:
			main.bot_buy(player, rifle_t)
			main.bot_buy(player, "armor_helmet")
			main.bot_buy(player, "flashbang")
		elif money >= 2200:
			main.bot_buy(player, "deagle")
			main.bot_buy(player, "smoke")
		elif money >= 1000:
			main.bot_buy(player, "deagle")
		if money >= 1200:
			main.bot_buy(player, "he")


# ---------------------------------------------------------------------------
# Маршруты
# ---------------------------------------------------------------------------

func _route_for_t(site: String) -> Array:
	if site == "B":
		return [
			Vector3(-27, 0, 40), Vector3(-28, 0, 24), Vector3(-28, 0, 8),
			Vector3(-28, 0, -8), Vector3(-26, 0, -30), Vector3(-32, 0, -42),
			Vector3(-34, 0, -48),
		]
	else:
		return [
			Vector3(0, 0, 40), Vector3(0, 0, 30), Vector3(0, 0, 18),
			Vector3(0, 0, 8), Vector3(0, 0, -8), Vector3(0, 0, -16),
			Vector3(15, 0, -17), Vector3(24, 0, -18), Vector3(28, 0, -26),
			Vector3(30, 0, -36), Vector3(30, 0, -42),
		]


func _route_for_ct(site: String) -> Array:
	if site == "B":
		return [
			Vector3(-10, 0, -48), Vector3(-18, 0, -40), Vector3(-24, 0, -40),
			Vector3(-27, 0, -44), Vector3(-32, 0, -44),
		]
	else:
		return [
			Vector3(10, 0, -48), Vector3(14, 0, -40), Vector3(16, 0, -36),
			Vector3(24, 0, -36), Vector3(30, 0, -40), Vector3(34, 0, -46),
		]


func _route_for_site(site: String) -> Array:
	if player.team == "T":
		return _route_for_t(site)
	return _route_for_ct(site)


func _route_to_bombsite() -> Array:
	var bomb_pos := Vector3.ZERO
	if main and main.bomb_dropped_pos != Vector3.INF:
		bomb_pos = main.bomb_dropped_pos
	if main and main.bomb_planted and main.bomb_site != "":
		return _route_for_site(main.bomb_site)
	# Идём к бомбе или на сайт
	if bomb_pos != Vector3.ZERO:
		var r := _route_for_site(map.inside_site(bomb_pos.x, bomb_pos.z) if map else "A")
		r.append(bomb_pos)
		return r
	return _route_for_site(preferred_site)


# ---------------------------------------------------------------------------
# Основной цикл
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if player == null or not player.alive:
		return
	if main == null:
		main = player.get_tree().get_first_node_in_group("main")
		if main:
			map = main.map
		return
	if main.game_paused or main.freeze_active:
		player.move_intent = Vector2.ZERO
		return
	think_timer -= delta
	if think_timer <= 0.0:
		think_timer = 0.2 + randf() * 0.2
		_perceive()
	_update_state(delta)
	_update_movement(delta)
	_update_aim(delta)
	_update_combat(delta)


func _perceive() -> void:
	# Видимость врагов: проверка прямой видимости от глаз
	var best: Player = null
	var best_score := -999.0
	var eye := player.eye_position()
	var fwd := -player.global_transform.basis.z
	for other in player.get_tree().get_nodes_in_group("players"):
		var o := other as Player
		if o == null or not o.alive or o.team == player.team:
			continue
		var to := o.chest_position() - eye
		var dist := to.length()
		if dist > 85.0:
			continue
		if _is_smoked(eye, o.chest_position()):
			continue
		var q := PhysicsRayQueryParameters3D.create(eye, o.chest_position())
		q.collision_mask = 1 | 4
		q.exclude = [player.get_rid()]
		var rel := player.get_world_3d().direct_space_state.intersect_ray(q)
		var see := rel.is_empty()
		if not see:
			# проверим голову
			var q2 := PhysicsRayQueryParameters3D.create(eye, o.head_position())
			q2.collision_mask = 1 | 4
			q2.exclude = [player.get_rid()]
			see = player.get_world_3d().direct_space_state.intersect_ray(q2).is_empty()
		if not see:
			continue
		var facing := to.normalized().dot(fwd)
		var score := dist * (0.5 + facing * 0.5)
		if o == last_seen_enemy:
			score *= 0.7
		if best == null or score < best_score:
			best = o
			best_score = score
	visible_enemy = best
	if best != null:
		if last_seen_enemy != best:
			reaction_timer = lerpf(0.55, 0.12, aim_skill) + randf() * 0.15
		last_seen_enemy = best
		last_seen_pos = best.global_position


func _is_smoked(from: Vector3, to: Vector3) -> bool:
	if main == null:
		return false
	for s in main.smoke_nodes:
		if not is_instance_valid(s):
			continue
		var c: Vector3 = s.global_position + Vector3(0, 1.2, 0)
		var r := float(s.get_meta("smoke_radius", 2.6))
		var ab := to - from
		var t := clampf((c - from).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		if (from + ab * t).distance_to(c) < r * 0.85:
			return true
	return false


func _update_state(delta: float) -> void:
	var bomb_site := ""
	if main:
		bomb_site = main.bomb_site if main.bomb_planted else ""
	if visible_enemy != null:
		if state != State.ENGAGE:
			state = State.ENGAGE
			reaction_timer = maxf(reaction_timer, 0.05)
		return
	# нет видимого врага — решаем по задаче
	if player.has_bomb and not (main and main.bomb_planted):
		var site: String = String(main.bomb_target_site) if main else "A"
		var inside: String = String(map.inside_site(player.global_position.x, player.global_position.z)) if map else ""
		if inside == site:
			state = State.PLANT
			return
		else:
			if not has_plan or _dist(player.global_position, _waypoints[-1] if not _waypoints.is_empty() else Vector3.ZERO) < 1.5:
				_waypoints = _route_for_site(site)
				_wp_index = 0
				has_plan = true
			state = State.ADVANCE
			return
	if player.team == "CT" and main and main.bomb_planted:
		var defuse_zone: String = String(map.inside_site(player.global_position.x, player.global_position.z)) if map else ""
		if defuse_zone == bomb_site:
			state = State.DEFUSE
			return
		else:
			_waypoints = _route_for_site(bomb_site)
			_wp_index = 0
			state = State.ADVANCE
			return
	if noise_memory > 0.0:
		state = State.INVESTIGATE
		return
	if main and main.freeze_active:
		state = State.IDLE
		return
	# Обычное продвижение по маршруту
	if _waypoints.is_empty():
		_waypoints = _route_for_site(preferred_site)
		_wp_index = 0
	state = State.ADVANCE


func _update_movement(delta: float) -> void:
	var dest := Vector3.ZERO
	var moving := false
	match state:
		State.IDLE:
			player.move_intent = Vector2.ZERO
			player.walk_mode = false
			return
		State.ADVANCE:
			dest = _current_waypoint()
			moving = true
			player.walk_mode = _should_walk()
		State.HOLD:
			dest = plan_point
			moving = _dist(player.global_position, plan_point) > 0.6
			player.walk_mode = true
		State.INVESTIGATE:
			dest = noise_pos
			moving = _dist(player.global_position, noise_pos) > 1.6
			player.walk_mode = false
		State.ENGAGE:
			# стрейф в перестрелке / отход за укрытие
			dest = player.global_position
			moving = false
			_combat_strafe(delta)
		State.PLANT:
			dest = player.global_position
			player.move_intent = Vector2.ZERO
			if main and not main.plant_in_progress_for(player):
				main.start_plant(player)
			return
		State.DEFUSE:
			player.move_intent = Vector2.ZERO
			if main and not main.defuse_in_progress_for(player):
				main.start_defuse(player)
			return
		State.RETREAT:
			dest = _retreat_point()
			moving = true
	if moving:
		_move_towards(dest, delta)
	else:
		player.move_intent = Vector2.ZERO
	# проверка застревания
	if player.move_speed_now < 0.4 and moving:
		stuck_timer += delta
		if stuck_timer > 1.2:
			stuck_timer = 0.0
			_jump_unstick()
	else:
		stuck_timer = 0.0
	# обновление waypoint
	if state == State.ADVANCE and not _waypoints.is_empty():
		if _dist(player.global_position, _waypoints[_wp_index]) < 2.0:
			_wp_index += 1
			if _wp_index >= _waypoints.size():
				_wp_index = _waypoints.size() - 1
				if player.team == "T":
					_waypoints = _route_for_site(main.bomb_target_site if main else "A")
					_wp_index = 0
				else:
					state = State.HOLD
					plan_point = player.global_position
					hold_yaw = player.yaw


func _current_waypoint() -> Vector3:
	if _waypoints.is_empty():
		return player.global_position
	return _waypoints[clampi(_wp_index, 0, _waypoints.size() - 1)]


func _should_walk() -> bool:
	# Близко к точке / в засаде — тише
	if state == State.ENGAGE or state == State.RETREAT:
		return false
	return player.global_position.distance_to(_current_waypoint()) < 6.0 and randf() > 0.5


func _move_towards(dest: Vector3, delta: float) -> void:
	dest = _nav_step_to(dest, delta)
	var to := dest - player.global_position
	to.y = 0
	if to.length() < 0.5:
		player.move_intent = Vector2.ZERO
		return
	var desired_world := to.normalized()
	# Преобразуем мировое направление в локальный ввод
	var local := player.global_transform.basis.inverse() * desired_world
	var mi := Vector2(local.x, -local.z)
	if mi.length() > 1.0:
		mi = mi.normalized()
	# поворот корпуса/камеры к движению если нет цели
	if visible_enemy == null:
		var want_yaw := atan2(-desired_world.x, -desired_world.z)
		player.yaw = lerp_angle(player.yaw, want_yaw, clampf(delta * 6.0, 0.0, 1.0))
	player.move_intent = mi
	# прыжок через препятствие
	if stuck_timer > 0.5 and player.is_on_floor():
		player.jump_queued = true


func _retreat_point() -> Vector3:
	# назад от врага
	if last_seen_enemy != null:
		var away := (player.global_position - last_seen_enemy.global_position).normalized()
		return player.global_position + away * 6.0
	return player.global_position


func _jump_unstick() -> void:
	player.jump_queued = true
	# обнулить waypoint, чтобы перестроить маршрут
	_wp_index = maxi(0, _wp_index - 1)


func _combat_strafe(delta: float) -> void:
	strafe_timer -= delta
	if strafe_timer <= 0.0:
		strafe_timer = randf_range(0.3, 0.8)
		strafe_dir = -strafe_dir
		if randf() < 0.25:
			player.jump_queued = true
	player.move_intent = Vector2(strafe_dir * 0.8, 0.15)
	player.walk_mode = false


# ---------------------------------------------------------------------------
# Прицеливание и стрельба
# ---------------------------------------------------------------------------

func _update_aim(delta: float) -> void:
	var target: Node3D = null
	if visible_enemy != null:
		target = visible_enemy
	elif noise_memory > 0.0 or state == State.INVESTIGATE:
		target = null
		noise_memory = maxf(0.0, noise_memory - delta)
	var want_yaw := player.yaw
	var want_pitch := player.pitch
	if target != null:
		var aim_pos: Vector3 = target.head_position() if aim_skill > 0.55 and randf() > 0.35 else target.chest_position()
		# добавляем ошибку прицеливания
		aim_pos += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * aim_noise * target.global_position.distance_to(player.global_position) * 0.12
		var to := aim_pos - player.eye_position()
		want_yaw = atan2(-to.x, -to.z)
		want_pitch = atan2(to.y, Vector2(to.x, to.z).length())
	elif state == State.INVESTIGATE:
		var to2 := noise_pos - player.eye_position()
		want_yaw = atan2(-to2.x, -to2.z)
		want_pitch = atan2(to2.y, Vector2(to2.x, to2.z).length())
	# поворот с ограниченной скоростью
	var turn_speed := lerpf(6.0, 18.0, aim_skill)
	player.yaw = lerp_angle(player.yaw, want_yaw, clampf(delta * turn_speed, 0.0, 1.0))
	player.pitch = lerpf(player.pitch, want_pitch, clampf(delta * turn_speed, 0.0, 1.0))
	player.rotation.y = player.yaw
	if player.pitch_node:
		player.pitch_node.rotation.x = player.pitch


func _update_combat(delta: float) -> void:
	if player.weapon_system == null:
		return
	reaction_timer = maxf(0.0, reaction_timer - delta)
	var ws := player.weapon_system
	if visible_enemy != null:
		# прицеливаемся заново, если враг пропал
		if reaction_timer > 0.0:
			ws.trigger_pressed = false
			return
		var dist := player.global_position.distance_to(visible_enemy.global_position)
		# выбор оружия
		if dist > 30.0 and player.primary == "awp" and ws.zoom_level == 0:
			ws.zoom_in()
		if dist < 6.0 and player.primary == "":
			pass
		# AWP: не двигаться при выстреле
		if ws.current_id == "awp":
			player.move_intent = Vector2.ZERO
		# стрельба: короткие очереди, пауза
		if burst_pause > 0.0:
			burst_pause -= delta
			ws.trigger_pressed = false
			return
		var d := WeaponData.get_data(ws.current_id)
		var auto := bool(d["auto"])
		if auto:
			burst_shots += 1
			ws.trigger_pressed = true
			if burst_shots > randi_range(3, 8):
				burst_shots = 0
				burst_pause = randf_range(0.15, 0.4)
				ws.trigger_pressed = false
		else:
			# одиночные выстрелы с интервалом
			ws.trigger_pressed = true
			player.set_meta("trigger_consumed", false)
		# граната с шансом
		if randf() < 0.0025 and player.grenade_total() > 0:
			_throw_tactical_grenade(dist)
		# перезарядка
		if int(ws.ammo.get(ws.current_id, 0)) <= 0:
			ws.try_reload()
		# если патронов нет вообще — берём нож и идём в упор
		if int(ws.reserve.get(ws.current_id, 0)) <= 0 and int(ws.ammo.get(ws.current_id, 0)) <= 0 \
				and ws.current_id != "knife":
			player.switch_slot(3)
	else:
		ws.trigger_pressed = false
		burst_pause = 0.0
		# прицел в покое
		if state == State.HOLD:
			player.yaw = lerp_angle(player.yaw, hold_yaw, 0.01)


func _throw_tactical_grenade(dist: float) -> void:
	var ws := player.weapon_system
	var prev_slot := player.current_slot
	player.switch_slot(4)
	ws.fire_cd = 0.0
	ws.trigger_pressed = true
	player.set_meta("trigger_consumed", false)
	# одиночная попытка броска
	if player.grenade_total() > 0:
		ws.throw_grenade(player.grenade_kind)
	player.switch_slot(prev_slot)


# ---------------------------------------------------------------------------
# Внешние события
# ---------------------------------------------------------------------------

func on_hit_confirmed(victim: Player, headshot: bool, killed: bool) -> void:
	# небольшой "тап" по противнику, если не убили
	if not killed and victim != null:
		last_seen_enemy = victim
		last_seen_pos = victim.global_position


func on_noise(pos: Vector3, strength: float) -> void:
	if strength < 0.2:
		return
	var d := player.global_position.distance_to(pos)
	if d > 30.0 * strength:
		return
	noise_pos = pos
	noise_memory = 3.0
	if state == State.ADVANCE:
		state = State.INVESTIGATE


func on_damaged(amount: int, attacker: Player) -> void:
	if attacker == null:
		return
	# агрессивный бот разворачивается на стрелка
	last_seen_enemy = attacker
	last_seen_pos = attacker.global_position
	noise_pos = attacker.global_position
	noise_memory = 3.5
	if aggressive > 0.5:
		visible_enemy = attacker
		reaction_timer = 0.15
	elif state != State.ENGAGE:
		state = State.RETREAT


func grenade_velocity(from: Vector3) -> Vector3:
	# Бросок в направлении точки на землю впереди
	var dir := -player.global_transform.basis.z
	var to := player.global_position + dir * 12.0 - from
	to.y = 0.0
	var t := 1.5
	return Vector3(to.x / t, 4.2, to.z / t)


func _dist(a: Vector3, b: Vector3) -> float:
	var d := a - b
	d.y = 0
	return d.length()
