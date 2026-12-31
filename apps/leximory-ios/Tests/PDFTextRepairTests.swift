import CoreText
import PDFKit
import LeximoryCore
import Testing
import UIKit
@testable import Leximory

struct PDFTextRepairTests {
    private let sentence = "The quiet river carried autumn leaves past the old mill at dawn."

    @Test func pagesAreRepairedOnlyWhenTheirTextLayerContradictsThePage() {
        let page = String(repeating: sentence + "\n", count: 4)
        // Too little print to judge, or no text layer: PDFView's own recognition handles it.
        #expect(PDFTextRepair.decide(existing: "", recognized: "Page 3", confidence: 1, placement: nil) == .keep)
        #expect(PDFTextRepair.decide(existing: "", recognized: page, confidence: 1, placement: nil) == .keep)
        #expect(PDFTextRepair.decide(existing: "JSTOR", recognized: page, confidence: 1, placement: nil) == .keep)
        // Garbled or unrelated text layers.
        let garbled = String(repeating: "\u{E001}\u{E002}abcd ", count: 20)
        #expect(PDFTextRepair.decide(existing: garbled, recognized: page, confidence: 0.4, placement: nil) == .repair)
        let unrelated = String(repeating: "Zygomorphic jxq vvb pellucid kwartz fjord nymph. ", count: 4)
        #expect(PDFTextRepair.decide(existing: unrelated, recognized: page, confidence: 0.9, placement: nil) == .repair)
        #expect(PDFTextRepair.decide(existing: unrelated, recognized: page, confidence: 0.3, placement: nil) == .keep)
        // The right words: kept unless they sit away from the print.
        #expect(PDFTextRepair.decide(existing: page, recognized: page, confidence: 0.9, placement: 0.2) == .repair)
        #expect(PDFTextRepair.decide(existing: page, recognized: page, confidence: 0.9, placement: 0.9) == .keep)
        #expect(PDFTextRepair.decide(existing: page, recognized: page, confidence: 0.9, placement: nil) == .keep)
    }

    @Test func missingUnicodeIsDistinctFromAScanWithAStamp() {
        let print = String(repeating: sentence, count: 4)
        #expect(PDFTextRepair.decide(existing: "", recognized: print, confidence: 1, placement: nil, textBytes: 450) == .repair)
        #expect(PDFTextRepair.decide(existing: "12", recognized: print, confidence: 1, placement: nil, textBytes: 450) == .repair)
        #expect(PDFTextRepair.decide(existing: "JSTOR", recognized: print, confidence: 1, placement: nil, textBytes: 5) == .keep)
        #expect(PDFTextRepair.decide(existing: "", recognized: print, confidence: 0.2, placement: nil, textBytes: 450) == .keep)
        let unmapped = String(repeating: "\u{FFFD}", count: 60)
        #expect(PDFTextRepair.decide(existing: unmapped, recognized: print, confidence: 1, placement: nil) == .repair)
    }

    @Test func missingUnicodeGetsASelectableOverlayWithoutRasterizing() async throws {
        let original = try unmappedFont()
        let document = try #require(PDFDocument(data: original))
        let before = try #require(document.page(at: 0))
        #expect(before.numberOfCharacters == 0)
        #expect(PDFTextRepair.textBytes(on: before) >= 100)
        #expect(await PDFTextRepair.assess(data: original, language: "English", around: 0).needsRepair)
        let analysis = try #require(try await PDFTextRepair.analyze(data: original, language: "English") { _, _ in })
        let normal = try analysis.output(sizeLimit: 15_000_000)
        let compact = try analysis.output(sizeLimit: normal.count - 1)
        let source = try PDFFile(original)
        let drawing = try #require(try source.pages().first?.dictionary["Contents"])
        for output in [normal, compact] {
            #expect(output.starts(with: original))
            let file = try PDFFile(output)
            let contents = try #require(try file.pages().first?.dictionary["Contents"]?.array)
            #expect(contents.last == drawing)
            let repaired = try #require(PDFDocument(data: output))
            let page = try #require(repaired.page(at: 0))
            let selected = page.selection(for: CGRect(x: 36, y: 677, width: 525, height: 20))
            #expect(selected?.string?.lowercased().contains("quiet river") == true)
            #expect(try await PDFTextRepair.analyze(data: output, language: "English") { _, _ in } == nil)
        }
    }

    @Test func compactRepairKeepsNeighboringLinesSeparate() async throws {
        let lines = [
            "Winter snow covered the distant hills overnight.",
            "Spring rain brought flowers to the garden.",
            "Summer evenings felt warm beside the river.",
            "Autumn leaves drifted across the garden path.",
        ]
        let original = try unmappedFont(lines: lines, spacing: 20)
        let analysis = try #require(try await PDFTextRepair.analyze(data: original, language: "English") { _, _ in })
        let normal = try analysis.output(sizeLimit: 15_000_000)
        let compact = try analysis.output(sizeLimit: normal.count - 1)
        let repaired = try #require(PDFDocument(data: compact))
        let page = try #require(repaired.page(at: 0))
        for (index, line) in lines.enumerated() {
            let selected = page.selectionForWord(at: CGPoint(x: 66, y: 686 - CGFloat(index) * 20))
            #expect(selected?.string == line.components(separatedBy: " ").first)
        }
        #expect(try await PDFTextRepair.analyze(data: compact, language: "English") { _, _ in } == nil)
    }

    /// Embed a subset that needs its Unicode map, then remove only the map's key.
    private func unmappedFont(lines: [String]? = nil, spacing: CGFloat = 40) throws -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        let font = CTFontCreateWithName("PingFangSC-Regular" as CFString, 18, nil)
        for (index, text) in (lines ?? Array(repeating: sentence, count: 5)).enumerated() {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
            context.textPosition = CGPoint(x: 40, y: 680 - CGFloat(index) * spacing)
            CTLineDraw(line, context)
        }
        context.endPDFPage()
        context.closePDF()
        var result = data as Data
        let key = try #require(result.range(of: Data("/ToUnicode".utf8)))
        result.replaceSubrange(key, with: Data("/NoUnicode".utf8))
        return result
    }

    @Test func garbledTextIgnoresPaddingAndShortStrings() {
        #expect(!PDFTextRepair.looksGarbled("Downloaded from JSTOR\u{0}\u{0}\u{0}\u{0}\u{0}\u{0} on 3 May"))
        #expect(PDFTextRepair.looksGarbled(String(repeating: "\u{F701}\u{F702}ordinary words ", count: 3)))
        #expect(!PDFTextRepair.looksGarbled("\u{FFFD}\u{FFFD} ok"))
        #expect(PDFTextRepair.looksGarbled(String(repeating: "\u{FFFD}word ", count: 6)))
    }

    @Test func similarityComparesLettersRegardlessOfCaseAndPunctuation() {
        #expect(PDFTextRepair.similarity("The River, calm.", "the river calm") == 1)
        #expect(PDFTextRepair.similarity("abc", "xyz") == 0)
        #expect(PDFTextRepair.similarity("", "") == 0)
        let close = PDFTextRepair.similarity("the quiet river", "the quiet rivers")
        #expect(close > 0.9 && close < 1)
    }

    @Test func samplePagesStartWhereTheReaderIs() {
        #expect(PDFTextRepair.samplePages(count: 0, current: 0).isEmpty)
        #expect(PDFTextRepair.samplePages(count: 1, current: 4) == [0])
        #expect(PDFTextRepair.samplePages(count: 31, current: 5) == [5, 7, 15, 23])
        #expect(PDFTextRepair.samplePages(count: 31, current: 15) == [15, 7, 23])
        #expect(PDFTextRepair.samplePages(count: 4, current: -2) == [0, 1, 2, 3])
    }

    @Test func wordRangesSplitOnWhitespace() {
        let text = "  quiet\triver\ncalm "
        #expect(PDFTextRepair.wordRanges(in: text).map { String(text[$0]) } == ["quiet", "river", "calm"])
        #expect(PDFTextRepair.wordRanges(in: " \n").isEmpty)
    }

    @Test func driftedTextLayerIsReplacedInPlace() async throws {
        let original = drifted()
        let before = try #require(PDFDocument(data: original)?.page(at: 0))
        #expect(PDFTextRepair.decide(existing: before.string ?? "", recognized: sentence, confidence: 1, placement: nil) == .keep)
        #expect(await PDFTextRepair.assess(data: original, language: "English", around: 0).needsRepair)

        let analysis = try #require(try await PDFTextRepair.analyze(data: original, language: "English") { _, _ in })
        let output = try analysis.output(sizeLimit: 15_000_000)
        // The scan's bytes stay as they were; the repair is appended.
        #expect(output.starts(with: original))
        let page = try #require(PDFDocument(data: output)?.page(at: 0))
        let words = (page.string ?? "").lowercased()
        #expect(words.contains("river") && words.contains("mill"))
        // Text selected over a printed word is that word.
        let line = try #require(page.selection(for: CGRect(x: 40, y: 660, width: 520, height: 30))?.string?.lowercased())
        #expect(line.contains("quiet") && line.contains("river"))
        #expect(try await PDFTextRepair.analyze(data: output, language: "English") { _, _ in } == nil)
    }

    @MainActor @Test func cleanSamplesDoNotHideDriftOnANewlyVisitedPage() async throws {
        let document = PDFDocument()
        for index in 0..<8 {
            let page = PDFPage()
            page.setBounds(CGRect(x: 0, y: 0, width: 612, height: 792), for: .mediaBox)
            document.insert(page, at: index)
        }
        let bad = try #require(PDFDocument(data: drifted()))
        document.insert(try #require(bad.page(at: 0)), at: 7)
        let data = try #require(document.dataRepresentation())
        let id = UUID().uuidString
        let model = PDFTextRepairModel(textID: id, version: "one", language: "English", writable: true,
                                       source: { data }, replace: { _ in Issue.record("Checking should not replace the file"); return nil })
        defer { PDFTextRepairModel.record(nil, textID: id, version: "one") }
        await model.assess(around: 0)
        #expect(model.needed == false)
        #expect(PDFTextRepairModel.verdict(textID: id, version: "one") == nil)
        await model.assess(around: 7)
        #expect(model.needed)
        #expect(PDFTextRepairModel.verdict(textID: id, version: "one") == true)
    }

    @Test func sparseDriftIsDetectedAndThePrintedWordCanBeSelected() async throws {
        let data = drifted(lineCount: 1, text: "Quiet rivers flow downstream")
        let analysis = try #require(try await PDFTextRepair.analyze(data: data, language: "English") { _, _ in })
        let output = try analysis.output(sizeLimit: 15_000_000)
        let repaired = try #require(PDFDocument(data: output))
        let page = try #require(repaired.page(at: 0))
        let selected = page.selectionForWord(at: CGPoint(x: 112, y: 682))
        #expect(selected?.string?.lowercased() == "rivers")
        #expect(try await PDFTextRepair.analyze(data: output, language: "English") { _, _ in } == nil)
    }

    @Test(arguments: [0, 90, 180, 270])
    func croppedPageRetainsItsRotationAndSelectionCoordinates(rotation: Int) async throws {
        let source = try #require(PDFDocument(data: drifted()))
        let first = try #require(source.page(at: 0))
        let crop = CGRect(x: 20, y: 28, width: 575, height: 725)
        first.setBounds(crop, for: .cropBox)
        first.rotation = rotation
        let data = try #require(source.dataRepresentation())
        let analysis = try #require(try await PDFTextRepair.analyze(data: data, language: "English") { _, _ in })
        let output = try analysis.output(sizeLimit: 15_000_000)
        let repaired = try #require(PDFDocument(data: output))
        let page = try #require(repaired.page(at: 0))
        #expect(page.rotation == rotation)
        #expect(page.bounds(for: .cropBox) == crop)
        #expect(page.selectionForWord(at: CGPoint(x: 140, y: 682))?.string?.lowercased() == "river")
    }

    @Test func shiftedBlockIsRepairedEvenWhenMostLinesAreAligned() async throws {
        let lines = [
            "Winter snow covered the distant hills overnight.",
            "Spring rain brought flowers to the garden.",
            "Summer evenings felt warm beside the river.",
            "Autumn leaves drifted across the garden path.",
            "Fishermen returned from the lake before dark.",
            "Clouds floated over the valley as the sun set.",
            "Bright lanterns hung from the wooden bridge.",
            "Several families gathered beside the station."
        ]
        let aligned = scan(lines, shifted: [])
        #expect(try await PDFTextRepair.analyze(data: aligned, language: "English") { _, _ in } == nil)
        let original = scan(lines, shifted: [6, 7])
        let analysis = try #require(try await PDFTextRepair.analyze(data: original, language: "English") { _, _ in })
        let output = try analysis.output(sizeLimit: 15_000_000)
        let document = try #require(PDFDocument(data: output))
        let page = try #require(document.page(at: 0))
        for index in [0, 6, 7] {
            let selected = page.selectionForWord(at: CGPoint(x: 68, y: 682 - CGFloat(index) * 36))
            #expect(selected?.string == lines[index].components(separatedBy: " ").first)
        }
        #expect(try await PDFTextRepair.analyze(data: output, language: "English") { _, _ in } == nil)
    }

    @Test(arguments: [
        (["Acknowledgments"], "English"),
        (["Map of the Bay"], "English"),
        (["春天的花园里有很多花"], "Chinese"),
        (["日本の美しい風景"], "Japanese"),
        (["12 34 56 78", "23 45 67 89", "31 52 74 96"], "English")
    ])
    func shortAndUnspacedTextIsCheckedAgainstItsPosition(lines: [String], language: String) async throws {
        let aligned = scan(lines, shifted: [])
        #expect(try await PDFTextRepair.analyze(data: aligned, language: language) { _, _ in } == nil)
        let original = scan(lines, shifted: Set(lines.indices))
        let analysis = try #require(try await PDFTextRepair.analyze(data: original, language: language) { _, _ in })
        let output = try analysis.output(sizeLimit: 15_000_000)
        #expect(try await PDFTextRepair.analyze(data: output, language: language) { _, _ in } == nil)
        let repaired = try #require(PDFDocument(data: output))
        let page = try #require(repaired.page(at: 0))
        let selected = try #require(page.selection(for: CGRect(x: 40, y: 665, width: 480, height: 28))?.string)
        #expect(PDFTextRepair.similarity(selected, lines[0]) > 0.8)
    }

    @Test func compactOverlayCanSwitchUnicodeMapsWithinALine() throws {
        let original = try unmappedFont()
        let document = try #require(PDFDocument(data: original))
        let page = try #require(document.page(at: 0))
        let alphabet = (0..<210).map { String(UnicodeScalar(0x4E00 + $0)!) }
        var words: [PDFTextRepair.RecognizedWord] = []
        for i in 0..<7 {
            let y = 0.8 - Double(i) * 0.06
            let text = alphabet[(i * 30)..<(i * 30 + 30)].joined()
            words.append(.init(text: text, corners: [CGPoint(x: 0.1, y: y), CGPoint(x: 0.9, y: y),
                                                     CGPoint(x: 0.1, y: y + 0.022)], trailingSpace: false))
        }
        let edits: [Int: PDFTextRepair.PageEdit] = [0: .overlay(words)]
        let overlay = try #require(PDFTextRepair.CompactOverlay(edits))
        let edit = overlay.edit(words, geometry: .init(page))
        let output = try PDFIncrementalEditor.apply([0: edit], to: original, graft: nil, origins: [:])
        #expect(try PDFTextRepair.verify(output, pageCount: 1, edits: edits))
        let repaired = try #require(PDFDocument(data: output))
        let extracted = try #require(repaired.page(at: 0)?.string)
        #expect(extracted.filter { !$0.isWhitespace } == alphabet.joined())
    }

    @Test func verificationDistinguishesRegionalDriftFromSwappedReadingOrder() throws {
        let labels = ["Aspen", "Birch", "Cedar", "Maple", "Spruce", "Willow", "Hazel", "Larch"]
        let data = scan(labels, shifted: [])
        func verify(offsets: [Int: CGPoint]) throws -> Bool {
            let words = labels.enumerated().map { index, text in
                let offset = offsets[index] ?? .zero
                let x = (48 + offset.x) / 612
                let y = (674 - CGFloat(index) * 36 + offset.y) / 792
                return PDFTextRepair.RecognizedWord(text: text, corners: [
                    CGPoint(x: x, y: y), CGPoint(x: x + 0.10, y: y), CGPoint(x: x, y: y + 0.021)
                ], trailingSpace: false)
            }
            return try PDFTextRepair.verify(data, pageCount: 1, edits: [0: .overlay(words)])
        }
        #expect(try verify(offsets: [:]))
        #expect(try verify(offsets: [2: CGPoint(x: 0, y: -36), 3: CGPoint(x: 0, y: 36)]))
        for shift in [CGPoint(x: 120, y: 0), CGPoint(x: 0, y: 90), CGPoint(x: 90, y: -60)] {
            #expect(try !verify(offsets: [2: shift, 3: shift]))
        }
    }

    @Test func verificationRejectsTextInTheWrongPlace() throws {
        let word = PDFTextRepair.RecognizedWord(text: "Acknowledgments", corners: [
            CGPoint(x: 0.08, y: 0.85), CGPoint(x: 0.32, y: 0.85), CGPoint(x: 0.08, y: 0.87)
        ], trailingSpace: false)
        let edits: [Int: PDFTextRepair.PageEdit] = [0: .redraw([word])]
        #expect(try PDFTextRepair.verify(scan([word.text], shifted: []), pageCount: 1, edits: edits))
        #expect(try !PDFTextRepair.verify(scan([word.text], shifted: [0]), pageCount: 1, edits: edits))
    }

    private func drifted(lineCount: Int = 4, text: String? = nil) -> Data {
        let lines = (0..<lineCount).map { index in
            let words = (text ?? sentence).split(separator: " ")
            return words[(index * 2)...].joined(separator: " ") + " " + words[..<(index * 2)].joined(separator: " ")
        }
        return scan(lines, shifted: Set(lines.indices))
    }

    private func scan(_ lines: [String], shifted: Set<Int>) -> Data {
        let size = CGSize(width: 612, height: 792)
        let format = UIGraphicsImageRendererFormat(); format.scale = 2; format.opaque = true
        let print = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.white.setFill(); UIRectFill(CGRect(origin: .zero, size: size))
            for (index, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 48, y: 100 + CGFloat(index) * 36),
                                        withAttributes: [.font: UIFont(name: "Times New Roman", size: 18)!, .foregroundColor: UIColor.black])
            }
        }
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        let context = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.draw(print.cgImage!, in: box)
        context.setTextDrawingMode(.invisible)
        let font = CTFontCreateWithName("TimesNewRomanPSMT" as CFString, 18, nil)
        for (index, line) in lines.enumerated() {
            let text = CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: [.font: font]))
            context.textPosition = CGPoint(x: 48, y: size.height - 118 - CGFloat(index) * 36 - (shifted.contains(index) ? 200 : 0))
            CTLineDraw(text, context)
        }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
