// What the lock's media controls show: which MPRIS player, what it says and
// which art may load. Pure functions over objects with MprisPlayer's
// property names, so Node can test them. The order is the phone shade's
// (omamobile-shell's MediaModel.js): only a player that plays or is paused
// and has a title; playing before paused; among those the one that started
// or changed track last; playerctld (a proxy that repeats another player,
// Omarchy's media service's isProxyPlayer) only when nothing else is there.
//
// The lock loads local art only: a file the player wrote, or a data: image.
// Art on the network (Spotify's https:// covers, a browser's) would be a
// request from the locked phone that nobody asked for, so the app's icon
// stands in.

// MprisPlaybackState.Enum: Stopped, Playing, Paused
var PLAYING = 1
var PAUSED = 2

function str(value) {
  return value === undefined || value === null ? "" : String(value)
}

function key(player) {
  if (!player) return ""
  return str(player.dbusName || player.desktopEntry || player.identity)
}

function playing(player) {
  return !!player && (!!player.isPlaying || player.playbackState === PLAYING)
}

function showable(player) {
  if (!player || !str(player.trackTitle)) return false
  return playing(player) || player.playbackState === PAUSED
}

// isProxy(player) -> bool: Omarchy's MediaModel.isProxyPlayer.
function pick(players, order, isProxy) {
  var list = []
  var all = players || []
  for (var i = 0; i < all.length; i++) if (showable(all[i])) list.push(all[i])
  if (list.length === 0) return null
  if (isProxy) {
    var real = list.filter(function(p) { return !isProxy(p) })
    if (real.length > 0) list = real
  }
  var rank = order || {}
  list.sort(function(a, b) {
    if (playing(a) !== playing(b)) return playing(a) ? -1 : 1
    return (rank[key(b)] || 0) - (rank[key(a)] || 0)
  })
  return list[0]
}

function appName(player) {
  if (!player) return ""
  var identity = str(player.identity)
  if (identity) return identity
  var entry = str(player.desktopEntry)
  if (entry) return entry
  return str(player.dbusName).replace(/^org\.mpris\.MediaPlayer2\./, "").replace(/\.instance[0-9_]+$/, "")
}

function artist(player) {
  if (!player) return ""
  var a = str(player.trackArtist)
  if (a) return a
  var list = player.trackArtists
  if (list && list.length) {
    var out = []
    for (var i = 0; i < list.length; i++) if (str(list[i])) out.push(str(list[i]))
    return out.join(", ")
  }
  return ""
}

// Local art only; "" for the app's icon.
function artSource(url) {
  var u = str(url).trim()
  if (!u) return ""
  if (u.charAt(0) === "/") return "file://" + u.split("/").map(encodeURIComponent).join("/")
  var lower = u.toLowerCase()
  if (lower.indexOf("file:///") === 0) return u
  if (lower.indexOf("data:image/") === 0) return u
  return ""
}

function hasTimeline(player) {
  return !!player && !!player.positionSupported && !!player.lengthSupported
    && Number(player.length) > 0 && isFinite(Number(player.length))
}

function fraction(position, length) {
  var l = Number(length)
  if (!(l > 0) || !isFinite(l)) return 0
  return Math.max(0, Math.min(1, (Number(position) || 0) / l))
}

function canPlayPause(player) {
  return !!player && (!!player.canTogglePlaying || !!player.canPlay || !!player.canPause)
}

// The lines the controls show: with the lock's hide-notification-text
// toggle on, the app and whether it plays, never the track.
function lines(player, hideText) {
  if (!player) return { title: "", detail: "" }
  if (hideText) return { title: appName(player), detail: playing(player) ? "Playing" : "Paused" }
  var a = artist(player)
  return { title: str(player.trackTitle), detail: a }
}

function accessibleName(player, hideText) {
  if (!player) return ""
  var l = lines(player, hideText)
  var parts = [l.title, hideText ? "" : l.detail, hideText ? "" : appName(player)].filter(function(p) { return !!p })
  return (playing(player) ? "Playing: " : "Paused: ") + parts.join(", ")
}

if (typeof module !== "undefined") {
  module.exports = {
    PLAYING: PLAYING, PAUSED: PAUSED, key: key, playing: playing, showable: showable, pick: pick,
    appName: appName, artist: artist, artSource: artSource, hasTimeline: hasTimeline, fraction: fraction,
    canPlayPause: canPlayPause, lines: lines, accessibleName: accessibleName
  }
}
