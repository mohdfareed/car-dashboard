import SwiftUI

extension VehicleSession {
    var fuelPriceStatus: String? {
        guard let local = preferences.localPricing else {
            return preferences.pricePerLiter == nil ? nil : "Manual"
        }
        guard let price = local.estimate else { return nil }
        guard price.isCurrent(at: .now) else { return "Outdated" }
        return fuelPrices.status == .updated ? "Current" : "Saved"
    }

    var fuelPriceLabel: String {
        guard let price = preferences.effectivePricePerLiter else {
            guard preferences.localPricing != nil else { return "Not set" }
            return fuelPrices.status == .updating ? "Updating…" : "Unavailable"
        }
        let amount = (price * units.litersPerFuelUnit).formatted(
            .currency(code: units.fuelCurrency ?? Locale.current.currency?.identifier ?? "USD")
                .precision(.fractionLength(2...3)))
        return "\(amount)/\(Metric.tripFuel.unit(units))"
    }
}

struct FuelPriceView: View {
    @Environment(VehicleSession.self) private var session
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var session = session
        Form {
            Section {
                Toggle(
                    "Use Local Average",
                    isOn: Binding(
                        get: { session.preferences.localPricing != nil },
                        set: { enabled in
                            if enabled { session.fuelPrices.requestUpdate() }
                            session.preferences.localPricing = enabled ? .init() : nil
                        })
                )
                .accessibilityIdentifier("localPricing")
            } footer: {
                Text(
                    "Use your approximate location to find a weekly U.S. regular gasoline average. Turn this off to use your own price."
                )
            }

            if let local = session.preferences.localPricing {
                localPrice(local.estimate)
            } else {
                Section {
                    LabeledContent("Custom Price") {
                        HStack(spacing: 5) {
                            TextField(
                                "Not set", value: $session.preferences.fuelPrice,
                                format: .number.precision(.fractionLength(0...3))
                            )
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel("Fuel price")
                            Text(
                                "\(Metric.tripCost.unit(session.units))/\(Metric.tripFuel.unit(session.units))"
                            )
                            .foregroundStyle(.secondary)
                            .fixedSize()
                        }
                    }
                } footer: {
                    Text("Used for trip cost and cost to fill, including on the Home Screen.")
                }
            }
        }
        .navigationTitle("Fuel Price")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.immediately)
    }

    private func localPrice(_ price: GasPrice?) -> some View {
        Section {
            if let price {
                LabeledContent("Regular", value: session.fuelPriceLabel)
                LabeledContent("Area", value: price.area)
                LabeledContent("Week of") { Text(price.date, style: .date) }
            }
            switch session.fuelPrices.status {
            case .idle, .updated: EmptyView()
            case .updating:
                HStack {
                    ProgressView()
                    Text("Updating price…")
                }
            case .permission:
                Text(
                    price == nil
                        ? "Allow location access while using the app, or enter a custom price."
                        : "Using the saved average. Allow location access to update it."
                )
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            case .unsupported:
                if let price {
                    Text("No local average here. Using the saved price for \(price.area).")
                } else {
                    Text("No local average is available here. Use a custom price instead.")
                }
            case .unavailable:
                Text(
                    price == nil
                        ? "Couldn’t get a local price. Try again or enter a custom price."
                        : "Couldn’t update. Using the last saved average."
                )
                .foregroundStyle(.secondary)
            }
            Button("Update Now") { session.fuelPrices.requestUpdate() }
                .disabled(session.fuelPrices.status == .updating)
        } footer: {
            Text(
                "The [U.S. Energy Information Administration](https://www.eia.gov/petroleum/gasdiesel/) publishes city, state and regional averages. Prices at the pump may differ."
            )
        }
    }
}
