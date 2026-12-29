// Pure typing-test logic: word queue, per-character state, WPM/accuracy and
// the per-day stats. No QML ids or theme here, so tests/engine.test.js runs it
// in node.
.pragma library

var TIME_OPTIONS = [15, 30, 60];
var WORD_OPTIONS = [15, 25, 50];
var KEEP_DAYS = 60;

function dateKey(date) {
    const month = String(date.getMonth() + 1).padStart(2, "0");
    const day = String(date.getDate()).padStart(2, "0");
    return date.getFullYear() + "-" + month + "-" + day;
}

function todayKey(now) {
    return dateKey(now || new Date());
}

function bestToday(stats, dayKey) {
    const day = stats && stats.days && stats.days[dayKey];
    if (!day || !day.best)
        return 0;
    let best = 0;
    for (const lang in day.best) {
        if (typeof day.best[lang] === "number" && day.best[lang] > best)
            best = day.best[lang];
    }
    return best;
}

// Records one finished session: per day and per language the best WPM and the
// test count, the last WPM per language, and no day older than keepDays.
function recordResult(stats, result) {
    const now = result.now || new Date();
    const dayKey = dateKey(now);
    const days = Object.assign({}, stats && stats.days);
    const last = Object.assign({}, stats && stats.last);
    const previous = days[dayKey] || {
        tests: 0,
        best: {}
    };
    const day = {
        tests: (previous.tests || 0) + 1,
        best: Object.assign({}, previous.best)
    };
    if (result.wpm > (day.best[result.language] || 0))
        day.best[result.language] = result.wpm;
    days[dayKey] = day;
    last[result.language] = result.wpm;

    const keepDays = result.keepDays === undefined ? KEEP_DAYS : result.keepDays;
    const cutoff = dateKey(new Date(now.getTime() - keepDays * 86400000));
    for (const key of Object.keys(days))
        if (key < cutoff)
            delete days[key];

    return {
        dayKey: dayKey,
        stats: {
            days: days,
            last: last
        }
    };
}

function queueCount(mode, length) {
    return mode === "words" ? length : length * 4;
}

// buildQueue with an injectable random source so tests stay deterministic.
function buildQueue(count, words, pick) {
    const rand = pick || Math.random;
    const queue = [];
    for (let i = 0; i < count; i++)
        queue.push(words[Math.floor(rand() * words.length)] || "words");
    return queue;
}

function wpm(correctChars, elapsedMs) {
    const minutes = Math.max(elapsedMs, 1) / 60000;
    return Math.round((correctChars / 5) / minutes);
}

function accuracy(correctWords, attemptedWords) {
    return attemptedWords > 0 ? Math.round(correctWords / attemptedWords * 100) : 100;
}

// Per-character state of the word being typed: correct / wrong / untyped, plus
// extra typed characters past the target (wrong by definition).
function charStates(target, typed) {
    const chars = [];
    const len = Math.max(target.length, typed.length);
    for (let i = 0; i < len; i++) {
        if (i < target.length)
            chars.push({
                ch: target[i],
                state: i < typed.length ? (typed[i] === target[i] ? "correct" : "wrong") : "untyped"
            });
        else
            chars.push({
                ch: typed[i],
                state: "wrong"
            });
    }
    return chars;
}

// charStates with a caret marker at the typing position.
function currentWordModel(target, typed) {
    const chars = charStates(target, typed);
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

// A submitted word is correct only on an exact match; a correct word credits
// its letters plus the space that submitted it.
function submitOutcome(target, typed) {
    const correct = typed === target;
    return {
        correct: correct,
        correctChars: correct ? target.length + 1 : 0
    };
}
