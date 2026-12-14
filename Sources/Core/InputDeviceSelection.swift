import Foundation

/// Pure, headless-testable mic-selection decisions for `AudioModel.fetchInputDevices()`.
///
/// Why this exists: the scan kept whatever was selected for as long as that device was still
/// present, and only fell back to the system default when it vanished. That strands the app on the
/// fallback forever — AirPods put away (selection falls back to the built-in mic), then put back in
/// (the built-in mic is still present -> early return -> the AirPods are never reconsidered), so
/// the user has to re-pick their mic in the popover before every meeting.
///
/// Kept OUT of `AudioModel` (which is AVFoundation/CoreAudio-bound and not headlessly testable) on
/// purpose: the decisions live here and `swift test` exercises them on any host, matching the
/// project's "keep risky logic in tested statics" rule (`IncomingTapLogic`, `VirtualMicRouting`).
public enum InputDeviceSelection {

    /// Minimal, framework-free view of one input device.
    public struct Device: Equatable {
        public let uid: String
        public let name: String

        public init(uid: String, name: String) {
            self.uid = uid
            self.name = name
        }
    }

    /// What to do with the current selection.
    public enum Selection: Equatable {
        /// Leave the selection untouched.
        case keep
        /// Select this UID (empty string clears the selection when no inputs exist).
        case set(String)
    }

    /// The new selection plus the memory to carry into the next scan.
    public struct Resolution: Equatable {
        public let selection: Selection
        /// The device to restore if it comes back: the active selection we just lost, else the
        /// memory passed in. Cleared once it is restored or the user picks another mic.
        public let rememberedUID: String
        public let rememberedName: String
        /// The device auto-selected while a lost device is remembered (empty when nothing is
        /// remembered). The memory only holds while the selection is still this fallback.
        public let fallbackUID: String

        public init(selection: Selection, rememberedUID: String, rememberedName: String,
                    fallbackUID: String = "") {
            self.selection = selection
            self.rememberedUID = rememberedUID
            self.rememberedName = rememberedName
            self.fallbackUID = fallbackUID
        }
    }

    /// True when `device` was absent from the previous scan, i.e. it just (re)appeared.
    public static func appeared(_ device: Device, previousUIDs: Set<String>) -> Bool {
        !previousUIDs.contains(device.uid)
    }

    /// Resolve the mic to use for one device scan.
    ///
    /// Rules, in order:
    /// 0. The memory is only kept while the selection is still the fallback this resolver picked
    ///    (`fallbackUID`). Any other selection was chosen by the user, so the lost device is
    ///    forgotten and a later reconnect never overrides that pick.
    /// 1. A remembered device that just (re)appeared wins — restore it even though the fallback we
    ///    are currently sitting on is still present. The memory is then cleared: the restored
    ///    device is the active selection again, so rule 2 re-remembers it if it vanishes again.
    /// 2. A device that vanished while it was the ACTIVE (non-fallback) selection is remembered,
    ///    so rule 1 can put it back.
    /// 3. Otherwise keep the current selection while it is still present.
    /// 4. Otherwise fall back to the system default, else the first device, else clear.
    public static func resolve(devices: [Device],
                               previousUIDs: Set<String>,
                               currentUID: String,
                               currentName: String?,
                               rememberedUID: String,
                               rememberedName: String,
                               defaultUID: String?,
                               fallbackUID: String = "") -> Resolution {

        let currentStillPresent = !currentUID.isEmpty && devices.contains { $0.uid == currentUID }

        // Rule 0 — the user moved off the fallback: forget the lost device.
        let onFallback = (!rememberedUID.isEmpty || !rememberedName.isEmpty) && currentUID == fallbackUID
        var nextRememberedUID = onFallback ? rememberedUID : ""
        var nextRememberedName = onFallback ? rememberedName : ""

        // Rule 2 — the active selection just vanished: remember it (and the name we last saw).
        // A vanished fallback is not remembered; the device it stood in for still is.
        if !currentUID.isEmpty && !currentStillPresent && !onFallback {
            nextRememberedUID = currentUID
            nextRememberedName = currentName ?? ""
        }
        let remembering = !nextRememberedUID.isEmpty || !nextRememberedName.isEmpty

        // Rule 1 — a remembered device just (re)appeared: restore it. Match by UID, and fall back
        // to the remembered name because a Bluetooth device can come back under a re-enumerated
        // UID (AirPods are the motivating case).
        if remembering {
            let restored = devices.first { device in
                appeared(device, previousUIDs: previousUIDs)
                    && (device.uid == nextRememberedUID
                        || (!nextRememberedName.isEmpty && device.name == nextRememberedName))
            }
            if let restored {
                return Resolution(selection: .set(restored.uid), rememberedUID: "", rememberedName: "")
            }
        }

        // Rule 3 — nothing to restore: keep the selection while it is still present.
        if currentStillPresent {
            return Resolution(selection: .keep,
                              rememberedUID: nextRememberedUID,
                              rememberedName: nextRememberedName,
                              fallbackUID: remembering ? currentUID : "")
        }

        // Rule 4 — fall back to the system default, else the first device, else clear.
        let fallback: String
        if let defaultUID, devices.contains(where: { $0.uid == defaultUID }) {
            fallback = defaultUID
        } else {
            fallback = devices.first?.uid ?? ""
        }
        return Resolution(selection: .set(fallback),
                          rememberedUID: nextRememberedUID,
                          rememberedName: nextRememberedName,
                          fallbackUID: remembering ? fallback : "")
    }
}
