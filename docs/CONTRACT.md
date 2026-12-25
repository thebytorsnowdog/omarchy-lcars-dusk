# LCARS Desk data contract

`collector.py` prints one snapshot per line as compact JSON. `DeskView.qml` draws it.

- Every top-level key is always present. A source that is missing, broken or empty gives `null` (scalars and objects) or `[]` (lists). It never removes a key and never stops the other sources.
- Times ending `_ms` are integer epoch milliseconds. Durations ending `_s` are seconds. Percentages ending `_pct` are 0 to 100. Sizes are bytes.
- Strings are plain text: control characters and newlines collapsed to one space, trimmed, and cut to the stated length with a trailing `…`.
- Provider ids are normalised: `claude`, `codex`, `gemini`, `grok`, `cursor`, `opencode`, `other`. (`claudeAgent` becomes `claude`; `antigravity` and `agy` become `gemini`.)

```jsonc
{
  "schema": 1,
  "ts": 1798140000000,
  "host": { "name": "enterprise", "kernel": "7.3.0-1", "uptime_s": 5400 },
  "machine": {
    "cpu_pct": 23.4,          // null on the first sample
    "cores": 18,
    "load": [1.2, 1.1, 0.9],
    "temp_c": 57.4,           // SoC/CPU, null if unknown
    "mem_used": 0, "mem_total": 0,
    "swap_used": 0, "swap_total": 0,
    "disk_used": 0, "disk_total": 0,       // filesystem of $HOME
    "fans_rpm": [1800, 1790],
    "battery": { "pct": 88, "status": "Charging" },          // or null
    "net": { "iface": "wlan0", "rx_bps": 0, "tx_bps": 0 },   // bytes per second, or null
    "top": [ { "name": "chrome", "cpu_pct": 12.1, "rss": 0 } ]   // up to 5, grouped by process name
  },
  "t3": {                      // null when T3 Code's database is not there
    "environment": "id",       // this machine in t3code:// thread links, null if unknown
    "active": [ {              // newest started first, up to 12
      "id": "thread id", "title": "max 120", "project": "max 60",
      "provider": "claude", "model": "claude-opus-5-6", "effort": "high",
      "status": "running",     // queued | preparing | starting | running | waiting
      "waiting": false,        // true when a runtime request is pending: it needs the owner
      "started_ms": 0,
      "branch": "main",        // or null
      "subagents": 0,          // running subagents
      "note": "max 160"        // first line of the latest assistant message of this run, or null
    } ],
    "recent": [ {              // latest finished run per thread, newest first, up to 12, active threads excluded
      "id": "", "title": "", "project": "", "provider": "", "model": "",
      "status": "completed", "completed_ms": 0, "duration_s": 0
    } ],
    "today": { "runs": 0, "threads": 0 },      // since local midnight
    "hours": [0],              // 24 ints: runs requested per hour, oldest first, last = current hour
    "scheduled": [ { "title": "max 120", "next_ms": 0 } ]    // enabled with a next run, soonest first, up to 5
  },
  "agents": [ {                // top-level coding-agent processes on this machine
    "provider": "claude",
    "host": "T3 Code",         // T3 Code | Herdr | Ringer | Terminal | Background
    "thread": "thread id",     // T3 Code agents only, null when unknown
    "project": "basename of cwd, or null",
    "pid": 0, "uptime_s": 0, "cpu_pct": 0.0, "rss": 0       // cpu and rss sum the process tree
  } ],
  "ringer": {                  // null when ~/.ringer/runs is not there
    "active": [ { "name": "", "done": 0, "total": 0, "pass": 0, "fail": 0, "running": 0, "started_ms": 0 } ],
    "last": { "name": "", "pass": 0, "fail": 0, "total": 0, "finished_ms": 0 }    // or null
  },
  "usage": [ {                 // providers with limits, or tokens in the last 7 days (max of Omarchy and T3 Code turn usage)
    "id": "claude", "name": "Claude", "tier": "Pro",
    "today_tokens": 0, "today_prompts": 0,
    "days": [0,0,0,0,0,0,0],   // tokens per day, oldest first, last = today
    "limits": [ { "label": "Session (5-hour)", "pct": 8.0, "resets_ms": 0 } ],
    "stale": false
  } ]
}
```
