package unit.check;

import anyparse.check.Linter;
import anyparse.check.RuleIndex;
import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueParser;
import anyparse.grammar.json.JValueTools;
import anyparse.util.Compare;

/**
 * The rule listing a tool reads to learn which rules answer differently on a narrower report scope: the rules that
 * do are marked, and the ones a scoped land must carry from the base are named by it.
 */
class ScopeDependentListingTest extends Test {

	@:pin('control')
	@:killer('M-RULE-INDEX-JSON-DROPS-SCOPE-DEPENDENT')
	public function testTheListingNamesTheScopeDependentRules(): Void {
		final marked: Array<String> = markedIds('scopeDependent');
		marked.sort(Compare.compareString);
		// the whole set, as a mark takes a rule's findings on a re-linted file out of a scoped land's compare
		Assert.same([
			'anon-type-dup',
			'duplicate-code',
			'duplicate-code-renamed',
			'hoist-common-import',
			'thread-safety'
		], marked);
	}

	@:pin('control')
	@:killer('M-RULE-INDEX-JSON-DROPS-AMBIENT-GOVERNED')
	public function testTheListingNamesTheAmbientGovernedRules(): Void {
		Assert.same(['hoist-common-import'], markedIds('ambientGoverned'));
	}

	/** The ids of the listed rules whose record holds `field` true. */
	private static function markedIds(field: String): Array<String> {
		final records: Array<JValue> = switch JValueParser.parse(RuleIndex.json(Linter.builtins())) {
			case JArray(items): items;
			case _: [];
		}
		return [
			for (record in records) if (JValueTools.isTrue(JValueTools.field(record, field))) JValueTools.stringAt(record, 'id') ?? ''
		];
	}

}
