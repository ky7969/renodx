#ifndef SRC_GAMES_SNOWRUNNER_FINAL_HLSLI_
#define SRC_GAMES_SNOWRUNNER_FINAL_HLSLI_
// SnowRunner final post-process template (256 permutations = 4 upscale filters x 2^6 feature bits).
// Each final_0x*.ps_5_0.hlsl sets these before including this file:
//   FX_UPSCALE    0 none (one g_txBB sample at uv)
//                 1 quintic (smootherstep-weighted bilinear, one tap)
//                 2 bicubic (Mitchell-Netravali B=0 C=0.85, 9 bilinear taps)
//                 3 CAS (FidelityFX-CAS-style upscale+sharpen, 12 Loads, uses g_vCASConst0/1)
//   FX_GRAIN      film grain (t1) masked by mid-tone luminance of the pre-LUT color
//   FX_FLARES     lens flares (t2) modulated by the bokeh texture
//   FX_LUT2       second grading LUT (t5) blended by g_fParamLUT
//   FX_SKYBLOOM   soft-light blend with g_txSkyBloom (t6)
//   FX_PHOTOMODE  photo-mode LUT (t10) + HSV hue shift / saturation
//   FX_VIGNETTE   radial vignette (also scales flares by 1 - 0.5 * g_fParamVignette)
// HDR path: grade a neutral SDR copy with the full game chain, transfer that grade onto the
// HDR color, then tonemap to the display's peak and encode for the swapchain proxy.
#include "./shared.h"

// Feature bits are provided per draw by addon.cpp (see variants.h); one compiled shader serves all 256 hashes.
//   bits 0-1 upscale, 2 grain, 3 flares, 4 lut2, 5 skybloom, 6 photomode, 7 vignette
#define FX_BITS      ((uint)CUSTOM_VARIANT)
#define FX_UPSCALE   (FX_BITS & 3u)
#define FX_GRAIN     ((FX_BITS >> 2) & 1u)
#define FX_FLARES    ((FX_BITS >> 3) & 1u)
#define FX_LUT2      ((FX_BITS >> 4) & 1u)
#define FX_SKYBLOOM  ((FX_BITS >> 5) & 1u)
#define FX_PHOTOMODE ((FX_BITS >> 6) & 1u)
#define FX_VIGNETTE  ((FX_BITS >> 7) & 1u)

cbuffer CB_INSTANCE : register(b4) {
  float g_fParamBokeh : packoffset(c0);
  float g_fParamGrain : packoffset(c0.y);
  float g_fParamVignette : packoffset(c0.z);
  float g_fParamLUT : packoffset(c0.w);
  float3 g_vBrightness_Constrast_Gamma : packoffset(c1);
  int g_iUpscaleFilterId : packoffset(c1.w);
  float2 g_vBBTexSourceSize : packoffset(c2);
  uint4 g_vCASConst0 : packoffset(c3);
  uint4 g_vCASConst1 : packoffset(c4);
  float4 g_vVigneteFlareColor : packoffset(c5);
  float g_fParamHue : packoffset(c6);
  float g_fParamSaturation : packoffset(c6.y);
  float g_fParamPhotomodeLutValue : packoffset(c6.z);
}

cbuffer CB_GLOBAL_TARGET : register(b0) {
  float2 g_vBBSizeInv : packoffset(c0);
  float2 g_vVPSizeInv : packoffset(c0.z);
  uint g_iBBSampleCount : packoffset(c1);
}

SamplerState _SAMPLERS_0__s : register(s0);
SamplerState _SAMPLERS_2__s : register(s2);
SamplerState _SAMPLERS_3__s : register(s3);
SamplerState _SAMPLERS_6__s : register(s6);
Texture2D<float4> g_txBB : register(t0);
Texture2D<float4> g_txGrain : register(t1);
Texture2D<float4> g_txFlares : register(t2);
Texture2D<float4> g_txCameraBokeh : register(t3);
Texture3D<float4> g_txLUT1 : register(t4);
Texture3D<float4> g_txLUT2 : register(t5);
Texture2D<float4> g_txSkyBloom : register(t6);
Texture2D<float4> g_txVigneteFlare : register(t9);
Texture3D<float4> g_txLUTPhotomode : register(t10);

// ---------------------------------------------------------------------------------------------
// Upscale filters (operate on the sRGB-encoded HDR back buffer, exactly like vanilla)
// ---------------------------------------------------------------------------------------------

// Smootherstep-weighted bilinear fetch.
float3 UpscaleQuintic(float2 uv) {
  float2 texel = uv * g_vBBTexSourceSize.xy - 0.5f;
  float2 base = floor(texel);
  float2 f = frac(texel);
  f = f * f * f * (f * (f * 6.f - 15.f) + 10.f);
  return g_txBB.Sample(_SAMPLERS_2__s, (base + f + 0.5f) / g_vBBTexSourceSize.xy).xyz;
}

// Mitchell-Netravali kernel with B = 0, C = 0.85 (constants 6.9/-12.9/6 and -5.1/25.5/-40.8/20.4, /6).
float BicubicWeight(float d) {
  float d2 = d * d;
  float d3 = d2 * d;
  if (d < 1.f) return (6.9f * d3 - 12.9f * d2 + 6.f) * (1.f / 6.f);
  if (d < 2.f) return (-5.1f * d3 + 25.5f * d2 - 40.8f * d + 20.4f) * (1.f / 6.f);
  return 0.f;
}

// 4x4 separable cubic done as 3x3 bilinear taps (the two centre taps per axis are merged).
// Taps whose coordinates both land on texel centres use sampler s0, as in the game.
float3 UpscaleBicubic(float2 uv) {
  float2 texel = uv * g_vBBTexSourceSize.xy - 0.5f;
  float2 base = floor(texel);
  float2 f = frac(texel);
  float2 inv_size = 1.f / g_vBBTexSourceSize.xy;

  float2 w_m1 = float2(BicubicWeight(1.f + f.x), BicubicWeight(1.f + f.y));
  float2 w_0 = float2(BicubicWeight(f.x), BicubicWeight(f.y));
  float2 w_1 = float2(BicubicWeight(1.f - f.x), BicubicWeight(1.f - f.y));
  float2 w_2 = float2(BicubicWeight(2.f - f.x), BicubicWeight(2.f - f.y));
  float2 w_mid = w_0 + w_1;

  float2 p_m1 = (base - 0.5f) * inv_size;
  float2 p_mid = (base + 0.5f + w_1 / w_mid) * inv_size;
  float2 p_2 = (base + 2.5f) * inv_size;

  float3 row_m1 = g_txBB.Sample(_SAMPLERS_0__s, float2(p_m1.x, p_m1.y)).xyz * w_m1.x
                + g_txBB.Sample(_SAMPLERS_2__s, float2(p_mid.x, p_m1.y)).xyz * w_mid.x
                + g_txBB.Sample(_SAMPLERS_0__s, float2(p_2.x, p_m1.y)).xyz * w_2.x;
  float3 row_mid = g_txBB.Sample(_SAMPLERS_2__s, float2(p_m1.x, p_mid.y)).xyz * w_m1.x
                 + g_txBB.Sample(_SAMPLERS_2__s, float2(p_mid.x, p_mid.y)).xyz * w_mid.x
                 + g_txBB.Sample(_SAMPLERS_2__s, float2(p_2.x, p_mid.y)).xyz * w_2.x;
  float3 row_2 = g_txBB.Sample(_SAMPLERS_0__s, float2(p_m1.x, p_2.y)).xyz * w_m1.x
               + g_txBB.Sample(_SAMPLERS_2__s, float2(p_mid.x, p_2.y)).xyz * w_mid.x
               + g_txBB.Sample(_SAMPLERS_0__s, float2(p_2.x, p_2.y)).xyz * w_2.x;
  return row_m1 * w_m1.y + row_mid * w_mid.y + row_2 * w_2.y;
}

// CAS bit-trick approximations used by the game's shader.
float CasRcpLo(float a) { return asfloat(0x7ef07ebbu - asuint(a)); }
float CasSqrtLo(float a) { return asfloat((asuint(a) >> 1u) + 0x1fbc4639u); }
float CasRcpMed(float a) {
  float b = asfloat(0x7ef19fffu - asuint(a));
  return b * (2.f - a * b);
}

float3 CasLoad(int2 p) {
  float3 c = g_txBB.Load(int3(p, 0)).xyz;
  return c * c;  // gamma-2 linearization
}

// Per-quad amplitude (green only) of the 5-tap cross around the quad's texel.
void CasQuad(float mn, float mx, float center_g, float avg_g, float peak, float bilinear,
             out float s, out float w) {
  float rcp_mx = CasRcpLo(mx);
  float amp = CasSqrtLo(saturate(min(mn, 1.f - mx) * rcp_mx));
  float lobe = CasRcpLo(abs(center_g - avg_g) * rcp_mx + 0.25f);
  s = bilinear * lobe;
  w = s * amp * peak;
}

float Min5(float a, float b, float c, float d, float e) { return min(min(min(a, b), min(c, d)), e); }
float Max5(float a, float b, float c, float d, float e) { return max(max(max(a, b), max(c, d)), e); }

// Port of the game's CAS upscale (12 taps):
//    b c
//  e f g h
//  i j k l
//    n o
float3 UpscaleCAS(float2 position, bool hdr) {
  float2 pp = float2(uint2(position)) * asfloat(g_vCASConst0.xy) + asfloat(g_vCASConst0.zw);
  float2 fp = floor(pp);
  pp -= fp;
  int2 sp = int2(fp);
  float peak = asfloat(g_vCASConst1.x);

  float3 b = CasLoad(sp + int2(0, -1));
  float3 c = CasLoad(sp + int2(1, -1));
  float3 e = CasLoad(sp + int2(-1, 0));
  float3 f = CasLoad(sp + int2(0, 0));
  float3 g = CasLoad(sp + int2(1, 0));
  float3 h = CasLoad(sp + int2(2, 0));
  float3 i = CasLoad(sp + int2(-1, 1));
  float3 j = CasLoad(sp + int2(0, 1));
  float3 k = CasLoad(sp + int2(1, 1));
  float3 l = CasLoad(sp + int2(2, 1));
  float3 n = CasLoad(sp + int2(0, 2));
  float3 o = CasLoad(sp + int2(1, 2));

  float avg_g = 0.25f * (f.g + g.g + j.g + k.g);

  float s_f, w_f, s_g, w_g, s_j, w_j, s_k, w_k;
  CasQuad(Min5(b.g, e.g, f.g, g.g, j.g), Max5(b.g, e.g, f.g, g.g, j.g), f.g, avg_g, peak,
          (1.f - pp.x) * (1.f - pp.y), s_f, w_f);
  CasQuad(Min5(c.g, f.g, g.g, h.g, k.g), Max5(c.g, f.g, g.g, h.g, k.g), g.g, avg_g, peak,
          pp.x * (1.f - pp.y), s_g, w_g);
  CasQuad(Min5(f.g, i.g, j.g, k.g, n.g), Max5(f.g, i.g, j.g, k.g, n.g), j.g, avg_g, peak,
          (1.f - pp.x) * pp.y, s_j, w_j);
  CasQuad(Min5(g.g, j.g, k.g, l.g, o.g), Max5(g.g, j.g, k.g, l.g, o.g), k.g, avg_g, peak,
          pp.x * pp.y, s_k, w_k);

  float wt_f = s_f + w_g + w_j;
  float wt_g = s_g + w_f + w_k;
  float wt_j = s_j + w_f + w_k;
  float wt_k = s_k + w_g + w_j;

  float3 color = (b + e) * w_f + (c + h) * w_g + (i + n) * w_j + (l + o) * w_k
               + f * wt_f + g * wt_g + j * wt_j + k * wt_k;
  float weight = 2.f * (w_f + w_g + w_j + w_k) + wt_f + wt_g + wt_j + wt_k;

  color *= CasRcpMed(weight);
  // Vanilla clamps to SDR; in HDR keep values above 1 (sharpening amplitude already fades to 0 there).
  color = hdr ? max(0.f, color) : saturate(color);
  return float3(CasSqrtLo(color.r), CasSqrtLo(color.g), CasSqrtLo(color.b));
}

float3 Upscale(float2 uv, float2 position, bool hdr) {
  float3 color;
  [branch] if (FX_UPSCALE == 1u) {
    color = UpscaleQuintic(uv);
  } else if (FX_UPSCALE == 2u) {
    color = UpscaleBicubic(uv);
  } else if (FX_UPSCALE == 3u) {
    color = UpscaleCAS(position, hdr);
  } else {
    color = g_txBB.Sample(_SAMPLERS_2__s, uv).xyz;
  }
  return color;
}

// ---------------------------------------------------------------------------------------------
// Game grading (sRGB-encoded SDR space)
// ---------------------------------------------------------------------------------------------

// Photoshop-style soft light, base c, blend s (per channel).
float3 SoftLight(float3 c, float3 s) {
  float3 lo = 2.f * c * s + c * c * (1.f - 2.f * s);
  float3 hi = 2.f * c * (1.f - s) + sqrt(c) * (2.f * s - 1.f);
  return hi + step(s, 0.5f) * (lo - hi);
}

// HSV round trip with hue offset (0..6 units) and saturation scale, as in the game.
float3 HueSaturation(float3 rgb) {
  float v = max(max(rgb.b, rgb.r), rgb.g);
  float chroma_in = v - min(min(rgb.b, rgb.r), rgb.g);
  float num, offset;
  if (rgb.r == v) {
    num = rgb.g - rgb.b;
    offset = 0.f;
  } else if (rgb.g == v) {
    num = rgb.b - rgb.r;
    offset = 2.f;
  } else {
    num = rgb.r - rgb.g;
    offset = 4.f;
  }
  float hue = (chroma_in > 0.f) ? (num / chroma_in + offset) : 0.f;
  float sat = (v > 0.f) ? (chroma_in / v) : 0.f;

  hue += g_fParamHue;
  float hue_wrapped = (hue < 0.f) ? hue + 6.f : hue;
  hue = (hue > 6.f) ? hue - 6.f : hue_wrapped;

  float t = frac(0.5f * hue) * 2.f - 1.f;
  sat = saturate(g_fParamSaturation * sat);
  float chroma = v * sat;
  float minimum = saturate(v - v * sat);
  float x = chroma * (1.f - abs(t));

  float3 a = (t < 0.f) ? float3(x, 0.f, chroma) : float3(chroma, 0.f, x);
  float3 result;
  if (hue >= 4.f) {
    result = a;
  } else if (hue >= 2.f) {
    result = a.yzx;
  } else {
    result = a.zxy;
  }
  return result + minimum;
}

// Full vanilla color chain on an sRGB-encoded color: LUT(s), sky bloom, grain, photo mode, B/C/G.
float3 GameGrade(float3 encoded, float2 uv, float2 grain_uv) {
  float grain_mask = 0.f;
  [branch] if (FX_GRAIN) {
    grain_mask = 1.f - min(1.f, 2.f * abs(dot(float3(0.2125f, 0.7154f, 0.0721f), encoded) - 0.4f));
  }

  float3 graded = g_txLUT1.Sample(_SAMPLERS_6__s, encoded).xyz;
  [branch] if (FX_LUT2) {
    float3 lut2 = g_txLUT2.Sample(_SAMPLERS_6__s, encoded).xyz;
    graded = lerp(graded, lut2, g_fParamLUT);
  }
  if (RENODX_TONE_MAP_TYPE != 0.f) graded = lerp(encoded, graded, RENODX_CUSTOM_LUT_STRENGTH);

  [branch] if (FX_SKYBLOOM) {
  float4 sky = g_txSkyBloom.Sample(_SAMPLERS_2__s, uv);
  graded = lerp(graded, SoftLight(graded, sky.yzw), sky.x + sky.x);
  }

  [branch] if (FX_GRAIN) {
  float grain = g_txGrain.Sample(_SAMPLERS_3__s, grain_uv).x;
  graded += (grain * grain_mask * g_fParamGrain) * 0.64f;
  }

  [branch] if (FX_PHOTOMODE) {
  float3 photo = g_txLUTPhotomode.Sample(_SAMPLERS_6__s, graded).xyz;
  graded = lerp(graded, photo, saturate(g_fParamPhotomodeLutValue));
  graded = HueSaturation(graded);
  }

  // In-game Brightness/Contrast/Gamma: vanilla only. In HDR, Game Brightness (nits) replaces it.
  if (RENODX_TONE_MAP_TYPE != 0.f) return graded;
  graded = max(0, graded * g_vBrightness_Constrast_Gamma.y + g_vBrightness_Constrast_Gamma.x);
  return pow(graded, 1.f / g_vBrightness_Constrast_Gamma.z);
}

// PsychoV-17 tone mapper (shared RenoDX implementation), with the standard
// exposure/highlights/shadows/contrast sliders applied on cone-space luminance first.
float3 ApplyPsychoV17(float3 untonemapped_bt709) {
  float3 scene = untonemapped_bt709 * RENODX_TONE_MAP_EXPOSURE;
  float yf_input = renodx::color::yf::from::LMS(renodx::color::lms::from::BT709(scene));
  float yf_midgray = renodx::color::yf::from::BT709(0.18f);
  float yf_target = yf_input;
  if (RENODX_TONE_MAP_HIGHLIGHTS != 1.f) yf_target = renodx::color::grade::Highlights(yf_target, RENODX_TONE_MAP_HIGHLIGHTS, yf_midgray);
  if (RENODX_TONE_MAP_SHADOWS != 1.f) yf_target = renodx::color::grade::Shadows(yf_target, RENODX_TONE_MAP_SHADOWS, yf_midgray);
  if (RENODX_TONE_MAP_CONTRAST != 1.f) yf_target = renodx::color::grade::ContrastSafe(yf_target, RENODX_TONE_MAP_CONTRAST, yf_midgray);
  scene *= renodx::math::DivideSafe(yf_target, yf_input, 1.f);

  return renodx::tonemap::psychov::psychotm_test17(
      scene,
      RENODX_PEAK_WHITE_NITS / RENODX_DIFFUSE_WHITE_NITS,
      1.f, 1.f, 1.f, 1.f,
      RENODX_TONE_MAP_SATURATION,
      RENODX_TONE_MAP_BLOWOUT,
      100.f, 1.f, 1.f, 1,
      1.f,
      0.18f.xxx, 0.18f.xxx,
      1.f, 1);
}

void main(
    float2 v0: TEXCOORD0,
    float2 w0: TEXCOORD1,
    float4 v1: SV_Position0,
    uint v2: SV_IsFrontFace0,
    out float4 o0: SV_Target0) {
  float2 uv = g_vBBSizeInv.xy * v1.xy;
  float4 flare = g_txVigneteFlare.Sample(_SAMPLERS_3__s, uv);
  float3 color = Upscale(uv, v1.xy, RENODX_TONE_MAP_TYPE != 0.f);

  // Bokeh, lens flares, vignette (sRGB-encoded space, as in the game)
  float2 centered = v1.xy * g_vBBSizeInv.xy - 0.5f;
  float bokeh_mask = min(1.f, length(centered));
  float3 bokeh_raw = g_txCameraBokeh.Sample(_SAMPLERS_2__s, v0.xy).xyz;
  float bokeh_strength = g_fParamBokeh * (RENODX_TONE_MAP_TYPE == 0.f ? 1.f : CUSTOM_BOKEH);
  color += bokeh_raw * bokeh_mask * bokeh_strength;

  [branch] if (FX_FLARES) {
  float2 flare_dir = (0.5f - uv) * 2.f;
  float2 flare_uv = flare_dir * length(flare_dir) * 0.5f + 0.5f;
  float3 lens = g_txFlares.Sample(_SAMPLERS_2__s, flare_uv).xyz;
  lens *= lens;
  [branch] if (FX_VIGNETTE) {
  lens *= 1.f - g_fParamVignette * 0.5f;
  }
  color += lens * bokeh_raw * 0.8f;
  }

  [branch] if (FX_VIGNETTE) {
  float2 vig_uv = float2(0.8f, 1.f) * centered;
  float vig_len2 = dot(vig_uv, vig_uv);
  float vignette_strength = g_fParamVignette * (RENODX_TONE_MAP_TYPE == 0.f ? 1.f : CUSTOM_VIGNETTE);
  float vignette = 1.f - vignette_strength * (sqrt(vig_len2) * vig_len2) * 2.4f;
  color *= vignette;
  }

  float flare_alpha = g_vVigneteFlareColor.w * flare.w;
  float3 flare_color = flare.xyz * g_vVigneteFlareColor.xyz;

  if (RENODX_TONE_MAP_TYPE == 0.f) {
    color = GameGrade(color, uv, w0);
    o0 = float4(lerp(color, flare_color, flare_alpha), 1);
    return;
  }

  float3 untonemapped = renodx::color::srgb::DecodeSafe(color);
  float3 neutral_sdr = renodx::tonemap::renodrt::NeutralSDR(untonemapped);
  float3 graded_sdr = renodx::color::srgb::Decode(GameGrade(renodx::color::srgb::Encode(saturate(neutral_sdr)), uv, w0));

  float3 hdr;
  if (RENODX_TONE_MAP_TYPE == RENODX_TONE_MAP_TYPE_PSYCHOV17) {
    hdr = ApplyPsychoV17(renodx::draw::ComputeUntonemappedGraded(untonemapped, graded_sdr, neutral_sdr));
  } else {
    hdr = renodx::draw::ToneMapPass(untonemapped, graded_sdr, neutral_sdr);
  }

  // Flare overlay is an SDR effect; blend it in encoded space so it matches vanilla.
  float3 encoded = renodx::color::srgb::EncodeSafe(hdr);
  encoded = lerp(encoded, flare_color, flare_alpha);
  hdr = renodx::color::srgb::DecodeSafe(encoded);

  o0 = float4(renodx::draw::RenderIntermediatePass(hdr), 1);
}

#endif  // SRC_GAMES_SNOWRUNNER_FINAL_HLSLI_
