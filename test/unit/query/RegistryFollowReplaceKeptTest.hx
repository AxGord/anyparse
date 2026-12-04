package unit.query;

import anyparse.query.GrammarPlugin;
import anyparse.query.MemberRegistryRename.RegistryFollow;
import anyparse.query.RegistryFragmentFollow;
import anyparse.query.TypePathRegistries.MemberKeys;
import anyparse.query.cli.CliArgs;

/**
 * `RegistryFragmentFollow` names the cut code as it was in a replace: a replace that is a different expression than its find
 * takes nothing the rewrite put around the find, and a follow whose result cuts nothing is named, not written.
 */
final class RegistryFollowReplaceKeptTest extends Test {

	private static final LAYOUT: MemberKeys = {
		records: 'arms',
		name: 'name',
		type: 'type',
		member: 'method',
		kind: 'kind',
		defaultKind: 'FnMember',
		find: 'find',
		replace: 'replace',
		opaque: []
	};

	@:pin('control')
	@:killer('M-REPLACE-EDIT-QUALIFIER-STAYS-OFF-OTHER-EXPRESSION')
	public function testAQualifierTheRewriteGaveTheFindStaysOffAReplaceThatIsAnotherExpression(): Void {
		final out: RegistryFollow = follow(
			"never started: ${endOf(lint)}", "never started: ${lint.firstError()}", "'never started: ${endOf(lint)}'",
			"'never started: ${LintHeap.endOf(lint)}'"
		);
		Assert.equals(0, out.notes.length);
		Assert.notNull(out.text);
		Assert.isTrue(out.text.indexOf("\"find\":\"never started: ${LintHeap.endOf(lint)}\"") >= 0, out.text);
		Assert.isTrue(out.text.indexOf("\"replace\":\"never started: ${lint.firstError()}\"") >= 0, out.text);
	}

	@:pin('control')
	@:killer('M-REPLACE-EDIT-QUALIFIER-CARRIES-TO-RENAME')
	public function testAQualifierTheRewriteGaveTheFindCarriesToAReplaceThatRenamesIt(): Void {
		final out: RegistryFollow = follow("a: ${foo(x)}", "a: ${bar(x)}", "'a: ${foo(x)}'", "'a: ${Qual.foo(x)}'");
		Assert.equals(0, out.notes.length);
		Assert.notNull(out.text);
		Assert.isTrue(out.text.indexOf("\"replace\":\"a: ${Qual.bar(x)}\"") >= 0, out.text);
	}

	@:pin('guard')
	public function testACutWhoseValueFieldTheRewriteDroppedIsNamed(): Void {
		final out: RegistryFollow = follow(
			'{ name: P, type: t, value: h }', '{ name: P, type: t}', '{ name: P, type: t, value: h }', '{ name: P, type: t }'
		);
		Assert.equals(1, out.notes.length);
		Assert.isNull(out.text);
	}

	@:pin('control')
	@:killer('M-REPLACE-EDIT-NAME-INSIDE-PREFIX')
	public function testAReplaceIsNotSplicedThroughTheMiddleOfAName(): Void {
		final out: RegistryFollow = follow(
			'(fn.unit.file != callee.unit.file)', '(false)', '(fn.unit.file != callee.unit.file)', '(home != null && fn.unit.file != home)'
		);
		Assert.equals(0, out.notes.length);
		Assert.notNull(out.text);
		Assert.isTrue(out.text.indexOf('"find":"(home != null && fn.unit.file != home)"') >= 0, out.text);
		Assert.isTrue(out.text.indexOf('"replace":"(false)"') >= 0, out.text);
	}

	@:pin('control')
	@:killer('M-REGISTRY-FOLLOW-EDIT-IN-ONE-RUN')
	public function testACutWhoseEditedTextTheRewriteDeletedIsNamedNotMovedToAnotherLine(): Void {
		final out: RegistryFollow = followBody(
			'final own: Int = byWeight.empty()', 'final own: Int = true',
			'final binds: Int = 1;\n\t\tfinal empty: Int = probe(binds);\n\t\tfinal own: Int = byWeight.empty() ? 0 : 5;\n'
			+ '\t\treturn own + empty;',
			'final binds: Int = 1;\n\t\tfinal empty: Int = probe(binds);\n\t\tfinal own: Int = cases.length == 0 ? 0 : 5;\n'
			+ '\t\treturn own + empty;'
		);
		Assert.equals(1, out.notes.length);
		Assert.isNull(out.text);
	}

	@:pin('control')
	@:killer('M-REGISTRY-FOLLOW-EDIT-MOSTLY-DELETED')
	public function testACutWhoseEditedTextIsMostlyGoneIsNamedWhateverTheRewriteLeftAround(): Void {
		final out: RegistryFollow = followBody(
			'final w: Int = table.empty()', 'final w: Int = false',
			'final binds: Int = 1;\n\t\tfinal empty: Int = probe(binds);\n\t\tfinal w: Int = table.empty() ? 1 : 2;\n\t\treturn w + empty;',
			'final binds: Int = 1;\n\t\tfinal empty: Int = probe(binds);\n\t\tfinal w: Int = items.length == 0 ? 1 : 2;\n'
			+ '\t\treturn w + empty;'
		);
		Assert.equals(1, out.notes.length);
		Assert.isNull(out.text);
	}

	@:pin('control')
	@:killer('M-REGISTRY-FOLLOW-NOOP-ARM-LAYOUT')
	public function testAFollowWhoseReplaceDiffersFromItsFindOnlyByLayoutIsNamed(): Void {
		final out: RegistryFollow = follow('m(a + bcd)', 'm(a+b)', 'm(a + bcd)', 'm(a + b)');
		Assert.equals(1, out.notes.length);
		Assert.isNull(out.text);
	}

	@:pin('control')
	@:killer('M-REPLACE-EDIT-QUALIFIER-IS-OUTERMOST-ACCESS')
	public function testAQualifierIsTheAccessBeforeTheEditedCallNotAnAccessOnItsResult(): Void {
		final out: RegistryFollow = follow(
			"a: ${endOf(lint).length}", "a: ${lint.firstError().length}", "'a: ${endOf(lint).length}'",
			"'a: ${LintHeap.endOf(lint).length}'"
		);
		Assert.equals(0, out.notes.length);
		Assert.notNull(out.text);
		Assert.isTrue(out.text.indexOf("\"replace\":\"a: ${lint.firstError().length}\"") >= 0, out.text);
	}

	private static function follow(find: String, replace: String, was: String, now: String): RegistryFollow {
		return followBody(find, replace, 'return $was;', 'return $now;');
	}

	private static function followBody(find: String, replace: String, was: String, now: String): RegistryFollow {
		final plugin: GrammarPlugin = CliArgs.pickPluginFor('haxe', 'C.hx');
		final head: String = 'package p;\n\nclass C {\n\tfunction f(x: Int): Int {\n\t\t';
		final tail: String = '\n\t}\n}\n';
		final old: String = '$head$was$tail';
		final next: String = '$head$now$tail';
		final json: String = '{"arms":[{"name":"A","type":"p.C","method":"f","find":"$find","replace":"$replace"}]}';
		return RegistryFragmentFollow.follow(LAYOUT, json, [{
			path: 'p.C',
			source: old,
			tree: plugin.parseFile(old),
			newSource: next,
			newTree: plugin.parseFile(next)
		}], plugin);
	}

}
