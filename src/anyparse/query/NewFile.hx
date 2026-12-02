package anyparse.query;

import anyparse.format.comment.CommentLossException;
import anyparse.query.CanonicalEdit.EditResult;
import anyparse.query.Constructs.Built;
import anyparse.query.Constructs.ConstructKind;
import anyparse.query.Constructs.Heritage;
import anyparse.query.Constructs.Inherited;
import anyparse.query.Constructs.MemberKind;
import anyparse.query.Constructs.Modifier;
import anyparse.query.Constructs.TypeHeader;
import anyparse.query.Constructs.TypeKind;
import anyparse.query.FormatFixedPoint.FormatFixedPointResult;
import anyparse.query.ImportSpelling.ImportSpelled;
import anyparse.query.RefactorSupport.TypeDeclMatch;
import anyparse.runtime.ParseError;
import anyparse.runtime.Span;
import haxe.Exception;
import haxe.ds.Either;

using anyparse.util.Arrays;
using Lambda;

/**
 * Compact creation spec. `className` / `pkg` are derived by the caller from
 * the target path (`pkg == ''` for a package-less root file). `kind`
 * (default `class`), `isFinal` (class only, default true) and `extendsList`
 * (qualified or simple type refs) shape the declaration; `underlying` /
 * `fromList` / `toList` shape an `abstract`. `ifaceSimple` / `ifaceModule` /
 * `ifaceSource` are set together for `--implements` on a class. `fields` are
 * built members (`NewFile.fieldsOf` builds them from caller texts), so no
 * caller hands the module Haxe it spelled itself; `bodiesRaw` is the raw
 * `--bodies` payload (method bodies + the reserved `@@ imports` / `@@ doc`).
 */
typedef NewFileSpec = {

	var className: String;
	var pkg: String;
	var fields: Array<Built>;

	@:optional
	var kind: String;

	@:optional
	var isFinal: Bool;

	@:optional
	var extendsList: Array<String>;

	@:optional
	var underlying: String;

	@:optional
	var fromList: Array<String>;

	@:optional
	var toList: Array<String>;

	@:optional
	var ifaceSimple: String;

	@:optional
	var ifaceModule: String;

	@:optional
	var ifaceSource: String;

	@:optional
	var bodiesRaw: String;

}

/** `create` outcome: the edit (Ok canonical source / Err) plus the interface methods left as stubs. */
typedef NewFileResult = { var result: EditResult; var stubbed: Array<String>; }

/**
 * Backend for `apq new` — deterministic file CREATION, the create-side
 * counterpart of the writer-emit mutation ops. Where those rewrite an
 * existing canonical file, this builds a brand-new module from a compact
 * spec and runs it through the SAME writer round-trip, so the result is
 * parses-or-fails + byte-canonical + atomic by construction: the model
 * supplies only the irreducible parts (which interface, the method bodies,
 * the fields, the doc) and the deterministic scaffold / formatting /
 * validation is the tool's job. No LLM in the loop — the writer is the
 * validator.
 *
 * Type shapes (`spec.kind`, default `class`):
 * - `class`: `[final ]class N [extends E] [implements I]` — `final` unless
 *   `spec.isFinal == false`; `--implements` additionally stubs every interface
 *   method with the right signature (sliced from the interface source) and
 *   carries the imports the signatures need (the interface file's own imports
 *   + an import per sibling sub-module type, e.g. `Violation` next to `Check`)
 *   so the result type-checks. Bodies fill from `@@ <method>` sections; an
 *   unfilled method → a `NotImplementedException` stub.
 * - `interface`: `interface N [extends I, …]` — members from `--field`.
 * - `enum`: `enum N` — members (constructors) from `--field`.
 * - `typedef`: `typedef N = { [> Base, …] … }` — anon-struct fields from
 *   `--field`, `--extends` emitting struct extensions (`> Base`).
 * - `abstract`: `abstract N(Underlying) [from T] [to T]` — `--underlying`
 *   required; members from `--field`.
 *
 * A no-arg `public function new() {}` is auto-emitted ONLY for a `class` with
 * no `extends` and no caller-supplied constructor — a subclass inherits its
 * super's constructor (auto-emitting one would skip a parameterised
 * `super(...)`), and interfaces / enums / typedefs / abstracts have none.
 *
 * The `@@` payload also recognises three reserved sections: `@@ imports`
 * (extra imports, one per line), `@@ doc` (the type's doc-comment), and
 * `@@ members` (a free-form member block).
 *
 * The grammar's `Constructs` build every part by meaning (each caller text is
 * copied whole as the construct its kind holds), so a part the grammar refuses
 * is an `Err` naming it with the file never written; the writer's fixed point
 * then canonicalises spacing and wrapping.
 */
@:nullSafety(Strict)
final class NewFile {

	/** The structure alias kind: its members are structure fields, never an `@@ members` block. */
	public static final TYPEDEF_KIND: String = 'typedef';

	/** Body emitted for an interface method the caller left unfilled. */
	private static final STUB: String = 'throw new haxe.exceptions.NotImplementedException();';

	/** Reserved `@@` section name carrying the type doc-comment. */
	private static final DOC_SECTION: String = 'doc';

	/** Reserved `@@` section name carrying a raw block of free-form members. */
	private static final MEMBERS_SECTION: String = 'members';

	/** The kind a spec without one creates, and the only kind that is sealed and may get a constructor. */
	private static final CLASS_KIND: String = 'class';

	private static final INTERFACE_KIND: String = 'interface';

	/** Type kinds that carry a `@:nullSafety(Strict)` meta (class / interface). */
	private static final NULL_SAFE_KINDS: Array<String> = [CLASS_KIND, INTERFACE_KIND];

	/** Type kinds for which `--extends` is meaningful (class superclass / interface + typedef structural extension). */
	private static final EXTENDABLE_KINDS: Array<String> = [CLASS_KIND, INTERFACE_KIND, TYPEDEF_KIND];

	/** The annotation a class or interface opens with, and its argument. */
	private static final NULL_SAFETY: String = '@:nullSafety';

	private static final STRICT: String = 'Strict';

	/** Import-declaration kinds carried verbatim from the interface file. */
	private static final IMPORT_KINDS: Array<String> = [
		'ImportDecl',
		'UsingDecl',
		'ImportWildDecl',
		'ImportAliasDecl',
		'ImportAliasInDecl'
	];

	/** Top-level type-declaration kinds (for the interface module's sibling sub-types). */
	private static final DECL_KINDS: Array<String> = [
		'ClassDecl',
		'InterfaceDecl',
		'EnumDecl',
		'TypedefDecl',
		'AbstractDecl',
		'FinalDecl'
	];

	/** The refusal of a grammar whose plugin builds no constructs. */
	private static final NO_CONSTRUCTS: String = 'this grammar builds no constructs, so it cannot assemble a module';

	/**
	 * Build + canonicalise a new module from `spec`. Returns the canonical
	 * source in `result` (`Ok`) plus the method names that received the
	 * default stub (`stubbed`, for the caller to warn about), or an `Err` describing a part the grammar's constructs refuse /
	 * a `@@` section naming an unknown method / an option that does not apply to the chosen kind / a module the writer
	 * cannot settle on a fixed point, with `stubbed` empty.
	 */
	public static function create(spec: NewFileSpec, plugin: GrammarPlugin, ?optsJson: String): NewFileResult {
		final kind: String = spec.kind ?? CLASS_KIND;
		final extendsList: Array<String> = spec.extendsList ?? [];
		final specError: Null<String> = validateSpec(spec, kind, extendsList);
		if (specError != null) return err(specError);
		final constructs: Null<Constructs> = plugin.constructs();
		if (constructs == null) return err(NO_CONSTRUCTS);

		final bodies: Map<String, String> = [];
		final imports: Array<Built> = [];
		final sectionError: Null<String> = parseSections(spec.bodiesRaw ?? '', constructs, bodies, imports);
		if (sectionError != null) return err(sectionError);
		final classDoc: Null<String> = takeSection(bodies, DOC_SECTION);
		final freeMembers: Null<String> = takeSection(bodies, MEMBERS_SECTION);
		if (kind == TYPEDEF_KIND && freeMembers != null)
			return err('a typedef takes its fields from --field, not from an @@ members block');

		final header: Null<TypeHeader> = headerOf(spec, constructs, kind, extendsList, imports);
		if (header == null) return err('the grammar builds no header of the $kind `${spec.className}` from its options');

		final members: Array<Built> = [];
		final stubbed: Array<String> = [];
		final ifaceError: Null<String> = implementInterface(spec, plugin, constructs, bodies, imports, members, stubbed);
		if (ifaceError != null) return err(ifaceError);
		for (field in spec.fields) members.push(field);
		// An empty `@@ members` block adds nothing, as no block does.
		if (freeMembers != null && freeMembers.trim() != '') {
			final memberError: Null<String> = copyMembers(constructs, kind, [freeMembers], members);
			if (memberError != null) return err(memberError);
		}

		// A class with no superclass cannot be `new`'d without a constructor (Haxe
		// has no implicit one); a subclass inherits its super's.
		final declared: Built = switch declaredOf(
			spec, plugin, constructs, header, kind == CLASS_KIND && extendsList.length == 0, members
		) {
			case Left(message): return err(message);
			case Right(built): built;
		};
		final module: Null<Built> = constructs.module(spec.pkg, dedup(imports), classDoc, [declared]);
		return module == null
			? err('the grammar builds no module declaring `${spec.className}` with these imports and doc')
			: settle(module.text, stubbed, plugin, optsJson);
	}

	/**
	 * Validate + canonicalise an arbitrary whole-file `content` — the validated,
	 * atomic equivalent of a raw write (`apq new --raw`): parse-or-`Err`,
	 * canonicalise to the writer's FIXED POINT (a content the writer never
	 * settles is its own `Err`, not a written file), `Ok`. For files no `--kind`
	 * spec shape covers (multi-type modules, free-form layouts) so creation can
	 * still go through the tooling.
	 */
	public static function createRaw(content: String, plugin: GrammarPlugin, ?optsJson: String): EditResult {
		// ω-canonical-fixed-point: the FIXED POINT, not one round trip. This is
		// the site the defect was MEASURED on for the create side — piping Pony's
		// `tools/src/module/Unpack.hx` through `apq new --raw -` wrote a file its
		// own `fmt --list` immediately called drifted, so the next writer-emit op
		// on it refused with `file is not in canonical form`.
		final settled: FormatFixedPointResult = try {
			FormatFixedPoint.run(text -> plugin.writeRoundTrip(text, optsJson), content);
		} catch (exception: ParseError) {
			// `$exception`, not `${exception.message}`: `ParseError.toString` carries the
			// `line:col` and the `(expected …)` hint, and this is the arm a CALLER's own
			// bespoke catch used to own. `ExtractInterface` / `ExtractSuperclass` route
			// their assembled module through here now, and the message they used to print
			// located the failure.
			return EditResult.Err('source does not parse: $exception');
		} catch (exception: CommentLossException) {
			return EditResult.Err(
				'the writer cannot re-emit this content without losing the comment `${exception.comment}` — '
				+ 'move it where the parser captures it, then create the file'
			);
		} catch (exception: Exception) {
			return EditResult.Err('source does not parse: ${exception.message}');
		};
		final canonical: Null<String> = settled.text;
		return if (canonical == null)
			EditResult.Err('no writer for this grammar')
		else if (settled.converged)
			EditResult.Ok(canonical, settled.rewrites)
		else
			EditResult.Err(
				'the writer cannot settle this content, so no file was created (${settled.failure})'
				+ ' — write it with ordinary tools and report the construct'
			);
	}

	/** A no-arg constructor with an empty body and the `access` modifier, named as the grammar names a constructor. */
	public static function constructorOf(plugin: GrammarPlugin, constructs: Constructs, access: Modifier): Null<Built> {
		final name: Null<String> = plugin.refShape().constructorName;
		final body: Null<Built> = constructs.block([]);
		return name == null || body == null ? null : constructs.member([access], Method([]), name, null, body);
	}

	/**
	 * A new module's fields from caller texts, each copied whole as the construct the type `kind` holds (a typedef's
	 * structure field, an enum's cases, a class's members): the one answer to "which built fields do these texts make
	 * for a new module". `Left` names the text the grammar reads no field in.
	 */
	public static function fieldsOf(texts: Array<String>, kind: Null<String>, plugin: GrammarPlugin): Either<String, Array<Built>> {
		final constructs: Null<Constructs> = plugin.constructs();
		if (constructs == null) return Left(NO_CONSTRUCTS);
		final fields: Array<Built> = [];
		final error: Null<String> = copyMembers(constructs, kind ?? CLASS_KIND, texts, fields);
		return error == null ? Right(fields) : Left(error);
	}

	/** Wrap an error message as a stub-free `NewFileResult`. */
	private static inline function err(message: String): NewFileResult {
		return { result: EditResult.Err(message), stubbed: [] };
	}

	/**
	 * The header `spec` declares: its kind (the wrapper's underlying / from / to types for an `abstract`), the null-safety
	 * annotation a class or interface carries, sealed for a class unless `spec.isFinal == false`, and the types it extends and
	 * implements, each qualified reference imported into `imports`. Null when the grammar refuses a part.
	 */
	private static function headerOf(
		spec: NewFileSpec, constructs: Constructs, kind: String, extendsList: Array<String>, imports: Array<Built>
	): Null<TypeHeader> {
		final extended: Null<Array<Built>> = importedTypes(constructs, extendsList, spec.pkg, imports);
		final typeKind: Null<TypeKind> = typeKindOf(spec, constructs, kind, imports);
		final annotations: Null<Array<Built>> = annotationsOf(constructs, kind);
		final ifaceSimple: Null<String> = spec.ifaceSimple;
		final implemented: Null<Array<Built>> = ifaceSimple == null ? [] : importedTypes(constructs, [ifaceSimple], spec.pkg, imports);
		if (extended == null || typeKind == null || annotations == null || implemented == null) return null;
		final heritage: Array<Inherited> = extended.map(type -> ({ relation: Extends, type: type }: Inherited))
			.concat(implemented.map(type -> ({ relation: Implements, type: type }: Inherited)));
		return {
			kind: typeKind,
			name: spec.className,
			annotations: annotations,
			sealed: kind == CLASS_KIND && spec.isFinal != false,
			heritage: heritage
		};
	}

	/** The type kind `kind` names; an `abstract` wraps its underlying type, converting from and to its listed types. */
	private static function typeKindOf(spec: NewFileSpec, constructs: Constructs, kind: String, imports: Array<Built>): Null<TypeKind> {
		return switch kind {
			case 'interface': InterfaceType;
			case 'enum': EnumType;
			case 'typedef': AliasType;
			case 'abstract':
				final underlying: Null<Array<Built>> = importedTypes(constructs, [spec.underlying ?? 'Dynamic'], spec.pkg, imports);
				final from: Null<Array<Built>> = importedTypes(constructs, spec.fromList ?? [], spec.pkg, imports);
				final to: Null<Array<Built>> = importedTypes(constructs, spec.toList ?? [], spec.pkg, imports);
				underlying == null || from == null || to == null ? null : WrapperType(underlying[0], from, to);
			case _: ClassType;
		};
	}

	/** The `@:nullSafety(Strict)` a class or interface carries, none for another kind; null when the grammar refuses it. */
	private static function annotationsOf(constructs: Constructs, kind: String): Null<Array<Built>> {
		if (!NULL_SAFE_KINDS.contains(kind)) return [];
		final strict: Null<Built> = constructs.reference(STRICT);
		final nullSafety: Null<Built> = strict == null ? null : constructs.annotation(NULL_SAFETY, [strict]);
		return nullSafety == null ? null : [nullSafety];
	}

	/** Each of `refs` as a type reference by `importedType`; null when the grammar refuses one. */
	private static function importedTypes(
		constructs: Constructs, refs: Array<String>, newPkg: String, imports: Array<Built>
	): Null<Array<Built>> {
		final types: Array<Built> = [];
		for (ref in refs) {
			final type: Null<Built> = importedType(constructs, ref, newPkg, imports);
			if (type == null) return null;
			types.push(type);
		}
		return types;
	}

	/**
	 * A possibly-qualified type reference as the simple name the source writes, pushing the import of `ref` when it is
	 * qualified and lives in a different package than `newPkg`. A simple name is taken as-is (assumed same-package, or the
	 * caller adds an `@@ imports` line). Null when the grammar refuses the reference or its import.
	 */
	private static function importedType(constructs: Constructs, ref: String, newPkg: String, imports: Array<Built>): Null<Built> {
		final dot: Int = ref.lastIndexOf('.');
		if (dot < 0) return constructs.typeRef(ref);
		if (ref.substr(0, dot) != newPkg) {
			final imported: Null<Built> = constructs.importOf(ref);
			if (imported == null) return null;
			imports.push(imported);
		}
		return constructs.typeRef(ref.substr(dot + 1));
	}

	/**
	 * Copy each of `texts` whole into `members` as a construct of the kind `kind` holds — an enum's constructors, a typedef's
	 * structure fields, any other's members. Returns the refusal naming the first text the grammar reads no such construct in.
	 */
	private static function copyMembers(constructs: Constructs, kind: String, texts: Array<String>, members: Array<Built>): Null<String> {
		// A typedef has no run of fields, so one text is one field; a class's or an enum's text may hold several, comments among them.
		final memberKind: ConstructKind = if (kind == TYPEDEF_KIND)
			StructureField
		else if (kind == 'enum')
			Cases
		else
			Members;
		for (text in texts) {
			final got: String = text.trim();
			if (got == '') return 'an empty --field names no $kind member: drop it';
			final member: Null<Built> = copiedWhole(constructs, text, memberKind);
			if (member == null)
				return kind == TYPEDEF_KIND
					? 'a typedef field is `name: Type` or `[meta] var|final name: Type`, no modifier, initializer or `//` (got `$got`); '
						+ 'one --field holds one field, so pass one --field per field'
					: 'the grammar reads no $kind member in `$got`';
			members.push(member);
		}
		return null;
	}

	/** `text` without its surrounding whitespace, copied whole as a construct of `kind`. */
	private static function copiedWhole(constructs: Constructs, text: String, kind: ConstructKind): Null<Built> {
		final trimmed: String = text.trim();
		return constructs.copied(trimmed, new Span(0, trimmed.length), kind);
	}

	/**
	 * `source` settled on the writer's fixed point, not one round trip — see `RefactorSupport.canonicalize`. A created file is
	 * measured by the same one-pass gate every writer-emit op puts on its input, so a file the writer settles only on the
	 * second rewrite would be written `wrote <path>` and then refused by the very next op on it.
	 */
	private static function settle(source: String, stubbed: Array<String>, plugin: GrammarPlugin, optsJson: Null<String>): NewFileResult {
		final settled: FormatFixedPointResult = try {
			FormatFixedPoint.run(text -> plugin.writeRoundTrip(text, optsJson), source);
		} catch (exception: ParseError) {
			// `$exception` keeps the `line:col` + `(expected …)` — see `createRaw`.
			return err('assembled source does not parse: $exception');
		} catch (exception: CommentLossException) {
			return err('the assembled source cannot be written without losing the comment `${exception.comment}`');
		} catch (exception: Exception) {
			return err('assembled source does not parse: ${exception.message}');
		};
		final canonical: Null<String> = settled.text;
		return if (canonical == null)
			err('no writer for this grammar')
		else if (settled.converged)
			{ result: EditResult.Ok(canonical, settled.rewrites), stubbed: stubbed }
		else
			err('the writer cannot settle the assembled source, so no file was created (${settled.failure})');
	}

	/**
	 * Collect into `imports` the import statements the implementing class needs to
	 * type-check: (1) the interface file's own import declarations, copied
	 * verbatim — the external types its signatures reference; (2) the import of
	 * `<ifaceModule>.<T>` for every OTHER top-level type the interface
	 * module declares (its sibling sub-module types — same-package visibility
	 * does not extend to sub-module types); (3) the import of `<ifaceModule>` for the
	 * interface itself when it lives in a different package than the new file.
	 * Returns the refusal naming the first statement the grammar does not build, else null.
	 */
	private static function carryImports(
		tree: QueryNode, ifaceSource: String, ifaceModule: String, ifaceSimple: String, newPkg: String, constructs: Constructs,
		imports: Array<Built>
	): Null<String> {
		final paths: Array<String> = [];
		for (node in topLevel(tree)) {
			final span: Null<Span> = node.span;
			final name: Null<String> = node.name;
			if (IMPORT_KINDS.contains(node.kind) && span != null) {
				final copied: Null<Built> = constructs.copied(ifaceSource, span, Import);
				if (copied == null) return 'the grammar copies no import from `${ifaceSource.substring(span.from, span.to)}`';
				imports.push(copied);
			} else if (DECL_KINDS.contains(node.kind) && name != null && name != ifaceSimple) {
				paths.push('$ifaceModule.$name');
			}
		}
		final dot: Int = ifaceModule.lastIndexOf('.');
		if ((dot >= 0 ? ifaceModule.substr(0, dot) : '') != newPkg) paths.push(ifaceModule);
		for (path in paths) {
			final imported: Null<Built> = constructs.importOf(path);
			if (imported == null) return 'the grammar builds no import of `$path`';
			imports.push(imported);
		}
		return null;
	}

	/**
	 * The interface file's top-level nodes: the module's direct children plus
	 * one level into any `Conditional` (`#if`) wrapper, so imports / sibling
	 * types guarded by conditional compilation are still seen.
	 */
	private static function topLevel(tree: QueryNode): Array<QueryNode> {
		final out: Array<QueryNode> = [];
		for (child in tree.children) {
			out.push(child);
			if (child.kind == 'Conditional') for (inner in child.children) out.push(inner);
		}
		return out;
	}

	private static function findInterface(node: QueryNode, name: String): Null<QueryNode> {
		return node.kind == 'InterfaceDecl' && node.name == name ? node : node.children.findMap(child -> findInterface(child, name));
	}

	/**
	 * Parse the `--bodies` payload into method bodies and extra imports. A
	 * line `@@ <name>` opens a section; lines until the next `@@` (or EOF) are
	 * its content. The reserved section `@@ imports` contributes one statement
	 * per non-blank line, built by `constructs` — a bare module path or a whole
	 * `import` / `using` line, see `spelledImport`; `@@ doc` is the type doc-comment;
	 * every other section is a method body (leading / trailing blank lines
	 * trimmed). Content before the first `@@` is ignored. Returns the FIRST
	 * unusable `@@ imports` line as a refusal, else null.
	 */
	private static function parseSections(
		raw: String, constructs: Constructs, bodies: Map<String, String>, imports: Array<Built>
	): Null<String> {
		final lines: Array<String> = raw.split('\n');
		var section: Null<String> = null;
		var failure: Null<String> = null;
		final buf: Array<String> = [];
		inline function flush(): Void {
			if (section == null) return;
			if (section == 'imports') {
				for (line in buf) if (line.trim() != '') {
					final spelled: Null<ImportSpelled> = spelledImport(line);
					final stmt: Null<Built> = if (spelled == null)
						null
					else if (spelled.keyword == ImportSpelling.USING_WORD)
						constructs.usingOf(spelled.path)
					else
						constructs.importOf(spelled.path);
					if (spelled == null)
						failure ??= '@@ imports: ${ImportSpelling.notAPath(line)}';
					else if (stmt == null)
						failure ??= '@@ imports: the grammar builds no statement for "${spelled.path}"';
					else
						imports.push(stmt);
				}
			} else {
				bodies[section] = SourceComments.trimBlankEdges(buf).join('\n');
			}
		}
		for (line in lines) {
			if (line.startsWith('@@ ')) {
				flush();
				section = line.substr(3).trim();
				buf.resize(0);
			} else if (section != null) {
				buf.push(line);
			}
		}
		flush();
		return failure;
	}

	/**
	 * One `@@ imports` line read as a statement, or null when it is neither spelling — a bare module path or a whole
	 * `import x.Y;` / `using x.Y;` line, read by `ImportSpelling`, the reader `add-import` and `remove-import` share.
	 */
	private static function spelledImport(line: String): Null<ImportSpelled> {
		final spelled: Null<ImportSpelled> = ImportSpelling.split(line.trim());
		return spelled == null || spelled.path == '' || !ImportSpelling.isModulePath(spelled.path) ? null : spelled;
	}

	/**
	 * The `@@ <key>` section's content, removed from `bodies` so the remaining entries are
	 * method bodies and nothing else — the reserved sections are read out one by one and
	 * every one of them was its own read-then-remove pair in `create`.
	 */
	private static function takeSection(bodies: Map<String, String>, key: String): Null<String> {
		final value: Null<String> = bodies[key];
		if (value != null) bodies.remove(key);
		return value;
	}

	/** Order-preserving de-duplication of import statements by their text. */
	private static function dedup(imports: Array<Built>): Array<Built> {
		final out: Array<Built> = [];
		for (statement in imports) if (!out.exists(kept -> kept.text == statement.text)) out.push(statement);
		return out;
	}

	/**
	 * Validate that the chosen `kind` is compatible with the supplied options:
	 * `--implements` requires a class, `--extends` applies only to extendable
	 * kinds and a class extends at most one type, and `--kind abstract` requires
	 * an `--underlying`. Returns the refusal message, or null when the spec is
	 * consistent.
	 */
	private static function validateSpec(spec: NewFileSpec, kind: String, extendsList: Array<String>): Null<String> {
		return if (spec.ifaceSimple != null && kind != 'class')
			'--implements requires --kind class'
		else if (extendsList.length > 0 && !EXTENDABLE_KINDS.contains(kind))
			'--extends does not apply to a $kind'
		else if (kind == 'class' && extendsList.length > 1)
			'a class extends at most one type (got ${extendsList.length})'
		else if (kind == 'abstract' && spec.underlying == null)
			'--kind abstract requires --underlying <T>'
		else
			null;
	}

	/**
	 * When `spec` carries a resolved interface (`--implements`), stub every
	 * interface method into `members` with the right signature — filling from a
	 * matching `@@ <method>` body in `bodies`, else the default `STUB` (recorded
	 * in `stubbed`) — and carry the imports the signatures need into `imports`. A
	 * no-op when no interface is resolved. Returns a refusal when the interface
	 * source does not parse, the interface is absent, a `@@` section names no
	 * method on it, or the grammar reads no method in a signature and its body; null otherwise.
	 */
	private static function implementInterface(
		spec: NewFileSpec, plugin: GrammarPlugin, constructs: Constructs, bodies: Map<String, String>, imports: Array<Built>,
		members: Array<Built>, stubbed: Array<String>
	): Null<String> {
		final ifaceSimple: Null<String> = spec.ifaceSimple;
		final ifaceSource: Null<String> = spec.ifaceSource;
		final ifaceModule: Null<String> = spec.ifaceModule;
		if (ifaceSimple == null || ifaceSource == null || ifaceModule == null) return null;

		final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, ifaceSource);
		if (tree == null) return 'could not parse the resolved interface source';
		final iface: Null<QueryNode> = findInterface(tree, ifaceSimple);
		if (iface == null) return 'no interface "$ifaceSimple" in the resolved source';

		final importError: Null<String> = carryImports(tree, ifaceSource, ifaceModule, ifaceSimple, spec.pkg, constructs, imports);
		if (importError != null) return importError;

		final methodNames: Array<String> = [];
		for (member in iface.children) if (member.kind == 'FnMember') {
			final memberSpan: Null<Span> = member.span;
			final sig: Null<String> = memberSpan == null ? null : MemberHeader.of(member, ifaceSource, plugin.refShape(), memberSpan.from);
			final name: Null<String> = member.name;
			if (sig == null || name == null) continue;
			methodNames.push(name);
			final body: Null<String> = bodies[name];
			if (body == null) stubbed.push(name);
			// The signature is a copied header and the body the caller's statements; only the access and the braces join them.
			final method: Null<Built> = copiedWhole(constructs, 'public $sig {\n${body ?? STUB}\n}', Members);
			if (method == null) return 'the grammar reads no method `$name` in its signature and the @@ $name body';
			members.push(method);
		}
		for (key in bodies.keys()) if (!methodNames.contains(key))
			return '@@ $key names no method on $ifaceSimple (have: ${methodNames.join(', ')})';
		return null;
	}

	/**
	 * The declared type of `members`; when `constructible` and they declare no constructor, a public no-arg one
	 * leads them. Whether they declare one is read off the parsed declaration, never off the members' text.
	 */
	private static function declaredOf(
		spec: NewFileSpec, plugin: GrammarPlugin, constructs: Constructs, header: TypeHeader, constructible: Bool, members: Array<Built>
	): Either<String, Built> {
		final noMembers: String = 'the grammar builds no ${spec.kind ?? CLASS_KIND} `${spec.className}` of these members';
		final own: Null<Built> = constructs.declaredType(header, members);
		if (own == null) return Left(noMembers);
		if (!constructible || declaresMember(plugin, own, spec.className, plugin.refShape().constructorName)) return Right(own);
		final ctor: Null<Built> = constructorOf(plugin, constructs, Public);
		if (ctor == null) return Left('the grammar builds no constructor for `${spec.className}`');
		final led: Array<Built> = [ctor];
		final declared: Null<Built> = constructs.declaredType(header, led.concat(members));
		return declared == null ? Left(noMembers) : Right(declared);
	}

	/** Does the type `typeName` that `declared` builds declare a member named `name`, in any branch? */
	private static function declaresMember(plugin: GrammarPlugin, declared: Built, typeName: String, name: Null<String>): Bool {
		final source: String = declared.text;
		final tree: Null<QueryNode> = name == null ? null : ParseGate.parseOrNull(plugin, source);
		final decl: Null<TypeDeclMatch> = tree == null ? null : RefactorSupport.uniqueTypeDeclNamed(tree, typeName);
		return name != null && decl != null
			&& MemberBranchScan.declaresMemberNamed(decl, plugin.refShape(), source, name, plugin.lexicalRegions.bind(source));
	}

}
