//
//  PebbleNativePush.swift
//  Loop
//
//  Created by MinimusClawdius on 2026-07-20.
//  Native PebbleKit iOS BLE AppMessage push for Trio / Loop
//
//  This class provides direct BLE push to Pebble/Rebble watches using
//  the classic PebbleKit iOS framework. It replaces (or supplements) the
//  JS polling model when `useNativeBLEPush` is enabled.
//
//  Message format MUST match trio_types.h / pkjs/index.js keys.
//

import Foundation
import PebbleKit

/// Native BLE push manager for Pebble watches.
/// Requires the PebbleKit iOS framework (CocoaPods: pod 'PebbleKit').
///
/// Data pushed:
/// - CGM (glucose, trend, delta, stale)
/// - Loop status (IOB, COB, lastLoop, pump, reservoir)
/// - Configuration thresholds & alerts
/// - Phone battery
/// - Weather (optional)
///
/// Commands received from watch:
/// - Bolus / Carbs (require user confirmation on phone)
final class PebbleNativePush: NSObject {

    // MARK: - Singleton
    static let shared = PebbleNativePush()

    // MARK: - State
    private(set) var connectedWatch: PBWatch?
    private var isRegistered = false
    private let queue = DispatchQueue(label: "com.loopkit.pebblenative", qos: .userInitiated)

    // MARK: - Delegates
    weak var commandDelegate: PebbleCommandConfirmationDelegate?

    // MARK: - Configuration
    /// Same UUID used by trio-pebble watchface (must match package.json uuid)
    private let trioWatchfaceUUID = UUID(uuidString: "a1b2c3d4-e5f6-7890-abcd-ef1234567890")!

    // MARK: - Init
    private override init() {
        super.init()
    }

    // MARK: - Lifecycle
    func start() {
        guard !isRegistered else { return }

        // Register with PebbleKit
        PBPebbleCentral.default().appUUID = trioWatchfaceUUID
        PBPebbleCentral.default().delegate = self

        // Register for launch events if needed
        PBPebbleCentral.default().run()

        isRegistered = true
        print("[PebbleNative] Registered with UUID \(trioWatchfaceUUID)")
    }

    func stop() {
        PBPebbleCentral.default().delegate = nil
        connectedWatch = nil
        isRegistered = false
        print("[PebbleNative] Stopped")
    }

    // MARK: - Data Push
    /// Push a full CGM + Loop snapshot to the connected watch.
    /// This mirrors the structure sent by pkjs/index.js via AppMessage.
    func pushSnapshot(_ snapshot: PebbleSnapshot) {
        guard let watch = connectedWatch else {
            print("[PebbleNative] No watch connected, skipping push")
            return
        }

        queue.async {
            let dict = self.buildAppMessageDict(from: snapshot)
            watch.appMessagesPushUpdate(dict) { _, error in
                if let error = error {
                    print("[PebbleNative] Push failed: \(error)")
                } else {
                    print("[PebbleNative] Pushed snapshot (glucose=\(snapshot.glucose))")
                }
            }
        }
    }

    /// Build the AppMessage dictionary that matches trio_types.h keys
    private func buildAppMessageDict(from s: PebbleSnapshot) -> [NSNumber: Any] {
        var dict: [NSNumber: Any] = [:]

        // Core CGM
        if let glucose = s.glucose {
            dict[NSNumber(value: PebbleMessageKey.glucose.rawValue)] = glucose
        }
        if let trend = s.trend {
            dict[NSNumber(value: PebbleMessageKey.trend.rawValue)] = trend
        }
        if let delta = s.delta {
            dict[NSNumber(value: PebbleMessageKey.delta.rawValue)] = delta
        }
        if let stale = s.glucoseStale {
            dict[NSNumber(value: PebbleMessageKey.glucoseStale.rawValue)] = stale ? 1 : 0
        }

        // Loop / pump data
        if let iob = s.iob {
            dict[NSNumber(value: PebbleMessageKey.iob.rawValue)] = iob
        }
        if let cob = s.cob {
            dict[NSNumber(value: PebbleMessageKey.cob.rawValue)] = cob
        }
        if let lastLoop = s.lastLoop {
            dict[NSNumber(value: PebbleMessageKey.lastLoop.rawValue)] = lastLoop
        }
        if let pumpStatus = s.pumpStatus {
            dict[NSNumber(value: PebbleMessageKey.pumpStatus.rawValue)] = pumpStatus
        }
        if let reservoir = s.reservoir {
            dict[NSNumber(value: PebbleMessageKey.reservoir.rawValue)] = reservoir
        }

        // Configuration
        if let high = s.highThreshold {
            dict[NSNumber(value: PebbleMessageKey.configHigh.rawValue)] = high
        }
        if let low = s.lowThreshold {
            dict[NSNumber(value: PebbleMessageKey.configLow.rawValue)] = low
        }
        if let alertHigh = s.alertHighEnabled {
            dict[NSNumber(value: PebbleMessageKey.configAlertHigh.rawValue)] = alertHigh ? 1 : 0
        }
        if let alertLow = s.alertLowEnabled {
            dict[NSNumber(value: PebbleMessageKey.configAlertLow.rawValue)] = alertLow ? 1 : 0
        }
        if let units = s.units {
            dict[NSNumber(value: PebbleMessageKey.units.rawValue)] = units
        }

        // Phone battery
        if let phoneBattery = s.phoneBattery {
            dict[NSNumber(value: PebbleMessageKey.phoneBattery.rawValue)] = phoneBattery
        }

        // Weather (optional)
        if let temp = s.weatherTemp {
            dict[NSNumber(value: PebbleMessageKey.weatherTemp.rawValue)] = temp
        }
        if let icon = s.weatherIcon {
            dict[NSNumber(value: PebbleMessageKey.weatherIcon.rawValue)] = icon
        }

        return dict
    }
}

// MARK: - PBPebbleCentralDelegate
extension PebbleNativePush: PBPebbleCentralDelegate {

    func pebbleCentral(_ central: PBPebbleCentral, watchDidConnect watch: PBWatch, isNew: Bool) {
        print("[PebbleNative] Watch connected: \(watch.name ?? "Unknown") (new=\(isNew))")

        connectedWatch = watch
        watch.appMessagesAddReceiveUpdateHandler { [weak self] _, dict in
            self?.handleIncomingMessage(dict)
            return true
        }

        // Optional: launch the watchface automatically
        watch.appMessagesLaunch { _, error in
            if let error = error {
                print("[PebbleNative] Launch failed: \(error)")
            }
        }
    }

    func pebbleCentral(_ central: PBPebbleCentral, watchDidDisconnect watch: PBWatch) {
        print("[PebbleNative] Watch disconnected: \(watch.name ?? "Unknown")")
        if connectedWatch?.identifier == watch.identifier {
            connectedWatch = nil
        }
    }
}

// MARK: - Incoming Messages (Commands from Watch)
extension PebbleNativePush {

    private func handleIncomingMessage(_ dict: [AnyHashable: Any]) {
        guard let cmdTypeRaw = dict[NSNumber(value: PebbleMessageKey.cmdType.rawValue)] as? String,
              let cmdType = PebbleCommandType(rawValue: cmdTypeRaw),
              let amount = dict[NSNumber(value: PebbleMessageKey.cmdAmount.rawValue)] as? Double else {
            print("[PebbleNative] Received unknown message: \(dict)")
            return
        }

        let command = PebbleCommand(
            id: UUID().uuidString,
            type: cmdType,
            amount: amount,
            startDate: Date()
        )

        print("[PebbleNative] Received command: \(command)")
        commandDelegate?.pendingCommandRequiresConfirmation(command)
    }
}

// MARK: - Message Keys (must match trio_types.h)
enum PebbleMessageKey: Int {
    case glucose            = 0
    case trend              = 1
    case delta              = 2
    case iob                = 3
    case cob                = 4
    case lastLoop           = 5
    case glucoseStale       = 6
    case cmdType            = 7
    case cmdAmount          = 8
    case cmdStatus          = 9
    case graphData          = 10
    case graphCount         = 11
    case loopStatus         = 12
    case units              = 13
    case pumpStatus         = 14
    case reservoir          = 15

    // Config keys
    case configFaceType     = 32
    case configDataSource   = 33
    case configHigh         = 34
    case configLow          = 35
    case configAlertHigh    = 36
    case configAlertLow     = 37
    case configAlertUrgent  = 38
    case configAlertSnooze  = 39
    case configColorScheme  = 40

    // Complications
    case phoneBattery       = 41
    case weatherTemp        = 42
    case weatherIcon        = 43
}

// MARK: - Snapshot Model
struct PebbleSnapshot {
    // CGM
    var glucose: Int?
    var trend: String?
    var delta: String?
    var glucoseStale: Bool?

    // Loop / Pump
    var iob: String?
    var cob: String?
    var lastLoop: String?
    var pumpStatus: String?
    var reservoir: Int?

    // Config
    var highThreshold: Int?
    var lowThreshold: Int?
    var alertHighEnabled: Bool?
    var alertLowEnabled: Bool?
    var units: String?              // "mg/dL" or "mmol/L"

    // Phone
    var phoneBattery: Int?

    // Weather (optional)
    var weatherTemp: Int?
    var weatherIcon: String?
}