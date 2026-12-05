package unit.check;

import anyparse.check.LintConfig;
import anyparse.check.LintDocuments;
import anyparse.check.Linter;
import anyparse.query.Cli;
import unit.cli.CliFixture;

/**
 * A key a rule's config object names that its check does not read is said once, with the keys it does read nearest
 * first, so a typo or a key borrowed from another rule is not silently ignored. A rule id no check has is said with the
 * ids nearest it.
 */
@:nullSafety(Strict) final class RuleOptionKeysTest extends Test {

	/** The CLI run says the note: the table is handed in from the registry, not from the test. */
	@:pin('control')
	@:killer('M-OPTKEYS-NOT-HANDED')
	public function testATypoKeyIsReportedWithTheKeyItResemblesInTheCliRun(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeDir('ruleoptionkeys', [
			{ name: 'apq.json', source: '{"rules":{"avoid-any":{"excludePath":["x"]}}}' },
			{ name: 'Foo.hx', source: 'class Foo {}\n' }
		]);
		final said: String = CliFixture.captureStderr(() -> Cli.run(['lint', '--no-oracle', '$dir/Foo.hx']));
		CliFixture.removeDir(dir);
		#if nodejs
		Assert.isTrue(said.indexOf('rules "avoid-any" has unknown option "excludePath" — ignored; accepts: excludePaths, ') >= 0, said);
		#else
		Assert.pass('stderr is captured on node only');
		#end
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A nested document's key is attributed to that document, and the ancestor's keys stay quiet. */
	@:pin('control')
	@:killer('M-OPTKEYS-DOCUMENT-ATTRIBUTION')
	public function testANestedDocumentsKeyIsNamedWithItsOwnFile(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeTree('ruleoptionkeysnested', [
			{ name: 'apq.json', source: '{"rules":{"avoid-any":{"excludePaths":["x"]}}}' },
			{ name: 'sub/apq.json', source: '{"rules":{"avoid-dynamic":{"excludeMetas":["y"]}}}' },
			{ name: 'sub/Foo.hx', source: 'class Foo {}\n' }
		]);
		final notes: Array<ConfigNote> = [];
		final config: LintConfig = LintConfig.discover('$dir/sub/Foo.hx', notes, Linter.acceptedOptions());
		CliFixture.removeDir(dir);
		Assert.isTrue(config.enabledFor('naming'), 'the unknown key is ignored, the config still applies');
		Assert.equals(1, notes.length, 'one note: the root document is clean');
		final message: String = notes.length == 1 ? notes[0].message : '';
		Assert.isTrue(message.indexOf('/sub/apq.json: rules "avoid-dynamic" has unknown option "excludeMetas"') >= 0, message);
		Assert.isTrue(message.indexOf('accepts: excludeMeta, ') >= 0, message);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The thread-safety rule's own keys come from the contract: a typo is said by it, every key it reads is quiet. */
	@:pin('control')
	@:killer('M-OPTKEYS-THREAD-SAFETY-DECLARED')
	public function testThreadSafetyDeclaresItsKeysOnTheContract(): Void {
		final said: Array<String> = unknown(
			'{"rules":{"thread-safety":{"sinks":["a"],"closedWorld":true,"repeatBudgetMs":5,"boundedRepeats":[],"shortSink":[]}}}',
			Linter.acceptedOptions()
		);
		Assert.equals(1, said.length, said.join('\n'));
		Assert.isTrue(
			said.length == 1 && said[0].indexOf('has unknown option "shortSink" — ignored; accepts: shortSinks, ') >= 0, said.join('\n')
		);
	}

	/** Every key `avoid-any` and `avoid-dynamic` read is accepted. */
	@:pin('control')
	@:killer('M-OPTKEYS-AVOID-ANY-DECLARED')
	@:killer('M-OPTKEYS-AVOID-DYNAMIC-DECLARED')
	public function testEveryKeyTheAvoidRulesReadIsAccepted(): Void {
		Assert.same(
			[],
			unknown(
				'{"rules":{"avoid-any":{"excludeMeta":[]},"avoid-dynamic":{"excludeMeta":[],"boundaryCalls":[]}}}', Linter.acceptedOptions()
			)
		);
	}

	/** A rule declaring no keys says `accepts: none`. */
	@:pin('control')
	@:killer('M-OPTKEYS-ACCEPTS-NONE')
	public function testARuleWithNoOptionsAcceptsNone(): Void {
		Assert.same(
			['rules "bare" has unknown option "limit" — ignored; accepts: none'],
			unknown('{"rules":{"bare":{"enabled":true,"limit":["x"]}}}', ['bare' => []])
		);
	}

	/** The accepted keys are listed nearest the unknown one first, then in their declared order. */
	@:pin('control')
	@:killer('M-OPTKEYS-NEAREST-FIRST')
	public function testAcceptedKeysComeNearestFirst(): Void {
		Assert.same([
			'rules "r" has unknown option "maxMember" — ignored; accepts: maxMembers, alpha, omega'
		], unknown('{"rules":{"r":{"maxMember":1}}}', ['r' => ['alpha', 'omega', 'maxMembers']]));
	}

	/** An id the table does not hold names no rule: its keys are not judged, the id is said once. */
	@:pin('control')
	@:killer('M-OPTKEYS-UNDECLARED-RULE')
	public function testAnIdTheTableLacksNamesNoRule(): Void {
		Assert.same(['rules "free" names no rule — ignored'], unknown('{"rules":{"free":{"anything":1}}}', ['other' => []]));
	}

	/** The ids nearest the unknown one are named, nearest first. */
	@:pin('control')
	@:killer('M-OPTKEYS-UNKNOWN-RULE-NEAREST')
	public function testAnUnknownIdNamesTheNearestRules(): Void {
		Assert.same(
			['rules "naming-x" names no rule — ignored; nearest: naming'],
			unknown('{"rules":{"naming-x":{"enabled":true}}}', ['naming' => [], 'unrelated-rule' => []])
		);
	}

	/** A mistyped `enabled` / `severity` lands among the options but is a value of the wrong shape, not an unknown key. */
	@:pin('control')
	@:killer('M-OPTKEYS-LIFTED-KEYS')
	public function testAMistypedEnabledOrSeverityIsNotAnUnknownKey(): Void {
		Assert.same([], unknown('{"rules":{"bare":{"enabled":"yes","severity":3}}}', ['bare' => []]));
	}

	/** A `sinkThreshold` at or above the `threshold` it pairs with is said by the loader, naming both keys and the document. */
	@:pin('control')
	@:killer('M-OPTCONSTRAINT-LOST')
	@:killer('M-OPTCONSTRAINT-LIMIT-INCLUSIVE')
	public function testAKeyAtOrAboveItsBoundIsSaidByTheLoader(): Void {
		final said: Array<String> = constraintNotes([{
			name: 'apq.json',
			source: '{"rules":{"hoist-common-import":{"threshold":20,"sinkThreshold":25}}}'
		}], '');
		Assert.same([
			'apq: /apq.json: rules "hoist-common-import": sinkThreshold 25 is not below threshold 20: sinking is off for the statements '
			+ 'it governs\n'
		], said);
		Assert.equals(
			1,
			constraintNotes([{
				name: 'apq.json',
				source: '{"rules":{"hoist-common-import":{"threshold":20,"sinkThreshold":20}}}'
			}], '').length
		);
	}

	/** The std tier's bound is judged only where `stdThreshold` is written, and an unwritten `threshold` is its declared fallback. */
	@:pin('control')
	@:killer('M-OPTCONSTRAINT-FALLBACK-LOST')
	@:killer('M-OPTCONSTRAINT-EVERY-BOUND')
	public function testEveryWrittenBoundIsJudgedAndAnUnwrittenOneFallsBack(): Void {
		final std: Array<String> = constraintNotes([{
			name: 'apq.json',
			source: '{"rules":{"hoist-common-import":{"stdThreshold":20,"sinkThreshold":25}}}'
		}], '');
		Assert.equals(1, std.length, std.join('|'));
		Assert.isTrue(std.length == 1 && std[0].indexOf('sinkThreshold 25 is not below stdThreshold 20: ') >= 0, std.join('|'));
		final fallback: Array<String> = constraintNotes([{
			name: 'apq.json',
			source: '{"rules":{"hoist-common-import":{"sinkThreshold":60}}}'
		}], '');
		Assert.equals(1, fallback.length, fallback.join('|'));
		Assert.isTrue(fallback.length == 1 && fallback[0].indexOf('sinkThreshold 60 is not below threshold 50: ') >= 0, fallback.join('|'));
	}

	/** A key below its bounds, a key alone against no bound, and a bound alone are quiet. */
	@:pin('control')
	@:killer('M-OPTCONSTRAINT-SPURIOUS')
	public function testAKeyBelowItsBoundsOrAloneIsNotSaid(): Void {
		for (options in [
			'"threshold":20,"sinkThreshold":10',
			'"threshold":20',
			'"sinkThreshold":10',
			'"stdThreshold":20,"sinkThreshold":10'
		]) Assert.same([], constraintNotes([{ name: 'apq.json', source: '{"rules":{"hoist-common-import":{$options}}}' }], ''), options);
	}

	/** The pair is judged on the merged chain: the key and its bound in different documents are one config, said under the key's. */
	@:pin('control')
	@:killer('M-OPTCONSTRAINT-PER-DOCUMENT')
	@:killer('M-OPTCONSTRAINT-WRITER')
	public function testTheKeyAndItsBoundInDifferentDocumentsAreJudgedTogether(): Void {
		final bound: String = '{"rules":{"hoist-common-import":{"threshold":20}}}';
		final key: String = '{"rules":{"hoist-common-import":{"sinkThreshold":25}}}';
		final nearKey: Array<String> =
			constraintNotes([{ name: 'apq.json', source: bound }, { name: 'sub/apq.json', source: key }], 'sub/');
		Assert.equals(1, nearKey.length, nearKey.join('|'));
		Assert.isTrue(
			nearKey.length == 1 && nearKey[0].indexOf('apq: /sub/apq.json: rules "hoist-common-import": sinkThreshold 25 ') == 0,
			nearKey.join('|')
		);
		final farKey: Array<String> = constraintNotes([{ name: 'apq.json', source: key }, { name: 'sub/apq.json', source: bound }], 'sub/');
		Assert.equals(1, farKey.length, farKey.join('|'));
		Assert.isTrue(
			farKey.length == 1 && farKey[0].indexOf('apq: /apq.json: rules "hoist-common-import": sinkThreshold 25 ') == 0, farKey.join('|')
		);
		final lowered: Array<String> = constraintNotes([
			{ name: 'apq.json', source: key },
			{ name: 'sub/apq.json', source: '{"rules":{"hoist-common-import":{"threshold":30}}}' }
		], 'sub/');
		Assert.same([], lowered, 'the nearest document sets the bound the key is judged against');
	}

	/** A rule that declares no constraint, and a reader handed no constraint table, say nothing. */
	@:pin('control')
	@:killer('M-OPTCONSTRAINT-TABLE-IGNORED')
	public function testARuleWithoutConstraintsAndAReaderWithoutTheTableSayNothing(): Void {
		Assert.same([], constraintNotes([{ name: 'apq.json', source: '{"rules":{"avoid-any":{"excludeMeta":[]}}}' }], ''));
		final dir: String = CliFixture.writeTree('ruleoptionconstraintsnotable', [
			{ name: 'apq.json', source: '{"rules":{"hoist-common-import":{"threshold":20,"sinkThreshold":25}}}' },
			{ name: 'Foo.hx', source: 'class Foo {}\n' }
		]);
		final notes: Array<ConfigNote> = [];
		Assert.notNull(LintConfig.discover('$dir/Foo.hx', notes, Linter.acceptedOptions()));
		CliFixture.removeDir(dir);
		Assert.equals(0, notes.length);
	}

	/** The CLI run hands the loader the registry's constraints, so the note reaches stderr. */
	@:pin('control')
	@:killer('M-OPTCONSTRAINT-NOT-HANDED')
	public function testTheCliRunSaysABrokenConstraint(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeDir('ruleoptionconstraintscli', [
			{ name: 'apq.json', source: '{"rules":{"hoist-common-import":{"threshold":20,"sinkThreshold":25}}}' },
			{ name: 'Foo.hx', source: 'class Foo {}\n' }
		]);
		final said: String = CliFixture.captureStderr(() -> Cli.run(['lint', '--no-oracle', '$dir/Foo.hx']));
		CliFixture.removeDir(dir);
		#if nodejs
		Assert.isTrue(said.indexOf('sinkThreshold 25 is not below threshold 20: sinking is off for the statements it governs') >= 0, said);
		#else
		Assert.pass('stderr is captured on node only');
		#end
		#else
		Assert.pass('non-sys target');
		#end
	}

	private static function unknown(config: String, accepted: Map<String, Array<String>>): Array<String> {
		final doc: Null<LintDocument> = LintDocuments.parseDocument(config);
		return doc == null ? ['document rejected'] : LintDocuments.unknownOptions(doc, accepted);
	}

	/** The notes `LintConfig.discover` says for the document files over `tree`, read from the directory `from`, the temp dir elided. */
	private static function constraintNotes(tree: Array<{ name: String, source: String }>, from: String): Array<String> {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeTree(
			'ruleoptionconstraints', tree.concat([{ name: '${from}Foo.hx', source: 'class Foo {}\n' }])
		);
		final notes: Array<ConfigNote> = [];
		Assert.notNull(LintConfig.discover('$dir/${from}Foo.hx', notes, Linter.acceptedOptions(), Linter.optionConstraints()));
		CliFixture.removeDir(dir);
		return notes.map(note -> note.message.split(dir).join(''));
		#else
		return [];
		#end
	}

}
