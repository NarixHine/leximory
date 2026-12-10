import { Editor, Node, Mark, mergeAttributes } from '@tiptap/core'
import { commentSyntaxRegex } from '@repo/utils/comment'
import StarterKit from '@tiptap/starter-kit'
import { Markdown } from 'tiptap-markdown'
import {
    markdownToHtml,
    getMarkdownFromEditor,
} from '../../leximory/app/library/[lib]/[text]/components/editor/serialization.ts'

const comment = Node.create({
    name: 'comment',
    group: 'inline',
    inline: true,
    atom: true,
    addAttributes() {
        return {
            portions: {
                default: [],
                parseHTML: (element) =>
                    JSON.parse(decodeURIComponent(element.getAttribute('data-portions') || '%5B%5D')),
                renderHTML: (attrs) => ({ 'data-portions': encodeURIComponent(JSON.stringify(attrs.portions)) }),
            },
        }
    },
    parseHTML() {
        return [{ tag: 'lexi-comment' }]
    },
    renderHTML({ node, HTMLAttributes }) {
        return ['lexi-comment', mergeAttributes(HTMLAttributes), node.attrs.portions[0] || '']
    },
})
const audio = Node.create({
    name: 'audioSection',
    group: 'block',
    content: 'block+',
    defining: true,
    addAttributes() {
        return {
            id: {
                default: '',
                parseHTML: (element) => element.getAttribute('data-id'),
                renderHTML: (attrs) => ({ 'data-id': attrs.id }),
            },
        }
    },
    parseHTML() {
        return [{ tag: 'lexi-audio' }]
    },
    renderHTML({ HTMLAttributes }) {
        return ['lexi-audio', HTMLAttributes, 0]
    },
})
const smallcaps = Mark.create({
    name: 'smallcaps',
    parseHTML() {
        return [{ tag: 'span.smallcaps' }]
    },
    renderHTML({ HTMLAttributes }) {
        return ['span', mergeAttributes(HTMLAttributes, { class: 'smallcaps' }), 0]
    },
})
// Keep structures outside StarterKit's schema intact when editing surrounding prose.
// Their sanitized preview stays visible; the exact source is serialized back unchanged.
const preserved = Node.create({
    name: 'preserved',
    group: 'block',
    atom: true,
    addAttributes() {
        return { source: { default: '' }, preview: { default: '' } }
    },
    parseHTML() {
        return [
            {
                tag: 'lexi-preserved',
                getAttrs: (element) => ({ source: element.dataset.source, preview: element.innerHTML }),
            },
        ]
    },
    renderHTML({ node }) {
        return ['lexi-preserved', { 'data-source': node.attrs.source }, node.attrs.preview.replace(/<[^>]*>/g, '')]
    },
    addNodeView() {
        return ({ node }) => {
            const dom = document.createElement('div')
            dom.className = 'preserved'
            dom.contentEditable = 'false'
            dom.innerHTML = node.attrs.preview
            return { dom }
        }
    },
    addStorage() {
        return {
            markdown: {
                serialize(state, node) {
                    state.write(decodeURIComponent(node.attrs.source))
                    state.closeBlock(node)
                },
            },
        }
    },
})
function safeHTML(source) {
    const parsed = new DOMParser().parseFromString(source, 'text/html')
    parsed
        .querySelectorAll('script,style,iframe,object,embed,link,meta,base,form,input,button,textarea,svg,math')
        .forEach((element) => element.remove())
    for (const element of parsed.body.querySelectorAll('*')) {
        for (const attr of Array.from(element.attributes)) {
            if (!['data-portions', 'data-id', 'data-source', 'class', 'colspan', 'rowspan'].includes(attr.name))
                element.removeAttribute(attr.name)
        }
    }
    return parsed.body.innerHTML
}
function prepare(markdown) {
    // Placeholders prevent the editor from silently dropping tables, images, HTML and ruby.
    const parts = []
    const protect = (source) => {
        const index = parts.push(source) - 1
        return `\n\n<div data-preserve="${index}"></div>\n\n`
    }
    const comments = []
    const token = `LEXI${crypto.randomUUID().replaceAll('-', '')}`
    const tokens = new RegExp(token + '([0-9]+)END', 'g')
    const restore = (value) => value.replace(tokens, (_, index) => comments[Number(index)])
    let source = markdown.replace(commentSyntaxRegex, (match) => `${token}${comments.push(match) - 1}END`)
    source = source.replace(/<([a-z][\w-]*)\b[^>]*>[\s\S]*?<\/\1>/gi, protect)
    source = source.replace(/(^\|.+\|[^\n]*\n\|[\s:|\-]+\|[^\n]*(?:\n\|.*\|[^\n]*)*)/gm, protect)
    source = source.replace(/^\s*!\[[^\]]*\]\([^\n]+\)\s*$/gm, protect)
    source = restore(source)
    let html = markdownToHtml(source)
    html = html.replace(/<div data-preserve="(\d+)"><\/div>/g, (_, index) => {
        const original = restore(parts[Number(index)])
        return `<lexi-preserved data-source="${encodeURIComponent(original)}">${safeHTML(markdownToHtml(original))}</lexi-preserved>`
    })
    return safeHTML(html)
}
let editor
let original = ''
let changed = false
const bridge = (kind, extra = {}) => window.webkit?.messageHandlers.editor.postMessage({ kind, ...extra })

// Faces come from the app bundle, so the editor sets type exactly as the reader does.
// Each face is its own family and the stacks below give the fallback order, as UIKit cascade lists do.
function installFonts(fonts = {}, language) {
    document.getElementById('lexi-fonts')?.remove()
    const face = (family, url, descriptors = '') =>
        url ? `@font-face{font-family:${family};src:url("${encodeURI(url)}");font-display:block;${descriptors}}` : ''
    const latinRange = 'unicode-range:U+0000-024F,U+1E00-1EFF,U+2000-206F,U+20A0-20CF,U+2100-214F;'
    const css = [
        face('LexiLatin', fonts.latin, 'font-weight:400 800;' + latinRange),
        face('LexiLatin', fonts.latinItalic, 'font-style:italic;font-weight:400 800;' + latinRange),
        face('LexiChill', fonts.chinese, 'font-weight:400;'),
        face('LexiChill', fonts.chineseBold, 'font-weight:700;'),
        face('LexiJapanese', fonts.japanese),
        face('LexiJixiang', fonts.display, 'size-adjust:120%;'),
        face('LexiCode', fonts.code),
    ].join('')
    // Latin-script prose leads with Garamond; Chinese and Japanese lead with their own serif so full-width punctuation holds.
    const prose =
        language === 'Chinese'
            ? 'LexiChill, LexiJapanese'
            : language === 'Japanese'
              ? 'LexiJapanese, LexiChill'
              : 'LexiLatin, LexiChill, LexiJapanese'
    // Display pairs Garamond with 吉祥宋 at 120%; Japanese takes 寒蝉端黑宋 JP, since 吉祥宋 has no kana.
    const display =
        language === 'Japanese' ? 'LexiLatin, LexiJapanese, LexiChill' : 'LexiLatin, LexiJixiang, LexiChill, LexiJapanese'
    const style = document.createElement('style')
    style.id = 'lexi-fonts'
    style.textContent = `${css}:root{--prose:${prose}, serif;--display:${display}, serif;--code:LexiCode, LexiChill, ui-monospace, monospace}`
    document.head.append(style)
}

function applyStyle(options = {}) {
    const root = document.documentElement.style
    root.setProperty('--size', `${options.size ?? 19}px`)
    root.setProperty('--leading', String(options.leading ?? 1.3))
    root.setProperty('--placeholder-text', JSON.stringify(options.placeholder ?? ''))
    document.documentElement.lang = options.lang || 'en'
    document.body.dataset.latin = String(options.latin !== false)
    document.body.dataset.wide = String(!!options.wide)
}

function blockState() {
    for (const level of [1, 2, 3]) if (editor.isActive('heading', { level })) return `heading${level}`
    if (editor.isActive('heading')) return 'heading3'
    if (editor.isActive('bulletList')) return 'bulletList'
    if (editor.isActive('orderedList')) return 'orderedList'
    if (editor.isActive('blockquote')) return 'quote'
    return 'paragraph'
}
let lastState = ''
function reportState() {
    if (!editor) return
    const state = {
        bold: editor.isActive('bold'),
        italic: editor.isActive('italic'),
        block: blockState(),
        canUndo: editor.can().undo(),
        canRedo: editor.can().redo(),
    }
    const key = JSON.stringify(state)
    if (key === lastState) return
    lastState = key
    bridge('state', state)
}

window.lexiEditor = {
    load(markdown, options = {}) {
        editor?.destroy()
        original = markdown
        changed = false
        lastState = ''
        installFonts(options.fonts, options.language)
        applyStyle(options)
        editor = new Editor({
            element: document.getElementById('editor'),
            extensions: [
                StarterKit.configure({ link: false, underline: false }),
                Markdown.configure({ html: true, transformPastedText: true, transformCopiedText: true }),
                comment,
                audio,
                smallcaps,
                preserved,
            ],
            content: prepare(markdown),
            editorProps: {
                attributes: { 'aria-label': options.label || '文章正文', spellcheck: 'false', autocapitalize: 'sentences' },
                transformPastedHTML: safeHTML,
            },
            onUpdate() {
                changed = true
                bridge('change', { markdown: getMarkdownFromEditor(editor) })
            },
            onTransaction: reportState,
        })
        reportState()
        // Reveal once the bundled faces are in, so the article never reflows in front of the reader.
        const reveal = () => {
            document.body.classList.add('ready')
            bridge('loaded')
        }
        Promise.race([document.fonts.ready, new Promise((resolve) => setTimeout(resolve, 600))]).then(reveal, reveal)
    },
    style(options) {
        applyStyle(options)
    },
    markdown() {
        return changed ? getMarkdownFromEditor(editor) : original
    },
    command(name) {
        if (name === 'blur') {
            editor.commands.blur()
            document.activeElement?.blur()
            return
        }
        const chain = editor.chain().focus()
        const plain = () => {
            let next = editor.chain().focus()
            if (editor.isActive('bulletList')) next = next.toggleBulletList()
            if (editor.isActive('orderedList')) next = next.toggleOrderedList()
            if (editor.isActive('blockquote')) next = next.lift('blockquote')
            return next.setParagraph()
        }
        switch (name) {
            case 'bold':
                chain.toggleBold().run()
                break
            case 'italic':
                chain.toggleItalic().run()
                break
            case 'paragraph':
                plain().run()
                break
            case 'heading':
            case 'heading2':
                chain.toggleHeading({ level: 2 }).run()
                break
            case 'heading1':
                chain.toggleHeading({ level: 1 }).run()
                break
            case 'heading3':
                chain.toggleHeading({ level: 3 }).run()
                break
            case 'quote':
                chain.toggleBlockquote().run()
                break
            case 'list':
            case 'bulletList':
                chain.toggleBulletList().run()
                break
            case 'orderedList':
                chain.toggleOrderedList().run()
                break
            case 'undo':
                chain.undo().run()
                break
            case 'redo':
                chain.redo().run()
                break
        }
        reportState()
    },
    insertText(text) {
        editor.commands.insertContentAt(editor.state.doc.content.size - 1, { type: 'text', text })
    },
}
bridge('ready')
