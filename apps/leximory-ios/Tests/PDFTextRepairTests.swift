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
        #expect(await PDFTextRepair.needsRepair(data: original, language: "English", around: 0))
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

    /// Embed a subset that needs its Unicode map, then remove only the map's key.
    private func unmappedFont() throws -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        let font = CTFontCreateWithName("PingFangSC-Regular" as CFString, 18, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: sentence, attributes: [.font: font]))
        for index in 0..<5 {
            context.textPosition = CGPoint(x: 40, y: 680 - CGFloat(index) * 40)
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
        #expect(await PDFTextRepair.needsRepair(data: original, language: "English", around: 0))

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

    /// A page printed as an image with its text layer 200 points below the print.
    private func drifted() -> Data {
        let size = CGSize(width: 612, height: 792)
        let lines = (0..<4).map { index in
            let words = sentence.split(separator: " ")
            return words[(index * 2)...].joined(separator: " ") + " " + words[..<(index * 2)].joined(separator: " ")
        }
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
        let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
        for (index, line) in lines.enumerated() {
            let text = CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: [.font: font]))
            context.textPosition = CGPoint(x: 48, y: size.height - 118 - CGFloat(index) * 36 - 200)
            CTLineDraw(text, context)
        }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
