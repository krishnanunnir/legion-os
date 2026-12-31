import QtQuick
import Quickshell.Services.Mpris
import "deps/MediaModel.js" as MediaModel
import "LockMedia.js" as Media

// The MPRIS player the lock's media controls show (LockMedia.pick, with
// Omarchy's media service's proxy rule). The order is kept from when the
// lock is made: a player that starts playing or changes track goes first
// among its kind. Its position is asked for once a second while it plays
// and the display is lit (Quickshell reports it only when asked); nothing
// runs while the display is dark.
Item {
  id: source

  property var players: Mpris.players ? Mpris.players.values : []
  property bool ticking: false

  property var order: ({})
  property int serial: 0
  readonly property var player: Media.pick(players, order, MediaModel.isProxyPlayer)

  function touch(p) {
    var k = Media.key(p)
    if (!k) return
    var next = {}
    for (var name in order) next[name] = order[name]
    serial += 1
    next[k] = serial
    order = next
  }

  Component.onCompleted: {
    for (var i = 0; i < players.length; i++) if (Media.playing(players[i])) touch(players[i])
  }

  Instantiator {
    model: source.players
    delegate: Connections {
      required property var modelData
      target: modelData
      function onIsPlayingChanged() { if (Media.playing(modelData)) source.touch(modelData) }
      function onTrackChanged() { source.touch(modelData) }
    }
  }

  Timer {
    interval: 1000
    repeat: true
    running: source.ticking && !!source.player && Media.playing(source.player) && !!source.player.positionSupported
    onTriggered: if (source.player) source.player.positionChanged()
  }
}
