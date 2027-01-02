session 2edb6012

Verdict: MERGE (round 2, tip 260588310acfecf9f753b0990a1686d4844ff47c, base ac223b9f65e1ddac2b2c07e691f181dd403d6fea; the fix diff 766205b97..260588310 was read, the unchanged slice was not read again).

The four items of round 1 (session 523af3a6):
1. Done. HaxeRefShape.OPTIONAL_FIELD_META is the one constant; HaxeRefShape.shape, HxTypeSyntax.field and HaxeDeclarationNodes.asDeclaration read it, and `apq mentions OPTIONAL_META` finds nothing in src and test. M-TYPE-SYNTAX-OPTIONAL-META is aimed at the new text and KILLED in arms.log.
2. Done. testAFieldAWrittenStructureInheritsIsSilent pins `extended.b` (M-PAC-ANY-RECEIVER, KILLED) and `extended.acc` is a positive receiver of testAStructureFieldIsOfItsWrittenType.
3. Done. The guide says a field the structure itself writes and lists the inherited one as silent; my probe review-probe/ext answers exactly that.
4. Done. The report names the limit and the two earlier owners of the constant.

Axes:
1. Correctness: holds. review-probe/edge on this tip: 9 edits as in round 1, the fixed program compiles and prints the same output. The one change beside the list, `inline` dropped from HaxeRefShape.NO_USING_META, has a single reader in shape() and changes no value. Carried from round 1, measured on 766205b97 and not repeated: the safe fixes of the nine affected rules, without the oracle, on the 45 files with new findings left apq-js, dev and test-js typechecking. The 57 new findings were not judged one by one, and the 4 of prefer-map and prefer-exists were not checked.
2. Reuse: the duplicate is gone; the reuse section names its owners.
3. Tests: gate suite 27240 tests, 0F/0E; arms 26 killed, 0 survived. mutation-auto: 0 survivors in every member of the slice; the 65 are in dev.Battery.impactSuite, dev.CloudResult.collectProbes and dev.SliceGate.suiteOutcome, which the slice does not touch, and why the gate mutates them I did not find out. The mutant deleting `table.optionalFieldMetaName = ...` counts as killed by a hang only, as the report says. By reading, the existing NominalTypesTest fixture with `@:optional var c: Float` and AnonShortFieldsCheckTest cover that seam; I did not run the mutant.
4. Waivers: none.
5. Prose: no measurements in comments; no decisions lines.
6. Design: judged HxTypeSyntax.field, HaxeDeclarationNodes.asDeclaration, the HaxeRefShape constant and the changed test members. Nothing found.
7. Report: carries what the rule does and does NOT report, each limit pinned and in the guide.

Readings: `probe: 0 of 170 invocations deviate, 0 known-defect row(s) moved` (lint-fix kit, --compile). Parity not run: the slice touches no command. Gate: slice-gate PASS in 5720s. Not run on this machine: infra4, scrub, frozen, the sibling library half of fmt, the jvm round trip and lint, and 46 tooling classes left to post-land.

pre-existing: none.
follow-up: STRUCTURE-IN-PLACE-INHERITED-FIELD (already filed by round 1): the shared receiver typing answers nothing for a field a structure written in place takes from `> Base`, while the same structure behind a typedef answers it.

<!-- verdict MERGE -->
<!-- reviewed-tip 260588310acfecf9f753b0990a1686d4844ff47c -->
