package unit.dev;

import unit.cli.CliFixture;

/** What a generated mutant's red run proves where the same fixtures are red without the mutant. */
@:nullSafety(Strict) final class MutationSlotRedWithoutTest extends Test {

	/** One more test of the cheap class, for a class red both by itself and for its mutant. */
	private static final OTHER: String = 'unit.a.CheapTest.testOther';

	/** A fixture red with no mutant says nothing about one, so the mutant it alone is red for is a survivor. */
	@:pin('control')
	@:killer('M-SLOT-KNOWN-RED-COUNTED')
	public function testAFixtureRedWithoutTheMutantIsNoKill(): Void {
		TempDir.with(dir -> Assert.equals('SURVIVED', MutantTrack.track(dir, { red: [], redBase: [MutantTrack.CHEAP] })));
	}

	/** A fixture red for the mutant alone kills it, though another of its class is red by itself. */
	@:pin('control')
	@:killer('M-VERDICT-KNOWN-TAKES-ALL')
	public function testAFixtureRedForTheMutantKillsItBesideAKnownRedOne(): Void {
		TempDir.with(dir -> {
			Assert.equals(
				'KILLED', MutantTrack.track(dir, { red: [OTHER], redBase: [MutantTrack.CHEAP], killers: '${MutantTrack.CHEAP},$OTHER' })
			);
			Assert.equals('1 tests failed / 2 assertions: $OTHER', MutantTrack.detail(dir));
		});
	}

	/** The whole run is asked for every fixture red without the mutant, past the first one. */
	@:pin('control')
	@:killer('M-SLOT-WITHOUT-ENDS-EARLY')
	public function testEveryFixtureRedWithoutTheMutantIsLeftOut(): Void {
		TempDir.with(dir -> {
			Assert.equals('SURVIVED', MutantTrack.track(dir, { red: [], redBase: [MutantTrack.COSTLY, MutantTrack.CHEAP] }));
			Assert.same([MutantTrack.COSTLY, MutantTrack.CHEAP], MutantTrack.runs(dir, 'base').pop());
		});
	}

	/** Each red slice of the filter is asked for by itself, and a green one is not. */
	@:pin('control')
	@:killer('M-SLOT-SLICES-UNASKED')
	public function testASliceRedWithoutTheMutantIsNoKill(): Void {
		TempDir.with(dir -> {
			final red: String = '${MutantTrack.CHEAP_CLASS}#1/2';
			Assert.equals('SURVIVED', MutantTrack.track(dir, { red: [], redBase: [red] }));
			Assert.equals('0 tests failed / 4 assertions (red without the mutant too: $red)', MutantTrack.detail(dir));
			Assert.same([[red, 'unit.b.CostlyTest#1/2']], MutantTrack.runs(dir, 'base'));
		});
	}

	/** What one slice is red in by itself does not hide what another is red in for the mutant. */
	@:pin('control')
	@:killer('M-VERDICT-KNOWN-TAKES-ALL')
	public function testASliceRedForTheMutantKillsItBesideAKnownRedOne(): Void {
		TempDir.with(dir -> {
			final own: String = '${MutantTrack.CHEAP_CLASS}#0/2';
			Assert.equals('KILLED', MutantTrack.track(dir, { red: [own], redBase: ['${MutantTrack.CHEAP_CLASS}#1/2'] }));
			Assert.equals('1 tests failed / 4 assertions: $own', MutantTrack.detail(dir));
		});
	}

	/** A control's proof runs its one fixture and nothing else, and that fixture proves nothing when it is red by itself. */
	@:pin('control')
	@:killer('M-SLOT-FILTER-UNASKED')
	public function testAProofByAFixtureRedWithoutTheMutantIsNone(): Void {
		for (verdict => base in ['SURVIVED' => [MutantTrack.CHEAP], 'KILLED' => []]) TempDir.with(dir -> {
			Assert.equals(
				verdict,
				MutantTrack.track(dir, {
					red: [MutantTrack.CHEAP],
					redBase: base,
					filter: 'test-exact:${MutantTrack.CHEAP}',
					killers: ''
				})
			);
			Assert.same([[MutantTrack.CHEAP]], MutantTrack.runs(dir, 'base'));
		});
	}

	/** One whole run without the mutant answers for every mutant that runs the same fixtures. */
	public function testMutantsRedInTheSameFixturesAskOnceForThem(): Void {
		TempDir.with(dir -> {
			Assert.equals('SURVIVED', MutantTrack.track(dir, { red: [], redBase: [MutantTrack.CHEAP], names: ['F', 'G'] }));
			Assert.same([[MutantTrack.CHEAP], [MutantTrack.COSTLY, MutantTrack.CHEAP]], MutantTrack.runs(dir, 'base'));
		});
	}

	/** A red run that cannot be read without the mutant is no verdict: neither a kill nor a survivor. */
	@:pin('control')
	@:killer('M-SLOT-UNREAD-WITHOUT-IS-GREEN')
	public function testARedRunUnreadWithoutTheMutantIsNoVerdict(): Void {
		TempDir.with(dir -> {
			Assert.equals('RUN-FAIL', MutantTrack.track(dir, { red: [MutantTrack.CHEAP], marks: ['spoil.mutant'] }));
			Assert.stringContains('red, but the same run without the mutant reads RUN-FAIL', MutantTrack.detail(dir));
		});
	}

	/** A run that hung after a red fixture is not asked for without the mutant: it stays a hang. */
	@:pin('control')
	@:killer('M-SLOT-HANG-ASKED')
	public function testARunThatHungAfterARedFixtureStaysHung(): Void {
		TempDir.with(dir -> {
			final limit: String = 'APQ_MUTATION_STALL_TIMEOUT';
			final saved: Null<String> = Sys.getEnv(limit);
			Sys.putEnv(limit, '2');
			CliFixture.always(
				() -> Sys.putEnv(limit, saved),
				() -> Assert.equals(
					'HUNG',
					MutantTrack.track(dir, {
						red: [MutantTrack.CHEAP],
						filter: 'test-exact:${MutantTrack.CHEAP}',
						killers: '',
						marks: ['hang.mutant']
					})
				)
			);
			Assert.same([], MutantTrack.runs(dir, 'base'));
		});
	}

}
