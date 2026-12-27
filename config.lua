-- What owners may want to change. Both sides read it.
CONFIG = {
    -- Picks up a kayak, loads it on a car, takes it off, puts it down. The
    -- command is always /kayak.
    key = "E",

    -- A kayak this near can be picked up, and a car this near loaded or
    -- unloaded, metres.
    pickReach = 2.5,
    carReach = 3.5,

    -- A slot is taken by a kayak fixed on the car this near it, metres.
    takenWithin = 0.2,

    -- Editor steps: normal, with Shift (large) and with Ctrl (fine). Metres
    -- for moving, degrees for turning.
    move = { 0.05, 0.5, 0.01 },
    turn = { 5, 45, 0.5 },

    -- Slots in one layout, and layouts the server keeps.
    mostSlots = 8,
    mostLayouts = 2000,
}
