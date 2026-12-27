-- kayaklab: the N306 probe for the kayaks mod (gta6-ugc-mp
-- docs/CARRY-AND-ROOF-LOADS.md). Two questions:
--
--   1. Can the player hold a shoulder-carry pose while carrying a kayak? The
--      kayak isn't carriable (N292), and props can't be spawned (Vehicles.spawn
--      refuses them), but peds can, and the game carries people over the
--      shoulder. Carry an invisible ped through the game's carry system for
--      its pose, and fix the kayak on the shoulder as the mod does.
--        /kl body [n] [flags] [alive]  carry a limp ped with config n (default
--                            1) and flags (0, 16, 512, 1024; default 0)
--        /kl bodies          every config with each flags value; lists the ones
--                            that took
--        /kl show, /kl hide  the ped in sight (it starts hidden), and not
--        /kl watch           log each change in the carry and the inputs pressed
--        /kl kayak           fix the nearest kayak on the shoulder as well
--        /kl pose x y z pitch roll heading   move it (metres, degrees)
--        /kl drop            let go of all of it
--
--   2. Can the mod use the game's own prompt instead of its hint? The game's
--      scripts register an interaction, label it, and are told when it is
--      used.
--        /kl prompt [n]      an interaction of type n (default 1) on the
--                            nearest kayak; watch for the prompt and press E
--        /kl at [n]          the same, at the kayak's position instead
--        /kl label <name|0xhex>   label it (a key such as pickup_generic)
--        /kl labels [verbs|down]  every label in the list (or a list of guesses), 3 s
--                            each, named in the hint
--        /kl text <name|0xhex>    the label as a text object instead
--        /kl unprompt        remove it
--
-- Everything prints to the F8 console and ugc.log. Removed when N306 closes.

local ORDER = 2
local KAYAK = Hash.modelKey("kayak")
local CONTEXT = Hash.joaat("INPUT_CONTEXT")

-- Carry configs as the game's scripts pass them, most used first; the first
-- three carry bags on the back, the fifth people (from the decompiled scripts).
local CONFIGS = {
    0xF381087C, 0x55AC3519, 0xE6EA53BE, 0xDB25C84A, 0xD1AC017E, 0x16DA5CD7,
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

-- Interaction types the scripts register, most used first. The first is used
-- at a position; the next three on an entity (the player).
local TYPES = {
    0x86466347, 0x881F0204, 0x0A69B3A2, 0x7E8AC807, 0xFA7CD27F, 0x7576AE41,
    0x5B38252B, 0x9CE3CBAE, 0x7C4E820A, 0x6890ED70, 0x3D324994, 0x32D123B6,
    0x219D0EAD, 0xDB6DBC28,
}

-- Labels: keys the scripts name, guesses, then the hashes they use most.
local LABELS = {
    "pickup_generic", "bag", "interact_generic", "prompt_inspect", "prompt_leave",
    "pickup", "pick_up", "put_down", "drop", "carry", "load", "unload", "place", "take", "stow",
    0x5BFB936A, 0x4F418EFB, 0x914B67CF, 0xBC6589EF, 0x303CA3B7, 0x18693903, 0x2A3A2899,
    0xD034F061, 0x612277D7, 0x44C423F6, 0x0FAE971E, 0x8BC2DC0B, 0x0521BD15, 0x792839F3,
    0xCDADD183, 0xC9145053, 0xA4926B62, 0x395900D7, 0xF4A6EE0A, 0xB4E83545, 0x9EA6F88D,
    0x237B9D9D, 0x22509B7E, 0xCFF9BEB2, 0x993633F8, 0x90C0D083, 0x382EFCF6, 0xE14D8492,
    0xC1A69AC3, 0x81BF6893, 0x68D4218E, 0x1D95ED45, 0xFD506A00, 0xE5A82A19, 0xDECF669F,
    0xDA4E56C6, 0xAB88AC30, 0xA106B2F6, 0xA07C421E, 0x6F0E0F44, 0x6D0216F3, 0x66F4D998,
    0x42D64FC9, 0x4028330A, 0xF237C571, 0xEC3E83D3, 0xC2E337A8, 0xC096BF17, 0x97F3D0C1,
}

-- Guesses after the keys the game is known to have (interact_<verb>,
-- pickup_generic): `/kl labels verbs`.
local VERBS = {
    "interact_put_down",
    "put_down_generic",
    "interact_putdown",
    "putdown_generic",
    "interact_drop",
    "drop_generic",
    "interact_place",
    "place_generic",
    "interact_set_down",
    "set_down_generic",
    "interact_stow",
    "stow_generic",
    "interact_store",
    "store_generic",
    "interact_stash",
    "stash_generic",
    "interact_load",
    "load_generic",
    "interact_unload",
    "unload_generic",
    "interact_take",
    "take_generic",
    "interact_take_off",
    "take_off_generic",
    "interact_remove",
    "remove_generic",
    "interact_detach",
    "detach_generic",
    "interact_attach",
    "attach_generic",
    "interact_mount",
    "mount_generic",
    "interact_dismount",
    "dismount_generic",
    "interact_strap",
    "strap_generic",
    "interact_unstrap",
    "unstrap_generic",
    "interact_carry",
    "carry_generic",
    "interact_lift",
    "lift_generic",
    "interact_grab",
    "grab_generic",
    "interact_hold",
    "hold_generic",
    "interact_release",
    "release_generic",
    "interact_pick_up",
    "pick_up_generic",
    "interact_pickup",
    "pickup_generic",
    "interact_collect",
    "collect_generic",
    "interact_equip",
    "equip_generic",
    "interact_unequip",
    "unequip_generic",
    "interact_holster",
    "holster_generic",
    "interact_launch",
    "launch_generic",
    "interact_push",
    "push_generic",
    "interact_return",
    "return_generic",
    "interact_leave",
    "leave_generic",
    "interact_put_away",
    "put_away_generic",
    "interact_putaway",
    "putaway_generic",
    "interact_use",
    "use_generic",
    "interact_move",
    "move_generic",
    "interact_swap",
    "swap_generic",
    "interact_rack",
    "rack_generic",
    "prompt_put_down",
    "prompt_drop",
    "prompt_place",
    "prompt_stow",
    "prompt_load",
    "prompt_unload",
    "prompt_take",
    "prompt_pick_up",
    "prompt_pickup",
    "prompt_carry",
}

-- Second round, for put down: `/kl labels down`.
local DOWN = {
    "interact_put",
    "put_generic",
    "prompt_put",
    "interact_putdown",
    "putdown_generic",
    "prompt_putdown",
    "interact_put_down",
    "put_down_generic",
    "prompt_put_down",
    "interact_set",
    "set_generic",
    "prompt_set",
    "interact_set_down",
    "set_down_generic",
    "prompt_set_down",
    "interact_setdown",
    "setdown_generic",
    "prompt_setdown",
    "interact_lay",
    "lay_generic",
    "prompt_lay",
    "interact_lay_down",
    "lay_down_generic",
    "prompt_lay_down",
    "interact_lower",
    "lower_generic",
    "prompt_lower",
    "interact_dump",
    "dump_generic",
    "prompt_dump",
    "interact_discard",
    "discard_generic",
    "prompt_discard",
    "interact_throw",
    "throw_generic",
    "prompt_throw",
    "interact_toss",
    "toss_generic",
    "prompt_toss",
    "interact_let_go",
    "let_go_generic",
    "prompt_let_go",
    "interact_letgo",
    "letgo_generic",
    "prompt_letgo",
    "interact_ground",
    "ground_generic",
    "prompt_ground",
    "interact_down",
    "down_generic",
    "prompt_down",
    "interact_deposit",
    "deposit_generic",
    "prompt_deposit",
    "interact_dropoff",
    "dropoff_generic",
    "prompt_dropoff",
    "interact_drop_off",
    "drop_off_generic",
    "prompt_drop_off",
    "interact_unload",
    "unload_generic",
    "prompt_unload",
    "interact_unpack",
    "unpack_generic",
    "prompt_unpack",
    "interact_place_down",
    "place_down_generic",
    "prompt_place_down",
    "interact_leave",
    "leave_generic",
    "prompt_leave",
    "interact_abandon",
    "abandon_generic",
    "prompt_abandon",
    "interact_release",
    "release_generic",
    "prompt_release",
    "interact_free",
    "free_generic",
    "prompt_free",
    "interact_stand",
    "stand_generic",
    "prompt_stand",
    "interact_rest",
    "rest_generic",
    "prompt_rest",
    "interact_plant",
    "plant_generic",
    "prompt_plant",
    "interact_position",
    "position_generic",
    "prompt_position",
    "interact_stop_carry",
    "stop_carry_generic",
    "prompt_stop_carry",
    "interact_stopcarrying",
    "stopcarrying_generic",
    "prompt_stopcarrying",
    "interact_stop_carrying",
    "stop_carrying_generic",
    "prompt_stop_carrying",
    "interact_end",
    "end_generic",
    "prompt_end",
    "interact_cancel",
    "cancel_generic",
    "prompt_cancel",
    "interact_dismiss",
    "dismiss_generic",
    "prompt_dismiss",
    "interact_finish",
    "finish_generic",
    "prompt_finish",
    "carry_drop",
    "carry_place",
    "carry_putdown",
    "carry_put_down",
    "drop_carry",
    "place_carry",
    "drop_item",
    "place_item",
    "item_drop",
    "item_place",
    "drop_object",
    "place_object",
    "object_drop",
    "object_place",
    "pickup_drop",
    "pickup_place",
    "putdown",
    "drop",
    "place",
}

local function say(text)
    Log.info("kl: " .. text)
end

-- The probe's line in the mod's hint, so it can be read without the console.
local function show(text)
    pcall(UI.send, { type = "hint", text = text })
end

local function hex(n)
    return ("0x%08X"):format(n & 0xFFFFFFFF)
end

-- A hash as the int parameters want it: -2^31 to 2^31 - 1.
local function signed(n)
    n = n & 0xFFFFFFFF
    return n >= 0x80000000 and n - 0x100000000 or n
end

local function me()
    return PLAYER.PlayerPedId()
end

-- A native by namespace and name; nil, and a line in the log, if there is none.
local function native(ns, name)
    local t = rawget(_G, ns)
    local f = t and t[name]
    if not f then
        say(("no native %s.%s here"):format(ns, name))
    end
    return f
end

local function call(ns, name, ...)
    local f = native(ns, name)
    if not f then
        return false, "missing"
    end
    return pcall(f, ...)
end

local function keyOf(v)
    if type(v) == "number" then
        return v & 0xFFFFFFFF, hex(v)
    end
    local n = tostring(v)
    if n:match("^0x%x+$") then
        local h = tonumber(n:sub(3), 16)
        return h, hex(h)
    end
    return Hash.joaat(n) & 0xFFFFFFFF, n
end

local function nearestKayak(reach)
    local here = ENTITY.GetEntityCoords(me(), true)
    local best, bestD
    for _, e in ipairs(Vehicles.nearby()) do
        if ENTITY.DoesEntityExist(e) and ENTITY.GetEntityModel(e) == KAYAK then
            local at = ENTITY.GetEntityCoords(e, true)
            local d = math.sqrt((at.x - here.x) ^ 2 + (at.y - here.y) ^ 2 + (at.z - here.z) ^ 2)
            if d <= reach and (not bestD or d < bestD) then
                best, bestD = e, d
            end
        end
    end
    return best
end

-- 1. The carry pose ---------------------------------------------------------------

local body     -- the hidden ped carried for its pose, while there is one
local kayak    -- the kayak on the shoulder, while there is one
local stopAsked, sweeping = false, false
local pose = {}
for i, k in ipairs({ "x", "y", "z" }) do pose[k] = LOADS.kayak.carry.offset[i] end
for i, k in ipairs({ "pitch", "roll", "heading" }) do pose[k] = LOADS.kayak.carry.rotation[i] end

local function deleteBody()
    if body and ENTITY.DoesEntityExist(body) then
        call("PED", "DetachCarriableEntity", body, false, false)
        if ENTITY.IsEntityAttached(body) then
            ENTITY.DetachEntity(body, true, true)
        end
        for _ = 1, 20 do
            ENTITY.SetEntityAsMissionEntity(body, true, true)
            if ENTITY.DeleteEntity(body) == 0 then break end
        end
    end
    body = nil
end

-- A ped of the player's own model beside them, out of sight (Peds.spawn
-- makes it invisible), and
-- limp unless `alive`: the scripts carry people who can't walk.
local function makeBody(alive)
    deleteBody()
    local at = ENTITY.GetOffsetFromEntityInWorldCoords(me(), { x = 0, y = 0.8, z = 0 })
    local ok, b = pcall(Peds.spawn, ENTITY.GetEntityModel(me()), at, 0) -- the player's own model
    if not ok or not b or b == 0 then
        say("the ped couldn't be made: " .. tostring(b))
        return nil
    end
    body = b
    ENTITY.SetEntityAsMissionEntity(b, true, true)
    if not alive then
        call("ENTITY", "SetEntityHealth", b, 0, 0, false, false)
    end
    return b
end

local function carrying()
    local ped = me()
    local _, some = call("PED", "IsPedCarryingSomething", ped, 0)
    local _, first = call("PED", "GetFirstEntityPedIsCarrying", ped)
    return some == true or (body ~= nil and first == body), first
end

-- The scripts' recipe: request the config, wait for it, then the task.
local function carryBody(cfg, flags, alive, wait)
    local ped = me()
    TASK.ClearPedTasks(ped, false, false)
    local b = makeBody(alive)
    if not b then
        return false, false, nil, true
    end
    Thread.sleep(300)
    call("TASK", "RequestCarriableConfig", cfg, ped)
    local waited = 0
    while not select(2, call("TASK", "HasRequestedCarriableConfigLoaded", cfg, ped)) and waited < 1000 do
        Thread.sleep(100)
        waited = waited + 100
    end
    call("TASK", "TaskCarriable", b, cfg, ped, 0, flags)
    Thread.sleep(wait)
    local took, first = carrying()
    return took, waited < 1000, first
end

local FLAGS = { 0, 16, 512, 1024 }

-- `/kl watch`: logs every change in the carry, and which inputs were pressed,
-- to see what the game's own Drop and Throw do.
local INPUTS = {
    "INPUT_ENTER", "INPUT_CONTEXT", "INPUT_CONTEXT_SECONDARY", "INPUT_ATTACK", "INPUT_AIM",
    "INPUT_JUMP", "INPUT_RELOAD", "INPUT_COVER", "INPUT_DETONATE", "INPUT_MELEE_ATTACK_LIGHT",
    "INPUT_MELEE_ATTACK_HEAVY", "INPUT_THROW_GRENADE", "INPUT_SPRINT", "INPUT_DUCK", "INPUT_PICKUP",
    "INPUT_DROP", "INPUT_THROW", "INPUT_INTERACT", "INPUT_INTERACTION_MENU", "INPUT_SELECT_WEAPON",
}
local watching = 0

local function watchCarry()
    watching = watching + 1
    local mine = watching
    say("watching the carry; press the game's Drop or Throw (/kl stop to stop)")
    local last
    while watching == mine do
        local took, first = carrying()
        local _, state = call("ENTITY", "GetCarriableEntityState", body or 0)
        local _, on = call("ENTITY", "IsEntityAttachedToEntity", body or 0, me())
        local line = ("carrying=%s first=%s ped state=%s ped on me=%s ped exists=%s"):format(tostring(took),
            tostring(first), state and hex(state) or "nil", tostring(on), tostring(body ~= nil and ENTITY.DoesEntityExist(body)))
        if line ~= last then
            say(line)
            last = line
        end
        for _, name in ipairs(INPUTS) do
            local ok, pressed = call("PAD", "IsControlJustPressed", 0, Hash.joaat(name))
            if ok and pressed then
                say("pressed " .. name)
            end
        end
        Thread.sleep(0)
    end
end

local function bodyOne(n, flags, alive)
    n, flags = tonumber(n) or 1, tonumber(flags) or 0
    local cfg = CONFIGS[n]
    if not cfg then
        return say(("config 1-%d, then flags (0, 16, 512, 1024), then alive to keep the ped standing"):format(#CONFIGS))
    end
    local took, loaded, first = carryBody(cfg, flags, alive == "alive", 2000)
    say(("body config %d %s flags %d%s: loaded=%s took=%s carrying=%s attached to=%s (me=%s)"):format(n, hex(cfg), flags,
        alive == "alive" and " alive" or "", tostring(loaded), tostring(took), tostring(first),
        tostring(body and ENTITY.GetEntityAttachedTo(body)), tostring(me())))
    show(("body %d flags %d: %s"):format(n, flags, took and "carried" or "not carried"))
end

local function bodySweep()
    if sweeping then
        return say("already sweeping (/kl stop)")
    end
    sweeping, stopAsked = true, false
    local hits, n = {}, 0
    local total = #CONFIGS * #FLAGS
    say(("sweeping %d tries (configs x flags 0, 16, 512, 1024), about 6 min; stand still, /kl stop to stop"):format(total))
    for _, flags in ipairs(FLAGS) do
        for i, cfg in ipairs(CONFIGS) do
            if stopAsked then break end
            local took, _, _, failed = carryBody(cfg, flags, false, 800)
            if failed then
                say("no ped, so the sweep stops")
                stopAsked = true
                break
            end
            n = n + 1
            if took then
                hits[#hits + 1] = ("%d %d"):format(i, flags)
                say(("TOOK IT: /kl body %d %d"):format(i, flags))
            end
            if n % 10 == 0 then
                show(("bodies: %d/%d, %d took"):format(n, total, #hits))
            end
        end
    end
    deleteBody()
    TASK.ClearPedTasks(me(), false, false)
    sweeping = false
    say(("body sweep done: %d tried, %d took%s"):format(n, #hits, #hits > 0 and (": " .. table.concat(hits, "; ")) or ""))
    show(("bodies done: %d took"):format(#hits))
end

local function fixKayak()
    if not kayak then return end
    ENTITY.AttachEntityToEntity(kayak, me(), 0, { x = pose.x, y = pose.y, z = pose.z },
        { x = math.rad(pose.pitch), y = math.rad(pose.roll), z = math.rad(pose.heading) },
        false, false, false, false, ORDER)
end

local function kayakOn()
    kayak = nearestKayak(4)
    if not kayak then
        return say("no kayak within 4 m (/car kayak)")
    end
    fixKayak()
    ENTITY.SetEntityNoCollisionEntity(kayak, me(), true)
    say(("kayak on the shoulder at %.2f %.2f %.2f, %g %g %g"):format(pose.x, pose.y, pose.z, pose.pitch, pose.roll, pose.heading))
end

local function setPose(text)
    local v = {}
    for n in text:gmatch("%S+") do v[#v + 1] = tonumber(n) end
    if #v ~= 6 then
        return say("pose x y z pitch roll heading")
    end
    pose = { x = v[1], y = v[2], z = v[3], pitch = v[4], roll = v[5], heading = v[6] }
    fixKayak()
    say(("pose: /kl pose %g %g %g %g %g %g"):format(v[1], v[2], v[3], v[4], v[5], v[6]))
end

local function dropAll()
    if kayak and ENTITY.DoesEntityExist(kayak) then
        ENTITY.DetachEntity(kayak, true, true)
    end
    kayak = nil
    deleteBody()
    TASK.ClearPedTasks(me(), false, false)
    say("dropped")
end

-- 2. The game's prompt ---------------------------------------------------------------

local prompt   -- { id, kind, label }
local labelCycle = 0

local function unprompt()
    labelCycle = labelCycle + 1
    if prompt then
        call("PLAYER", "N_0x00F6E2618E1D85F7", prompt.id)
        say("prompt removed")
    end
    prompt = nil
    KAYAKLAB_QUIET = nil
end

local function setLabel(v)
    if not prompt then
        return say("no prompt (/kl prompt)")
    end
    local key, name = keyOf(v)
    local ok, err = call("PLAYER", "SetInteractionActionLabel", prompt.id, signed(key))
    prompt.label = name
    say(("label %s (%s): %s"):format(name, hex(key), ok and "set" or tostring(err)))
end

local function setText(v)
    if not prompt then
        return say("no prompt (/kl prompt)")
    end
    local key, name = keyOf(v)
    local ok, text = call("_UNNAMED", "N_0x2383CE86E9D52467", 0, signed(key), 0)
    say(("text object for %s: %s %s"):format(name, tostring(ok), tostring(text)))
    if ok then
        local done, err = call("PLAYER", "SetInteractionActionText", prompt.id, text)
        say("text set: " .. (done and "yes" or tostring(err)))
    end
end

-- Watches the prompt each frame and logs each change.
local function watch(p)
    Thread.spawn(function()
        local last = {}
        while prompt == p do
            local _, done = call("_UNNAMED", "IsInteractionActionFlagBit20Set", p.id)
            local _, state1 = call("PLAYER", "IsInteractionActionInState1", p.id)
            local _, pressed = call("PAD", "IsControlJustPressed", 0, CONTEXT)
            local now = { done = done, state1 = state1 }
            if now.done ~= last.done or now.state1 ~= last.state1 then
                say(("prompt %d: completed=%s state1=%s"):format(p.id, tostring(done), tostring(state1)))
                last = now
            end
            if pressed then
                say(("E pressed; prompt completed=%s"):format(tostring(done)))
            end
            Thread.sleep(0)
        end
    end)
end

local function promptOn(n, atPosition)
    unprompt()
    n = tonumber(n) or 1
    local kind = TYPES[n]
    if not kind then
        return say(("type 1-%d"):format(#TYPES))
    end
    local k = nearestKayak(6)
    if not k then
        return say("no kayak within 6 m (/car kayak)")
    end
    local zero = { x = 0, y = 0, z = 0 }
    local ok, id
    if atPosition then
        ok, id = call("PLAYER", "N_0x80354D9FD1E3C19F", signed(kind), ENTITY.GetEntityCoords(k, true), 0, zero, true, false, 0, false)
    else
        ok, id = call("PLAYER", "N_0x80354D9FD1E3C19F", signed(kind), zero, k, zero, true, false, 0, false)
    end
    say(("register type %d %s %s: %s %s"):format(n, hex(kind), atPosition and "at the kayak" or "on the kayak", tostring(ok), tostring(id)))
    if not ok or not math.tointeger(id) or id == 0 then
        return
    end
    prompt = { id = id, kind = kind }
    KAYAKLAB_QUIET = true -- the mod's own E stands aside until /kl unprompt
    local granted = call("PLAYER", "ClearInteractionActionFlagBit1", id)
    say("granted: " .. tostring(granted))
    setLabel("pickup_generic")
    watch(prompt)
end

local function cycleLabels(which)
    if not prompt then
        return say("no prompt (/kl prompt)")
    end
    local list = which == "verbs" and VERBS or which == "down" and DOWN or LABELS
    labelCycle = labelCycle + 1
    local mine = labelCycle
    for i, v in ipairs(list) do
        if labelCycle ~= mine or not prompt then return end
        setLabel(v)
        local _, name = keyOf(v)
        show(("label %d/%d: %s"):format(i, #list, name))
        Thread.sleep(3000)
    end
    say("labels done")
end

-- Commands -------------------------------------------------------------------------

local USAGE = "body [n] [flags] [alive], bodies, watch, stop, show, hide, kayak, pose x y z pitch roll heading, drop, prompt [n], at [n], label <name|0xhex>, labels [verbs|down], text <name|0xhex>, unprompt"

Commands.register {
    name = "kl",
    help = "Kayak probe (N306): " .. USAGE,
    params = {
        { name = "what", type = "string" },
        { name = "a", type = "string", optional = true },
        { name = "b", type = "rest", optional = true },
    },
    run = function(_, args)
        Thread.spawn(function()
            local ok, err = pcall(function()
                local w = args.what
                if w == "body" then
                    local rest = {}
                    for x in (args.b or ""):gmatch("%S+") do rest[#rest + 1] = x end
                    bodyOne(args.a, rest[1], rest[2])
                elseif w == "bodies" then bodySweep()
                elseif w == "stop" then stopAsked = true; labelCycle = labelCycle + 1; watching = watching + 1; say("stopping")
                elseif w == "watch" then watchCarry()
                elseif w == "hide" or w == "show" then
                    if body then ENTITY.SetEntityVisible(body, w == "show", false) end
                    say("ped " .. (w == "show" and "shown" or "hidden"))
                elseif w == "kayak" then kayakOn()
                elseif w == "pose" then setPose((args.a or "") .. " " .. (args.b or ""))
                elseif w == "drop" then dropAll()
                elseif w == "prompt" then promptOn(args.a, false)
                elseif w == "at" then promptOn(args.a, true)
                elseif w == "label" then setLabel(args.a or "pickup_generic")
                elseif w == "labels" then cycleLabels(args.a)
                elseif w == "text" then setText(args.a or "pickup_generic")
                elseif w == "unprompt" then unprompt()
                else say("one of: " .. USAGE)
                end
            end)
            if not ok then
                say("failed: " .. tostring(err))
            end
        end)
    end,
}

Events.on("resource:stopping", function()
    unprompt()
    pcall(dropAll)
end)
