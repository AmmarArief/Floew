import SwiftUI
import FloewCore

struct LayoutEditorView: View {
    @EnvironmentObject var settingsVM: SettingsStoreViewModel
    @Binding var draft: CustomLayout
    var onSubmitName: () -> Void = {}

    private var lang: AppLanguage { settingsVM.language }

    var body: some View {
        SettingsScrollPage {
            // MARK: Layout Settings Card
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Layout Settings", id: "Pengaturan Layout"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            Text(lang.t("Name", id: "Nama"))
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 110, alignment: .leading)
                            TextField(lang.t("Layout name", id: "Nama layout"), text: $draft.name)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit(onSubmitName)
                        }

                        SettingsDivider()

                        HStack(spacing: 12) {
                            Text(lang.t("Template", id: "Templat"))
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 110, alignment: .leading)
                            Picker("", selection: $draft.template) {
                                ForEach(LayoutTemplate.allCases, id: \.self) { tpl in
                                    Text(displayName(tpl)).tag(tpl)
                                }
                            }
                            .labelsHidden()
                            .onChange(of: draft.template) { _, newTpl in
                                draft.slotProportions = newTpl.defaultProportions
                            }
                            Spacer()
                        }

                        if draft.template.expectedProportionsCount > 0 {
                            SettingsDivider()

                            VStack(spacing: 12) {
                                ForEach(0..<draft.template.expectedProportionsCount, id: \.self) { i in
                                    HStack(spacing: 12) {
                                        Text(sliderLabel(template: draft.template, index: i))
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 110, alignment: .leading)
                                        Slider(value: Binding(
                                            get: {
                                                draft.slotProportions.indices.contains(i)
                                                    ? draft.slotProportions[i]
                                                    : draft.template.defaultProportions[i]
                                            },
                                            set: { newVal in
                                                while draft.slotProportions.count <= i {
                                                    draft.slotProportions.append(0.5)
                                                }
                                                draft.slotProportions[i] = newVal
                                            }
                                        ), in: 0.1...0.9)
                                        .tint(SettingsTheme.accentBlue)
                                        Text(String(format: "%.0f%%", (draft.slotProportions.indices.contains(i) ? draft.slotProportions[i] : 0) * 100))
                                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                            .frame(width: 44, alignment: .trailing)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // MARK: Preview Card
            screenPreviewCard
        }
    }

    private var screenPreviewCard: some View {
        let slots = draft.template.slots(proportions: draft.slotProportions)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SettingsSectionHeading(lang.t("Screen Preview", id: "Pratinjau Layar"))
                Spacer()
                Text("\(slots.count) \(lang.t(slots.count == 1 ? "slot" : "slots", id: "slot"))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            SettingsCard(padding: 14) {
                GeometryReader { geo in
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
                            )

                        ForEach(Array(slots.enumerated()), id: \.offset) { idx, slot in
                            slotPreviewTile(index: idx, slot: slot, containerSize: geo.size)
                        }
                    }
                }
                .frame(height: 250)
            }
        }
    }

    private func slotPreviewTile(index: Int, slot: Slot, containerSize: CGSize) -> some View {
        let r = slot.rect
        let tileWidth = max(0, containerSize.width * r.width - 8)
        let tileHeight = max(0, containerSize.height * r.height - 8)
        let centerX = containerSize.width * (r.minX + r.width / 2)
        let centerY = containerSize.height * (r.minY + r.height / 2)
        let label = "\(index + 1)"

        return RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(SettingsTheme.accentBlue.opacity(0.16))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(SettingsTheme.accentBlue.opacity(0.85), lineWidth: 1.5)
            )
            .overlay(
                Text(label)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary.opacity(0.75))
            )
            .frame(width: tileWidth, height: tileHeight)
            .position(x: centerX, y: centerY)
    }

    private func displayName(_ tpl: LayoutTemplate) -> String {
        switch tpl {
        case .single:        return String(localized: "layouts.template.single")
        case .twoCol:        return String(localized: "layouts.template.two_col")
        case .threeCol:      return String(localized: "layouts.template.three_col")
        case .twoRow:        return String(localized: "layouts.template.two_row")
        case .threeRow:      return String(localized: "layouts.template.three_row")
        case .grid2x2:       return String(localized: "layouts.template.grid_2x2")
        case .grid3x2:       return String(localized: "layouts.template.grid_3x2")
        case .lShapeLeft:    return String(localized: "layouts.template.l_left")
        case .lShapeRight:   return String(localized: "layouts.template.l_right")
        case .lShapeTop:     return String(localized: "layouts.template.l_top")
        case .lShapeBottom:  return String(localized: "layouts.template.l_bottom")
        }
    }

    private func sliderLabel(template: LayoutTemplate, index: Int) -> String {
        switch template {
        case .twoCol, .threeCol:                return String(format: String(localized: "layouts.slider.column_divider"), index + 1)
        case .twoRow, .threeRow:                return String(format: String(localized: "layouts.slider.row_divider"), index + 1)
        case .grid2x2:                          return index == 0 ? String(localized: "layouts.slider.column_split") : String(localized: "layouts.slider.row_split")
        case .grid3x2:                          return index < 2 ? String(format: String(localized: "layouts.slider.column_divider"), index + 1) : String(localized: "layouts.slider.row_split")
        case .lShapeLeft, .lShapeRight:         return index == 0 ? String(localized: "layouts.slider.main_width") : String(localized: "layouts.slider.stack_split")
        case .lShapeTop, .lShapeBottom:         return index == 0 ? String(localized: "layouts.slider.main_height") : String(localized: "layouts.slider.pair_split")
        case .single:                           return ""
        }
    }
}
