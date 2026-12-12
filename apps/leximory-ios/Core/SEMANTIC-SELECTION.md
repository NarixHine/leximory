# Semantic selection

When a learner selects one word of an English expression on a webpage, such as "ruled" in "They ruled
further intervention out", 猫忆查 explains the whole expression ("rule out") and marks its other parts.
Recognition runs entirely on the device, with no model downloads, network calls or paid data.

## Behavior

- **Only 猫忆查 changes.** Copy, search, the system dictionary and Share receive the exact selection.
- **Precision over coverage.** When the engine is unsure, the selection is looked up as it is.
  Selecting an intervening noun or a function word, a whole phrase, text across a sentence or line
  break, or text on a page that is not English never expands.
- **Finger selections** expand only when they cover exactly one word. **Apple Pencil traces** may
  cover up to three words of the expression.
- **Repeat for the literal word.** Looking up the same occurrence again within two minutes of an
  expanded lookup explains the selected word alone. The next lookup expands again.
- **Marks.** The selection keeps its system highlight or Pencil outline. The inferred parts get a
  dashed selection-blue outline in the page's scroll content. It clears when the lookup closes, the
  page navigates or zooms, a new trace begins, or another lookup starts. WebKit's selection is never
  rewritten.
- **Requests.** A contiguous expression ("take place" for "place") is sent as the quote. A separated
  one keeps the learner's quote and adds `components`, UTF-16 ranges of the context, at most four. The
  server validates them and marks each part with `[[ ]]`. Guest lookups take one span, so they expand
  contiguous expressions only.

## Architecture

| Piece | Where |
| --- | --- |
| Tokenizer, morphology, word classes | `Sources/LeximorySemantics/English*.swift` |
| Lexicon parser and compiled patterns | `EnglishPhraseLexicon.swift` |
| Bounded matcher with gaps and object slots | `EnglishPatternMatcher.swift` |
| Policy, ranking, language gate, cache | `SemanticSelectionEngine.swift` |
| Lexicon | `Resources/english-phrases.txt` |
| Browser resolver, literal repeat, mark | `App/Browser/BrowserSemanticSelection.swift` |
| DOM part locator (`leximoryRects`) | `BrowserWebView.contextFunction` |
| Server validation and markers | `apps/leximory/server/mobile/browser.ts` (`selectionComponents`) |

Ranking is deterministic. Candidates must contain every selected token and be larger than the
selection. The ranker drops nested candidates, readings whose gap swallows a competing reading, and
anything within a 0.1 score margin of a different reading. The language gate is `NLLanguageRecognizer`
over Latin-script words. Analyses live in a two-generation in-memory cache of 256 sentences. That cache
is purged when browsing data is cleared or memory runs low. Webpage text is never persisted or logged.

## Lexicon

`english-phrases.txt` holds 1,144 entries: 540 phrasal verbs, 335 idioms, 172 prepositional phrases and
97 collocations. They were written for Leximory from general knowledge of English usage; no third-party
dataset, dictionary or word list was copied, so there is no license to carry. The header documents the
format. Tests reject malformed lines, duplicates and single-word patterns, and check that every entry
matches its own canonical form.

To add an entry, add a line, then run `swift test --filter LeximorySemanticsTests` from `Core`. Every
evaluation set must keep its floor. Add a case to `tuning.tsv` for the new behavior, never to a held-out
set.

## Evaluation

Cases are TSV lines with the selection in `{braces}` and the expected expression or literal result. Sets
live in `Tests/LeximorySemanticsTests/Evaluation/`:

| Set | Cases | Role |
| --- | --- | --- |
| `acceptance.tsv` | 34 | Examples from the plan; every case must pass |
| `tuning.tsv` | 480 | Used to develop rules |
| `heldout.tsv` | 253 | Written before scoring; scored once with frozen rules |
| `heldout-2.tsv` | 123 | Written after the first held-out round's fixes; scored once blind |

Precision counts correct expansions among all expansions. False expansion is the share of literal cases
that expanded. Recall is measured on expressions the lexicon covers, and separately including uncovered
ones. Intervals are 95% Wilson intervals.

Measured with `swift test` on a Mac (debug build):

| Set | Precision | False expansion | Covered recall | Overall recall |
| --- | --- | --- | --- | --- |
| Held-out 1, blind | 97.5% (156/160) | 5.1% (4/78) | 99.4% | 89.7% |
| Held-out 2, blind | 95.4% (83/87) | 12.9% (4/31) | 100% | 90.2% |
| Held-out 1, after fixes | 99.4% | 1.3% | 98.8% | 97.7% |
| Held-out 2, after fixes | 98.8% [93.6–99.8] | 3.2% [0.6–16.2] | 100% | 90.2% |
| Tuning | 100% | 0% | 100% | 96.4% |

**Read these with care.**
- The blind rows are the honest estimate of accuracy on new text. Precision there was 95–98%, below
  the 98% target.
- Both held-out sets were changed after scoring, so the "after fixes" rows are optimistic.
- One author wrote every set and the lexicon, which shares its blind spots. Independently written text
  would give a truer number.
- The false-expansion target of 1% or less is **not demonstrated**. The test floor is 3.5%.

Known errors include:
- "went through a red light" expands to *go through*.
- "pulled the chair out from under the table" expands to *pull out*.
- "stand for" in "What does BBC stand for?" is missed.
- "came across a small village" is missed.
- "used to" is never expanded, because it is ambiguous.

### Classifier experiment

`ClassifierExperiment.swift` trains a logistic regression on 17 candidate features from the tuning set
and compares it with the deterministic ranker on both held-out sets (376 cases):

| Ranker | Precision | False expansion | Recall |
| --- | --- | --- | --- |
| Logistic regression | 97.0% | 6.4% | 95.9% |
| Deterministic | 98.8% | 1.8% | 95.1% |

The classifier trades precision for recall, the wrong direction for this feature. The deterministic
ranker ships, and no model is bundled.

## Performance

Measured on a Mac in a debug build; device numbers have not been measured:

| Step | Time |
| --- | --- |
| Lexicon load | about 28 ms; preloaded off the main thread when a browser opens |
| Cold resolve, including the language recognizer | about 7–13 ms |
| Warm resolve | p50 0.19 ms, p95 0.38 ms |
| Prepare 1,464 UTF-16 units | 0.5 ms |

Resolution runs off the main thread. Hostile input (long tokens, no punctuation) resolves in under 250 ms
by test.

## Deployment

1. Deploy the server first. The `components` field is optional, and older apps never send it.
2. Then release the app. If an older server rejects `components` with `invalid_input`, the app repeats
   the request with the literal selection.

There is no database change and no new quota charge. Recognition itself makes no request; only the
lookup the learner opens reaches the server. The running cost is zero.

## Verification

- `swift test` in `Core` runs the engine, evaluation and performance suites, plus the client's loopback
  request test.
- In the app target, `BrowserSemanticSelectionTests` uses real WKWebView pages. It covers expansion,
  the original-selection guarantee, mark geometry, invalidation, the literal repeat, purging,
  non-English pages and the old-server fallback.
- In the app target, `WebScribbleLookupTests` covers the Pencil trace on iPad.
- `pnpm --dir apps/leximory run test:mobile` covers server validation, markers and cache identity.
