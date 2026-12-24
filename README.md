# LCARS Dusk

A muted LCARS look for [Omarchy](https://omarchy.org): a dark theme in soft charcoal, tan and mauve, and a desktop display that shows your coding agents, usage limits and machine at a glance.

![The LCARS Desk display on the LCARS Dusk theme, with sample data](preview.png)

## Install

The theme and the display are in one repo but install separately. Take either or both.

```bash
# The theme: colours for every app, plus four wallpapers
omarchy theme install https://github.com/thebytorsnowdog/omarchy-lcars-dusk.git

# The desktop display
omarchy plugin add https://github.com/thebytorsnowdog/omarchy-lcars-dusk.git --enable
```

The display appears only while the current theme's name starts with `lcars`, so it goes away when you switch to another theme. It takes its colours from that theme, and works with other LCARS themes too.

Built and tested on Omarchy 4.6.1 with Hyprland 0.57 and Python 3.

## Use

```bash
omarchy-shell lcars-desk raise    # bring it over your windows, or put it back
omarchy-shell lcars-desk toggle   # hide or show it
omarchy-shell lcars-desk status
```

To put `raise` on a key, add this to `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + D", "LCARS Desk", "omarchy-shell lcars-desk raise")
```

Escape, or a click on an empty part, also lowers it. Click a thread, or an agent working for one, to open that thread in T3 Code. Click any other agent to go to its window.

While the display is showing, double-clicking the desktop no longer opens Omarchy's pickers.

## What it shows

| Section | Needs |
|---|---|
| Systems and processes | Nothing extra |
| Agents: Claude, Codex, Gemini, Grok, Cursor and OpenCode, wherever they run | Nothing extra |
| Usage limits | Omarchy's own agent usage data |
| Active work, log and runs today | [T3 Code](https://github.com/pingdotgg/t3code) |
| Ringer runs | Ringer; the section is hidden without it |

T3 Code's database format is not a public interface. If an update changes it, those sections go blank and the rest carries on.

## Privacy

The display reads local files and `/proc`, including one variable (`T3CODE_THREAD_ID`) from the environment of T3 Code's agents. It uses no network, opens T3 Code's database read-only, and never shows your prompts or account names.

It does show thread titles, project names and the first line of each running agent's latest message. Hide it before you share your screen.

## Update

```bash
omarchy theme update
omarchy plugin update snowy.lcars-desk
omarchy restart shell    # the running shell keeps the old code until it restarts
```

## Remove

```bash
omarchy plugin remove snowy.lcars-desk
omarchy theme set "Tokyo Night"
omarchy theme remove lcars-dusk
```

## Development

```bash
python3 tests/check_collector.py collector.py
tests/check_view.sh .     # draws every sample at three screen sizes, offscreen
BACKDROP=backgrounds/1-airglow.jpg tools/render.sh . tests/fixtures/busy.json 1920x1080 preview.png
```

`collector.py` prints one JSON snapshot every four seconds, `Desk.qml` runs it, and `DeskView.qml` draws it. The format between them is in [docs/CONTRACT.md](docs/CONTRACT.md).

## Licence

MIT for the code and palette. The wallpapers and font have their own terms: see [CREDITS.md](CREDITS.md).
