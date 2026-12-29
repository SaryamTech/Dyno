import Foundation

enum RegressionAssertions {
    static var failures = 0
    static func record(_ message: String, file: StaticString, line: UInt) {
        failures += 1
        fputs("\(file):\(line): \(message)\n", stderr)
    }
}

func XCTAssertEqual<Value: Equatable>(_ actual: Value, _ expected: Value, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    if actual != expected { RegressionAssertions.record("Expected \(expected), got \(actual). \(message)", file: file, line: line) }
}
func XCTAssertTrue(_ value: Bool, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    if !value { RegressionAssertions.record("Expected true. \(message)", file: file, line: line) }
}
func XCTAssertFalse(_ value: Bool, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    if value { RegressionAssertions.record("Expected false. \(message)", file: file, line: line) }
}
func XCTAssertEqual(_ actual: Double, _ expected: Double, accuracy: Double, file: StaticString = #filePath, line: UInt = #line) {
    if !(abs(actual - expected) <= accuracy) { RegressionAssertions.record("Expected \(expected) ± \(accuracy), got \(actual)", file: file, line: line) }
}
func XCTAssertNotNil<Value>(_ value: Value?, file: StaticString = #filePath, line: UInt = #line) {
    if value == nil { RegressionAssertions.record("Expected a value", file: file, line: line) }
}
func XCTFail(_ message: String, file: StaticString = #filePath, line: UInt = #line) {
    RegressionAssertions.record(message, file: file, line: line)
}
func XCTAssertNil<Value>(_ value: Value?, file: StaticString = #filePath, line: UInt = #line) {
    if value != nil { RegressionAssertions.record("Expected nil", file: file, line: line) }
}
