public func learningLanguageName(_ code: String) -> String {
    ["en": "English", "fr": "French", "ja": "Japanese", "zh": "Chinese", "nl": String(localized: "其他", bundle: .module)][code] ?? code
}

public enum LearningLanguageLabels {
    public static let chineseNames: [(code: String, name: String)] = [
        ("en", String(localized: "英语", bundle: .module)), ("fr", String(localized: "法语", bundle: .module)), ("ja", String(localized: "日语", bundle: .module)), ("zh", String(localized: "古汉语", bundle: .module)), ("nl", String(localized: "其他", bundle: .module))
    ]

    public static func chineseName(for code: String) -> String {
        chineseNames.first { $0.code == code }?.name ?? code
    }
}
