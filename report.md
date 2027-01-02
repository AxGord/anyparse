PREFER-KEYVALUE-LOOP-NEIGHBOUR-READ
branch batch/hxqb-PREFER-KEYVALUE-LOOP-NEIGHBOUR-READ, tip 474ac8ec7, base ac223b9f6, porcelain empty.
Gate: slice-gate PASS in 7551s (waited 1240s). Skipped rows: infra4 and scrub (none configured, declared), workflows (no workflow file changed), frozen (none recorded at --baseline). Nothing waived.

What the line said: the rule reports a loop that also reads xs[i + 1], and its fix declines it.
What is true: the neighbour read was never a gate. The fix re-spells only xs[i] and keeps i. Two other causes withhold the edit:
1. The exact repro over `short`: no singular names the element. The rule's guide makes that report-only with a reason. Unchanged, so that repro STILL prints 0 edits; a guard test now holds the reason beside the same loop over a plural name.
2. A parameter collection, no compiler facts: the loop index had no type in ImplicitSites.typeOf, so `i + 1` counted as a possible toString call and MemberReach assumed some toString changes the array. `flags[i - 1]` was fixed, `flags[i + 1]` was not. This is the defect fixed.

Change: ImplicitSites.rangeIndexType (new, private), called by typeOf when the shared walk has no answer.
- does: type a name bound by a loop over an interval as the integer type, so both arms of prefer-keyvalue-loop fix a loop with a neighbour read over a parameter.
- does NOT: type the index when an indexed member overloads the interval operator (its values may be of any type); the element binder of a container; a name inside a macro quotation; the `$i` form of interpolation (`${i}` is typed); an element read such as `n += src[i]`, so a loop with one is still declined.
The change is in the shared reach analysis, outside the line's touches: every rule that asks MemberReach sees the index typed.

Proof by the real command on a probe project: base 0 edits; slice 2 edits, `for (i => flag in flags) if (flag && flags[i + 1]) return i;`. Over this repo's src and test the two engines fix the same (9 edits in 4 files, 153 of 157 findings declined), so no loop of this repo moves.

Tests: PreferKeyValueLoopNeighbourReadTest (new, red on the base, 2 tests), ImplicitSitesTest +4 (3 control, 1 guard), PreferKeyValueLoopCheckTest +1 (guard). Arms: M-SITES-RANGE-INDEX-UNTYPED, -ANY-ITERABLE, -OVERLOADED, all killed by the gate. Auto-mutants of the two src functions: 14, 11 killed, 3 not compiled, 0 survived. The 65 survivors of the mutation-auto row are all in dev.Battery.impactSuite, dev.CloudResult.collectProbes and dev.SliceGate.suiteOutcome, which this slice does not touch.
One docs/decisions.md line records the refuted premise.

Reuse: LoopBinders.bindingAt and TypeResolver.identBindingFrom are called; the deep walk of NominalTypes also types the index but is an opt-in by its own doc.

Open: the loops with an element read in an addition (lesson REACH-ELEMENT-READ-UNTYPED); behaviour in a run with the compiler oracle was not verified, the one try lost its builds to the memory limit.
