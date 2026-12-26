#!/usr/bin/env python3
"""Generate platform app icons from assets/icon/gardecrin.png.

Requires Pillow (Pillow>=10). The source artwork is square and opaque.

Platform conventions:
- macOS: 1024 canvas, 824x824 icon body (100px safe margin), rounded corners.
- Linux: same rounded icon body for GTK/window managers.
- iOS: opaque full-bleed square; iOS applies the rounded mask itself.
- Android: legacy rounded mipmaps + adaptive icon foreground/background.
- Windows: multi-resolution .ico.
"""

from __future__ import annotations

import io
import json
import struct
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "assets/icon/gardecrin.png"

LANCZOS = Image.Resampling.LANCZOS


def rounded_icon(source: Image.Image, size: int, *, margin_ratio: float, radius_ratio: float) -> Image.Image:
    """Render a transparent canvas with a centered rounded-square icon body."""
    margin = round(size * margin_ratio)
    body = size - 2 * margin
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))

    # Supersample the mask so the rounded corners stay smooth at small sizes.
    scale = 4
    mask_hi = Image.new("L", (body * scale, body * scale), 0)
    draw = ImageDraw.Draw(mask_hi)
    radius = radius_ratio * body * scale
    draw.rounded_rectangle((0, 0, body * scale - 1, body * scale - 1), radius=radius, fill=255)
    mask = mask_hi.resize((body, body), LANCZOS)

    art = source.convert("RGBA").resize((body, body), LANCZOS)
    art.putalpha(mask)
    canvas.alpha_composite(art, (margin, margin))
    return canvas


def macos_icon(source: Image.Image, size: int) -> Image.Image:
    # Apple macOS icon grid: 824x824 body on 1024 canvas, ~185px corner radius.
    return rounded_icon(
        source,
        size,
        margin_ratio=100 / 1024,
        radius_ratio=185.4 / 824,
    )


def opaque_square(source: Image.Image, size: int) -> Image.Image:
    return source.convert("RGB").resize((size, size), LANCZOS)


def average_border_color(source: Image.Image) -> tuple[int, int, int]:
    rgb = source.convert("RGB")
    w, h = rgb.size
    total = [0, 0, 0]
    count = 0
    band = 12
    for x in range(w):
        for y in list(range(band)) + list(range(h - band, h)):
            px = rgb.getpixel((x, y))
            for i in range(3):
                total[i] += px[i]
            count += 1
    for y in range(band, h - band):
        for x in list(range(band)) + list(range(w - band, w)):
            px = rgb.getpixel((x, y))
            for i in range(3):
                total[i] += px[i]
            count += 1
    return tuple(round(v / count) for v in total)  # type: ignore[return-value]


def write_ios(source: Image.Image) -> None:
    appicon = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    contents = json.loads((appicon / "Contents.json").read_text())
    for entry in contents["images"]:
        base = float(entry["size"].split("x")[0])
        scale = int(entry["scale"].rstrip("x"))
        pixels = round(base * scale)
        opaque_square(source, pixels).save(appicon / entry["filename"], "PNG", optimize=True)


def write_macos(source: Image.Image) -> None:
    appicon = ROOT / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
    contents = json.loads((appicon / "Contents.json").read_text())
    rendered: dict[str, Image.Image] = {}
    for entry in contents["images"]:
        filename = entry["filename"]
        if filename in rendered:
            continue
        base = float(entry["size"].split("x")[0])
        scale = int(entry["scale"].rstrip("x"))
        pixels = round(base * scale)
        rendered[filename] = macos_icon(source, pixels)
        rendered[filename].save(appicon / filename, "PNG", optimize=True)


def write_android(source: Image.Image) -> None:
    densities = {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}
    res = ROOT / "android/app/src/main/res"
    for name, factor in densities.items():
        folder = res / f"mipmap-{name}"
        folder.mkdir(parents=True, exist_ok=True)
        legacy_size = round(48 * factor)
        rounded_icon(
            source,
            legacy_size,
            margin_ratio=0.02,
            radius_ratio=0.22,
        ).save(folder / "ic_launcher.png", "PNG", optimize=True)

        # Adaptive foreground: 108dp layer, artwork inside the 66dp safe zone.
        # 74dp artwork covers the visible 72dp mask while keeping the emblem
        # inside the safe circle for launcher masks of any shape.
        layer = round(108 * factor)
        art_size = round(layer * 74 / 108)
        foreground = Image.new("RGBA", (layer, layer), (0, 0, 0, 0))
        art = source.convert("RGBA").resize((art_size, art_size), LANCZOS)
        offset = (layer - art_size) // 2
        foreground.alpha_composite(art, (offset, offset))
        foreground.save(folder / "ic_launcher_foreground.png", "PNG", optimize=True)

    r, g, b = average_border_color(source)
    color = f"#{r:02X}{g:02X}{b:02X}"
    values = res / "values"
    values.mkdir(parents=True, exist_ok=True)
    (values / "colors.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<resources>\n"
        f'    <color name="ic_launcher_background">{color}</color>\n'
        "</resources>\n"
    )

    anydpi = res / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background"/>\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
        "</adaptive-icon>\n"
    )


def bmp_icon_frame(image: Image.Image) -> bytes:
    """Encode a 32-bit RGBA DIB frame (used for legacy Windows icon sizes)."""
    width, height = image.size
    xor_bitmap = image.transpose(Image.Transpose.FLIP_TOP_BOTTOM).tobytes("raw", "BGRA")
    and_stride = ((width + 31) // 32) * 4
    and_bitmap = bytes(and_stride * height)
    header = struct.pack(
        "<IiiHHIIiiII",
        40,
        width,
        height * 2,
        1,
        32,
        0,
        len(xor_bitmap) + len(and_bitmap),
        0,
        0,
        0,
        0,
    )
    return header + xor_bitmap + and_bitmap


def write_windows(source: Image.Image) -> None:
    ico_path = ROOT / "windows/runner/resources/app_icon.ico"
    sizes = [16, 24, 32, 48, 64, 128, 256]
    frames: list[tuple[int, bytes]] = []
    for size in sizes:
        frame = source.convert("RGBA").resize((size, size), LANCZOS)
        if size >= 256:
            buf = io.BytesIO()
            frame.save(buf, "PNG", optimize=True)
            data = buf.getvalue()
        else:
            data = bmp_icon_frame(frame)
        frames.append((size, data))

    # ICONDIR header + one ICONDIRENTRY per frame, followed by frame payloads.
    offset = 6 + 16 * len(frames)
    directory = bytearray(struct.pack("<HHH", 0, 1, len(frames)))
    payload = bytearray()
    for size, data in frames:
        dim = 0 if size >= 256 else size
        directory.extend(
            struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(data), offset)
        )
        payload.extend(data)
        offset += len(data)
    ico_path.write_bytes(bytes(directory) + bytes(payload))


def write_linux(source: Image.Image) -> None:
    target = ROOT / "linux/assets/me.whynbnb.gardecrin.png"
    target.parent.mkdir(parents=True, exist_ok=True)
    macos_icon(source, 512).save(target, "PNG", optimize=True)


def main() -> None:
    source = Image.open(SOURCE).convert("RGBA")
    if source.width != source.height:
        raise SystemExit("icon source must be square")
    write_android(source)
    write_ios(source)
    write_macos(source)
    write_windows(source)
    write_linux(source)
    print("Icons generated from", SOURCE.relative_to(ROOT))


if __name__ == "__main__":
    main()
