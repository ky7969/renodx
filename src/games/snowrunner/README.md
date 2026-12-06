# SnowRunner (RenoDX)

HDR addon for SnowRunner (Saber Swarm engine, DirectX 11).

## How it works

- **Tonemapper** (`tonemap.hlsli`): the game's Hable/filmic curve is kept as the SDR reference and an
  unclamped HDR color matching it is written to the upgraded FP16 target.
- **Final pass** (`final.hlsli`): upscale filter, bokeh, flares, vignette, the game's 3D LUT grading,
  sky bloom, grain and photo mode run on a neutral SDR copy; the grade is transferred onto the HDR color,
  then tone mapped (Vanilla+ = RenoDRT, or PsychoV-17) and encoded for the swapchain proxy.
- **God rays** (`godrays_*.hlsl`): the game's light-shaft shaders with a strength slider.

## Shader permutations

The game compiles the tonemapper in **16** and the final pass in **256** permutations (feature
`#define`s). Instead of one file per hash, every permutation hash is registered against one shared
replacement shader, and a per-draw callback passes that permutation's feature bits to the shader
(`shader_injection.custom_variant`). The hash -> bits tables live in `variants.h`.

`variants.h` is generated:

```
python tools/gen_variants.py
```

from `tools/tonemap_variants.csv` and `tools/final_variants.csv`. Those tables were built by extracting
every DXBC blob from the game's shader cache (`preload/paks/client/shader.pak`, see
`tools/sdc_extract.py`), decompiling the matching shaders and classifying each permutation by the
resources and constants it uses. If a game update changes the shaders, re-run the extraction,
update the CSVs and regenerate.

## Notes

- In-game Brightness/Contrast/Gamma is bypassed in HDR modes; use Game Brightness.
- In-game Motion Blur samples a half-resolution 8-bit copy and clips HDR; the addon asks users to
  disable it.
- The CAS upscale path is a line-by-line port of the game's shader; verify it if CAS output looks wrong.
