import SwiftUI

struct ConcreteView: View {
    let system: UnitSystem
    @State private var kind: YardMaterial = .concrete
    @State private var length = ""
    @State private var width = ""
    @State private var thickness = ""
    @State private var waste = "5"
    @State private var paverLength = ""
    @State private var paverWidth = ""
    @State private var bag: ConcreteBag?
    @State private var bulk: BulkBag?
    @FocusState private var focused: String?

    private enum Outcome { case volume(ConcreteResult, String), pavers(PaverResult) }

    private var bags: [ConcreteBag] { ConcreteBag.allCases.filter { $0.system == system } }
    private var chosenBag: ConcreteBag { bag.flatMap { bags.contains($0) ? $0 : nil } ?? (system == .metric ? .kg25 : .lb80) }
    private var bulkBags: [BulkBag] { kind.bags(system) }
    private var chosenBulk: BulkBag? { bulk.flatMap { bulkBags.contains($0) ? $0 : nil } ?? bulkBags.first }

    private func value(_ text: String) -> InputValue { InputValue(text: text, system: system) }

    private func small(_ text: String) -> String {
        let source = MaterialMath.normalized(text)
        if source.range(of: #"[a-z'\"]"#, options: .regularExpression) != nil { return text }
        return text + (system == .metric ? " cm" : " in")
    }

    private var wasteValue: InputValue { value(waste.isEmpty ? "0" : waste) }

    private var computed: Result<Outcome, FieldIssue>? {
        guard !length.isEmpty, !width.isEmpty else { return nil }
        do {
            switch kind {
            case .pavers:
                guard !paverLength.isEmpty, !paverWidth.isEmpty else { return nil }
                return .success(.pavers(try YardMath.pavers(length: value(length), width: value(width),
                                                            paverLength: value(small(paverLength)),
                                                            paverWidth: value(small(paverWidth)), waste: wasteValue)))
            case .concrete:
                guard !thickness.isEmpty else { return nil }
                return .success(.volume(try ConcreteMath.calculate(length: value(length), width: value(width),
                                                                    thickness: value(small(thickness)),
                                                                    waste: wasteValue, bag: chosenBag), bagTitle(chosenBag)))
            default:
                guard !thickness.isEmpty, let chosen = chosenBulk else { return nil }
                return .success(.volume(try YardMath.bags(length: value(length), width: value(width),
                                                          depth: value(small(thickness)), waste: wasteValue,
                                                          bag: chosen), chosen.title))
            }
        } catch let issue as FieldIssue { return .failure(issue) }
        catch { return .failure(FieldIssue(field: .length, reason: .invalid)) }
    }

    private func bagTitle(_ option: ConcreteBag) -> String {
        switch option {
        case .lb40: return "40 lb"
        case .lb60: return "60 lb"
        case .lb80: return "80 lb"
        case .kg25: return "25 kg"
        case .kg40: return "40 kg"
        }
    }

    private func volumeText(_ r: ConcreteResult) -> String {
        system == .metric ? L.f("value.unit", L.number(r.cubicMeters, digits: 3), "m³")
            : L.f("value.unit", L.number(r.cubicYards, digits: 2), "yd³") + "  (" + L.f("value.unit", L.number(r.cubicFeet, digits: 1), "ft³") + ")"
    }

    private func areaText(_ r: PaverResult) -> String {
        L.f("value.unit", L.number(r.areaMM2 / system.areaFactor, digits: 1), system.areaSymbol)
    }

    private var materialName: String { kind == .concrete ? L.t("mode.concrete") : L.t("yard." + kind.rawValue) }

    private func shareText(_ outcome: Outcome) -> String {
        let loss = waste.isEmpty ? "0" : waste
        switch outcome {
        case .volume(let r, let title) where kind == .concrete:
            return L.f("concrete.share", length, width, thickness, loss, volumeText(r), String(r.bags), title)
        case .volume(let r, let title):
            return L.f("yard.share", materialName, length, width, thickness, loss, volumeText(r), String(r.bags), title)
        case .pavers(let r):
            return L.f("yard.paverShare", length, width, paverLength, paverWidth, loss, String(r.count), areaText(r))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(YardMaterial.allCases, id: \.self) { option in
                        chip(option == .concrete ? L.t("mode.concrete") : L.t("yard." + option.rawValue),
                             on: kind == option, id: "yard." + option.rawValue) { kind = option; focused = nil }
                    }
                }
            }
            .scrollIndicators(.hidden)
            HStack(alignment: .top, spacing: 8) {
                input("field.length", text: $length, id: "concrete.length", unit: system.lengthUnit.rawValue)
                input("field.width", text: $width, id: "concrete.width", unit: system.lengthUnit.rawValue)
            }
            if kind == .pavers {
                HStack(alignment: .top, spacing: 8) {
                    input("yard.paverLength", text: $paverLength, id: "yard.paverLength", unit: system == .metric ? "cm" : "in")
                    input("yard.paverWidth", text: $paverWidth, id: "yard.paverWidth", unit: system == .metric ? "cm" : "in")
                }
                input("field.waste", text: $waste, id: "concrete.waste", unit: "%")
            } else {
                HStack(alignment: .top, spacing: 8) {
                    input("concrete.thickness", text: $thickness, id: "concrete.thickness", unit: system == .metric ? "cm" : "in")
                    input("field.waste", text: $waste, id: "concrete.waste", unit: "%")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(L.t(kind == .concrete ? "concrete.bag" : "yard.bag")).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                    HStack(spacing: 6) {
                        if kind == .concrete {
                            ForEach(bags, id: \.self) { option in
                                chip(bagTitle(option), on: chosenBag == option, id: "concrete.bag." + option.rawValue, fill: true) { bag = option }
                            }
                        } else {
                            ForEach(bulkBags, id: \.self) { option in
                                chip(option.title, on: chosenBulk == option, id: "yard.bag." + option.title, fill: true) { bulk = option }
                            }
                        }
                    }
                }.modifier(PanelStyle())
            }
            switch computed {
            case .success(let outcome):
                VStack(alignment: .leading, spacing: 6) {
                    switch outcome {
                    case .volume(let r, let title):
                        Text(kind == .concrete ? L.t("concrete.volume") : L.f("yard.needed", materialName)).font(.subheadline.bold())
                        Text(volumeText(r)).font(.title2.bold().monospacedDigit()).accessibilityIdentifier("concrete.result.volume")
                        Text(L.f("concrete.bags", String(r.bags), title)).font(.title3.bold())
                            .foregroundStyle(Palette.green).accessibilityIdentifier("concrete.result.bags")
                    case .pavers(let r):
                        Text(L.f("yard.paverCount", String(r.count))).font(.title2.bold().monospacedDigit())
                            .foregroundStyle(Palette.green).accessibilityIdentifier("yard.result.pavers")
                        Text(L.f("yard.area", areaText(r))).font(.subheadline).foregroundStyle(Palette.muted)
                    }
                    Text(L.t(kind == .concrete ? "concrete.note" : "yard.note")).font(.footnote).foregroundStyle(Palette.muted)
                    ShareLink(item: shareText(outcome)) { Label(L.t("action.share"), systemImage: "square.and.arrow.up") }
                        .buttonStyle(PrimaryStyle()).accessibilityIdentifier("concrete.share")
                }.modifier(PanelStyle())
            case .failure:
                Text(L.t("error.invalid")).font(.footnote).foregroundStyle(.red).accessibilityIdentifier("concrete.error")
            case nil:
                Text(L.t(kind == .pavers ? "yard.paverHint" : "concrete.hint")).font(.footnote).foregroundStyle(Palette.muted)
            }
        }
        .onChange(of: system) { _, _ in bag = nil; bulk = nil }
    }

    private func chip(_ title: String, on: Bool, id: String, fill: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.bold()).lineLimit(1)
                .padding(.horizontal, fill ? 0 : 12)
                .frame(maxWidth: fill ? .infinity : nil, minHeight: 40)
                .foregroundStyle(on ? Palette.white : Palette.green)
                .background(on ? Palette.green : Palette.tint, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain).accessibilityIdentifier(id)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func input(_ title: String, text: Binding<String>, id: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.t(title)).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                TextField("", text: text)
                    .font(.body.monospacedDigit().weight(.semibold))
                    .keyboardType(system == .imperial && id != "concrete.waste" ? .numbersAndPunctuation : .decimalPad)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($focused, equals: id)
                    .accessibilityLabel(L.t(title)).accessibilityIdentifier(id)
                Text(unit).font(.caption2).foregroundStyle(Palette.muted)
            }
        }.modifier(PanelStyle())
    }
}
