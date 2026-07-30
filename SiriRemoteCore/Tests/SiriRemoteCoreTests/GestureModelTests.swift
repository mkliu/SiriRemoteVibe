import XCTest
@testable import SiriRemoteCore

final class GestureModelTests: XCTestCase {
    func testTwoFingerSwipeUsesConfiguredThresholds() {
        var settings = GestureSettings.default
        settings.twoFingerSwipeMinDistance = 0.2

        XCTAssertNil(GestureClassifier.twoFinger(
            duration: 0.3, dx: 0.19, dy: 0, settings: settings))
        XCTAssertEqual(GestureClassifier.twoFinger(
            duration: 0.3, dx: 0.21, dy: 0, settings: settings), .swipe(.right))
    }

    func testTwoFingerTapUsesConfiguredThresholds() {
        var settings = GestureSettings.default
        settings.twoFingerTapMaxDistance = 0.05

        XCTAssertEqual(GestureClassifier.twoFinger(
            duration: 0.2, dx: 0.02, dy: 0.02, settings: settings), .tap)
        XCTAssertNil(GestureClassifier.twoFinger(
            duration: 0.2, dx: 0.06, dy: 0, settings: settings))
    }

    func testSmartBackRecognizesConfiguredRoleAndEditableAttribute() {
        var settings = SmartBackSettings.default
        settings.editableRoles = ["CustomEditor"]

        XCTAssertTrue(GestureClassifier.smartBackIsEditable(
            role: "CustomEditor", editableAttribute: false, settings: settings))
        XCTAssertTrue(GestureClassifier.smartBackIsEditable(
            role: nil, editableAttribute: true, settings: settings))
        XCTAssertFalse(GestureClassifier.smartBackIsEditable(
            role: "AXButton", editableAttribute: false, settings: settings))
    }

    func testSelectHoldCanBeDisabledAndRetimed() {
        XCTAssertFalse(GestureClassifier.selectStartsDrag(
            duration: 1, settings: SelectHoldSettings(enabled: false, threshold: 0.5)))
        XCTAssertFalse(GestureClassifier.selectStartsDrag(
            duration: 0.7, settings: SelectHoldSettings(enabled: true, threshold: 0.8)))
        XCTAssertTrue(GestureClassifier.selectStartsDrag(
            duration: 0.8, settings: SelectHoldSettings(enabled: true, threshold: 0.8)))
    }
}
