//
//  SettingsView+PebbleSection.swift
//  Loop
//
//  Created by Orka on 2026-03-26.
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import SwiftUI
import PebbleService

extension SettingsView {
    
    @State private var showingPebbleSettings = false
    @State private var selectedPort: UInt16 = LocalAPIServer.defaultPort
    
    @ViewBuilder
    private var pebbleSection: some View {
        Section {
            LargeButton(
                action: { showingPebbleSettings = true },
                includeArrow: true,
                imageView: pebbleIconImage,
                label: "Pebble Smartwatch",
                descriptiveText: PebbleManager.shared.isRunning ? 
                    NSLocalizedString("Connected", comment: "Status text for connected Pebble") : 
                    NSLocalizedString("Not Connected", comment: "Status text for disconnected Pebble")
            )
        } header: {
            Text("Pebble Integration")
                .font(.headline)
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Connect your Pebble smartwatch to monitor CGM data and send bolus/carb requests.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                if PebbleManager.shared.isRunning {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text("API: http://127.0.0.1:\(PebbleManager.shared.getCurrentPort())")
                            .font(.caption2)
                    }
                    .foregroundColor(.secondary)
                }
            }
        }
        .sheet(isPresented: $showingPebbleSettings) {
            PebbleSettingsDetailView(initialPort: PebbleManager.shared.getCurrentPort())
                .onDisappear {
                    selectedPort = PebbleManager.shared.getCurrentPort()
                }
        }
    }
    
    private var pebbleIconImage: some View {
        Image(systemName: "applewatch.brightness.high")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 48, height: 48)
            .foregroundColor(PebbleManager.shared.isRunning ? .green : .gray)
    }
}

struct PebbleSettingsDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isEnabled: Bool
    @State private var selectedPort: UInt16
    @State private var showingPortAlert = false
    
    init(initialPort: UInt16) {
        _isEnabled = State(initialValue: PebbleManager.shared.isRunning)
        _selectedPort = State(initialValue: initialPort)
    }
    
    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Connection")) {
                    Toggle("Enable Pebble Connection", isOn: $isEnabled)
                        .onChange(of: isEnabled) { newValue in
                            if newValue {
                                PebbleManager.shared.start()
                            } else {
                                PebbleManager.shared.stop()
                            }
                        }
                    
                    if isEnabled {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            Text("Connected")
                            Spacer()
                            Text("Port: \(selectedPort)")
                                .foregroundColor(.secondary)
                        }
                    }
                }
                
                Section(header: Text("Network Settings"), footer: Text("Change port if 8080 is already in use by another app")) {
                    Picker("API Port", selection: $selectedPort) {
                        ForEach(PebbleManager.getAvailablePorts(), id: \.self) { port in
                            Text("Port \(port)").tag(port)
                        }
                    }
                    .pickerStyle(.menu)
                    
                    Button(action: changePort) {
                        HStack {
                            Image(systemName: "arrow.clockwise")
                            Text("Apply Port Change")
                        }
                    }
                    .disabled(!portChanged())
                    .alert("Port Change Required", isPresented: $showingPortAlert) {
                        Button("Cancel", role: .cancel) {}
                        Button("Restart & Apply") {
                            applyPortChange()
                        }
                    } message: {
                        Text("Changing the port requires restarting the Pebble connection. The connection will be briefly interrupted.")
                    }
                }
                
                Section(header: Text("API Information")) {
                    HStack {
                        Text("Local API URL:")
                        Spacer()
                        Text("http://127.0.0.1:\(selectedPort)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    HStack {
                        Text("Status:")
                        Spacer()
                        Text(isEnabled ? "Active" : "Inactive")
                            .fontWeight(.semibold)
                            .foregroundColor(isEnabled ? .green : .gray)
                    }
                }
                
                Section(header: Text("Safety Limits")) {
                    Text("Max Bolus: \(PebbleManager.shared.maxBolus)U")
                    Text("Max Carbs: \(PebbleManager.shared.maxCarbs)g")
                    Text("Command Timeout: 5 minutes")
                }
            }
            .navigationTitle("Pebble Smartwatch")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
    
    private func portChanged() -> Bool {
        return selectedPort != PebbleManager.shared.getCurrentPort()
    }
    
    private func changePort() {
        showingPortAlert = true
    }
    
    private func applyPortChange() {
        if PebbleManager.shared.setPort(selectedPort, restartNow: true) {
            showingPortAlert = false
        } else {
            selectedPort = PebbleManager.shared.getCurrentPort()
        }
    }
}
