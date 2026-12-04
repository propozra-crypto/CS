extends Node
## GameState (autoload)
## Глобальное состояние сессии: счёт, раунды, деньги игрока, статы матча.
## Значения переживают смену сцен и используются HUD / main / ботами.

signal money_changed(value: int)

const ROUNDS_TO_WIN := 12
const MAX_ROUNDS := 24
const START_MONEY := 800
const MAX_MONEY := 16000

# Матч
var ct_score: int = 0
var t_score: int = 0
var round_number: int = 0
var player_team: String = "CT"          # сторона, за которую играет человек
var player_name: String = "YOU"
var match_over: bool = false
var player_won: bool = false

# Экономика игрока (сохраняется между раундами)
var player_money: int = START_MONEY
var player_has_defuse_kit: bool = false
var player_armor: int = 0
var player_helmet: bool = false
var player_primary: String = ""
var player_secondary: String = "usp_s" if player_team == "CT" else "glock"
var player_grenades: Dictionary = {"he": 0, "flash": 0, "smoke": 0}

# Статистика
var kills: int = 0
var deaths: int = 0
var assists: int = 0
var headshots: int = 0
var damage_dealt: int = 0
var bombs_planted: int = 0
var bombs_defused: int = 0
var rounds_mvp: int = 0

# Ссылка на персонажа игрока (устанавливается main.gd)
var player_node: Node = null


func player_ref() -> Player:
	return player_node as Player


# Настройки (персистентность в config-файле)
const SETTINGS_PATH := "user://cs_settings.cfg"
var sens: float = 0.35
var fov: float = 78.0
var show_fps: bool = false


func _ready() -> void:
	load_settings()


## Полный сброс матча — вызывается при старте новой игры.
func reset_match_state() -> void:
	ct_score = 0
	t_score = 0
	round_number = 0
	match_over = false
	player_won = false
	player_money = START_MONEY
	player_armor = 0
	player_helmet = false
	player_primary = ""
	player_has_defuse_kit = false
	kills = 0
	deaths = 0
	assists = 0
	headshots = 0
	damage_dealt = 0
	bombs_planted = 0
	bombs_defused = 0
	rounds_mvp = 0
	player_grenades = {"he": 0, "flash": 0, "smoke": 0}


func reset_match() -> void:
	ct_score = 0
	t_score = 0
	round_number = 0
	match_over = false
	player_won = false
	player_money = START_MONEY
	player_has_defuse_kit = false
	player_armor = 0
	player_helmet = false
	player_primary = ""
	player_grenades = {"he": 0, "flash": 0, "smoke": 0}
	kills = 0
	deaths = 0
	assists = 0
	headshots = 0
	damage_dealt = 0
	bombs_planted = 0
	bombs_defused = 0
	rounds_mvp = 0
	player_secondary = "usp_s" if player_team == "CT" else "glock"
	money_changed.emit(player_money)


func add_money(amount: int) -> void:
	player_money = clampi(player_money + amount, 0, MAX_MONEY)
	money_changed.emit(player_money)


func spend_money(amount: int) -> bool:
	if player_money < amount:
		return false
	player_money -= amount
	money_changed.emit(player_money)
	return true


func team_score(team: String) -> int:
	return ct_score if team == "CT" else t_score


func add_team_score(team: String, amount: int = 1) -> void:
	if team == "CT":
		ct_score += amount
	else:
		t_score += amount


func enemy_of(team: String) -> String:
	return "T" if team == "CT" else "CT"


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("input", "sens", sens)
	cfg.set_value("video", "fov", fov)
	cfg.set_value("video", "show_fps", show_fps)
	cfg.save(SETTINGS_PATH)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		sens = float(cfg.get_value("input", "sens", sens))
		fov = float(cfg.get_value("video", "fov", fov))
		show_fps = bool(cfg.get_value("video", "show_fps", show_fps))
