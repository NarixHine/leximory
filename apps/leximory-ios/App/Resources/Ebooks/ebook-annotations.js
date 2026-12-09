/* Source ranges remain in the publisher DOM; only non-interactive strokes are added. */
;(() => {
    let marks = []
    let entering = new Set()
    let lastActivation = { id: null, time: 0 }
    function openAnnotation(mark, rect, frame) {
        lastActivation = { id: mark.id, time: performance.now() }
        send('annotationTapped', { id: mark.id, rect: { x: rect.left + frame.left, y: rect.top + frame.top, width: rect.width, height: rect.height } })
        return true
    }
    const layers = new WeakMap()
    const passageAnchors = new WeakMap()
    const bookElement = document.getElementById('book')
    window.readerAnnotationTheme = theme => {
        bookElement.style.setProperty('--annotation-underline', theme.annotationUnderline)
        bookElement.style.setProperty('--annotation-press', theme.annotationPress)
    }
    const excluded = 'rt,rp,script,style,svg,nav,[data-leximory-annotation-layer]'
    function textNodes(doc) {
        const walker = doc.createTreeWalker(doc.body, NodeFilter.SHOW_TEXT)
        const nodes = []
        let node
        while ((node = walker.nextNode())) {
            if (node.data.length && !node.parentElement?.closest(excluded)) nodes.push(node)
        }
        return nodes
    }
    function mapRange(contents, range) {
        let text = ''
        const runs = []
        for (const node of textNodes(contents.document)) {
            if (!range.intersectsNode(node)) continue
            const start = node === range.startContainer ? range.startOffset : 0
            const end = node === range.endContainer ? range.endOffset : node.length
            if (range.comparePoint(node, end) < 0 || range.comparePoint(node, start) > 0 || end <= start) continue
            runs.push({ node, start, end, offset: text.length })
            text += node.data.slice(start, end)
        }
        return { text, runs }
    }
    function sourceRange(doc, runs, start, length) {
        const first = runs.find((run) => start >= run.offset && start < run.offset + run.end - run.start)
        const last = runs.find(
            (run) => start + length > run.offset && start + length <= run.offset + run.end - run.start,
        )
        if (!first || !last) return null
        const range = doc.createRange()
        range.setStart(first.node, first.start + start - first.offset)
        range.setEnd(last.node, last.start + start + length - last.offset)
        return range
    }
    const intersects = (rect, viewport, frame) =>
        rect.width > 0 &&
        rect.height > 0 &&
        rect.right + frame.left > viewport.left + 1 &&
        rect.left + frame.left < viewport.right - 1 &&
        rect.bottom + frame.top > viewport.top + 1 &&
        rect.top + frame.top < viewport.bottom - 1

    function visibleRanges(doc, node, viewport, frame) {
        const boundaries = [
            0,
            ...Array.from(
                new Intl.Segmenter(undefined, { granularity: 'grapheme' }).segment(node.data),
                (part) => part.index,
            ).filter((index) => index > 0),
            node.length,
        ]
        const spans = []
        function inspect(first, last) {
            const range = doc.createRange()
            range.setStart(node, boundaries[first])
            range.setEnd(node, boundaries[last])
            const rects = [...range.getClientRects()].filter((rect) => rect.width > 0 && rect.height > 0)
            if (!rects.some((rect) => intersects(rect, viewport, frame))) return
            const contained = rects.every(
                (rect) =>
                    rect.left + frame.left >= viewport.left - 0.5 &&
                    rect.right + frame.left <= viewport.right + 0.5 &&
                    rect.top + frame.top >= viewport.top - 0.5 &&
                    rect.bottom + frame.top <= viewport.bottom + 0.5,
            )
            if (contained || last - first === 1) {
                if (
                    contained ||
                    rects.some((rect) => {
                        const x = rect.left + rect.width / 2 + frame.left,
                            y = rect.top + rect.height / 2 + frame.top
                        return x >= viewport.left && x < viewport.right && y >= viewport.top && y < viewport.bottom
                    })
                )
                    spans.push([boundaries[first], boundaries[last]])
                return
            }
            const middle = Math.floor((first + last) / 2)
            inspect(first, middle)
            inspect(middle, last)
        }
        inspect(0, boundaries.length - 1)
        return spans
    }

    window.readerAnnotationViewport = () => {
        if (!ready || pageTurn || reflowing || !rendition) return []
        const viewport = rendition.manager.container.getBoundingClientRect()
        const result = []
        for (const view of rendition.manager.visible()) {
            const contents = view.contents,
                doc = contents?.document
            if (!doc?.body) continue
            const frame = view.iframe.getBoundingClientRect()
            const visible = []
            const offsets = new Map(), anchors = new Map()
            let sourceOffset = 0
            passageAnchors.set(doc, anchors)
            for (const node of textNodes(doc)) {
                offsets.set(node, sourceOffset); sourceOffset += node.length
                const style = contents.window.getComputedStyle(node.parentElement)
                if (style.visibility === 'hidden' || style.display === 'none') continue
                for (const [start, end] of visibleRanges(doc, node, viewport, frame))
                    visible.push({ node, start, end })
            }
            if (!visible.length) continue
            const range = doc.createRange()
            range.setStart(visible[0].node, visible[0].start)
            range.setEnd(visible.at(-1).node, visible.at(-1).end)
            const mapped = mapRange(contents, range)
            const passageOffset = offsets.get(visible[0].node) + visible[0].start
            const boundaries = [...new Intl.Segmenter(undefined, {granularity:'grapheme'}).segment(mapped.text)].map(part => part.index)
            boundaries.push(mapped.text.length)
            let start = 0
            while (start < mapped.text.length) {
                const end = boundaries.findLast(offset => offset > start && offset <= start + 1600) ?? boundaries.find(offset => offset > start)
                if (end === undefined) break
                const text = mapped.text.slice(start, end)
                const passage = sourceRange(doc, mapped.runs, start, end - start)
                if (passage && text.trim()) {
                    const location = contents.cfiFromRange(passage, bookmarkIgnoreClass)
                    anchors.set(location, { start: passageOffset + start, length: end - start })
                    result.push({ location, text })
                }
                start = end
            }
        }
        return result
    }

    function draw(view, viewport) {
        const contents = view.contents
        const doc = contents.document
        const frame = view.iframe.getBoundingClientRect()
        let state = layers.get(doc)
        if (!state) {
            const layer = document.createElement('div')
            layer.dataset.leximoryAnnotationLayer = 'true'
            layer.style.cssText =
                'position:absolute;inset:0;pointer-events:none;z-index:2;'
            state = { layer, hits: [], strokes: new Map() }
            layers.set(doc, state)
            doc.addEventListener(
                'pointerdown',
                (event) => {
                    if (!contents.window.getSelection()?.isCollapsed) return
                    const hit = state.hits.find(
                        (hit) =>
                            event.clientX >= hit.rect.left &&
                            event.clientX <= hit.rect.right &&
                            event.clientY >= hit.rect.top &&
                            event.clientY <= hit.rect.bottom,
                    )
                    if (hit) {
                        state.pressed = { hit, x: event.clientX, y: event.clientY, time: performance.now() }
                        const feedback = document.createElement('div')
                        feedback.dataset.leximoryPress = 'true'
                        feedback.style.cssText = `position:absolute;pointer-events:none;border-radius:4px;left:${hit.x}px;top:${hit.y}px;width:${hit.rect.width}px;height:${hit.rect.height}px;background:var(--annotation-press)`
                        state.feedback = feedback
                        state.layer.appendChild(feedback)
                    }
                },
                { passive: true },
            )
            const release = () => {
                state.feedback?.remove(); state.feedback = null; state.pressed = null
            }
            doc.addEventListener('pointermove', event => {
                if (state.pressed && Math.hypot(event.clientX - state.pressed.x, event.clientY - state.pressed.y) > 8) release()
            }, { passive: true })
            doc.addEventListener('pointerup', event => {
                const pressed = state.pressed
                release()
                if (pressed && performance.now() - pressed.time < 350 && contents.window.getSelection()?.isCollapsed)
                    openAnnotation(pressed.hit.mark, pressed.hit.rect, view.iframe.getBoundingClientRect())
            }, { passive: true })
            doc.addEventListener('pointercancel', release, { passive: true })
        }
        // The page view shares the iframe's scroll and the stage's clipping.
        if (state.layer.parentNode !== view.element) view.element.appendChild(state.layer)
        const layerBounds = state.layer.getBoundingClientRect()
        const left = frame.left - layerBounds.left, top = frame.top - layerBounds.top
        const previous = state.strokes
        state.strokes = new Map()
        for (const button of state.layer.querySelectorAll('button')) button.remove()
        state.hits = []
        const vertical = currentTheme?.writing === 'vertical-rl'
        const passages = new Map()
        let source
        for (const mark of marks) {
            let mapped
            try {
                if (book.spine.get(mark.location)?.index !== contents.sectionIndex) continue
                mapped = passages.get(mark.location)
                if (!mapped) {
                    // CFIs can collapse ranges inside highlights containing publisher markup or ruby.
                    const anchor = passageAnchors.get(doc)?.get(mark.location)
                    let range
                    if (anchor) {
                        if (!source) {
                            const body = doc.createRange(); body.selectNodeContents(doc.body)
                            source = mapRange(contents, body)
                        }
                        range = sourceRange(doc, source.runs, anchor.start, anchor.length)
                    } else {
                        range = contents.range(mark.location, bookmarkIgnoreClass)
                    }
                    mapped = mapRange(contents, range)
                    passages.set(mark.location, mapped)
                }
                if (mapped.text.slice(mark.start, mark.start + mark.length) !== mark.quote) continue
            } catch (_) {
                continue
            }
            // Measure only base-text runs, so ruby pronunciation receives no underline.
            const rectangles = [], parts = []
            for (const run of mapped.runs) {
                const start = Math.max(mark.start, run.offset)
                const end = Math.min(mark.start + mark.length, run.offset + run.end - run.start)
                if (end <= start) continue
                const part = doc.createRange()
                part.setStart(run.node, run.start + start - run.offset)
                part.setEnd(run.node, run.start + end - run.offset)
                for (const rect of part.getClientRects())
                    if (intersects(rect, viewport, frame)) { rectangles.push(rect); parts.push(part) }
            }
            for (const [index, rect] of rectangles.entries()) {
                const key = `${mark.id}:${index}`
                const stroke = previous.get(key) ?? document.createElement('div')
                stroke.setAttribute('aria-hidden', 'true')
                stroke.style.cssText = 'position:absolute;pointer-events:none;border-radius:999px;background:var(--annotation-underline);'
                const x = rect.left + left, y = rect.top + top
                Object.assign(
                    stroke.style,
                    vertical
                        ? {
                              left: `${x - 2}px`,
                              top: `${y + 1}px`,
                              width: '2px',
                              height: `${Math.max(1, rect.height - 2)}px`,
                          }
                        : {
                              left: `${x + 1}px`,
                              top: `${y + rect.height - 3}px`,
                              width: `${Math.max(1, rect.width - 2)}px`,
                              height: '2px',
                          },
                )
                if (!vertical) skipInk(doc, stroke, parts[index], rect)
                state.layer.appendChild(stroke)
                state.strokes.set(key, stroke)
                if (!previous.has(key) && entering.has(mark.id) && !matchMedia('(prefers-reduced-motion: reduce)').matches)
                    stroke.animate([{opacity:0.35},{opacity:1}], {duration:160,easing:'cubic-bezier(0.23,1,0.32,1)'})
                state.hits.push({ rect, mark, x, y, stroke })
            }
            const anchor = rectangles[0]
            if (anchor) {
                const action = document.createElement('button')
                action.type = 'button'
                action.setAttribute('aria-label', `${mark.quote}，查看释义`)
                action.style.cssText = `appearance:none;position:absolute;left:${anchor.left + left}px;top:${anchor.top + top}px;width:${anchor.width}px;height:${anchor.height}px;border:0;padding:0;margin:0;background:transparent;pointer-events:none;`
                action.addEventListener('click', () => openAnnotation(mark, anchor, view.iframe.getBoundingClientRect()))
                state.layer.appendChild(action)
            }
        }
        for (const [key, stroke] of previous) if (!state.strokes.has(key)) stroke.remove()
    }
    // Like native text decoration, the underline breaks where descenders cross it.
    // Glyphs are drawn from the book's document so publisher fonts apply.
    const skipInk = (doc, stroke, part, line) => {
        const band = { left: line.left + 1, top: line.top + line.height - 3, width: Math.max(1, line.width - 2), height: 2 }
        const glyphs = []
        const text = part.startContainer.data ?? ''
        const style = doc.defaultView.getComputedStyle(part.startContainer.parentElement)
        for (let index = part.startOffset; index < part.endOffset; index++) {
            const character = doc.createRange()
            character.setStart(part.startContainer, index)
            character.setEnd(part.startContainer, Math.min(part.endOffset, index + 1))
            const rect = character.getBoundingClientRect()
            if (rect.width && rect.top + rect.height / 2 >= line.top && rect.top + rect.height / 2 <= line.bottom)
                glyphs.push({ character: text[index], left: rect.left - band.left, bottom: rect.bottom - band.top })
        }
        const key = JSON.stringify([band.width, style.font, glyphs])
        if (stroke.inkKey !== key) {
            stroke.inkKey = key
            stroke.inkMask = inkMask(doc, band, style, glyphs)
        }
        stroke.style.webkitMaskImage = stroke.inkMask
        stroke.style.webkitMaskSize = '100% 100%'
    }
    const inkMask = (doc, band, style, glyphs) => {
        const scale = Math.max(2, devicePixelRatio)
        const canvas = doc.createElement('canvas')
        canvas.width = Math.ceil(band.width * scale); canvas.height = Math.ceil(band.height * scale)
        const context = canvas.getContext('2d')
        context.scale(scale, scale)
        context.fillRect(0, 0, band.width, band.height)
        context.globalCompositeOperation = 'destination-out'
        context.font = `${style.fontStyle} ${style.fontWeight} ${style.fontSize} ${style.fontFamily}`
        context.lineWidth = 3; context.lineJoin = 'round'
        for (const glyph of glyphs) {
            const baseline = glyph.bottom - context.measureText(glyph.character).fontBoundingBoxDescent
            context.fillText(glyph.character, glyph.left, baseline)
            context.strokeText(glyph.character, glyph.left, baseline)
        }
        return `url(${canvas.toDataURL()})`
    }
    window.readerRefreshAnnotationPage = () => {
        if (!rendition?.manager?.container) return
        const viewport = rendition.manager.container.getBoundingClientRect()
        const visible = new Set(rendition.manager.visible())
        for (const view of rendition.manager.views.all()) {
            const doc = view.contents?.document
            if (!doc) continue
            if (visible.has(view) && marks.length) draw(view, viewport)
            else {
                const state = layers.get(doc)
                if (!state) continue
                state.hits = []
                state.layer.remove()
            }
        }
    }
    window.readerAnnotationMarks = (values) => {
        const known = new Set(marks.map(mark => mark.id))
        entering = new Set(values.filter(mark => !known.has(mark.id)).map(mark => mark.id))
        marks = values
        window.readerRefreshAnnotationPage()
    }
    window.readerTapAnnotation = (fractionX, fractionY) => {
        if (!ready || pageTurn || reflowing) return false
        if (fractionX < 0 || fractionX > 1 || fractionY < 0 || fractionY > 1) return false
        const x = fractionX * innerWidth,
            y = fractionY * innerHeight
        const viewport = rendition.manager.container.getBoundingClientRect()
        if (x < viewport.left || x >= viewport.right || y < viewport.top || y >= viewport.bottom) return false
        for (const view of rendition.manager.visible()) {
            if (!view.contents.window.getSelection()?.isCollapsed) continue
            const frame = view.iframe.getBoundingClientRect(),
                state = layers.get(view.contents.document)
            const hit = state?.hits.find(
                (hit) =>
                    x >= hit.rect.left + frame.left &&
                    x <= hit.rect.right + frame.left &&
                    y >= hit.rect.top + frame.top &&
                    y <= hit.rect.bottom + frame.top,
            )
            if (!hit) continue
            if (lastActivation.id === hit.mark.id && performance.now() - lastActivation.time < 500) return true
            openAnnotation(hit.mark, hit.rect, frame)
            return true
        }
        return false
    }
})()
