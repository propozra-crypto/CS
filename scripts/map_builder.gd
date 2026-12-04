class_name MapBuilder
extends Node3D
## MapBuilder — процедурная карта в духе de_dust2.
## Две базы (CT/T), длинный мид с двойными дверями, лонг А, тоннели B,
## две полноценные точки закладки (A и B) с укрытиями и граффити.
## Вся геометрия собирается из боксов в несколько объединённых мешей
## (по одному на материал) — это даёт 1 draw call на материал и стабильные 60 FPS.

const TEX := preload("res://scripts/proc_textures.gd")

const WALL_H := 4.2
const THICK := 0.6

# Накопители геометрии по материалам
var _verts: Dictionary = {}
var _norms: Dictionary = {}
var _uvs: Dictionary = {}
var _idxs: Dictionary = {}
var _box_shapes: Array = []           # [center, size]
var _penetrable_zones: Array = []      # AABB пробиваемых ящиков
var _radar_rects: Array = []           # [rect2, color]
var _props: Node3D
var _collision: StaticBody3D
var _level_meshes: Dictionary = {}

# Точки
var ct_spawns: Array = []
var t_spawns: Array = []
var site_a_zone: AABB
var site_b_zone: AABB
var nav_region: NavigationRegion3D
var spawn_look: Vector3 = Vector3.ZERO

# Материалы
var mats: Dictionary = {}
var tex_cache: Dictionary = {}


func build() -> void:
	_make_materials()
	# декорации (бочки, баннеры, граффити) добавляются по ходу сборки карты,
	# поэтому контейнер должен существовать до первой из них
	_props = Node3D.new()
	_props.name = "Props"
	add_child(_props)
	_build_outer()
	_build_t_spawn()
	_build_mid()
	_build_long_a()
	_build_site_a()
	_build_ct_spawn()
	_build_tunnels_b()
	_build_site_b()
	_build_cover_and_dressing()
	_build_ground_plane()
	_flush_geometry()
	_build_props()
	_bake_navigation()
	add_to_group("navmesh_source")


## Сплошная песчаная подложка под всей картой — чтобы за пределами комнат не
## было «пустоты» и игрок не проваливался, если сойдёт с мощения.
func _build_ground_plane() -> void:
	_add_box(Vector3(0, -0.45, -1), Vector3(120, 0.5, 140), "ground", true, false, false)


# ---------------------------------------------------------------------------
# Материалы
# ---------------------------------------------------------------------------

func _mat(key: String, tex: ImageTexture, rough: float, uv_scale_in_mesh: float = 2.0, color: Color = Color.WHITE) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.albedo_color = color
	m.roughness = rough
	m.metallic = 0.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_triplanar = false
	m.uv1_scale = Vector3.ONE
	m.set_meta("uv_world", uv_scale_in_mesh)
	mats[key] = m
	_verts[key] = PackedVector3Array()
	_norms[key] = PackedVector3Array()
	_uvs[key] = PackedVector2Array()
	_idxs[key] = PackedInt32Array()


func _make_materials() -> void:
	# Текстуры генерим один раз по 256px — дешевле по памяти и быстрее импорт.
	_mat("sand", TEX.sandstone(256), 0.92, 2.4)
	_mat("sand_floor", TEX.sandstone(256), 0.95, 2.8, Color(0.94, 0.9, 0.84))
	_mat("ground", TEX.ground(256), 0.98, 3.2)
	_mat("concrete", TEX.concrete(256), 0.9, 2.6)
	_mat("plaster", TEX.plaster(256), 0.9, 2.6)
	_mat("wood", TEX.wood_crate(256), 0.86, 1.0)
	_mat("brick", TEX.brick(256), 0.94, 2.0)
	_mat("rust", TEX.rusty_metal(256), 0.62, 1.6)
	mats["rust"].metallic = 0.55
	_mat("dark_metal", TEX.rusty_metal(128), 0.5, 1.2, Color(0.42, 0.44, 0.46))
	mats["dark_metal"].metallic = 0.65


# ---------------------------------------------------------------------------
# Низкоуровневая сборка боксов
# ---------------------------------------------------------------------------

func _add_box(center: Vector3, size: Vector3, mat_key: String, collide: bool = true,
		penetrable: bool = false, add_radar: bool = true, uv_scale: float = -1.0) -> void:
	if not _verts.has(mat_key):
		return
	var s := uv_scale if uv_scale > 0.0 else float(mats[mat_key].get_meta("uv_world"))
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var c := center
	# +X / -X
	_add_quad(c + Vector3(hx, 0, 0), Vector3(0, 0, -hz), Vector3(0, hy, 0), Vector3(0, 1, 0), mat_key, s)
	_add_quad(c + Vector3(-hx, 0, 0), Vector3(0, 0, hz), Vector3(0, hy, 0), Vector3(0, 1, 0), mat_key, s)
	# +Y / -Y
	_add_quad(c + Vector3(0, hy, 0), Vector3(hx, 0, 0), Vector3(0, 0, hz), Vector3(0, 0, 1), mat_key, s)
	_add_quad(c + Vector3(0, -hy, 0), Vector3(hx, 0, 0), Vector3(0, 0, -hz), Vector3(0, 0, 1), mat_key, s)
	# +Z / -Z
	_add_quad(c + Vector3(0, 0, hz), Vector3(hx, 0, 0), Vector3(0, hy, 0), Vector3(0, 1, 0), mat_key, s)
	_add_quad(c + Vector3(0, 0, -hz), Vector3(-hx, 0, 0), Vector3(0, hy, 0), Vector3(0, 1, 0), mat_key, s)
	if collide:
		# [center, size, penetrable] — пробиваемые ящики должны жить на слое 4
		_box_shapes.append([c, size, penetrable])
	if penetrable:
		_penetrable_zones.append(AABB(c - size * 0.5, size))
	if add_radar and size.y > 1.0:
		_radar_rects.append([Rect2(center.x - size.x * 0.5, center.z - size.z * 0.5, size.x, size.z), Color(0.32, 0.28, 0.22)])


func _add_quad(origin: Vector3, du: Vector3, dv: Vector3, normal: Vector3, mat_key: String, s: float) -> void:
	var idx: int = (_verts[mat_key] as PackedVector3Array).size()
	var u_len := du.length() / s
	var v_len := dv.length() / s
	_verts[mat_key].append(origin)
	_verts[mat_key].append(origin + du)
	_verts[mat_key].append(origin + du + dv)
	_verts[mat_key].append(origin + dv)
	_uvs[mat_key].append(Vector2(0, 0))
	_uvs[mat_key].append(Vector2(u_len, 0))
	_uvs[mat_key].append(Vector2(u_len, v_len))
	_uvs[mat_key].append(Vector2(0, v_len))
	for i in 4:
		_norms[mat_key].append(normal)
	_idxs[mat_key].append(idx)
	_idxs[mat_key].append(idx + 1)
	_idxs[mat_key].append(idx + 2)
	_idxs[mat_key].append(idx)
	_idxs[mat_key].append(idx + 2)
	_idxs[mat_key].append(idx + 3)


## Стена по линии (x1,z1)-(x2,z2) толщиной THICK и высотой h.
func _wall(x1: float, z1: float, x2: float, z2: float, mat: String, h: float = WALL_H, y0: float = 0.0, thick: float = THICK) -> void:
	var a := Vector2(x1, z1)
	var b := Vector2(x2, z2)
	var mid := (a + b) * 0.5
	var len := a.distance_to(b)
	var horiz := absf(b.x - a.x) >= absf(b.y - a.y)
	var size := Vector3(len + thick, h, thick) if horiz else Vector3(thick, h, len + thick)
	_add_box(Vector3(mid.x, y0 + h * 0.5, mid.y), size, mat)


func _floor(x1: float, z1: float, x2: float, z2: float, mat: String, y: float = 0.0) -> void:
	var cx := (x1 + x2) * 0.5
	var cz := (z1 + z2) * 0.5
	var sx := absf(x2 - x1)
	var sz := absf(z2 - z1)
	_add_box(Vector3(cx, y - 0.2, cz), Vector3(sx, 0.4, sz), mat)


func _crate(pos: Vector3, size: float = 1.0, stack: int = 1) -> void:
	for i in stack:
		_add_box(pos + Vector3(0, size * 0.5 + i * size, 0), Vector3(size, size, size), "wood", true, true)


func _barrel(pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.34
	cyl.bottom_radius = 0.34
	cyl.height = 0.95
	cyl.radial_segments = 14
	cyl.rings = 2
	mi.mesh = cyl
	mi.material_override = mats["rust"]
	mi.position = pos + Vector3(0, 0.475, 0)
	_props.add_child(mi)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.34
	shape.height = 0.95
	cs.shape = shape
	body.position = pos + Vector3(0, 0.475, 0)
	body.add_child(cs)
	_props.add_child(body)
	_radar_rects.append([Rect2(pos.x - 0.4, pos.z - 0.4, 0.8, 0.8), Color(0.35, 0.25, 0.2)])


# ---------------------------------------------------------------------------
# Зоны
# ---------------------------------------------------------------------------

func _build_outer() -> void:
	# Внешний контур
	_wall(-52, 62, 52, 62, "sand")
	_wall(-52, -64, 52, -64, "sand")
	_wall(-52, -64, -52, 62, "sand")
	_wall(52, -64, 52, 62, "sand")
	# Земляные полы крупными плитами
	_floor(-52, 30, 52, 62, "ground")
	_floor(-52, -10, 52, 30, "ground")
	_floor(-52, -64, 52, -10, "ground")


func _build_t_spawn() -> void:
	# Южная база террористов (z ~ 44..58)
	_wall(-18, 58.5, 18, 58.5, "plaster")
	_wall(-18, 58.5, -18, 42, "plaster")
	_wall(18, 58.5, 18, 42, "plaster")
	_floor(-18, 42, 18, 58, "sand_floor")
	# Разделители выходов
	_wall(-18, 44, -22, 44, "sand")
	_wall(18, 44, 22, 44, "sand")
	# Укрытия на спавне
	_crate(Vector3(-13, 0, 52), 1.0, 1)
	_crate(Vector3(-11, 0, 52), 1.0, 2)
	_crate(Vector3(12.5, 0, 53.5), 1.0, 1)
	_barrel(Vector3(9.5, 0, 49))
	_barrel(Vector3(10.5, 0, 48.2))
	# Спавны T
	t_spawns.clear()
	for i in 5:
		var x := -6.0 + i * 3.0
		t_spawns.append(Vector3(x, 0.1, 54.0))
	# надпись T SPAWN на стене
	_add_banner(Vector3(0, 2.4, 58.1), "T SPAWN", Color(0.55, 0.12, 0.08))

	# Выход на мид (центр, x -5..5)
	_wall(-5.6, 42, -5.6, 30, "sand")
	_wall(5.6, 42, 5.6, 30, "sand")
	# Выход на лонг (справа, x 22..34)
	_wall(22, 42, 22, 30, "sand")
	_wall(34, 42, 34, 30, "sand")
	# Выход в тоннели (слева, x -34..-22)
	_wall(-34, 42, -34, 30, "sand")
	_wall(-22, 42, -22, 30, "sand")


func _build_mid() -> void:
	# Длинный мид: коридор x -5..5 от z 30 до z -18
	_wall(-6.0, 30, -6.0, -6.0, "sand")
	_wall(6.0, 30, 6.0, -6.0, "sand")
	# "Двойные двери" (mid doors) на z=8: рама + приоткрытые створки
	_wall(-6.0, 8.4, -2.2, 8.4, "sand", 3.6)
	_wall(2.2, 8.4, 6.0, 8.4, "sand", 3.6)
	# створки дверей (приоткрыты внутрь)
	_add_box(Vector3(-4.3, 1.75, 7.7), Vector3(0.16, 3.5, 1.5), "rust", true, false, false)
	_add_box(Vector3(4.3, 1.75, 9.1), Vector3(0.16, 3.5, 1.5), "rust", true, false, false)
	_add_box(Vector3(0, 3.75, 8.4), Vector3(12.6, 0.5, 0.7), "concrete", false, false, false)
	_add_banner(Vector3(0, 3.1, 8.05), "MID", Color(0.75, 0.68, 0.4))
	# После дверей мид расширяется: "топ мид"
	_wall(-9.0, -6.0, -9.0, -22.0, "sand")
	_wall(9.0, -6.0, 9.0, -22.0, "sand")
	# укрытия в миду
	_crate(Vector3(-3.2, 0, 20), 1.0, 1)
	_crate(Vector3(3.4, 0, 12.5), 1.0, 1)
	_crate(Vector3(-7.2, 0, -13.0), 1.0, 1)
	_barrel(Vector3(-8.2, 0, -2.2))
	# Центральные ящики в топ-миде (в стиле dust2)
	_add_box(Vector3(0, 0.6, -14.5), Vector3(2.4, 1.2, 2.4), "wood", true, true)
	_add_box(Vector3(0, 1.8, -14.5), Vector3(1.4, 1.4, 1.4), "wood", true, true)
	# Проход "CT mid" на север к CT спавну
	_wall(-9.0, -22.0, -14.0, -28.0, "sand")
	_wall(9.0, -22.0, 14.0, -28.0, "sand")
	# короткий проход от мида на catwalk к лонгу (z=-18, x 9..24)
	_wall(9.0, -17.0, 24.0, -17.0, "sand", 1.2)
	_floor(9, -19.5, 24, -15.5, "sand_floor")
	_wall(9.0, -15.0, 21.0, -15.0, "concrete", 1.1)
	# "short A" ступени вверх к точке A
	_add_stairs(Vector3(22.5, 0, -19.0), 3, 0.4, Vector3(0.9, 0, 0))


func _build_long_a() -> void:
	# Лонг А: коридор x 22..36 от z 30 до z -26
	_wall(22, 30, 22, -20, "sand")
	_wall(36, 30, 36, -26, "sand")
	# "Long doors" на z=18
	_wall(22, 18.4, 25.6, 18.4, "sand", 3.4)
	_wall(31.2, 18.4, 36, 18.4, "sand", 3.4)
	_add_box(Vector3(29.0, 1.7, 18.0), Vector3(0.16, 3.4, 1.6), "rust", true, false, false)
	_add_banner(Vector3(29, 3.0, 17.6), "LONG A", Color(0.7, 0.14, 0.1))
	# наполнение лонга: ящики, бочки
	_crate(Vector3(25.2, 0, 10.0), 1.0, 1)
	_crate(Vector3(33.0, 0, 4.0), 1.0, 1)
	_barrel(Vector3(24.0, 0, 24.5))
	_barrel(Vector3(33.8, 0, -8.0))
	# "long corner" (яма/угол)
	_wall(22, -20, 22, -26, "brick", 3.0)
	_wall(36, -26, 40, -26, "sand")
	# переход в точку A
	_floor(20, -34, 46, -26, "sand_floor")


func _build_site_a() -> void:
	# Точка А: большая площадь северо-восток x 16..46, z -58..-32
	_wall(16, -34, 16, -58, "sand")
	_wall(46, -32, 46, -58, "sand")
	_wall(16, -58, 46, -58, "sand")
	_wall(46, -32, 40, -32, "sand")
	_wall(24, -32, 16, -32, "sand")
	_floor(16, -58, 46, -32, "sand_floor")
	site_a_zone = AABB(Vector3(18, 0, -55), Vector3(26, 3, 20))
	# Платформа А (высота 1.2) со ступенями у восточной стены
	_add_box(Vector3(40.5, 0.6, -45.0), Vector3(9.0, 1.2, 16.0), "sand")
	_add_stairs(Vector3(35.2, 0, -45.0), 4, 0.3, Vector3(-0.9, 0, 0))
	# Ящики: "дефолт плент"
	_add_box(Vector3(29.0, 0.65, -44.0), Vector3(2.6, 1.3, 2.6), "wood", true, true)
	_add_box(Vector3(29.0, 1.95, -44.0), Vector3(1.6, 1.3, 1.6), "wood", true, true)
	_crate(Vector3(24.0, 0, -50.0), 1.0, 2)
	_crate(Vector3(26.0, 0, -50.0), 1.0, 1)
	_crate(Vector3(41.5, 1.2, -38.0), 1.0, 1)
	_barrel(Vector3(20.0, 0, -38.5))
	_barrel(Vector3(21.0, 0, -37.4))
	# Граффити-указатели на точку A
	_add_graffiti(Vector3(46 - 0.32, 2.2, -40.0), "A", Vector3(-1, 0, 0), 4.4, false)
	_add_graffiti(Vector3(30.0, 2.0, -58 + 0.32), "A", Vector3(0, 0, 1), 5.0, false)
	_add_graffiti(Vector3(16 + 0.32, 2.0, -46.0), "A", Vector3(1, 0, 0), 4.0, false)
	_add_banner(Vector3(30.0, 3.4, -57.9), "BOMBSITE A", Color(0.66, 0.1, 0.08))
	# линия зоны закладки на полу
	_add_floor_decal(Vector3(30, 0.012, -44), Vector3(15, 0, 14), Color(0.62, 0.08, 0.06, 0.55))
	# "короткий А" выход из CT спавна в точку (x 14..18, z -46..-38)
	_wall(16, -46, 16, -42, "sand")
	_wall(14, -34, 14, -42, "sand")
	_wall(14, -46, 16, -46, "sand")
	# "goose" - небольшая ниша
	_wall(16, -34, 16, -40, "sand")


func _build_ct_spawn() -> void:
	# База спецназа на севере (z -58..-44)
	_wall(-16, -44.0, 16, -44.0, "plaster")
	_wall(-16, -44.0, -16, -60, "plaster")
	_wall(16, -44.0, 16, -60, "plaster")
	_wall(-16, -60, 16, -60, "plaster")
	_floor(-16, -60, 16, -44, "concrete")
	# Выходы: центр к миду, запад к B doors, восток к short A
	_wall(-16, -44, -16, -38, "plaster")
	_wall(16, -44, 16, -38, "plaster")
	_wall(-16, -38, -20, -38, "plaster")
	_wall(16, -38, 20, -38, "plaster")
	# ящики и укрытия
	_crate(Vector3(-11, 0, -50), 1.0, 1)
	_crate(Vector3(11, 0, -52), 1.0, 2)
	_barrel(Vector3(-8, 0, -55.5))
	_barrel(Vector3(-7, 0, -56.4))
	# Спавны CT
	ct_spawns.clear()
	for i in 5:
		var x := -6.0 + i * 3.0
		ct_spawns.append(Vector3(x, 0.1, -52.0))
	_add_banner(Vector3(0, 2.6, -59.85), "CT SPAWN", Color(0.15, 0.32, 0.65))
	# CT mid: переход к миду
	_wall(-14, -30, -14, -38, "concrete")
	_wall(14, -30, 14, -38, "concrete")
	_floor(-14, -38, 14, -30, "concrete")


func _build_tunnels_b() -> void:
	# Тоннели B: от T спавна (запад) на север к B
	_wall(-34, 30, -34, 20, "brick")
	_wall(-22, 30, -22, 20, "brick")
	_floor(-34, 20, -22, 44, "sand_floor")
	# крытый тоннель (верх + свет)
	_add_box(Vector3(-28, 3.2, 22), Vector3(12.4, 0.6, 10), "concrete", false, false, false)
	# дальше тоннель сужается
	_wall(-34, 20, -30, 12, "brick")
	_wall(-22, 20, -26, 12, "brick")
	_floor(-34, 12, -22, 20, "ground")
	_wall(-30, 12, -30, -6, "brick")
	_wall(-26, 12, -26, -6, "brick")
	_floor(-30, -6, -26, 12, "concrete")
	_add_box(Vector3(-28, 3.2, 3), Vector3(4.4, 0.6, 18), "concrete", false, false, false)
	# выход в "B коридор"
	_wall(-30, -6, -30, -18, "brick")
	_wall(-26, -6, -22, -14, "brick")
	_floor(-30, -18, -22, -6, "concrete")
	# тёмный тоннель с колоннами
	_crate(Vector3(-28.5, 0, -2), 1.0, 1)
	_barrel(Vector3(-27.0, 0, 6.0))
	# "B doors" со стороны CT спавна
	_wall(-22, -38, -22, -42, "sand")
	_wall(-30, -38, -30, -42, "sand")
	_floor(-30, -42, -22, -38, "sand_floor")
	_add_box(Vector3(-29.2, 1.7, -39.0), Vector3(0.18, 3.4, 1.8), "rust", true, false, false)
	_add_box(Vector3(-22.8, 1.7, -39.0), Vector3(0.18, 3.4, 1.8), "rust", true, false, false)
	_add_box(Vector3(-26, 3.6, -39.0), Vector3(9.0, 0.4, 0.7), "concrete", false, false, false)
	_add_banner(Vector3(-26, 3.0, -38.7), "B", Color(0.66, 0.1, 0.08))


func _build_site_b() -> void:
	# Точка B: северо-запад x -48..-20, z -58..-36
	_wall(-48, -36, -48, -58, "sand")
	_wall(-20, -36, -48, -36, "sand")
	_wall(-48, -58, -20, -58, "sand")
	_wall(-20, -36, -20, -46, "sand")
	_floor(-48, -58, -20, -36, "sand_floor")
	site_b_zone = AABB(Vector3(-46, 0, -56), Vector3(24, 3, 18))
	# Крупные укрытия B
	_add_box(Vector3(-33, 0.9, -46), Vector3(3.2, 1.8, 3.2), "wood", true, true)
	_add_box(Vector3(-33, 2.4, -46), Vector3(2.0, 1.2, 2.0), "wood", true, true)
	_crate(Vector3(-40, 0, -50), 1.0, 2)
	_crate(Vector3(-42, 0, -50), 1.0, 1)
	_crate(Vector3(-24.5, 0, -52), 1.0, 2)
	_barrel(Vector3(-45.5, 0, -39))
	_barrel(Vector3(-44.4, 0, -38.2))
	_barrel(Vector3(-23.0, 0, -44.0))
	# "B platform" - небольшой подиум у стены
	_add_box(Vector3(-44.0, 0.5, -45.0), Vector3(5.0, 1.0, 12.0), "concrete")
	_add_stairs(Vector3(-41.2, 0, -45.0), 3, 0.33, Vector3(0.9, 0, 0))
	# Граффити B
	_add_graffiti(Vector3(-47.68, 2.2, -44.0), "B", Vector3(1, 0, 0), 4.6, false)
	_add_graffiti(Vector3(-34.0, 2.0, -57.68), "B", Vector3(0, 0, 1), 5.0, false)
	_add_graffiti(Vector3(-20.32, 2.2, -50.0), "B", Vector3(-1, 0, 0), 4.0, false)
	_add_banner(Vector3(-34.0, 3.4, -57.85), "BOMBSITE B", Color(0.66, 0.1, 0.08))
	_add_floor_decal(Vector3(-34, 0.012, -46), Vector3(16, 0, 14), Color(0.62, 0.08, 0.06, 0.55))


func _build_cover_and_dressing() -> void:
	# Дополнительные укрытия/ориентиры в ключевых точках
	# mid-to-A catwalk стены
	_wall(24, -26, 24, -30, "concrete", 1.1)
	# Навесы, столбы
	var pole_positions := [Vector3(-12, 0, 36), Vector3(12, 0, 36), Vector3(-18, 0, -34), Vector3(18, 0, -34)]
	for p in pole_positions:
		_add_box(p + Vector3(0, 2.0, 0), Vector3(0.24, 4.0, 0.24), "dark_metal", true, false, false)
		_add_box(p + Vector3(0, 4.1, 0), Vector3(3.2, 0.14, 0.5), "dark_metal", false, false, false)
	# Warning-граффити "C4" на мид-дверях и у точек
	_add_graffiti(Vector3(6.32, 1.6, 16.0), "C4", Vector3(-1, 0, 0), 2.0, true)
	# мешки/бетонные блоки
	var blocks := [
		Vector3(-11.0, 0, 26.0), Vector3(-11.0, 0, 24.4),
		Vector3(15.5, 0, -26.0), Vector3(-15.5, 0, -25.0),
		Vector3(37.0, 0, -30.0), Vector3(-37.5, 0, -33.0),
	]
	for i in blocks.size():
		var b: Vector3 = blocks[i]
		_add_box(b + Vector3(0, 0.45, 0), Vector3(1.6, 0.9, 0.8), "concrete", true, false)
	# Точки появления бомбы (для ботов) и позиции защиты
	_add_floor_decal(Vector3(0, 0.012, 0), Vector3(0.2, 0, 0.2), Color(0, 0, 0, 0))


# ---------------------------------------------------------------------------
# Декор
# ---------------------------------------------------------------------------

func _add_banner(pos: Vector3, text: String, col: Color) -> void:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font_size = 96
	lbl.pixel_size = 0.006
	lbl.modulate = col
	lbl.outline_size = 16
	lbl.outline_modulate = Color(0, 0, 0, 0.35)
	lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	lbl.no_depth_test = false
	lbl.shaded = true
	lbl.position = pos
	_props.add_child(lbl)


func _add_graffiti(pos: Vector3, site: String, normal: Vector3, size_world: float, warn: bool) -> void:
	var mi := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(size_world, size_world)
	mi.mesh = quad
	var m := StandardMaterial3D.new()
	m.albedo_texture = TEX.graffiti_bomb(site, warn)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1, 1, 1, 0.92)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.position = pos
	var b := Basis.looking_at(-normal, Vector3.UP)
	mi.basis = b
	_props.add_child(mi)


func _add_floor_decal(center: Vector3, size: Vector3, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(maxf(size.x, 0.3), maxf(size.z, 0.3))
	mi.mesh = quad
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.position = center
	mi.rotation = Vector3(-PI * 0.5, 0, 0)
	_props.add_child(mi)


func _add_stairs(start: Vector3, steps: int, rise: float, dir: Vector3) -> void:
	for i in steps:
		var p := start + dir * (i * 0.0) + Vector3(0, rise * 0.5 + rise * i, 0)
		var depth := 1.0
		var pos := start + dir.normalized() * (depth * 0.5 + i * depth * 0.0) + Vector3(0, rise * (i + 0.5), 0)
		_add_box(pos, Vector3(3.4, rise * (i + 1), 0.9 + i * 0.9), "concrete", true, false, false)


func _build_props() -> void:
	# Мелочи: ящики уже в геометрии. Фонарные столбы уже добавлены.
	pass


# ---------------------------------------------------------------------------
# Финализация
# ---------------------------------------------------------------------------

func _flush_geometry() -> void:
	# _props создаётся заранее (см. build()), но на случай прямого вызова — проверим
	if _props == null:
		_props = Node3D.new()
		_props.name = "Props"
		add_child(_props)
	_collision = StaticBody3D.new()
	_collision.name = "MapCollision"
	_collision.collision_layer = 1   # LAYER_WORLD
	_collision.collision_mask = 0
	add_child(_collision)
	# Пробиваемые деревянные ящики — отдельное тело на слое 4 (LAYER_CRATE),
	# чтобы пули могли прошивать их, а игроки и боты всё равно упирались.
	var crates := StaticBody3D.new()
	crates.name = "CrateCollision"
	crates.collision_layer = 4       # LAYER_CRATE
	crates.collision_mask = 0
	add_child(crates)
	var shape_count := 0
	var crate_count := 0
	for b in _box_shapes:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = b[1]
		cs.shape = shape
		cs.position = b[0]
		if b.size() > 2 and bool(b[2]):
			crates.add_child(cs)
			crate_count += 1
		else:
			_collision.add_child(cs)
		shape_count += 1
	print("[Map] collision shapes=%d (penetrable crates=%d)" % [shape_count, crate_count])
	for key in _verts.keys():
		if _verts[key].is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _verts[key]
		arrays[Mesh.ARRAY_NORMAL] = _norms[key]
		arrays[Mesh.ARRAY_TEX_UV] = _uvs[key]
		arrays[Mesh.ARRAY_INDEX] = _idxs[key]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, mats[key])
		var mi := MeshInstance3D.new()
		mi.name = "Mesh_" + key
		mi.mesh = mesh
		add_child(mi)
		_level_meshes[key] = mi
		mi.add_to_group("navmesh_source")
	_collision.add_to_group("navmesh_source")
	if crates.get_child_count() > 0:
		crates.add_to_group("navmesh_source")
	_props.add_to_group("navmesh_source")
	print("[Map] boxes=%d draw_meshes=%d" % [shape_count, _level_meshes.size()])


# ---------------------------------------------------------------------------
# Навигация
# ---------------------------------------------------------------------------

func _bake_navigation() -> void:
	var nm := NavigationMesh.new()
	nm.agent_radius = 0.42
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.34
	nm.agent_max_slope = 46.0
	nm.cell_size = 0.3
	nm.cell_height = 0.25
	# Парсим коллизии, а не визуальные меши: это быстро и не требует выгрузки
	# геометрии с GPU (иначе Godot ругается на блокировку рендера при бейке).
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nm.geometry_source_group_name = "navmesh_source"
	nav_region = NavigationRegion3D.new()
	nav_region.name = "NavRegion"
	nav_region.navigation_mesh = nm
	add_child(nav_region)
	var t0 := Time.get_ticks_msec()
	nav_region.bake_navigation_mesh(false)
	print("[Map] navmesh baked in %d ms, polys=%d" % [Time.get_ticks_msec() - t0, nm.get_polygon_count()])


# ---------------------------------------------------------------------------
# Утилиты, используемые ботами и радаром
# ---------------------------------------------------------------------------

func is_inside_penetrable(p: Vector3) -> bool:
	for z in _penetrable_zones:
		if (z as AABB).has_point(p):
			return true
	return false


func inside_site(x: float, z: float) -> String:
	if site_a_zone.size.x > 0 and x > site_a_zone.position.x and x < site_a_zone.position.x + site_a_zone.size.x \
			and z > site_a_zone.position.z and z < site_a_zone.position.z + site_a_zone.size.z:
		return "A"
	if site_b_zone.size.x > 0 and x > site_b_zone.position.x and x < site_b_zone.position.x + site_b_zone.size.x \
			and z > site_b_zone.position.z and z < site_b_zone.position.z + site_b_zone.size.z:
		return "B"
	return ""


func get_radar_texture() -> ImageTexture:
	var w := 512
	var h := 512
	var img: Image = Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.84, 0.77, 0.62, 0.0))
	var min_x := -54.0
	var max_x := 54.0
	var min_z := -66.0
	var max_z := 66.0
	for y in h:
		for x in w:
			img.set_pixel(x, y, Color(0.86, 0.79, 0.64, 0.18))
	for r in _radar_rects:
		var rect: Rect2 = r[0]
		var col: Color = r[1]
		if col.a < 0.4:
			continue
		var x0 := int((rect.position.x - min_x) / (max_x - min_x) * w)
		var x1 := int((rect.position.x + rect.size.x - min_x) / (max_x - min_x) * w)
		var z0 := int((rect.position.y - min_z) / (max_z - min_z) * h)
		var z1 := int((rect.position.y + rect.size.y - min_z) / (max_z - min_z) * h)
		for yy in range(maxi(0, z0), mini(h, z1)):
			for xx in range(maxi(0, x0), mini(w, x1)):
				img.set_pixel(xx, yy, Color(col.r, col.g, col.b, 0.92))
	# Точки A и B
	_draw_radar_site(img, site_a_zone, min_x, max_x, min_z, max_z, w, h, Color(0.75, 0.15, 0.1, 0.5))
	_draw_radar_site(img, site_b_zone, min_x, max_x, min_z, max_z, w, h, Color(0.75, 0.15, 0.1, 0.5))
	return ImageTexture.create_from_image(img)


func _draw_radar_site(img: Image, zone: AABB, min_x: float, max_x: float, min_z: float, max_z: float, w: int, h: int, col: Color) -> void:
	if zone.size.x <= 0:
		return
	var x0 := int((zone.position.x - min_x) / (max_x - min_x) * w)
	var x1 := int((zone.position.x + zone.size.x - min_x) / (max_x - min_x) * w)
	var z0 := int((zone.position.z - min_z) / (max_z - min_z) * h)
	var z1 := int((zone.position.z + zone.size.z - min_z) / (max_z - min_z) * h)
	for yy in range(maxi(0, z0), mini(h, z1)):
		for xx in range(maxi(0, x0), mini(w, x1)):
			img.set_pixel(xx, yy, col)


## Перевод мировой позиции в UV радара (0..1).
func world_to_radar(p: Vector3) -> Vector2:
	var min_x := -54.0
	var max_x := 54.0
	var min_z := -66.0
	var max_z := 66.0
	return Vector2((p.x - min_x) / (max_x - min_x), (p.z - min_z) / (max_z - min_z))
