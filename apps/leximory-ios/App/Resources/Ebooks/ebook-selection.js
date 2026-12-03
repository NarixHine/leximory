const epubTouchSelection = (() => {
  const graphemes = new Intl.Segmenter('ja', {granularity:'grapheme'});
  const words = new Intl.Segmenter('ja', {granularity:'word'});
  const layer = document.createElement('div');
  layer.setAttribute('aria-hidden', 'true');
  layer.style.cssText = 'position:fixed;inset:0;pointer-events:none;z-index:3';
  const paint = document.createElement('div');
  layer.append(paint);
  document.body.append(layer);
  let selection, press, drag;

  const coarsePointer = matchMedia('(pointer:coarse)');
  const enabled = () => currentTheme.writing === 'vertical-rl' &&
    currentTheme.touchSelection === 'true' && coarsePointer.matches;
  coarsePointer.addEventListener('change', () => {
    if (!rendition) return;
    if (!enabled()) clear();
    rendition.getContents().forEach(styleContents);
  });

  function viewGeometry(contents) {
    const iframe = rendition.views().all().find(view => view.contents === contents)?.iframe;
    if (!iframe?.isConnected) return null;
    return {frame:iframe.getBoundingClientRect(), page:rendition.manager.container.getBoundingClientRect()};
  }

  function intersectPage(bounds, {frame, page}) {
    const x = Math.max(bounds.left + frame.left, page.left);
    const y = Math.max(bounds.top + frame.top, page.top);
    const width = Math.min(bounds.right + frame.left, page.right) - x;
    const height = Math.min(bounds.bottom + frame.top, page.bottom) - y;
    return width > 0 && height > 0 ? {x, y, width, height} : null;
  }

  function glyph(node, part) {
    const range = node.ownerDocument.createRange();
    range.setStart(node, part.index);
    range.setEnd(node, part.index + part.segment.length);
    return range;
  }

  function glyphAt(contents, x, y, exact) {
    const geometry = viewGeometry(contents);
    if (!geometry) return null;
    const {frame, page} = geometry;
    x = Math.max(page.left, Math.min(x, page.right - 1)) - frame.left;
    y = Math.max(page.top, Math.min(y, page.bottom - 1)) - frame.top;
    const doc = contents.document;
    const caret = doc.caretRangeFromPoint(x, y);
    const node = caret?.startContainer;
    const ruby = doc.elementFromPoint(x, y)?.closest('rt')?.closest('ruby');
    const candidates = [];
    if (ruby) {
      const range = doc.createRange(); range.selectNodeContents(ruby);
      for (const base of selectionTextRanges(range)) {
        for (const part of graphemes.segment(base.startContainer.data)) candidates.push(glyph(base.startContainer, part));
      }
    } else if (node?.nodeType === Node.TEXT_NODE && !node.parentElement.closest(excludedSelectionText)) {
      const parts = graphemes.segment(node.data);
      for (const index of new Set([parts.containing(caret.startOffset - 1)?.index, parts.containing(caret.startOffset)?.index])) {
        if (index !== undefined) candidates.push(glyph(node, parts.containing(index)));
      }
    }
    let closest = null, best = Infinity;
    for (const range of candidates) {
      if (!range.toString().trim()) continue;
      for (const bounds of range.getClientRects()) {
        if (!intersectPage(bounds, geometry)) continue;
        const dx = Math.max(bounds.left - x, x - bounds.right, 0);
        const dy = Math.max(bounds.top - y, y - bounds.bottom, 0);
        if (exact && (dx > (ruby ? 20 : 1) || dy > 1)) continue;
        const distance = Math.hypot(dx, dy) * 10 +
          Math.hypot(x - (bounds.left + bounds.right) / 2, y - (bounds.top + bounds.bottom) / 2);
        if (distance < best) { closest = range; best = distance; }
      }
    }
    return closest;
  }

  function update(contents, first, last) {
    if (first.compareBoundaryPoints(Range.START_TO_START, last) > 0) [first, last] = [last, first];
    const range = first.cloneRange();
    range.setEnd(last.endContainer, last.endOffset);
    selection = {contents, first, last, range};
    const geometry = viewGeometry(contents);
    if (!geometry) { clear(); return; }
    const marks = [];
    let left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
    for (const part of selectionTextRanges(range)) {
      for (const bounds of part.getClientRects()) {
        const rect = intersectPage(bounds, geometry);
        if (!rect) continue;
        left = Math.min(left, rect.x);
        top = Math.min(top, rect.y);
        right = Math.max(right, rect.x + rect.width);
        bottom = Math.max(bottom, rect.y + rect.height);
        const mark = document.createElement('div');
        mark.style.cssText = `position:absolute;left:${rect.x}px;top:${rect.y}px;width:${rect.width}px;height:${rect.height}px;background:rgb(0 122 255 / .28)`;
        marks.push(mark);
      }
    }
    selection.rect = marks.length ? {x:left, y:top, width:right - left, height:bottom - top} : null;
    paint.replaceChildren(...marks);
    for (const [handle, glyph, start] of [[startHandle, first, true], [endHandle, last, false]]) {
      const rect = intersectPage(glyph.getBoundingClientRect(), geometry);
      handle.hidden = !rect;
      if (!rect) continue;
      handle.style.left = `${start ? rect.x + rect.width : rect.x}px`;
      handle.style.top = `${start ? rect.y : rect.y + rect.height}px`;
    }
  }

  function commit(phase) {
    if (!selection) return;
    const {contents, range, rect} = selection;
    if (!reportSelection(contents, range, rect, phase)) clear();
  }

  function cancelPress() {
    clearTimeout(press?.timer);
    press = null;
  }

  function clear() {
    cancelPress();
    if (!selection) return;
    selection = drag = null;
    paint.replaceChildren();
    startHandle.hidden = endHandle.hidden = true;
    send('selectionCleared');
  }

  function handle(start) {
    const grip = document.createElement('div');
    grip.hidden = true;
    grip.style.cssText = 'position:absolute;width:32px;height:32px;transform:translate(-50%,-50%);pointer-events:auto;touch-action:none';
    const dot = document.createElement('div');
    dot.style.cssText = 'position:absolute;inset:10px;background:#007aff;border-radius:50%;pointer-events:none';
    grip.append(dot);
    layer.append(grip);
    grip.addEventListener('pointerdown', event => {
      if (!selection || drag || !event.isPrimary || event.button !== 0) return;
      const {contents, first, last} = selection;
      const geometry = viewGeometry(contents);
      const rect = geometry && intersectPage((start ? first : last).getBoundingClientRect(), geometry);
      if (!rect) return;
      event.preventDefault();
      grip.setPointerCapture(event.pointerId);
      drag = {id:event.pointerId, anchor:start ? last : first,
        dx:rect.x + rect.width / 2 - event.clientX, dy:rect.y + rect.height / 2 - event.clientY};
      send('selectionAdjusting');
    });
    grip.addEventListener('pointermove', event => {
      if (drag?.id !== event.pointerId || !selection) return;
      const {contents} = selection;
      const target = glyphAt(contents, event.clientX + drag.dx, event.clientY + drag.dy, false);
      if (target) update(contents, drag.anchor, target);
    });
    const finish = event => {
      if (drag?.id !== event.pointerId) return;
      drag = null;
      commit('committed');
    };
    grip.addEventListener('pointerup', finish);
    grip.addEventListener('lostpointercapture', finish);
    return grip;
  }

  const startHandle = handle(true), endHandle = handle(false);

  function install(contents) {
    const doc = contents.document;
    doc.addEventListener('pointerdown', event => {
      if (!enabled() || !ready || pageTurn || reflowing || event.pointerType !== 'touch' || !event.isPrimary || event.button !== 0) return;
      cancelPress();
      const x = event.clientX, y = event.clientY;
      press = {id:event.pointerId, contents, x, y, timer:setTimeout(() => {
        const geometry = viewGeometry(contents);
        if (!geometry || reflowing || pageTurn) { cancelPress(); return; }
        const picked = glyphAt(contents, x + geometry.frame.left, y + geometry.frame.top, true);
        if (!picked) { cancelPress(); return; }
        const node = picked.startContainer;
        const word = words.segment(node.data).containing(picked.startOffset);
        const parts = graphemes.segment(node.data);
        const first = word?.isWordLike ? glyph(node, parts.containing(word.index)) : picked;
        const last = word?.isWordLike ? glyph(node, parts.containing(word.index + word.segment.length - 1)) : picked;
        const visible = part => intersectPage(part.getBoundingClientRect(), geometry);
        press.anchor = visible(first) ? first : picked;
        update(contents, press.anchor, visible(last) ? last : picked);
        commit('adjusting');
      }, 450)};
    });
    doc.addEventListener('pointermove', event => {
      if (press?.id !== event.pointerId || press.contents !== contents) return;
      if (!press.anchor) {
        if (Math.hypot(event.clientX - press.x, event.clientY - press.y) > 10) cancelPress();
        return;
      }
      if (!press.moved && Math.hypot(event.clientX - press.x, event.clientY - press.y) <= 8) return;
      press.moved = true;
      const geometry = viewGeometry(contents);
      if (!geometry) { clear(); return; }
      const target = glyphAt(contents, event.clientX + geometry.frame.left, event.clientY + geometry.frame.top, false);
      if (target) update(contents, press.anchor, target);
    });
    const finish = event => {
      if (press?.id !== event.pointerId || press.contents !== contents) return;
      const anchored = !!press.anchor;
      cancelPress();
      if (anchored) commit('committed');
    };
    doc.addEventListener('pointerup', finish);
    doc.addEventListener('pointercancel', finish);
    doc.addEventListener('click', event => {
      if (selection?.contents !== contents) return;
      event.preventDefault();
      event.stopPropagation();
    }, true);
  }

  function tap(fractionX, fractionY) {
    if (!selection) return false;
    const hit = document.elementFromPoint(fractionX * innerWidth, fractionY * innerHeight);
    if (hit !== startHandle && hit !== endHandle) clear();
    return true;
  }

  return {get enabled() { return enabled(); }, get active() { return !!selection; }, install, clear, tap};
})();
