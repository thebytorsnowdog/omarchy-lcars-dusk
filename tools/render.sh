#!/bin/bash
# Draw DeskView.qml offscreen with a fixture snapshot, the way the Omarchy shell
# draws it (software renderer), without touching the running desktop.
#   tools/render.sh <plugin-dir> <snapshot.json> <WxH> <out.png>
# BACKDROP=<image> draws a wallpaper behind it; PALETTE='{"accent":"#bd9068"}' overrides colours.
# Prints QML warnings from the plugin and exits 1 if there are any.
set -euo pipefail
[[ $# == 4 ]] || { echo "usage: $0 <plugin-dir> <snapshot.json> <WxH> <out.png>" >&2; exit 1; }
# Preserve trailing newlines in symlink targets until we have checked them.
IFS= read -r -d '' plugin < <(realpath -z -- "$1")
IFS= read -r -d '' snapshot < <(realpath -z -- "$2")
IFS= read -r -d '' out < <(realpath -zm -- "$4")
for path in "$1" "$2" "$4" "${BACKDROP:-}" "$plugin" "$snapshot" "$out"; do
  [[ $path != *$'\n'* && $path != *$'\r'* ]] || { echo "newline in path" >&2; exit 1; }
done
size=$3
[[ $size =~ ^[1-9][0-9]*x[1-9][0-9]*$ ]] || { echo "invalid render size" >&2; exit 1; }
[[ -z ${NOW_MS:-} || $NOW_MS =~ ^[0-9]+$ ]] || { echo "invalid NOW_MS" >&2; exit 1; }
QUICKSHELL_BIN=${QUICKSHELL_BIN:-/usr/bin/quickshell}
shell_dir=${OMARCHY_PATH:-/usr/share/omarchy}/shell
work=$(mktemp -d)
runtime=
trap 'rm -rf -- "$work" "$runtime"' EXIT
work=$(realpath -- "$work")
# Keep Quickshell's Unix socket path short even when TMPDIR is deep in a worktree.
runtime=$(mktemp -d /tmp/lcars.XXXXXXXXXX)
mkdir -p "$work/config"
python3 - "$work" "$size" <<'PY'
import json
import os
from pathlib import Path
import re
import sys

work = Path(sys.argv[1])
width, height = map(int, sys.argv[2].split("x"))
backdrop = os.environ.get("BACKDROP")
if backdrop:
    backdrop = Path(backdrop).resolve()
    if "\n" in str(backdrop) or "\r" in str(backdrop):
        sys.exit("newline in resolved backdrop path")
try:
    palette = json.loads(os.environ.get("PALETTE") or "{}")
except ValueError as error:
    sys.exit(f"invalid PALETTE: {error}")
if not isinstance(palette, dict) or not all(
    isinstance(value, str) and re.fullmatch(r"#[0-9a-fA-F]{6}", value) for value in palette.values()
):
    sys.exit("PALETTE must be a JSON object with #RRGGBB values")
config = {
    "width": width, "height": height,
    "backdrop": backdrop.as_uri() if backdrop else "",
    "palette": palette,
    "now": int(os.environ.get("NOW_MS") or 0),
    "snapshot": str(work / "snapshot.json"),
    "shot": str(work / "shot.png"),
    "view": (work / "config/deskplugin/DeskView.qml").as_uri(),
}
(work / "config/render-config.json").write_text(json.dumps(config), encoding="utf-8")
PY
for item in "$shell_dir"/*; do
  [[ ${item##*/} == shell.qml || ${item##*/} == render-config.json ]] || ln -s -- "$item" "$work/config/"
done
# Quickshell imports by config-relative path, so the plugin sits inside it.
ln -s -- "$plugin" "$work/config/deskplugin"
cp -- "$snapshot" "$work/snapshot.json"
cat > "$work/config/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io
ShellRoot {
  id: root
  property var view
  property int step: 0
  FileView {
    id: configFile
    path: decodeURIComponent(String(Qt.resolvedUrl('render-config.json')).replace(/^file:\/\//, ''))
    blockLoading: true
  }
  readonly property var config: JSON.parse(configFile.text())
  FileView { id: file; path: root.config.snapshot; blockLoading: true }
  FloatingWindow {
    implicitWidth: root.config.width; implicitHeight: root.config.height
    color: "#12131a"
    Rectangle {
      id: host; color: "#12131a"; width: root.config.width; height: root.config.height
      Image { anchors.fill: parent; source: root.config.backdrop; fillMode: Image.PreserveAspectCrop; asynchronous: false }
    }
  }
  // Every visible Text's painted box, in view coordinates.
  function boxes(item, list) {
    for (var i = 0; i < item.children.length; i++) {
      var c = item.children[i]
      if (!c.visible || c.opacity < 0.05) continue
      if (c.paintedWidth !== undefined && c.text !== undefined && String(c.text).length) {
        var dx = 0, w = c.paintedWidth
        if (c.width > 0 && c.effectiveHorizontalAlignment === Text.AlignRight) dx = c.width - w
        else if (c.width > 0 && c.effectiveHorizontalAlignment === Text.AlignHCenter) dx = (c.width - w) / 2
        var dy = 0
        if (c.verticalAlignment === Text.AlignVCenter) dy = (c.height - c.paintedHeight) / 2
        else if (c.verticalAlignment === Text.AlignBottom) dy = c.height - c.paintedHeight
        var a = c.mapToItem(host, dx, dy)
        // Line boxes are taller than the glyphs; trim a fifth top and bottom.
        list.push({ t: String(c.text).slice(0, 40), x: a.x, y: a.y + c.paintedHeight * 0.2, w: w, h: c.paintedHeight * 0.6, px: c.font.pixelSize })
      }
      boxes(c, list)
    }
    return list
  }
  function layoutProblems() {
    var b = boxes(host, []), n = 0
    console.log("RENDER_TEXTS " + b.length)
    for (var i = 0; i < b.length && n < 15; i++) {
      var p = b[i]
      if (p.px < 11) { console.log("RENDER_LAYOUT text under 11px: '" + p.t + "' " + p.px); n++ }
      if (p.x < -1 || p.y < -1 || p.x + p.w > host.width + 1 || p.y + p.h > host.height + 1) {
        console.log("RENDER_LAYOUT off screen: '" + p.t + "'"); n++
      }
      for (var j = i + 1; j < b.length && n < 15; j++) {
        var q = b[j]
        var ox = Math.min(p.x + p.w, q.x + q.w) - Math.max(p.x, q.x)
        var oy = Math.min(p.y + p.h, q.y + q.h) - Math.max(p.y, q.y)
        if (ox > 2 && oy > 2) { console.log("RENDER_LAYOUT overlap: '" + p.t + "' with '" + q.t + "'"); n++ }
      }
    }
  }
  Timer {
    interval: 400; repeat: true; running: true
    onTriggered: {
      if (root.step === 0) {
        var c = Qt.createComponent(root.config.view)
        if (c.status !== Component.Ready) { console.log("RENDER_ERROR " + c.errorString()); Qt.quit(); return }
        var snapshot = JSON.parse(file.text())
        root.view = c.createObject(host, { width: host.width, height: host.height, palette: root.config.palette,
          snapshot: snapshot, now: root.config.now || snapshot.ts })
        if (!root.view) { console.log("RENDER_ERROR " + c.errorString()); Qt.quit(); return }
      } else if (root.step === 3) {
        root.layoutProblems()
        host.grabToImage(function(r) { r.saveToFile(root.config.shot); console.log("RENDER_SAVED"); Qt.quit() })
      }
      root.step++
    }
  }
}
QML
render_status=0
env -u WAYLAND_DISPLAY -u DISPLAY XDG_RUNTIME_DIR="$runtime" QT_QPA_PLATFORM=offscreen \
  QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= QT_STYLE_OVERRIDE= \
  timeout 25 "$QUICKSHELL_BIN" -p "$work/config" --no-color >"$work/log" 2>&1 </dev/null || render_status=$?
problems=$(
  {
    grep -E 'RENDER_ERROR|RENDER_LAYOUT|deskplugin' "$work/log" || [[ $? == 1 ]]
    grep -F -- "$plugin" "$work/log" || [[ $? == 1 ]]
  } | sed -E '/INFO|DEBUG qml: [^R]/d' | sort -u | sed -n '1,30p'
)
if [[ $render_status != 0 || ! -s $work/shot.png ]]; then
  echo "render failed (Quickshell status $render_status)"
  echo "${problems:-$(tail -20 "$work/log")}"
  exit 1
fi
mkdir -p "$(dirname "$out")"
cp "$work/shot.png" "$out"
echo "rendered $out ($(grep -oE "RENDER_TEXTS [0-9]+" "$work/log" | cut -d" " -f2) texts)"
if [[ -n $problems ]]; then echo "QML problems:"; echo "$problems"; exit 1; fi
