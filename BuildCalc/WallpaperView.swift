import SwiftUI

struct WallpaperView: View {
    let system: UnitSystem
    @State private var wallWidth = ""
    @State private var height = ""
    @State private var rollWidth = ""
    @State private var rollLength = ""
    @State private var patternRepeat = ""
    @State private var waste = "10"
    @State private var halfDrop = false
    @FocusState private var focused: String?

    private var smallUnit: String { system == .metric ? "cm" : "in" }
    private var largeUnit: String { system.lengthUnit.rawValue }

    private func value(_ text: String) -> InputValue { InputValue(text: text, system: system) }

    private func small(_ text: String) -> String {
        let source = MaterialMath.normalized(text)
        if source.isEmpty || source.range(of: #"[a-z'\"]"#, options: .regularExpression) != nil { return text }
        return text + " " + smallUnit
    }

    private var computed: Result<WallpaperResult, FieldIssue>? {
        guard !wallWidth.isEmpty, !height.isEmpty, !rollWidth.isEmpty, !rollLength.isEmpty else { return nil }
        do {
            return .success(try WallpaperMath.calculate(wallWidth: value(wallWidth), height: value(height),
                                                        rollWidth: value(small(rollWidth)), rollLength: value(rollLength),
                                                        patternRepeat: patternRepeat.isEmpty || MaterialMath.number(patternRepeat) == 0 ? nil : value(small(patternRepeat)),
                                                        waste: value(waste.isEmpty ? "0" : waste), halfDrop: halfDrop))
        } catch let issue as FieldIssue { return .failure(issue) }
        catch { return .failure(FieldIssue(field: .length, reason: .invalid)) }
    }

    private func smallText(_ mm: Decimal) -> String {
        L.number(system == .metric ? mm / 10 : mm / LengthUnit.inch.factor, digits: 1)
    }

    private func largeText(_ mm: Decimal) -> String {
        L.number(mm / system.lengthUnit.factor, digits: 2)
    }

    private func presetTitle(_ roll: WallpaperRoll) -> String {
        smallText(roll.widthMM) + " " + smallUnit + " × " + largeText(roll.lengthMM) + " " + largeUnit
    }

    private func use(_ roll: WallpaperRoll) {
        rollWidth = smallText(roll.widthMM)
        rollLength = largeText(roll.lengthMM)
        focused = nil
    }

    private func isChosen(_ roll: WallpaperRoll) -> Bool {
        rollWidth == smallText(roll.widthMM) && rollLength == largeText(roll.lengthMM)
    }

    private func shareText(_ r: WallpaperResult) -> String {
        L.f("wall.share", wallWidth + " " + largeUnit, height + " " + largeUnit,
            rollWidth + " " + smallUnit + " × " + rollLength + " " + largeUnit,
            patternRepeat.isEmpty ? "0" : patternRepeat + " " + smallUnit, waste.isEmpty ? "0" : waste,
            String(r.rolls), String(r.strips), largeText(r.paperMM) + " " + largeUnit)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                input("wall.width", text: $wallWidth, id: "wall.width", unit: largeUnit)
                input("wall.height", text: $height, id: "wall.height", unit: largeUnit)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L.t("wall.preset")).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(Array(WallpaperMath.presets(system).enumerated()), id: \.offset) { index, roll in
                            chip(presetTitle(roll), on: isChosen(roll), id: "wall.preset.\(index)") { use(roll) }
                        }
                    }
                }.scrollIndicators(.hidden)
            }.modifier(PanelStyle())
            HStack(alignment: .top, spacing: 8) {
                input("wall.rollWidth", text: $rollWidth, id: "wall.rollWidth", unit: smallUnit)
                input("wall.rollLength", text: $rollLength, id: "wall.rollLength", unit: largeUnit)
            }
            HStack(alignment: .top, spacing: 8) {
                input("wall.repeat", text: $patternRepeat, id: "wall.repeat", unit: smallUnit)
                input("field.waste", text: $waste, id: "wall.waste", unit: "%")
            }
            if !patternRepeat.isEmpty && MaterialMath.number(patternRepeat) != 0 {
                Toggle(L.t("wall.halfDrop"), isOn: $halfDrop).font(.subheadline).tint(Palette.green)
                    .accessibilityIdentifier("wall.halfDrop").modifier(PanelStyle())
            }
            switch computed {
            case .success(let r):
                VStack(alignment: .leading, spacing: 6) {
                    Text(L.t("wall.need")).font(.subheadline.bold())
                    Text(L.f("wall.rolls", String(r.rolls))).font(.title2.bold().monospacedDigit())
                        .foregroundStyle(Palette.green).accessibilityIdentifier("wall.result.rolls")
                    Text(L.f("wall.strips", String(r.strips), String(r.perRoll), smallText(r.dropMM) + " " + smallUnit))
                        .font(.subheadline.monospacedDigit()).accessibilityIdentifier("wall.result.strips")
                    Text(L.f("wall.paper", largeText(r.paperMM) + " " + largeUnit)).font(.subheadline.monospacedDigit())
                        .accessibilityIdentifier("wall.result.paper")
                    Text(L.f("yard.area", L.area(r.wallAreaMM2, system))).font(.subheadline).foregroundStyle(Palette.muted)
                    Text(L.t("wall.note")).font(.footnote).foregroundStyle(Palette.muted)
                    ShareLink(item: shareText(r)) { Label(L.t("action.share"), systemImage: "square.and.arrow.up") }
                        .buttonStyle(PrimaryStyle()).accessibilityIdentifier("wall.share")
                }.modifier(PanelStyle())
            case .failure:
                Text(L.t("error.invalid")).font(.footnote).foregroundStyle(.red).accessibilityIdentifier("wall.error")
            case nil:
                Text(L.t("wall.hint")).font(.footnote).foregroundStyle(Palette.muted)
            }
        }
        .onChange(of: system) { _, _ in rollWidth = ""; rollLength = "" }
    }

    private func chip(_ title: String, on: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.bold().monospacedDigit()).lineLimit(1)
                .padding(.horizontal, 12).frame(minHeight: 40)
                .foregroundStyle(on ? Palette.white : Palette.green)
                .background(on ? Palette.green : Palette.tint, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain).accessibilityIdentifier(id)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func input(_ title: String, text: Binding<String>, id: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.t(title)).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted).lineLimit(2)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                TextField("", text: text)
                    .font(.body.monospacedDigit().weight(.semibold))
                    .keyboardType(system == .imperial && id != "wall.waste" ? .numbersAndPunctuation : .decimalPad)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($focused, equals: id)
                    .accessibilityLabel(L.t(title)).accessibilityIdentifier(id)
                Text(unit).font(.caption2).foregroundStyle(Palette.muted)
            }
        }.modifier(PanelStyle())
    }
}
