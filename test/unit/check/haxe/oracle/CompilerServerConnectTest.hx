package unit.check.haxe.oracle;

import anyparse.check.haxe.oracle.CompilerServer;

/** What a client round trip to a compilation server answers: both streams of a client that ran, null for one that did not. */
final class CompilerServerConnectTest extends Test {

	/** `warm` gives up at once on a machine with no compiler, which it can tell only from a null. */
	@:pin('control')
	@:killer('M-SERVER-CONNECT-ANSWERS-FOR-NO-CLIENT')
	public function testAClientThatCannotBeLaunchedIsNull(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('apq_connect_none', []);
		CliFixture.always(
			CliFixture.removeDir.bind(dir),
			() -> CliFixture.withEnv('PATH', dir, () -> Assert.isNull(CompilerServer.connect(1, 'build.hxml', dir, [])))
		);
		#else
		Assert.pass('non-node target');
		#end
	}

	/** A client prints a server's reply on one stream and what a build prints on the other: a verdict quotes both. */
	@:pin('control')
	@:killer('M-SERVER-CONNECT-DROPS-STDOUT')
	public function testBothStreamsOfTheClientAreAnswered(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir(
			'apq_connect_streams', [{ name: 'haxe', source: '#!/bin/sh\necho printed\necho replied >&2\nexit 3\n' }]
		);
		js.node.Fs.chmodSync('$dir/haxe', '755');
		CliFixture.always(
			CliFixture.removeDir.bind(dir), () -> CliFixture.withEnv('PATH', '$dir:${Sys.getEnv('PATH') ?? ''}', () -> {
				final result: Null<ConnectResult> = CompilerServer.connect(1, 'build.hxml', dir, []);
				Assert.same({ status: 3, output: 'printed\nreplied\n' }, result);
			})
		);
		#else
		Assert.pass('non-node target');
		#end
	}

}
