# Kayaks

A mod for gta6-ugc-mp servers: carry a kayak on your shoulder and strap it on a
car's rack. Needs a client and server with held vehicles (protocol 28,
gta6-ugc-mp N294).

**Playing.** The game's own prompts show what you can do, in the prompt
corner, on **R**. Walk up to a kayak on land and **Pick up** puts it on your shoulder,
held the way the game carries things over the shoulder. While you carry it you
can't run, jump or aim. By a car with a free slot on its rack, the game's
stow prompt straps it on; the game's own **Drop** (or Throw) puts it down in
front of you, and so does getting in a car. By a kayak on a car nobody is
driving, the detach prompt takes it off, whoever's car it is. A kayak on water
is for paddling: get in with F as usual, and F gets you in a car with kayaks
on it. Kayaks come from `/car kayak` for now.

If the game refuses its prompts or its carry, the mod falls back to its own:
a hint at the bottom of the screen, **E** for each step, and the kayak held on
the shoulder without the pose.

Other players see the kayak on your shoulder, and on the car once it is
strapped on. A kayak strapped on someone else's car belongs to that car's
owner from then on, as the car does.

**Placing slots** (staff with `kayaks.edit`). Stand by a car, or sit in it,
and type `/kayakrack`. The panel lists the car's roof and bed racks, named where the mod shop's catalogue names them. Pick the rack (or
**No part** for one the model always has), **Add slot**, and move the ghost
kayak:

| Keys | Does | Step: normal / Shift / Ctrl |
| --- | --- | --- |
| Arrows | Forward, back, left, right | 5 cm / 50 cm / 1 cm |
| Page Up, Page Down | Up, down | 5 cm / 50 cm / 1 cm |
| Q, E | Heading | 5° / 45° / 0.5° |
| R, F | Pitch | 5° / 45° / 0.5° |
| Z, X | Roll | 5° / 45° / 0.5° |

The panel also takes numbers, and has zero, flip (roll 180°), mirror (the same
slot on the other side), duplicate and undo. **Copy slots** and **Paste
slots** move a layout to another rack, or to a car like it. Other parts are
under **All parts**. While the editor is open a camera
circles the car and looks at the selected slot: drag on the screen to turn it,
and use the wheel to zoom.
**Save** sends the layout to the server, which keeps it and sends it to
everyone. To find a new rack quickly, press **Remember parts**, fit the rack at
a mod shop, and reopen the editor: the new part is marked.

A car's slots are those of every layout that matches it: its model, and each
rack part it has fitted. Taking a rack off takes its slots away.

**Server owners.** Layouts are kept in the server's storage
(`resource-data/kayaks/`), one record per car model and rack. Grant
`kayaks.edit` to whoever places slots. `kayaklayouts export` (server console,
or a player granted `command.kayaklayouts`) prints them all as JSON, and
`kayaklayouts import <json>` keeps them on another server. `config.lua` has
the key, the reaches and the editor's steps; `loads.lua` says how a kayak is
carried.

`racks.lua` holds the mod shop catalogue's roof and bed options (from NotHGM's
gta6-hash-database, MIT, see `LICENSE-gta6-hash-database`), to name a car's
parts in the editor.

`lua tests/server.lua .` runs the server half against a fake host, and
`lua tests/client.lua .` the client half against a fake game (any Lua 5.4).
