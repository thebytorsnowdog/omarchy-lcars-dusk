#!/bin/bash
# Draw DeskView.qml offscreen with a fixture snapshot, the way the Omarchy shell
# draws it (software renderer), without touching the running desktop.
#   tools/render.sh <plugin-dir> <snapshot.json> <WxH> <out.png>
# BACKDROP=<image> draws a wallpaper behind it; PALETTE='({...})' overrides colours.
# Prints QML warnings from the plugin and exits 1 if there are any.
set -uo pipefail
plugin=$(realpath "$1"); snapshot=$(realpath "$2"); size=$3; out=$(realpath -m "$4")
shell_dir=${OMARCHY_PATH:-/usr/share/omarchy}/shell
palette=${PALETTE:-"{}"}
backdrop=${BACKDROP:+file://$(realpath "$BACKDROP")}
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir -p "$work/config" "$work/run"; chmod 700 "$work/run"
for item in "$shell_dir"/*; do
  [[ $(basename "$item") == shell.qml ]] || ln -s "$item" "$work/config/"
done
# Quickshell imports by config-relative path, so the plugin sits inside it.
ln -s "$plugin" "$work/config/deskplugin"
cp "$snapshot" "$work/snapshot.json"
cat > "$work/config/shell.qml" <<QML
import QtQuick
import Quickshell
import Quickshell.Io
ShellRoot {
  id: root
  property var view
  property int step: 0
  FileView { id: file; path: "$work/snapshot.json"; blockLoading: true }
  FloatingWindow {
    implicitWidth: ${size%x*}; implicitHeight: ${size#*x}
    color: "#12131a"
    Rectangle {
      id: host; color: "#12131a"; width: ${size%x*}; height: ${size#*x}
      Image { anchors.fill: parent; source: "$backdrop"; fillMode: Image.PreserveAspectCrop; asynchronous: false }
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
        var c = Qt.createComponent("file://$work/config/deskplugin/DeskView.qml")
        if (c.status !== Component.Ready) { console.log("RENDER_ERROR " + c.errorString()); Qt.quit(); return }
        root.view = c.createObject(host, { width: host.width, height: host.height, palette: ($palette),
          snapshot: JSON.parse(file.text()), now: ${NOW_MS:-0} || JSON.parse(file.text()).ts })
        if (!root.view) { console.log("RENDER_ERROR " + c.errorString()); Qt.quit(); return }
      } else if (root.step === 3) {
        root.layoutProblems()
        host.grabToImage(function(r) { r.saveToFile("$work/shot.png"); console.log("RENDER_SAVED"); Qt.quit() })
      }
      root.step++
    }
  }
}
QML
env -u WAYLAND_DISPLAY -u DISPLAY XDG_RUNTIME_DIR="$work/run" QT_QPA_PLATFORM=offscreen \
  QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= QT_STYLE_OVERRIDE= \
  timeout 25 /usr/bin/quickshell -p "$work/config" --no-color >"$work/log" 2>&1 </dev/null
problems=$(grep -E "RENDER_ERROR|RENDER_LAYOUT|deskplugin|$plugin" "$work/log" | grep -vE "INFO|DEBUG qml: [^R]" | sort -u | head -30)
if [[ ! -s $work/shot.png ]]; then echo "render failed"; echo "${problems:-$(tail -20 "$work/log")}"; exit 1; fi
mkdir -p "$(dirname "$out")"; cp "$work/shot.png" "$out"; echo "rendered $out ($(grep -oE "RENDER_TEXTS [0-9]+" "$work/log" | cut -d" " -f2) texts)"
if [[ -n $problems ]]; then echo "QML problems:"; echo "$problems"; exit 1; fi
