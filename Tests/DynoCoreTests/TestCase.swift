import Foundation
#if DYNO_STANDALONE_TESTS
typealias DynoTestCase = NSObject
#else
import XCTest
typealias DynoTestCase = XCTestCase
#endif
