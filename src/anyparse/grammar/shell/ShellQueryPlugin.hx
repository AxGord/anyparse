package anyparse.grammar.shell;

import anyparse.query.BooleanLogic.BooleanLogicSupport;
import anyparse.query.CanonicalEdit.EditResult;
import anyparse.query.Constructs;
import anyparse.query.ControlFlow.ControlFlowSupport;
import anyparse.query.GrammarPlugin;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.NamingPolicy.NamingSupport;
import anyparse.query.Pattern;
import anyparse.query.QueryNode;
import anyparse.query.StringFold.StringFoldSupport;
import anyparse.query.TokenSpans.TokenSpan;
import anyparse.query.merge.StructuralMerge.MergeShape;
import anyparse.runtime.ParseError;
import anyparse.runtime.Span;

/**
 * Projects complete shell scripts for structural queries.
 */
@:nullSafety(Strict) final class ShellQueryPlugin implements GrammarPlugin {

	public static inline final LANG: String = 'shell';
	public static final EXTENSIONS: Array<String> = ['.sh', '.bash'];
	public static final MERGE: MergeShape = Declarations;

	public function new() {}

	public function langName(): String {
		return LANG;
	}

	public function parseFile(source: String): QueryNode {
		return new QueryNode('ShellList', null, ShellListQueryWalker.walk(source, false), new Span(0, source.length));
	}

	public function parsePattern(source: String): Pattern {
		final tree: QueryNode = parseFile(source);
		final syntax: Array<QueryNode> = tree.children.filter(node -> node.kind != 'Inline');
		if (syntax.length == 2) {
			final end: QueryNode = syntax[1];
			if (end.kind == 'Newline' && end.children.length == 0) syntax.pop();
		}
		return new Pattern(syntax.length == 1 ? syntax[0] : tree, Expr, source);
	}

	public function refShape(): RefShape {
		return new RefShape('', [], [], [], [], []);
	}

	public function projectedKinds(): Array<String> {
		return ['ShellList'].concat(ShellListQueryWalker.projectedKinds());
	}

	public function metaShape(): MetaShape {
		return { metaKinds: [], declHostKinds: [] };
	}

	public function selectKindEquivalence(): KindEquivalence {
		return new KindEquivalence([]);
	}

	public function parseFileTypeRefs(source: String): QueryNode {
		return parseFile(source);
	}

	public function projectBranchAware(tree: QueryNode, source: String): QueryNode {
		return tree;
	}

	public function typeRefShape(): TypeRefShape {
		return { typeRefKinds: [] };
	}

	public function writeRoundTrip(source: String, ?optsJson: String): Null<String> {
		return try ShellListWriter.write(ShellListParser.parse(source), ShellWordFormat.WRITE_OPTIONS) catch (_: ParseError) null;
	}

	public function layoutSplice(source: String, edits: Array<{ span: Span, text: String }>): Null<String> {
		return null;
	}

	public function layoutMetrics(?optsJson: String): Null<LayoutMetrics> {
		return null;
	}

	public function memberGapPolicy(?optsJson: String): Null<MemberGapPolicy> {
		return null;
	}

	public function writeRoundTripPlain(source: String, ?optsJson: String): Null<String> {
		return writeRoundTrip(source, optsJson);
	}

	public function reconParse(source: String): Bool {
		ShellListParser.parse(source);
		return true;
	}

	public function typeSyntax(typeSource: String): Null<anyparse.query.TypeSyntax> {
		return null;
	}

	public function caughtType(source: String, at: Int): Null<QueryNode> {
		return null;
	}

	public function namingSupport(): Null<NamingSupport> {
		return null;
	}

	public function stringFoldSupport(): Null<StringFoldSupport> {
		return null;
	}

	public function maxComplexity(path: String): Null<Int> {
		return null;
	}

	public function controlFlowSupport(): Null<ControlFlowSupport> {
		return null;
	}

	public function lexicalRegions(source: String): Array<LexRegion> {
		return [];
	}

	public function tokenSpans(source: String, from: Int, to: Int): Array<TokenSpan> {
		return [];
	}

	public function booleanLogicSupport(): Null<BooleanLogicSupport> {
		return null;
	}

	public function constructs(): Null<Constructs> {
		return null;
	}

	public function knownExtensionMethods(modulePath: String): Null<Array<String>> {
		return null;
	}

	public function checkOverrides(path: String): Null<CheckOverrides> {
		return null;
	}

	public function ambientImportSources(path: String, pkg: String): AmbientImports {
		return { sources: [], bounded: true };
	}

	public function ambientImportGovernance(path: String): Null<AmbientImportGovernance> {
		return null;
	}

	public function ambientImportGovernedFiles(path: String): Null<AmbientImportGovernedFiles> {
		return null;
	}

	public function ambientImportSites(path: String, pkg: String): Array<String> {
		return [];
	}

	public function typedOptionsRewrite(
		source: String, kit: String, reformat: Bool, ?optsJson: String, ?subjects: Array<String>
	): Null<EditResult> {
		return null;
	}

}
