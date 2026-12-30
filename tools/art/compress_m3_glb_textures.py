"""Repack embedded M3 GLB textures without touching geometry, skin or nodes.

Policy:
  * opaque 2048² RGB atlases -> JPEG quality 92 (glTF core image/jpeg)
  * alpha-masked 2048×1024 atlases -> 1536×768 lossless PNG, alpha preserved

The binary buffer views are rebuilt in their original order with 4-byte
alignment, so accessor offsets and the complete mesh/skin payload stay
byte-for-byte equivalent after decoding.

Usage:
  python tools/art/compress_m3_glb_textures.py --heroes assets/heroes
"""

from __future__ import annotations

import argparse
import io
import json
import struct
from pathlib import Path

from PIL import Image


GLB_MAGIC = 0x46546C67
CHUNK_JSON = 0x4E4F534A
CHUNK_BIN = 0x004E4942


def read_glb(path: Path) -> tuple[dict, bytes]:
    raw = path.read_bytes()
    magic, version, total = struct.unpack_from("<III", raw, 0)
    if magic != GLB_MAGIC or version != 2 or total != len(raw):
        raise ValueError(f"not a valid glTF 2.0 GLB: {path}")
    pos = 12
    doc = None
    binary = None
    while pos < len(raw):
        length, kind = struct.unpack_from("<II", raw, pos)
        pos += 8
        data = raw[pos : pos + length]
        pos += length
        if kind == CHUNK_JSON:
            doc = json.loads(data.decode("utf-8"))
        elif kind == CHUNK_BIN:
            binary = data
    if doc is None or binary is None:
        raise ValueError(f"missing JSON/BIN chunk: {path}")
    return doc, binary


def pad4(data: bytes, fill: bytes = b"\x00") -> bytes:
    return data + fill * ((4 - len(data) % 4) % 4)


def replace_image(payload: bytes, mime: str) -> tuple[bytes, str]:
    image = Image.open(io.BytesIO(payload))
    image.load()
    if mime == "image/png" and image.size == (2048, 2048) and image.mode == "RGB":
        out = io.BytesIO()
        image.save(out, format="JPEG", quality=92, optimize=True, subsampling=2)
        return out.getvalue(), "image/jpeg"
    if mime == "image/png" and image.size == (2048, 1024) and image.mode == "RGBA":
        resized = image.resize((1536, 768), Image.Resampling.LANCZOS)
        out = io.BytesIO()
        resized.save(out, format="PNG", optimize=True, compress_level=9)
        return out.getvalue(), "image/png"
    # Any future hero is left intact rather than applying the wrong policy.
    return payload, mime


def repack(path: Path) -> dict:
    before = path.stat().st_size
    doc, old_bin = read_glb(path)
    views = doc.get("bufferViews", [])
    images = doc.get("images", [])
    replacements: dict[int, tuple[bytes, str]] = {}
    original_modes: dict[int, str] = {}
    for image in images:
        view_index = image.get("bufferView")
        if view_index is None or view_index not in range(len(views)):
            continue
        view = views[view_index]
        start = int(view.get("byteOffset", 0))
        end = start + int(view["byteLength"])
        payload = old_bin[start:end]
        mime_before = str(image.get("mimeType", ""))
        original_modes[view_index] = mime_before
        payload2, mime_after = replace_image(payload, mime_before)
        if payload2 is not payload and (payload2 != payload or mime_after != mime_before):
            replacements[view_index] = (payload2, mime_after)

    new_bin = bytearray()
    for index, view in enumerate(views):
        start = int(view.get("byteOffset", 0))
        end = start + int(view["byteLength"])
        payload = old_bin[start:end]
        if index in replacements:
            payload, mime = replacements[index]
            for image in images:
                if int(image.get("bufferView", -1)) == index:
                    image["mimeType"] = mime
        while len(new_bin) % 4:
            new_bin.append(0)
        view["byteOffset"] = len(new_bin)
        view["byteLength"] = len(payload)
        new_bin.extend(payload)
    doc["buffers"][0]["byteLength"] = len(new_bin)
    # ToonMascot authoring files carry a no-op KHR_materials_specular factor
    # of zero. WordShot renders their authored atlas unlit, so retaining the
    # extension only creates redundant renderer resources. Remove it while it
    # is unused; core metallic/roughness material data stays intact.
    ext_name = "KHR_materials_specular"
    removed_extension = False
    for material in doc.get("materials", []):
        extensions = material.get("extensions", {})
        if ext_name in extensions:
            extensions.pop(ext_name)
            removed_extension = True
            if not extensions:
                material.pop("extensions", None)
    if removed_extension:
        for key in ("extensionsUsed", "extensionsRequired"):
            values = [value for value in doc.get(key, []) if value != ext_name]
            if values:
                doc[key] = values
            else:
                doc.pop(key, None)

    json_bytes = json.dumps(doc, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    json_bytes = pad4(json_bytes, b" ")
    bin_bytes = pad4(bytes(new_bin))
    total = 12 + 8 + len(json_bytes) + 8 + len(bin_bytes)
    out = bytearray()
    out.extend(struct.pack("<III", GLB_MAGIC, 2, total))
    out.extend(struct.pack("<II", len(json_bytes), CHUNK_JSON))
    out.extend(json_bytes)
    out.extend(struct.pack("<II", len(bin_bytes), CHUNK_BIN))
    out.extend(bin_bytes)
    path.write_bytes(out)
    return {
        "bytes_before": before,
        "bytes_after": len(out),
        "images": len(replacements),
        "saved": before - len(out),
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--heroes", required=True, type=Path)
    args = parser.parse_args()
    total_before = 0
    total_after = 0
    for name in ("nova", "mira", "blaze", "luna", "volt", "echo"):
        path = args.heroes / f"{name}.glb"
        stats = repack(path)
        total_before += stats["bytes_before"]
        total_after += stats["bytes_after"]
        print(
            f"{name:5s} {stats['bytes_before']:>9d} -> {stats['bytes_after']:>9d} "
            f"bytes images={stats['images']} saved={stats['saved']}"
        )
    print(f"TOTAL {total_before} -> {total_after} saved={total_before - total_after}")


if __name__ == "__main__":
    main()
