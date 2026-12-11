const { test } = require("node:test")
const assert = require("node:assert/strict")
const Model = require("../Model.js")

const sinkA = { id: 56, isSink: true, isStream: false, name: "hdmi" }
const sinkB = { id: 67, isSink: true, isStream: false, name: "usb" }
const stream = { id: 113, isSink: true, isStream: true, name: "spotify" }

test("streamSinkId returns linked sink id", () => {
  const lgs = [{ source: stream, target: sinkB }]
  assert.equal(Model.streamSinkId(stream, lgs), "67")
})
test("streamSinkId returns empty when unlinked (init state)", () => {
  assert.equal(Model.streamSinkId(stream, []), "")
})
test("streamSinkId ignores links to other streams", () => {
  const lgs = [{ source: stream, target: { id: 9, isSink: true, isStream: true } }]
  assert.equal(Model.streamSinkId(stream, lgs), "")
})
test("sinkOptions puts Default first then one per sink", () => {
  const opts = Model.sinkOptions([sinkA, sinkB], n => n.name.toUpperCase())
  assert.deepEqual(opts, [
    { value: "default", label: "Default" },
    { value: "56", label: "HDMI" },
    { value: "67", label: "USB" },
  ])
})

test("sinkOptions labels Default with the linked sink when given", () => {
  const opts = Model.sinkOptions([sinkA], n => n.name, "Default (hdmi)")
  assert.deepEqual(opts[0], { value: "default", label: "Default (hdmi)" })
})

test("parsePinnedTargets maps node id to target serial from pw-metadata output", () => {
  const text = [
    "Found \"default\" metadata 29",
    "update: id:113 key:'target.object' value:'9048' type:'Spa:Id'",
    "update: id:106 key:'target.node' value:'-1' type:'Spa:Id'",
    "update: id:111 key:'target.object' value:'-1' type:'Spa:Id'",
    "update: id:133 key:'target.object' value:'70' type:'Spa:Id'",
  ].join("\n")
  assert.deepEqual(Model.parsePinnedTargets(text), { "113": "9048", "133": "70" })
})

test("parsePinnedTargets returns empty object for empty or garbage input", () => {
  assert.deepEqual(Model.parsePinnedTargets(""), {})
  assert.deepEqual(Model.parsePinnedTargets(undefined), {})
  assert.deepEqual(Model.parsePinnedTargets("nonsense\n"), {})
})

test("streamIsPinned is true only when the stream has a non -1 target.object", () => {
  const pinned = { "113": "9048" }
  assert.equal(Model.streamIsPinned(stream, pinned), true)
  assert.equal(Model.streamIsPinned({ id: 106 }, pinned), false)
  assert.equal(Model.streamIsPinned(stream, {}), false)
})

test("pathFromUrl strips file:// and percent-decodes", () => {
  assert.equal(Model.pathFromUrl("file:///home/a%20b/plugins/x/stream-move"), "/home/a b/plugins/x/stream-move")
  assert.equal(Model.pathFromUrl("file:///home/caf%C3%A9/s"), "/home/café/s")
})
