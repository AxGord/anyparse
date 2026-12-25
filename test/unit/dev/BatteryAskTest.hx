package unit.dev;

import dev.BatteryAsk;
import devkit.Args;

/** `dev.BatteryAsk`: a full battery runs the whole jvm probe, a quick one only its compile unless it is asked with `--jvm`. */
@:nullSafety(Strict) final class BatteryAskTest extends Test {

	@:pin('control')
	@:killer('M-BATTERY-ASK-QUICK-RUNS-WHOLE')
	public function testOnlyAFullBatteryOrAnAskedOneRunsTheWholeProbe(): Void {
		Assert.isTrue(ask([]).jvmFull, 'a full battery');
		Assert.isFalse(ask(['--quick']).jvmFull, 'a quick battery');
		Assert.isTrue(ask(['--quick', '--jvm']).jvmFull, 'a quick battery asked for it');
	}

	public function testTheOptionsAreReadIntoTheAsk(): Void {
		final land: BatteryAsk = ask([
			'--quick',
			'--no-jvm',
			'--reuse',
			'/logs/record.json',
			'--reuse-impact',
			'/logs/only.txt',
			'--queue',
			'/repo/queue.yaml'
		]);
		Assert.isTrue(land.quick);
		Assert.isTrue(land.jvmOff);
		Assert.equals('/logs/record.json', land.reuse);
		Assert.equals('/logs/only.txt', land.reuseImpact);
		Assert.equals('/repo/queue.yaml', land.queue);
		final bare: BatteryAsk = ask([]);
		Assert.isFalse(bare.quick);
		Assert.isFalse(bare.jvmOff);
		Assert.isNull(bare.reuse);
		Assert.isNull(bare.reuseImpact);
		Assert.isNull(bare.queue);
	}

	public function testTheProbeIsNotAskedForAndRefusedAtOnce(): Void {
		Assert.raises(() -> ask(['--jvm', '--no-jvm']), UsageError);
	}

	private static function ask(argv: Array<String>): BatteryAsk {
		return new BatteryAsk(new Args(argv));
	}

}
