-- kayaklab: the N292 probe for the kayaks mod (gta6-ugc-mp
-- docs/CARRY-AND-ROOF-LOADS.md). Two questions only:
--   1. Is each rack (Roof, Rear Bed) one part of its own?  /kl remember, fit
--      it at a mod shop, /kl diff.  /kl parts lists a car's parts.
--   2. Does TASK_CARRIABLE take a kayak when a script forces it?  /kl carry,
--      /kl carry next.  /kl plain is the overhead attach the mod will use.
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

-- 2. Carrying --------------------------------------------------------------------

local tried = 0 -- index into CONFIGS of the last try

local function report(k, label)
    local ped = me()
    local holding = PED.GetFirstEntityPedIsCarrying(ped)
    local on = ENTITY.GetEntityAttachedTo(k)
    say(("%s: carrying=%s first carried=%s kayak attached to=%s (me=%s)"):format(label,
        tostring(PED.IsPedCarryingSomething(ped, 0)), tostring(holding), tostring(on), tostring(ped)))
end

local function letGo(k)
    pcall(PED.DetachCarriableEntity, k, false, false)
    if ENTITY.IsEntityAttached(k) then
        ENTITY.DetachEntity(k, true, true)
    end
end

local function carry(which, slotName)
    local k = kayak()
    if not k then
        return say("no kayak within 4 m (/car kayak)")
    end
    if which == "next" then
        tried = tried % #CONFIGS + 1
    elseif tonumber(which) then
        tried = math.max(1, math.min(#CONFIGS, math.floor(tonumber(which))))
    elseif tried == 0 then
        tried = 1
    end
    local slot = SLOTS[slotName or "none"]
    if not slot then
        return say("slot is one of none, left, right, back")
    end
    local cfg = CONFIGS[tried]
    local ped = me()
    local options = {}
    for i = 0, 3 do
        options[#options + 1] = hex(ENTITY.GetOptimalCarryConfig(k, i))
    end
    say(("kayak carriable=%s, optimal configs [%s]"):format(tostring(TASK.GetIsCarriableEntity(k)),
        table.concat(options, " ")))
    letGo(k)
    TASK.RequestCarriableConfig(cfg, ped)
    local waited = 0
    while not TASK.HasRequestedCarriableConfigLoaded(cfg, ped) and waited < 3000 do
        Thread.sleep(100)
        waited = waited + 100
    end
    local label = ("config %d/%d %s slot %s"):format(tried, #CONFIGS, hex(cfg), slotName or "none")
    if waited >= 3000 then
        say(label .. ": never loaded, trying anyway")
    end
    TASK.TaskCarriable(k, cfg, ped, slot, 0)
    Thread.sleep(1500)
    report(k, label)
end

-- The overhead carry the mod will use: upside down on the ped's root.
local function plain()
    local k = kayak()
    if not k then
        return say("no kayak within 4 m (/car kayak)")
    end
    local ped = me()
    letGo(k)
    ENTITY.AttachEntityToEntity(k, ped, 0, { x = 0, y = 0, z = 0.95 }, { x = 0, y = math.pi, z = 0 },
        false, false, false, false, ORDER)
    ENTITY.SetEntityNoCollisionEntity(k, ped, false)
    Thread.sleep(200)
    report(k, "plain overhead attach")
end

local function drop()
    local k = kayak()
    if not k then
        return say("no kayak within 4 m")
    end
    letGo(k)
    TASK.ClearPedTasks(me(), false, false)
    say("let go")
end

Commands.register {
    name = "kl",
    help = "Kayak probe (N292): parts, remember, diff, carry [n|next] [none|left|right|back], plain, drop",
    params = {
        { name = "what", type = "string" },
        { name = "a", type = "string", optional = true },
        { name = "b", type = "string", optional = true },
    },
    run = function(_, args)
        Thread.spawn(function()
            local ok, err = pcall(function()
                if args.what == "parts" then
                    partsOf()
                elseif args.what == "remember" then
                    remember()
                elseif args.what == "diff" then
                    diff()
                elseif args.what == "carry" then
                    carry(args.a, args.b)
                elseif args.what == "plain" then
                    plain()
                elseif args.what == "drop" then
                    drop()
                else
                    say("one of: parts, remember, diff, carry [n|next] [slot], plain, drop")
                end
            end)
            if not ok then
                say("failed: " .. tostring(err))
            end
        end)
    end,
}
