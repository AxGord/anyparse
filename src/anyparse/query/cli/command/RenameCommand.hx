package anyparse.query.cli.command;

import anyparse.query.CrossRename;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.GrammarPlugin.TypeRefShape;
import anyparse.query.MoveDeclaration.MoveDeclarationData;
import anyparse.query.Rename;
import anyparse.query.TypePathRegistries.MemberKeys;
import anyparse.query.cli.CliArgs;
import anyparse.runtime.Span;
import haxe.ds.Either;
import anyparse.query.ExitCode.*;
import anyparse.query.MemberRegistryRename.MemberRename;
import anyparse.query.MemberRegistryRename.RegistryFollow;
import anyparse.query.CommentMentions;
import anyparse.query.RefactorSupport;
import anyparse.query.ParseGate;

using Lambda;

/** What a member rename does to the declared registries: the documents it rewrites and the records it names as not followed. */
private typedef RegistryChanges = { final changes: Array<FileChange>; final notes: Array<String>; }

/**
 * `apq rename` — scope-correct, format-preserving symbol rename.
 *
 * A `--scope` EDIT: the answer depends on files other than the one it rewrites, so the
 * scope is collected first and the result leaves through `CliEdit`'s write / preview tail.
 */
@:nullSafety(Strict) final class RenameCommand implements CliCommand {

	private static final OP: String = 'rename';

	public function new() {}

	public function name(): String {
		return OP;
	}

	public function summary(): String {
		return 'Scope-correct, format-preserving symbol rename';
	}

	public function flags(): CliFlags {
		return new CliFlags(['--qualify-shadowed', '--write'], ['--match', '--nth', '--scope', '--select']);
	}

	public function run(args: Array<String>, ctx: CliContext): Int {
		return runRename(args, ctx);
	}

	public function usage(): Void {
		printRenameUsage();
	}

	/**
	 * `apq rename <file> <line>:<col> <newName> [--write]` — scope-correct,
	 * format-preserving rename of the binding identified by the symbol at
	 * `<line>:<col>`. Position-based so the EXACT binding is selected
	 * (`apq refs <name> --reads` shows distinct bindings for shadowed
	 * names). Reuses the `refs` resolver to collect the binding's full
	 * occurrence set, then span-rewrites only those identifier tokens.
	 *
	 * `<line>:<col>` uses the same column convention `apq refs` PRINTS, so
	 * a coordinate copied straight from `apq refs --decls` output selects
	 * the intended binding. Without `--write` the rewritten source is
	 * emitted to stdout; with `--write` it overwrites the file in place.
	 * A cursor that is not on a renameable identifier, or a rewrite that
	 * fails to re-parse, exits non-zero with the source untouched.
	 */
	private static function runRename(args: Array<String>, ctx: CliContext): Int {
		// noqa: complexity
		var lang: String = 'haxe';
		var write: Bool = false;
		final scopes: Array<String> = [];
		var file: Null<String> = null;
		var posSpec: Null<String> = null;
		var selectExpr: Null<String> = null;
		var matchExpr: Null<String> = null;
		var nth: Null<Int> = null;
		var newName: Null<String> = null;
		var qualifyShadowed: Bool = false;

		for (arg in new RenameCommand().flags().walk(args)) {
			final a: String = arg.token;
			switch arg.flag {
				case '--lang':
					lang = arg.value();
				case '--select':
					selectExpr = arg.value();
				case '--match':
					matchExpr = arg.value();
				case '--nth':
					nth = arg.intValue();
				case '--write':
					write = true;
				case '--scope':
					scopes.push(arg.value());
				case '--qualify-shadowed':
					qualifyShadowed = true;
				case '-h', '--help':
					printRenameUsage();
					return EXIT_OK;
				case null:
					if (file == null) {
						file = a;
					} else if (posSpec == null && selectExpr == null && matchExpr == null && newName == null && CliArgs.isPosSpec(a)) {
						posSpec = a;
					} else if (newName == null) {
						newName = a;
					} else {
						CliIo.stderr('apq rename: unexpected extra argument "$a"\n');
						return EXIT_USAGE;
					}
			}
		}
		if (file == null || (posSpec == null && selectExpr == null && matchExpr == null) || newName == null) {
			CliIo.stderr("apq rename: expected <file> (<line>:<col> | --select '<sel>' | --match '<pattern>') <newName>\n");
			printRenameUsage();
			return EXIT_USAGE;
		}

		final filePath: String = file;
		final newNameStr: String = newName;
		final source: String = try {
			CliIo.readFile(filePath);
		} catch (exception: Exception) {
			CliIo.stderr('apq rename: $filePath: ${exception.message}\n');
			return EXIT_RUNTIME;
		};

		final plugin: GrammarPlugin = new CachingGrammarPlugin(CliArgs.pickPlugin(lang));
		final op: String = OP;
		final pos: Null<Position> = CliEdit.resolveAddressPos(op, source, plugin, posSpec, selectExpr, matchExpr, nth, true);
		if (pos == null) return EXIT_RUNTIME;

		// The name the cursor lands on, read before any edit: the comments that still write it are what the report owes.
		final oldName: Null<String> = oldNameAt(source, pos.line, pos.col, plugin);
		if (scopes.length > 0) return runRenameScope(filePath, source, pos.line, pos.col, newNameStr, oldName, scopes, write, plugin, ctx);
		// A TYPE name lives in the type namespace, which `Rename` (value bindings) does not
		// index - route it through the op `--scope` uses, with the cursor file as the scope.
		if (cursorOnTypeDecl(source, pos.line, pos.col, plugin))
			return runRenameTypeInFile(filePath, source, pos.line, pos.col, newNameStr, oldName, write, plugin);
		// Same for a MEMBER: value-binding resolution binds a name lexically, never through a
		// receiver's type, so `Rename` rewrote the declaration and left every `obj.member` access
		// on the old name - a rewrite that does not compile.
		if (cursorOnMemberDecl(source, pos.line, pos.col, plugin))
			return runRenameMemberInFile(filePath, source, pos.line, pos.col, newNameStr, oldName, write, plugin);

		final shape: RefShape = plugin.refShape();
		final result: RenameResult = Rename.rename(source, pos.line, pos.col, newNameStr, plugin, shape, qualifyShadowed, filePath);
		switch result {
			case Ok(text):
				final tail: String = CliEdit.detailTail(CommentMentions.leftBehindIn(filePath, text, plugin, oldName));
				if (write) {
					RegistryFollowCommand.writeFollowed(OP, [{ path: filePath, content: text }], plugin);
					CliIo.stderr('apq rename: wrote $filePath$tail\n');
				} else {
					CliEdit.previewEdit(op, filePath, text, tail);
				}
				return EXIT_OK;
			case Err(message):
				CliIo.stderr('apq rename: $message\n');
				return EXIT_RUNTIME;
		}
	}

	/**
	 * `apq rename <file> <l>:<c> <newName> --scope <dir> [--scope <dir>…]` — cross-file
	 * TYPE rename. The cursor's binding MUST be a type declaration; that
	 * type is renamed across every `.hx` file under each `<dir>` (plus the
	 * cursor file if it sits outside the scope). Reads the scope files
	 * from disk, drives the pure `CrossRename.crossRenameType`, and on
	 * success either writes each changed file (`--write`) or prints a
	 * per-file occurrence summary. The whole rewrite is atomic — the
	 * pure op validates every rewritten file before returning, so a
	 * write either touches all changed files or none.
	 */
	private static function runRenameScope(
		filePath: String, source: String, line: Int, col: Int, newName: String, oldName: Null<String>, scopes: Array<String>, write: Bool,
		root: GrammarPlugin, ctx: CliContext
	): Int {
		// A scope that matches nothing would narrow the rename silently to the rest, so it refuses instead.
		final unmatched: Array<String> = CliArgs.expandFor(root.langName(), scopes).unmatched;
		if (unmatched.length > 0) {
			CliIo.stderr('apq rename: ${CliArgs.noFilesMatched(root.langName(), unmatched)}\n');
			return EXIT_RUNTIME;
		}
		// The cursor file's declaration must be covered even if it sits outside every scope, and under one it
		// is the same entry however the scope spells it.
		final collected: Null<Array<{ file: String, source: String }>> = CliArgs.collectScopeFiles(
			new RenameCommand().name(), root.langName(), scopes[0], [filePath], scopes.slice(1)
		);
		if (collected == null) return EXIT_RUNTIME;
		final scopeFiles: Array<{ file: String, source: String }> = collected;
		final plugin: GrammarPlugin = ProjectResolution.hostOver(root, filePath, scopeFiles, ctx.ledger);

		final typeRefShape: TypeRefShape = plugin.typeRefShape();
		final refShape: RefShape = plugin.refShape();
		// Dispatch on what the cursor lands on: a TYPE declaration renames
		// through CrossRename, a MEMBER declaration through CrossRenameMember.
		final onType: Bool = cursorOnTypeDecl(source, line, col, plugin);
		final result: CrossRenameResult = onType
			? CrossRename.crossRenameType(filePath, source, line, col, newName, scopeFiles, plugin, typeRefShape, refShape)
			: CrossRenameMember.crossRenameMember(filePath, source, line, col, newName, scopeFiles, plugin, refShape);
		switch result {
			case Ok(opChanges, advisory):
				final registries: RegistryChanges = switch onType
					? Right({ changes: [], notes: [] })
					: registryChanges(result, filePath, scopeFiles, newName, plugin) {
					case Left(message):
						CliIo.stderr('apq rename: $message — nothing written\n');
						return EXIT_RUNTIME;
					case Right(found): found;
				};
				final changes: Array<FileChange> = opChanges.concat(registries.changes);
				var totalOccurrences: Int = 0;
				for (c in changes) totalOccurrences += c.count;
				if (write) {
					RegistryFollowCommand.writeFollowed(OP, changes.map(c -> { path: c.file, content: c.newSource }), plugin);
					CliIo.stderr('apq rename: wrote ${changes.length} file(s), $totalOccurrences occurrence(s)\n');
				} else {
					for (c in changes) CliIo.sysPrint('${c.file}: ${c.count} occurrence(s)\n');
					CliIo.sysPrint('total: ${changes.length} file(s), $totalOccurrences occurrence(s)\n');
					CliIo.stderr('apq rename: NOTHING written — this is a preview; re-run with --write to apply\n');
				}
				for (note in registries.notes) CliIo.stderr('apq rename: $note\n');
				final left: Null<String> = commentNote(oldName, scopeFiles, opChanges, scopes, plugin);
				if (left != null) CliIo.stderr('apq rename: $left\n');
				if (advisory != null) CliIo.stderr('apq rename: $advisory\n');
				return EXIT_OK;
			case Err(message):
				CliIo.stderr('apq rename: $message\n');
				return EXIT_RUNTIME;
		}
	}

	/**
	 * Does the cursor sit on a TYPE declaration? The single question BOTH rename
	 * dispatches ask - the in-file path routes a type cursor to `runRenameTypeInFile`,
	 * the `--scope` path to `CrossRename` - so a second copy could drift and send the
	 * same cursor down two different ops.
	 */
	private static function cursorOnTypeDecl(source: String, line: Int, col: Int, plugin: GrammarPlugin): Bool {
		return try {
			final tree: QueryNode = plugin.parseFile(source);
			RefactorSupport.resolveTypeDeclAtCursor(tree, Span.offsetOf(source, line, col), source) != null;
		} catch (exception: Exception) {
			false;
		};
	}

	/**
	 * The member twin of `cursorOnTypeDecl`. It asks the resolver `CrossRenameMember` itself uses, so
	 * the in-file branch and the `--scope` branch cannot disagree about what a member cursor is.
	 */
	private static function cursorOnMemberDecl(source: String, line: Int, col: Int, plugin: GrammarPlugin): Bool {
		return try {
			final tree: QueryNode = plugin.parseFile(source);
			CrossRenameMember.isMemberDeclAtCursor(tree, Span.offsetOf(source, line, col), source, plugin.refShape());
		} catch (exception: Exception) {
			false;
		};
	}

	/**
	 * The documents of the project's declared member registries (`move.registries[].members`) that follow the rename
	 * `result` performed over `sources`, and the records it names as not followed; `Left` when a declaration or a document
	 * cannot be read, which refuses the whole rename: a write over a registry the op could not read would leave it behind.
	 */
	private static function registryChanges(
		result: CrossRenameResult, filePath: String, sources: Array<{ file: String, source: String }>, newName: String,
		plugin: GrammarPlugin
	): Either<String, RegistryChanges> {
		final none: RegistryChanges = { changes: [], notes: [] };
		final opChanges: Array<FileChange> = switch result {
			case Ok(changes, _): changes;
			case Err(_): return Right(none);
		};
		final declaration: MoveDeclarationData = switch ModuleMoveCli.declarationFor(filePath) {
			case Left(message): return Left(message);
			case Right(found): found;
		};
		if (!declaration.registries.exists(r -> r.members != null)) return Right(none);
		final rename: Null<MemberRename> = MemberRegistryRename.of(opChanges, sources, newName, plugin);
		if (rename == null) return Right(none);
		final out: RegistryChanges = { changes: [], notes: [] };
		for (registry in declaration.registries) {
			final members: Null<MemberKeys> = registry.members;
			if (members != null) for (path in RegistryFiles.of(registry.file)) {
				final followed: RegistryFollow = try {
					MemberRegistryRename.follow(members, CliIo.readFile(path), rename, plugin);
				} catch (exception: Exception) {
					return Left('$path: ${exception.message}');
				};
				for (note in followed.notes) out.notes.push(note);
				if (followed.text == null) continue;
				final text: String = followed.text;
				out.changes.push({
					file: path,
					newSource: text,
					count: followed.count,
					edits: []
				});
			}
		}
		return Right(out);
	}

	/**
	 * `apq rename <file> <addr> <newName>` with the cursor on a TYPE declaration and no
	 * `--scope` - the type-namespace rename confined to the cursor file.
	 *
	 * `Rename` resolves through the VALUE namespace, so on a type it rewrites the
	 * declaration's name token and nothing else: `:T`, `new T()`, `extends T` and
	 * `T.CONST` are type positions it never binds. The correct occurrence set is
	 * `CrossRename`'s, so this runs that same op with the cursor file as the whole scope.
	 *
	 * The file scope is a real limitation, not a residual: a type referenced from ANOTHER
	 * file keeps the old name there. Like every occurrence `CrossRename` leaves behind,
	 * that dangles into a compile error rather than a silent semantic change - and the
	 * advisory says so, pointing at `--scope`.
	 */
	private static function runRenameTypeInFile(
		filePath: String, source: String, line: Int, col: Int, newName: String, oldName: Null<String>, write: Bool, plugin: GrammarPlugin
	): Int {
		return emitInFileRename(
			CrossRename.crossRenameType(
				filePath, source, line, col, newName, [{ file: filePath, source: source }], plugin, plugin.typeRefShape(), plugin.refShape()
			),
			oldName, write, { changes: [], notes: [] }, plugin
		);
	}

	/**
	 * In-file rename of a MEMBER declaration, through the op `--scope` uses with the cursor file as
	 * the whole scope. The member namespace resolves accesses via the receiver's declared type, which
	 * the value-binding rename cannot do.
	 */
	private static function runRenameMemberInFile(
		filePath: String, source: String, line: Int, col: Int, newName: String, oldName: Null<String>, write: Bool, plugin: GrammarPlugin
	): Int {
		final sources: Array<{ file: String, source: String }> = [{ file: filePath, source: source }];
		final result: CrossRenameResult = CrossRenameMember.crossRenameMember(
			filePath, source, line, col, newName, sources, plugin, plugin.refShape()
		);
		return switch registryChanges(result, filePath, sources, newName, plugin) {
			case Left(message):
				CliIo.stderr('apq rename: $message — nothing written\n');
				EXIT_RUNTIME;
			case Right(registries): emitInFileRename(result, oldName, write, registries, plugin);
		};
	}

	/**
	 * Emit the ONE file change an in-file cross-rename produces, type or member: write it or print
	 * it, then the file-scope advisory and whatever the op itself reported.
	 */
	private static function emitInFileRename(
		result: CrossRenameResult, oldName: Null<String>, write: Bool, registries: RegistryChanges, plugin: GrammarPlugin
	): Int {
		switch result {
			case Ok(changes, advisory):
				// The scope is one file and an empty change set is `Err`, so there is exactly one.
				if (changes.length != 1) throw new Exception('in-file rename produced ${changes.length} file change(s)');
				final change: FileChange = changes[0];
				final tail: String = CliEdit.detailTail(CommentMentions.leftBehindIn(change.file, change.newSource, plugin, oldName));
				if (write) {
					RegistryFollowCommand.writeFollowed(
						OP, [change].concat(registries.changes).map(c -> { path: c.file, content: c.newSource }), plugin
					);
					CliIo.stderr('apq rename: wrote ${change.file}, ${change.count} occurrence(s)$tail\n');
					for (r in registries.changes) CliIo.stderr('apq rename: wrote ${r.file}, registry record(s) followed\n');
				} else {
					// The one preview tail that spells the notice itself: this op's name already
					// occurs twice as a bare literal, and a third would read as an extractable
					// constant rather than as the CLI vocabulary it is.
					CliIo.sysPrint(change.newSource);
					CliIo.stderr(
						'apq rename: ${change.file} NOT written — this is a preview on stdout$tail; re-run with --write to apply\n'
					);
					for (r in registries.changes) CliIo.stderr('apq rename: ${r.file} would follow the rename\n');
				}
				for (note in registries.notes) CliIo.stderr('apq rename: $note\n');
				CliIo.stderr(
					'apq rename: in-file rename - references in OTHER files keep the old name; pass --scope <dir> to cover them\n'
				);
				if (advisory != null) CliIo.stderr('apq rename: $advisory\n');
				return EXIT_OK;
			case Err(message):
				CliIo.stderr('apq rename: $message\n');
				return EXIT_RUNTIME;
		}
	}

	private static function printRenameUsage(): Void {
		CliIo.sysPrint(
			"Usage: apq rename <file> (<line>:<col> | --select '<sel>' | --match '<pattern>') <newName> [--write] [--scope <dir>]...\n"
		);
		CliIo.sysPrint('\n');
		CliIo.sysPrint('Options:\n');
		CliIo.sysPrint('  --write             Overwrite <file> in place (default: emit to stdout)\n');
		CliIo.sysPrint('  --scope <dir>       Cross-file rename of a TYPE or a MEMBER across <dir>;\n');
		CliIo.sysPrint('                      repeatable, every scope counts (a scope matching no\n');
		CliIo.sysPrint('                      file refuses)\n');
		CliIo.sysPrint('  --qualify-shadowed  Insert `this.` instead of refusing a capture: on the\n');
		CliIo.sysPrint('                      member access when a PARAMETER of the same name\n');
		CliIo.sysPrint('                      captures it, and on the captured references when a\n');
		CliIo.sysPrint('                      renamed LOCAL shadows a member. Reaching an INHERITED\n');
		CliIo.sysPrint('                      member needs a resolution scope, which this in-file op\n');
		CliIo.sysPrint('                      carries none of - there it repairs only a member of the\n');
		CliIo.sysPrint('                      enclosing type (`apq lint --fix` has the wider scope)\n');
		CliIo.sysPrint('  --lang <name>       Grammar plugin (default: by file extension)\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('Scope-correct, format-preserving rename of the binding identified by\n');
		CliIo.sysPrint('the symbol at <line>:<col>. The position selects the EXACT binding —\n');
		CliIo.sysPrint('a shadowing param / loop var / field with the same name is left\n');
		CliIo.sysPrint('untouched. <line>:<col> uses the same column convention `apq refs`\n');
		CliIo.sysPrint('prints, so a coordinate copied from `apq refs --decls` selects the\n');
		CliIo.sysPrint('intended binding. The rewrite is verified to re-parse; a cursor not on\n');
		CliIo.sysPrint('a renameable identifier, or an unparseable result, exits non-zero with\n');
		CliIo.sysPrint('the file untouched.\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('A cursor on a TYPE declaration renames the TYPE namespace (the forms\n');
		CliIo.sysPrint('listed under --scope below), confined to <file>: references in other\n');
		CliIo.sysPrint('files keep the old name and dangle into a compile error. Pass --scope\n');
		CliIo.sysPrint('to cover them; the in-file form is for a type no other file names, and\n');
		CliIo.sysPrint('for one whose simple name --scope would reject as ambiguous.\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('A cursor on a MEMBER declaration takes the same route through the\n');
		CliIo.sysPrint('MEMBER namespace, also confined to <file>: value-binding resolution\n');
		CliIo.sysPrint('binds a name lexically and never through a receiver type, so without\n');
		CliIo.sysPrint('it the declaration was rewritten and every obj.member access left on\n');
		CliIo.sysPrint('the old name. The refusals listed under --scope apply here too.\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('With --scope <dir> the cursor selects a TYPE or a MEMBER declaration.\n');
		CliIo.sysPrint('On a TYPE declaration (class /\n');
		CliIo.sysPrint('interface / enum / typedef / abstract) that type is renamed across\n');
		CliIo.sysPrint('every .hx file under <dir> — type positions, new T, cast, extends /\n');
		CliIo.sysPrint('implements, type params, the decl name, import / using segments,\n');
		CliIo.sysPrint('qualified positions naming the type through its module path\n');
		CliIo.sysPrint('(pkg.Mod.T, and Mod.T from the module own package), and\n');
		CliIo.sysPrint('static-receiver accesses (T.staticMethod() / T.CONST / pkg.Mod.CONST\n');
		CliIo.sysPrint('whose receiver is not a value binding). Type-namespace only: bare\n');
		CliIo.sysPrint('Class<T> value uses (var c = T;) and aliased imports are NOT rewritten\n');
		CliIo.sysPrint('(a missed form dangles into a compile error, never a silent change).\n');
		CliIo.sysPrint('Renaming the MAIN type of a module renames the module path with it —\n');
		CliIo.sysPrint('rename the FILE to match by hand. The rename refuses\n');
		CliIo.sysPrint('if the type is declared in more than one file under scope, if any scope\n');
		CliIo.sysPrint('file does not parse, or if any rewritten file fails to re-parse — the\n');
		CliIo.sysPrint('write is atomic. Without --write a per-file occurrence summary is printed.\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('On a MEMBER declaration (field / method, e.g. --select FnMember:foo)\n');
		CliIo.sysPrint('that member is renamed across scope: the decl, in-type references, and\n');
		CliIo.sysPrint('qualified accesses — Src.member / pkg.Src.member for a static member\n');
		CliIo.sysPrint('(a dotted receiver must name the declaring module WHOLE, the same\n');
		CliIo.sysPrint('spellings the type rename accepts, so other.Src.member is left alone),\n');
		CliIo.sysPrint('obj.member whose receiver resolves to the source type for an instance\n');
		CliIo.sysPrint('member. Receivers whose type does not resolve, a dotted static receiver\n');
		CliIo.sysPrint('spelling no legal path to the declaring module, super-access,\n');
		CliIo.sysPrint('using-extension calls, and overrides are left as loud compile errors.\n');
		CliIo.sysPrint('An enum-abstract VALUE also renames where Haxe resolves it from the\n');
		CliIo.sysPrint('EXPECTED type: a bare VALUE in RETURN position whose enclosing function\n');
		CliIo.sysPrint('declares the abstract as its return type (one Null<..> wrapper unwrapped,\n');
		CliIo.sysPrint('the annotation resolved from the READING file by whole path, never by\n');
		CliIo.sysPrint('last segment), reached through the type-transparent slots under a return\n');
		CliIo.sysPrint('— parentheses, both ternary and if-expression arms, and the last\n');
		CliIo.sysPrint('statement of a switch-expression arm. A nested function owns its own\n');
		CliIo.sysPrint('return type and stops the proof; a member the enclosing type or an\n');
		CliIo.sysPrint('ancestor declares shadows the expected-type reading and is left alone.\n');
		CliIo.sysPrint('An expected-type value OUTSIDE return position (x == VALUE, an annotated\n');
		CliIo.sysPrint('assignment, a typed argument) or one in a function with no return\n');
		CliIo.sysPrint('annotation is not proven and is left for the compiler to reject.\n');
		CliIo.sysPrint('An enum CONSTRUCTOR renames with E.A, its own import (import p.E.A;)\n');
		CliIo.sysPrint('and every bare spelling a declaration proves to expect the enum: a\n');
		CliIo.sysPrint('pattern head under a subject declared E, the right operand of == / !=\n');
		CliIo.sysPrint('with one, a value returned from a function declared E. Any other bare\n');
		CliIo.sysPrint('spelling refuses the whole rename (an import of the enum proves nothing),\n');
		CliIo.sysPrint('as does a file importing a module the scope does not hold, or a new\n');
		CliIo.sysPrint('name already spelled bare anywhere in scope. References through strings\n');
		CliIo.sysPrint('(Type.createEnum(E, "A"), Reflect) are not rewritten.\n');
		CliIo.sysPrint('A field of a typedef structure has no value binding of its own: its\n');
		CliIo.sysPrint('declaration moves, and so does an object-literal field where a written\n');
		CliIo.sysPrint('type (a return type, an annotated declaration, a parameter, an assignment\n');
		CliIo.sysPrint('target, an array or field of one) proves the literal builds it. A literal\n');
		CliIo.sysPrint('no written type decides, whose fields could be exactly that structure,\n');
		CliIo.sysPrint('refuses the rename; one a written type proves to be something else stays.\n');
		CliIo.sysPrint('A member a #if region\n');
		CliIo.sysPrint('declares once per branch is one logical member: every branch declaration\n');
		CliIo.sysPrint('moves in the same edit set. Refuses an override member,\n');
		CliIo.sysPrint('a member an ancestor under scope declares (an implementation of an\n');
		CliIo.sysPrint('abstract or interface method carries no override modifier, so the\n');
		CliIo.sysPrint('keyword alone never saw it), a name already declared on the type, or a\n');
		CliIo.sysPrint('type declared more than once under scope.\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('A member rename also follows the registries the project declares in\n');
		CliIo.sysPrint('apq.json (move.registries[].members): a record value moves only where\n');
		CliIo.sysPrint('the edits above proved it. A record that cannot be mapped stays and is\n');
		CliIo.sysPrint('named on stderr; a registry that cannot be read refuses the rename.\n');
	}

	/** What each scope file still says in comments about the name the rename replaced, read from the text it ends with. */
	private static function commentNote(
		oldName: Null<String>, scopeFiles: Array<{ file: String, source: String }>, changes: Array<FileChange>, scopes: Array<String>,
		plugin: GrammarPlugin
	): Null<String> {
		final texts: Array<{ file: String, text: String }> = scopeFiles.map(f -> {
			final written: Null<FileChange> = changes.find(c -> c.file == f.file);
			return { file: f.file, text: written == null ? f.source : written.newSource };
		});
		return CommentMentions.leftBehindAcross(texts, plugin, oldName, scopes.join(' '));
	}

	/** The name the rename's cursor lands on in `source`; null when the source does not parse or the cursor is on no name. */
	private static function oldNameAt(source: String, line: Int, col: Int, plugin: GrammarPlugin): Null<String> {
		final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, source);
		return tree == null ? null : RefactorSupport.renamedNameAt(tree, Span.offsetOf(source, line, col), source);
	}

}
