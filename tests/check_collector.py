#!/usr/bin/env python3
"""Behavioural check for collector.py: tests/check_collector.py <collector.py>"""
import json, os, runpy, shutil, sqlite3, subprocess, sys, tempfile, time
from datetime import datetime, timezone
from pathlib import Path
from unittest.mock import patch

COLLECTOR = Path(sys.argv[1]).resolve()
if not COLLECTOR.exists():
    sys.exit(f"collector missing: {COLLECTOR}")
collector = runpy.run_path(str(COLLECTOR))
bad = []
def ok(cond, msg):
    if not cond: bad.append(msg)
def invalid_constant(token):
    raise AssertionError(f"non-finite JSON token: {token}")
def iso(ms): return datetime.fromtimestamp(ms / 1000, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.") + f"{ms%1000:03d}Z"
def run(home, *args, timeout=20):
    env = {k: v for k, v in os.environ.items() if not k.startswith("XDG_")} | {"HOME": str(home)}
    p = subprocess.run([sys.executable, str(COLLECTOR), "--once", *args], env=env, capture_output=True, text=True, timeout=timeout)
    if p.returncode or p.stderr.strip(): bad.append(f"exit {p.returncode}, stderr: {p.stderr[-800:]}")
    lines = p.stdout.strip().splitlines()
    if len(lines) != 1: sys.exit("\n".join(bad + [f"--once must print one line, got {len(lines)}"]))
    return json.loads(lines[0], parse_constant=invalid_constant)
KEYS = ["schema", "ts", "host", "machine", "t3", "agents", "ringer", "usage"]
MACHINE = ["cpu_pct","cores","load","temp_c","mem_used","mem_total","swap_used","swap_total","disk_used","disk_total","fans_rpm","battery","net","top"]
def shape(s, who):
    ok(sorted(s) == sorted(KEYS), f"{who}: top-level keys {sorted(s)}")
    ok(sorted(s["machine"]) == sorted(MACHINE), f"{who}: machine keys {sorted(s['machine'])}")
    ok(s["machine"]["mem_total"] > 1 << 28 and 0 < s["machine"]["mem_used"] < s["machine"]["mem_total"], f"{who}: memory")
    for a in s["agents"]:
        ok(sorted(a) == sorted(["provider","host","thread","project","pid","uptime_s","cpu_pct","rss"]), f"{who}: agent keys {sorted(a)}")
        ok(a["thread"] is None or a["host"] == "T3 Code", f"{who}: thread on a {a['host']} agent")
        ok(a["host"] in ("T3 Code","Herdr","Ringer","Terminal","Background"), f"{who}: agent host {a['host']}")

def check_reads(tmp):
    path = tmp / "environ"
    path.write_bytes(b"abc\xff")
    for reader in (collector["read"], collector["read_regular"]):
        ok(reader(path, 4) == "abc\ufffd", f"{reader.__name__}: exact byte limit and replacement decoding")
        try:
            reader(path, 3)
        except ValueError:
            pass
        else:
            bad.append(f"{reader.__name__}: accepted an extra byte")

    real_open, real_read = os.open, os.read
    def open_environ(name, flags):
        ok(name == "/proc/42/environ" and flags & os.O_NONBLOCK, "environ path or open flags")
        return real_open(path, flags)
    for offset in (4090, 4077):
        # Split the variable name, then its value, across a page boundary.
        prefix = b"OTHER=T3CODE_THREAD_ID=fake\0PAD="
        path.write_bytes(prefix.ljust(offset - 1, b"x") + b"\0T3CODE_THREAD_ID=thread-42\0NEXT=private\0")
        with patch.object(os, "open", open_environ), patch.object(os, "read", wraps=real_read) as reads:
            ok(collector["thread_of"](42) == "thread-42", f"thread id split at offset {offset}")
            ok([call.args[1] for call in reads.call_args_list] == [4096, 4096], "expected two 4 KiB reads")
    path.write_bytes(b"X=" + b"x" * (262144 - 3) + b"\0T3CODE_THREAD_ID=too-late\0")
    with patch.object(os, "open", open_environ), patch.object(os, "read", wraps=real_read) as reads:
        ok(collector["thread_of"](42) is None, "thread beyond environment cap")
        ok(sum(call.args[1] for call in reads.call_args_list) == 262144, "environ byte budget")


def check_temperature(tmp):
    devices = [("unrelated", "99999"), ("zenpower", "95000"), ("coretemp", "51000"),
               ("coretemp", "63000"), ("macsmc_soc_die", "invalid")]
    for i, (name, value) in enumerate(devices):
        hwmon = tmp / "sys/class/hwmon" / f"hwmon{i}"
        hwmon.mkdir(parents=True)
        (hwmon / "name").write_text(name)
        (hwmon / "temp1_input").write_text(value)
    reads = []
    def track(path):
        reads.append(path)
        return collector["read"](path)
    temperature = collector["temperature"]
    with patch.dict(temperature.__globals__, Path=lambda path: tmp / path.lstrip("/"), read=track):
        ok(temperature() == 63.0, "temperature: take the hottest reading in the first valid group")
    ok([p.name for p in reads[:len(devices)]] == ["name"] * len(devices), "temperature: discover names first")
    inputs = [p.parent.name for p in reads if p.name == "temp1_input"]
    ok(inputs[:1] == ["hwmon4"] and sorted(inputs[1:]) == ["hwmon2", "hwmon3"],
       f"temperature: unexpected sensor reads {inputs}")


def check_inputs(tmp, rr, usage, environment, expected):
    run_data = json.dumps(dict(run_name="outside", pid=os.getpid(), state="running"))
    usage_data = json.dumps(dict(id="outside", recentDays=[dict(messageCount=1)]))
    files = [(rr / "unsafe.json", run_data, 1048576), (usage / "unsafe.json", usage_data, 262144),
             (environment, "outside", 4096)]
    environment.unlink()
    for kind in ("FIFO", "symlink", "oversized"):
        for path, data, limit in files:
            if kind == "FIFO":
                os.mkfifo(path)
            elif kind == "symlink":
                target = tmp / (path.parent.name + "-target")
                target.write_text(data)
                path.symlink_to(target)
            else:
                # Valid even if silently truncated at the byte limit.
                path.write_text(data.ljust(limit + 1))
        start = time.monotonic()
        s = run(tmp, timeout=2)
        ok(time.monotonic() - start < 2, f"{kind}: --once took at least two seconds")
        shape(s, kind)
        ok(s["ringer"] == expected["ringer"], f"{kind}: Ringer changed")
        ok(s["usage"] == expected["usage"], f"{kind}: usage changed")
        ok(s["t3"] and s["t3"]["environment"] is None and s["t3"]["active"] == expected["t3"]["active"],
           f"{kind}: environment id accepted or active threads lost")
        for path, _, _ in files:
            path.unlink()


def check_t3_usage(base):
    home = base / "t3-usage"
    d = home / ".t3/userdata"
    u = home / ".local/state/omarchy/agents/usage"
    d.mkdir(parents=True)
    u.mkdir(parents=True)
    now_s = time.time()
    now_ms = int(now_s * 1000)
    two_days_ms = int((now_s - 2 * 86400) * 1000)
    db = d / "statev2.sqlite"
    c = sqlite3.connect(db)
    c.executescript((Path(__file__).parent / "t3-schema.sql").read_text())

    def ins(t, **kw):
        c.execute(f"insert into {t} ({','.join(kw)}) values ({','.join('?'*len(kw))})", list(kw.values()))

    ins("projection_projects", project_id="p", title="Coding", workspace_root="/x", scripts_json="[]",
        created_at=iso(now_ms), updated_at=iso(now_ms))
    for pid, prov, inst in (("th-g", "antigravity", "antigravity"),
                            ("th-c", "claudeAgent", "claudeAgent"),
                            ("th-x", "codex", "codex")):
        ins("orchestration_v2_projection_provider_threads", provider_thread_id=pid, thread_id="t",
            owner_node_id="n", provider=prov, provider_session_id="s", status="idle",
            updated_at=iso(now_ms), payload_json="{}", driver=prov, provider_instance_id=inst)

    def turn(tid, pth, ord_, at_ms, payload):
        ins("orchestration_v2_projection_provider_turns", provider_turn_id=tid, thread_id="t",
            provider_thread_id=pth, node_id="n", ordinal=ord_, status="completed",
            started_at=iso(at_ms), completed_at=iso(at_ms),
            payload_json=payload if isinstance(payload, str) else json.dumps(payload))

    # 1. Gemini turns (today + 2 days ago); inputTokens already includes cachedInputTokens.
    turn("g1", "th-g", 1, now_ms, {"turnTokenUsage": {"inputTokens": 1000, "cachedInputTokens": 800, "outputTokens": 250, "reasoningTokens": 50}})
    turn("g2", "th-g", 2, now_ms, {"turnTokenUsage": {"inputTokens": 500, "outputTokens": 50}})
    turn("g3", "th-g", 3, two_days_ms, {"turnTokenUsage": {"inputTokens": 3000, "outputTokens": 400}})
    # 2. Claude turns with smaller counts than Omarchy JSON (must not double-count).
    turn("c1", "th-c", 1, now_ms, {"turnTokenUsage": {"inputTokens": 100, "outputTokens": 50}})
    # 3. Codex turns without Omarchy JSON (synthesized entry first).
    turn("x1", "th-x", 1, now_ms, {"turnTokenUsage": {"inputTokens": 700, "outputTokens": 300}})
    # 4. Bad payloads: malformed JSON, oversized payload, negative/bool/string non-finite counts.
    turn("b1", "th-g", 4, now_ms, "{not json")
    turn("b2", "th-g", 5, now_ms, json.dumps({"turnTokenUsage": {"inputTokens": 999999, "outputTokens": 1}, "pad": "x" * 1048576}))
    turn("b3", "th-g", 6, now_ms, {"turnTokenUsage": {"inputTokens": -500, "outputTokens": True}})
    turn("b4", "th-g", 7, now_ms, {"turnTokenUsage": {"inputTokens": "NaN", "outputTokens": "Infinity"}})
    turn("b5", "th-g", 8, now_ms, '{"turnTokenUsage":{"inputTokens":1e999,"outputTokens":0}}')
    c.commit()

    agy_json = dict(id="agy", name="Gemini", tierLabel="Pro", todayTotalTokens=0, todayPrompts=0,
                    limitsStale=False, recentDays=[{"date": str(i), "messageCount": 0} for i in range(7)],
                    limits=[dict(label="Weekly (7-day)", percent=0.1, resetsAt=iso(now_ms + 3600000))])
    claude_json = dict(id="claude", name="Claude", tierLabel="Pro", todayTotalTokens=5000, todayPrompts=9,
                       limitsStale=False, recentDays=[{"date": str(i), "messageCount": 0} for i in range(6)] + [{"date": "today", "messageCount": 5000}],
                       limits=[dict(label="Weekly (7-day)", percent=0.2, resetsAt=iso(now_ms + 3600000))])
    (u / "agy.json").write_text(json.dumps(agy_json))
    (u / "claude.json").write_text(json.dumps(claude_json))

    s = run(home); shape(s, "t3-usage")
    us = {x["id"]: x for x in s["usage"]}
    ok(set(us) == {"claude", "codex", "gemini"}, f"t3-usage ids: {set(us)}")
    if "gemini" in us:
        g = us["gemini"]
        ok(g["today_tokens"] == 1800 and g["today_prompts"] == 2, f"gemini today: {g}")
        ok(g["days"][6] == 1800 and g["days"][4] == 3400, f"gemini days: {g['days']}")
        ok(g["tier"] == "Pro" and len(g["limits"]) == 1, f"gemini kept Omarchy metadata: {g}")
    if "claude" in us:
        cl = us["claude"]
        ok(cl["today_tokens"] == 5000 and cl["today_prompts"] == 9 and cl["days"][6] == 5000, f"claude max (no double count): {cl}")
    if "codex" in us:
        cx = us["codex"]
        ok(cx["name"] == "Codex" and cx["limits"] == [] and cx["today_tokens"] == 1000 and cx["today_prompts"] == 1 and cx["days"][6] == 1000,
           f"codex synthesized: {cx}")

    # Now add codex.json with higher system-agent tokens: must keep Omarchy total.
    codex_json = dict(id="codex", name="Codex", tierLabel="Pro", todayTotalTokens=4000, todayPrompts=3,
                      limitsStale=False, recentDays=[{"date": str(i), "messageCount": 0} for i in range(6)] + [{"date": "today", "messageCount": 4000}],
                      limits=[dict(label="Weekly (7-day)", percent=0.15, resetsAt=iso(now_ms + 3600000))])
    (u / "codex.json").write_text(json.dumps(codex_json))
    s2 = run(home); shape(s2, "t3-usage-codex-omarchy")
    cx2 = next((x for x in s2["usage"] if x["id"] == "codex"), None)
    ok(cx2 and cx2["today_tokens"] == 4000 and cx2["today_prompts"] == 3 and cx2["days"][6] == 4000 and len(cx2["limits"]) == 1,
       f"codex kept higher Omarchy total: {cx2}")

    # 5. Missing provider_turns table must not break t3 or usage.
    c.execute("drop table orchestration_v2_projection_provider_turns")
    c.commit()
    c.close()
    s3 = run(home); shape(s3, "t3-usage-missing-table")
    ok(s3["t3"] is not None and len(s3["usage"]) == 3, f"missing provider_turns broke snapshot: t3={s3['t3'] is not None} usage={len(s3['usage'])}")
    g3 = next((x for x in s3["usage"] if x["id"] == "gemini"), None)
    ok(g3 and g3["today_tokens"] == 0, f"missing table gemini should fall back to Omarchy: {g3}")


tmp = Path(tempfile.mkdtemp())
try:
    check_reads(tmp)
    check_temperature(tmp)
    check_t3_usage(tmp)
    # 1. An empty home.
    s = run(tmp); shape(s, "empty home")
    ok(s["t3"] is None and s["ringer"] is None and s["usage"] == [], f"empty home: {s['t3']} {s['ringer']} {s['usage']}")

    # 2. A seeded home.
    now = int(time.time() * 1000); M = 60000
    d = tmp / ".t3/userdata"; d.mkdir(parents=True); db = d / "statev2.sqlite"
    c = sqlite3.connect(db); c.execute("pragma journal_mode=wal")
    c.executescript((Path(__file__).parent / "t3-schema.sql").read_text())
    def ins(t, **kw): c.execute(f"insert into {t} ({','.join(kw)}) values ({','.join('?'*len(kw))})", list(kw.values()))
    ins("projection_projects", project_id="p", title="Coding", workspace_root="/x", scripts_json="[]", created_at=iso(now), updated_at=iso(now))
    def thread(i, title, inst="claudeAgent", deleted=None, rel=None):
        ins("orchestration_v2_projection_threads", thread_id=i, project_id="p", title=title, default_provider=inst, runtime_mode="x", interaction_mode="x", created_at=iso(now-9*M), updated_at=iso(now), deleted_at=deleted,
            payload_json=json.dumps({"title": title, "branch": "main", "lineage": {"parentThreadId": "a" if rel else None, "relationshipToParent": rel}}), provider_instance_id=inst)
    def runrow(i, th, n, status, start, end=None, inst="claudeAgent", model="claude-opus-5-6"):
        ins("orchestration_v2_projection_runs", run_id=i, thread_id=th, ordinal=n, provider=inst, status=status, requested_at=iso(start), completed_at=iso(end) if end else None, provider_instance_id=inst,
            payload_json=json.dumps({"id": i, "status": status, "startedAt": iso(start), "completedAt": iso(end) if end else None, "modelSelection": {"instanceId": inst, "model": model, "options": [{"id": "effort", "value": "high"}]}}))
    thread("a", "Alpha\n  <b>bold</b>\x07 " + "x"*200); runrow("a1","a",1,"completed",now-60*M,now-50*M); runrow("a2","a",2,"running",now-5*M)
    thread("b", "Beta", "antigravity"); runrow("b1","b",1,"running",now-2*M,inst="antigravity",model="gemini-4-neon")
    thread("c", "Gamma", "codex"); runrow("c1","c",1,"completed",now-30*M,now-20*M,inst="codex",model="gpt"); runrow("c2","c",2,"interrupted",now-15*M,now-10*M,inst="codex",model="gpt")
    thread("z", "Deleted", deleted=iso(now)); runrow("z1","z",1,"running",now-M)
    ins("orchestration_v2_projection_runtime_requests", runtime_request_id="q", thread_id="b", node_id="n", kind="x", status="pending", created_at=iso(now), payload_json="{}")
    ins("orchestration_v2_projection_subagents", subagent_id="s", thread_id="a", parent_node_id="n", provider="x", origin="x", status="running", updated_at=iso(now), payload_json="{}", run_id="a2")
    for k, (r, txt, run_id) in enumerate([("user","secret prompt","a2"),("assistant","older","a2"),("assistant","\n\nNewest line\nsecond line","a2"),("assistant","from the previous run","a1")]):
        ins("orchestration_v2_projection_messages", message_id=f"m{k}", thread_id="a", run_id=run_id, role=r, streaming=0, created_at=iso(now-4*M+k*1000 if run_id=="a2" else now-55*M), updated_at=iso(now), payload_json=json.dumps({"text": txt}))
    def task(i, en, nxt): ins("scheduled_tasks", task_id=i, title=i, prompt="p", enabled=en, schedule_json="{}", project_id="p", workspace_strategy_json="{}", model_selection_json="{}", runtime_mode="x", interaction_mode="x", created_by="u", creation_source="w", created_at=iso(now), updated_at=iso(now), next_run_at=nxt, last_run_status="never", run_count=0)
    task("later",1,iso(now+90*M)); task("sooner",1,iso(now+30*M)); task("off",0,iso(now+M)); task("none",1,None)
    (d / "environment-id").write_text("env-1\n")
    c.commit()   # left open on purpose: the collector must read beside a live writer
    rr = tmp/".ringer/runs"; rr.mkdir(parents=True)
    iso_now = lambda ms: datetime.fromtimestamp(ms/1000, timezone.utc).isoformat()
    base = dict(started_at=iso_now(now-9*M), elapsed_s=60.0)
    (rr/"live.json").write_text(json.dumps(base|dict(run_name="live",state="running",finished=False,pid=os.getpid(),tasks=[{"status":"pass"},{"status":"running"}],totals=dict(done=1,**{"pass":1},fail=0,running=1))))
    (rr/"dead.json").write_text(json.dumps(base|dict(run_name="dead",state="running",finished=False,pid=2**22-3,tasks=[{}],totals=dict(done=0,**{"pass":0},fail=0,running=1))))
    (rr/"done.json").write_text(json.dumps(base|dict(run_name="done",state="finished",finished=True,pid=1,tasks=[{},{}],totals=dict(done=2,**{"pass":1},fail=1,running=0))))
    (rr/"junk.json").write_text("{nope")
    u = tmp/".local/state/omarchy/agents/usage"; u.mkdir(parents=True)
    use = dict(accountName="secret-person@example.com",tierLabel="Pro",todayTotalTokens=7,todayPrompts=2,limitsStale=False,recentDays=[{"date":str(i),"messageCount":i} for i in range(7)],limits=[dict(label="Weekly",percent=0.39,resetsAt="2026-12-28T22:54:45.214000+00:00")])
    (u/"agy.json").write_text(json.dumps(use|dict(id="agy",name="Antigravity"))); (u/"claude.json").write_text(json.dumps(use|dict(id="claude",name="Claude")))
    (u/"kimi.json").write_text(json.dumps(use|dict(id="kimi",name="Kimi",limits=[],todayTotalTokens=0,recentDays=[]))); (u/"bad.json").write_text("[")
    before = {p.name for p in d.iterdir()}
    raw = run(tmp); shape(raw, "seeded"); t = raw["t3"]
    text = json.dumps(raw)
    ok("secret-person" not in text, "the account email leaked into the snapshot"); ok("secret prompt" not in text, "a user prompt leaked into the snapshot")
    ok(t["environment"] == "env-1", f"environment {t['environment']!r}")
    ids = [x["id"] for x in t["active"]]; ok(ids == ["b","a"], f"active should be b then a (newest first, deleted hidden): {ids}")
    if ids == ["b","a"]:
        b, a = t["active"]
        ok(a["title"].startswith("Alpha <b>bold</b> xxx") and len(a["title"]) == 120 and a["title"].endswith("…"), f"title cleaning: {a['title']!r}")
        ok(b["waiting"] is True and a["waiting"] is False, "waiting flags"); ok(b["provider"] == "gemini" and a["provider"] == "claude", "provider names")
        ok(a["model"] == "claude-opus-5-6" and a["effort"] == "high" and a["branch"] == "main" and a["project"] == "Coding", f"thread fields {a}")
        ok(a["subagents"] == 1 and b["subagents"] == 0, "subagents"); ok(a["note"] == "Newest line", f"note {a['note']!r}"); ok(b["note"] is None, "note without messages is null")
        ok(abs(a["started_ms"] - (now-5*M)) < 1500, "started_ms")
    ok([x["id"] for x in t["recent"]] == ["c"], f"recent excludes active threads: {t['recent']}")
    if t["recent"]: ok(t["recent"][0]["status"] == "interrupted" and t["recent"][0]["duration_s"] == 300, f"recent uses the latest run: {t['recent'][0]}")
    ok(len(t["hours"]) == 24 and sum(t["hours"]) == 5, f"hours {t['hours']}")
    ok([x["title"] for x in t["scheduled"]] == ["sooner","later"], f"scheduled {t['scheduled']}")
    r = raw["ringer"]; ok([x["name"] for x in r["active"]] == ["live"], f"ringer active {r['active']}")
    if r["active"]: ok((r["active"][0]["done"], r["active"][0]["total"], r["active"][0]["running"]) == (1,2,1), f"ringer counts {r['active'][0]}")
    ok(r["last"] and r["last"]["name"] == "done" and r["last"]["fail"] == 1 and r["last"]["total"] == 2, f"ringer last {r['last']}")
    us = {x["id"]: x for x in raw["usage"]}; ok(set(us) == {"claude","gemini"}, f"usage ids {set(us)}")
    if "gemini" in us:
        ok(us["gemini"]["limits"][0]["pct"] == 39.0, f"pct {us['gemini']['limits']}"); ok(us["gemini"]["days"] == list(range(7)), "days"); ok(us["gemini"]["limits"][0]["resets_ms"] == 1798498485214, f"resets {us['gemini']['limits']}")
    ok(raw["usage"] and raw["usage"][0]["id"] == "claude", "usage order starts with claude")

    check_inputs(tmp, rr, u, d / "environment-id", raw)
    plan = [row[3] for row in c.execute("explain query plan " + collector["RUNS"])]
    ok(not any("CORRELATED SCALAR SUBQUERY" in step.upper() for step in plan), f"latest runs plan: {plan}")

    marks = "\u202e\u200b\u200d\u2066\u2067\u2068\u2069\ufeff"
    c.execute("update orchestration_v2_projection_threads set title=? where thread_id='b'", ("Be" + marks + "ta",))
    runrow("a0", "a", 2, "completed", now-5*M, now-M)  # same ordinal and request time as a2
    def message(i, run_id, text, role="assistant"):
        ins("orchestration_v2_projection_messages", message_id=f"extra{i}", thread_id=run_id[0],
            run_id=run_id, role=role, streaming=0, created_at=iso(now - M + i), updated_at=iso(now),
            payload_json=json.dumps({"text": text}))
    message(0, "b1", "old")
    message(1, "b1", "\n   \n  Ne" + marks + "west\t beta\nsecond line")
    for i in range(2, 6):
        message(i, "b1", "  \n" + marks)
    message(6, "b1", "oversized" + "x" * 1048576)
    message(7, "b1", "private prompt", "user")
    message(8, "a1", "outside the five newest")
    for i in range(9, 14):
        message(i, "a1", "\t")
    overhead = len(json.dumps({"text": ""}))
    message(14, "c2", " " * 4100 + "y" * (1048576 - overhead - 4100))
    c.commit()
    if hasattr(c, "setlimit"):
        c.setlimit(sqlite3.SQLITE_LIMIT_LENGTH, 1048576)
    queries = []
    c.set_trace_callback(queries.append)
    ok(collector["notes_of"](c, []) == {} and not queries, "empty note batch queried SQLite")
    notes = collector["notes_of"](c, ["a2", "b1", "a1", "c2"])
    c.set_trace_callback(None)
    ok(len(queries) == 1, f"expected one notes query, got {len(queries)}")
    ok(notes == {"a2": "Newest line", "b1": "Newest beta", "c2": "y"*159 + "…"}, f"batched notes: {notes}")

    nan, inf = float("nan"), float("inf")
    (rr / "numbers.json").write_text(json.dumps(base | dict(run_name="ru" + marks + "n", pid=os.getpid(),
        totals=dict(done=nan, fail=inf, running=-inf))))
    (u / "numbers.json").write_text(json.dumps(use | dict(id="test", name="Na" + marks + "me",
        todayTotalTokens=inf, todayPrompts=nan, limits=[dict(percent=inf), dict(percent=nan)])))
    checked = run(tmp)
    active = checked["t3"]["active"] if checked["t3"] else []
    ok([(a["id"], a["note"]) for a in active] == [("b", "Newest beta"), ("a", "Newest line")],
       "oversized assistant payload or tied run changed the active notes")
    ok(active and active[0]["title"] == "Beta", "format characters in thread title")
    ok(checked["t3"] and [a["id"] for a in checked["t3"]["recent"]] == ["c"], "duplicate tied run")
    numbers = next((r for r in checked["ringer"]["active"] if r["name"] == "run"), None)
    ok(numbers and numbers["done"] == numbers["fail"] == numbers["running"] == 0, "Ringer name or non-finite totals")
    entry = next((e for e in checked["usage"] if e["id"] == "test"), None)
    ok(entry and entry["name"] == "Name" and entry["today_tokens"] == entry["today_prompts"] == 0
       and not entry["limits"], "usage name or non-finite counters and limits")
    with patch.object(os, "write", return_value=100):
        try:
            collector["emit"]({"invalid": nan})
        except ValueError:
            pass
        else:
            bad.append("emit accepted NaN")

    # 3. A damaged database must not take the rest down.
    c.close(); [p.unlink() for p in d.glob("statev2.sqlite*")]; db.write_bytes(b"not a database" * 99)
    s = run(tmp); shape(s, "damaged"); ok(s["t3"] is None and s["ringer"] and s["usage"], "a damaged T3 database affected other sources")

    # 4. The real machine: quick, valid, no prompt or email.
    t0 = time.time(); s = run(Path.home()); took = time.time() - t0; shape(s, "real"); ok(took < 2.5, f"--once took {took:.1f}s on the real machine"); ok("@" not in json.dumps(s["usage"]), "email in usage")

    # 5. Streaming: lines flow, CPU appears, it stops when the reader goes away.
    p = subprocess.Popen([sys.executable, str(COLLECTOR), "--interval", "1"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    one = json.loads(p.stdout.readline()); two = json.loads(p.stdout.readline())
    ok(one["machine"]["cpu_pct"] is None, "first sample has null cpu"); ok(isinstance(two["machine"]["cpu_pct"], (int, float)) and 0 <= two["machine"]["cpu_pct"] <= 100, f"second cpu {two['machine']['cpu_pct']}")
    ok(two["machine"]["net"] is None or two["machine"]["net"]["rx_bps"] >= 0, "net rate"); p.stdout.close()
    try: p.wait(5)
    except subprocess.TimeoutExpired: p.kill(); bad.append("the stream kept running after its reader closed")
    err = p.stderr.read(); ok("Traceback" not in err, f"stream traceback: {err[-400:]}")
finally:
    shutil.rmtree(tmp, ignore_errors=True)
if bad: print("FAIL\n- " + "\n- ".join(bad)); sys.exit(1)
print("collector check passed")
