package anyparse.macro;

#if macro
import anyparse.core.LoweringCtx;
import anyparse.core.Mode;
import anyparse.core.ShapeTree;
import anyparse.macro.strategy.Bin;
import anyparse.macro.strategy.Kw;
import anyparse.macro.strategy.Lit;
import anyparse.macro.strategy.Postfix;
import anyparse.macro.strategy.Pratt;
import anyparse.macro.strategy.Prefix;
import anyparse.macro.strategy.Re;
import anyparse.macro.strategy.Skip;
import anyparse.macro.strategy.Ternary;
import haxe.macro.Context;
import haxe.macro.Expr;
import haxe.macro.ExprTools;
import haxe.macro.Type;
import anyparse.macro.MacroNames.*;

using Lambda;

/** The grammar root, its schema path and the resolved format — what every `@:build` entry starts from. */
private typedef ResolvedTarget = {
	typePath: String,
	rootType: Type,
	schemaTypePath: String,
	formatInfo: FormatReader.FormatInfo
};
/**
 * `@:build` entry point. Applied to a marker class like
 * `JValueParser` with the grammar root type as an argument:
 *
 * ```haxe
 * @:build(anyparse.macro.Build.buildParser(anyparse.grammar.json.JValue))
 * class JValueParser {}
 * ```
 *
 * The marker-class pattern is deliberate: placing `@:build` on the
 * grammar enum itself was tried first but Haxe's enum constructor
 * information is not available at `@:build` time on the enum — the
 * macro sees an empty `names` list and ends up generating an empty
 * parser. A side-class reads the grammar type *after* it has been
 * fully elaborated, which is exactly what we need.
 *
 * The pipeline runs:
 *
 *  1. Resolve the grammar root (`Context.getType(fullTypePath)`).
 *  2. Read `@:schema(Format)` off the grammar and resolve the format.
 *  3. `ShapeBuilder` walks the root into a `ShapeTree`.
 *  4. `StrategyRegistry` runs the annotate pass.
 *  5. `Lowering` produces one `GeneratedRule` per discovered rule.
 *  6. `Codegen` turns the rules into `Array<Field>` and returns them
 *     so that Haxe installs them as the marker class's body.
 */
class Build {

	public static macro function buildParser(target: Expr, ?options: Expr): Array<Field> {
		final resolved: ResolvedTarget = resolveTarget(target, 'buildParser');
		final rootType: Type = resolved.rootType;
		final formatInfo: FormatReader.FormatInfo = resolved.formatInfo;

		final ctx: LoweringCtx = new LoweringCtx();
		ctx.mode = Mode.Fast;
		ctx.trivia = readBoolOption(options, 'trivia', false);
		ctx.spans = readBoolOption(options, 'spans', false);
		if (ctx.spans) ctx.mode = Mode.Tolerant;

		final shape: ShapeBuilder.ShapeResult = buildShapeWithTrivia(formatInfo, rootType, ctx);
		if (ctx.spans) SpanTypeSynth.arm(shape);

		#if anyparse_trivia_dump
		for (name => node in shape.rules) {
			final bearing: Bool = node.annotations.get(AnnotationKeys.TRIVIA_BEARING) == true;
			Sys.println('// trivia.bearing: $name = $bearing');
		}
		#end

		registerStrategies(shape, ctx);

		final deferred: Bool = DeferredLowering.enabled(shape, formatInfo.isBinary);
		final lowering: Lowering = new Lowering(shape, formatInfo, ctx, deferred);
		final rules: Array<GeneratedRule> = lowering.generate();

		final rootSimple: String = simpleName(shape.root);
		final rootNode: anyparse.core.ShapeTree.ShapeNode = shape.rules[shape.root];
		final rootTriviaBearing: Bool = ctx.trivia && rootNode != null && rootNode.annotations[AnnotationKeys.TRIVIA_BEARING] == true;
		final rootSpansBearing: Bool = ctx.spans && rootNode != null && rootNode.kind != Terminal;
		final rootReturnCT: ComplexType = TPath(
			if (rootSpansBearing)
				{
					pack: synthPackOf(shape.root, SPANS_SUBPACK),
					name: SYNTH_MODULE_LEAF,
					sub: '${rootSimple}S',
					params: []
				}
			else if (rootTriviaBearing)
				{
					pack: synthPackOf(shape.root, TRIVIA_SUBPACK),
					name: SYNTH_MODULE_LEAF,
					sub: '${rootSimple}T',
					params: []
				}
			else
				{ pack: packOf(shape.root), name: rootSimple, params: [] }
		);
		final rootFnName: String = if (rootSpansBearing)
			'parse${rootSimple}S';
		else if (rootTriviaBearing)
			'parse${rootSimple}T';
		else
			'parse$rootSimple';
		final entries: Array<Codegen.ParserEntry> = readTypeListOption(options, 'entries').map(path -> parserEntryOf(path, shape, ctx));
		if (entries.length > 0 && (formatInfo.isBinary || ctx.spans))
			Context.fatalError(
				'Build.buildParser: the entries option is supported for text parsers without spans only', Context.currentPos()
			);
		final fields: Array<Field> = Codegen.emit(
			rules, shape.root, rootReturnCT, formatInfo, ctx.trivia, rootFnName, CondConditionReader.of(shape), entries, deferred
		);
		if (!ctx.trivia && !ctx.spans && !deferred) NativeDocLowering.overParser(fields, shape, formatInfo, rootReturnCT);

		#if anyparse_dump
		final printer: haxe.macro.Printer = new haxe.macro.Printer();
		for (f in fields) Sys.println('// field: ${printer.printField(f)}');
		#end

		return CppLiteralGuard.guard(fields);
	}

	/**
	 * `@:build` entry point for the generic AST transform — a deep
	 * whole-tree rewrite with per-node-type hooks, the multi-type
	 * generalization of `haxe.macro.ExprTools.map`. Applied to a marker
	 * class with the grammar root as its single argument:
	 *
	 * ```haxe
	 * @:build(anyparse.macro.Build.buildTransform(anyparse.grammar.haxe.HxModule))
	 * class HxModuleAst {}
	 * ```
	 *
	 * It resolves the root type and its `@:schema` format, runs
	 * `ShapeBuilder` to obtain the same `ShapeTree` the parser and writer
	 * see, then hands the tree to `TransformLowering` → `TransformCodegen`,
	 * which emit:
	 *  - one `private static _transform<T>(node:T, visit):T` per grammar
	 *    type reachable from the root — a bottom-up walk that recurses
	 *    every grammar-typed child via its own `_transform`, rebuilds the
	 *    node, then applies the matching `visit` hook if set;
	 *  - the public `transform(root:Root, visit):Root` entry; and
	 *  - a `<RootSimple>Transform` typedef (one optional `T -> T` hook per
	 *    grammar type) for the `visit` argument.
	 *
	 * The transform pass is strategy-/format-policy-agnostic: it needs
	 * only the base shape (`Alt`/`Seq`/`Star`/`Ref`/`Terminal` kinds with
	 * `base.*` annotations) to know which children are grammar nodes
	 * versus copied-through primitive leaves — so it skips the
	 * strategy-annotate, trivia and span passes the parser/writer run.
	 * Plain types only: the `*T` trivia/span paired types are not
	 * generated over (format-preserving transform is a later slice).
	 */
	public static macro function buildTransform(target: Expr): Array<Field> {
		final resolved: ResolvedTarget = resolveTarget(target, 'buildTransform');
		final rootType: Type = resolved.rootType;
		final formatInfo: FormatReader.FormatInfo = resolved.formatInfo;

		final shapeBuilder: ShapeBuilder = new ShapeBuilder(formatInfo);
		final shape: ShapeBuilder.ShapeResult = shapeBuilder.build(rootType);

		final result: TransformLowering.TransformResult = new TransformLowering(shape).generate();
		final fields: Array<Field> = TransformCodegen.emit(result);

		#if anyparse_dump
		final printer: haxe.macro.Printer = new haxe.macro.Printer();
		for (f in fields) Sys.println('// transform field: ${printer.printField(f)}');
		#end

		return CppLiteralGuard.guard(fields);
	}

	public static macro function buildWriter(target: Expr, ?options: Expr, ?buildOptions: Expr): Array<Field> {
		final resolved: ResolvedTarget = resolveTarget(target, 'buildWriter');
		final rootType: Type = resolved.rootType;
		final formatInfo: FormatReader.FormatInfo = resolved.formatInfo;

		final optionsTypePath: Null<String> = extractTypePath(options);
		if (optionsTypePath == null && !formatInfo.isBinary)
			Context.fatalError(
				'Build.buildWriter: text writer requires an options typedef — use @:build(Build.buildWriter(${resolved.typePath}'
				+ ', <OptionsT>))',
				Context.currentPos()
			);
		if (optionsTypePath != null && formatInfo.isBinary)
			Context.fatalError(
				'Build.buildWriter: binary writer does not accept an options typedef — drop the second argument', Context.currentPos()
			);

		final ctx: LoweringCtx = new LoweringCtx();
		ctx.mode = Mode.Fast;
		ctx.trivia = readBoolOption(buildOptions, 'trivia', false);
		if (ctx.trivia && formatInfo.isBinary)
			Context.fatalError('Build.buildWriter: {trivia: true} is not supported for binary writers', Context.currentPos());

		final shape: ShapeBuilder.ShapeResult = buildShapeWithTrivia(formatInfo, rootType, ctx);

		registerStrategies(shape, ctx);

		final textLowering: Null<WriterLowering> = formatInfo.isBinary ? null : new WriterLowering(shape, formatInfo, ctx);
		final rules: Array<WriterLowering.WriterRule> = textLowering == null
			? new BinaryWriterLowering(shape).generate()
			: textLowering.generate();

		final rootSimple: String = simpleName(shape.root);
		final rootNode: anyparse.core.ShapeTree.ShapeNode = shape.rules[shape.root];
		final rootBearing: Bool = ctx.trivia && rootNode != null && rootNode.annotations[AnnotationKeys.TRIVIA_BEARING] == true;
		final rootReturnCT: ComplexType = rootBearing
			? TPath({
				pack: synthPackOf(shape.root, TRIVIA_SUBPACK),
				name: SYNTH_MODULE_LEAF,
				sub: '${rootSimple}T',
				params: []
			})
			: TPath({ pack: packOf(shape.root), name: rootSimple, params: [] });
		final rootFnName: String = rootBearing ? 'write${rootSimple}T' : 'write$rootSimple';
		final entries: Array<WriterCodegen.NodeEntry> = readTypeListOption(buildOptions, 'entries')
			.map(typePath -> nodeEntryOf(typePath, shape, ctx));
		if (entries.length > 0 && formatInfo.isBinary)
			Context.fatalError('Build.buildWriter: the entries option is not supported for binary writers', Context.currentPos());
		final fields: Array<Field> = WriterCodegen.emit(rules, shape.root, rootReturnCT, formatInfo, optionsTypePath, rootFnName, entries);
		if (textLowering != null) for (f in textLowering.extraFields) fields.push(f);
		if (!ctx.trivia) NativeDocLowering.overWriter(fields, shape, formatInfo, readBoolOption(buildOptions, 'direct', false));

		#if anyparse_dump
		final printer: haxe.macro.Printer = new haxe.macro.Printer();
		for (f in fields) Sys.println('// writer field: ${printer.printField(f)}');
		#end

		return CppLiteralGuard.guard(fields);
	}

	/**
	 * `@:build` entry of a marker class that wants the compact text of a schema's records and no document: one public
	 * `compact<Rule>(value)` per rule that writer can write (`NativeDocLowering`).
	 */
	public static macro function buildCompactWriter(target: Expr): Array<Field> {
		final resolved: ResolvedTarget = resolveTarget(target, 'buildCompactWriter');
		final ctx: LoweringCtx = new LoweringCtx();
		ctx.mode = Mode.Fast;
		return CppLiteralGuard.guard(
			NativeDocLowering.compactOnly(buildShapeWithTrivia(resolved.formatInfo, resolved.rootType, ctx), resolved.formatInfo)
		);
	}

	/** `@:build` entry of a write-options class: `OptionsRecord.build`. */
	public static macro function buildOptionsRecord(): Array<Field> {
		return CppLiteralGuard.guard(OptionsRecord.build());
	}

	/**
	 * `@:build` entry point for the query walker - the translation from the
	 * span-paired typed AST into the engine's `QueryNode` tree. Applied to a
	 * marker class with the grammar root as its single argument:
	 *
	 * ```haxe
	 * @:build(anyparse.macro.Build.buildQueryWalker(anyparse.grammar.haxe.HxModule))
	 * class HaxeQueryWalker {}
	 * ```
	 *
	 * Like `buildTransform` it needs only the BASE shape (`Alt` / `Seq` / `Star`
	 * / `Ref` / `Terminal` with `base.*` annotations), so the strategy-annotate
	 * and trivia passes the parser and writer run are skipped. It does arm
	 * `SpanTypeSynth`, because the walker is typed against the paired `*S` types
	 * that pass defines - arming is guarded by name, so doing it here as well as
	 * in `buildParser` defines nothing twice.
	 *
	 * `QueryWalkerLowering` then emits, per non-Terminal rule, the `_walk` /
	 * `_nameOf` / `_typeRefs` trio plus the public `walk` entry, and
	 * `QueryWalkerCodegen` turns them into fields.
	 */
	public static macro function buildQueryWalker(target: Expr, parser: Expr): Array<Field> {
		final resolved: ResolvedTarget = resolveTarget(target, 'buildQueryWalker');
		final rootType: Type = resolved.rootType;
		final formatInfo: FormatReader.FormatInfo = resolved.formatInfo;

		final shapeBuilder: ShapeBuilder = new ShapeBuilder(formatInfo);
		final shape: ShapeBuilder.ShapeResult = shapeBuilder.build(rootType);
		SpanTypeSynth.arm(shape);

		final result: QueryWalkerLowering.QueryWalkerResult = new QueryWalkerLowering(shape).generate();
		final fields: Array<Field> = QueryWalkerCodegen.emit(result, ExprTools.toString(parser));
		// Both passes emit onto the SAME marker class on purpose: the span-info
		// walk reuses the walker's generated `_nameOf` helpers.
		for (f in SpanInfoCodegen.emit(new SpanInfoLowering(shape).generate())) fields.push(f);

		#if anyparse_dump
		final printer: haxe.macro.Printer = new haxe.macro.Printer();
		for (f in fields) Sys.println('// query-walker field: ${printer.printField(f)}');
		#end

		return CppLiteralGuard.guard(fields);
	}

	/**
	 * `@:build` entry point for the LEXICAL pass - the answer to "which bytes of a source are
	 * not code", generated from the grammar's own declarations instead of hand-written per
	 * grammar. Applied to a marker class with the grammar root as its single argument:
	 *
	 * ```haxe
	 * @:build(anyparse.macro.Build.buildLexicalScan(anyparse.grammar.haxe.HxModule))
	 * class HaxeLexicalRegions {}
	 * ```
	 *
	 * Like `buildTransform` it needs only the BASE shape, so the strategy-annotate, trivia and
	 * span passes are skipped: the pass reads `@:lexical` / `@:balanced` / `@:re` / `@:lead` /
	 * `@:trail` / `@:lit` off `base.meta` directly, plus the format's comment delimiters, which
	 * `FormatReader` already resolves for the generated `skipWs`.
	 *
	 * `LexicalLowering` turns those declarations into one `LexRegionSpec` per non-code region
	 * and `LexicalCodegen` emits the specialised walk plus the two public entries every
	 * consumer calls.
	 */
	public static macro function buildLexicalScan(target: Expr): Array<Field> {
		final resolved: ResolvedTarget = resolveTarget(target, 'buildLexicalScan');
		final formatInfo: FormatReader.FormatInfo = resolved.formatInfo;

		final shapeBuilder: ShapeBuilder = new ShapeBuilder(formatInfo);
		final shape: ShapeBuilder.ShapeResult = shapeBuilder.build(resolved.rootType);

		final directives: LexicalLowering.LexDirectiveSpec = LexicalLowering.directives(shape);
		final fields: Array<Field> = LexicalCodegen.emit(
			LexicalLowering.generate(shape, formatInfo, resolved.schemaTypePath), directives,
			LexicalLowering.tokens(shape, formatInfo, directives)
		);

		#if anyparse_dump
		final printer: haxe.macro.Printer = new haxe.macro.Printer();
		for (f in fields) Sys.println('// lexical field: ${printer.printField(f)}');
		#end

		return CppLiteralGuard.guard(fields);
	}

	/**
	 * `@:build` entry point for an EXTENT reader - the answer to "where does a match of this shape end in raw text",
	 * generated from a declared `@:peg` type instead of a hand scanner. Applied to a marker class with the shape's root:
	 *
	 * ```haxe
	 * @:build(anyparse.macro.Build.buildExtentScan(anyparse.grammar.haxe.cond.HxPpCond))
	 * final class HxPpCondScan {}
	 * ```
	 *
	 * The shape needs no format: an extent skips nothing it does not declare, so only the BASE shape is built and
	 * `ExtentScanLowering` emits `endAt(input, at)`, the reader a `@:scan` terminal names.
	 */
	public static macro function buildExtentScan(target: Expr): Array<Field> {
		final path: String = extractTypePath(target) ?? Context.fatalError('buildExtentScan expects the shape root type', target.pos);
		final shape: ShapeBuilder.ShapeResult = new ShapeBuilder().build(Context.getType(path));
		return CppLiteralGuard.guard(ExtentScanLowering.generate(shape));
	}

	/**
	 * The one answer to "which format class does a grammar root type name": the `@:schema` argument of
	 * `rootTypePath`, as written.
	 */
	public static function schemaTypePathOf(rootTypePath: String): String {
		return readSchemaMeta(rootMetaOf(Context.getType(rootTypePath), rootTypePath, 'schemaTypePathOf'), rootTypePath);
	}

	/**
	 * What every `@:build` entry needs before it can lower anything: the grammar root's type,
	 * the schema it names and the format that schema resolves to. `entry` names the calling
	 * build for the error a non-grammar target produces.
	 */
	private static function resolveTarget(target: Expr, entry: String): ResolvedTarget {
		final targetTypePath: String = ExprTools.toString(target);
		final rootType: Type = Context.getType(targetTypePath);
		final rootMeta: Metadata = rootMetaOf(rootType, targetTypePath, entry);
		final schemaTypePath: String = readSchemaMeta(rootMeta, targetTypePath);
		return {
			typePath: targetTypePath,
			rootType: rootType,
			schemaTypePath: schemaTypePath,
			formatInfo: FormatReader.resolve(schemaTypePath)
		};
	}

	/**
	 * The metadata of a `@:build` target's grammar root, whichever declaration kind it is.
	 * `entry` names the calling build for the error a non-grammar target produces.
	 */
	private static function rootMetaOf(rootType: Type, targetTypePath: String, entry: String): Metadata {
		return switch rootType {
			case TEnum(ref, _): ref.get().meta.get();
			case TType(ref, _): ref.get().meta.get();
			case TAbstract(ref, _): ref.get().meta.get();
			case TInst(ref, _): ref.get().meta.get();
			case _:
				Context.fatalError('Build.$entry: unsupported target type $targetTypePath', Context.currentPos());
				throw 'unreachable';
		};
	}

	private static function extractTypePath(e: Null<Expr>): Null<String> {
		return e == null
			? null
			: switch e.expr {
				case EConst(CIdent('null')): null;
				case _: ExprTools.toString(e);
			};
	}

	/**
	 * Read a `Bool` field from an anonymous-struct Expr passed as a
	 * `@:build(...)` options argument. When `options` is absent or the
	 * named field is missing, returns `defaultValue`. When present but
	 * not a literal `true`/`false`, emits a fatal error — options
	 * fields are expected to be compile-time constants at the
	 * meta-call site.
	 */
	private static function readBoolOption(options: Null<Expr>, fieldName: String, defaultValue: Bool): Bool {
		return options == null
			? defaultValue
			: switch options.expr {
				case EConst(CIdent('null')): defaultValue;
				case EObjectDecl(fields):
					for (f in fields) if (f.field == fieldName) switch f.expr.expr {
						case EConst(CIdent('true')):
							return true;
						case EConst(CIdent('false')):
							return false;
						case _:
							Context.fatalError('Build: option "$fieldName" must be a literal `true` or `false`', f.expr.pos);
					}
					defaultValue;
				case _:
					Context.fatalError('Build: options argument must be an anonymous-struct literal (e.g. `{trivia: true}`)', options.pos);
					throw 'unreachable';
			};
	}

	/** The dotted type paths of the array literal `fieldName` holds in `options`; none when the option is absent. */
	private static function readTypeListOption(options: Null<Expr>, fieldName: String): Array<String> {
		if (options != null) switch options.expr {
			case EObjectDecl(fields):
				for (f in fields) if (f.field == fieldName) switch f.expr.expr {
					case EArrayDecl(values): return values.map(ExprTools.toString);
					case _: Context.fatalError('Build: option "$fieldName" must be an array literal of type paths', f.expr.pos);
				}
			case _:
		}
		return [];
	}

	/**
	 * The public writer entry `write<Type>Node` for the grammar type at `typePath`: it writes a node of the type's trivia twin
	 * when the type bears trivia in this build, else of the type itself.
	 */
	private static function nodeEntryOf(typePath: String, shape: ShapeBuilder.ShapeResult, ctx: LoweringCtx): WriterCodegen.NodeEntry {
		final node: Null<anyparse.core.ShapeTree.ShapeNode> = shape.rules[typePath];
		if (node == null)
			Context.fatalError(
				'Build.buildWriter: the entries option names $typePath, which is no rule of this grammar', Context.currentPos()
			);
		final simple: String = simpleName(typePath);
		final bearing: Bool = ctx.trivia && node?.annotations[AnnotationKeys.TRIVIA_BEARING] == true;
		return { name: 'write${simple}Node', ruleFn: bearing ? 'write${simple}T' : 'write$simple' };
	}

	private static function readSchemaMeta(meta: Metadata, targetTypePath: String): String {
		for (entry in meta) if (entry.name == ':schema') {
			if (entry.params.length != 1) Context.fatalError('@:schema expects exactly one argument', entry.pos);
			return ExprTools.toString(entry.params[0]);
		}
		Context.fatalError('@:peg grammar $targetTypePath is missing @:schema(Format)', Context.currentPos());
		throw 'unreachable';
	}

	private static function buildShapeWithTrivia(
		formatInfo: FormatReader.FormatInfo, rootType: Type, ctx: LoweringCtx
	): ShapeBuilder.ShapeResult {
		final shapeBuilder: ShapeBuilder = new ShapeBuilder(formatInfo);
		final shape: ShapeBuilder.ShapeResult = shapeBuilder.build(rootType);
		TriviaAnalysis.run(shape);
		if (ctx.trivia) TriviaTypeSynth.arm(shape);
		return shape;
	}

	private static function registerStrategies(shape: ShapeBuilder.ShapeResult, ctx: LoweringCtx): Void {
		final registry: StrategyRegistry = new StrategyRegistry();
		registry.register(new Bin());
		registry.register(new Kw());
		registry.register(new Lit());
		registry.register(new Postfix());
		registry.register(new Pratt());
		registry.register(new Ternary());
		registry.register(new Prefix());
		registry.register(new Re());
		registry.register(new Skip());
		registry.register(new anyparse.macro.strategy.Deferred());
		registry.prepare();
		registry.runAnnotate(shape, ctx);
	}

	/**
	 * The parser entry the `entries` option asks for by `path`: a rule of the grammar is read as one node of it, and a
	 * constructor `<rule>.<Ctor>` holding a list between a lead and a trail literal is read as the list between them.
	 */
	private static function parserEntryOf(path: String, shape: ShapeBuilder.ShapeResult, ctx: LoweringCtx): Codegen.ParserEntry {
		final node: Null<anyparse.core.ShapeTree.ShapeNode> = shape.rules[path];
		if (node != null) return { name: 'parse${simpleName(path)}Node', ruleFn: parseFnOf(path, node, ctx), interior: null };
		final cut: Int = path.lastIndexOf('.');
		final owner: String = path.substring(0, cut);
		final ctor: String = path.substring(cut + 1);
		final ownerNode: Null<anyparse.core.ShapeTree.ShapeNode> = cut < 0 ? null : shape.rules[owner];
		final branch: Null<anyparse.core.ShapeTree.ShapeNode> = ownerNode?.children.find(b ->
			b.annotations[AnnotationKeys.BASE_CTOR] == ctor
		);
		if (ownerNode == null || branch == null)
			return Context.fatalError(
				'Build.buildParser: the entries option names $path, which is no rule or constructor of this grammar', Context.currentPos()
			);
		final lead: Null<String> = branch.annotations[AnnotationKeys.LIT_LEAD_TEXT];
		final trail: Null<String> = branch.annotations[AnnotationKeys.LIT_TRAIL_TEXT];
		return lead == null || trail == null || branch.children.length != 1 || branch.children[0].kind != Star
			? Context.fatalError(
				'Build.buildParser: the entries option names $path, which holds no list between a lead and a trail literal',
				Context.currentPos()
			)
			: {
				name: 'parse${simpleName(owner)}${ctor}Interior',
				ruleFn: parseFnOf(owner, ownerNode, ctx),
				interior: { ctor: ctor, lead: lead, trail: trail }
			};
	}

	/** The name of the rule function that parses `typePath`: its trivia twin's when the build keeps trivia and the rule bears it. */
	private static function parseFnOf(typePath: String, node: anyparse.core.ShapeTree.ShapeNode, ctx: LoweringCtx): String {
		final simple: String = simpleName(typePath);
		return ctx.trivia && node.annotations[AnnotationKeys.TRIVIA_BEARING] == true ? 'parse${simple}T' : 'parse$simple';
	}

}
#end
