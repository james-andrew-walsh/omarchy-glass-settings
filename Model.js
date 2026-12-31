// What to say about a monitor, from `hyprctl monitors -j`.

function modes(monitor) {
  return (monitor.availableModes || []).map(function(text) {
    var m = /^(\d+)x(\d+)@([\d.]+)Hz$/.exec(text)
    return m ? { w: Number(m[1]), h: Number(m[2]), rate: Number(m[3]), mode: m[1] + "x" + m[2] + "@" + m[3] } : null
  }).filter(function(m) { return m })
}

// The largest size of the panel's own shape: a TV also lists 4096x2160, which it squeezes. A monitor
// that gives no shape, or lists nothing of it, is taken at its largest size.
function bestSize(monitor) {
  var all = modes(monitor)
  var shape = monitor.physicalWidth > 0 && monitor.physicalHeight > 0 ? monitor.physicalWidth / monitor.physicalHeight : 0
  var fits = all.filter(function(m) { return shape && Math.abs(m.w / m.h / shape - 1) < 0.05 })
  return (fits.length ? fits : all).reduce(function(a, m) { return !a || m.w * m.h > a.w * a.h ? m : a }, null)
}

function fastest(monitor, w, h) {
  return modes(monitor).filter(function(m) { return m.w === w && m.h === h })
    .reduce(function(a, m) { return !a || m.rate > a.rate ? m : a }, null)
}

function isHdr(monitor) { return String(monitor.colorManagementPreset || "").indexOf("hdr") === 0 }

// A few rates to pick from: 60, 120, the one in use and the fastest. Omarchy's display panel has them all.
function rates(monitor) {
  var top = fastest(monitor, monitor.width, monitor.height)
  if (!top) return []
  var now = Math.round(monitor.refreshRate), found = {}
  modes(monitor).forEach(function(m) {
    var whole = Math.round(m.rate)
    if (m.w !== monitor.width || m.h !== monitor.height) return
    if (whole !== 60 && whole !== 120 && whole !== now && whole !== Math.round(top.rate)) return
    if (!found[whole] || m.rate > found[whole].rate) found[whole] = m
  })
  return Object.keys(found).map(Number).sort(function(a, b) { return a - b })
    .map(function(whole) { return { hz: whole, mode: found[whole].mode, on: whole === now } })
}

// "Samsung Electric Company" is too long for the panel, and "Samsung" says it.
function maker(make) {
  return String(make || "").replace(/(,|\s)+(electric|electronics|company|corporation|corp|computer|international|incorporated|inc|co|ltd)\b.*$/i, "")
}

function view(monitor) {
  var size = bestSize(monitor)
  var best = size ? fastest(monitor, size.w, size.h) : null
  var here = fastest(monitor, monitor.width, monitor.height)
  var details = monitor.hardwareDetails || {}
  var smaller = !!best && (best.w !== monitor.width || best.h !== monitor.height)
  return {
    output: monitor.name,
    title: [maker(monitor.make), monitor.model].filter(function(t) { return t }).join(" ") || monitor.name,
    width: monitor.width, height: monitor.height,
    // what it is running now, as a mode it lists
    mode: (rates(monitor).filter(function(r) { return r.on })[0] || {}).mode || "",
    best: best, smaller: smaller,
    top: here ? Math.round(here.rate) : Math.round(monitor.refreshRate),
    slower: !!here && Math.round(here.rate) > Math.round(monitor.refreshRate),
    improvable: smaller || (!!best && Math.round(best.rate) > Math.round(monitor.refreshRate)),
    rates: rates(monitor),
    offersHdr: !!(details.hdr && details.bt2020), hdr: isHdr(monitor)
  }
}

if (typeof module !== "undefined") module.exports = { modes: modes, bestSize: bestSize, rates: rates, view: view }
