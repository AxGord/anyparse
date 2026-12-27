package unit.dev;

import dev.SlotServer;
import sys.io.File;
import unit.check.ProcessProbe;
import unit.check.haxe.oracle.PortHolder.unusedPort;
import unit.check.haxe.oracle.PortHolder.watching;
import unit.cli.CliFixture;

/** A slot's warm server takes a port only after `CompilerServer.freePort`, as every other starter does. */
final class SlotServerTest extends Test {

	/** Asking `freePort` never touches the held port; a slot that tried it and recovered would have connected. */
	@:pin('control')
	@:killer('M-SLOT-DRAWS-NO-FREE-PORT')
	public function testASlotServerComesUpOnTheNextPortWhenTheFirstIsHeld(): Void {
		final held: Int = unusedPort();
		final next: Int = unusedPort();
		final wt: String = slotTree();
		final candidates: Array<Int> = [held, next];
		final server: SlotServer = new SlotServer(wt, 0, () -> candidates.shift() ?? next);
		CliFixture.always(() -> {
			server.stop();
			CliFixture.removeDir(wt);
		}, () -> watching(held, connections -> {
			Assert.equals(next, server.port(wt), 'the slot serves past the held port');
			Assert.equals(0, connections(), 'and nothing ever connected to the held port');
		}));
	}

	/** A slot with every candidate held builds cold, and never touches one. */
	@:pin('control')
	@:killer('M-SLOT-DRAWS-NO-FREE-PORT')
	public function testNoSlotServerIsStartedWhenEveryCandidateIsHeld(): Void {
		final held: Int = unusedPort();
		final wt: String = slotTree();
		final server: SlotServer = new SlotServer(wt, 0, () -> held);
		CliFixture.always(() -> {
			server.stop();
			CliFixture.removeDir(wt);
		}, () -> watching(held, connections -> {
			Assert.isNull(server.port(wt), 'no port to bind: no server');
			Assert.equals(0, connections(), 'and nothing ever connected to the held port');
		}));
	}

	/** A server whose tether ended serves nobody, though nothing reaped the tether: the slot starts another. */
	@:pin('control')
	@:killer('M-LIVENESS-ZOMBIE-READS-ALIVE')
	public function testASlotServerWhoseTetherIsAZombieIsReplaced(): Void {
		final first: Int = unusedPort();
		final next: Int = unusedPort();
		final wt: String = slotTree();
		final candidates: Array<Int> = [first, next];
		final server: SlotServer = new SlotServer(wt, 0, () -> candidates.shift() ?? next);
		CliFixture.always(() -> {
			server.stop();
			CliFixture.removeDir(wt);
		}, () -> {
			Assert.equals(first, server.port(wt), 'the slot has a server');
			Assert.equals(first, server.port(wt), 'and keeps it while the tether runs');
			File.saveContent('$wt/slot-0.server', '${ProcessProbe.zombie()}\n');
			Assert.equals(next, server.port(wt), 'a fresh one');
		});
	}

	/** The record of an earlier server, its tether still running, is no server of a slot that has started none. */
	public function testARecordLeftByAnEarlierServerIsNotTheSlots(): Void {
		final next: Int = unusedPort();
		final wt: String = slotTree();
		File.saveContent('$wt/slot-0.server', '${js.Node.process.pid}\n');
		final server: SlotServer = new SlotServer(wt, 0, () -> next);
		CliFixture.always(() -> {
			server.stop();
			CliFixture.removeDir(wt);
		}, () -> Assert.equals(next, server.port(wt)));
	}

	/** A tree of one module and the build file a slot's readiness poll names. */
	private static function slotTree(): String {
		return CliFixture.writeTree('apq_slot_server', [
			{ name: 'Main.hx', source: 'class Main {\n\tstatic function main() {}\n}\n' },
			{ name: 'test-js-common.hxml', source: '-cp .\n-main Main\n--no-output\n' }
		]);
	}

}
