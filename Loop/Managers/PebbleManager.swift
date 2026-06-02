//
//  PebbleManager.swift
//  Loop
//
//  Created by MinimusClawdius on 2026-03-26.
//  Minimal PebbleManager implementation for PebbleService integration
//

import Foundation

// MARK: - PebbleCommand
enum PebbleCommandType: String {
    case bolus
    case carbs
    case override
    case cancelOverride
}

struct PebbleCommand {
    let id: String
    let type: PebbleCommandType
    let amount: Double?
    let startDate: Date?
    
    var confirmationMessage: String {
        switch type {
        case .bolus:
            return amount != nil ? "Approve bolus of \(amount!) units?" : "Unknown bolus command"
        case .carbs:
            return amount != nil ? "Approve \(amount!)g carbs?" : "Unknown carbs command"
        case .override:
            return "Approve temporary override?"
        case .cancelOverride:
            return "Approve cancel override?"
        }
    }
}

// MARK: - PebbleCommandConfirmationDelegate
protocol PebbleCommandConfirmationDelegate: AnyObject {
    func pendingCommandRequiresConfirmation(_ command: PebbleCommand)
    func commandExecuted(_ command: PebbleCommand)
}

// MARK: - PebbleCommandManager
class PebbleCommandManager {
    private(set) var pendingCommands: [String: PebbleCommand] = [:]
    private let commandQueue: DispatchQueue = .init(label: "com.loopkit.PebbleCommandManager")
    
    weak var confirmationDelegate: PebbleCommandConfirmationDelegate?
    
    func submitCommand(_ command: PebbleCommand) {
        commandQueue.async { [weak self] in
            guard let self = self else { return }
            self.pendingCommands[command.id] = command
            
            // Notify delegate that command requires confirmation
            self.confirmationDelegate?.pendingCommandRequiresConfirmation(command)
        }
    }
    
    func confirmCommand(_ commandId: String) {
        commandQueue.async { [weak self] in
            guard let self = self,
                  let command = self.pendingCommands.removeValue(forKey: commandId)
            else { return }
            
            // Command confirmed, execute it
            self.confirmationDelegate?.commandExecuted(command)
        }
    }
    
    func rejectCommand(_ commandId: String) {
        commandQueue.async { [weak self] in
            self?.pendingCommands.removeValue(forKey: commandId)
            // Command rejected, do nothing
        }
    }
    
    func clearPendingCommands() {
        commandQueue.async { [weak self] in
            self?.pendingCommands.removeAll()
        }
    }
}

// MARK: - PebbleManager
class PebbleManager {
    static let shared = PebbleManager()
    
    // Safety limits
    var maxBolus: Double = 10.0
    var maxCarbs: Double = 200.0
    
    // Command management
    let commandManager = PebbleCommandManager()
    
    // Enable/disable state
    private(set) var isEnabled: Bool = false
    
    weak var confirmationDelegate: PebbleCommandConfirmationDelegate? {
        didSet { commandManager.confirmationDelegate = confirmationDelegate }
    }
    
    private init() {
        // Private initializer for singleton pattern
    }
    
    func enable() {
        isEnabled = true
    }
    
    func disable() {
        isEnabled = false
    }
}
