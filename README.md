# Kayaks

Carry a kayak and strap it on a car's rack, for gta6-ugc-mp servers. The plan
is `docs/CARRY-AND-ROOF-LOADS.md` in gta6-ugc-mp (N292 to N296).

For now this holds only the N292 research probe, `kayaklab.lua`. It leaves
when N292 closes.

## The probe

Open the F8 console. Everything it finds is printed there and in `ugc.log`.

**Racks (is each rack one part of its own?)**

`/kl racks`, by the car or in it, lists every rack the mod shop's catalogue
knows for that car (roof racks, utility racks, the universal bed rack), each
marked `ON` or `off` for whether it is on the car now, with its slot. Fit one
with `/modshop` and **buy it** (a preview is taken off again), then run it.

Or, to see everything that changed:

1. Stand by the car, or sit in it: `/kl remember`.
2. Fit one rack (Roof or Rear Bed) at a mod shop.
3. Back by the same car: `/kl diff`. It lists the parts added and removed.
   One added part per rack is what the plan hopes for.

`/kl parts` lists all of a car's parts; the Ganado's Rugged Retro Rack is
marked by name.

**Carrying (does the game's carry task take a kayak?)**

- `/car kayak`, stand next to it.
- `/kl carry` tries every carry config the game's scripts use (57) on slots
  `none`, `back` and `left`, by itself, in about 3 minutes. Stand still. It
  prints `TOOK IT` for any the game accepts and a summary at the end.
  `/kl stop` stops it.
- `/kl carry 5 back` tries one config on one slot and leaves it on, to look at
  a hit (slots: `none`, `left`, `right`, `back`).
- `/kl plain` puts it on your left shoulder (the pose tuned in game) and lets you
  tune it live: arrows move it forward, back, left and right, Page Up/Down up
  and down, Insert/Delete turn it, Home/End roll it, 9/0 pitch it, Backspace
  changes the step (1 cm / 5 cm / 25 cm, 1° / 5° / 15°), Enter prints the pose.
  `/kl pose x y z pitch roll yaw` sets exact values.
- `/kl drop` lets go.
