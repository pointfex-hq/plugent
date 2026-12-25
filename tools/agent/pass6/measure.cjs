// Usage: node measure.cjs before.json after.json > tokens.csv
// Use js-tiktoken via NODE_PATH or a local install. No network calls.
const fs = require('node:fs')
const assert = require('node:assert/strict')
const enc = require('js-tiktoken').getEncoding('o200k_base')
const read = path => JSON.parse(fs.readFileSync(path, 'utf8'))
const before = read(process.argv[2])
const after = read(process.argv[3])
assert.equal(before.length, 33)
assert.equal(after.length, before.length)
console.log('case,pass5_tokens,pass6_tokens,delta,pass5_bytes,pass6_bytes')
before.forEach((body, i) => {
  const old = JSON.parse(body)
  const current = JSON.parse(after[i])
  assert.deepEqual(current.tools, old.tools)
  assert.equal(old.messages.at(-1).content, current.messages.at(-1).content)
  assert.equal(old.model, current.model)
  const a = enc.encode(body).length
  // Imported field keys and their iteration order vary on independent schema loads.
  // Hold equivalent R0 objects fixed while retaining genuine availability changes.
  const prefix = 'Untrusted public tool data (JSON): '
  const parse = text => JSON.parse(text.slice(prefix.length), (key, value) =>
    key === 'key' && typeof value === 'string' && value.startsWith('f_') ? '<field>' : value)
  current.messages.forEach((msg, j) => {
    if (!msg.content.startsWith(prefix)) return
    const previous = old.messages[j].content
    const baseline = parse(previous)
    const raw = parse(msg.content)
    let aligned = msg.content
    for (const [index, item] of (raw.details || []).entries()) {
      const labels = baseline.details[index].option_labels || {}
      for (const [key, label] of Object.entries(item.option_labels || {})) {
        const same = Object.keys(labels).filter(k => labels[k] === label)
        assert.equal(same.length, 1)
        aligned = aligned.replaceAll(key, same[0])
      }
    }
    const fresh = parse(aligned)
    for (const [index, item] of (fresh.details || []).entries()) {
      for (const key of ['status', 'available_stock']) {
        if (Object.hasOwn(item, key)) baseline.details[index][key] = item[key]
      }
    }
    assert.deepEqual(baseline, fresh)
    if (Buffer.byteLength(previous) === Buffer.byteLength(msg.content)) msg.content = previous
  })
  const paired = JSON.stringify(current)
  const b = enc.encode(paired).length
  const id = i < 15 ? 'A' + (i + 1) : 'B' + (i - 14)
  console.log([id, a, b, b - a, Buffer.byteLength(body), Buffer.byteLength(paired)].join(','))
})
