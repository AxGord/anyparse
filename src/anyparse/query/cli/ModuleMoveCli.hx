package anyparse.query.cli;

import anyparse.check.ConfigNotes;
import anyparse.check.LintConfig;
import anyparse.query.CachingGrammarPlugin.ResolutionScope;
import anyparse.query.ConfigFinder.ConfigChain;
import anyparse.query.ExitCode.*;
import anyparse.query.ModuleMove.ModuleMoveOutcome;
import anyparse.query.ModuleMove.ModuleMoveResult;
import anyparse.query.ModuleMove.ModuleRelocation;
import anyparse.query.ModulePathTokens.ModuleRename;
import anyparse.query.MoveDeclaration.MoveDeclarationData;
import anyparse.query.MoveSymbol.MoveChange;
import anyparse.query.TypePathRegistries.TypePathRegistry;
import anyparse.query.cli.command.LintCommand;
import anyparse.query.cli.command.MoveCommand;
import anyparse.query.cli.command.RegistryFollowCommand;
import anyparse.util.Compare;
import haxe.ds.Either;
import haxe.io.Path;

using Lambda;

/** Parsed `apq move <file>... --to <dir>` options. */
private typedef ModuleMoveOpts = {
	final moves: Array<ModuleRelocation>;
	final scopes: Array<String>;
	final write: Bool;
	final verify: Bool;
	final mirror: Bool;
	final lang: String;
}

/** The file contents a written relocation replaced, the files and the directories (deepest first) it created — what a rollback restores. */
private typedef WrittenState = {
	final restore: Array<{ path: String, content: String }>;
	final created: Array<String>;
	final dirs: Array<String>;
}

/**
 * `apq move <file>... --to <dir> [<file>... --to <dir>]... [--scope <dir>]... [--write] [--verify] [--no-mirror]` — the
 * module form of `move`: whole modules relocated to another package by `ModuleMove`, with the project's declared texts,
 * registries, sorted lists and test mirrors read from the `move` section of its `apq.json` (`MoveDeclaration`).
 *
 * The write is all or nothing: every changed file is staged and committed together, the relocated originals deleted after.
 * A move creates and deletes files, so the typecheck after the write and the put-back of every file when it breaks a build run for
 * it by default (`WriteVerification`); `--verify` additionally refuses to write where no `compilerOracle` is configured to run it.
 */
@:nullSafety(Strict) final class ModuleMoveCli {

	/** Whether `args` ask for the module form (`--to`). */
	public static inline function isModuleForm(args: Array<String>): Bool {
		return new MoveCommand().flags().given(args, '--to');
	}

	/** Run the module form of `move`. */
	public static function run(args: Array<String>, ledger: RunLedger): Int {
		final opts: Null<ModuleMoveOpts> = parseArgs(args);
		if (opts == null) return EXIT_USAGE;
		if (opts.moves.length == 0) {
			CliIo.stderr('apq move: no module to move — give <file>... --to <dir>\n');
			return EXIT_USAGE;
		}
		final declaration: MoveDeclarationData = switch declarationFor(opts.moves[0].from) {
			case Left(message):
				CliIo.stderr('apq move: $message\n');
				return EXIT_RUNTIME;
			case Right(d): d;
		};
		final scopes: Array<String> = opts.scopes.length > 0 ? opts.scopes : declaration.scope;
		if (scopes.length == 0) {
			CliIo.stderr('apq move: no --scope given and the project declares no "move.scope"\n');
			return EXIT_USAGE;
		}
		for (m in opts.moves) if (ConfigFinder.fileExists(m.to)) {
			CliIo.stderr('apq move: ${m.to} already exists\n');
			return EXIT_RUNTIME;
		}
		final ext: String = CliArgs.sourceExtensionOf(opts.lang);
		final scopeFiles: Array<{ file: String, source: String }> = readAll(
			CliArgs.expandFor(opts.lang, scopes).paths.map(ConfigFinder.absolute)
		);
		final scopePaths: Array<String> = scopeFiles.map(e -> e.file);
		final declared: Array<String> = switch textFilesOf(declaration, ext) {
			case Left(message):
				CliIo.stderr('apq move: $message\n');
				return EXIT_RUNTIME;
			case Right(paths): paths;
		};
		final textPaths: Array<String> = declared.filter(p -> !scopePaths.contains(p));
		final strayModules: Array<String> = textPaths.filter(p -> p.endsWith(ext));
		final textFiles: Array<{ file: String, source: String }> = readAll(textPaths.filter(p -> !p.endsWith(ext)));
		final plugin: GrammarPlugin = new CachingGrammarPlugin(CliArgs.pickPlugin(opts.lang));
		// The library sources names resolve to — `resolutionLibs` and the std, read as `lint` reads them; without them a
		// name an import of a library module may bind cannot be read, and the move refuses it.
		final notes: Array<ConfigNote> = [];
		final config: LintConfig = LintConfig.discover(opts.moves[0].from, notes);
		OracleProviders.reportDrops(config, plugin, notes);
		ConfigNotes.say(ledger, notes, CliIo.stderr);
		final resolution: Null<ResolutionScope> = LintCommand.resolutionThunk(
			opts.lang, scopeFiles, [], config.resolutionLibs(), config.resolutionStd(), ledger
		);
		final result: ModuleMoveResult = ModuleMove.run({
			moves: opts.moves,
			scopeFiles: scopeFiles,
			libraryFiles: resolution == null ? [] : resolution.sources().library.entries(),
			textFiles: textFiles,
			registries: registriesOf(declaration),
			sortedLists: declaration.sortedLists,
			mirrors: opts.mirror ? declaration.mirrors : []
		}, plugin);
		return switch result {
			case Refused(reasons):
				for (r in reasons) CliIo.stderr('apq move: $r\n');
				CliIo.stderr('apq move: refused — ${reasons.length} reason(s), nothing written\n');
				EXIT_RUNTIME;
			case Moved(outcome):
				final stray: Array<String> = strayMentions(strayModules, outcome.renames);
				if (stray.length > 0) {
					for (s in stray) CliIo.stderr('apq move: $s\n');
					CliIo.stderr('apq move: refused — module text outside --scope spells a moved path, nothing written\n');
					return EXIT_RUNTIME;
				}
				emit(opts, outcome, scopeFiles, plugin, ext, ledger);
		};
	}

	/** The flags the module form of `move` reads, beyond the ones its declaration form does. */
	public static function flags(): CliFlags {
		return new CliFlags(['--no-mirror', '--verify', '--write'], ['--scope', '--to']);
	}

	/** The move declaration of the nearest `apq.json` above `file` that carries one, or an empty one. */
	public static function declarationFor(file: String): Either<String, MoveDeclarationData> {
		final chain: ConfigChain = ConfigFinder.findUpProject(file, ConfigFinder.PROJECT_ROOT_MARKERS);
		for (doc in chain.documents) switch MoveDeclaration.read(doc.content, Path.directory(doc.path)) {
			case Left(message):
				return Left('${doc.path}: "move" section: $message');
			case Right(found) if (found != null):
				return Right(found);
			case Right(_):
		}
		return Right(MoveDeclaration.empty());
	}

	/**
	 * Every declared text file: a listed file as is, a listed directory's files of a declared extension or the grammar's
	 * own `ext`; minus exclusions. `Left` names a declared entry or one-document registry that does not exist — a
	 * declaration pointing nowhere would leave the files it meant unrewritten in silence.
	 */
	private static function textFilesOf(d: MoveDeclarationData, ext: String): Either<String, Array<String>> {
		final out: Array<String> = [];
		for (entry in d.text) {
			if (!exists(entry)) return Left('the "move" section declares text "$entry", which does not exist');
			final found: Array<String> = ConfigFinder.fileExists(entry)
				? [entry]
				: [ for (e in d.textExtensions.map(x -> '.$x').concat([ext])) for (p in Glob.expand(entry, e)) p ];
			for (p in found) {
				final abs: String = ConfigFinder.absolute(p);
				if (!out.contains(abs) && !d.textExclude.exists(x -> abs == x || abs.startsWith('$x/'))) out.push(abs);
			}
		}
		// a by-package directory is created with its first record, so one not created yet holds nothing to rewrite
		for (r in d.registries) if (r.byPackage != true && RegistryFiles.of(r.file).length == 0)
			return Left('the "move" section declares registry "${r.file}", which does not exist');
		for (r in registriesOf(d)) if (!out.contains(r.file)) out.push(r.file);
		return Right(out);
	}

	/** Each of `paths` with its text. */
	private static function readAll(paths: Array<String>): Array<{ file: String, source: String }> {
		return paths.map(p -> { file: p, source: CliIo.readSourceForParse(p) });
	}

	/** One line per module OUTSIDE the scope that spells a relocated path — its references would be left unproven. */
	private static function strayMentions(paths: Array<String>, renames: Array<ModuleRename>): Array<String> {
		final out: Array<String> = [];
		for (p in paths) {
			final text: String = CliIo.readFile(p);
			for (r in renames) if (ModulePathTokens.edits(text, [r]).length > 0)
				out.push('$p spells ${r.oldPath} but is outside --scope — widen the scope to cover it');
		}
		return out;
	}

	/** Print the preview, or write the relocation. */
	private static function emit(
		opts: ModuleMoveOpts, outcome: ModuleMoveOutcome, scopeFiles: Array<{ file: String, source: String }>, plugin: GrammarPlugin,
		ext: String, ledger: RunLedger
	): Int {
		if (!opts.write) return preview(outcome);
		final notes: Array<ConfigNote> = [];
		final verifyOracles: Bool = opts.verify
			&& LintConfig.discover(outcome.moves[0].from, notes).compilerOracles(OracleProviders.of(plugin), notes).length > 0;
		ConfigNotes.say(ledger, notes, CliIo.stderr);
		if (opts.verify && !verifyOracles) {
			CliIo.stderr('apq move: --verify needs a "compilerOracle" in apq.json — nothing written\n');
			return EXIT_RUNTIME;
		}
		final originalOf: Map<String, String> = [ for (e in scopeFiles) e.file => e.source ];
		for (m in outcome.moves) originalOf[m.to] = originalOf[m.from] ?? '';
		final canonical: Array<MoveChange> = outcome.changes.map(canonicalOf.bind(_, originalOf, plugin, ext, ledger));
		write(canonical, outcome.removed);
		RegistryFollowCommand.followWrite('move', [
			for (c in canonical) if (c.file.endsWith(ext)) { path: c.file, before: originalOf[c.file] ?? c.newSource, after: c.newSource }
		], plugin, namesModuleAmong.bind(outcome.modules));
		for (i in outcome.imports) CliIo.stderr('apq move: import added: $i\n');
		CliIo.stderr('apq move: moved ${outcome.moves.length} module(s), wrote ${canonical.length} file(s)\n');
		return EXIT_OK;
	}

	/** Whether `dotted` names a module, or a member or sub-type of one, among `modules` — the project as the move left it. */
	private static function namesModuleAmong(modules: Array<String>, dotted: String): Bool {
		var path: String = dotted;
		while (path != '') {
			if (modules.contains(path)) return true;
			path = SourceText.parentPath(path);
		}
		return false;
	}

	/** A module change canonicalised when the text it replaces was writer-canonical; any other text as is. */
	private static function canonicalOf(
		change: MoveChange, originalOf: Map<String, String>, plugin: GrammarPlugin, ext: String, ledger: RunLedger
	): MoveChange {
		final original: Null<String> = originalOf[change.file];
		if (!change.file.endsWith(ext) || original == null) return change;
		final opts: Null<String> = CliArgs.discoverFormatConfig(change.file, ledger);
		return CanonicalEdit.isWriterCanonical(original, plugin, opts)
			? MoveCommand.fixedPointChange('move', change, plugin, opts)
			: change;
	}

	/** Write every change together, then delete the relocated originals — or put every file back when one cannot be deleted. */
	private static function write(changes: Array<MoveChange>, removed: Array<String>): Void {
		final restore: Array<{ path: String, content: String }> = [];
		final created: Array<String> = [];
		for (c in changes)
			if (ConfigFinder.fileExists(c.file))
				restore.push({ path: c.file, content: CliIo.readFile(c.file) });
			else
				created.push(c.file);
		for (r in removed) restore.push({ path: r, content: CliIo.readFile(r) });
		final dirs: Array<String> = missingDirectories(created);
		CliIo.writeFiles(changes.map(c -> { path: c.file, content: c.newSource }));
		final state: WrittenState = { restore: restore, created: created, dirs: dirs };
		for (r in removed) if (!CliIo.deletePath(r)) {
			rollback(state);
			throw new Exception('apq move: could not delete $r after writing its new copy — every file put back');
		}
	}

	/** Put every file `state` recorded back as it was, and remove the directories the write created. */
	private static function rollback(state: WrittenState): Void {
		CliIo.writeFiles(state.restore);
		for (c in state.created) CliIo.deletePath(c);
		#if (sys || nodejs)
		for (d in state.dirs) if (sys.FileSystem.exists(d) && sys.FileSystem.readDirectory(d).length == 0)
			sys.FileSystem.deleteDirectory(d);
		#end
	}

	/** `args` read, or null after printing why they cannot be. */
	private static function parseArgs(args: Array<String>): Null<ModuleMoveOpts> {
		final moves: Array<ModuleRelocation> = [];
		final scopes: Array<String> = [];
		final pending: Array<String> = [];
		var write: Bool = false;
		var verify: Bool = false;
		var mirror: Bool = true;
		var lang: String = 'haxe';
		for (arg in ModuleMoveCli.flags().walk(args)) {
			final a: String = arg.token;
			switch arg.flag {
				case '--to':
					final dir: String = ConfigFinder.absolute(arg.value());
					if (pending.length == 0) {
						CliIo.stderr('apq move: --to $dir follows no module\n');
						return null;
					}
					for (p in pending) moves.push({ from: p, to: Path.join([dir, Path.withoutDirectory(p)]) });
					pending.resize(0);
				case '--scope':
					scopes.push(ConfigFinder.absolute(arg.value()));
				case '--write':
					write = true;
				case '--verify':
					verify = true;
				case '--no-mirror':
					mirror = false;
				case '--lang':
					lang = arg.value();
				case null if (a.startsWith('-')):
					CliIo.stderr('apq move: unknown option "$a" in the module form\n');
					return null;
				case null:
					pending.push(ConfigFinder.absolute(a));
			}
		}
		if (pending.length <= 0) return {
			moves: moves,
			scopes: scopes,
			write: write,
			verify: verify,
			mirror: mirror,
			lang: lang
		};
		CliIo.stderr('apq move: ${pending.join(', ')} given no --to <dir>\n');
		return null;
	}

	/** The preview of `outcome`: every relocation, every updated file, every import the move would add. */
	private static function preview(outcome: ModuleMoveOutcome): Int {
		final moved: Array<String> = outcome.moves.map(m -> m.to);
		for (m in outcome.moves) CliIo.sysPrint('${m.from} -> ${m.to}\n');
		for (c in outcome.changes) if (!moved.contains(c.file)) CliIo.sysPrint('${c.file}: ${exists(c.file) ? 'updated' : 'created'}\n');
		final sources: Array<String> = outcome.moves.map(m -> m.from);
		for (r in outcome.removed) if (!sources.contains(r)) CliIo.sysPrint('$r: removed\n');
		for (i in outcome.imports) CliIo.sysPrint('import added: $i\n');
		CliIo.sysPrint('total: ${moved.length} module(s) moved, ${outcome.changes.length - moved.length} file(s) updated\n');
		CliIo.stderr('apq move: NOTHING written — this is a preview; re-run with --write to apply\n');
		return EXIT_OK;
	}

	/** Every directory holding one of `files` that does not exist yet, deepest first. */
	private static function missingDirectories(files: Array<String>): Array<String> {
		final out: Array<String> = [];
		for (f in files) {
			var dir: String = Path.directory(f);
			while (dir != '' && !exists(dir) && !out.contains(dir)) {
				out.push(dir);
				dir = Path.directory(dir);
			}
		}
		out.sort((a, b) -> Compare.compareInt(b.length, a.length));
		return out;
	}

	/** Whether `path` exists, as a file or a directory. */
	private static function exists(path: String): Bool {
		return #if (sys || nodejs) sys.FileSystem.exists(path) #else false #end;
	}

	/** The declared registries with each directory one names replaced by the documents inside it. */
	private static function registriesOf(d: MoveDeclarationData): Array<TypePathRegistry> {
		return [ for (r in d.registries) for (file in RegistryFiles.of(r.file)) { file: file, keys: r.keys, byPackage: r.byPackage } ];
	}

}
