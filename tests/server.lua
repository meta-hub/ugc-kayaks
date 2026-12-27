-- The server half against a fake host: lua tests/server.lua .   (any Lua 5.4)
local dir = arg[1]
local store = {}

local function ser(v)
    if type(v) == "table" then
        local out = {}
        for k, x in pairs(v) do
            out[#out + 1] = "[" .. ser(k) .. "]=" .. ser(x)
        end
        return "{" .. table.concat(out, ",") .. "}"
    end
    return type(v) == "string" and ("%q"):format(v) or tostring(v)
end

local function check(cond, msg) if not cond then error("FAIL: " .. msg, 2) end print("ok  " .. msg) end

local function boot()
    local handlers, sent, commands = {}, {}, {}
    local env = setmetatable({}, { __index = _G })
    env.Storage = { get = function(k) return store[k] end, set = function(k, v) assert(#v <= 4096, "too big"); store[k] = v end }
    env.Json = { encode = ser, decode = function(s) return assert(load("return " .. s))() end }
    env.Net = {
        expose = function() end,
        toClient = function(p, name, ...) sent[#sent + 1] = { p = p, name = name, args = { ... } } end,
        broadcast = function(name, ...) sent[#sent + 1] = { p = "all", name = name, args = { ... } } end,
    }
    env.Events = { on = function(name, fn) handlers[name] = fn end }
    env.Commands = { register = function(def) commands[def.name] = def end }
    env.Players = { name = function(p) return "P" .. p end }
    env.Permissions = { has = function(p, what) return p == 2 and what == "kayaks.edit" end }
    env.Log = { info = function() end, warn = function(...) print("WARN", ...) end, error = function(...) print("ERROR", ...) end, debug = function() end }
    assert(loadfile(dir .. "/config.lua", "t", env))()
    assert(loadfile(dir .. "/loads.lua", "t", env))()
    assert(loadfile(dir .. "/server.lua", "t", env))()
    local host = {}
    function host.fire(name, p, ...)
        sent = {}
        handlers[name]({ source = p }, ...)
        return sent
    end
    function host.command(name, p, args)
        sent = {}
        commands[name].run({ source = p }, args)
        return sent
    end
    return host
end

local function find(out, name)
    for _, m in ipairs(out) do
        if m.name == name then return m end
    end
end

local function told(out)
    local m = find(out, "kayaks:told")
    if m then return m.args[1], m.args[2] end
end

local SLOT = { offset = { 0.45, -1.2, 1.1 }, rotation = { 0, 180, 0 }, fits = "kayak" }
local function layout(part, slots)
    return { model = "0xab", part = part, slots = slots or { SLOT } }
end

local host = boot()

-- Nothing kept yet; the editor is only for those granted it.
local m = find(host.fire("kayaks:hello", 1), "kayaks:layouts")
check(#m.args[1] == 0 and m.args[2] == false, "hello: no layouts, player 1 may not edit")
m = find(host.fire("kayaks:hello", 2), "kayaks:layouts")
check(m.args[2] == true, "hello: player 2 holds kayaks.edit")

local t, bad = told(host.fire("kayaks:save", 1, layout("0x1234abcd")))
check(bad and t:find("kayaks.edit"), "a save without kayaks.edit is refused")

local out = host.fire("kayaks:save", 2, layout("0x1234abcd", { SLOT, { offset = { -0.45, -1.2, 1.1 }, rotation = { 0, 180, 0 } } }))
t, bad = told(out)
check(not bad and t:find("2 slots"), "player 2 saves a two-slot layout")
local sentOut = find(out, "kayaks:layout")
check(sentOut and sentOut.p == "all", "and everyone hears of it")
local l = sentOut.args[1]
check(l.model == "0x00000000000000AB" and l.part == "0x1234ABCD", "model and part kept in one spelling")
check(l.slots[2].fits == "kayak" and l.by == "P2", "a slot fits a kayak unless it says, and who saved it is kept")
check(store["layout_00000000000000AB_1234ABCD"] ~= nil, "kept in storage under the car and the rack")

host.fire("kayaks:save", 2, layout("0x0", { SLOT }))
m = find(host.fire("kayaks:hello", 1), "kayaks:layouts")
check(#m.args[1] == 2 and m.args[1][2].part == "0x00000000", "a layout with no part, for a rack the car always has")

for _, case in ipairs({
    { layout("0xzz"), "no rack part" },
    { { model = "0x0", part = "0x1", slots = { SLOT } }, "no car model" },
    { layout("0x1", {}), "no slots" },
    { layout("0x1", { { offset = { 30, 0, 0 }, rotation = { 0, 0, 0 } } }), "out of reach" },
    { layout("0x1", { { offset = { 0, 0, 0 }, rotation = { 0, 0, 0 }, fits = "piano" } }), "fits no load" },
    { layout("0x1", { SLOT, SLOT, SLOT, SLOT, SLOT, SLOT, SLOT, SLOT, SLOT }), "at most 8" },
}) do
    t, bad = told(host.fire("kayaks:save", 2, case[1]))
    check(bad and t:find(case[2], 1, true), "refused: " .. case[2])
end

-- Saved again: replaced, not doubled.
host.fire("kayaks:save", 2, layout("0x1234ABCD", { SLOT }))
m = find(host.fire("kayaks:hello", 1), "kayaks:layouts")
check(#m.args[1] == 2 and #m.args[1][1].slots == 1, "saving the same car and rack replaces its layout")

-- A restart reads them back.
host = boot()
m = find(host.fire("kayaks:hello", 1), "kayaks:layouts")
check(#m.args[1] == 2, "layouts survive a restart")

-- Export, delete, import.
t = told(host.command("kayaklayouts", 2, { action = "export" }))
local exported = t
check(exported:find("1234ABCD"), "export prints them")
t, bad = told(host.fire("kayaks:delete", 1, "0xab", "0x1234abcd"))
check(bad, "a delete without kayaks.edit is refused")
out = host.fire("kayaks:delete", 2, "0xab", "0x1234abcd")
check(find(out, "kayaks:gone") and not select(2, told(out)), "player 2 deletes one, and everyone hears")
host.fire("kayaks:delete", 2, "0xab", "0x0")
m = find(host.fire("kayaks:hello", 1), "kayaks:layouts")
check(#m.args[1] == 0, "both gone")
t, bad = told(host.command("kayaklayouts", 2, { action = "import", json = exported }))
check(not bad and t:find("Imported 2"), "import brings them back")
m = find(host.fire("kayaks:hello", 1), "kayaks:layouts")
check(#m.args[1] == 2 and m.args[1][1].by == "P2", "as they were, with who saved them")
t, bad = told(host.command("kayaklayouts", 2, { action = "import", json = "{{{" }))
check(bad, "an import that isn't JSON is refused")

print("all server tests passed")
