// SnowRunner light shafts (god rays), decompiled; output scaled by the God Rays slider.
#include "./shared.h"

cbuffer CB_PASS_LIGHTSHAFTS : register(b4)
{
  float4 PS_REG_LIGHTSHAFTS_PARAMS : packoffset(c0);
  float4 PS_REG_LIGHTSHAFTS_PARAMS2 : packoffset(c1);
  float4 PS_REG_LIGHTSHAFTS_PARAMS3 : packoffset(c2);
  float4 PS_REG_LIGHTSHAFTS_PARAMS4 : packoffset(c3);
}

SamplerState PS_SAMPLERS_3__s : register(s3);
Texture2D<float4> PS_LIGHTSHAFTS_DEPTH_TEX_0_ : register(t1);


// 3Dmigoto declarations
#define cmp -


void main(
  float4 v0 : SV_Position0,
  float2 v1 : TEXCOORD0,
  out float4 o0 : SV_Target0)
{
  float4 r0,r1;
  uint4 bitmask, uiDest;
  float4 fDest;

  r0.xyzw = PS_LIGHTSHAFTS_DEPTH_TEX_0_.Gather(PS_SAMPLERS_3__s, v1.xy).xyzw;
  r0.xy = max(r0.xz, r0.yw);
  r0.x = max(r0.x, r0.y);
  r0.x = 0.000325626839 + r0.x;
  r0.x = 0.50016284 / r0.x;
  r0.x = PS_REG_LIGHTSHAFTS_PARAMS2.z + -r0.x;
  r0.x = max(0, r0.x);
  r0.x = r0.x + r0.x;
  r0.x = r0.x / PS_REG_LIGHTSHAFTS_PARAMS2.w;
  r0.x = saturate(2 + -r0.x);
  r0.y = saturate(1 + -PS_REG_LIGHTSHAFTS_PARAMS2.y);
  r0.x = r0.y * r0.x;
  r0.yz = -PS_REG_LIGHTSHAFTS_PARAMS.xy + v1.xy;
  r1.xy = PS_REG_LIGHTSHAFTS_PARAMS.zw * r0.yz;
  r0.yz = PS_REG_LIGHTSHAFTS_PARAMS4.xy * r0.yz;
  r0.y = dot(r0.yz, r0.yz);
  r0.y = min(1, r0.y);
  r0.z = dot(r1.xy, r1.xy);
  r0.z = 1 + -r0.z;
  r0.z = max(0, r0.z);
  r0.yz = r0.yz * r0.yz;
  r0.x = r0.x * r0.z;
  r0.x = dot(r0.yy, r0.xx);
  o0.xyz = PS_REG_LIGHTSHAFTS_PARAMS3.xyz * r0.xxx;
  o0.w = 1;
  // RenoDX: god rays strength (HDR modes only)
  o0.xyz *= (RENODX_TONE_MAP_TYPE == 0.f ? 1.f : CUSTOM_GOD_RAYS);
  return;
}