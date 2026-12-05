public func learningLanguageName(_ code: String) -> String {
    ["en": "English", "fr": "French", "ja": "Japanese", "zh": "Chinese", "nl": "其他"][code] ?? code
}

public enum LearningLanguageLabels {
    public static let chineseNames: [(code: String, name: String)] = [
        ("en", "英语"), ("fr", "法语"), ("ja", "日语"), ("zh", "古汉语"), ("nl", "其他")
    ]

    public static func chineseName(for code: String) -> String {
        chineseNames.first { $0.code == code }?.name ?? code
    }
}
