import XCTest
@testable import goaliath

final class GoaliathSignupProfileTests: XCTestCase {
    @MainActor
    func testCityValidationAndCountryCodes() {
        XCTAssertTrue(GoaliathSignupCity.validPlace("Philadelphia", required: true))
        XCTAssertTrue(GoaliathSignupCity.validPlace("São Paulo", required: true))
        XCTAssertFalse(GoaliathSignupCity.validPlace("  ", required: true))
        XCTAssertFalse(GoaliathSignupCity.validPlace("1234", required: true))
        XCTAssertFalse(GoaliathSignupCity.validPlace("City, Other", required: true))
        XCTAssertTrue(GoaliathSignupCity.validPlace("", required: false))
        XCTAssertEqual(GoaliathSignupCity.countryCodes.count, 249)
    }

    @MainActor
    func testSignupCityRequestFields() {
        XCTAssertEqual(GoaliathSignupCity.existing.fields, ["cityMode":"existing"])
        XCTAssertEqual(GoaliathSignupCity.new(city: "Philadelphia", region: "PA", countryCode: "US").fields,
                       ["cityMode":"new", "city":"Philadelphia", "region":"PA", "countryCode":"US"])
    }
}
