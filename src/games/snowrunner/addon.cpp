/*
 * Copyright (C) 2026 ky7969
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#define DEBUG_LEVEL_0

#include <embed/shaders.h>

#include <algorithm>
#include <string>
#include <unordered_set>
#include <vector>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include "../../mods/shader.hpp"
#include "../../mods/swapchain.hpp"
#include "../../templates/settings.hpp"
#include "../../utils/settings.hpp"
#include "./shared.h"
#include "./variants.h"

namespace {

// Game shaders dumped with renodx-devkit go in this folder as
// <name>_0xCRC32.ps_5_0.hlsl; __ALL_CUSTOM_SHADERS picks them up automatically.
renodx::mods::shader::CustomShaders custom_shaders = {
#ifdef __ALL_CUSTOM_SHADERS
    __ALL_CUSTOM_SHADERS,
#endif
};

ShaderInjectData shader_injection;

renodx::utils::settings::Settings settings = renodx::templates::settings::JoinSettings({
    renodx::templates::settings::CreateDefaultSettings({
        {"ToneMapType", &shader_injection.tone_map_type},
        {"ToneMapPeakNits", &shader_injection.peak_white_nits},
        {"ToneMapGameNits", &shader_injection.diffuse_white_nits},
        {"ToneMapUINits", &shader_injection.graphics_white_nits},
        {"ToneMapGammaCorrection", &shader_injection.gamma_correction},
        {"ToneMapScaling", &shader_injection.tone_map_per_channel},
        {"ToneMapWorkingColorSpace", &shader_injection.tone_map_working_color_space},
        {"ToneMapHueProcessor", &shader_injection.tone_map_hue_processor},
        {"ToneMapHueCorrection", &shader_injection.tone_map_hue_correction},
        {"ToneMapHueShift", &shader_injection.tone_map_hue_shift},
        {"ToneMapClampColorSpace", &shader_injection.tone_map_clamp_color_space},
        {"ToneMapClampPeak", &shader_injection.tone_map_clamp_peak},
        {"ColorGradeExposure", &shader_injection.tone_map_exposure},
        {"ColorGradeHighlights", &shader_injection.tone_map_highlights},
        {"ColorGradeShadows", &shader_injection.tone_map_shadows},
        {"ColorGradeContrast", &shader_injection.tone_map_contrast},
        {"ColorGradeSaturation", &shader_injection.tone_map_saturation},
        {"ColorGradeHighlightSaturation", &shader_injection.tone_map_highlight_saturation},
        {"ColorGradeBlowout", &shader_injection.tone_map_blowout},
        {"ColorGradeFlare", &shader_injection.tone_map_flare},
        {"FxBloom", &shader_injection.custom_bloom},
        {"FxVignette", &shader_injection.custom_vignette},
    }),
    {
        new renodx::utils::settings::Setting{
            .key = "ColorGradeLUTStrength",
            .binding = &shader_injection.custom_lut_strength,
            .default_value = 100.f,
            .label = "LUT Strength",
            .section = "Color Grading",
            .max = 100.f,
            .parse = [](float value) { return value * 0.01f; },
        },
        new renodx::utils::settings::Setting{
            .key = "FxGodRays",
            .binding = &shader_injection.custom_god_rays,
            .default_value = 50.f,
            .label = "God Rays",
            .section = "Effects",
            .tooltip = "Light shaft strength (0 = off, 50 = game default, 100 = double).",
            .max = 100.f,
            .parse = [](float value) { return value * 0.02f; },
        },
        new renodx::utils::settings::Setting{
            .key = "FxBokeh",
            .binding = &shader_injection.custom_bokeh,
            .default_value = 50.f,
            .label = "Lens Bokeh",
            .section = "Effects",
            .tooltip = "Camera bokeh overlay strength (50 = game default).",
            .max = 100.f,
            .parse = [](float value) { return value * 0.02f; },
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::TEXT,
            .label = "The in-game Brightness setting is ignored in HDR (Vanilla+ / PsychoV). Use Game Brightness instead.",
            .section = "Options",
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::TEXT,
            .label = "Turn off Motion Blur in the game's graphics settings: it clips HDR highlights and makes the main menu flicker.",
            .section = "Options",
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::BUTTON,
            .label = "Reset All (Purist)",
            .section = "Options",
            .group = "button-line-1",
            .tooltip = "Game's look with HDR highlights: all sliders at defaults.",
            .on_change = []() { renodx::utils::settings::ResetSettings(); },
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::BUTTON,
            .label = "Clean",
            .section = "Options",
            .group = "button-line-1",
            .tooltip = "Purist, minus the screen-space lens effects (vignette, bokeh), with less bloom haze and god rays at 25.",
            .on_change = []() {
              renodx::utils::settings::ResetSettings();
              renodx::utils::settings::UpdateSettings({
                  {"FxBloom", 30.f},
                  {"FxVignette", 0.f},
                  {"FxBokeh", 0.f},
                  {"FxGodRays", 25.f},
              });
            },
        },
        new renodx::utils::settings::Setting{
            .value_type = renodx::utils::settings::SettingValueType::BUTTON,
            .label = "Vivid",
            .section = "Options",
            .group = "button-line-1",
            .tooltip = "Punchier contrast and color with brighter highlights.",
            .on_change = []() {
              renodx::utils::settings::ResetSettings();
              renodx::utils::settings::UpdateSettings({
                  {"ColorGradeContrast", 58.f},
                  {"ColorGradeSaturation", 60.f},
                  {"ColorGradeHighlights", 55.f},
                  {"ColorGradeHighlightSaturation", 58.f},
                  {"FxBloom", 40.f},
              });
            },
        },
    },
});

void OnPresetOff() {
  renodx::utils::settings::UpdateSettings({
      {"ToneMapType", 0.f},
      {"ToneMapPeakNits", 203.f},
      {"ToneMapGameNits", 203.f},
      {"ToneMapUINits", 203.f},
      {"ToneMapGammaCorrection", 0.f},
      {"ColorGradeExposure", 1.f},
      {"ColorGradeHighlights", 50.f},
      {"ColorGradeShadows", 50.f},
      {"ColorGradeContrast", 50.f},
      {"ColorGradeSaturation", 50.f},
      {"ColorGradeHighlightSaturation", 50.f},
      {"ColorGradeBlowout", 0.f},
      {"ColorGradeFlare", 0.f},
      {"ColorGradeLUTStrength", 100.f},
      {"FxBloom", 50.f},
      {"FxVignette", 50.f},
      {"FxBokeh", 50.f},
      {"FxGodRays", 50.f},
  });
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for SnowRunner";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:
      if (!reshade::register_addon(h_module)) return FALSE;

      // Register every tonemapper / final-pass permutation hash against one shared replacement shader.
      // The callback runs right before RenoDX pushes the injection constants for that draw, so each
      // permutation's feature bits reach the shader via shader_injection.custom_variant.
      for (const auto& variant : kTonemapVariants) {
        const float bits = static_cast<float>(variant.bits);
        custom_shaders[variant.hash] = renodx::mods::shader::CreateCallbackShader(
            variant.hash, __snowrunner_tonemap, [bits](reshade::api::command_list*) {
              shader_injection.custom_variant = bits;
              return true;
            });
      }
      for (const auto& variant : kFinalVariants) {
        const float bits = static_cast<float>(variant.bits);
        custom_shaders[variant.hash] = renodx::mods::shader::CreateCallbackShader(
            variant.hash, __snowrunner_final, [bits](reshade::api::command_list*) {
              shader_injection.custom_variant = bits;
              return true;
            });
      }

      // Group settings by section so appended custom sliders don't create duplicate section headers.
      {
        static const std::vector<std::string> kSectionOrder = {"Tone Mapping", "Color Grading", "Effects", "Options"};
        auto rank = [](const renodx::utils::settings::Setting* setting) {
          for (size_t i = 0; i < kSectionOrder.size(); ++i) {
            if (setting->section == kSectionOrder[i]) return static_cast<int>(i);
          }
          return static_cast<int>(kSectionOrder.size());
        };
        std::stable_sort(settings.begin(), settings.end(),
                         [&](auto* a, auto* b) { return rank(a) < rank(b); });
      }

      // Gray out sliders that the selected tone mapper ignores.
      for (auto* setting : settings) {
        static const std::unordered_set<std::string> kRenoDrtOnly = {
            "ToneMapScaling", "ToneMapWorkingColorSpace", "ToneMapHueProcessor", "ToneMapHueCorrection",
            "ToneMapHueShift", "ToneMapClampColorSpace", "ToneMapClampPeak", "ColorGradeFlare"};
        static const std::unordered_set<std::string> kHdrOnly = {
            "ColorGradeExposure", "ColorGradeHighlights", "ColorGradeShadows", "ColorGradeContrast",
            "ColorGradeSaturation", "ColorGradeHighlightSaturation", "ColorGradeBlowout",
            "ColorGradeLUTStrength", "FxBloom", "FxVignette", "FxBokeh", "FxGodRays"};
        if (kRenoDrtOnly.contains(setting->key)) {
          setting->is_enabled = [] { return shader_injection.tone_map_type == 3.f; };
        } else if (kHdrOnly.contains(setting->key)) {
          setting->is_enabled = [] { return shader_injection.tone_map_type != 0.f; };
        }
      }

      // Extend the template's Tone Mapper dropdown with PsychoV-17 (shader value 4).
      for (auto* setting : settings) {
        if (setting->key != "ToneMapType") continue;
        setting->labels = {"Vanilla", "Vanilla+", "PsychoV"};
        setting->tooltip = "Vanilla: the game's SDR look. Vanilla+: the game's look with HDR highlights (RenoDRT). PsychoV: alternative HDR tone mapper (PsychoV-17).";
        setting->is_visible = [] { return true; };  // RDR2-style: mode slider always shown, even in Simple settings mode
        setting->parse = [](float value) {
          if (value == 2.f) return 4.f;
          return value * 3.f;
        };
      }

      renodx::mods::shader::force_pipeline_cloning = true;
      renodx::mods::shader::expected_constant_buffer_space = 50;
      renodx::mods::shader::expected_constant_buffer_index = 13;
      renodx::mods::shader::allow_multiple_push_constants = true;

      renodx::mods::swapchain::expected_constant_buffer_index = 13;
      renodx::mods::swapchain::expected_constant_buffer_space = 50;
      renodx::mods::swapchain::use_resource_cloning = true;
      renodx::mods::swapchain::swap_chain_proxy_pixel_shader = __swap_chain_proxy_pixel_shader;
      renodx::mods::swapchain::swap_chain_proxy_vertex_shader = __swap_chain_proxy_vertex_shader;

      // Upgrade swapchain-sized 8/10-bit render targets to FP16 so values above 1.0 survive.
      // NOTE: ignore_size=true matches EVERY size (aspect_ratio is then ignored); that blacked out the scene.
      for (auto old_format : {
               reshade::api::format::r8g8b8a8_typeless,
               reshade::api::format::b8g8r8a8_typeless,
               reshade::api::format::r10g10b10a2_typeless,
           }) {
        renodx::mods::swapchain::swap_chain_upgrade_targets.push_back({
            .old_format = old_format,
            .new_format = reshade::api::format::r16g16b16a16_typeless,
        });
      }
      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_addon(h_module);
      break;
  }

  renodx::utils::settings::Use(fdw_reason, &settings, &OnPresetOff);
  renodx::mods::swapchain::Use(fdw_reason, &shader_injection);
  renodx::mods::shader::Use(fdw_reason, custom_shaders, &shader_injection);

  return TRUE;
}
