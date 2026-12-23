package dev;

import anyparse.query.format.json.HaxelibJsonParser;
import devkit.Args;
import devkit.Cmd.cmd;
import devkit.Result;
import devkit.TempDir;
import devkit.TreeFiles;
import haxe.Exception;
import haxe.io.Bytes;
import haxe.io.BytesInput;
import haxe.io.Path;
import haxe.zip.Reader;
import js.Node;
import js.node.Buffer;
import js.node.Zlib;
import sys.FileSystem;
import sys.io.File;

using StringTools;
using Lambda;

/** What a check of a package says: whether the package holds, and the one line that says why. */
typedef PackVerdict = { final ok: Bool; final text: String; }

/**
 * `dev haxelib-pack <zip>` writes the haxelib package of anyparse, the library's sources and what a build of `apq` reads, from
 * the commit a tree stands on. `dev haxelib-pack --check <zip>` builds `apq` from the unpacked package and nothing else, with
 * the compiler on PATH or the one `--haxe` names, and runs it. The one answer to "which files make up the haxelib package,
 * and does apq build from those files alone".
 */
@:nullSafety(Strict) final class HaxelibPack {

	public static inline final USAGE: String =
		'usage: dev haxelib-pack <zip> [--repo <tree>] | dev haxelib-pack --check <zip> [--haxe <compiler>]';

	/**
	 * The files of the package, and the whole of it; a path ending in `/` stands for every file below that directory. A file no
	 * build reads (the readme, a license) is named by itself: only its own row here tells the check that it is missing.
	 */
	public static final PATHS: Array<String> = [
		'haxelib.json',
		'README.md',
		'LICENSE',
		'src/',
		'bin/apq-npm.hxml',
		'bin/apq-js-common.hxml',
		'bin/apq-launch-common.hxml',
		'bin/apq-npm-common.hxml',
		'tools/npm-shebang.txt',
		'tools/src/run/apq.cmd',
		'tools/vendor/mermaid-11.17.2/LICENSE',
		'tools/vendor/mermaid-11.17.2/mermaid.zz'
	];

	/** The file of the package no commit holds, at its root: the script `haxelib run` starts, which `pack` builds with `RUN_BUILD`. */
	public static final RUN_SCRIPT: String = 'run.n';

	/** The build of `RUN_SCRIPT`. */
	private static final RUN_BUILD: String = 'run.hxml';

	/** The library the build needs beside the package: haxelib installs it, the package does not carry it. */
	private static final BUILD_LIBRARY: String = 'hxnodejs';

	/** The file the build makes and the check runs. The package lists no built engine, so one standing here is of this build. */
	private static final ENTRY: String = 'bin/apq-npm.js';

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		final checking: Bool = args.flag('--check');
		final compiler: Null<String> = args.option('--haxe');
		final repo: Null<String> = args.option('--repo');
		final zip: String = args.positionals(['<zip>'])[0];
		if (!checking) {
			if (compiler != null) throw new UsageError('--haxe names the compiler of --check');
			pack(Repo.resolve(repo), zip, PATHS);
			Sys.println('haxelib-pack: wrote $zip');
			return 0;
		}
		if (repo != null) throw new UsageError('--check reads the package alone, not a --repo');
		final verdict: PackVerdict = check(zip, compiler ?? 'haxe');
		final line: String = 'haxelib-pack: ${verdict.text}';
		if (!verdict.ok) {
			Sys.stderr().writeString('$line\n');
			return 1;
		}
		Sys.println(line);
		return 0;
	}

	/**
	 * Write `paths` of the commit `repo` stands on into the archive `zip`, with the `RUN_SCRIPT` built from that same commit:
	 * an uncommitted or untracked file never ships, and a path the commit does not hold fails the call. Line endings are the
	 * committed ones on every machine.
	 */
	public static function pack(repo: String, zip: String, paths: Array<String>): Void {
		TempDir.with(dir -> {
			final sources: String = dir.file('sources.zip');
			final root: String = dir.file('sources');
			archive(repo, sources, [RUN_BUILD, 'src/', 'tools/src/'], []);
			unpack(sources, root);
			cmd('haxe $RUN_BUILD').at(root).check();
			archive(repo, zip, paths, ['--add-file=${Path.join([root, RUN_SCRIPT])}']);
		});
	}

	/**
	 * Whether the package `zip` is whole and `compiler` builds from it, in a directory holding nothing else, an `apq` that
	 * answers the package's own version. A compiler reads `HAXE_STD_PATH` before the standard library beside it.
	 */
	public static function check(zip: String, compiler: String): PackVerdict {
		return TempDir.with(dir -> checkIn(dir.file('package'), zip, compiler));
	}

	/** Write every file of the archive `zip` under the directory `root`, which it creates; an entry leading out of it is refused. */
	public static function unpack(zip: String, root: String): Void {
		for (entry in Reader.readZip(new BytesInput(File.getBytes(zip)))) if (Path.withoutDirectory(entry.fileName) != '') {
			final path: String = Path.join([root, entry.fileName]);
			if (!path.startsWith(Path.addTrailingSlash(Path.normalize(root))))
				throw new Exception('$zip holds ${entry.fileName}, which leads out of the package');
			final data: Bytes = entry.data ?? Bytes.alloc(0);
			FileSystem.createDirectory(Path.directory(path));
			File.saveBytes(path, entry.compressed ? Zlib.inflateRawSync(Buffer.hxFromBytes(data)).hxToBytes() : data);
		}
	}

	/** Write `paths` of the commit `repo` stands on into the archive `zip`, with the options `more`. */
	private static function archive(repo: String, zip: String, paths: Array<String>, more: Array<String>): Void {
		final out: String = FileSystem.absolutePath(zip);
		cmd('git -C $repo -c core.autocrlf=false archive --format=zip $more -o $out HEAD -- $paths').check();
	}

	/** `check` with the package unpacked at `root`, a directory that does not exist yet. */
	private static function checkIn(root: String, zip: String, compiler: String): PackVerdict {
		unpack(zip, root);
		final files: Array<String> = TreeFiles.below(root, '', _ -> true);
		final listed: Array<String> = PATHS.concat([RUN_SCRIPT]);
		final missing: Array<String> = listed.filter(path -> !files.exists(covers.bind(path)));
		if (missing.length > 0) return { ok: false, text: '$zip lacks ${missing.join(', ')}' };
		final unlisted: Array<String> = files.filter(file -> !listed.exists(path -> covers(path, file)));
		if (unlisted.length > 0)
			return { ok: false, text: '$zip holds ${unlisted[0]}, which the package does not list (${unlisted.length} such in all)' };
		if (!cmd('haxelib libpath $BUILD_LIBRARY').at(root).run().ok)
			return {
				ok: false,
				text: 'the build needs the haxelib $BUILD_LIBRARY, which is not installed: run `haxelib install $BUILD_LIBRARY`'
			};
		final haxe: String = Path.directory(compiler) == '' ? compiler : FileSystem.absolutePath(compiler);
		final version: String = cmd('$haxe -version').check().out.trim();
		final build: Result = cmd('$haxe bin/apq-npm.hxml').at(root).run();
		if (!build.ok) return { ok: false, text: 'apq does not build from $zip with Haxe $version: ${build.firstError()}' };
		if (!FileSystem.exists(Path.join([root, ENTRY]))) return { ok: false, text: 'the build of $zip succeeded and wrote no $ENTRY' };
		final expected: Null<String> = HaxelibJsonParser.parse(File.getContent(Path.join([root, 'haxelib.json']))).version;
		final run: Result = cmd('${Node.process.execPath} $ENTRY --version').at(root).run();
		final answer: String = run.out.trim();
		return run.ok && answer == expected
			? { ok: true, text: 'apq $answer builds from $zip with Haxe $version' }
			: { ok: false, text: 'the apq built from $zip does not answer version $expected and exit 0: ${run.firstError()}' };
	}

	/** Whether the listed `path` stands for the package's `file`. */
	private static function covers(path: String, file: String): Bool {
		return path.endsWith('/') ? file.startsWith(path) : file == path;
	}

}
