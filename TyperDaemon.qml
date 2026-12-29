import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.Plugins
import "TyperWords.js" as WordLists

// Daemon surface: owns the typing panel (a DPopout), the `typer` IPC target
// and the per-day stats. The bar widget reads today's best through the
// plugin global var "todayBest" and falls back to the persisted stats.
PluginComponent {
    id: root

    property var popoutService: null

    // Session defaults come from the plugin settings; the panel selectors
    // override them per session.
    property string language: "en"
    property string mode: "time"
    property int lengthIndex: 1
    readonly property var languageOptions: ["en", "es"]
    readonly property var timeOptions: [15, 30, 60]
    readonly property var wordOptions: [15, 25, 50]
    readonly property int length: mode === "words" ? wordOptions[lengthIndex] : timeOptions[lengthIndex]

    // ready | typing | done
    property string sessionState: "ready"
    property var queue: []
    property int wordIndex: 0
    property string typed: ""
    property int correctWords: 0
    property int attemptedWords: 0
    property int correctChars: 0
    property real startMs: 0
    property real elapsedMs: 0
    property int lastWpm: 0
    property int lastAcc: 100
    // Mirrors bestToday() but changes are notified, so result-screen text
    // bindings re-evaluate.
    property int displayedBest: 0
    property bool caretVisible: true
    property var stats: ({
            days: {},
            last: {}
        })

    // Word window: windowStart is the first queue word shown in the Flow.
    property int windowStart: 0
    property var windowWords: []
    readonly property int windowSize: 45
    readonly property real wordFontSize: Theme.fontSizeXLarge
    readonly property real lineHeight: wordFontSize * 1.6
    // Flow.spacing separates wrapped lines too, so a rendered line is a text
    // line plus one spacing gap.
    readonly property real flowLineHeight: lineHeight + Theme.spacingM
    property Item currentWordItem: null

    Component.onCompleted: loadStats()
    onPluginServiceChanged: loadStats()

    PluginGlobalVar {
        id: todayBestVar

        varName: "todayBest"
        defaultValue: 0
    }

    // ------------------------------------------------------------------
    // Stats persistence (Noctalia shape: per-day, per-language best WPM)
    // ------------------------------------------------------------------

    function loadStats() {
        const loaded = pluginService?.loadPluginState?.(pluginId, "stats", null);
        if (loaded && typeof loaded === "object") {
            stats = loaded;
            if (!stats.days)
                stats.days = {};
            if (!stats.last)
                stats.last = {};
        }
        displayedBest = bestToday();
        todayBestVar.set(displayedBest);
    }

    function todayKey() {
        const d = new Date();
        const month = String(d.getMonth() + 1).padStart(2, "0");
        const day = String(d.getDate()).padStart(2, "0");
        return d.getFullYear() + "-" + month + "-" + day;
    }

    function bestToday() {
        const day = stats?.days?.[todayKey()];
        if (!day || !day.best)
            return 0;
        let best = 0;
        for (const lang in day.best) {
            if (typeof day.best[lang] === "number" && day.best[lang] > best)
                best = day.best[lang];
        }
        return best;
    }

    function saveResult(wpm) {
        if (!pluginService)
            return;
        const key = todayKey();
        if (!stats.days[key])
            stats.days[key] = {
                tests: 0,
                best: {}
            };
        const day = stats.days[key];
        day.tests = (day.tests || 0) + 1;
        if (wpm > (day.best[language] || 0))
            day.best[language] = wpm;
        stats.last[language] = wpm;
        pluginService.savePluginState(pluginId, "stats", stats);
        displayedBest = bestToday();
        todayBestVar.set(displayedBest);
    }

    // ------------------------------------------------------------------
    // Engine
    // ------------------------------------------------------------------

    function randomWord() {
        const list = WordLists[language] || WordLists.en;
        return list[Math.floor(Math.random() * list.length)] || "words";
    }

    function applySettingsDefaults() {
        language = pluginData?.language === "es" ? "es" : "en";
        mode = pluginData?.mode === "words" ? "words" : "time";
        lengthIndex = 1;
    }

    function buildQueue() {
        const count = mode === "words" ? length : length * 4;
        queue = [];
        for (let i = 0; i < count; i++)
            queue.push(randomWord());
    }

    function extendQueue() {
        for (let i = 0; i < 20; i++)
            queue.push(randomWord());
    }

    function resetSession() {
        popup.contentLoader?.item?.resetScroll?.();
        sessionState = "ready";
        typed = "";
        wordIndex = 0;
        windowStart = 0;
        correctWords = 0;
        attemptedWords = 0;
        correctChars = 0;
        startMs = 0;
        elapsedMs = 0;
        caretVisible = true;
        currentWordItem = null;
        buildQueue();
        syncWindowWords();
        clockTimer.stop();
        caretTimer.stop();
    }

    function startClock() {
        sessionState = "typing";
        startMs = Date.now();
        elapsedMs = 0;
        clockTimer.restart();
        caretTimer.restart();
    }

    function liveMinutes() {
        return Math.max(elapsedMs, 1) / 60000;
    }

    function liveWpm() {
        return Math.round((correctChars / 5) / liveMinutes());
    }

    function liveAccuracy() {
        return attemptedWords > 0 ? Math.round(correctWords / attemptedWords * 100) : 100;
    }

    function finish() {
        if (sessionState !== "typing")
            return;
        clockTimer.stop();
        caretTimer.stop();
        elapsedMs = Date.now() - startMs;
        const minutes = Math.max(elapsedMs, 1) / 60000;
        lastWpm = Math.round((correctChars / 5) / minutes);
        lastAcc = attemptedWords > 0 ? Math.round(correctWords / attemptedWords * 100) : 100;
        saveResult(lastWpm);
        sessionState = "done";
    }

    function handleChar(ch) {
        if (sessionState === "ready")
            startClock();
        // No auto-advance on an exact match: space submits the word.
        typed += ch;
    }

    function submitWord() {
        if (typed.length === 0)
            return;
        const target = queue[wordIndex] || randomWord();
        attemptedWords++;
        if (typed === target) {
            correctWords++;
            correctChars += target.length + 1;
        }
        typed = "";
        wordIndex++;
        if (mode === "words" && wordIndex >= length) {
            finish();
            return;
        }
        if (wordIndex >= queue.length)
            extendQueue();
        updateWindowScroll();
    }

    // Per-char state of the word being typed: correct / wrong / untyped,
    // plus extra typed chars past the target (wrong by definition).
    function charStates(target) {
        const chars = [];
        const len = Math.max(target.length, typed.length);
        for (let i = 0; i < len; i++) {
            if (i < target.length) {
                chars.push({
                    ch: target[i],
                    state: i < typed.length ? (typed[i] === target[i] ? "correct" : "wrong") : "untyped"
                });
            } else {
                chars.push({
                    ch: typed[i],
                    state: "wrong"
                });
            }
        }
        return chars;
    }

    // Char model with a caret marker inserted at the typing position.
    function currentWordModel(target) {
        const chars = charStates(target);
        const model = [];
        for (let i = 0; i < chars.length; i++) {
            if (i === typed.length)
                model.push({
                    caret: true
                });
            model.push(chars[i]);
        }
        if (typed.length >= chars.length)
            model.push({
                caret: true
            });
        return model;
    }

    // ------------------------------------------------------------------
    // Word window scrolling
    // ------------------------------------------------------------------

    function syncWindowWords() {
        windowWords = queue.slice(windowStart, windowStart + windowSize);
    }

    // When the just-advanced word sits below the first visible line, the
    // panel content moves the window to its line (see scrollToCurrent).
    function updateWindowScroll() {
        popup.contentLoader?.item?.scrollToCurrent?.();
    }

    // ------------------------------------------------------------------
    // Panel open/close
    // ------------------------------------------------------------------

    // IPC path: centred on the focused screen.
    function openCentered() {
        const screen = CompositorService.getFocusedScreen() || Quickshell.screens[0] || null;
        if (!screen)
            return;
        // DPopout is bar-anchored: a Top context puts the surface below the
        // trigger, which leaves the panel hanging low. The Left context takes
        // the host's default branch (DPopoutHost alignedXFor/alignedYFor: x at
        // triggerX, y at triggerY - height / 2), so with the trigger at the
        // screen's vertical centre the panel lands centred in both axes.
        popup.setTriggerPosition((screen.width - popup.popupWidth) / 2, screen.height / 2, 0, "center", screen, 2);
        prepareSession();
        popup.open();
    }

    // Bar path: the widget already called setAnchor() with the pill position.
    function openAnchored() {
        if (!popup.screen)
            return;
        prepareSession();
        popup.open();
    }

    function prepareSession() {
        applySettingsDefaults();
        resetSession();
        refocusKeys();
    }

    function closePanel() {
        popup.close();
        // An abandoned session must not fire finish() while closed.
        clockTimer.stop();
        caretTimer.stop();
    }

    function toggleAnchored() {
        popup.shouldBeVisible ? popup.close() : openAnchored();
    }

    function toggleCentered() {
        popup.shouldBeVisible ? popup.close() : openCentered();
    }

    // The pill hands over its mapped bar position (bitwarden idiom) so the
    // popout can anchor to it and close with the bar widget.
    function setAnchor(item, x, y, width, section, screen, position, thickness, spacing, config) {
        popup.setTriggerPosition(x, y, width, section, screen, position, thickness, spacing, config, item);
    }

    function refocusKeys() {
        popup.contentLoader?.item?.refocusKeys?.();
    }

    Timer {
        id: clockTimer

        interval: 200
        repeat: true
        running: false
        onTriggered: {
            root.elapsedMs = Date.now() - root.startMs;
            if (root.mode === "time" && root.elapsedMs >= root.length * 1000)
                root.finish();
        }
    }

    Timer {
        id: caretTimer

        interval: 530
        repeat: true
        running: false
        onTriggered: root.caretVisible = !root.caretVisible
    }

    DPopout {
        id: popup

        layerNamespace: "dms:typer"
        screen: null
        popupWidth: 620
        popupHeight: 340
        contentHandlesKeys: true
        onBackgroundClicked: root.closePanel()
        onOpened: root.refocusKeys()
        content: Component {
            Item {
                id: panelContent

                // The DPopout host calls this after open (DPopout.focusInitial),
                // and contentHandlesKeys disables the host's own focus helper,
                // so this sink owns every keystroke while the panel is open.
                function refocusKeys() {
                    keySink.forceActiveFocus();
                }

                function focusInitial() {
                    refocusKeys();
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
                    if (first < 0 || first === root.windowStart)
                        return;
                    root.windowStart = first;
                    root.syncWindowWords();
                    wordFlow.y = root.flowLineHeight;
                    scrollAnim.restart();
                }

                width: popup.popupWidth
                implicitHeight: panelColumn.implicitHeight + Theme.spacingL * 2
                height: implicitHeight

                // The surface height follows the content: themes with a large
                // font scale push a fixed height past three word lines.
                onImplicitHeightChanged: popup.popupHeight = implicitHeight
                Component.onCompleted: popup.popupHeight = implicitHeight

                Item {
                    id: keySink

                    focus: true
                    Keys.onPressed: event => root.handleKey(event)
                }

                Column {
                    id: panelColumn

                    x: Theme.spacingXL
                    y: Theme.spacingL
                    width: popup.popupWidth - Theme.spacingXL * 2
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
                            onClicked: root.closePanel()
                        }
                    }

                    // Selectors and live stats keep their slot in the layout
                    // (opacity, not visible) so the first keystroke does not
                    // resize the popout.
                    Row {
                        opacity: root.sessionState === "ready" ? 1 : 0
                        enabled: opacity > 0
                        spacing: Theme.spacingS

                        DButtonGroup {
                            id: languageGroup

                            model: [{
                                    "text": "English"
                                }, {
                                    "text": "Español"
                                }]
                            currentIndex: root.languageOptions.indexOf(root.language)
                            selectedColor: Theme.primary
                            selectedContentColor: Theme.onPrimary
                            textSize: Theme.fontSizeSmall
                            onSelectionChanged: (index, selected) => {
                                if (!selected)
                                    return;
                                root.language = root.languageOptions[index];
                                root.resetSession();
                                root.refocusKeys();
                            }
                        }

                        DButtonGroup {
                            id: modeGroup

                            model: [{
                                    "text": "Time"
                                }, {
                                    "text": "Words"
                                }]
                            currentIndex: root.mode === "words" ? 1 : 0
                            selectedColor: Theme.primary
                            selectedContentColor: Theme.onPrimary
                            textSize: Theme.fontSizeSmall
                            onSelectionChanged: (index, selected) => {
                                if (!selected)
                                    return;
                                root.mode = index === 1 ? "words" : "time";
                                root.lengthIndex = 1;
                                root.resetSession();
                                root.refocusKeys();
                            }
                        }

                        DButtonGroup {
                            id: lengthGroup

                            model: (root.mode === "words" ? root.wordOptions : root.timeOptions).map(v => ({
                                    "text": root.mode === "words" ? String(v) : v + "s"
                                }))
                            currentIndex: root.lengthIndex
                            selectedColor: Theme.primary
                            selectedContentColor: Theme.onPrimary
                            textSize: Theme.fontSizeSmall
                            onSelectionChanged: (index, selected) => {
                                if (!selected)
                                    return;
                                root.lengthIndex = index;
                                root.resetSession();
                                root.refocusKeys();
                            }
                        }
                    }

                    // Live stats while typing: time left (or word count), WPM,
                    // accuracy.
                    Row {
                        opacity: root.sessionState === "typing" ? 1 : 0
                        enabled: opacity > 0
                        spacing: Theme.spacingL

                        StyledText {
                            text: root.mode === "time" ? Math.ceil(Math.max(0, root.length * 1000 - root.elapsedMs) / 1000) + "s" : root.wordIndex + "/" + root.length
                            font.pixelSize: Theme.fontSizeXLarge
                            font.weight: Font.Bold
                            color: Theme.primary
                        }

                        StyledText {
                            text: root.liveWpm() + " wpm"
                            font.pixelSize: Theme.fontSizeMedium
                            color: Theme.onSurfaceVariant
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            text: root.liveAccuracy() + "%"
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
                        visible: root.sessionState !== "done"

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
                                model: root.windowWords

                                delegate: Item {
                                    id: wordItem

                                    required property int index
                                    required property var modelData

                                    readonly property int queueIndex: root.windowStart + index
                                    readonly property bool isCurrent: queueIndex === root.wordIndex
                                    readonly property bool isDone: queueIndex < root.wordIndex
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
                                            model: wordItem.isCurrent ? root.currentWordModel(wordItem.modelData) : [{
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

                                                    visible: parent.isCaret && root.caretVisible
                                                    width: 2
                                                    radius: 1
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
                        visible: root.sessionState === "done"
                        spacing: Theme.spacingM
                        width: parent.width

                        StyledText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: root.lastWpm + " wpm"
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
                                    text: "accuracy " + root.lastAcc + "%"
                                    font.pixelSize: Theme.fontSizeMedium
                                    color: Theme.onSurfaceVariant
                                }

                                StyledText {
                                    text: Math.round(root.elapsedMs / 1000) + "s"
                                    font.pixelSize: Theme.fontSizeMedium
                                    color: Theme.onSurfaceVariant
                                }

                                StyledText {
                                    text: "best today " + root.displayedBest + " wpm"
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
                                    root.resetSession();
                                    root.refocusKeys();
                                }
                            }
                        }
                    }

                    StyledText {
                        opacity: root.sessionState === "ready" ? 1 : 0
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "Start typing to begin - space submits the word, Esc closes"
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.onSurfaceVariant
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------
    // Key dispatch
    // ------------------------------------------------------------------

    function handleKey(event) {
        if (event.key === Qt.Key_Escape) {
            closePanel();
            event.accepted = true;
            return;
        }
        if (sessionState === "done") {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                resetSession();
                refocusKeys();
                event.accepted = true;
            }
            return;
        }
        if (event.key === Qt.Key_Backspace) {
            if (typed.length > 0)
                typed = typed.slice(0, -1);
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            // Enter mid-test does nothing; results screen handles restart above.
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Space) {
            submitWord();
            event.accepted = true;
            return;
        }
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return;
        const text = event.text;
        if (text && text.length === 1 && text >= " ") {
            handleChar(text);
            event.accepted = true;
        }
    }

    IpcHandler {
        target: "typer"

        function toggle(): void {
            root.toggleCentered();
        }

        function open(): void {
            root.openCentered();
        }

        function close(): void {
            root.closePanel();
        }
    }
}
