import Foundation

/// Readable, editable addresses that still represent the exact URL.
///
/// The address bar shows percent-encoded UTF-8 as the characters it encodes and
/// internationalized domain names as Unicode, so `?q=%E4%B8%AD%E6%96%87` reads
/// `?q=中文`. Every decoding is conservative and verified:
/// - ASCII stays encoded, so `%2F`, `%3F`, `%23`, `%26`, `%25`, `%20` and `%2B`
///   keep their meaning.
/// - Characters that are invisible, whitespace, control or private use, that
///   reorder text (right-to-left scripts and bidi controls), that imitate URL
///   delimiters or the lock icon, or combining marks placed on a delimiter stay
///   encoded.
/// - A host label is shown in Unicode only when it uses one script (or Latin
///   with Han, kana, Bopomofo or Hangul, as written in East Asia) and is not
///   made entirely of Latin look-alikes.
/// - The readable form must parse back to exactly the same URL through the
///   address bar's own parser; otherwise the encoded URL is shown.
@MainActor enum BrowserAddressDisplay {
    /// The full address to place in the field when editing begins.
    static func editable(_ url: URL) -> String {
        let raw = url.absoluteString
        guard let parts = Parts(raw) else { return raw }
        let path = decodePercentEncoding(parts.rest)
        let readableHost = displayHost(parts.host)
        for host in readableHost == parts.host ? [parts.host] : [readableHost, parts.host] {
            let candidate = parts.prefix + host + parts.suffix + path
            if represents(candidate, raw) { return candidate }
            let encodedPath = parts.prefix + host + parts.suffix + parts.rest
            if represents(encodedPath, raw) { return encodedPath }
        }
        return raw
    }

    /// The host for the address label: Unicode when it is safe to show.
    static func host(_ url: URL) -> String? {
        guard let host = url.host else { return nil }
        return displayHost(host)
    }

    // MARK: Verification

    private static func represents(_ candidate: String, _ raw: String) -> Bool {
        guard let parsed = TextBrowserModel.address(candidate) else { return false }
        return normalizedEscapes(parsed.absoluteString) == normalizedEscapes(raw)
    }

    /// Percent escapes compare case-insensitively.
    private static func normalizedEscapes(_ string: String) -> String {
        var output = "", characters = Array(string), index = 0
        while index < characters.count {
            if characters[index] == "%", index + 2 < characters.count,
               characters[index + 1].isHexDigit, characters[index + 2].isHexDigit {
                output += "%" + String(characters[index + 1]).uppercased() + String(characters[index + 2]).uppercased()
                index += 3
            } else {
                output.append(characters[index]); index += 1
            }
        }
        return output
    }

    /// `scheme://userinfo@` + host + `:port` + path, query and fragment.
    private struct Parts {
        let prefix: String, host: String, suffix: String, rest: String

        init?(_ raw: String) {
            guard let separator = raw.range(of: "://"),
                  ["http", "https"].contains(raw[..<separator.lowerBound].lowercased()) else { return nil }
            let afterScheme = raw[separator.upperBound...]
            let authorityEnd = afterScheme.firstIndex(where: { "/?#".contains($0) }) ?? afterScheme.endIndex
            let authority = afterScheme[..<authorityEnd]
            let hostStart = authority.lastIndex(of: "@").map(authority.index(after:)) ?? authority.startIndex
            let hostAndPort = authority[hostStart...]
            guard !hostAndPort.hasPrefix("[") else { return nil } // IPv6 literal: show as is.
            let hostEnd = hostAndPort.firstIndex(of: ":") ?? hostAndPort.endIndex
            prefix = String(raw[..<hostStart])
            host = String(hostAndPort[..<hostEnd])
            suffix = String(hostAndPort[hostEnd...])
            rest = String(afterScheme[authorityEnd...])
        }
    }

    // MARK: Percent-encoding

    static func decodePercentEncoding(_ string: String) -> String {
        let scalars = Array(string.unicodeScalars)
        var output = String.UnicodeScalarView()
        var index = 0
        func byte(at position: Int) -> UInt8? {
            guard position + 2 < scalars.count, scalars[position] == "%",
                  let value = UInt8(String(String.UnicodeScalarView([scalars[position + 1], scalars[position + 2]])), radix: 16)
            else { return nil }
            return value
        }
        while index < scalars.count {
            guard let lead = byte(at: index), lead >= 0xC2, lead <= 0xF4 else {
                // Plain characters, ASCII escapes and invalid lead bytes pass through unchanged.
                output.append(scalars[index]); index += 1; continue
            }
            let length = lead >= 0xF0 ? 4 : lead >= 0xE0 ? 3 : 2
            var bytes = [lead]
            for offset in 1..<length {
                guard let next = byte(at: index + offset * 3), next & 0xC0 == 0x80 else { break }
                bytes.append(next)
            }
            // A mark may only join a character that is shown as itself, never an escape or a delimiter.
            let afterEscape = output.count >= 3 && output[output.index(output.endIndex, offsetBy: -3)] == "%"
            let previous = afterEscape ? "%" : output.last
            if bytes.count == length,
               let decoded = String(bytes: bytes, encoding: .utf8)?.unicodeScalars,
               decoded.count == 1, let scalar = decoded.first,
               isReadable(scalar, after: previous) {
                output.append(scalar)
            } else {
                output.append(contentsOf: scalars[index..<min(scalars.count, index + bytes.count * 3)])
            }
            index += bytes.count * 3
        }
        return String(output)
    }

    private static func isReadable(_ scalar: Unicode.Scalar, after previous: Unicode.Scalar?) -> Bool {
        if blocked(scalar) || isRightToLeft(scalar) { return false }
        switch scalar.properties.generalCategory {
        case .control, .format, .surrogate, .privateUse, .unassigned,
             .spaceSeparator, .lineSeparator, .paragraphSeparator:
            return false
        case .nonspacingMark, .enclosingMark, .spacingMark:
            // A mark must not sit on a delimiter, where it could disguise it.
            guard let previous else { return false }
            return !previous.isASCII || previous.properties.isAlphabetic || ("0"..."9").contains(previous)
        default:
            return true
        }
    }

    /// Look-alikes of `/`, `.`, `?`, `#`, `@`, `:` and the lock, plus fillers that render as nothing.
    private static func blocked(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        let ranges: [ClosedRange<UInt32>] = [
            0x034F...0x034F, 0x0338...0x0338, 0x115F...0x1160, 0x17B4...0x17B5, 0x180B...0x180F,
            0x2024...0x2024, 0x2044...0x2044, 0x2215...0x2215, 0x2236...0x2236, 0x2571...0x2571,
            0x29F6...0x29F6, 0x29F8...0x29F8, 0x3002...0x3002, 0x3164...0x3164, 0xFE52...0xFE52,
            0xFE55...0xFE56, 0xFE5F...0xFE5F, 0xFE6B...0xFE6B, 0xFF03...0xFF03, 0xFF0E...0xFF0F,
            0xFF1A...0xFF1A, 0xFF1F...0xFF1F, 0xFF20...0xFF20, 0xFF61...0xFF61, 0xFFA0...0xFFA0,
            0x1F50F...0x1F513, 0x1F6E1...0x1F6E1,
        ]
        return ranges.contains { $0.contains(value) }
    }

    private static func isRightToLeft(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return (0x0590...0x08FF).contains(value) || (0xFB1D...0xFDFF).contains(value)
            || (0xFE70...0xFEFF).contains(value) || (0x10800...0x10FFF).contains(value)
            || (0x1E800...0x1EFFF).contains(value)
    }

    // MARK: Internationalized domain names

    static func displayHost(_ host: String) -> String {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let decoded = labels.map { label -> String? in
            guard label.lowercased().hasPrefix("xn--") else { return label }
            guard let unicode = Punycode.decode(String(label.dropFirst(4)).lowercased()),
                  isSafeLabel(unicode) else { return nil }
            return unicode
        }
        guard decoded.allSatisfy({ $0 != nil }) else { return host }
        return decoded.compactMap { $0 }.joined(separator: ".")
    }

    private enum Script: Hashable { case latin, greek, cyrillic, han, hiragana, katakana, hangul, bopomofo, thai, devanagari }

    private static func script(_ scalar: Unicode.Scalar) -> Script? {
        let value = scalar.value
        switch value {
        case 0x61...0x7A, 0xC0...0x24F, 0x1E00...0x1EFF: return .latin
        case 0x370...0x3FF, 0x1F00...0x1FFF: return .greek
        case 0x400...0x52F, 0x1C80...0x1C8F, 0x2DE0...0x2DFF, 0xA640...0xA69F: return .cyrillic
        case 0x2E80...0x2FDF, 0x3005...0x3007, 0x3021...0x3029, 0x3038...0x303B, 0x3400...0x4DBF,
             0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3FFFF: return .han
        case 0x3041...0x309F: return .hiragana
        case 0x30A0...0x30FF, 0x31F0...0x31FF: return .katakana
        case 0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xAC00...0xD7FF: return .hangul
        case 0x3100...0x312F, 0x31A0...0x31BF: return .bopomofo
        case 0x0E00...0x0E7F: return .thai
        case 0x0900...0x097F: return .devanagari
        default: return nil
        }
    }

    /// Latin letters that IPA and small-capital blocks imitate are never shown decoded.
    private static let latinLookalikes: ClosedRange<UInt32> = 0x250...0x2AF
    /// Cyrillic and Greek letters that look like Latin ones.
    private static let crossScriptLookalikes = Set("асԁеһіјӏорԛѕԝхуъьɡвкмнтѵүαβεικνορτυχϲϳ".unicodeScalars)
    private static let eastAsian: [Set<Script>] = [
        [.latin, .han, .hiragana, .katakana], [.latin, .han, .bopomofo], [.latin, .han, .hangul],
    ]

    private static func isSafeLabel(_ label: String) -> Bool {
        guard !label.isEmpty, label == label.precomposedStringWithCompatibilityMapping.lowercased() else { return false }
        var scripts = Set<Script>(), letters = 0, lookalikes = 0
        for scalar in label.unicodeScalars {
            if scalar == "-" || ("0"..."9").contains(scalar) { continue }
            if blocked(scalar) || isRightToLeft(scalar) || latinLookalikes.contains(scalar.value)
                || (0x1D00...0x1DBF).contains(scalar.value) { return false }
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark: continue
            case .lowercaseLetter, .otherLetter, .modifierLetter: break
            default: return false
            }
            guard let script = script(scalar) else { return false }
            scripts.insert(script)
            letters += 1
            if crossScriptLookalikes.contains(scalar) { lookalikes += 1 }
        }
        guard scripts.count <= 1 || eastAsian.contains(where: { scripts.isSubset(of: $0) }) else { return false }
        // A whole label of Cyrillic or Greek Latin look-alikes, such as "аррӏе", stays in punycode.
        if !scripts.isDisjoint(with: [.cyrillic, .greek]), letters > 0, lookalikes == letters { return false }
        return true
    }
}

/// RFC 3492 decoding for internationalized domain labels.
enum Punycode {
    static func decode(_ input: String) -> String? {
        let base = 36, tMin = 1, tMax = 26
        var output: [Unicode.Scalar] = []
        var codes = Array(input.unicodeScalars)
        if let delimiter = codes.lastIndex(of: "-") {
            output = Array(codes[..<delimiter])
            guard output.allSatisfy(\.isASCII) else { return nil }
            codes = Array(codes[(delimiter + 1)...])
        }
        var n = 128, i = 0, bias = 72, position = 0
        while position < codes.count {
            let oldI = i
            var weight = 1, k = base
            while true {
                guard position < codes.count, let digit = digit(codes[position]) else { return nil }
                position += 1
                let (product, productOverflow) = digit.multipliedReportingOverflow(by: weight)
                let (sum, sumOverflow) = i.addingReportingOverflow(product)
                guard !productOverflow, !sumOverflow else { return nil }
                i = sum
                let t = k <= bias ? tMin : k >= bias + tMax ? tMax : k - bias
                if digit < t { break }
                let (nextWeight, weightOverflow) = weight.multipliedReportingOverflow(by: base - t)
                guard !weightOverflow else { return nil }
                weight = nextWeight
                k += base
            }
            let count = output.count + 1
            bias = adapt(i - oldI, count: count, first: oldI == 0)
            n += i / count
            i %= count
            guard let scalar = Unicode.Scalar(UInt32(clamping: n)), n >= 128 else { return nil }
            output.insert(scalar, at: i)
            i += 1
        }
        return String(String.UnicodeScalarView(output))
    }

    private static func digit(_ scalar: Unicode.Scalar) -> Int? {
        switch scalar {
        case "0"..."9": Int(scalar.value) - 22
        case "a"..."z": Int(scalar.value) - 97
        case "A"..."Z": Int(scalar.value) - 65
        default: nil
        }
    }

    private static func adapt(_ delta: Int, count: Int, first: Bool) -> Int {
        var delta = first ? delta / 700 : delta / 2
        delta += delta / count
        var k = 0
        while delta > ((36 - 1) * 26) / 2 { delta /= 36 - 1; k += 36 }
        return k + (36 - 1 + 1) * delta / (delta + 38)
    }
}
