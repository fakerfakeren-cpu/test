# Flooded street water test

Test scaffold: generates a random flooded street with a visible current and
floats your mattress (plus drifting debris) down it.

## Setup in Roblox Studio (new Baseplate place)
| File | Create this | Put it in | Name it |
|---|---|---|---|
| `WaterPath.lua` | ModuleScript | ReplicatedStorage | `WaterPath` |
| `WaterTestServer.server.lua` | Script | ServerScriptService | `WaterTestServer` |
| `WaterTestClient.client.lua` | LocalScript | StarterPlayer > StarterPlayerScripts | `WaterTestClient` |

Paste each file's contents into the matching script. Delete the Baseplate's own
SpawnLocation (the script makes one on a dock at the start).

Optional: import `../airmattress/AirMattress.obj`, apply the texture, name the
MeshPart `AirMattress` and put it in **ServerStorage**. Otherwise a blue block is used.

Press Play. **R** = reset onto the mattress, **G** = new random path.

## What it builds
- **Path**: calm start pool, then random sections: streets with turns, narrow
  alleys (faster), downhill rapids (much faster), waterfalls (drop + run-out).
- **Water**: transparent strips along the path; foam streaks (client side) ride
  the current and get longer where it's faster, so the flow is visible.
- **Street**: floor below the water, buildings on both banks, sunken cars as obstacles.
- **Floating**: anything tagged `Floats` gets buoyancy at 5 points under it,
  bob/spin damping, and is dragged toward the current's speed and direction.

## Tuning (top of `WaterTestServer`)
`Seed` (keep a path you like), `BaseSpeed`, section chances, `FloatDepthRatio`,
`VerticalDamping`, `FlowGrip`, `SpinDamping`, `DebrisEvery`.

## Known limits (it's a test)
- Players who fall in sink to the street floor; no rope/drag/drown yet.
- No paddling or anchor yet: you just ride.
- The server simulates the mattress, so riding it may feel slightly laggy online.
  The real game should hand physics ownership to the driver.
- Buildings can poke a little into the water on the inside of turns.
