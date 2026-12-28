package unit.dev;

import dev.LauncherEnv;

/**
 * `dev.LauncherEnv`: a Haxe call runs the `bin/apq` of the tree it names, with the Haxe default a directory argument needs.
 */
@:nullSafety(Strict) final class LauncherEnvTest extends Test {

	/** A Haxe call runs the launcher `bin/apq` of the tree with the Haxe default right after its command, as the retired preset did. */
	@:pin('control')
	@:killer('M-LAUNCHER-ENV-HAXE-DEFAULT-DROPPED')
	public function testAHaxeCallNamesTheHaxeDefaultRightAfterItsCommand(): Void {
		Assert.same(
			['sh', '/t/bin/apq', 'lint', '--lang-default', 'haxe', 'src', '--all'], LauncherEnv.haxeCall('/t', ['lint', 'src', '--all'])
		);
		Assert.same(['sh', '/t/bin/apq'], LauncherEnv.haxeCall('/t', []), 'no command, no default: the launcher prints its usage');
	}

}
