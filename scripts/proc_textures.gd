extends RefCounted
## ProcTextures — процедурная генерация всех текстур окружения без внешних файлов.
## Песчаник Dust2, бетон, дерево ящиков, кирпич, ржавый металл, граффити,
## служебные маркировки, вспышка дульного пламени и "дыра" от пули.

static var _cache: Dictionary = {}
static var _noise_seed: int = 1337


static func _hash_noise(x: int, y: int, seed_v: int) -> float:
	var h := x * 374761393 + y * 668265263 + seed_v * 144665 + 1013904223
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 65535.0


static func _smooth_noise(x: float, y: float, seed_v: int) -> float:
	var xi := int(floor(x))
	var yi := int(floor(y))
	var xf := x - xi
	var yf := y - yi
	var u := xf * xf * (3.0 - 2.0 * xf)
	var v := yf * yf * (3.0 - 2.0 * yf)
	var a := _hash_noise(xi, yi, seed_v)
	var b := _hash_noise(xi + 1, yi, seed_v)
	var c := _hash_noise(xi, yi + 1, seed_v)
	var d := _hash_noise(xi + 1, yi + 1, seed_v)
	return lerpf(lerpf(a, b, u), lerpf(c, d, u), v)


static func _fbm(x: float, y: float, octaves: int, seed_v: int) -> float:
	var total := 0.0
	var amp := 0.5
	var freq := 1.0
	var norm := 0.0
	for i in octaves:
		total += _smooth_noise(x * freq, y * freq, seed_v + i * 97) * amp
		norm += amp
		amp *= 0.5
		freq *= 2.0
	return total / maxf(norm, 0.0001)


static func _img(size: int) -> Image:
	return Image.create_empty(size, size, false, Image.FORMAT_RGB8)


static func _finish(img: Image, key: String) -> ImageTexture:
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


## Песчаник Dust2: тёплый жёлто-охристый блок с раствором и крапинами.
static func sandstone(size: int = 256) -> ImageTexture:
	if _cache.has("sandstone_%d" % size):
		return _cache["sandstone_%d" % size]
	var img := _img(size)
	var blocks_x := 4
	var blocks_y := 8
	var bw := float(size) / blocks_x
	var bh := float(size) / blocks_y
	for y in size:
		for x in size:
			var row := int(y / bh)
			var offset := (bw * 0.5) if row % 2 == 1 else 0.0
			var bx := fmod(float(x) + offset, bw)
			var by := fmod(float(y), bh)
			var mort_x := minf(bx, bw - bx)
			var mort_y := minf(by, bh - by)
			var mortar := minf(mort_x, mort_y)
			var n := _fbm(float(x) * 0.06, float(y) * 0.06, 4, 11)
			var grain := _hash_noise(x, y, 7)
			var base := Color(0.76, 0.64, 0.44)
			base = base.lerp(Color(0.83, 0.72, 0.52), n)
			base = base.lerp(Color(0.66, 0.54, 0.36), n * 0.25)
			base = base.lightened(grain * 0.06 - 0.03)
			if mortar < 2.2:
				var m := 1.0 - mortar / 2.2
				base = base.lerp(Color(0.56, 0.48, 0.37), m * 0.85)
			# пятна выветривания
			var weather := _fbm(float(x) * 0.012 + 40.0, float(y) * 0.012, 3, 23)
			if weather > 0.62:
				base = base.lerp(Color(0.7, 0.6, 0.45), (weather - 0.62) * 1.4)
			img.set_pixel(x, y, base)
	return _finish(img, "sandstone_%d" % size)


## Бетон: серый, шероховатый, с трещинами и потёками.
static func concrete(size: int = 256) -> ImageTexture:
	if _cache.has("concrete_%d" % size):
		return _cache["concrete_%d" % size]
	var img := _img(size)
	for y in size:
		for x in size:
			var n := _fbm(float(x) * 0.04, float(y) * 0.04, 5, 51)
			var grain := _hash_noise(x, y, 71)
			var c := Color(0.52, 0.52, 0.5)
			c = c.lerp(Color(0.6, 0.6, 0.58), n)
			c = c.lerp(Color(0.42, 0.42, 0.41), (1.0 - n) * 0.35)
			c = c.lightened(grain * 0.05 - 0.025)
			# тонкие трещины по границам воронки шума
			var crack := absf(_fbm(float(x) * 0.03 + 9.0, float(y) * 0.03 + 3.0, 4, 88) - 0.5)
			if crack < 0.012:
				c = c.darkened(0.35)
			# затирка (потёки)
			var drip := _fbm(float(x) * 0.01, float(y) * 0.09, 3, 5)
			if drip < 0.28:
				c = c.darkened(0.06)
			img.set_pixel(x, y, c)
	return _finish(img, "concrete_%d" % size)


## Деревянный ящик: доски, волокна, гвозди.
static func wood_crate(size: int = 256) -> ImageTexture:
	if _cache.has("crate_%d" % size):
		return _cache["crate_%d" % size]
	var img := _img(size)
	var planks := 4
	var ph := float(size) / planks
	for y in size:
		for x in size:
			var side_plank := x < size * 0.12 or x > size * 0.88 or y < size * 0.12 or y > size * 0.88
			var px := x
			var py := y
			if side_plank:
				px = x + y  # диагональ рамки
			var plank := int(y / ph)
			var fiber := _fbm(float(px) * 0.9, float(py) * 0.06, 4, 31 + plank)
			var rings := sin(float(px) * 0.35 + fiber * 5.0 + plank * 2.0) * 0.5 + 0.5
			var base := Color(0.52, 0.36, 0.19)
			base = base.lerp(Color(0.62, 0.45, 0.25), fiber)
			base = base.lerp(Color(0.41, 0.28, 0.15), rings * 0.35)
			var seam := minf(fmod(float(y), ph), ph - fmod(float(y), ph))
			if seam < 2.0:
				base = base.darkened(0.4)
			if side_plank:
				base = base.darkened(0.12)
			# гвозди
			for nx in [size * 0.16, size * 0.84]:
				for ny in [size * 0.16, size * 0.5, size * 0.84]:
					var d := Vector2(float(x) - nx, float(y) - ny).length()
					if d < 3.2:
						base = Color(0.28, 0.27, 0.26) if d < 2.0 else Color(0.2, 0.19, 0.18)
			img.set_pixel(x, y, base)
	return _finish(img, "crate_%d" % size)


## Кирпич: красно-коричневый, с кладкой и шероховатостью.
static func brick(size: int = 256) -> ImageTexture:
	if _cache.has("brick_%d" % size):
		return _cache["brick_%d" % size]
	var img := _img(size)
	var rows := 8
	var rh := float(size) / rows
	var bw := float(size) / 4.0
	for y in size:
		for x in size:
			var row := int(y / rh)
			var off := bw * 0.5 if row % 2 == 1 else 0.0
			var bx := fmod(float(x) + off, bw)
			var by := fmod(float(y), rh)
			var n := _fbm(float(x) * 0.08, float(y) * 0.08, 4, 61)
			var brick_c := Color(0.55, 0.27, 0.2).lerp(Color(0.66, 0.35, 0.26), n)
			brick_c = brick_c.lightened(_hash_noise(x, y, 3) * 0.08 - 0.04)
			var mortar := minf(minf(bx, bw - bx), minf(by, rh - by))
			if mortar < 2.6:
				brick_c = Color(0.63, 0.61, 0.56) * (0.9 + n * 0.2)
			img.set_pixel(x, y, brick_c)
	return _finish(img, "brick_%d" % size)


## Ржавый металл: тёмная сталь с рыжими пятнами коррозии.
static func rusty_metal(size: int = 256) -> ImageTexture:
	if _cache.has("rust_%d" % size):
		return _cache["rust_%d" % size]
	var img := _img(size)
	for y in size:
		for x in size:
			var n := _fbm(float(x) * 0.05, float(y) * 0.05, 5, 17)
			var rust := _fbm(float(x) * 0.03 + 13.0, float(y) * 0.03 + 7.0, 4, 41)
			var c := Color(0.34, 0.35, 0.37)
			c = c.lerp(Color(0.45, 0.46, 0.47), n)
			if rust > 0.52:
				c = c.lerp(Color(0.5, 0.27, 0.12), clampf((rust - 0.52) * 2.2, 0.0, 0.9))
			c = c.lightened(_hash_noise(x, y, 5) * 0.05 - 0.025)
			# вертикальные царапины
			if _hash_noise(int(x / 3), y, 9) > 0.985:
				c = c.lightened(0.08)
			img.set_pixel(x, y, c)
	return _finish(img, "rust_%d" % size)


## Штукатурка/стена базы CT (светлый беж с потёртостями).
static func plaster(size: int = 256) -> ImageTexture:
	if _cache.has("plaster_%d" % size):
		return _cache["plaster_%d" % size]
	var img := _img(size)
	for y in size:
		for x in size:
			var n := _fbm(float(x) * 0.035, float(y) * 0.035, 4, 91)
			var c := Color(0.78, 0.74, 0.65).lerp(Color(0.64, 0.6, 0.52), n)
			c = c.lightened(_hash_noise(x, y, 2) * 0.04 - 0.02)
			var stain := _fbm(float(x) * 0.008, float(y) * 0.02 + 60.0, 3, 77)
			if stain < 0.35:
				c = c.darkened((0.35 - stain) * 0.35)
			img.set_pixel(x, y, c)
	return _finish(img, "plaster_%d" % size)


## Асфальт/утоптанный песок (дорога мид, земля).
static func ground(size: int = 256) -> ImageTexture:
	if _cache.has("ground_%d" % size):
		return _cache["ground_%d" % size]
	var img := _img(size)
	for y in size:
		for x in size:
			var n := _fbm(float(x) * 0.09, float(y) * 0.09, 4, 3)
			var c := Color(0.66, 0.57, 0.41).lerp(Color(0.53, 0.45, 0.33), n)
			# камешки
			var g := _hash_noise(x, y, 13)
			if g > 0.93:
				c = c.lightened(0.1)
			elif g < 0.04:
				c = c.darkened(0.12)
			img.set_pixel(x, y, c)
	return _finish(img, "ground_%d" % size)


## Граффити-указатель (буква A, B или C4) на прозрачной текстуре.
static func graffiti_bomb(site: String, warn: bool = false, size: int = 256) -> ImageTexture:
	var key := "graffiti_%s_%s_%d" % [site, str(warn), size]
	if _cache.has(key):
		return _cache[key]
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var col := Color(0.62, 0.06, 0.05) if not warn else Color(0.78, 0.62, 0.08)
	var rng := RandomNumberGenerator.new()
	rng.seed = site.hash()
	# Крупная буква рисуется прямоугольными штрихами с рваными краями.
	var strokes: Array = []
	var s := float(size)
	match site:
		"A":
			strokes = [
				[Vector2(0.18, 0.82), Vector2(0.42, 0.16), 0.11],
				[Vector2(0.42, 0.16), Vector2(0.64, 0.82), 0.11],
				[Vector2(0.28, 0.58), Vector2(0.54, 0.58), 0.08],
			]
		"B":
			strokes = [
				[Vector2(0.24, 0.14), Vector2(0.24, 0.84), 0.1],
				[Vector2(0.24, 0.16), Vector2(0.6, 0.28), 0.1],
				[Vector2(0.6, 0.28), Vector2(0.58, 0.47), 0.1],
				[Vector2(0.24, 0.48), Vector2(0.64, 0.62), 0.1],
				[Vector2(0.64, 0.62), Vector2(0.6, 0.81), 0.1],
				[Vector2(0.24, 0.84), Vector2(0.62, 0.84), 0.1],
			]
		"C4":
			strokes = [
				[Vector2(0.14, 0.5), Vector2(0.52, 0.2), 0.1],
				[Vector2(0.14, 0.5), Vector2(0.52, 0.8), 0.1],
				[Vector2(0.6, 0.24), Vector2(0.6, 0.76), 0.08],
				[Vector2(0.6, 0.24), Vector2(0.82, 0.32), 0.08],
				[Vector2(0.6, 0.76), Vector2(0.82, 0.68), 0.08],
				[Vector2(0.82, 0.32), Vector2(0.82, 0.68), 0.08],
			]
	for y in size:
		for x in size:
			var p := Vector2(float(x) / s, float(y) / s)
			var d := 999.0
			for st in strokes:
				var a: Vector2 = st[0]
				var b: Vector2 = st[1]
				var w: float = st[2]
				var ab := b - a
				var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
				var closest := a + ab * t
				d = minf(d, p.distance_to(closest) - w)
			# рваный край: возмущение шумом
			d += (_fbm(float(x) * 0.05, float(y) * 0.05, 3, 3) - 0.5) * 0.05
			if d < 0.012:
				cols_put(img, x, y, col)
			elif d < 0.03:
				cols_put(img, x, y, col.darkened(0.25))
	# брызги
	for i in 40:
		var bx := rng.randi_range(0, size - 1)
		var by := rng.randi_range(0, size - 1)
		var rad := rng.randi_range(1, 4)
		for dx in range(-rad, rad + 1):
			for dy in range(-rad, rad + 1):
				if dx * dx + dy * dy <= rad * rad:
					var px := bx + dx
					var py := by + dy
					if px >= 0 and py >= 0 and px < size and py < size:
						cols_put(img, px, py, col.darkened(rng.randf_range(0.0, 0.2)))
	img.generate_mipmaps()
	_cache[key] = ImageTexture.create_from_image(img)
	return _cache[key]


static func cols_put(img: Image, x: int, y: int, c: Color) -> void:
	var e := img.get_pixel(x, y)
	img.set_pixel(x, y, c.lerp(e, e.a))


## Трафаретная маркировка (overlay RGBA).
static func stencil_label(text: String, fg: Color, size_x: int = 256, size_y: int = 128) -> ImageTexture:
	var key := "stencil_%s_%s" % [text, fg.to_html()]
	if _cache.has(key):
		return _cache[key]
	var img: Image = Image.create_empty(size_x, size_y, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# Простой векторный шрифт: только цифры/буквы, нужные для маркеров.
	var glyphs := {
		"A": [[0, 1, 0.5, 0], [1, 1, 0.5, 0], [0.25, 0.55, 0.75, 0.55]],
	}
	var ch_w := float(size_x) / maxf(float(text.length()), 1.0)
	for i in text.length():
		var ch := text.substr(i, 1)
		var ox := i * ch_w
		if ch == "A" or ch == "B" or ch == "1" or ch == "2" or ch == "3" or ch == "4":
			_draw_glyph(img, ch, ox, 0.0, ch_w, float(size_y), fg)
	img.generate_mipmaps()
	_cache[key] = ImageTexture.create_from_image(img)
	return _cache[key]


static func _draw_glyph(img: Image, ch: String, ox: float, oy: float, w: float, h: float, c: Color) -> void:
	var segs := []
	match ch:
		"A":
			segs = [[0.5, 0.05, 0.08, 0.95], [0.8, 0.05, 0.92, 0.95], [0.22, 0.62, 0.78, 0.62]]
		"B":
			segs = [[0.08, 0.05, 0.08, 0.95], [0.08, 0.1, 0.7, 0.18], [0.7, 0.18, 0.72, 0.45], [0.08, 0.45, 0.8, 0.55], [0.8, 0.55, 0.78, 0.9], [0.08, 0.9, 0.75, 0.9]]
		"1":
			segs = [[0.5, 0.05, 0.5, 0.95], [0.28, 0.28, 0.5, 0.05], [0.25, 0.95, 0.75, 0.95]]
		"2":
			segs = [[0.12, 0.25, 0.4, 0.05], [0.4, 0.05, 0.85, 0.2], [0.85, 0.2, 0.78, 0.55], [0.78, 0.55, 0.1, 0.95], [0.1, 0.95, 0.95, 0.95]]
		"3":
			segs = [[0.12, 0.15, 0.85, 0.12], [0.5, 0.12, 0.82, 0.45], [0.82, 0.45, 0.5, 0.55], [0.5, 0.55, 0.85, 0.75], [0.85, 0.75, 0.15, 0.92]]
		"4":
			segs = [[0.7, 0.05, 0.7, 0.95], [0.7, 0.05, 0.1, 0.68], [0.1, 0.68, 0.92, 0.68]]
	if segs.is_empty():
		return
	for sgm in segs:
		var ax: float = ox + sgm[0] * w
		var ay: float = oy + sgm[1] * h
		var bx: float = ox + sgm[2] * w
		var by: float = oy + sgm[3] * h
		_stamp_line(img, ax, ay, bx, by, maxf(w * 0.09, 4.0), c)


static func _stamp_line(img: Image, ax: float, ay: float, bx: float, by: float, r: float, c: Color) -> void:
	var minx := int(maxf(0, minf(ax, bx) - r))
	var maxx := int(minf(img.get_width() - 1, maxf(ax, bx) + r))
	var miny := int(maxf(0, minf(ay, by) - r))
	var maxy := int(minf(img.get_height() - 1, maxf(ay, by) + r))
	for y in range(miny, maxy + 1):
		for x in range(minx, maxx + 1):
			var p := Vector2(x, y)
			var a := Vector2(ax, ay)
			var b := Vector2(bx, by)
			var ab := b - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
			if p.distance_to(a + ab * t) <= r:
				img.set_pixel(x, y, c)


## Текстура дульного пламени (аддитивная).
static func muzzle_flash(size: int = 64) -> ImageTexture:
	if _cache.has("muzzle"):
		return _cache["muzzle"]
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in size:
		for x in size:
			var p := Vector2(float(x), float(y)) / float(size) - Vector2(0.5, 0.5)
			var r := p.length()
			var ang := p.angle()
			var spikes := 0.18 + 0.16 * absf(sin(ang * 4.0))
			var a := clampf(1.0 - r / spikes, 0.0, 1.0)
			var col := Color(1.0, 0.92, 0.55).lerp(Color(1.0, 0.45, 0.08), clampf(r / 0.3, 0.0, 1.0))
			col.a = pow(a, 1.8)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	_cache["muzzle"] = ImageTexture.create_from_image(img)
	return _cache["muzzle"]


## Отверстие от пули.
static func bullet_hole(size: int = 32) -> ImageTexture:
	if _cache.has("bullethole"):
		return _cache["bullethole"]
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var p := Vector2(float(x), float(y)) / float(size) - Vector2(0.5, 0.5)
			var r := p.length()
			var crack := 1.0 if absf(sin(p.angle() * 6.0)) < 0.12 else 0.0
			var a := clampf(1.0 - r / 0.34, 0.0, 1.0)
			if crack > 0.5 and r < 0.46:
				a = maxf(a, 0.55)
			var c := Color(0.06, 0.05, 0.045)
			c.a = clampf(pow(a, 1.3), 0.0, 1.0)
			img.set_pixel(x, y, c)
	_cache["bullethole"] = ImageTexture.create_from_image(img)
	return _cache["bullethole"]


## Деколь попадания (тёмное пятно в цвет поверхности) — используется как "брызги".
static func impact_decal(size: int = 48) -> ImageTexture:
	if _cache.has("impact"):
		return _cache["impact"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for i in 90:
		var ang := rng.randf() * TAU
		var dist := pow(rng.randf(), 1.6) * 0.45
		var cx := int(size * (0.5 + cos(ang) * dist))
		var cy := int(size * (0.5 + sin(ang) * dist))
		var rr := 1 + int(pow(1.0 - dist * 2.0, 2.0) * 3.0)
		for dx in range(-rr, rr + 1):
			for dy in range(-rr, rr + 1):
				if dx * dx + dy * dy <= rr * rr:
					var px := clampi(cx + dx, 0, size - 1)
					var py := clampi(cy + dy, 0, size - 1)
					img.set_pixel(px, py, Color(0.12, 0.1, 0.08, 0.75))
	_cache["impact"] = ImageTexture.create_from_image(img)
	return _cache["impact"]


## Круглая частица дыма/искры (мягкое белое пятно).
static func speck(size: int = 32) -> ImageTexture:
	if _cache.has("speck"):
		return _cache["speck"]
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var p := Vector2(float(x), float(y)) / float(size) - Vector2(0.5, 0.5)
			var a := clampf(1.0 - p.length() * 2.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, pow(a, 1.5)))
	_cache["speck"] = ImageTexture.create_from_image(img)
	return _cache["speck"]


static func smoke_puff(size: int = 128) -> ImageTexture:
	if _cache.has("smokepuff"):
		return _cache["smokepuff"]
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in size:
		for x in size:
			var p := Vector2(float(x), float(y)) / float(size) - Vector2(0.5, 0.5)
			var r := p.length()
			var n := _fbm(float(x) * 0.06, float(y) * 0.06, 4, 9)
			var a := clampf((1.0 - r * 1.9) * (0.55 + n * 0.9), 0.0, 1.0)
			var c := Color(0.86, 0.86, 0.84)
			c.a = a
			img.set_pixel(x, y, c)
	_cache["smokepuff"] = ImageTexture.create_from_image(img)
	return _cache["smokepuff"]
