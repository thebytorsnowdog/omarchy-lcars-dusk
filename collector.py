#!/usr/bin/env python3
"""LCARS Desk collector: prints snapshots as described in docs/CONTRACT.md."""
import argparse
import json
import os
import re
import select
import sqlite3
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import quote

HOME = Path(os.environ.get("HOME") or os.path.expanduser("~"))
TICK = os.sysconf("SC_CLK_TCK")
PAGE = os.sysconf("SC_PAGE_SIZE")
UID = os.getuid()
ACTIVE = ("queued", "preparing", "starting", "running", "waiting")
AGENT_NAMES = {"claude": "claude", "codex": "codex", "agy": "gemini", "gemini": "gemini",
               "grok": "grok", "cursor-agent": "cursor", "opencode": "opencode"}
JUNK = re.compile(r"[\s\x00-\x1f\x7f-\x9f\ud800-\udfff]+")


def clean(value, limit=120):
    text = JUNK.sub(" ", "" if value is None else str(value)).strip()
    return text if len(text) <= limit else text[:limit - 1] + "…"


def guard(fn, default=None):
    try:
        return fn()
    except Exception:  # one broken source must never take the others down
        return default


def read(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        return handle.read()


def to_ms(stamp):
    if not stamp:
        return None
    moment = datetime.fromisoformat(stamp)
    return int(round(moment.timestamp() * 1000))


def to_iso(seconds):
    return datetime.fromtimestamp(seconds, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")


def num(value):
    return value if isinstance(value, (int, float)) and not isinstance(value, bool) else 0


def provider_id(*names):
    for name in names:
        low = str(name or "").lower()
        for needle, ident in (("claude", "claude"), ("codex", "codex"), ("gemini", "gemini"),
                              ("antigravity", "gemini"), ("agy", "gemini"), ("grok", "grok"),
                              ("cursor", "cursor"), ("opencode", "opencode")):
            if needle in low:
                return ident
    return "other"


# ---------------------------------------------------------------- processes

def scan_processes():
    procs = {}
    for name in os.listdir("/proc"):
        if not name.isdigit():
            continue
        try:
            raw = read(f"/proc/{name}/stat")
            end = raw.rindex(")")
            f = raw[end + 2:].split()
            procs[int(name)] = {"comm": raw[raw.index("(") + 1:end], "ppid": int(f[1]), "tty": int(f[4]),
                "ticks": int(f[11]) + int(f[12]), "start": int(f[19]), "rss": int(f[21]) * PAGE, "cpu": 0.0}
        except (OSError, ValueError, IndexError):
            continue  # the process went away
    return procs


def link(pid, what):
    try:
        return os.readlink(f"/proc/{pid}/{what}").removesuffix(" (deleted)")
    except OSError:
        return None


def cmdline(pid):
    try:
        args = read(f"/proc/{pid}/cmdline").rstrip("\0").split("\0")
    except OSError:
        return []
    # A rewritten process title arrives as one space-separated string.
    return args[0].split(" ") if len(args) == 1 and " --" in args[0] else args


def ancestors(procs, pid):
    seen = {pid}
    pid = procs[pid]["ppid"]
    while pid in procs and pid not in seen:
        seen.add(pid)
        yield pid
        pid = procs[pid]["ppid"]


def agent_provider(pid, proc):
    if os.stat(f"/proc/{pid}").st_uid != UID:
        return None
    exe = link(pid, "exe") or ""
    provider = AGENT_NAMES.get(proc["comm"]) or AGENT_NAMES.get(os.path.basename(exe))
    if not provider:
        return None
    args = cmdline(pid)
    if exe.startswith("/opt/Grok Bot") or (args and args[0].startswith("/opt/Grok Bot")):
        return None
    if any(a.startswith("--type=") for a in args):
        return None
    if provider == "claude" and "--chrome-native-host" in args:
        return None
    return provider


def host_of(procs, pid):
    ringer = herdr = t3 = False
    for up in ancestors(procs, pid):
        comm, args = procs[up]["comm"], cmdline(up)
        joined = " ".join(args)
        ringer |= "ringer-sandbox" in joined and (comm == "bwrap" or "bwrap" in joined)
        ringer |= any(os.path.basename(a) == "ringer.py" for a in args)
        herdr |= comm == "herdr"
        t3 |= comm in ("t3code", "t3") or "t3code" in (link(up, "exe") or "")
    if ringer:
        return "Ringer"
    if herdr:
        return "Herdr"
    if t3:
        return "T3 Code"
    return "Terminal" if procs[pid]["tty"] else "Background"


def project_of(pid):
    cwd = link(pid, "cwd")
    if cwd is None:
        return None
    if cwd in (str(HOME), os.path.realpath(HOME)):
        return "Home"
    return clean(os.path.basename(cwd) or cwd, 60)


def thread_of(pid):
    """The T3 Code thread an agent works for. Reads this one variable, nothing else, from its environment."""
    for entry in read(f"/proc/{pid}/environ").split("\0"):
        if entry.startswith("T3CODE_THREAD_ID="):
            return clean(entry.split("=", 1)[1], 200) or None
    return None


def agents(procs, uptime):
    found = {}
    for pid, proc in procs.items():
        provider = guard(lambda: agent_provider(pid, proc))
        if provider:
            found[pid] = provider
    children = {}
    for pid, proc in procs.items():
        children.setdefault(proc["ppid"], []).append(pid)
    out = []
    for pid, provider in found.items():
        if any(found.get(up) == provider for up in ancestors(procs, pid)):
            continue
        tree, stack = set(), [pid]
        while stack:
            current = stack.pop()
            if current not in tree:
                tree.add(current)
                stack.extend(children.get(current, []))
        host = host_of(procs, pid)
        # Workers started from a thread inherit its id, so ask only T3 Code's own agents.
        thread = guard(lambda: thread_of(pid)) if host == "T3 Code" else None
        out.append({"provider": provider, "host": host, "thread": thread, "project": project_of(pid), "pid": pid,
            "uptime_s": max(0, int(uptime - procs[pid]["start"] / TICK)),
            "cpu_pct": round(sum(procs[p]["cpu"] for p in tree), 1), "rss": sum(procs[p]["rss"] for p in tree)})
    return sorted(out, key=lambda a: (-a["cpu_pct"], a["pid"]))


# ---------------------------------------------------------------- machine

def meminfo():
    values = {}
    for line in read("/proc/meminfo").splitlines():
        key, rest = line.split(":", 1)
        values[key] = int(rest.split()[0]) * 1024
    return values


def temperature():
    named = {}
    for hwmon in Path("/sys/class/hwmon").glob("hwmon*"):
        name = guard(lambda: read(hwmon / "name").strip())
        readings = [guard(lambda: int(read(p)) / 1000) for p in hwmon.glob("temp*_input")]
        named.setdefault(name, []).extend(r for r in readings if r is not None)
    for name in ("macsmc_soc_die", "coretemp", "k10temp", "zenpower"):
        if named.get(name):
            return round(max(named[name]), 1)
    for zone in sorted(Path("/sys/class/thermal").glob("thermal_zone*")):
        if re.search("soc|cpu|x86_pkg", guard(lambda: read(zone / "type"), ""), re.I):
            value = guard(lambda: round(int(read(zone / "temp")) / 1000, 1))
            if value is not None:
                return value
    return None


def fans():
    paths = sorted(Path("/sys/class/hwmon").glob("hwmon*/fan*_input"))
    values = [guard(lambda: int(read(p))) for p in paths]
    return [v for v in values if v is not None]


def battery():
    for supply in sorted(Path("/sys/class/power_supply").glob("*")):
        if guard(lambda: read(supply / "type").strip()) != "Battery":
            continue
        if guard(lambda: read(supply / "scope").strip()) == "Device":
            continue
        pct = guard(lambda: int(read(supply / "capacity")))
        if pct is not None:
            status = guard(lambda: read(supply / "status"), "Unknown")
            return {"pct": max(0, min(100, pct)), "status": clean(status, 30)}
    return None


def default_iface():
    best = None
    for line in read("/proc/net/route").splitlines()[1:]:
        f = line.split()
        if f[1] == "00000000" and f[7] == "00000000" and int(f[3], 16) & 1:
            if best is None or int(f[6]) < best[0]:
                best = (int(f[6]), f[0])
    return best and best[1]


def net_counters(iface):
    for line in read("/proc/net/dev").splitlines()[2:]:
        name, data = line.split(":", 1)
        if name.strip() == iface:
            f = data.split()
            return int(f[0]), int(f[8])
    return None


class Machine:
    def __init__(self):
        self.cores = os.cpu_count() or 1
        self.cpu_prev = None
        self.net_prev = None
        self.proc_prev = None  # (monotonic, uptime, {(pid, start): ticks})

    def cpu(self):
        f = [int(x) for x in read("/proc/stat").split("\n", 1)[0].split()[1:9]]
        now, prev = (sum(f), f[3] + f[4]), self.cpu_prev
        self.cpu_prev = now
        if not prev or now[0] <= prev[0]:
            return None
        return round(max(0.0, min(100.0, 100 * (1 - (now[1] - prev[1]) / (now[0] - prev[0])))), 1)

    def rates(self, procs, uptime):
        """Fill in each process's CPU as a percentage of one core. False on the first sample."""
        now, prev = time.monotonic(), self.proc_prev
        self.proc_prev = (now, uptime, {(pid, p["start"]): p["ticks"] for pid, p in procs.items()})
        if not prev:
            return False
        span = max(now - prev[0], 1e-3) * TICK
        for pid, p in procs.items():
            before = prev[2].get((pid, p["start"]))
            if before is None:
                before = 0 if p["start"] / TICK >= prev[1] else p["ticks"]
            p["cpu"] = max(0, p["ticks"] - before) * 100 / span
        return True

    def net(self):
        iface = default_iface()
        counters = iface and net_counters(iface)
        if not counters:
            self.net_prev = None
            return None
        now, prev = time.monotonic(), self.net_prev
        self.net_prev = (iface, now, counters)
        rx = tx = 0
        if prev and prev[0] == iface and now > prev[1]:
            rx, tx = (max(0, int((c - p) / (now - prev[1]))) for c, p in zip(counters, prev[2]))
        return {"iface": clean(iface, 30), "rx_bps": rx, "tx_bps": tx}

    def snapshot(self, procs, measured):
        mem = guard(meminfo, {})
        disk = guard(lambda: os.statvfs(HOME))
        groups = {}
        for p in procs.values():
            group = groups.setdefault(clean(p["comm"], 60), [0.0, 0])
            group[0] += p["cpu"]
            group[1] += p["rss"]
        order = sorted(groups.items(), key=lambda g: (-g[1][0], -g[1][1]) if measured else (-g[1][1], g[0]))

        def used(total, free):
            return guard(lambda: mem[total] - mem[free])

        return {"cpu_pct": guard(self.cpu), "cores": self.cores,
            "load": guard(lambda: [float(x) for x in read("/proc/loadavg").split()[:3]], []),
            "temp_c": guard(temperature),
            "mem_used": used("MemTotal", "MemAvailable"), "mem_total": mem.get("MemTotal"),
            "swap_used": used("SwapTotal", "SwapFree"), "swap_total": mem.get("SwapTotal"),
            "disk_used": disk and (disk.f_blocks - disk.f_bfree) * disk.f_frsize,
            "disk_total": disk and disk.f_blocks * disk.f_frsize, "fans_rpm": guard(fans, []),
            "battery": guard(battery), "net": guard(self.net),
            "top": [{"name": n, "cpu_pct": round(c, 1), "rss": r} for n, (c, r) in order[:5]]}


# ---------------------------------------------------------------- T3 Code

# Latest run of every thread that is not deleted.
RUNS = """
select t.thread_id id, t.title title, p.title project, json_extract(t.payload_json,'$.branch') branch,
  r.run_id run_id, r.status status, r.requested_at requested_at, r.completed_at completed_at,
  r.provider provider, r.provider_instance_id instance,
  json_extract(r.payload_json,'$.startedAt') started_at,
  json_extract(r.payload_json,'$.modelSelection.model') model,
  json_extract(r.payload_json,'$.modelSelection.options') options
from orchestration_v2_projection_threads t
join orchestration_v2_projection_runs r on r.thread_id = t.thread_id and r.ordinal =
  (select max(ordinal) from orchestration_v2_projection_runs x where x.thread_id = t.thread_id)
left join projection_projects p on p.project_id = t.project_id
where t.deleted_at is null
"""


def effort_of(options):
    for option in guard(lambda: json.loads(options), []) or []:
        if isinstance(option, dict) and option.get("id") in ("effort", "reasoningEffort"):
            return clean(option.get("value"), 30) or None
    return None


def note_of(db, run_id):
    rows = db.execute(
        "select substr(json_extract(payload_json,'$.text'),1,4000) from orchestration_v2_projection_messages"
        " where run_id=? and role='assistant' order by created_at desc limit 5", (run_id,))
    for (text,) in rows:
        for line in str(text or "").splitlines():
            if clean(line):
                return clean(line, 160)
    return None


def thread_fields(row):
    return {"id": clean(row["id"], 200), "title": clean(row["title"], 120),
            "project": clean(row["project"], 60), "provider": provider_id(row["provider"], row["instance"]),
            "model": clean(row["model"], 60)}


def t3_query(db):
    now = time.time()
    latest = db.execute(RUNS).fetchall()
    waiting = {r[0] for r in db.execute(
        "select thread_id from orchestration_v2_projection_runtime_requests where status='pending'")}
    subagents = dict(db.execute("select thread_id, count(*) from orchestration_v2_projection_subagents"
        " where status='running' group by thread_id").fetchall())

    def started(row):
        return to_ms(row["started_at"] or row["requested_at"])

    def finished(row):
        return to_ms(row["completed_at"] or row["requested_at"])

    running = sorted((r for r in latest if r["status"] in ACTIVE), key=started, reverse=True)[:12]
    done = sorted((r for r in latest if r["status"] not in ACTIVE), key=finished, reverse=True)[:12]
    active = [thread_fields(r) | {
        "effort": effort_of(r["options"]), "status": r["status"], "waiting": r["id"] in waiting,
        "started_ms": started(r), "branch": clean(r["branch"]) or None,
        "subagents": subagents.get(r["id"], 0), "note": note_of(db, r["run_id"])} for r in running]
    recent = [thread_fields(r) | {"status": clean(r["status"], 30), "completed_ms": finished(r),
        "duration_s": max(0, round((finished(r) - started(r)) / 1000))} for r in done]

    local = time.localtime(now)
    midnight = time.mktime((local.tm_year, local.tm_mon, local.tm_mday, 0, 0, 0, 0, 0, -1))
    this_hour = int(now) - (local.tm_min * 60 + local.tm_sec)
    since = min(midnight, this_hour - 23 * 3600)
    hours, runs_today, threads_today = [0] * 24, 0, set()
    for thread_id, requested in db.execute(
            "select r.thread_id, r.requested_at from orchestration_v2_projection_runs r"
            " join orchestration_v2_projection_threads t on t.thread_id = r.thread_id"
            " where t.deleted_at is null and r.requested_at >= ?", (to_iso(since),)):
        at = to_ms(requested) / 1000
        if at >= midnight:
            runs_today += 1
            threads_today.add(thread_id)
        slot = 23 + int((at - this_hour) // 3600)
        if 0 <= slot <= 23:
            hours[slot] += 1

    scheduled = [{"title": clean(title), "next_ms": to_ms(when)} for title, when in db.execute(
        "select title, next_run_at from scheduled_tasks"
        " where enabled and next_run_at is not null order by next_run_at limit 5")]
    return {"environment": guard(environment), "active": active, "recent": recent, "today": {"runs": runs_today, "threads": len(threads_today)},
            "hours": hours, "scheduled": scheduled}


def environment():
    """The id T3 Code uses for this machine in links to its threads."""
    return clean(read(HOME / ".t3/userdata/environment-id"), 200) or None


def t3():
    path = HOME / ".t3/userdata/statev2.sqlite"
    if not path.is_file():
        return None
    db = sqlite3.connect(f"file:{quote(str(path))}?mode=ro", uri=True, timeout=0.25)
    try:
        db.row_factory = sqlite3.Row
        db.execute("begin")  # one consistent view for the whole tick
        return t3_query(db)
    finally:
        db.close()


# ---------------------------------------------------------------- Ringer and usage

def alive(pid):
    if not isinstance(pid, int) or pid <= 0:
        return False
    try:
        os.kill(pid, 0)
    except PermissionError:
        return True
    except (OSError, OverflowError):
        return False
    return True


def ringer():
    folder = HOME / ".ringer/runs"
    if not folder.is_dir():
        return None
    files = [(guard(lambda: p.stat().st_mtime, 0), p) for p in folder.glob("*.json")]
    active, last = [], None

    def one(path):
        nonlocal last
        run = json.loads(read(path))
        totals, tasks = run.get("totals") or {}, run.get("tasks") or []
        name, total = clean(run.get("run_name"), 120), len(tasks)
        count = {k: int(num(totals.get(k))) for k in ("done", "pass", "fail", "running")}
        start = guard(lambda: to_ms(run["started_at"]))
        if run.get("finished") or run.get("state") == "finished":
            if start is None:
                return
            end = start + int(num(run.get("elapsed_s")) * 1000)
            if last is None or end > last["finished_ms"]:
                last = {"name": name, "pass": count["pass"], "fail": count["fail"],
                        "total": total, "finished_ms": end}
        elif alive(run.get("pid")):
            active.append({"name": name, "done": count["done"], "total": total, "pass": count["pass"],
                           "fail": count["fail"], "running": count["running"], "started_ms": start})

    for _, path in sorted(files, reverse=True)[:12]:
        guard(lambda: one(path))
    active.sort(key=lambda r: r["started_ms"] or 0, reverse=True)
    return {"active": active, "last": last}


def usage_entry(path):
    data = json.loads(read(path))
    ident = clean(data.get("id"), 30)
    ident = {"agy": "gemini", "antigravity": "gemini", "claudeAgent": "claude"}.get(ident, ident)
    days = [int(num(d.get("messageCount"))) for d in (data.get("recentDays") or [])[-7:]]
    days = [0] * (7 - len(days)) + days
    limits = []
    for limit in data.get("limits") or []:
        percent = limit.get("percent")
        if isinstance(percent, (int, float)) and percent >= 0:
            limits.append({"label": clean(limit.get("label"), 60), "pct": round(min(100.0, percent * 100), 1),
                           "resets_ms": guard(lambda: to_ms(limit.get("resetsAt")))})
    if not ident or not (limits or any(d > 0 for d in days)):
        return None
    return {"id": ident, "name": clean(data.get("name") or ident, 60), "tier": clean(data.get("tierLabel"), 40),
            "today_tokens": int(num(data.get("todayTotalTokens"))),
            "today_prompts": int(num(data.get("todayPrompts"))),
            "days": days, "limits": limits, "stale": bool(data.get("limitsStale"))}


def usage():
    paths = sorted((HOME / ".local/state/omarchy/agents/usage").glob("*.json"))
    entries = [e for e in (guard(lambda: usage_entry(p)) for p in paths) if e]
    order = ["claude", "codex", "gemini", "grok"]
    return sorted(entries, key=lambda e: (order.index(e["id"]) if e["id"] in order else len(order),
                                          e["name"].lower()))


# ---------------------------------------------------------------- output

class Collector:
    def __init__(self):
        self.machine = Machine()
        self.name = guard(lambda: clean(os.uname().nodename, 60))
        self.kernel = guard(lambda: clean(os.uname().release, 60))

    def snapshot(self):
        uptime = guard(lambda: float(read("/proc/uptime").split()[0]), 0.0)
        procs = guard(scan_processes, {})
        measured = guard(lambda: self.machine.rates(procs, uptime), False)
        return {"schema": 1, "ts": int(time.time() * 1000),
            "host": {"name": self.name, "kernel": self.kernel, "uptime_s": int(uptime)},
            "machine": guard(lambda: self.machine.snapshot(procs, measured)), "t3": guard(t3),
            "agents": guard(lambda: agents(procs, uptime), []), "ringer": guard(ringer), "usage": guard(usage, [])}


def emit(snapshot):
    data = (json.dumps(snapshot, separators=(",", ":")) + "\n").encode()
    while data:
        data = data[os.write(1, data):]


def pause(seconds, parent, watcher):
    """Sleep; False once the reader has closed the pipe or the parent has died."""
    end = time.monotonic() + seconds
    while True:
        left = end - time.monotonic()
        # With an empty event mask, poll reports only errors: the reader is gone.
        if watcher.poll(max(0, min(left, 0.5)) * 1000) or os.getppid() != parent:
            return False
        if left <= 0.5:
            return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--once", action="store_true", help="print one snapshot and exit")
    parser.add_argument("--interval", type=float, default=4, metavar="N", help="seconds between lines")
    args = parser.parse_args()
    parent = os.getppid()
    try:
        collector = Collector()
        watcher = select.poll()
        watcher.register(1, 0)
        while True:
            began = time.monotonic()
            emit(collector.snapshot())
            if args.once:
                break
            spare = max(0.1, args.interval - (time.monotonic() - began))
            if not pause(spare, parent, watcher):
                break
    except (OSError, KeyboardInterrupt):
        pass  # the reader has gone, or we were interrupted: leave quietly


if __name__ == "__main__":
    sys.exit(main())
