package unit.format;

import sys.io.File;
import unit.grammar.haxe.HxWriteFixture;

using StringTools;

/**
 * The blank lines this project's own `hxformat.json` asks for: `emptyLines.uniformStatementBlanks: "collapse"` drops the
 * blanks of a block that has one in every gap, and `emptyLines.aroundMultilineFields: 1` sets a member written over
 * several lines off from its one-line neighbours.
 */
@:nullSafety(Strict) final class ProjectBlankLinesTest extends Test {

	public function new(): Void {
		super();
	}

	@:pin('control')
	@:killer('M-UNIFORM-BLANKS-KEY-UNREAD')
	public function testABlankInEveryGapOfABlockIsDropped(): Void {
		Assert.equals(inFunction('\t\ta();\n\t\tb();\n\t\tc();\n'), write(inFunction('\t\ta();\n\n\t\tb();\n\n\t\tc();\n')));
	}

	/** Blanks in some of the gaps mark groups, so the block stays as written. */
	@:pin('guard')
	public function testABlankInSomeGapsStays(): Void {
		final src: String = inFunction('\t\ta();\n\n\t\tb();\n\t\tc();\n');
		Assert.equals(src, write(src));
	}

	/** The body of a `case`, a `#if` region and an object literal are not blocks the key reads. */
	@:pin('guard')
	public function testABlankInEveryGapStaysOutsideABlock(): Void {
		for (body in [
			'\t\tswitch x {\n\t\t\tcase 1:\n\t\t\t\ta();\n\n\t\t\t\tb();\n\t\t}\n',
			'\t\t#if js\n\t\ta();\n\n\t\tb();\n\t\t#end\n',
			'\t\tfinal o: Pair = {\n\t\t\t// first\n\t\t\ta: 1,\n\n\t\t\tb: 2\n\t\t};\n'
		]) {
			final src: String = inFunction(body);
			Assert.equals(src, write(src));
		}
	}

	@:pin('control')
	@:killer('M-AROUND-MULTILINE-KEY-UNREAD')
	public function testAConstantOfSeveralLinesIsSetOff(): Void {
		final one: String = '\tstatic final ONE: Int = 1;\n';
		final two: String = '\tstatic final TWO: Int = 2;\n\tstatic final THREE: Int = 3;\n';
		final many: String = '\tstatic final NAMES: Map<String, String> = [\n\t\t\'${'a'.rpad('a', 60)}\' => \'first\',\n'
			+ '\t\t\'${'b'.rpad('b', 60)}\' => \'second\'\n\t];\n';
		Assert.equals('class C {\n\n$one\n$many\n$two\n}', write('class C {\n\n$one$many$two\n}'));
	}

	private static function inFunction(body: String): String {
		return 'class C {\n\n\tfunction f(): Void {\n$body\t}\n\n}';
	}

	private static function write(src: String): String {
		return HxWriteFixture.triviaWrite(src, File.getContent('hxformat.json'));
	}

}
