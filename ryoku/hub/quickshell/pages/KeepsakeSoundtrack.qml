import QtQuick
import QtMultimedia

Item {
    id: soundtrack
    property url audioFile: ""

    MediaPlayer {
        id: player
        source: soundtrack.audioFile
        autoPlay: true
        loops: MediaPlayer.Infinite
        audioOutput: AudioOutput {
            id: audio
            volume: 0
        }
        onPlaybackStateChanged: {
            if (playbackState === MediaPlayer.PlayingState)
                fadeIn.restart()
        }
        onErrorOccurred: (error, errorString) => {
            console.warn("Ryoku soundtrack error:", errorString)
        }
    }

    NumberAnimation {
        id: fadeIn
        target: audio
        property: "volume"
        from: 0
        to: 0.32
        duration: 3000
        easing.type: Easing.InOutSine
    }
}
