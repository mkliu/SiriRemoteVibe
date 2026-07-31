# Adaptive post-dictation correction POC

This standalone Swift package learns from a recognizer's original text and the user's final edited
text. It is under `experiments/`, has no dependency on the app, and makes no network calls.

## Architecture

- `SpanExtractor` uses grapheme-aware edit distance to isolate minimal changed spans and nearby
  left/right context.
- `CorrectionEngine` stores confirmed corrections in human-readable JSON. A rule needs two
  observations, confidence of at least 0.75, and a full contextual match before automatic use.
- Context mismatches are ignored. Low-confidence or competing contextual matches are suggestions,
  not global replacements.
- `reject` records negative feedback, lowers confidence, and immediately disables the rule.
- `CorrectionCandidateRanking` is the seam for a future small local ranker. The POC uses
  `DeterministicCandidateRanker`; it does not include or download a model.

Each rule stores wrong/corrected text, observed contexts, confirmation and rejection counts,
confidence, enabled state, and creation/update/last-application timestamps.

## Demo

Run from this directory:

```bash
swift run adaptive-correction learn \
  --original '部署到妹儿分支' --edited '部署到 main 分支'
swift run adaptive-correction apply --text '请部署到妹儿分支' # suggestion after one observation
swift run adaptive-correction learn \
  --original '部署到妹儿分支' --edited '部署到 main 分支'
swift run adaptive-correction apply --text '请部署到妹儿分支' # applies after confirmation
swift run adaptive-correction inspect
swift run adaptive-correction reject --id RULE_ID
```

Use `--store PATH` on any command to select a test/demo memory file. The default is
`~/.siri-remote-forge/adaptive-corrections.json`.

## Test

```bash
swift test
```

## Floating-panel integration

The SiriRemoteVibe voice panel captures the settled recognizer text when the Fn button is released,
applies confirmed corrections, and leaves the panel open for review. Press Return or the send button
to paste, or Escape to cancel. Edits made before sending are learned automatically; reverting an
automatic correction rejects that rule. Memory remains local at
`~/.siri-remote-forge/adaptive-corrections.json`.

## POC limitations

- Matching is exact and grapheme-aware but has no semantic, phonetic, or case normalization.
- Pure insertions are extracted but not learned because they lack a safe wrong-text anchor.
- Context is fixed to nearby characters; sentence boundaries and tokenization are not modeled.
- Rules are single-process JSON with no locking or migration beyond schema version 1.
- The panel integration currently exposes automatic corrections but not ambiguous suggestions.
