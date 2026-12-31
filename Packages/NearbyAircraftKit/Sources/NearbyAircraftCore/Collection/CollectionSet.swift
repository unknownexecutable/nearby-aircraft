/// Types that belong together, for users who want to complete something.
public enum CollectionSet: String, Sendable, CaseIterable, Identifiable {
    case airbus
    case boeing
    case embraer
    /// Airliners and freighters that need long runways.
    case largest
    case fourEngines
    /// Aircraft with the job to listen, to watch or to warn.
    case reconnaissance
    /// Military types that were already in service when the Cold War ended, and that still fly.
    case coldWar
    /// Propeller aircraft that are older than the jets.
    case classicAirliners
    /// Fighters, bombers and trainers of the Second World War.
    case warbirds
    case helicopters
    case businessJets

    public var id: Self { self }

    /// In the order in which they are shown.
    public var types: [ShortCode] { codes.split(whereSeparator: \.isWhitespace).map { ShortCode($0) } }

    private var codes: String {
        switch self {
        case .airbus:
            """
            BCS1 BCS3 A318 A319 A320 A321 A19N A20N A21N A306 A310 A332 A333 A338 A339 A343 A346 A359 A35K A388 A3ST A337 \
            A400 C295
            """
        case .boeing:
            """
            B712 B722 B732 B733 B734 B735 B736 B737 B738 B739 B37M B38M B39M B742 B744 B748 BLCF B752 B753 B762 B763 B764 \
            B772 B77L B773 B77W B788 B789 B78X
            """
        case .embraer: "E120 E135 E145 E45X E170 E75S E75L E190 E195 E290 E295 E390 E50P E55P E545 E550 E35L"
        case .largest: "A388 B748 B744 B77W B77L A35K A346 A124 C5M C17 B52 MD11 DC10 IL76 BLCF A337 A3ST"
        case .fourEngines:
            "A388 A343 A346 B742 B744 B748 A124 C17 C5M K35R R135 E3TF E6 C130 C30J A400 P3 AN12 IL76 DC6 RJ85 RJ1H B462"
        case .reconnaissance: "U2 R135 W135 WB57 E3TF E3CF E2 E737 P3 P8 Q4 Q9"
        case .coldWar:
            """
            B52 B1 U2 K35R R135 E3TF E6 E2 C130 C5M P3 T38 F5 F16 F18H A4 T28 T33 F86 L39 AJET HAWK MG15 MG17 MG21 \
            MG29 AN2 AN12 AN26 IL76
            """
        case .classicAirliners: "DC3 DC6 C46 CAT AN2 BE18 L12"
        case .warbirds: "P51 P40 P38 P47 P63 CORS TBM B17 B25 B29 B26 SPIT HURI ME09 T6 YAK3 ST75"
        case .helicopters:
            "R22 R44 R66 B06 B407 B429 B505 B412 UH1 AS50 EC30 EC35 EC45 A109 A139 A169 S76 S92 H60 H47 H64 H53S V22"
        case .businessJets:
            """
            SF50 HDJT E50P E55P C510 C525 C25A C25B C25C C56X C68A C680 C700 C750 LJ35 LJ45 LJ60 CL30 CL35 CL60 GLEX GL5T GL7T \
            GALX G280 GLF4 GLF5 GLF6 GA5C GA6C GA7C F2TH F900 FA7X FA8X PC24
            """
        }
    }
}
