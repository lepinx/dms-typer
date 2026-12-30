import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets

// Typing panel content: selectors, live stats, the three-line word window and
// the results screen. Reads the session from `daemon` and reports back through
// its functions; `modal` only supplies the width and receives the height.
Item {
    id: root

    property var daemon: null
    property var modal: null

    // Word window metrics: Flow.spacing separates wrapped lines too, so a
    // rendered line is a text line plus one spacing gap.
    readonly property real wordFontSize: Theme.fontSizeXLarge
    readonly property real lineHeight: wordFontSize * 1.6
    readonly property real flowLineHeight: lineHeight + Theme.spacingM
    property Item currentWordItem: null

    // `modal` arrives after creation, so the first evaluation falls back to
    // the daemon's copy of the same size.
    readonly property real panelWidth: modal ? modal.modalWidth : (daemon ? daemon.panelWidth : 0)
    width: panelWidth
    height: implicitHeight
    implicitHeight: panelColumn.implicitHeight + Theme.spacingL * 2

    // The modal height follows the content: themes with a large font scale
    // push a fixed height past three word lines.
    onImplicitHeightChanged: {
        if (modal)
            modal.modalHeight = implicitHeight;
    }
    Component.onCompleted: {
        if (modal)
            modal.modalHeight = implicitHeight;
    }


    function resetScroll() {
        scrollAnim.stop();
        wordFlow.y = 0;
    }

    // When the active word wraps onto a lower Flow line, move the
    // window to that line: swap the model, then play the offset
    // from one line down back to 0 so the shift reads as a smooth
    // scroll.
    function scrollToCurrent() {
        const line = root.currentWordItem ? Math.floor(root.currentWordItem.y / root.flowLineHeight) : 0;
        if (line <= 0)
            return;
        const children = wordFlow.children;
        let first = -1;
        for (let i = 0; i < children.length; i++) {
            const child = children[i];
            if (!child.queueIndexIsWord)
                continue;
            if (Math.floor(child.y / root.flowLineHeight) !== line)
                continue;
            if (first < 0 || child.queueIndex < first)
                first = child.queueIndex;
        }
        if (first < 0 || first === daemon.windowStart)
            return;
        daemon.windowStart = first;
        daemon.syncWindowWords();
        wordFlow.y = root.flowLineHeight;
        scrollAnim.restart();
    }

    Column {
        id: panelColumn

        x: Theme.spacingXL
        y: Theme.spacingL
        width: panelWidth - Theme.spacingXL * 2
        spacing: Theme.spacingM

        // Positioner children cannot anchor, so the header lays out
        // by hand.
        Item {
            width: parent.width
            height: closeButton.height

            StyledText {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Typer"
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Font.Bold
                color: Theme.primary
            }

            DActionButton {
                id: closeButton

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                iconName: "close"
                iconSize: Theme.iconSizeSmall
                iconColor: Theme.surfaceText
                onClicked: daemon.closePanel()
            }
        }

        // Selectors and live stats keep their slot in the layout
        // (opacity, not visible) so the first keystroke does not
        // resize the popout.
        Row {
            opacity: daemon.sessionState === "ready" ? 1 : 0
            enabled: opacity > 0
            spacing: Theme.spacingS

            DButtonGroup {
                id: languageGroup

                model: [{
                        "text": "English"
                    }, {
                        "text": "Español"
                    }]
                currentIndex: daemon.languageOptions.indexOf(daemon.language)
                selectedColor: Theme.primary
                selectedContentColor: Theme.onPrimary
                textSize: Theme.fontSizeSmall
                onSelectionChanged: (index, selected) => {
                    if (!selected)
                        return;
                    daemon.language = daemon.languageOptions[index];
                    daemon.resetSession();
                    daemon.refocusKeys();
                }
            }

            DButtonGroup {
                id: modeGroup

                model: [{
                        "text": "Time"
                    }, {
                        "text": "Words"
                    }]
                currentIndex: daemon.mode === "words" ? 1 : 0
                selectedColor: Theme.primary
                selectedContentColor: Theme.onPrimary
                textSize: Theme.fontSizeSmall
                onSelectionChanged: (index, selected) => {
                    if (!selected)
                        return;
                    daemon.mode = index === 1 ? "words" : "time";
                    daemon.lengthIndex = 1;
                    daemon.resetSession();
                    daemon.refocusKeys();
                }
            }

            DButtonGroup {
                id: lengthGroup

                model: (daemon.mode === "words" ? daemon.wordOptions : daemon.timeOptions).map(v => ({
                        "text": daemon.mode === "words" ? String(v) : v + "s"
                    }))
                currentIndex: daemon.lengthIndex
                selectedColor: Theme.primary
                selectedContentColor: Theme.onPrimary
                textSize: Theme.fontSizeSmall
                onSelectionChanged: (index, selected) => {
                    if (!selected)
                        return;
                    daemon.lengthIndex = index;
                    daemon.resetSession();
                    daemon.refocusKeys();
                }
            }
        }

        // Live stats while typing: time left (or word count), WPM,
        // accuracy.
        Row {
            opacity: daemon.sessionState === "typing" ? 1 : 0
            enabled: opacity > 0
            spacing: Theme.spacingL

            StyledText {
                text: daemon.mode === "time" ? Math.ceil(Math.max(0, daemon.length * 1000 - daemon.elapsedMs) / 1000) + "s" : daemon.wordIndex + "/" + daemon.length
                font.pixelSize: Theme.fontSizeXLarge
                font.weight: Font.Bold
                color: Theme.primary
            }

            StyledText {
                text: daemon.liveWpm() + " wpm"
                font.pixelSize: Theme.fontSizeMedium
                color: Theme.onSurfaceVariant
                anchors.verticalCenter: parent.verticalCenter
            }

            StyledText {
                text: daemon.liveAccuracy() + "%"
                font.pixelSize: Theme.fontSizeMedium
                color: Theme.onSurfaceVariant
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        // Word window: a clipped container showing three lines of a
        // Flow that wraps on real font metrics.
        Item {
            width: parent.width
            height: root.flowLineHeight * 3 - Theme.spacingM
            clip: true
            visible: daemon.sessionState !== "done"

            Flow {
                id: wordFlow

                width: parent.width
                spacing: Theme.spacingM

                NumberAnimation {
                    id: scrollAnim

                    target: wordFlow
                    property: "y"
                    to: 0
                    duration: Theme.mediumDuration
                    easing.type: Easing.OutCubic
                }

                Repeater {
                    model: daemon.windowWords

                    delegate: Item {
                        id: wordItem

                        required property int index
                        required property var modelData

                        readonly property int queueIndex: daemon.windowStart + index
                        readonly property bool isCurrent: queueIndex === daemon.wordIndex
                        readonly property bool isDone: queueIndex < daemon.wordIndex
                        // scrollToCurrent() skips non-word children.
                        readonly property bool queueIndexIsWord: true

                        width: wordRow.implicitWidth
                        height: root.lineHeight

                        onIsCurrentChanged: {
                            if (isCurrent)
                                root.currentWordItem = wordItem;
                        }
                        Component.onCompleted: {
                            if (isCurrent)
                                root.currentWordItem = wordItem;
                        }

                        Row {
                            id: wordRow

                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 0

                            Repeater {
                                model: wordItem.isCurrent ? daemon.currentWordModel(wordItem.modelData) : [{
                                        single: wordItem.modelData,
                                        state: wordItem.isDone ? "done" : "untyped"
                                    }]

                                delegate: Item {
                                    id: charItem

                                    required property int index
                                    required property var modelData

                                    readonly property bool isCaret: modelData.caret === true
                                    readonly property bool isSingle: modelData.single !== undefined
                                    width: isCaret ? caretRect.width : (isSingle ? singleText.implicitWidth : charText.implicitWidth)
                                    height: root.lineHeight

                                    StyledText {
                                        id: singleText

                                        visible: parent.isSingle
                                        text: parent.isSingle ? parent.modelData.single : ""
                                        font.family: Theme.monoFontFamily
                                        font.pixelSize: root.wordFontSize
                                        color: Theme.onSurfaceVariant
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    StyledText {
                                        id: charText

                                        visible: !parent.isCaret && !parent.isSingle
                                        text: visible ? parent.modelData.ch : ""
                                        font.family: Theme.monoFontFamily
                                        font.pixelSize: root.wordFontSize
                                        color: parent.modelData.state === "correct" ? Theme.primary : parent.modelData.state === "wrong" ? Theme.error : Theme.onSurfaceVariant
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    Rectangle {
                                        id: caretRect

                                        visible: parent.isCaret && daemon.caretVisible
                                        // Capsule stroke that tracks the word font, never
                                        // thinner than the focus outline.
                                        width: Math.max(Theme.outlineWidthFocused, Math.round(root.wordFontSize / 10))
                                        radius: width / 2
                                        height: root.wordFontSize + Theme.spacingXS
                                        color: Theme.primary
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Results screen.
        Column {
            visible: daemon.sessionState === "done"
            spacing: Theme.spacingM
            width: parent.width

            StyledText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: daemon.lastWpm + " wpm"
                font.pixelSize: Theme.fontSizeDisplay
                font.weight: Font.Bold
                color: Theme.primary
            }

            Item {
                width: parent.width
                height: resultRow.implicitHeight

                Row {
                    id: resultRow

                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Theme.spacingXL

                    StyledText {
                        text: "accuracy " + daemon.lastAcc + "%"
                        font.pixelSize: Theme.fontSizeMedium
                        color: Theme.onSurfaceVariant
                    }

                    StyledText {
                        text: Math.round(daemon.elapsedMs / 1000) + "s"
                        font.pixelSize: Theme.fontSizeMedium
                        color: Theme.onSurfaceVariant
                    }

                    StyledText {
                        text: "best today " + daemon.displayedBest + " wpm"
                        font.pixelSize: Theme.fontSizeMedium
                        color: Theme.onSurfaceVariant
                    }
                }
            }

            Item {
                width: parent.width
                height: restartButton.height

                DButton {
                    id: restartButton

                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Restart (Enter)"
                    iconName: "restart_alt"
                    onClicked: {
                        daemon.resetSession();
                        daemon.refocusKeys();
                    }
                }
            }
        }

        StyledText {
            opacity: daemon.sessionState === "ready" ? 1 : 0
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Start typing to begin - space submits the word, Esc closes"
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.onSurfaceVariant
        }
    }
}
