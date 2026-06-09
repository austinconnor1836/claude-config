---
name: open-in-vscode
description: Open files in VS Code at specific lines using the `code -g` CLI. With no path arguments, opens the files most recently referenced in the current conversation (the "relevant files" Claude just cited), each jumped to its cited line. With path arguments, opens exactly those. Triggers on `/open-in-vscode`, "open these in vs code", "open the files in vscode", "open the relevant files in code".
---

# /open-in-vscode

Open one or more files in VS Code using the `code` CLI, jumping to a line when one is known.

## Arguments

- `(no args)` — Open the files most recently referenced in the current conversation. Collect every `path:line` (or bare `path`) Claude cited in recent turns, dedupe, and open each. This is the default and matches "open these / the relevant files in VS Code".
- `<path>[:line] ...` — One or more explicit file paths, optionally with a line number. Opens exactly these. Relative paths resolve against the current working directory.
- `help` | `--help` | `-h` | `?` — Print this help and stop.

## Behavior

1. **Resolve the file list.**
   - If explicit path arguments were given, use them verbatim.
   - Otherwise, scan the recent conversation for files Claude cited (typically as `path:line` references). Include the line number when one was cited. Dedupe by path, keeping the most specific line. If no files can be determined, say so and stop — do not guess.

2. **Verify the `code` CLI exists** (only if unsure): `which code`. If missing, tell the user to run *Shell Command: Install 'code' command in PATH* from VS Code's command palette, and stop.

3. **Open them.** Run a single Bash call. Use `-g` (goto) per file so each opens at its line; files without a line just open. All files land in the same VS Code window.

   ```bash
   code -g "/abs/path/one.ts:23" -g "/abs/path/two.ts:98" "/abs/path/three.ts"
   ```

   `-g` accepts `file:line[:column]`. Repeat `-g` for each file that has a line; pass plain paths for files without one. Always prefer absolute paths.

4. **Report** which files were opened (as a short list), and note any that were skipped (not found, or no line available).

## Notes

- `code` reuses the most recent VS Code window by default. To force a new window, the user can ask and you add `-n`; to open a folder as a workspace, use `code <dir>`.
- Don't fabricate line numbers. If a referenced file had no cited line, open it without `-g` rather than inventing one.
- This skill only opens files; it never edits or creates them.
