-- The half of Kayaks that keeps the layouts: where kayaks go on each car.
-- Players' games ask for them all when the resource starts, staff with
-- `kayaks.edit` save and delete them with the /kayakrack editor, and every
-- change goes to everyone. Who may pick a kayak up or take one off a car is
-- core's rule (gta6-ugc-mp N294), not this mod's.
--
-- Records (Storage, one string each, at most 4096 bytes):
--   layout_<model>_<part>  one layout, JSON (below)
--   index_<n>              the layouts' keys, PER_INDEX to a record, n from 1
--   index_pages            how many index records there are
--
-- A layout: { model = "0x<16 hex>", part = "0x<8 hex>" (0x00000000 for a rack
--   the model always has), slots = { { offset = { x, y, z } metres in the
--   car's frame, rotation = { pitch, roll, heading } degrees, fits = a LOADS
--   name } }, by = name shown, at = os.time() }.

local PER_INDEX = 140     -- 140 keys of 28 bytes fit a record
local RECORD_BYTES = 4096
local FARTHEST = 10       -- metres from the car's middle

local layouts = {}        -- key -> layout
local order = {}          -- keys, oldest first

local function keyOf(model, part)
    return model:sub(3) .. "_" .. part:sub(3)
end

local function nameOf(player)
    return Players.name(player) or ("Player %d"):format(player)
end

local function tell(player, text, bad)
    if player == 0 then
        Log.info(text)
    else
        Net.toClient(player, "kayaks:told", text, bad == true)
    end
end

local function mayEdit(player)
    return player == 0 or Permissions.has(player, "kayaks.edit")
end

-- Checking ----------------------------------------------------------------------

local function finite(n, most)
    return type(n) == "number" and n == n and math.abs(n) <= most
end

local function hexOf(text, digits)
    if type(text) ~= "string" then
        return nil
    end
    local hex = text:match("^0[xX](%x+)$")
    if not hex or #hex > digits then
        return nil
    end
    return "0x" .. ("0"):rep(digits - #hex) .. hex:upper()
end

-- A layout as it is kept, or nil and why not.
local function valid(layout)
    if type(layout) ~= "table" then
        return nil, "not a layout"
    end
    local model, part = hexOf(layout.model, 16), hexOf(layout.part, 8)
    if not model or model == "0x0000000000000000" then
        return nil, "no car model"
    end
    if not part then
        return nil, "no rack part"
    end
    if type(layout.slots) ~= "table" or #layout.slots == 0 then
        return nil, "no slots"
    end
    if #layout.slots > CONFIG.mostSlots then
        return nil, ("at most %d slots"):format(CONFIG.mostSlots)
    end
    local slots = {}
    for i, s in ipairs(layout.slots) do
        local o, r = type(s) == "table" and s.offset, type(s) == "table" and s.rotation
        if type(o) ~= "table" or type(r) ~= "table" then
            return nil, ("slot %d is not a slot"):format(i)
        end
        for a = 1, 3 do
            if not finite(o[a], FARTHEST) or not finite(r[a], 360) then
                return nil, ("slot %d is out of reach"):format(i)
            end
        end
        local fits = s.fits or "kayak"
        if not LOADS[fits] then
            return nil, ("slot %d fits no load called %s"):format(i, tostring(fits))
        end
        slots[i] = { offset = { o[1], o[2], o[3] }, rotation = { r[1], r[2], r[3] }, fits = fits }
    end
    return { model = model, part = part, slots = slots }
end

-- Storage -----------------------------------------------------------------------

local function read(key)
    local text = Storage.get(key)
    if text and text ~= "" then
        return Json.decode(text)
    end
end

local function writeIndex()
    local pages = math.max(1, math.ceil(#order / PER_INDEX))
    local was = tonumber(Storage.get("index_pages")) or 0
    for page = 1, pages do
        local keys = table.move(order, (page - 1) * PER_INDEX + 1, math.min(page * PER_INDEX, #order), 1, {})
        Storage.set("index_" .. page, Json.encode(keys))
    end
    for page = pages + 1, was do
        Storage.set("index_" .. page, "")
    end
    Storage.set("index_pages", tostring(pages))
end

local function load()
    local pages = tonumber(Storage.get("index_pages")) or 0
    for page = 1, pages do
        for _, key in ipairs(read("index_" .. page) or {}) do
            local ok, layout = pcall(read, "layout_" .. key)
            local kept = ok and valid(layout)
            if kept and keyOf(kept.model, kept.part) == key then
                kept.by, kept.at = layout.by, layout.at
                layouts[key] = kept
                order[#order + 1] = key
            else
                Log.warn(("layout %s can't be read"):format(key))
            end
        end
    end
    Log.info(("%d kayak layouts"):format(#order))
end

do
    local loaded, why = pcall(load)
    if not loaded then
        Log.error("the kayak layouts can't be read: " .. tostring(why))
    end
end

-- Keeps `layout` (checked) and tells everyone. False and why if it can't.
local function keep(layout, by)
    local key = keyOf(layout.model, layout.part)
    if not layouts[key] and #order >= CONFIG.mostLayouts then
        return false, "the server keeps no more layouts"
    end
    layout.by, layout.at = by, os.time()
    local text = Json.encode(layout)
    if #text > RECORD_BYTES then
        return false, "too big to keep"
    end
    Storage.set("layout_" .. key, text)
    if not layouts[key] then
        order[#order + 1] = key
        writeIndex()
    end
    layouts[key] = layout
    Net.broadcast("kayaks:layout", layout)
    return true
end

local function forget(model, part)
    local key = keyOf(model, part)
    if not layouts[key] then
        return false
    end
    layouts[key] = nil
    for i, k in ipairs(order) do
        if k == key then
            table.remove(order, i)
            break
        end
    end
    Storage.set("layout_" .. key, "")
    writeIndex()
    Net.broadcast("kayaks:gone", model, part)
    return true
end

local function all()
    local list = {}
    for i, key in ipairs(order) do
        list[i] = layouts[key]
    end
    return list
end

-- From players ------------------------------------------------------------------

Net.expose("kayaks:hello", { args = {}, rate = "2/s" })
Events.on("kayaks:hello", function(ctx)
    Net.toClient(ctx.source, "kayaks:layouts", all(), mayEdit(ctx.source))
end)

Net.expose("kayaks:save", { args = { "table" }, rate = "20/m" })
Events.on("kayaks:save", function(ctx, layout)
    local p = ctx.source
    if not mayEdit(p) then
        return tell(p, "Saving a layout needs kayaks.edit.", true)
    end
    local kept, why = valid(layout)
    if not kept then
        return tell(p, "Not saved: " .. why .. ".", true)
    end
    local ok, err = keep(kept, nameOf(p))
    if not ok then
        return tell(p, "Not saved: " .. err .. ".", true)
    end
    Log.info(("%s saved the kayak layout %s"):format(nameOf(p), keyOf(kept.model, kept.part)))
    tell(p, ("Saved: %d slot%s."):format(#kept.slots, #kept.slots == 1 and "" or "s"))
end)

Net.expose("kayaks:delete", { args = { "string", "string" }, rate = "20/m" })
Events.on("kayaks:delete", function(ctx, model, part)
    local p = ctx.source
    if not mayEdit(p) then
        return tell(p, "Deleting a layout needs kayaks.edit.", true)
    end
    model, part = hexOf(model, 16), hexOf(part, 8)
    if model and part and forget(model, part) then
        Log.info(("%s deleted the kayak layout %s"):format(nameOf(p), keyOf(model, part)))
        tell(p, "Layout deleted.")
    else
        tell(p, "There is no such layout.", true)
    end
end)

-- Copying layouts between servers: `kayaklayouts export` prints them all as
-- JSON, `kayaklayouts import <json>` keeps those (replacing ones for the same
-- car and rack). From the server console, or by a player granted it.
Commands.register {
    name = "kayaklayouts",
    restricted = true,
    help = "Export the kayak layouts as JSON, or import them",
    params = {
        { name = "action", type = "string" },
        { name = "json", type = "rest", optional = true },
    },
    run = function(ctx, args)
        local p = ctx.source
        if args.action == "export" then
            tell(p, Json.encode(all()))
        elseif args.action == "import" then
            local ok, list = pcall(Json.decode, args.json or "")
            if not ok or type(list) ~= "table" then
                return tell(p, "Not JSON: give what export printed.", true)
            end
            local kept, refused = 0, 0
            for _, layout in ipairs(list) do
                local good = valid(layout)
                if good and keep(good, type(layout.by) == "string" and layout.by or nameOf(p)) then
                    kept = kept + 1
                else
                    refused = refused + 1
                end
            end
            tell(p, ("Imported %d layouts, %d refused."):format(kept, refused), refused > 0)
        else
            tell(p, "Use export, or import <json>.", true)
        end
    end,
}
