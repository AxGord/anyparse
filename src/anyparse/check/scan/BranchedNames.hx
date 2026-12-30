package anyparse.check.scan;

import anyparse.query.AncestorTable;
import anyparse.query.CondDirectives;
import anyparse.query.CondRegionLiveness;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeSyntax;

using anyparse.util.Arrays;

/**
 * The one answer to "may this name or written type denote another type in another build", over the builds `facts` holds in:
 * a name imported per `#if` branch, an alias whose target is written per branch, a written type that is itself under `#if`.
 * Every answer is the reason, or null.
 */
@:nullSafety(Strict) final class BranchedNames {

	/** How every reason ends. */
	public static final CONSEQUENCE: String = 'so another build may type this differently';

	/** What a reason says of one name declared several times. */
	public static final DIFFERS: String = 'is declared per `#if` branch and the declarations do not all write one type, $CONSEQUENCE';

	private final _plugin: GrammarPlugin;
	private final _shape: RefShape;
	private final _index: SymbolIndex;
	private final _facts: DefineFacts;

	public function new(plugin: GrammarPlugin, index: SymbolIndex, facts: DefineFacts) {
		_facts = facts;
		_plugin = plugin;
		_index = index;
		_shape = plugin.refShape();
	}

	/** The written type `written` of `label` in `file`: written per branch itself, or spelling a name imported per branch. */
	public function spelled(written: String, file: FileInfo, label: String): Null<String> {
		final parts: Array<TypeSyntax> = _index.typeSyntax(written)?.descendants() ?? [];
		return parts.exists(part -> part.shape.match(Conditional(_)))
			? 'the type `$label` writes is itself written per `#if` branch, $CONSEQUENCE'
			: headsOf(written).findMap(head -> imported(head, file));
	}

	/** The first segment of every named type `written` spells. */
	public function headsOf(written: String): Array<String> {
		return pathsOf(_index.typeSyntax(written)).map(path -> path.split('.')[0]);
	}

	/** The name `name` read in `file`, which an import of the file binds. */
	public function imported(name: String, file: FileInfo): Null<String> {
		return _index.refs.importVariesByBranch(name, file, (from, imp) -> compiled(from, imp.guarded, imp.span))
			? '`$name` is imported per `#if` branch, $CONSEQUENCE' : null;
	}

	/** What the alias `decl` stands for, through every alias behind it: it is one name in every build, its target is not. */
	public function aliased(decl: ResolvedType, ?behind: Array<ResolvedType>): Null<String> {
		final before: Array<ResolvedType> = behind ?? [];
		final target: Null<ResolvedType> = before.exists(b -> AncestorTable.same(b, decl))
			? null : _index.typing.ancestors.aliasTarget(decl);
		return retargeted(decl) ?? (target == null ? null : aliased(target, before.concat([decl])));
	}

	/** A type `written` in `file` spells, its arguments included, that `aliased` answers: what is taken out of it varies. */
	public function opened(written: String, file: FileInfo): Null<String> {
		return pathsOf(_index.typeSyntax(written))
			.findMap(path -> _index.resolveTypeRefsFrom(path, file.file).findMap(decl -> aliased(decl)));
	}

	/** The paths `written` names under a region of its own; none for a type written once. */
	public function pathsPerBranch(written: String): Array<String> {
		final parts: Array<TypeSyntax> = _index.typeSyntax(written)?.descendants() ?? [];
		return parts.filter(part -> part.shape.match(Conditional(_))).flatMap(pathsOf);
	}

	/** Whether `a` and `b` write the same types, place by place; a place written with no type agrees with nothing. */
	public function sameTypes(a: Array<Null<String>>, b: Array<Null<String>>): Bool {
		if (a.length != b.length) return false;
		for (i => type in a) if (!sameType(type, b[i])) return false;
		return true;
	}

	/** Whether none of the builds compiles the offset `at` of `file`. */
	public function excludes(file: String, at: Int): Bool {
		final source: Null<String> = provesNothing() ? null : _index.sourceOf(file);
		return source != null
			&& CondRegionLiveness.deadSpans(source, _shape, [_facts], _plugin.lexicalRegions(source))
				.exists(span -> span.from <= at && at < span.to);
	}

	/** Whether the builds compile `span` of `file`: null when only some of them may. */
	public function compiled(file: String, guarded: Bool, span: Span): Null<Bool> {
		if (!guarded) return true;
		if (excludes(file, span.from)) return false;
		final source: Null<String> = _index.sourceOf(file);
		return source != null && CondRegionLiveness.unprovenUnder(source, _shape, [span], _facts, _plugin.lexicalRegions(source)) == null
			? true : null;
	}

	private inline function provesNothing(): Bool {
		return _facts.defined.length == 0 && _facts.undefined.length == 0;
	}

	private function sameType(a: Null<String>, b: Null<String>): Bool {
		final left: Null<TypeSyntax> = a == null ? null : _index.typeSyntax(a);
		final right: Null<TypeSyntax> = b == null ? null : _index.typeSyntax(b);
		return left != null && right != null && left.spellsAs(right);
	}

	/** The target `decl` itself writes, when it is an alias. */
	private function retargeted(decl: ResolvedType): Null<String> {
		final type: TypeDeclInfo = decl.type;
		final isAlias: Bool = (_shape.aliasingDeclKinds ?? []).contains(type.kind)
			&& !(_shape.underlyingThisTypeKinds ?? []).contains(type.kind);
		final file: String = decl.file.file;
		final source: Null<String> = _index.sourceOf(file);
		if (!isAlias || type.isAnonStruct || source == null) return null;
		final live: Array<DeclBranch> = type.branches.filter(b -> !excludes(file, b.span.from));
		final directives: Array<CondDirective> = CondDirectives.scan(source, _shape, () -> _plugin.lexicalRegions(source));
		return live.length < 2 && !live.exists(b -> CondDirectives.startingIn(directives, b.span.from, b.span.to).length > 0)
			? null : '`${type.name}` names another type per `#if` branch, $CONSEQUENCE';
	}

	private static function pathsOf(type: Null<TypeSyntax>): Array<String> {
		return [
			for (part in type?.descendants() ?? [])
				switch part.shape {
					case Nominal(path, _): path;
					case _: continue;
				}
		];
	}

}
