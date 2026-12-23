// Port of ui/screens/main/EffectSections.kt (ViPER4Android), part 3:
// Dynamic system, Tube simulator, Psychoacoustic bass, ViPER bass (+ mono),
// ViPER clarity, Auditory protection, AnalogX, Speaker optimization.
//
// iOS 12 build: UIKit nodes (VKit) instead of SwiftUI views, same structure.

import UIKit

private func percentLabel(_ v: Float) -> String { "\(roundToInt(v * 100))%" }

// MARK: - Dynamic system

struct DynamicSystemSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    private var dialogs: DialogHost { return .shared }

    var body: VNode {
        let v = state.dynamicSystem
        let e = Effects.dynamicSystem
        let presetName = v.presets.first { $0.id == v.presetId }.map(resolvePresetName) ?? L("label_custom")
        return EffectSection(
            title: L("section_dynamic_system"), enabled: v.enable, onEnabledChange: viewModel.setDynamicSystemEnabled,
            descriptionRes: "effect_desc_dynamic_system", icon: "chart.bar.xaxis"
        ) {
            LabeledDropdown(
                label: L("label_preset"), selectedValue: presetName, options: v.presets.map(resolvePresetName),
                onOptionSelected: { i, _ in viewModel.setDynamicSystemPreset(v.presets[i].id) }
            )
            HStackNode(spacing: UiDimens.medium) {
                IconTextButton(icon: "plus", title: L("action_save")) { self.showSave() }
                IconTextButton(icon: "trash", title: L("action_delete"), enabled: v.presetId != nil) {
                    if let id = v.presetId { self.confirmDelete(id, v.presets) }
                }
                IconTextButton(icon: "arrow.counterclockwise", title: L("action_reset"),
                               action: viewModel.resetDynamicSystemCoefficients)
                Flex()
            }
            LabeledSlider(
                label: L("label_dynamic_system_strength"), value: v.strength,
                onValueChange: { viewModel.applyPref(e.strength, $0) }, valueRange: 0...1,
                valueLabel: percentLabel(v.strength),
                edit: SliderEdit(displayValue: Double(v.strength * 100), displayRange: 0.0...100.0, decimals: 0, unit: "%") {
                    viewModel.applyPref(e.strength, Float($0 / 100).coerceIn(0, 1))
                }
            )
            hzSlider(L("label_dynamic_system_x_low_freq"), v.xLow, 2400, 2400 / 5 - 1, viewModel.setDynamicSystemXLow)
            hzSlider(L("label_dynamic_system_x_high_freq"), v.xHigh, 12000, 12000 / 5 - 1, viewModel.setDynamicSystemXHigh)
            hzSlider(L("label_dynamic_system_y_low_freq"), v.yLow, 200, 199, viewModel.setDynamicSystemYLow)
            hzSlider(L("label_dynamic_system_y_high_freq"), v.yHigh, 300, 300 / 5 - 1, viewModel.setDynamicSystemYHigh)
            LabeledSlider(
                label: L("label_dynamic_system_side_gain_low"), value: v.sideGainLow,
                onValueChange: viewModel.setDynamicSystemSideGainLow, valueRange: 0...1,
                valueLabel: percentLabel(v.sideGainLow),
                edit: SliderEdit(displayValue: Double(v.sideGainLow * 100), displayRange: 0.0...100.0, decimals: 0, unit: "%") {
                    viewModel.setDynamicSystemSideGainLow(Float($0 / 100).coerceIn(0, 1))
                }
            )
            LabeledSlider(
                label: L("label_dynamic_system_side_gain_high"), value: v.sideGainHigh,
                onValueChange: viewModel.setDynamicSystemSideGainHigh, valueRange: 0...1,
                valueLabel: percentLabel(v.sideGainHigh),
                edit: SliderEdit(displayValue: Double(v.sideGainHigh * 100), displayRange: 0.0...100.0, decimals: 0, unit: "%") {
                    viewModel.setDynamicSystemSideGainHigh(Float($0 / 100).coerceIn(0, 1))
                }
            )
        }
    }

    private func hzSlider(_ label: String, _ value: Int, _ maxHz: Int, _ steps: Int,
                          _ onChange: @escaping (Int) -> Void) -> LabeledSlider {
        LabeledSlider(
            label: label, value: Float(value), onValueChange: { onChange(roundToInt($0)) },
            valueRange: 0...Float(maxHz), steps: steps, valueLabel: "\(value) Hz",
            edit: SliderEdit(displayValue: Double(value), displayRange: 0.0...Double(maxHz), decimals: 0, unit: "Hz") {
                onChange(roundToInt($0).coerceIn(0, maxHz))
            }
        )
    }

    private func showSave() {
        let viewModel = self.viewModel
        showInputDialog(title: L("preset_save_title"), initial: "", confirmLabel: L("android_ok"),
                        placeholder: L("preset_name_hint")) { name in viewModel.addDynamicSystemPreset(name) }
    }

    private func confirmDelete(_ targetId: Int64, _ presets: [DsPreset]) {
        let targetName = presets.first { $0.id == targetId }.map(resolvePresetName) ?? L("label_custom")
        let viewModel = self.viewModel
        showConfirmDialog(title: L("preset_delete_title"), body: L("preset_delete_confirm", targetName),
                          confirmLabel: L("action_delete"), destructive: true) {
            viewModel.deleteDynamicSystemPreset(targetId)
        }
    }
}

// MARK: - Tube simulator

struct TubeSimulatorSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.tubeSimulator
        let e = Effects.tubeSimulator
        let models = [L("label_tube_model_12ax7"), L("label_tube_model_12au7"), L("label_tube_model_6n1p")]
        return EffectSection(
            title: L("section_tube_simulator"), enabled: v.enable, onEnabledChange: viewModel.setTubeSimulatorEnabled,
            descriptionRes: "effect_desc_tube_simulator", icon: "music.note"
        ) {
            LabeledDropdown(
                label: L("label_tube_model"), selectedValue: models.indices.contains(v.model) ? models[v.model] : models[0],
                options: models, onOptionSelected: { i, _ in viewModel.applyPref(e.model, i) }
            )
            LabeledSlider(
                label: L("label_tube_drive"), value: v.drive, onValueChange: { viewModel.applyPref(e.drive, $0) },
                valueRange: 0...1, valueLabel: fmt("%.0f%%", Double(v.drive * 100)),
                edit: SliderEdit(displayValue: Double(v.drive * 100), displayRange: 0.0...100.0, decimals: 0, unit: "%") {
                    viewModel.applyPref(e.drive, Float($0 / 100).coerceIn(0, 1))
                }
            )
            LabeledSlider(
                label: L("label_tube_mix"), value: v.mix, onValueChange: { viewModel.applyPref(e.mix, $0) },
                valueRange: 0...1, valueLabel: fmt("%.0f%%", Double(v.mix * 100)),
                edit: SliderEdit(displayValue: Double(v.mix * 100), displayRange: 0.0...100.0, decimals: 0, unit: "%") {
                    viewModel.applyPref(e.mix, Float($0 / 100).coerceIn(0, 1))
                }
            )
        }
    }
}

// MARK: - Psychoacoustic bass

struct PsychoacousticBassSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.psychoacousticBass
        let e = Effects.psychoacousticBass
        let harmonicNames = [L("harmonic_2nd"), L("harmonic_3rd"), L("harmonic_4th"), L("harmonic_5th")]
        let harmonicIndex = max([2, 3, 4, 5].firstIndex(of: v.harmonicOrder) ?? 0, 0)
        return EffectSection(
            title: L("section_psycho_bass"), enabled: v.enable, onEnabledChange: viewModel.setPsychoacousticBassEnabled,
            descriptionRes: "effect_desc_psychoacoustic_bass", icon: "brain.head.profile"
        ) {
            LabeledSlider(
                label: L("label_psycho_bass_cutoff"), value: Float(v.cutoff),
                onValueChange: { viewModel.applyPref(e.cutoff, roundToInt($0)) }, valueRange: 60...150,
                valueLabel: "\(v.cutoff) Hz",
                edit: SliderEdit(displayValue: Double(v.cutoff), displayRange: 60.0...150.0, decimals: 0, unit: "Hz") {
                    viewModel.applyPref(e.cutoff, roundToInt($0).coerceIn(60, 150))
                }
            )
            LabeledSlider(
                label: L("label_psycho_bass_intensity"), value: v.intensity,
                onValueChange: { viewModel.applyPref(e.intensity, $0) }, valueRange: 0...1,
                valueLabel: percentLabel(v.intensity),
                edit: SliderEdit(displayValue: Double(v.intensity * 100), displayRange: 0.0...100.0, decimals: 0, unit: "%") {
                    viewModel.applyPref(e.intensity, Float($0 / 100).coerceIn(0, 1))
                }
            )
            LabeledSlider(
                label: L("label_psycho_bass_harmonic_order"), value: Float(v.harmonicOrder),
                onValueChange: { viewModel.applyPref(e.harmonicOrder, roundToInt($0)) }, valueRange: 2...5, steps: 2,
                valueLabel: harmonicNames[harmonicIndex]
            )
            LabeledSlider(
                label: L("label_psycho_bass_ori_bass_level"), value: v.originalLevel,
                onValueChange: { viewModel.applyPref(e.originalLevel, $0) }, valueRange: 0...1,
                valueLabel: percentLabel(v.originalLevel),
                edit: SliderEdit(displayValue: Double(v.originalLevel * 100), displayRange: 0.0...100.0, decimals: 0, unit: "%") {
                    viewModel.applyPref(e.originalLevel, Float($0 / 100).coerceIn(0, 1))
                }
            )
        }
    }
}

// MARK: - ViPER bass / bass mono

private struct BassControls: VComponent {
    let mode: Int
    let frequency: Int
    let gain: Float
    let antiPop: Bool
    let modePref: IntPref
    let frequencyPref: IntPref
    let gainPref: FloatPref
    let antiPopPref: BoolPref
    let viewModel: MainViewModel

    var body: VNode {
        let modeNames = [L("bass_mode_natural"), L("bass_mode_pure"), L("bass_mode_subwoofer")]
        return VStackNode {
        LabeledDropdown(
            label: L("label_mode"), selectedValue: modeNames.indices.contains(mode) ? modeNames[mode] : modeNames[0],
            options: modeNames, onOptionSelected: { i, _ in viewModel.applyPref(modePref, i) }
        )
        if mode != 2 {
            LabeledSlider(
                label: L("label_frequency"), value: Float(frequency),
                onValueChange: { viewModel.applyPref(frequencyPref, roundToInt($0)) }, valueRange: 15...150, steps: 134,
                valueLabel: "\(frequency) Hz",
                edit: SliderEdit(displayValue: Double(frequency), displayRange: 15.0...150.0, decimals: 0, unit: "Hz") {
                    viewModel.applyPref(frequencyPref, roundToInt($0).coerceIn(15, 150))
                }
            )
        }
        LabeledSlider(
            label: L("label_gain"), value: gain, onValueChange: { viewModel.applyPref(gainPref, $0) },
            valueRange: 0.5...10, valueLabel: fmt("%.1fx", Double(gain)),
            edit: SliderEdit(displayValue: Double(gain), displayRange: 0.5...10.0, decimals: 1, unit: "x") {
                viewModel.applyPref(gainPref, Float($0).coerceIn(0.5, 10))
            }
        )
        LabeledSwitch(label: L("label_bass_anti_pop"), checked: antiPop,
                      onCheckedChange: { viewModel.applyPref(antiPopPref, $0) })
        }
    }
}

struct ViperBassSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.bass
        let e = Effects.bass
        return EffectSection(
            title: L("section_viper_bass"), enabled: v.enable, onEnabledChange: viewModel.setBassEnabled,
            descriptionRes: "effect_desc_viper_bass", icon: "waveform"
        ) {
            BassControls(mode: v.mode, frequency: v.frequency, gain: v.gain, antiPop: v.antiPop,
                         modePref: e.mode, frequencyPref: e.frequency, gainPref: e.gain, antiPopPref: e.antiPop,
                         viewModel: viewModel)
        }
    }
}

struct ViperBassMonoSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.bassMono
        let e = Effects.bassMono
        return EffectSection(
            title: L("section_viper_bass_mono"), enabled: v.enable, onEnabledChange: viewModel.setBassMonoEnabled,
            descriptionRes: "effect_desc_viper_bass_mono", icon: "waveform"
        ) {
            BassControls(mode: v.mode, frequency: v.frequency, gain: v.gain, antiPop: v.antiPop,
                         modePref: e.mode, frequencyPref: e.frequency, gainPref: e.gain, antiPopPref: e.antiPop,
                         viewModel: viewModel)
        }
    }
}

// MARK: - ViPER clarity

struct ViperClaritySection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.clarity
        let e = Effects.clarity
        let modeNames = [L("clarity_mode_natural"), L("clarity_mode_ozone"), L("clarity_mode_xhifi")]
        return EffectSection(
            title: L("section_viper_clarity"), enabled: v.enable, onEnabledChange: viewModel.setClarityEnabled,
            descriptionRes: "effect_desc_viper_clarity", icon: "ear"
        ) {
            LabeledDropdown(
                label: L("label_mode"), selectedValue: modeNames.indices.contains(v.mode) ? modeNames[v.mode] : modeNames[0],
                options: modeNames, onOptionSelected: { i, _ in viewModel.applyPref(e.mode, i) }
            )
            LabeledSlider(
                label: L("label_gain"), value: v.gain, onValueChange: { viewModel.applyPref(e.gain, $0) },
                valueRange: 0...4.5, valueLabel: fmt("%.1fx", Double(v.gain)),
                edit: SliderEdit(displayValue: Double(v.gain), displayRange: 0.0...4.5, decimals: 1, unit: "x") {
                    viewModel.applyPref(e.gain, Float($0).coerceIn(0, 4.5))
                }
            )
        }
    }
}

// MARK: - Auditory protection (Cure)

struct AuditoryProtectionSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.cure
        let names = [L("label_mild"), L("label_medium"), L("label_strong")]
        return EffectSection(
            title: L("section_cure"), enabled: v.enable, onEnabledChange: viewModel.setCureEnabled,
            descriptionRes: "effect_desc_cure", icon: "cross.case"
        ) {
            LabeledDropdown(
                label: L("label_cure_strength"),
                selectedValue: names.indices.contains(v.crossfeedPreset) ? names[v.crossfeedPreset] : names[0],
                options: names, onOptionSelected: { i, _ in viewModel.applyPref(Effects.cure.crossfeedPreset, i) }
            )
        }
    }
}

// MARK: - AnalogX

struct AnalogXSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.analogX
        let names = [L("label_mild"), L("label_medium"), L("label_strong")]
        return EffectSection(
            title: L("section_analogx"), enabled: v.enable, onEnabledChange: viewModel.setAnalogXEnabled,
            descriptionRes: "effect_desc_analogx", icon: "memorychip"
        ) {
            LabeledDropdown(
                label: L("label_mode"), selectedValue: names.indices.contains(v.mode) ? names[v.mode] : names[0],
                options: names, onOptionSelected: { i, _ in viewModel.applyPref(Effects.analogX.mode, i) }
            )
        }
    }
}

// MARK: - Speaker optimization

struct SpeakerOptSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        return EffectSection(
            title: L("section_speaker_optimization"), enabled: state.speakerCorrection.enable,
            onEnabledChange: viewModel.setSpeakerCorrectionEnabled,
            descriptionRes: "effect_desc_speaker_correction", icon: "iphone.radiowaves.left.and.right",
            toggleOnly: true
        ) {}
    }
}
