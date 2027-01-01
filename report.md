BLOCKED at 08d846f24
DECISION NEEDED: the sweep cannot pass this gate inside this slice. The line says 'census first, then the sweep'; the sweep re-spells 482 lambdas in 295 files, and the gate then mutates every function it touched.
Last gate (d8943c48e, base e75fb25ff): all rows passed or skipped except two.
mutation-auto FAILED: 1233 mutants, 880 killed, 243 survived, 8 unchecked. 212 of those 251 are in 84 members of 74 types that the sweep only re-spelled; 39 were in the rule's own code.
reach FAILED: 12 changed functions no test, arm or pinned caller reaches, all of them re-spelled by the sweep.
DONE after that gate, not gated: the 39 own ones are answered by new tests, two dropped redundant conditions, one new arm and 7 mutant-accept records. Targeted tests and lint-new passed.
OPTION A (recommended): take the sweep out of this commit (git checkout main -- on the files listed in <logs>/swept.txt plus src/anyparse/check/common/docs, then put back the arms the sweep re-aimed), gate the rule alone, and make the sweep its own line. Before the sweep ran, lint-new showed no prefer-bind finding as new, so the lint row should allow it; infra4 on the owner's machine will read about +480 Info on the base tree until the sweep lands.
OPTION B: keep the sweep here and write tests or acceptances for 84 members unrelated to the rule, over several gates of 5 h or more on this machine.
