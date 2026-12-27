// The Kayaks page: the hint at the bottom of the screen, and the /kayakrack
// editor's panel. Lua (client.lua) keeps the editor's state and does every
// change: this only shows it and passes on what is pressed and clicked.

const $ = id => document.getElementById(id)
const ask = (name, data = {}) => ugc.send({ ...data, ask: name })

let state = null
let setup = { key: "E", move: [0.05, 0.5, 0.01], turn: [5, 45, 0.5] }
let confirming = null
let allParts = false

const NUDGE_KEYS = new Set([
  "ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight", "PageUp", "PageDown",
  "q", "e", "r", "f", "z", "x",
])

function fmt(n, digits) {
  return Number(n).toFixed(digits)
}

function partLabel(p) {
  const name = p.name || `Part ${p.part}`
  const group = p.group === "roof" ? "Roof: " : p.group === "truckbed" ? "Bed: " : ""
  return `${p.layout ? "● " : ""}${p.new ? "NEW " : ""}${group}${name}`
}

// Lua sends an empty table as {}, not [].
const list = v => Array.isArray(v) ? v : Object.values(v || {})

function show() {
  const s = state && { ...state, parts: list(state.parts), slots: list(state.slots) }
  $("panel").hidden = !s || !s.open
  if (!s || !s.open) return
  $("model").textContent = s.model
  // An offscreen page can't open a <select>'s list, so the parts are a list
  // of our own: racks, parts with a layout, new parts, and the one picked;
  // the rest behind "All parts".
  const short = p => p.group || p.layout || p.new || p.part === s.part || p.part === s.parts[0].part
  const shown = allParts ? s.parts : s.parts.filter(short)
  $("parts").replaceChildren(...shown.map(p => {
    const li = document.createElement("li")
    li.textContent = partLabel(p)
    li.classList.toggle("selected", p.part === s.part)
    li.onclick = () => { if (p.part !== s.part) ask("pick", { part: p.part }) }
    return li
  }))
  const hidden = s.parts.length - s.parts.filter(short).length
  $("all-parts").hidden = hidden === 0
  $("all-parts").textContent = allParts ? "Racks only" : `All parts (${hidden} more)`
  $("saved").textContent = s.saved ? (s.dirty ? "saved layout, changed" : "saved layout") : (s.dirty ? "not saved" : "no layout yet")
  $("slots").replaceChildren(...s.slots.map((slot, i) => {
    const li = document.createElement("li")
    const [x, y, z] = slot.offset
    const [p, r, h] = slot.rotation
    li.textContent = `${fmt(x, 2)}, ${fmt(y, 2)}, ${fmt(z, 2)} m · ${fmt(p, 1)}°, ${fmt(r, 1)}°, ${fmt(h, 1)}°`
    li.classList.toggle("selected", i + 1 === s.selected)
    li.onclick = () => ask("select", { index: i + 1 })
    return li
  }))
  const slot = s.selected ? s.slots[s.selected - 1] : null
  $("edit").hidden = !slot
  for (const input of document.querySelectorAll("#edit input")) {
    if (!slot || document.activeElement === input) continue
    const v = slot[input.dataset.field][Number(input.dataset.axis) - 1]
    input.value = input.dataset.field === "offset" ? fmt(v, 3) : fmt(v, 2)
  }
  for (const id of ["duplicate", "mirror", "flip", "remove"]) $(id).disabled = !slot
  $("copy").disabled = s.slots.length === 0
  $("paste").disabled = !s.canPaste
  $("undo").disabled = !s.canUndo
  $("delete-layout").disabled = !s.saved
  $("steps").textContent =
    `Steps: ${setup.move[0] * 100} cm, ${setup.turn[0]}° · Shift ${setup.move[1] * 100} cm, ${setup.turn[1]}° · Ctrl ${setup.move[2] * 100} cm, ${setup.turn[2]}°`
}

ugc.onMessage(data => {
  switch (data.type) {
    case "setup":
      setup = data
      break
    case "hint":
      $("hint").hidden = !data.text
      if (data.text) {
        $("hint-key").textContent = setup.key
        $("hint-text").textContent = data.text
      }
      break
    case "editor":
      state = data.open ? data : null
      if (!data.open) $("confirm").hidden = true
      show()
      break
    case "confirm":
      confirming = data
      $("confirm-text").textContent = data.text
      $("confirm").hidden = false
      break
    case "said":
      $("said").textContent = data.text
      $("said").classList.toggle("bad", !!data.bad)
      break
  }
})

$("all-parts").onclick = () => { allParts = !allParts; show() }
$("copy").onclick = () => ask("copy")
$("paste").onclick = () => ask("paste")
$("remember").onclick = () => ask("remember")
$("add").onclick = () => ask("add")
$("duplicate").onclick = () => ask("duplicate")
$("mirror").onclick = () => ask("mirror")
$("flip").onclick = () => ask("flip")
$("remove").onclick = () => ask("remove")
$("undo").onclick = () => ask("undo")
$("save").onclick = () => ask("save")
$("delete-layout").onclick = () => ask("deleteLayout")
$("close").onclick = () => ask("close")
for (const b of document.querySelectorAll("button.zero")) {
  b.onclick = () => ask("zero", { axis: Number(b.dataset.axis) })
}
for (const input of document.querySelectorAll("#edit input")) {
  input.onchange = () => ask("set", { field: input.dataset.field, axis: Number(input.dataset.axis), value: Number(input.value) })
  input.onkeydown = e => {
    if (e.key === "Enter") input.blur()
  }
}

$("confirm-yes").onclick = () => {
  $("confirm").hidden = true
  if (confirming) ask(confirming.ask, { part: confirming.part, force: true })
  confirming = null
}
$("confirm-no").onclick = () => {
  $("confirm").hidden = true
  if (confirming && confirming.ask === "pick") show()
  confirming = null
}

document.addEventListener("keydown", e => {
  if (!state || !state.open) return
  if (e.key === "Tab") {
    e.preventDefault()
    return
  }
  if (e.key === "Escape") {
    e.preventDefault()
    if (!$("confirm").hidden) $("confirm-no").click()
    else ask("close")
    return
  }
  // Typing a number is typing, not nudging.
  if (e.target instanceof HTMLInputElement) return
  const key = e.key.length === 1 ? e.key.toLowerCase() : e.key
  if (NUDGE_KEYS.has(key)) {
    e.preventDefault()
    ask("nudge", { key, shift: e.shiftKey, ctrl: e.ctrlKey })
  }
})

// The camera: dragging on the screen (not the panel) turns it, sent at most
// every TURN_MS; the wheel there zooms.
const TURN_MS = 33
let turning = null, turned = { dx: 0, dy: 0 }, turnTimer = 0
const onScreen = target => target === document.body || target === document.documentElement

function sendTurn() {
  turnTimer = 0
  if (turned.dx || turned.dy) ask("turn", turned)
  turned = { dx: 0, dy: 0 }
}

addEventListener("pointerdown", e => {
  if (!state || !state.open || e.button !== 0 || !onScreen(e.target)) return
  turning = e.pointerId
  document.body.setPointerCapture(e.pointerId)
  document.body.classList.add("turning")
})
addEventListener("pointermove", e => {
  if (e.pointerId !== turning) return
  turned.dx += e.movementX
  turned.dy += e.movementY
  if (!turnTimer) turnTimer = setTimeout(sendTurn, TURN_MS)
})
for (const end of ["pointerup", "pointercancel"]) {
  addEventListener(end, e => {
    if (e.pointerId !== turning) return
    turning = null
    document.body.classList.remove("turning")
  })
}
addEventListener("wheel", e => {
  if (state && state.open && onScreen(e.target) && e.deltaY) ask("zoom", { by: Math.sign(e.deltaY) })
}, { passive: true })
