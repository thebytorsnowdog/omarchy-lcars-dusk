#!/usr/bin/env python3
"""Behavioural check for collector.py: tests/check_collector.py <collector.py>"""
import json, os, shutil, sqlite3, subprocess, sys, tempfile, time
from datetime import datetime, timezone
from pathlib import Path

COLLECTOR = Path(sys.argv[1]).resolve()
if not COLLECTOR.exists():
    sys.exit(f"collector missing: {COLLECTOR}")
bad = []
def ok(cond, msg):
    if not cond: bad.append(msg)
def iso(ms): return datetime.fromtimestamp(ms / 1000, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.") + f"{ms%1000:03d}Z"
def run(home, *args, timeout=20):
    env = {k: v for k, v in os.environ.items() if not k.startswith("XDG_")} | {"HOME": str(home)}
    p = subprocess.run([sys.executable, str(COLLECTOR), "--once", *args], env=env, capture_output=True, text=True, timeout=timeout)
    if p.returncode or p.stderr.strip(): bad.append(f"exit {p.returncode}, stderr: {p.stderr[-800:]}")
    lines = p.stdout.strip().splitlines()
    if len(lines) != 1: sys.exit("\n".join(bad + [f"--once must print one line, got {len(lines)}"]))
    return json.loads(lines[0])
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

tmp = Path(tempfile.mkdtemp())
try:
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
