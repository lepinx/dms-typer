import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.Plugins
import qs.Modals.Common
import "TyperWords.js" as WordLists
import "TyperEngine.js" as Engine

// Daemon surface: owns the typing panel (a DModal), the `typer` IPC target
// and the per-day stats. The bar widget reads today's best through the
// plugin global var "todayBest", which this surface keeps current.
PluginComponent {
    id: root

    property var popoutService: null

    // Keystrokes land on the modal's own focus scope; Escape reaches this
    // handler before the modal host's default close, so the panel owns it.
    readonly property alias modalFocusScope: typerModal.modalFocusScope

    // Panel size in units of the word font size, so it tracks the font scale:
    // 620x340 at fontScale 1. modalHeight is only the pre-layout default; the
    // panel binds it to its content.
    readonly property real panelWidth: Math.round(Theme.fontSizeXLarge * 31)
    readonly property real panelHeight: Math.round(Theme.fontSizeXLarge * 17)

    modalFocusScope.Keys.onPressed: event => root.handleKey(event)

    // Session defaults come from the plugin settings; the panel selectors
    // override them per session.
    property string language: "en"
    property string mode: "time"
    property int lengthIndex: 1
    readonly property var languageOptions: ["en", "es"]
    readonly property var timeOptions: Engine.TIME_OPTIONS
    readonly property var wordOptions: Engine.WORD_OPTIONS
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
    // Mirrors Engine.bestToday() but changes are notified, so result-screen
    // text bindings re-evaluate.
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

    Component.onCompleted: loadStats()
    onPluginServiceChanged: loadStats()

    PluginGlobalVar {
        id: todayBestVar

        varName: "todayBest"
        defaultValue: 0
    }

    // The bar pill shows today's best, so it has to drop to 0 at midnight
    // without waiting for the next finished session.
    SystemClock {
        id: dayClock

        precision: SystemClock.Hours
        onDateChanged: root.refreshTodayBest()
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
        refreshTodayBest();
    }

    function refreshTodayBest() {
        displayedBest = Engine.bestToday(stats, Engine.todayKey());
        todayBestVar.set(displayedBest);
    }

    function saveResult(wpm) {
        if (!pluginService)
            return;
        const outcome = Engine.recordResult(stats, {
            now: new Date(),
            language: language,
            wpm: wpm
        });
        stats = outcome.stats;
        pluginService.savePluginState(pluginId, "stats", stats);
        displayedBest = Engine.bestToday(stats, outcome.dayKey);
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
        queue = Engine.buildQueue(Engine.queueCount(mode, length), WordLists[language] || WordLists.en);
    }

    function extendQueue() {
        for (let i = 0; i < 20; i++)
            queue.push(randomWord());
    }

    function resetSession() {
        typerModal.contentLoader?.item?.resetScroll?.();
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

    function liveWpm() {
        return Engine.wpm(correctChars, elapsedMs);
    }

    function liveAccuracy() {
        return Engine.accuracy(correctWords, attemptedWords);
    }

    function finish() {
        if (sessionState !== "typing" || !typerModal.shouldBeVisible)
            return;
        clockTimer.stop();
        caretTimer.stop();
        elapsedMs = Date.now() - startMs;
        lastWpm = Engine.wpm(correctChars, elapsedMs);
        lastAcc = Engine.accuracy(correctWords, attemptedWords);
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
        const outcome = Engine.submitOutcome(target, typed);
        attemptedWords++;
        if (outcome.correct) {
            correctWords++;
            correctChars += outcome.correctChars;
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

    function currentWordModel(target) {
        return Engine.currentWordModel(target, typed);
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
        typerModal.contentLoader?.item?.scrollToCurrent?.();
    }

    // ------------------------------------------------------------------
    // Panel open/close
    // ------------------------------------------------------------------

    // The modal places itself centred on the focused screen
    // (DModal positioning: "center"), whether it opens from the keybind or
    // from the bar pill.
    function openPanel() {
        prepareSession();
        typerModal.open();
    }

    function prepareSession() {
        applySettingsDefaults();
        resetSession();
        refocusKeys();
    }

    function closePanel() {
        typerModal.close();
        // An abandoned session must not fire finish() while closed.
        clockTimer.stop();
        caretTimer.stop();
    }

    function togglePanel() {
        typerModal.shouldBeVisible ? closePanel() : openPanel();
    }

    function refocusKeys() {
        typerModal.modalFocusScope.forceActiveFocus();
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

    DModal {
        id: typerModal

        layerNamespace: "dms:plugins:typer"
        positioning: "center"
        modalWidth: root.panelWidth
        modalHeight: root.panelHeight
        enableShadow: true
        closeOnEscapeKey: true
        closeOnBackgroundClick: true
        onBackgroundClicked: root.closePanel()
        // DMS also closes modals itself, e.g. ModalManager when another modal
        // or a popout opens; that path skips closePanel(), so an abandoned
        // session must not keep its timers running or reach finish().
        onShouldBeVisibleChanged: {
            if (shouldBeVisible)
                return;
            clockTimer.stop();
            caretTimer.stop();
        }
        onOpened: root.refocusKeys()
        content: Component {
            TyperPanel {
                daemon: root
                modal: typerModal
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
            root.togglePanel();
        }

        function open(): void {
            root.openPanel();
        }

        function close(): void {
            root.closePanel();
        }
    }
}
