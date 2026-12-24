#!/bin/bash
# Render every fixture at the three monitor sizes, in parallel batches.
#   tests/check_view.sh <plugin-dir> [out-dir]
here=$(dirname "$(realpath "$0")")/..; plugin=$(realpath "$1"); out=${2:-$(mktemp -d)}; mkdir -p "$out"
[[ -f $plugin/DeskView.qml ]] || { echo "DeskView.qml is missing from $plugin"; exit 1; }
[[ -f $plugin/assets/Antonio.ttf ]] || { echo "assets/Antonio.ttf is missing from $plugin"; exit 1; }
if grep -nE 'MultiEffect|ShaderEffect|layer\.enabled|Animation\.Infinite|Canvas' "$plugin"/*.qml; then echo "not allowed: the shell draws in software"; exit 1; fi
if grep -nE 'textFormat: *Text\.(Rich|Styled|Auto|Markdown)' "$plugin"/*.qml; then echo "text must be PlainText"; exit 1; fi
fail=0
/usr/lib/qt6/bin/qmllint --bare "$plugin"/*.qml 2>&1 | grep -iE "syntax|expected token" && { echo "QML syntax errors"; fail=1; }
jobs_list=(); for f in busy quiet empty overflow hot; do for s in 3072x1728 1512x982 1350x2400; do jobs_list+=("$f $s"); done; done
printf '%s\n' "${jobs_list[@]}" | xargs -P 4 -L 1 bash -c '"$0/tools/render.sh" "$1" "$0/tests/fixtures/$3.json" "$4" "$2/$3-$4.png" >"$2/$3-$4.log" 2>&1 || { echo "== $3 at $4"; cat "$2/$3-$4.log"; exit 1; }' "$here" "$plugin" "$out" || fail=1
for f in "$out"/busy-*.log; do n=$(grep -oE '\([0-9]+ texts' "$f" | tr -dc 0-9); (( ${n:-0} >= 40 )) || { echo "$f: only ${n:-0} texts drawn from the busy fixture"; fail=1; }; done
for p in "$out"/busy-*.png; do [[ -f $p ]] && { c=$(magick "$p" -unique-colors -format '%w' info:); (( c > 60 )) || { echo "$p looks blank ($c colours)"; fail=1; }; }; done
echo "pictures: $out"; exit $fail
