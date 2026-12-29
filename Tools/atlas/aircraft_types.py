"""Assigns the aircraft types of ICAO to the airframes of the engine.

ICAO publishes the kind of each type, the number and kind of its engines, and its weight class. In `L2J-M`, these are a
landplane, two jet engines and medium. For most types, this tells the airframe. The codes in the rules add what it does
not tell, such as whether a jet carries passengers or weapons.
"""
import collections
import re

# The first rule applies whose description and code match, or whose description matches if it has no codes. `.` stands for
# any character.
AIRFRAMES = [
    ("helicopter", "[GHT].*", ""),
    # A few codes stand for a kind of aircraft instead of a type, and have no description.
    ("helicopter", "-", "GYRO UHEL VFHC"),
    ("lightSingle", "-", "BALL FFLO GLID PARA SHIP ULAC"),
    ("longWing", "L.*", "BTB2 GFLY M17 M55 PRTS Q1 Q4 Q9 SOL. U2 WB57"),
    # Gliders with a small jet engine.
    ("lightSingle", "L1J.*", "A20J JS.J TS1J"),
    ("businessJet", "L1J.*", "DJET EA40 EVIC PA47 SF50 VANT"),
    ("fighter", "L1J.*", ""),
    (
        "fighter",
        "L[2-4]J.*",
        "A10 A3 A37 A6 AJET AT3 ATG1 B1 B2 B21 BUC C22J CKUO CNBR EUFI F1 F111 F117 F14 F15 F18.? F22 F4 F5 F5SA FOUG IL28 "
        "J20 J8. JAGR JH7 KAAN KF21 L15 LTNG M346 ME62 METR MG.. MT2 Q5 RFAL S3 S37 SATA SB05 SR71 SU[1-5]. T160 T2 T22M "
        "T37 T38 T4 T50S TOR TU.. VAUT X55 XB1 Y1.. YK28 YK38 YURO",
    ),
    (
        "jetTransport",
        "[AL].J.*",
        "A124 A148 A158 A178 A225 A50 A743 AN72 B46. BER. C1 C141 C15 C17 C5M? E390 IL76 KC.. KC2 RJ.. Y20",
    ),
    (
        "businessJet",
        "L[2-4]J.*",
        "ASTR BE4. C25. C5.. C6.. C7.. CL[36]. E35L E5.. F2TH F900 FA.. G150 G2.0 GA.C GALX GL.. H25. HA4T HF20 JCOM L29. "
        "LJ.. MU30 PC24 PRM1 S601 SBR. SJ30 WW2.",
    ),
    ("businessJet", "L[23]J-L", ""),
    ("fourEngineAirliner", "L[4-8]J.*", ""),
    ("widebody", "L[23]J-H", ""),
    ("narrowbody", "L[23]J-M", ""),
    ("lightTwin", "L2.*", "B350 BE20 MOSQ P38 P61 P82 TCAT"),
    ("propellerAirliner", "L2T-L", "D228 E110 JS.. JS[13] L410 SW."),
    ("propellerAirliner", "[ALS]2[EPT]-(L/)?M", ""),
    ("propellerTransport", "[ALS][3-8][EPT]-[HM]", ""),
    ("lightTwin", "[ALS][2-8C][EPT].*", ""),
    ("lightSingle", "[ALS]1[EPT].*", ""),
]

# Types that only armed forces fly, for providers that do not know whom an aircraft belongs to.
MILITARY = (
    "A10 A400 B1 B2 B21 B52 C135 C17 C2 C5M? E2 E3.F E390 E6 EUFI F117 F15 F16 F18.? F22 F35 H53S H64 K35. KC.. KC2 MIR2 "
    "NH90 P1 P8 Q1 Q4 R135 RFAL SB39 SUCO TIGR TOR UH1Y V22 VF35 W135 WZ10 Y20"
)


def descriptions(models):
    """The description of each type. Where the models differ, the most common one counts."""
    counts = collections.defaultdict(collections.Counter)
    for model in models:
        kind = model["SpeciesCode"] + model["Engines"] + model["EngineTypeCode"]
        counts[model["ICAO"]][f"{kind}-{model['WakeTurbulenceCode']}"] += 1
    return {code: count.most_common(1)[0][0] for code, count in counts.items()}


def classified(models):
    """Returns the code, the airframe and whether it is military for each type with a known airframe."""
    rules = [(airframe, description, codes.split()) for airframe, description, codes in AIRFRAMES]
    unused = {pattern for _, _, codes in rules for pattern in codes} | set(MILITARY.split())

    def matches(code, patterns):
        matching = {pattern for pattern in patterns if re.fullmatch(pattern, code)}
        unused.difference_update(matching)
        return bool(matching)

    types = []
    for code, description in sorted(descriptions(models).items()):
        for airframe, kind, codes in rules:
            if re.fullmatch(kind, description) and (not codes or matches(code, codes)):
                types.append((code, airframe, matches(code, MILITARY.split())))
                break
    if unused:
        raise SystemExit(f"No type matches {', '.join(sorted(unused))}.")
    return types
