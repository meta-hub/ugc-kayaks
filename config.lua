-- What owners may want to change. Both sides read it.
CONFIG = {
    -- Where the game's own prompts don't work: picks up a kayak, loads it on a
    -- car, takes it off, puts it down. The command is always /kayak.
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

    -- The editor's camera: it circles the car, looking at the selected slot.
    -- Degrees and metres; yaw 0 is behind the car.
    camera = {
        yaw = -35.0, pitch = 25.0, distance = 5.0, fov = 50.0,
        lowest = -10.0, highest = 85.0, nearest = 1.5, furthest = 12.0,
        drag = 0.25,   -- degrees a pixel dragged
        step = 0.5,    -- metres a turn of the wheel
        ease = 12.0,   -- how quickly it catches up: higher is snappier
    },

    -- Slots in one layout, and layouts the server keeps.
    mostSlots = 8,
    mostLayouts = 2000,
}
