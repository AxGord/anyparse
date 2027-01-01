STMT-COND-TRAIL-COMMENT-DROPPED, fix round 1: branch batch/hxqb-STMT-COND-TRAIL-COMMENT-DROPPED, tip d7a494924ebea11b95079bf87ae1065828548a1b, base ac223b9f6 (main moved, the gate synced), porcelain empty.
Gate: slice-gate PASS. Arms 6 killed of 6 (2 more not run: killed at the last gate, untouched since); suite 26990 tests, 0F 0E; corpus passed, same totals; fmt 0 moved; lint 0 new; reach 0 unreached; kits 1085 invocations passed. Skipped: infra4, scrub (none configured, declared), workflows, decisions, frozen.

Fix list
1. Done. WriterLoweringSupport.regionMarkerBreakExpr gives a region branch of comments alone a plain hardline before its marker. Exact-text tests: #if before #else (one-line and multi-line comment), #if before #elseif, #elseif before #else, #if before #end; killer M-COMMENT-ONLY-BRANCH-BREAK-OFF.
2. Done by the same break; the Renderer is untouched. Exact-text tests under alignedDecrease and fixedZero for #if before #else, #if before #elseif and #elseif before #else, plus a statement #else of a comment alone before #end under alignedDecrease.
3. Done. testCallIfKeepsATrailingComment and testCallElseifKeepsATrailingComment, killer M-SEP-STAR-BRANCH-TRAIL-OFF. The message's claim about tests is now true.
4. Done. Kit rows condtrail/blkElse.hx and condtrail/callIf.hx in test/probes/comments; both deviate on the base engine.

PLEASE LOOK: I CHANGED AN EXISTING TEST'S EXPECTATION. HxCondCommentDirectiveSeamTest.testMemberEmptyArmBlockCommentStaysGlued pinned the member form `/* only */#end`; its stated reason was that the glue is legal. Items 1 and 2 ask for the writer fix, and the review says it should reach the member region, so the two conflict. The test is now testMemberEmptyArmBlockCommentKeepsEndOnOwnLine, a control pin that expects the source layout. That class's doc is updated where it described the glue and the losses this slice ends. The commit message names the change.

Does: every region branch (statement, member, declaration, list, parameter, modifier) that holds only comments puts the next marker on its own line. An inline `#if php /* s */ #else y(); #end` is therefore broken over lines too; the base already broke the statement form.
Does NOT do: a block comment after code on the same line keeps its glue (pinned by an older test); a value region (HxConditionalExpr) still writes `/* a */#else`, since its Star is not a branch body; a blank line between the closing comment and the marker is still dropped.

Mechanism: one cause for items 1 and 2, as the reviewer read it. A branch of comments alone had no pad, and the optional hardline is not a fresh line for the marker policies.
Open: nothing of the line or the list. The follow-up STAR-NOSEP-LOOP-EXIT-ARM-PARAM is not taken. Four defects seen and not owned are in lessons, two of them losses; the earlier record COND-COMMENT-ONLY-BRANCH-GLUED-TO-END is withdrawn, fixed here.

reuse: ParseDispatchLowering.starBranchExitArm: how does a try-parse trivia Star outside nestBody leave its loop -> new: no owner hit answers it; it replaces two inline copies beside starNestExitArm. StarFieldLowering.sepStarExitArm: which exit arm does the separator loop take -> new: a selector that calls the two arms. WriterLoweringSupport.regionMarkerBreakExpr: which break do a body's closing comments owe the marker after them -> new: owner's top hits are RegionMarkerGaps (counts blank lines, decides no break), HeadCommentIntoBody and CommentMentions; it replaces the two inline copies of the line-comment test in triviaTryparseWrapDispatchExpr and stands beside regionTrailDocsExpr.
