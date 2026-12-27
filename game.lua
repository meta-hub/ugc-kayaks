-- The game's own ways, found with the N306 probe (gta6-ugc-mp
-- docs/CARRY-AND-ROOF-LOADS.md): its interaction prompt, and its carry pose.
-- client.lua uses them when they work and falls back to its hint and a plain
-- carry when they don't, so a game that refuses any of this still plays.

-- The prompt -----------------------------------------------------------------------------
-- An interaction registered on an entity shows the game's prompt with its own
-- key (R for this type). A use reads as one frame of "completed", so it is checked every
-- frame. Hashes go to these int parameters as signed numbers.

GamePrompt = { works = true }

-- Of the 14 types the scripts register, this one shows in the prompt corner
-- on R. 0x86466347 floats over the entity on F, which is also getting in a
-- car, so a kayak on a car kept the player out of it.
local INTERACTION = 0x9CE3CBAE

local ZERO = { x = 0, y = 0, z = 0 }

-- Labels the game has: "Pick up", stow (load), detach (take off).
GamePrompt.LABELS = {
    pick = Hash.joaat("pickup_generic"),
    load = Hash.joaat("stow_generic"),
    take = Hash.joaat("interact_detach"),
}

local function signed(n)
    n = n & 0xFFFFFFFF
    return n >= 0x80000000 and n - 0x100000000 or n
end

local live -- { id, entity, kind }

local function give_up(why)
    GamePrompt.works = false
    Log.warn("kayaks: the game's prompt doesn't work here, so the hint is used: " .. tostring(why))
end

local function unregister(p)
    pcall(PLAYER.N_0x00F6E2618E1D85F7, p.id)
end

-- Shows the game's prompt for `kind` on `entity`, or none with nil. Returns
-- whether the game's prompt is showing.
function GamePrompt.show(kind, entity)
    if not GamePrompt.works then
        return false
    end
    if live and live.kind == kind and live.entity == entity then
        return true
    end
    if live then
        unregister(live)
        live = nil
    end
    if not kind then
        return true
    end
    local ok, id = pcall(PLAYER.N_0x80354D9FD1E3C19F, signed(INTERACTION), ZERO, entity, ZERO, true, false, 0, false)
    if not ok or not math.tointeger(id) or id == 0 then
        give_up(ok and ("no interaction: " .. tostring(id)) or id)
        return false
    end
    live = { id = id, entity = entity, kind = kind }
    local fine, why = pcall(function()
        PLAYER.ClearInteractionActionFlagBit1(id)
        PLAYER.SetInteractionActionLabel(id, signed(GamePrompt.LABELS[kind]))
    end)
    if not fine then
        unregister(live)
        live = nil
        give_up(why)
        return false
    end
    return true
end

-- The kind the player just used, this frame, or nil.
function GamePrompt.used()
    if not live then
        return nil
    end
    local ok, done = pcall(_UNNAMED.IsInteractionActionFlagBit20Set, live.id)
    return ok and done == true and live.kind or nil
end

function GamePrompt.clear()
    GamePrompt.show(nil)
end


-- The carry pose -------------------------------------------------------------------------
-- A kayak isn't carriable, but a limp ped is: the player carries an unseen one
-- of their own model with the game's people carry, for its pose and its Drop
-- and Throw prompts, and the kayak is fixed on the shoulder over it. The ped
-- is only in this game (Peds.spawn), and starts invisible.

ShoulderCarry = { works = true }

local CARRY_CONFIG = 0xD1AC017E
local CARRIED, LETTING_GO = 5, 6 -- GET_CARRIABLE_ENTITY_STATE: 5, then 6, then 0 (Drop) or 3 (Throw)

local function delete(ped)
    if not ped or not ENTITY.DoesEntityExist(ped) then
        return
    end
    pcall(PED.DetachCarriableEntity, ped, false, false)
    for _ = 1, 20 do
        ENTITY.SetEntityAsMissionEntity(ped, true, true)
        if ENTITY.DeleteEntity(ped) == 0 then
            break
        end
    end
end

-- Starts the pose; call from a thread (spawning waits). Returns the carry,
-- { ped, carried }, or nil when the game won't.
function ShoulderCarry.start()
    if not ShoulderCarry.works then
        return nil
    end
    local player = PLAYER.PlayerPedId()
    local at = ENTITY.GetOffsetFromEntityInWorldCoords(player, { x = 0, y = 0.6, z = 0 })
    local ok, ped = pcall(Peds.spawn, ENTITY.GetEntityModel(player), at, ENTITY.GetEntityHeading(player))
    if not ok or not ped or ped == 0 then
        ShoulderCarry.works = false
        Log.warn("kayaks: no carry pose, so a plain carry: " .. tostring(ped))
        return nil
    end
    local fine, why = pcall(function()
        ENTITY.SetEntityAsMissionEntity(ped, true, true)
        ENTITY.SetEntityHealth(ped, 0, 0, false, false)
        TASK.RequestCarriableConfig(CARRY_CONFIG, player)
        local waited = 0
        while not TASK.HasRequestedCarriableConfigLoaded(CARRY_CONFIG, player) and waited < 1000 do
            Thread.sleep(100)
            waited = waited + 100
        end
        TASK.TaskCarriable(ped, CARRY_CONFIG, player, 0, 0)
    end)
    if not fine then
        delete(ped)
        ShoulderCarry.works = false
        Log.warn("kayaks: no carry pose, so a plain carry: " .. tostring(why))
        return nil
    end
    return { ped = ped, carried = false, since = Timer.now() }
end

-- Where the carry is: "starting", "carried", "letting go", "ended" (the
-- game's Drop or Throw, or anything else that ended it), or "failed" (the
-- game never took the ped). Carried is the ped's own state (5, then 6) or
-- the player carrying something; once carried, anything else is the end.
local function read(c)
    if not ENTITY.DoesEntityExist(c.ped) then
        return "ended", "the ped is gone"
    end
    local okC, carrying = pcall(PED.IsPedCarryingSomething, PLAYER.PlayerPedId(), 0)
    local okS, state = pcall(ENTITY.GetCarriableEntityState, c.ped)
    state = okS and math.tointeger(state) and (state & 0xFFFFFFFF) or nil
    local why = ("carrying=%s state=%s"):format(okC and tostring(carrying) or "?", tostring(state))
    if state == CARRIED or state == LETTING_GO or (state == nil and okC and carrying == true) then
        c.carried = true
        return state == LETTING_GO and "letting go" or "carried", why
    end
    if not c.carried then
        return Timer.now() - c.since < 3000 and "starting" or "failed", why
    end
    return "ended", why
end

function ShoulderCarry.state(c)
    local now, why = read(c)
    if now ~= c.last then
        Log.info(("kayaks: carry pose %s (%s)"):format(now, why))
        c.last = now
    end
    return now
end

-- Ends the pose at once, and the ped with it.
function ShoulderCarry.stop(c)
    if not c then
        return
    end
    delete(c.ped)
    local player = PLAYER.PlayerPedId()
    local ok, still = pcall(PED.IsPedCarryingSomething, player, 0)
    if ok and still then
        TASK.ClearPedTasks(player, false, false)
    end
end
