package unit.cli.gate;

import anyparse.grammar.json.JsonNative;
import anyparse.query.cli.command.GateHookCommand;
import haxe.io.Path;

/** Pins which searches the gate hook refuses as a read of project JSON, and which merely pass by a document. */
@:nullSafety(Strict) final class GateJsonScopeTest extends Test {

	private static final TREE: Array<{ name: String, source: String }> = [
		{ name: 'project/.git/HEAD', source: '' },
		{ name: 'project/src/A.hx', source: 'class A {}' },
		{ name: 'project/apq.json', source: '{}' },
		{ name: 'project/README.md', source: '' },
		{ name: 'project/docs/notes.md', source: '' },
		{ name: 'project/tools/hooks/check.mjs', source: '' },
		{ name: 'project/.claude/workflows/pool-gate.json', source: '{}' },
		{ name: 'project/.claude/workflows/slice.yaml', source: '' },
		{ name: 'project/test/testkit/arms/dev.json', source: '{}' },
		{ name: 'project/test/testkit/arms/unit.json', source: '{}' },
		{ name: 'project/dotted/only.json', source: '{}' },
		{ name: 'project/dotted/.keep', source: '' },
		{ name: 'project/.git/worktrees/linked/HEAD', source: '' },
		{ name: 'project/nested/.git/HEAD', source: '' },
		{ name: 'project/nested/data/only.json', source: '{}' },
		{ name: 'other/.git/HEAD', source: '' },
		{ name: 'other/hooks/hooks.json', source: '{}' },
		{ name: 'other/hooks/gate.mjs', source: '' },
		{ name: 'other/data/only.json', source: '{}' }
	];

	@:pin('control')
	@:killer('M-GATE-SEARCH-JSON-MIXED', 'M-GATE-SEARCH-JSON-HIDDEN')
	public function testMixedScopePasses(): Void {
		inProject((project, _) -> {
			for (command in [
				'grep -rn foo tools/hooks .claude/workflows',
				"git grep -n foo -- ':!*.hx'",
				'grep -rn foo docs',
				'grep -n foo .claude/workflows/*',
				"rg foo -g '*.json' -g '*.yaml' .claude/workflows",
				'grep -rn foo dotted'
			]) Assert.equals('', bash(project, command), command);
			Assert.equals('', respond(project, 'Grep', { pattern: 'foo', path: '.claude/workflows' }), 'Grep tool');
		});
	}

	@:pin('control')
	@:killer('M-GATE-PATHS-PROJECT-CD')
	public function testAnotherRepositoryPasses(): Void {
		inProject((project, other) -> for (command in [
			'cd $other && grep -rn foo hooks',
			'cd $other && grep -rn foo data',
			'cd $other && grep -n foo data/only.json',
			'grep -rn foo $other/data'
		]) Assert.equals('', bash(project, command), command));
	}

	@:pin('control')
	@:killer('M-GATE-SEARCH-JSON-FILTERED', 'M-GATE-SEARCH-JSON-DOTFILE', 'M-GATE-SEARCH-JSON-BRACE', 'M-GATE-PATHS-PROJECT-NESTED')
	public function testJsonOnlyScopeIsRefused(): Void {
		inProject((project, other) -> {
			for (command in [
				'grep -n x test/testkit/arms/dev.json',
				'grep -n x docs/notes.md apq.json',
				'grep -n x {apq.json,README.md}',
				'grep -n x {README.md,apq.json} docs/notes.md',
				"rg x -g '*.json'",
				'rg x -tjson',
				"grep -rn --include='*.json' x .",
				'grep -rn x test/testkit/arms',
				'grep -rn x test/testkit/arms docs',
				'grep -n x test/testkit/arms/*',
				'rg x dotted',
				'grep -rn x nested/data',
				'cd $other && grep -n x $project/apq.json'
			]) refused(bash(project, command), 'project JSON document', command);
			refused(respond(project, 'Grep', { pattern: 'x', path: 'test/testkit/arms' }), 'project JSON document', 'Grep tool');
			refused(bash(project, 'grep -rn x .'), 'apq refs', 'a mixed scope that holds source');
		});
	}

	@:pin('control')
	@:killer('M-GATE-PATHS-PROJECT-CHECKOUT')
	public function testLinkedCheckoutIsTheSameProject(): Void {
		inProject((project, _) -> {
			final linked: String = CliFixture.writeTree('gate_json_linked', [
				{ name: '.git', source: 'gitdir: $project/.git/worktrees/linked\n' },
				{ name: 'src/A.hx', source: 'class A {}' },
				{ name: 'apq.json', source: '{}' }
			]);
			CliFixture.always(CliFixture.removeDir.bind(linked), () -> {
				refused(bash(project, 'cd $linked && grep -n x apq.json'), 'project JSON document', 'main to linked by cd');
				refused(bash(project, 'grep -n x $linked/apq.json'), 'project JSON document', 'main to linked by path');
				refused(bash(linked, 'grep -n x $project/apq.json'), 'project JSON document', 'linked to main');
			});
		});
	}

	/** A payload that starts outside every repository takes the first project a `cd` enters for its own. */
	@:pin('control')
	@:killer('M-GATE-PATHS-PROJECT-FIRST-CD')
	public function testFirstProjectEnteredFromOutsideIsTheScope(): Void {
		inProject((project, other) -> {
			final outside: String = Path.directory(project);
			refused(bash(outside, 'cd $project && grep -n x apq.json'), 'project JSON document', 'the first project entered');
			Assert.equals('', bash(outside, 'cd $project && cd $other && grep -n x data/only.json'), 'a second repository');
		});
	}

	private static function inProject(run: (project: String, other: String) -> Void): Void {
		final fixture: String = CliFixture.writeTree('gate_json_scope', TREE);
		CliFixture.always(CliFixture.removeDir.bind(fixture), () -> {
			final root: String = FileIdentity.realPath(fixture);
			run('$root/project', '$root/other');
		});
	}

	private static function bash(cwd: String, command: String): String return respond(cwd, 'Bash', { command: command });

	private static function respond(cwd: String, tool: String, input: haxe.DynamicAccess<String>): String {
		final payload: String = JsonNative.stringify({
			hook_event_name: 'PreToolUse',
			tool_name: tool,
			cwd: cwd,
			tool_input: input
		});
		return GateHookCommand.respond(payload, { enabled: _ -> true, skipParse: _ -> false }, []);
	}

	private static function refused(output: String, reason: String, label: String): Void {
		Assert.stringContains('"deny"', output, label);
		Assert.stringContains(reason, output, label);
	}

}
