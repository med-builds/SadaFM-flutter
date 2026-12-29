import XCTest

final class RoomActivityUITests: XCTestCase {
  @MainActor
  func testNativeActivitiesAndCaptureSystemSurfaces() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments += ["--sadafm-native-fixture"]
    app.launch()
    XCTAssertTrue(app.staticTexts["Ready"].waitForExistence(timeout: 30),
                  "Fixture startup failed: \(app.debugDescription)")
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let cases = ["Listening", "Active speaker", "Micro-Mic", "Stage invite", "Quick quiz",
                 "Word clue", "Hot seat", "Two Truths", "Story Chain", "Poll", "Reconnecting"]
    for label in cases {
      let button = app.buttons[label]
      XCTAssertTrue(button.waitForExistence(timeout: 15), "Missing fixture button: \(label)")
      if !button.isHittable { app.swipeUp() }
      button.tap()
      let ready = app.staticTexts["Native ready: \(label)"]
      XCTAssertTrue(ready.waitForExistence(timeout: 15), "ActivityKit failed: \(label) \(app.debugDescription)")
      XCUIDevice.shared.press(.home)
      XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))
      // Wait for SpringBoard's native presentation to settle before capturing.
      RunLoop.current.run(until: Date().addingTimeInterval(1.5))
      capture("\(label)-compact")
      // Long-press the system-controlled Dynamic Island on the selected Pro simulator.
      springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.036))
        .press(forDuration: 1.0)
      RunLoop.current.run(until: Date().addingTimeInterval(1.25))
      capture("\(label)-expanded-attempt")
      XCUIDevice.shared.press(.home)
      // Notification Center is a native system surface; unlike a recreated
      // card in the fixture, this capture can reveal the WidgetKit layout.
      let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.005))
      let bottom = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.76))
      top.press(forDuration: 0.05, thenDragTo: bottom)
      RunLoop.current.run(until: Date().addingTimeInterval(1.5))
      capture("\(label)-notification-center-attempt")
      XCUIDevice.shared.press(.home)
      app.activate()
    }
    app.buttons["End activity"].tap()
    XCTAssertTrue(app.staticTexts["Native ended"].waitForExistence(timeout: 15))
    XCUIDevice.shared.press(.home)
    RunLoop.current.run(until: Date().addingTimeInterval(1.5))
    capture("Ended")
  }

  @MainActor
  private func capture(_ name: String) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
