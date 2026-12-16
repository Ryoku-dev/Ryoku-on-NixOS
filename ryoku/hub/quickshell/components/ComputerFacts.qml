import QtQuick
import Lithic

// System details arrive asynchronously. Keep delegates stable across value
// changes and position both cells from the same row index, even before polish.
Item {
    id: sheet
    required property var rows
    property bool engraved: true
    readonly property real step: Lithic.type.detail.lineHeight + LithicTokens.space.s1
    readonly property real gap: LithicTokens.space.s3
    readonly property real keyWidth: Math.min(keys.childrenRect.width, width * 0.45)
    implicitHeight: rows.length * step

    Item {
        id: keys
        width: sheet.keyWidth
        height: parent.height
        clip: true
        Repeater {
            model: sheet.rows.length
            delegate: Label {
                required property int index
                y: index * sheet.step
                height: sheet.step
                verticalAlignment: Text.AlignVCenter
                text: sheet.rows[index]?.key ?? ""
                typeRole: sheet.engraved ? "monoSm" : "detail"
                inkRole: sheet.engraved ? "fg3" : "fg2"
            }
        }
    }
    Rectangle {
        id: divider
        visible: sheet.engraved
        x: sheet.keyWidth + sheet.gap
        width: LithicTokens.size.hairline
        height: sheet.height
        color: Lithic.vein
    }
    Repeater {
        model: sheet.rows.length
        delegate: Label {
            required property int index
            x: divider.x + divider.width + sheet.gap
            y: index * sheet.step
            width: Math.max(0, sheet.width - x)
            height: sheet.step
            verticalAlignment: Text.AlignVCenter
            text: sheet.rows[index]?.value ?? ""
            typeRole: "detail"
            inkRole: "fg"
        }
    }
}
