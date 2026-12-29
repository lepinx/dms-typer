#!/usr/bin/env node
// Typing engine: scoring, per-character state, the word queue and the daily
// stats. Also checks the shipped wordlists.
//
//   node tests/engine.test.js

const { loadModule, createSuite } = require("./harness")
const Engine = loadModule("TyperEngine.js")
const Words = loadModule("TyperWords.js")

const { check, eq, done } = createSuite("engine")

// --- per-character state ---
const states = (target, typed) => Engine.charStates(target, typed).map(c => `${c.ch}:${c.state}`).join(" ")

eq("charStates: nothing typed is all untyped", states("word", ""), "w:untyped o:untyped r:untyped d:untyped")
eq("charStates: typed prefix is correct", states("word", "wo"), "w:correct o:correct r:untyped d:untyped")
eq("charStates: a wrong key is wrong, the tail stays untyped", states("word", "wx"), "w:correct o:wrong r:untyped d:untyped")
eq("charStates: an exact match is all correct", states("word", "word"), "w:correct o:correct r:correct d:correct")
eq("charStates: characters past the target are wrong", states("word", "wordy"), "w:correct o:correct r:correct d:correct y:wrong")
eq("charStates: extra characters carry their own text", Engine.charStates("it", "its")[2].ch, "s")

// --- caret model ---
const model = (target, typed) => Engine.currentWordModel(target, typed).map(c => c.caret ? "|" : c.ch).join("")

eq("model: caret at the start", model("word", ""), "|word")
eq("model: caret mid word", model("word", "wo"), "wo|rd")
eq("model: caret after the last character", model("word", "word"), "word|")
eq("model: caret after extra characters", model("word", "wordy"), "wordy|")
eq("model: characters keep their state", Engine.currentWordModel("ab", "a").map(c => c.state || "caret").join(","), "correct,caret,untyped")

// --- scoring ---
eq("submit: exact match scores the word plus its space", JSON.stringify(Engine.submitOutcome("word", "word")), '{"correct":true,"correctChars":5}')
eq("submit: mismatch scores nothing", JSON.stringify(Engine.submitOutcome("word", "ward")), '{"correct":false,"correctChars":0}')
eq("submit: a shorter prefix is not correct (no auto-advance)", Engine.submitOutcome("word", "wor").correct, false)
eq("wpm: 250 correct chars in a minute is 50 wpm", Engine.wpm(250, 60000), 50)
eq("wpm: rounds to the nearest integer", Engine.wpm(25, 6000), 50)
eq("wpm: no characters is 0 wpm", Engine.wpm(0, 0), 0)
eq("accuracy: no attempts is 100%", Engine.accuracy(0, 0), 100)
eq("accuracy: 2 of 3 words", Engine.accuracy(2, 3), 67)
eq("accuracy: 14 of 15 words", Engine.accuracy(14, 15), 93)

// --- word queue ---
eq("queue: time mode prebuilds 4 words per second", Engine.queueCount("time", 30), 120)
eq("queue: words mode builds the exact count", Engine.queueCount("words", 15), 15)
eq("queue: picks from the given list", Engine.buildQueue(3, ["alpha", "beta"], () => 0.99).join(","), "beta,beta,beta")
eq("queue: an empty list falls back to a word", Engine.buildQueue(1, [], () => 0)[0], "words")

// --- shipped wordlists ---
const en = Words.en, es = Words.es
eq("words: english count", en.length, 1000)
eq("words: spanish count", es.length, 1000)
check("words: unique per language", new Set(en).size === en.length && new Set(es).size === es.length, "duplicate word found")
check("words: plain letters only", en.every(w => /^[a-z]+$/.test(w)) && es.every(w => /^[a-zñ]+$/.test(w)), "unexpected character")

// --- daily stats ---
const when = day => new Date(`${day}T12:00:00`)
const base = { days: {}, last: {} }

eq("dateKey: zero padded", Engine.dateKey(new Date(2026, 0, 5, 12)), "2026-01-05")
let r = Engine.recordResult(base, { now: when("2026-12-29"), language: "en", wpm: 60 })
eq("stats: records the day", r.dayKey, "2026-12-29")
eq("stats: first result sets the best", r.stats.days["2026-12-29"].best.en, 60)
eq("stats: counts tests", r.stats.days["2026-12-29"].tests, 1)
eq("stats: keeps the last wpm per language", r.stats.last.en, 60)
check("stats: does not mutate the input", !("2026-12-29" in base.days), "input stats changed")
r = Engine.recordResult(r.stats, { now: when("2026-12-29"), language: "en", wpm: 50 })
eq("stats: a lower score keeps the best", r.stats.days["2026-12-29"].best.en, 60)
eq("stats: tests keep counting", r.stats.days["2026-12-29"].tests, 2)
r = Engine.recordResult(r.stats, { now: when("2026-12-29"), language: "es", wpm: 75 })
eq("stats: best is per language", JSON.stringify(r.stats.days["2026-12-29"].best), '{"en":60,"es":75}')
eq("stats: bestToday takes the day maximum", Engine.bestToday(r.stats, "2026-12-29"), 75)
eq("stats: bestToday for an unknown day is 0", Engine.bestToday(r.stats, "2026-12-28"), 0)
r = Engine.recordResult(r.stats, { now: when("2026-12-30"), language: "en", wpm: 80 })
r = Engine.recordResult(r.stats, { now: when("2027-03-01"), language: "en", wpm: 70 })
const kept = Object.keys(r.stats.days)
check("stats: days older than 60 are pruned", !kept.includes("2026-12-29") && !kept.includes("2026-12-30"), JSON.stringify(kept))
eq("stats: today survives the prune", r.stats.days["2027-03-01"].best.en, 70)
r = Engine.recordResult(r.stats, { now: when("2027-03-01"), language: "es", wpm: 40 })
eq("stats: a second language joins the same day", Object.keys(r.stats.days["2027-03-01"].best).sort().join(","), "en,es")

done()
