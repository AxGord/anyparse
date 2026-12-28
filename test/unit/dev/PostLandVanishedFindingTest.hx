package unit.dev;

import dev.GateLint.LintMove;
import dev.LintScope;
import dev.PostLand;
import devkit.Summary.Outcome;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
 * The whole lint after a land against the report the land carried: findings that only went away leave the run green and are named in
 * a record that outlives its log, and one that appeared is red whatever went away beside it.
 */
@:nullSafety(Strict) final class PostLandVanishedFindingTest extends Test {

	private static final SHA: String = 'abc1234';
	private static final GONE: String = '- a.hx  prefer-final-typedef-fields  gone';
	private static final NEW: String = '+ b.hx  doc-length  new';

	@:pin('control')
	@:killer('M-LINTSCOPE-BACKSTOP-REFUSES-VANISHED')
	@:killer('M-POSTLAND-GREEN-KEEPS-CARRIED-SNAPSHOT')
	public function testFindingsThatOnlyWentAwayAreGreenAndTheTruthReplacesTheSnapshot(): Void {
		TempDir.with(dir -> {
			final verdict: Outcome = wholeLint(dir, 0, [GONE]);
			Assert.isTrue(verdict.match(Passed), 'got $verdict');
			Assert.equals('[]', File.getContent(snapshot(dir)).trim());
		});
	}

	@:pin('control')
	@:killer('M-POSTLAND-VANISHED-UNSAID')
	@:killer('M-POSTLAND-VANISHED-UNKEPT')
	@:killer('M-POSTLAND-VANISHED-CAPPED')
	public function testAFindingThatWentAwayIsNamedInTheLogAndInARecordAGreenRunKeeps(): Void {
		TempDir.with(dir -> {
			final said: Array<String> = [];
			final verdict: Outcome = wholeLint(dir, 0, [GONE], said.push);
			PostLand.settle(dir.path, SHA, verdict);
			Assert.stringContains(GONE, said.join('\n'));
			final record: String = dir.file('post-land/$SHA.vanished');
			Assert.stringContains(GONE, FileSystem.exists(record) ? File.getContent(record) : 'no record');
			Assert.isNull(PostLand.refusal(dir.path));
			Assert.same(['post-land: no record'], PostLand.statusLines(dir.path));
		});
	}

	@:pin('control')
	@:killer('M-LINTSCOPE-BACKSTOP-NAMES-ONE-END')
	@:killer('M-POSTLAND-COMPARE-NEVER-REFUSES')
	public function testAFindingThatAppearedIsRedAndNamesWhatWentAwayToo(): Void {
		TempDir.with(dir -> switch wholeLint(dir, 6, [NEW, NEW, NEW, NEW, NEW, NEW, GONE]) {
			case Failed(why):
				Assert.stringContains(NEW, why);
				Assert.stringContains(GONE, why);
			case verdict: Assert.fail('got $verdict');
		});
	}

	@:pin('control')
	@:killer('M-LINTSCOPE-BACKSTOP-REFUSES-VANISHED')
	@:killer('M-LINTSCOPE-VANISHED-BESIDE-NEW')
	public function testOnlyAMoveWithNothingNewIsVanished(): Void {
		final gone: LintMove = {
			added: 0,
			removed: 2,
			first: '',
			rows: [GONE, GONE]
		};
		Assert.isNull(LintScope.backstop(gone));
		Assert.stringContains('$GONE\n  $GONE', LintScope.vanished(gone) ?? '');
		Assert.isNull(LintScope.vanished({
			added: 1,
			removed: 1,
			first: NEW,
			rows: [NEW, GONE]
		}));
		Assert.isNull(LintScope.vanished({
			added: 0,
			removed: 0,
			first: '',
			rows: []
		}));
	}

	/** A rule gone blind is met by the whole lint of its own land, so no vanished finding of a carried report hides it. */
	@:pin('control')
	@:killer('M-LINTSCOPE-LINT-INPUT-IS-SCOPED')
	public function testALandThatChangesARuleCarriesNothing(): Void {
		Assert.isNull(LintScope.ofChange(['src/anyparse/check/common/imports/HoistCommonImport.hx'], _ -> [], _ -> []));
	}

	/** Three rows from each end, each once: a short move is named whole and a long one loses only its middle. */
	@:pin('control')
	@:killer('M-LINTSCOPE-BACKSTOP-NAMES-ONE-END')
	public function testARefusalNamesThreeRowsFromEachEndAndEachOnce(): Void {
		final named: Int -> Null<String> = count -> LintScope.backstop({
			added: count,
			removed: 0,
			first: '+ 0',
			rows: [ for (i in 0...count) '+ $i' ]
		});
		Assert.isTrue(named(2)?.endsWith(' — + 0; + 1') ?? false, named(2));
		Assert.isTrue(named(6)?.endsWith(' — + 0; + 1; + 2; + 3; + 4; + 5') ?? false, named(6));
		Assert.isTrue(named(8)?.endsWith(' — + 0; + 1; + 2; + 5; + 6; + 7') ?? false, named(8));
	}

	/**
	 * The verdict of a whole lint that prints an empty report where the
	 * land recorded another, `rows` being what `lint-diff` says of them once it is asked for every row.
	 */
	private static function wholeLint(dir: TempDir, added: Int, rows: Array<String>, ?note: String -> Void): Outcome {
		final headline: String = 'lint-diff: $added added / ${rows.length - added} removed';
		final printed: String = [headline].concat(rows.map(row -> '  $row')).join('\n');
		File.saveContent(snapshot(dir), '[{"file":"a.hx","rule":"r","severity":"info","message":"m"}]');
		final script: String = [
			'case "$$*" in',
			'  lint-diff*"--limit -1") echo \'$printed\'; exit 1;;',
			'  lint-diff*) echo "$headline"; exit 1;;',
			'  *) echo "[]";;',
			'esac'
		].join('\n');
		return PostLand.wholeLint('/nonexistent', SHA, dir.path, PostLandLintVerdictTest.tree(dir, script), Unpooled, note);
	}

	private static function snapshot(dir: TempDir): String {
		return Path.join([dir.path, '$SHA-${LintScope.snapshotName()}']);
	}

}
