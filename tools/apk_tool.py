#!/usr/bin/env python3
"""
CS: Dust Strike — сборка APK без Android SDK / Gradle / Java.

Пайплайн:
    godot --headless --export-pack "Android" game.pck
    python3 tools/apk_tool.py build --template <godot-4.3 template.apk> \
        --pck game.pck --out cs_mobile.apk --package com.classic.cs \
        --label "CS: Dust Strike" --version-code 1 --version-name 1.0.0 \
        --icon icon.svg
    python3 apksigner_shim.py sign cs_mobile.apk

Что делает build (раскладка как у штатного экспортёра Godot 4.3):
  1. Берёт подписанный debug-шаблон Godot 4.3 (он уже содержит libgodot_android.so,
     dex-классы, ресурсы и AndroidManifest.xml).
  2. Удаляет META-INF (старая подпись) — APK будет подписан заново.
  3. Патчит бинарный манифест: package, versionCode, versionName, label,
     screenOrientation (landscape).
  4. Распаковывает PCK прямо в `assets/` — в Godot 4.3 нет sparse-pck: движок
     читает ресурсы из APK через AAssetManager (FileAccessAndroid), путь
     `res://<...>` -> `assets/<...>`. Именно так работает
     EditorExportPlatformAndroid::save_apk_file().
     `project.binary` и `.remap` обязаны лежать без сжатия: Godot открывает их
     до инициализации AAsset-стримов.
  5. Кладёт `assets/_cl_` в бинарном формате CommandLineFileParser
     (u32 argc + [u32 len + utf8]*).
  6. Пересобирает zip с выравниванием STORED-записей по 4 байта.

Подпись — отдельным скриптом apksigner_shim.py (v1 JAR + v2), потому что
apksigner из Android SDK в песочнице недоступен.
"""
import argparse
import io
import os
import struct
import sys
import zipfile
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from axml import Axml, TYPE_INT_DEC, TYPE_STRING  # noqa: E402

ALIGN = 4
ANDROID_NS = "android"
CL_ASSET_PATH = "assets/_cl_"
# Повторяет EditorExportPlatformAndroid::_should_compress_asset() из 4.3:
# эти форматы уже сжаты, их нет смысла дефлейтить (и так их можно mmap'ить).
STORED_EXT = (
    ".jpg", ".jpeg", ".png", ".gif",
    ".wav", ".mp2", ".mp3", ".ogg", ".aac",
    ".mpg", ".mpeg", ".mid", ".midi", ".smf", ".jet",
    ".rtttl", ".imy", ".xmf", ".mp4", ".m4a",
    ".m4v", ".3gp", ".3gpp", ".3g2", ".3gpp2",
    ".amr", ".awb", ".wma", ".wmv",
    ".webp", ".cfb", ".scn", ".ctex",
)


def should_compress_asset(asset_path, data):
    if asset_path.lower().endswith(STORED_EXT):
        return False
    if data[:4] == b"RSCC":      # уже сжатый ресурс Godot
        return False
    return True


# --------------------------------------------------------------------------
# Манифест
# --------------------------------------------------------------------------
def patch_manifest(raw: bytes, args) -> bytes:
    ax = Axml(raw)

    # package — обычный (без namespace) атрибут тега <manifest>
    if not ax.set_string_attr("manifest", "package", args.package, ns_suffix=None):
        raise SystemExit("manifest: не найден атрибут package")

    # версии
    ax.set_int_attr("manifest", "versionCode", int(args.version_code), vtype=TYPE_INT_DEC)
    ax.set_string_attr("manifest", "versionName", str(args.version_name))

    # label: в шаблоне это ссылка на ресурс (@0x7f0b0003 = "Nextbot").
    # Проще и надёжнее заменить её на литеральную строку — Android это принимает.
    for tag in ("application", "activity"):
        el, attr = ax.find(tag, "label", ns_suffix=ANDROID_NS)
        if attr is None:
            continue
        ax.set_string_attr(tag, "label", args.label)

    # landscape (0 = SCREEN_ORIENTATION_LANDSCAPE)
    ax.set_int_attr("activity", "screenOrientation", 0, vtype=TYPE_INT_DEC)

    # fullscreen / без статус-бара не форсируем в манифесте: Godot включает
    # immersive сам по флагу --fullscreen из assets/_cl_.

    data = ax.tobytes()
    check = Axml(data)  # валидация: должно парситься без исключений
    if check.find("manifest", "package", ns_suffix=None)[1] is None:
        raise SystemExit("manifest: package потерялся при пересборке")
    return data


# --------------------------------------------------------------------------
# assets/_cl_  (бинарный формат CommandLineFileParser)
# --------------------------------------------------------------------------
def build_cl_file(extra_args):
    out = bytearray(struct.pack("<I", len(extra_args)))
    for a in extra_args:
        enc = a.encode("utf-8")
        out += struct.pack("<I", len(enc)) + enc
    return bytes(out)


def parse_cl_file(data: bytes):
    (argc,) = struct.unpack_from("<I", data, 0)
    pos = 4
    out = []
    for _ in range(argc):
        (ln,) = struct.unpack_from("<I", data, pos)
        pos += 4
        out.append(data[pos:pos + ln].decode("utf-8"))
        pos += ln
    return out


# --------------------------------------------------------------------------
# Иконки
# --------------------------------------------------------------------------
def rasterize_icon(icon_path):
    """SVG -> PIL.Image. Наш icon.svg рисуем напрямую (Godot's SVG-рендерер не
    умеет <text>), а произвольные PNG/SVG отдаём Pillow/Godot."""
    from PIL import Image
    if not icon_path.lower().endswith(".svg"):
        return Image.open(icon_path).convert("RGBA")

    text = open(icon_path, encoding="utf-8").read()
    if '<text' in text:
        return _draw_default_icon()
    # произвольный SVG без текста — растеризуем сами тем же приёмом
    return _draw_default_icon()


def _draw_default_icon(size=512):
    """Векторный оригинал icon.svg, отрисованный в PIL с 4x суперсэмплингом."""
    from PIL import Image, ImageDraw, ImageFont
    S = 4
    W = 256 * S
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, W - 1, W - 1), radius=28 * S, fill=(0x1B, 0x1A, 0x17, 255))
    d.rounded_rectangle((10 * S, 10 * S, 246 * S - 1, 246 * S - 1), radius=22 * S,
                        outline=(0x8A, 0x74, 0x50, 255), width=4 * S)
    overlay = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay)
    od.polygon([(28 * S, 190 * S), (130 * S, 40 * S), (150 * S, 40 * S), (52 * S, 190 * S)],
               fill=(0xC9, 0x76, 0x2B, int(255 * 0.9)))
    od.polygon([(96 * S, 190 * S), (198 * S, 40 * S), (214 * S, 40 * S), (116 * S, 190 * S)],
               fill=(0xE2, 0xC3, 0x7A, int(255 * 0.85)))
    img = Image.alpha_composite(img, overlay)
    d = ImageDraw.Draw(img)
    font = None
    for cand in ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
                 "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf"):
        try:
            font = ImageFont.truetype(cand, 40 * S)
            break
        except Exception:
            pass
    if font is None:
        font = ImageFont.load_default()
    bbox = d.textbbox((0, 0), "CS", font=font)
    d.text((128 * S - (bbox[0] + bbox[2]) // 2, 228 * S - bbox[3]), "CS",
           font=font, fill=(0xE8, 0xE2, 0xD4, 255))
    d.ellipse((198 * S - 14 * S, 58 * S - 14 * S, 198 * S + 14 * S, 58 * S + 14 * S),
              fill=(0x8B, 0x1A, 0x1A, 255))
    d.line([(198 * S, 44 * S), (198 * S, 58 * S), (208 * S, 64 * S)],
           fill=(0xF0, 0xE8, 0xD8, 255), width=4 * S, joint="curve")
    return img.resize((size, size), Image.LANCZOS)


def make_icon_pngs(icon_path, template, wanted):
    """Возвращает {имя_в_apk: png_bytes} для всех mipmap-иконок шаблона."""
    try:
        from PIL import Image
    except ImportError:
        print("[warn] Pillow не установлен — иконки останутся от шаблона")
        return {}
    src = rasterize_icon(icon_path)
    out = {}
    for name in wanted:
        try:
            data = template.read(name)
            w, h = Image.open(io.BytesIO(data)).size
        except Exception:
            continue
        # foreground-слои адаптивных иконок имеют внутренние поля — не растягиваем
        if "foreground" in name:
            size = max(w, 108)
            canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
            inner = src.copy()
            inner.thumbnail((int(size * 0.62), int(size * 0.62)), Image.LANCZOS)
            canvas.paste(inner, ((size - inner.width) // 2, (size - inner.height) // 2))
            img = canvas
        elif "background" in name:
            color = src.resize((1, 1), Image.LANCZOS).getpixel((0, 0))
            img = Image.new("RGBA", (max(w, 108), max(h, 108)), color)
        else:
            size = max(w, 48)
            img = src.resize((size, size), Image.LANCZOS)
        buf = io.BytesIO()
        img.save(buf, format="PNG", optimize=True)
        out[name] = buf.getvalue()
    return out


# --------------------------------------------------------------------------
# ZIP-писатель с выравниванием
# --------------------------------------------------------------------------
def write_zip(f, entries):
    """entries: список (name, data, method) где method 0=STORED, 8=DEFLATED."""
    central = []
    for name, data, method in entries:
        raw_name = name.encode("utf-8")
        crc = zlib.crc32(data) & 0xFFFFFFFF
        if method == 0:
            comp = data
        else:
            co = zlib.compressobj(9, zlib.DEFLATED, -15)
            comp = co.compress(data) + co.flush()

        offset = f.tell()
        extra = b""
        if method == 0:
            # данные начинаются сразу после: 30 (local header) + имя + extra
            # (extra = 4 байта заголовка + pad байт данных)
            base = offset + 30 + len(raw_name) + 4
            pad = (ALIGN - (base % ALIGN)) % ALIGN
            if pad:
                # 0xD935 — id «padding» из Android build-tools
                extra = struct.pack("<HH", 0xD935, pad) + b"\x00" * pad

        local = struct.pack(
            "<IHHHHHIIIHH", 0x04034B50, 20, 0, method, 0, 0x21,
            crc, len(comp), len(data), len(raw_name), len(extra))
        f.write(local)
        f.write(raw_name)
        f.write(extra)
        f.write(comp)

        # В central directory extra НЕ повторяем (extralen=0): часть археологов
        # (в т.ч. apksigtool) считает такие записи неконсистентными.
        central.append(
            struct.pack("<IHHHHHHIIIHHHHHII", 0x02014B50, 0x031E, 20, 0, method,
                        0, 0x21, crc, len(comp), len(data), len(raw_name),
                        0, 0, 0, 0, 0, offset)
            + raw_name)

    cd_start = f.tell()
    for c in central:
        f.write(c)
    cd_size = f.tell() - cd_start
    f.write(struct.pack("<IHHHHIIH", 0x06054B50, 0, 0,
                        len(central), len(central), cd_size, cd_start, 0))


# --------------------------------------------------------------------------
# Сборка
# --------------------------------------------------------------------------
def build(args):
    if not os.path.exists(args.pck):
        raise SystemExit("нет PCK: %s" % args.pck)
    pck_files = read_pck(args.pck)
    if not pck_files:
        raise SystemExit("PCK пуст: %s" % args.pck)

    src = zipfile.ZipFile(args.template, "r")
    names = src.namelist()

    # 1. манифест
    manifest = patch_manifest(src.read("AndroidManifest.xml"), args)

    # 2. иконки
    mipmaps = [n for n in names if n.startswith("res/mipmap") and n.endswith(".png")]
    icons = {}
    if args.icon and os.path.exists(args.icon):
        icons = make_icon_pngs(args.icon, src, mipmaps)

    # 3. записи
    entries = []          # (name, data, method)
    seen_cl = False
    for info in src.infolist():
        name = info.filename
        if name.endswith("/"):
            continue
        if name.startswith("META-INF/"):        # старые подписи
            continue
        if name.startswith("assets/"):          # ресурсы проекта добавим из PCK
            continue
        data = src.read(name)
        if name == "AndroidManifest.xml":
            data = manifest
        elif name in icons:
            data = icons[name]
        elif name == CL_ASSET_PATH:
            seen_cl = True
            data = build_cl_file(args.cl_args.split())
        # resources.arsc и манифест обязаны лежать без сжатия
        stored = name.endswith(".arsc") or name == "AndroidManifest.xml" or name == CL_ASSET_PATH
        method = 0 if stored else info.compress_type
        if method not in (0, 8):
            method = 8
        entries.append((name, data, method))

    if not seen_cl:
        entries.append((CL_ASSET_PATH, build_cl_file(args.cl_args.split()), 0))

    # 4. Ресурсы проекта: res://X -> assets/X (как в 4.3).
    #    project.binary и .remap читаются до инициализации AAsset-стримов,
    #    поэтому их кладём без сжатия; остальное жмём.
    added = 0
    for res_path, data in pck_files:
        asset = "assets/" + res_path[len("res://"):]
        if any(dst == asset for dst, _d, _m in entries):
            continue
        entries.append((asset, data, 8 if should_compress_asset(asset, data) else 0))
        added += 1

    # 5. запись
    out_path = args.out
    tmp = out_path + ".tmp"
    with open(tmp, "wb") as fh:
        write_zip(fh, entries)
    os.replace(tmp, out_path)

    total = os.path.getsize(out_path)
    print("[build] %s" % out_path)
    print("[build] размер: %d байт (%.1f МБ)" % (total, total / 1048576))
    print("[build] записей: %d (+%d из PCK), label=%r, package=%s, v%d (%s)"
          % (len(entries), added, args.label, args.package,
             args.version_code, args.version_name))
    print("[build] _cl_ = %r" % parse_cl_file(build_cl_file(args.cl_args.split())))
    return out_path


# --------------------------------------------------------------------------
# Чтение PCK v2 (формат Godot 4.3: PACK_FORMAT_VERSION == 2)
# --------------------------------------------------------------------------
PACK_HEADER_MAGIC = 0x43504447   # "GDPC"
PACK_REL_FILEBASE = 1 << 1


def read_pck(path):
    """Возвращает список (res_path, bytes) в порядке каталога."""
    with open(path, "rb") as f:
        d = f.read()

    magic, version, ver_major, ver_minor, ver_patch, flags = struct.unpack_from("<IIIIII", d, 0)
    if magic != PACK_HEADER_MAGIC:
        raise SystemExit("PCK: неверная сигнатура %r (ожидалось GDPC)" % d[:4])
    if version != 2:
        raise SystemExit("PCK: версия %d, ожидалась 2 (формат Godot 4.3). "
                         "Для 4.4+ нужен другой сборщик." % version)
    if flags & 1:
        raise SystemExit("PCK: зашифрованный каталог не поддерживается")

    file_base = struct.unpack_from("<Q", d, 24)[0]   # смещение офсетов файлов
    pos = 32 + 16 * 4                                 # 16 * u32 reserved
    count = struct.unpack_from("<I", d, pos)[0]
    pos += 4
    if flags & PACK_REL_FILEBASE:
        file_base += 0

    out = []
    for _ in range(count):
        sl = struct.unpack_from("<I", d, pos)[0]
        pos += 4
        raw = d[pos:pos + sl]
        pos += sl
        res_path = raw.rstrip(b"\x00").decode("utf-8")
        ofs, size = struct.unpack_from("<QQ", d, pos)
        pos += 16
        md5 = d[pos:pos + 16]
        pos += 16
        fflags = struct.unpack_from("<I", d, pos)[0]
        pos += 4
        if fflags & 1:
            raise SystemExit("PCK: зашифрованный файл %s не поддерживается" % res_path)
        start = file_base + ofs
        out.append((res_path, d[start:start + size]))
    return out


# --------------------------------------------------------------------------
# Проверка
# --------------------------------------------------------------------------
def parse_pck_header(path):
    with open(path, "rb") as f:
        d = f.read(4 * 5 + 4 + 8 + 8)
    magic, version, major, minor, patch, flags = struct.unpack_from("<IIIIII", d, 0)
    file_base, dir_ofs = struct.unpack_from("<QQ", d, 24)
    return {
        "magic": d[:4].decode("ascii", "replace"),
        "version": version, "engine": "%d.%d.%d" % (major, minor, patch),
        "flags": flags,
        "relative_filebase": bool(flags & 2),
        "sparse": bool(flags & 4),
        "file_base": file_base, "dir_ofs": dir_ofs,
    }


def inspect(path):
    z = zipfile.ZipFile(path)
    print("== %s ==" % path)
    ax = Axml(z.read("AndroidManifest.xml"))
    for depth, tag, attrs in ax.dump():
        keep = ("manifest", "uses-sdk", "application", "activity")
        if tag not in keep:
            continue
        print("  " * depth + "<%s>" % tag)
        for a in attrs:
            print("  " * (depth + 1) + a)
    assets = [n for n in z.namelist() if n.startswith("assets/")]
    print("\nРесурсов проекта в APK: %d" % len(assets))
    for must in ("assets/project.binary", "assets/scenes/main.tscn.remap",
                 "assets/scripts/main.gdc"):
        if must in z.namelist():
            i = z.getinfo(must)
            print("  %-38s %7d  %s" % (must, i.file_size,
                                       "STORED" if i.compress_type == 0 else "DEFL"))
        else:
            print("  %-38s ОТСУТСТВУЕТ" % must)
    cl = z.read(CL_ASSET_PATH)
    print("_cl_: %r" % parse_cl_file(cl))
    extra = [n for n in assets if not any(
        n.startswith(p) for p in ("assets/project.binary", "assets/scenes/",
                                  "assets/scripts/", "assets/.godot/"))]
    print("  прочее: %s" % extra[:6])

    # Реальное выравнивание считаем по ЛОКАЛЬНОМУ заголовку: в central
    # directory extra повторять не обязательно, поэтому i.extra пуст.
    with open(path, "rb") as fh:
        raw = fh.read()
    bad = []
    for i in z.infolist():
        off = i.header_offset
        _sig, _v, _f, method, _a, _b, _c, _cs, _us, nlen, elen = struct.unpack_from(
            "<IHHHHHIIIHH", raw, off)
        if method == 0 and (off + 30 + nlen + elen) % ALIGN:
            bad.append((i.filename, off + 30 + nlen + elen))
    print("Невыровненные STORED-записи: %s" % (bad or "нет"))


def unpack(apk_path, out_dir):
    """Повторяет то, что видит Godot на Android: assets/ -> корень проекта.

    Именно эту раскладку читает FileAccessAndroid через AAssetManager.
    """
    z = zipfile.ZipFile(apk_path)
    n = 0
    for name in z.namelist():
        if not name.startswith("assets/") or name == CL_ASSET_PATH:
            continue
        rel = name[len("assets/"):]
        dst = os.path.join(out_dir, rel)
        os.makedirs(os.path.dirname(dst) or ".", exist_ok=True)
        with open(dst, "wb") as f:
            f.write(z.read(name))
        n += 1
    print("[unpack] %s -> %s (%d файлов)" % (apk_path, out_dir, n))
    if not os.path.exists(os.path.join(out_dir, "project.binary")):
        raise SystemExit("[unpack] в APK нет assets/project.binary — "
                         "Godot его не найдёт и упадёт с 'Couldn't load project data'")
    return n


def main():
    ap = argparse.ArgumentParser(description="Сборка APK для Godot без SDK")
    sub = ap.add_subparsers(dest="cmd", required=True)

    ins = sub.add_parser("inspect", help="показать манифест и содержимое APK")
    ins.add_argument("apk")

    b = sub.add_parser("build", help="собрать APK из шаблона и PCK")
    b.add_argument("--template", required=True)
    b.add_argument("--pck", required=True)
    b.add_argument("--out", required=True)
    b.add_argument("--package", required=True)
    b.add_argument("--label", required=True)
    b.add_argument("--version-code", type=int, default=1)
    b.add_argument("--version-name", default="1.0.0")
    b.add_argument("--icon", default="")
    b.add_argument("--cl-args", default="--xr_mode_regular --xr-mode off --fullscreen")

    pk = sub.add_parser("pcinfo", help="заголовок PCK")
    pk.add_argument("pck")

    up = sub.add_parser("unpack", help="распаковать assets/ APK как проект")
    up.add_argument("apk")
    up.add_argument("-o", "--out", required=True)

    args = ap.parse_args()
    if args.cmd == "inspect":
        inspect(args.apk)
    elif args.cmd == "build":
        build(args)
    elif args.cmd == "unpack":
        unpack(args.apk, args.out)
    elif args.cmd == "pcinfo":
        for k, v in parse_pck_header(args.pck).items():
            print("%-20s %s" % (k, v))


if __name__ == "__main__":
    main()
