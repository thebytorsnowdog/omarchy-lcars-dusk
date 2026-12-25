import QtQuick
import qs.Commons

// LCARS Desk: draws one collector snapshot (docs/CONTRACT.md). Two frames, one
// above the other. Every panel takes this item as `ui` for its scale, colours,
// words and data.
Item {
  id: root

  property var snapshot: null
  property real now: Date.now()
  property int topInset: 0
  property int bottomInset: 0
  property var palette: defaultPalette
  property bool raised: false
  onRaisedChanged: {
    if (raised) Qt.callLater(focusFirstAction)
    // A row must lose focus before Qt removes it from tab navigation.
    else forceActiveFocus()
  }

  signal openThread(string id)
  signal openRingside()
  signal focusAgent(int pid)
  signal dismissed()

  // ------------------------------------------------------------ colour, type

  readonly property var defaultPalette: ({
    background: "#15161b",
    lighter_background: "#1e1f27",
    selection: "#4a4766",
    muted: "#878296",
    foreground: "#b4a997",
    dark_foreground: "#989083",
    light_foreground: "#c4b9a6",
    bright_foreground: "#d3c8b5",
    accent: "#bd9068",
    red: "#c47c74",
    orange: "#c4966c",
    yellow: "#b89658",
    green: "#6f9580",
    cyan: "#7f9fa9",
    blue: "#7c96b5",
    magenta: "#a096bc",
    brown: "#8a6f58",
    bright_cyan: "#9cb8c0",
    bright_blue: "#95adc9"
  })
  readonly property var colours: Object.assign({}, defaultPalette, palette || {})

  function c(key) { return Qt.color(String(colours[key])) }
  // A colour at part strength over the background, kept opaque.
  function mix(key, strength) {
    var a = c(key), b = c("background")
    return Qt.rgba(b.r + (a.r - b.r) * strength, b.g + (a.g - b.g) * strength, b.b + (a.b - b.b) * strength, 1)
  }
  function providerColor(id) {
    var keys = { claude: "orange", codex: "cyan", gemini: "blue", grok: "magenta", cursor: "green", opencode: "yellow" }
    return c(keys[id] || "dark_foreground")
  }

  FontLoader { id: antonio; source: Qt.resolvedUrl("assets/Antonio.ttf") }
  readonly property string displayFont: antonio.status === FontLoader.Ready ? antonio.name : "Antonio"
  FontLoader { id: plexRegular; source: Qt.resolvedUrl("assets/IBMPlexSansCondensed-Regular.ttf") }
  FontLoader { source: Qt.resolvedUrl("assets/IBMPlexSansCondensed-Medium.ttf") }
  FontLoader { source: Qt.resolvedUrl("assets/IBMPlexSansCondensed-SemiBold.ttf") }
  readonly property string proseFont: plexRegular.status === FontLoader.Ready ? plexRegular.name : "IBM Plex Sans Condensed"

  function focusFirstAction() {
    if (!raised) return
    var panels = [workPanel, agentsPanel, ringerPanel, logPanel]
    for (var i = 0; i < panels.length; i++) {
      var rows = panels[i].children
      for (var j = 0; j < rows.length; j++) {
        var row = rows[j]
        if (row instanceof HitRow && row.activeFocusOnTab && row.visible && row.enabled) {
          row.forceActiveFocus()
          return
        }
      }
    }
  }

  // 1 on a 1512x982 laptop, about 1.45 at 3072x1728 and 1.25 at 1350x2400.
  readonly property real scale_: Math.max(0.85, Math.min(2.4, Math.pow(Math.max(1, width * height) / (1512 * 982), 0.292)))
  function px(n) { return Math.round(n * scale_) }
  function fs(n) { return Math.max(11, Math.round(n * scale_)) }

  // ------------------------------------------------------------------- words

  function at(list, i) { return list && i >= 0 && i < list.length ? list[i] : null }
  function join(parts) { return parts.filter(function(p) { return p !== null && p !== undefined && p !== "" }).join("  ·  ") }
  function two(n) { return (n < 10 ? "0" : "") + n }

  // 18M, 2H 05M, 3D 4H
  function span(ms) {
    if (!isFinite(ms)) return ""
    var m = Math.floor(Math.max(0, ms) / 60000)
    if (m < 1) return "<1M"
    if (m < 60) return m + "M"
    if (m < 1440) return Math.floor(m / 60) + "H" + (m % 60 ? " " + two(m % 60) + "M" : "")
    return Math.floor(m / 1440) + "D" + (m % 1440 >= 60 ? " " + Math.floor(m % 1440 / 60) + "H" : "")
  }
  // 18M, 2H, 3D
  function shortSpan(ms) { return span(ms).split(" ")[0] }
  function resets(ms) {
    if (!ms) return ""
    return ms <= now ? "reset due" : "resets " + span(ms - now).toLowerCase().replace(/ 0(\dm)/, " $1")
  }
  function compact(n) {
    n = Number(n) || 0
    if (n >= 1e9) return (n / 1e9).toFixed(1) + "B"
    if (n >= 1e6) return (n / 1e6).toFixed(1) + "M"
    if (n >= 1e3) return Math.round(n / 1e3) + "K"
    return String(n)
  }
  function bytes(n, base) {
    n = Number(n) || 0
    var units = ["B", "KB", "MB", "GB", "TB"], i = 0
    while (n >= base && i < units.length - 1) { n /= base; i++ }
    return ((i >= 3 && n < 100) || (i === 2 && n < 10) ? n.toFixed(1) : Math.round(n)) + " " + units[i]
  }
  // claude-opus-5-6 is Opus 5.6; gemini-4-neon-high is Gemini 4 Neon.
  function modelName(id) {
    var words = String(id || "").replace(/^claude-/, "").replace(/\[.*\]$/, "").replace(/-20\d{6}$/, "")
      .replace(/-(minimal|low|medium|high|xhigh|max)$/, "").split(/[-_\s]+/)
    var out = []
    for (var i = 0; i < words.length; i++) {
      if (/^\d+$/.test(words[i]) && out.length && /^[\d.]+$/.test(out[out.length - 1])) out[out.length - 1] += "." + words[i]
      else if (words[i] === "gpt") out.push("GPT")
      else if (words[i]) out.push(words[i].charAt(0).toUpperCase() + words[i].slice(1))
    }
    return out.join(" ")
  }
  function threadMeta(t) {
    if (!t) return ""
    return join([t.branch, join([modelName(t.model)]) + (t.effort ? " " + t.effort : ""),
      t.subagents > 0 ? t.subagents + (t.subagents === 1 ? " subagent" : " subagents") : ""])
  }
  function outcome(status) { return status === "completed" ? "finished" : String(status || "ended") }
  function limitLabel(label) { return String(label || "limit").replace(/\s*\(.*\)\s*$/, "").toUpperCase() }
  function limitsOf(p) { return p && p.limits ? p.limits : [] }
  // A limit whose reset has passed no longer says anything about now.
  function limitCounts(l) { return !!l && !(l.resets_ms && l.resets_ms <= now) }
  function isPrimaryLimit(l) {
    var name = limitLabel(l && l.label)
    return name === "SESSION" || name === "WEEKLY" || name === "MONTHLY" || name === "DAILY"
      || name === "ROLLING" || name === "SPEND LIMIT" || name === "INCLUDED CREDITS"
      || name === "WEEKLY CREDITS" || name === "MONTHLY ALLOWANCE"
  }

  // -------------------------------------------------------------------- data

  readonly property var t3: snapshot && snapshot.t3 ? snapshot.t3 : null
  readonly property var active: {
    var list = t3 && t3.active ? t3.active : []
    return list.filter(function(t) { return t && t.waiting }).concat(list.filter(function(t) { return t && !t.waiting }))
  }
  readonly property int waitingCount: active.filter(function(t) { return t.waiting }).length
  readonly property int queuedCount: active.filter(function(t) { return !t.waiting && t.status === "queued" }).length
  readonly property int runningCount: active.length - waitingCount - queuedCount
  readonly property var recent: t3 && t3.recent ? t3.recent : []
  readonly property var agents: snapshot && snapshot.agents ? snapshot.agents : []
  // An agent goes by its thread's title when that thread is on the display.
  function threadTitle(id) {
    var all = id ? active.concat(recent) : []
    for (var i = 0; i < all.length; i++) if (all[i] && all[i].id === id) return all[i].title || ""
    return ""
  }
  readonly property var usage: snapshot && snapshot.usage ? snapshot.usage : []
  readonly property var machine: snapshot && snapshot.machine ? snapshot.machine : null
  readonly property var processes: machine && machine.top ? machine.top : []
  readonly property var ringer: snapshot && snapshot.ringer ? snapshot.ringer : null
  readonly property var ringerRuns: {
    if (!ringer) return []
    var runs = (ringer.active || []).map(function(r) { return Object.assign({ live: true }, r) })
    return ringer.last ? runs.concat([Object.assign({ live: false }, ringer.last)]) : runs
  }
  readonly property int ringerLive: ringer && ringer.active ? ringer.active.length : 0
  readonly property int capacityPct: {
    var sum = 0, count = 0
    usage.forEach(function(p) {
      var active = root.limitsOf(p).filter(function(l) { return root.limitCounts(l) })
      if (!active.length) return
      var primary = active.filter(function(l) { return root.isPrimaryLimit(l) })
      var pool = primary.length ? primary : active
      var used = 0
      pool.forEach(function(l) { used = Math.max(used, Math.max(0, Math.min(100, Number(l.pct) || 0))) })
      sum += 100 - used
      count++
    })
    return count > 0 ? Math.round(sum / count) : -1
  }
  readonly property real tokensToday: usage.reduce(function(sum, p) { return sum + (Number(p.today_tokens) || 0) }, 0)
  readonly property real agentMemory: agents.reduce(function(sum, a) { return sum + (Number(a.rss) || 0) }, 0)
  readonly property var nextRun: t3 && t3.scheduled ? at(t3.scheduled, 0) : null
  readonly property real diskPct: machine && machine.disk_total ? machine.disk_used / machine.disk_total * 100 : -1

  function known(v) { return v !== null && v !== undefined }
  readonly property var machineBars: {
    var m = machine, out = []
    if (!m) return out
    if (known(m.cpu_pct)) out.push({ label: "CPU", pct: m.cpu_pct, detail: m.cores ? m.cores + " cores" : "", warn: m.cpu_pct >= 90 })
    if (m.mem_total) {
      var mem = m.mem_used / m.mem_total * 100
      out.push({ label: "MEMORY", pct: mem, detail: bytes(m.mem_used, 1024).replace(/ GB$/, "") + " / " + bytes(m.mem_total, 1024), warn: mem >= 90 })
    }
    if (m.disk_total) out.push({ label: "DISK", pct: diskPct, detail: bytes(m.disk_total - m.disk_used, 1000) + " free", warn: diskPct > 90 })
    if (m.battery && known(m.battery.pct))
      out.push({ label: "BATTERY", pct: m.battery.pct, detail: m.battery.status || "", warn: m.battery.pct <= 15 && m.battery.status === "Discharging" })
    return out
  }
  readonly property var machineFigures: {
    var m = machine, out = []
    if (!m) return out
    if (known(m.temp_c)) out.push({ label: "TEMPERATURE", value: String(Math.round(m.temp_c)), unit: "°C" })
    if (m.net) {
      var down = bytes(m.net.rx_bps, 1000).split(" "), up = bytes(m.net.tx_bps, 1000).split(" ")
      out.push({ label: "NETWORK DOWN", value: down[0], unit: down[1] + "/s" })
      out.push({ label: "NETWORK UP", value: up[0], unit: up[1] + "/s" })
    }
    if (m.fans_rpm && m.fans_rpm.length) out.push({ label: "FANS", value: m.fans_rpm.map(function(f) { return Math.round(f) }).join("  "), unit: "rpm", wide: true })
    if (m.load && m.load.length) out.push({ label: "LOAD 1, 5, 15 MIN", value: m.load.map(function(l) { return Number(l).toFixed(1) }).join("  "), unit: "", wide: true })
    return out
  }

  // The one line that says whether anything needs the owner.
  readonly property var condition: {
    if (!snapshot) return { text: "AWAITING DATA", key: "dark_foreground" }
    if (waitingCount > 0) return { text: waitingCount === 1 ? "1 THREAD NEEDS YOU" : waitingCount + " THREADS NEED YOU", key: "red" }
    if (snapshot.ts && now - snapshot.ts > 90000) return { text: "NO NEW DATA FOR " + span(now - snapshot.ts), key: "yellow" }
    if (machine && known(machine.temp_c) && machine.temp_c >= 95) return { text: "RUNNING HOT AT " + Math.round(machine.temp_c) + "°C", key: "yellow" }
    var worst = null
    usage.forEach(function(p) { root.limitsOf(p).forEach(function(l) {
      if (l.pct >= 90 && root.limitCounts(l) && (!worst || l.pct > worst.pct)) worst = { name: p.name || p.id, label: l.label, pct: l.pct }
    }) })
    if (worst) return { text: String(worst.name).toUpperCase() + " " + limitLabel(worst.label) + " LIMIT AT " + Math.round(worst.pct) + "%", key: "yellow" }
    if (diskPct > 90) return { text: "DISK " + Math.round(diskPct) + "% FULL", key: "yellow" }
    return { text: "ALL SYSTEMS NOMINAL", key: "green" }
  }

  readonly property var date: new Date(now)
  readonly property string clockText: two(date.getHours()) + ":" + two(date.getMinutes())
  readonly property string dateText: ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"][date.getDay()] + " " + date.getDate() + " "
    + ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"][date.getMonth()]
  readonly property string stardate: {
    var y = date.getFullYear()
    var day = Math.round((Date.UTC(y, date.getMonth(), date.getDate()) - Date.UTC(y, 0, 0)) / 86400000)
    return "STARDATE " + y + "." + (day < 100 ? "0" : "") + two(day)
  }
  function clockAt(ms) { var d = new Date(ms); return two(d.getHours()) + ":" + two(d.getMinutes()) }

  // ---------------------------------------------------------------- geometry

  readonly property bool portrait: height > width
  readonly property real edge: Math.max(24, px(24))
  readonly property real gap: px(5)          // between segments
  readonly property real gutter: px(16)      // between a block and its section
  readonly property real x0: edge
  readonly property real x1: width - edge
  readonly property real y0: topInset + edge
  readonly property real y1: height - bottomInset - edge

  readonly property real headBar: px(portrait ? 37 : 42)
  readonly property real midBar: px(24)
  readonly property real reach: px(36)       // how far an elbow's leg runs past its bar
  readonly property real inner: px(28)
  readonly property real sideW: px(Math.max(128, Math.min(170, width / scale_ * 0.1)))
  readonly property real spurW: px(Math.max(92, Math.min(122, width / scale_ * 0.063)))

  readonly property real upperBottom: Math.round(y0 + (y1 - y0) * (portrait ? 0.545 : 0.57))
  readonly property real lowerTop: upperBottom + px(6)

  // Content of the upper frame, and of the lower.
  readonly property real u0: y0 + headBar + reach + gap
  readonly property real u1: upperBottom - midBar - reach - gap
  readonly property real l0: lowerTop + midBar + reach + gap
  readonly property real l1: y1

  readonly property real mainX: x0 + sideW + gutter
  readonly property real mainW: x1 - mainX
  // Landscape: LIMITS stands above LOG, so the two spurs line up.
  readonly property real col3: portrait ? x0 : x1 - Math.round(mainW * (mainW / scale_ > 1600 ? 0.385 : 0.355))
  readonly property real col2: portrait ? x0 : mainX + Math.round((col3 - gutter - mainX - gutter) * 0.5) + gutter
  readonly property real legW: portrait ? sideW : spurW

  function box(x, y, w, h) { return Qt.rect(x, y, Math.max(0, w), Math.max(0, h)) }

  readonly property rect limitsBox: portrait
    ? box(mainX, u1 - limitsH, mainW, limitsH)
    : box(col3 + spurW + gutter, u0, x1 - col3 - spurW - gutter, u1 - u0)
  readonly property real limitsH: {
    var h = 0
    usage.forEach(function(p) { h += root.px(27 + 12 + 23 * root.limitsOf(p).length) })
    return Math.round(Math.max(px(60), Math.min((u1 - u0) * 0.46, h * 1.12)))
  }
  readonly property rect workBox: portrait
    ? box(mainX, u0, mainW, limitsBox.y - gap - sectionPad - u0)
    : box(mainX, u0, col3 - gutter - mainX, u1 - u0)
  // Extra air between stacked sections, inside the block above.
  readonly property real sectionPad: px(12)

  // Lower frame, bottom up in each column.
  readonly property real ringerH: ringerRuns.length === 0 ? 0 : Math.min(ringerRuns.length, portrait || l1 - l0 < px(300) ? 2 : 3) * px(portrait ? 42 : 44)
  readonly property real processH: processes.length === 0 ? 0 : portrait ? px(Math.ceil(processes.length / 2) * 23) : processFit > 0 ? processFit * px(23) : 0
  // Processes only get what the readings above them leave.
  readonly property real systemsMin: machineBars.length * px(27) + (machineFigures.length ? px(6) + px(46) * (machineFigures.length > 2 ? 2 : 1) : 0)
  readonly property int processFit: Math.min(processes.length, Math.floor((l1 - l0 - systemsMin - gap - sectionPad) / px(23)))
  readonly property real hoursH: t3 ? Math.round(portrait ? px(118) : Math.max(px(92), (l1 - l0) * 0.34)) : 0
  readonly property real systemsH: portrait ? Math.round(Math.ceil(machineBars.length / 2) * px(27) + px(6 + 48)) : 0
  readonly property real sharedH: l1 - l0 - systemsH - gap - sectionPad
    - (ringerH ? ringerH + gap + sectionPad : 0) - (processH ? processH + gap + sectionPad : 0) - (hoursH ? hoursH + gap + sectionPad : 0) - gap - sectionPad
  readonly property real agentsWant: px(18) + Math.max(1, agents.length) * px(30)

  readonly property rect agentsBox: portrait
    ? box(mainX, l0, mainW, Math.max(px(50), Math.min(agentsWant, sharedH * 0.5)))
    : box(mainX, l0, col2 - gutter - mainX, l1 - l0 - (ringerH ? ringerH + gap + sectionPad : 0))
  readonly property rect ringerBox: box(mainX, agentsBox.y + agentsBox.height + sectionPad + gap, agentsBox.width, ringerH)
  readonly property rect systemsBox: portrait
    ? box(mainX, (ringerH ? ringerBox.y + ringerH : agentsBox.y + agentsBox.height) + sectionPad + gap, mainW, systemsH)
    : box(col2 + spurW + gutter, l0, col3 - gutter - col2 - spurW - gutter, l1 - l0 - (processH ? processH + gap + sectionPad : 0))
  readonly property rect processBox: box(systemsBox.x, systemsBox.y + systemsBox.height + sectionPad + gap, systemsBox.width, processH)
  readonly property rect hoursBox: box(logBox.x, l1 - hoursH, logBox.width, hoursH)
  readonly property rect logBox: {
    var x = portrait ? mainX : col3 + spurW + gutter
    var y = portrait ? (processH ? processBox.y + processH : systemsBox.y + systemsBox.height) + sectionPad + gap : l0
    return box(x, y, x1 - x, l1 - (hoursH ? hoursH + gap + sectionPad : 0) - y)
  }

  // -------------------------------------------------------------- background

  Rectangle {
    anchors.fill: parent
    color: root.c("background")
    opacity: root.raised ? 1 : 0.88
    Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
  }
  MouseArea {
    anchors.fill: parent
    enabled: root.raised
    onClicked: root.dismissed()
  }

  // ------------------------------------------------------------- header bar

  Elbow {
    x: root.x0; y: root.y0
    width: root.sideW + root.inner + root.px(18); height: root.headBar + root.reach
    leg: root.sideW; bar: root.headBar; inner: root.inner
    color: root.c("accent")
  }
  Item {
    id: header
    x: root.x0 + root.sideW + root.inner + root.px(18); y: root.y0
    width: root.x1 - x; height: root.headBar
    readonly property real pad: root.px(root.portrait ? 10 : 12)
    readonly property real capSize: height / 0.86
    readonly property real capW: root.px(root.portrait ? 26 : 34)
    // The host gives way first when the bar is short.
    readonly property real spare: width - title.width - clock.width - dates.width - capW - status.width - pad * 7 - root.gap * 2

    Label {
      id: title
      ui: root
      font.pixelSize: Math.round(header.capSize)
      text: "OPERATIONS"
      color: root.c("accent")
      font.weight: Font.DemiBold
      x: header.pad; width: Math.ceil(implicitWidth); height: parent.height
    }
    Label {
      id: host
      ui: root
      font.pixelSize: Math.round(header.capSize)
      text: root.snapshot && root.snapshot.host && root.snapshot.host.name ? String(root.snapshot.host.name).toUpperCase() : ""
      color: root.c("magenta")
      visible: text !== "" && width > root.px(60)
      // Smaller before shorter.
      fontSizeMode: Text.HorizontalFit
      minimumPixelSize: Math.round(font.pixelSize * 0.6)
      x: title.x + title.width + header.pad * 1.5
      width: Math.min(Math.ceil(implicitWidth), Math.max(0, header.spare - root.px(20))); height: parent.height
    }
    Rectangle {
      id: filler
      x: (host.visible ? host.x + host.width : title.x + title.width) + header.pad
      width: status.x - root.gap - x; height: parent.height
      color: root.mix("magenta", 0.6)
    }
    Rectangle {
      id: status
      width: Math.ceil(statusText.implicitWidth) + header.pad * 2; height: parent.height
      x: dates.x - header.pad - width
      color: root.c(root.condition.key)
      Behavior on color { ColorAnimation { duration: Style.duration(180) } }
      Label {
        id: statusText
        ui: root
        size: root.portrait ? 19 : 22
        text: root.condition.text
        color: root.c("background")
        font.weight: Font.DemiBold
        horizontalAlignment: Text.AlignHCenter
        width: parent.width; height: parent.height
      }
    }
    Item {
      id: dates
      width: Math.ceil(Math.max(dayText.implicitWidth, starText.implicitWidth)); height: parent.height
      x: clock.x - header.pad - width
      Label {
        id: dayText
        ui: root; size: 16.5; text: root.dateText
        color: root.c("light_foreground")
        horizontalAlignment: Text.AlignRight
        width: parent.width; height: Math.round(parent.height * 0.5)
      }
      Label {
        id: starText
        ui: root; size: 14; text: root.stardate
        color: root.c("magenta")
        horizontalAlignment: Text.AlignRight
        y: Math.round(parent.height * 0.52); width: parent.width; height: parent.height - y
      }
    }
    Label {
      id: clock
      ui: root
      font.pixelSize: Math.round(header.capSize)
      text: root.clockText
      color: root.c("bright_foreground")
      font.weight: Font.DemiBold
      x: cap.x - header.pad - width; width: Math.ceil(implicitWidth); height: parent.height
    }
    Rectangle {
      id: cap
      width: header.capW; height: parent.height
      x: parent.width - width
      color: root.c("accent")
      topRightRadius: height / 2; bottomRightRadius: height / 2
    }
  }

  // ------------------------------------------------------------ upper frame

  // Threads by state, above the block they add up to.
  readonly property int countRows: active.length > 0 ? 3 : 0
  readonly property real countH: px(27)
  Repeater {
    model: root.countRows
    Block {
      required property int index
      readonly property int count: [root.waitingCount, root.runningCount, root.queuedCount][index]
      ui: root
      x: root.x0; y: root.u0 + index * (root.countH + root.gap)
      width: root.sideW; height: root.countH
      nameSize: 15
      name: count + " " + ["WAITING", "RUNNING", "QUEUED"][index]
      color: count === 0 ? root.c("muted") : index === 0 ? root.c("red") : index === 1 ? root.mix("accent", 0.85) : root.mix("blue", 0.85)
    }
  }
  Block {
    ui: root
    x: root.x0; y: root.u0 + root.countRows * (root.countH + root.gap)
    width: root.sideW
    height: (root.portrait ? root.limitsBox.y - root.gap : root.u1) - y
    name: "ACTIVE WORK"; nameSize: 20
    figure: root.t3 ? String(root.active.length) : ""; figureSize: 84
    hue: "accent"
  }
  Block {
    ui: root
    x: root.col3; y: root.limitsBox.y
    width: root.legW; height: root.limitsBox.height
    name: "CAPACITY"; nameSize: root.portrait ? 20 : 18
    figure: root.capacityPct >= 0 ? root.capacityPct + "%" : ""; figureSize: 46
    hue: "magenta"
  }

  WorkPanel {
    id: workPanel
    ui: root
    x: root.workBox.x; y: root.workBox.y; width: root.workBox.width; height: root.workBox.height
  }
  LimitsPanel {
    ui: root
    x: root.limitsBox.x; y: root.limitsBox.y; width: root.limitsBox.width; height: root.limitsBox.height
  }

  Elbow {
    id: upperElbow
    x: root.x0; y: root.upperBottom - height
    width: root.sideW + root.px(root.portrait ? 130 : 190); height: root.midBar + root.reach
    leg: root.sideW; bar: root.midBar; inner: root.inner; flipped: true
    color: root.c("accent")
  }
  BarRun {
    ui: root
    x: upperElbow.x + upperElbow.width + root.gap; y: root.upperBottom - height
    width: (root.portrait ? root.x1 : root.col3 - root.gap) - x; height: root.midBar
    heading: root.nextRun ? "NEXT RUN " + root.clockAt(root.nextRun.next_ms) : ""
    prose: root.nextRun ? root.nextRun.title || "" : ""
    color: root.c("brown"); endColor: root.portrait ? root.c("accent") : root.mix("blue", 0.85)
    endWidth: root.px(root.portrait ? 34 : 60); roundEnd: root.portrait
  }
  Elbow {
    id: limitsTee
    visible: !root.portrait
    x: root.col3; y: root.upperBottom - height
    width: root.spurW + root.px(50); height: root.midBar + root.reach
    leg: root.spurW; bar: root.midBar; inner: root.inner; outer: 0; flipped: true
    color: root.c("magenta")
  }
  BarRun {
    ui: root
    visible: !root.portrait
    x: limitsTee.x + limitsTee.width + root.gap; y: root.upperBottom - height
    width: root.x1 - x; height: root.midBar
    heading: root.usage.length ? root.compact(root.tokensToday) + " TOKENS TODAY" : ""
    color: root.mix("magenta", 0.72); endColor: root.c("magenta")
    endWidth: root.px(30); roundEnd: true
  }

  // ------------------------------------------------------------ lower frame

  Elbow {
    id: lowerElbow
    x: root.x0; y: root.lowerTop
    width: root.sideW + root.px(root.portrait ? 130 : 80); height: root.midBar + root.reach
    leg: root.sideW; bar: root.midBar; inner: root.inner
    color: root.c("magenta")
  }
  BarRun {
    ui: root
    x: lowerElbow.x + lowerElbow.width + root.gap; y: root.lowerTop
    width: (root.portrait ? root.x1 : root.col2 - root.gap) - x; height: root.midBar
    headingFirst: true
    heading: root.portrait && root.snapshot && root.snapshot.host ? "UPTIME " + root.span(root.snapshot.host.uptime_s * 1000)
      : root.agents.length ? "AGENTS HOLD " + root.bytes(root.agentMemory, 1024) : ""
    color: root.mix("magenta", 0.72); endColor: root.portrait ? root.c("magenta") : root.mix("magenta", 0.72)
    endWidth: root.px(root.portrait ? 34 : 30); roundEnd: root.portrait
  }
  Elbow {
    id: systemsTee
    visible: !root.portrait
    x: root.col2; y: root.lowerTop
    width: root.spurW + root.px(50); height: root.midBar + root.reach
    leg: root.spurW; bar: root.midBar; inner: root.inner; outer: 0
    color: root.c("blue")
  }
  BarRun {
    ui: root
    visible: !root.portrait
    x: systemsTee.x + systemsTee.width + root.gap; y: root.lowerTop
    width: root.col3 - root.gap - x; height: root.midBar
    headingFirst: true
    heading: root.snapshot && root.snapshot.host ? "UPTIME " + root.span(root.snapshot.host.uptime_s * 1000) : ""
    color: root.mix("blue", 0.72); endColor: root.mix("blue", 0.72)
    endWidth: root.px(30)
  }
  Elbow {
    id: logTee
    visible: !root.portrait
    x: root.col3; y: root.lowerTop
    width: root.spurW + root.px(50); height: root.midBar + root.reach
    leg: root.spurW; bar: root.midBar; inner: root.inner; outer: 0
    color: root.c("accent")
  }
  BarRun {
    ui: root
    visible: !root.portrait
    x: logTee.x + logTee.width + root.gap; y: root.lowerTop
    width: root.x1 - x; height: root.midBar
    headingFirst: true
    heading: root.t3 && root.t3.today ? root.t3.today.threads + (root.t3.today.threads === 1 ? " THREAD TODAY" : " THREADS TODAY") : ""
    color: root.c("brown"); endColor: root.c("accent")
    endWidth: root.px(30); roundEnd: true
  }

  // A block reaches down to the next one, over the air under its section.
  Block {
    ui: root
    x: root.x0; y: root.agentsBox.y
    width: root.sideW
    height: (root.ringerH ? root.ringerBox.y : root.portrait ? root.systemsBox.y : root.l1 + root.gap) - root.gap - y
    name: "AGENTS"; nameSize: 20
    figure: root.snapshot ? String(root.agents.length) : ""; figureSize: 64
    hue: "magenta"
  }
  Block {
    ui: root
    visible: root.ringerH > 0
    x: root.x0; y: root.ringerBox.y
    width: root.sideW; height: (root.portrait ? root.systemsBox.y - root.gap : root.l1) - y
    name: "RINGER"; nameSize: 18
    figure: String(root.ringerLive); figureSize: 40
    hue: "bright_blue"
  }
  Block {
    ui: root
    x: root.col2; y: root.systemsBox.y
    width: root.legW
    height: (root.processH ? root.processBox.y - root.gap : root.portrait ? root.logBox.y - root.gap : root.l1) - y
    name: "SYSTEMS"; nameSize: 18
    figure: root.machine && root.known(root.machine.cpu_pct) ? Math.round(root.machine.cpu_pct) + "%" : ""; figureSize: 46
    hue: root.portrait ? "bright_cyan" : "bright_blue"
  }
  Block {
    ui: root
    visible: root.processH > 0
    x: root.col2; y: root.processBox.y
    width: root.legW; height: (root.portrait ? root.logBox.y - root.gap : root.l1) - y
    name: "PROCESSES"; nameSize: 16
    hue: "dark_foreground"
  }
  Block {
    ui: root
    x: root.col3; y: root.logBox.y
    width: root.legW; height: (root.hoursH ? root.hoursBox.y - root.gap : root.l1) - y
    name: "LOG"; nameSize: 18
    figure: root.recent.length ? String(root.recent.length) : ""; figureSize: 46
    hue: "accent"
  }
  Block {
    ui: root
    visible: root.hoursH > 0
    x: root.col3; y: root.hoursBox.y
    width: root.legW; height: root.l1 - y
    name: "RUNS TODAY"; nameSize: 16
    figure: root.t3 && root.t3.today ? String(root.t3.today.runs) : ""; figureSize: 40
    hue: "accent"
  }

  AgentsPanel {
    id: agentsPanel
    ui: root
    x: root.agentsBox.x; y: root.agentsBox.y; width: root.agentsBox.width; height: root.agentsBox.height
  }
  RingerPanel {
    id: ringerPanel
    ui: root
    visible: root.ringerH > 0
    x: root.ringerBox.x; y: root.ringerBox.y; width: root.ringerBox.width; height: root.ringerBox.height
  }
  SystemsPanel {
    ui: root
    x: root.systemsBox.x; y: root.systemsBox.y; width: root.systemsBox.width; height: root.systemsBox.height
  }
  ProcessPanel {
    ui: root
    visible: root.processH > 0
    x: root.processBox.x; y: root.processBox.y; width: root.processBox.width; height: root.processBox.height
  }
  LogPanel {
    id: logPanel
    ui: root
    x: root.logBox.x; y: root.logBox.y; width: root.logBox.width; height: root.logBox.height
  }
  HoursPanel {
    ui: root
    visible: root.hoursH > 0
    x: root.hoursBox.x; y: root.hoursBox.y; width: root.hoursBox.width; height: root.hoursBox.height
  }
}
