import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The rules for notifications, and the aircraft that have matched them.
struct AlertsScreen: View {
    @Environment(AppModel.self) private var model
    /// The rule that the user is editing, if there is one.
    @State private var path: [AlertRule] = []
    @State private var isConfirmingRemoval = false
    @State private var isPermissionMissing = false
    @State private var failure: Failure?

    var body: some View {
        let rules = model.alertRules.value
        let suggestions = AlertSuggestion.missing(in: rules)
        NavigationStack(path: $path) {
            List {
                Section("Rules") {
                    ForEach(rules) { rule in NavigationLink(value: rule) { RuleLabel(rule: rule) } }
                        .onDelete { indices in remove(indices.map { rules[$0] }) }
                    Button("New rule", systemImage: "plus") {
                        path.append(AlertRule(name: "", filter: TrackFilter(), maximumDistance: 10))
                    }
                }
                if !suggestions.isEmpty {
                    Section("Suggestions") {
                        ForEach(suggestions, id: \.self) { suggestion in
                            let rule = suggestion.rule(named: String(localized: suggestion.name))
                            Button {
                                Task { await add(rule) }
                            } label: {
                                HStack {
                                    RuleLabel(rule: rule)
                                    Image(systemName: "plus.circle.fill").font(.title3).accessibilityHidden(true)
                                }
                            }
                            .accessibilityHint("Adds this rule")
                        }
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
            .animation(.smooth, value: rules)
            .sensoryFeedback(.success, trigger: rules.count) { old, new in new > old }
            .navigationTitle("Alerts")
            .toolbar {
                Button("Clear the alerts", systemImage: "trash", role: .destructive) { isConfirmingRemoval = true }
                    .disabled(model.alerts.value.isEmpty)
                    .confirmationDialog(
                        "Clear all alerts?",
                        isPresented: $isConfirmingRemoval,
                        titleVisibility: .visible
                    ) {
                        Button("Clear", role: .destructive, action: removeAlerts)
                    }
            }
            .navigationDestination(for: AlertRule.self) { AlertRuleEditor(rule: $0) }
            .alert("Notifications are turned off", isPresented: $isPermissionMissing) {
                SettingsButton()
                Button("OK", role: .cancel) {}
            } message: {
                Text.permissionHint
            }
            .alert(for: $failure)
        }
    }

    private func add(_ rule: AlertRule) async {
        do {
            isPermissionMissing = try await !model.setAlertRule(rule)
        } catch {
            failure = Failure("The rule could not be saved.", error)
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

/// What a rule is about, with the shape of an aircraft that it can report.
private struct RuleLabel: View {
    let rule: AlertRule
    @ScaledMetric private var size = 34
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let type = rule.exampleType, let symbol = AircraftSymbol(of: type, heading: 0, in: .evening(0.1)) {
                    LineDrawingCanvas(drawing: symbol.drawing, size: AircraftSymbol.size)
                } else {
                    Image(systemName: rule.filter.isInDistress ? "exclamationmark.triangle" : "bell")
                        .font(.title3)
                        .foregroundStyle(Color(.evening(0.1)))
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.name)
                Text(rule.summary(model.settings.units)).font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Color(.ink))
    }
}

extension Text {
    fileprivate static var permissionHint: Text {
        Text("Allow them in the Settings app. Until then, alerts only appear in this list.")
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
        Form {
            Section { TextField("Name", text: $rule.name) }
            Section("Distance (\(units.distanceUnit.symbol))") {
                NumberField("Any distance", value: $rule.maximumDistance[nauticalMilesIn: units])
            }
            FilterFields(filter: $rule.filter, units: units)
        }
        .navigationTitle("Rule")
        .toolbar { Button("Save") { Task { await save() } }.disabled(!rule.isComplete) }
        .alert("Notifications are turned off", isPresented: $isPermissionMissing) {
            SettingsButton()
            Button("OK", role: .cancel) { dismiss() }
        } message: {
            Text.permissionHint
        }
        .alert(for: $failure)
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
