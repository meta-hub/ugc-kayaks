-- kayaklab: the N292 probe for the kayaks mod (gta6-ugc-mp
-- docs/CARRY-AND-ROOF-LOADS.md). Two questions only:
--   1. Is each rack (Roof, Rear Bed) one part of its own?  /kl racks lists the
--      racks the mod shop knows for the car, on or off.  /kl remember, fit it,
--      /kl diff shows what changed.  /kl parts lists a car's parts.
--   2. Does TASK_CARRIABLE take a kayak when a script forces it?  /kl carry
--      tries every config by itself; /kl carry <n> [slot] one, to look at.
--      /kl plain is the shoulder carry the mod will use, tuned live with keys.
--      /kl drop lets go.
-- Everything prints to the F8 console and ugc.log. Removed when N292 closes.

local KAYAK = Hash.modelKey("kayak")
local ORDER = 2 -- rotation order the game takes: roll, pitch, yaw

-- The one rack part with a known name (NotHGM's hash database).
local KNOWN = {
    [Hash.joaat("vehiclemod_ganado_roof_att_retro_xsml_04")] = "Rugged Retro Rack (ganado)",
}

-- TASK_CARRIABLE's configs as the game's scripts pass them, most used first
-- (counted over the decompiled scripts, 2026-12-24). No names are known.
local CONFIGS = {
    0xF381087C, 0x55AC3519, 0xDB25C84A, 0xE6EA53BE, 0xD1AC017E, 0x16DA5CD7,
    0xE963CBE4, 0x33DB46AD, 0x1747DD87, 0x89406FF3, 0xF2ED335C, 0xE6E49FBA,
    0xD890FB06, 0xC5D339AD, 0xE779AF15, 0xAFAA5AB2, 0x8113545A, 0x54715E90,
    0x52117C45, 0x909A8706, 0x6F63975C, 0x5EFDA085, 0x53828928, 0x5076F3A9,
    0xEE8AE96C, 0xE00EACFB, 0xBF5E08D6, 0x512CE4D6, 0x47922F4F, 0x15205D74,
    0x0D7A58C5, 0x0D46CA60, 0x71E83B08, 0x67AA7B97, 0x60BA42B8, 0x483DEA36,
    0x4669B7E2, 0x37698242, 0x2EF69454, 0x22EED095, 0x225F2949, 0x002919DE,
    0xFF2E53F5, 0xE1D98B2A, 0xD3BAB669, 0xB4871638, 0xA94AD656, 0x8129CF93,
    0x780AC65C, 0x7470C15A, 0x60639523, 0x5C9B0542, 0x464DEB28, 0x45D1A996,
    0x45193DDF, 0x3D615B0D, 0x3211997A,
}

-- Carry slots the scripts use, by short name.
local SLOTS = {
    none = 0,
    left = Hash.joaat("human_left_hand"),
    right = Hash.joaat("human_right_hand"),
    back = Hash.joaat("human_duffle_back"),
}

local function say(text)
    Log.info("kl: " .. text)
end

local function hex(n)
    return ("0x%08X"):format(n & 0xFFFFFFFF)
end

local function me()
    return PLAYER.PlayerPedId()
end

local function dist(a, b)
    local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- The nearest vehicle within `reach` metres that `want(model)` accepts.
local function nearest(reach, want)
    local here = ENTITY.GetEntityCoords(me(), true)
    local best, bestAt
    for _, e in ipairs(Vehicles.nearby()) do
        if ENTITY.DoesEntityExist(e) and want(ENTITY.GetEntityModel(e)) then
            local d = dist(here, ENTITY.GetEntityCoords(e, true))
            if d <= reach and (not bestAt or d < bestAt) then
                best, bestAt = e, d
            end
        end
    end
    return best
end

-- The car the player sits in, or the nearest one that isn't a kayak.
local function car()
    local ped = me()
    if PED.IsPedInAnyVehicle(ped, false, false, false) then
        return PED.GetVehiclePedIsUsing(ped, false)
    end
    return nearest(8, function(m) return m ~= KAYAK end)
end

local function kayak()
    return nearest(4, function(m) return m == KAYAK end)
end

-- 1. Racks ---------------------------------------------------------------------

local remembered = {} -- model -> { [part] = true }

local function partSet(c)
    local set, list = {}, Vehicles.parts(c)
    for _, p in ipairs(list) do
        set[p] = true
    end
    return set, list
end

local function partsOf()
    local c = car()
    if not c then
        return say("no car within 8 m")
    end
    local _, list = partSet(c)
    local shown = {}
    for _, p in ipairs(list) do
        shown[#shown + 1] = hex(p) .. (KNOWN[p] and (" (" .. KNOWN[p] .. ")") or "")
    end
    say(("car model %s, %d parts: %s"):format(("0x%016X"):format(ENTITY.GetEntityModel(c)), #list,
        table.concat(shown, " ")))
end

local function remember()
    local c = car()
    if not c then
        return say("no car within 8 m")
    end
    local model = ENTITY.GetEntityModel(c)
    remembered[model] = partSet(c)
    say(("remembered the parts of model 0x%016X; fit a rack, then /kl diff by the same car"):format(model))
end

local function diff()
    local c = car()
    if not c then
        return say("no car within 8 m")
    end
    local model = ENTITY.GetEntityModel(c)
    local before = remembered[model]
    if not before then
        return say("nothing remembered for this model: /kl remember first")
    end
    local now = partSet(c)
    local added, removed = {}, {}
    for p in pairs(now) do
        if not before[p] then
            added[#added + 1] = hex(p) .. (KNOWN[p] and (" (" .. KNOWN[p] .. ")") or "")
        end
    end
    for p in pairs(before) do
        if not now[p] then
            removed[#removed + 1] = hex(p)
        end
    end
    say(("model 0x%016X: %d added [%s], %d removed [%s]"):format(model, #added, table.concat(added, " "),
        #removed, table.concat(removed, " ")))
end

-- `/kl racks`: every rack the mod shop's catalogue knows for this car (RACKS,
-- copied from it into racks.lua), and whether it is on the car
-- now, by either of its numbers (the part's name or its shop item's).
local modelName = {}
for name in pairs(RACKS.models) do
    modelName[Hash.modelKey(name)] = name
end

local function isRack(cat, name)
    return (cat == "roof" or cat == "truckbed")
        and (name:find("rack", 1, true) or name:find("roof_att", 1, true)) ~= nil
end

local function signed32(n)
    n = n & 0xFFFFFFFF
    return n >= 0x80000000 and n - 0x100000000 or n
end

local function slotOf(n)
    local ok, slot = pcall(VEHICLE.N_0xAC7E989CA0303B7A, signed32(n))
    if ok and math.tointeger(slot) and slot ~= 0 then
        return hex(slot)
    end
    return "?"
end

local function racks()
    local c = car()
    if not c then
        return say("no car within 8 m")
    end
    local model = ENTITY.GetEntityModel(c)
    local name = modelName[model]
    local on = {}
    for _, p in ipairs(Vehicles.parts(c)) do
        on[p & 0xFFFFFFFF] = true
    end
    local rows = {}
    local function consider(cat, full, label)
        if isRack(cat, full) then
            local a, b = Hash.joaat(full) & 0xFFFFFFFF, Hash.joaat("vehiclemod_" .. full) & 0xFFFFFFFF
            local mark = on[a] and "ON (part)" or on[b] and "ON (item)" or "off"
            rows[#rows + 1] = ("%s %s \"%s\" %s slot=%s"):format(mark, full, label, cat, slotOf(b))
        end
    end
    for _, row in ipairs(name and RACKS.models[name] or {}) do
        consider(row[1], name .. "_" .. row[2], row[3])
    end
    for _, row in ipairs(RACKS.shared) do
        consider(row[1], row[2], row[3])
    end
    local count = 0
    for _ in pairs(on) do
        count = count + 1
    end
    say(("%s (0x%016X), %d parts on it, %d racks in the catalogue:"):format(name or "a model the catalogue lacks",
        model, count, #rows))
    for _, line in ipairs(rows) do
        say("  " .. line)
    end
end

-- 2. Carrying --------------------------------------------------------------------

local sweeping = false
local stopAsked = false

-- Whether the game holds `k` for the player: the carry task took it.
local function took(k)
    local ped = me()
    return PED.GetFirstEntityPedIsCarrying(ped) == k
        or ENTITY.GetEntityAttachedTo(k) == ped
        or PED.IsPedCarryingSomething(ped, 0) == true
end

local function report(k, label)
    local ped = me()
    say(("%s: took=%s carrying=%s first carried=%s kayak attached to=%s (me=%s)"):format(label,
        tostring(took(k)), tostring(PED.IsPedCarryingSomething(ped, 0)),
        tostring(PED.GetFirstEntityPedIsCarrying(ped)), tostring(ENTITY.GetEntityAttachedTo(k)), tostring(ped)))
end

local function letGo(k)
    pcall(PED.DetachCarriableEntity, k, false, false)
    if ENTITY.IsEntityAttached(k) then
        ENTITY.DetachEntity(k, true, true)
    end
end

-- One try: the scripts' recipe (request, wait, TASK_CARRIABLE). Leaves the
-- kayak held if the game took it.
local function try(k, cfg, slot, wait)
    local ped = me()
    letGo(k)
    TASK.ClearPedTasks(ped, false, false)
    TASK.RequestCarriableConfig(cfg, ped)
    local waited = 0
    while not TASK.HasRequestedCarriableConfigLoaded(cfg, ped) and waited < 1000 do
        Thread.sleep(100)
        waited = waited + 100
    end
    TASK.TaskCarriable(k, cfg, ped, slot, 0)
    Thread.sleep(wait)
    return took(k), waited < 1000
end

local function describe(k)
    local options = {}
    for i = 0, 3 do
        options[#options + 1] = hex(ENTITY.GetOptimalCarryConfig(k, i))
    end
    say(("kayak carriable=%s, optimal configs [%s]"):format(tostring(TASK.GetIsCarriableEntity(k)),
        table.concat(options, " ")))
end

-- `/kl carry`: every config on each slot, by itself; a summary at the end.
local function sweep()
    if sweeping then
        return say("already sweeping (/kl stop)")
    end
    local k = kayak()
    if not k then
        return say("no kayak within 4 m (/car kayak)")
    end
    sweeping, stopAsked = true, false
    describe(k)
    local hits, loaded, n = {}, 0, 0
    local total = #CONFIGS * 3
    say(("sweeping %d tries (57 configs x slots none, back, left), about 3 min; stand still, /kl stop to stop"):format(total))
    for _, slotName in ipairs({ "none", "back", "left" }) do
        for i, cfg in ipairs(CONFIGS) do
            if stopAsked then
                break
            end
            k = kayak()
            if not k then
                say("lost the kayak (more than 4 m away), stopping")
                stopAsked = true
                break
            end
            local ok, didLoad = try(k, cfg, SLOTS[slotName], 700)
            n = n + 1
            if didLoad then
                loaded = loaded + 1
            end
            if ok then
                hits[#hits + 1] = ("%d %s %s"):format(i, hex(cfg), slotName)
                say(("TOOK IT: config %d %s slot %s"):format(i, hex(cfg), slotName))
            end
            if n % 20 == 0 then
                say(("%d/%d tried, %d took it"):format(n, total, #hits))
            end
        end
    end
    k = kayak()
    if k then
        letGo(k)
    end
    TASK.ClearPedTasks(me(), false, false)
    sweeping = false
    say(("sweep done: %d tried, %d configs loaded, %d took it%s"):format(n, loaded, #hits,
        #hits > 0 and (": " .. table.concat(hits, "; ") .. " (look at one with /kl carry <n> <slot>)") or ""))
end

-- `/kl carry <n> [slot]`: one config, left on so you can look at it.
local function carryOne(which, slotName)
    local k = kayak()
    if not k then
        return say("no kayak within 4 m (/car kayak)")
    end
    local idx = math.max(1, math.min(#CONFIGS, math.floor(tonumber(which))))
    local slot = SLOTS[slotName or "none"]
    if not slot then
        return say("slot is one of none, left, right, back")
    end
    describe(k)
    local _, didLoad = try(k, CONFIGS[idx], slot, 1500)
    report(k, ("config %d/%d %s slot %s%s"):format(idx, #CONFIGS, hex(CONFIGS[idx]), slotName or "none",
        didLoad and "" or " (never loaded)"))
end

local function carry(which, slotName)
    if which and tonumber(which) then
        carryOne(which, slotName)
    else
        sweep()
    end
end

-- The carry the mod will use: a plain attach to the ped's root (the root is
-- about 1 m above the feet). It starts at the pose tuned in game, and is
-- tuned live with keys; the pose that looks right goes into the
-- mod's loads.lua.
-- Brayden's pose from N292 (2026-12-24): on the left shoulder.
local pose = { x = -0.28, y = 0.05, z = 0.20, pitch = 30, roll = -100, yaw = 175 } -- metres, degrees
local STEPS = { { 0.01, 1, "fine" }, { 0.05, 5, "normal" }, { 0.25, 15, "large" } }
local step = 2
local held -- the kayak attached by /kl plain, while tuning

local function poseText()
    return ("x=%.2f y=%.2f z=%.2f pitch=%.0f roll=%.0f yaw=%.0f (step %s)"):format(pose.x, pose.y, pose.z,
        pose.pitch, pose.roll, pose.yaw, STEPS[step][3])
end

local function hold(k)
    local r = math.pi / 180
    ENTITY.AttachEntityToEntity(k, me(), 0, { x = pose.x, y = pose.y, z = pose.z },
        { x = pose.pitch * r, y = pose.roll * r, z = pose.yaw * r }, false, false, false, false, ORDER)
    ENTITY.SetEntityNoCollisionEntity(k, me(), false)
end

local function plain()
    local k = kayak()
    if not k then
        return say("no kayak within 4 m (/car kayak)")
    end
    letGo(k)
    hold(k)
    held = k
    Thread.sleep(200)
    report(k, "shoulder carry")
    say("tune it: arrows move forward/back/left/right, Page Up/Down up/down, Insert/Delete turn, "
        .. "Home/End roll, 9/0 pitch, Backspace step size, Enter prints the pose. /kl drop lets go. " .. poseText())
end

local function drop()
    local k = held or kayak()
    held = nil
    if not k then
        return say("no kayak within 4 m")
    end
    letGo(k)
    TASK.ClearPedTasks(me(), false, false)
    say("let go; last pose " .. poseText())
end

-- `/kl pose x y z pitch roll yaw`: exact values.
local function setPose(text)
    local v = {}
    for n in (text or ""):gmatch("%S+") do
        v[#v + 1] = tonumber(n)
    end
    if #v ~= 6 then
        return say("pose needs six numbers: x y z pitch roll yaw (metres, degrees)")
    end
    pose.x, pose.y, pose.z, pose.pitch, pose.roll, pose.yaw = v[1], v[2], v[3], v[4], v[5], v[6]
    if held and ENTITY.DoesEntityExist(held) then
        hold(held)
    end
    say(poseText())
end

-- Keys for tuning, each its own command (a bound key fires once per press).
local function nudge(field, sign, angle)
    return function()
        if not (held and ENTITY.DoesEntityExist(held)) then
            return
        end
        local amount = angle and STEPS[step][2] or STEPS[step][1]
        pose[field] = pose[field] + sign * amount
        hold(held)
        say(poseText())
    end
end

local TUNE = {
    { "klfwd", "UP", nudge("y", 1) },
    { "klback", "DOWN", nudge("y", -1) },
    { "klright", "RIGHT", nudge("x", 1) },
    { "klleft", "LEFT", nudge("x", -1) },
    { "klup", "PAGEUP", nudge("z", 1) },
    { "kldown", "PAGEDOWN", nudge("z", -1) },
    { "klturnl", "INSERT", nudge("yaw", 1, true) },
    { "klturnr", "DELETE", nudge("yaw", -1, true) },
    { "klrolll", "HOME", nudge("roll", -1, true) },
    { "klrollr", "END", nudge("roll", 1, true) },
    { "klpitchu", "9", nudge("pitch", 1, true) },
    { "klpitchd", "0", nudge("pitch", -1, true) },
    { "klstep", "BACKSPACE", function()
        if held then
            step = step % #STEPS + 1
            say(poseText())
        end
    end },
    { "klprint", "ENTER", function()
        if held then
            say("pose: /kl pose " .. ("%.2f %.2f %.2f %.0f %.0f %.0f"):format(pose.x, pose.y, pose.z, pose.pitch,
                pose.roll, pose.yaw))
        end
    end },
}
for _, t in ipairs(TUNE) do
    Commands.register { name = t[1], help = "kayak probe tuning key", key = t[2], run = t[3] }
end

Commands.register {
    name = "kl",
    help = "Kayak probe (N292): racks, parts, remember, diff, carry, carry <n> [slot], stop, plain (shoulder carry, tune with keys), pose x y z pitch roll yaw, drop",
    params = {
        { name = "what", type = "string" },
        { name = "a", type = "string", optional = true },
        { name = "b", type = "rest", optional = true },
    },
    run = function(_, args)
        Thread.spawn(function()
            local ok, err = pcall(function()
                if args.what == "parts" then
                    partsOf()
                elseif args.what == "racks" then
                    racks()
                elseif args.what == "remember" then
                    remember()
                elseif args.what == "diff" then
                    diff()
                elseif args.what == "carry" then
                    carry(args.a, args.b)
                elseif args.what == "stop" then
                    stopAsked = true
                    say(sweeping and "stopping after this try" or "nothing to stop")
                elseif args.what == "plain" then
                    plain()
                elseif args.what == "pose" then
                    setPose(((args.a or "") .. " " .. (args.b or "")))
                elseif args.what == "drop" then
                    drop()
                else
                    say("one of: racks, parts, remember, diff, carry, carry <n> [slot], stop, plain, pose x y z pitch roll yaw, drop")
                end
            end)
            if not ok then
                say("failed: " .. tostring(err))
            end
        end)
    end,
}
