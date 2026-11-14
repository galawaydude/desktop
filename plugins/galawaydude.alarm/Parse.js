.pragma library

// "4", "430", "4:30", "04:30", "4am", "5.15pm", "16" -> "HH:MM"; null if not a time.
function parse(text) {
  var m = String(text).trim().toLowerCase().replace(/\s+/g, "")
    .match(/^(\d{1,2})(?:[:.]?(\d{2}))?(am|pm|a|p)?$/)
  if (!m) return null
  var h = parseInt(m[1], 10), min = m[2] ? parseInt(m[2], 10) : 0
  if (m[3]) {
    if (h < 1 || h > 12) return null
    h = h % 12 + (m[3][0] === "p" ? 12 : 0)
  }
  if (h > 23 || min > 59) return null
  return (h < 10 ? "0" : "") + h + ":" + (min < 10 ? "0" : "") + min
}

// Minutes from now until the next HH:MM.
function minutesUntil(hhmm) {
  var now = new Date(), parts = hhmm.split(":")
  var at = new Date(now.getFullYear(), now.getMonth(), now.getDate(), +parts[0], +parts[1])
  if (at <= now) at.setDate(at.getDate() + 1)
  return Math.round((at - now) / 60000)
}

function describeIn(mins) {
  var h = Math.floor(mins / 60), m = mins % 60
  return "in " + (h ? h + "h " : "") + m + "m"
}
