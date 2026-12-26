import Foundation
import SwiftUI
import Testing
import PDFKit
import WebKit
import OpenAPIRuntime
import HTTPTypes
import LeximoryCore
@testable import Leximory

@MainActor @Suite(.serialized) struct EbookPreannotationTests {
    private func wait(_ predicate: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while !predicate(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(predicate())
    }
    @Test func defaultOnRespectsOptOutAndOfflineReopeningNeverStartsPaidWork() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let origin = URL(string: "https://annotation.example")!
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "reader")
        let transport = AnnotationTransport()
        let client = MobileClient(baseURL: origin, transport: transport, token: { _ in "test" }, localStore: store)
        let model = EbookPreannotationModel(textID: "book", sourceVersion: "v1", client: client, settleDelay: .zero)
        await model.restorePreference()
        #expect(model.enabled == true)
        await client.setEbookPreannotationEnabled(false)
        await model.restorePreference()
        #expect(model.enabled == false)
        let units = (1...3).map { EbookAnnotationUnit(location: "pdf:\($0):0", text: "The bank. Another bank.") }
        model.setWindow(units)
        #expect(await transport.count == 0)
        model.setEnabled(true)
        model.setWindow(units)
        try await wait { model.annotations.count == 3 }
        #expect(await transport.count == 3)
        model.stop()
        await client.setEbookPreannotationEnabled(true)
        await store.setOnline(false)
        let reopened = EbookPreannotationModel(textID: "book", sourceVersion: "v1", client: client, settleDelay: .zero)
        reopened.resume(online: false, active: true)
        await reopened.restorePreference()
        reopened.setWindow(units)
        try await wait { reopened.annotations.count == 3 }
        #expect(await transport.count == 3)
        reopened.setEnabled(false)
        #expect(reopened.annotations.isEmpty)
        reopened.stop()
    }
    @Test(arguments: [false, true])
    func pdfUnderlineTargetsSecondOccurrenceAndOpensItsSavedDefinition(denseBackground: Bool) async throws {
        let bytes = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { context in
            context.beginPage()
            if denseBackground {
                context.cgContext.setFillColor(UIColor.darkGray.cgColor)
                context.cgContext.fill(CGRect(x: 30, y: 55, width: 300, height: 60))
            }
            ("The bank. Another bank." as NSString).draw(at: CGPoint(x: 45, y: 70), withAttributes: [.font: UIFont.systemFont(ofSize: 18)])
        }
        let document = try #require(PDFDocument(data: bytes)), page = try #require(document.page(at: 0))
        let text = try #require(page.string)
        let transport = AnnotationTransport()
        let client = MobileClient(baseURL: URL(string: "https://annotation.example")!, transport: transport, token: { _ in "test" })
        let model = EbookPreannotationModel(textID: "book", sourceVersion: "v1", client: client, settleDelay: .zero)
        let reader = EbookReaderState(); reader.preannotations = model
        model.setEnabled(true); model.setWindow(EbookAnnotationUnit.pdfPage(1, text: text))
        try await wait { model.annotations.count == 1 }
        let view = LearningPDFView(frame: CGRect(x: 0, y: 0, width: 390, height: 844)); view.reader = reader
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .light
        window.frame = view.frame; window.rootViewController = UIViewController(); window.rootViewController?.view.addSubview(view); window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        view.autoScales = true; view.document = document; view.layoutDocumentView()
        let coordinator = PDFReaderView(data: bytes, reader: reader, command: nil).makeCoordinator()
        coordinator.observe(view)
        reader.bookmarks = [EbookBookmark(id: 42, quote: text.trimmingCharacters(in: .whitespacesAndNewlines), chapter: nil, location: "1")]
        coordinator.updateBookmarks(in: view)
        coordinator.updateAnnotations(in: view)
        let stroke = try #require(page.annotations.compactMap { $0 as? EbookPDFPreannotation }.first)
        let second = (text as NSString).range(of: "bank", options: .backwards)
        let expected = try #require(page.selection(for: second))
        #expect(abs(stroke.bounds.midX - expected.bounds(for: page).midX) < 1)
        let surface = try #require(view.documentView)
        let line = try #require(surface.layer.sublayers?.compactMap { $0 as? CAShapeLayer }.first)
        let original = line.frame
        let path = try #require(line.path)
        #expect(path.boundingBox.height < 0.1)
        #expect(path.boundingBox.width > 0)
        #expect(line.zPosition > 0)
        try await Task.sleep(for: .milliseconds(200))
        #expect(line.superlayer === surface.layer)
        #expect(!stroke.shouldDisplay)
        #expect(!line.shouldRasterize)
        #expect(line.contentsScale >= view.traitCollection.displayScale)
        #expect(line.lineCap == .round)
        let lightColor = LeximoryPalette.annotationUnderlineUI.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).cgColor
        #expect(line.strokeColor == lightColor)
        window.overrideUserInterfaceStyle = .dark
        try await wait { line.strokeColor != lightColor }
        let darkColor = UIColor(cgColor: try #require(line.strokeColor))
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        #expect(darkColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        #expect(abs(red * 255 - 102) < 1)
        #expect(abs(green * 255 - 114) < 1)
        #expect(abs(blue * 255 - 58) < 1)
        #expect(abs(alpha - 0.75) < 0.001)
        #expect(line.superlayer === surface.layer)
        window.overrideUserInterfaceStyle = .light
        try await wait { line.strokeColor == lightColor }
        let format = UIGraphicsImageRendererFormat(); format.scale = 3; format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: line.bounds.size, format: format).image { context in
            line.render(in: context.cgContext)
        }
        let cgImage = try #require(image.cgImage), data = try #require(cgImage.dataProvider?.data)
        let pixels = try #require(CFDataGetBytePtr(data))
        let alphas = stride(from: 3, to: cgImage.bytesPerRow * cgImage.height, by: 4).map { pixels[$0] }
        let darkest = try #require(alphas.max())
        #expect(darkest > 0)
        #expect(alphas.contains { $0 > 0 && $0 < darkest }, "Rounded edges retain subpixel coverage")
        view.scaleFactor *= 1.5; view.layoutDocumentView(); coordinator.updateUnderlines()
        #expect(line.frame != original)
        #expect(line.superlayer === surface.layer)
        let point = view.convert(CGPoint(x: stroke.bounds.midX, y: stroke.bounds.midY), from: page)
        #expect(view.highlight(at: point)?.bookmarkID == 42)
        #expect(view.activateMarkedText(at: point))
        #expect(reader.annotationSelection?.prepared.annotation.definition.lemma == "bank")
        #expect(reader.menuSelection == nil)
        #expect(view.activateMarkedText(at: point))
        #expect(reader.annotationSelection == nil)
        #expect(view.activateMarkedText(at: point))
        #expect(reader.annotationSelection?.prepared.annotation.definition.lemma == "bank")
        let first = try #require(page.selection(for: (text as NSString).range(of: "bank")))
        let firstBounds = first.bounds(for: page)
        let unannotated = view.convert(CGPoint(x: firstBounds.midX, y: firstBounds.midY), from: page)
        #expect(view.activateMarkedText(at: unannotated))
        #expect(reader.annotationSelection == nil)
        #expect(reader.menuSelection?.bookmarkID == 42)
        #expect(view.activateMarkedText(at: point))
        #expect(reader.annotationSelection?.prepared.annotation.definition.lemma == "bank")
        #expect(reader.menuSelection == nil)
        model.setEnabled(false); coordinator.updateAnnotations(in: view)
        #expect(page.annotations.compactMap { $0 as? EbookPDFPreannotation }.isEmpty)
        #expect(page.annotations.compactMap { $0 as? EbookPDFHighlight }.count == 1)
        #expect(line.superlayer == nil)
        model.stop()
    }
    @Test func verticalPDFDrawsOneRightSideUnderline() async throws {
        let bounds = CGRect(x: 0, y: 0, width: 390, height: 620)
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            context.beginPage()
            let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 20)]
            for (index, glyph) in "東京の美術館。".enumerated() {
                (String(glyph) as NSString).draw(at: CGPoint(x: 300, y: 70 + index * 22), withAttributes: attributes)
            }
        }
        let document = try #require(PDFDocument(data: data)), page = try #require(document.page(at: 0))
        let text = try #require(page.string) as NSString
        let start = text.range(of: "東"), end = text.range(of: "京")
        try #require(start.location != NSNotFound && end.location != NSNotFound)
        let word = text.substring(with: NSUnionRange(start, end))
        let transport = AnnotationTransport(quote: word)
        let client = MobileClient(baseURL: URL(string: "https://annotation.example")!, transport: transport, token: { _ in "test" })
        let model = EbookPreannotationModel(textID: "book", sourceVersion: "v1", client: client, settleDelay: .zero)
        let reader = EbookReaderState(); reader.preannotations = model
        model.setWindow(EbookAnnotationUnit.pdfPage(1, text: text as String))
        defer { model.stop() }
        try await wait { model.annotations.count == 1 }

        let view = LearningPDFView(frame: bounds); view.reader = reader; view.document = document
        view.layoutDocumentView()
        let coordinator = PDFReaderView(data: data, reader: reader, command: nil).makeCoordinator()
        coordinator.observe(view)
        coordinator.updateAnnotations(in: view)
        let marks = page.annotations.compactMap { $0 as? EbookPDFPreannotation }
        #expect(marks.count == 1)
        let mark = try #require(marks.first)
        let surface = try #require(view.documentView)
        let stroke = try #require(surface.layer.sublayers?.compactMap { $0 as? CAShapeLayer }.first)
        let path = try #require(stroke.path).boundingBox
        #expect(path.width < 0.1)
        let rightEdge = view.convert(CGPoint(x: mark.bounds.maxX, y: mark.bounds.midY), from: page)
        #expect(stroke.frame.minX + path.midX > surface.convert(rightEdge, from: view).x)
        let strokePoint = surface.convert(CGPoint(x: stroke.frame.minX + path.midX, y: stroke.frame.minY + path.midY), to: view)
        #expect(view.preannotation(at: strokePoint) === mark)
    }
    @Test(.timeLimit(.minutes(2)), arguments: [false, true], [false, true])
    func epubUnderlinesPreserveRubySourceAndPosition(japanese: Bool, longParagraph: Bool) async throws {
        let url = try #require(Bundle.main.url(forResource: "ebook-reader", withExtension: "html"))
        let fixture = try #require(Bundle.main.url(forResource: "reader-fixture", withExtension: "epub"))
        let configuration = WKWebViewConfiguration()
        let probe = AnnotationWebProbe(); configuration.userContentController.add(probe, name: "reader")
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        window.frame = web.frame; window.rootViewController = UIViewController(); window.rootViewController?.view.addSubview(web); window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey(); configuration.userContentController.removeScriptMessageHandler(forName: "reader") }
        web.navigationDelegate = probe; try await probe.load(web, url: url)
        let result = try #require(try await web.callAsyncJavaScript("""
            const archive = await JSZip.loadAsync(bytes, {base64:true});
            const entry = Object.values(archive.files).find(e => /one.xhtml$/.test(e.name));
            const doc = new DOMParser().parseFromString(await entry.async('string'), 'application/xhtml+xml');
            const sentence = japanese ? '<ruby>東京<rt>とうきょう</rt></ruby>の庭。<ruby>東京<rt>とうきょう</rt></ruby>の川。' : 'The bank. Another bank. ';
            doc.body.innerHTML = longParagraph ? '<p>' + sentence.repeat(600) + '</p>' : japanese ? '<p>'+sentence+'</p>' : '<ul><li>Before<p>The bank.</p>Another <em>bank</em>.</li></ul>';
            archive.file(entry.name, new XMLSerializer().serializeToString(doc));
            const bookmark = {id:42,quote:textWithoutRuby(doc.body),color:'sage'};
            await openBook(await archive.generateAsync({type:'base64'}), '', {}, theme, [bookmark]);
            await navigationIdle(); await chapterPainted();
            const units = readerAnnotationViewport();
            const unit = units.filter(u => u.text.includes(japanese ? '東京' : 'bank')).at(-1);
            if (!unit) throw Error('No visible annotation passage');
            const origin = readerPreloadState();
            const quote = japanese ? '東京' : 'bank', start = unit.text.lastIndexOf(quote);
            readerAnnotationMarks([{id:'word',location:unit.location,start,length:quote.length,quote}]);
            const contents = rendition.getContents()[0], body = contents.document.body;
            const layer = document.querySelector('[data-leximory-annotation-layer]');
            const stroke = layer?.firstElementChild;
            if (!stroke) throw Error('No underline');
            readerAnnotationMarks([{id:'word',location:unit.location,start,length:quote.length,quote}]);
            const stableStroke = stroke === layer.firstElementChild;
            const rect = stroke.getBoundingClientRect(), frame = rendition.manager.views.first().iframe.getBoundingClientRect();
            const x = rect.x+(japanese ? 5 : rect.width/2), y = rect.y+(japanese ? rect.height/2 : -3);
            const event = type => new contents.window.PointerEvent(type, {bubbles:true,clientX:x-frame.left,clientY:y-frame.top});
            contents.document.dispatchEvent(event('pointerdown'));
            const immediateFeedback = !!document.querySelector('[data-leximory-press]');
            contents.document.dispatchEvent(event('pointerup'));
            const tapped = readerTapMarkedText(x/innerWidth,y/innerHeight);
            const saved = contents.document.querySelector('[data-leximory-bookmark]');
            if (!saved) throw Error('No overlapping highlight');
            const walker = contents.document.createTreeWalker(saved, NodeFilter.SHOW_TEXT);
            let node;
            while ((node=walker.nextNode())) {
                if (!node.parentElement.closest('rt,rp') && node.textContent.trim()) break;
            }
            const outside = contents.document.createRange(); outside.setStart(node,0); outside.setEnd(node,1);
            const plain = outside.getClientRects()[0];
            const highlightTapped = readerTapMarkedText((plain.left+plain.width/2+frame.left)/innerWidth,(plain.top+plain.height/2+frame.top)/innerHeight);
            const color = getComputedStyle(stroke).backgroundColor.match(/[0-9.]+/g).map(Number);
            await readerTheme({...theme,...darkColors,mode:'dark',paper:'#100f0f',ink:'#cecdc3'});
            const darkColor = getComputedStyle(stroke).backgroundColor.match(/[0-9.]+/g).map(Number);
            contents.document.dispatchEvent(event('pointerdown'));
            const darkPress = getComputedStyle(document.querySelector('[data-leximory-press]')).backgroundColor.match(/[0-9.]+/g).map(Number);
            contents.document.dispatchEvent(event('pointercancel'));
            await readerTheme(theme);
            readerBookmarks([]); await painted();
            readerAnnotationMarks([{id:'word',location:unit.location,start,length:quote.length,quote}]);
            const survivesHighlightRemoval = layer.firstElementChild === stroke;
            readerBookmarks([bookmark]); await painted();
            readerAnnotationMarks([{id:'word',location:unit.location,start,length:quote.length,quote}]);
            const result = {units:units.length,strokes:layer.children.length,ruby:body.querySelectorAll('ruby').length,
              clean:!unit.text.includes('とうきょう'),position:JSON.stringify(origin)===JSON.stringify(readerPreloadState()),
              text:unit.text,tapped,highlightTapped,stableStroke,immediateFeedback,lightColor:color,
              darkColor,darkPress,survivesHighlightRemoval,appearancePreservesStroke:stroke===layer.firstElementChild,
              restoredColor:getComputedStyle(stroke).backgroundColor.match(/[0-9.]+/g).map(Number),
              visible:rect.right>0&&rect.left<innerWidth&&rect.bottom>0&&rect.top<innerHeight,
              characters:units.reduce((sum, unit)=>sum+unit.text.length,0)};
            if (longParagraph) {
                await readerPreloadStep(true);
                const neighbor = readerAnnotationViewport().find(unit => unit.text.includes(japanese ? '庭' : 'Another'));
                if (!neighbor || neighbor.location === unit.location) throw Error('Missing distinct neighboring passage');
                const word = japanese ? '庭' : 'Another';
                const cached = {id:'neighbor', location:neighbor.location, start:neighbor.text.indexOf(word), length:word.length, quote:word};
                const marker = () => document.querySelector(`[aria-label="${word}，查看释义"]`);
                await readerPreloadRestore(origin);
                readerAnnotationMarks([{id:'word',location:unit.location,start,length:quote.length,quote},cached]);
                result.neighborHidden = !marker();
                await readerPreloadStep(true);
                result.neighborVisible = !!marker();
                await readerPreloadRestore(origin);
                result.neighborHiddenOnReturn = !marker();
            }
            return result;
            """, arguments: ["bytes": try Data(contentsOf: fixture).base64EncodedString(), "japanese": japanese, "longParagraph":longParagraph,
                "darkColors": LeximoryPalette.ebookAnnotationTheme(dark: true),
                "theme": ["paper":"#ffffff","ink":"#192024","size":"20","leading":"1.6","weight":"400","writing":japanese ? "vertical-rl" : "horizontal-tb"]
                    .merging(LeximoryPalette.ebookAnnotationTheme(dark: false)) { _, value in value }], in: nil, contentWorld: .page) as? [String: Any])
        #expect(result["units"] as? Int == 1, "One page is one request, including a page containing several paragraphs.")
        #expect((result["strokes"] as? Int ?? 0) > 0)
        #expect(result["clean"] as? Bool == true)
        #expect(result["position"] as? Bool == true)
        #expect(result["tapped"] as? Bool == true)
        #expect(result["highlightTapped"] as? Bool == true)
        #expect(result["immediateFeedback"] as? Bool == true)
        #expect(result["lightColor"] as? [Double] == [157, 184, 64, 1])
        #expect(result["darkColor"] as? [Double] == [142, 154, 98, 0.75])
        #expect(result["darkPress"] as? [Double] == [161, 161, 170, 0.24])
        #expect(result["restoredColor"] as? [Double] == [157, 184, 64, 1])
        #expect(result["appearancePreservesStroke"] as? Bool == true)
        #expect(result["survivesHighlightRemoval"] as? Bool == true)
        #expect(result["visible"] as? Bool == true)
        try await wait { probe.annotationTaps > 0 && probe.highlightTaps > 0 }
        #expect(probe.annotationTaps == 1, "Pointer release opens immediately; the native fallback must not open it twice.")
        #expect(probe.highlightTaps == 1, "Only the unannotated part of a highlight opens its editing menu.")
        #expect(result["stableStroke"] as? Bool == true, "Later updates must preserve existing strokes and their in-flight fades.")
        #expect(result["ruby"] as? Int == (japanese ? (longParagraph ? 1200 : 2) : 0))
        #expect((result["characters"] as? Int ?? 24000) < 1600, "Only the visible page should be submitted, including within a long paragraph.")
        if longParagraph {
            #expect(result["neighborHidden"] as? Bool == true)
            #expect(result["neighborVisible"] as? Bool == true)
            #expect(result["neighborHiddenOnReturn"] as? Bool == true)
        }
    }

    @Test func leavingAPageCancelsItsStreamBeforePreparingTheNewWindow() async throws {
        let transport = AnnotationTransport(heldLocation: "pdf:1:0")
        let client = MobileClient(baseURL: URL(string: "https://annotation.example")!, transport: transport, token: { _ in "test" })
        let model = EbookPreannotationModel(textID: "book", sourceVersion: "v1", client: client, settleDelay: .zero)
        model.setEnabled(true)
        model.setWindow([EbookAnnotationUnit(location: "pdf:1:0", text: "The bank.")])
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while await transport.count == 0, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await transport.count == 1)
        model.setWindow([EbookAnnotationUnit(location: "pdf:40:0", text: "Another bank.")])
        try await wait { model.annotations.first?.unit.location == "pdf:40:0" }
        #expect(await transport.locations == ["pdf:1:0", "pdf:40:0"])
        model.stop()
    }

    @Test func neighboringPagesFinishWhileTheCurrentPageIsStillStreaming() async throws {
        let transport = AnnotationTransport(heldLocation: "pdf:1:0")
        let client = MobileClient(baseURL: URL(string: "https://annotation.example")!, transport: transport, token: { _ in "test" })
        let model = EbookPreannotationModel(textID: "book", sourceVersion: "v1", client: client, settleDelay: .zero)
        defer { model.stop() }
        let units = (1...3).map { EbookAnnotationUnit(location: "pdf:\($0):0", text: "The bank.") }
        model.setEnabled(true); model.setWindow(units)
        try await wait { model.annotations.count == 2 }
        #expect(await transport.count == 3)
        #expect(Set(model.annotations.map(\.unit.location)) == ["pdf:2:0", "pdf:3:0"])
        model.setWindow(Array(units.dropFirst()) + [EbookAnnotationUnit(location: "pdf:4:0", text: "Another bank.")])
        try await wait { model.annotations.count == 3 }
        #expect(await transport.count == 4)
    }

    @Test func flippingPagesBeforeDwellNeverStartsPaidPreparation() async throws {
        let transport = AnnotationTransport()
        let client = MobileClient(baseURL: URL(string: "https://annotation.example")!, transport: transport, token: { _ in "test" })
        let model = EbookPreannotationModel(textID: "book", sourceVersion: "v1", client: client, settleDelay: .milliseconds(180))
        model.setWindow([EbookAnnotationUnit(location: "pdf:1:0", text: "The bank.")], origin: "page-1")
        try await Task.sleep(for: .milliseconds(100))
        #expect(await transport.count == 0)
        model.setWindow([EbookAnnotationUnit(location: "pdf:2:0", text: "Another bank.")], origin: "page-2")
        try await Task.sleep(for: .milliseconds(100))
        #expect(await transport.count == 0)
        try await wait { model.annotations.count == 1 }
        #expect(await transport.locations == ["pdf:2:0"])
        model.setWindow([EbookAnnotationUnit(location: "pdf:3:0", text: "A bank.")], origin: "page-3")
        model.stop()
        try await Task.sleep(for: .milliseconds(220))
        #expect(await transport.count == 1)
    }

    @Test func pdfDrawsEachWordBeforeTheStreamCompletes() async throws {
        let bytes = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { context in
            context.beginPage()
            ("The bank near the shore." as NSString).draw(at: CGPoint(x: 45, y: 70), withAttributes: [.font: UIFont.systemFont(ofSize: 18)])
        }
        let transport = AnnotationTransport(heldLocation: "pdf:1:0")
        let client = MobileClient(baseURL: URL(string: "https://annotation.example")!, transport: transport, token: { _ in "test" })
        let model = EbookPreannotationModel(textID: "book", sourceVersion: "v1", client: client, settleDelay: .zero)
        let reader = EbookReaderState(); reader.preannotations = model
        model.setEnabled(true)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: StreamingPDFHost(data: bytes, reader: reader))
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844); window.rootViewController = host; window.makeKeyAndVisible()
        defer { model.stop(); window.isHidden = true; previous?.makeKey() }
        func findPDF(_ view: UIView) -> PDFView? { (view as? PDFView) ?? view.subviews.compactMap(findPDF).first }
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while await transport.count == 0, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await transport.count == 1)
        let page = try #require(findPDF(host.view)?.document?.page(at: 0))
        await transport.emitHeld(quote: "bank")
        try await wait { page.annotations.compactMap { $0 as? EbookPDFPreannotation }.count == 1 }
        await transport.emitHeld(quote: "shore")
        try await wait { page.annotations.compactMap { $0 as? EbookPDFPreannotation }.count == 2 }
        #expect(model.annotations.map(\.annotation.quote) == ["bank", "shore"])
    }

    @Test func openBookFollowsTheSwitchSavedIn设定() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let origin = URL(string: "https://annotation.example")!
        let store = try LocalReadingStore(root: root, origin: origin, accountID: "reader")
        let transport = AnnotationTransport()
        let client = MobileClient(baseURL: origin, transport: transport, token: { _ in "test" }, localStore: store)
        let model = EbookPreannotationModel(textID: "book", sourceVersion: "v1", client: client, settleDelay: .zero)
        await model.restorePreference()
        let units = (1...2).map { EbookAnnotationUnit(location: "pdf:\($0):0", text: "The bank. Another bank.") }
        model.setWindow(units)
        try await wait { model.annotations.count == 2 }
        // 设定 saves the choice, then the open book reads it again.
        await client.setEbookPreannotationEnabled(false)
        await model.restorePreference()
        #expect(model.enabled == false)
        #expect(model.annotations.isEmpty)
        await client.setEbookPreannotationEnabled(true)
        await model.restorePreference()
        #expect(model.enabled == true)
        model.setWindow(units)
        try await wait { model.annotations.count == 2 }
        #expect(await transport.count == 2)
        model.stop()
    }
}

private actor AnnotationTransport: ClientTransport {
    var count = 0
    var locations: [String] = []
    let heldLocation: String?
    let quote: String
    private var held: AsyncThrowingStream<ArraySlice<UInt8>, Error>.Continuation?
    private var heldText = ""
    private var heldID = ""
    init(heldLocation: String? = nil, quote: String = "bank") { self.heldLocation = heldLocation; self.quote = quote }
    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        guard operationID == "ebookAnnotations", let body else { throw URLError(.unsupportedURL) }
        count += 1
        struct Input: Decodable { let text: String; let location: String }
        let input = try JSONDecoder().decode(Input.self, from: await Data(collecting: body, upTo: 120000))
        locations.append(input.location)
        if input.location == heldLocation, held == nil {
            let (stream, continuation) = AsyncThrowingStream<ArraySlice<UInt8>, Error>.makeStream()
            held = continuation
            heldText = input.text; heldID = input.location.replacingOccurrences(of: ":", with: "-")
            return (.init(status: .ok, headerFields: [.contentType:"application/x-ndjson"]), HTTPBody(stream, length: .unknown, iterationBehavior: .single))
        }
        let range = (input.text as NSString).range(of: quote, options: .backwards)
        let id = input.location.replacingOccurrences(of: ":", with: "-")
        let annotation = EbookAnnotation(id: id, quote: quote, start: range.location, length: range.length, definition: Definition(lemma: quote, definition: "河岸"))
        let value: [String: Any] = ["kind":"annotation", "unitId":id, "annotation":try JSONSerialization.jsonObject(with: JSONEncoder().encode(annotation))]
        let data = try JSONSerialization.data(withJSONObject: value) + Data("\n{\"kind\":\"complete\",\"unitId\":\"\(id)\"}\n".utf8)
        return (.init(status: .ok, headerFields: [.contentType:"application/x-ndjson"]), HTTPBody(data))
    }
    func emitHeld(quote: String) {
        let range = (heldText as NSString).range(of: quote)
        let annotation = EbookAnnotation(id: "\(heldID)-\(range.location)", quote: quote, start: range.location, length: range.length, definition: Definition(lemma: quote, definition: "释义"))
        guard let encoded = try? JSONEncoder().encode(annotation), let value = try? JSONSerialization.jsonObject(with: encoded),
              let data = try? JSONSerialization.data(withJSONObject: ["kind":"annotation", "unitId":heldID, "annotation":value]) else { return }
        held?.yield(ArraySlice(data + Data([10])))
    }
}

private struct StreamingPDFHost: View {
    let data: Data
    let reader: EbookReaderState
    var body: some View {
        NativePDFReader(data: data, reader: reader, command: nil, annotationRevision: reader.preannotations?.revision ?? 0)
    }
}

@MainActor private final class AnnotationWebProbe: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    var annotationTaps = 0
    var highlightTaps = 0
    private var continuation: CheckedContinuation<Void, any Error>?
    func load(_ web: WKWebView, url: URL) async throws {
        try await withCheckedThrowingContinuation { continuation = $0; web.loadFileURL(url, allowingReadAccessTo: Bundle.main.bundleURL) }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { continuation?.resume(); continuation = nil }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { continuation?.resume(throwing: error); continuation = nil }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { continuation?.resume(throwing: error); continuation = nil }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let kind = body["kind"] as? String else { return }
        if kind == "annotationTapped" { annotationTaps += 1 }
        if kind == "highlightTapped" { highlightTaps += 1 }
    }
}
