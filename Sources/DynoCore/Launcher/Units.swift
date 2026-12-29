import Foundation

struct MeasureUnit: Sendable {
    enum Kind: Sendable { case length, mass, temperature, area, volume, speed, time, data, energy, power, pressure, angle, frequency }
    let kind: Kind
    let symbol: String
    /// value in base units = value × factor + offset
    let factor: Double
    var offset = 0.0

    static func named(_ name: String) -> MeasureUnit? {
        let name = name.trimmingCharacters(in: .whitespaces)
        // Upper and lower case differ only for a few symbols, such as Mb and MB. Try the exact spelling first.
        return exact[name] ?? table[name.lowercased().replacingOccurrences(of: "²", with: "2").replacingOccurrences(of: "³", with: "3").replacingOccurrences(of: "°", with: "")]
    }
    func convert(_ value: Double, to other: MeasureUnit) -> Double? {
        guard kind == other.kind else { return nil }
        return (value * factor + offset - other.offset) / other.factor
    }
    /// The unit people most often want when they type only one.
    var counterpart: MeasureUnit? { Self.counterparts[symbol].flatMap { Self.table[$0] } }

    private static let exact: [String: MeasureUnit] = [
        "Mb": .init(kind: .data, symbol: "Mbit", factor: 125_000), "Gb": .init(kind: .data, symbol: "Gbit", factor: 125_000_000), "Kb": .init(kind: .data, symbol: "kbit", factor: 125)
    ]
    private static let counterparts = [
        "km": "mi", "mi": "km", "m": "ft", "ft": "m", "cm": "in", "in": "cm", "yd": "m", "kg": "lb", "lb": "kg", "g": "oz", "oz": "g",
        "°C": "f", "°F": "c", "L": "gal", "gal": "l", "mL": "floz", "fl oz": "ml", "km/h": "mph", "mph": "km/h", "m²": "sqft", "ft²": "m2", "ha": "acre", "acre": "ha"
    ]
    private static let table: [String: MeasureUnit] = {
        var table: [String: MeasureUnit] = [:]
        func add(_ kind: Kind, _ symbol: String, _ factor: Double, _ names: String, offset: Double = 0) {
            let unit = MeasureUnit(kind: kind, symbol: symbol, factor: factor, offset: offset)
            table[symbol.lowercased().replacingOccurrences(of: "²", with: "2").replacingOccurrences(of: "³", with: "3").replacingOccurrences(of: "°", with: "")] = unit
            for name in names.split(separator: ",") { table[name.trimmingCharacters(in: .whitespaces)] = unit }
        }
        add(.length, "nm", 1e-9, "nanometer, nanometers, nanometre, nanometres")
        add(.length, "µm", 1e-6, "um, micron, microns, micrometer, micrometers, micrometre, micrometres")
        add(.length, "mm", 0.001, "millimeter, millimeters, millimetre, millimetres")
        add(.length, "cm", 0.01, "centimeter, centimeters, centimetre, centimetres")
        add(.length, "m", 1, "meter, meters, metre, metres")
        add(.length, "km", 1000, "kilometer, kilometers, kilometre, kilometres, kms")
        add(.length, "in", 0.0254, "inch, inches, \"")
        add(.length, "ft", 0.3048, "foot, feet, '")
        add(.length, "yd", 0.9144, "yard, yards, yds")
        add(.length, "mi", 1609.344, "mile, miles")
        add(.length, "nmi", 1852, "nautical mile, nautical miles")
        add(.length, "mil", 0.0000254, "mils, thou")
        add(.length, "ly", 9_460_730_472_580_800, "light year, light years, lightyear, lightyears")
        add(.mass, "µg", 1e-9, "ug, microgram, micrograms")
        add(.mass, "mg", 1e-6, "milligram, milligrams")
        add(.mass, "g", 0.001, "gram, grams, gm")
        add(.mass, "kg", 1, "kilogram, kilograms, kilo, kilos, kgs")
        add(.mass, "t", 1000, "tonne, tonnes, metric ton, metric tons")
        add(.mass, "oz", 0.028349523125, "ounce, ounces")
        add(.mass, "lb", 0.45359237, "lbs, pound, pounds")
        add(.mass, "st", 6.35029318, "stone, stones")
        add(.mass, "ton (US)", 907.18474, "ton, tons, short ton, short tons")
        add(.temperature, "K", 1, "kelvin")
        add(.temperature, "°C", 1, "celsius, centigrade, degrees celsius, deg c", offset: 273.15)
        add(.temperature, "°F", 5.0 / 9, "fahrenheit, degrees fahrenheit, deg f", offset: 459.67 * 5 / 9)
        add(.area, "mm²", 1e-6, "sq mm")
        add(.area, "cm²", 1e-4, "sq cm")
        add(.area, "m²", 1, "sqm, sq m, square meter, square meters, square metre, square metres")
        add(.area, "km²", 1e6, "sq km, square kilometer, square kilometers, square kilometre, square kilometres")
        add(.area, "ha", 10_000, "hectare, hectares")
        add(.area, "acre", 4046.8564224, "acres")
        add(.area, "in²", 0.00064516, "sq in, square inch, square inches")
        add(.area, "ft²", 0.09290304, "sqft, sq ft, square foot, square feet")
        add(.area, "mi²", 2_589_988.110336, "sq mi, square mile, square miles")
        add(.volume, "mL", 0.001, "milliliter, milliliters, millilitre, millilitres, cc, cm3")
        add(.volume, "L", 1, "liter, liters, litre, litres")
        add(.volume, "m³", 1000, "cubic meter, cubic meters, cubic metre, cubic metres")
        add(.volume, "tsp", 0.00492892159375, "teaspoon, teaspoons")
        add(.volume, "tbsp", 0.01478676478125, "tablespoon, tablespoons")
        add(.volume, "fl oz", 0.0295735295625, "floz, fluid ounce, fluid ounces")
        add(.volume, "cup", 0.2365882365, "cups")
        add(.volume, "pt", 0.473176473, "pint, pints")
        add(.volume, "qt", 0.946352946, "quart, quarts")
        add(.volume, "gal", 3.785411784, "gallon, gallons")
        add(.volume, "ft³", 28.316846592, "cubic foot, cubic feet")
        add(.speed, "m/s", 1, "mps, meters per second, metres per second")
        add(.speed, "km/h", 1 / 3.6, "kph, kmh, kmph, kilometers per hour, kilometres per hour")
        add(.speed, "mph", 0.44704, "miles per hour, mi/h")
        add(.speed, "kn", 1852 / 3600.0, "knot, knots, kt")
        add(.speed, "ft/s", 0.3048, "fps, feet per second")
        add(.time, "ns", 1e-9, "nanosecond, nanoseconds")
        add(.time, "µs", 1e-6, "us, microsecond, microseconds")
        add(.time, "ms", 0.001, "millisecond, milliseconds")
        add(.time, "s", 1, "sec, secs, second, seconds")
        add(.time, "min", 60, "mins, minute, minutes")
        add(.time, "h", 3600, "hr, hrs, hour, hours")
        add(.time, "days", 86400, "d, day")
        add(.time, "weeks", 604_800, "week, wk, wks")
        add(.time, "years", 31_557_600, "year, yr, yrs")
        add(.data, "bit", 0.125, "bits")
        add(.data, "B", 1, "byte, bytes")
        add(.data, "KB", 1e3, "kilobyte, kilobytes")
        add(.data, "MB", 1e6, "megabyte, megabytes")
        add(.data, "GB", 1e9, "gigabyte, gigabytes")
        add(.data, "TB", 1e12, "terabyte, terabytes")
        add(.data, "PB", 1e15, "petabyte, petabytes")
        add(.data, "KiB", 1024, "kibibyte, kibibytes")
        add(.data, "MiB", 1_048_576, "mebibyte, mebibytes")
        add(.data, "GiB", 1_073_741_824, "gibibyte, gibibytes")
        add(.data, "TiB", 1_099_511_627_776, "tebibyte, tebibytes")
        add(.data, "kbit", 125, "kilobit, kilobits")
        add(.data, "Mbit", 125_000, "megabit, megabits")
        add(.data, "Gbit", 125_000_000, "gigabit, gigabits")
        add(.energy, "J", 1, "joule, joules")
        add(.energy, "kJ", 1000, "kilojoule, kilojoules")
        add(.energy, "cal", 4.184, "calorie, calories")
        add(.energy, "kcal", 4184, "kilocalorie, kilocalories")
        add(.energy, "Wh", 3600, "watt hour, watt hours")
        add(.energy, "kWh", 3_600_000, "kilowatt hour, kilowatt hours")
        add(.power, "W", 1, "watt, watts")
        add(.power, "kW", 1000, "kilowatt, kilowatts")
        add(.power, "hp", 745.6998715822702, "horsepower")
        add(.pressure, "Pa", 1, "pascal, pascals")
        add(.pressure, "kPa", 1000, "kilopascal, kilopascals")
        add(.pressure, "bar", 100_000, "bars")
        add(.pressure, "psi", 6894.757293168361, "")
        add(.pressure, "atm", 101_325, "atmosphere, atmospheres")
        add(.pressure, "mmHg", 133.322387415, "")
        add(.angle, "°", .pi / 180, "deg, degree, degrees")
        add(.angle, "rad", 1, "radian, radians")
        add(.frequency, "Hz", 1, "hertz")
        add(.frequency, "kHz", 1e3, "kilohertz")
        add(.frequency, "MHz", 1e6, "megahertz")
        add(.frequency, "GHz", 1e9, "gigahertz")
        table[""] = nil // “°” alone folds to nothing; “deg” is the spelling that is accepted
        return table
    }()
}

/// Euro foreign exchange reference rates published by the European Central Bank.
public struct CurrencyRates: Codable, Equatable, Sendable {
    public var date: String
    public var perEuro: [String: Double]
    public init(date: String, perEuro: [String: Double]) { self.date = date; self.perEuro = perEuro }

    public init?(ecbXML data: Data) {
        let text = String(decoding: data.prefix(200_000), as: UTF8.self)
        guard let day = text.firstMatch(of: #/time=['"](\d{4}-\d{2}-\d{2})['"]/#) else { return nil }
        var rates: [String: Double] = [:]
        for match in text.matches(of: #/currency=['"]([A-Z]{3})['"]\s+rate=['"]([0-9.]+)['"]/#) {
            if let rate = Double(match.2), rate > 0, rate.isFinite { rates[String(match.1)] = rate }
        }
        guard !rates.isEmpty else { return nil }
        self.init(date: String(day.1), perEuro: rates)
    }

    func convert(_ amount: Double, from: String, to: String) -> Double? {
        guard let source = from == "EUR" ? 1 : perEuro[from], let target = to == "EUR" ? 1 : perEuro[to] else { return nil }
        return amount / source * target
    }

    /// Codes the ECB publishes, so other three-letter words are not taken for money.
    static let codes: Set<String> = ["EUR", "USD", "JPY", "BGN", "CZK", "DKK", "GBP", "HUF", "PLN", "RON", "SEK", "CHF", "ISK", "NOK", "TRY", "AUD", "BRL", "CAD", "CNY", "HKD", "IDR", "ILS", "INR", "KRW", "MXN", "MYR", "NZD", "PHP", "SGD", "THB", "ZAR"]
    private static let names = [
        "$": "USD", "dollar": "USD", "dollars": "USD", "us dollars": "USD", "bucks": "USD", "€": "EUR", "euro": "EUR", "euros": "EUR",
        "£": "GBP", "quid": "GBP", "pound sterling": "GBP", "¥": "JPY", "yen": "JPY", "₹": "INR", "rs": "INR", "rupee": "INR", "rupees": "INR", "yuan": "CNY", "rmb": "CNY", "₩": "KRW", "won": "KRW",
        "franc": "CHF", "francs": "CHF", "₺": "TRY", "lira": "TRY", "₪": "ILS", "฿": "THB", "baht": "THB", "zloty": "PLN", "rand": "ZAR", "ringgit": "MYR"
    ]
    static func code(for name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespaces).lowercased()
        if let code = names[name] { return code }
        let upper = name.uppercased()
        return codes.contains(upper) ? upper : nil
    }
}
