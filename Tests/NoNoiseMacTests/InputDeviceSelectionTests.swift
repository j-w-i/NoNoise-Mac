import XCTest
@testable import Core

/// Host unit tests for the pure mic-selection decisions (`InputDeviceSelection`). These run on ANY
/// host — no AVCaptureDevice, no CoreAudio — mirroring `IncomingTapLogicTests`.
final class InputDeviceSelectionTests: XCTestCase {

    private let builtIn = InputDeviceSelection.Device(uid: "BUILTIN", name: "MacBook Pro Microphone")
    private let airPods = InputDeviceSelection.Device(uid: "AIRPODS", name: "AirPods Pro")
    private let usbMic = InputDeviceSelection.Device(uid: "USB", name: "USB Microphone")

    // MARK: baseline behaviour (unchanged by the fix)

    func testKeepsSelectionWhenStillPresent() {
        let result = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                  previousUIDs: ["BUILTIN", "AIRPODS"],
                                                  currentUID: "AIRPODS",
                                                  currentName: "AirPods Pro",
                                                  rememberedUID: "",
                                                  rememberedName: "",
                                                  defaultUID: "BUILTIN")
        XCTAssertEqual(result.selection, .keep)
        XCTAssertEqual(result.rememberedUID, "")
    }

    func testFallsBackToSystemDefaultWhenActiveDeviceVanishes() {
        let result = InputDeviceSelection.resolve(devices: [builtIn],
                                                  previousUIDs: ["BUILTIN", "AIRPODS"],
                                                  currentUID: "AIRPODS",
                                                  currentName: "AirPods Pro",
                                                  rememberedUID: "",
                                                  rememberedName: "",
                                                  defaultUID: "BUILTIN")
        XCTAssertEqual(result.selection, .set("BUILTIN"))
        XCTAssertEqual(result.rememberedUID, "AIRPODS")
        XCTAssertEqual(result.rememberedName, "AirPods Pro")
        XCTAssertEqual(result.fallbackUID, "BUILTIN")
    }

    func testFallsBackToFirstDeviceWhenDefaultIsNotInList() {
        let result = InputDeviceSelection.resolve(devices: [usbMic],
                                                  previousUIDs: ["BUILTIN", "AIRPODS"],
                                                  currentUID: "AIRPODS",
                                                  currentName: "AirPods Pro",
                                                  rememberedUID: "",
                                                  rememberedName: "",
                                                  defaultUID: "MISSING")
        XCTAssertEqual(result.selection, .set("USB"))
    }

    func testClearsSelectionWhenNoInputsExist() {
        let result = InputDeviceSelection.resolve(devices: [],
                                                  previousUIDs: ["AIRPODS"],
                                                  currentUID: "AIRPODS",
                                                  currentName: "AirPods Pro",
                                                  rememberedUID: "",
                                                  rememberedName: "",
                                                  defaultUID: nil)
        XCTAssertEqual(result.selection, .set(""))
        XCTAssertEqual(result.rememberedUID, "AIRPODS")
    }

    func testFirstScanFollowsSystemDefault() {
        let result = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                  previousUIDs: [],
                                                  currentUID: "",
                                                  currentName: nil,
                                                  rememberedUID: "",
                                                  rememberedName: "",
                                                  defaultUID: "AIRPODS")
        XCTAssertEqual(result.selection, .set("AIRPODS"))
    }

    // MARK: the regression — a mic that comes back must be reconsidered

    func testRestoresRememberedDeviceWhenItReappears() {
        let result = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                  previousUIDs: ["BUILTIN"],
                                                  currentUID: "BUILTIN",
                                                  currentName: "MacBook Pro Microphone",
                                                  rememberedUID: "AIRPODS",
                                                  rememberedName: "AirPods Pro",
                                                  defaultUID: "BUILTIN",
                                                  fallbackUID: "BUILTIN")
        XCTAssertEqual(result.selection, .set("AIRPODS"))
        // Restored: it is the active selection again, so the memory is spent.
        XCTAssertEqual(result.rememberedUID, "")
        XCTAssertEqual(result.fallbackUID, "")
    }

    func testFullPutAwayAndReturnSequence() {
        let away = InputDeviceSelection.resolve(devices: [builtIn],
                                                previousUIDs: ["BUILTIN", "AIRPODS"],
                                                currentUID: "AIRPODS",
                                                currentName: "AirPods Pro",
                                                rememberedUID: "",
                                                rememberedName: "",
                                                defaultUID: "BUILTIN")
        XCTAssertEqual(away.selection, .set("BUILTIN"))

        let back = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                previousUIDs: ["BUILTIN"],
                                                currentUID: "BUILTIN",
                                                currentName: "MacBook Pro Microphone",
                                                rememberedUID: away.rememberedUID,
                                                rememberedName: away.rememberedName,
                                                defaultUID: "BUILTIN",
                                                fallbackUID: away.fallbackUID)
        XCTAssertEqual(back.selection, .set("AIRPODS"))

        let steady = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                  previousUIDs: ["BUILTIN", "AIRPODS"],
                                                  currentUID: "AIRPODS",
                                                  currentName: "AirPods Pro",
                                                  rememberedUID: back.rememberedUID,
                                                  rememberedName: back.rememberedName,
                                                  defaultUID: "BUILTIN",
                                                  fallbackUID: back.fallbackUID)
        XCTAssertEqual(steady.selection, .keep)
    }

    func testRestoresByNameWhenTheDeviceReEnumeratesWithANewUID() {
        let renumbered = InputDeviceSelection.Device(uid: "AIRPODS-NEW", name: "AirPods Pro")
        let result = InputDeviceSelection.resolve(devices: [builtIn, renumbered],
                                                  previousUIDs: ["BUILTIN"],
                                                  currentUID: "BUILTIN",
                                                  currentName: "MacBook Pro Microphone",
                                                  rememberedUID: "AIRPODS-OLD",
                                                  rememberedName: "AirPods Pro",
                                                  defaultUID: "BUILTIN",
                                                  fallbackUID: "BUILTIN")
        XCTAssertEqual(result.selection, .set("AIRPODS-NEW"))
    }

    // MARK: a deliberate manual pick must never be overridden

    func testAnUnrelatedDeviceAppearingDoesNotStealTheSelection() {
        let result = InputDeviceSelection.resolve(devices: [builtIn, usbMic],
                                                  previousUIDs: ["BUILTIN"],
                                                  currentUID: "BUILTIN",
                                                  currentName: "MacBook Pro Microphone",
                                                  rememberedUID: "",
                                                  rememberedName: "",
                                                  defaultUID: "BUILTIN")
        XCTAssertEqual(result.selection, .keep)
    }

    func testManualPickSurvivesAirPodsLeavingAndReturning() {
        let leaving = InputDeviceSelection.resolve(devices: [builtIn],
                                                   previousUIDs: ["BUILTIN", "AIRPODS"],
                                                   currentUID: "BUILTIN",
                                                   currentName: "MacBook Pro Microphone",
                                                   rememberedUID: "",
                                                   rememberedName: "",
                                                   defaultUID: "BUILTIN")
        XCTAssertEqual(leaving.selection, .keep)
        XCTAssertEqual(leaving.rememberedUID, "")

        let returning = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                     previousUIDs: ["BUILTIN"],
                                                     currentUID: "BUILTIN",
                                                     currentName: "MacBook Pro Microphone",
                                                     rememberedUID: leaving.rememberedUID,
                                                     rememberedName: leaving.rememberedName,
                                                     defaultUID: "BUILTIN")
        XCTAssertEqual(returning.selection, .keep)
    }

    /// AirPods are restored after a reconnect, then the user deliberately picks the built-in mic
    /// while the AirPods stay connected. The AirPods leaving and returning must not steal it back.
    func testManualPickAfterARestoreSurvivesTheNextReconnect() {
        let away = InputDeviceSelection.resolve(devices: [builtIn],
                                                previousUIDs: ["BUILTIN", "AIRPODS"],
                                                currentUID: "AIRPODS",
                                                currentName: "AirPods Pro",
                                                rememberedUID: "",
                                                rememberedName: "",
                                                defaultUID: "BUILTIN")
        let back = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                previousUIDs: ["BUILTIN"],
                                                currentUID: "BUILTIN",
                                                currentName: "MacBook Pro Microphone",
                                                rememberedUID: away.rememberedUID,
                                                rememberedName: away.rememberedName,
                                                defaultUID: "BUILTIN",
                                                fallbackUID: away.fallbackUID)
        XCTAssertEqual(back.selection, .set("AIRPODS"))

        // User picks the built-in mic by hand; the AirPods then leave …
        let leaving = InputDeviceSelection.resolve(devices: [builtIn],
                                                   previousUIDs: ["BUILTIN", "AIRPODS"],
                                                   currentUID: "BUILTIN",
                                                   currentName: "MacBook Pro Microphone",
                                                   rememberedUID: back.rememberedUID,
                                                   rememberedName: back.rememberedName,
                                                   defaultUID: "BUILTIN",
                                                   fallbackUID: back.fallbackUID)
        XCTAssertEqual(leaving.selection, .keep)
        // … and return.
        let returning = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                     previousUIDs: ["BUILTIN"],
                                                     currentUID: "BUILTIN",
                                                     currentName: "MacBook Pro Microphone",
                                                     rememberedUID: leaving.rememberedUID,
                                                     rememberedName: leaving.rememberedName,
                                                     defaultUID: "BUILTIN",
                                                     fallbackUID: leaving.fallbackUID)
        XCTAssertEqual(returning.selection, .keep)
    }

    /// AirPods vanish and the app falls back to the built-in mic; the user then picks a USB mic.
    /// The AirPods returning must not override that pick.
    func testManualPickWhileOnTheFallbackSurvivesTheReconnect() {
        let away = InputDeviceSelection.resolve(devices: [builtIn, usbMic],
                                                previousUIDs: ["BUILTIN", "USB", "AIRPODS"],
                                                currentUID: "AIRPODS",
                                                currentName: "AirPods Pro",
                                                rememberedUID: "",
                                                rememberedName: "",
                                                defaultUID: "BUILTIN")
        XCTAssertEqual(away.selection, .set("BUILTIN"))

        let returning = InputDeviceSelection.resolve(devices: [builtIn, usbMic, airPods],
                                                     previousUIDs: ["BUILTIN", "USB"],
                                                     currentUID: "USB",
                                                     currentName: "USB Microphone",
                                                     rememberedUID: away.rememberedUID,
                                                     rememberedName: away.rememberedName,
                                                     defaultUID: "BUILTIN",
                                                     fallbackUID: away.fallbackUID)
        XCTAssertEqual(returning.selection, .keep)
        XCTAssertEqual(returning.rememberedUID, "")
    }

    /// The only input vanishes (selection cleared), then comes back: it is still restored.
    func testRestoresAfterAllInputsVanished() {
        let gone = InputDeviceSelection.resolve(devices: [],
                                                previousUIDs: ["AIRPODS"],
                                                currentUID: "AIRPODS",
                                                currentName: "AirPods Pro",
                                                rememberedUID: "",
                                                rememberedName: "",
                                                defaultUID: nil)
        XCTAssertEqual(gone.selection, .set(""))
        let back = InputDeviceSelection.resolve(devices: [builtIn, airPods],
                                                previousUIDs: [],
                                                currentUID: "",
                                                currentName: nil,
                                                rememberedUID: gone.rememberedUID,
                                                rememberedName: gone.rememberedName,
                                                defaultUID: "BUILTIN",
                                                fallbackUID: gone.fallbackUID)
        XCTAssertEqual(back.selection, .set("AIRPODS"))
    }

    // MARK: appeared(_:)

    func testAppearedReportsOnlyDevicesAbsentFromThePreviousScan() {
        XCTAssertTrue(InputDeviceSelection.appeared(airPods, previousUIDs: ["BUILTIN"]))
        XCTAssertFalse(InputDeviceSelection.appeared(airPods, previousUIDs: ["BUILTIN", "AIRPODS"]))
    }
}
