Slice COMMENT-WIDTH-LINE-COMMENT-IN-BLOCK, fix round 2
Branch batch/hxqb-COMMENT-WIDTH-LINE-COMMENT-IN-BLOCK, tip d73d90a47b6563a53981bce624b9b87c92560d71, base 10936ab9e (synced from 8cb7fb4ee), porcelain empty, not pushed.
Gate: slice-gate PASS in 3423s, second gate of this round. The first (febe007a7) failed on mutation-auto alone: one survivor, fencedLines Ternary:0, because a fixture of mine did not tell the two readings apart. One test line changed since.
The suite row of the passing gate shows 30 tests, not the whole suite, though its text says so: it kept the classes the first gate passed (27250 tests, 0 failures, on febe007a7) and ran what the change since reached. The reach recording of mutation-auto ran every class on the final tree, passed.
mutation-auto: 0 survivors in this slice's members, 12 accepted. Its other 65 are in dev.Battery.impactSuite, dev.CloudResult.collectProbes and dev.SliceGate.suiteOutcome, not this diff, and do not fail the row.
Skipped: infra4, scrub (none configured), frozen (none recorded), workflows and decisions (untouched). jvm compiled only. No --allow.

Fix list, item 1: done, with reading (a), the grammar's.
NOT RULED BY THE PARENT: the item left (a) or (b) to the parent and no answer reached me. I took (a) because principles item 9 says a brief cannot grant an exception to it, and (b) is one.
Shape as the review gives it: fencedLines parses the unit's text with the gutter off and the markers left in, then the text behind the markers of the line comments outside those samples; a line is fenced when either reading has it in a Fence or LongFence span. inFences maps the spans to lines. The toggles and the FENCE constant are gone. CommentLine.marked became `mark`, the marker itself.

What moves against the base, each with a test:
- a line such as ```haxe closes no open sample;
- ~~~ fences, fences of four and more characters, and one indented by two spaces are seen (the grammar allows up to three);
- a line that starts with an inline code span in three backticks opens no sample.
On this repository's src, test and tools the findings equal the base engine's (empty diff, 2 findings).
Against the last tip: a marked fence nothing closes refuses the LINE COMMENTS below it, to the end of the unit, also past a sample of the block's own; the block's own prose below it is broken again. Before, it refused everything up to the block's next own fence.

PLEASE CONFIRM: LexicalRegionsSeamTest lists the modules of query, check and format that may name a grammar, and was red on the new import. I added check/common/docs/CommentWidth.hx with its reason: the text of a comment is Markdown whatever language holds it.

Does (whole slice): a line of a block comment that is a line comment itself is broken behind its own indent, the gutter, the marker and one space if it has one. Code, table row, directive, hand-written indentation and a fence are recognised behind the marker. comment-rewrite breaks such lines the same way.
Does NOT:
- touch `call(); //long text` inside a block: refused as `code, not prose` (tested).
- break a line with no room at its indent, or `//  text` with two spaces after the marker: refused with the existing reasons (tested).
- change a RUN of line comments: `// // text` still loses the inner marker (lesson).
Arms: FENCE-BLIND, NESTED-FENCE-BLIND and FENCE-KIND-BLIND re-aimed, MARKED-FENCE-KEPT became MARKED-FENCE-SPREADS, LONG-FENCE-BLIND is new; all killed. The accepted mutant of the lex-saving test is gone with that test: the reading now runs only for a unit with an over-wide line.
Open: the sibling library was not run (not on this machine), neither its six lines nor the effect of the new fence reading there.

reuse: CommentWidth.inFences: which lines of a text lie in a fenced block of its Markdown document? -> MdBlock / MdDocument (top hits), called through MarkdownSpanParser.parse; inFences only maps the Fence and LongFence spans to line indices
CommentWidth.fencedLines: which body lines of a comment unit lie in a fenced sample? -> the same grammar through inFences, over SourceComments.commentLine
SourceComments.commentLine / commentFrame / CommentLine / CommentFrame: where the text of a comment line begins and what a line broken off it starts with -> commentLine is itself the top hit; CommentLine.marked became CommentLine.mark
LexicalRegions.lineCommentMark / opensLineComment: is this text a line comment, and where do its words begin -> lineCommentMark is itself the hit
