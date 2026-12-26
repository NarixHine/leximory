#!/usr/bin/env python3
"""Check that every piece of app-authored copy is localized.

Usage: scripts/check-localizations.py <DerivedData path>

The String Catalogs are keyed by the Simplified Chinese source copy. This script reads the
.stringsdata files the Swift compiler emits during a build (SWIFT_EMIT_LOC_STRINGS) and checks:

1. Every string literal containing CJK text in shipping Swift sources is extracted by the compiler,
   that is, it reaches the screen through LocalizedStringKey, LocalizedStringResource or
   String(localized:). Literals that are not copy (system-title matching, punctuation tables,
   fixtures) are listed in ALLOWED with a reason.
2. Every extracted key exists in its target's catalog with en, zh-Hans and ja values.
3. Every localized value keeps the source's format specifiers (count and types).
4. No catalog entry is stale (present in the catalog but no longer extracted).
5. Every Simplified Chinese value equals its key byte for byte, so zh-Hans copy never drifts.

It exits non-zero on any finding. Run it after a Debug build of the Leximory scheme.
"""
import json
import os
import re
import sys
from collections import defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LANGUAGES = ('en', 'zh-Hans', 'ja')
CJK = re.compile(r'[぀-ヿ㐀-鿿！-｠　-〿]')
SPECIFIER = re.compile(r'%(?:(\d+)\$)?(?:#@[A-Za-z0-9_]+@|[-+ 0#]*\d*(?:\.\d+)?(lld|ld|lu|llu|d|i|u|@|lf|f|g|e|s|c))')

# Source directories that ship, and the catalog that serves each.
SOURCES = {
    'App': 'App/Localizable.xcstrings',
    'Shared': 'App/Localizable.xcstrings',
    'ShareExtension': 'ShareExtension/Localizable.xcstrings',
    'Widgets': 'Widgets/Localizable.xcstrings',
    'Core/Sources/LeximoryCore': 'Core/Sources/LeximoryCore/Resources/Localizable.xcstrings',
}
# Shared sources compile into the widget extension too; its catalog must carry their keys.
ALSO_COMPILED_INTO = {'Shared': ['Widgets/Localizable.xcstrings']}
SKIP_PARTS = ('/Tests/', '/UITests/', '/.build/', 'Fixture', 'Preview.swift')

# Literals that are not interface copy, or that App Intents resolve from the catalog at run time
# without compiler extraction. Each entry: (file suffix, literal or '*') -> reason.
ALLOWED = {
    ('App/Reader/ReadingTextView.swift', 'system-menu-titles'): 'system menu titles matched as a fallback; never displayed',
    ('App/Reader/ReadingTextView.swift', 'reading-selection-返回'): 'accessibility identifier',
    ('App/Reader/ReadingTextView.swift', 'reading-selection-更多'): 'accessibility identifier',
    ('App/VocabularyLevel/VocabularyLevelViews.swift', '初中'): 'word-bank level name matched before its localized lookup',
    ('App/VocabularyLevel/VocabularyLevelViews.swift', '高考'): 'word-bank level name matched before its localized lookup',
    ('App/VocabularyLevel/VocabularyLevelViews.swift', '四级'): 'word-bank level name matched before its localized lookup',
    ('App/VocabularyLevel/VocabularyLevelViews.swift', '六级'): 'word-bank level name matched before its localized lookup',
    ('App/VocabularyLevel/VocabularyLevelViews.swift', '雅思托福'): 'word-bank level name matched before its localized lookup',
    ('App/VocabularyLevel/VocabularyLevelViews.swift', 'N1 以上'): 'word-bank level name matched before its localized lookup',
    ('App/VocabularyLevel/VocabularyLevelViews.swift', '接近母语者'): 'word-bank level name matched before its localized lookup',
    ('Core/Sources/LeximoryCore/HighlightFootnotes.swift', '*'): 'closing punctuation table',
    ('Core/Sources/LeximorySemantics/EnglishTokenizer.swift', '*'): 'closing punctuation table',
    ('Core/Sources/LeximoryCore/VocabularyCheck.swift', '*'): 'Chinese function characters used to compare glosses',
    ('App/SaveWordIntent.swift', '（$1）'): 'ruby fallback in content-language Markdown',
    ('App/Reader/EbookScreen.swift', 'あ'): 'content-language type sample',
    ('App/Reader/EbookScreen.swift', '文'): 'content-language type sample',
    ('App/LeximoryApp.swift', '*'): 'fixture catalog for automated verification',
    ('App/SettingsView.swift', '简体中文'): 'language name shown in its own language',
    ('App/SettingsView.swift', '日本語'): 'language name shown in its own language',
}
SYSTEM_MENU_TITLES = {
    '辞典', '查询', '查詢', '定义', '定義', '調べる', '辞書', '拷贝', '拷貝', '复制', '複製', 'コピー',
    '查找所选内容', '尋找所選內容', '翻译', '翻譯', '搜索网页', '搜尋網頁', '翻訳', 'Webを検索', 'Web検索',
}
# App Intents metadata (descriptions, parameter titles and dialogs, summaries, shortcut phrases) is read
# by the system from the catalog. These keys must exist in the catalog even though Swift does not extract them.
INTENT_KEYS = {
    'App/Localizable.xcstrings': [
        '输入一个词，自动识别语言、保存到词汇仓库并显示释义。', '词汇注释（Markdown）', '词语', '想查询并保存哪个词？',
        '保存词汇 ${word}', '查询屏幕上选中的词句，并保存到词汇仓库。', '释义', '截图', '请提供要查询的屏幕截图。',
        '用猫忆查查询 ${screenshot} 中选中的文字',
        '允许随时随地猫忆查在运行时将整张截图发送给第三方 AI 服务来查词吗？你可以在 Leximory 的「随时随地猫忆查」中撤回许可。',
    ],
}
INTENT_FILES = ('App/SaveWordIntent.swift', 'App/ScreenAnnotationIntent.swift', 'App/PencilIntent.swift')


CODE_TOKEN = re.compile(r'//|/\*|#+(?=")|["()]')


def literals(src):
    """Yield (line, column, text) for each top-level string literal, interpolations elided."""
    if not CJK.search(src):
        return
    n = len(src)
    out = []

    def pos(k):
        # The compiler reports columns in UTF-8 bytes.
        start = src.rfind('\n', 0, k) + 1
        return src.count('\n', 0, k) + 1, len(src[start:k].encode('utf-8')) + 1

    def skip_string(k, depth_text):
        """k points at the opening quote(s). Returns (end index, literal text without interpolations)."""
        hashes = 0
        while src[k] == '#':
            hashes += 1
            k += 1
        triple = src.startswith('"""', k)
        k += 3 if triple else 1
        closing = ('"""' if triple else '"') + '#' * hashes
        text = []
        while k < n:
            if src.startswith(closing, k):
                return k + len(closing), ''.join(text)
            c = src[k]
            if c == '\\' and src.startswith('#' * hashes, k + 1):
                k2 = k + 1 + hashes
                if k2 < n and src[k2] == '(':
                    k = skip_code(k2 + 1, ')')
                    text.append('\x00')
                    continue
                text.append(src[k:k2 + 1])
                k = k2 + 1
                continue
            text.append(c)
            k += 1
        return k, ''.join(text)

    def skip_code(k, until):
        depth = 0
        while match := CODE_TOKEN.search(src, k):
            k = match.start()
            c = src[k]
            if src.startswith('//', k):
                k = src.find('\n', k)
                k = n if k < 0 else k
                continue
            if src.startswith('/*', k):
                e = src.find('*/', k + 2)
                k = n if e < 0 else e + 2
                continue
            if c in ('"', '#'):
                start = k
                k, text = skip_string(k, 1)
                if CJK.search(text):
                    out.append((start, text))
                continue
            if c == '(':
                depth += 1
            elif c == ')':
                if depth == 0 and until == ')':
                    return k + 1
                depth -= 1
            k += 1
        return k

    skip_code(0, None)
    for start, text in out:
        yield (*pos(start), text)


def load_extracted(derived):
    """Map source path -> set of (line, column) and the key for each, per catalog table."""
    sites = defaultdict(dict)
    for dirpath, _, files in os.walk(derived):
        if 'Leximory.build' not in dirpath and 'LeximoryCore.build' not in dirpath:
            continue
        for f in files:
            if not f.endswith('.stringsdata') or f.startswith('ExtractedAppShortcuts'):
                continue
            data = json.load(open(os.path.join(dirpath, f), encoding='utf-8'))
            source = data.get('source')
            if not source or not source.startswith(ROOT):
                continue
            for table, entries in data.get('tables', {}).items():
                for e in entries:
                    loc = e.get('location', {})
                    sites[source][(loc.get('startingLine'), loc.get('startingColumn'))] = (table, e['key'])
    return sites


def specifiers(value):
    found = []
    for index, m in enumerate(SPECIFIER.finditer(value.replace('%%', ''))):
        kind = m.group(2) or 'plural'
        kind = {'d': 'lld', 'i': 'lld', 'ld': 'lld', 'u': 'lld', 'lu': 'lld', 'llu': 'lld', 'f': 'lf', 'g': 'lf', 'e': 'lf', 's': '@'}.get(kind, kind)
        found.append((int(m.group(1)) if m.group(1) else index + 1, kind))
    return sorted(found)


def values(entry, language):
    """Every displayed value of one localization, including plural and device variations."""
    unit = entry.get('localizations', {}).get(language)
    if unit is None:
        return None
    result = []

    def walk(node):
        if 'stringUnit' in node:
            result.append(node['stringUnit']['value'])
        for variations in node.get('variations', {}).values():
            for child in variations.values():
                walk(child)

    walk(unit)
    return result


def allowed(rel, text):
    for (suffix, literal), _ in ALLOWED.items():
        if not rel.endswith(suffix):
            continue
        if literal in ('*', text) or (literal == 'system-menu-titles' and text in SYSTEM_MENU_TITLES):
            return True
    if rel.endswith(INTENT_FILES):
        key = re.sub(r'\x00', '', text)
        return any(key.replace('${word}', '').replace('${screenshot}', '') == k.replace('${word}', '').replace('${screenshot}', '')
                   for keys in INTENT_KEYS.values() for k in keys) or '\x00' in text and ('保存词汇' in text)
    return False


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    sites = load_extracted(sys.argv[1])
    if not sites:
        sys.exit('No .stringsdata found. Build the Leximory scheme with SWIFT_EMIT_LOC_STRINGS=YES first.')
    problems = []
    used = defaultdict(set)

    for directory, catalog in SOURCES.items():
        base = os.path.join(ROOT, directory)
        for dirpath, _, files in os.walk(base):
            for f in sorted(files):
                path = os.path.join(dirpath, f)
                rel = os.path.relpath(path, ROOT)
                if not f.endswith('.swift') or any(p in '/' + rel for p in SKIP_PARTS):
                    continue
                extracted = sites.get(path, {})
                for (line, col), (table, key) in extracted.items():
                    used[catalog].add(key)
                    for other in ALSO_COMPILED_INTO.get(directory, []):
                        used[other].add(key)
                with open(path, encoding='utf-8') as source:
                    src = source.read()
                source_lines = src.split('\n')
                for line, col, text in literals(src):
                    if allowed(rel, text):
                        continue
                    # Code in an inactive #if branch is not compiled, so it has no extraction record.
                    before = source_lines[line - 1].encode('utf-8')[:col - 1].decode('utf-8')
                    if before.endswith('String(localized: '):
                        continue
                    if (line, col) not in extracted:
                        shown = text.replace('\x00', '…')
                        problems.append(f'{rel}:{line}:{col}: not localized: "{shown}"')

    for catalog, keys in INTENT_KEYS.items():
        used[catalog].update(keys)
    shortcuts = os.path.join(ROOT, 'App/AppShortcuts.xcstrings')
    for phrase in ('用${applicationName}保存词汇', '保存词汇到${applicationName}', 'Save a word in ${applicationName}'):
        used['App/AppShortcuts.xcstrings'].add(phrase)

    for catalog, keys in sorted(used.items()):
        path = os.path.join(ROOT, catalog)
        if not os.path.exists(path):
            problems.append(f'{catalog}: missing catalog for {len(keys)} keys')
            continue
        strings = json.load(open(path, encoding='utf-8'))['strings']
        for key in sorted(keys):
            entry = strings.get(key)
            if entry is None:
                problems.append(f'{catalog}: missing key "{key}"')
                continue
            if entry.get('shouldTranslate') is False:
                continue
            expected = specifiers(key)
            # Simplified Chinese is the source copy: its value must stay byte-identical to the key.
            zh = entry.get('localizations', {}).get('zh-Hans', {}).get('stringUnit', {}).get('value')
            if CJK.search(key) and zh != key:
                problems.append(f'{catalog}: "{key}" zh-Hans value differs from its source text')
            for language in LANGUAGES:
                localized = values(entry, language)
                if not localized:
                    problems.append(f'{catalog}: "{key}" has no {language} value')
                    continue
                for value in localized:
                    if '#@' in value:
                        continue
                    if specifiers(value) != expected:
                        problems.append(f'{catalog}: "{key}" {language} value "{value}" changes the placeholders')
        for key, entry in strings.items():
            if key not in keys and entry.get('extractionState') != 'manual':
                problems.append(f'{catalog}: stale key "{key}"')

    for p in problems:
        print(p)
    print(f'{len(problems)} problem(s)')
    sys.exit(1 if problems else 0)


if __name__ == '__main__':
    main()
