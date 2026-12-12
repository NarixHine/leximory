/// Closed word classes and a few small open-class lists. They let the matcher tell an object from a
/// preposition's complement or a clause, and decide which words may trigger an expansion.
enum EnglishWordClasses {
    static let determiners: Set<String> = [
        "a", "an", "the", "this", "that", "these", "those", "some", "any", "no", "every", "each", "either",
        "neither", "another", "other", "such", "what", "which", "whose", "much", "many", "more", "most",
        "few", "fewer", "little", "less", "several", "all", "both", "half", "enough",
    ]
    static let possessiveDeterminers: Set<String> = ["my", "your", "his", "her", "its", "our", "their", "one's", "thy"]
    static let reflexives: Set<String> = [
        "myself", "yourself", "himself", "herself", "itself", "ourselves", "yourselves", "themselves", "oneself",
    ]
    static let subjectPronouns: Set<String> = ["i", "he", "she", "we", "they", "i'm", "he's", "she's", "we're", "they're"]
    static let objectPronouns: Set<String> = [
        "me", "you", "him", "her", "us", "them", "someone", "somebody", "anyone", "anybody", "everyone",
        "everybody", "nobody", "no-one",
    ]
    static let prepositions: Set<String> = [
        "of", "in", "on", "at", "to", "for", "by", "with", "from", "into", "onto", "upon", "about", "above",
        "across", "after", "against", "along", "among", "amongst", "around", "as", "before", "behind", "below",
        "beneath", "beside", "besides", "between", "beyond", "despite", "down", "during", "except", "inside",
        "like", "near", "off", "out", "outside", "over", "past", "per", "since", "than", "through",
        "throughout", "till", "toward", "towards", "under", "underneath", "unlike", "until", "up", "via",
        "within", "without", "amid", "regarding", "concerning",
    ]
    static let conjunctions: Set<String> = ["and", "or", "but", "nor", "yet", "so", "&"]
    static let subordinators: Set<String> = [
        "that", "which", "who", "whom", "whose", "because", "if", "when", "whenever", "while", "whilst",
        "although", "though", "unless", "whether", "where", "wherever", "why", "how", "once", "whereas",
    ]
    static let auxiliaries: Set<String> = [
        "is", "am", "are", "was", "were", "be", "been", "being", "has", "have", "had", "do", "does", "did",
        "will", "would", "shall", "should", "can", "could", "may", "might", "must", "ought", "'s", "'re",
        "'ve", "'d", "'ll", "'m",
    ]
    /// Adverbs that can follow an intransitive phrasal verb where an object would otherwise stand.
    static let adverbs: Set<String> = [
        "again", "now", "then", "there", "here", "back", "away", "too", "also", "already", "still", "just",
        "even", "soon", "later", "today", "tonight", "tomorrow", "yesterday", "together", "anyway", "instead",
        "forever", "afterwards", "afterward", "quickly", "slowly", "immediately", "eventually", "finally",
        "suddenly", "altogether", "very", "quite", "rather", "almost", "nearly", "once", "twice", "ever",
        "never", "always", "often", "sometimes", "far", "fast", "hard", "well", "badly", "late", "early",
        "not", "home", "abroad", "indoors", "outdoors", "overnight",
    ]
    /// "-ly" words that are not adverbs.
    static let lyNouns: Set<String> = [
        "family", "supply", "reply", "ally", "bully", "belly", "jelly", "lily", "rally", "july", "italy",
        "assembly", "anomaly", "monopoly", "folly", "fly", "holy", "ugly", "silly", "lonely", "lovely",
        "friendly", "elderly", "early", "daily", "weekly", "monthly", "only", "likely", "unlikely",
    ]

    /// Words too common or too grammatical to trigger an expansion when selected alone.
    static let functionWords: Set<String> = determiners
        .union(possessiveDeterminers).union(reflexives).union(subjectPronouns).union(objectPronouns)
        .union(conjunctions).union(subordinators).union(auxiliaries)
        .union(["of", "in", "on", "at", "to", "for", "by", "with", "from", "into", "onto", "upon", "as", "than",
                "it", "not", "one", "oneself", "there", "here"])
        // "for the time being": a participle that is a content word in fixed phrases.
        .subtracting(["being"])

    /// Words that never trigger an expansion, even in expressions made only of function words.
    static let neverAnchors: Set<String> = [
        "a", "an", "the", "of", "in", "on", "at", "to", "for", "by", "with", "from", "into", "onto", "as",
        "and", "or", "but", "it", "its", "that", "this", "not", "no", "so",
        // Forms of "be": "is" in "is about to" carries no meaning of its own.
        "am", "is", "are", "was", "were", "be", "been", "'s", "'re", "'m",
    ]

    /// Places, physical things one moves through or toward, and durations: after a verb they make a
    /// preposition literal, as in "came across the street", "ran into the building" or "stood for hours".
    static let placeNouns: Set<String> = Set([
        "street", "road", "avenue", "lane", "path", "highway", "motorway", "bridge", "river", "lake", "sea",
        "ocean", "field", "park", "garden", "yard", "room", "kitchen", "bedroom", "bathroom", "hall", "hallway",
        "corridor", "building", "house", "home", "office", "shop", "store", "station", "airport", "school",
        "church", "hospital", "city", "town", "village", "country", "border", "forest", "woods", "wood",
        "mountain", "hill", "valley", "desert", "island", "square", "car", "bus", "train", "boat", "ship",
        "plane", "water", "pool", "door", "doorway", "gate", "wall", "window", "fence", "tunnel", "cave",
        "stairs", "staircase", "floor", "ceiling", "roof", "sky", "air", "crowd", "traffic", "darkness",
        "night", "rain", "storm", "fire", "smoke", "classroom", "library", "restaurant", "bar", "pub",
        "hotel", "lobby", "courtyard", "campus", "beach", "shore", "coast", "harbour", "harbor", "port",
        "market", "mall", "parking", "lot", "line", "queue", "tree", "pole", "post", "lamppost", "barrier",
        "camp", "territory", "region", "area", "zone", "space", "world", "universe", "distance", "horizon",
        "box", "bag", "pocket", "drawer", "cupboard", "closet", "basement", "attic", "garage", "barn", "stage",
        "arena", "stadium", "court", "pitch", "track", "trail", "ditch", "hole", "puddle", "mud", "snow",
        "grass", "bushes", "bush", "page", "screen", "atmosphere", "orbit", "bed", "table", "chair", "desk",
        "sofa", "couch", "farm", "driveway", "eyes", "eye", "mirror", "face", "camera", "glass", "fog", "mist",
        "curtain", "phone", "telephone", "internet", "pond", "stream", "canal", "creek", "bay", "plain",
        "meadow", "lawn", "pavement", "sidewalk", "platform", "aisle", "threshold", "frontier", "chimney",
        "ladder", "pipe", "tube", "gap", "crack", "hedge", "arch", "archway", "entrance", "exit", "passage",
        "alley", "alleyway", "slope", "steps", "tower", "cliff", "rooftop", "balcony", "terrace", "porch",
        "jungle", "swamp", "marsh", "dunes", "canyon", "gorge", "pass", "trees", "branches", "leaves",
        "undergrowth", "tent", "cabin", "hut", "cell", "cage", "fridge", "oven", "sink", "bath", "shower",
        "container", "jar", "bottle", "basket", "suitcase", "envelope", "crowds", "checkpoint", "junction",
        "roundabout", "intersection", "crossing", "doors", "windows", "walls", "gates", "shelf", "ground", "corner",
    ]).union(durations)

    /// "stood for hours" is literal, and "showed up an hour late" has no object.
    static let durations: Set<String> = [
        "hours", "hour", "minutes", "minute", "seconds", "second", "days", "day", "weeks", "week", "months",
        "month", "years", "year", "decades", "centuries", "ages", "moment", "while", "long", "time",
    ]

    /// People, for expressions whose object must be a person, as in "ran into an old friend".
    static let personNouns: Set<String> = [
        "friend", "friends", "colleague", "colleagues", "neighbour", "neighbor", "neighbours", "neighbors",
        "man", "men", "woman", "women", "boy", "boys", "girl", "girls", "child", "children", "kid", "kids",
        "teacher", "teachers", "student", "students", "boss", "manager", "doctor", "nurse", "officer",
        "classmate", "classmates", "cousin", "cousins", "brother", "brothers", "sister", "sisters", "mother",
        "father", "mum", "mom", "dad", "parent", "parents", "uncle", "aunt", "wife", "husband", "partner",
        "boyfriend", "girlfriend", "acquaintance", "stranger", "strangers", "guy", "guys", "lady", "gentleman",
        "people", "person", "family", "relative", "relatives", "client", "clients", "customer", "customers",
        "colleague's", "ex", "flatmate", "roommate", "coworker", "coworkers", "author", "writer", "actor",
        "actress", "player", "coach", "president", "minister", "leader", "politician", "journalist",
        "reporter", "lawyer", "police", "policeman", "soldier", "teammate", "mentor", "student's", "baby",
        "son", "daughter", "grandmother", "grandfather", "grandma", "grandpa", "fiancé", "fiancee", "fiancée",
        "hero", "enemy", "enemies", "rival", "rivals", "fan", "fans", "audience", "team", "staff",
    ]

    static func isAdverbLike(_ word: String) -> Bool {
        adverbs.contains(word) || (word.count > 4 && word.hasSuffix("ly") && !lyNouns.contains(word))
    }
}
