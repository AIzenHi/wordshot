"""Subset the two Noto Sans SC fonts for the shipped game/UI charset.

The requested coverage is:
  * every character in app scripts, README, project files and voice data
  * GB2312 level-1 Chinese (3755 common ideographs)
  * ASCII, CJK punctuation and the symbols used by the game UI

Font names, layout features, hinting and license/name records are retained.
The OFL license files are never rewritten. Run this from a clean font checkout
when regenerating; subsetting an already-subset font would only narrow it.
"""

from __future__ import annotations

import argparse
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont


SYMBOLS = (
    "，。！？；：、“”‘’（）《》【】〈〉…—·～￥"
    "→←↑↓↔⇒✓✔✕✖★☆●○■□▲△▼▽◆◇"
    "×÷±≤≥≠∞²³"
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
    " !\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"
)


def app_text(project: Path) -> str:
    paths: list[Path] = []
    paths.extend(sorted((project / "scripts").glob("*.gd")))
    paths.extend(sorted((project / "tools" / "audio").glob("*.json")))
    paths.extend(
        p
        for p in (
            project / "README.md",
            project / "project.godot",
            project / "main.tscn",
        )
        if p.exists()
    )
    return "".join(path.read_text(encoding="utf-8", errors="ignore") for path in paths)


def gb2312_level1() -> str:
    chars: list[str] = []
    for high in range(0xB0, 0xD8):
        for low in range(0xA1, 0xFF):
            try:
                chars.append(bytes((high, low)).decode("gb2312"))
            except UnicodeDecodeError:
                pass
    return "".join(chars)


def subset_font(source: Path, dest: Path, codepoints: set[int]) -> tuple[int, int, int]:
    old = source.stat().st_size
    options = subset.Options()
    options.layout_features = ["*"]
    options.name_IDs = ["*"]
    options.name_legacy = True
    options.name_languages = ["*"]
    options.notdef_glyph = True
    options.notdef_outline = True
    options.recommended_glyphs = True
    options.glyph_names = True
    options.symbol_cmap = True
    options.legacy_cmap = True
    options.hinting = True
    font = TTFont(source)
    subsetter = subset.Subsetter(options=options)
    subsetter.populate(unicodes=sorted(codepoints))
    subsetter.subset(font)
    font.save(dest)
    cmap = TTFont(dest).getBestCmap() or {}
    return old, dest.stat().st_size, len(cmap)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--project", default=Path(__file__).resolve().parents[2], type=Path)
    parser.add_argument("--out-dir", type=Path, default=None)
    args = parser.parse_args()
    out_dir = args.out_dir or (args.project / "fonts")
    text = app_text(args.project) + gb2312_level1() + SYMBOLS
    codepoints = {ord(ch) for ch in text if ch >= " " and ch != "\ufeff"}
    print(f"requested_codepoints={len(codepoints)} gb1={len(gb2312_level1())}")
    for name in ("NotoSansSC-Regular.otf", "NotoSansSC-Bold.otf"):
        source = args.project / "fonts" / name
        dest = out_dir / name
        old, new, cmap = subset_font(source, dest, codepoints)
        print(f"{name} {old} -> {new} bytes cmap={cmap} saved={old-new}")


if __name__ == "__main__":
    main()
