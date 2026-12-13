import UIKit
import WebKit

/// 网页深色模式: while the app is dark, webpages that draw themselves light are shown inverted, with
/// their photos, video and embeds kept as they are. Pages that are already dark, whether by their own
/// design or because they follow the system appearance, are left alone. One switch for every page,
/// in the address bar.
@MainActor enum BrowserDarkMode {
    static let key = "browser.dark-mode"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// Pages cannot see or call into this world.
    static let world = WKContentWorld.world(name: "LeximoryBrowserDarkMode")
    static let messageName = "leximoryDarkMode"

    /// Runs in every main-frame document from its start, so a light page is inverted before it first
    /// paints. It reports whether the page is inverted and the page's own background, and
    /// `set(enabled)` changes the switch live.
    static func script(enabled: Bool) -> WKUserScript {
        WKUserScript(source: "(\(source))(\(enabled));",
                     injectionTime: .atDocumentStart, forMainFrameOnly: true, in: world)
    }

    /// Updates the page now showing to the switch.
    static let update = "globalThis.leximoryDarkMode?.set(enabled)"

    /// What a color of the page looks like inverted, for the browser surfaces around the page.
    /// Matches the page filter: `invert(0.9)`, then `hue-rotate(180deg)`, in sRGB.
    static func inverted(_ color: UIColor) -> UIColor {
        var red: CGFloat = 1, green: CGFloat = 1, blue: CGFloat = 1, alpha: CGFloat = 1
        guard color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return .systemBackground
        }
        let (r, g, b) = (0.9 - 0.8 * red, 0.9 - 0.8 * green, 0.9 - 0.8 * blue)
        func clamp(_ value: CGFloat) -> CGFloat { min(1, max(0, value)) }
        return UIColor(red: clamp(-0.574 * r + 1.43 * g + 0.144 * b),
                       green: clamp(0.426 * r + 0.43 * g + 0.144 * b),
                       blue: clamp(0.426 * r + 1.43 * g - 0.856 * b), alpha: alpha)
    }

    private static let source = #"""
    (enabled => {
      if (globalThis.leximoryDarkMode) return;
      let inverted = null, reported = '';
      const dark = matchMedia('(prefers-color-scheme: dark)');
      // Photos, video and embeds inside an inverted page are inverted back, as are inline background
      // pictures and whatever they hold. Line art, such as logos, icons and diagrams, is inverted
      // with the page, so black on transparent stays legible.
      const pictures = 'img,video,canvas,iframe,embed,object';
      const backgrounds = '[style*="background-image"],[style*="background:url"],[style*="background: url"]';
      const mark = 'data-leximory-dark-mode';
      const css = `html { filter: invert(0.9) hue-rotate(180deg) !important; }
        :is(${pictures}), :is(${backgrounds}) { filter: invert(1) hue-rotate(180deg) !important; }
        :is(${backgrounds}) :is(${pictures}, ${backgrounds}), img[${mark}="line-art"] { filter: none !important; }`;
      let sheet = null, element = null;
      try { sheet = new CSSStyleSheet(); sheet.replaceSync(css); } catch { sheet = null; }

      function show(on) {
        if (sheet) {
          if (document.adoptedStyleSheets.includes(sheet) !== on) {
            const sheets = document.adoptedStyleSheets.filter(item => item !== sheet);
            document.adoptedStyleSheets = on ? [...sheets, sheet] : sheets;
          }
        } else if (on) {
          element ??= Object.assign(document.createElement('style'), {textContent: css});
          if (!element.isConnected) (document.head || document.documentElement).append(element);
        } else {
          element?.remove();
        }
        inverted = on;
        // The page's own background, which the browser inverts around the page to match it.
        const root = document.documentElement;
        const color = (root && (fill(root) || (document.body && fill(document.body)))) || {r: 1, g: 1, b: 1};
        const report = {inverted: on, background: [color.r, color.g, color.b]};
        if (JSON.stringify(report) !== reported) {
          reported = JSON.stringify(report);
          globalThis.webkit?.messageHandlers?.leximoryDarkMode?.postMessage(report);
        }
      }

      function parse(color) {
        if (!color) return null;
        const wide = color.startsWith('color(');
        const body = wide ? color.slice(color.indexOf(' ') + 1) : color.slice(color.indexOf('(') + 1);
        const n = (body.match(/[\d.]+/g) || []).map(Number);
        if (n.length < 3) return null;
        const scale = wide ? 1 : 255;
        return {r: n[0] / scale, g: n[1] / scale, b: n[2] / scale, a: n.length > 3 ? n[3] : 1};
      }
      const lightness = color => 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b;
      const fill = element => {
        const color = parse(getComputedStyle(element).backgroundColor);
        return color && color.a >= 0.5 ? color : null;
      };

      // Whether the page already draws itself dark: what shows at a few points across the screen,
      // where nothing paints the page's own canvas, set dark by its color scheme or left white.
      function drawsDark() {
        const root = document.documentElement;
        const scheme = (getComputedStyle(root).colorScheme + ' ' +
          (document.querySelector('meta[name="color-scheme"]')?.content || '')).toLowerCase();
        const canvasDark = dark.matches && scheme.includes('dark') && !scheme.includes('only light');
        // Dialogs, cookie notices and their backdrops float over the page in fixed boxes, and say
        // nothing about the page beneath, which is what stays once they close.
        const floating = new Map();
        const floats = element => {
          if (!element || element === root) return false;
          if (!floating.has(element)) floating.set(element, getComputedStyle(element).position === 'fixed' || floats(element.parentElement));
          return floating.get(element);
        };
        let votes = 0, cast = 0;
        for (const [x, y] of [[0.5, 0.25], [0.5, 0.5], [0.5, 0.8], [0.2, 0.5], [0.8, 0.5]]) {
          let color = null;
          for (const element of document.elementsFromPoint(innerWidth * x, innerHeight * y)) {
            if (!floats(element) && (color = fill(element))) break;
          }
          // Past the end of a short page, the canvas takes the page's own background.
          color ??= fill(root) || fill(document.body);
          cast++;
          if (color ? lightness(color) < 0.4 : canvasDark) votes++;
        }
        return votes * 2 > cast;
      }

      // Whether an image is line art: vector, largely transparent, or gray and mostly light, like a
      // scanned page or a chart. Pictures from other sites cannot be read, and count as photos.
      const sample = document.createElement('canvas');
      sample.width = sample.height = 24;
      const context = sample.getContext('2d', {willReadFrequently: true});
      function lineArt(image) {
        if (/\.svg([?#]|$)/i.test(image.currentSrc || image.src)) return true;
        let data;
        try {
          context.clearRect(0, 0, 24, 24);
          context.drawImage(image, 0, 0, 24, 24);
          data = context.getImageData(0, 0, 24, 24).data;
        } catch { return false; }
        let clear = 0, gray = 0, light = 0;
        for (let i = 0; i < data.length; i += 4) {
          if (data[i + 3] < 128) { clear++; continue; }
          const high = Math.max(data[i], data[i + 1], data[i + 2]), low = Math.min(data[i], data[i + 1], data[i + 2]);
          if (high - low < 24) gray++;
          if (low > 220) light++;
        }
        const pixels = data.length / 4, opaque = pixels - clear;
        return clear > pixels * 0.2 || (opaque > 0 && gray >= opaque * 0.9 && light >= opaque * 0.4);
      }
      function classify(image) {
        if (!(image instanceof HTMLImageElement) || image.hasAttribute(mark) || !image.complete || !image.naturalWidth) return;
        image.setAttribute(mark, lineArt(image) ? 'line-art' : 'photo');
      }
      // Images are read as they load, and only while the page is inverted.
      document.addEventListener('load', event => { if (inverted) classify(event.target); }, true);

      function decide() {
        if (!enabled || !dark.matches) return show(false);
        // Until the page has a body, a light page is the likelier one.
        if (!document.body) return show(true);
        show(!drawsDark());
        if (inverted) for (const image of document.images) classify(image);
      }

      // Decide again as the page's styles arrive, until it has loaded.
      let settled = false;
      const frame = () => { if (!settled) { decide(); requestAnimationFrame(frame); } };
      decide();
      requestAnimationFrame(frame);
      document.addEventListener('DOMContentLoaded', () => { settled = true; decide(); }, {once: true});
      addEventListener('load', () => { decide(); setTimeout(decide, 1000); }, {once: true});
      addEventListener('pageshow', event => { if (event.persisted) decide(); });
      dark.addEventListener('change', decide);

      globalThis.leximoryDarkMode = {set(on) { enabled = on; decide(); }};
    })
    """#
}

/// Hands the page's reports to the browser without the content controller keeping it alive.
final class BrowserDarkModeMessages: NSObject, WKScriptMessageHandler {
    weak var model: TextBrowserModel?

    init(_ model: TextBrowserModel) { self.model = model }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any], let inverted = body["inverted"] as? Bool else { return }
        let rgb = (body["background"] as? [NSNumber])?.map { CGFloat($0.doubleValue) } ?? []
        let background = rgb.count == 3 ? UIColor(red: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1) : UIColor.white
        MainActor.assumeIsolated { model?.pageInverted(inverted, background: background, from: message.webView) }
    }
}
