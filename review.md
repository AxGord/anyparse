session 14141674
Verdict: MERGE (tip d73d90a47, base 10936ab9e, round 3)

Fix list of round 2, item 1: done. CommentWidth.fencedLines and inFences read the fences from `MarkdownSpanParser`; the toggles and the FENCE constant are gone.

The choice of (a): right under principles item 9. The grammar exists and gives the fence spans, and (b) would have been an exception, which item 9 says no brief can grant. My round 2 text offered (b) and should not have. No parent ruling stands on it, so three things are for the owner's look:
- LexicalRegionsSeamTest's allow-list gains check/common/docs/CommentWidth.hx, a module of `check/common` that names the Markdown grammar. I agree with the reason given there: the text of a comment is Markdown whatever language holds it. It names no grammar of the linted file.
- Findings move against the base on fences the line does not name: ```haxe closes no open sample; `~~~` fences, longer fences and ones indented by up to three spaces are seen; an inline span in three backticks at the start of a line opens none. Each but the exact three-space limit has a test. This is the grammar's reading, asked for by my own item.
- A marked fence nothing closes refuses the line comments below it to the end of the unit; the block's own prose below it is broken.

Axes
1. Correctness: comment-width over src, test and tools prints the same output on base and tip, 2 findings each. The scratch fixtures of rounds 1 and 2, rerun, give the round 2 answers. Nine new ones are right: a fence on the opener's line, a closer with text after it, an indented fence, a fence under a list item, a deep plain block, a fence in line comments around code, a closer on the block's last line, a heading and a table row holding backticks, a run of line comments. A second run over the nine changed no file. A comment of 20000 lines is linted in about half a second.
2. Reuse: the Markdown grammar is called, not copied; inFences only maps its spans to lines. The other reuse lines stand as in round 1.
3. Tests: the five fence arms are recorded killed; fencedLines 7 of 7 mutants killed, inFences 5 killed and 2 not compiled; the 12 accepted mutants are those read in round 1.
4. Waivers: none in the table.
5. Prose: fine; no decisions line.
6. Design: judged fencedLines, inFences, collectUnit, CommentLine, commentLine, the tests this round adds or changes, and the allow-list hunk. No item.
7. Report: does / does NOT is there, the moved findings are named, and the partial suite row is explained.

Readings
parity: 0 of 146 invocations differ
kit comments: 0 of 138 invocations deviate, 0 known-defect row(s) moved
kit lint-fix: 0 of 170 invocations deviate, 0 known-defect row(s) moved
kit cli: 0 of 532 invocations deviate, 0 known-defect row(s) moved
gate (read, not run): PASS in 3423s. Its suite row ran 30 tests; the worker's account is that the other classes passed at the gate before, on febe007a7, and that one test line changed since. I did not check that against the logs.
probe-additions.prev.json: its one row still gets the right answer, so it is not copied on.

pre-existing: `comment-rewrite` with a replacement holding a newline, inside a `//` line of a block (lesson repeated below).

follow-up: HAND-SCANNER-LINE-TOGGLE: hand-source-scanner is silent on a state toggled over the lines of a text.

Not verified: the sibling library (not on this machine), neither its six lines nor the new fence reading there; the whole suite, the corpus and the jvm run (the gate's rows are the reading).

<!-- verdict MERGE -->
<!-- reviewed-tip d73d90a47b6563a53981bce624b9b87c92560d71 -->
