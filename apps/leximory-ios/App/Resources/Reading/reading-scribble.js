// 圈选查词 on web text, shared by the EPUB reader and webpages. The app reads Apple Pencil traces
// natively; this measures the characters on screen for it, then turns the characters it chose back
// into a DOM range. Measuring never changes the page or its selection.
(() => {
  if (globalThis.leximoryScribble) return;
  const excluded = 'rt,rp,script,style,noscript,template,textarea,input,select,option,button,svg,' +
    '[contenteditable]:not([contenteditable="false"]),[aria-hidden="true"]';
  const blocks = 'p,div,li,blockquote,h1,h2,h3,h4,h5,h6,td,th,pre,dd,dt,figcaption,caption,section,article,aside,header,footer,main,summary';
  const space = /\s/;
  let segments = [];

  // Text in reading order with one '\n' between blocks, and the box of every visible character
  // within `clip`, flattened as index, left, top, width, height. Roots map each document's client
  // coordinates into the caller's space by adding dx and dy.
  function snapshot(roots, limit = 8000) {
    segments = [];
    let text = '', count = 0, lastBlock = null;
    const glyphs = [];
    for (const {doc, dx = 0, dy = 0, clip} of roots) {
      if (!doc?.body) continue;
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
        const block = node.parentElement.closest(blocks);
        if (text && block !== lastBlock) text += '\n';
        lastBlock = block;
        const data = node.data, start = text.length;
        text += data;
        segments.push({node, start, length: data.length});
        for (let i = 0; i < data.length && count < limit; i++) {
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
          glyphs.push(start + i, best.left + dx, best.top + dy, best.width, best.height);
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
    return snapshot([{doc: document, dx: scrollX, dy: scrollY, clip: {left, top, right: left + width, bottom: top + height}}]);
  }

  globalThis.leximoryScribble = {snapshot, range, webpageSnapshot};
})();
