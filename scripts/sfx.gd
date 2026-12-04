extends Node
## Sfx (autoload)
## Процедурный звуковой движок Counter-Strike: выстрелы, шаги, перезарядка,
## пиканье C4, попадания, взрывы. Всё генерируется в рантайме средствами
## AudioStreamGenerator + пул AudioStreamPlayer'ов, без внешних аудиофайлов.

const MIX_RATE := 22050
const POOL_SIZE := 20
const MAX_DISTANCE := 70.0

var _players: Array[AudioStreamPlayer] = []
var _pb: Array[AudioStreamGeneratorPlayback] = []
var _cursor := 0
var _listener_global: Node3D = null
var _smoke_hiss: AudioStreamPlayer

# Кэш сгенерированных буферов (имя -> PackedVector2Array)
var _cache: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		p.volume_db = -3.0
		p.max_polyphony = 1
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = MIX_RATE
		gen.buffer_length = 0.6
		p.stream = gen
		add_child(p)
		p.play()
		_players.append(p)
		var b := p.get_stream_playback() as AudioStreamGeneratorPlayback
		_pb.append(b)
	_smoke_hiss = AudioStreamPlayer.new()
	_smoke_hiss.volume_db = -22.0
	add_child(_smoke_hiss)


func set_listener(node: Node3D) -> void:
	_listener_global = node


# --------------------------------------------------------------------------
# Синтез
# --------------------------------------------------------------------------

func _noise(seed_val: int) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	return rng.randf() * 2.0 - 1.0


static func _rand() -> float:
	return randf() * 2.0 - 1.0


func _gen_shot(kind: String, seed_val: int) -> PackedVector2Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var dur := 0.42
	var count := int(dur * MIX_RATE)
	var buf := PackedVector2Array()
	buf.resize(count)
	var env_attack := 0.002
	var lp := 0.0
	var lp2 := 0.0
	var filter := 0.35
	var thump_pitch := 1.0
	match kind:
		"ak47", "ak47_s":
			filter = 0.42
			thump_pitch = 0.62
		"m4a4":
			filter = 0.5
			thump_pitch = 0.78
		"awp":
			filter = 0.3
			thump_pitch = 0.42
			dur = 0.85
			count = int(dur * MIX_RATE)
			buf.resize(count)
		"usp_s":
			filter = 0.86
			thump_pitch = 1.5
			dur = 0.22
			count = int(dur * MIX_RATE)
			buf.resize(count)
		"glock", "deagle":
			filter = 0.62 if kind == "glock" else 0.4
			thump_pitch = 1.2 if kind == "glock" else 0.85
		"knife":
			dur = 0.18
			count = int(dur * MIX_RATE)
			buf.resize(count)
			filter = 0.55
			thump_pitch = 2.2
		"headshot":
			filter = 0.9
			thump_pitch = 0.3
			dur = 0.3
			count = int(dur * MIX_RATE)
			buf.resize(count)
		"hit":
			filter = 0.75
			thump_pitch = 1.7
			dur = 0.12
			count = int(dur * MIX_RATE)
			buf.resize(count)
		"explosion":
			filter = 0.16
			thump_pitch = 0.28
			dur = 1.8
			count = int(dur * MIX_RATE)
			buf.resize(count)
		"flashbang":
			filter = 0.5
			thump_pitch = 0.6
			dur = 1.2
			count = int(dur * MIX_RATE)
			buf.resize(count)
		"whizz":
			filter = 0.55
			thump_pitch = 2.0
			dur = 0.16
			count = int(dur * MIX_RATE)
			buf.resize(count)
		"beep":
			filter = 1.0
			thump_pitch = 1.0
			dur = 0.09
			count = int(dur * MIX_RATE)
			buf.resize(count)
		"step":
			filter = 0.3
			thump_pitch = 1.0
			dur = 0.12
			count = int(dur * MIX_RATE)
			buf.resize(count)
		"reload":
			filter = 0.6
			thump_pitch = 1.9
			dur = 0.09
			count = int(dur * MIX_RATE)
			buf.resize(count)
	# Коэффициенты под тип
	var amp := 1.0
	match kind:
		"explosion": amp = 1.0
		"hit": amp = 0.35
		"step": amp = 0.22
		"beep": amp = 0.5
		"knife": amp = 0.55
		"whizz": amp = 0.5
		"reload": amp = 0.4
		"usp_s": amp = 0.45
	# Тонкая настройка "тона" через прореживание (грубый pitch shift)
	var step := maxf(0.25, 2.0 - thump_pitch)
	var idx := 0.0
	for i in count:
		var t := float(i) / float(MIX_RATE)
		idx += step
		var ii := int(idx)
		if ii >= count - 1:
			break
		var noise := rng.randf_range(-1.0, 1.0)
		lp += filter * (noise - lp)
		var filtered := lp
		# Нижний "бум" тела выстрела
		var thump := sin(TAU * (92.0 * thump_pitch) * t) * exp(-t * 26.0)
		# Прямоугольное щёлканье
		var crack := 0.0
		if t < 0.012:
			crack = (1.0 - t / 0.012) * 0.9
		# Хвост с лёгким эхом
		var tail := filtered * exp(-t * 9.0) * (1.0 - exp(-t / env_attack))
		var echo := filtered * exp(-t * 4.0) * 0.25 * sin(TAU * 3.3 * t)
		var s := (filtered * 1.1 * exp(-t * 22.0) + thump * 0.9 + crack) * 0.85 + tail * 0.35 + echo
		# Лёгкое клиппирование
		s = clampf(s * amp, -1.0, 1.0)
		buf[ii] = Vector2(s, s)
	return buf


func _gen_tone(freq: float, dur: float, decay: float, harmonics: float = 0.6) -> PackedVector2Array:
	var count := int(dur * MIX_RATE)
	var buf := PackedVector2Array()
	buf.resize(count)
	for i in count:
		var t := float(i) / float(MIX_RATE)
		var s := sin(TAU * freq * t) * exp(-t * decay)
		s += sin(TAU * freq * 2.0 * t) * exp(-t * decay * 1.6) * harmonics
		s += sin(TAU * freq * 3.0 * t) * exp(-t * decay * 2.4) * harmonics * 0.4
		s = clampf(s * 0.55, -1.0, 1.0)
		buf[i] = Vector2(s, s)
	return buf


func _gen_steps() -> PackedVector2Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77123
	var count := int(0.16 * MIX_RATE)
	var buf := PackedVector2Array()
	buf.resize(count)
	var lp := 0.0
	for i in count:
		var t := float(i) / float(MIX_RATE)
		var n := rng.randf_range(-1.0, 1.0)
		lp += 0.16 * (n - lp)
		var s := lp * (1.0 - exp(-t / 0.001)) * exp(-t * 42.0)
		s += sin(TAU * 105.0 * t) * exp(-t * 55.0) * 0.6
		buf[i] = Vector2(s * 0.8, s * 0.8)
	return buf


func _get_buf(name: String) -> PackedVector2Array:
	if _cache.has(name):
		return _cache[name]
	var b: PackedVector2Array
	if name == "step":
		b = _gen_steps()
	elif name == "reload":
		b = _gen_tone(880.0, 0.09, 34.0, 0.5)
	elif name == "beep":
		b = _gen_tone(2100.0, 0.09, 22.0, 0.2)
	elif name == "bomb_planted":
		b = _gen_tone(640.0, 0.32, 7.0, 0.8)
	elif name == "round_start":
		b = _gen_tone(440.0, 0.5, 3.4, 0.9)
	elif name == "planted_alert":
		b = _gen_tone(330.0, 0.6, 3.0, 1.0)
	elif name == "defuse_start":
		b = _gen_tone(520.0, 0.5, 4.0, 0.7)
	elif name == "win":
		b = _gen_tone(392.0, 0.9, 2.2, 1.2)
	elif name == "lose":
		b = _gen_tone(196.0, 1.1, 1.8, 1.1)
	else:
		b = _gen_shot(name, 1000 + name.hash() % 5000)
	_cache[name] = b
	return b


# --------------------------------------------------------------------------
# Воспроизведение
# --------------------------------------------------------------------------

func _pitch_for(kind: String) -> float:
	match kind:
		"step": return randf_range(0.86, 1.16)
		"beep": return 1.0
		"hit", "headshot": return randf_range(0.94, 1.1)
		"reload": return randf_range(0.95, 1.06)
		_: return randf_range(0.96, 1.04)


## Проиграть звук без позиции (2D / UI / игрок).
func play_2d(kind: String, volume_db: float = 0.0) -> void:
	_play(kind, volume_db, 0.0)


## Проиграть позиционный звук в мире.
func play_at(kind: String, pos: Vector3, volume_db: float = 0.0) -> void:
	var att := 0.0
	if _listener_global != null and _listener_global.is_inside_tree():
		var d := _listener_global.global_position.distance_to(pos)
		if d > MAX_DISTANCE:
			return
		att = -clampf(d * 0.55, 0.0, 30.0)
	_play(kind, volume_db + att, _pan_for(pos))


func _pan_for(pos: Vector3) -> float:
	if _listener_global == null or not _listener_global.is_inside_tree():
		return 0.0
	var to := pos - _listener_global.global_position
	var right := -_listener_global.global_transform.basis.x
	var pan := clampf(to.normalized().dot(right), -1.0, 1.0)
	return pan * 0.8


func _play(kind: String, volume_db: float, pan: float = 0.0) -> void:
	var buf := _get_buf(kind)
	var pitch := _pitch_for(kind)
	if _pb.is_empty():
		return
	# Берём следующий слот циклически; старые звуки не важнее новых.
	_cursor = (_cursor + 1) % _pb.size()
	var pb := _pb[_cursor]
	var player := _players[_cursor]
	player.volume_db = volume_db
	# pitch-shift через изменение скорости буфера
	var count := int(buf.size() / pitch)
	if count <= 0:
		return
	var frames := mini(count, pb.get_frames_available())
	if frames <= 0:
		return
	var out := PackedVector2Array()
	out.resize(frames)
	for i in frames:
		var src := buf[int(i * pitch)] if int(i * pitch) < buf.size() else Vector2.ZERO
		out[i] = src
	# панорамирование
	if absf(pan) > 0.05:
		var l := 1.0 - maxf(0.0, pan)
		var r := 1.0 + minf(0.0, pan)
		for i in frames:
			var v := out[i]
			out[i] = Vector2(v.x * l, v.y * r)
	pb.push_buffer(out)


## Длительный звук (шипение дыма) - включается и выключается.
func smoke_hiss(on: bool) -> void:
	if on:
		if _smoke_hiss.playing:
			return
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = MIX_RATE
		gen.buffer_length = 1.0
		_smoke_hiss.stream = gen
		_smoke_hiss.play()
		var pb := _smoke_hiss.get_stream_playback() as AudioStreamGeneratorPlayback
		var buf := PackedVector2Array()
		buf.resize(MIX_RATE)
		var lp := 0.0
		var rng := RandomNumberGenerator.new()
		rng.seed = 999
		for i in MIX_RATE:
			var n := rng.randf_range(-1.0, 1.0)
			lp += 0.08 * (n - lp)
			buf[i] = Vector2(lp, lp) * 0.7
		pb.push_buffer(buf)
	else:
		_smoke_hiss.stop()


func stop_all() -> void:
	for p in _players:
		pass
