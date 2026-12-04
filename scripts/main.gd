extends Node3D
## Main — управление матчем 5v5 Bombsite Defusal.
## Фриз-тайм 10с, раунд 1:55, бомба 40с, экономика CS, смена сторон,
## боты, бомба (плант/дефьюз), kill feed, победа.

const ROUND_TIME := 115.0
const FREEZE_TIME := 10.0
const BOMB_TIME := 40.0
const DEFUSE_TIME := 10.0
const DEFUSE_KIT_TIME := 5.0
const PLANT_TIME := 3.2
const ROUND_END_DELAY := 5.0
const HALF_ROUNDS := 12

const TEX := preload("res://scripts/proc_textures.gd")

# Ссылки
var map: MapBuilder
var hud: Node
var player: Player
var bots: Array = []
var all_players: Array = []
var world_env: WorldEnvironment

# Раунд
var round_number: int = 0
var freeze_active: bool = true
var round_active: bool = false
var round_over: bool = false
var game_paused: bool = false
var round_time_left: float = ROUND_TIME
var freeze_time_left: float = FREEZE_TIME
var score_ct: int = 0
var score_t: int = 0
var round_end_timer: float = 0.0
var round_winner: String = ""
var round_reason: String = ""
var match_over: bool = false

# Бомба
var bomb_carrier: Player = null
var bomb_planted: bool = false
var bomb_pos: Vector3 = Vector3.ZERO
var bomb_timer: float = 0.0
var bomb_site: String = ""
var bomb_target_site: String = "A"
var bomb_dropped_pos: Vector3 = Vector3.INF
var bomb_beep_acc: float = 0.0
var bomb_node: Node3D
var defusing_player: Player = null
var planting_player: Player = null
var plant_progress_owner: float = 0.0
var defuse_progress_owner: float = 0.0
var ct_defuse_attempts: int = 0

# Гранаты / дым
var smoke_nodes: Array = []
var grenades: Array = []

# Kill feed
var recent_kills: Array = []

# Время/детали
var _next_round_timer := 0.0
var _round_kills_ct := 0
var _round_kills_t := 0
var _last_round_losses_ct := 0
var _last_round_losses_t := 0
var _auto_switch_done := false
var _fps_accum := 0.0
var _fps_frames := 0
var _fps := 0.0
var _finish_pending := false


func _ready() -> void:
	add_to_group("main")
	randomize()
	_parse_args()
	_build_world()
	_spawn_players()
	_build_bomb_object()
	_setup_hud()
	GameState.reset_match_state()
	if GameState.player_team == "T":
		GameState.player_secondary = "glock"
		GameState.player_primary = ""
	else:
		GameState.player_secondary = "usp_s"
		GameState.player_primary = ""
	start_round()
	if "--autotest" in OS.get_cmdline_user_args() or "--autotest" in OS.get_cmdline_args():
		_start_autotest()


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--team="):
			GameState.player_team = arg.split("=")[1]
		elif arg == "--bot-only":
			pass


# ---------------------------------------------------------------------------
# Мир
# ---------------------------------------------------------------------------

func _build_world() -> void:
	# Солнце — яркий дневной свет с мягкими тенями
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-42, -38, 0)
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 90.0
	sun.shadow_blur = 2.5
	sun.light_angular_distance = 1.4
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.6
	add_child(sun)
	var sun2 := DirectionalLight3D.new()
	sun2.name = "FillLight"
	sun2.rotation_degrees = Vector3(-20, 140, 0)
	sun2.light_color = Color(0.62, 0.72, 0.9)
	sun2.light_energy = 0.25
	sun2.shadow_enabled = false
	add_child(sun2)

	# Небо с дымкой
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.53, 0.78)
	sky_mat.sky_horizon_color = Color(0.76, 0.8, 0.83)
	sky_mat.sky_curve = 0.12
	sky_mat.ground_bottom_color = Color(0.42, 0.37, 0.3)
	sky_mat.ground_horizon_color = Color(0.76, 0.7, 0.58)
	sky_mat.sun_angle_max = 18.0
	sky_mat.sun_curve = 0.08
	sky_mat.sky_energy_multiplier = 1.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.65
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.ssao_enabled = false
	# Mobile-рендерер в Godot 4.3 не поддерживает glow — на нём он молча игнорируется,
	# поэтому свечение оставлено только для десктопного форвард-рендера.
	env.glow_enabled = false
	env.fog_enabled = true
	env.fog_light_color = Color(0.79, 0.78, 0.72)
	env.fog_density = 0.0028
	env.fog_sky_affect = 0.35
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.04
	env.adjustment_saturation = 1.02
	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	# Карта
	map = MapBuilder.new()
	map.name = "DustMap"
	add_child(map)
	map.build()

	# Игроки
	GameState.player_node = null


func _spawn_players() -> void:
	var my_team := GameState.player_team
	var enemy_team := "T" if my_team == "CT" else "CT"
	var ct_names := ["Roland", "Hawk", "Steel", "Viper", "Bishop"]
	var t_names := ["Drake", "Cobra", "Rex", "Ghost", "Mamba"]
	# человек
	player = Player.new()
	player.setup(GameState.player_name, my_team, false, 0)
	player.is_bot = false
	add_child(player)
	GameState.player_node = player
	player.money = GameState.player_money
	player.armor = GameState.player_armor
	player.helmet = GameState.player_helmet
	player.defuse_kit = GameState.player_has_defuse_kit
	player.primary = GameState.player_primary
	player.secondary = GameState.player_secondary
	player.grenades = GameState.player_grenades.duplicate()
	all_players.append(player)
	_connect_player(player)
	Sfx.set_listener(player.camera)
	# союзники
	for i in 4:
		var b := Player.new()
		var nm: String = String(ct_names[i]) if my_team == "CT" else String(t_names[i])
		b.setup(nm, my_team, true, i + 1)
		add_child(b)
		b.money = 800
		bots.append(b)
		all_players.append(b)
		_connect_player(b)
	# враги
	for i in 5:
		var e := Player.new()
		var nm: String = String(t_names[i]) if enemy_team == "T" else String(ct_names[i])
		e.setup(nm + "", enemy_team, true, i + 5)
		add_child(e)
		e.money = 800
		bots.append(e)
		all_players.append(e)
		_connect_player(e)


func _connect_player(p: Player) -> void:
	p.damaged.connect(_on_player_damaged.bind(p), CONNECT_DEFERRED)
	p.died.connect(_on_player_died)
	p.killed_someone.connect(_on_kill_feed)
	p.footstep.connect(_on_player_footstep)
	if p.weapon_system:
		p.weapon_system.shot_noise.connect(_on_shot_noise)


## Звук выстрела слышат боты поблизости — они идут проверять шум.
func _on_shot_noise(pos: Vector3) -> void:
	for b in all_players:
		if b == player or not b.is_bot or not b.alive or b.bot_ai == null:
			continue
		if b.global_position.distance_to(pos) > 42.0:
			continue
		b.bot_ai.on_noise(pos, 0.8)


## Шаги выдают позицию: бегущий слышен дальше, чем идущий шагом.
func _on_player_footstep(pos: Vector3, loud: bool) -> void:
	var radius := 17.0 if loud else 6.0
	for b in all_players:
		if not b.is_bot or not b.alive or b.bot_ai == null:
			continue
		if b.global_position.distance_to(pos) > radius:
			continue
		b.bot_ai.on_noise(pos, 0.45 if loud else 0.2)


func _build_bomb_object() -> void:
	bomb_node = Node3D.new()
	bomb_node.name = "BombObject"
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.34, 0.12, 0.24)
	mi.mesh = box
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.18, 0.16, 0.12)
	m.roughness = 0.6
	m.metallic = 0.2
	mi.material_override = m
	bomb_node.add_child(mi)
	# красный огонёк C4
	var led := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.022
	s.height = 0.044
	led.mesh = s
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(1, 0.1, 0.05)
	lm.emission_enabled = true
	lm.emission = Color(1, 0.1, 0.05)
	lm.emission_energy_multiplier = 4.0
	led.material_override = lm
	led.name = "LED"
	led.position = Vector3(0, 0.09, 0)
	bomb_node.add_child(led)
	bomb_node.visible = false
	add_child(bomb_node)


func _setup_hud() -> void:
	var hud_script := load("res://scripts/hud.gd")
	hud = Control.new()
	hud.set_script(hud_script)
	hud.name = "HUD"
	add_child(hud)
	hud.call("setup", self)


# ---------------------------------------------------------------------------
# Старт/конец раунда
# ---------------------------------------------------------------------------

func start_round() -> void:
	round_number += 1
	GameState.round_number = round_number
	round_over = false
	round_active = false
	freeze_active = true
	freeze_time_left = FREEZE_TIME
	round_time_left = ROUND_TIME
	bomb_planted = false
	bomb_carrier = null
	bomb_site = ""
	planting_player = null
	defusing_player = null
	plant_progress_owner = 0.0
	defuse_progress_owner = 0.0
	ct_defuse_attempts = 0
	bomb_target_site = "A" if randf() > 0.5 else "B"
	bomb_dropped_pos = Vector3.INF
	smoke_nodes.clear()
	grenades.clear()
	recent_kills.clear()
	_auto_switch_done = false
	GameState.ct_score = score_ct
	GameState.t_score = score_t
	if hud:
		hud.call("on_round_start", round_number, score_ct, score_t)
	_respawn_all()
	_assign_bomb()
	# восстановление брони у бойцов с деньгами (покупают боты)
	if player:
		player.armor = GameState.player_armor
		player.helmet = GameState.player_helmet
		player.health = 100
		player.defuse_kit = GameState.player_has_defuse_kit
		player.primary = GameState.player_primary
		player.secondary = GameState.player_secondary
		player.set_secondary(GameState.player_secondary)
		player.current_slot = 1 if player.primary != "" else 2
		player.grenades = GameState.player_grenades.duplicate()
		player.has_bomb = (bomb_carrier != null and bomb_carrier == player)
		if player.weapon_system:
			player.weapon_system.ammo.clear()
			player.weapon_system.reserve.clear()
			player.weapon_system.on_round_start()
		player.money = GameState.player_money
	Sfx.play_2d("round_start", -8.0)
	if hud:
		hud.call("show_center_msg", "РАУНД %d" % round_number, "%d : %d" % [score_ct, score_t], 2.0)
		hud.call("update_scores", score_ct, score_t)


func _respawn_all() -> void:
	var ct_spawns := map.ct_spawns.duplicate()
	var t_spawns := map.t_spawns.duplicate()
	ct_spawns.shuffle()
	t_spawns.shuffle()
	var ci := 0
	var ti := 0
	for p in all_players:
		var pos: Vector3
		var look_yaw: float
		if p.team == "CT":
			pos = map.ct_spawns[ci % map.ct_spawns.size()] + Vector3(randf_range(-0.6, 0.6), 0, randf_range(-0.4, 0.4))
			look_yaw = PI
			ci += 1
		else:
			pos = map.t_spawns[ti % map.t_spawns.size()] + Vector3(randf_range(-0.6, 0.6), 0, randf_range(-0.4, 0.4))
			look_yaw = 0.0
			ti += 1
		p.reset_for_round(pos, look_yaw)
	# у ботов покупка каждый раунд


func _assign_bomb() -> void:
	var t_list: Array = []
	for p in all_players:
		if p.team == "T" and p.alive:
			t_list.append(p)
	if t_list.is_empty():
		return
	t_list.shuffle()
	bomb_carrier = t_list[0]
	bomb_carrier.has_bomb = true
	if bomb_carrier == player:
		if hud:
			hud.call("show_center_msg", "ВЫ НЕСЁТЕ C4", "Дойдите до точки A или B и заложите", 3.0)
	for b in bots:
		if b.is_bot and b.bot_ai:
			b.bot_ai.on_round_start()
			# бот-носитель идёт на сайт
	if bomb_carrier != null and bomb_carrier.bot_ai:
		bomb_carrier.bot_ai.preferred_site = bomb_target_site


# ---------------------------------------------------------------------------
# Обновление
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	_fps_accum += delta
	_fps_frames += 1
	if _fps_accum > 0.5:
		_fps = _fps_frames / _fps_accum
		_fps_accum = 0.0
		_fps_frames = 0
	_update_hud(delta)
	if match_over:
		return
	if freeze_active:
		freeze_time_left -= delta
		if freeze_time_left <= 0.0:
			freeze_active = false
			round_active = true
			_freezetime_over()
		return
	if round_over:
		round_end_timer -= delta
		if round_end_timer <= 0.0:
			_end_round_finish()
		return
	if not round_active:
		return
	round_time_left -= delta
	if bomb_planted:
		bomb_timer -= delta
		_update_bomb_beep(delta)
		if bomb_timer <= 0.0:
			_bomb_exploded()
			return
	else:
		if risk_timeout():
			_time_expired()
			return
	# обновление дымов и действий с бомбой
	_update_smokes(delta)
	_process_plant(delta)
	_process_defuse(delta)


func _freezetime_over() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if hud:
		hud.call("show_center_msg", "", "", 0.1)
	Sfx.play_2d("round_start", -6.0)


func _update_hud(delta: float) -> void:
	if hud == null:
		return
	hud.call("update_clock", round_time_left if not freeze_active else freeze_time_left, bomb_planted, freeze_active)
	hud.call("update_bomb_timer", bomb_timer if bomb_planted else -1.0)
	hud.call("update_player_hud", player.health, player.armor, player.helmet,
			player.current_weapon_id(), player.weapon_system.ammo.get(player.weapon_system.current_id, 0) if player.weapon_system else 0,
			player.weapon_system.reserve.get(player.weapon_system.current_id, 0) if player.weapon_system else 0,
			GameState.player_money, player.grenade_total())
	if player.plant_progress > 0.0:
		hud.call("show_action_progress", "УСТАНОВКА C4", player.plant_progress / PLANT_TIME)
	elif player.defuse_progress > 0.0:
		var total := DEFUSE_KIT_TIME if player.defuse_kit else DEFUSE_TIME
		hud.call("show_action_progress", "РАЗМИНИРОВАНИЕ", player.defuse_progress / total)
	else:
		hud.call("show_action_progress", "", 0.0)


func risk_timeout() -> bool:
	return round_time_left <= 0.0


func _time_expired() -> void:
	# время раунда истекло и бомба не заложена — победа CT
	_end_round("CT", "Время вышло")
	if hud:
		hud.call("show_center_msg", "ВРЕМЯ ВЫШЛО", "Террористы не успели заложить бомбу", 3.0)


func _update_bomb_beep(delta: float) -> void:
	var led := bomb_node.get_node_or_null("LED") as MeshInstance3D
	if led:
		var interval := clampf(bomb_timer / BOMB_TIME * 0.9, 0.12, 1.0)
		bomb_beep_acc += delta
		if bomb_beep_acc >= interval:
			bomb_beep_acc = 0.0
			Sfx.play_at("beep", bomb_pos, 2.0)
			if led.material_override is StandardMaterial3D:
				var mat := led.material_override as StandardMaterial3D
				mat.emission_energy_multiplier = 8.0
				get_tree().create_timer(0.15).timeout.connect(func():
					if is_instance_valid(mat):
						mat.emission_energy_multiplier = 1.4
				)


func _bomb_exploded() -> void:
	bomb_planted = false
	Effects.explosion(self, bomb_pos)
	Sfx.play_2d("explosion", 8.0)
	# урон всем в радиусе
	for p in all_players:
		if not p.alive:
			continue
		var d: float = p.global_position.distance_to(bomb_pos)
		if d < 30.0:
			var dmg := int(300 * (1.0 - d / 30.0))
			p.take_damage(dmg, null, "chest", "c4", false)
	_start_round_end_sequence("T", "Бомба взорвана")
	if hud:
		hud.call("show_center_msg", "ТЕРРОРИСТЫ ПОБЕДИЛИ", "Бомба взорвана", 4.0)


func _end_round(winner: String, reason: String) -> void:
	_start_round_end_sequence(winner, reason)


func _start_round_end_sequence(winner: String, reason: String) -> void:
	if round_over:
		return
	round_over = true
	round_active = false
	round_winner = winner
	round_reason = reason
	round_end_timer = ROUND_END_DELAY
	if winner == "CT":
		score_ct += 1
		_last_round_losses_t += 1
		_last_round_losses_ct = 0
	else:
		score_t += 1
		_last_round_losses_ct += 1
		_last_round_losses_t = 0
	GameState.ct_score = score_ct
	GameState.t_score = score_t
	_award_round_money(winner)
	if hud:
		hud.call("update_scores", score_ct, score_t)
		hud.call("round_end", winner, reason)
	Sfx.play_2d("win" if winner == GameState.player_team else "lose", -4.0)
	# проверка победы матча
	var max_score := maxi(score_ct, score_t)
	if (score_ct >= HALF_ROUNDS or score_t >= HALF_ROUNDS) and absi(score_ct - score_t) >= 1:
		# 12 раундов (в оригинале 13, но по требованию — 12)
		if score_ct >= 12 or score_t >= 12:
			_finish_match()


func _award_round_money(winner: String) -> void:
	for p in all_players:
		var award := 0
		if p.team == winner:
			award = 3250
		else:
			var loss_streak := _last_round_losses_ct if p.team == "CT" else _last_round_losses_t
			# CS:GO бонус за поражение растёт при серии поражений
			var base := 1400
			var bonus := 500 * clampi(loss_streak - 1, 0, 3)
			award = base + bonus
		if p == player:
			GameState.add_money(award)
			player.money = GameState.player_money
			if p.team == winner:
				GameState.rounds_mvp += 1
		else:
			p.money = mini(p.money + award, 16000)
		# бомба: награды за установку/разминирование уже применены в момент действия


func _end_round_finish() -> void:
	if match_over:
		return
	if _finish_pending:
		_apply_finish_match()
		return
	# смена сторон на 12-м раунде (вторая половина)
	if round_number == HALF_ROUNDS:
		_swap_sides()
	start_round()


func _swap_sides() -> void:
	# Смена сторон CT/T, сброс денег до 800
	var _tmp_score := score_ct
	score_ct = score_t
	score_t = _tmp_score
	GameState.player_team = "T" if GameState.player_team == "CT" else "CT"
	GameState.player_money = 800
	GameState.player_primary = ""
	GameState.player_armor = 0
	GameState.player_helmet = false
	GameState.player_has_defuse_kit = false
	GameState.player_secondary = "glock" if GameState.player_team == "T" else "usp_s"
	GameState.player_grenades = {"he": 0, "flash": 0, "smoke": 0}
	# Смена команд для игрока и ботов
	var new_team := GameState.player_team
	player.team = new_team
	player.money = 800
	player.secondary = GameState.player_secondary
	player.set_secondary(GameState.player_secondary)
	player.primary = ""
	player.armor = 0
	player.helmet = false
	player.defuse_kit = false
	var allied_names := ["Roland", "Hawk", "Steel", "Viper", "Bishop"] if new_team == "CT" else ["Drake", "Cobra", "Rex", "Ghost", "Mamba"]
	var enemy_names := ["Drake", "Cobra", "Rex", "Ghost", "Mamba"] if new_team == "CT" else ["Roland", "Hawk", "Steel", "Viper", "Bishop"]
	var ally_i := 0
	var enemy_i := 0
	for b in bots:
		# первые 4 - союзники игрока

		if bots.find(b) < 4:
			b.team = new_team
			b.display_name = allied_names[ally_i % allied_names.size()]
			ally_i += 1
		else:
			b.team = "T" if new_team == "CT" else "CT"
			b.display_name = enemy_names[enemy_i % enemy_names.size()]
			enemy_i += 1
		b.money = 800
		b.secondary = "usp_s" if b.team == "CT" else "glock"
		b.set_secondary(b.secondary)
		b.primary = ""
		b.armor = 0
		b.helmet = false
		b.defuse_kit = false
		b.label.text = b.display_name
		b.label.modulate = Color(0.6, 0.85, 1.0) if b.team == "CT" else Color(1.0, 0.78, 0.5)
	if hud:
		hud.call("update_scores", score_ct, score_t)
		hud.call("show_center_msg", "СМЕНА СТОРОН", "Вы играете за " + ("СПЕЦНАЗ" if new_team == "CT" else "ТЕРРОРИСТОВ"), 4.0)


func _finish_match() -> void:
	_finish_pending = true


func _apply_finish_match() -> void:
	match_over = true
	GameState.match_over = true
	GameState.player_won = (GameState.player_team == "T" and score_t > score_ct) or (GameState.player_team == "CT" and score_ct > score_t)
	if hud:
		hud.call("match_end", GameState.player_won, score_ct, score_t)


# ---------------------------------------------------------------------------
# Бомба: закладка
# ---------------------------------------------------------------------------

func start_plant(p: Player) -> void:
	if not round_active or bomb_planted or freeze_active:
		return
	if not p.has_bomb or not p.alive or p.team != "T":
		return
	var site := map.inside_site(p.global_position.x, p.global_position.z)
	if site == "":
		if p == player and hud:
			hud.call("show_center_msg", "НУЖНА ТОЧКА ЗАКЛАДКИ", "Заложите бомбу на A или B", 1.5)
		return
	planting_player = p
	p.input_enabled = false
	p.set_meta("plant_site", site)


func plant_in_progress_for(p: Player) -> bool:
	return planting_player == p


func cancel_actions(p: Player) -> void:
	if planting_player == p:
		planting_player = null
		p.plant_progress = 0.0
	if defusing_player == p:
		defusing_player = null
		p.defuse_progress = 0.0


func _process_plant(delta: float) -> void:
	if planting_player == null:
		return
	var p := planting_player
	if not p.alive or not p.has_bomb or not round_active:
		cancel_actions(p)
		if p.alive:
			p.input_enabled = true
		return
	p.plant_progress += delta
	# бот не должен двигаться при планте
	p.move_intent = Vector2.ZERO
	if p.plant_progress >= PLANT_TIME:
		p.plant_progress = 0.0
		p.input_enabled = true
		_do_plant(p)
		planting_player = null


func _do_plant(p: Player) -> void:
	bomb_planted = true
	bomb_pos = p.global_position + Vector3(0, 0.07, 0)
	bomb_site = map.inside_site(bomb_pos.x, bomb_pos.z)
	bomb_timer = BOMB_TIME
	p.has_bomb = false
	bomb_node.global_position = bomb_pos
	bomb_node.visible = true
	bomb_dropped_pos = Vector3.INF
	bomb_beep_acc = 0.0
	# награда за установку
	if p == player:
		GameState.add_money(800)
		GameState.bombs_planted += 1
		player.money = GameState.player_money
		player.planted.emit()
	else:
		p.money = mini(p.money + 800, 16000)
	Sfx.play_2d("planted_alert", -3.0)
	if hud:
		hud.call("show_center_msg", "БОМБА УСТАНОВЛЕНА", "Точка %s" % bomb_site, 3.0)
		hud.call("bomb_planted", bomb_site)
	# боты CT бегут на бомбу
	for b in bots:
		if b.team == "CT" and b.bot_ai:
			b.bot_ai.state = BotAI.State.ADVANCE
			b.bot_ai._waypoints = b.bot_ai._route_for_site(bomb_site)
			b.bot_ai._wp_index = 0
	for b in bots:
		if b.team == "T" and b.bot_ai and b != p:
			b.bot_ai.state = BotAI.State.HOLD
			b.bot_ai.plan_point = b.global_position


# ---------------------------------------------------------------------------
# Бомба: разминирование
# ---------------------------------------------------------------------------

func start_defuse(p: Player) -> void:
	if not bomb_planted or not p.alive or p.team != "CT" or freeze_active:
		return
	if p.global_position.distance_to(bomb_pos) > 2.2:
		if p == player and hud:
			hud.call("show_center_msg", "СЛИШКОМ ДАЛЕКО", "Подойдите к бомбе", 1.0)
		return
	defusing_player = p
	p.input_enabled = false


func defuse_in_progress_for(p: Player) -> bool:
	return defusing_player == p


func _process_defuse(delta: float) -> void:
	if defusing_player == null:
		return
	var p := defusing_player
	if not p.alive or not bomb_planted:
		cancel_actions(p)
		return
	if p.global_position.distance_to(bomb_pos) > 2.6:
		p.defuse_progress = 0.0
		defusing_player = null
		p.input_enabled = true
		if p == player and hud:
			hud.call("show_center_msg", "РАЗМИНИРОВАНИЕ ПРЕРВАНО", "", 1.0)
		return
	p.move_intent = Vector2.ZERO
	p.defuse_progress += delta
	var total := DEFUSE_KIT_TIME if p.defuse_kit else DEFUSE_TIME
	if p.defuse_progress >= total:
		p.defuse_progress = 0.0
		p.input_enabled = true
		_do_defuse(p)
		defusing_player = null


func _do_defuse(p: Player) -> void:
	bomb_planted = false
	bomb_node.visible = false
	if p == player:
		GameState.add_money(300)
		GameState.bombs_defused += 1
		player.money = GameState.player_money
		player.defused.emit()
	else:
		p.money = mini(p.money + 300, 16000)
	Sfx.play_2d("planted_alert", -2.0)
	_start_round_end_sequence("CT", "Бомба разминирована")
	if hud:
		hud.call("show_center_msg", "БОМБА РАЗМИНИРОВАНА", "Спецназ победил", 4.0)


# ---------------------------------------------------------------------------
# Динамические объекты
# ---------------------------------------------------------------------------

func spawn_grenade(kind: String, pos: Vector3, vel: Vector3, thrower: Player) -> void:
	var g := Grenade.new()
	g.setup(kind, thrower, self)
	g.position = pos
	add_child(g)
	g.linear_velocity = vel
	g.angular_velocity = Vector3(randf_range(-4, 4), randf_range(-4, 4), randf_range(-4, 4))
	grenades.append(g)
	Sfx.play_at("whizz", pos, -4.0)


func register_smoke(node: Node3D) -> void:
	smoke_nodes.append(node)
	Sfx.smoke_hiss(true)
	var tw := node.create_tween()
	tw.tween_interval(15.0)
	tw.tween_callback(func():
		if node in smoke_nodes:
			smoke_nodes.erase(node)
			if smoke_nodes.is_empty():
				Sfx.smoke_hiss(false)
		if is_instance_valid(node):
			node.queue_free()
	)


func _update_smokes(delta: float) -> void:
	for s in smoke_nodes.duplicate():
		if not is_instance_valid(s):
			smoke_nodes.erase(s)
			continue
		var t: float = s.get_meta("smoke_timer", 14.0) - delta
		s.set_meta("smoke_timer", t)
		if t <= 0.0:
			smoke_nodes.erase(s)
			s.queue_free()


# ---------------------------------------------------------------------------
# События игроков
# ---------------------------------------------------------------------------

func _on_player_damaged(amount: int, attacker: Player, hit_part: String, victim: Player) -> void:
	if victim.is_bot and victim.bot_ai:
		victim.bot_ai.on_damaged(amount, attacker)
	if attacker != null and attacker.is_bot and attacker.bot_ai:
		attacker.bot_ai.on_noise(victim.global_position, 0.5)
	# при повреждении носитель бомбы может выронить её (в CS бомба выпадает при смерти)
	if victim == player and hud:
		hud.call("hit_flash", clampf(amount / 100.0, 0.15, 0.8))
	if victim == player:
		GameState.damage_dealt += 0


func _on_player_died(victim: Player, killer: Player, weapon_id: String, headshot: bool, wallbang: bool) -> void:
	if killer != null and killer.is_bot and killer.bot_ai:
		killer.bot_ai.on_hit_confirmed(victim, headshot, true)
	# награды
	var reward := 300
	if weapon_id == "knife":
		reward = 1500
	elif weapon_id == "awp":
		reward = 100
	elif weapon_id.begins_with("grenade_"):
		reward = 300
	if killer != null:
		if killer == player:
			GameState.add_money(reward)
			GameState.kills += 1
			if headshot:
				GameState.headshots += 1
			player.money = GameState.player_money
		else:
			killer.money = mini(killer.money + reward, 16000)
	if victim == player:
		GameState.deaths += 1
		# выпавшая бомба
	if victim.has_bomb:
		victim.has_bomb = false
		bomb_dropped_pos = victim.global_position + Vector3(0, 0.1, 0)
		if not bomb_planted:
			bomb_node.global_position = bomb_dropped_pos
			bomb_node.visible = true
			# ближайший террорист может подобрать
			for t in all_players:
				if t.team == "T" and t.alive and t.global_position.distance_to(bomb_dropped_pos) < 2.5:
					t.has_bomb = true
					bomb_node.visible = false
					bomb_dropped_pos = Vector3.INF
					if t.bot_ai:
						t.bot_ai._waypoints = t.bot_ai._route_for_site(bomb_target_site)
						t.bot_ai._wp_index = 0
					break
	if victim == player and hud:
		hud.call("on_player_died", killer.display_name if killer else "")
	_check_round_end()
	kill_feed_entry(killer.display_name if killer != null else "Мир", victim.display_name, weapon_id, headshot, wallbang)


func _on_kill_feed(victim_name: String, weapon_id: String, headshot: bool, wallbang: bool) -> void:
	pass


func _check_round_end() -> void:
	if round_over or not round_active:
		return
	var ct_alive := 0
	var t_alive := 0
	for p in all_players:
		if p.alive:
			if p.team == "CT":
				ct_alive += 1
			else:
				t_alive += 1
	if t_alive == 0:
		if bomb_planted:
			# все T мертвы, но бомба тикает: CT должны успеть разминировать
			pass
		else:
			_start_round_end_sequence("CT", "Террористы уничтожены")
	elif ct_alive == 0:
		_start_round_end_sequence("T", "Спецназ уничтожен")


# публичный API для HUD
func kill_feed_entry(killer: String, victim: String, weapon_id: String, headshot: bool, wallbang: bool) -> void:
	if hud:
		hud.call("add_kill_feed", killer, victim, weapon_id, headshot, wallbang)


# ---------------------------------------------------------------------------
# Закупка (вызывается и HUD, и ботами)
# ---------------------------------------------------------------------------

func buy_item(p: Player, item: String) -> bool:
	match item:
		"armor":
			if p.armor >= 100:
				return false
			if not _charge(p, 650):
				return false
			p.give_armor(100, false)
			return true
		"armor_helmet":
			if p.armor >= 100 and p.helmet:
				return false
			if not _charge(p, 1000):
				return false
			p.give_armor(100, true)
			return true
		"defuse_kit":
			if p.team != "CT" or p.defuse_kit:
				return false
			if not _charge(p, 400):
				return false
			p.defuse_kit = true
			return true
		"he":
			if p.grenades.get("he", 0) >= 1:
				return false
			if not _charge(p, 300):
				return false
			p.give_grenade("he")
			return true
		"flash":
			if p.grenades.get("flash", 0) >= 2:
				return false
			if not _charge(p, 200):
				return false
			p.give_grenade("flash")
			return true
		"smoke":
			if p.grenades.get("smoke", 0) >= 1:
				return false
			if not _charge(p, 300):
				return false
			p.give_grenade("smoke")
			return true
		_:
			# оружие
			var d := WeaponData.get_data(item)
			if d["price"] == 0:
				return false
			if not _charge(p, int(d["price"])):
				return false
			if String(d["category"]) == "pistols":
				p.secondary = item
				p.set_secondary(item)
				if p.current_slot == 2 or p.current_slot == 1:
					p.current_slot = 2
			elif String(d["category"]) == "rifles" or String(d["category"]) == "snipers":
				p.primary = item
				p.set_primary(item)
				p.current_slot = 1
			elif String(d["category"]) == "grenades":
				var kind := item.replace("grenade_", "")
				p.give_grenade(kind)
			if p.weapon_system:
				p.weapon_system.ammo.erase(item)
				p.weapon_system.on_weapon_switch()
			return true


## Списывает деньги с того, кто покупает: игрок — через GameState (кошелёк
## сохраняется между раундами), бот — из собственного запаса.
func _charge(p: Player, amount: int) -> bool:
	if p == player and not p.is_bot:
		return GameState.spend_money(amount)
	if p.money < amount:
		return false
	p.money -= amount
	p.money_changed.emit(p.money)
	return true


func bot_buy(p: Player, item: String) -> void:
	match item:
		"armor":
			if p.armor < 100 and p.money >= 650:
				p.money -= 650
				p.give_armor(100, false)
		"armor_helmet":
			if (p.armor < 100 or not p.helmet) and p.money >= 1000:
				p.money -= 1000
				p.give_armor(100, true)
		"defuse_kit":
			if p.team == "CT" and not p.defuse_kit and p.money >= 400:
				p.money -= 400
				p.defuse_kit = true
		"he":
			if p.grenades.get("he", 0) < 1 and p.money >= 300:
				p.money -= 300
				p.give_grenade("he")
		"flashbang":
			if p.grenades.get("flash", 0) < 1 and p.money >= 200:
				p.money -= 200
				p.give_grenade("flash")
		"smoke":
			if p.grenades.get("smoke", 0) < 1 and p.money >= 300:
				p.money -= 300
				p.give_grenade("smoke")
		_:
			var d := WeaponData.get_data(item)
			if int(d["price"]) <= 0 or p.money < int(d["price"]):
				return
			p.money -= int(d["price"])
			if String(d["category"]) == "pistols":
				p.set_secondary(item)
			elif String(d["category"]) == "rifles" or String(d["category"]) == "snipers":
				p.set_primary(item)
			if p.weapon_system:
				p.weapon_system.ammo.erase(item)
				# добавляем патроны для нового оружия
				p.weapon_system.on_weapon_switch()


func get_state_string() -> String:
	return "R%d CT=%d T=%d planted=%s bomb_t=%0.1f freeze=%s alive=%d" % [
		round_number, score_ct, score_t, str(bomb_planted), bomb_timer, str(freeze_active), _alive_count()]


func _alive_count() -> int:
	var n := 0
	for p in all_players:
		if p.alive:
			n += 1
	return n


# ---------------------------------------------------------------------------
# Автотест (используется при сборке для проверки сцен)
# ---------------------------------------------------------------------------

## Точки-кандидаты для контрольного выстрела автотеста: по кругу вокруг
## врага на высоте глаз. Нужны потому, что враг может оказаться за стеной.
func _autotest_clear_origins(p: Player, victim: Player) -> Array:
	var out: Array = []
	var base := victim.global_position
	for r in [2.2, 3.2]:
		for i in 10:
			var ang := TAU * float(i) / 10.0
			out.append(base + Vector3(cos(ang) * r, 1.62, sin(ang) * r))
	out.append(p.global_position + Vector3(0, 1.62, 0))
	return out


func _start_autotest() -> void:
	await get_tree().create_timer(2.0).timeout
	# Проверяем, что мир собрался и все системы живы.
	var errs: Array = []
	if map == null:
		errs.append("map is null")
	if player == null:
		errs.append("player is null")
	if hud == null:
		errs.append("hud is null")
	if all_players.size() != 10:
		errs.append("expected 10 players, got %d" % all_players.size())
	if player and player.weapon_system == null:
		errs.append("player weapon_system is null")
	var nav_polys := 0
	if map and map.nav_region and map.nav_region.navigation_mesh:
		nav_polys = map.nav_region.navigation_mesh.get_polygon_count()
	if nav_polys <= 0:
		errs.append("navigation mesh has no polygons")
	print("[AUTOTEST] ", get_state_string(), " nav_polys=", nav_polys)
	# --- Мобильный интерфейс: джойстик обязан быть в пределах экрана.
	# Без этого игрок не может сдвинуться с места (был баг: якоря без смещений
	# уводили джойстик за верхнюю границу).
	if hud:
		var screen: Vector2 = hud.get_viewport_rect().size
		var stick_rect: Rect2 = Rect2(hud.stick_base.global_position, hud.stick_base.size)
		var stick_ok: bool = screen.x > 0.0 and stick_rect.position.y >= 0.0 \
			and stick_rect.end.y <= screen.y and stick_rect.end.x <= screen.x
		print("[AUTOTEST] hud screen=%s stick=%s внутри=%s" % [
			str(screen), str(stick_rect.position), str(stick_ok)])
		if not stick_ok:
			errs.append("джойстик вне экрана: %s при экране %s" % [
				str(stick_rect.position), str(screen)])
		# --- Локальный игрок не должен видеть собственную модель изнутри.
		if player.model.visible:
			errs.append("модель локального игрока видна (камера внутри головы)")
		var vm: Node3D = player.weapon_system.view_root
		if vm and vm.get_parent() != player.camera:
			errs.append("view-model не привязан к камере")
	# Проверяем боевой цикл: стрельба, урон, смерть, стрельба ботов.
	freeze_time_left = 0.01
	await get_tree().create_timer(1.0).timeout
	var victim: Player = null
	for p in all_players:
		if p.team != player.team:
			victim = p
			break
	if victim == null:
		errs.append("no enemy found")
	else:
		victim.reset_for_round(victim.global_position, 0.0)
		# Враг может стоять за стеной спавна, поэтому сначала ищем открытую
		# линию видимости пробным лучом и только потом стреляем.
		var hp_before := victim.health
		var aim := victim.global_position + Vector3(0, 1.05, 0)
		var from := player.camera_global()
		var clear := false
		for cand in _autotest_clear_origins(player, victim):
			var probe := PhysicsRayQueryParameters3D.create(cand, aim)
			probe.collision_mask = 1 | 4 | 8
			probe.exclude = [player.get_rid()]
			var hit := player.get_world_3d().direct_space_state.intersect_ray(probe)
			if not hit.is_empty() and hit.get("collider") == victim:
				from = cand
				clear = true
				break
		if not clear:
			errs.append("no clear line of sight to enemy")
		else:
			var hit_dir := (aim - from).normalized()
			player.weapon_system._do_trace(WeaponData.get_data("ak47"), hit_dir, from, true)
			if victim.health >= hp_before:
				errs.append("shot did not damage enemy (hp=%d, from=%s)" % [
					victim.health, str(from)])
		print("[AUTOTEST] combat clear=%s hp=%d -> %d alive=%s" % [
			str(clear), hp_before, victim.health, str(victim.alive)])
	await get_tree().create_timer(2.0).timeout
	print("[AUTOTEST] after bots ", get_state_string())
	if errs.is_empty():
		print("[AUTOTEST OK]")
		get_tree().quit(0)
	else:
		for e in errs:
			print("[AUTOTEST FAIL] ", e)
		get_tree().quit(1)
