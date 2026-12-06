#ifndef SRC_GAMES_SNOWRUNNER_TONEMAP_HLSLI_
#define SRC_GAMES_SNOWRUNNER_TONEMAP_HLSLI_
// SnowRunner HDR tonemapper. The game ships 16 permutations (common_pc_sm50_hdr.sdc)
// of 4 independent features. One compiled shader serves all of them; addon.cpp sets the
// feature bits per draw from variants.h (bit 0 MSAA, 1 DOF, 2 DIRT, 3 GRADING):
//   TM_MSAA    resolve Texture2DMS t7 per sample (else single sample from t0)
//   TM_DOF     write depth-of-field weight from depth (t2) into alpha
//   TM_DIRT    lens-dirt mask (t3) multiplies bloom
//   TM_GRADING blend two 3D LUTs (t5/t6) on the sRGB-encoded result
#include "./shared.h"

#define TM_BITS    ((uint)CUSTOM_VARIANT)
#define TM_MSAA    (TM_BITS & 1u)
#define TM_DOF     ((TM_BITS >> 1) & 1u)
#define TM_DIRT    ((TM_BITS >> 2) & 1u)
#define TM_GRADING ((TM_BITS >> 3) & 1u)

cbuffer CB_COMMON_DYN : register(b9) {
  float4 COMMON_M_VIEW_PROJ[4] : packoffset(c0);
  float4 COMMON_V_BB_SIZE_INV : packoffset(c4);
  float4 PS_REG_REFLECTIONS_MATRVIEW_PREV[3] : packoffset(c5);
  float4 REG_COMMON_MB_PARAMS : packoffset(c8);
  float4 PS_REG_REFLECTIONS_JITTER_PARAMS : packoffset(c9);
  float4 PS_REG_COMMON_HDR_PARAMS[2] : packoffset(c10);
}

cbuffer CB_PASS_HDR : register(b4) {
  float4 PS_REG_HDR_TEX : packoffset(c0);
  float4 PS_REG_HDR_PARAMS : packoffset(c1);
  float4 PS_REG_HDR_THRESHOLD_OFFSET : packoffset(c2);
  float4 PS_REG_HDR_DOF_PARAMS : packoffset(c3);
  float4 PS_REG_HDR_EXP_PARAMS : packoffset(c4);
  float4 PS_REG_HDR_TONEMAP_PARAMS[2] : packoffset(c5);
  int4 PS_REG_HDR_HISTOGRAM : packoffset(c7);
  int4 CS_REG_HDR_GROUP_NUM : packoffset(c8);
  float4 PS_REG_HDR_GRADING_PARAMS[2] : packoffset(c9);
}

SamplerState PS_SAMPLERS_4__s : register(s4);
Texture2D<float4> PS_HDR_TEX1_TEX_0_ : register(t0);
Texture2D<float4> PS_HDR_TEX2_TEX_0_ : register(t1);
Texture2D<float4> PS_HDR_TEX3_TEX_0_ : register(t2);
Texture2D<float4> PS_HDR_TEX4_TEX_0_ : register(t3);
Texture3D<float4> PS_HDR_TEX_3D_PREV_TEX_0_ : register(t5);
Texture3D<float4> PS_HDR_TEX_3D_NEXT_TEX_0_ : register(t6);
Texture2DMS<float4> PS_HDR_TEX_MS_TEX_0_ : register(t7);

// Hable: ((x(Ax+CB)+DE) / (x(Ax+B)+DF)) - E/F, scaled by white scale
float3 FilmicCurve(float3 x) {
  float A = PS_REG_HDR_TONEMAP_PARAMS[0].x;
  float B = PS_REG_HDR_TONEMAP_PARAMS[0].y;
  float C = PS_REG_HDR_TONEMAP_PARAMS[0].z;
  float DE = PS_REG_HDR_TONEMAP_PARAMS[1].x * PS_REG_HDR_TONEMAP_PARAMS[0].w;
  float DF = PS_REG_HDR_TONEMAP_PARAMS[1].y * PS_REG_HDR_TONEMAP_PARAMS[0].w;
  float E_F = PS_REG_HDR_TONEMAP_PARAMS[1].x / PS_REG_HDR_TONEMAP_PARAMS[1].y;
  float3 numerator = x * (A * x + C * B) + DE;
  float3 denominator = x * (A * x + B) + DF;
  return (numerator / denominator - E_F) * PS_REG_COMMON_HDR_PARAMS[0].z;
}

void main(
    float4 v0: SV_Position0,
    float2 v1: TEXCOORD0,
    out float4 o0: SV_Target0) {
  float3 bloom = min(64512.f, PS_HDR_TEX2_TEX_0_.Sample(PS_SAMPLERS_4__s, v1.xy).xyz);
  [branch] if (TM_DIRT) {
    float3 dirt = PS_HDR_TEX4_TEX_0_.Sample(PS_SAMPLERS_4__s, v1.xy).xyz;
    bloom *= PS_REG_HDR_PARAMS.w * (dirt - 1.f) + 1.f;
  }
  // FX Bloom slider (HDR mode only; vanilla keeps the game's bloom)
  bloom *= (RENODX_TONE_MAP_TYPE == 0.f ? 1.f : CUSTOM_BLOOM);

  float3 sdr;
  float3 untonemapped;
  [branch] if (TM_MSAA) {
    int2 pixel = (int2)(v1.xy / PS_REG_HDR_TEX.xy);
    int sample_count = (int)PS_REG_HDR_TEX.z;
    float3 sum_sdr = 0;
    float3 sum_untonemapped = 0;
    for (int i = 0; i < sample_count; i++) {
      float3 scene = min(64512.f, PS_HDR_TEX_MS_TEX_0_.Load(pixel, i).xyz);
      float3 x = (scene + bloom) * PS_REG_COMMON_HDR_PARAMS[0].x;
      sum_sdr += saturate(FilmicCurve(x));
      sum_untonemapped += x;
    }
    sdr = sum_sdr / PS_REG_HDR_TEX.z;
    untonemapped = sum_untonemapped / PS_REG_HDR_TEX.z;
  } else {
    float3 scene = min(64512.f, PS_HDR_TEX1_TEX_0_.Sample(PS_SAMPLERS_4__s, v1.xy).xyz);
    untonemapped = (scene + bloom) * PS_REG_COMMON_HDR_PARAMS[0].x;
    sdr = saturate(FilmicCurve(untonemapped));
  }

  float3 encoded = renodx::color::srgb::Encode(sdr);
  [branch] if (TM_GRADING) {
  float3 lut_prev = PS_HDR_TEX_3D_PREV_TEX_0_.Sample(
      PS_SAMPLERS_4__s, PS_REG_HDR_GRADING_PARAMS[0].x * encoded + PS_REG_HDR_GRADING_PARAMS[0].y).xyz;
  float3 lut_next = PS_HDR_TEX_3D_NEXT_TEX_0_.Sample(
      PS_SAMPLERS_4__s, PS_REG_HDR_GRADING_PARAMS[0].z * encoded + PS_REG_HDR_GRADING_PARAMS[0].w).xyz;
  float3 graded = lerp(lut_prev, lut_next, PS_REG_HDR_GRADING_PARAMS[1].x);
  if (RENODX_TONE_MAP_TYPE != 0.f) graded = lerp(encoded, graded, RENODX_CUSTOM_LUT_STRENGTH);
  encoded = graded;
  }

  if (RENODX_TONE_MAP_TYPE == 0.f) {
    o0.xyz = encoded;
  } else {
    // Unclamped HDR matching the filmic (+ graded) look in the SDR range.
    // Peak handling happens in the final pass, after its LUTs.
    float3 sdr_graded = renodx::color::srgb::Decode(saturate(encoded));
    o0.xyz = renodx::color::srgb::EncodeSafe(renodx::draw::ComputeUntonemappedGraded(untonemapped, sdr_graded));
  }

  [branch] if (TM_DOF) {
  float depth = 0.50016284f / (0.000325626839f + PS_HDR_TEX3_TEX_0_.Sample(PS_SAMPLERS_4__s, v1.xy).x);
  float dof = 1.f - saturate(PS_REG_HDR_DOF_PARAMS.z * (depth - PS_REG_HDR_DOF_PARAMS.y));
  o0.w = depth < PS_REG_HDR_DOF_PARAMS.x ? dof : 0.f;
  } else {
    o0.w = 0.f;
  }
}

#endif  // SRC_GAMES_SNOWRUNNER_TONEMAP_HLSLI_
