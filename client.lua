-- The half of Kayaks in the player's game: carrying a kayak on the shoulder,
-- loading it into a slot on a car's rack, taking it off, putting it down,
-- and the /kayakrack editor that places the slots. The server keeps the
-- layouts (server.lua).
--
-- The game's own prompt and carry pose (game.lua) are used where the game
-- allows them; the hint and a plain carry stand in where it doesn't.
--
-- Core shares what this does without being told (gta6-ugc-mp N294): a kayak
-- fixed on the player's ped is theirs while they hold it, and one fixed on
-- anyone's parked car goes to that car's owner. A kayak taken off a car is
-- just fixed on the ped: core takes it off the car for everyone.

local ORDER = 2           -- rotations are { x = pitch, y = roll, z = heading }, radians
local RAD = math.pi / 180
local NONE = "0x00000000" -- the part of a layout for a rack the model always has
local DRIVER = -1
local GRACE = 1000        -- ms a held kayak may take to be ours before letting go
local SCAN_EVERY = 500    -- ms
local MOST_UNDO = 100

-- Kept from sprinting, jumping, taking cover, aiming and the weapon wheel
-- while carrying. GTA VI names controls by the joaat of their name. Getting
-- in (F) is blocked too in a plain carry; with the game's prompts, F is
-- theirs, and getting in ends the game's carry, which puts the kayak down.
local BLOCKED = {}
for i, name in ipairs({ "SPRINT", "JUMP", "COVER", "AIM", "ATTACK", "SELECT_WEAPON" }) do
    BLOCKED[i] = Hash.joaat("INPUT_" .. name)
end
local ENTER = Hash.joaat("INPUT_ENTER")

local function me()
    return PLAYER.PlayerPedId()
end

-- Numbers and turns -----------------------------------------------------------------
-- Orientations as unit quaternions { x, y, z, w }, world from entity.

local function qmul(a, b)
    return {
        a[4] * b[1] + a[1] * b[4] + a[2] * b[3] - a[3] * b[2],
        a[4] * b[2] - a[1] * b[3] + a[2] * b[4] + a[3] * b[1],
        a[4] * b[3] + a[1] * b[2] - a[2] * b[1] + a[3] * b[4],
        a[4] * b[4] - a[1] * b[1] - a[2] * b[2] - a[3] * b[3],
    }
end

local function qconj(q)
    return { -q[1], -q[2], -q[3], q[4] }
end

local function qnorm(q)
    local n = math.sqrt(q[1] ^ 2 + q[2] ^ 2 + q[3] ^ 2 + q[4] ^ 2)
    if n < 1e-6 or n ~= n then
        return { 0, 0, 0, 1 }
    end
    return { q[1] / n, q[2] / n, q[3] / n, q[4] / n }
end

local function fromEuler(e)
    local sp, cp = math.sin(e.x / 2), math.cos(e.x / 2)
    local sr, cr = math.sin(e.y / 2), math.cos(e.y / 2)
    local sy, cy = math.sin(e.z / 2), math.cos(e.z / 2)
    return qnorm(qmul({ 0, 0, sy, cy }, qmul({ sp, 0, 0, cp }, { 0, sr, 0, cr })))
end

local function toEuler(q)
    local x, y, z, w = table.unpack(qnorm(q))
    local r01 = 2 * (x * y - z * w)
    local r11 = 1 - 2 * (x * x + z * z)
    local r20 = 2 * (x * z - y * w)
    local r21 = 2 * (y * z + x * w)
    local r22 = 1 - 2 * (x * x + y * y)
    return { x = math.asin(math.max(-1, math.min(1, r21))), y = math.atan(-r20, r22), z = math.atan(-r01, r11) }
end

local function turn(q, v)
    local p = qmul(qmul(q, { v[1], v[2], v[3], 0 }), qconj(q))
    return { p[1], p[2], p[3] }
end

local function poseOf(e)
    local at = ENTITY.GetEntityCoords(e, true)
    return { pos = { at.x, at.y, at.z }, rot = fromEuler(ENTITY.GetEntityRotation(e, ORDER)) }
end

local function relative(parent, child)
    local back = qconj(parent.rot)
    local d = { child.pos[1] - parent.pos[1], child.pos[2] - parent.pos[2], child.pos[3] - parent.pos[3] }
    return { pos = turn(back, d), rot = qnorm(qmul(back, child.rot)) }
end

local function compose(parent, rel)
    local d = turn(parent.rot, rel.pos)
    return {
        pos = { parent.pos[1] + d[1], parent.pos[2] + d[2], parent.pos[3] + d[3] },
        rot = qnorm(qmul(parent.rot, rel.rot)),
    }
end

local function apart(a, b)
    return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
end

-- Degrees (pitch, roll, heading) as the game's radians.
local function eulerOf(deg)
    return { x = deg[1] * RAD, y = deg[2] * RAD, z = deg[3] * RAD }
end

local function vec(v)
    return { x = v[1], y = v[2], z = v[3] }
end

-- A slot or a carry pose as a pose in its parent's frame.
local function relOf(place)
    return { pos = place.offset, rot = fromEuler(eulerOf(place.rotation)) }
end

-- Fixes `child` on `parent`'s root at `place` (offset, rotation in degrees).
local function fix(child, parent, place)
    ENTITY.AttachEntityToEntity(child, parent, 0, vec(place.offset), eulerOf(place.rotation), false, false, false, false, ORDER)
end

-- Loads -------------------------------------------------------------------------------

local loadOf = {}         -- model key -> { name, load }
for name, load in pairs(LOADS) do
    for _, m in ipairs(load.models) do
        loadOf[Hash.modelKey(m)] = { name = name, load = load }
    end
end
local KAYAK = Hash.modelKey(LOADS.kayak.models[1])

local function modelHex(key)
    return ("0x%016X"):format(key)
end

local function partHex(part)
    return ("0x%08X"):format(part & 0xFFFFFFFF)
end

-- Layouts, from the server -------------------------------------------------------------

local layouts = {}        -- "<model>_<part>" -> layout
local withParts = {}      -- model hex -> layouts on parts it has
local mayEdit = false

local function layoutKey(model, part)
    return model .. "_" .. part
end

local function learn(layout)
    layouts[layoutKey(layout.model, layout.part)] = layout
    if layout.part ~= NONE then
        withParts[layout.model] = (withParts[layout.model] or 0) + 1
    end
end

local function unlearn(model, part)
    local key = layoutKey(model, part)
    if layouts[key] and part ~= NONE then
        withParts[model] = (withParts[model] or 1) - 1
    end
    layouts[key] = nil
end

local function partsOf(car)
    local ok, parts = pcall(Vehicles.parts, car)
    if not ok then
        Log.warn("kayaks: Vehicles.parts: " .. tostring(parts))
    end
    return ok and parts or {}
end

-- Every slot of `car`: those of each layout that fits its model and its
-- fitted parts. { layout, index, slot }.
local function slotsOf(car)
    local model = modelHex(ENTITY.GetEntityModel(car))
    local out = {}
    local function add(layout)
        if layout then
            for i, slot in ipairs(layout.slots) do
                out[#out + 1] = { layout = layout, index = i, slot = slot }
            end
        end
    end
    add(layouts[layoutKey(model, NONE)])
    if (withParts[model] or 0) > 0 then
        for _, part in ipairs(partsOf(car)) do
            add(layouts[layoutKey(model, partHex(part))])
        end
    end
    return out
end

-- Where each kayak fixed on `car` sits, in the car's frame.
local function loadsOn(car, kayaks)
    local carPose, out = poseOf(car), {}
    for _, k in ipairs(kayaks) do
        if k.on == car then
            out[#out + 1] = { handle = k.handle, at = relative(carPose, poseOf(k.handle)).pos }
        end
    end
    return out
end

-- The free slot on `car` that fits `load`, nearest `from`, or nil.
local function freeSlot(car, load, from, kayaks)
    local taken, carPose = loadsOn(car, kayaks), poseOf(car)
    local best, bestD
    for _, s in ipairs(slotsOf(car)) do
        local free = s.slot.fits == load
        for _, k in ipairs(taken) do
            if apart(k.at, s.slot.offset) < CONFIG.takenWithin then
                free = false
            end
        end
        if free then
            local d = apart(compose(carPose, relOf(s.slot)).pos, from)
            if not bestD or d < bestD then
                best, bestD = s.slot, d
            end
        end
    end
    return best
end

-- What is near ------------------------------------------------------------------------

local carrying            -- { handle, load, since, pose } while the ped holds one
local action              -- what E does now: { kind, kayak, car, slot }
local ghosts = {}         -- the editor's, never kayaks to carry: handle -> true
local editing             -- the editor's state, while it is open

local function inCar(ped)
    return PED.IsPedInAnyVehicle(ped, false, false, false)
end

local function driven(car)
    local d = VEHICLE.GetPedInVehicleSeat(car, DRIVER)
    return d ~= 0 and d ~= nil
end

local function look()
    local ped = me()
    local at = ENTITY.GetEntityCoords(ped, true)
    local here = { at.x, at.y, at.z }
    local ok, near = pcall(Vehicles.nearby)
    local kayaks, cars = {}, {}
    for _, v in ipairs(ok and near or {}) do
        if v ~= 0 and not ghosts[v] and ENTITY.DoesEntityExist(v) then
            local p = ENTITY.GetEntityCoords(v, true)
            local d = apart({ p.x, p.y, p.z }, here)
            local model = ENTITY.GetEntityModel(v)
            if loadOf[model] then
                kayaks[#kayaks + 1] = { handle = v, d = d, on = ENTITY.GetEntityAttachedTo(v), load = loadOf[model].name }
            elseif d < CONFIG.carReach + 3 then
                cars[#cars + 1] = { handle = v, d = d }
            end
        end
    end
    table.sort(kayaks, function(a, b) return a.d < b.d end)
    table.sort(cars, function(a, b) return a.d < b.d end)
    return ped, here, kayaks, cars
end

-- What E would do now, or nil.
local function choose()
    local ped, here, kayaks, cars = look()
    if inCar(ped) or editing then
        return nil
    end
    if carrying then
        for _, c in ipairs(cars) do
            if c.d < CONFIG.carReach and c.handle ~= carrying.handle and not driven(c.handle) then
                local slot = freeSlot(c.handle, carrying.load, here, kayaks)
                if slot then
                    return { kind = "load", car = c.handle, slot = slot, kayak = carrying.handle }
                end
            end
        end
        return { kind = "down", kayak = carrying.handle }
    end
    local isCar = {}
    for _, c in ipairs(cars) do
        isCar[c.handle] = c
    end
    for _, k in ipairs(kayaks) do
        if k.on == 0 and k.d < CONFIG.pickReach then
            local empty = VEHICLE.IsVehicleSeatFree(k.handle, DRIVER)
            -- On water it is for paddling: F gets in.
            if empty and not ENTITY.IsEntityInWater(k.handle) then
                return { kind = "pick", kayak = k.handle, load = k.load }
            end
        elseif isCar[k.on] and k.d < CONFIG.carReach and not driven(k.on) then
            return { kind = "take", kayak = k.handle, car = k.on, load = k.load }
        end
    end
    return nil
end

local HINTS = {
    pick = "Pick up kayak",
    take = "Take kayak off",
    load = "Load kayak",
    down = "Put down",
}

-- The page: hints, and the editor's panel -------------------------------------------------

local opened = false

local function send(kind, data)
    if not opened then
        opened = true
        UI.open("ui/kayaks.html")
        UI.send({ type = "setup", key = CONFIG.key, move = CONFIG.move, turn = CONFIG.turn })
    end
    data = data or {}
    data.type = kind
    UI.send(data)
end

local shownHint

local function hint(text)
    if text ~= shownHint then
        shownHint = text
        if text or opened then
            send("hint", { text = text or false })
        end
    end
end

local function say(text, bad)
    if opened or editing then
        send("said", { text = text, bad = bad == true })
    end
    if bad then
        Log.warn(text)
    else
        Log.info(text)
    end
end

-- Carrying ------------------------------------------------------------------------------

-- The kayak goes on the shoulder at once; the game's carry pose follows when
-- the ped for it is made (game.lua), and a plain carry stays if it isn't.
local function pickUp(kayak, load)
    local ped = me()
    fix(kayak, ped, LOADS[load].carry)
    ENTITY.SetEntityNoCollisionEntity(kayak, ped, true)
    local held = { handle = kayak, load = load, since = Timer.now() }
    carrying = held
    if ShoulderCarry.works then
        Thread.spawn(function()
            local pose = ShoulderCarry.start()
            if carrying == held then
                held.pose = pose
            else
                ShoulderCarry.stop(pose)
            end
        end)
    end
end

local function letGo()
    local held = carrying
    carrying = nil
    ShoulderCarry.stop(held.pose)
    return held.handle
end

local function loadOn(car, slot)
    local kayak = letGo()
    fix(kayak, car, slot)
    ENTITY.SetEntityNoCollisionEntity(kayak, car, true)
end

local function putDown()
    local ped = me()
    local kayak = letGo()
    ENTITY.DetachEntity(kayak, true, true)
    local at = ENTITY.GetOffsetFromEntityInWorldCoords(ped, { x = 0, y = 1.5, z = -0.5 })
    ENTITY.SetEntityCoords(kayak, at, false, false, false, false, -1.0)
    ENTITY.SetEntityRotation(kayak, { x = 0, y = 0, z = ENTITY.GetEntityHeading(ped) + math.pi / 2 }, ORDER, true)
    pcall(VEHICLE.SetVehicleOnGroundProperly, kayak, false, 0, false)
end

-- What the game's prompt or the hint offers for `a`.
local function offer(a)
    if not a or (a.kind == "down" and carrying and carrying.pose) then
        -- Carrying in the game's pose, its own Drop and Throw are offered.
        GamePrompt.clear()
        hint(nil)
    elseif a.kind ~= "down" and GamePrompt.show(a.kind, a.kind == "load" and a.car or a.kayak) then
        hint(nil)
    else
        GamePrompt.clear()
        hint(HINTS[a.kind])
    end
end

-- E, or the game's prompt: whatever `choose` says.
local function act()
    local a = choose()
    if not a then
        return
    end
    if a.kind == "pick" or a.kind == "take" then
        pickUp(a.kayak, a.load)
    elseif a.kind == "load" then
        loadOn(a.car, a.slot)
    elseif a.kind == "down" then
        putDown()
    end
    action = choose()
    offer(action)
end

Commands.register {
    name = "kayak",
    help = "Pick up a kayak, load it on a car's rack, take it off, or put it down",
    key = CONFIG.key,
    run = act,
}

-- Each frame while carrying: the ped can't run, jump or get in, and the kayak
-- stays clear of it. Once it is not on the ped any more (let go by the game,
-- the server or a death), carrying stops.
local function carry()
    local ped = me()
    local k = carrying.handle
    for _, control in ipairs(BLOCKED) do
        PAD.DisableControlAction(0, control, true)
    end
    if not carrying.pose then
        PAD.DisableControlAction(0, ENTER, true)
    end
    if not ENTITY.DoesEntityExist(k) then
        letGo()
        return
    end
    ENTITY.SetEntityNoCollisionEntity(k, ped, true)
    if PED.IsPedDeadOrDying(ped, true) then
        letGo()
        ENTITY.DetachEntity(k, true, true)
        return
    end
    if Timer.now() - carrying.since > GRACE and ENTITY.GetEntityAttachedTo(k) ~= ped then
        letGo()
        return
    end
    if carrying.pose then
        ENTITY.SetEntityNoCollisionEntity(k, carrying.pose.ped, true)
        local state = ShoulderCarry.state(carrying.pose)
        if state == "ended" then
            putDown() -- the game's Drop or Throw
        elseif state == "failed" then
            ShoulderCarry.stop(carrying.pose)
            carrying.pose = nil
        end
    end
end

-- Nobody gets in a kayak that is on a car or on someone's shoulder.
local function keepOut()
    local ped = me()
    local entering = PED.GetVehiclePedIsEntering(ped, false)
    if entering ~= 0 and entering ~= nil and loadOf[ENTITY.GetEntityModel(entering)]
        and ENTITY.GetEntityAttachedTo(entering) ~= 0 then
        TASK.ClearPedTasks(ped, false, false)
    end
end

-- The editor --------------------------------------------------------------------------------
-- editing = { car, model, part, slots, selected, undo, dirty, parts, ghosts }

local remembered = {}     -- model hex -> { part hex = true }, from "Remember parts"

local function copySlots(slots)
    local out = {}
    for i, s in ipairs(slots) do
        out[i] = { offset = { s.offset[1], s.offset[2], s.offset[3] }, rotation = { s.rotation[1], s.rotation[2], s.rotation[3] }, fits = s.fits }
    end
    return out
end

local function wrap(deg)
    deg = (deg + 180) % 360 - 180
    return deg == -180 and 180 or deg
end

local function round(n, step)
    return math.floor(n / step + 0.5) * step
end

-- Racks this mod knows the names of, for the car's model: part hex ->
-- { name, group }.
local function rackNames(model)
    local out = {}
    for name, rows in pairs(RACKS.models) do
        if modelHex(Hash.modelKey(name)) == model then
            for _, row in ipairs(rows) do
                out[partHex(Hash.joaat(name .. "_" .. row[2]))] = { name = row[3], group = row[1] }
            end
        end
    end
    for _, row in ipairs(RACKS.shared) do
        out[partHex(Hash.joaat(row[2]))] = { name = row[3], group = row[1] }
    end
    return out
end

local GROUPS = { roof = 1, truckbed = 2 }

local function partList(e)
    local names = rackNames(e.model)
    local list = { { part = NONE, name = "No part (always on the car)", layout = layouts[layoutKey(e.model, NONE)] ~= nil } }
    local others = {}
    local seen = remembered[e.model]
    for _, p in ipairs(partsOf(e.car)) do
        local hex = partHex(p)
        local known = names[hex]
        local row = {
            part = hex,
            name = known and known.name or nil,
            group = known and known.group or nil,
            layout = layouts[layoutKey(e.model, hex)] ~= nil,
            new = seen ~= nil and not seen[hex],
        }
        others[#others + 1] = row
    end
    table.sort(others, function(a, b)
        local ga, gb = GROUPS[a.group] or 3, GROUPS[b.group] or 3
        if a.layout ~= b.layout then
            return a.layout
        end
        if a.new ~= b.new then
            return a.new
        end
        if ga ~= gb then
            return ga < gb
        end
        return a.part < b.part
    end)
    table.move(others, 1, #others, 2, list)
    return list
end

local clipboard           -- slots copied with Copy slots

local function panel()
    local e = editing
    send("editor", {
        open = true,
        model = e.model,
        part = e.part,
        parts = e.parts,
        slots = e.slots,
        selected = e.selected,
        canUndo = #e.undo > 0,
        canPaste = clipboard ~= nil,
        dirty = e.dirty,
        saved = layouts[layoutKey(e.model, e.part)] ~= nil,
    })
end

local function change(fn)
    local e = editing
    e.undo[#e.undo + 1] = { slots = copySlots(e.slots), selected = e.selected }
    if #e.undo > MOST_UNDO then
        table.remove(e.undo, 1)
    end
    fn(e)
    e.dirty = true
end

-- Where a new slot goes: on top of the car, lengthways, upside down.
local function topOf(car)
    -- The model's box comes back as the native's pointer results: the
    -- highest corner last.
    local ok, r = pcall(function() return { MISC.GetModelDimensions(ENTITY.GetEntityModel(car)) } end)
    local high = ok and r[#r]
    local z = type(high) == "table" and tonumber(high.z) or 1.5
    return { 0, 0, round(z + 0.15, 0.01) }
end

local NUDGE = {
    ArrowUp = { "offset", 2, 1 },
    ArrowDown = { "offset", 2, -1 },
    ArrowRight = { "offset", 1, 1 },
    ArrowLeft = { "offset", 1, -1 },
    PageUp = { "offset", 3, 1 },
    PageDown = { "offset", 3, -1 },
    q = { "rotation", 3, 1 },
    e = { "rotation", 3, -1 },
    r = { "rotation", 1, 1 },
    f = { "rotation", 1, -1 },
    z = { "rotation", 2, 1 },
    x = { "rotation", 2, -1 },
}

local asks = {}

function asks.pick(d)
    local e = editing
    if type(d.part) ~= "string" or (e.dirty and not d.force) then
        return send("confirm", { ask = "pick", part = d.part, text = "Drop the changes to this layout?" })
    end
    e.part = d.part
    local layout = layouts[layoutKey(e.model, e.part)]
    e.slots = layout and copySlots(layout.slots) or {}
    e.selected = #e.slots > 0 and 1 or nil
    e.undo, e.dirty = {}, false
end

function asks.add()
    local e = editing
    if #e.slots >= CONFIG.mostSlots then
        return say(("At most %d slots."):format(CONFIG.mostSlots), true)
    end
    change(function()
        e.slots[#e.slots + 1] = { offset = topOf(e.car), rotation = { 0, 180, 0 }, fits = "kayak" }
        e.selected = #e.slots
    end)
end

function asks.select(d)
    local i = math.tointeger(d.index)
    if i and editing.slots[i] then
        editing.selected = i
    end
end

function asks.nudge(d)
    local e = editing
    local s = e.selected and e.slots[e.selected]
    local how = NUDGE[d.key] or NUDGE[type(d.key) == "string" and d.key:lower() or ""]
    if not s or not how then
        return
    end
    local size = d.shift and 2 or d.ctrl and 3 or 1
    local field, axis, sign = how[1], how[2], how[3]
    change(function()
        if field == "offset" then
            s.offset[axis] = round(s.offset[axis] + sign * CONFIG.move[size], 0.001)
        else
            s.rotation[axis] = wrap(round(s.rotation[axis] + sign * CONFIG.turn[size], 0.01))
        end
    end)
end

function asks.set(d)
    local e = editing
    local s = e.selected and e.slots[e.selected]
    local field, axis, value = d.field, math.tointeger(d.axis), tonumber(d.value)
    if not s or (field ~= "offset" and field ~= "rotation") or not axis or axis < 1 or axis > 3 or not value or value ~= value then
        return
    end
    change(function()
        if field == "offset" then
            s.offset[axis] = math.max(-10, math.min(10, value))
        else
            s.rotation[axis] = wrap(value)
        end
    end)
end

function asks.zero(d)
    local s = editing.selected and editing.slots[editing.selected]
    local axis = math.tointeger(d.axis)
    if s and axis and s.rotation[axis] then
        change(function() s.rotation[axis] = 0 end)
    end
end

function asks.flip()
    local s = editing.selected and editing.slots[editing.selected]
    if s then
        change(function() s.rotation[2] = wrap(s.rotation[2] + 180) end)
    end
end

-- The same slot on the other side of the car: x and the turns about the
-- car's up and length mirrored.
function asks.mirror()
    local e = editing
    local s = e.selected and e.slots[e.selected]
    if not s or #e.slots >= CONFIG.mostSlots then
        return
    end
    change(function()
        e.slots[#e.slots + 1] = {
            offset = { -s.offset[1], s.offset[2], s.offset[3] },
            rotation = { s.rotation[1], wrap(-s.rotation[2]), wrap(-s.rotation[3]) },
            fits = s.fits,
        }
        e.selected = #e.slots
    end)
end

function asks.duplicate()
    local e = editing
    local s = e.selected and e.slots[e.selected]
    if not s or #e.slots >= CONFIG.mostSlots then
        return
    end
    change(function()
        local c = copySlots({ s })[1]
        c.offset[1] = round(c.offset[1] + 0.5, 0.001)
        e.slots[#e.slots + 1] = c
        e.selected = #e.slots
    end)
end

function asks.remove()
    local e = editing
    if e.selected and e.slots[e.selected] then
        change(function()
            table.remove(e.slots, e.selected)
            e.selected = #e.slots > 0 and math.min(e.selected, #e.slots) or nil
        end)
    end
end

-- Copy and paste: slots from one layout into another, even another car's.
function asks.copy()
    local e = editing
    if #e.slots == 0 then
        return say("No slots to copy.", true)
    end
    clipboard = copySlots(e.slots)
    say(("Copied %d slot%s."):format(#clipboard, #clipboard == 1 and "" or "s"))
end

function asks.paste()
    local e = editing
    if not clipboard then
        return say("Copy some slots first.", true)
    end
    if #e.slots + #clipboard > CONFIG.mostSlots then
        return say(("A layout holds at most %d slots."):format(CONFIG.mostSlots), true)
    end
    change(function()
        for _, s in ipairs(copySlots(clipboard)) do
            e.slots[#e.slots + 1] = s
        end
        e.selected = #e.slots
    end)
end

function asks.undo()
    local e = editing
    local was = table.remove(e.undo)
    if was then
        e.slots, e.selected = was.slots, was.selected
        e.dirty = true
    end
end

function asks.save()
    local e = editing
    if #e.slots == 0 then
        return say("Add a slot first, or delete the layout.", true)
    end
    Net.toServer("kayaks:save", { model = e.model, part = e.part, slots = copySlots(e.slots) })
    e.dirty = false
end

function asks.deleteLayout(d)
    local e = editing
    if not d.force then
        return send("confirm", { ask = "deleteLayout", text = "Delete this layout for everyone?" })
    end
    Net.toServer("kayaks:delete", e.model, e.part)
end

function asks.remember()
    local e = editing
    local set = {}
    for _, p in ipairs(partsOf(e.car)) do
        set[partHex(p)] = true
    end
    remembered[e.model] = set
    e.parts = partList(e)
    say("Parts remembered: fit the rack, then reopen the editor to see it marked new.")
end

-- The camera (camera.lua): dragged on the page, zoomed with the wheel.
local function pixels(n)
    return math.max(-2000, math.min(2000, n))
end

function asks.turn(d)
    local dx, dy = tonumber(d.dx), tonumber(d.dy)
    if dx and dy then
        RackCam.turn(pixels(dx), pixels(dy))
    end
end

function asks.zoom(d)
    local by = tonumber(d.by)
    if by then
        RackCam.zoom(by > 0 and 1 or by < 0 and -1 or 0)
    end
end

local function clearGhosts()
    for g in pairs(ghosts) do
        for _ = 1, 20 do
            ENTITY.SetEntityAsMissionEntity(g, true, true)
            if ENTITY.DeleteEntity(g) == 0 then
                break
            end
        end
        ghosts[g] = nil
    end
end

local function close()
    if not editing then
        return
    end
    editing = nil
    RackCam.stop()
    clearGhosts()
    send("editor", { open = false })
    UI.focus(false)
end

function asks.close(d)
    if editing.dirty and not d.force then
        return send("confirm", { ask = "close", text = "Close without saving?" })
    end
    close()
end

-- The car to edit: the one the player sits in, or the nearest within 6 m.
local function carToEdit()
    local ped = me()
    if inCar(ped) then
        return PED.GetVehiclePedIsUsing(ped, false)
    end
    local _, _, _, cars = look()
    for _, c in ipairs(cars) do
        if c.d < 6 then
            return c.handle
        end
    end
end

local function open()
    if not mayEdit then
        return say("The kayak rack editor needs kayaks.edit.", true)
    end
    local car = carToEdit()
    if not car then
        return say("Stand by a car, or sit in it, to place kayak slots on it.", true)
    end
    if carrying then
        return say("Put the kayak down first.", true)
    end
    editing = {
        car = car, model = modelHex(ENTITY.GetEntityModel(car)), part = NONE,
        slots = {}, selected = nil, undo = {}, dirty = false, ghosts = {},
    }
    editing.parts = partList(editing)
    local racks = 0
    for _, p in ipairs(editing.parts) do
        racks = racks + (p.group and 1 or 0)
    end
    Log.info(("kayaks: editing %s, %d parts on it, %d of them racks this mod knows"):format(
        editing.model, #editing.parts - 1, racks))
    asks.pick({ part = NONE })
    hint(nil)
    RackCam.start()
    panel()
    UI.focus(true)
end

Commands.register {
    name = "kayakrack",
    help = "Place where kayaks go on the car you stand by (needs kayaks.edit)",
    run = function()
        if editing then
            asks.close({})
            if editing then
                panel()
            end
        else
            open()
        end
    end,
}

Events.on("ui:message", function(_, data)
    local fn = editing and type(data) == "table" and asks[data.ask]
    if fn then
        fn(data)
        if editing then
            panel()
        end
    end
end)

-- The ghosts: a see-through kayak, made only here, for each slot, moved to
-- the car every frame. Never fixed on the car, so core never shares them.
local making = false

local function makeGhost()
    making = true
    Thread.spawn(function()
        local ok, g = pcall(function()
            local at = ENTITY.GetEntityCoords(editing.car, true)
            return Vehicles.spawn(KAYAK, { x = at.x, y = at.y, z = at.z + 3 }, 0)
        end)
        making = false
        if not ok or not g or g == 0 then
            return say("A ghost kayak couldn't be made: " .. tostring(g), true)
        end
        if not editing then
            ghosts[g] = true
            return clearGhosts()
        end
        ghosts[g] = true
        ENTITY.SetEntityAsMissionEntity(g, true, true)
        ENTITY.SetEntityCollision(g, false, false, false)
        ENTITY.FreezeEntityPosition(g, true)
        editing.ghosts[#editing.ghosts + 1] = g
    end)
end

-- What the camera looks at: the selected slot, or the middle of the roof.
local function camTarget(e, carPose)
    local s = e.slots[e.selected or 0] or { offset = topOf(e.car), rotation = { 0, 0, 0 } }
    return vec(compose(carPose, relOf(s)).pos)
end

local function showGhosts(dt)
    local e = editing
    if not ENTITY.DoesEntityExist(e.car) then
        close()
        return say("The car is gone.", true)
    end
    RackCam.update(e.car, camTarget(e, poseOf(e.car)), dt)
    if #e.ghosts < #e.slots and not making then
        makeGhost()
    end
    local carPose = poseOf(e.car)
    for i, g in ipairs(e.ghosts) do
        local s = e.slots[i]
        if s then
            local at = compose(carPose, relOf(s))
            ENTITY.SetEntityVisible(g, true)
            ENTITY.SetEntityAlpha(g, i == e.selected and 180 or 90, false)
            ENTITY.SetEntityCoordsNoOffset(g, vec(at.pos), false, false, false, -1.0)
            ENTITY.SetEntityRotation(g, toEuler(at.rot), ORDER, false)
        else
            ENTITY.SetEntityVisible(g, false)
        end
    end
end

-- From the server ---------------------------------------------------------------------------

Events.on("kayaks:layouts", function(_, list, may)
    layouts, withParts = {}, {}
    for _, layout in ipairs(list or {}) do
        learn(layout)
    end
    mayEdit = may == true
end)

Events.on("kayaks:layout", function(_, layout)
    unlearn(layout.model, layout.part)
    learn(layout)
    if editing and editing.model == layout.model then
        editing.parts = partList(editing)
        panel()
    end
end)

Events.on("kayaks:gone", function(_, model, part)
    unlearn(model, part)
    if editing and editing.model == model then
        if editing.part == part and not editing.dirty then
            editing.slots, editing.selected = {}, nil
        end
        editing.parts = partList(editing)
        panel()
    end
end)

Events.on("kayaks:told", function(_, text, bad)
    say(text, bad)
end)

Net.toServer("kayaks:hello")

-- Each frame ------------------------------------------------------------------------------

local lastFrame

local function tick(now, scanned)
    local dt = lastFrame and math.min((now - lastFrame) / 1000, 0.1) or 0
    lastFrame = now
    if carrying then
        carry()
    else
        keepOut()
    end
    if editing then
        showGhosts(dt)
    end
    local used = GamePrompt.used()
    if used and action and action.kind == used then
        act()
        return now
    end
    if now - scanned >= SCAN_EVERY then
        action = choose()
        offer(action)
        return now
    end
    return scanned
end

Thread.spawn(function()
    local scanned = -SCAN_EVERY
    while true do
        local ok, r = pcall(tick, Timer.now(), scanned)
        if ok then
            scanned = r
        else
            Log.warn("kayaks: " .. tostring(r))
            scanned = Timer.now()
            Thread.sleep(1000)
        end
        Thread.sleep(0)
    end
end)

Events.on("resource:stopping", function()
    GamePrompt.clear()
    if carrying then
        local k = letGo()
        if ENTITY.DoesEntityExist(k) then
            ENTITY.DetachEntity(k, true, true)
        end
    end
    RackCam.stop()
    clearGhosts()
    UI.close()
end)

-- For tests/client.lua only.
if KAYAKS_TEST then
    KAYAKS_TEST.slotsOf = slotsOf
    KAYAKS_TEST.freeSlot = freeSlot
    KAYAKS_TEST.choose = choose
    KAYAKS_TEST.act = act
    KAYAKS_TEST.tick = tick
    KAYAKS_TEST.open = open
    KAYAKS_TEST.asks = asks
    KAYAKS_TEST.state = function() return { carrying = carrying, editing = editing, ghosts = ghosts, mayEdit = mayEdit } end
    KAYAKS_TEST.look = look
end
