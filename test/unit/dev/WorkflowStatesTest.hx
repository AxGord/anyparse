package unit.dev;

import anyparse.grammar.json.JValueTools;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;
import unit.dev.WorkflowStates.WorkflowState;

using StringTools;

/**
 * What the tests of the tracked workflows are given of a file: the states
 * the engine's loader makes of it, and its reason when it makes none.
 */
@:nullSafety(Strict) final class WorkflowStatesTest extends Test {

	private static final TWO: String = 'name: two\ndescription: two states\ninitial: first\nstates:\n  # a comment of the file\n  first:\n'
		+ '    type: exec\n    command: &say |-\n      # a comment of the command\n      echo "$$KEY"\n'
		+ '    env: { KEY: "{{context.key}}", MAYBE: "{{?context.maybe}}", PICK: "s => s.context.key_note" }\n'
		+ '    max_output: 4096\n    cases: { "3": last }\n    default: second\n  second:\n    type: exec\n'
		+ '    command: *say\n    on_success: last\n    on_error: first\n    context_set: { said: "{{stdout}}" }\n  last:\n'
		+ '    terminal: true\n    outcome: complete\n';

	@:pin('control')
	@:killer('M-WORKFLOW-STATES-READS-EVERY-KEY')
	public function testAStateIsWhatTheLoaderMakesOfIt(): Void {
		WorkflowExec.withEngine(root -> withFile(TWO, file -> {
			final states: Map<String, WorkflowState> = WorkflowStates.of(root, file);
			final first: WorkflowState = WorkflowStates.named(states, 'first');
			final second: WorkflowState = WorkflowStates.named(states, 'second');
			Assert.equals('# a comment of the command\necho "$$KEY"', first.fields['command']);
			Assert.equals(first.fields['command'], second.fields['command'], 'an alias is the text it names');
			Assert.equals('4096', first.fields['max_output']);
			Assert.isNull(first.fields['env'], 'a map is no single value');
			Assert.equals('{{context.key}}', JValueTools.string(JValueTools.at(first.loaded, 'env.KEY')));
			for (key in ['key', 'maybe', 'key_note']) Assert.isTrue(WorkflowStates.reads(first, key), '$key is read');
			for (key in ['may', 'note', 'key_no'])
				Assert.isFalse(WorkflowStates.reads(first, key), '$key is only a part of a key that is read');
			Assert.isFalse(WorkflowStates.reads(second, 'key'), 'the command alone reads no context');
			Assert.same(['said' => '{{stdout}}'], second.contextSet);
			Assert.same(['last', 'second', 'second'], [ for (code in [3, 0, 1]) WorkflowStates.nextOf(first, code) ]);
			Assert.same(['last', 'first'], [ for (code in [0, 1]) WorkflowStates.nextOf(second, code) ]);
			Assert.same(['second', 'last'], WorkflowStates.targetsOf(first));
			Assert.equals('told\n', WorkflowStates.shell(first).env('KEY', 'told').check().out);
		}));
	}

	@:pin('control')
	@:killer('M-WORKFLOW-STATES-REFUSAL-UNREAD')
	public function testAFileTheLoaderRefusesIsNoEmptyWorkflow(): Void {
		WorkflowExec.withEngine(root -> withFile(TWO.replace('default: second', 'default: nowhere'), file -> {
			var said: String = '';
			try
				WorkflowStates.of(root, file)
			catch (exception: haxe.Exception)
				said = exception.message;
			Assert.stringContains('nowhere', said);
		}));
	}

	@:pin('control')
	@:killer('M-WORKFLOW-STATES-NOTE-NAMES-THE-HELPER')
	public function testWithNoEngineATestSaysThatItReadNothing(): Void {
		var given: Int = 0;
		final said: String = CliFixture.captureStderr(
			() -> CliFixture.withEnv('WF_PLUGIN_ROOT', '', () -> WorkflowStates.with('.claude/workflows/release.yaml', _ -> given++))
		);
		Assert.equals(0, given);
		Assert.stringContains('testWithNoEngineATestSaysThatItReadNothing skipped: WF_PLUGIN_ROOT names no workflow engine', said);
	}

	/** Gives `body` a workflow file with the text `text`, in a folder of its own. */
	private static function withFile(text: String, body: (file: String) -> Void): Void {
		TempDir.with(dir -> {
			final file: String = '${FileSystem.fullPath(dir.path)}/two.yaml';
			File.saveContent(file, text);
			body(file);
		});
	}

}
