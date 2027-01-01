package unit.dev;

import devkit.Result;
import sys.FileSystem;
import sys.io.File;
import unit.dev.WorkflowStates.WorkflowState;

/** A round an agent ends: the step that counts that agent, and the step that reads how the round ended. */
private typedef AgentRound = {

	final file: String;

	/** The step every transition of the round enters first. */
	final count: String;

	/** The step that reads the round's own record and routes. */
	final end: String;

	/** The key that holds the agent's id. */
	final agent: String;

	/** The key the count writes. */
	final tokens: String;

}

/**
 * An agent's hand-back alone ends its round: the workflow reads the agent's context size itself, so no transition waits for a
 * number that a second notice would bring, and an agent it cannot count is `-`, never a number.
 */
@:nullSafety(Strict) final class AgentCountRouteTest extends Test {

	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';

	private static final ROUNDS: Array<AgentRound> = [
		{
			file: PIPELINE,
			count: 'worker_tokens',
			end: 'worker_end',
			agent: 'worker_agent',
			tokens: 'tokens_worker'
		},
		{
			file: PIPELINE,
			count: 'review_tokens',
			end: 'review_end',
			agent: 'reviewer_agent',
			tokens: 'tokens_review'
		},
		{
			file: '.claude/workflows/research-task.yaml',
			count: 'verify_tokens',
			end: 'verify_end',
			agent: 'verifier_agent',
			tokens: 'tokens_review'
		}
	];

	/** The engine's reader of an agent's transcript, for the one agent it knows. */
	private static final READER: String = 'exports.agentReadingOf = id => id === "a1b2" ? { activeAt: 1, context: 193445 } : {};\n';

	@:pin('guard')
	public function testEveryAnswerOfAnAgentGoesThroughTheCountToTheEndOfItsRound(): Void {
		WorkflowExec.withEngine(root -> for (round in ROUNDS) {
			final states: Map<String, WorkflowState> = WorkflowStates.of(root, round.file);
			var entered: Int = 0;
			for (name => state in states) for (label => target in state.transitions) {
				utest.Assert.notEquals(round.end, target, '$name.$label goes on with no count of the agent');
				if (target == round.count) entered++;
			}
			utest.Assert.isTrue(entered > 0, '${round.count} is entered by some transition');
			final count: Null<WorkflowState> = states[round.count];
			if (count == null) {
				utest.Assert.fail('${round.file} has no ${round.count}');
				continue;
			}
			// One line, not the whole stdout: the land takes a count with a line end in it for no number.
			utest.Assert.equals('{{stdout_lines.0}}', count.contextSet[round.tokens], '${round.count} writes ${round.tokens}');
			utest.Assert.isTrue(WorkflowStates.reads(count, round.agent), '${round.count} counts ${round.agent}');
			for (code in [0, 1]) utest.Assert.equals(round.end, WorkflowStates.nextOf(count, code), '${round.count} exit $code');
		});
	}

	@:pin('guard')
	public function testACountIsTheAgentsContextOrADashAndNeverStopsTheRound(): Void {
		WorkflowExec.withEngine(root -> TempDir.with(dir -> {
			final engine: String = dir.file('engine');
			FileSystem.createDirectory('$engine/build');
			File.saveContent('$engine/build/spend.js', READER);
			for (round in ROUNDS) {
				final count: Null<WorkflowState> = WorkflowStates.of(root, round.file)[round.count];
				if (count == null) {
					utest.Assert.fail('${round.file} has no ${round.count}');
					continue;
				}
				for (reading in [
					{ agent: 'a1b2', engine: engine, says: '193445' },
					{ agent: 'c3d4', engine: engine, says: '-' },
					{ agent: '', engine: engine, says: '-' },
					{ agent: 'a1b2', engine: dir.file('nowhere'), says: '-' }
				]) {
					final ran: Result = WorkflowStates.shell(count)
						.env('WF_PROJECT_ROOT', Sys.getCwd())
						.env('WF_PLUGIN_ROOT', reading.engine)
						.env('AGENT', reading.agent)
						.run();
					utest.Assert.equals(0, ran.status, ran.err);
					utest.Assert.equals('${reading.says}\n', ran.out, '${round.count} of "${reading.agent}"');
				}
			}
		}));
	}

}
