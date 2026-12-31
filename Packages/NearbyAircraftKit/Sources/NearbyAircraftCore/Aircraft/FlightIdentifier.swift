import Foundation

/// Interprets the names that people use for flights and aircraft.
enum FlightIdentifier {
    /// Converts typed text to a callsign or registration as feeds write it.
    ///
    /// `delta 123`, `DL 0123` and `dal123` become `DAL123`, `n-172sp` becomes `N172SP`, and `d-aima` becomes `D-AIMA`.
    static func parse(_ text: String) -> String {
        var text = text.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == " " || $0 == "-") }
            .trimmingCharacters(in: .whitespaces)
        if let airline = Airlines.telephonyNames.first(where: { text.hasPrefix($0.name + " ") }) {
            text = airline.airline.string + text.dropFirst(airline.name.count)
        }
        text.removeAll { $0 == " " }
        let textWithoutHyphens = text.filter { $0 != "-" }
        if isRegistrationWithoutHyphen(textWithoutHyphens) { return textWithoutHyphens }

        if let (code, number) = ticketNumber(in: text), let airline = Airlines.icaoCodes[code] {
            return airline.string + number
        }
        return text
    }

    /// Returns the callsigns and registrations that a typed text can mean, the most likely one first.
    ///
    /// The atlas knows more airlines than ``parse(_:)``, but their names and codes are ambiguous.
    static func candidates(for text: String) -> [ShortCode] {
        let text = withoutWordFlight(text)
        let query = SearchQuery(text)
        var candidates =
            withPartners([parse(text)], isCertain: false) + callsigns(ofNamedAirline: query).map(\.callsign)
        if let code = query.code {
            candidates.append(code.string)
            // Up to four characters without a space are more likely an aircraft type, such as `A321`.
            if query.words.count > 1 || code.count > 4 { candidates += callsigns(withTicketNumber: code.string) }
        }
        return valid(candidates)
    }

    /// Returns the callsigns and registrations that a flight can have, the most likely one first. Empty if the text does not
    /// name a flight.
    ///
    /// Nobody chooses between these. Unlike ``candidates(for:)``, they only include what matches the whole text, and no partners
    /// whose flight could belong to another airline.
    static func flights(for text: String) -> [ShortCode] {
        let text = withoutWordFlight(text)
        let name = parse(text)
        if ShortCode(name).isAirlineCallsign { return valid(withPartners([name], isCertain: true)) }
        let query = SearchQuery(text)
        var callsigns = callsigns(withTicketNumber: query.words.joined())
        if callsigns.isEmpty {
            callsigns = self.callsigns(ofNamedAirline: query).filter { $0.match.isStart }.map(\.callsign)
        }
        if callsigns.isEmpty || isRegistration(name) { callsigns.insert(name, at: 0) }
        return valid(callsigns).filter { $0.isName && ($0.isLetter(at: 0) || $0.isLetter(at: 1)) }
    }

    static func isRegistration(_ identifier: String) -> Bool {
        identifier.contains("-") || isRegistrationWithoutHyphen(identifier)
    }

    /// Most countries write a hyphen after their prefix, but not the United States, Japan, South Korea, Uzbekistan, Venezuela
    /// and the Dominican Republic.
    private static func isRegistrationWithoutHyphen(_ identifier: String) -> Bool {
        identifier.wholeMatch(of: /N\d\w{0,4}|JA\d\d\w\w|HL\d{4}|UK\d{5}|YV\d{3}\w|HI\d{3,4}/) != nil
    }

    /// Adds the callsigns under which the partners of an airline would fly. Their flights have numbers with four digits.
    ///
    /// - Parameter isCertain: Whether to leave out partners that fly for several airlines.
    private static func withPartners(_ callsigns: [String], isCertain: Bool) -> [String] {
        let complete = callsigns.map(ShortCode.init).filter { $0.isAirlineCallsign && $0.count == 7 }
        let partners = complete.flatMap { callsign -> [String] in
            let number = callsign.dropFirst(3).string
            return Airlines.partners[callsign.prefix(3), default: []]
                .filter { !isCertain || Airlines.sellers(for: $0).count == 1 }
                .map { $0.string + number }
        }
        return callsigns + partners
    }

    /// Many people say `united flight 123`.
    private static func withoutWordFlight(_ text: String) -> String {
        text.replacing(/\bflight\b/.ignoresCase(), with: " ")
    }

    /// Splits the number on a ticket, such as `BA0286`, into the code of the airline and the number in the callsign.
    private static func ticketNumber(in text: String) -> (airline: ShortCode, number: String)? {
        let (code, digits) = (text.prefix(2), text.dropFirst(2))
        guard code.contains(where: \.isLetter), (1...4).contains(digits.count), digits.allSatisfy(\.isNumber),
            let number = Int(digits)
        else { return nil }
        return (ShortCode(code), String(number))
    }

    private static func callsigns(withTicketNumber text: String) -> [String] {
        guard let (code, number) = ticketNumber(in: text) else { return [] }
        return Atlas.bundled.airlines(iata: code).prefix(4).map { $0.icao.string + number }
    }

    /// The callsigns for the name of an airline and a number, such as `british airways 286`.
    private static func callsigns(ofNamedAirline query: SearchQuery) -> [(callsign: String, match: Atlas.Match)] {
        guard query.words.count > 1, let number = query.words.last, number.count <= 4, number.first?.isNumber == true
        else { return [] }
        let name = SearchQuery(query.words.dropLast().joined(separator: " "))
        return Atlas.bundled.airlines(matching: name, limit: 3).map { ($0.airline.icao.string + number, $0.match) }
    }

    /// Leaves out repetitions and texts of an impossible length.
    private static func valid(_ identifiers: [String]) -> [ShortCode] {
        identifiers.filter { (2...ShortCode.capacity).contains($0.utf8.count) }.reduce(into: []) { codes, identifier in
            let code = ShortCode(identifier)
            if !codes.contains(code) { codes.append(code) }
        }
    }
}
