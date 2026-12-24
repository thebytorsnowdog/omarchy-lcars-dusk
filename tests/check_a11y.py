#!/usr/bin/env python3
"""Check the desk's palette and accessibility declarations offline."""

from pathlib import Path
import re
import subprocess
import tomllib


ROOT = Path(__file__).resolve().parents[1]
MIN_CONTRAST = 4.5
TEXT_COLOURS = (
    "foreground", "dark_foreground", "light_foreground", "bright_foreground",
    "accent", "red", "yellow", "green", "cyan", "blue", "magenta",
    "bright_cyan", "bright_blue",
)
TEXT_BACKGROUNDS = ("background", "lighter_background")


def rgb(hex_colour):
    return tuple(int(hex_colour[i:i + 2], 16) / 255 for i in (1, 3, 5))


def luminance(colour):
    def linear(channel):
        if channel <= 0.04045:
            return channel / 12.92
        return ((channel + 0.055) / 1.055) ** 2.4

    red, green, blue = map(linear, colour)
    return 0.2126 * red + 0.7152 * green + 0.0722 * blue


def contrast(ink, ground):
    dark, light = sorted((luminance(ink), luminance(ground)))
    return (light + 0.05) / (dark + 0.05)


def check_palette(desk, block):
    with (ROOT / "colors.toml").open("rb") as stream:
        theme = tomllib.load(stream)
    palette_block = re.search(r"\bdefaultPalette:\s*\(\{(.*?)\}\)", desk, re.S)
    assert palette_block, "DeskView.qml must declare defaultPalette"
    entries = [
        re.fullmatch(r'\s*(\w+):\s*"(#[0-9a-fA-F]{6})",?\s*', line)
        for line in palette_block[1].strip().splitlines()
    ]
    assert all(entries), "defaultPalette must contain one hex colour per line"
    palette = dict(entry.groups() for entry in entries)
    expected_keys = set(TEXT_COLOURS + TEXT_BACKGROUNDS) | {"selection", "muted", "orange", "brown"}
    assert len(entries) == 19 and palette.keys() == expected_keys, "defaultPalette keys must match all 19 shared keys"
    for key, value in palette.items():
        assert theme.get(key) == value, f"{key}: defaultPalette {value} differs from colors.toml {theme.get(key)}"

    colours = {key: rgb(value) for key, value in palette.items()}
    background = colours["background"]

    def mix(hue, strength):
        # DeskView.mix interpolates the encoded sRGB components.
        return tuple(b + (a - b) * strength for a, b in zip(colours[hue], background))

    pairs = [
        (f"{ink} on {ground}", colours[ink], colours[ground])
        for ink in TEXT_COLOURS
        for ground in TEXT_BACKGROUNDS
    ]
    pairs.extend(
        (f"background ink on {ground}", background, colours[ground])
        for ground in ("muted", "red", "accent", "blue")
    )
    pairs.extend(
        (f"background ink on mix({hue}, 0.85)", background, mix(hue, 0.85))
        for hue in ("accent", "blue")
    )
    pairs.extend(
        (f"lit Block ink on mix({hue}, 0.16)", colours[hue], mix(hue, 0.16))
        for hue in ("accent", "magenta", "bright_blue", "bright_cyan", "dark_foreground")
    )
    assert re.search(r"\bcolor:\s*lit\s*\?\s*ui\.mix\(hue,\s*0\.16\)", block), "Block must use the tested lit tint"

    for label, ink, ground in pairs:
        ratio = contrast(ink, ground)
        assert ratio >= MIN_CONTRAST, f"{label}: {ratio:.4f}:1 is below {MIN_CONTRAST}:1"
    print(f"Palette parity and {len(pairs)} AA contrast pairs passed")


def check_controls(qml):
    hit_row = qml["HitRow.qml"]
    for binding in (
        "activeFocusOnTab", "Keys.onReturnPressed", "Keys.onEnterPressed",
        "Keys.onSpacePressed", "Accessible.role", "Accessible.name",
        "Accessible.description", "Accessible.onPressAction",
    ):
        assert re.search(rf"\b{re.escape(binding)}\s*:", hit_row), f"HitRow.qml must declare {binding}"
    for pattern in (
        r"Accessible\.role:\s*Accessible\.Button",
        r"visible:\s*mouse\.containsMouse\s*\|\|\s*root\.activeFocus",
        r"border\.width:\s*root\.activeFocus\s*\?\s*2\b",
        r"""border\.color:\s*root\.activeFocus\s*\?\s*root\.ui\.c\(["']accent["']\)""",
    ):
        assert re.search(pattern, hit_row), f"HitRow.qml is missing button or focus styling matching {pattern}"

    for panel in ("ThreadRow", "WorkPanel", "AgentsPanel", "LogPanel", "RingerPanel"):
        for binding in ("accessibleName", "accessibleDescription"):
            assert re.search(rf"\b{binding}\s*:", qml[f"{panel}.qml"]), f"{panel}.qml must set {binding}"

    limits = qml["LimitsPanel.qml"]
    opacity = re.findall(r"\bopacity\s*:\s*([^\n]+)", limits)
    gauge = re.search(r"\bGauge\s*\{([^{}]*)\}", limits, re.S)
    assert gauge and re.search(r"\bopacity:\s*block\.stale\s*\?\s*0\.55\s*:\s*1\b", gauge[1]), \
        "Only the Gauge should fade for stale usage readings"
    assert opacity == re.findall(r"\bopacity\s*:\s*([^\n]+)", gauge[1]), \
        "LimitsPanel.qml must keep provider blocks and text at full opacity"
    assert re.search(r"""block\.stale\s*\?\s*["']stale["']""", limits), "LimitsPanel.qml must label stale data"
    assert re.search(r"""block\.stale\s*\?\s*["']light_foreground["']""", limits), "The stale cue must use light_foreground"
    for file, flag in (("LimitsPanel.qml", "line.full"), ("SystemsPanel.qml", "bar.reading.warn")):
        assert re.search(rf"""\btext\s*:[^\n]*{re.escape(flag)}\s*\?\s*["']%!["']""", qml[file]), \
            f"{file} must add a text marker to warning percentages"

    log = qml["LogPanel.qml"]
    assert re.search(r"providerLabel\s*:[^\n]*\brun\.provider\b", log), "LogPanel.qml must derive provider text"
    assert re.search(r"\btext\s*:[^\n]*\bjoin\(\[\s*row\.providerLabel,\s*row\.run\.project\s*\]\)", log), \
        "LogPanel.qml must display the provider alongside the project"


def check_fonts_and_qml(qml):
    for weight in ("Regular", "Medium", "SemiBold"):
        asset = f"assets/IBMPlexSansCondensed-{weight}.ttf"
        path = ROOT / asset
        assert path.is_file() and path.stat().st_size > 0, f"{asset} is missing or empty"
        assert re.search(rf"\bFontLoader\s*\{{[^{{}}]*{re.escape(asset)}", qml["DeskView.qml"]), \
            f"DeskView.qml must load {asset}"
    licence = ROOT / "assets/IBMPlex-OFL.txt"
    assert licence.is_file() and licence.stat().st_size > 0, f"{licence.name} is missing or empty"
    assert re.search(r"\bfont\.family:\s*ui\.proseFont\b", qml["Prose.qml"]), "Prose.qml must use the bundled font"
    for file in ("Label.qml", "Prose.qml"):
        assert re.search(r"\btextFormat:\s*Text\.PlainText\b", qml[file]), f"{file} must default to plain text"

    forbidden = r"\b(?:MultiEffect|ShaderEffect|ShaderEffectSource|OpacityMask|layer\.enabled|Animation\.Infinite|Canvas)\b"
    for file, source in qml.items():
        assert not re.search(forbidden, source), f"{file} contains an unsupported software renderer construct"
        for text_format in re.findall(r"\btextFormat\s*:\s*([^\n;}]*)", source):
            assert text_format.strip() == "Text.PlainText", f"{file} must use plain text"

    result = subprocess.run(
        ["/usr/lib/qt6/bin/qmllint", "--bare", *qml],
        cwd=ROOT,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        timeout=30,
    )
    # Bare lint omits imports, so the runtime render checks cover import warnings.
    syntax_errors = [line for line in result.stdout.splitlines() if re.search(r"syntax|expected token", line, re.I)]
    assert not syntax_errors, "\n".join(syntax_errors)
    assert result.returncode == 0, f"qmllint exited {result.returncode}\n{result.stdout}"


def main():
    qml = {path.name: path.read_text(encoding="utf-8") for path in sorted(ROOT.glob("*.qml"))}
    check_palette(qml["DeskView.qml"], qml["Block.qml"])
    check_controls(qml)
    check_fonts_and_qml(qml)
    print("Accessibility declarations, bundled fonts and QML syntax passed")


if __name__ == "__main__":
    main()
