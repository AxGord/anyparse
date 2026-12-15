package unit.grammar.shell;

import anyparse.grammar.shell.ShellQueryPlugin;
import anyparse.query.Engine;
import anyparse.query.Matcher;
import anyparse.query.Pattern;
import anyparse.query.QueryNode;
import anyparse.query.Selector;
import anyparse.query.cli.CliArgs;
import anyparse.runtime.Span;

/** Pins shell script dispatch and the query projection of the generated list parser. */
@:nullSafety(Strict) final class ShellQueryPluginTest extends Test {

	@:pin('control')
	@:killer('M-SHELL-PLUGIN-LOSES-EXTENSIONS')
	public function testRegistryDispatchesBothExtensions(): Void {
		Assert.equals(ShellQueryPlugin.LANG, CliArgs.langOfFile('build.sh'));
		Assert.equals(ShellQueryPlugin.LANG, CliArgs.langOfFile('build.BASH'));
		Assert.equals('ShellList', CliArgs.pickPlugin(ShellQueryPlugin.LANG).parseFile('echo ok').kind);
	}

	@:pin('control')
	@:killer('M-SHELL-PATTERN-KEEPS-LIST-ROOT')
	@:killer('M-SHELL-PATTERN-KEEPS-PLAIN-NEWLINE')
	@:killer('M-SHELL-PATTERN-DROPS-BACKGROUND')
	@:killer('M-QUERY-WALKER-DROPS-STRUCTURED-NAMES')
	public function testCommandPatternMatchesInsideCompoundByNameAndArguments(): Void {
		final source: String = 'echo yes\nif true; then printf yes; fi\nprintf no\n';
		final plugin: ShellQueryPlugin = new ShellQueryPlugin();
		final pattern: Pattern = plugin.parsePattern('printf yes');
		final matches: Array<Match> = Matcher.search(pattern, plugin.parseFile(source));
		Assert.equals(1, matches.length);
		final span: Span = matches[0].span;
		Assert.equals('printf yes', source.substring(span.from, span.to));

		final terminated: Array<Match> = Matcher.search(plugin.parsePattern('printf yes\n'), plugin.parseFile(source));
		Assert.equals(1, terminated.length);
		Assert.equals(span.from, terminated[0].span.from);
		Assert.equals(span.to, terminated[0].span.to);

		final background: Pattern = plugin.parsePattern('printf yes &');
		Assert.equals(1, Matcher.search(background, plugin.parseFile('printf yes &')).length);
		Assert.equals(0, Matcher.search(background, plugin.parseFile(source)).length);

		final script: String = 'echo yes; printf yes';
		final listPattern: Pattern = plugin.parsePattern(script);
		Assert.equals(1, Matcher.search(listPattern, plugin.parseFile(script)).length);
		Assert.equals(0, Matcher.search(listPattern, plugin.parseFile('echo yes; printf no')).length);
	}

	@:pin('control')
	@:killer('M-SHELL-PLUGIN-LOSES-LIST-KINDS')
	@:killer('M-QUERY-WALKER-DROPS-DEFERRED-BODIES')
	@:killer('M-QUERY-WALKER-HIDES-DEFERRED-BODY-KIND')
	@:killer('M-QUERY-WALKER-BINDS-DEFERRED-TEXT')
	@:killer('M-SHELL-PATTERN-DROPS-HEREDOC-NEWLINE')
	@:killer('M-SHELL-PLUGIN-WRITES-ONLY-WORDS')
	@:killer('M-SHELL-PLUGIN-RECOGNISES-ONLY-WORDS')
	@:killer('M-SHELL-WORD-PROJECTION-DROPS-PARTS')
	public function testProjectsScriptSpansAndRoundTripsHeredoc(): Void {
		final prefix: String = 'if true; then echo yes; fi\ncat ';
		final redirect: String = '<<EOF';
		final body: String = '\nbody\nEOF\n';
		final source: String = prefix + redirect + body;
		final plugin: ShellQueryPlugin = new ShellQueryPlugin();
		final tree: QueryNode = plugin.parseFile(source);
		Assert.equals(0, tree.span?.from);
		Assert.equals(source.length, tree.span?.to);
		final kinds: Array<String> = plugin.projectedKinds();
		for (kind in ['ShellList', 'If', 'Heredoc', 'Newline', 'DeferredBody']) Assert.isTrue(kinds.contains(kind), kind);
		Assert.equals(1, Engine.select(tree, Selector.parse('If')).length);
		final heredocs: Array<QueryNode> = Engine.select(tree, Selector.parse('Heredoc'));
		Assert.equals(1, heredocs.length);
		Assert.equals(prefix.length, heredocs[0].span?.from);
		Assert.equals(prefix.length + redirect.length, heredocs[0].span?.to);
		final newlines: Array<QueryNode> = Engine.select(tree, Selector.parse('ShellList > Newline'));
		Assert.equals(source.length - body.length, newlines[1].span?.from);
		Assert.equals(source.length, newlines[1].span?.to);
		final bodies: Array<QueryNode> = Engine.select(tree, Selector.parse('ShellList > Newline > DeferredBody'));
		Assert.equals(1, bodies.length);
		Assert.equals(source.length - body.length + 1, bodies[0].span?.from);
		Assert.equals(source.length - 'EOF\n'.length, bodies[0].span?.to);
		final pattern: Pattern = plugin.parsePattern(source);
		Assert.equals(1, Matcher.search(pattern, tree).length);
		Assert.equals(0, Matcher.search(plugin.parsePattern('${prefix + redirect}\ndifferent\nEOF\n'), tree).length);

		final single: String = 'cat <<EOF\nbody\nEOF\n';
		Assert.equals('ShellList', plugin.parsePattern(single).root.kind);
		final dollar: String = 'cat <<EOF\n$$value\nEOF\n';
		final literal: Pattern = plugin.parsePattern(dollar);
		Assert.equals(1, Matcher.search(literal, plugin.parseFile(dollar)).length);
		Assert.equals(0, Matcher.search(literal, plugin.parseFile(single)).length);
		Assert.isTrue(plugin.reconParse(source));
		Assert.raises(plugin.reconParse.bind('run >'), ParseError);
		Assert.equals(source, plugin.writeRoundTrip(source));
		Assert.equals(source, plugin.writeRoundTripPlain(source));

		final unfinished: String = '${source}printf "unfinished';
		final recovered: QueryNode = plugin.parseFile(unfinished);
		final quotes: Array<QueryNode> = Engine.select(recovered, Selector.parse('Incomplete > Double'));
		Assert.equals(1, quotes.length);
		Assert.equals(unfinished.length - '"unfinished'.length, quotes[0].span?.from);
		Assert.equals(unfinished.length, quotes[0].span?.to);
	}

}
