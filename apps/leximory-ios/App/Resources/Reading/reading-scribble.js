// 圈选查词 on web text, shared by the EPUB reader and webpages. The app reads Apple Pencil traces
// natively; this measures the characters on screen for it, then turns the characters it chose back
// into a DOM range. Measuring never changes the page or its selection.
(() => {
  if (globalThis.leximoryScribble) return;
  const excluded = 'rt,rp,script,style,noscript,template,textarea,input,select,option,button,svg,' +
    '[contenteditable]:not([contenteditable="false"]),[aria-hidden="true"]';
  const blocks = 'p,div,li,blockquote,h1,h2,h3,h4,h5,h6,td,th,pre,dd,dt,figcaption,caption,section,article,aside,header,footer,main,summary';
  // Between blocks. A paragraph's own source keeps its line breaks, so they cannot mark blocks.
  const separator = ' ';
  const space = /\s/;
  const media = 'img,video,canvas,iframe,embed,object,picture';
  let segments = [];

  const style = element => element.ownerDocument.defaultView.getComputedStyle(element);
  const alpha = color => {
    if (!color || color === 'transparent') return 0;
    const parts = color.match(/[\d.]+%?/g);
    if (!parts || parts.length < 4) return 1;
    const value = parseFloat(parts[3]);
    return parts[3].endsWith('%') ? value / 100 : value;
  };

  // Pages keep a lot of text that takes up room but is never drawn: closed menus and dialogs, text
  // set transparent, screen-reader labels clipped to a pixel, the far slides of a carousel. A trace
  // that met any of it would reach across the document to whatever it is next to in the source.
  function measurer(hitTest) {
    const inks = new Map(), opaque = new Map(), passive = new Map();
    // Drawn at all: shown, not faded out, and in a color that shows.
    const inked = element => {
      let result = inks.get(element);
      if (result === undefined) {
        const visible = typeof element.checkVisibility === 'function'
          ? element.checkVisibility({opacityProperty: true, visibilityProperty: true, contentVisibilityAuto: true})
          : style(element).visibility === 'visible';
        const computed = visible && style(element);
        result = visible && alpha(computed.webkitTextFillColor || computed.color) > 0.05;
        inks.set(element, result);
      }
      return result;
    };
    // Whether an element paints over what lies beneath it. Overlays left transparent, such as a
    // link stretched over a card, cover nothing.
    const covers = element => {
      let result = opaque.get(element);
      if (result === undefined) {
        const computed = style(element);
        result = element.matches(media) || alpha(computed.backgroundColor) >= 0.5 || computed.backgroundImage !== 'none';
        opaque.set(element, result);
      }
      return result;
    };
    // The element that holds the text's box, and whether it can be hit at all.
    const box = element => {
      let result = passive.get(element);
      if (result === undefined) {
        let holder = element;
        while (holder.parentElement && style(holder).display === 'contents') holder = holder.parentElement;
        result = style(holder).pointerEvents === 'none' ? null : holder;
        passive.set(element, result);
      }
      return result;
    };
    // The text at the point is what shows there: hit before anything opaque above it. Text clipped
    // away by its container is not hit at all.
    const showsAt = (doc, element, x, y) => {
      const holder = box(element);
      if (!holder) return true;
      const stack = doc.elementsFromPoint(x, y);
      if (!stack.length) return true;
      for (const hit of stack) {
        if (hit === holder || holder.contains(hit)) return true;
        if (hit.contains(holder) || covers(hit)) return false;
      }
      return false;
    };
    // Settles a run of characters on one line from its ends, splitting it only where they disagree.
    const settle = (doc, element, run, from, to, known) => {
      const at = index => {
        if (!known.has(index)) {
          const rect = run[index].rect;
          known.set(index, showsAt(doc, element, rect.left + rect.width / 2, rect.top + rect.height / 2));
        }
        return known.get(index);
      };
      const first = at(from), last = at(to);
      if (first === last) {
        for (let i = from; i <= to; i++) run[i].shown = first;
      } else if (to - from <= 1) {
        run[from].shown = first; run[to].shown = last;
      } else {
        const middle = (from + to) >> 1;
        settle(doc, element, run, from, middle, known);
        settle(doc, element, run, middle, to, known);
      }
    };
    return {inked, shown(doc, element, run) {
      if (!hitTest || !run.length) return run;
      let start = 0;
      for (let i = 1; i <= run.length; i++) {
        if (i < run.length && Math.abs(run[i].rect.top - run[start].rect.top) < run[start].rect.height / 2) continue;
        settle(doc, element, run, start, i - 1, new Map());
        start = i;
      }
      return run.filter(glyph => glyph.shown);
    }};
  }

  // Text in reading order with a separator between blocks, and the box of every visible character
  // within `clip`, flattened as index, left, top, width, height. Roots map each document's client
  // coordinates into the caller's space by adding dx and dy. Roots that ask for `hitTest` also leave
  // out characters covered by something else or clipped away by their container.
  function snapshot(roots, limit = 8000) {
    segments = [];
    let text = '', count = 0, lastBlock = null;
    const glyphs = [];
    for (const {doc, dx = 0, dy = 0, clip, hitTest = false} of roots) {
      if (!doc?.body) continue;
      const measure = measurer(hitTest);
      const range = doc.createRange();
      const walker = doc.createTreeWalker(doc.body, NodeFilter.SHOW_TEXT, {
        acceptNode: node => !node.data.trim() || !node.parentElement || node.parentElement.closest(excluded)
          ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT,
      });
      const outside = (left, top, right, bottom) =>
        right + dx < clip.left || left + dx > clip.right || bottom + dy < clip.top || top + dy > clip.bottom;
      for (let node = walker.nextNode(); node && count < limit; node = walker.nextNode()) {
        range.selectNodeContents(node);
        const box = range.getBoundingClientRect();
        if ((!box.width && !box.height) || outside(box.left, box.top, box.right, box.bottom)) continue;
        const element = node.parentElement;
        if (!measure.inked(element)) continue;
        const data = node.data, run = [];
        for (let i = 0; i < data.length && count + run.length < limit; i++) {
          const code = data.charCodeAt(i);
          if ((code >= 0xDC00 && code <= 0xDFFF) || space.test(data[i])) continue;
          const end = code >= 0xD800 && code <= 0xDBFF ? Math.min(i + 2, data.length) : i + 1;
          range.setStart(node, i); range.setEnd(node, end);
          // A character at a wrap can report an empty box on the line it leaves; keep the drawn one.
          let best = null;
          for (const rect of range.getClientRects()) {
            if (rect.width * rect.height > (best ? best.width * best.height : 0)) best = rect;
          }
          if (!best || outside(best.left, best.top, best.right, best.bottom)) continue;
          run.push({offset: i, rect: best});
        }
        const shown = measure.shown(doc, element, run);
        if (!shown.length) continue;
        const block = element.closest(blocks);
        if (text && block !== lastBlock) text += separator;
        lastBlock = block;
        const start = text.length;
        text += data;
        segments.push({node, start, length: data.length});
        for (const {offset, rect} of shown) {
          glyphs.push(start + offset, rect.left + dx, rect.top + dy, rect.width, rect.height);
          count++;
        }
      }
    }
    return {text, glyphs};
  }

  function locate(index, closing) {
    for (const segment of segments) {
      const end = segment.start + segment.length;
      if (index >= segment.start && (closing ? index <= end : index < end)) return {node: segment.node, offset: index - segment.start};
    }
    return null;
  }

  // The DOM range for characters [start, end) of the last snapshot.
  function range(start, end) {
    const from = locate(start, false), to = locate(end, true);
    if (!from || !to || !from.node.isConnected || !to.node.isConnected || from.node.ownerDocument !== to.node.ownerDocument) return null;
    const result = from.node.ownerDocument.createRange();
    result.setStart(from.node, from.offset);
    result.setEnd(to.node, to.offset);
    return result.collapsed ? null : result;
  }

  // The visible part of a webpage, in document coordinates.
  function webpageSnapshot() {
    const view = globalThis.visualViewport;
    const left = view ? view.pageLeft : scrollX, top = view ? view.pageTop : scrollY;
    const width = view ? view.width : innerWidth, height = view ? view.height : innerHeight;
    return snapshot([{doc: document, dx: scrollX, dy: scrollY, hitTest: true,
      clip: {left, top, right: left + width, bottom: top + height}}]);
  }

  globalThis.leximoryScribble = {snapshot, range, webpageSnapshot, separator};
})();
