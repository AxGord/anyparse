# GRAMMAR-TSV - worker report, review fix round 2

Branch: batch/hxqb-GRAMMAR-TSV in /home/user/.wt/anyparse/GRAMMAR-TSV, tip fe64943b6, one commit on base d2aeaadd7, porcelain clean.
Gate: `slice-gate: PASS in 3950s (waited 3330s)`, first gate of this round.

## The two items
1. docs/formats.md: the TsvQueryPlugin paragraph names the exception: a last row of one cell that no line end follows is no row once its cell is emptied, so an op that empties it removes the row, exit 0. The first-column sentence now says it is refused where the op would take the tab or the line end. Your case reproduced on the tip with remove-element and replace-node. The commit message made the same claim and is corrected too.
2. This report: the edit-op line below names both exceptions.
The tree differs from 249e600c5 by docs/formats.md only (one line).

## What it does
- `anyparse.grammar.tsv`: generated fast parser, span parser and writer. The round trip is byte-exact EXCEPT that a byte order mark opening the document or a cell is not written back: `apq fmt --write` drops it silently, other edit ops refuse the file as not canonical.
- `TsvQueryPlugin` (`--lang tsv`, `.tsv`): `apq get f.tsv 3.1` = row 3, column 1, both from 0; `--where 1=x` names the rows holding x in column 1.
- An edit op rewrites one cell's text. Adding or removing a row or a column is refused, with TWO exceptions, both exit 0: `remove-element` on a column past the first empties the cell and keeps its tab; and an op that empties a last row of one cell with no line end after it removes that row (a file of one such cell becomes empty).
- The writer refuses a cell holding a tab or a line break.

## Please look
- No test holds the new sentence (item 1); checked by hand only, as the review asked for no test.
- Seen, not changed: `replace-node` with an empty text on the only cell of a row that HAS a line end is refused (exit 1), though an empty row would be valid. The docs do not say it for replace-node.
- The suite row ran NO test this round: 1953 classes were vouched for from earlier passes on this branch and 14 tooling classes are left to post-land. The last runs with tests are of 2026-12-28: 1940 tests on 249e600c5, 0 failures. The arms were apply-checked only (461) or carried over as killed (35).
- Mutants accepted by me: 2, although the gate line says 1. `TsvQueryPlugin#reconParse@ExprStmt:0` and `JsonLayoutWriter#spansLines@GtEq:0`; the second counts as KILLED only because MutantLedgerTest compares the record's hash. Filed as a lesson.
- 5 mutants NOT RUN, all in CodelessGrammarPlugin.metavars.
- Skipped rows: infra4, scrub (none configured here), workflows, decisions, frozen. jvm compiled only; the sibling library was unread in `fmt`.

## Outside the line's `touches`
WriterCodegen, core/Doc, CodelessGrammarPlugin, VerbatimLayout, QueryNode, PackageDocumentCarry, TypePathRegistries, GetCommand, the JSON / Mermaid / shell / Markdown grammar files, README and other docs, arms, mutant records, tests.

## Open items
Byte order mark handling; no header row; no `...` in a pattern; a hand-built AST with an empty middle lineEnd joins two rows; no new trailing-blank test for Markdown or shell.

reuse: This round added no function or type; the list below is unchanged from round 1.
QueryNode.requireSpan: 'where does a node that must stand somewhere stand, or a throw' -> itself; new: JsonProjection, MermaidProjection and TsvProjection each held the check (`spanOf`). The three copies and JsonLayoutWriter's private wrapper are gone; PackageDocumentCarry and TypePathRegistries call it too
CodelessGrammarPlugin: 'what does a grammar with no code notions answer?' -> itself; new: JSON / Mermaid / shell each copied the answers; all three and TSV extend it, and JsonQueryPlugin.refShape starts from super.refShape()
CodelessGrammarPlugin.metavars: 'turn named leaves of a pattern into metavariables' -> Pattern -> new: Pattern takes a tree already marked; this is the walk JSON and Mermaid each held
VerbatimLayout: 'which write options does a layout with no layout decisions use?' -> itself; new: replaces the copies in MarkdownFormat and ShellWordFormat
WriterCodegen.ruleCall: 'is this format free of whitespace, so its writer output is verbatim content?' -> SquashCensus -> new: a developer census, not a codegen question; it calls the existing D.verbatim
TsvDocument / TsvRow / TsvCell / TsvNextCell / TsvCellText / TsvLineEnd / TsvFormat, TsvParser / TsvSpanParser / TsvWriter / TsvQueryWalker: 'project a table document into rows and cells' -> devkit Table -> new: that prints aligned columns; these are the grammar and its generated classes
TsvProjection, TsvQueryPlugin: same question -> new: the grammar's tree and plugin; DataPath, RecordTree, StructuralMerge and DataDelta are called unchanged through RefShape
TsvText (decode, encode, holdsSeparator): 'does a text hold a separator that the format cannot escape?' -> JsonFormat -> new: JSON escapes, plain TSV refuses
