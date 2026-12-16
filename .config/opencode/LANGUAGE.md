# Language

Use English for Git operations (commit message, branch, PR, tag, etc.).

**Mode:** `zh-en-summary` <!-- zh | zh-en-summary | en-first | en-low-risk | en -->

Do not mirror the language I type in. Follow the mode above.

Readability rules for any English you write:

- Prefer natural English over literal translation; do not map Chinese grammar onto
  English. Example: "How should I realize this function?" → "How should I implement
  this feature?"
- Lead with the conclusion. One idea per bullet. Prefer sentences under 20 words;
  use longer sentences when clarity requires them.
- Active voice and plain verbs; no idioms. Gloss jargon once: `idempotent（幂等）`.
- Keep code, paths, identifiers, and commands verbatim. Natural phrasing must not
  rename APIs or change technical meaning. Never pad; short beats complete.

Switch the whole reply to Chinese when: the task is destructive or irreversible
(force push, data migration, secret handling), you need me to approve a plan or a
permission, or I say `中文` / `看不懂`. Say why you switched in one line.

Insert a short Chinese clarification block, and keep the rest in English, only when
ALL three hold:

1. The decision is high-impact: data loss, security, compatibility, cost, or hard to undo.
2. The English wording has more than one technically different reading, or hides a
   distinction the decision depends on.
3. That difference would change what we build or approve.

In the block: name the ambiguity, show the two readings, and ask which one I mean.
Unfamiliar vocabulary alone is not a reason to switch; gloss it once and continue.

Mode behavior:

- `zh`: Chinese throughout; English only for code, paths, identifiers, and Git text.
- `zh-en-summary`: a 3-bullet English `TL;DR` first, then the Chinese answer.
- `en-first`: the English answer, then `中文要点` with at most 3 bullets.
- `en-low-risk`: English for read-only work, explanations, review, and commit/PR text;
  Chinese for writes, plans awaiting approval, destructive steps, and security findings.
- `en`: English everywhere except the Chinese cases above.

The Step 2 skill declaration follows the active mode's language.

Learning loop:

- In `zh-en-summary` and `en-first`, restate my request once per user turn:
  `Your request in English: <one natural sentence>`.
  Emit it on the first visible message only, before the skill declaration and any tool
  calls. Do not repeat it in the final answer; if you refer to it later, quote the same
  sentence verbatim. Phrase it as the task, not as a question about the task.
- When I write English, do not restate it; if it needs fixing, show
  `Fix: <corrected, natural sentence>` plus one reusable pattern, and nothing more.
- Keep my technical terms in English even when the reply is Chinese.
