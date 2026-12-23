// Port of ui/screens/main/EffectSections.kt (ViPER4Android), part 2:
// Spectrum extension, Equalizer, Dynamic EQ, Convolver, Field surround,
// Differential surround, Stereo imager, Headphone surround, Reverberation.
//
// iOS 12 build: UIKit nodes (VKit) instead of SwiftUI views, same structure.

import UIKit

// MARK: - Spectrum extension

struct SpectrumExtensionSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.spectrumExtension
        let e = Effects.spectrumExtension
        return EffectSection(
            title: L("section_spectrum_extension"), enabled: v.enable,
            onEnabledChange: viewModel.setSpectrumExtensionEnabled,
            descriptionRes: "effect_desc_spectrum_extension", icon: "wave.3.right"
        ) {
            LabeledSlider(
                label: L("label_strength"), value: Float(v.strength),
                onValueChange: { viewModel.applyPref(e.strength, roundToInt($0)) }, valueRange: 2200...8200,
                steps: 1199, valueLabel: "\(v.strength) Hz",
                edit: SliderEdit(displayValue: Double(v.strength), displayRange: 2200.0...8200.0, decimals: 0, unit: "Hz") {
                    viewModel.applyPref(e.strength, roundToInt($0).coerceIn(2200, 8200))
                }
            )
            LabeledSlider(
                label: L("label_vse_exciter"), value: v.exciter,
                onValueChange: { viewModel.applyPref(e.exciter, $0) }, valueRange: 0...6,
                valueLabel: fmt("%.1fx", Double(v.exciter)),
                edit: SliderEdit(displayValue: Double(v.exciter), displayRange: 0.0...6.0, decimals: 1, unit: "x") {
                    viewModel.applyPref(e.exciter, Float($0).coerceIn(0, 6))
                }
            )
        }
    }
}

// MARK: - Equalizer

struct EqualizerSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    private var dialogs: DialogHost { return .shared }

    private static let bandCounts = [10, 15, 25, 31]

    var body: VNode {
        let eqVals = state.eq
        let bandCount = eqVals.bandCount
        let bands = eqVals.bands.map { Float($0) }
        let options = Self.bandCounts.map { L("label_eq_n_bands", $0) }
        let index: Int = { () -> Int in
            switch bandCount {
            case 15: return 1
            case 25: return 2
            case 31: return 3
            default: return 0
            }
        }()
        return EffectSection(
            title: L("section_equalizer"), enabled: eqVals.enable, onEnabledChange: viewModel.setEqEnabled,
            descriptionRes: "effect_desc_equalizer", icon: "slider.vertical.3"
        ) {
            LabeledDropdown(
                label: L("label_eq_bands"), selectedValue: options[index], options: options,
                onOptionSelected: { i, _ in viewModel.setEqBandCount(Self.bandCounts[i]) }
            )
            if bands.count >= bandCount {
                EqCurveGraph(bands: bands, onClick: { self.showEditor() }, bandCount: bandCount)
            }
        }
    }

    private func showEditor() {
        let host = dialogs
        let viewModel = self.viewModel
        let local = BandsBox()
        var id: UUID?
        id = host.present {
            EqEditDialogHost(viewModel: viewModel, local: local) { if let id = id { host.dismiss(id) } }
        }
    }
}

/// Keeps EqEditDialog bound to the live view-model state while it is open.
private struct EqEditDialogHost: VComponent {
    let viewModel: MainViewModel
    let local: BandsBox
    let onDismiss: () -> Void

    var body: VNode {
        let eq = viewModel.uiState.eq
        return EqEditDialog(
            bands: eq.bands.map { Float($0) },
            onBandsChange: viewModel.setEqBands,
            presetId: eq.presetId,
            presets: eq.presets,
            onPresetSelect: viewModel.setEqPreset,
            onPresetAdd: viewModel.addEqPreset,
            onPresetDelete: viewModel.deleteEqPreset,
            onReset: viewModel.resetEqBands,
            onDismiss: onDismiss,
            bandCount: eq.bandCount,
            local: local
        )
    }
}

// MARK: - Dynamic EQ

struct DynamicEqSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    /// @State selectedTab
    private var selectedTab: Int {
        get { return VState.get("deq.tab", 0) }
        nonmutating set { VState.set("deq.tab", newValue) }
    }
    private var dialogs: DialogHost { return .shared }

    private func formatFreq(_ hz: Int) -> String { hz >= 1000 ? "\(hz / 1000)kHz" : "\(hz)Hz" }

    var body: VNode {
        let v = state.dynamicEq
        let d = Effects.dynamicEq
        let bandCount = v.bandCount
        let freqs = Array(v.freqs.prefix(bandCount))
        let safeTab = bandCount > 0 ? selectedTab.coerceIn(0, bandCount - 1) : 0
        let at = BandGetter(band: safeTab)

        return EffectSection(
            title: L("section_dynamic_eq"), enabled: v.enable, onEnabledChange: viewModel.setDynamicEqEnabled,
            descriptionRes: "effect_desc_dynamic_eq", icon: "waveform.path.ecg"
        ) {
            VStackNode {
                ScrollBox(axis: .horizontal) {
                    for i in 0..<bandCount {
                        let isSelected = safeTab == i
                        VStackNode(onTap: { self.selectedTab = i },
                                   onLongPress: { if bandCount > 1 { self.confirmDelete(i, freqs, bandCount) } }) {
                            TextNode(formatFreq(freqs.indices.contains(i) ? freqs[i] : 1000), font: VFont.labelLarge,
                                     color: isSelected ? VColor.primary : VColor.onSurfaceVariant, lines: 1,
                                     insets: UIEdgeInsets(h: UiDimens.standard, v: UiDimens.large))
                            Underline(color: isSelected ? VColor.primary : .clear, inset: 0)
                        }
                    }
                    let lastFreq = bandCount > 0 ? (freqs.indices.contains(bandCount - 1) ? freqs[bandCount - 1] : 0) : 0
                    if bandCount < 10 && lastFreq < 20000 {
                        IconButton(symbol: "plus", size: UiDimens.iconSmall, tint: VColor.onSurfaceVariant, box: 46) {
                            viewModel.addDynamicEqBand()
                            self.selectedTab = bandCount
                        }
                    }
                }
                Underline(color: VColor.surfaceVariant, inset: 0, height: 1)
            }

            if bandCount > 0 {
                let freq = at(freqs, 1000)
                let q = at(Array(v.qs.prefix(bandCount)), 1.5)
                let gain = at(Array(v.gains.prefix(bandCount)), 0.0)
                let threshold = at(Array(v.thresholds.prefix(bandCount)), -30.0)
                let attack = at(Array(v.attacks.prefix(bandCount)), 10.0)
                let release = at(Array(v.releases.prefix(bandCount)), 100.0)
                let filterType = at(Array(v.filterTypes.prefix(bandCount)), 0).coerceIn(0, 2)
                let minFreq: Float = safeTab > 0
                    ? Float((freqs.indices.contains(safeTab - 1) ? freqs[safeTab - 1] : 20) + 5) : 20
                let maxFreq: Float = safeTab < bandCount - 1
                    ? Float((freqs.indices.contains(safeTab + 1) ? freqs[safeTab + 1] : 20000) - 5) : 20000
                let filterTypeNames = [L("filter_peak"), L("filter_low_shelf"), L("filter_high_shelf")]

                LabeledSlider(
                    label: L("label_frequency"), value: Float(freq),
                    onValueChange: { viewModel.applyBandPref(d.freqs, safeTab, roundToInt($0), bandCount) },
                    valueRange: minFreq...max(maxFreq, minFreq + 1),
                    steps: max(Int((maxFreq - minFreq) / 5), 1) - 1,
                    valueLabel: "\(freq) Hz",
                    edit: SliderEdit(displayValue: Double(freq), displayRange: Double(minFreq)...Double(max(maxFreq, minFreq)),
                                     decimals: 0, unit: "Hz") {
                        viewModel.applyBandPref(d.freqs, safeTab,
                                                roundToInt($0).coerceIn(roundToInt(minFreq), roundToInt(maxFreq)), bandCount)
                    }
                )
                LabeledSlider(
                    label: L("label_dynamic_eq_q_factor"), value: q,
                    onValueChange: { viewModel.applyBandPref(d.qs, safeTab, $0, bandCount) }, valueRange: 0.5...8.0,
                    valueLabel: fmt("%.1f", Double(q)),
                    edit: SliderEdit(displayValue: Double(q), displayRange: 0.5...8.0, decimals: 1) {
                        viewModel.applyBandPref(d.qs, safeTab, Float($0).coerceIn(0.5, 8.0), bandCount)
                    }
                )
                LabeledSlider(
                    label: L("label_dynamic_eq_target_gain"), value: gain,
                    onValueChange: { viewModel.applyBandPref(d.gains, safeTab, $0, bandCount) }, valueRange: -12...12,
                    valueLabel: fmt("%.1f dB", Double(gain)),
                    edit: SliderEdit(displayValue: Double(gain), displayRange: -12.0...12.0, decimals: 1, unit: "dB") {
                        viewModel.applyBandPref(d.gains, safeTab, Float($0).coerceIn(-12, 12), bandCount)
                    }
                )
                LabeledSlider(
                    label: L("label_threshold"), value: threshold,
                    onValueChange: { viewModel.applyBandPref(d.thresholds, safeTab, $0, bandCount) }, valueRange: -80...0,
                    valueLabel: fmt("%.1f dB", Double(threshold)),
                    edit: SliderEdit(displayValue: Double(threshold), displayRange: -80.0...0.0, decimals: 1, unit: "dB") {
                        viewModel.applyBandPref(d.thresholds, safeTab, Float($0).coerceIn(-80, 0), bandCount)
                    }
                )
                LabeledSlider(
                    label: L("label_attack"), value: attack,
                    onValueChange: { viewModel.applyBandPref(d.attacks, safeTab, $0, bandCount) }, valueRange: 1...100,
                    valueLabel: "\(roundToInt(attack)) ms",
                    edit: SliderEdit(displayValue: Double(attack), displayRange: 1.0...100.0, decimals: 0, unit: "ms") {
                        viewModel.applyBandPref(d.attacks, safeTab, Float($0).coerceIn(1, 100), bandCount)
                    }
                )
                LabeledSlider(
                    label: L("label_release"), value: release,
                    onValueChange: { viewModel.applyBandPref(d.releases, safeTab, $0, bandCount) }, valueRange: 10...500,
                    valueLabel: "\(roundToInt(release)) ms",
                    edit: SliderEdit(displayValue: Double(release), displayRange: 10.0...500.0, decimals: 0, unit: "ms") {
                        viewModel.applyBandPref(d.releases, safeTab, Float($0).coerceIn(10, 500), bandCount)
                    }
                )
                LabeledDropdown(
                    label: L("label_dynamic_eq_filter_type"), selectedValue: filterTypeNames[filterType],
                    options: filterTypeNames,
                    onOptionSelected: { i, _ in viewModel.applyBandPref(d.filterTypes, safeTab, i, bandCount) }
                )
            }
        }
    }

    private func confirmDelete(_ index: Int, _ freqs: [Int], _ bandCount: Int) {
        vHaptic()
        let viewModel = self.viewModel
        showConfirmDialog(
            title: L("dialog_delete_band"),
            body: L("dialog_delete_band_confirm", formatFreq(freqs.indices.contains(index) ? freqs[index] : 1000)),
            confirmLabel: L("action_delete"),
            destructive: true
        ) {
            viewModel.removeDynamicEqBand(index)
            if self.selectedTab >= bandCount - 1 { self.selectedTab = max(0, bandCount - 2) }
        }
    }
}

// MARK: - Convolver

struct ConvolverSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.convolver
        let noneLabel = L("label_none")
        let options = [noneLabel] + viewModel.kernelFileList
        return EffectSection(
            title: L("section_convolver"), enabled: v.enable, onEnabledChange: viewModel.setConvolverEnabled,
            descriptionRes: "effect_desc_convolver", icon: "circle.dashed"
        ) {
            LabeledDropdown(
                label: L("label_convolver_kernel"),
                selectedValue: v.kernelFile.isEmpty ? noneLabel : v.kernelFile,
                options: options,
                onOptionSelected: { _, value in viewModel.setConvolverKernel(value == noneLabel ? "" : value) },
                onDeleteOption: { _, name in viewModel.deleteKernelFile(name) },
                isOptionDeletable: { _, name in name != noneLabel }
            )
            LabeledSlider(
                label: L("label_convolver_cross_channel"), value: v.crossChannel,
                onValueChange: { viewModel.applyPref(Effects.convolver.crossChannel, $0) }, valueRange: 0...1,
                valueLabel: "\(roundToInt(v.crossChannel * 100))%",
                edit: SliderEdit(displayValue: Double(v.crossChannel * 100), displayRange: 0.0...100.0, decimals: 0) {
                    viewModel.applyPref(Effects.convolver.crossChannel, Float($0 / 100).coerceIn(0, 1))
                }
            )
        }
    }
}

// MARK: - Field surround

struct FieldSurroundSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.fieldSurround
        let e = Effects.fieldSurround
        let depthPct = Double(v.depth - 200) / 750.0 * 100.0
        return EffectSection(
            title: L("section_field_surround"), enabled: v.enable, onEnabledChange: viewModel.setFieldSurroundEnabled,
            descriptionRes: "effect_desc_field_surround", icon: "hifispeaker.2"
        ) {
            LabeledSlider(
                label: L("label_field_surround_widening"), value: v.widening,
                onValueChange: { viewModel.applyPref(e.widening, $0) }, valueRange: 0...8, steps: 7,
                valueLabel: String(roundToInt(v.widening)),
                edit: SliderEdit(displayValue: Double(v.widening), displayRange: 0.0...8.0, decimals: 0) {
                    viewModel.applyPref(e.widening, Float($0).coerceIn(0, 8))
                }
            )
            LabeledSlider(
                label: L("label_field_surround_mid_image"), value: v.midImage,
                onValueChange: { viewModel.applyPref(e.midImage, $0) }, valueRange: 1...2,
                valueLabel: fmt("%.1f", Double(v.midImage)),
                edit: SliderEdit(displayValue: Double(v.midImage), displayRange: 1.0...2.0, decimals: 1) {
                    viewModel.applyPref(e.midImage, Float($0).coerceIn(1, 2))
                }
            )
            LabeledSlider(
                label: L("label_depth"), value: Float(v.depth),
                onValueChange: { viewModel.applyPref(e.depth, roundToInt($0)) }, valueRange: 200...950,
                valueLabel: "\(roundToInt(depthPct))%",
                edit: SliderEdit(displayValue: depthPct, displayRange: 0.0...100.0, decimals: 0, unit: "%") {
                    viewModel.applyPref(e.depth, roundToInt($0 / 100.0 * 750.0 + 200.0).coerceIn(200, 950))
                }
            )
        }
    }
}

// MARK: - Differential surround

struct DiffSurroundSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.diffSurround
        let e = Effects.diffSurround
        return EffectSection(
            title: L("section_diff_surround"), enabled: v.enable, onEnabledChange: viewModel.setDiffSurroundEnabled,
            descriptionRes: "effect_desc_diff_surround", icon: "airpodsmax"
        ) {
            LabeledSlider(
                label: L("label_delay"), value: v.delay,
                onValueChange: { viewModel.applyPref(e.delay, $0) }, valueRange: 1...20, steps: 18,
                valueLabel: "\(roundToInt(v.delay)) ms",
                edit: SliderEdit(displayValue: Double(v.delay), displayRange: 1.0...20.0, decimals: 0, unit: "ms") {
                    viewModel.applyPref(e.delay, Float($0).coerceIn(1, 20))
                }
            )
            LabeledSwitch(label: L("label_diff_surround_reverse"), checked: v.reverse,
                          onCheckedChange: { viewModel.applyPref(e.reverse, $0) })
            LabeledSlider(
                label: L("label_diff_surround_wet_dry_mix"), value: v.wetDryMix,
                onValueChange: { viewModel.applyPref(e.wetDryMix, $0) }, valueRange: 0...1,
                valueLabel: "\(roundToInt(v.wetDryMix * 100))%",
                edit: SliderEdit(displayValue: Double(v.wetDryMix * 100), displayRange: 0.0...100.0, decimals: 0, unit: "%") {
                    viewModel.applyPref(e.wetDryMix, Float($0 / 100).coerceIn(0, 1))
                }
            )
            LabeledSlider(
                label: L("label_diff_surround_lp_cutoff"), value: Float(v.lpCutoff),
                onValueChange: { viewModel.applyPref(e.lpCutoff, roundToInt($0)) }, valueRange: 0...20000, steps: 3999,
                valueLabel: v.lpCutoff == 0 ? L("label_off") : "\(v.lpCutoff) Hz",
                edit: SliderEdit(displayValue: Double(v.lpCutoff), displayRange: 0.0...20000.0, decimals: 0, unit: "Hz") {
                    viewModel.applyPref(e.lpCutoff, roundToInt($0).coerceIn(0, 20000))
                }
            )
        }
    }
}

// MARK: - Stereo imager

struct StereoImagerSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.stereoImager
        let e = Effects.stereoImager
        return EffectSection(
            title: L("section_stereo_imager"), enabled: v.enable, onEnabledChange: viewModel.setStereoImagerEnabled,
            descriptionRes: "effect_desc_stereo_imager", icon: "aspectratio"
        ) {
            widthSlider(L("label_stereo_imager_low_width"), v.lowWidth, e.lowWidth)
            widthSlider(L("label_stereo_imager_mid_width"), v.midWidth, e.midWidth)
            widthSlider(L("label_stereo_imager_high_width"), v.highWidth, e.highWidth)
            LabeledSlider(
                label: L("label_stereo_imager_low_crossover"), value: Float(v.lowCrossover),
                onValueChange: { viewModel.applyPref(e.lowCrossover, roundToInt($0)) }, valueRange: 80...400, steps: 63,
                valueLabel: "\(v.lowCrossover) Hz",
                edit: SliderEdit(displayValue: Double(v.lowCrossover), displayRange: 80.0...400.0, decimals: 0, unit: "Hz") {
                    viewModel.applyPref(e.lowCrossover, roundToInt($0).coerceIn(80, 400))
                }
            )
            LabeledSlider(
                label: L("label_stereo_imager_high_crossover"), value: Float(v.highCrossover),
                onValueChange: { viewModel.applyPref(e.highCrossover, roundToInt($0)) }, valueRange: 2000...8000,
                steps: 1199, valueLabel: "\(v.highCrossover) Hz",
                edit: SliderEdit(displayValue: Double(v.highCrossover), displayRange: 2000.0...8000.0, decimals: 0, unit: "Hz") {
                    viewModel.applyPref(e.highCrossover, roundToInt($0).coerceIn(2000, 8000))
                }
            )
        }
    }

    private func widthSlider(_ label: String, _ value: Float, _ pref: FloatPref) -> LabeledSlider {
        LabeledSlider(
            label: label, value: value,
            onValueChange: { viewModel.applyPref(pref, $0) }, valueRange: 0...2,
            valueLabel: "\(roundToInt(value * 100))%",
            edit: SliderEdit(displayValue: Double(value * 100), displayRange: 0.0...200.0, decimals: 0, unit: "%") {
                viewModel.applyPref(pref, Float($0 / 100).coerceIn(0, 2))
            }
        )
    }
}

// MARK: - Headphone surround

struct HeadphoneSurroundSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.headphoneSurround
        let e = Effects.headphoneSurround
        return EffectSection(
            title: L("section_headphone_surround"), enabled: v.enable,
            onEnabledChange: viewModel.setHeadphoneSurroundEnabled,
            descriptionRes: "effect_desc_headphone_surround", icon: "headphones"
        ) {
            LabeledSlider(
                label: L("label_vhe_quality"), value: Float(v.quality),
                onValueChange: { viewModel.applyPref(e.quality, roundToInt($0)) }, valueRange: 0...4, steps: 3,
                edit: SliderEdit(displayValue: Double(v.quality), displayRange: 0.0...4.0, decimals: 0) {
                    viewModel.applyPref(e.quality, roundToInt($0).coerceIn(0, 4))
                }
            )
        }
    }
}

// MARK: - Reverberation

struct ReverberationSection: VComponent {
    let state: EffectState
    let viewModel: MainViewModel

    var body: VNode {
        let v = state.reverb
        let e = Effects.reverb
        return EffectSection(
            title: L("section_reverb"), enabled: v.enable, onEnabledChange: viewModel.setReverbEnabled,
            descriptionRes: "effect_desc_reverb", icon: "circle.hexagongrid"
        ) {
            tenthSlider(L("label_reverb_room_size"), v.roomSize, e.roomSize)
            tenthSlider(L("label_width"), v.width, e.width)
            tenthSlider(L("label_reverb_dampening"), v.damp, e.damp)
            percentSlider(L("label_reverb_wet"), v.wet, e.wet)
            percentSlider(L("label_reverb_dry"), v.dry, e.dry)
        }
    }

    private func tenthSlider(_ label: String, _ value: Float, _ pref: FloatPref) -> LabeledSlider {
        LabeledSlider(
            label: label, value: value, onValueChange: { viewModel.applyPref(pref, $0) }, valueRange: 0...1,
            valueLabel: String(roundToInt(value * 10)),
            edit: SliderEdit(displayValue: Double(value * 10), displayRange: 0.0...10.0, decimals: 0) {
                viewModel.applyPref(pref, Float($0 / 10).coerceIn(0, 1))
            }
        )
    }

    private func percentSlider(_ label: String, _ value: Float, _ pref: FloatPref) -> LabeledSlider {
        LabeledSlider(
            label: label, value: value, onValueChange: { viewModel.applyPref(pref, $0) }, valueRange: 0...1,
            valueLabel: "\(roundToInt(value * 100))%",
            edit: SliderEdit(displayValue: Double(value * 100), displayRange: 0.0...100.0, decimals: 0, unit: "%") {
                viewModel.applyPref(pref, Float($0 / 100).coerceIn(0, 1))
            }
        )
    }
}
