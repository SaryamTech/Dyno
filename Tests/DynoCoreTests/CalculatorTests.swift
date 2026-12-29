import Foundation
@testable import DynoCore

@objcMembers final class CalculatorTests: DynoTestCase {
    private let rates = CurrencyRates(date: "2026-12-28", perEuro: ["USD": 1.25, "INR": 100, "JPY": 160])
    private func calculator(rates: CurrencyRates? = nil) -> Calculator {
        Calculator(locale: Locale(identifier: "en_US"), rates: rates, now: Date(timeIntervalSince1970: 1_800_000_000), timeZone: TimeZone(identifier: "UTC")!)
    }
    private func text(_ input: String) -> String { calculator(rates: rates).answer(input)?.result ?? "nil" }

    func testPrecedenceAndAssociativity() {
        for (input, expected) in [("2+3*4", "14"), ("(2+3)*4", "20"), ("10-4-3", "3"), ("2^3^2", "512"), ("-2^2", "-4"), ("8/4/2", "1"), ("2(3+4)", "14"), ("7 mod 4", "3"), ("5!", "120"), ("2×3÷4", "1.5")] {
            XCTAssertEqual(text(input), expected, input)
        }
    }
    func testDecimalArithmeticLooksRight() {
        XCTAssertEqual(text("0.1+0.2"), "0.3")
        XCTAssertEqual(text("1/3"), "0.3333333333")
        XCTAssertEqual(text("1000000*3"), "3,000,000")
        XCTAssertEqual(text("1,234.5 + 1"), "1,235.5")
        XCTAssertEqual(text("2^70"), "1.180591621e21")
        XCTAssertEqual(text("1e-9 * 2"), "2e-9")
    }
    func testPercentagesFollowEverydayUse() {
        for (input, expected) in [("20% of 150", "30"), ("100 + 15%", "115"), ("200 - 10%", "180"), ("50%*4", "2"), ("80 * 25%", "20")] {
            XCTAssertEqual(text(input), expected, input)
        }
    }
    func testFunctionsAndConstants() {
        for (input, expected) in [("sqrt(81)", "9"), ("sqrt 16 + 1", "5"), ("sin(pi/2)", "1"), ("ln(e)", "1"), ("log(1000)", "3"), ("max(3, 9, 4)", "9"), ("round(2.6)", "3"), ("abs(-4)", "4"), ("2pi", "6.283185307")] {
            XCTAssertEqual(text(input), expected, input)
        }
    }
    func testOrdinaryWordsAndNumbersAreNotSums() {
        for input in ["safari", "42", "7-zip", "e", "pi day", "1password", "2026-12-29", "", "(", "3 +", "c++", "-5", "5 to", "in", "notes to self"] {
            XCTAssertEqual(text(input), "nil", input)
        }
    }
    func testImpossibleSumsGiveNoAnswer() {
        XCTAssertEqual(text("1/0"), "nil")
        XCTAssertEqual(text("sqrt(-1)"), "nil")
        XCTAssertEqual(text("999999!"), "nil")
        XCTAssertNil(calculator().answer(String(repeating: "(", count: 5000) + "1"))
    }
    func testUnitConversions() {
        for (input, expected) in [
            ("5 km in miles", "3.106855961 mi"), ("100 f to c", "37.77777778 °C"), ("0 c in f", "32 °F"), ("1 kg to lb", "2.204622622 lb"),
            ("5 ft 10 in to cm", "177.8 cm"), ("10 in to cm", "25.4 cm"), ("1 gib in mb", "1,073.741824 MB"), ("90 km/h to m/s", "25 m/s"),
            ("2 hours in minutes", "120 min"), ("1 acre in m2", "4,046.856422 m²"), ("1 cup to ml", "236.5882365 mL"), ("180 deg to rad", "3.141592654 rad"),
            ("3+2 m in cm", "500 cm"), ("1 kwh to j", "3,600,000 J"), ("300 k in c", "26.85 °C"), ("1 bar to psi", "14.50377377 psi")
        ] { XCTAssertEqual(text(input), expected, input) }
    }
    func testUnitsOfDifferentKindsDoNotConvert() {
        XCTAssertEqual(text("5 km in kg"), "nil")
        XCTAssertEqual(text("5 blorps in km"), "nil")
    }
    func testBareUnitOffersItsCounterpart() {
        XCTAssertEqual(text("10 km"), "6.213711922 mi")
        XCTAssertEqual(text("72 °f"), "22.22222222 °C")
    }
    func testCurrencyConvertsThroughTheEuro() {
        XCTAssertEqual(text("100 usd to inr"), "₹8,000.00")
        XCTAssertEqual(text("$100 in eur"), "€80.00")
        XCTAssertEqual(text("100 rupees to dollars"), "$1.25")
        XCTAssertEqual(text("10 eur to jpy"), "¥1,600")
        XCTAssertEqual(calculator(rates: rates).answer("100 usd to inr")?.detail ?? "", "ECB reference rate, 2026-12-28")
    }
    func testCurrencyWithoutRatesAsksForThem() {
        XCTAssertNil(calculator().answer("100 usd to inr"))
        XCTAssertTrue(calculator().needsRates("100 usd to inr"))
        XCTAssertTrue(calculator().needsRates("€5 in usd"))
        XCTAssertFalse(calculator().needsRates("5 km in miles"))
        XCTAssertFalse(calculator().needsRates("usd"))
        XCTAssertNil(calculator(rates: rates).answer("5 xyz to usd"))
    }
    func testNumberBases() {
        XCTAssertEqual(text("255 in hex"), "0xFF")
        XCTAssertEqual(text("0xff in decimal"), "255")
        XCTAssertEqual(text("0b101 + 1"), "6")
        XCTAssertEqual(text("10 to binary"), "0b1010")
    }
    func testTimeInAnotherPlace() {
        // 1,800,000,000 is 15 January 2027, 08:00 UTC.
        XCTAssertEqual(calculator().answer("time in tokyo")?.result.replacingOccurrences(of: "\u{202F}", with: " ") ?? "nil", "5:00 PM")
        XCTAssertEqual(calculator().answer("time in new york")?.detail ?? "nil", "New York, 5 hours behind")
        XCTAssertNil(calculator().answer("time in atlantis"))
    }
    func testECBFileIsParsedAndCheckedForSense() {
        let xml = "<gesmes:Envelope><Cube><Cube time='2026-12-28'><Cube currency='USD' rate='1.0852'/><Cube currency='INR' rate='97.31'/><Cube currency='BAD' rate='-3'/></Cube></Cube></gesmes:Envelope>"
        let parsed = CurrencyRates(ecbXML: Data(xml.utf8))
        XCTAssertEqual(parsed?.date ?? "", "2026-12-28")
        XCTAssertEqual(parsed?.perEuro ?? [:], ["USD": 1.0852, "INR": 97.31])
        XCTAssertNil(CurrencyRates(ecbXML: Data("<html>Sorry</html>".utf8)))
    }
    func testCopyTextHasNoGroupingOrSymbols() {
        XCTAssertEqual(calculator(rates: rates).answer("1000*3")?.copyText ?? "", "3000")
        XCTAssertEqual(calculator(rates: rates).answer("100 usd to inr")?.copyText ?? "", "8000.00")
    }
}
