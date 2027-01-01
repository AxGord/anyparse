FMT-COND-HERITAGE-LAYOUT, branch batch/hxqb-FMT-COND-HERITAGE-LAYOUT, fix round 2, tip ca3dcf11adc3b19166b7f5662659c7260cdb43df, base 10936ab9e. Porcelain: clean.
Gate: slice-gate: PASS in 3484s (waited 1630s), no --allow. Against the reviewed tip 3a9cd276c the tree differs in docs/guide/formatting.md only (one paragraph); the commit message names switch cases too.

Fix list
1. [docs] Done, slightly narrower than asked. The guide says a list with a comment breaks when a region has several branches or its one branch takes several lines at any width: a comment before a clause, a member `#if` region on lines of its own, or a type its wrap rules always break. A type that breaks only because the line is too long does not count. The third case is from a probe: three long fields leave the clauses on the head's line, as the review says, but five short fields, which the wrap rules put one per line at any width, break the list.
2. [report] Done, in the next section.

Empty `#if` branch before an `#elseif` (round 1, item 1)
The blank line between them is gone in every region that had it: heritage lists, modifiers, metadata, abstract clauses, structure members, members, top-level declarations and switch cases. A blank line the source had there goes too. HxCondElseifChainBlankTest.testAnEmptyFirstBranchTakesNoBlankLineBeforeElseif covers all of these but heritage lists, which testAnEmptyBranchIsABranch covers, and switch cases, which NO test covers; those were probed by hand with the engine before and after.

The slice as a whole
- An extends / implements list holding a whole `#if` region is laid out by its branches and the header's width, never by the source's line breaks. One branch and the header fits: one line. A second branch, or a header that does not fit: the name alone, then every branch, the `#end` of a region of several branches and every other clause on a line of its own, one level in. No config key: the corpus did not move (671 pass / 231 fail).
- One space, not two, before `#elseif` and `#else` after an `#elseif` body in every inline region, in both writers.
- One existing expectation changed in the first round: HxCondCommentDirectiveSeamTest.testHeritageArmTrailingCommentUnchanged.

Read the table with these in mind
- suite ran 75 of 2054 classes this time (1002 tests); the whole suite (26977 tests) passed in the gate of 3a9cd276c, whose code is the same. arms is skipped: all 132 were killed earlier, untouched since.
- mutation-auto: 65 survivors, all in dev.Battery.impactSuite, dev.SliceGate.suiteOutcome and dev.CloudResult.collectProbes, which this diff does not touch.
- fmt: 0 files moved here; the sibling library is not on this machine. frozen and scrub skipped.

Does NOT do
- A list with a block comment between its clauses and no region that breaks at any width keeps its clauses on the head's line however long the header.
- A line comment after a clause still makes fmt refuse the file, as on main, unless a region of the list breaks and a clause follows the comment (lesson FMT-HERITAGE-LINE-COMMENT-REFUSED).
- Nested: `#if a #if b extends B #else extends C #end #end` prints `#end #end` on one line, its markers at the level of the outer ones.
- The plain writer keeps a heritage region on one line.
- Left as they were, as the line asks: a long list with no `#if` (double indent) and a conditional in the type slot (source break kept).
- Module-level declaration regions still have the double space (lesson FMT-COND-DECL-ELSEIF-DOUBLE-SPACE).

reuse: ClauseWrap.aroundRegions: how does a clause list after a declaration head wrap -> ClauseWrap (extended in place)
RegionBranches: where does a body of a region laid out by its branches open, join its elements and close -> new: RegionMarkerGaps counts blank lines beside markers, it does not choose the pad
WriterStarEmitLowering.ownPadExpr: does this padded Star end with a pad of its own -> new: the other owner hits (TriviaTailRehome, WriterMetaLineEndLowering) place comments and metadata; it replaces the two spellings that stood in starPadTrailing and elemSelfTrailsExpr
WriterStarEmitLowering.elemSelfTrailsExpr: the same question for an element of a run -> ownPadExpr, called
WriterStarEmitLowering.padsBothSides: does a Star stand between two markers -> new: regionPadSlotExpr picks a pad, it does not classify the Star
WriterStarEmitLowering.closingBody, starElemRef: which padded Star closes a struct rule, which rule a Star repeats -> new: shape reads shared by elemSelfTrailsExpr and RegionBranches
TryparseStarPlan.regionBranches: a flag reader beside its siblings; TryparseStarPlan.blockSepText: moved from TriviaTryparseLowering
forced break inside a region -> DocMeasure.hasForcedBreak, called by ClauseWrap and by the comment arm; is the clause a region -> HxAstPredLowering.elementIsConditionalEnumField, called for HxHeritageClause
