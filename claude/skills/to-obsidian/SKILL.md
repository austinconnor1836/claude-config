---
name: to-obsidian
description: Append content to an Obsidian note at an absolute filesystem path. Accepts a path argument plus content from the conversation — text, code, or images. If the input is an image of a UML diagram (class, sequence, state, ER, activity, use case), convert it to a Mermaid code block. If the input is an image of source code (screenshot from a book/IDE/browser), transcribe it into a fenced code block with the detected language tag. If the input is a math/function plot or data chart, transcribe it into a Mermaid `xychart-beta` block (and a `$$…$$` LaTeX block when the underlying formula is visible). If the input is any other image, embed it via an Obsidian image link. Triggers on "/to-obsidian", "paste this into Obsidian", "add this to my note at X", "append this to <vault path>".
allowed-tools: Read, Write, Edit, Bash
---

Append content to an Obsidian markdown note. Two inputs: the destination path (CLI arg) and the content to append (from the current conversation — most recently shared image, code block, text, or whatever the user specifies).

## Arguments

```
/to-obsidian <absolute-path-to-note.md> [content]
```

- **`<absolute-path-to-note.md>`** (required) — absolute filesystem path to the destination `.md` file. The file does not need to exist; create it (and any missing parent directories) if needed.
- **`[content]`** (optional) — literal text to append. If omitted, use the most recent meaningful content from the conversation: a shared image, a code block, a quoted passage, or whatever the user clearly intends. If ambiguous, ask which item to paste.

## Steps

### 1. Validate the path

- Must be absolute (starts with `/`). If not, stop and tell the user.
- Must end in `.md`. If it has no extension, append `.md`. If it has a different extension, ask before proceeding.
- If the parent directory doesn't exist, create it with `mkdir -p`.
- If the file doesn't exist, you'll create it in step 4.

### 2. Identify what to append

Walk through these cases in order:

**a. User passed literal `[content]` after the path** — use it verbatim.

**b. User shared an image earlier in the conversation** — inspect it:

  - **UML / diagram image** (class diagram, sequence diagram, state machine, ER diagram, activity/flowchart, use case): convert to a Mermaid code block. Match the diagram type to Mermaid's syntax:
    - Class → `classDiagram`
    - Sequence → `sequenceDiagram`
    - State → `stateDiagram-v2`
    - ER → `erDiagram`
    - Activity / flowchart → `flowchart TD` (or `LR` if the source is left-to-right)
    - Use case → `flowchart LR` with actor/use-case nodes (Mermaid has no native use-case syntax)
    - Wrap the result in a fenced block:
      ````
      ```mermaid
      <converted diagram>
      ```
      ````
    - Preserve labels, multiplicities, arrow directions, and notes from the source. If something in the image is unreadable, add a `%% TODO: <what was unclear>` line inside the block rather than guessing.

  - **Code image** (screenshot of source code from a book, IDE, browser, terminal, slide deck, etc.): transcribe the visible code and wrap it in a fenced code block tagged with the detected language.
    - **Language detection** — read syntax cues to pick the fence tag:
      - `def `, `import `, `print(`, `self.`, `:\n    ` indent blocks → `python`
      - `public class`, `using System`, `namespace`, `await Task.` → `csharp`
      - `public class`, `import java.`, `System.out.println` → `java`
      - `function `, `const `, `let `, `=>`, `console.log` → `javascript`
      - `interface `, `type `, `: string`, `as const`, `React.FC` → `typescript`
      - `<script>`, `<div>`, `useState`, `className=` (JSX) → `tsx` or `jsx` as appropriate
      - `fn `, `let mut`, `impl`, `match` → `rust`
      - `package main`, `func `, `:=`, `chan ` → `go`
      - `SELECT`, `FROM`, `WHERE`, `JOIN` (uppercase keywords) → `sql`
      - `#!/bin/`, `$ `, pipe-heavy one-liners → `bash`
      - HTML tags as primary content → `html`; CSS rules → `css`
      - If ambiguous (e.g. pseudo-code, REPL transcript, multi-language snippet), use the closest match and add a `// language: <best-guess>` comment on the first line so the user can correct it.
    - **Transcription rules**:
      - Preserve indentation **exactly** — tabs vs spaces matters; count carefully. Use spaces unless the image clearly shows tabs.
      - Preserve blank lines, comments, and trailing punctuation.
      - Strip leading line numbers (`12 `, `12:`, gutter digits) — they're rendering chrome, not source.
      - Strip prompt prefixes (`>>>`, `$ `, `PS>`, `In [3]:`) only if the user clearly wants the runnable source; keep them if it's a REPL session being captured verbatim. When in doubt, keep prompts.
      - If syntax highlighting in the image makes a character ambiguous (e.g. `O` vs `0`, `l` vs `1`, `'` vs `` ` ``), pick the choice that compiles/parses and add a `// TODO: verify <line>` comment.
      - If part of the image is cropped, blurred, or obstructed, insert `// TODO: <what was unreadable>` rather than guessing.
    - **Layout**:
      ````
      ```<language>
      <transcribed code>
      ```
      ````
    - If the image contains BOTH a diagram and code (e.g. a book figure with a code snippet beside it), produce two fenced blocks — one Mermaid, one code — in the order they appear visually.

  - **Math / function plot or data chart image** (a graph of a function like exponential decay, normal curve, sine wave; a histogram; a scatter/line chart of data points; anything with axes and a curve or bars): transcribe it into a renderable Obsidian-native form instead of just embedding the picture.
    - **If a formula is visible alongside the curve** (e.g. `f(x) = λe^{-λx}`, `f(x) = (1/√(2πσ²))e^{-(x-μ)²/(2σ²)}`): emit a `$$ … $$` MathJax block with the LaTeX transcription FIRST. Use standard LaTeX (`\lambda`, `\mu`, `\sigma`, `\frac`, `\begin{cases}`, `\mathbf{I}`, `\int_a^b`, etc.). Preserve piecewise definitions, indicator functions, and domains.
    - **Then emit a Mermaid `xychart-beta` block** that renders the curve itself. Mermaid xychart is sampled (not symbolic), so:
      - Pick the visible x-range from the image axes (e.g. 0 → 5 for an exponential decay tail).
      - Sample 10–20 evenly-spaced x-values across that range.
      - Compute y from the function. Pick concrete parameter values (default `λ = 1`, `μ = 0`, `σ = 1` for stats curves; otherwise read them from the image legend/caption). Note the chosen parameters in a `%% λ = 1` comment so the user can re-tune.
      - Round y-values to 3 decimals.
      - Layout:
        ````
        ```mermaid
        xychart-beta
            title "<function name, e.g. Exponential PDF (λ = 1)>"
            x-axis "x" [0, 0.5, 1, 1.5, 2, 2.5, 3, 3.5, 4]
            y-axis "f(x)" 0 --> 1.1
            line [1.000, 0.607, 0.368, 0.223, 0.135, 0.082, 0.050, 0.030, 0.018]
        ```
        ````
      - For a histogram or bar chart, use `bar [...]` instead of `line [...]`.
      - For a scatter of empirical data points, read the visible coordinates off the gridlines and list them as a line (Mermaid xychart has no native scatter; a line connecting sorted points is the closest approximation — note it with a `%% scatter approximated as line` comment).
      - If the plot has multiple curves (e.g. exponential at λ = 0.5, 1, 2 on the same axes), emit multiple `line [...]` rows in the same chart.
    - **Caveats** to call out in the report:
      - Mermaid xychart is approximate — it's a sampled visualization, not a symbolic plot. The LaTeX block above it is the source of truth.
      - If the image shows a feature Mermaid xychart can't express (shaded region under the curve, confidence bands, log-scale axis, multiple subplots, annotated points), say so AND still attach the original image via `![[attachments/<filename>]]` as a fallback so the user doesn't lose the visual.
    - **If the formula is NOT visible** and the plot is purely empirical data (e.g. a chart from a paper, a stock price line): skip the LaTeX block and just emit the Mermaid xychart with read-off data points.
    - **If the image is too low-resolution to read axis values reliably**, fall back to the plain "Other image" attachment case below and flag it: "couldn't read axis labels confidently — embedded the original".

  - **Other image** (photo, hand-drawing, screenshot of a UI, anything that isn't a diagram, code, or graph): save the image into an `attachments/` folder next to the note (`<note-parent-dir>/attachments/<timestamp>-<short-name>.<ext>`) and append an Obsidian embed: `![[attachments/<filename>]]`. If you can't access the raw image bytes, fall back to a placeholder `![[<filename>]]` link and tell the user they'll need to drop the file in manually.

**c. User shared code or a quoted block** — append it as-is, wrapped in the appropriate fenced code block if the language is obvious.

**d. Plain text discussion** — if the user said "paste what we just talked about," summarize the relevant portion as markdown (headings + bullets) rather than dumping raw transcript.

**e. Ambiguous** — ask: "Which of these should I append: (1) the UML image, (2) the code screenshot, (3) the code block from earlier, (4) something else?" — only list the options that actually exist in scrollback.

### 3. Format for appending

Always prepend a blank line separator so the new content doesn't collide with existing text:

```
\n
<content>
```

Don't add a heading, timestamp, or attribution unless the user asked for one — Obsidian users prefer clean appends.

### 4. Write the file

- If the file exists: use `Read` to get current contents, then `Edit` (or read + `Write` with the concatenated body) to append.
- If the file doesn't exist: `Write` it with just the new content (no leading blank line).
- Don't touch unrelated lines.

### 5. Report

One sentence: what was appended, to which file, and (if relevant) what you converted along the way. Example:

> Appended a Mermaid `classDiagram` (converted from the image) to `/path/to/vault/notes/uml-sketch.md`.

Or for a code screenshot:

> Transcribed ~24 lines of Python from the image into a fenced `python` block and appended to `notes.md`. Flagged one ambiguous character on line 12 with a `TODO`.

If you created the file or any parent dirs, mention that. If you fell back to a placeholder image link, call it out clearly so the user knows to drop the file in. If a code transcription has any `TODO:` markers, surface them in the report so the user knows where to double-check.

## Notes

- Never overwrite existing note content — append only. If the user wants to replace, they'll say so explicitly; refer them to a manual edit.
- Obsidian renders Mermaid out of the box, so no plugin instructions are needed for UML conversions.
- For PlantUML-style diagrams Mermaid can't express (component, deployment, timing), tell the user that Mermaid won't cover it and suggest the PlantUML community plugin instead of forcing a lossy conversion.
- Code-image transcription is best-effort OCR. Always transcribe what's visible — never invent imports, missing braces, or "what the function probably does" beyond the frame. If the snippet is clearly a fragment (no opening brace, dangling indent), append it as-is and let the user complete it; don't fabricate context.
