extends Control
## HUD — мобильный интерфейс CS: радар, таймер, счёт, килл-фид, здоровье/броня,
## патроны, виртуальный джойстик, зона обзора, кнопки действий и меню закупки.
## Полностью процедурный (StyleBoxFlat), строгий тактический стиль.

const TEX := preload("res://scripts/proc_textures.gd")

var main: Node
var player: Player

# Верхняя панель
var panel_top: Panel
var lbl_timer: Label
var lbl_score_ct: Label
var lbl_score_t: Label
var lbl_round: Label
var alive_dots: HBoxContainer
var radar: TextureRect
var radar_marker_root: Control
var lbl_bomb: Label

# Kill feed
var kill_feed: VBoxContainer

# Нижняя панель
var panel_health: Panel
var lbl_health: Label
var lbl_armor: Label
var lbl_money: Label
var lbl_ammo: Label
var lbl_weapon: Label
var lbl_grenades: Label

# Виртуальные элементы
var stick_base: Control
var stick_knob: Control
var stick_center: Vector2
var stick_radius := 110.0
var stick_touch_id := -1
var look_touch_id := -1
var look_last: Vector2
var look_active := false

var action_buttons: Dictionary = {}
var touch_states: Dictionary = {}   # key -> touch index

# Меню закупки
var buy_panel: Panel
var buy_visible := false
var buy_grid: HBoxContainer
var buy_info: Label
var buy_open_time: float = 0.0

# Скрины
var flash_rect: ColorRect
var damage_rect: ColorRect
var center_title: Label
var center_sub: Label
var center_timer: float = 0.0
var action_label: Label
var action_bar_bg: ColorRect
var action_bar: ColorRect

# Прочее
var scoreboard_panel: Panel
var scoreboard_text: RichTextLabel
var pause_panel: Panel
var pause_visible := false
var match_end_panel: Panel
var fps_label: Label
var _kill_entries: Array = []
var _bomb_blink: float = 0.0
var _weapon_icons: Dictionary = {}
var _sniper_overlay: Control
var _zoom_level := 0
var _msg_queue: Array = []


func setup(p_main: Node) -> void:
	main = p_main
	player = p_main.player
	add_to_group("hud")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_styles()
	_build_top()
	_build_killfeed()
	_build_bottom()
	_build_radar()
	_build_touch_ui()
	_build_buy_menu()
	_build_overlays()
	_build_pause_panel()
	_build_match_end()
	for p in main.all_players:
		p.killed_someone.connect(_on_kill_someone)
		p.hit_confirmed.connect(_on_hit_confirmed)
		if p == player:
			p.weapon_changed.connect(_on_weapon_changed)
	_connect_weapon_system()
	set_process(true)


func _connect_weapon_system() -> void:
	if player and player.weapon_system:
		player.weapon_system.ammo_updated.connect(_on_ammo_updated)


# ---------------------------------------------------------------------------
# Стили
# ---------------------------------------------------------------------------

var style_panel: StyleBoxFlat
var style_panel_dark: StyleBoxFlat
var style_btn: StyleBoxFlat
var style_btn_pressed: StyleBoxFlat


func _build_styles() -> void:
	style_panel = StyleBoxFlat.new()
	style_panel.bg_color = Color(0.06, 0.06, 0.055, 0.62)
	style_panel.border_color = Color(0.82, 0.7, 0.45, 0.35)
	style_panel.set_border_width_all(1)
	style_panel.set_corner_radius_all(6)
	style_panel.shadow_color = Color(0, 0, 0, 0.35)
	style_panel.shadow_size = 6
	style_panel_dark = style_panel.duplicate()
	style_panel_dark.bg_color = Color(0.04, 0.04, 0.035, 0.86)
	style_btn = StyleBoxFlat.new()
	style_btn.bg_color = Color(0.82, 0.7, 0.45, 0.13)
	style_btn.border_color = Color(0.85, 0.74, 0.5, 0.45)
	style_btn.set_border_width_all(1)
	style_btn.set_corner_radius_all(10)
	style_btn_pressed = style_btn.duplicate()
	style_btn_pressed.bg_color = Color(0.85, 0.72, 0.42, 0.38)


func _mk_label(text: String, size: int, color: Color = Color(0.94, 0.9, 0.8)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.add_theme_constant_override("shadow_outline_size", 3)
	return l


func _mk_panel(rect: Rect2, style: StyleBoxFlat) -> Panel:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	p.add_theme_stylebox_override("panel", style)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(p)
	return p


# ---------------------------------------------------------------------------
# Верхняя панель
# ---------------------------------------------------------------------------

func _build_top() -> void:
	panel_top = _mk_panel(Rect2(0, 0, 0, 0), style_panel)
	panel_top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	panel_top.position = Vector2(-150, 10)
	panel_top.size = Vector2(300, 74)
	lbl_score_ct = _mk_label("0", 34, Color(0.55, 0.78, 1.0))
	lbl_score_ct.position = Vector2(22, 12)
	lbl_score_ct.size = Vector2(60, 40)
	lbl_score_ct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel_top.add_child(lbl_score_ct)
	lbl_score_t = _mk_label("0", 34, Color(1.0, 0.78, 0.45))
	lbl_score_t.position = Vector2(218, 12)
	lbl_score_t.size = Vector2(60, 40)
	lbl_score_t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel_top.add_child(lbl_score_t)
	lbl_timer = _mk_label("1:55", 30, Color(0.95, 0.93, 0.85))
	lbl_timer.position = Vector2(94, 10)
	lbl_timer.size = Vector2(112, 36)
	lbl_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel_top.add_child(lbl_timer)
	lbl_round = _mk_label("РАУНД 1", 14, Color(0.73, 0.68, 0.58))
	lbl_round.position = Vector2(94, 46)
	lbl_round.size = Vector2(112, 20)
	lbl_round.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel_top.add_child(lbl_round)
	alive_dots = HBoxContainer.new()
	alive_dots.position = Vector2(84, 56)
	alive_dots.size = Vector2(132, 14)
	alive_dots.add_theme_constant_override("separation", 3)
	alive_dots.alignment = BoxContainer.ALIGNMENT_CENTER
	panel_top.add_child(alive_dots)
	# Таймер бомбы
	lbl_bomb = _mk_label("", 22, Color(1.0, 0.3, 0.2))
	lbl_bomb.position = Vector2(-90, 90)
	lbl_bomb.size = Vector2(480, 30)
	lbl_bomb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(lbl_bomb)
	# FPS
	fps_label = _mk_label("", 14, Color(0.7, 0.75, 0.6))
	fps_label.position = Vector2(10, 6)
	add_child(fps_label)
	fps_label.visible = false


func _build_killfeed() -> void:
	kill_feed = VBoxContainer.new()
	kill_feed.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	kill_feed.position = Vector2(-440, 14)
	kill_feed.size = Vector2(420, 200)
	kill_feed.alignment = BoxContainer.ALIGNMENT_BEGIN
	kill_feed.add_theme_constant_override("separation", 4)
	kill_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(kill_feed)


# ---------------------------------------------------------------------------
# Радар
# ---------------------------------------------------------------------------

func _build_radar() -> void:
	var radar_panel := Panel.new()
	radar_panel.add_theme_stylebox_override("panel", style_panel)
	radar_panel.position = Vector2(14, 14)
	radar_panel.size = Vector2(248, 248)
	radar_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(radar_panel)
	radar = TextureRect.new()
	radar.position = Vector2(8, 8)
	radar.size = Vector2(232, 232)
	radar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	radar.stretch_mode = TextureRect.STRETCH_SCALE
	radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	radar_panel.add_child(radar)
	radar_marker_root = Control.new()
	radar_marker_root.position = Vector2(8, 8)
	radar_marker_root.size = Vector2(232, 232)
	radar_marker_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	radar_panel.add_child(radar_marker_root)
	var title := _mk_label("DUST", 13, Color(0.8, 0.72, 0.55, 0.8))
	title.position = Vector2(190, 2)
	radar_panel.add_child(title)
	radar.texture = _generate_radar_later()


func _generate_radar_later() -> ImageTexture:
	if main and main.map:
		return main.map.get_radar_texture()
	return null


func _radar_pos(world: Vector3) -> Vector2:
	if main == null or main.map == null:
		return Vector2.ZERO
	var uv: Vector2 = main.map.world_to_radar(world)
	return uv * Vector2(232, 232)


func _draw_radar_markers() -> void:
	for c in radar_marker_root.get_children():
		c.queue_free()
	if main == null:
		return
	# Бомба
	if main.bomb_planted:
		_add_radar_dot(_radar_pos(main.bomb_pos), Color(1.0, 0.2, 0.1), 7.0, true)
	elif main.bomb_dropped_pos != Vector3.INF:
		_add_radar_dot(_radar_pos(main.bomb_dropped_pos), Color(1.0, 0.5, 0.1), 6.0, true)
	# Союзники, замеченные враги
	var my_team: String = player.team if player else "CT"
	var fwd := -player.global_transform.basis.z if player else Vector3.FORWARD
	for p in main.all_players:
		if p == player:
			continue
		if not p.alive:
			continue
		if p.team == my_team:
			_add_radar_triangle(_radar_pos(p.global_position), Color(0.5, 0.8, 1.0), -p.rotation.y + PI)
		else:
			# враг виден на радаре только если его замечали союзники
			if _enemy_spotted(p):
				_add_radar_dot(_radar_pos(p.global_position), Color(1.0, 0.35, 0.25), 6.0, false)
	# игрок
	if player and player.alive:
		_add_radar_triangle(_radar_pos(player.global_position), Color(1.0, 0.95, 0.6), -player.yaw + PI, 1.35)


func _enemy_spotted(e: Player) -> bool:
	# Враг появляется на радаре, только если его реально видит кто-то из союзников
	# (проверка прямой видимости) или если он стрелял/шумел в последние секунды.
	if main == null:
		return false
	var seen_at := float(e.get_meta("radar_seen_at", -999.0))
	var now := Time.get_ticks_msec() / 1000.0
	if now - seen_at < 3.5:
		return true
	for p in main.all_players:
		if p.team == e.team or not p.alive:
			continue
		if p.global_position.distance_to(e.global_position) > 50.0:
			continue
		if _has_los(p.eye_position(), e.chest_position()):
			return true
	return false


func _has_los(from: Vector3, to: Vector3) -> bool:
	if player == null:
		return false
	var space := player.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 1
	return space.intersect_ray(q).is_empty()


func _add_radar_dot(pos: Vector2, col: Color, size: float, blink: bool) -> void:
	var c := ColorRect.new()
	c.color = col
	c.size = Vector2(size, size)
	c.position = pos - Vector2(size, size) * 0.5
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.set_meta("blink", blink)
	radar_marker_root.add_child(c)


func _add_radar_triangle(pos: Vector2, col: Color, rot: float, k: float = 1.0) -> void:
	var poly := Polygon2D.new()
	var s := 7.0 * k
	poly.polygon = PackedVector2Array([
		Vector2(0, -s), Vector2(s * 0.7, s * 0.75), Vector2(0, s * 0.35), Vector2(-s * 0.7, s * 0.75)
	])
	poly.color = col
	poly.position = pos
	poly.rotation = rot
	# Polygon2D — это CanvasItem, а не Control, поэтому mouse_filter у него нет
	radar_marker_root.add_child(poly)


# ---------------------------------------------------------------------------
# Нижняя панель
# ---------------------------------------------------------------------------

func _build_bottom() -> void:
	panel_health = Panel.new()
	panel_health.add_theme_stylebox_override("panel", style_panel)
	panel_health.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	panel_health.position = Vector2(14, -104)
	panel_health.size = Vector2(430, 90)
	panel_health.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel_health)
	lbl_health = _mk_label("100", 34, Color(0.55, 0.95, 0.6))
	lbl_health.position = Vector2(16, 8)
	lbl_health.size = Vector2(100, 40)
	panel_health.add_child(lbl_health)
	var heart := _mk_label("+", 30, Color(0.9, 0.35, 0.3))
	heart.position = Vector2(6, 6)
	panel_health.add_child(heart)
	lbl_armor = _mk_label("100", 34, Color(0.55, 0.75, 1.0))
	lbl_armor.position = Vector2(120, 8)
	lbl_armor.size = Vector2(100, 40)
	panel_health.add_child(lbl_armor)
	var shield := _mk_label("SHLD", 13, Color(0.6, 0.75, 0.95, 0.7))
	shield.position = Vector2(122, 50)
	panel_health.add_child(shield)
	lbl_money = _mk_label("$800", 26, Color(0.6, 0.95, 0.55))
	lbl_money.position = Vector2(226, 10)
	lbl_money.size = Vector2(190, 32)
	panel_health.add_child(lbl_money)
	lbl_grenades = _mk_label("", 16, Color(0.8, 0.8, 0.6))
	lbl_grenades.position = Vector2(228, 48)
	lbl_grenades.size = Vector2(190, 22)
	panel_health.add_child(lbl_grenades)

	var ammo_panel := Panel.new()
	ammo_panel.add_theme_stylebox_override("panel", style_panel)
	ammo_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	ammo_panel.position = Vector2(-240, -104)
	ammo_panel.size = Vector2(226, 90)
	ammo_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ammo_panel)
	lbl_ammo = _mk_label("12 / 24", 30, Color(0.95, 0.92, 0.82))
	lbl_ammo.position = Vector2(10, 16)
	lbl_ammo.size = Vector2(206, 40)
	lbl_ammo.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ammo_panel.add_child(lbl_ammo)
	lbl_weapon = _mk_label("USP-S", 16, Color(0.82, 0.74, 0.56))
	lbl_weapon.position = Vector2(10, 56)
	lbl_weapon.size = Vector2(206, 24)
	lbl_weapon.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ammo_panel.add_child(lbl_weapon)


# ---------------------------------------------------------------------------
# Сенсорное управление
# ---------------------------------------------------------------------------

func _build_touch_ui() -> void:
	# Джойстик движения
	stick_base = Control.new()
	stick_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stick_base.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	stick_base.position = Vector2(28, -330)
	stick_base.size = Vector2(240, 240)
	add_child(stick_base)
	var base_ring := Panel.new()
	base_ring.add_theme_stylebox_override("panel", _ring_style())
	base_ring.size = Vector2(240, 240)
	base_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stick_base.add_child(base_ring)
	stick_knob = Panel.new()
	var knob_style := StyleBoxFlat.new()
	knob_style.bg_color = Color(0.85, 0.75, 0.5, 0.3)
	knob_style.border_color = Color(0.9, 0.8, 0.55, 0.6)
	knob_style.set_border_width_all(2)
	knob_style.set_corner_radius_all(50)
	stick_knob.add_theme_stylebox_override("panel", knob_style)
	stick_knob.size = Vector2(100, 100)
	stick_knob.position = Vector2(70, 70)
	stick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stick_base.add_child(stick_knob)

	# Кнопки действий (правый нижний угол)
	_add_action_button("fire", "ОГОНЬ", Vector2(-190, -190), Vector2(140, 140), 22, Color(0.75, 0.15, 0.1, 0.22))
	_add_action_button("aim", "ПРИЦЕЛ", Vector2(-330, -120), Vector2(100, 100), 15)
	_add_action_button("jump", "ПРЫЖОК", Vector2(-110, -340), Vector2(100, 100), 15)
	_add_action_button("crouch", "ПРИСЕД", Vector2(-250, -330), Vector2(100, 100), 15)
	_add_action_button("reload", "ПЕРЕЗ.", Vector2(-370, -230), Vector2(92, 92), 14)
	_add_action_button("use", "C4", Vector2(-470, -130), Vector2(96, 96), 22, Color(0.75, 0.6, 0.1, 0.22))
	# Слоты оружия
	_add_action_button("slot1", "1", Vector2(-470, -350), Vector2(62, 62), 20)
	_add_action_button("slot2", "2", Vector2(-400, -350), Vector2(62, 62), 20)
	_add_action_button("slot3", "3", Vector2(-470, -284), Vector2(62, 62), 20)
	_add_action_button("slot4", "4", Vector2(-400, -284), Vector2(62, 62), 20)
	# Кнопки меню
	_add_action_button("buy", "$", Vector2(-70, -84), Vector2(60, 52), 22, Color(0.3, 0.55, 0.3, 0.2))
	_add_action_button("pause", "II", Vector2(-70, -150), Vector2(60, 52), 18, Color(0.2, 0.2, 0.2, 0.2))

	# Зона обзора (правая часть экрана, под кнопками)
	var look_zone := Control.new()
	look_zone.name = "LookZone"
	look_zone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(look_zone)

	# Эффекты
	damage_rect = ColorRect.new()
	damage_rect.color = Color(0.6, 0.0, 0.0, 0.0)
	damage_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	damage_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(damage_rect)
	move_child(damage_rect, 0)
	flash_rect = ColorRect.new()
	flash_rect.color = Color(1, 1, 1, 0)
	flash_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(flash_rect)

	# Прицел
	_build_crosshair()

	# Центральные сообщения
	center_title = _mk_label("", 46, Color(0.95, 0.9, 0.75))
	center_title.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	center_title.position = Vector2(-400, -160)
	center_title.size = Vector2(800, 60)
	center_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(center_title)
	center_sub = _mk_label("", 24, Color(0.85, 0.8, 0.68))
	center_sub.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	center_sub.position = Vector2(-400, -100)
	center_sub.size = Vector2(800, 40)
	center_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(center_sub)

	# Прогресс действия (плант/дефьюз)
	action_label = _mk_label("", 20, Color(0.95, 0.9, 0.7))
	action_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	action_label.position = Vector2(-200, 140)
	action_label.size = Vector2(400, 26)
	action_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(action_label)
	action_bar_bg = ColorRect.new()
	action_bar_bg.color = Color(0, 0, 0, 0.55)
	action_bar_bg.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	action_bar_bg.position = Vector2(-150, 170)
	action_bar_bg.size = Vector2(300, 14)
	add_child(action_bar_bg)
	action_bar = ColorRect.new()
	action_bar.color = Color(0.85, 0.7, 0.3, 0.95)
	action_bar.position = Vector2(0, 0)
	action_bar.size = Vector2(0, 14)
	action_bar_bg.add_child(action_bar)


func _ring_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.1, 0.1, 0.09, 0.22)
	s.border_color = Color(0.85, 0.76, 0.55, 0.35)
	s.set_border_width_all(2)
	s.set_corner_radius_all(120)
	return s


func _add_action_button(key: String, text: String, anchor_pos: Vector2, size: Vector2, font_size: int, tint: Color = Color(0, 0, 0, 0)) -> void:
	var b := Panel.new()
	var st := style_btn.duplicate() as StyleBoxFlat
	if tint.a > 0.0:
		st.bg_color = tint
	b.add_theme_stylebox_override("panel", st)
	b.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	b.position = anchor_pos
	b.size = size
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(b)
	var l := _mk_label(text, font_size, Color(0.95, 0.9, 0.78, 0.9))
	l.size = size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(l)
	action_buttons[key] = {"panel": b, "label": l, "size": size, "pos": anchor_pos, "style": st}


var _crosshair: Control
var _hitmarker: Control
var _hitmarker_timer := 0.0
var _hitmarker_kill := false


func _build_crosshair() -> void:
	_crosshair = Control.new()
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crosshair)
	_hitmarker = Control.new()
	_hitmarker.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_hitmarker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hitmarker.visible = false
	add_child(_hitmarker)
	_draw_crosshair()


func _draw_crosshair() -> void:
	for c in _crosshair.get_children():
		c.queue_free()
	var gap := 6.0
	var len := 12.0
	var thick := 2.0
	var col := Color(0.15, 0.95, 0.35, 0.95)
	for dir in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var r := ColorRect.new()
		r.color = col
		if dir.x != 0:
			r.size = Vector2(len, thick)
			r.position = Vector2(dir.x * gap - (len if dir.x < 0 else 0), -thick * 0.5)
		else:
			r.size = Vector2(thick, len)
			r.position = Vector2(-thick * 0.5, dir.y * gap - (len if dir.y < 0 else 0))
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_crosshair.add_child(r)
	var dot := ColorRect.new()
	dot.color = col
	dot.size = Vector2(2, 2)
	dot.position = Vector2(-1, -1)
	_crosshair.add_child(dot)
	for dir2 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var r2 := ColorRect.new()
		r2.color = Color(0.9, 0.2, 0.15, 0.95)
		r2.size = Vector2(10, 2.5) if dir2.x == 0 else Vector2(2.5, 10)
		var ofs := Vector2(8, 8)
		r2.position = Vector2(dir2.x * ofs.x - 1.25, dir2.y * ofs.y - 1.25)
		if dir2.x == 0:
			r2.position = Vector2(-1.25, dir2.y * ofs.y - 1.25)
		_hitmarker.add_child(r2)


func _draw_hit_indicator(headshot: bool, kill: bool) -> void:
	for c in _hitmarker.get_children():
		c.queue_free()
	var col := Color(1.0, 0.25, 0.18, 1.0) if headshot or kill else Color(0.95, 0.9, 0.85, 0.95)
	var s := 16.0 if kill else 11.0
	for i in 4:
		var ang := PI * 0.25 + i * PI * 0.5
		var r := ColorRect.new()
		r.color = col
		r.size = Vector2(2.5, 2.5)
		r.position = Vector2(cos(ang) * s, sin(ang) * s)
		_hitmarker.add_child(r)
		var line := ColorRect.new()
		line.color = col
		line.size = Vector2(9, 2.5)
		line.rotation = ang
		line.position = Vector2(cos(ang) * (s + 5) - 4, sin(ang) * (s + 5))
		_hitmarker.add_child(line)
	_hitmarker_timer = 0.35
	_hitmarker_kill = kill


# ---------------------------------------------------------------------------
# Меню закупки
# ---------------------------------------------------------------------------

func _build_buy_menu() -> void:
	buy_panel = Panel.new()
	buy_panel.add_theme_stylebox_override("panel", style_panel_dark)
	buy_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	buy_panel.position = Vector2(-520, -300)
	buy_panel.size = Vector2(1040, 600)
	buy_panel.visible = false
	buy_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(buy_panel)
	var title := _mk_label("МАГАЗИН  —  [B]", 30, Color(0.95, 0.88, 0.7))
	title.position = Vector2(30, 16)
	buy_panel.add_child(title)
	buy_info = _mk_label("", 18, Color(0.75, 0.72, 0.62))
	buy_info.position = Vector2(30, 550)
	buy_info.size = Vector2(980, 30)
	buy_panel.add_child(buy_info)
	buy_grid = HBoxContainer.new()
	buy_grid.position = Vector2(24, 64)
	buy_grid.size = Vector2(1000, 470)
	buy_grid.add_theme_constant_override("separation", 12)
	buy_panel.add_child(buy_grid)
	_build_buy_columns()
	var close := Button.new()
	close.text = "ЗАКРЫТЬ"
	close.position = Vector2(880, 16)
	close.size = Vector2(140, 40)
	close.add_theme_stylebox_override("normal", style_btn)
	close.add_theme_stylebox_override("hover", style_btn_pressed)
	close.add_theme_stylebox_override("pressed", style_btn_pressed)
	close.pressed.connect(toggle_buy_menu)
	buy_panel.add_child(close)


func _build_buy_columns() -> void:
	for c in buy_grid.get_children():
		c.queue_free()
	var categories := [
		{"title": "ПИСТОЛЕТЫ", "items": ["usp_s", "glock", "deagle"]},
		{"title": "АВТОМАТЫ", "items": ["ak47", "m4a4"]},
		{"title": "СНАЙПЕРКИ", "items": ["awp"]},
		{"title": "БРОНЯ", "items": ["armor", "armor_helmet"]},
		{"title": "ГРАНАТЫ", "items": ["he", "flash", "smoke"]},
		{"title": "СНАРЯЖЕНИЕ", "items": ["defuse_kit"]},
	]
	for cat in categories:
		var col := VBoxContainer.new()
		col.custom_minimum_size = Vector2(156, 0)
		col.add_theme_constant_override("separation", 8)
		buy_grid.add_child(col)
		var h := _mk_label(cat["title"], 17, Color(0.85, 0.74, 0.5))
		h.custom_minimum_size = Vector2(150, 26)
		h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(h)
		for item in cat["items"]:
			var txt := _buy_label(item)
			var b := Button.new()
			b.text = txt
			b.custom_minimum_size = Vector2(150, 86)
			b.add_theme_font_size_override("font_size", 15)
			b.add_theme_color_override("font_color", Color(0.93, 0.9, 0.8))
			b.add_theme_stylebox_override("normal", style_btn)
			b.add_theme_stylebox_override("hover", style_btn_pressed)
			b.add_theme_stylebox_override("pressed", style_btn_pressed)
			b.add_theme_stylebox_override("disabled", style_panel)
			b.pressed.connect(_on_buy_pressed.bind(item))
			col.add_child(b)


func _buy_label(item: String) -> String:
	match item:
		"armor": return "БРОНЯ\n$650"
		"armor_helmet": return "БРОНЯ+ШЛЕМ\n$1000"
		"defuse_kit": return "НАБОР САПЕРА\n$400"
		"he": return "HE ГРАНАТА\n$300"
		"flash": return "ФЛЕШКА\n$200"
		"smoke": return "ДЫМОВАЯ\n$300"
	var d := WeaponData.get_data(item)
	return String(d["name"]) + "\n$" + str(d["price"])


func _on_buy_pressed(item: String) -> void:
	if player == null or main == null:
		return
	var ok: bool = main.buy_item(player, item)
	if ok:
		Sfx.play_2d("beep", -14.0)
		buy_info.text = "Куплено: " + _buy_label(item).replace("\n", " ")
	else:
		buy_info.text = "Недостаточно денег или уже есть"


func toggle_buy_menu() -> void:
	if main == null:
		return
	if main.round_active and not main.freeze_active:
		# в CS покупать можно только в зоне закупки/фриз-тайме — разрешаем всегда для мобильного удобства
		pass
	buy_visible = not buy_visible
	buy_panel.visible = buy_visible
	if buy_visible:
		buy_open_time = Time.get_ticks_msec() / 1000.0
		player.input_enabled = false
		if player.weapon_system:
			player.weapon_system.trigger_pressed = false
			player.weapon_system.desktop_trigger = false
		_build_buy_columns()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		player.input_enabled = true
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ---------------------------------------------------------------------------
# Оверлеи: пауза, таблица, конец матча, снайперский прицел
# ---------------------------------------------------------------------------

func _build_overlays() -> void:
	_sniper_overlay = Control.new()
	_sniper_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sniper_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sniper_overlay.visible = false
	add_child(_sniper_overlay)


func set_scope(level: int) -> void:
	_zoom_level = level
	_sniper_overlay.visible = level > 0
	_crosshair.visible = level == 0
	for c in _sniper_overlay.get_children():
		c.queue_free()
	if level <= 0:
		return
	# Классический прицел AWP: чёрные полосы по краям
	var thick := 0.36
	if level == 2:
		thick = 0.44
	var w := size.x
	var h := size.y
	var top := ColorRect.new()
	top.color = Color(0, 0, 0, 1)
	top.size = Vector2(w, h * thick)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sniper_overlay.add_child(top)
	var bottom := ColorRect.new()
	bottom.color = Color(0, 0, 0, 1)
	bottom.position = Vector2(0, h * (1.0 - thick))
	bottom.size = Vector2(w, h * thick)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sniper_overlay.add_child(bottom)
	var left := ColorRect.new()
	left.color = Color(0, 0, 0, 1)
	left.position = Vector2(0, h * thick)
	left.size = Vector2(w * 0.42, h * (1.0 - thick * 2.0))
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sniper_overlay.add_child(left)
	var right := ColorRect.new()
	right.color = Color(0, 0, 0, 1)
	right.position = Vector2(w * 0.58, h * thick)
	right.size = Vector2(w * 0.42, h * (1.0 - thick * 2.0))
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sniper_overlay.add_child(right)
	# перекрестие
	var v := ColorRect.new()
	v.color = Color(0, 0, 0, 0.9)
	v.size = Vector2(2, h * (1.0 - thick * 2.0))
	v.position = Vector2(w * 0.5 - 1, h * thick)
	_sniper_overlay.add_child(v)
	var hline := ColorRect.new()
	hline.color = Color(0, 0, 0, 0.9)
	hline.size = Vector2(w * 0.16, 2)
	hline.position = Vector2(w * 0.42, h * 0.5 - 1)
	_sniper_overlay.add_child(hline)


func _build_pause_panel() -> void:
	pause_panel = Panel.new()
	pause_panel.add_theme_stylebox_override("panel", style_panel_dark)
	pause_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	pause_panel.position = Vector2(-260, -220)
	pause_panel.size = Vector2(520, 440)
	pause_panel.visible = false
	pause_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(pause_panel)
	var t := _mk_label("ПАУЗА", 34, Color(0.95, 0.88, 0.7))
	t.position = Vector2(30, 18)
	pause_panel.add_child(t)
	var resume := _mk_button("ПРОДОЛЖИТЬ", Vector2(30, 80))
	resume.pressed.connect(_toggle_pause)
	pause_panel.add_child(resume)
	var s1 := _mk_button("СЕНСА +", Vector2(30, 140))
	s1.pressed.connect(func(): GameState.sens = clampf(GameState.sens + 0.05, 0.08, 1.2); GameState.save_settings())
	pause_panel.add_child(s1)
	var s2 := _mk_button("СЕНСА -", Vector2(270, 140))
	s2.pressed.connect(func(): GameState.sens = clampf(GameState.sens - 0.05, 0.08, 1.2); GameState.save_settings())
	pause_panel.add_child(s2)
	var restart := _mk_button("РЕСТАРТ МАТЧА", Vector2(30, 200))
	restart.pressed.connect(func():
		get_tree().paused = false
		GameState.player_team = "CT"
		GameState.reset_match()
		get_tree().reload_current_scene()
	)
	pause_panel.add_child(restart)
	var quit := _mk_button("ВЫХОД", Vector2(30, 260))
	quit.pressed.connect(func(): get_tree().quit())
	pause_panel.add_child(quit)
	var hint := _mk_label("Свайп справа — обзор. Стик — движение,\nлегкое отклонение = тихий шаг (walk).", 15, Color(0.75, 0.72, 0.62))
	hint.position = Vector2(30, 330)
	pause_panel.add_child(hint)


func _mk_button(text: String, pos: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.position = pos
	b.custom_minimum_size = Vector2(220, 48)
	b.size = Vector2(220, 48)
	b.add_theme_font_size_override("font_size", 18)
	b.add_theme_stylebox_override("normal", style_btn)
	b.add_theme_stylebox_override("hover", style_btn_pressed)
	b.add_theme_stylebox_override("pressed", style_btn_pressed)
	return b


func _toggle_pause() -> void:
	pause_visible = not pause_visible
	pause_panel.visible = pause_visible
	get_tree().paused = pause_visible
	if player:
		player.input_enabled = not pause_visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if pause_visible else Input.MOUSE_MODE_CAPTURED


func _build_match_end() -> void:
	match_end_panel = Panel.new()
	match_end_panel.add_theme_stylebox_override("panel", style_panel_dark)
	match_end_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	match_end_panel.position = Vector2(-360, -200)
	match_end_panel.size = Vector2(720, 400)
	match_end_panel.visible = false
	match_end_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(match_end_panel)


func match_end(player_won: bool, ct: int, t: int) -> void:
	match_end_panel.visible = true
	for c in match_end_panel.get_children():
		c.queue_free()
	var title := _mk_label("ПОБЕДА" if player_won else "ПОРАЖЕНИЕ", 54, Color(0.6, 0.95, 0.6) if player_won else Color(0.95, 0.35, 0.3))
	title.position = Vector2(40, 30)
	title.size = Vector2(640, 70)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	match_end_panel.add_child(title)
	var score := _mk_label("CT %d  :  %d T" % [ct, t], 36, Color(0.95, 0.9, 0.75))
	score.position = Vector2(40, 110)
	score.size = Vector2(640, 50)
	score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	match_end_panel.add_child(score)
	var stats := _mk_label("Убийства: %d   Смерти: %d   Хедшоты: %d\nЗаложено: %d   Разминировано: %d" % [
		GameState.kills, GameState.deaths, GameState.headshots, GameState.bombs_planted, GameState.bombs_defused
	], 22, Color(0.85, 0.8, 0.68))
	stats.position = Vector2(40, 180)
	stats.size = Vector2(640, 80)
	stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	match_end_panel.add_child(stats)
	var again := _mk_button("НОВЫЙ МАТЧ", Vector2(240, 290))
	again.pressed.connect(func():
		GameState.player_team = "CT"
		GameState.reset_match()
		get_tree().paused = false
		get_tree().reload_current_scene()
	)
	match_end_panel.add_child(again)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# ---------------------------------------------------------------------------
# API для main
# ---------------------------------------------------------------------------

func update_clock(time_left: float, bomb_planted: bool, freeze: bool) -> void:
	time_left = maxf(time_left, 0.0)
	var m := int(time_left) / 60
	var s := int(time_left) % 60
	lbl_timer.text = "%d:%02d" % [m, s]
	if freeze:
		lbl_timer.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	elif time_left < 20.0:
		lbl_timer.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
	else:
		lbl_timer.add_theme_color_override("font_color", Color(0.95, 0.93, 0.85))


func update_bomb_timer(t: float) -> void:
	if t < 0.0:
		lbl_bomb.text = ""
		return
	_bomb_blink += 1.0
	var col := Color(1.0, 0.35, 0.2)
	if int(_bomb_blink) % 2 == 0:
		col = Color(1.0, 0.75, 0.5)
	lbl_bomb.add_theme_color_override("font_color", col)
	lbl_bomb.text = "C4: %0.1f" % maxf(t, 0.0)


func update_scores(ct: int, t: int) -> void:
	lbl_score_ct.text = str(ct)
	lbl_score_t.text = str(t)


func update_player_hud(hp: int, armor: int, helmet: bool, weapon_id: String, mag: int, res: int, money: int, gren_count: int) -> void:
	lbl_health.text = str(hp)
	lbl_health.add_theme_color_override("font_color", Color(0.55, 0.95, 0.6) if hp > 40 else Color(1.0, 0.4, 0.3))
	lbl_armor.text = str(armor)
	lbl_armor.text = ("%d%s" % [armor, "+"] if helmet else str(armor))
	lbl_money.text = "$" + str(money)
	if weapon_id == "knife":
		lbl_ammo.text = "--"
	elif weapon_id.begins_with("grenade_"):
		lbl_ammo.text = "x" + str(gren_count)
	else:
		lbl_ammo.text = "%d / %d" % [mag, res]
	lbl_weapon.text = WeaponData.display_name(weapon_id).to_upper()
	var g := ""
	if player:
		if player.grenades.get("he", 0) > 0:
			g += "HE "
		if player.grenades.get("flash", 0) > 0:
			g += "FL "
		if player.grenades.get("smoke", 0) > 0:
			g += "SM "
		if player.defuse_kit:
			g += "KIT "
		if player.has_bomb:
			g += "C4"
	lbl_grenades.text = g


func _on_ammo_updated(mag: int, res: int) -> void:
	pass


func on_round_start(round_no: int, ct: int, t: int) -> void:
	lbl_round.text = "РАУНД %d" % round_no
	update_scores(ct, t)
	for c in kill_feed.get_children():
		c.queue_free()
	match_end_panel.visible = false
	buy_panel.visible = false
	buy_visible = false
	_sniper_overlay.visible = false
	_crosshair.visible = true
	if player:
		player.input_enabled = true


func round_end(winner: String, reason: String) -> void:
	show_center_msg("ПОБЕДА СПЕЦНАЗА" if winner == "CT" else "ПОБЕДА ТЕРРОРИСТОВ", reason, 4.0)


func show_center_msg(title: String, sub: String, dur: float) -> void:
	center_title.text = title
	center_sub.text = sub
	center_timer = dur


func show_action_progress(text: String, ratio: float) -> void:
	action_label.text = text
	if text == "":
		action_bar_bg.visible = false
		action_label.visible = false
	else:
		action_bar_bg.visible = true
		action_label.visible = true
		action_bar.size = Vector2(300.0 * clampf(ratio, 0.0, 1.0), 14)


func add_kill_feed(killer: String, victim: String, weapon_id: String, headshot: bool, wallbang: bool) -> void:
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", style_panel)
	panel.custom_minimum_size = Vector2(400, 34)
	panel.size = Vector2(400, 34)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var is_mine := killer == GameState.player_name or victim == GameState.player_name
	var txt := "%s  [%s]%s%s  %s" % [
		killer if killer != GameState.player_name else "ВЫ",
		WeaponData.get_data(weapon_id)["short"],
		"  HS" if headshot else "",
		"  WB" if wallbang else "",
		victim if victim != GameState.player_name else "ВЫ",
	]
	var l := _mk_label(txt, 16, Color(1.0, 0.85, 0.6) if is_mine else Color(0.9, 0.87, 0.78))
	l.position = Vector2(10, 6)
	l.size = Vector2(380, 24)
	panel.add_child(l)
	kill_feed.add_child(panel)
	kill_feed.move_child(panel, 0)
	_kill_entries.append(panel)
	while _kill_entries.size() > 5:
		var old = _kill_entries.pop_front()
		if is_instance_valid(old):
			old.queue_free()


func _on_kill_someone(victim_name: String, weapon_id: String, headshot: bool, wallbang: bool) -> void:
	pass


func _on_hit_confirmed(headshot: bool, killed: bool) -> void:
	_draw_hit_indicator(headshot, killed)


func _on_weapon_changed(id: String) -> void:
	pass


func flash_screen(duration: float, intensity: float) -> void:
	var t := clampf(intensity, 0.3, 1.0)
	flash_rect.color = Color(1, 1, 1, t)
	var tw := create_tween()
	tw.tween_property(flash_rect, "color:a", 0.0, maxf(duration, 0.4))


func hit_flash(amount: float) -> void:
	damage_rect.color = Color(0.55, 0.0, 0.0, clampf(amount, 0.0, 0.55))
	var tw := create_tween()
	tw.tween_property(damage_rect, "color:a", 0.0, 0.4)


func on_player_died(killer_name: String) -> void:
	show_center_msg("ВЫ УБИТЫ", "Убийца: " + killer_name, 3.0)


func set_scoreboard(on: bool) -> void:
	pass


func toggle_buy_menu_external() -> void:
	toggle_buy_menu()


func bomb_planted(site: String) -> void:
	show_center_msg("БОМБА УСТАНОВЛЕНА", "Точка " + site, 3.0)


# ---------------------------------------------------------------------------
# Ввод (touch + mouse)
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if buy_visible:
		return
	if event is InputEventScreenTouch:
		_handle_touch(event.index, event.position, event.pressed)
	elif event is InputEventScreenDrag:
		_handle_drag(event.index, event.position, event.relative)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_handle_touch(0, event.position, event.pressed)
	elif event is InputEventMouseMotion:
		_handle_drag(0, event.position, event.relative)


func _handle_touch(idx: int, pos: Vector2, pressed: bool) -> void:
	if pause_visible or match_end_panel.visible:
		return
	if pressed:
		# кнопки действий
		for key in action_buttons.keys():
			var b: Dictionary = action_buttons[key]
			var rect := Rect2(b["panel"].global_position, b["size"])
			if rect.grow(14).has_point(pos):
				touch_states[key] = idx
				_press_action(key, true)
				b["style"].bg_color = Color(0.9, 0.78, 0.5, 0.5)
				return
		# джойстик
		var stick_rect := Rect2(stick_base.global_position, Vector2(240, 240))
		if stick_rect.grow(70).has_point(pos):
			stick_touch_id = idx
			stick_knob.position = Vector2(70, 70)
			return
		# зона обзора — правая половина экрана (вне кнопок)
		if pos.x > size.x * 0.32 and not _is_action_rect(pos):
			look_touch_id = idx
			look_last = pos
			look_active = true
	else:
		for key in touch_states.keys():
			if touch_states[key] == idx:
				_press_action(key, false)
				var b: Dictionary = action_buttons[key]
				b["style"].bg_color = b["style"].bg_color.darkened(0.0)
				touch_states.erase(key)
		if idx == stick_touch_id:
			stick_touch_id = -1
			stick_knob.position = Vector2(70, 70)
			player.move_intent = Vector2.ZERO
			player.set_hud_stick(false)
			player.walk_mode = false
		if idx == look_touch_id:
			look_touch_id = -1
			look_active = false


func _handle_drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	if idx == stick_touch_id:
		var base_center := stick_base.global_position + Vector2(120, 120)
		var delta := pos - base_center
		var clamped := delta.limit_length(stick_radius)
		stick_knob.position = Vector2(120, 120) + clamped - Vector2(50, 50)
		var norm := clamped / stick_radius
		player.move_intent = Vector2(norm.x, -norm.y)
		player.set_hud_stick(true)
		player.walk_mode = norm.length() < 0.55
	elif idx == look_touch_id:
		if player == null:
			return
		var sens := GameState.sens * 0.012
		player.add_look(rel * sens)
	elif idx == 0 and not touch_states.is_empty():
		pass


func _is_action_rect(pos: Vector2) -> bool:
	for key in action_buttons.keys():
		var b: Dictionary = action_buttons[key]
		var rect := Rect2(b["panel"].global_position, b["size"])
		if rect.grow(20).has_point(pos):
			return true
	return false


func _press_action(key: String, down: bool) -> void:
	if player == null:
		return
	var ws := player.weapon_system
	match key:
		"fire":
			if down:
				if ws and ws.current_id == "awp" and ws.zoom_level > 0:
					pass
				player.fire_down()
			else:
				player.fire_up()
		"aim":
			if down:
				if ws and ws.current_id == "awp":
					ws.zoom_in()
				else:
					player.aim_down()
			else:
				if ws and ws.current_id == "awp":
					pass
				else:
					player.aim_up()
		"jump":
			if down:
				player.jump()
		"crouch":
			if down:
				player.toggle_crouch()
		"reload":
			if down:
				player.request_reload()
		"use":
			if down:
				player.use_pressed()
			else:
				player.use_released()
		"slot1":
			if down:
				player.switch_slot(1)
		"slot2":
			if down:
				player.switch_slot(2)
		"slot3":
			if down:
				player.switch_slot(3)
		"slot4":
			if down:
				player.switch_slot(4)
		"buy":
			if down:
				toggle_buy_menu()
		"pause":
			if down:
				_toggle_pause()


# ---------------------------------------------------------------------------
# Процесс
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if center_timer > 0.0:
		center_timer -= delta
		if center_timer <= 0.0:
			center_title.text = ""
			center_sub.text = ""
	if _hitmarker_timer > 0.0:
		_hitmarker_timer -= delta
		_hitmarker.visible = true
		_hitmarker.modulate = Color(1, 1, 1, clampf(_hitmarker_timer / 0.35, 0.0, 1.0))
	else:
		_hitmarker.visible = false
	# Радар обновляем ~12 раз в секунду
	if Engine.get_process_frames() % 5 == 0:
		_draw_radar_markers()
	if player and player.weapon_system:
		var lvl := player.weapon_system.zoom_level
		if lvl != _zoom_level:
			set_scope(lvl)
		# разброс прицела визуально
		var spread := 0.0
		if player.weapon_system.current_id != "knife":
			spread = clampf(player.move_speed_now * 1.5 + (12.0 if not player.is_on_floor() else 0.0) + player.weapon_system.recoil_index * 2.0, 0.0, 26.0)
		_animate_crosshair(spread)
	# обновление "жизней" в верхней панели
	_update_alive_icons()
	if player and player.has_bomb and main and not main.bomb_planted:
		var site: String = String(main.map.inside_site(player.global_position.x, player.global_position.z)) if main.map else ""
		if site != "":
			center_sub.text = "НАЖМИТЕ [C4] ДЛЯ УСТАНОВКИ"
	fps_label.visible = GameState.show_fps
	if GameState.show_fps:
		fps_label.text = "FPS %d" % int(Engine.get_frames_per_second())


func _animate_crosshair(spread: float) -> void:
	var gap := 6.0 + spread
	for i in _crosshair.get_child_count():
		var r := _crosshair.get_child(i) as ColorRect
		if r == null:
			continue
		match i:
			0:
				r.position.x = gap
			1:
				r.position.x = -gap - r.size.x
			2:
				r.position.y = gap
			3:
				r.position.y = -gap - r.size.y


var _alive_sig := ""


func _update_alive_icons() -> void:
	if main == null:
		return
	var sig := ""
	for p in main.all_players:
		sig += "1" if p.alive else "0"
	if sig == _alive_sig:
		return
	_alive_sig = sig
	for c in alive_dots.get_children():
		c.queue_free()
	for p in main.all_players:
		var d := ColorRect.new()
		d.custom_minimum_size = Vector2(9, 9)
		d.color = (Color(0.5, 0.8, 1.0) if p.team == "CT" else Color(1.0, 0.78, 0.45)) if p.alive else Color(0.28, 0.26, 0.24, 0.6)
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		alive_dots.add_child(d)
