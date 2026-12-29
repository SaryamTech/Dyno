import Foundation

public struct SymbolEntry: Identifiable, Sendable {
    public var text, name, group: String
    public let search: SearchEntry
    public var id: String { text }
}

/// Emoji and symbols, named by the Unicode data that comes with Swift. The extra search words are Dyno's own.
public enum SymbolCatalog {
    public static let all: [SymbolEntry] = {
        var found: [SymbolEntry] = []
        var seen: Set<String> = []
        func add(_ text: String, _ name: String, _ group: String) {
            guard !name.isEmpty, seen.insert(text).inserted else { return }
            let name = name.prefix(1).uppercased() + name.dropFirst()
            found.append(SymbolEntry(text: text, name: name, group: group, search: SearchEntry(title: name, keywords: (words[text] ?? "").split(separator: ",").map(String.init) + [group])))
        }
        for (group, ranges) in emojiGroups {
            for value in ranges.joined() {
                guard let scalar = Unicode.Scalar(value), scalar.properties.isEmoji, !scalar.properties.isEmojiModifier, !(0x1F1E6...0x1F1FF).contains(value) else { continue }
                add(scalar.properties.isEmojiPresentation ? String(scalar) : String(scalar) + "\u{FE0F}", name(scalar), group)
            }
            for (text, name) in sequences[group] ?? [] { add(text, name, group) }
        }
        let english = Locale(identifier: "en")
        let flags = Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 && $0.allSatisfy(\.isLetter) && !["AC", "CP", "DG", "CQ"].contains($0) }
            .compactMap { code in english.localizedString(forRegionCode: code).map { (code, $0) } }.sorted { $0.1 < $1.1 }
        for (code, name) in flags { add(String(String.UnicodeScalarView(code.unicodeScalars.compactMap { Unicode.Scalar(0x1F1A5 + $0.value) })), "Flag: \(name)", "Flags") }
        for (group, ranges) in symbolGroups {
            for value in ranges.joined() {
                guard let scalar = Unicode.Scalar(value), scalar.properties.generalCategory != .unassigned, !scalar.properties.isEmojiPresentation else { continue }
                add(String(scalar), name(scalar), group)
            }
        }
        return found
    }()

    private static func name(_ scalar: Unicode.Scalar) -> String { (scalar.properties.name ?? scalar.properties.nameAlias ?? "").lowercased() }

    private static let emojiGroups: [(String, [ClosedRange<UInt32>])] = [
        ("Smileys", [0x1F600...0x1F64F, 0x1F910...0x1F917, 0x1F920...0x1F92F, 0x1F970...0x1F97A, 0x1FAE0...0x1FAE9, 0x2639...0x263A, 0x1F479...0x1F47F, 0x1F47B...0x1F47D, 0x1F480...0x1F480, 0x1F4A9...0x1F4A9]),
        ("Hearts", [0x2764...0x2764, 0x1F493...0x1F49F, 0x1F9E1...0x1F9E1, 0x1F90D...0x1F90E, 0x1FA75...0x1FA77]),
        ("People", [0x1F440...0x1F478, 0x1F481...0x1F487, 0x1F574...0x1F575, 0x1F57A...0x1F57A, 0x1F590...0x1F590, 0x1F595...0x1F596, 0x261D...0x261D, 0x270A...0x270D, 0x1F90C...0x1F90F, 0x1F918...0x1F91F, 0x1F930...0x1F93E, 0x1F9B4...0x1F9BB, 0x1F9CD...0x1F9DF, 0x1FAC0...0x1FAC5, 0x1FAF0...0x1FAF8]),
        ("Animals and nature", [0x1F400...0x1F43F, 0x1F330...0x1F344, 0x1F980...0x1F9AE, 0x1FAB0...0x1FABF, 0x1FACE...0x1FACF, 0x1F490...0x1F490, 0x2618...0x2618, 0x1F54A...0x1F54A, 0x1F577...0x1F578]),
        ("Food and drink", [0x1F345...0x1F37F, 0x1F950...0x1F96F, 0x1F9C0...0x1F9CB, 0x1FAD0...0x1FADB, 0x1F382...0x1F382, 0x2615...0x2615]),
        ("Weather and sky", [0x2600...0x2604, 0x26A1...0x26A1, 0x26C4...0x26C8, 0x2744...0x2744, 0x2B50...0x2B50, 0x1F300...0x1F321, 0x1F324...0x1F32C, 0x1FA90...0x1FA90]),
        ("Travel and places", [0x1F680...0x1F6C5, 0x1F6CB...0x1F6FC, 0x1F3D4...0x1F3DF, 0x1F3E0...0x1F3F0, 0x1F5FA...0x1F5FF, 0x26EA...0x26F5, 0x26FA...0x26FA, 0x26FD...0x26FD, 0x2708...0x2708, 0x2693...0x2693]),
        ("Activities", [0x1F380...0x1F3D3, 0x1F3F3...0x1F3FA, 0x1F93F...0x1F94F, 0x1FA70...0x1FA74, 0x1FA80...0x1FA88, 0x26BD...0x26BE, 0x26F7...0x26F9, 0x1F0CF...0x1F0CF, 0x1F004...0x1F004, 0x2660...0x2668, 0x265F...0x265F]),
        ("Objects", [0x1F488...0x1F48F, 0x1F491...0x1F492, 0x1F4A0...0x1F4FD, 0x1F4FF...0x1F53D, 0x1F549...0x1F54E, 0x1F56F...0x1F573, 0x1F576...0x1F576, 0x1F579...0x1F579, 0x1F587...0x1F58D, 0x1F5A5...0x1F5F3, 0x1F97B...0x1F97F, 0x1F9AF...0x1F9AF, 0x1F9BA...0x1F9BC, 0x1F9E0...0x1F9FF, 0x1FA78...0x1FA7C, 0x1FA91...0x1FAAF, 0x231A...0x231B, 0x23F0...0x23F3, 0x260E...0x260E, 0x2692...0x26B1, 0x2702...0x2702, 0x2709...0x2709, 0x270F...0x2712]),
        ("Signs", [0x00A9...0x00AE, 0x203C...0x2049, 0x2122...0x21AA, 0x23CF...0x23FA, 0x25AA...0x25FE, 0x2611...0x2611, 0x2620...0x2638, 0x2640...0x2653, 0x267B...0x267F, 0x26AA...0x26AB, 0x26CE...0x26D4, 0x2705...0x2705, 0x2714...0x2763, 0x2795...0x27BF, 0x2934...0x2B1C, 0x2B55...0x2B55, 0x3030...0x3299, 0x1F170...0x1F251, 0x1F55B...0x1F567, 0x1F550...0x1F55A, 0x1F7E0...0x1F7F0])
    ]
    private static let symbolGroups: [(String, [ClosedRange<UInt32>])] = [
        ("Punctuation", [0x2010...0x2027, 0x2030...0x205E, 0x00A1...0x00BF]),
        ("Currency", [0x0024...0x0024, 0x00A2...0x00A5, 0x20A0...0x20C0]),
        ("Mathematics", [0x002B...0x002B, 0x003C...0x003E, 0x00D7...0x00D7, 0x00F7...0x00F7, 0x2200...0x22FF, 0x2150...0x215E, 0x2070...0x209C, 0x2100...0x214F]),
        ("Arrows", [0x2190...0x21FF, 0x27F5...0x27FF]),
        ("Keyboard and technical", [0x2300...0x23FF, 0xF8FF...0xF8FF]),
        ("Shapes", [0x2500...0x257F, 0x2580...0x259F, 0x25A0...0x25FF, 0x2605...0x2606, 0x2700...0x27BF]),
        ("Greek", [0x0391...0x03C9])
    ]
    private static let sequences: [String: [(String, String)]] = [
        "Hearts": [("❤️‍🔥", "heart on fire"), ("❤️‍🩹", "mending heart")],
        "Smileys": [("😮‍💨", "face exhaling"), ("😵‍💫", "face with spiral eyes"), ("😶‍🌫️", "face in clouds"), ("🙂‍↔️", "head shaking horizontally"), ("🙂‍↕️", "head shaking vertically")],
        "People": [
            ("👨‍💻", "man technologist"), ("👩‍💻", "woman technologist"), ("🧑‍💻", "technologist"), ("👨‍🔧", "man mechanic"), ("👩‍🔧", "woman mechanic"), ("👨‍🔬", "man scientist"), ("👩‍🔬", "woman scientist"),
            ("👨‍🏫", "man teacher"), ("👩‍🏫", "woman teacher"), ("👨‍🎨", "man artist"), ("👩‍🎨", "woman artist"), ("👨‍🚀", "man astronaut"), ("👩‍🚀", "woman astronaut"), ("👨‍🍳", "man cook"), ("👩‍🍳", "woman cook"),
            ("👨‍👩‍👧", "family, one girl"), ("👨‍👩‍👦", "family, one boy"), ("👨‍👩‍👧‍👦", "family, girl and boy"), ("🤷‍♂️", "man shrugging"), ("🤷‍♀️", "woman shrugging"), ("🤦‍♂️", "man facepalming"), ("🤦‍♀️", "woman facepalming"),
            ("🏃‍♂️", "man running"), ("🏃‍♀️", "woman running"), ("🧑‍🤝‍🧑", "people holding hands")
        ],
        "Animals and nature": [("🐻‍❄️", "polar bear"), ("🐈‍⬛", "black cat"), ("🐦‍⬛", "black bird"), ("🐕‍🦺", "service dog")],
        "Activities": [("🏳️‍🌈", "rainbow flag"), ("🏳️‍⚧️", "transgender flag"), ("🏴‍☠️", "pirate flag")]
    ]
    private static let words: [String: String] = [
        "😀": "happy,smile", "😂": "lol,laugh,funny,haha", "🤣": "lol,rofl,laugh", "😊": "happy,smile,blush", "😍": "love,crush", "🥰": "love,adore", "😘": "kiss,love", "😉": "wink", "😎": "cool", "🤔": "think,hmm,wonder",
        "😅": "sweat,phew,nervous", "😭": "cry,sob,sad", "😢": "cry,sad", "😡": "angry,mad", "😠": "angry", "🤯": "mind blown,wow", "😱": "scared,shock,omg", "😴": "sleep,tired", "🥱": "yawn,bored,tired", "🤒": "sick,ill,fever", "🤢": "sick,gross",
        "🥳": "party,celebrate,birthday", "🙄": "eye roll,whatever", "😬": "awkward,cringe", "🤗": "hug", "🤫": "quiet,secret,shh", "🫡": "yes sir,respect", "🫠": "melt,hot,embarrassed", "🙃": "irony,silly", "😇": "angel,innocent", "🤓": "nerd,geek", "🤡": "joke", "💀": "dead,dying",
        "👍": "yes,ok,like,good,approve,plus one", "👎": "no,dislike,bad,minus one", "👏": "applause,bravo,well done", "🙏": "please,thanks,pray,hope", "🙌": "hooray,praise,celebrate", "👋": "hello,hi,bye", "🤝": "deal,agree", "💪": "strong,muscle,gym", "👀": "look,see,watching", "🤞": "luck,hope", "👌": "ok,perfect", "✌️": "peace", "🤙": "call me", "🫶": "love,heart hands", "🧠": "smart,think",
        "❤️": "love,like,red", "💔": "sad,breakup", "🔥": "hot,lit,great", "💯": "perfect,score,agree", "✨": "shiny,new,magic", "⭐": "favourite,favorite,rating", "🎉": "party,congratulations,celebrate,launch", "🎂": "birthday", "🎁": "present,birthday", "🚀": "launch,ship,fast,deploy", "✅": "done,yes,ok,tick", "❌": "no,wrong,delete", "⚠️": "caution,careful", "🚨": "alert,urgent", "❗": "important", "❓": "question", "💡": "idea", "🐛": "insect,defect", "🔧": "fix,repair,tool", "🔨": "build,tool",
        "📌": "pin", "📎": "attach", "📝": "note,write,edit", "📅": "date,schedule", "📈": "up,growth,graph", "📉": "down,loss,graph", "🔍": "search,find", "🔒": "secure,private", "🔑": "password", "🗑️": "bin,delete,trash", "📧": "mail", "✉️": "mail,letter", "☎️": "phone,call", "📱": "phone,iphone", "💻": "computer,mac", "⏰": "clock,wake", "⏳": "wait,time", "💰": "money", "💸": "money,spend", "🏆": "win,winner", "🥇": "first,win",
        "☕": "coffee,tea,break", "🍵": "tea,chai", "🍺": "beer,drink", "🍷": "wine,drink", "🍕": "pizza,lunch", "🍔": "burger,lunch", "🍛": "biryani,curry,rice", "🎧": "music", "🎵": "music,song", "☀️": "sunny,weather", "🌧️": "rain,weather", "🌈": "pride", "🌍": "world,earth", "🏠": "home", "✈️": "flight,travel,plane", "🚗": "car,drive", "🦖": "dinosaur,dino,dyno", "🦕": "dinosaur,dino,dyno",
        "⌘": "command,cmd", "⌥": "option,alt", "⇧": "shift", "⌃": "control,ctrl", "⎋": "escape,esc", "⌫": "backspace,delete", "⏎": "return,enter", "↩": "return,enter", "⇥": "tab", "": "apple logo", "—": "em dash", "–": "en dash", "…": "ellipsis,dots", "•": "bullet", "°": "degree", "×": "multiply,times", "÷": "divide", "±": "plus minus", "≈": "about,approximately", "≠": "not equal", "≤": "less or equal", "≥": "greater or equal", "∞": "infinity", "√": "root", "€": "euro", "£": "pound", "¥": "yen", "₹": "rupee,inr", "µ": "micro", "Ω": "ohm,resistance", "½": "half", "→": "right arrow", "←": "left arrow", "↑": "up arrow", "↓": "down arrow", "✓": "tick,check"
    ]
}
