# Flooded street water test

Test scaffold: generates a random flooded street with a visible current and
floats your mattress (plus drifting debris) down it.

## Setup in Roblox Studio (new Baseplate place)
| File | Create this | Put it in | Name it |
|---|---|---|---|
| `WaterPath.lua` | ModuleScript | ReplicatedStorage | `WaterPath` |
| `Floating.lua` | ModuleScript | ReplicatedStorage | `Floating` |
| `WaterTestServer.server.lua` | Script | ServerScriptService | `WaterTestServer` |
| `WaterTestClient.client.lua` | LocalScript | StarterPlayer > StarterPlayerScripts | `WaterTestClient` |

Paste each file's contents into the matching script. Delete the Baseplate's own
SpawnLocation (the script makes one on a dock at the start).

Optional: import `../airmattress/AirMattress.obj`, apply the texture, name the
MeshPart `AirMattress` and put it in **ServerStorage**. Otherwise a blue block is used.

Press Play. **R** = reset onto the mattress, **G** = new random path,
**Space** (while in the water, near the mattress) = climb back on.

## What it builds
- **Path**: calm start pool, then random sections: streets with turns, narrow
  alleys (faster), downhill rapids (much faster), waterfalls (drop + run-out).
- **Water**: transparent strips along the path; foam streaks (client side) ride
  the current and get longer where it's faster, so the flow is visible.
- **Street**: floor below the water, buildings on both banks, sunken cars as obstacles.
- **Floating** (`Floating` module): buoyancy at 5 points, waves, turbulence
  (sideways shoves + spin, stronger in fast water), push-back from the walls,
  and water "pillows" that steer floaters around fixed cars instead of pinning them.
- **Cars**: half are stuck to the street (obstacles), half float and drift slower
  than the current so you catch up and bump them.
- **Ownership**: the rider's own client simulates the mattress (no sliding off a
  laggy platform). Debris and floating cars run on the server.
- **Falling in**: you lose control and the current sweeps you along just under
  the surface until you climb back on (Space) or reset (R).

## Tuning
- Top of `WaterTestServer`: `Seed` (keep a path you like), `BaseSpeed`,
  `StreetWidth`, section chances, cars, debris.
- `Floating.Config`: float depth, damping, `FlowGrip`, and the chaos knobs
  `TurbulenceAccel`, `SpinAccel`, `WaveHeight`, `ObstacleAccel`, `BankAccel`.

## Known limits (it's a test)
- No rope, drowning or damage yet; climbing back is an instant teleport.
- No paddling or anchor yet: you just ride.
- With several players, only one client simulates the mattress; the others see
  it with a little lag and may slide more. Fine for testing, needs work later.
- Buildings can poke a little into the water on the inside of turns.
