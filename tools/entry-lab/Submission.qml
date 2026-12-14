import QtQuick

// Synthetic transport. Only a serial crosses the request boundary.
// No entry field, secret, display manager, lock operation or system IPC.
QtObject {
    id: flow
    property int generation: 0
    property string phase: "idle"
    readonly property bool pending: phase === "sent" || phase === "waiting"
    readonly property bool failed: phase === "denied" || phase === "unavailable"
    signal submitted(int ticket)
    signal acknowledged()

    function request() {
        if (pending || phase === "done") return
        submitted(++generation)
    }
    onSubmitted: ticket => {
        phase = "sent"
        slow.restart()
        acknowledged()
    }
    property Timer slow: Timer {
        interval: 2000
        onTriggered: if (flow.phase === "sent") flow.phase = "waiting"
    }
    function reply(ticket, result) {
        if (!pending || ticket !== generation) return
        slow.stop()
        phase = result
    }
    function cancel() {
        if (phase === "done" || phase === "idle") return
        ++generation
        slow.stop()
        phase = "idle"
    }
}
