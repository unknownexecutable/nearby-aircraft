import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The rules for notifications, and the aircraft that have matched them.
struct AlertsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var editedRule: AlertRule?
    @State private var isConfirmingRemoval = false
    @State private var failure: Failure?

    var body: some View {
        NavigationStack {
            List {
                Section("Rules") {
                    ForEach(model.alertRules.value) { rule in Button(rule.name) { editedRule = rule } }
                        .onDelete { indices in remove(indices.map { model.alertRules.value[$0] }) }
                    Button("New rule", systemImage: "plus") {
                        editedRule = AlertRule(name: "", filter: TrackFilter(), maximumDistance: 10)
                    }
                }
                Section("Latest alerts") {
                    if model.alerts.value.isEmpty { Text("No alerts yet") }
                    ForEach(model.alerts.value) { alert in
                        Button {
                            model.page = .aircraft(alert.address)
                        } label: {
                            LabeledContent {
                                Text(alert.date, format: .relative(presentation: .named))
                            } label: {
                                Text(alert.aircraftName)
                                Text(alert.ruleName)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Alerts")
            .toolbar {
                Button("Clear the alerts", systemImage: "trash", role: .destructive) { isConfirmingRemoval = true }
                    .disabled(model.alerts.value.isEmpty)
            }
            .confirmationDialog("Clear all alerts?", isPresented: $isConfirmingRemoval) {
                Button("Clear", role: .destructive, action: removeAlerts)
            }
            .sheet(item: $editedRule) { AlertRuleEditor(rule: $0) }
            .alert(for: $failure)
        }
    }

    private func remove(_ rules: [AlertRule]) {
        Task {
            do {
                for rule in rules { try await model.core.alerts.removeRule(rule.id) }
            } catch {
                failure = Failure("The rule could not be deleted.", error)
            }
        }
    }

    private func removeAlerts() {
        Task {
            do {
                try await model.core.alerts.removeAlerts()
            } catch {
                failure = Failure("The alerts could not be deleted.", error)
            }
        }
    }
}

private struct AlertRuleEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var rule: AlertRule
    @State private var isPermissionMissing = false
    @State private var failure: Failure?

    init(rule: AlertRule) { _rule = State(initialValue: rule) }

    var body: some View {
        let units = model.settings.units
        NavigationStack {
            Form {
                Section { TextField("Name", text: $rule.name) }
                Section("Distance (\(units.distanceUnit.symbol))") {
                    NumberField("Any distance", value: $rule.maximumDistance[nauticalMilesIn: units])
                }
                FilterFields(filter: $rule.filter, units: units)
            }
            .navigationTitle("Rule")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(!rule.isComplete)
                }
            }
            .alert("Notifications are turned off", isPresented: $isPermissionMissing) {
                Button("OK") { dismiss() }
            } message: {
                Text("Allow them in the Settings app. Until then, alerts only appear in this list.")
            }
            .alert(for: $failure)
        }
    }

    private func save() async {
        do {
            if try await model.setAlertRule(rule) { dismiss() } else { isPermissionMissing = true }
        } catch {
            // The editor stays open, so that nothing is lost.
            failure = Failure("The rule could not be saved.", error)
        }
    }
}
