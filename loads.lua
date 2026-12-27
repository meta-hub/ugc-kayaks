-- What can be carried and strapped on a car, and how it is carried. A slot
-- in a layout says which of these fit it (`fits`). Both sides read it.
--
-- `carry` is where it sits on the ped's root (about 1 m above the feet):
-- offset in metres (right, forward, up) and rotation in degrees (pitch, roll,
-- heading).
LOADS = {
    kayak = {
        label = "kayak",
        models = { "kayak" },
        -- On the left shoulder: found in game in N292 and approved walking.
        carry = { offset = { -0.28, 0.05, 0.20 }, rotation = { 30, -100, 175 } },
    },
}
