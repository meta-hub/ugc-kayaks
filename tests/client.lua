-- The client half against a fake game: lua tests/client.lua .   (any Lua 5.4)
-- The game's vehicles are a table here; natives read and change it. An
-- attached vehicle's pose is its parent's composed with its offset.
local dir = arg[1]

local function check(cond, msg) if not cond then error("FAIL: " .. msg, 2) end print("ok  " .. msg) end
local function near(a, b, eps) return math.abs(a - b) < (eps or 1e-3) end

local PED, OTHER_PED = 1, 2
local RAD = math.pi / 180

-- Turns, as the game would do them.
local function qmul(a, b)
    return {
        a[4] * b[1] + a[1] * b[4] + a[2] * b[3] - a[3] * b[2],
        a[4] * b[2] - a[1] * b[3] + a[2] * b[4] + a[3] * b[1],
        a[4] * b[3] + a[1] * b[2] - a[2] * b[1] + a[3] * b[4],
        a[4] * b[4] - a[1] * b[1] - a[2] * b[2] - a[3] * b[3],
    }
end
local function fromEuler(e)
    local sp, cp = math.sin(e.x / 2), math.cos(e.x / 2)
    local sr, cr = math.sin(e.y / 2), math.cos(e.y / 2)
    local sy, cy = math.sin(e.z / 2), math.cos(e.z / 2)
    return qmul({ 0, 0, sy, cy }, qmul({ sp, 0, 0, cp }, { 0, sr, 0, cr }))
end
local function toEuler(q)
    local x, y, z, w = table.unpack(q)
    return {
        x = math.asin(math.max(-1, math.min(1, 2 * (y * z + x * w)))),
        y = math.atan(-2 * (x * z - y * w), 1 - 2 * (x * x + y * y)),
        z = math.atan(-2 * (x * y - z * w), 1 - 2 * (x * x + z * z)),
    }
end
local function turn(q, v)
    local p = qmul(qmul(q, { v[1], v[2], v[3], 0 }), { -q[1], -q[2], -q[3], q[4] })
    return { p[1], p[2], p[3] }
end

local function joaat(text)
    local h = 0
    for i = 1, #text do
        h = (h + text:lower():byte(i)) & 0xFFFFFFFF
        h = (h + (h << 10)) & 0xFFFFFFFF
        h = h ~ (h >> 6)
    end
    h = (h + (h << 3)) & 0xFFFFFFFF
    h = h ~ (h >> 11)
    return (h + (h << 15)) & 0xFFFFFFFF
end
local function modelKey(name) return joaat("model:" .. name) | (0x5A << 40) end

local function boot(opts)
    opts = opts or {}
    local w = { cars = {}, next = 100, toServer = {}, ui = {}, focus = false, blocked = {}, deleted = {}, cleared = 0, spawned = {} }
    local handlers, commands = {}, {}
    local env = setmetatable({}, { __index = _G })

    local function car(id) return w.cars[id] or error("no vehicle " .. tostring(id)) end
    function w.add(name, pos, heading, parts)
        w.next = w.next + 1
        w.cars[w.next] = { key = modelKey(name), pos = pos, rot = { x = 0, y = 0, z = heading or 0 }, parts = parts or {} }
        return w.next
    end
    w.pedAt, w.pedHeading = { 0, 0, 1 }, 0
    local function pose(id)
        if id == PED or id == OTHER_PED then
            local at = id == PED and w.pedAt or w.otherAt
            return { pos = at, rot = fromEuler({ x = 0, y = 0, z = id == PED and w.pedHeading or 0 }) }
        end
        local c = car(id)
        if c.on then
            local p = pose(c.on)
            local d = turn(p.rot, c.offset)
            return { pos = { p.pos[1] + d[1], p.pos[2] + d[2], p.pos[3] + d[3] }, rot = qmul(p.rot, fromEuler(c.turn)) }
        end
        return { pos = c.pos, rot = fromEuler(c.rot) }
    end
    w.pose = pose

    env.PLAYER = { PlayerPedId = function() return PED end }
    env.PED = {
        IsPedInAnyVehicle = function() return w.seat ~= nil end,
        GetVehiclePedIsUsing = function() return w.seat or 0 end,
        IsPedDeadOrDying = function() return w.dead == true end,
        GetVehiclePedIsEntering = function() return w.entering or 0 end,
    }
    env.VEHICLE = {
        GetPedInVehicleSeat = function(v, seat) return (seat == -1 and car(v).driver) or 0 end,
        IsVehicleSeatFree = function(v) return car(v).driver == nil end,
        SetVehicleOnGroundProperly = function(v) car(v).grounded = true; return true end,
    }
    env.ENTITY = {
        GetEntityCoords = function(e) local p = pose(e).pos; return { x = p[1], y = p[2], z = p[3] } end,
        GetEntityRotation = function(e, order) assert(order == 2, "order 2"); return toEuler(pose(e).rot) end,
        GetEntityHeading = function(e) return e == PED and w.pedHeading or car(e).rot.z end,
        GetEntityModel = function(e) return car(e).key end,
        DoesEntityExist = function(e) return w.cars[e] ~= nil end,
        GetEntityAttachedTo = function(e) return car(e).on or 0 end,
        AttachEntityToEntity = function(e, p, bone, off, rot, p9, soft, collision, isPed, order)
            assert(bone == 0 and collision == false and order == 2, "attached on the root, order 2")
            local c = car(e)
            assert(not w.ghostsMade or not w.ghostsMade[e], "a ghost is never attached")
            c.on, c.offset, c.turn = p, { off.x, off.y, off.z }, { x = rot.x, y = rot.y, z = rot.z }
        end,
        DetachEntity = function(e) local c = car(e); local p = pose(e); c.pos, c.rot, c.on = p.pos, toEuler(p.rot), nil end,
        SetEntityNoCollisionEntity = function(a, b) w.apart = { a, b } end,
        GetOffsetFromEntityInWorldCoords = function(e, off)
            local p = pose(e)
            local d = turn(p.rot, { off.x, off.y, off.z })
            return { x = p.pos[1] + d[1], y = p.pos[2] + d[2], z = p.pos[3] + d[3] }
        end,
        SetEntityCoords = function(e, p) car(e).pos = { p.x, p.y, p.z } end,
        SetEntityCoordsNoOffset = function(e, p) car(e).pos = { p.x, p.y, p.z } end,
        SetEntityRotation = function(e, r, order) assert(order == 2); car(e).rot = { x = r.x, y = r.y, z = r.z } end,
        IsEntityInWater = function(e) return car(e).water == true end,
        SetEntityAsMissionEntity = function() end,
        DeleteEntity = function(e) w.cars[e] = nil; w.deleted[#w.deleted + 1] = e; return 0 end,
        SetEntityCollision = function(e, on) car(e).collides = on end,
        FreezeEntityPosition = function(e, on) car(e).frozen = on end,
        SetEntityVisible = function(e, on) car(e).visible = on end,
        SetEntityAlpha = function(e, a) car(e).alpha = a end,
    }
    env.PAD = { DisableControlAction = function(_, control) w.blocked[control] = (w.blocked[control] or 0) + 1 end }
    env.TASK = { ClearPedTasks = function() w.cleared = w.cleared + 1 end }
    env.MISC = { GetModelDimensions = function() return { x = -1, y = -2.5, z = -0.6 }, { x = 1, y = 2.5, z = 1.4 } end }
    env.Vehicles = {
        spawn = function(key, pos, heading)
            w.next = w.next + 1
            w.cars[w.next] = { key = key, pos = { pos.x, pos.y, pos.z }, rot = { x = 0, y = 0, z = heading }, parts = {} }
            w.ghostsMade = w.ghostsMade or {}
            w.ghostsMade[w.next] = true
            return w.next
        end,
        nearby = function() local out = {}; for id, c in pairs(w.cars) do if not c.ped then out[#out + 1] = id end end; table.sort(out); return out end,
        parts = function(e) return table.move(car(e).parts, 1, #car(e).parts, 1, {}) end,
    }
    w.clock = 0
    env.Thread = { sleep = function(ms) w.clock = w.clock + math.max(ms, 25) end, spawn = function(fn) w.spawned[#w.spawned + 1] = fn end }
    env.Timer = { now = function() return w.clock end }
    env.Log = { info = function() end, warn = function() end, error = print, debug = function() end }
    env.Hash = { modelKey = modelKey, joaat = joaat }
    w.cam = { made = 0 }
    env.CAM = {
        CreateCamera = function() w.cam.made = w.cam.made + 1; w.cam.alive = true; return 900 end,
        SetCamFov = function() end,
        SetCamNearClip = function() end,
        SetCamCoord = function(_, at) w.cam.from = at end,
        PointCamAtCoord = function(_, at) w.cam.at = at end,
        SetCamActive = function() end,
        RenderScriptCams = function(on) w.cam.rendering = on end,
        DestroyCam = function() w.cam.alive = false end,
    }
    env.UI = {
        open = function() w.opened = true end,
        focus = function(on) w.focus = on ~= false end,
        close = function() end,
        send = function(d) w.ui[#w.ui + 1] = d end,
    }
    env.Net = { toServer = function(name, ...) w.toServer[#w.toServer + 1] = { name = name, args = { ... } } end }
    env.Events = { on = function(name, fn) handlers[name] = fn end }
    env.Commands = { register = function(def) commands[def.name] = def end }
    if opts.game then
        -- The game's prompt and carry (game.lua), as the N306 probe found them.
        w.prompts, w.nextPrompt = {}, 0
        env.PLAYER.N_0x80354D9FD1E3C19F = function(kind, pos, entity, offset, a, b, c, d)
            assert(math.type(kind) == "integer" and kind >= -0x80000000 and kind < 0x80000000, "a signed hash")
            w.nextPrompt = w.nextPrompt + 1
            w.prompts[w.nextPrompt] = { entity = entity, kind = kind }
            w.prompt = w.nextPrompt
            return w.nextPrompt
        end
        env.PLAYER.ClearInteractionActionFlagBit1 = function(id) w.prompts[id].granted = true end
        env.PLAYER.SetInteractionActionLabel = function(id, label) w.prompts[id].label = label & 0xFFFFFFFF end
        env.PLAYER.N_0x00F6E2618E1D85F7 = function(id) w.prompts[id] = nil; if w.prompt == id then w.prompt = nil end end
        env._UNNAMED = {
            IsInteractionActionFlagBit20Set = function(id)
                local used = w.used == id
                if used then w.used = nil end
                return used
            end,
        }
        env.Peds = {
            spawn = function(key, pos)
                w.next = w.next + 1
                w.cars[w.next] = { key = key, pos = { pos.x, pos.y, pos.z }, rot = { x = 0, y = 0, z = 0 }, parts = {}, ped = true }
                return w.next
            end,
        }
        env.ENTITY.GetEntityModel = function(e) return e == PED and modelKey("player_zero") or car(e).key end
        env.ENTITY.SetEntityHealth = function(e, h) car(e).health = h end
        env.ENTITY.GetCarriableEntityState = function(e) if w.carry == e then return 5 end; return w.carryState or 0 end
        env.TASK.RequestCarriableConfig = function() end
        env.TASK.HasRequestedCarriableConfigLoaded = function() return true end
        env.TASK.TaskCarriable = function(ped, config, carrier, slot, flags)
            assert(config == 0xD1AC017E and carrier == PED, "the people carry, by the player")
            if not w.refuseCarry then w.carry = ped end
        end
        env.PED.IsPedCarryingSomething = function() return w.carry ~= nil end
        env.PED.DetachCarriableEntity = function(e) if w.carry == e then w.carry = nil end end
        local delete = env.ENTITY.DeleteEntity
        env.ENTITY.DeleteEntity = function(e) if w.carry == e then w.carry = nil end; return delete(e) end
    end
    env.KAYAKS_TEST = {}
    for _, f in ipairs({ "config.lua", "loads.lua", "racks.lua", "camera.lua", "game.lua", "client.lua" }) do
        assert(loadfile(dir .. "/" .. f, "t", env))()
    end
    table.remove(w.spawned, 1) -- the loop that runs every frame; tests tick by hand
    w.api = env.KAYAKS_TEST
    w.commands, w.handlers = commands, handlers
    function w.layouts(list, may) handlers["kayaks:layouts"](nil, list, may) end
    function w.ask(data) handlers["ui:message"](nil, data) end
    function w.flush()
        local todo = w.spawned
        w.spawned = {}
        for _, fn in ipairs(todo) do fn() end
    end
    function w.hint()
        for i = #w.ui, 1, -1 do
            if w.ui[i].type == "hint" then return w.ui[i].text end
        end
    end
    function w.panel()
        for i = #w.ui, 1, -1 do
            if w.ui[i].type == "editor" then return w.ui[i] end
        end
    end
    function w.tick() w.clock = w.clock + 600; w.api.tick(w.clock, w.clock - 600) end
    return w
end

local function partHex(p) return ("0x%08X"):format(p) end
local function modelHex(name) return ("0x%016X"):format(modelKey(name)) end
local ROOF = joaat("rebel_roof_att_offr_mnt_05")
local BED = joaat("rebel_tb_acc_offr_10")
local NONE = "0x00000000"
local LEFT = { offset = { -0.45, -1.2, 1.1 }, rotation = { 0, 180, 0 }, fits = "kayak" }
local RIGHT = { offset = { 0.45, -1.2, 1.1 }, rotation = { 0, 180, 0 }, fits = "kayak" }
local TOP = { offset = { 0, 0.2, 1.9 }, rotation = { 10, 180, 90 }, fits = "kayak" }

local function layoutsFor(w)
    w.layouts({
        { model = modelHex("rebel"), part = partHex(BED), slots = { LEFT, RIGHT } },
        { model = modelHex("rebel"), part = partHex(ROOF), slots = { TOP } },
        { model = modelHex("rebel"), part = NONE, slots = { { offset = { 0, -2.4, 0.9 }, rotation = { 0, 0, 0 }, fits = "kayak" } } },
    }, true)
end

-- A car's slots ---------------------------------------------------------------------

do
    local w = boot()
    layoutsFor(w)
    local truck = w.add("rebel", { 0, 0, 0.5 }, 0, { 7, ROOF, 9, BED })
    check(#w.api.slotsOf(truck) == 4, "two racks give both racks' slots, and the model's own")
    w.cars[truck].parts = { 7, BED }
    check(#w.api.slotsOf(truck) == 3, "a rack taken off takes its slots away")
    w.cars[truck].parts = {}
    check(#w.api.slotsOf(truck) == 1, "with no rack, only the slot the model always has")
    local other = w.add("banshee", { 10, 0, 0.5 }, 0, { BED })
    check(#w.api.slotsOf(other) == 0, "another model's racks are its own")
end

-- Free slots ---------------------------------------------------------------------------

do
    local w = boot()
    layoutsFor(w)
    local truck = w.add("rebel", { 0, 0, 0.5 }, 0, { BED })
    local _, here, kayaks = w.api.look()
    local slot = w.api.freeSlot(truck, "kayak", { 3, -1, 1 }, kayaks)
    check(slot == RIGHT or (slot.offset[1] == 0.45), "the free slot nearest the player")
    local k = w.add("kayak", { 0, 0, 0 }, 0)
    w.cars[k].on, w.cars[k].offset, w.cars[k].turn = truck, { 0.47, -1.21, 1.1 }, { x = 0, y = math.pi, z = 0 }
    _, here, kayaks = w.api.look()
    slot = w.api.freeSlot(truck, "kayak", { 3, -1, 1 }, kayaks)
    check(slot and slot.offset[1] ~= 0.45, "a slot with a kayak fixed within 20 cm of it is taken")
    local k2 = w.add("kayak", { 0, 0, 0 }, 0)
    w.cars[k2].on, w.cars[k2].offset, w.cars[k2].turn = truck, { -0.45, -1.2, 1.1 }, { x = 0, y = 0, z = 0 }
    local k3 = w.add("kayak", { 0, 0, 0 }, 0)
    w.cars[k3].on, w.cars[k3].offset, w.cars[k3].turn = truck, { 0, -2.4, 0.9 }, { x = 0, y = 0, z = 0 }
    _, here, kayaks = w.api.look()
    check(w.api.freeSlot(truck, "kayak", { 3, -1, 1 }, kayaks) == nil, "all taken: none free")
end

-- Pick up, load, take off, put down -------------------------------------------------------

do
    local w = boot()
    layoutsFor(w)
    local truck = w.add("rebel", { 0, 0, 0.5 }, 0, { BED })
    local kayak = w.add("kayak", { 6, 5, 0.2 }, 0)
    w.pedAt = { 6, 3.5, 1 }
    w.tick()
    check(w.hint() == "Pick up kayak", "by a loose kayak: pick it up")
    w.commands.kayak.run()
    local c = w.cars[kayak]
    check(c.on == PED, "E fixes it on the ped")
    check(near(c.offset[1], -0.28) and near(c.offset[3], 0.20), "at the carry offset from loads.lua")
    check(near(c.turn.x, 30 * RAD) and near(c.turn.y, -100 * RAD) and near(c.turn.z, 175 * RAD), "turned as loads.lua says, in radians")
    check(w.hint() == "Put down", "carrying, away from cars: put down")

    -- Carrying blocks running and getting in.
    w.tick()
    check((w.blocked[joaat("INPUT_SPRINT")] or 0) > 0 and (w.blocked[joaat("INPUT_ENTER")] or 0) > 0, "no sprinting or getting in while carrying")

    -- To the truck's side.
    w.pedAt = { 2.5, -1.2, 1 }
    w.tick()
    check(w.hint() == "Load kayak", "by a car with a free slot: load")
    w.commands.kayak.run()
    check(c.on == truck and near(c.offset[1], 0.45) and near(c.turn.y, math.pi), "loaded into the slot nearest the player")
    check(not w.api.state().carrying, "and no longer carried")
    w.tick()
    check(w.hint() == "Take kayak off", "by a loaded kayak: take it off")

    -- A driven car keeps its kayak.
    w.cars[truck].driver = OTHER_PED
    w.tick()
    check(w.hint() == false, "nothing to take off a driven car")
    w.cars[truck].driver = nil
    w.tick()
    w.commands.kayak.run()
    check(c.on == PED, "taken off: on the ped again")

    w.pedAt = { 20, 20, 1 }
    w.tick()
    w.commands.kayak.run()
    check(c.on == nil and c.grounded, "put down, on its keel")
    local p = w.pose(kayak).pos
    check(near(p[2], 21.5, 0.01), "1.5 m ahead of the player")
    w.tick()
    check(w.hint() == "Pick up kayak", "and it can be picked up again")
end

do
    local w = boot()
    local kayak = w.add("kayak", { 1, 0, 0.2 }, 0)
    w.cars[kayak].water = true
    w.tick()
    check(w.hint() == nil or w.hint() == false, "a kayak on water is for paddling, not picking up")
    w.cars[kayak].water = false
    w.otherAt = { 1, 0, 1 }
    w.cars[kayak].on, w.cars[kayak].offset, w.cars[kayak].turn = OTHER_PED, { -0.28, 0.05, 0.2 }, { x = 0, y = 0, z = 0 }
    w.tick()
    check(w.hint() == nil or w.hint() == false, "nor one on someone else's shoulder")
    -- Nobody gets in a kayak someone carries.
    w.entering = kayak
    w.tick()
    check(w.cleared == 1, "getting in a carried kayak is stopped")
end

do
    local w = boot()
    local kayak = w.add("kayak", { 1, 0, 0.2 }, 0)
    w.tick()
    w.commands.kayak.run()
    check(w.api.state().carrying, "carrying")
    -- The server said no: the game let go.
    w.cars[kayak].on = nil
    w.tick()
    check(w.api.state().carrying, "a moment's grace for the server's answer")
    w.tick()
    check(not w.api.state().carrying, "once it isn't on the ped after a second, carrying stops")
end

-- The game's prompt and carry pose ----------------------------------------------------------

do
    local w = boot({ game = true })
    layoutsFor(w)
    local truck = w.add("rebel", { 0, 0, 0.5 }, 0, { BED })
    local kayak = w.add("kayak", { 6, 5, 0.2 }, 0)
    w.pedAt = { 6, 3.5, 1 }
    w.tick()
    local p = w.prompts[w.prompt or 0]
    check(p and p.entity == kayak and p.granted and p.label == joaat("pickup_generic"), "the game's Pick up prompt on the kayak")
    check(not w.hint(), "and no hint of our own")
    w.used = w.prompt
    w.tick()
    local c = w.cars[kayak]
    check(c.on == PED, "using it picks the kayak up")
    w.flush()
    local body = w.carry
    check(body and w.cars[body].ped and w.cars[body].health == 0, "the game carries an unseen limp ped, for its pose")
    w.tick()
    check(w.prompt == nil and not w.hint(), "carrying: the game's own Drop and Throw, nothing of ours")
    local enter = w.blocked[joaat("INPUT_ENTER")] or 0
    w.tick()
    check((w.blocked[joaat("INPUT_ENTER")] or 0) == enter and (w.blocked[joaat("INPUT_SPRINT")] or 0) > 0,
        "F is left to the game's prompts; sprinting is still blocked")

    w.pedAt = { 2.5, -1.2, 1 }
    w.tick()
    p = w.prompts[w.prompt or 0]
    check(p and p.entity == truck and p.label == joaat("stow_generic"), "by a car with a free slot: the game's stow prompt on the car")
    w.used = w.prompt
    w.tick()
    check(c.on == truck and near(c.offset[1], 0.45), "loaded into the nearest slot")
    check(w.carry == nil and w.cars[body] == nil, "the pose ends and its ped is gone")

    w.tick()
    p = w.prompts[w.prompt or 0]
    check(p and p.entity == kayak and p.label == joaat("interact_detach"), "a loaded kayak: the game's detach prompt")
    w.used = w.prompt
    w.tick()
    w.flush()
    check(c.on == PED and w.carry ~= nil, "taken off, into the carry pose again")

    -- The game's Drop: the carry ends, so the kayak goes down.
    w.pedAt = { 20, 20, 1 }
    w.tick()
    body = w.carry
    w.carry, w.carryState = nil, 0
    w.tick()
    check(c.on == nil and c.grounded and not w.api.state().carrying, "the game's Drop puts the kayak down")
    check(w.cars[body] == nil, "and its ped is gone")
end

do
    -- The game won't carry the ped: a plain carry stays.
    local w = boot({ game = true })
    w.refuseCarry = true
    local kayak = w.add("kayak", { 1, 0, 0.2 }, 0)
    w.tick()
    w.used = w.prompt
    w.tick()
    w.flush()
    for _ = 1, 6 do w.tick() end
    check(w.cars[kayak].on == PED and w.api.state().carrying, "no pose after 3 s: still carried")
    local peds = 0
    for _, c in pairs(w.cars) do if c.ped then peds = peds + 1 end end
    check(peds == 0, "the ped is gone")
    w.tick()
    check(w.hint() == "Put down" and (w.blocked[joaat("INPUT_ENTER")] or 0) > 0, "and E puts it down, with getting in blocked")
end

-- The editor ------------------------------------------------------------------------------

do
    local w = boot()
    local truck = w.add("rebel", { 0, 0, 0.5 }, 0, { 7, ROOF, 9 })
    w.pedAt = { 3, 0, 1 }
    w.layouts({}, false)
    w.commands.kayakrack.run()
    check(not w.api.state().editing, "no editor without kayaks.edit")
    w.layouts({}, true)
    w.commands.kayakrack.run()
    local e = w.api.state().editing
    check(e and e.car == truck and w.focus, "opens on the car beside the player, with the keyboard")
    local panel = w.panel()
    check(panel.parts[1].part == NONE, "No part first")
    check(panel.parts[2].part == partHex(ROOF) and panel.parts[2].name == "Off-road mounted 05" and panel.parts[2].group == "roof",
        "then the roof rack, named from the mod shop's catalogue")
    check(panel.parts[3].name == nil, "unknown parts after, by number")

    w.ask({ ask = "pick", part = partHex(ROOF) })
    w.ask({ ask = "add" })
    local s = e.slots[1]
    check(s and near(s.offset[3], 1.55) and s.rotation[2] == 180, "a new slot sits on top of the car, upside down")
    w.ask({ ask = "nudge", key = "ArrowUp" })
    check(near(s.offset[2], 0.05), "arrow: 5 cm")
    w.ask({ ask = "nudge", key = "ArrowUp", shift = true })
    check(near(s.offset[2], 0.55), "Shift: 50 cm")
    w.ask({ ask = "nudge", key = "ArrowLeft", ctrl = true })
    check(near(s.offset[1], -0.01), "Ctrl: 1 cm")
    w.ask({ ask = "nudge", key = "PageDown" })
    check(near(s.offset[3], 1.50), "Page Down: lower")
    w.ask({ ask = "nudge", key = "q" })
    check(near(s.rotation[3], 5), "Q: heading 5°")
    w.ask({ ask = "nudge", key = "q", shift = true })
    check(near(s.rotation[3], 50), "Shift Q: 45° more")
    w.ask({ ask = "nudge", key = "e", ctrl = true })
    check(near(s.rotation[3], 49.5), "Ctrl E: half a degree back")
    w.ask({ ask = "nudge", key = "r" })
    w.ask({ ask = "nudge", key = "x" })
    check(near(s.rotation[1], 5) and near(s.rotation[2], 175), "R pitches, X rolls")
    w.ask({ ask = "flip" })
    check(near(s.rotation[2], -5), "flip: roll 180° on")
    w.ask({ ask = "mirror" })
    local m = e.slots[2]
    check(m and near(m.offset[1], 0.01) and near(m.offset[2], 0.55) and near(m.rotation[3], -49.5) and near(m.rotation[2], 5) and near(m.rotation[1], 5),
        "mirror: the other side, heading and roll mirrored")
    check(e.selected == 2, "the mirrored slot is selected")
    w.ask({ ask = "undo" })
    check(#e.slots == 1 and e.selected == 1, "undo takes the mirror back")
    w.ask({ ask = "undo" })
    check(near(e.slots[1].rotation[2], 175), "and the flip")
    w.ask({ ask = "set", field = "offset", axis = 1, value = 0.3 })
    check(near(e.slots[1].offset[1], 0.3), "a number typed in")
    w.ask({ ask = "zero", axis = 3 })
    check(e.slots[1].rotation[3] == 0, "zero the heading")
    w.ask({ ask = "duplicate" })
    check(#e.slots == 2 and near(e.slots[2].offset[1], 0.8), "duplicate, beside it")

    -- Ghosts: made here, moved to the car, never attached.
    w.tick()
    w.flush()
    w.tick()
    w.flush()
    w.tick()
    local ghosts = 0
    for g in pairs(w.ghostsMade or {}) do
        ghosts = ghosts + 1
        local c = w.cars[g]
        check(c.on == nil and c.collides == false and c.frozen, "a ghost: not attached, no collision, frozen")
    end
    check(ghosts == 2, "one ghost a slot")
    local g1 = next(w.ghostsMade)
    local want = w.cars[g1].pos
    check(near(want[3], 0.5 + 1.5, 0.01), "a ghost sits where its slot is on the car")
    -- Picking up while editing is not offered, and the ghosts aren't kayaks to carry.
    check(not w.api.choose(), "nothing to pick up while editing")

    w.ask({ ask = "save" })
    local sent = w.toServer[#w.toServer]
    check(sent.name == "kayaks:save" and sent.args[1].part == partHex(ROOF) and #sent.args[1].slots == 2, "save sends the layout")
    check(not e.dirty, "and it is not dirty any more")
    w.handlers["kayaks:layout"](nil, { model = modelHex("rebel"), part = partHex(ROOF), slots = sent.args[1].slots })
    check(w.panel().saved and w.panel().parts[2].layout, "once the server says, the rack is marked as having a layout")

    -- Close asks first when there are changes.
    w.ask({ ask = "add" })
    w.ask({ ask = "close" })
    check(w.api.state().editing and w.ui[#w.ui].type == "editor", "close with changes asks first")
    local asked = false
    for _, m2 in ipairs(w.ui) do asked = asked or (m2.type == "confirm" and m2.ask == "close") end
    check(asked, "the page is asked to confirm")
    w.ask({ ask = "close", force = true })
    check(not w.api.state().editing and not w.focus, "closed: keyboard back to the game")
    check(#w.deleted >= 2 and w.cars[g1] == nil, "and the ghosts are gone")
end

do
    -- The camera circles the car while the editor is open.
    local w = boot()
    w.add("rebel", { 0, 0, 0.5 }, 0, { 7, ROOF })
    w.pedAt = { 3, 0, 1 }
    w.layouts({}, true)
    w.commands.kayakrack.run()
    w.tick()
    check(w.cam.alive and w.cam.rendering, "opening the editor shows its camera")
    check(near(w.cam.at.z, 0.5 + 1.55) and near(w.cam.at.x, 0), "looking at the middle of the roof")
    local function far() local f, a = w.cam.from, w.cam.at; return math.sqrt((f.x - a.x) ^ 2 + (f.y - a.y) ^ 2 + (f.z - a.z) ^ 2) end
    check(near(far(), 5.0), "from the usual distance")
    w.ask({ ask = "zoom", by = 1 })
    for _ = 1, 5 do w.tick() end
    check(near(far(), 5.5), "the wheel moves it out")
    local before = w.cam.from
    w.ask({ ask = "turn", dx = 200, dy = 0 })
    for _ = 1, 5 do w.tick() end
    check(not near(before.x, w.cam.from.x), "dragging turns it round the car")
    w.ask({ ask = "turn", dx = 0, dy = 100000 })
    for _ = 1, 5 do w.tick() end
    check(w.cam.from.z > w.cam.at.z and w.cam.from.z < w.cam.at.z + far(), "but never past straight down")
    w.ask({ ask = "pick", part = partHex(ROOF) })
    w.ask({ ask = "add" })
    w.ask({ ask = "nudge", key = "ArrowRight", shift = true })
    for _ = 1, 5 do w.tick() end
    check(near(w.cam.at.x, 0.5), "it follows the selected slot")
    w.ask({ ask = "close", force = true })
    check(not w.cam.alive and not w.cam.rendering, "closing gives the game its camera back")
end

do
    -- Copy a layout's slots, paste them on a rack.
    local w = boot()
    w.add("rebel", { 0, 0, 0.5 }, 0, { 7, ROOF })
    w.pedAt = { 3, 0, 1 }
    w.layouts({ { model = modelHex("rebel"), part = NONE, slots = {
        { fits = "kayak", offset = { 0.4, 0.2, 1.5 }, rotation = { 0, 180, 0 } },
        { fits = "kayak", offset = { -0.4, 0.2, 1.5 }, rotation = { 0, 180, 0 } },
    } } }, true)
    w.commands.kayakrack.run()
    local e = w.api.state().editing
    check(#e.slots == 2 and not w.panel().canPaste, "No part's two slots, nothing to paste yet")
    w.ask({ ask = "copy" })
    check(w.panel().canPaste, "copied")
    w.ask({ ask = "pick", part = partHex(ROOF) })
    check(#e.slots == 0, "the rack has none")
    w.ask({ ask = "paste" })
    check(#e.slots == 2 and near(e.slots[2].offset[1], -0.4) and e.dirty, "pasted: both slots, not saved yet")
    e.slots[1].offset[1] = 9
    w.ask({ ask = "paste" })
    check(#e.slots == 4 and near(e.slots[3].offset[1], 0.4), "the clipboard is a copy, not the slots")
    w.ask({ ask = "undo" })
    check(#e.slots == 2, "undo takes a paste back")
end

do
    -- Remember parts, fit a rack, reopen: it is marked new.
    local w = boot()
    local truck = w.add("rebel", { 0, 0, 0.5 }, 0, { 7, 9 })
    w.pedAt = { 3, 0, 1 }
    w.layouts({}, true)
    w.commands.kayakrack.run()
    w.ask({ ask = "remember" })
    w.ask({ ask = "close" })
    table.insert(w.cars[truck].parts, BED)
    w.commands.kayakrack.run()
    local p = w.panel().parts[2]
    check(p.part == partHex(BED) and p.new and p.group == "truckbed", "a rack fitted since Remember parts is marked new, first")
end

print("all client tests passed")
