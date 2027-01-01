BLOCKED at ac223b9f6
PREMISE DOES NOT HOLD: already fixed on main by 9e26c3f79 (CALLBACK-OUT-PARAM-FORWARD-FOLD, the landing that found it), an ancestor of this line's base ac223b9f6.
CallbackOutParam.plansOf filters the plan's setters to the folded slots: `final mine = (setters[site.call] ?? []).filter(s -> slots.exists(o -> o.slot == s.slot.slot))`; forwardOf plans through the same function.
Pinned by CallbackOutParamCheckTest.testASetterOfACallbackTheFunctionKeepsStaysAtTheCall and testAForwarderCallerKeepsTheSetterOfACallbackTheForwarderDoesNotHandOn (killer M-COP-UNFOLDED-SETTER-KEPT); read, not run here.
Repro on main's engine (`lint src --rule callback-out-param --fix`, oracle configured) for an escaping, a streaming and an options-field slot: the `later` setter stays at the call, only `counted` is read from the record, 2 files applied, 0 reverted, program output identical before and after.
Done: no code written, tree clean at ac223b9f6. Left: close the queue line as already done by 9e26c3f79.
