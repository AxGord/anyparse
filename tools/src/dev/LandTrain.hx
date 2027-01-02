package dev;

import anyparse.grammar.json.JsonFormat;
import anyparse.proc.ProcessLiveness;
import anyparse.util.Compare;
import devkit.Cmd.cmd;
import haxe.Exception;
import haxe.io.Path;
import js.Node;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/** Where a landing stands. */
enum abstract LandState(String) to String {

	/** It is being made or judged. */
	final Open = 'open';

	/** Every step before the one that moves main has passed. */
	final Judged = 'judged';

	/** Main was moved to it, whatever a later step said. */
	final Landed = 'landed';

	/** It ended without moving main. */
	final Failed = 'failed';

}

/** One landing, as the others read it. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef LandRecord = {

	final slice: String;
	final pid: Int;

	/** When it took the land lock, in milliseconds since the epoch. */
	final opened: Float;

	/** The commit it stands on. */
	final stands: String;

	/** The commit its battery judges; absent until it is made. */
	final ?candidate: String;

	final state: LandState;

	/** The commit main got, another one than `candidate` when the candidate was picked onto a main that had moved on. */
	final ?landed: String;

}

/** A commit on main that waits for the landings in flight to end. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef WaitingCommit = { final paths: String; final pid: Int; final since: Float; }

@:build(anyparse.macro.Build.buildParser(dev.LandTrain.LandRecord))
@:nullSafety(Strict) private class LandRecordParser {}

/**
 * The text of a `LandRecord` as its file holds it.
 */
@:build(anyparse.macro.Build.buildWriter(dev.LandTrain.LandRecord, anyparse.format.WriteOptions))
@:nullSafety(Strict) class LandRecordWriter {}

@:build(anyparse.macro.Build.buildParser(dev.LandTrain.WaitingCommit))
@:nullSafety(Strict) private class WaitingCommitParser {}

/**
 * The text of a `WaitingCommit` as its file holds it.
 */
@:build(anyparse.macro.Build.buildWriter(dev.LandTrain.WaitingCommit, anyparse.format.WriteOptions))
@:nullSafety(Strict) class WaitingCommitWriter {}

/**
 * The one answer to "which landings of this repository are in flight, and who goes first when a commit on main and a landing
 * meet". Each landing keeps one record of itself (`during`) and each commit that waits for them one mark (`givingWay`), beside
 * the repository's objects, where every worktree finds them and no status lists them. They are written by a rename, and what
 * decides on them asks under the land lock. A commit waits without the lock while a landing is in flight, since that landing needs
 * the lock to end; a landing that has not opened yet lets the waiting commit go first, so a full queue never starves it.
 */
@:nullSafety(Strict) final class LandTrain {

	/** The age past which an unended record is no longer believed: its pid may be another process by then. */
	private static inline final LONGEST_MS: Float = LandHold.HELD_SECONDS * 1000.0;

	/** The directory under the repository's git directory. */
	private static final DIR: String = 'anyparse-landings';

	private static final EXTENSION: String = 'json';

	/** The records of the landings, one file each. */
	public final landings: String;

	/** The marks of the waiting commits, one file each. */
	public final commits: String;

	/** Writes the record of this process's landing in the state given; nothing before it opens. */
	private var _tell: LandState -> Void = _ -> {};

	/** The landings of `repo`, whichever of its worktrees that is. */
	public function new(repo: String) {
		final git: String = cmd('git -C $repo rev-parse --path-format=absolute --git-common-dir').run().check().out.trim();
		landings = Path.join([git, DIR, 'landings']);
		commits = Path.join([git, DIR, 'commits']);
	}

	/** Every landing on record. One that never ended and whose process is gone reads as failed. */
	public function records(): Array<LandRecord> {
		return documents(landings, LandRecordParser.parse).map(settled);
	}

	/** The landing in flight a commit on main waits for, as a sentence, or null when none is. */
	public function inFlight(): Null<String> {
		final first: Null<LandRecord> = records().filter(record -> !ended(record))[0];
		return first == null ? null : 'the landing of ${first.slice} (pid ${first.pid}) is in flight';
	}

	/** The waiting commit a landing lets go first, as a sentence, or null when none waits. */
	public function commitWaiting(): Null<String> {
		final first: Null<WaitingCommit> = documents(commits, WaitingCommitParser.parse).filter(mark -> running(mark.pid, mark.since))[0];
		return first == null ? null : 'the commit of `${first.paths}` (pid ${first.pid}) waits to go on main first';
	}

	/** What a landing whose caller holds the lock has ahead of it, or null: either needs that lock, so waiting for it never ends. */
	public function ahead(): Null<String> {
		return inFlight() ?? commitWaiting();
	}

	/**
	 * `work`, the steps of the landing of `slice` made in `candidate`, on record from before the first to after the last: the record
	 * ends on every exit, a throw included, as landed when `candidate` moved main and as failed otherwise. Called under the land lock.
	 */
	public function during(slice: String, candidate: LandCandidate, work: () -> Void): Void {
		final pid: Int = Node.process.pid;
		final opened: Float = Date.now().getTime();
		_tell = state -> publish(
			fileOf(slice, pid),
			LandRecordWriter.write({
				slice: slice,
				pid: pid,
				opened: opened,
				stands: candidate.stand(),
				candidate: candidate.rebasedFrom ?? candidate.commit,
				state: state,
				landed: candidate.advanced ? candidate.commit : null
			}, JsonFormat.instance.compactWriteOptions)
		);
		_tell(Open);
		prune();
		ending(work, () -> _tell(candidate.advanced ? Landed : Failed));
	}

	/** The candidate commit of this process's landing is made. */
	public function made(): Void {
		_tell(Open);
	}

	/** Every step of this process's landing that judges its candidate has passed. */
	public function judged(): Void {
		_tell(Judged);
	}

	/**
	 * `work`, the commit of `paths`, run through `hold`, which takes the land lock for it once what it is handed answers null
	 * (`LandLock.holdUnless`). The first landing that keeps the commit waiting has it leave its mark, which goes under the lock with
	 * the end of `work`, and on every other exit of `hold`.
	 */
	public function givingWay<T>(paths: String, hold: (blocked: () -> Null<String>, work: () -> T) -> T, work: () -> T): T {
		final pid: Int = Node.process.pid;
		final mark: String = markOf(pid);
		var marked: Bool = false;
		function lift(): Void {
			if (FileSystem.exists(mark)) FileSystem.deleteFile(mark);
		}
		final blocked: () -> Null<String> = () -> {
			final landing: Null<String> = inFlight();
			if (landing != null && !marked) {
				marked = true;
				publish(
					mark,
					WaitingCommitWriter.write(
						{ paths: paths, pid: pid, since: Date.now().getTime() }, JsonFormat.instance.compactWriteOptions
					)
				);
			}
			landing;
		};
		return ending(() -> hold(blocked, ending.bind(work, lift)), lift);
	}

	/**
	 * Takes off the ended records but those of a candidate a landing in flight stands on, which still has to learn what main got, and
	 * the marks of the commits whose process is gone.
	 */
	private function prune(): Void {
		final all: Array<LandRecord> = records();
		final stood: Array<String> = [ for (record in all) if (!ended(record)) record.stands ];
		for (record in all) {
			final candidate: Null<String> = record.candidate;
			if (ended(record) && (candidate == null || !stood.contains(candidate))) FileSystem.deleteFile(fileOf(record.slice, record.pid));
		}
		for (mark in documents(commits, WaitingCommitParser.parse)) if (!running(mark.pid, mark.since))
			FileSystem.deleteFile(markOf(mark.pid));
	}

	private function fileOf(slice: String, pid: Int): String {
		return Path.join([landings, '$slice-$pid.$EXTENSION']);
	}

	private function markOf(pid: Int): String {
		return Path.join([commits, '$pid.$EXTENSION']);
	}

	/** `record`, as failed when it never ended and its process is gone. */
	private static function settled(record: LandRecord): LandRecord {
		return ended(record) || running(record.pid, record.opened) ? record : {
			slice: record.slice,
			pid: record.pid,
			opened: record.opened,
			stands: record.stands,
			candidate: record.candidate,
			state: Failed
		};
	}

	/** Whether the landing has ended. */
	private static function ended(record: LandRecord): Bool {
		return record.state == Landed || record.state == Failed;
	}

	/** Whether the process that wrote at `since` still runs. */
	private static function running(pid: Int, since: Float): Bool {
		return Date.now().getTime() - since < LONGEST_MS && ProcessLiveness.alive(pid);
	}

	/** The documents of `dir` as `parse` reads them, in name order; one that goes while it is read, or is none, is left out. */
	private static function documents<T>(dir: String, parse: String -> T): Array<T> {
		if (!FileSystem.exists(dir)) return [];
		final names: Array<String> = FileSystem.readDirectory(dir).filter(name -> Path.extension(name) == EXTENSION);
		names.sort(Compare.compareString);
		final read: Array<T> = [];
		for (name in names)
			try read.push(parse(File.getContent(Path.join([dir, name])))) catch (exception: Exception) {} // noqa: swallowed-exception
		return read;
	}

	/** `text` as the whole of `path`, renamed into place. */
	private static function publish(path: String, text: String): Void {
		FileSystem.createDirectory(Path.directory(path));
		final staged: String = '$path.tmp';
		File.saveContent(staged, text);
		FileSystem.rename(staged, path);
	}

	/** What `work` answers, `end` run after it whatever it does. */
	private static function ending<T>(work: () -> T, end: () -> Void): T {
		final answer: T = try {
			work();
		} catch (exception: Exception) {
			end();
			throw exception;
		};
		end();
		return answer;
	}

}
