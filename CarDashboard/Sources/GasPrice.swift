import Foundation

/// A weekly EIA regular gasoline average. Never persist coordinates or the full address.
struct GasPrice: Codable, Equatable {
    let area: String
    let date: Date
    let dollarsPerGallon: Double

    var pricePerLiter: Double { dollarsPerGallon / DisplayUnits.us.litersPerFuelUnit }

    func isCurrent(at now: Date) -> Bool {
        (0..<(14 * 86_400)).contains(now.timeIntervalSince(date))
    }

    // EIA's published feed contains both gasoline and diesel in one RSS item.
    // Match only the gasoline table, with the most specific area first.
    static func estimate(from data: Data, areas: [String], at now: Date) -> Self? {
        guard data.count <= 64 * 1024, let feed = String(data: data, encoding: .isoLatin1),
            let title = feed.firstMatch(of: #/<title>Data For (\d{2}/\d{2}/\d{2})</title>/#),
            let start = feed.range(of: "Regular Gasoline Retail Price"),
            let end = feed.range(of: "On-Highway Diesel Fuel Retail Price"),
            start.upperBound < end.lowerBound
        else { return nil }
        let table = feed[start.upperBound..<end.lowerBound]
        guard table.contains("Dollars per Gallon") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MM/dd/yy"
        guard let date = formatter.date(from: String(title.1)) else { return nil }
        let rows = table.matches(
            of: #/(?:\s|>)(\d{1,2}\.\d{1,3})\s+\.{2,}\s+([A-Za-z. ]+?)\s*<br\s*/?>/#)
        for area in areas {
            guard let row = rows.first(where: { $0.2 == area }),
                let price = Double(row.1), price.isFinite, price > 0
            else { continue }
            let result = Self(area: area, date: date, dollarsPerGallon: price)
            return result.isCurrent(at: now) ? result : nil
        }
        return nil
    }

    // MapKit's short U.S. context is "City, ST". Only match known city/state pairs.
    static func areas(country: String?, cityWithState: String?) -> [String] {
        guard country == "US", let cityWithState,
            let separator = cityWithState.lastIndex(of: ",")
        else { return [] }
        let state = cityWithState[separator...].dropFirst().trimmingCharacters(in: .whitespaces)
        let cities = [
            "Boston, MA": "Boston", "Chicago, IL": "Chicago", "Cleveland, OH": "Cleveland",
            "Denver, CO": "Denver", "Houston, TX": "Houston", "Los Angeles, CA": "Los Angeles",
            "Miami, FL": "Miami", "New York, NY": "New York City",
            "San Francisco, CA": "San Francisco", "Seattle, WA": "Seattle",
        ]
        let states = [
            "CA": "California", "CO": "Colorado", "FL": "Florida", "MA": "Massachusetts",
            "MN": "Minnesota", "NY": "New York", "OH": "Ohio", "TX": "Texas", "WA": "Washington",
        ]
        // https://www.eia.gov/petroleum/weekly/includes/padds.php
        let region: String
        switch state {
        case "CT", "ME", "MA", "NH", "RI", "VT": region = "New England"
        case "DE", "DC", "MD", "NJ", "NY", "PA": region = "Central Atlantic"
        case "FL", "GA", "NC", "SC", "VA", "WV": region = "Lower Atlantic"
        case "IL", "IN", "IA", "KS", "KY", "MI", "MN", "MO", "NE", "ND", "OH", "OK", "SD", "TN",
            "WI":
            region = "Midwest"
        case "AL", "AR", "LA", "MS", "NM", "TX": region = "Gulf Coast"
        case "CO", "ID", "MT", "UT", "WY": region = "Rocky Mountain"
        case "CA": region = "West Coast"
        case "AK", "AZ", "HI", "NV", "OR", "WA": region = "West Coast less California"
        default: return []
        }
        return [cities[cityWithState], states[state], region].compactMap { $0 }
    }
}
