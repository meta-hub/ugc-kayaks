# Kayaks

Carry a kayak and strap it on a car's rack, for gta6-ugc-mp servers. The plan
is `docs/CARRY-AND-ROOF-LOADS.md` in gta6-ugc-mp (N292 to N296).

For now this holds only the N292 research probe, `kayaklab.lua`. It leaves
when N292 closes.

## The probe

Open the F8 console. Everything it finds is printed there and in `ugc.log`.

**Racks (is each rack one part of its own?)**

1. Stand by the car, or sit in it: `/kl remember`.
2. Fit one rack (Roof or Rear Bed) at a mod shop.
3. Back by the same car: `/kl diff`. It lists the parts added and removed.
   One added part per rack is what the plan hopes for.

`/kl parts` lists all of a car's parts; the Ganado's Rugged Retro Rack is
marked by name.

**Carrying (does the game's carry task take a kayak?)**

- `/car kayak`, stand next to it.
- `/kl carry` tries the game's most used carry config; `/kl carry next` the
  next one (57 in all); `/kl carry 5 back` config 5 on the back slot (slots:
  `none`, `left`, `right`, `back`). Each prints whether the game took it.
- `/kl plain` holds it overhead the way the mod will.
- `/kl drop` lets go.
