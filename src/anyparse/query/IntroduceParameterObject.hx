package anyparse.query;

import anyparse.query.CallSites.CollectResult;
import anyparse.query.CanonicalEdit.EditResult;
import anyparse.query.Constructs.Built;
import anyparse.query.Constructs.FieldValue;
import anyparse.query.Constructs.Parameter;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.Refs.RefKind;
import anyparse.runtime.Span;
import anyparse.util.Compare;

using anyparse.util.Strings;

/** A resolved parameter to fold into the object: its name, type source, and node. */
private typedef Field = { var name: String; var type: String; var node: QueryNode; }

/** Everything resolved before edits are built. */
private typedef Prep = {
	var decl: QueryNode;
	var declSpan: Span;
	var params: Array<QueryNode>;
	var rng: { start: Int, end: Int };
	var fields: Array<Field>;
	var obj: String;
	var name: String;
}

/** A computed value or an error message. */
private enum Prepared {
	Ready(prep: Prep);
	Refused(message: String);
}

/**
 * `introduce-parameter-object` — replace a contiguous run of a function's
 * parameters with a single object parameter of a generated typedef, so a
 * clump of positional arguments ("x, y") travels as one value ("point").
 * The signature, the body's references to those parameters, and every
 * resolvable in-file call site are rewritten together; a new module-level
 * `typedef` collects the folded fields.
 *
 *     function move(x: Int, y: Int, dur: Float) { … x … y … }
 *     move(1, 2, 0.5);
 *
 * with `--params x,y --as Point` becomes
 *
 *     function move(point: Point, dur: Float) { … point.x … point.y … }
 *     move({x: 1, y: 2}, 0.5);
 *     typedef Point = { x:Int, y:Int }
 *
 * ## Boundary
 *
 * The chosen parameters must be a CONTIGUOUS run and each must carry an
 * explicit type (the typedef needs field types). Reuses the `CallSites`
 * completeness proof: an unresolvable / receiver-qualified / arity-
 * mismatched call refuses the whole change (like `remove-param`). A
 * parameter used through a short string interpolation is refused (a braced
 * interpolation is rewritten fine). Method call sites in OTHER files are
 * out of scope (advisory).
 */
@:nullSafety(Strict)
final class IntroduceParameterObject {

	/**
	 * Fold `paramNames` of the function at `line:col` in `source` into one
	 * object parameter of a new typedef `typeName` (parameter name
	 * `objName`, defaulting to the lower-camel of `typeName`). Returns
	 * `Ok(rewritten)` or an `Err`. PURE.
	 *
	 * `optsJson` is the `hxformat.json` governing the file the caller will write this back to. Omitting it
	 * is NOT a neutral default: the source then reads as drifted under compiled defaults and the edit falls
	 * back to a plain splice, which silently forfeits the canonical-out half. A canonical source instead
	 * comes back canonical — and can now be REFUSED where it never was, when the writer cannot settle the
	 * spliced result; that is the same contract `extract-interface` and `extract-superclass` carry.
	 */
	public static function introduce(
		source: String, line: Int, col: Int, paramNames: Array<String>, typeName: String, objName: Null<String>, plugin: GrammarPlugin,
		shape: RefShape, ?optsJson: String, ?file: String
	): EditResult {
		if (!typeName.isIdentifier()) return Err('type name "$typeName" is not a valid identifier');
		if (paramNames.length == 0) return Err('no parameters named — nothing to fold');

		final tree: QueryNode = switch ParseGate.parse(plugin, source, 'source') {
			case Unparsed(message): return Err(message);
			case Parsed(parsed): parsed;
		};

		final prep: Prep = switch resolvePrep(source, tree, line, col, paramNames, typeName, objName, plugin, shape) {
			case Refused(message): return Err(message);
			case Ready(p): p;
		};

		final build: Null<Constructs> = plugin.constructs();
		final objType: Null<Built> = build?.typeRef(typeName);
		final param: Null<Built> = objType == null ? null : build?.parameter(prep.obj, objType);
		final structure: Null<Built> = build == null ? null : structureOf(build, typeName, prep.fields);
		if (build == null || param == null || structure == null)
			return Err('the grammar builds no object parameter "${prep.obj}" of "$typeName" — refusing (nothing written)');

		final edits: Array<{ span: Span, text: String }> = [];
		final sigFrom: Int = firstSpan(prep.params[prep.rng.start]).from;
		final sigTo: Int = firstSpan(prep.params[prep.rng.end]).to;
		edits.push({ span: new Span(sigFrom, sigTo), text: param.text });

		final bodyErr: Null<String> = bodyRefEdits(tree, source, prep.fields, prep.obj, shape, build, edits);
		if (bodyErr != null) return Err(bodyErr);
		final callErr: Null<String> = callSiteEdits(
			prep, tree, source, shape, build, edits, SignatureEdit.receiversOf(file, source, plugin, shape, prep.declSpan.from)
		);
		if (callErr != null) return Err(callErr);

		edits.push({ span: new Span(source.length, source.length), text: '\n\n${structure.text}\n' });

		// The WRITER gives back the separator the appended typedef doubles, and it is the only thing that
		// can: the hand-rolled newline-run collapse that stood here read the WHOLE FILE as text, so it also
		// shortens a run inside a string literal or a block comment anywhere in the file: folding two
		// parameters of one method took an untouched sibling's `"one\n\n\nfour"` down to `"one\n\nfour"`.
		final rewritten: String = switch CanonicalEdit.editKeepingCanonical(source, edits, plugin, optsJson) {
			case Err(message): return Err(message);
			case Ok(text, _): text;
		};
		final unparsed: Null<String> = ParseGate.refusal(plugin, rewritten, 'rewritten source');
		return unparsed != null ? Err(unparsed) : Ok(rewritten);
	}

	/**
	 * Resolve the function, the contiguous parameter run, their typed
	 * fields, and the object parameter name — running every refusal before
	 * any edit is built.
	 */
	private static function resolvePrep(
		source: String, tree: QueryNode, line: Int, col: Int, paramNames: Array<String>, typeName: String, objName: Null<String>,
		plugin: GrammarPlugin, shape: RefShape
	): Prepared {
		final cursor: Int = Span.offsetOf(source, line, col);
		final cursorNode: Null<QueryNode> = RefactorSupport.resolveCursorNode(tree, cursor, source);
		if (cursorNode == null) return Refused('position $line:$col is not on a function or a call');
		final name: Null<String> = cursorNode.name;
		if (name == null) return Refused('position $line:$col is not on a function or a call');
		final nameNN: String = name;
		final decl: Null<QueryNode> = CallSites.resolveFnDecl(cursorNode, tree, nameNN, shape);
		if (decl == null || !MemberKinds.FN_DECL_KINDS.contains(decl.kind))
			return Refused('could not resolve a function "$nameNN" at $line:$col');
		final declNN: QueryNode = decl;
		final declSpan: Null<Span> = declNN.span;
		if (declSpan == null) return Refused('"$nameNN" declaration has no source span');
		final declSpanNN: Span = declSpan;

		final params: Array<QueryNode> = CallSites.leadingParams(declNN, shape);
		for (pn in paramNames) if (params.filter(p -> p.name == pn).length == 0)
			return Refused('parameter "$pn" is not a parameter of "$nameNN"');
		final rng: Null<{ start: Int, end: Int }> = contiguousRange(params, paramNames);
		if (rng == null) return Refused('parameters ${paramNames.join(', ')} are not a contiguous run of "$nameNN"\'s parameters');
		final rngNN: { start: Int, end: Int } = rng;

		final fields: Array<Field> = [];
		final typeErr: Null<String> = resolveFields(params, rngNN, source, plugin, fields);
		if (typeErr != null) return Refused(typeErr);

		final obj: String = objName ?? SourceText.lowerCamel(typeName);
		if (!obj.isIdentifier()) return Refused('object parameter name "$obj" is not a valid identifier');
		for (p in params) if (p.name == obj && !paramNames.contains(p.name))
			return Refused('object name "$obj" collides with an existing parameter — pass --name');

		final interpErr: Null<String> = interpolationRefusal(tree, fields, shape);
		return interpErr != null
			? Refused(interpErr)
			: Ready({
				decl: declNN,
				declSpan: declSpanNN,
				params: params,
				rng: rngNN,
				fields: fields,
				obj: obj,
				name: nameNN
			});
	}

	/**
	 * The contiguous index range [start, end] of `params` that exactly
	 * covers `paramNames` (order-independent), or null when a name is
	 * missing or the matched indices are not adjacent.
	 */
	private static function contiguousRange(params: Array<QueryNode>, paramNames: Array<String>): Null<{ start: Int, end: Int }> {
		final indices: Array<Int> = [];
		for (want in paramNames) {
			var found: Int = -1;
			for (i => p in params) if (p.name == want) found = i;
			if (found < 0) return null;
			indices.push(found);
		}
		indices.sort(Compare.compareInt);
		for (i in 1...indices.length) if (indices[i] != indices[i - 1] + 1) return null;
		return { start: indices[0], end: indices[indices.length - 1] };
	}

	/** Resolve each param in the range to a typed field (in signature order). Non-null error on a missing type. */
	private static function resolveFields(
		params: Array<QueryNode>, rng: { start: Int, end: Int }, source: String, plugin: GrammarPlugin, out: Array<Field>
	): Null<String> {
		final provider: Null<TypeInfoProvider> = plugin is TypeInfoProvider ? cast plugin : null;
		final types: Map<Int, String> = provider != null ? provider.declaredTypeSources(source) : [];
		for (i in rng.start ... rng.end + 1) {
			final p: QueryNode = params[i];
			final pName: Null<String> = p.name;
			final pSpan: Null<Span> = p.span;
			if (pName == null || pSpan == null) return 'a folded parameter has no name / span';
			final type: Null<String> = types[pSpan.from];
			if (type == null) return 'parameter "$pName" has no explicit type — introduce-parameter-object needs one';
			final pNameNN: String = pName;
			final typeNN: String = type;
			out.push({ name: pNameNN, type: typeNN, node: p });
		}
		return null;
	}

	/** The span of a param / arg node (its own span). */
	private static function firstSpan(node: QueryNode): Span {
		return node.span ?? new Span(0, 0);
	}

	/**
	 * Refuse when a folded parameter is read through a braceless `$param` interpolation — that
	 * position takes a bare identifier only, so it would need `${obj.param}`, which this op does
	 * not synthesise (a braced `${param}` IS handled by the body-reference rewrite).
	 *
	 * Asked of the resolution index, which classifies the read and binds it to this parameter.
	 * The predecessor scanned the declaration's raw text for `$<name>`, which also matched the
	 * name in a comment, in a non-interpolating double-quoted literal, and after an escaped `$$`
	 * — every one of those a refusal with no read behind it.
	 */
	private static function interpolationRefusal(tree: QueryNode, fields: Array<Field>, shape: RefShape): Null<String> {
		for (f in fields) {
			final fSpan: Null<Span> = f.node.span;
			if (fSpan == null) continue;
			final binding: Int = fSpan.from;
			for (hit in Refs.find(f.name, tree, shape)) {
				final b: Null<Span> = hit.bindingSpan;
				if (hit.interpolated && b != null && b.from == binding)
					return 'parameter "${f.name}" is used in a short string interpolation ($$${f.name}) — '
						+ 'rewrite that interpolation with { } braces first, then retry';
			}
		}
		return null;
	}

	/** Prefix each in-body reference to a folded parameter with `obj.`. */
	private static function bodyRefEdits(
		tree: QueryNode, source: String, fields: Array<Field>, obj: String, shape: RefShape, build: Constructs,
		edits: Array<{ span: Span, text: String }>
	): Null<String> {
		final owner: Null<Built> = build.typeRef(obj);
		for (f in fields) {
			final reference: Null<Built> = owner == null ? null : build.qualified(owner, f.name);
			if (reference == null) return 'the grammar builds no reference "$obj.${f.name}" — refusing (nothing written)';
			final fSpan: Null<Span> = f.node.span;
			if (fSpan == null) continue;
			final binding: Int = fSpan.from;
			for (hit in Refs.find(f.name, tree, shape)) if (hit.kind != RefKind.Decl) {
				final b: Null<Span> = hit.bindingSpan;
				if (b == null || b.from != binding) continue;
				final at: Int = SourceText.identTokenOffset(source, hit.span, f.name);
				if (at >= 0 && source.substr(at, f.name.length) == f.name)
					edits.push({ span: new Span(at, at + f.name.length), text: reference.text });
			}
		}
		return null;
	}

	/** Replace the folded-argument run at every resolvable call site with an object literal. */
	private static function callSiteEdits(
		prep: Prep, tree: QueryNode, source: String, shape: RefShape, build: Constructs, edits: Array<{ span: Span, text: String }>,
		receivers: Null<QualifiedReceiver>
	): Null<String> {
		final collected: CollectResult = CallSites.collect(prep.decl, tree, source, prep.name, prep.declSpan.from, shape, receivers);
		final sites: Array<QueryNode> = switch collected {
			case CErr(message): return message;
			case COk(list): list;
		};
		for (call in sites) {
			final args: Array<QueryNode> = call.children.slice(1);
			if (args.length != prep.params.length)
				return 'call at ${CallSites.posOf(source, call.span)} has ${args.length} args, expected ${prep.params.length} '
					+ '— cannot fold calls with omitted optional arguments';
			final from: Int = firstSpan(args[prep.rng.start]).from;
			final to: Int = firstSpan(args[prep.rng.end]).to;
			final values: Array<FieldValue> = [];
			for (i in prep.rng.start ... prep.rng.end + 1) {
				final value: Null<Built> = build.copied(source, firstSpan(args[i]), Expression);
				if (value == null)
					return 'the grammar copies no argument ${i + 1} of the call at ${CallSites.posOf(source, call.span)} — refusing';
				final present: Built = value;
				values.push({ name: prep.fields[i - prep.rng.start].name, value: present });
			}
			final literal: Null<Built> = build.structureLiteral(values);
			if (literal == null) return 'the grammar builds no object for the call at ${CallSites.posOf(source, call.span)} — refusing';
			edits.push({ span: new Span(from, to), text: literal.text });
		}
		return null;
	}

	/** The declaration of the structure type `typeName` holding `fields`; null when the grammar builds none. */
	private static function structureOf(build: Constructs, typeName: String, fields: Array<Field>): Null<Built> {
		final typed: Array<Parameter> = [];
		for (f in fields) {
			final spelled: Null<Built> = build.typeRef(f.type);
			if (spelled == null) return null;
			final type: Built = spelled;
			typed.push({ name: f.name, type: type });
		}
		return build.structureType(typeName, typed);
	}

}
