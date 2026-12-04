# CS: Dust Strike — мобильный FPS на Godot 4.3

**Готовый APK:** [cs_mobile.apk](https://github.com/propozra-crypto/CS/raw/arena/9ae76dbb-cs/cs_mobile.apk) (46 МБ, Android 5.0+)

Тактический шутер в духе Counter-Strike для Android: две команды 5×5,
закладка/разминирование C4, экономика раунда, магазин, боты с навигацией
по navmesh, радар, процедурные текстуры (без внешних ассетов).

Всё содержимое — только код и процедурно генерируемая графика/звук,
поэтому проект целиком собирается из исходников без бинарных ассетов.

## Управление (Android)

| Элемент | Действие |
|---|---|
| Левый стик | движение |
| Правый стик | обзор |
| Кнопка «ОГОНЬ» | стрельба |
| Кнопка «ПРИСЕСТЬ» | присед |
| Кнопка «ПРЫЖОК» | прыжок |
| Кнопка «ПЕРЕЗАРЯДКА» | перезарядка |
| Кнопка «СМЕНА» | следующее оружие |
| Кнопка «МАГАЗИН» | меню закупки (в зоне закупки) |
| Кнопка «C4» | закладка / разминирование (удержание) |

## Структура

```
project.godot          настройки проекта (Mobile renderer, ETC2/ASTC)
export_presets.cfg     пресет экспорта Android (com.classic.cs, v7a+arm64)
scenes/main.tscn       единственная сцена — весь мир строится кодом
scripts/
  main.gd              игровой цикл, раунды, экономика, счёт
  player.gd            контроллер игрока (CharacterBody3D), ввод, урон
  weapon_system.gd     оружие, стрельба, попадания, отдача, перезарядка
  bot_ai.gd            ИИ ботов (навигация, бой, закладка/разминирование)
  map_builder.gd       процедурная карта «Dust»: геометрия, коллизии, navmesh
  proc_textures.gd     процедурные текстуры (кирпич, песок, металл, ...)
  hud.gd               весь интерфейс: радар, HP, патроны, магазин, чат
  game_state.gd        глобальное состояние матча
  grenade.gd           гранаты (физика, радиус, дым)
  effects.gd           трассеры, вспышки, кровь, взрывы
  sfx.gd               процедурный синтез звука (WebAudio-подобный)
  weapon_data.gd       таблица оружия
tools/
  axml.py              редактор бинарного AndroidManifest.xml
  apk_tool.py          сборка APK из шаблона Godot + PCK
  apksigner_shim.py    подпись APK схемами v1 + v2 без Java
  svg2png.gd           растеризация SVG силами Godot (fallback для иконки)
```

## Сборка APK без Android SDK

В песочнице нет Android SDK, Gradle, Java и `apksigner`, поэтому штатный
`godot --headless --export-debug "Android" cs_mobile.apk` невозможен: редактор
Godot на этапе проверки пресета требует `java`, `keytool`, `apksigner` и
хранилище ключей. Вместо него используется эквивалентный по результату путь:

```bash
# 1. Экспорт ресурсов в PCK (это делает сам Godot, без SDK)
godot --headless --path . --export-pack "Android" build/game.pck

# 2. Сборка APK: берём официальный debug-шаблон Godot 4.3 и вставляем в него PCK
python3 tools/apk_tool.py build \
    --template android_debug.apk \
    --pck build/game.pck \
    --out build/cs_mobile.apk \
    --package com.classic.cs \
    --label "CS: Dust Strike" \
    --version-code 1 --version-name 1.0.0 \
    --icon icon.svg

# 3. Подпись (схемы v1 JAR + v2 APK Signature Scheme)
java -jar apksigner.jar sign --ks debug.keystore build/cs_mobile.apk

# либо, если Java/apksigner нет (как в этой песочнице):
python3 tools/apksigner_shim.py sign build/cs_mobile.apk
```

Для шага 3 нужен ключ. В песочнице он уже сгенерирован (`keytool` из
JDK-колёса + `openssl`); заново — так:

```bash
openssl req -x509 -newkey rsa:2048 -nodes -days 10000 \
    -keyout cs_debug_key.pem -out cs_debug_cert.pem \
    -subj "/CN=CS Mobile" -addext "keyUsage=digitalSignature"
```

`tools/apksigner_shim.py` берёт пути из `CS_APK_KEY` / `CS_APK_CERT`.

`tools/apk_tool.py` делает следующее:

* патчит **бинарный** манифест (`tools/axml.py`): `package`, `versionCode`,
  `versionName`, `label` (литеральной строкой), `screenOrientation=0`
  (ландшафт). Строковый пул только дополняется, поэтому индексы всех
  существующих строк остаются валидными;
* **распаковывает PCK прямо в `assets/`** (`res://scripts/main.gdc` →
  `assets/scripts/main.gdc`). В Godot 4.3 нет sparse-pck: движок читает
  ресурсы из APK через `AAssetManager` (`FileAccessAndroid`), и путь
  `res://<...>` отображается в `assets/<...>`. Это в точности то, что делает
  `EditorExportPlatformAndroid::save_apk_file()`;
* выбирает сжатие по тому же правилу, что и штатный экспортёр
  (`_should_compress_asset`): `.scn`, `.ctex`, `.png`, `RSCC` и подобные
  уже сжаты и кладутся без сжатия;
* пишет `assets/_cl_` в бинарном формате `CommandLineFileParser`
  (`u32 argc`, затем `u32 len + UTF-8` на аргумент) с флагами
  `--xr-mode off --fullscreen`;
* пересобирает zip с выравниванием STORED-записей по 4 байта
  (extra-поле id `0xD935`).

> **Важно про версию движка.** Схема с `assets/assets.sparsepck` появилась
> только в Godot 4.4+. В 4.3 её никто не читает, и игра падает с
> `Error: Couldn't load project data at path "apk". Is the .pck file missing?`
> Поэтому в APK для 4.3 ресурсы обязаны лежать в `assets/` распакованными.

Подпись: `apksigner_shim.py` — Python-реализация минимально нужного
подмножества `apksigner` (v1 + v2). Проверка:
`python3 -m apksigtool verify build/cs_mobile.apk` → `v2 verified`.

### Почему не `--export-debug`

`--export-debug "Android"` в headless-режиме падает на валидации пресета
(`apksigner` не найден в `sdk/build-tools/<ver>/`). Сборка «шаблон + PCK +
ручная подпись» даёт тот же самый APK: тот же `libgodot_android.so`, те же
dex-классы, тот же манифест, тот же формат встроенного PCK.

## Проверка без устройства

```bash
godot --headless --path . -- --autotest
```

Печатает `[AUTOTEST OK]` и завершается кодом 0. Проверяется: карта
построена (136 коллизий, 601 полигон navmesh), 10 игроков, попадание
пулей наносит урон, боты двигаются и стреляют.

Проверить именно то, что уедет в APK, можно так (раскладка 1:1 как на телефоне):

```bash
python3 tools/apk_tool.py unpack build/cs_mobile.apk -o /tmp/apk_assets
godot --headless --path /tmp/apk_assets -- --autotest
```

## Требования

* Godot 4.3 (стандартная сборка; Android-шаблон 4.3.0.stable)
* Android 5.0+ (minSdk 21), arm64-v8a и armeabi-v7a
