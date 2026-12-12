import Foundation

/// Inflection by generation: the lexicon names each expression's lemma, and every form a lemma
/// can take is generated from it, irregular forms from a table and regular ones by rule. Matching
/// then compares surface forms only, so no word is ever stemmed into something it is not.
/// Generation may produce a few forms English never uses ("openning"); they are harmless because
/// they never occur in text.
enum EnglishMorphology {
    /// Every form of a verb lemma: base, third person, past, past participle and present participle.
    static func verbForms(_ lemma: String) -> Set<String> {
        if let forms = irregular[lemma] { return Set(forms + [lemma] + regularPresent(lemma)) }
        var forms: Set<String> = [lemma]
        forms.formUnion(regularPresent(lemma))
        forms.formUnion(regularPast(lemma))
        return forms
    }

    /// Singular and plural of a noun, for the few lexicon nouns marked as inflecting.
    static func nounForms(_ lemma: String) -> Set<String> {
        [lemma, thirdPerson(lemma)]
    }

    private static func regularPresent(_ lemma: String) -> [String] {
        var forms = [thirdPerson(lemma)]
        forms.append(contentsOf: participles(lemma))
        return forms
    }

    private static func thirdPerson(_ word: String) -> String {
        if ["s", "x", "z", "ch", "sh", "o"].contains(where: word.hasSuffix) { return word + "es" }
        if word.hasSuffix("y"), let before = word.dropLast().last, !vowels.contains(before) {
            return word.dropLast() + "ies"
        }
        return word + "s"
    }

    private static func participles(_ word: String) -> [String] {
        if word.hasSuffix("ie") { return [word.dropLast(2) + "ying"] }
        if word.hasSuffix("e"), !word.hasSuffix("ee"), !word.hasSuffix("ye"), !word.hasSuffix("oe"), word.count > 2 {
            return [word.dropLast() + "ing"]
        }
        if word.hasSuffix("c") { return [word + "king", word + "ing"] }
        return doubles(word) ? [word + "ing", word + String(word.last!) + "ing"] : [word + "ing"]
    }

    private static func regularPast(_ word: String) -> [String] {
        if word.hasSuffix("e") { return [word + "d"] }
        if word.hasSuffix("y"), let before = word.dropLast().last, !vowels.contains(before) {
            return [word.dropLast() + "ied"]
        }
        if word.hasSuffix("c") { return [word + "ked", word + "ed"] }
        return doubles(word) ? [word + "ed", word + String(word.last!) + "ed"] : [word + "ed"]
    }

    /// Ends consonant-vowel-consonant, so the final consonant may double: stop → stopped.
    private static func doubles(_ word: String) -> Bool {
        let letters = Array(word)
        guard letters.count >= 3, let last = letters.last, !"wxy".contains(last) else { return false }
        return !vowels.contains(last) && vowels.contains(letters[letters.count - 2]) && !vowels.contains(letters[letters.count - 3])
    }

    private static let vowels: Set<Character> = ["a", "e", "i", "o", "u"]

    /// Past, past participle and other irregular forms. Regular present forms are added by rule.
    static let irregular: [String: [String]] = [
        "be": ["am", "is", "are", "was", "were", "been", "being", "'m", "'s", "'re"],
        "have": ["has", "had", "having", "'ve", "'d"],
        "do": ["does", "did", "done", "doing"],
        "go": ["goes", "went", "gone", "going"],
        "arise": ["arose", "arisen"], "awake": ["awoke", "awoken"], "bear": ["bore", "borne", "born"],
        "beat": ["beaten"], "become": ["became"], "begin": ["began", "begun", "beginning"],
        "bend": ["bent"], "bet": ["betting"], "bid": ["bidding"], "bind": ["bound"], "bite": ["bit", "bitten"],
        "bleed": ["bled"], "blow": ["blew", "blown"], "break": ["broke", "broken"], "breed": ["bred"],
        "bring": ["brought"], "build": ["built"], "burn": ["burned", "burnt"], "burst": ["bursting"],
        "buy": ["bought"], "cast": ["casting"], "catch": ["caught"], "choose": ["chose", "chosen"],
        "cling": ["clung"], "come": ["came"], "cost": ["costing"], "creep": ["crept"], "cut": ["cutting"],
        "deal": ["dealt"], "dig": ["dug", "digging"], "draw": ["drew", "drawn"], "dream": ["dreamed", "dreamt"],
        "drink": ["drank", "drunk"], "drive": ["drove", "driven"], "dwell": ["dwelt", "dwelled"],
        "eat": ["ate", "eaten"], "fall": ["fell", "fallen"], "feed": ["fed"], "feel": ["felt"],
        "fight": ["fought"], "find": ["found"], "flee": ["fled"], "fling": ["flung"], "fly": ["flew", "flown"],
        "forbid": ["forbade", "forbidden"], "forget": ["forgot", "forgotten", "forgetting"],
        "forgive": ["forgave", "forgiven"], "freeze": ["froze", "frozen"], "get": ["got", "gotten", "getting"],
        "give": ["gave", "given"], "grind": ["ground"], "grow": ["grew", "grown"], "hang": ["hung", "hanged"],
        "hear": ["heard"], "hide": ["hid", "hidden"], "hit": ["hitting"], "hold": ["held"], "hurt": ["hurting"],
        "keep": ["kept"], "kneel": ["knelt", "kneeled"], "know": ["knew", "known"], "lay": ["laid"],
        "lead": ["led"], "lean": ["leaned", "leant"], "leap": ["leaped", "leapt"], "learn": ["learned", "learnt"],
        "leave": ["left"], "lend": ["lent"], "let": ["letting"], "lie": ["lay", "lain", "lying", "lied"],
        "light": ["lit", "lighted"], "lose": ["lost"], "make": ["made"], "mean": ["meant"], "meet": ["met"],
        "mistake": ["mistook", "mistaken"], "overcome": ["overcame"], "pay": ["paid"], "plead": ["pleaded", "pled"],
        "prove": ["proved", "proven"], "put": ["putting"], "quit": ["quitting"], "read": ["reading"],
        "rid": ["ridding"], "ride": ["rode", "ridden"], "ring": ["rang", "rung"], "rise": ["rose", "risen"],
        "run": ["ran", "running"], "say": ["said"], "see": ["saw", "seen"], "seek": ["sought"], "sell": ["sold"],
        "send": ["sent"], "set": ["setting"], "sew": ["sewed", "sewn"], "shake": ["shook", "shaken"],
        "shed": ["shedding"], "shine": ["shone", "shined"], "shoot": ["shot"], "show": ["showed", "shown"],
        "shrink": ["shrank", "shrunk"], "shut": ["shutting"], "sing": ["sang", "sung"], "sink": ["sank", "sunk"],
        "sit": ["sat", "sitting"], "sleep": ["slept"], "slide": ["slid"], "sling": ["slung"], "slit": ["slitting"],
        "smell": ["smelled", "smelt"], "speak": ["spoke", "spoken"], "speed": ["sped", "speeded"],
        "spell": ["spelled", "spelt"], "spend": ["spent"], "spill": ["spilled", "spilt"], "spin": ["spun", "spinning"],
        "spit": ["spat", "spitting"], "split": ["splitting"], "spoil": ["spoiled", "spoilt"], "spread": ["spreading"],
        "spring": ["sprang", "sprung"], "stand": ["stood"], "steal": ["stole", "stolen"], "stick": ["stuck"],
        "sting": ["stung"], "stink": ["stank", "stunk"], "stride": ["strode", "stridden"], "strike": ["struck", "stricken"],
        "string": ["strung"], "strive": ["strove", "striven", "strived"], "swear": ["swore", "sworn"],
        "sweep": ["swept"], "swell": ["swelled", "swollen"], "swim": ["swam", "swum", "swimming"],
        "swing": ["swung"], "take": ["took", "taken"], "teach": ["taught"], "tear": ["tore", "torn"],
        "tell": ["told"], "think": ["thought"], "throw": ["threw", "thrown"], "thrust": ["thrusting"],
        "tread": ["trod", "trodden"], "understand": ["understood"], "undertake": ["undertook", "undertaken"],
        "upset": ["upsetting"], "wake": ["woke", "woken"], "wear": ["wore", "worn"], "weave": ["wove", "woven"],
        "weep": ["wept"], "win": ["won", "winning"], "wind": ["wound"], "withdraw": ["withdrew", "withdrawn"],
        "wring": ["wrung"], "write": ["wrote", "written"], "can": ["could"], "will": ["would"],
        "fit": ["fitted", "fitting"], "wed": ["wedded", "wedding"], "outgrow": ["outgrew", "outgrown"],
        "foresee": ["foresaw", "foreseen"], "oversee": ["oversaw", "overseen"], "overtake": ["overtook", "overtaken"],
        "undergo": ["underwent", "undergone", "undergoes"], "withhold": ["withheld"], "withstand": ["withstood"],
        "uphold": ["upheld"], "outdo": ["outdid", "outdone", "outdoes"], "overdo": ["overdid", "overdone", "overdoes"],
    ]
}
