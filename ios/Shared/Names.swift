import Foundation

/// Turns ICAO type codes and callsign prefixes into names people recognise.
enum Names {
    static func type(_ code: String, _ desc: String) -> String {
        if let n = types[code] { return n }
        if !desc.isEmpty { return title(desc) }
        return code.isEmpty ? "Unknown type" : code
    }

    /// Only airline style callsigns (three letters then a digit) have an operator.
    static func airline(_ call: String) -> String {
        let c = Array(call)
        guard c.count >= 4, c[3].isNumber else { return "" }
        let code = String(c[0..<3])
        return airlines[code] ?? more[code] ?? ""
    }

    /// The long list, shared with the Android app. The names above it win.
    private static let more: [String: String] = {
        guard let u = Bundle.main.url(forResource: "airlines", withExtension: "txt"), let s = try? String(contentsOf: u, encoding: .utf8) else { return [:] }
        var out: [String: String] = [:]
        for l in s.split(separator: "\n") {
            let p = l.split(separator: "|", maxSplits: 1)
            if p.count == 2, p[0].count == 3, out[String(p[0])] == nil { out[String(p[0])] = p[1].trimmingCharacters(in: .whitespaces) }
        }
        return out
    }()

    private static func title(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).map { w in
            w.count > 3 && w.allSatisfy { $0 >= "A" && $0 <= "Z" } ? w.prefix(1) + w.dropFirst().lowercased() : String(w)
        }.joined(separator: " ")
    }

    private static let types: [String: String] = [
        "A19N": "Airbus A319neo", "A20N": "Airbus A320neo", "A21N": "Airbus A321neo", "A306": "Airbus A300",
        "A310": "Airbus A310", "A318": "Airbus A318", "A319": "Airbus A319", "A320": "Airbus A320",
        "A321": "Airbus A321", "A332": "Airbus A330-200", "A333": "Airbus A330-300", "A337": "Airbus Beluga XL",
        "A338": "Airbus A330-800", "A339": "Airbus A330-900", "A342": "Airbus A340-200", "A343": "Airbus A340-300",
        "A345": "Airbus A340-500", "A346": "Airbus A340-600", "A359": "Airbus A350-900", "A35K": "Airbus A350-1000",
        "A388": "Airbus A380", "A3ST": "Airbus Beluga", "A400": "Airbus A400M Atlas", "BCS1": "Airbus A220-100",
        "BCS3": "Airbus A220-300", "B712": "Boeing 717", "B733": "Boeing 737-300", "B734": "Boeing 737-400",
        "B735": "Boeing 737-500", "B736": "Boeing 737-600", "B737": "Boeing 737-700", "B738": "Boeing 737-800",
        "B739": "Boeing 737-900", "B37M": "Boeing 737 MAX 7", "B38M": "Boeing 737 MAX 8", "B39M": "Boeing 737 MAX 9",
        "B3XM": "Boeing 737 MAX 10", "B744": "Boeing 747-400", "B748": "Boeing 747-8", "B752": "Boeing 757-200",
        "B753": "Boeing 757-300", "B762": "Boeing 767-200", "B763": "Boeing 767-300", "B764": "Boeing 767-400",
        "B772": "Boeing 777-200", "B77L": "Boeing 777F", "B773": "Boeing 777-300", "B77W": "Boeing 777-300ER",
        "B788": "Boeing 787-8", "B789": "Boeing 787-9", "B78X": "Boeing 787-10", "MD11": "McDonnell Douglas MD-11",
        "AT43": "ATR 42", "AT45": "ATR 42", "AT46": "ATR 42", "AT72": "ATR 72",
        "AT75": "ATR 72", "AT76": "ATR 72", "DH8A": "Dash 8-100", "DH8C": "Dash 8-300",
        "DH8D": "Dash 8 Q400", "CRJ2": "Bombardier CRJ200", "CRJ7": "Bombardier CRJ700", "CRJ9": "Bombardier CRJ900",
        "CRJX": "Bombardier CRJ1000", "E135": "Embraer 135", "E145": "Embraer 145", "E170": "Embraer 170",
        "E75L": "Embraer 175", "E75S": "Embraer 175", "E190": "Embraer 190", "E195": "Embraer 195",
        "E290": "Embraer E190-E2", "E295": "Embraer E195-E2", "SB20": "Saab 2000", "SF34": "Saab 340",
        "JS41": "Jetstream 41", "D228": "Dornier 228", "DHC6": "Twin Otter", "BN2P": "Britten-Norman Islander",
        "C130": "Lockheed C-130 Hercules", "C30J": "Lockheed C-130J Hercules", "C17": "Boeing C-17 Globemaster", "P8": "Boeing P-8 Poseidon",
        "K35R": "Boeing KC-135", "EUFI": "Eurofighter Typhoon", "F35": "Lockheed F-35 Lightning", "F15": "Boeing F-15",
        "HAWK": "BAE Hawk", "TEX2": "Texan T-6", "G120": "Grob G120", "G115": "Grob Tutor",
        "SPIT": "Supermarine Spitfire", "LANC": "Avro Lancaster", "V22": "V-22 Osprey", "C152": "Cessna 152",
        "C172": "Cessna 172", "C182": "Cessna 182", "C208": "Cessna Caravan", "P28A": "Piper PA-28",
        "PA34": "Piper Seneca", "DA40": "Diamond DA40", "DA42": "Diamond DA42", "SR20": "Cirrus SR20",
        "SR22": "Cirrus SR22", "PC12": "Pilatus PC-12", "PC24": "Pilatus PC-24", "BE20": "Beech King Air 200",
        "B350": "Beech King Air 350", "C25A": "Cessna Citation CJ2", "C25B": "Cessna Citation CJ3", "C510": "Cessna Citation Mustang",
        "C56X": "Cessna Citation Excel", "C68A": "Cessna Citation Latitude", "E55P": "Embraer Phenom 300", "E50P": "Embraer Phenom 100",
        "GLF5": "Gulfstream V", "GLF6": "Gulfstream G650", "GLEX": "Bombardier Global Express", "CL35": "Bombardier Challenger 350",
        "CL60": "Bombardier Challenger 600", "EC35": "Airbus H135 helicopter", "EC45": "Airbus H145 helicopter", "H145": "Airbus H145 helicopter",
        "A139": "AW139 helicopter", "A169": "AW169 helicopter", "S92": "Sikorsky S-92 helicopter", "R22": "Robinson R22 helicopter",
        "R44": "Robinson R44 helicopter", "R66": "Robinson R66 helicopter", "H47": "Boeing Chinook", "H64": "Boeing Apache",
        "GLID": "Glider"]

    private static let airlines: [String: String] = [
        "EXS": "Jet2", "RYR": "Ryanair", "RUK": "Ryanair UK", "EZY": "easyJet",
        "EJU": "easyJet Europe", "BAW": "British Airways", "SHT": "British Airways", "CFE": "BA CityFlyer",
        "EFW": "BA EuroFlyer", "TOM": "TUI", "VIR": "Virgin Atlantic", "LOG": "Loganair",
        "EIN": "Aer Lingus", "EAI": "Emerald Airlines", "KLM": "KLM", "AFR": "Air France",
        "DLH": "Lufthansa", "EWG": "Eurowings", "SWR": "Swiss", "AUA": "Austrian",
        "BEL": "Brussels Airlines", "SAS": "SAS", "FIN": "Finnair", "NOZ": "Norwegian",
        "NSZ": "Norwegian", "IBE": "Iberia", "VLG": "Vueling", "TAP": "TAP Air Portugal",
        "ITY": "ITA Airways", "LOT": "LOT Polish", "WZZ": "Wizz Air", "WUK": "Wizz Air UK",
        "WMT": "Wizz Air Malta", "ICE": "Icelandair", "THY": "Turkish Airlines", "PGT": "Pegasus",
        "SXS": "SunExpress", "AEE": "Aegean", "CSA": "Czech Airlines", "UAE": "Emirates",
        "QTR": "Qatar Airways", "ETD": "Etihad", "SVA": "Saudia", "ELY": "El Al",
        "MSR": "EgyptAir", "RAM": "Royal Air Maroc", "ETH": "Ethiopian", "AIC": "Air India",
        "IGO": "IndiGo", "SIA": "Singapore Airlines", "CPA": "Cathay Pacific", "QFA": "Qantas",
        "CCA": "Air China", "CES": "China Eastern", "CSN": "China Southern", "CHH": "Hainan Airlines",
        "JAL": "Japan Airlines", "ANA": "ANA", "KAL": "Korean Air", "AAL": "American Airlines",
        "UAL": "United", "DAL": "Delta", "JBU": "JetBlue", "ACA": "Air Canada",
        "TSC": "Air Transat", "WJA": "WestJet", "FDX": "FedEx", "UPS": "UPS",
        "DHK": "DHL Air UK", "BCS": "DHL", "GEC": "Lufthansa Cargo", "CLX": "Cargolux",
        "TAY": "ASL Airlines", "ABR": "ASL Airlines", "NPT": "West Atlantic", "RRR": "Royal Air Force",
        "RCH": "US Air Force", "HLE": "Air ambulance", "UKP": "Police", "NJE": "NetJets",
        "AUR": "Aurigny", "BLX": "TUI", "TRA": "Transavia", "TVF": "Transavia France",
        "AWC": "Titan Airways", "EZS": "easyJet Switzerland", "KLC": "KLM Cityhopper", "CLH": "Lufthansa CityLine",
        "VOE": "Volotea", "IBS": "Iberia Express", "BTI": "airBaltic", "EDW": "Edelweiss",
        "CTN": "Croatia Airlines", "TVS": "Smartwings", "GAF": "German Air Force", "SWN": "West Atlantic",
        "BGA": "Airbus Transport", "MMZ": "euroAtlantic", "SRR": "Maersk Air Cargo", "KMM": "KM Malta Airlines",
        "LGL": "Luxair", "WIF": "Wideroe"]
}
