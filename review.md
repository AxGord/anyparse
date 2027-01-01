session a939c900

Verdict: FIXES (round 2, tip 3a9cd276c566b6f6402fe2f1da76f95f65a2b76b). Two text corrections only, no code item: both are tagged, so the list needs no further review when the fix changes only prose. The code of the slice is good to land.

Fix list

1. [docs] docs/guide/formatting.md, section `An #if region among extends and implements`, last paragraph: `once a region of the list breaks between its branches or inside one` is too wide. With a comment in the list, a one-branch region whose type wraps only for its width does not break the list: `class N extends A /* t */ #if a implements Q<{ three long fields }> #end implements Z {}` keeps its head line while the fields stand one per line (the base prints the same). A comment or a member `#if` region inside the branch does break the list. Say that a type that only wraps for its width does not count.
2. [report] report.md, fix list item 1: the list of regions whose blank line before `#elseif` after an empty `#if` branch is gone leaves out a region of switch cases, which changed too. Add it, and say that the new test does not cover that one.

The first round's list
1. Done. Eight spellings of an empty branch in a heritage list print no blank line and need one write. The fix is in the shared answer (ownPadExpr), so other regions change too: see axis 1.
2. Done. A block or line comment before a region of several branches, before the first clause, and after the region's `#end`: every marker and clause on its own line. A one-branch region on one line with a comment prints as the base does.
3. Done, pinned in both spellings. 4. Done. 5. Done. 6. Done, and its new text is item 1 above. 7. Done.

Axes
1. Correctness: the fix diff was probed with 1080 generated files (15 hosts, 9 shapes with an empty or a comment-only branch, 2 spellings, 4 configs), base 10936ab9e beside the tip. 352 files differ, and every difference is in blank lines only; the ones I opened lose the extra blank line between an empty `#if` branch and its `#elseif`. Hosts that differ: declarations, metadata before a declaration, members, modifiers on one line and on several, member metadata, abstract clauses, structure members, switch cases. Hosts that do not: statements, parameters, arrays, call arguments, object literals, function bodies. 80 files fail to format on both engines. Files that need more than one write: 154 on the base, 16 on the tip, none of them new. The queue line names the double space, not this blank line; I do not ask to restore it, since it was written by the writer itself and made the output depend on a second write.
2. Reuse: ownPadExpr replaces two spellings of one question; padsBothSides is shared by it and closingBody. Nothing re-derived.
3. Tests: the three new arms are KILLED in arms.log. The arms row is `skipped` in the last table (`132 arms killed at the last gate, untouched since`); arms-killed.txt names all three.
4. Waivers: none.
5. Prose: comments carry no measurements; item 1.
6. Design, read in the fix diff: ownPadExpr, padsBothSides, starPadTrailing, elemSelfTrailsExpr, closingBody, the comment arm of triviaTryparseHeritageExpr, the three new tests. No shape of principles item 10.
7. Report: item 2. The line-comment claim holds: fmt accepts the file when a region breaks and a clause follows the comment, and refuses it otherwise, as the base does. The withdrawn lesson's repro now needs one write.

pre-existing (same on the base): two empty or filled `#elseif` branches of top-level declarations still get a blank line between them and need two or three writes; with `conditionalsEmptyLines.beforeElse: 1` an empty `#elseif` branch of members is followed by two blank lines. Filed as a lesson.

Readings: gate PASS, corpus 671 pass / 231 fail, kits 7 kit(s) and 1083 invocations passed (gate rows, not run again by me). Parity not run: the diff touches no command.
Unverified: files of the sibling library (not on this machine).

<!-- verdict FIXES -->
<!-- reviewed-tip 3a9cd276c566b6f6402fe2f1da76f95f65a2b76b -->
