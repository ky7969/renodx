// SnowRunner light shafts (god rays), decompiled; output scaled by the God Rays slider.
#include "./shared.h"

cbuffer CB_PASS_LIGHTSHAFTS : register(b4)
{
  float4 PS_REG_LIGHTSHAFTS_PARAMS : packoffset(c0);
  float4 PS_REG_LIGHTSHAFTS_PARAMS2 : packoffset(c1);
  float4 PS_REG_LIGHTSHAFTS_PARAMS3 : packoffset(c2);
  float4 PS_REG_LIGHTSHAFTS_PARAMS4 : packoffset(c3);
}

Texture2D<float4> PS_LIGHTSHAFTS_DEPTH_TEX_0_ : register(t1);
Texture2DMS<float4> PS_LIGHTSHAFTS_COLOR_MS_TEX_0_ : register(t2);


// 3Dmigoto declarations
#define cmp -


void main(
  float4 v0 : SV_Position0,
  float2 v1 : TEXCOORD0,
  out float4 o0 : SV_Target0)
{
  float4 r0,r1,r2;
  uint4 bitmask, uiDest;
  float4 fDest;

  r0.xy = PS_REG_LIGHTSHAFTS_PARAMS4.zw * v1.xy;
  r0.xy = (int2)r0.xy;
  r1.x = (int)PS_REG_LIGHTSHAFTS_PARAMS3.w;
  r0.zw = float2(0,0);
  r1.yzw = float3(0,0,0);
  r2.x = 0;
  while (true) {
    r2.y = cmp((int)r2.x >= (int)r1.x);
    if (r2.y != 0) break;
    r2.yzw = PS_LIGHTSHAFTS_COLOR_MS_TEX_0_.Load(r0.xy, r2.x).xyz;
    r1.yzw = r2.yzw + r1.yzw;
    r2.x = (int)r2.x + 1;
  }
  r1.xyz = r1.yzw / PS_REG_LIGHTSHAFTS_PARAMS3.www;
  r1.xyz = min(float3(10000000,10000000,10000000), r1.xyz);
  r0.x = PS_LIGHTSHAFTS_DEPTH_TEX_0_.Load(r0.xyw).x;
  r0.x = 0.000325626839 + r0.x;
  r0.x = 0.50016284 / r0.x;
  r0.yz = -PS_REG_LIGHTSHAFTS_PARAMS.xy + v1.xy;
  r2.xy = PS_REG_LIGHTSHAFTS_PARAMS4.xy * r0.yz;
  r0.yz = PS_REG_LIGHTSHAFTS_PARAMS.zw * r0.yz;
  r0.y = dot(r0.yz, r0.yz);
  r0.y = 1 + -r0.y;
  r0.y = max(0, r0.y);
  r0.y = r0.y * r0.y;
  r0.z = dot(r2.xy, r2.xy);
  r0.z = min(1, r0.z);
  r0.w = dot(r1.xyz, float3(0.212670997,0.715160012,0.0721689984));
  r0.w = saturate(-PS_REG_LIGHTSHAFTS_PARAMS2.y + r0.w);
  r1.xyz = r1.xyz * r0.www;
  r0.x = PS_REG_LIGHTSHAFTS_PARAMS2.z + -r0.x;
  r0.x = max(0, r0.x);
  r0.x = r0.x + r0.x;
  r0.x = r0.x / PS_REG_LIGHTSHAFTS_PARAMS2.w;
  r0.x = saturate(2 + -r0.x);
  r1.xyz = r1.xyz * r0.xxx;
  r0.xyw = r1.xyz * r0.yyy;
  r0.z = dot(r0.zz, r0.zz);
  r0.xyz = r0.xyw * r0.zzz;
  o0.xyz = PS_REG_LIGHTSHAFTS_PARAMS3.xyz * r0.xyz;
  o0.w = 1;
  // RenoDX: god rays strength (HDR modes only)
  o0.xyz *= (RENODX_TONE_MAP_TYPE == 0.f ? 1.f : CUSTOM_GOD_RAYS);
  return;
}