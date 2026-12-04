#!/usr/bin/env python3
"""
Эмулятор `apksigner` из Android SDK build-tools (то, что вызывает Godot:
`--version` и `sign --ks ... --ks-pass ... --ks-key-alias ... file.apk`).

Подписывает APK схемой APK Signature Scheme v2 с ключом из CS_APK_KEY/CS_APK_CERT.
Файл не перепаковывается: блок подписи вставляется перед Central Directory.
"""
import hashlib
import os
import struct
import sys
import zipfile

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding

HERE = os.path.dirname(os.path.abspath(__file__))
KEY_PATH = os.environ.get("CS_APK_KEY", os.path.join(HERE, "cs_debug_key.pem"))
CERT_PATH = os.environ.get("CS_APK_CERT", os.path.join(HERE, "cs_debug_cert.pem"))

MAGIC = b"APK Sig Block 42"
V2_ID = 0x7109871A
ALGO = 0x0103  # RSASSA-PKCS1-v1_5 SHA-256, chunked
CHUNK = 1048576


def lp(b):
    return struct.pack("<I", len(b)) + b


def chunk_digest(chunk):
    return hashlib.sha256(b"\xa5" + struct.pack("<I", len(chunk)) + chunk).digest()


def section_digests(data):
    if not data:
        return [chunk_digest(b"")]
    return [chunk_digest(data[i:i + CHUNK]) for i in range(0, len(data), CHUNK)]


def top_digest(chunks):
    h = hashlib.sha256(b"\x5a" + struct.pack("<I", len(chunks)))
    for c in chunks:
        h.update(c)
    return h.digest()


def find_eocd(data):
    i = len(data) - 22
    while i >= 0:
        if data[i:i + 4] == b"PK\x05\x06":
            n_disk, cd_disk, n_rec, n_total, cd_size, cd_off, clen = struct.unpack_from("<HHHHIIH", data, i + 4)
            return i, cd_off, cd_size
        i -= 1
    raise RuntimeError("EOCD not found")


def strip_signing_block(data):
    if len(data) < 32 or data[-16:] != MAGIC:
        return data
    eocd_off, cd_off, cd_size = find_eocd(data)
    if data[cd_off - 16:cd_off] != MAGIC:
        return data
    block_size = struct.unpack_from("<Q", data, cd_off - 24)[0]
    start = cd_off - block_size - 8
    if start < 0:
        return data
    out = bytearray(data[:start] + data[cd_off:])
    struct.pack_into("<I", out, eocd_off - (cd_off - start) + 16, start)
    return bytes(out)


def load_material():
    with open(KEY_PATH, "rb") as f:
        key = serialization.load_pem_private_key(f.read(), password=None)
    with open(CERT_PATH, "rb") as f:
        cert = x509.load_pem_x509_certificate(f.read())
    return key, cert


def sign_v2(path):
    key, cert = load_material()
    with open(path, "rb") as f:
        data = strip_signing_block(f.read())
    eocd_off, cd_off, cd_size = find_eocd(data)
    assert cd_off + cd_size == eocd_off, "zip must not have trailing data"
    rest = data[:cd_off]
    cd = data[cd_off:eocd_off]
    eocd = bytearray(data[eocd_off:])
    struct.pack_into("<I", eocd, 16, cd_off)  # CD offset == signing block offset

    chunks = section_digests(rest) + section_digests(cd) + section_digests(eocd)
    digest = top_digest(chunks)

    # signed_data = [len seq digests][len record][algo][len digest][digest]
    #                [len seq certs][len cert][cert] [0 attrs]
    digest_record = lp(struct.pack("<I", ALGO) + lp(digest))
    digests_seq = lp(digest_record)
    cert_entry = lp(cert.public_bytes(serialization.Encoding.DER))
    certs_seq = lp(cert_entry)
    attrs_seq = lp(b"")
    signed_data = digests_seq + certs_seq + attrs_seq

    # подпись считается по содержимому signed data (без префикса длины)
    sig = key.sign(signed_data, padding.PKCS1v15(), hashes.SHA256())
    sig_record = struct.pack("<I", ALGO) + lp(sig)
    signatures_seq = lp(sig_record)
    signatures_field = lp(signatures_seq)
    spki = key.public_key().public_bytes(
        serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
    signer = lp(signed_data) + signatures_field + lp(spki)
    value = lp(lp(signer))
    pair = struct.pack("<QI", 4 + len(value), V2_ID) + value

    size = len(pair) + 8 + 8 + len(MAGIC)
    block = struct.pack("<Q", size - 8) + pair + struct.pack("<Q", size - 8) + MAGIC

    new_cd_off = cd_off + len(block)
    struct.pack_into("<I", eocd, 16, new_cd_off)
    with open(path, "wb") as f:
        f.write(rest + block + cd + eocd)
    return True



# ---------------------------------------------------------------------------
# схема v1 (JAR) — нужна для Android 5.0-6.0
# ---------------------------------------------------------------------------

def _lp(b):
    return struct.pack("<I", len(b)) + b


def sign_v1(path):
    import base64
    from cryptography.hazmat.primitives.serialization import pkcs7

    key, cert = load_material()
    zin = zipfile.ZipFile(path, "r")
    infos = zin.infolist()
    entries = []
    for it in infos:
        if it.filename.startswith("META-INF/") and it.filename.upper().endswith(
                (".SF", ".RSA", ".DSA", ".EC", ".MF")):
            continue
        entries.append((it.filename, zin.read(it.filename), it.compress_type))
    zin.close()

    manifest_lines = ["Manifest-Version: 1.0", "Created-By: 1.0 (CS ApkSigner)", ""]
    per_entry = {}
    for name, data, _ in entries:
        per_entry[name] = base64.b64encode(hashlib.sha256(data).digest()).decode()
    body = []
    for name, _data, _ in entries:
        body += ["Name: " + name, "SHA-256-Digest: " + per_entry[name], ""]
    manifest_b = ("\r\n".join(manifest_lines + body) + "\r\n").encode("utf-8")

    sf_lines = ["Signature-Version: 1.0", "Created-By: 1.0 (CS ApkSigner)",
                "SHA-256-Digest-Manifest: " +
                base64.b64encode(hashlib.sha256(manifest_b).digest()).decode(), ""]
    for name, _data, _ in entries:
        sec = "\r\n".join(["Name: " + name, "SHA-256-Digest: " + per_entry[name], ""]) + "\r\n"
        sf_lines += ["Name: " + name,
                     "SHA-256-Digest: " + base64.b64encode(hashlib.sha256(sec.encode("utf-8")).digest()).decode(), ""]
    sf_b = ("\r\n".join(sf_lines) + "\r\n").encode("utf-8")

    builder = pkcs7.PKCS7SignatureBuilder().set_data(sf_b)
    builder = builder.add_signer(cert, key, hashes.SHA256())
    sig_block = builder.sign(serialization.Encoding.DER, [pkcs7.PKCS7Options.DetachedSignature])

    entries += [
        ("META-INF/MANIFEST.MF", manifest_b, zipfile.ZIP_DEFLATED),
        ("META-INF/CERT.SF", sf_b, zipfile.ZIP_DEFLATED),
        ("META-INF/CERT.RSA", sig_block, zipfile.ZIP_DEFLATED),
    ]
    _write_aligned(path + ".v1tmp", entries)
    os.replace(path + ".v1tmp", path)


def _write_aligned(out_path, entries):
    """Пишет zip с выравниванием STORED-записей (16 КБ для .so, 4 байта для остальных)."""
    import zlib
    central = []
    with open(out_path, "wb") as f:
        for name, data, ctype in entries:
            raw = name.encode("utf-8")
            crc = zlib.crc32(data) & 0xFFFFFFFF
            # .so оставляем как есть: APK собран с android:extractNativeLibs="true",
            # поэтому сжатые библиотеки допустимы (а они жмутся в 2-3 раза).
            # STORED .so (если такие есть) выравниваем по 16 КБ — требование Android 15.
            if name.endswith(".so"):
                pass
            if ctype == zipfile.ZIP_STORED:
                comp = data
                method = 0
            else:
                co = zlib.compressobj(6, zlib.DEFLATED, -15)
                comp = co.compress(data) + co.flush()
                method = 8
            offset = f.tell()
            extra = b""
            if method == 0:
                align = 16384 if name.endswith(".so") else 4
                if align == 4:
                    pad = (4 - ((offset + 30 + len(raw)) % 4)) % 4
                    if pad:
                        extra = struct.pack("<HH", 0xD935, pad) + b"\x00" * pad
                else:
                    # extra-заголовок: 4 байта id+размер, данные = pad
                    pad = (align - ((offset + 30 + len(raw) + 4) % align)) % align
                    extra = struct.pack("<HH", 0xD935, pad) + b"\x00" * pad
            f.write(struct.pack("<IHHHHHIIIHH", 0x04034B50, 20, 0, method, 0, 0x21,
                                crc, len(comp), len(data), len(raw), len(extra)))
            f.write(raw)
            f.write(extra)
            f.write(comp)
            # в центральном каталоге extra-поля не нужны (выравнивание задаёт local header)
            central.append(struct.pack("<IHHHHHHIIIHHHHHII", 0x02014B50, 0x031E, 20, 0,
                                       method, 0, 0x21, crc, len(comp), len(data),
                                       len(raw), 0, 0, 0, 0, 0, offset) + raw)
        cd_start = f.tell()
        for c in central:
            f.write(c)
        cd_size = f.tell() - cd_start
        f.write(struct.pack("<IHHHHIIH", 0x06054B50, 0, 0, len(central), len(central),
                            cd_size, cd_start, 0))


def main(argv):
    args = argv[1:]
    if not args:
        print("usage: apksigner sign|--version")
        return 1
    if args[0] in ("--version", "version", "-v"):
        print("apksigner 0.9 (CS python v2 signer)")
        return 0
    if args[0] == "sign":
        apk = None
        i = 1
        while i < len(args):
            a = args[i]
            if a in ("--ks", "--ks-pass", "--ks-key-alias", "--key-pass", "--out",
                     "--min-sdk-version", "--max-sdk-version", "--v1-signing-enabled",
                     "--v2-signing-enabled", "--v3-signing-enabled", "--v4-signing-enabled",
                     "--key", "--cert", "--next-signer"):
                i += 2
                continue
            if a.startswith("-"):
                i += 1
                continue
            if a.endswith(".apk"):
                apk = a
            i += 1
        if not apk:
            print("apksigner: no APK given", file=sys.stderr)
            return 2
        if os.environ.get("CS_APK_NO_V1") != "1":
            sign_v1(apk)
        sign_v2(apk)
        print("Signed (v2):", apk)
        return 0
    print("apksigner: unsupported command", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
