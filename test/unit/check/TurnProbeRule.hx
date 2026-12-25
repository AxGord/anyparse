package unit.check;

import anyparse.check.Check;
import anyparse.check.RuleBase;
import anyparse.check.RuleCategory;
import anyparse.query.GrammarPlugin;
import anyparse.query.SymbolIndex;

/** A rule that reports nothing and says to `_ran` that its turn came: what a run holds between two rules. */
final class TurnProbeRule extends RuleBase {

	private final _ran: () -> Void;

	public function new(ran: () -> Void) {
		super('turn-probe', 'tells the test when its turn comes', RuleCategory.Docs);
		_ran = ran;
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		_ran();
		return [];
	}

	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return [];
	}

}
