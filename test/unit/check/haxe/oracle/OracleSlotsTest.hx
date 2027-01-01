package unit.check.haxe.oracle;

import anyparse.check.haxe.oracle.OracleSlots;
import anyparse.core.TempScratch;
import haxe.io.Path;

/** Which stored answer `OracleSlots` finds for an input, and which it lets go. */
@:nullSafety(Strict) final class OracleSlotsTest extends Test {

	/** Another checkout finds an answer by the content alone; one kept for its own checkout answers that checkout only. */
	@:pin('control')
	@:killer('M-ORACLE-SLOTS-PORTABLE-UNREAD')
	public function testAnotherCheckoutFindsTheAnswerOfTheSameContent(): Void {
		#if (sys || nodejs)
		with(4, slots -> {
			final shared: OracleSlotKey = key('one', 'a', 'data');
			final own: OracleSlotKey = key('two', 'b', null);
			put(slots, shared);
			put(slots, own);
			Assert.equals(slots.place(shared), find(slots, key('other', 'a', 'data')));
			Assert.isTrue(OracleSlots.shared(slots.place(shared)));
			Assert.equals(slots.place(own), find(slots, key('two', 'b', 'unseen')));
			Assert.isFalse(OracleSlots.shared(slots.place(own)));
			for (sources in ['a', 'b']) for (data in ['unseen', null])
				Assert.isNull(find(slots, key('third', sources, data)), 'a checkout that had no answer: $sources, $data');
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The answer no other checkout may read goes with the checkout's next one; one that others may read stays for its content. */
	@:pin('control')
	@:killer('M-ORACLE-SLOTS-REPLACED-KEPT')
	public function testTheNextAnswerReplacesOneItsCheckoutAloneMayRead(): Void {
		#if (sys || nodejs)
		with(4, slots -> {
			final own: OracleSlotKey = key('one', 'a', null);
			final shared: OracleSlotKey = key('one', 'b', 'data');
			put(slots, own);
			put(slots, shared);
			Assert.isFalse(sys.FileSystem.exists(OracleSlots.recordOf(slots.place(own))), 'no checkout can ask for it again');
			put(slots, key('one', 'c', null));
			Assert.equals(slots.place(shared), find(slots, key('other', 'b', 'data')), 'another checkout still reads this one');
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Past the number kept, the answer used longest ago goes with its payload and its note, not the one written first.
	 */
	@:pin('control')
	@:killer('M-ORACLE-SLOTS-GROW')
	@:killer('M-ORACLE-SLOTS-USE-UNMARKED')
	@:killer('M-ORACLE-SLOTS-NOTES-GROW')
	public function testTheAnswerUsedLongestAgoGoes(): Void {
		#if nodejs
		with(2, slots -> {
			final one: OracleSlotKey = key('one', 'a', null);
			final two: OracleSlotKey = key('two', 'b', null);
			function noted(asked: OracleSlotKey): Bool {
				return sys.FileSystem.exists(Path.join([Path.directory(slots.place(asked)), '${asked.bound}.last']));
			}
			for (used in [one, two]) {
				final idle: OracleSlotKey = used == one ? two : one;
				put(slots, one);
				put(slots, two);
				aged(slots.place(used), 3000);
				aged(slots.place(idle), 2000);
				Assert.notNull(find(slots, used), 'the older is used again');
				put(slots, key('three', 'c', null));
				Assert.notNull(find(slots, used));
				Assert.isNull(find(slots, idle));
				Assert.isFalse(sys.FileSystem.exists(OracleSlots.payloadOf(slots.place(idle))));
				Assert.isTrue(noted(used));
				Assert.isFalse(noted(idle), 'no note is left of an answer that went');
			}
		});
		#else
		Assert.pass('non-node target');
		#end
	}

	/** Two checkouts of one content that both compiled leave one answer: the second replaces the first. */
	public function testTheAnswerOfOneContentIsKeptOnce(): Void {
		#if (sys || nodejs)
		with(4, slots -> {
			for (bound in ['one', 'two']) put(slots, key(bound, 'a', 'data'));
			final stem: String = slots.place(key('one', 'a', 'data'));
			Assert.equals(
				1, [ for (name in sys.FileSystem.readDirectory(Path.directory(stem))) if (Path.extension(name) == 'json') name ].length
			);
			for (bound in ['one', 'two']) Assert.equals(stem, find(slots, key(bound, 'a', null)), 'it is the last answer of both');
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A payload whose record is not written yet, by a run at work or one that died, answers nobody. */
	public function testAPayloadWithoutItsRecordIsNoAnswer(): Void {
		#if (sys || nodejs)
		with(4, slots -> {
			final asked: OracleSlotKey = key('one', 'a', 'data');
			sys.io.File.saveContent(OracleSlots.payloadOf(slots.place(asked)), 'payload');
			Assert.isNull(find(slots, asked));
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Where the data differ, a checkout is answered by the last answer it had and by no earlier one, whether it stored that last
	 * answer or read another checkout's: the data of the earlier may have changed while another state was compiled.
	 */
	@:pin('control')
	@:killer('M-ORACLE-SLOTS-STORE-NOT-LAST')
	@:killer('M-ORACLE-SLOTS-FIRST-NOTE-STANDS')
	@:killer('M-ORACLE-SLOTS-HIT-NOT-LAST')
	@:killer('M-ORACLE-SLOTS-HIT-KEEPS-THE-BASELINE')
	@:killer('M-ORACLE-SLOTS-LAST-SOURCES-BLIND')
	public function testOtherDataAreAnsweredByTheLastAnswerAlone(): Void {
		#if (sys || nodejs)
		with(8, slots -> {
			final first: OracleSlotKey = key('one', 'a', 'data');
			final changed: OracleSlotKey = key('one', 'a', 'changed');
			put(slots, first);
			Assert.equals(slots.place(first), find(slots, changed), 'nothing was compiled since');
			put(slots, key('one', 'b', 'data'));
			Assert.isNull(find(slots, changed), 'another state was stored since');
			Assert.equals(slots.place(first), find(slots, first), 'the same content finds it again');
			Assert.equals(slots.place(first), find(slots, changed), 'and it is the last answer again');
			put(slots, key('two', 'c', 'data'));
			var told: Int = 0;
			for (_ in 0...2) Assert.notNull(slots.find(key('one', 'c', 'data'), () -> told++));
			Assert.equals(1, told, 'the asker is told once that this was not the last one');
			Assert.isNull(find(slots, changed), 'another state was read since');
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** Where the last answer cannot be noted, the note of the one before it goes: it would answer for a state left since. */
	@:pin('control')
	@:killer('M-ORACLE-SLOTS-OLDER-NOTE-STANDS')
	public function testAnAnswerThatCannotBeNotedTakesTheOlderNoteAway(): Void {
		#if (sys || nodejs)
		with(8, slots -> {
			put(slots, key('one', 'a', 'data'));
			put(slots, key('three', 'a', null));
			put(slots, key('two', 'b', 'data'));
			final staged: String = TempScratch.slot('apq-oracle-last', '.staged');
			sys.FileSystem.createDirectory(staged);
			CliFixture.always(() -> sys.FileSystem.deleteDirectory(staged), () -> for (bound in ['one', 'three'])
				Assert.notNull(find(slots, key(bound, 'b', 'data'))));
			Assert.isNull(find(slots, key('one', 'a', 'changed')));
			Assert.isNull(find(slots, key('three', 'a', null)), 'the entry it left does not answer by its name either');
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A checkout whose last answer is forgotten is answered by the very content alone, and what only it could read is gone; an
	 * asker of another name keeps its own.
	 */
	@:pin('control')
	@:killer('M-ORACLE-SLOTS-FORGET-NOBODY')
	@:killer('M-ORACLE-SLOTS-FORGET-EVERYBODY')
	@:killer('M-ORACLE-SLOTS-FORGOTTEN-KEPT')
	public function testAForgottenAnswerIsFoundByItsContentAlone(): Void {
		#if (sys || nodejs)
		with(8, slots -> {
			final shared: OracleSlotKey = key('one-x', 'a', 'data');
			final own: OracleSlotKey = key('one-y', 'b', null);
			put(slots, shared);
			put(slots, own);
			put(slots, key('two', 'c', 'data'));
			slots.forget('one');
			Assert.isNull(find(slots, key('one-x', 'a', 'changed')));
			Assert.isNull(find(slots, own));
			Assert.isFalse(sys.FileSystem.exists(OracleSlots.recordOf(slots.place(own))), 'no checkout can ask for it again');
			Assert.equals(slots.place(shared), find(slots, shared));
			Assert.notNull(find(slots, key('two', 'c', 'changed')));
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	private static function key(bound: String, sources: String, data: Null<String>): OracleSlotKey {
		return { bound: bound, sources: sources, data: data };
	}

	/** `slots.find`, where nobody asks whether the answer was the last one before. */
	private static function find(slots: OracleSlots, asked: OracleSlotKey): Null<String> {
		return slots.find(asked, () -> {});
	}

	#if (sys || nodejs)
	/** Run `body` over a store of its own that keeps `keep` answers, and delete it. */
	private static function with(keep: Int, body: (slots: OracleSlots) -> Void): Void {
		final name: String = 'oracle-slots-${Std.random(0x7fffffff)}';
		CliFixture.always(() -> CliFixture.removeDir(Path.join([TempScratch.root(), name])), () -> body(new OracleSlots(name, keep)));
	}

	/** Write an answer to `key`, its payload first, as an owner does. */
	private static function put(slots: OracleSlots, key: OracleSlotKey): Void {
		final stem: String = slots.place(key);
		sys.io.File.saveContent(OracleSlots.payloadOf(stem), 'payload');
		sys.io.File.saveContent(OracleSlots.recordOf(stem), 'record');
		slots.settle(key);
	}
	#end

	#if nodejs
	/** Date the record of `stem` `seconds` back. */
	private static function aged(stem: String, seconds: Float): Void {
		final then: Date = Date.fromTime(Date.now().getTime() - seconds * 1000);
		js.node.Fs.utimesSync(OracleSlots.recordOf(stem), then, then);
	}
	#end

}
