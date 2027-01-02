package dev;

import dev.BaseBranch.BaseGot;
import dev.GateReuse.GateFacts;
import dev.Land.LandOptions;
import dev.Land.LandStep;
import devkit.Cmd.cmd;
import devkit.Lease;
import devkit.Result;
import devkit.Summary;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/** What `dev land --cloud` is given beside the branch. */
typedef CloudAsk = {

	/** The directory holding what the cloud session returned: `GateReuse.FILE`, `GateReuse.SWEEP`, `LandCloud.PATCH`. */
	var dir: String;

	/** The private downstream trees the `infra4` row lints (`--warm-infra`). */
	var infra: Array<String>;

	/** The rows whose failure the land waives (`--allow`), of which this one takes its own. */
	var allow: Array<String>;

}

/**
 * The one answer to "may this machine land a commit a slice gate judged on another machine, and which rows does it run itself":
 * it may when main holds the commit the record names as its base and the branch is the very tree the record judged over that
 * base, under the same compiler, node and corpus fork; it runs the rows a checkout with nothing private skips
 * (`PrivateDeclaration`), over the candidate and before main moves. Which battery rows the record stands for once main moved
 * is `GateReuse`'s to say, as for any land. The record is taken from the directory the caller names, never from the change it
 * stands for.
 */
@:nullSafety(Strict) final class LandCloud {

	/** The gated commit as `git format-patch -1 --stdout --binary` prints it; unread when the branch exists. */
	public static final PATCH: String = 'slice.patch';

	/**
	 * The script that installs what a cloud machine gates with; a refusal over the node names it.
	 */
	public static final SETUP: String = 'tools/cloud/setup.sh';

	/** The constant of `SETUP` that names the node version of a cloud machine. */
	public static final NODE_PIN: String = 'NODE_VERSION';

	/** What recording the baseline of the `infra4` row (a build and a lint of every infra tree) may take before it is killed. */
	private static inline final BASELINE_TIMEOUT_MS: Int = 2 * 60 * 60 * 1000;

	private static final SCRUB_ROW: String = 'scrub';
	private static final INFRA_ROW: String = 'infra4';

	/** The gate rows this machine runs, by the names `--allow` takes. */
	public static final ROWS: Array<String> = [SCRUB_ROW, INFRA_ROW];

	/** The record offered to the battery: the cloud's, its snapshot named where it lies here. */
	public final record: String;

	private final _repo: String;
	private final _branch: String;

	/** The logs of the rows this machine runs, a directory of their own inside the land's. */
	private final _logs: String;

	private final _ask: CloudAsk;

	/** The land's candidate, which holds the commit it stands on. */
	private final _candidate: LandCandidate;

	/** The land's table. */
	private final _summary: Summary;

	private function new(options: LandOptions, ask: CloudAsk, candidate: LandCandidate, summary: Summary) {
		_repo = options.repo;
		_branch = options.branch;
		_logs = Path.join([FileSystem.absolutePath(options.logs), 'cloud']);
		_ask = ask;
		_candidate = candidate;
		_summary = summary;
		record = Path.join([_logs, GateReuse.FILE]);
	}

	/**
	 * The record refused or taken, and the branch made from the patch when there is none; a refusal leaves no branch of its
	 * making.
	 */
	private function admit(): Outcome {
		final offered: String = Path.join([_ask.dir, GateReuse.FILE]);
		final read: Null<GateRecord> = GateReuse.read(offered);
		if (read == null) return Failed('no gate record at $offered');
		final gate: GateRecord = read;
		final onto: String = _candidate.stand();
		return switch rootOf(gate, onto, PrivateDeclaration.declared(), base -> TolerantPaths.ancestor(_repo, base, onto)) {
			case NotGot(why): Failed(why);
			case Got(base): admitOn(gate, base);
		};
	}

	/** Leaves the record for the battery, its snapshot the one lying beside it here or none, and says what it stands for. */
	private function take(gate: GateRecord, base: String): Void {
		final sweep: String = Path.join([FileSystem.fullPath(_ask.dir), GateReuse.SWEEP]);
		gate.sweep = gate.sweep != null && FileSystem.exists(sweep) ? sweep : null;
		FileSystem.createDirectory(_logs);
		GateReuse.write(record, gate);
		final waived: String = gate.allow.length == 0 ? '' : ', waived there: ${gate.allow.join(', ')}';
		final now: String = _candidate.stand();
		final moved: String = now == base ? '' : ', main moved on to ${GateTree.short(now)} since';
		_summary.detail('gated elsewhere as ${GateTree.short(gate.tip ?? '')} on ${GateTree.short(base)}$moved$waived');
	}

	/**
	 * The commit the patch makes on `base`, the gate's own, by this machine's git user, in a tree of its own that is dropped again.
	 */
	private function applied(base: String): BaseGot<String> {
		final patch: String = Path.join([_ask.dir, PATCH]);
		return FileSystem.exists(patch)
			? inBase(tree -> {
				for (words in [
					['checkout', '--quiet', '--detach', base],
					['am', '--keep-cr', FileSystem.fullPath(patch)],
					['commit', '--quiet', '--amend', '--no-edit', '--reset-author']
				]) {
					final run: Result = tree.git(words);
					if (!run.ok) return NotGot('the patch does not apply: ${run.firstError()}');
				}
				return Got(tree.git(['rev-parse', 'HEAD']).out.trim());
			})
			: NotGot('no branch `$_branch` here and no patch at $patch');
	}

	/**
	 * The `infra4` row over the candidate. A slice that moved rule code is compared with the base engine's lints of the infra
	 * trees, recorded here as a `--baseline` run over the base records them.
	 */
	private function infra(): Outcome {
		if (gateOf(_candidate.tree).ruleCodeMoved()) {
			if (_ask.infra.length == 0) return NotRun('rule code moved and no infra tree is named — pass --warm-infra <dir>');
			switch inBase(baseline) {
				case NotGot(why):
					return NotRun(why);
				case Got(_):
			}
		}
		// a gate tree reads its baseline when it is made
		final compared: GateTree = gateOf(_candidate.tree);
		// the logs outlive an attempt: why an earlier land found no base lint is never this one's
		BaseLint.reset(compared);
		return judged(INFRA_ROW, compared, gate -> new GateLint(gate, true, Lease.ofEnvironment()).infraOutcome());
	}

	/** The baseline of the base in `tree`, left in the logs of these rows; answers its transcript. */
	private function baseline(tree: LandCandidate): BaseGot<String> {
		final flags: Array<String> = _ask.infra.map(dir -> '--infra-tree=$dir');
		final script: String = Path.join([_repo, 'bin/dev.js']);
		final run: Result = cmd('node $script slice-gate ${tree.tree} --baseline --logs $_logs $flags').timeout(BASELINE_TIMEOUT_MS).run();
		final log: String = Path.join([_logs, 'baseline.log']);
		File.saveContent(log, run.out + run.err);
		return run.ok ? Got(log) : NotGot('no baseline of the infra trees: ${run.firstError()} — $log');
	}

	/** `body` over a detached tree of the commit the landing stands on, dropped after it. */
	private function inBase(body: LandCandidate -> BaseGot<String>): BaseGot<String> {
		final tree: LandCandidate = new LandCandidate(_repo, Path.join([_logs, 'base']), _candidate.stand());
		return switch tree.open() {
			case Passed:
				final got: BaseGot<String> = body(tree);
				tree.drop();
				got;
			case Failed(why), NotRun(why), Skipped(why): NotGot(why);
		};
	}

	/** The gate over `tree` against the commit the landing stands on, its logs and readings beside the land's. */
	private function gateOf(tree: String): GateTree {
		return new GateTree({
			tree: tree,
			logs: _logs,
			baseline: false,
			base: _candidate.stand(),
			frozen: [],
			infra: _ask.infra,
			arms: [],
			allow: _ask.allow,
			allowArms: [],
			noArms: true,
			threads: null,
			run: 'land'
		});
	}

	/**
	 * The verdict of the row `name` over `gate`: its note goes into the land's table, the lines that decide a red one into a file
	 * its failure names, and a failure `--allow` names is waived.
	 */
	private function judged(name: String, gate: GateTree, row: GateTree -> Outcome): Outcome {
		final outcome: Outcome = gate.summary.time(name, () -> row(gate));
		final file: String = gate.log('$name-excerpt.txt');
		// `time` ran the one step of this gate's table
		final step: Step = gate.summary.steps()[0];
		_summary.detail(step.note);
		final quoted: Outcome = switch outcome {
			case Failed(why):
				File.saveContent(file, step.excerpt.join('\n') + '\n');
				Failed('$why — $file');
			case other: other;
		};
		return Battery.waive(name, _ask.allow, quoted, _summary.detail);
	}


	private function git(words: Array<String>): Result {
		return cmd('git -C $_repo $words').run();
	}

	/**
	 * The branch, or the commit the patch makes, held to the record `gate`: the very tree over the very `base` it judged. What main
	 * took since is no part of this; the pick joins the two and the battery judges them.
	 */
	private function admitOn(gate: GateRecord, base: String): Outcome {
		final known: Bool = git(['rev-parse', '-q', '--verify', 'refs/heads/$_branch']).ok;
		final tip: BaseGot<String> = known ? Got(_branch) : applied(base);
		return switch tip {
			case NotGot(why): Failed(why);
			case Got(rev):
				final facts: GateFacts = GateReuse.factsOf(_repo, true, false, null, rev);
				final parent: String = git(['rev-parse', '$rev^']).out.trim();
				// the pick takes the branch's change, so the gated tree over another parent would land a change no gate saw
				final uprooted: Null<String> = parent == base
					? null : '`$_branch` grew from ${GateTree.short(parent)}, the gate ran on base ${GateTree.short(base)}';
				final refused: Null<String> = uprooted ?? GateReuse.refusal(gate, facts);
				// a red land leaves the branch it made, so the patch of a later round finds an older one here
				final remedy: String = if (known && (facts.tree != gate.tree || uprooted != null))
					'`$_branch` is not the gated commit: `git branch -D $_branch`, and the returned patch makes it anew'
				else if (gate.node == facts.node)
					'gate the slice again'
				else
					'set $NODE_PIN in $SETUP to ${facts.node}, have the cloud environment rebuilt, and gate the slice again';
				if (refused != null) return Failed('$refused — $remedy');
				if (!known) {
					final made: Result = git(['branch', _branch, rev]);
					if (!made.ok) return Failed(made.firstError());
				}
				take(gate, base);
				Passed;
		};
	}

	/** The gate of another machine the landing of `options` in `candidate` is offered, or null when the slice was gated here. */
	public static function of(options: LandOptions, candidate: LandCandidate, summary: Summary): Null<LandCloud> {
		final ask: Null<CloudAsk> = options.cloud;
		return ask == null ? null : new LandCloud(options, ask, candidate, summary);
	}

	/** The step that refuses or takes the record of `cloud`, before the branch is read; none without one. */
	public static function admission(cloud: Null<LandCloud>): Array<LandStep> {
		return cloud == null ? [] : [{ name: 'cloud', step: cloud.admit }];
	}

	/** The rows this machine runs for `cloud` over the committed candidate; none without one. */
	public static function ownRows(cloud: Null<LandCloud>): Array<LandStep> {
		if (cloud == null) return [];
		final held: LandCloud = cloud;
		return [
			{ name: SCRUB_ROW, step: () -> held.judged(SCRUB_ROW, held.gateOf(held._candidate.tree), ScrubRow.outcome) },
			{ name: INFRA_ROW, step: held.infra }
		];
	}

	/**
	 * The commit the gate of `gate` ran on, or why its record admits no landing onto the commit `head` whatever its branch holds:
	 * `declared` is whether this machine has nothing private, `holds` whether the history of `head` has a commit.
	 */
	public static function rootOf(gate: GateRecord, head: String, declared: Bool, holds: String -> Bool): BaseGot<String> {
		final base: Null<String> = gate.base;
		return if (declared)
			NotGot('${PrivateDeclaration.VAR}=none: this machine cannot run the rows the cloud skipped')
		else if (!gate.passed)
			NotGot('the gate of ${GateTree.short(gate.tree)} failed')
		else if (base == null || gate.tip == null)
			NotGot('the gate record names no base and tip — an older gate wrote it')
		else if (holds(base))
			Got(base)
		else
			NotGot(
				'the gate ran on base ${GateTree.short(base)}, which main at ${GateTree.short(head)}'
				+ ' does not hold — gate the slice again on it'
			);
	}

}
