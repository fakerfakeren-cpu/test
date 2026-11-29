# Roblox Custom Water (waves + buoyancy)

A water part for Roblox Studio with animated waves. Parts and players float on it based on their density.

## Setup (without Rojo)

1. **ReplicatedStorage**: add a `Folder` named `WaterSystem` with three **ModuleScripts**:
   `WaveMath`, `WaterRegistry`, `Buoyancy`. Paste the code from `src/ReplicatedStorage/WaterSystem/`.
2. **ServerScriptService**: add a **Script** `WaterServer` and paste `WaterServer.server.lua` into it.
3. **StarterPlayer > StarterPlayerScripts**: add a **LocalScript** `WaterVisuals` and paste `WaterVisuals.client.lua` into it.
4. **StarterPlayer > StarterPlayerScripts** (or StarterCharacterScripts, either works): add a **LocalScript** `WaterSwim` and paste `WaterSwim.client.lua` into it.
5. Insert a **Part** for the water volume. Size it to the pool or ocean you want. The top face is the water surface and the depth is up to you. Keep it upright: rotating it around Y is fine, tilting it is not.
6. Give the part the tag **`Water`** (Properties > Tags, or the Tag Editor).
7. Press Play. The part is replaced by a wave mesh on top and a see-through water body underneath. Going underwater turns on blue fog, tint and blur.

With Rojo: `rojo serve` from this folder (it uses `default.project.json`).

## Tuning (Attributes on the water part)

| Attribute | Default | Effect |
|---|---|---|
| `WaveHeight` | 1.5 | Swell amplitude in studs. Use 0.2 for a pool and 3–5 for a stormy sea |
| `WaveLength` | 80 | Main wavelength in studs |
| `WaveSpeed` | 1 | Speeds up or slows down the waves |
| `WaveDirection` | 30 | Direction the waves travel, in degrees |
| `Choppiness` | 1.6 | 1 = smooth swell, 2–3 = sharp crests |
| `WaterDensity` | 1 | Raise it to make everything float higher |
| `Drag` | 1.5 | How strongly water slows movement |

Visual settings (color, transparency, mesh resolution, underwater tint) are in `CONFIG` at the top of `WaterVisuals`. Swim settings are in `CONFIG` in `WaterSwim`.

## How floating works

Floating depends on **density** (mass ÷ volume), not mass alone. A huge, heavy wooden ship floats and a tiny steel bolt sinks.

- Set a part's density with **CustomPhysicalProperties** or by choosing its Material. Plastic is 0.7 and floats about 70% submerged, Wood floats, Metal sinks.
- Buoyancy is applied at 8 points per part, so boats tilt on waves and turn upright again. Welded models work on their own.
- Players have a fixed body volume. Extra mass (welded gear, carried parts) makes them sit lower and can sink them. Adjust `BodyDensity` in `WaterSwim`.
- Swimming: WASD to swim, hold Jump to rise, look down while moving forward to dive. Press Jump near the surface to climb out.

## Big oceans

Each water part's mesh is capped at 64×64 cells. A 2000-stud part would get about 31-stud cells and the waves would look coarse. Tile the ocean with several parts of about 256×256 instead. The waves use world coordinates, so tiles line up seamlessly, and tiles far from the camera stop animating.

## Known limits

- The surface is one-sided, so you can't see it from underwater. The underwater tint and blur cover for this.
- Roblox has no custom shaders, so there is no real refraction, foam or caustics. The look comes from Glass material, transparency and moving geometry.
- Waves lift objects but don't push them sideways, and there are no wakes or splashes.
- Wave animation runs on each client's CPU. If it costs too many frames, lower `MaxCellsPerSide` or `UpdateRate`.
