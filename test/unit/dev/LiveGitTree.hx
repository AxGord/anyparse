package unit.dev;

import devkit.Cmd.cmd;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
 * A scratch git work tree: a downstream checkout the tests of `FrozenSnapshot` and the `frozen` row read, or the repository a
 * composed mutation build is planned in.
 */
@:nullSafety(Strict) final class LiveGitTree {

	/** A work tree in `dir` holding one committed file `a.hx`. */
	public static function make(dir: TempDir): String {
		final live: String = dir.file('live');
		FileSystem.createDirectory(live);
		File.saveContent(Path.join([live, 'a.hx']), 'class A {}\n');
		cmd('git init -q -b main').at(live).check();
		commit(live, 'base');
		return live;
	}

	/** Commit everything in `live`. */
	public static function commit(live: String, message: String): Void {
		cmd('git add -A').at(live).check();
		cmd('git -c user.name=t -c user.email=t@t commit -q -m $message').at(live).check();
	}

	/** A repository holding `source` as `src/Cuts.hx`, and in `dir` the plan of one arm per cut, numbered from 1. */
	public static function plannedTree(dir: TempDir, source: String, cuts: Array<{ select: String, find: String, by: String }>): String {
		final tree: String = make(dir);
		FileSystem.createDirectory(Path.join([tree, 'src']));
		File.saveContent(Path.join([tree, 'src/Cuts.hx']), source);
		File.saveContent(Path.join([tree, 'test-js-common.hxml']), '-cp src\n-lib hxnodejs\n-main Cuts\n');
		commit(tree, 'fixture');
		for (i => cut in cuts) File.saveContent(dir.file('$i.new'), source.replace(cut.find, cut.by));
		File.saveContent(
			dir.file('plan'), [ for (i => cut in cuts) '${i + 1}\tsrc/Cuts.hx\tFnMember:${cut.select}\t${dir.file('$i.new')}\n' ].join('')
		);
		File.saveContent(dir.file('names'), [ for (i in 1...cuts.length + 1) '$i auto.$i\n' ].join(''));
		return tree;
	}

}
