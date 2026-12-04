#!/usr/bin/env python3
"""
Android binary XML (AXML) — точный редактор манифеста.

Принцип: строковый пул только ДОПОЛНЯЕТСЯ новыми строками в конец, поэтому
индексы всех существующих строк не меняются, а значит все чанки тегов остаются
валидными посимвольно. Меняются только 20-байтовые записи нужных атрибутов и
32-битный размер файла в заголовке.

Поддерживаются пулы UTF-8 и UTF-16, стили (не используются в манифестах Godot).
"""
import struct

RES_STRING_POOL_TYPE = 0x0001
RES_XML_TYPE = 0x0003
RES_XML_START_NAMESPACE_TYPE = 0x0100
RES_XML_END_NAMESPACE_TYPE = 0x0101
RES_XML_START_ELEMENT_TYPE = 0x0102
RES_XML_END_ELEMENT_TYPE = 0x0103
RES_XML_CDATA_TYPE = 0x0104
RES_XML_RESOURCE_MAP_TYPE = 0x0180

TYPE_STRING = 0x03
TYPE_INT_DEC = 0x10
TYPE_INT_HEX = 0x11
TYPE_INT_BOOLEAN = 0x12
TYPE_REFERENCE = 0x01

NO_ENTRY = 0xFFFFFFFF
SORTED_FLAG = 0x1
UTF8_FLAG = 0x100


class AxmlError(Exception):
    pass


class Attribute:
    __slots__ = ("ns", "name", "raw", "dtype", "data", "offset")

    def __init__(self, ns, name, raw, dtype, data, offset):
        self.ns = ns          # индекс строки (или NO_ENTRY)
        self.name = name      # индекс строки
        self.raw = raw        # индекс строки (или NO_ENTRY)
        self.dtype = dtype
        self.data = data      # индекс строки для TYPE_STRING, иначе значение
        self.offset = offset  # абсолютное смещение записи в файле


class Element:
    __slots__ = ("tag", "attrs", "offset", "chunk_size")

    def __init__(self, tag, attrs, offset, chunk_size):
        self.tag = tag
        self.attrs = attrs
        self.offset = offset
        self.chunk_size = chunk_size


class Axml:
    def __init__(self, data: bytes):
        if len(data) < 8:
            raise AxmlError("file too short")
        ctype, hsize, self.file_size = struct.unpack_from("<HHI", data, 0)
        if ctype != RES_XML_TYPE or hsize != 8:
            raise AxmlError("not an AXML file (type 0x%04x, header %d)" % (ctype, hsize))
        if self.file_size > len(data):
            raise AxmlError("truncated AXML (%d > %d)" % (self.file_size, len(data)))
        self.data = bytearray(data)
        self.strings = []
        self.pool_offset = 8
        self.pool_size = 0
        self.utf8 = False
        self._parse_pool()
        self.elements = []
        self._parse_chunks()

    # -- строковый пул -----------------------------------------------------
    def _parse_pool(self):
        d = self.data
        off = self.pool_offset
        ctype, hsize, csize = struct.unpack_from("<HHI", d, off)
        if ctype != RES_STRING_POOL_TYPE:
            raise AxmlError("expected string pool at %d, got 0x%04x" % (off, ctype))
        count, style_count, flags, strings_start, styles_start = struct.unpack_from(
            "<IIIII", d, off + 8)
        self.pool_size = csize
        self.utf8 = bool(flags & UTF8_FLAG)
        self.flags = flags
        self.header_size = hsize
        self.count = count
        self.style_count = style_count
        self.strings_start = strings_start
        self.styles_start = styles_start
        if style_count:
            raise AxmlError("styled string pools are not supported")
        for i in range(count):
            rel = struct.unpack_from("<I", d, off + hsize + 4 * i)[0]
            self.strings.append(self._decode_at(off + strings_start + rel))

    def _decode_at(self, pos):
        d = self.data
        if self.utf8:
            n = d[pos]
            p = pos + 1
            if n & 0x80:
                n = ((n & 0x7F) << 8) | d[p]
                p += 1
            bl = d[p]
            p += 1
            if bl & 0x80:
                bl = ((bl & 0x7F) << 8) | d[p]
                p += 1
            return bytes(d[p:p + bl]).decode("utf-8", "replace")
        n = struct.unpack_from("<H", d, pos)[0]
        return bytes(d[pos + 2:pos + 2 + 2 * n]).decode("utf-16-le", "replace")

    def _encode(self, s: str) -> bytes:
        if self.utf8:
            enc = s.encode("utf-8")
            out = bytearray()
            n = len(s)
            out += bytes([n]) if n < 0x80 else bytes([0x80 | (n >> 8), n & 0xFF])
            bl = len(enc)
            out += bytes([bl]) if bl < 0x80 else bytes([0x80 | (bl >> 8), bl & 0xFF])
            out += enc + b"\x00"
            return bytes(out)
        enc = s.encode("utf-16-le")
        return struct.pack("<H", len(enc) // 2) + enc + b"\x00\x00"

    def _rebuild_pool(self, new_strings):
        """Пересобирает пул, сохраняя порядок и кодировку."""
        blob = bytearray()
        offsets = []
        for s in new_strings:
            offsets.append(len(blob))
            blob += self._encode(s)
        while len(blob) % 4:
            blob += b"\x00"
        header_size = 28
        pool_size = header_size + 4 * len(new_strings) + len(blob)
        flags = self.flags & ~SORTED_FLAG  # после добавления сортировка не гарантирована
        pool = bytearray()
        pool += struct.pack("<HHI", RES_STRING_POOL_TYPE, header_size, pool_size)
        pool += struct.pack("<IIIII", len(new_strings), 0, flags,
                            header_size + 4 * len(new_strings), 0)
        for o in offsets:
            pool += struct.pack("<I", o)
        pool += blob
        rest = bytes(self.data[self.pool_offset + self.pool_size:])
        newdata = bytearray(self.data[:self.pool_offset]) + pool + bytearray(rest)
        struct.pack_into("<I", newdata, 4, len(newdata))
        self.data = newdata
        self.pool_size = pool_size
        self.strings = list(new_strings)
        self.count = len(new_strings)

    def string_index(self, s: str) -> int:
        try:
            return self.strings.index(s)
        except ValueError:
            return -1

    def add_string(self, s: str) -> int:
        idx = self.string_index(s)
        if idx >= 0:
            return idx
        new_strings = self.strings + [s]
        # пересчёт смещений атрибутов: пул вырос/сдвинулся -> надо перепарсить
        head = bytes(self.data[self.pool_offset + self.pool_size:])
        # запоминаем «хвост» и пересобираем
        self._rebuild_pool(new_strings)
        # смещения элементов и атрибутов сместились на delta
        self.elements = []
        self._parse_chunks()
        return len(new_strings) - 1

    # -- чанки -------------------------------------------------------------
    def _parse_chunks(self):
        d = self.data
        off = self.pool_offset + self.pool_size
        end = len(d)
        while off + 8 <= end:
            ctype, hsize, csize = struct.unpack_from("<HHI", d, off)
            if csize < 8 or off + csize > end:
                break
            if ctype == RES_XML_START_ELEMENT_TYPE:
                ns, name = struct.unpack_from("<II", d, off + 16)
                a_start, a_size, a_count = struct.unpack_from("<HHH", d, off + 24)
                attrs = []
                base = off + 16 + a_start
                for i in range(a_count):
                    a_off = base + i * a_size
                    a_ns, a_name, a_raw, _tsize, _r0, a_type, a_data = struct.unpack_from(
                        "<IIIHBBI", d, a_off)
                    attrs.append(Attribute(a_ns, a_name, a_raw, a_type, a_data, a_off))
                self.elements.append(Element(self.strings[name], attrs, off, csize))
            off += csize

    def find(self, tag, attr_name=None, ns_suffix="android"):
        for el in self.elements:
            if el.tag != tag:
                continue
            for a in el.attrs:
                nm = self.strings[a.name]
                if nm != attr_name:
                    continue
                if a.ns == NO_ENTRY:
                    if ns_suffix is not None:
                        continue
                else:
                    ns = self.strings[a.ns]
                    if ns_suffix is not None and not ns.endswith(ns_suffix):
                        continue
                return el, a
        return None, None

    def set_string_attr(self, tag, attr_name, value, ns_suffix="android"):
        el, a = self.find(tag, attr_name, ns_suffix)
        if a is None:
            return False
        idx = self.add_string(value)
        if idx < 0:
            return False
        # после add_string объекты Element/Attribute пересозданы -> ищем заново
        el, a = self.find(tag, attr_name, ns_suffix)
        struct.pack_into("<I", self.data, a.offset + 8, idx)     # rawValue
        struct.pack_into("<B", self.data, a.offset + 15, TYPE_STRING)
        struct.pack_into("<I", self.data, a.offset + 16, idx)    # data
        a.raw = idx
        a.dtype = TYPE_STRING
        a.data = idx
        return True

    def set_int_attr(self, tag, attr_name, value, ns_suffix="android", vtype=TYPE_INT_DEC):
        el, a = self.find(tag, attr_name, ns_suffix)
        if a is None:
            return False
        struct.pack_into("<I", self.data, a.offset + 8, NO_ENTRY)
        struct.pack_into("<B", self.data, a.offset + 15, vtype)
        struct.pack_into("<I", self.data, a.offset + 16, value & 0xFFFFFFFF)
        a.raw = NO_ENTRY
        a.raw = NO_ENTRY
        a.dtype = vtype
        a.data = value & 0xFFFFFFFF
        return True

    # -- вывод -------------------------------------------------------------
    def tobytes(self) -> bytes:
        struct.pack_into("<I", self.data, 4, len(self.data))
        return bytes(self.data)

    def dump(self):
        out = []
        depth = 0
        for el in self.elements:
            items = []
            for a in el.attrs:
                ns = "" if a.ns == NO_ENTRY else self.strings[a.ns]
                nm = self.strings[a.name]
                if a.dtype == TYPE_STRING and a.data < len(self.strings):
                    val = repr(self.strings[a.data])
                elif a.dtype == TYPE_INT_BOOLEAN:
                    val = "true" if a.data else "false"
                elif a.dtype == TYPE_INT_HEX:
                    val = hex(a.data)
                elif a.dtype == TYPE_REFERENCE:
                    val = "@0x%08x" % a.data
                else:
                    val = str(a.data)
                items.append("{%s}%s=%s" % (ns.split("/")[-1] if ns else "", nm, val))
            out.append((depth, el.tag, items))
            depth += 1
        return out
