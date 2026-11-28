# Air Mattress (Roblox mesh)

Procedurally generated replacement for the original `AirMatress.obj`, matched to its
size (17 x 3.55 x 12 studs) and color scheme.

| File | What it is |
|---|---|
| `AirMattress.obj` / `.mtl` | Mesh: 3,360 triangles, single watertight piece, smooth normals, centered at origin |
| `AirMattress_<color>.png` | 1024x1024 textures: blue, red, yellow, green (e.g. upgrade tiers) |
| `generate_airmattress.py` | Generator: change the parameters at the top and re-run |
| `preview_before_after.png` | Renders of the reference and this version |

## Importing into Roblox Studio
1. Avatar/Home tab -> **Import 3D**, pick `AirMattress.obj`. Check the size in the
   import preview is ~17 x 3.55 x 12 studs and fix the scale there if it isn't.
2. Upload a texture PNG and set it as the MeshPart's `TextureID`
   (or a `SurfaceAppearance.ColorMap`). Swap textures for each upgrade tier.
3. Set `CollisionFidelity = Box` for stable, cheap water physics.

## Regenerating
```
pip install numpy pillow
python3 generate_airmattress.py
```
Useful knobs: `TUBES`, `VALLEY_TOP`, `RIM_W`, `RIM_SQUARENESS`, `COLORS`.
