// Shared helpers for the Node suites: load a `.pragma library` module and
// record and report checks.

const fs = require("fs")
const path = require("path")

const repoRoot = path.join(__dirname, "..")
const read = file => fs.readFileSync(path.join(repoRoot, file), "utf8")

// Evaluates a QML JavaScript library and returns every top-level function and
// variable it declares.
function loadModule(file) {
  const src = read(file).replace(/^\.pragma library\s*$/m, "")
  const names = new Set()
  for (const m of src.matchAll(/^(?:function\s+(\w+)|(?:var|const|let)\s+(\w+))/gm)) names.add(m[1] || m[2])
  const exports = {}
  new Function("exports", src + "\n" + [...names].map(n => `exports.${n} = ${n}`).join("\n"))(exports)
  return exports
}

function createSuite(name) {
  let pass = 0
  const failures = []
  const check = (label, ok, detail) => ok ? pass++ : failures.push(`${label}\n    ${detail}`)
  const eq = (label, actual, expected) =>
    check(label, actual === expected, `expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`)
  const done = () => {
    console.log(`${name}: ${pass} passed, ${failures.length} failed`)
    if (failures.length) {
      console.error("\nFAILURES:\n  " + failures.join("\n  "))
      process.exit(1)
    }
  }
  return { check, eq, done }
}

module.exports = { read, loadModule, createSuite }
