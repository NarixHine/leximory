import Foundation
import Compression

// A small PDF object reader and incremental writer. It edits a file the way
// the format intends: new and changed objects are appended after the original
// bytes, so everything untouched (scanned images, fonts, links, annotations,
// the outline) stays exactly as it was. Anything outside its scope throws, and
// the caller falls back to another approach.

public struct PDFReference: Hashable, Sendable {
    public let number: Int
    public let generation: Int
    public init(_ number: Int, _ generation: Int = 0) { self.number = number; self.generation = generation }
}

public indirect enum PDFObject: Sendable, Equatable {
    case null
    case bool(Bool)
    /// The number as written, so values round-trip without reformatting.
    case number(String)
    case name(String)
    case string(Data)
    case array([PDFObject])
    case dictionary(PDFDictionary)
    case reference(PDFReference)
    case stream(PDFDictionary, Data)

    public var dictionary: PDFDictionary? {
        switch self { case .dictionary(let value), .stream(let value, _): value; default: nil }
    }
    public var int: Int? {
        guard case .number(let raw) = self else { return nil }
        return Int(raw) ?? Double(raw).flatMap { $0.isFinite ? Int($0) : nil }
    }
    public var double: Double? { if case .number(let raw) = self { Double(raw) } else { nil } }
    public var nameValue: String? { if case .name(let value) = self { value } else { nil } }
    public var array: [PDFObject]? { if case .array(let value) = self { value } else { nil } }
    public var reference: PDFReference? { if case .reference(let value) = self { value } else { nil } }
    public static func integer(_ value: Int) -> PDFObject { .number(String(value)) }
    public static func real(_ value: Double) -> PDFObject {
        if value == value.rounded(), abs(value) < 1e15 { return .number(String(Int(value))) }
        return .number(String(format: "%.4f", value))
    }
}

public struct PDFDictionary: Sendable, Equatable {
    public private(set) var keys: [String] = []
    private var values: [String: PDFObject] = [:]
    public init() {}
    public init(_ pairs: [(String, PDFObject)]) { for (key, value) in pairs { self[key] = value } }
    public subscript(key: String) -> PDFObject? {
        get { values[key] }
        set {
            if let newValue {
                if values[key] == nil { keys.append(key) }
                values[key] = newValue
            } else if values.removeValue(forKey: key) != nil { keys.removeAll { $0 == key } }
        }
    }
    public var entries: [(String, PDFObject)] { keys.map { ($0, values[$0]!) } }
}

public enum PDFEditError: Error, Equatable {
    case malformed(String)
    case unsupported(String)
}

// MARK: - Syntax

struct PDFScanner {
    let bytes: [UInt8]
    var position: Int
    init(_ bytes: [UInt8], at position: Int = 0) { self.bytes = bytes; self.position = position }

    static func isWhitespace(_ byte: UInt8) -> Bool { byte == 0 || byte == 9 || byte == 10 || byte == 12 || byte == 13 || byte == 32 }
    static func isDelimiter(_ byte: UInt8) -> Bool { "()<>[]{}/%".utf8.contains(byte) }
    static func isRegular(_ byte: UInt8) -> Bool { !isWhitespace(byte) && !isDelimiter(byte) }

    var atEnd: Bool { position >= bytes.count }

    mutating func skipWhitespace() {
        while position < bytes.count {
            let byte = bytes[position]
            if Self.isWhitespace(byte) { position += 1 }
            else if byte == UInt8(ascii: "%") {
                while position < bytes.count, bytes[position] != 10, bytes[position] != 13 { position += 1 }
            } else { return }
        }
    }

    enum Token: Equatable {
        case object(PDFObject)
        case arrayStart, arrayEnd, dictionaryStart, dictionaryEnd
        case keyword(String)
    }

    mutating func token() throws -> Token? {
        skipWhitespace()
        guard position < bytes.count else { return nil }
        let byte = bytes[position]
        switch byte {
        case UInt8(ascii: "["): position += 1; return .arrayStart
        case UInt8(ascii: "]"): position += 1; return .arrayEnd
        case UInt8(ascii: "<"):
            if position + 1 < bytes.count, bytes[position + 1] == UInt8(ascii: "<") { position += 2; return .dictionaryStart }
            return .object(.string(try hexString()))
        case UInt8(ascii: ">"):
            guard position + 1 < bytes.count, bytes[position + 1] == UInt8(ascii: ">") else { throw PDFEditError.malformed("stray >") }
            position += 2; return .dictionaryEnd
        case UInt8(ascii: "("): return .object(.string(try literalString()))
        case UInt8(ascii: "/"): return .object(.name(name()))
        case UInt8(ascii: "{"), UInt8(ascii: "}"): position += 1; return .keyword(String(UnicodeScalar(byte)))
        case UInt8(ascii: ")"): throw PDFEditError.malformed("stray )")
        default:
            let start = position
            while position < bytes.count, Self.isRegular(bytes[position]) { position += 1 }
            guard position > start else { position += 1; throw PDFEditError.malformed("unexpected byte") }
            let word = String(decoding: bytes[start..<position], as: UTF8.self)
            if Self.isNumber(word) { return .object(.number(word)) }
            switch word {
            case "true": return .object(.bool(true))
            case "false": return .object(.bool(false))
            case "null": return .object(.null)
            default: return .keyword(word)
            }
        }
    }

    static func isNumber(_ word: String) -> Bool {
        var digits = 0, dots = 0
        for (offset, character) in word.utf8.enumerated() {
            if character >= 48 && character <= 57 { digits += 1 }
            else if character == UInt8(ascii: ".") { dots += 1 }
            else if (character == UInt8(ascii: "-") || character == UInt8(ascii: "+")) && offset == 0 { continue }
            else { return false }
        }
        return digits > 0 && dots <= 1
    }

    private mutating func name() -> String {
        position += 1
        var result: [UInt8] = []
        while position < bytes.count, Self.isRegular(bytes[position]) {
            if bytes[position] == UInt8(ascii: "#"), position + 2 < bytes.count,
               let value = UInt8(String(decoding: bytes[(position + 1)...(position + 2)], as: UTF8.self), radix: 16) {
                result.append(value); position += 3
            } else { result.append(bytes[position]); position += 1 }
        }
        return String(decoding: result, as: UTF8.self)
    }

    private mutating func hexString() throws -> Data {
        position += 1
        var digits: [UInt8] = []
        while position < bytes.count, bytes[position] != UInt8(ascii: ">") {
            let byte = bytes[position]
            if let value = Self.hexValue(byte) { digits.append(value) }
            else if !Self.isWhitespace(byte) { throw PDFEditError.malformed("hex string") }
            position += 1
        }
        guard position < bytes.count else { throw PDFEditError.malformed("unterminated hex string") }
        position += 1
        if digits.count % 2 == 1 { digits.append(0) }
        return Data(stride(from: 0, to: digits.count, by: 2).map { digits[$0] << 4 | digits[$0 + 1] })
    }

    static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 48...57: byte - 48
        case 65...70: byte - 55
        case 97...102: byte - 87
        default: nil
        }
    }

    private mutating func literalString() throws -> Data {
        position += 1
        var depth = 1
        var result: [UInt8] = []
        while position < bytes.count {
            let byte = bytes[position]
            position += 1
            switch byte {
            case UInt8(ascii: "\\"):
                guard position < bytes.count else { break }
                let escaped = bytes[position]
                position += 1
                switch escaped {
                case UInt8(ascii: "n"): result.append(10)
                case UInt8(ascii: "r"): result.append(13)
                case UInt8(ascii: "t"): result.append(9)
                case UInt8(ascii: "b"): result.append(8)
                case UInt8(ascii: "f"): result.append(12)
                case 13: if position < bytes.count, bytes[position] == 10 { position += 1 }
                case 10: break
                case 48...55:
                    var value = Int(escaped - 48)
                    for _ in 0..<2 where position < bytes.count && (48...55).contains(bytes[position]) {
                        value = value * 8 + Int(bytes[position] - 48); position += 1
                    }
                    result.append(UInt8(truncatingIfNeeded: value))
                default: result.append(escaped)
                }
            case UInt8(ascii: "("): depth += 1; result.append(byte)
            case UInt8(ascii: ")"):
                depth -= 1
                if depth == 0 { return Data(result) }
                result.append(byte)
            default: result.append(byte)
            }
        }
        throw PDFEditError.malformed("unterminated string")
    }

    /// A complete object. References (`n g R`) are recognized by looking ahead.
    mutating func object() throws -> PDFObject {
        guard let first = try token() else { throw PDFEditError.malformed("unexpected end") }
        return try object(startingWith: first)
    }

    mutating func object(startingWith token: Token) throws -> PDFObject {
        switch token {
        case .object(let value):
            if case .number(let raw) = value, let number = Int(raw), number >= 0 {
                let saved = position
                if case .object(.number(let second))? = try? self.token(), let generation = Int(second), generation >= 0,
                   case .keyword("R")? = try? self.token() {
                    return .reference(PDFReference(number, generation))
                }
                position = saved
            }
            return value
        case .arrayStart:
            var items: [PDFObject] = []
            while true {
                guard let next = try self.token() else { throw PDFEditError.malformed("unterminated array") }
                if next == .arrayEnd { return .array(items) }
                items.append(try object(startingWith: next))
            }
        case .dictionaryStart:
            var dictionary = PDFDictionary()
            while true {
                guard let next = try self.token() else { throw PDFEditError.malformed("unterminated dictionary") }
                if next == .dictionaryEnd { return .dictionary(dictionary) }
                guard case .object(.name(let key)) = next else { throw PDFEditError.malformed("dictionary key") }
                let value = try object()
                if value != .null { dictionary[key] = value }
            }
        case .keyword(let word): throw PDFEditError.malformed("unexpected keyword \(word)")
        case .arrayEnd, .dictionaryEnd: throw PDFEditError.malformed("unexpected close")
        }
    }

    mutating func expectKeyword(_ word: String) throws {
        guard case .keyword(word)? = try token() else { throw PDFEditError.malformed("expected \(word)") }
    }

    func find(_ needle: String, from start: Int) -> Int? {
        let pattern = Array(needle.utf8)
        guard !pattern.isEmpty, bytes.count >= pattern.count else { return nil }
        var index = max(0, start)
        while index <= bytes.count - pattern.count {
            if bytes[index] == pattern[0], Array(bytes[index..<(index + pattern.count)]) == pattern { return index }
            index += 1
        }
        return nil
    }
}

// MARK: - Streams

enum PDFFlate {
    static func decode(_ data: Data) throws -> Data {
        // Skip the zlib header; the Compression framework reads raw deflate.
        guard data.count > 2 else { throw PDFEditError.malformed("short flate stream") }
        let body = (data[data.startIndex] & 0x0F) == 8 ? data.dropFirst(2) : data[...]
        return try process(Data(body), operation: COMPRESSION_STREAM_DECODE)
    }

    static func encode(_ data: Data) throws -> Data {
        var result = Data([0x78, 0x9C])
        result.append(try process(data, operation: COMPRESSION_STREAM_ENCODE))
        var a: UInt32 = 1, b: UInt32 = 0
        for byte in data { a = (a + UInt32(byte)) % 65521; b = (b + a) % 65521 }
        let checksum = (b << 16) | a
        result.append(contentsOf: [UInt8(checksum >> 24), UInt8((checksum >> 16) & 0xFF), UInt8((checksum >> 8) & 0xFF), UInt8(checksum & 0xFF)])
        return result
    }

    /// Streams in damaged files often end early; what was decoded is kept.
    private static func process(_ input: Data, operation: compression_stream_operation) throws -> Data {
        var stream = compression_stream(dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: 1)!, dst_size: 0,
                                        src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!, src_size: 0, state: nil)
        guard compression_stream_init(&stream, operation, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw PDFEditError.unsupported("compression")
        }
        defer { compression_stream_destroy(&stream) }
        var output = Data()
        let capacity = 64 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { buffer.deallocate() }
        return try input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Data in
            stream.src_ptr = raw.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer<UInt8>(bitPattern: 1)!
            stream.src_size = raw.count
            while true {
                stream.dst_ptr = buffer; stream.dst_size = capacity
                let flags = operation == COMPRESSION_STREAM_ENCODE ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
                let status = compression_stream_process(&stream, flags)
                output.append(buffer, count: capacity - stream.dst_size)
                switch status {
                case COMPRESSION_STATUS_OK:
                    if operation == COMPRESSION_STREAM_DECODE, stream.src_size == 0, stream.dst_size == capacity { return output }
                case COMPRESSION_STATUS_END: return output
                default:
                    if operation == COMPRESSION_STREAM_DECODE, !output.isEmpty { return output }
                    throw PDFEditError.malformed("flate")
                }
            }
        }
    }

    static func unpredict(_ data: Data, parameters: PDFDictionary?) throws -> Data {
        let predictor = parameters?["Predictor"]?.int ?? 1
        guard predictor > 1 else { return data }
        guard predictor >= 10 else { throw PDFEditError.unsupported("TIFF predictor") }
        let colors = parameters?["Colors"]?.int ?? 1, bits = parameters?["BitsPerComponent"]?.int ?? 8
        let columns = parameters?["Columns"]?.int ?? 1
        let pixel = max(1, (colors * bits + 7) / 8)
        let row = (colors * bits * columns + 7) / 8
        guard row > 0 else { throw PDFEditError.malformed("predictor") }
        let input = [UInt8](data)
        var output: [UInt8] = []
        output.reserveCapacity(input.count)
        var previous = [UInt8](repeating: 0, count: row)
        var offset = 0
        while offset + row + 1 <= input.count {
            let type = input[offset]
            var current = Array(input[(offset + 1)...(offset + row)])
            for index in 0..<row {
                let left = index >= pixel ? Int(current[index - pixel]) : 0
                let up = Int(previous[index])
                let corner = index >= pixel ? Int(previous[index - pixel]) : 0
                let value = Int(current[index])
                switch type {
                case 0: break
                case 1: current[index] = UInt8((value + left) & 0xFF)
                case 2: current[index] = UInt8((value + up) & 0xFF)
                case 3: current[index] = UInt8((value + (left + up) / 2) & 0xFF)
                case 4:
                    let estimate = left + up - corner
                    let a = abs(estimate - left), b = abs(estimate - up), c = abs(estimate - corner)
                    let nearest = a <= b && a <= c ? left : (b <= c ? up : corner)
                    current[index] = UInt8((value + nearest) & 0xFF)
                default: throw PDFEditError.malformed("predictor type")
                }
            }
            output.append(contentsOf: current)
            previous = current
            offset += row + 1
        }
        return Data(output)
    }
}

// MARK: - File

public final class PDFFile {
    enum Entry { case offset(Int), compressed(stream: Int, index: Int) }

    let bytes: [UInt8]
    private var entries: [Int: Entry] = [:]
    public let trailer: PDFDictionary
    let startXref: Int
    let xrefIsStream: Bool
    public let size: Int
    private var cache: [Int: PDFObject] = [:]
    private var objectStreams: [Int: [Int: PDFObject]] = [:]

    public init(_ data: Data) throws {
        bytes = [UInt8](data)
        let tail = PDFScanner(bytes)
        guard let marker = tail.lastIndex(of: "startxref") else { throw PDFEditError.malformed("no startxref") }
        var scanner = PDFScanner(bytes, at: marker + 9)
        guard case .object(.number(let raw))? = try scanner.token(), let start = Int(raw), start > 0, start < bytes.count else {
            throw PDFEditError.malformed("startxref")
        }
        startXref = start
        var collected: [Int: Entry] = [:]
        var newestTrailer: PDFDictionary?
        var firstIsStream = false
        var visited = Set<Int>()
        var pending: [Int] = [start]
        while let offset = pending.first {
            pending.removeFirst()
            guard visited.insert(offset).inserted, offset > 0, offset < bytes.count else { continue }
            let section = try Self.readXref(bytes, at: offset)
            if newestTrailer == nil { newestTrailer = section.trailer; firstIsStream = section.isStream }
            for (number, entry) in section.entries where collected[number] == nil { collected[number] = entry }
            if let hybrid = section.trailer["XRefStm"]?.int { pending.insert(hybrid, at: 0) }
            if let previous = section.trailer["Prev"]?.int { pending.append(previous) }
        }
        guard let newestTrailer else { throw PDFEditError.malformed("no trailer") }
        guard newestTrailer["Encrypt"] == nil else { throw PDFEditError.unsupported("encrypted") }
        trailer = newestTrailer
        xrefIsStream = firstIsStream
        entries = collected
        size = max(newestTrailer["Size"]?.int ?? 0, (collected.keys.max() ?? 0) + 1)
    }

    private struct XrefSection { var entries: [Int: Entry]; var trailer: PDFDictionary; var isStream: Bool }

    private static func readXref(_ bytes: [UInt8], at offset: Int) throws -> XrefSection {
        var scanner = PDFScanner(bytes, at: offset)
        scanner.skipWhitespace()
        let saved = scanner.position
        if case .keyword("xref")? = try scanner.token() {
            var entries: [Int: Entry] = [:]
            while true {
                let mark = scanner.position
                let token = try scanner.token()
                if case .keyword("trailer")? = token { break }
                guard case .object(.number(let firstRaw))? = token, let first = Int(firstRaw),
                      case .object(.number(let countRaw))? = try scanner.token(), let count = Int(countRaw), count >= 0 else {
                    scanner.position = mark
                    throw PDFEditError.malformed("xref subsection")
                }
                for index in 0..<count {
                    guard case .object(.number(let offsetRaw))? = try scanner.token(),
                          case .object(.number(_))? = try scanner.token(),
                          case .keyword(let kind)? = try scanner.token() else { throw PDFEditError.malformed("xref entry") }
                    if kind == "n", let value = Int(offsetRaw), value > 0, entries[first + index] == nil {
                        entries[first + index] = .offset(value)
                    }
                }
            }
            guard case .dictionary(let trailer) = try scanner.object() else { throw PDFEditError.malformed("trailer") }
            return XrefSection(entries: entries, trailer: trailer, isStream: false)
        }
        scanner.position = saved
        let (_, object) = try parseIndirect(bytes, at: saved, length: nil)
        guard case .stream(let dictionary, let raw) = object, dictionary["Type"]?.nameValue == "XRef" else {
            throw PDFEditError.malformed("xref stream")
        }
        let data = try decodeStream(dictionary, raw)
        guard let widths = dictionary["W"]?.array?.compactMap(\.int), widths.count == 3, widths.allSatisfy({ $0 >= 0 }) else {
            throw PDFEditError.malformed("xref widths")
        }
        let size = dictionary["Size"]?.int ?? 0
        let index = dictionary["Index"]?.array?.compactMap(\.int) ?? [0, size]
        let input = [UInt8](data)
        let rowSize = widths.reduce(0, +)
        var cursor = 0
        var entries: [Int: Entry] = [:]
        func field(_ width: Int, _ fallback: Int) -> Int {
            guard width > 0 else { return fallback }
            var value = 0
            for _ in 0..<width { value = value << 8 | Int(input[cursor]); cursor += 1 }
            return value
        }
        for pair in stride(from: 0, to: index.count - 1, by: 2) {
            for number in index[pair]..<(index[pair] + index[pair + 1]) {
                guard cursor + rowSize <= input.count else { break }
                let type = field(widths[0], 1), second = field(widths[1], 0), third = field(widths[2], 0)
                guard entries[number] == nil else { continue }
                if type == 1, second > 0 { entries[number] = .offset(second) }
                else if type == 2 { entries[number] = .compressed(stream: second, index: third) }
            }
        }
        return XrefSection(entries: entries, trailer: dictionary, isStream: true)
    }

    static func decodeStream(_ dictionary: PDFDictionary, _ raw: Data) throws -> Data {
        let filters: [String]
        switch dictionary["Filter"] {
        case nil: filters = []
        case .name(let name)?: filters = [name]
        case .array(let names)?: filters = names.compactMap(\.nameValue)
        default: throw PDFEditError.malformed("filter")
        }
        let parameters: [PDFDictionary?]
        switch dictionary["DecodeParms"] {
        case .dictionary(let value)?: parameters = [value]
        case .array(let values)?: parameters = values.map(\.dictionary)
        default: parameters = []
        }
        var data = raw
        for (offset, filter) in filters.enumerated() {
            guard filter == "FlateDecode" || filter == "Fl" else { throw PDFEditError.unsupported(filter) }
            data = try PDFFlate.unpredict(try PDFFlate.decode(data), parameters: offset < parameters.count ? parameters[offset] : nil)
        }
        return data
    }

    /// Parses `n g obj … endobj` at an offset. A stream's length comes from its
    /// dictionary when it is direct, otherwise from the `endstream` keyword.
    static func parseIndirect(_ bytes: [UInt8], at offset: Int, length: ((PDFObject) -> Int?)?) throws -> (PDFReference, PDFObject) {
        var scanner = PDFScanner(bytes, at: offset)
        guard case .object(.number(let numberRaw))? = try scanner.token(), let number = Int(numberRaw),
              case .object(.number(let generationRaw))? = try scanner.token(), let generation = Int(generationRaw) else {
            throw PDFEditError.malformed("object header")
        }
        try scanner.expectKeyword("obj")
        let object = try scanner.object()
        let reference = PDFReference(number, generation)
        guard case .dictionary(let dictionary) = object else { return (reference, object) }
        let mark = scanner.position
        guard case .keyword("stream")? = try? scanner.token() else { scanner.position = mark; return (reference, object) }
        var start = scanner.position
        if start < bytes.count, bytes[start] == 13 { start += 1 }
        if start < bytes.count, bytes[start] == 10 { start += 1 }
        var end: Int?
        if let declared = dictionary["Length"].flatMap({ $0.int ?? length?($0) }), declared >= 0, start + declared <= bytes.count {
            var check = PDFScanner(bytes, at: start + declared)
            if case .keyword("endstream")? = try? check.token() { end = start + declared }
        }
        if end == nil {
            guard var found = scanner.find("endstream", from: start) else { throw PDFEditError.malformed("endstream") }
            if found > start, bytes[found - 1] == 10 { found -= 1 }
            if found > start, bytes[found - 1] == 13 { found -= 1 }
            end = found
        }
        return (reference, .stream(dictionary, Data(bytes[start..<end!])))
    }

    public func object(_ reference: PDFReference) throws -> PDFObject {
        if let cached = cache[reference.number] { return cached }
        let value: PDFObject
        switch entries[reference.number] {
        case nil: value = .null
        case .offset(let offset)?:
            let (found, parsed) = try Self.parseIndirect(bytes, at: offset) { [unowned self] length in
                guard case .reference(let target) = length, target != reference else { return nil }
                return (try? self.object(target))?.int
            }
            guard found.number == reference.number else { throw PDFEditError.malformed("xref offset") }
            value = parsed
        case .compressed(let streamNumber, _)?:
            value = try compressedObject(reference.number, in: streamNumber)
        }
        cache[reference.number] = value
        return value
    }

    private func compressedObject(_ number: Int, in streamNumber: Int) throws -> PDFObject {
        if let objects = objectStreams[streamNumber] { return objects[number] ?? .null }
        guard case .stream(let dictionary, let raw) = try object(PDFReference(streamNumber)),
              let count = dictionary["N"]?.int, let first = dictionary["First"]?.int else { throw PDFEditError.malformed("object stream") }
        let data = [UInt8](try Self.decodeStream(dictionary, raw))
        var header = PDFScanner(data)
        var objects: [Int: PDFObject] = [:]
        var layout: [(Int, Int)] = []
        for _ in 0..<count {
            guard case .object(.number(let numberRaw))? = try header.token(), let objectNumber = Int(numberRaw),
                  case .object(.number(let offsetRaw))? = try header.token(), let offset = Int(offsetRaw) else { break }
            layout.append((objectNumber, offset))
        }
        for (objectNumber, offset) in layout {
            var scanner = PDFScanner(data, at: first + offset)
            objects[objectNumber] = try scanner.object()
        }
        objectStreams[streamNumber] = objects
        return objects[number] ?? .null
    }

    public func resolve(_ object: PDFObject?) throws -> PDFObject? {
        var current = object
        var depth = 0
        while case .reference(let reference)? = current {
            depth += 1
            guard depth < 32 else { throw PDFEditError.malformed("reference loop") }
            current = try self.object(reference)
        }
        return current
    }

    public struct Page {
        public let reference: PDFReference
        public let dictionary: PDFDictionary
        /// The page's resources, inherited from the page tree when not its own.
        public let resources: PDFObject?
    }

    public func pages() throws -> [Page] {
        guard let root = try resolve(trailer["Root"])?.dictionary, let tree = root["Pages"] else { throw PDFEditError.malformed("catalog") }
        var result: [Page] = []
        var visited = Set<Int>()
        func walk(_ node: PDFObject, inherited: PDFObject?) throws {
            guard case .reference(let reference) = node, visited.insert(reference.number).inserted else {
                throw PDFEditError.malformed("page tree")
            }
            guard let dictionary = try object(reference).dictionary else { throw PDFEditError.malformed("page node") }
            let resources = dictionary["Resources"] ?? inherited
            if let kids = dictionary["Kids"], dictionary["Type"]?.nameValue != "Page" {
                for kid in try resolve(kids)?.array ?? [] { try walk(kid, inherited: resources) }
            } else {
                result.append(Page(reference: reference, dictionary: dictionary, resources: resources))
            }
        }
        try walk(tree, inherited: nil)
        return result
    }

    fileprivate func contentReferences(of page: Page) throws -> [PDFObject] {
        guard let object = page.dictionary["Contents"] else { return [] }
        if let items = try resolve(object)?.array { return items }
        return [object]
    }

    /// The page's content streams, decoded and joined.
    public func content(of page: Page) throws -> Data {
        let parts: [PDFObject]
        switch try resolve(page.dictionary["Contents"]) {
        case nil: return Data()
        case .array(let items)?: parts = items
        case let single?: parts = [single]
        }
        var joined = Data()
        for part in parts {
            guard case .stream(let dictionary, let raw)? = try resolve(part) else { continue }
            joined.append(try Self.decodeStream(dictionary, raw))
            joined.append(10)
        }
        return joined
    }
}

private extension PDFScanner {
    func lastIndex(of needle: String) -> Int? {
        let pattern = Array(needle.utf8)
        var index = bytes.count - pattern.count
        let limit = max(0, bytes.count - 4096)
        while index >= limit {
            if Array(bytes[index..<(index + pattern.count)]) == pattern { return index }
            index -= 1
        }
        return nil
    }
}

// MARK: - Content

public enum PDFContentEditor {
    public struct Result: Equatable, Sendable {
        public let content: Data
        /// Text-showing operators removed.
        public let removed: Int
        /// Text-showing operators left because they draw visible glyphs.
        public let visible: Int
    }

    /// Removes text drawn in invisible render mode, such as a scanner's text
    /// layer, and keeps every other operator byte for byte.
    ///
    /// Marked content goes too, except optional content, which decides what is
    /// shown. Its sequences mark the removed text and would wrap nothing, and iOS's
    /// selection still groups text by them: a press between lines then resolves to
    /// another occurrence of the word instead of the word under the finger.
    public static func removingInvisibleText(_ content: Data) throws -> Result {
        let bytes = [UInt8](content)
        var scanner = PDFScanner(bytes)
        var output = Data()
        var copied = 0
        var operandsStart: Int?
        var operands: [(object: PDFObject, start: Int, end: Int)] = []
        var mode = 0
        var saved: [Int] = []
        var removed = 0, visible = 0
        /// For each open marked-content sequence, whether it is kept.
        var marks: [Bool] = []
        while true {
            scanner.skipWhitespace()
            let start = scanner.position
            guard let token = try scanner.token() else { break }
            guard case .keyword(let word) = token else {
                let object = try scanner.object(startingWith: token)
                if operandsStart == nil { operandsStart = start }
                operands.append((object, start, scanner.position))
                continue
            }
            switch word {
            case "BMC", "BDC", "EMC":
                let keep = word == "EMC" ? marks.popLast() ?? true : operands.first?.object.nameValue == "OC"
                if word != "EMC" { marks.append(keep) }
                if !keep {
                    output.append(contentsOf: bytes[copied..<(operandsStart ?? start)])
                    output.append(10)
                    copied = scanner.position
                }
            case "q": saved.append(mode)
            case "Q": if let last = saved.popLast() { mode = last }
            case "Tr": if let value = operands.last?.object.int { mode = value }
            case "BI": try skipInlineImage(&scanner)
            case "Tj", "TJ", "'", "\"":
                if mode == 3 {
                    let begin = operandsStart ?? start
                    output.append(contentsOf: bytes[copied..<begin])
                    if word == "'" { output.append(contentsOf: Array("T*".utf8)) }
                    if word == "\"", operands.count == 3 {
                        let spacing = String(decoding: bytes[operands[0].start..<operands[0].end], as: UTF8.self)
                        let characters = String(decoding: bytes[operands[1].start..<operands[1].end], as: UTF8.self)
                        output.append(contentsOf: Array("\(spacing) Tw \(characters) Tc T*".utf8))
                    }
                    copied = scanner.position
                    removed += 1
                } else { visible += 1 }
            default: break
            }
            operands.removeAll(); operandsStart = nil
        }
        output.append(contentsOf: bytes[copied...])
        return Result(content: output, removed: removed, visible: visible)
    }

    private static func skipInlineImage(_ scanner: inout PDFScanner) throws {
        while true {
            guard let token = try scanner.token() else { throw PDFEditError.malformed("inline image") }
            if case .keyword("ID") = token { break }
            _ = try scanner.object(startingWith: token)
        }
        scanner.position += 1
        let bytes = scanner.bytes
        var index = scanner.position
        while index + 1 < bytes.count {
            if bytes[index] == UInt8(ascii: "E"), bytes[index + 1] == UInt8(ascii: "I"),
               index > 0, PDFScanner.isWhitespace(bytes[index - 1]),
               index + 2 >= bytes.count || PDFScanner.isWhitespace(bytes[index + 2]) || PDFScanner.isDelimiter(bytes[index + 2]) {
                scanner.position = index + 2
                return
            }
            index += 1
        }
        throw PDFEditError.malformed("inline image data")
    }
}

// MARK: - Writing

public enum PDFPageEdit: Sendable {
    /// Keep the page's drawing with its invisible text removed, then draw page
    /// `overlay` of the graft source over it. Nil content reuses the original
    /// streams unchanged, with the overlay isolated before the drawing.
    case replaceText(content: Data?, overlay: Int?)
    /// Replace the page's drawing with page `page` of the graft source.
    case replaceDrawing(page: Int)
    /// Each run continues at the current text position with its own Unicode map.
    case selection(runs: [(unicode: Data, content: Data)])
}

public enum PDFIncrementalEditor {
    /// Applies page edits as an incremental update. Graft pages are drawn at the
    /// size of the page's crop box, offset by `origins[index]`, the crop box's
    /// lower-left corner in the page's own space.
    ///
    /// The document's structure tree is dropped. It marks the text the edits remove and
    /// leaves out the text they add, and iOS resolves selection through it: with a tree
    /// that no longer describes the pages, a long press selects the document's last
    /// character instead of the word under the finger.
    public static func apply(_ edits: [Int: PDFPageEdit], to data: Data, graft: Data?, origins: [Int: (Double, Double)]) throws -> Data {
        let file = try PDFFile(data)
        let pages = try file.pages()
        guard edits.keys.allSatisfy({ $0 >= 0 && $0 < pages.count }) else { throw PDFEditError.malformed("page index") }
        var writer = Writer(next: file.size)
        let source = try graft.map(PDFFile.init)
        let sourcePages = try source?.pages() ?? []
        var copied: [Int: PDFReference] = [:]
        var fonts: [Data: PDFReference] = [:]

        func form(_ index: Int, origin: (Double, Double)) throws -> PDFReference {
            guard let source, sourcePages.indices.contains(index) else { throw PDFEditError.malformed("graft page") }
            let page = sourcePages[index]
            let box = try source.resolve(page.dictionary["MediaBox"])?.array ?? []
            var dictionary = PDFDictionary([
                ("Type", .name("XObject")), ("Subtype", .name("Form")),
                ("BBox", .array(box.isEmpty ? [.integer(0), .integer(0), .integer(1), .integer(1)] : box)),
                ("Matrix", .array([.integer(1), .integer(0), .integer(0), .integer(1), .real(origin.0), .real(origin.1)])),
                ("Filter", .name("FlateDecode")),
            ])
            if let resources = page.resources { dictionary["Resources"] = try copy(resources, from: source, into: &writer, map: &copied) }
            return writer.add(.stream(dictionary, try PDFFlate.encode(try source.content(of: page))))
        }

        for (index, edit) in edits.sorted(by: { $0.key < $1.key }) {
            let page = pages[index]
            var dictionary = page.dictionary
            let origin = origins[index] ?? (0, 0)
            switch edit {
            case .selection(let runs):
                var resources = try file.resolve(page.resources)?.dictionary ?? PDFDictionary()
                var pageFonts = try file.resolve(resources["Font"])?.dictionary ?? PDFDictionary()
                var names: [Data: String] = [:]
                var body = Data("q 0.1 0 0 0.1 0 0 cm BT 3 Tr ".utf8)
                for (unicode, content) in runs {
                    if names[unicode] == nil {
                        if fonts[unicode] == nil {
                            let map = writer.add(.stream(PDFDictionary([("Filter", .name("FlateDecode"))]), try PDFFlate.encode(unicode)))
                            fonts[unicode] = writer.add(.dictionary(PDFDictionary([
                                ("Type", .name("Font")), ("Subtype", .name("Type1")), ("BaseFont", .name("Helvetica")),
                                ("Encoding", .name("WinAnsiEncoding")), ("ToUnicode", .reference(map))
                            ])))
                        }
                        var name = names.isEmpty ? "LexOCR" : "LexOCR\(names.count)"
                        while pageFonts[name] != nil { name += "X" }
                        pageFonts[name] = .reference(fonts[unicode]!)
                        names[unicode] = name
                    }
                    body.append(contentsOf: "/\(names[unicode]!) 1 Tf\n".utf8)
                    body.append(content)
                }
                resources["Font"] = .dictionary(pageFonts)
                dictionary["Resources"] = .dictionary(resources)
                body.append(Data("ET Q\n".utf8))
                let stream = writer.add(.stream(PDFDictionary([("Filter", .name("FlateDecode"))]), try PDFFlate.encode(body)))
                dictionary["Contents"] = .array([.reference(stream)] + (try file.contentReferences(of: page)))
            case .replaceText(let content, let overlay):
                var contents: [PDFObject]
                if let content {
                    var body = Data("q\n".utf8); body.append(content); body.append(Data("\nQ\n".utf8))
                    contents = [.reference(writer.add(.stream(PDFDictionary([("Filter", .name("FlateDecode"))]), try PDFFlate.encode(body))))]
                } else {
                    contents = try file.contentReferences(of: page)
                }
                var resources = try file.resolve(page.resources)?.dictionary ?? PDFDictionary()
                if let overlay {
                    var objects = try file.resolve(resources["XObject"])?.dictionary ?? PDFDictionary()
                    var name = "LexText", suffix = 1
                    while objects[name] != nil { suffix += 1; name = "LexText\(suffix)" }
                    objects[name] = .reference(try form(overlay, origin: origin))
                    resources["XObject"] = .dictionary(objects)
                    let invocation = writer.add(.stream(PDFDictionary(), Data("q /\(name) Do Q\n".utf8)))
                    // Start with a clean graphics state, even if the drawing leaves a clip or transform behind.
                    contents.insert(.reference(invocation), at: content == nil ? 0 : contents.count)
                }
                dictionary["Contents"] = .array(contents)
                dictionary["Resources"] = .dictionary(resources)
            case .replaceDrawing(let graftPage):
                let drawing = try form(graftPage, origin: origin)
                dictionary["Contents"] = .reference(writer.add(.stream(PDFDictionary(), Data("q /LexPage Do Q\n".utf8))))
                dictionary["Resources"] = .dictionary(PDFDictionary([("XObject", .dictionary(PDFDictionary([("LexPage", .reference(drawing))])))]))
            }
            dictionary["StructParents"] = nil
            writer.set(page.reference, .dictionary(dictionary))
        }
        try removeStructure(from: file, pages: pages, except: Set(edits.keys), into: &writer)
        return try writer.append(to: data, file: file)
    }

    private static func removeStructure(from file: PDFFile, pages: [PDFFile.Page], except edited: Set<Int>, into writer: inout Writer) throws {
        for (index, page) in pages.enumerated() where !edited.contains(index) && page.dictionary["StructParents"] != nil {
            var dictionary = page.dictionary
            dictionary["StructParents"] = nil
            writer.set(page.reference, .dictionary(dictionary))
        }
        guard let root = file.trailer["Root"]?.reference, var catalog = try file.object(root).dictionary,
              catalog["StructTreeRoot"] != nil || catalog["MarkInfo"] != nil else { return }
        catalog["StructTreeRoot"] = nil
        catalog["MarkInfo"] = nil
        writer.set(root, .dictionary(catalog))
    }

    /// What a repair made before structure was dropped left to finish: for each page it
    /// rewrote that still has marked content, the page's content without it. Writing these
    /// as edits also drops the structure tree. Nil when the file needs nothing.
    public static func earlierRepairToFinish(_ data: Data) throws -> [Int: Data]? {
        let file = try PDFFile(data)
        var repaired = false
        var pages: [Int: Data] = [:]
        for (index, page) in try file.pages().enumerated() {
            let objects = try file.resolve(try file.resolve(page.resources)?.dictionary?["XObject"])?.dictionary
            guard objects?.keys.contains(where: { $0.hasPrefix("LexText") || $0 == "LexPage" }) == true else { continue }
            repaired = true
            let content = try file.content(of: page)
            let cleaned = try PDFContentEditor.removingInvisibleText(content).content
            if cleaned != content { pages[index] = cleaned }
        }
        let tagged = try file.resolve(file.trailer["Root"])?.dictionary?["StructTreeRoot"] != nil
        return repaired && (tagged || !pages.isEmpty) ? pages : nil
    }

    /// Copies an object and everything it refers to from another file.
    private static func copy(_ object: PDFObject, from source: PDFFile, into writer: inout Writer, map: inout [Int: PDFReference]) throws -> PDFObject {
        switch object {
        case .reference(let reference):
            if let mapped = map[reference.number] { return .reference(mapped) }
            let target = writer.reserve()
            map[reference.number] = target
            let value = try copy(try source.object(reference), from: source, into: &writer, map: &map)
            writer.set(target, value)
            return .reference(target)
        case .array(let items): return .array(try items.map { try copy($0, from: source, into: &writer, map: &map) })
        case .dictionary(let dictionary): return .dictionary(try copyDictionary(dictionary, from: source, into: &writer, map: &map))
        case .stream(let dictionary, let data):
            var copied = try copyDictionary(dictionary, from: source, into: &writer, map: &map)
            copied["Length"] = nil
            return .stream(copied, data)
        default: return object
        }
    }

    private static func copyDictionary(_ dictionary: PDFDictionary, from source: PDFFile, into writer: inout Writer, map: inout [Int: PDFReference]) throws -> PDFDictionary {
        var result = PDFDictionary()
        for (key, value) in dictionary.entries where key != "Parent" {
            result[key] = try copy(value, from: source, into: &writer, map: &map)
        }
        return result
    }

    struct Writer {
        var next: Int
        var objects: [(PDFReference, PDFObject)] = []
        var reserved: Set<Int> = []

        mutating func reserve() -> PDFReference {
            defer { next += 1 }
            reserved.insert(next)
            return PDFReference(next)
        }
        mutating func add(_ object: PDFObject) -> PDFReference {
            let reference = PDFReference(next); next += 1
            objects.append((reference, object))
            return reference
        }
        mutating func set(_ reference: PDFReference, _ object: PDFObject) {
            reserved.remove(reference.number)
            objects.removeAll { $0.0.number == reference.number }
            objects.append((reference, object))
        }

        func append(to data: Data, file: PDFFile) throws -> Data {
            guard reserved.isEmpty else { throw PDFEditError.malformed("unwritten object") }
            var output = data
            if output.last != 10 && output.last != 13 { output.append(10) }
            var offsets: [Int: (offset: Int, generation: Int)] = [:]
            for (reference, object) in objects.sorted(by: { $0.0.number < $1.0.number }) {
                offsets[reference.number] = (output.count, reference.generation)
                output.append(Data("\(reference.number) \(reference.generation) obj\n".utf8))
                PDFSerializer.write(object, into: &output)
                output.append(Data("\nendobj\n".utf8))
            }
            var trailer = PDFDictionary()
            for key in ["Root", "Info", "ID"] { if let value = file.trailer[key] { trailer[key] = value } }
            trailer["Prev"] = .integer(file.startXref)
            if file.xrefIsStream {
                let number = next
                let start = output.count
                offsets[number] = (start, 0)
                let numbers = offsets.keys.sorted()
                let offsetWidth = max(1, (String(start, radix: 16).count + 1) / 2)
                var rows = Data()
                for number in numbers {
                    let entry = offsets[number]!
                    rows.append(1)
                    for shift in stride(from: (offsetWidth - 1) * 8, through: 0, by: -8) { rows.append(UInt8((entry.offset >> shift) & 0xFF)) }
                    rows.append(contentsOf: [UInt8((entry.generation >> 8) & 0xFF), UInt8(entry.generation & 0xFF)])
                }
                trailer["Type"] = .name("XRef")
                trailer["Size"] = .integer(number + 1)
                trailer["W"] = .array([.integer(1), .integer(offsetWidth), .integer(2)])
                trailer["Index"] = .array(Self.runs(numbers).flatMap { [PDFObject.integer($0.start), .integer($0.count)] })
                output.append(Data("\(number) 0 obj\n".utf8))
                PDFSerializer.write(.stream(trailer, rows), into: &output)
                output.append(Data("\nendobj\nstartxref\n\(start)\n%%EOF\n".utf8))
            } else {
                let start = output.count
                output.append(Data("xref\n".utf8))
                for run in Self.runs(offsets.keys.sorted()) {
                    output.append(Data("\(run.start) \(run.count)\n".utf8))
                    for number in run.start..<(run.start + run.count) {
                        let entry = offsets[number]!
                        output.append(Data(String(format: "%010d %05d n\r\n", entry.offset, entry.generation).utf8))
                    }
                }
                trailer["Size"] = .integer(max(file.size, next))
                output.append(Data("trailer\n".utf8))
                PDFSerializer.write(.dictionary(trailer), into: &output)
                output.append(Data("\nstartxref\n\(start)\n%%EOF\n".utf8))
            }
            return output
        }

        static func runs(_ numbers: [Int]) -> [(start: Int, count: Int)] {
            var result: [(start: Int, count: Int)] = []
            for number in numbers {
                if let last = result.last, last.start + last.count == number { result[result.count - 1].count += 1 }
                else { result.append((number, 1)) }
            }
            return result
        }
    }
}

enum PDFSerializer {
    static func write(_ object: PDFObject, into output: inout Data) {
        switch object {
        case .null: output.append(Data("null".utf8))
        case .bool(let value): output.append(Data((value ? "true" : "false").utf8))
        case .number(let raw): output.append(Data(raw.utf8))
        case .name(let name): output.append(Data(encodeName(name).utf8))
        case .string(let data):
            output.append(UInt8(ascii: "<"))
            output.append(Data(data.map { String(format: "%02X", $0) }.joined().utf8))
            output.append(UInt8(ascii: ">"))
        case .array(let items):
            output.append(UInt8(ascii: "["))
            for (offset, item) in items.enumerated() {
                if offset > 0 { output.append(32) }
                write(item, into: &output)
            }
            output.append(UInt8(ascii: "]"))
        case .dictionary(let dictionary): writeDictionary(dictionary, into: &output)
        case .reference(let reference): output.append(Data("\(reference.number) \(reference.generation) R".utf8))
        case .stream(var dictionary, let data):
            dictionary["Length"] = .integer(data.count)
            writeDictionary(dictionary, into: &output)
            output.append(Data("\nstream\n".utf8))
            output.append(data)
            output.append(Data("\nendstream".utf8))
        }
    }

    private static func writeDictionary(_ dictionary: PDFDictionary, into output: inout Data) {
        output.append(Data("<<".utf8))
        for (key, value) in dictionary.entries {
            output.append(Data(encodeName(key).utf8))
            output.append(32)
            write(value, into: &output)
            output.append(10)
        }
        output.append(Data(">>".utf8))
    }

    static func encodeName(_ name: String) -> String {
        var result = "/"
        for byte in name.utf8 {
            if byte > 32, byte < 127, PDFScanner.isRegular(byte), byte != UInt8(ascii: "#") {
                result.append(Character(UnicodeScalar(byte)))
            } else { result += String(format: "#%02X", byte) }
        }
        return result
    }
}
