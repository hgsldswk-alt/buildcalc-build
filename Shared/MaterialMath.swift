import Foundation

enum UnitSystem: String, Codable, CaseIterable, Sendable {
    case metric, imperial
    var lengthUnit: LengthUnit { self == .metric ? .m : .ft }
    var areaFactor: Decimal { self == .metric ? 1_000_000 : Exact.decimal("92903.04") }
    var areaSymbol: String { self == .metric ? "m²" : "ft²" }
}

enum LengthUnit: String, Sendable {
    case m, cm, mm, ft, inch = "in"
    var factor: Decimal {
        switch self {
        case .m: return 1000
        case .cm: return 10
        case .mm: return 1
        case .ft: return Exact.decimal("304.8")
        case .inch: return Exact.decimal("25.4")
        }
    }
}

enum VolumeUnit: String, Codable, CaseIterable, Sendable {
    case liter, gallon
    var factor: Decimal { self == .liter ? 1 : Exact.decimal("3.785411784") }
}

enum Material: String, Codable, CaseIterable, Sendable {
    case floor, panel, paint
    var defaultWaste: String { self == .floor ? "8" : "10" }
}

enum Field: String, Codable, Hashable, Sendable {
    case length, width, coverage, waste, coats, capacity, conversion
}

struct InputValue: Codable, Equatable, Sendable {
    var text = ""
    var system: UnitSystem = .metric
    var volume: VolumeUnit = .liter
}

struct MaterialInput: Codable, Equatable, Sendable {
    var material: Material
    var length: InputValue
    var width: InputValue
    var coverage: InputValue
    var waste: InputValue
    var coats: InputValue?
    var capacity: InputValue?
}

struct MaterialResult: Codable, Equatable, Sendable {
    var lengthMM: Decimal
    var widthMM: Decimal
    var net: Decimal
    var required: Decimal
    var coverageMM2: Decimal
    var rateVolumeLiters: Decimal
    var bucketLiters: Decimal
    var waste: Decimal
    var coats: Int
    var quantity: Int

    var packageCoverage: Decimal { coverageMM2 * bucketLiters / rateVolumeLiters }
    var ratio: Decimal { required * rateVolumeLiters / (coverageMM2 * bucketLiters) }
}

struct FieldIssue: Error, Equatable {
    enum Reason: String { case missing, invalid, range }
    var field: Field
    var reason: Reason
}

enum Exact {
    static let locale = Locale(identifier: "en_US_POSIX")
    static func decimal(_ token: String) -> Decimal { Decimal(string: token, locale: locale)! }
}

enum MaterialMath {
    static let version = 1
    static let maxQuantity = 1_000_000_000

    static func normalized(_ text: String) -> String {
        (text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text)
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "′", with: "'")
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "″", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "⁄", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func number(_ text: String) -> Decimal? {
        guard text.utf8.count <= 64, !text.contains(where: \.isNewline) else { return nil }
        let source = normalized(text)
        guard source.range(of: #"\A(?:[0-9]{1,10}(?:\.[0-9]{0,12})?|\.[0-9]{1,12})\z"#,
                           options: .regularExpression) != nil else { return nil }
        return Decimal(string: source, locale: Exact.locale)
    }

    private static func match(_ pattern: String, _ source: String) -> [String]? {
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let result = expression.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) else { return nil }
        return (1..<result.numberOfRanges).map { index in
            Range(result.range(at: index), in: source).map { String(source[$0]) } ?? ""
        }
    }

    private static func inches(_ source: String) -> Decimal? {
        if let parsed = number(source) { return parsed }
        guard let parts = match(#"\A(?:([0-9]{1,7})[ -]+)?([0-9]{1,2})\s*/\s*(2|4|8|16|32|64)\z"#, source),
              let numerator = Int(parts[1]), let denominator = Int(parts[2]), numerator < denominator else { return nil }
        return Decimal(Int(parts[0]) ?? 0) + Decimal(numerator) / Decimal(denominator)
    }

    static func length(_ input: InputValue, field: Field) throws -> Decimal {
        guard input.text.utf8.count <= 64, !input.text.contains(where: \.isNewline) else {
            throw FieldIssue(field: field, reason: .invalid)
        }
        let source = normalized(input.text)
        guard !source.isEmpty else { throw FieldIssue(field: field, reason: .missing) }
        let value: Decimal?
        if let parts = match(#"\A(.+?)\s*(?:ft|')\s*(.+?)\s*(?:in|\")?\z"#, source),
           let feet = number(parts[0]), let inch = inches(parts[1]), inch < 12 {
            value = feet * LengthUnit.ft.factor + inch * LengthUnit.inch.factor
        } else if let parts = match(#"\A(.+?)\s*(mm|cm|m|ft|in|'|\")\z"#, source) {
            let unit: LengthUnit? = parts[1] == "'" ? .ft : parts[1] == "\"" ? .inch : LengthUnit(rawValue: parts[1])
            value = unit.flatMap { kind in
                (kind == .inch ? inches(parts[0]) : number(parts[0])).map { $0 * kind.factor }
            }
        } else if source.contains("/"), input.system == .imperial {
            value = inches(source).map { $0 * LengthUnit.inch.factor }
        } else {
            value = number(source).map { $0 * input.system.lengthUnit.factor }
        }
        guard let value else { throw FieldIssue(field: field, reason: .invalid) }
        guard value > 0, value <= 100_000 else { throw FieldIssue(field: field, reason: .range) }
        return value
    }

    static func spec(_ input: InputValue?, field: Field, max maximum: Decimal = 1_000_000, zero: Bool = false) throws -> Decimal {
        guard let input, !input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw FieldIssue(field: field, reason: .missing)
        }
        guard let value = number(input.text) else { throw FieldIssue(field: field, reason: .invalid) }
        guard (zero ? value >= 0 : value > 0), value <= maximum else { throw FieldIssue(field: field, reason: .range) }
        return value
    }

    private static func product(_ left: Decimal, _ right: Decimal, field: Field) throws -> Decimal {
        var first = left, second = right, result = Decimal()
        guard NSDecimalMultiply(&result, &first, &second, .plain) == .noError else {
            throw FieldIssue(field: field, reason: .range)
        }
        return result
    }

    static func calculate(_ input: MaterialInput) throws -> MaterialResult {
        let lengthMM = try length(input.length, field: .length)
        let widthMM = try length(input.width, field: .width)
        let coverage = try spec(input.coverage, field: .coverage) * input.coverage.system.areaFactor
        let waste = try spec(input.waste, field: .waste, max: 100, zero: true)
        let paint = input.material == .paint
        let coats = paint ? try spec(input.coats, field: .coats, max: 10) : 1
        let coatCount = NSDecimalNumber(decimal: coats).intValue
        guard coatCount > 0, Decimal(coatCount) == coats else { throw FieldIssue(field: .coats, reason: .range) }
        let rate = paint ? input.coverage.volume.factor : 1
        let capacity = paint ? try spec(input.capacity, field: .capacity) * (input.capacity?.volume.factor ?? 1) : 1
        let net = try product(lengthMM, widthMM, field: .width)
        var multiplier = Decimal(), whole = Decimal(1), fraction = waste / 100
        guard NSDecimalAdd(&multiplier, &whole, &fraction, .plain) == .noError else {
            throw FieldIssue(field: .waste, reason: .range)
        }
        let required = try product(product(net, coats, field: .coats), multiplier, field: .waste)
        let commonVolume = rate == (input.capacity?.volume.factor ?? 1)
        let comparisonRate = commonVolume ? 1 : rate
        let comparisonCapacity = commonVolume && paint ? try spec(input.capacity, field: .capacity) : capacity
        let numerator = try product(required, comparisonRate, field: .coverage)
        let denominator = try product(coverage, comparisonCapacity, field: paint ? .capacity : .coverage)
        var lower = 1, upper = maxQuantity
        while lower < upper {
            let midpoint = lower + (upper - lower) / 2
            if try meetsDemand(midpoint, denominator: denominator, numerator: numerator) { upper = midpoint }
            else { lower = midpoint + 1 }
        }
        guard try meetsDemand(lower, denominator: denominator, numerator: numerator) else {
            throw FieldIssue(field: .coverage, reason: .range)
        }
        return MaterialResult(lengthMM: lengthMM, widthMM: widthMM, net: net, required: required,
                              coverageMM2: coverage, rateVolumeLiters: rate, bucketLiters: capacity,
                              waste: waste, coats: coatCount, quantity: lower)
    }

    private static func meetsDemand(_ quantity: Int, denominator: Decimal, numerator: Decimal) throws -> Bool {
        var count = Decimal(quantity), coverage = denominator, total = Decimal()
        let status = NSDecimalMultiply(&total, &count, &coverage, .down)
        if status == .noError || (status == .lossOfPrecision && total >= numerator) { return total >= numerator }
        if status == .lossOfPrecision {
            var ceiling = Decimal()
            _ = NSDecimalMultiply(&ceiling, &count, &coverage, .up)
            if ceiling <= numerator { return false }
        }
        throw FieldIssue(field: .coverage, reason: .range)
    }
}

enum ConcreteBag: String, Codable, CaseIterable, Sendable {
    case lb40, lb60, lb80, kg25, kg40
    var system: UnitSystem { self == .kg25 || self == .kg40 ? .metric : .imperial }
    var yieldMM3: Decimal {
        let ft3 = Exact.decimal("28316846.592")
        switch self {
        case .lb40: return Exact.decimal("0.30") * ft3
        case .lb60: return Exact.decimal("0.45") * ft3
        case .lb80: return Exact.decimal("0.60") * ft3
        case .kg25: return Exact.decimal("10800000")
        case .kg40: return Exact.decimal("17300000")
        }
    }
}

struct ConcreteResult: Equatable, Sendable {
    var volumeMM3: Decimal
    var bags: Int
    var cubicFeet: Decimal { volumeMM3 / Exact.decimal("28316846.592") }
    var cubicYards: Decimal { cubicFeet / 27 }
    var cubicMeters: Decimal { volumeMM3 / 1_000_000_000 }
}

enum ConcreteMath {
    static func calculate(length: InputValue, width: InputValue, thickness: InputValue, waste: InputValue,
                          bag: ConcreteBag) throws -> ConcreteResult {
        let l = try MaterialMath.length(length, field: .length)
        let w = try MaterialMath.length(width, field: .width)
        let t = try MaterialMath.length(thickness, field: .coverage)
        let loss = try MaterialMath.spec(waste, field: .waste, max: 100, zero: true)
        let volume = l * w * t * (1 + loss / 100)
        var ratio = volume / bag.yieldMM3, rounded = Decimal()
        NSDecimalRound(&rounded, &ratio, 0, .up)
        let bags = NSDecimalNumber(decimal: rounded).intValue
        guard bags > 0, bags <= MaterialMath.maxQuantity else { throw FieldIssue(field: .capacity, reason: .range) }
        return ConcreteResult(volumeMM3: volume, bags: bags)
    }
}

enum YardMaterial: String, CaseIterable, Sendable {
    case concrete, mulch, gravel, topsoil, sand, pavers
}

struct BulkBag: Hashable, Sendable {
    let title: String
    let volumeMM3: Decimal
}

extension YardMaterial {
    func bags(_ system: UnitSystem) -> [BulkBag] {
        let ft3 = Exact.decimal("28316846.592")
        func cf(_ text: String) -> BulkBag { BulkBag(title: text + " cu ft", volumeMM3: Exact.decimal(text) * ft3) }
        func lt(_ n: Int) -> BulkBag { BulkBag(title: "\(n) L", volumeMM3: Decimal(n) * 1_000_000) }
        let metric = system == .metric
        switch self {
        case .mulch: return metric ? [lt(50), lt(70)] : [cf("2"), cf("3")]
        case .gravel, .sand: return metric ? [lt(20), lt(25)] : [cf("0.5")]
        case .topsoil: return metric ? [lt(40), lt(50)] : [cf("0.75"), cf("1")]
        case .concrete, .pavers: return []
        }
    }
}

struct PaverResult: Equatable, Sendable {
    var areaMM2: Decimal
    var count: Int
}

enum YardMath {
    static func volume(length: InputValue, width: InputValue, depth: InputValue, waste: InputValue) throws -> Decimal {
        let l = try MaterialMath.length(length, field: .length)
        let w = try MaterialMath.length(width, field: .width)
        let t = try MaterialMath.length(depth, field: .coverage)
        let loss = try MaterialMath.spec(waste, field: .waste, max: 100, zero: true)
        return l * w * t * (1 + loss / 100)
    }

    static func roundUp(_ value: Decimal) throws -> Int {
        var ratio = value, rounded = Decimal()
        NSDecimalRound(&rounded, &ratio, 0, .up)
        let count = NSDecimalNumber(decimal: rounded).intValue
        guard count > 0, count <= MaterialMath.maxQuantity else { throw FieldIssue(field: .capacity, reason: .range) }
        return count
    }

    static func bags(length: InputValue, width: InputValue, depth: InputValue, waste: InputValue,
                     bag: BulkBag) throws -> ConcreteResult {
        let volume = try Self.volume(length: length, width: width, depth: depth, waste: waste)
        return ConcreteResult(volumeMM3: volume, bags: try roundUp(volume / bag.volumeMM3))
    }

    static func pavers(length: InputValue, width: InputValue, paverLength: InputValue, paverWidth: InputValue,
                       waste: InputValue) throws -> PaverResult {
        let l = try MaterialMath.length(length, field: .length)
        let w = try MaterialMath.length(width, field: .width)
        let pl = try MaterialMath.length(paverLength, field: .coverage)
        let pw = try MaterialMath.length(paverWidth, field: .coverage)
        let loss = try MaterialMath.spec(waste, field: .waste, max: 100, zero: true)
        guard pl > 0, pw > 0 else { throw FieldIssue(field: .coverage, reason: .range) }
        let area = l * w
        return PaverResult(areaMM2: area, count: try roundUp(area / (pl * pw) * (1 + loss / 100)))
    }
}

enum Tsubo {
    static func value(_ mm2: Decimal) -> Decimal { mm2 / 1_000_000 * 121 / 400 }
}

struct WallpaperRoll: Hashable, Sendable {
    let widthMM: Decimal
    let lengthMM: Decimal
}

struct WallpaperResult: Equatable, Sendable {
    var dropMM: Decimal
    var strips: Int
    var perRoll: Int
    var rolls: Int
    var paperMM: Decimal
    var wallAreaMM2: Decimal
}

enum WallpaperMath {
    static func presets(_ system: UnitSystem) -> [WallpaperRoll] {
        let inch = LengthUnit.inch.factor, foot = LengthUnit.ft.factor
        if system == .imperial {
            return [WallpaperRoll(widthMM: Exact.decimal("20.5") * inch, lengthMM: 33 * foot),
                    WallpaperRoll(widthMM: 27 * inch, lengthMM: 27 * foot)]
        }
        return [WallpaperRoll(widthMM: 530, lengthMM: 10_050), WallpaperRoll(widthMM: 700, lengthMM: 10_050),
                WallpaperRoll(widthMM: 1_060, lengthMM: 15_600), WallpaperRoll(widthMM: 930, lengthMM: 17_750),
                WallpaperRoll(widthMM: 920, lengthMM: 50_000)]
    }

    static func trim(_ system: UnitSystem) -> Decimal { system == .metric ? 100 : 4 * LengthUnit.inch.factor }

    static func calculate(wallWidth: InputValue, height: InputValue, rollWidth: InputValue, rollLength: InputValue,
                          patternRepeat: InputValue?, waste: InputValue, halfDrop: Bool = false) throws -> WallpaperResult {
        let total = try MaterialMath.length(wallWidth, field: .length)
        let tall = try MaterialMath.length(height, field: .width)
        let width = try MaterialMath.length(rollWidth, field: .coverage)
        let roll = try MaterialMath.length(rollLength, field: .capacity)
        let loss = try MaterialMath.spec(waste, field: .waste, max: 100, zero: true)
        var repeatMM = Decimal()
        if let patternRepeat, !patternRepeat.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           MaterialMath.number(patternRepeat.text) != 0 {
            repeatMM = try MaterialMath.length(patternRepeat, field: .conversion)
        }
        var drop = tall + trim(wallWidth.system)
        if repeatMM > 0 {
            drop = Decimal(try YardMath.roundUp(drop / repeatMM)) * repeatMM
            if halfDrop { drop += repeatMM / 2 }
        }
        var ratio = roll / drop, whole = Decimal()
        NSDecimalRound(&whole, &ratio, 0, .down)
        let perRoll = NSDecimalNumber(decimal: whole).intValue
        guard perRoll > 0 else { throw FieldIssue(field: .capacity, reason: .range) }
        let bare = try YardMath.roundUp(total / width)
        let strips = try YardMath.roundUp(Decimal(bare) * (1 + loss / 100))
        let rolls = try YardMath.roundUp(Decimal(strips) / Decimal(perRoll))
        return WallpaperResult(dropMM: drop, strips: strips, perRoll: perRoll, rolls: rolls,
                               paperMM: Decimal(strips) * drop, wallAreaMM2: total * tall)
    }
}
