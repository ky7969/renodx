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
SamplerState PS_SAMPLERS_4__s : register(s4);
Texture2D<float4> PS_LIGHTSHAFTS_COLOR_TEX_0_ : register(t0);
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
  r0.yzw = PS_LIGHTSHAFTS_COLOR_TEX_0_.Sample(PS_SAMPLERS_4__s, v1.xy).xyz;
  r0.yzw = min(float3(10000000,10000000,10000000), r0.yzw);
  r1.x = dot(r0.yzw, float3(0.212670997,0.715160012,0.0721689984));
  r1.x = saturate(-PS_REG_LIGHTSHAFTS_PARAMS2.y + r1.x);
  r0.yzw = r1.xxx * r0.yzw;
  r0.xyz = r0.yzw * r0.xxx;
  r1.xy = -PS_REG_LIGHTSHAFTS_PARAMS.xy + v1.xy;
  r1.zw = PS_REG_LIGHTSHAFTS_PARAMS.zw * r1.xy;
  r1.xy = PS_REG_LIGHTSHAFTS_PARAMS4.xy * r1.xy;
  r0.w = dot(r1.xy, r1.xy);
  r0.w = min(1, r0.w);
  r0.w = dot(r0.ww, r0.ww);
  r1.x = dot(r1.zw, r1.zw);
  r1.x = 1 + -r1.x;
  r1.x = max(0, r1.x);
  r1.x = r1.x * r1.x;
  r0.xyz = r1.xxx * r0.xyz;
  r0.xyz = r0.xyz * r0.www;
  o0.xyz = PS_REG_LIGHTSHAFTS_PARAMS3.xyz * r0.xyz;
  o0.w = 1;
  // RenoDX: god rays strength (HDR modes only)
  o0.xyz *= (RENODX_TONE_MAP_TYPE == 0.f ? 1.f : CUSTOM_GOD_RAYS);
  return;
}