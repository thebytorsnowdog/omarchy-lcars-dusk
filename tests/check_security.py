#!/usr/bin/env python3
"""Offline Desk action and renderer regressions. All desktop commands are stubs."""
import ast
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
DESK = (ROOT / "Desk.qml").read_text()
RENDER = ROOT / "tools/render.sh"


def script(name):
    lines = DESK.split(f"property string {name}: ", 1)[1].split(r'.join("\n")', 1)[0]
    return "\n".join(ast.literal_eval(lines))


def stub(path, body):
    path.write_text("#!/bin/bash\n" + body + "\n")
    path.chmod(0o700)


class DeskTests(unittest.TestCase):
    def test_palette(self):
        expected = """
            background dark_background darker_background lighter_background selection muted
            foreground dark_foreground light_foreground bright_foreground accent red yellow
            orange green cyan blue magenta brown bright_red bright_yellow bright_green
            bright_cyan bright_blue bright_magenta lighter_bg dark_fg light_fg bright_fg purple
        """.split()
        keys = DESK.split("property var paletteKeys: ({")[1].split("})")[0]
        self.assertEqual(set(re.findall(r"(\w+):", keys)), set(expected))
        parser = DESK.split("function parsePalette(text)")[1].split("\n  }")[0]
        guard = "if (!Object.prototype.hasOwnProperty.call(root.paletteKeys, key)) return"
        self.assertLess(parser.index(guard), parser.index("found[key] ="))
        self.assertIn("if (Object.prototype.hasOwnProperty.call(root.paletteAliases, key)) aliased[", parser)

    def test_links(self):
        # Check the JS guards and exercise its character class and length limit in Python.
        body = DESK.split("function validLinkId(v) {")[1].split("\n  }")[0].strip()
        prefix = 'return typeof v === "string" && v !== "." && v !== ".." && /'
        self.assertTrue(body.startswith(prefix) and body.endswith("/.test(v)"))
        expression = body[len(prefix):-len("/.test(v)")]
        self.assertTrue(expression.startswith("^") and expression.endswith("$"))
        pattern = re.compile(expression)
        for value in ("", ".", "..", "a/b", "a b", "a\nb", "a" * 201):
            self.assertFalse(value not in (".", "..") and pattern.fullmatch(value), value)
        for value in ("a_b.c:1-2", "Z" * 200):
            self.assertTrue(pattern.fullmatch(value), value)
        thread = DESK.split("function openThread(id)")[1].split("\n  }")[0]
        self.assertIn("if (validLinkId(environment) && validLinkId(id))", thread)
        self.assertIn('["xdg-open", "t3code://threads/"', thread)
        self.assertIn('["omarchy-launch-or-focus",', thread)

    def test_ringside(self):
        self.assertNotIn("http://127.0.0.1:8700", DESK)
        self.assertIn('Quickshell.execDetached(["bash", "-c", ringsideScript])', DESK)
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            home = folder / "home ' #?%"
            launcher = home / ".ringer/browser-8700.html"
            launcher.parent.mkdir(parents=True)
            (folder / "python3").symlink_to(sys.executable)
            stub(folder / "xdg-open", '[[ $# == 1 ]] || exit 1\necho "$1"')

            def check(expected):
                result = subprocess.run(["/bin/bash", "-c", script("ringsideScript")],
                                        env={"PATH": directory, "HOME": str(home)},
                                        timeout=5, capture_output=True, text=True)
                self.assertEqual((result.returncode, result.stdout, result.stderr), (0, expected, ""))

            check("")
            launcher.symlink_to(folder / "xdg-open")
            check("")
            launcher.unlink()
            launcher.touch()
            check(launcher.as_uri() + "\n")
            stub(folder / "ringer.py", 'echo "ringer $*"')
            check("ringer hud\n")


class FocusTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.bin = Path(temp.name)
        self.trace = self.bin / "trace"
        stub(self.bin / "id", '[[ $1 == -u ]] || exit 1\necho 1000')
        stub(self.bin / "stat", '''
[[ $1 == -c && $2 == %u && $3 == /proc/* ]] || exit 1
echo "$3" >> "$TRACE"
if [[ $3 == /proc/$FOREIGN ]]; then echo 2000; else echo 1000; fi
exit "${STAT_STATUS:-0}"''')
        stub(self.bin / "hyprctl", '''
if [[ $1 == clients ]]; then echo "[]"; exit 0; fi
printf '%s\\n' "$@"
if [[ $2 == hl.* ]]; then exit "${LUA_STATUS:-0}"; fi''')
        stub(self.bin / "jq", '''
[[ $2 == --argjson && $3 == pid ]] || exit 1
if [[ $4 == "$WINDOW" ]]; then echo "$ADDRESS"; fi
exit "${JQ_STATUS:-0}"''')
        stub(self.bin / "ps", '''
if [[ $CYCLE && $4 == 43 ]]; then echo 42; else echo "   $(( $4 + 1 ))"; fi
exit "${PS_STATUS:-0}"''')

    def focus(self, pid="42", status=1, **options):
        env = {"PATH": str(self.bin), "TRACE": str(self.trace), "WINDOW": "42", "ADDRESS": "0xabc"}
        result = subprocess.run(["/bin/bash", "-c", script("focusScript"), "test", pid],
                                env=env | options, timeout=5, capture_output=True, text=True)
        self.assertEqual(result.returncode, status, result)
        self.assertEqual(result.stderr, "")
        if status:
            self.assertEqual(result.stdout, "")
        return result.stdout.splitlines()

    def test_dispatch(self):
        lua = ["dispatch", 'hl.dsp.focus({ window = "address:0xabc" })']
        self.assertEqual(self.focus(status=0), lua)
        self.assertEqual(self.focus(status=0, LUA_STATUS="1"), lua + ["dispatch", "focuswindow", "address:0xabc"])
        self.assertEqual(self.focus(status=0, WINDOW="43", ADDRESS="0xAF09"),
                         ["dispatch", 'hl.dsp.focus({ window = "address:0xAF09" })'])

    def test_cycle(self):
        self.focus(WINDOW="99", CYCLE="1")
        self.assertEqual(self.trace.read_text().splitlines(), ["/proc/42", "/proc/43"])

    def test_depth(self):
        self.focus(WINDOW="106")
        self.assertEqual(len(self.trace.read_text().splitlines()), 64)

    def test_failed_commands_and_ownership(self):
        for case in ({"PS_STATUS": "1", "WINDOW": "43"}, {"JQ_STATUS": "1"}, {"STAT_STATUS": "1"},
                     {"FOREIGN": "42"}, {"FOREIGN": "43", "WINDOW": "43"}):
            with self.subTest(case=case):
                self.focus(**case)

    def test_invalid_targets(self):
        for pid in ("", "0", "1", "-42", "42;exit", "4 2"):
            with self.subTest(pid=pid):
                self.focus(pid, WINDOW=pid)
        self.assertFalse(self.trace.exists())
        for address in ("0x", "0xgg", "0xabc)", "0xabc\n0x123"):
            with self.subTest(address=address):
                self.focus(ADDRESS=address)


class RenderTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.work = self.root / """temp " ' `echo` $(echo) #"""
        self.work.mkdir()
        (self.root / "shell").mkdir()
        (self.root / "shell/shell.qml").touch()
        self.plugin = self.root / "plugin[abc]|UNRELATED|other"
        self.plugin.mkdir()
        self.snapshot = self.root / 'snap " $(echo).json'
        self.snapshot.write_text('{"ts": 123}')
        self.out = self.root / "out ' `echo`.png"
        self.qml = self.root / "shell.qml"
        self.binary = self.root / "stub quickshell"
        self.assertIn('"$QUICKSHELL_BIN" -p', RENDER.read_text())
        stub(self.binary, '''
set -eu
[[ $1 == -p ]]
cp "$2/shell.qml" "$2/render-config.json" "$CAPTURE/"
echo "$2" > "$CAPTURE/config-path"
echo "$XDG_RUNTIME_DIR" > "$CAPTURE/runtime"
echo "UNRELATED"
echo "$DIAGNOSTIC"
echo "RENDER_TEXTS 42"
echo "image" > "$2/../shot.png"''')

    def render(self, size="800x600", plugin=None, snapshot=None, out=None, **options):
        env = {"PATH": "/usr/bin:/bin", "OMARCHY_PATH": str(self.root), "TMPDIR": str(self.work),
               "QUICKSHELL_BIN": str(self.binary), "CAPTURE": str(self.root), "DIAGNOSTIC": ""}
        result = subprocess.run([RENDER, plugin or self.plugin, snapshot or self.snapshot, size, out or self.out],
                                env=env | options, cwd=self.root, timeout=5, text=True, capture_output=True)
        self.assertEqual(list(self.work.iterdir()), [])
        if (self.root / "runtime").exists():
            self.assertFalse(Path((self.root / "runtime").read_text().strip()).exists())
        return result

    def test_static_qml_and_config(self):
        result = self.render()
        self.assertEqual(result.returncode, 0, result)
        self.assertEqual(self.out.read_text(), "image\n")
        static = self.qml.read_text()
        self.assertEqual(static, RENDER.read_text().split("<<'QML'\n")[1].split("\nQML\n")[0] + "\n")
        self.assertNotRegex(static, r"[$`]")
        self.assertNotIn(str(self.root), static)
        config = self.root / "render-config.json"
        defaults = json.loads(config.read_text())
        self.assertEqual((defaults["palette"], defaults["backdrop"], defaults["now"]), ({}, "", 0))

        backdrop = self.root / """image " ' # % `echo` $(echo).jpg"""
        backdrop.touch()
        palette = {"accent": "#abcDEF", 'key\n"$(echo)`e`': "#123456"}
        result = self.render(size="1512x982", BACKDROP=str(backdrop), PALETTE=json.dumps(palette),
                             NOW_MS="1700000000000")
        self.assertEqual(result.returncode, 0, result)
        self.assertEqual(self.qml.read_text(), static)
        work = Path((self.root / "config-path").read_text().strip()).parent
        self.assertEqual(json.loads(config.read_text()), {
            "width": 1512, "height": 982, "backdrop": backdrop.as_uri(), "palette": palette,
            "now": 1700000000000, "snapshot": str(work / "snapshot.json"), "shot": str(work / "shot.png"),
            "view": (work / "config/deskplugin/DeskView.qml").as_uri(),
        })

    def test_diagnostics(self):
        for message in (f"{self.plugin}/DeskView.qml: warning", "RENDER_ERROR issue",
                        "RENDER_LAYOUT issue", "deskplugin warning"):
            with self.subTest(message=message):
                result = self.render(DIAGNOSTIC=message)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stdout)
                self.assertNotIn("UNRELATED\n", result.stdout)

    def test_rejected_before_quickshell(self):
        bad = self.root / "bad\nname"
        bad.mkdir()
        (bad / "snapshot").touch()
        link = self.root / "linked"
        link.symlink_to(self.root / "target\n")
        link.touch()
        for case in ({"size": "0x2"}, {"size": "01x2"}, {"size": "1x2;exit"}, {"size": "1x0"},
                     {"NOW_MS": "123.5"}, {"NOW_MS": "1+1"}, {"PALETTE": "({accent: '#123456'})"},
                     {"PALETTE": "[]"}, {"PALETTE": '{"a": 1}'}, {"PALETTE": '{"a": "Qt.quit()"}'},
                     {"plugin": bad}, {"snapshot": bad / "snapshot"}, {"out": bad / "out"},
                     {"BACKDROP": str(bad / "snapshot")}, {"plugin": link}, {"snapshot": link},
                     {"out": link}, {"BACKDROP": str(link)}):
            with self.subTest(case=case):
                result = self.render(**case)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(self.qml.exists(), result)


if __name__ == "__main__":
    unittest.main()
