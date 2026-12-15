import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import LeximoryCore

struct PDFIncrementalEditorTests {
    @Test func invisibleTextIsRemovedAndEveryOtherOperatorIsKept() throws {
        let content = Data("""
        q BT /F1 12 Tf 3 Tr 10 10 Td (hidden) Tj ET Q
        q BT 0 Tr (shown) Tj ET Q
        q 3 Tr BT [(a) 5 (b)] TJ (next) ' 1 2 (spaced) " ET Q
        BT (restored) Tj ET
        BI /W 1 /H 1 /BPC 8 /CS /G ID \u{1}Tj EI
        """.utf8)
        let result = try PDFContentEditor.removingInvisibleText(content)
        let text = String(decoding: result.content, as: UTF8.self)
        #expect(result.removed == 4)
        #expect(result.visible == 2)
        #expect(!text.contains("hidden") && !text.contains("(a)") && !text.contains("next") && !text.contains("spaced"))
        #expect(text.contains("q BT 0 Tr (shown) Tj ET Q"))
        // A removed line break keeps moving to the next line, and " keeps its spacing.
        #expect(text.contains("T* 1 Tw 2 Tc T*"))
        // Render mode outlives ET; the state restored by Q draws again.
        #expect(text.contains("BT (restored) Tj ET"))
        #expect(text.contains("ID \u{1}Tj EI"))
        #expect(text.contains("q BT /F1 12 Tf 3 Tr 10 10 Td  ET Q"))
    }

    @Test func markedContentGoesExceptOptionalContent() throws {
        let content = Data("""
        /Span <</MCID 0>> BDC BT 3 Tr (hidden) Tj ET EMC
        /OC /Layer1 BDC /Artifact BMC BT 0 Tr (stamp) Tj ET EMC EMC
        """.utf8)
        let result = try PDFContentEditor.removingInvisibleText(content)
        let text = String(decoding: result.content, as: UTF8.self)
        #expect(!text.contains("MCID") && !text.contains("Artifact") && !text.contains("hidden"))
        #expect(text.contains("/OC /Layer1 BDC") && text.contains("(stamp) Tj"))
        #expect(text.components(separatedBy: "EMC").count - 1 == 1)
    }

    @Test func classicFileGetsAnUpdateThatKeepsItsBytesAndInheritedResources() throws {
        let original = Self.classicFixture()
        let file = try PDFFile(original)
        let pages = try file.pages()
        #expect(pages.count == 2)
        let stripped = try PDFContentEditor.removingInvisibleText(try file.content(of: pages[0]))
        #expect(stripped.removed == 1 && stripped.visible == 1)

        let output = try PDFIncrementalEditor.apply([0: .replaceText(content: stripped.content, overlay: 0)],
                                                    to: original, graft: Self.graft(), origins: [0: (5, 7)])
        #expect(output.starts(with: original))
        let updated = try PDFFile(output)
        #expect(!updated.xrefIsStream)
        #expect(updated.trailer["Prev"]?.int == file.startXref)
        #expect(updated.size > file.size)
        let page = try #require(try updated.pages().first)
        #expect(try updated.resolve(page.dictionary["Contents"])?.array?.count == 2)
        let resources = try #require(try updated.resolve(page.dictionary["Resources"])?.dictionary)
        #expect(try updated.resolve(resources["Font"])?.dictionary?["F1"] != nil)
        let form = try #require(try updated.resolve(try updated.resolve(resources["XObject"])?.dictionary?["LexText"]))
        guard case .stream(let formDictionary, _) = form else { Issue.record("form is not a stream"); return }
        #expect(formDictionary["Subtype"]?.nameValue == "Form")
        #expect(formDictionary["Matrix"]?.array?.compactMap(\.double) == [1, 0, 0, 1, 5, 7])
        let drawn = String(decoding: try updated.content(of: page), as: UTF8.self)
        #expect(!drawn.contains("Hidden") && drawn.contains("Footer") && drawn.contains("/LexText Do"))

        let document = try #require(PDFDocument(data: output))
        #expect(document.pageCount == 2)
        let text = document.page(at: 0)?.string ?? ""
        #expect(text.contains("Footer") && !text.contains("Hidden"))
        #expect(document.page(at: 1)?.string?.contains("Second") == true)
    }

    @Test func xrefStreamFileWithObjectStreamGetsAnXrefStreamUpdate() throws {
        let original = Self.streamFixture()
        let file = try PDFFile(original)
        #expect(file.xrefIsStream)
        #expect(try file.pages().count == 1)

        let output = try PDFIncrementalEditor.apply([0: .replaceDrawing(page: 0)], to: original, graft: Self.graft(), origins: [:])
        #expect(output.starts(with: original))
        let update = String(decoding: output[original.count...], as: UTF8.self)
        #expect(update.contains("/XRef") && !update.contains("trailer"))
        let updated = try PDFFile(output)
        #expect(updated.xrefIsStream)
        let page = try #require(try updated.pages().first)
        #expect(String(decoding: try updated.content(of: page), as: UTF8.self).contains("/LexPage Do"))
        let document = try #require(PDFDocument(data: output))
        #expect(document.pageCount == 1)
        #expect(document.page(at: 0)?.string?.contains("Hidden") != true)
    }

    @Test func structureTreeIsDroppedWithTheTextItMarks() throws {
        let original = Self.classicFixture(tagged: true)
        #expect(try PDFIncrementalEditor.earlierRepairToFinish(original) == nil)
        let file = try PDFFile(original)
        let stripped = try PDFContentEditor.removingInvisibleText(try file.content(of: try file.pages()[0]))
        let output = try PDFIncrementalEditor.apply([0: .replaceText(content: stripped.content, overlay: 0)],
                                                    to: original, graft: Self.graft(), origins: [:])
        let updated = try PDFFile(output)
        let catalog = try #require(try updated.resolve(updated.trailer["Root"])?.dictionary)
        #expect(catalog["StructTreeRoot"] == nil && catalog["MarkInfo"] == nil)
        #expect(catalog["Pages"] != nil)
        #expect(try updated.pages().allSatisfy { $0.dictionary["StructParents"] == nil })
        #expect(try updated.pages()[1].dictionary["Contents"] == file.pages()[1].dictionary["Contents"])
        #expect(PDFDocument(data: output)?.pageCount == 2)

        // A repair that kept the tree and the marked content is finished by rewriting
        // its pages without the marks, which also drops the tree.
        let root = try #require(updated.trailer["Root"]?.reference)
        var restore = PDFIncrementalEditor.Writer(next: updated.size)
        restore.set(root, try file.object(root))
        let page = try updated.pages()[0]
        var dictionary = page.dictionary
        dictionary["Contents"] = .reference(restore.add(.stream(PDFDictionary(), Data("/Span <</MCID 0>> BDC EMC q /LexText Do Q".utf8))))
        restore.set(page.reference, .dictionary(dictionary))
        let earlier = try restore.append(to: output, file: updated)
        let finish = try #require(try PDFIncrementalEditor.earlierRepairToFinish(earlier))
        let cleaned = String(decoding: try #require(finish[0]), as: UTF8.self)
        #expect(cleaned.contains("/LexText Do") && !cleaned.contains("MCID") && !cleaned.contains("EMC"))
        let finished = try PDFIncrementalEditor.apply(finish.mapValues { .replaceText(content: $0, overlay: nil) },
                                                      to: earlier, graft: nil, origins: [:])
        #expect(try PDFIncrementalEditor.earlierRepairToFinish(finished) == nil)
        #expect(PDFDocument(data: finished)?.pageCount == 2)
    }

    @Test func encryptedFilesAreLeftAlone() throws {
        var fixture = String(decoding: Self.classicFixture(), as: UTF8.self)
        fixture = fixture.replacingOccurrences(of: "/Root 1 0 R", with: "/Root 1 0 R /Encrypt << /Filter /Standard >>")
        #expect(throws: PDFEditError.unsupported("encrypted")) { try PDFFile(Data(fixture.utf8)) }
    }

    // MARK: - Fixtures

    private static func stream(_ content: String, extra: String = "") -> String {
        "<< /Length \(content.utf8.count)\(extra) >>\nstream\n\(content)\nendstream"
    }

    private static let pageOne = "BT /F1 12 Tf 3 Tr 20 100 Td (Hidden words) Tj ET BT /F1 9 Tf 0 Tr 20 20 Td (Footer) Tj ET"

    /// Two pages that inherit their font from the page tree, with a classic xref table.
    /// `tagged` adds a structure tree, as publishers' accessible PDFs carry.
    static func classicFixture(tagged: Bool = false) -> Data {
        let catalog = tagged ? " /StructTreeRoot 8 0 R /MarkInfo << /Marked true >>" : ""
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R\(catalog) >>",
            "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /Resources << /Font << /F1 7 0 R >> >> >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 200] /Contents 5 0 R\(tagged ? " /StructParents 0" : "") >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 200] /Contents 6 0 R\(tagged ? " /StructParents 1" : "") >>",
            stream(pageOne),
            stream("BT /F1 12 Tf 20 100 Td (Second page) Tj ET"),
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        ] + (tagged ? ["<< /Type /StructTreeRoot /K [] >>"] : [])
        var output = Data("%PDF-1.7\n".utf8)
        var offsets: [Int] = []
        for (index, body) in objects.enumerated() {
            offsets.append(output.count)
            output.append(Data("\(index + 1) 0 obj\n\(body)\nendobj\n".utf8))
        }
        let xref = output.count
        var table = "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets { table += String(format: "%010d 00000 n \n", offset) }
        table += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        output.append(Data(table.utf8))
        return output
    }

    /// One page whose dictionary and font live in an object stream, indexed by an xref stream.
    static func streamFixture() -> Data {
        let page = "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 200] /Contents 3 0 R /Resources << /Font << /F1 6 0 R >> >> >>"
        let font = "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
        let header = "5 0 6 \(page.utf8.count + 1) "
        let packed = header + page + " " + font
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [5 0 R] /Count 1 >>",
            stream(pageOne),
            stream(packed, extra: " /Type /ObjStm /N 2 /First \(header.utf8.count)"),
        ]
        var output = Data("%PDF-1.7\n".utf8)
        var offsets: [Int] = []
        for (index, body) in objects.enumerated() {
            offsets.append(output.count)
            output.append(Data("\(index + 1) 0 obj\n\(body)\nendobj\n".utf8))
        }
        let xref = output.count
        func row(_ type: UInt8, _ field: Int, _ last: UInt8) -> [UInt8] { [type, UInt8(field >> 8), UInt8(field & 0xff), last] }
        var rows = row(0, 0, 0xff)
        for offset in offsets { rows += row(1, offset, 0) }
        rows += row(2, 4, 0) + row(2, 4, 1) + row(1, xref, 0)
        output.append(Data("7 0 obj\n<< /Type /XRef /Size 8 /W [1 2 1] /Root 1 0 R /Length \(rows.count) >>\nstream\n".utf8))
        output.append(contentsOf: rows)
        output.append(Data("\nendstream\nendobj\nstartxref\n\(xref)\n%%EOF\n".utf8))
        return output
    }

    /// A Core Graphics page, as the app draws repaired text.
    static func graft() -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 300, height: 200)
        let context = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 10, y: 10, width: 20, height: 20))
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
