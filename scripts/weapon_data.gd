class_name WeaponData
extends RefCounted
## Баланс оружия Counter-Strike (приближён к оригиналу).
## damage масштабирован под 100 HP; headshot всегда x4 (с шлемом броня режет).

const DATA := {
	"usp_s": {
		"name": "USP-S", "short": "USP", "price": 200, "category": "pistols", "team": "CT",
		"damage": 35, "rate": 6.6, "auto": false, "mag": 12, "reserve": 24, "reload": 2.2,
		"spread": 0.55, "spread_move": 3.2, "spread_air": 9.0, "recoil": 1.25, "recoil_side": 0.35,
		"range": 120.0, "falloff": 0.86, "penetration": 0.55, "kill_award": 300, "zoom": 0.0,
		"armor_pen": 0.51, "sound": "usp_s", "automatic_sound": false,
	},
	"glock": {
		"name": "Glock-18", "short": "GLOCK", "price": 200, "category": "pistols", "team": "T",
		"damage": 28, "rate": 8.0, "auto": false, "mag": 20, "reserve": 40, "reload": 2.1,
		"spread": 0.7, "spread_move": 3.6, "spread_air": 10.0, "recoil": 0.95, "recoil_side": 0.45,
		"range": 110.0, "falloff": 0.8, "penetration": 0.55, "kill_award": 300, "zoom": 0.0,
		"armor_pen": 0.51, "sound": "glock", "automatic_sound": false,
	},
	"deagle": {
		"name": "Desert Eagle", "short": "DEAGLE", "price": 700, "category": "pistols", "team": "",
		"damage": 63, "rate": 2.4, "auto": false, "mag": 7, "reserve": 21, "reload": 2.4,
		"spread": 0.5, "spread_move": 4.5, "spread_air": 12.0, "recoil": 4.2, "recoil_side": 1.0,
		"range": 150.0, "falloff": 0.9, "penetration": 0.7, "kill_award": 300, "zoom": 0.0,
		"armor_pen": 0.51, "sound": "deagle", "automatic_sound": false,
	},
	"ak47": {
		"name": "AK-47", "short": "AK-47", "price": 2700, "category": "rifles", "team": "T",
		"damage": 36, "rate": 10.0, "auto": true, "mag": 30, "reserve": 90, "reload": 2.55,
		"spread": 0.55, "spread_move": 4.6, "spread_air": 14.0, "recoil": 2.15, "recoil_side": 0.5,
		"range": 200.0, "falloff": 0.95, "penetration": 0.8, "kill_award": 300, "zoom": 0.0,
		"armor_pen": 0.51, "sound": "ak47", "automatic_sound": true,
	},
	"m4a4": {
		"name": "M4A4", "short": "M4A4", "price": 3100, "category": "rifles", "team": "CT",
		"damage": 33, "rate": 10.5, "auto": true, "mag": 30, "reserve": 90, "reload": 2.5,
		"spread": 0.42, "spread_move": 3.6, "spread_air": 12.0, "recoil": 1.65, "recoil_side": 0.38,
		"range": 200.0, "falloff": 0.95, "penetration": 0.8, "kill_award": 300, "zoom": 0.0,
		"armor_pen": 0.51, "sound": "m4a4", "automatic_sound": true,
	},
	"awp": {
		"name": "AWP", "short": "AWP", "price": 4750, "category": "snipers", "team": "",
		"damage": 115, "rate": 0.65, "auto": false, "mag": 10, "reserve": 30, "reload": 3.6,
		"spread": 2.2, "spread_move": 12.0, "spread_air": 18.0, "recoil": 5.5, "recoil_side": 0.8,
		"range": 300.0, "falloff": 1.0, "penetration": 0.95, "kill_award": 100, "zoom": 30.0,
		"armor_pen": 0.51, "sound": "awp", "automatic_sound": false,
	},
	"knife": {
		"name": "Нож", "short": "KNIFE", "price": 0, "category": "", "team": "",
		"damage": 55, "rate": 1.5, "auto": false, "mag": 1, "reserve": 0, "reload": 0.0,
		"spread": 0.0, "spread_move": 0.0, "spread_air": 0.0, "recoil": 0.0, "recoil_side": 0.0,
		"range": 2.6, "falloff": 1.0, "penetration": 0.0, "kill_award": 1500, "zoom": 0.0,
		"armor_pen": 0.85, "sound": "knife", "automatic_sound": false,
	},
	"grenade_he": {
		"name": "HE Граната", "short": "HE", "price": 300, "category": "grenades", "team": "",
		"damage": 98, "rate": 0.8, "auto": false, "mag": 1, "reserve": 0, "reload": 0.0,
		"spread": 0.0, "spread_move": 0.0, "spread_air": 0.0, "recoil": 0.0, "recoil_side": 0.0,
		"range": 18.0, "falloff": 1.0, "penetration": 0.0, "kill_award": 300, "zoom": 0.0,
		"armor_pen": 0.5, "sound": "grenade", "automatic_sound": false,
	},
	"grenade_flash": {
		"name": "Flashbang", "short": "FLASH", "price": 200, "category": "grenades", "team": "",
		"damage": 4, "rate": 0.8, "auto": false, "mag": 1, "reserve": 0, "reload": 0.0,
		"spread": 0.0, "spread_move": 0.0, "spread_air": 0.0, "recoil": 0.0, "recoil_side": 0.0,
		"range": 14.0, "falloff": 1.0, "penetration": 0.0, "kill_award": 300, "zoom": 0.0,
		"armor_pen": 0.5, "sound": "grenade", "automatic_sound": false,
	},
	"grenade_smoke": {
		"name": "Дымовая", "short": "SMOKE", "price": 300, "category": "grenades", "team": "",
		"damage": 0, "rate": 0.8, "auto": false, "mag": 1, "reserve": 0, "reload": 0.0,
		"spread": 0.0, "spread_move": 0.0, "spread_air": 0.0, "recoil": 0.0, "recoil_side": 0.0,
		"range": 15.0, "falloff": 1.0, "penetration": 0.0, "kill_award": 300, "zoom": 0.0,
		"armor_pen": 0.5, "sound": "grenade", "automatic_sound": false,
	},
}


static func get_data(id: String) -> Dictionary:
	if DATA.has(id):
		return DATA[id]
	return DATA["knife"]


static func display_name(id: String) -> String:
	if id.begins_with("grenade_"):
		return get_data(id)["name"]
	return get_data(id)["name"]


static func buy_list() -> Array:
	return ["usp_s", "glock", "deagle", "ak47", "m4a4", "awp", "grenade_he", "grenade_flash", "grenade_smoke"]
