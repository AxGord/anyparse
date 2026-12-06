package unit.query;

import anyparse.grammar.json.JsonQueryPlugin;
import anyparse.query.Address;
import anyparse.query.Engine;
import anyparse.query.Pattern.KindEquivalence;
import anyparse.query.QueryNode;
import anyparse.query.Selector;
import anyparse.runtime.Span;
import haxe.Exception;

using Lambda;
using StringTools;

/**
 * What `AddressTest.indexFixture` hands its callers: one source, its tree, the kind equivalence
 * that tree's plugin declares, an `AddressIndex` over it, and every node of it in pre-order.
 *
 * A named type rather than the anonymous one written at each call site — the four index-wide
 * tests spell the same five fields, which is what `anon-type-dup` is for.
 */
private typedef IndexFixture = {
	var src: String;
	var tree: QueryNode;
	var equiv: KindEquivalence;
	var index: AddressIndex;
	var nodes: Array<QueryNode>;
};

/**
 * Unit tests for the shared target-address resolver (`Address.resolve`) — the
 * `<line>[:<col>]` / `--select` / `--match` / `--nth` layer of the mutation
 * ops — plus the `--kind` ancestor lift (`Address.liftToKind`).
 */
class AddressTest extends Test {

	private static final SRC: String =
		'class C {\n\tfunction f():Int {\n\t\tvar x = 1;\n\t\ttrace(x);\n\t\ttrace(x);\n\t\treturn x;\n\t}\n}\n';

	public function testAtLineCol(): Void {
		// 3:3 = `var x = 1;` first token.
		switch resolve({ at: '3:3' }) {
			case Ok(offset, _):
				Assert.equals('v', SRC.charAt(offset));
			case Err(message):
				Assert.fail(message);
		}
	}

	public function testAtLineOnlySnapsToFirstToken(): Void {
		// Column omitted — snaps past the leading tabs to `var`.
		switch resolve({ at: '3' }) {
			case Ok(offset, node):
				Assert.equals('v', SRC.charAt(offset));
				Assert.notNull(node);
			case Err(message):
				Assert.fail(message);
		}
	}

	/**
	 * A bare line number snaps to the line's first non-whitespace character, which for a
	 * declaration is its modifier prefix. Modifiers project as SIBLINGS before the decl, so
	 * `Engine.at` landed on `Public` and every op refused an address copied straight out of
	 * lint or compiler output.
	 */
	public function testAtLineOnlySkipsModifierPrefix(): Void {
		final src: String = 'class C {\n\tpublic static function f(): Int {\n\t\treturn 1;\n\t}\n}\n';
		assertBareLineHitsFnMember(src, '2');
	}

	/** The `@:meta` run is part of the same prefix — a decl's annotations sit on their own lines. */
	public function testAtLineOnlySkipsMetaPrefix(): Void {
		final src: String = 'class C {\n\t@:keep\n\tpublic function f(): Int {\n\t\treturn 1;\n\t}\n}\n';
		assertBareLineHitsFnMember(src, '2');
	}

	/**
	 * A comment between the prefix and the declaration is trivia, so the offset after the
	 * prefix belongs to no node of its own and `Engine.at` answers with the enclosing type.
	 * The walk keeps the prefix node instead — widening a bare-line address to a whole class
	 * would let `remove-element --at <line>` delete the type instead of one annotation.
	 */
	public function testAtLineOnlyKeepsPrefixWhenTriviaFollows(): Void {
		final src: String = 'class C {\n\t@:keep\n\t// note\n\tpublic function f(): Int {\n\t\treturn 1;\n\t}\n}\n';
		switch resolveIn(src, { at: '2' }) {
			case Ok(offset, node):
				Assert.equals('@:keep', src.substr(offset, 6));
				Assert.notEquals('ClassDecl', node == null ? 'null' : node.kind);
			case Err(message):
				Assert.fail(message);
		}
	}

	/** The explicit `<line>:<col>` form stays exact, so a modifier node is still addressable. */
	public function testAtLineColStillResolvesTheModifier(): Void {
		final src: String = 'class C {\n\tpublic static function f(): Int {\n\t\treturn 1;\n\t}\n}\n';
		switch resolveIn(src, { at: '2:2' }) {
			case Ok(offset, node):
				Assert.equals('public', src.substr(offset, 6));
				Assert.equals('Public', node == null ? 'null' : node.kind);
			case Err(message):
				Assert.fail(message);
		}
	}

	public function testAtBlankLineErrs(): Void {
		final src: String = 'class C {\n\n\tvar x: Int;\n}\n';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(src);
		switch Address.resolve(tree, src, plugin, { at: '2' }) {
			case Ok(_, _):
				Assert.fail('blank line resolved');
			case Err(message):
				Assert.isTrue(message.indexOf('blank') >= 0);
		}
	}

	public function testAtMalformedErrs(): Void {
		switch resolve({ at: '3:x' }) {
			case Ok(_, _):
				Assert.fail('malformed position resolved');
			case Err(message):
				Assert.isTrue(message.indexOf('malformed') >= 0);
		}
	}

	public function testSelectExactlyOne(): Void {
		switch resolve({ select: 'FnMember:f' }) {
			case Ok(offset, node):
				final n: Null<QueryNode> = node;
				Assert.notNull(n);
				if (n != null) Assert.equals('FnMember', n.kind);
				final span: Null<Span> = n?.span;
				Assert.equals(span?.from, offset);
			case Err(message):
				Assert.fail(message);
		}
	}

	public function testSelectDescendantChain(): Void {
		switch resolve({ select: 'FnMember:f >> VarStmt:x' }) {
			case Ok(_, node):
				Assert.equals('VarStmt', node?.kind);
			case Err(message):
				Assert.fail(message);
		}
	}

	public function testSelectNoMatchErrs(): Void {
		switch resolve({ select: 'FnMember:missing' }) {
			case Ok(_, _):
				Assert.fail('resolved a missing name');
			case Err(message):
				Assert.isTrue(message.indexOf('matched no nodes') >= 0);
		}
	}

	/**
	 * A kind the grammar projects NO node for is a different failure from a kind that simply has
	 * no instance here, and until this clause the two were one message: `--select 'FnMembr:f'`
	 * and `--select 'DoWhileStmt'` both answered `matched no nodes`, so the reader could not tell
	 * a typo from an absence and went looking for the declaration. The vocabulary is read off the
	 * plugin, so the clause fires for whatever grammar is loaded.
	 *
	 * KILLED by arm `M-SELECT-MISS-NO-KIND-CLAUSE`, which drops the unknown-kind half of the tail
	 * and leaves only the name hint — the exact state this pin was written against.
	 */
	@:pin('control')
	@:killer('M-SELECT-MISS-NO-KIND-CLAUSE')
	public function testSelectUnknownKindIsNamedAsUnknown(): Void {
		switch resolve({ select: 'FnMembr:f' }) {
			case Ok(_, _):
				Assert.fail('resolved a misspelled kind');
			case Err(message):
				Assert.stringContains('"FnMembr" is not a node kind this grammar projects', message);
				Assert.stringContains('did you mean FnMember?', message);
		}
	}

	/**
	 * The complement, and the reason the clause cannot be emitted on every miss: `DoWhileStmt` IS
	 * projected, this fixture just holds no `do while`. Claiming an unknown kind there would send
	 * the reader hunting a typo that is not present.
	 */
	public function testSelectKnownKindAbsentHereIsNotCalledUnknown(): Void {
		switch resolve({ select: 'DoWhileStmt' }) {
			case Ok(_, _):
				Assert.fail('resolved an absent kind');
			case Err(message):
				Assert.stringContains('matched no nodes', message);
				Assert.isTrue(message.indexOf('is not a node kind') < 0, message);
		}
	}

	/**
	 * The tree's ROOT kind is minted by the plugin's `treeFromRoot`, not projected by the grammar,
	 * so a vocabulary check that only asked `projectedKinds` would call the one segment every
	 * `AddressIndex.describe` anchor emits — `module > <kind>` — an unknown kind.
	 */
	public function testSelectRootSegmentIsNotCalledUnknown(): Void {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(SRC);
		final unknown: Array<String> = Address.unknownSelectorKinds(tree, plugin, Selector.parse('module > ClassDecl'));
		Assert.equals('', unknown.join(', '));
	}

	/**
	 * Both spellings of every `--select` kind-equivalence class stay known. On this grammar all four
	 * are also projected, so what the canon fallback in `unknownSelectorKinds` guards is the other
	 * shape: an equivalence a plugin publishes as a user-facing ALIAS its walker never emits, where
	 * asking `projectedKinds` alone would call the documented spelling a typo.
	 */
	public function testSelectEquivalenceSpellingsAreNotCalledUnknown(): Void {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(SRC);
		final selector: Selector = Selector.parse('ClassDecl >> FnMember >> ClassForm >> FinalModifiedMember');
		Assert.equals('', Address.unknownSelectorKinds(tree, plugin, selector).join(', '));
	}

	/**
	 * The same vocabulary reading, asked the way a WALKER's `--kind` asks it: no selector, no
	 * tree, just a list of kind names.
	 *
	 * The check had been here already and the walkers simply never asked it — `apq lit 'x'
	 * F.hx --kind Literaal` answered `0 hits` at exit 0, which is what a correctly spelled kind
	 * answers over code that holds none.
	 */
	public function testUnknownKindsAnswersABareKindList(): Void {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		Assert.equals('Literaal', Address.unknownKinds(plugin, ['Literal', 'Literaal'], []).join(', '));
		Assert.equals('', Address.unknownKinds(plugin, ['Literal', 'FnMember'], []).join(', '));
	}

	/**
	 * A kind the CALLER mints is admitted — and, the half that is easy to leave out, it is in the
	 * did-you-mean pool as well. `apq lit` mints `Comment` and `Directive` (no grammar projects
	 * either: they come from a separate scan over the raw source), so a pool read off
	 * `projectedKinds` alone would refuse `Coment` while naming no spelling that works.
	 *
	 * KILLED by arm `M-KIND-CLAUSE-POOL-GRAMMAR-ONLY`, which drops the caller's own kinds from the
	 * pool and leaves them admitted but unreachable.
	 */
	@:pin('control')
	@:killer('M-KIND-CLAUSE-POOL-GRAMMAR-ONLY')
	public function testMintedKindIsAdmittedAndSuggestible(): Void {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		Assert.equals('', Address.unknownKinds(plugin, ['Comment'], ['Comment']).join(', '), 'a minted kind is not unknown');
		Assert.stringContains('did you mean Comment?', Address.unknownKindClauses(plugin, ['Coment'], ['Comment']));
	}

	public function testSelectAmbiguousListsCandidates(): Void {
		// Two `trace(x)` statements — the Call selector matches both.
		switch resolve({ select: 'Call' }) {
			case Ok(_, _):
				Assert.fail('ambiguous select resolved');
			case Err(message):
				Assert.isTrue(message.indexOf('matched 2 nodes') >= 0);
				Assert.isTrue(message.indexOf('#1 ') >= 0);
				Assert.isTrue(message.indexOf('--nth') >= 0);
		}
	}

	/**
	 * The listing SPELLS the selector that picks a candidate, not only its position. Two
	 * conditional regions at different depths are indistinguishable by kind, so the old listing
	 * (`<line>:<col> Kind` per row) left `--nth <k>` as the only way out — while the resolver
	 * already computes a canonical, edit-stable address for exactly this node, and hands it to a
	 * position-addressed op as `target …` and to the `source` read-guard menu as its entry.
	 *
	 * The two rows reach their address by DIFFERENT routes, which is what keeps the label from
	 * degenerating either way: the member-level region widens to a named ancestor, the
	 * module-level one has none and is anchored at the root instead. A labeller that printed
	 * nothing loses both; one that printed `describe`'s ordinal form for everything writes
	 * `Conditional --nth 1` on the first.
	 *
	 * KILLED by arm `M-CANDIDATE-LABEL-BARE`, which drops back to the bare `<line>:<col> Kind`.
	 */
	@:pin('control')
	@:killer('M-CANDIDATE-LABEL-BARE')
	@:killer('M-ADDRESS-NO-ROOT-ANCHOR')
	public function testAnAmbiguityListingSpellsTheSelectorThatPicksOneCandidate(): Void {
		final src: String = '#if js\n#end\nclass C {\n\t#if js\n\tvar x:Int;\n\t#end\n}\n';
		switch resolveIn(src, { select: 'Conditional' }) {
			case Ok(_, _):
				Assert.fail('two regions resolved as one');
			case Err(message):
				Assert.stringContains("#2 4:2 Conditional  --select 'ClassDecl:C >> Conditional'", message);
				Assert.stringContains("#1 1:1 Conditional  --select 'module > Conditional'", message);
		}
	}

	/**
	 * A node hanging directly off the ROOT is addressed BY DEPTH, and the address it is given is
	 * one the resolver accepts back.
	 *
	 * Every widening step prepends a named ancestor with `>>`, so the walk can say "somewhere
	 * under X" and cannot say "at the top level" — and the root is the one ancestor that is always
	 * nameless, so a module-level node has no named ancestor at all and its bare segment matches
	 * every same-kind node in the file. `--select 'Conditional'` on this fixture was therefore
	 * ambiguous with `--nth` the only way out, while `module > Conditional` picks the first and
	 * nothing in the tool ever spelled it. The two assertions are one fact split in half: the
	 * address is the anchored form, and the anchored form resolves back to THAT node.
	 *
	 * The member-level twin is asserted beside it because the anchor must not become the answer
	 * everywhere — a named ancestor still wins where one exists, and the second row of the
	 * ambiguity listing above is the same claim from the user's side.
	 *
	 * KILLED by arm `M-ADDRESS-NO-ROOT-ANCHOR`, which drops the anchored attempt and sends the
	 * module-level node back to `Conditional --nth 1`.
	 */
	@:pin('control')
	@:killer('M-ADDRESS-NO-ROOT-ANCHOR')
	public function testAModuleLevelNodeIsAddressedFromTheRootNotByOrdinal(): Void {
		final src: String = '#if js\n#end\nclass C {\n\t#if js\n\tvar x:Int;\n\t#end\n}\n';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(src);
		final regions: Array<QueryNode> = Engine.select(tree, Selector.parse('Conditional'), plugin.selectKindEquivalence());
		Assert.equals(2, regions.length, 'the fixture holds a module-level region and a member-level one');
		Assert.equals('module > Conditional', Address.describe(tree, src, regions[0], plugin.selectKindEquivalence()));
		Assert.equals('ClassDecl:C >> Conditional', Address.describe(tree, src, regions[1], plugin.selectKindEquivalence()));
		switch resolveIn(src, { select: 'module > Conditional' }) {
			case Ok(offset, node):
				Assert.equals(regions[0].span?.from, offset);
				Assert.equals('Conditional', node?.kind);
			case Err(message):
				Assert.fail(message);
		}
	}

	/**
	 * A candidate's own NAME is arbitrary text — a string literal is a named node like any other —
	 * so the listing cannot decide "is this a real selector" by reading the rendered address back.
	 * Two shapes broke a string-sniffing version, and both are here in one fixture because they
	 * fail in opposite directions: `"a > b"` sends `Selector.parse` down a direct-child path that
	 * matches nothing, so `describe` falls back to `<line>:<col>` and the row offered
	 * `--select '6:10'`, which is not a command; `"pick --nth 2"` spells the ordinal suffix, so a
	 * ` --nth ` test read the row as ordinal-only and withheld the selector that does address it.
	 * `AddressIndex.uniqueSelector` answers the question as an absence instead, and neither shape
	 * can reach the label.
	 */
	public function testACandidateNameThatSpellsAnAddressDoesNotFakeOne(): Void {
		final src: String =
			'class C {\n\tfunction f():Void {\n\t\ttrace("a > b");\n\t\ttrace("pick --nth 2");\n\t\ttrace("plain");\n\t}\n}\n';
		switch resolveIn(src, { select: 'DoubleStringExpr' }) {
			case Ok(_, _):
				Assert.fail('three literals resolved as one');
			case Err(message):
				Assert.isFalse(message.indexOf("--select '3:") >= 0 || message.indexOf("--select '4:") >= 0, message);
				Assert.stringContains('#2 4:9 DoubleStringExpr:"pick --nth 2"  --select \'DoubleStringExpr:"pick --nth 2"\'', message);
		}
	}

	public function testSelectNthPicks(): Void {
		switch resolve({ select: 'Call', nth: 2 }) {
			case Ok(offset, node):
				Assert.equals('Call', node?.kind);
				// The second trace is on line 5 — later in the file than the first.
				switch resolve({ select: 'Call', nth: 1 }) {
					case Ok(first, _): Assert.isTrue(offset > first);
					case Err(message): Assert.fail(message);
				}
			case Err(message):
				Assert.fail(message);
		}
	}

	public function testNthOutOfRangeErrs(): Void {
		switch resolve({ select: 'Call', nth: 3 }) {
			case Ok(_, _):
				Assert.fail('out-of-range nth resolved');
			case Err(message):
				Assert.isTrue(message.indexOf('out of range') >= 0);
		}
	}

	public function testMatchResolvesNode(): Void {
		switch resolve({ match: 'var x = 1' }) {
			case Ok(_, node):
				Assert.equals('VarStmt', node?.kind);
			case Err(message):
				Assert.fail(message);
		}
	}

	public function testMatchWithMetavarNth(): Void {
		switch resolve({ match: "trace($_)", nth: 1 }) {
			case Ok(_, node):
				Assert.equals('Call', node?.kind);
			case Err(message):
				Assert.fail(message);
		}
	}

	public function testMatchMalformedErrs(): Void {
		switch resolve({ match: ')(' }) {
			case Ok(_, _):
				Assert.fail('malformed pattern resolved');
			case Err(message):
				Assert.isTrue(message.length > 0);
		}
	}

	public function testNoModeErrs(): Void {
		switch resolve({}) {
			case Ok(_, _):
				Assert.fail('empty spec resolved');
			case Err(message):
				Assert.isTrue(message.indexOf('no target address') >= 0);
		}
	}

	public function testTwoModesErr(): Void {
		switch resolve({ at: '3:3', select: 'Call' }) {
			case Ok(_, _):
				Assert.fail('two modes resolved');
			case Err(message):
				Assert.isTrue(message.indexOf('exactly one') >= 0);
		}
	}

	public function testNthWithAtErrs(): Void {
		switch resolve({ at: '3:3', nth: 1 }) {
			case Ok(_, _):
				Assert.fail('nth with at resolved');
			case Err(message):
				Assert.isTrue(message.indexOf('--nth') >= 0);
		}
	}

	public function testLiftToKind(): Void {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(SRC);
		switch Address.resolve(tree, SRC, plugin, { match: "trace($_)", nth: 1 }) {
			case Ok(_, node):
				final n: Null<QueryNode> = node;
				Assert.notNull(n);
				if (n != null) {
					final lifted: Null<QueryNode> = Address.liftToKind(tree, n, 'ExprStmt', plugin.selectKindEquivalence());
					Assert.equals('ExprStmt', lifted?.kind);
					final missing: Null<QueryNode> = Address.liftToKind(tree, n, 'SwitchStmt', plugin.selectKindEquivalence());
					Assert.isNull(missing);
				}
			case Err(message):
				Assert.fail(message);
		}
	}

	public function testDescribeUniqueOwnSegment(): Void {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(SRC);
		switch Address.resolve(tree, SRC, plugin, { select: 'VarStmt:x' }) {
			case Ok(_, node):
				final n: Null<QueryNode> = node;
				if (n != null) Assert.equals('VarStmt:x', Address.describe(tree, SRC, n, plugin.selectKindEquivalence()));
			case Err(message):
				Assert.fail(message);
		}
	}

	public function testDescribeDisambiguatesWithNth(): Void {
		// Two identical `trace(x)` calls — names cannot tell them apart, so the
		// canonical address falls back to an --nth ordinal.
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(SRC);
		switch Address.resolve(tree, SRC, plugin, { select: 'Call', nth: 2 }) {
			case Ok(_, node):
				final n: Null<QueryNode> = node;
				if (n != null) {
					final address: String = Address.describe(tree, SRC, n, plugin.selectKindEquivalence());
					Assert.isTrue(address.indexOf('--nth 2') >= 0);
				}
			case Err(message):
				Assert.fail(message);
		}
	}

	public function testDescribePrefixesNamedAncestor(): Void {
		// Two same-named locals in different functions — the enclosing FnMember
		// segment disambiguates without an ordinal.
		final src: String = 'class C {\n\tfunction f():Void {\n\t\tvar v = 1;\n\t\ttrace(v);\n\t}\n\tfunction g():Void {\n\t\tvar v = 2;\n'
			+ '\t\ttrace(v);\n\t}\n}\n';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(src);
		switch Address.resolve(tree, src, plugin, { select: 'FnMember:g >> VarStmt:v' }) {
			case Ok(_, node):
				final n: Null<QueryNode> = node;
				if (n != null) Assert.equals('FnMember:g >> VarStmt:v', Address.describe(tree, src, n, plugin.selectKindEquivalence()));
			case Err(message):
				Assert.fail(message);
		}
	}

	/**
	 * The address `describe` hands back must address the node it was asked about — checked
	 * for EVERY node of a source rich enough to reach statement, branch and binary-operator
	 * nodes. The check resolves through `Engine.select`, the whole-tree walk the index
	 * exists to replace, so the interval arithmetic is confirmed by an independent oracle
	 * rather than by itself.
	 */
	public function testEveryAddressResolvesBackToItsNode(): Void {
		final fixture = indexFixture();
		final position: EReg = ~/^\d+:\d+$/;
		var resolved: Int = 0;
		for (n in fixture.nodes) {
			final address: String = fixture.index.describe(fixture.src, n);
			if (position.match(address)) continue;
			final parts: Array<String> = address.split(' --nth ');
			final matches: Array<QueryNode> = Engine.select(fixture.tree, Selector.parse(parts[0]), fixture.equiv);
			if (parts.length == 2) {
				final nth: Null<Int> = Std.parseInt(parts[1]);
				Assert.notNull(nth);
				if (nth != null) Assert.equals(n, matches[nth - 1]);
			} else {
				Assert.equals(1, matches.length);
				Assert.equals(n, matches[0]);
			}
			resolved++;
		}
		Assert.isTrue(resolved > 20);
	}

	/**
	 * `Selector.parse` reads any `>` byte as a child separator, so a string literal whose
	 * TEXT contains one turns `segmentOf`'s own address into a selector no node can
	 * satisfy. `describe` must fall back to a bare position rather than emit that
	 * unresolvable selector. Probed first via `hxq probe`: a `DoubleStringExpr`'s `name`
	 * slot carries the raw quoted text (`"a > b"`), the exact slot `segmentOf` reads.
	 */
	public function testNameWithSelectorSeparatorFallsBackToPosition(): Void {
		final src: String = 'class C {\n\tfunction f():Void {\n\t\tvar s = "a > b";\n\t}\n}\n';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(src);
		final nodes: Array<QueryNode> = [];
		collectAll(tree, nodes);
		final literal: Null<QueryNode> = nodes.find(n -> n.kind == 'DoubleStringExpr');
		Assert.notNull(literal);
		if (literal == null) return;
		final address: String = Address.describe(tree, src, literal, plugin.selectKindEquivalence());
		Assert.isTrue(~/^\d+:\d+$/.match(address));
	}

	/**
	 * Two `Call` nodes of identical kind, one nested inside the other's argument — no
	 * name anywhere disambiguates them, so `describe` falls back to a `--nth` ordinal.
	 * That ordinal must be the node's own rank among `Call` matches in document
	 * (pre-order) order — exactly what `descendantsOf`/`lowerBound` compute from
	 * pre-order intervals instead of a walk.
	 */
	public function testNestedSameKindKeepsDocumentOrderOrdinal(): Void {
		final src: String = 'class C {\n\tfunction h():Void {\n\t\tf(g(x));\n\t}\n}\n';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(src);
		final equiv: KindEquivalence = plugin.selectKindEquivalence();
		switch Address.resolve(tree, src, plugin, { match: 'g(x)' }) {
			case Ok(_, node):
				final inner: Null<QueryNode> = node;
				Assert.notNull(inner);
				if (inner == null) return;
				final address: String = Address.describe(tree, src, inner, equiv);
				final parts: Array<String> = address.split(' --nth ');
				Assert.equals(2, parts.length);
				final matches: Array<QueryNode> = Engine.select(tree, Selector.parse(parts[0]), equiv);
				Assert.equals(Std.parseInt(parts[1]), matches.indexOf(inner) + 1);
			case Err(message):
				Assert.fail(message);
		}
	}

	/**
	 * One `AddressIndex` reused across a whole file's addresses must answer exactly what a
	 * throwaway index per address answers. `Cli`'s JSON lint report keeps a single index
	 * alive for every finding of a file, so anything an address left behind in the shared
	 * per-kind groups would corrupt the next one — `Address.describe`, which builds a fresh
	 * index per call, is the reference.
	 */
	public function testSharedIndexMatchesFreshIndexPerCall(): Void {
		final fixture = indexFixture();
		Assert.isTrue(fixture.nodes.length > 20);
		for (n in fixture.nodes)
			Assert.equals(Address.describe(fixture.tree, fixture.src, n, fixture.equiv), fixture.index.describe(fixture.src, n));
	}

	/**
	 * `nodeAt` answers what `Engine.at` answers — the independent oracle — at EVERY offset
	 * of the fixture, the inter-token ones where neither finds a node included. The index
	 * prunes that walk rather than redefining it, so the agreement is offset-by-offset and
	 * not merely on the offsets a report happens to address.
	 */
	public function testNodeAtMatchesEngineAtAtEveryOffset(): Void {
		final fixture = indexFixture();
		// The fallback is output-identical to the fast path, so agreement alone cannot
		// tell which one ran: a real grammar tree that stopped being nested would revert
		// the whole optimisation with every assertion below still green. Pin the premise.
		Assert.isTrue(fixture.index.nested);
		var covered: Int = 0;
		for (offset in 0...fixture.src.length + 1) {
			final expected: Null<QueryNode> = Engine.at(fixture.tree, offset);
			Assert.equals(expected, fixture.index.nodeAt(offset));
			if (expected != null) covered++;
		}
		Assert.isTrue(covered > 100);
	}

	/**
	 * A node reached through two parents. The index records it once and keeps the FIRST
	 * parent, so the nesting test has to run before that skip — otherwise the second
	 * enclosure is never examined, the tree passes for nested, and the pruned walk cannot
	 * reach the node through the parent it did not record. `Engine.at` visits it twice and
	 * so wins the equal-width tie that the pruned walk would lose.
	 */
	public function testSharedNodeUnderTwoParentsIsNotNested(): Void {
		final shared: QueryNode = new QueryNode('Shared', null, [], new Span(0, 10));
		final first: QueryNode = new QueryNode('First', null, [shared], new Span(0, 20));
		final sibling: QueryNode = new QueryNode('Sibling', null, [], new Span(1, 11));
		final second: QueryNode = new QueryNode('Second', null, [shared], new Span(50, 60));
		final root: QueryNode = new QueryNode('Root', null, [first, sibling, second], new Span(0, 100));
		final index: AddressIndex = Address.describerFor(root);
		Assert.isFalse(index.nested);
		for (offset in 0...101) Assert.equals(Engine.at(root, offset), index.nodeAt(offset));
		Assert.equals(shared, index.nodeAt(5));
	}

	/**
	 * Two nested nodes of the SAME width: the deeper one wins, because a transparent
	 * wrapper and its sole child are indistinguishable by width and the innermost is what
	 * an address must name. `Engine.at` decides that with a later-visited-wins tie-break,
	 * and a pruned walk only agrees while it keeps the same rule — the fixture's real tree
	 * happens to hold no such pair, so the shape gets its own tree here.
	 */
	public function testNodeAtPicksTheInnermostOfEqualSpans(): Void {
		final inner: QueryNode = new QueryNode('Inner', null, [], new Span(0, 10));
		final wrapper: QueryNode = new QueryNode('Wrapper', null, [inner], new Span(0, 10));
		final root: QueryNode = new QueryNode('Root', null, [wrapper], new Span(0, 10));
		final index: AddressIndex = Address.describerFor(root);
		for (offset in 0...11) Assert.equals(Engine.at(root, offset), index.nodeAt(offset));
		Assert.equals(inner, index.nodeAt(5));
	}

	/**
	 * A child whose span escapes its parent's is the one shape the pruning cannot answer:
	 * the offset never reaches that child through a chain of containing parents. The index
	 * measures the nesting while it builds and defers to `Engine.at` when it fails, so what
	 * this pins is the safeguard — without it the escaping node is simply invisible.
	 */
	public function testNodeAtDefersWhenAChildEscapesItsParent(): Void {
		final escaping: QueryNode = new QueryNode('Escaping', null, [], new Span(20, 30));
		final parent: QueryNode = new QueryNode('Parent', null, [escaping], new Span(0, 10));
		final root: QueryNode = new QueryNode('Root', null, [parent], new Span(0, 10));
		final index: AddressIndex = Address.describerFor(root);
		for (offset in 0...31) Assert.equals(Engine.at(root, offset), index.nodeAt(offset));
		Assert.equals(escaping, index.nodeAt(25));
	}

	/**
	 * A node whose bare `Kind[:name]` segment other nodes share is never addressed by that
	 * segment alone. `describe` decides that by asking for at most TWO matches, so this
	 * pins that the cap still separates "one" from "more than one": a cap of one would call
	 * the first member of every shared group unique, and `Engine.select` is the independent
	 * oracle that says otherwise.
	 */
	public function testSharedSegmentWidensIntoAUniqueAncestorPath(): Void {
		final fixture = indexFixture();
		var shared: Int = 0;
		var claimed: Int = 0;
		for (n in fixture.nodes) {
			final bare: String = n.name != null ? '${n.kind}:${n.name}' : n.kind;
			final address: String = fixture.index.describe(fixture.src, n);
			if (selected(fixture, bare).length >= 2) {
				Assert.notEquals(bare, address);
				shared++;
			}
			if (address.indexOf(' >> ') < 0 || address.indexOf(' --nth ') >= 0) continue;
			final only: Array<QueryNode> = selected(fixture, address);
			Assert.equals(1, only.length);
			Assert.equals(n, only[0]);
			claimed++;
		}
		Assert.isTrue(shared > 10);
		Assert.isTrue(claimed > 5);
	}

	/**
	 * A selector whose NAME exists but under another KIND said only "matched no nodes", which reads
	 * as "there is no such declaration". A module-level `function` is an `FnDecl`, not the `FnMember`
	 * every in-type habit spells, so the tool answered a question about the KIND with an answer about
	 * the NAME. The error names the kinds that DO carry it, with the selector to use.
	 */
	public function testSelectKindMismatchNamesTheRealKind(): Void {
		final src: String = 'function topLevel(): Int {\n\treturn 1;\n}\n';
		switch resolveIn(src, { select: 'FnMember:topLevel' }) {
			case Ok(_, _):
				Assert.fail('expected Err for a kind that does not carry this name');
			case Err(message):
				Assert.isTrue(message.contains('FnDecl:topLevel'), message);
		}
	}

	/** A name that exists nowhere keeps the plain answer — there is no kind to suggest. */
	public function testSelectUnknownNameStaysPlain(): Void {
		final src: String = 'function topLevel(): Int {\n\treturn 1;\n}\n';
		switch resolveIn(src, { select: 'FnMember:absent' }) {
			case Ok(_, _):
				Assert.fail('expected Err');
			case Err(message):
				Assert.isFalse(message.contains('exists as'), message);
		}
	}

	/**
	 * A name that also exists as a REFERENCE must not be suggested: `QueryNode.name` is set on named
	 * references too, so a bare name walk answers the call site — `IdentExpr:topLevel` — ahead of the
	 * declaration it calls, and an op run on that suggestion addresses an identifier read.
	 */
	public function testSelectKindMismatchNamesTheDeclarationNotAReference(): Void {
		final src: String =
			'function topLevel(): Int {\n\treturn 1;\n}\n\nclass C {\n\tfunction f(): Int {\n\t\treturn topLevel();\n\t}\n}\n';
		switch resolveIn(src, { select: 'FnMember:topLevel' }) {
			case Ok(_, _):
				Assert.fail('expected Err for a kind that does not carry this name');
			case Err(message):
				Assert.isTrue(message.contains('FnDecl:topLevel'), message);
				Assert.isFalse(message.contains('IdentExpr'), message);
		}
	}

	/**
	 * A selector with an ANCESTOR chain says WHERE the node must sit, and a hint read off the bare
	 * name cannot honour it — suggesting `FnMember:bar` for a missed `ClassDecl:Foo >> FnMember:bar`
	 * points at another class's `bar`, and a mutation op run on the suggestion rewrites that one.
	 */
	public function testSelectScopedKindMismatchStaysPlain(): Void {
		final src: String = 'class Foo {\n\tfunction other(): Int {\n\t\treturn 1;\n\t}\n}\n\n'
			+ 'class Baz {\n\tfunction bar(): Int {\n\t\treturn 2;\n\t}\n}\n';
		switch resolveIn(src, { select: 'ClassDecl:Foo >> FnMember:bar' }) {
			case Ok(_, _):
				Assert.fail('expected Err');
			case Err(message):
				Assert.isFalse(message.contains('exists as'), message);
		}
	}

	/**
	 * `TreeAddresser` builds ONE index for a run of addresses in the same tree. The addresses it
	 * hands back are identical either way, so this counter is the only thing that can tell a live
	 * memo from a dead one — and it HAS been dead: an autofix pass read the two captured locals the
	 * class replaces as dead stores, and every JSON-report finding paid a whole-tree index from
	 * then on. Green at base BY CONSTRUCTION only if the memo is written; killed by nothing the arm registry can
	 * address: `addressAt` is declared on the SUB-MODULE type `TreeAddresser`, and an arm's
	 * `type` is read both as the class the typer is asked for and as the path of the file the
	 * runner patches, which for a sub-module type name is a file that does not exist.
	 */
	public function testTreeAddresserBuildsOneIndexForAWholeTree(): Void {
		final fixture: IndexFixture = indexFixture();
		final addresser: TreeAddresser = new TreeAddresser(fixture.equiv);
		var addressed: Int = 0;
		for (node in fixture.nodes) {
			final span: Null<Span> = node.span;
			if (span == null) continue;
			Assert.notNull(addresser.addressAt(fixture.tree, fixture.src, span.from));
			addressed++;
		}
		Assert.isTrue(addressed > 20, 'fixture must exercise many addresses, got $addressed');
		Assert.equals(1, addresser.indexBuilds);
	}

	/**
	 * The slot keys on the TREE OBJECT, so a second tree gets its own index and the first one's is
	 * dropped rather than reused — an index handed a node it never saw answers `<line>:<col>` for
	 * every address, in silence. Alternating the two trees therefore rebuilds each time, which is
	 * exactly the price the one-slot memo charges for interleaving.
	 */
	public function testTreeAddresserRebuildsForADifferentTree(): Void {
		final fixture: IndexFixture = indexFixture();
		final otherSrc: String = 'class D {\n\tfunction q(): Int {\n\t\treturn 7;\n\t}\n}\n';
		final other: QueryNode = new HaxeQueryPlugin().parseFile(otherSrc);
		final addresser: TreeAddresser = new TreeAddresser(fixture.equiv);
		Assert.notNull(addresser.addressAt(fixture.tree, fixture.src, fixture.src.indexOf('function f')));
		Assert.notNull(addresser.addressAt(fixture.tree, fixture.src, fixture.src.indexOf('function g')));
		Assert.equals(1, addresser.indexBuilds);
		Assert.notNull(addresser.addressAt(other, otherSrc, otherSrc.indexOf('function q')));
		Assert.equals(2, addresser.indexBuilds);
		Assert.notNull(addresser.addressAt(fixture.tree, fixture.src, fixture.src.indexOf('function f')));
		Assert.equals(3, addresser.indexBuilds);
	}

	/**
	 * The memo is a speed-up and nothing else: every address the reused index yields is the one a
	 * throwaway `Address.describe` yields for the same node. Asserted on the SAME nodes the count
	 * test walks, so the two together say "one index, same answers".
	 */
	public function testTreeAddresserAgreesWithAFreshDescribe(): Void {
		final fixture: IndexFixture = indexFixture();
		final addresser: TreeAddresser = new TreeAddresser(fixture.equiv);
		var compared: Int = 0;
		for (node in fixture.nodes) {
			final span: Null<Span> = node.span;
			if (span == null) continue;
			final hit: Null<QueryNode> = fixture.index.nodeAt(span.from);
			if (hit == null) continue;
			Assert.equals(
				Address.describe(fixture.tree, fixture.src, hit, fixture.equiv), addresser.addressAt(fixture.tree, fixture.src, span.from)
			);
			compared++;
		}
		Assert.isTrue(compared > 20, 'fixture must exercise many addresses, got $compared');
	}

	/**
	 * A bare line addresses a node that STARTS at its first character. The `{` alone on its line opens
	 * the object of one array element, so that element — not the `arms` array around it — is what a
	 * replace through the line would overwrite.
	 */
	@:pin('guard')
	public function testAtBraceLineResolvesTheObjectItOpens(): Void {
		final src: String = '{\n\t"arms": [\n\t\t{\n\t\t\t"name": "A"\n\t\t},\n\t\t{\n\t\t\t"name": "B"\n\t\t}\n\t]\n}\n';
		final plugin: JsonQueryPlugin = new JsonQueryPlugin();
		switch Address.resolve(plugin.parseFile(src), src, plugin, { at: '6' }) {
			case Ok(offset, node):
				Assert.equals(src.lastIndexOf('{'), offset);
				Assert.equals('JObject', node == null ? 'null' : node.kind);
			case Err(message):
				Assert.fail(message);
		}
	}

	/**
	 * A line whose first character sits inside a node that started earlier — a closing brace — has
	 * no node of its own: the address refuses and names the enclosing nodes instead of answering
	 * the innermost container. KILLED by arm `M-ADDRESS-BARE-LINE-WIDENS`.
	 */
	@:pin('control')
	@:killer('M-ADDRESS-BARE-LINE-WIDENS')
	public function testAtLineWithNoStartingNodeRefusesWithCandidates(): Void {
		switch resolve({ at: '7' }) {
			case Ok(_, node):
				Assert.fail('resolved to ' + (node == null ? 'null' : node.kind));
			case Err(message):
				Assert.stringContains('no node starts on line 7', message);
				Assert.stringContains('FnMember:f', message);
				Assert.stringContains('--select', message);
		}
	}

	/** A `--kind` lift needs the enclosing node of a line no node starts on, so `widen` keeps that answer. */
	public function testAtLineWidenKeepsTheEnclosingNode(): Void {
		switch resolve({ at: '7', widen: true }) {
			case Ok(_, node):
				Assert.equals('BlockBody', node == null ? 'null' : node.kind);
			case Err(message):
				Assert.fail(message);
		}
	}

	/** The same rule in Haxe: a `{` alone on its line resolves to the body it opens, not the function around it. */
	public function testAtBraceLineResolvesTheBlockItOpens(): Void {
		final src: String = 'class C {\n\tfunction f():Int\n\t{\n\t\treturn 1;\n\t}\n}\n';
		switch resolveIn(src, { at: '3' }) {
			case Ok(offset, node):
				Assert.equals('{', src.charAt(offset));
				Assert.equals('BlockBody', node == null ? 'null' : node.kind);
			case Err(message):
				Assert.fail(message);
		}
	}

	/**
	 * The `{` of a class body alone on its line opens no node of its own: the class started on the line
	 * above, so the line is refused instead of answering `ClassDecl`. KILLED by arm `M-ADDRESS-BARE-LINE-WIDENS`.
	 */
	@:pin('control')
	@:killer('M-ADDRESS-BARE-LINE-WIDENS')
	public function testAtClassBodyBraceLineRefuses(): Void {
		switch resolveIn('class T\n{\n\tvar a: Int;\n}\n', { at: '2' }) {
			case Ok(_, node):
				Assert.fail('resolved to ' + (node == null ? 'null' : node.kind));
			case Err(message):
				Assert.stringContains('no node starts on line 2', message);
				Assert.stringContains('ClassDecl:T', message);
		}
	}

	/** A bare line holding only indentation is blank: the snap stops at its line end and the line does not resolve. */
	@:pin('control')
	@:killer('M-ADDRESS-INDENT-LINE-NOT-BLANK')
	public function testAtBareIndentOnlyLineIsBlank(): Void {
		switch resolveIn('class C {\n\t\t\n\tvar x: Int;\n}\n', { at: '2' }) {
			case Ok(_, _):
				Assert.fail('indent-only line resolved');
			case Err(message):
				Assert.stringContains('line 2 is blank', message);
		}
	}

	/** A bare line past the file's last line does not resolve. */
	@:pin('control')
	@:killer('M-ADDRESS-PAST-END-LINE-RESOLVES')
	public function testAtBareLinePastTheEndRefuses(): Void {
		switch resolveIn('class C {\n\tvar x: Int;\n}\n', { at: '9' }) {
			case Ok(_, _):
				Assert.fail('line past the end resolved');
			case Err(message):
				Assert.stringContains('line 9 is past the end of the file', message);
		}
	}

	/** Only a position in its line's indentation snaps to the line's first token; one between two tokens stays put. */
	@:pin('control')
	@:killer('M-SNAP-INDENT-MID-LINE')
	public function testSnapIndentMovesOnlyAnIndentPosition(): Void {
		final src: String = '\t\tfinal a:Int = 1;\n';
		Assert.equals(2, Address.snapIndent(src, 0));
		Assert.equals(2, Address.snapIndent(src, 1));
		Assert.equals(7, Address.snapIndent(src, 7));
	}

	private function resolve(spec: AddressSpec): AddressResult {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(SRC);
		return Address.resolve(tree, SRC, plugin, spec);
	}

	/** `resolve` for a one-off source that is not `SRC`. */
	private function resolveIn(src: String, spec: AddressSpec): AddressResult {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		return Address.resolve(plugin.parseFile(src), src, plugin, spec);
	}

	/** Asserts a BARE line address lands on the `function` keyword of an `FnMember`, not on its prefix. */
	private function assertBareLineHitsFnMember(src: String, line: String): Void {
		switch resolveIn(src, { at: line }) {
			case Ok(offset, node):
				Assert.equals('function', src.substr(offset, 8));
				Assert.equals('FnMember', node == null ? 'null' : node.kind);
			case Err(message):
				Assert.fail(message);
		}
	}

	/** Every node of `node`'s subtree, in pre-order — the walk C1/C2 need to visit every node. */
	private function collectAll(node: QueryNode, out: Array<QueryNode>): Void {
		out.push(node);
		for (child in node.children) collectAll(child, out);
	}

	/** What `Engine.select` — the independent oracle — makes of a `describe`-produced selector. */
	private function selected(fixture: { tree: QueryNode, equiv: KindEquivalence }, selector: String): Array<QueryNode> {
		return try Engine.select(fixture.tree, Selector.parse(selector), fixture.equiv) catch (exception: Exception) [];
	}

	/**
	 * The shared fixture of the two index-wide tests: a source rich enough to reach
	 * statement, branch and binary-operator nodes, its tree, an `AddressIndex` over that
	 * tree, and every node of it in pre-order.
	 */
	private function indexFixture(): IndexFixture {
		final src: String = 'class C {\n\tfunction f():Int {\n\t\tvar x = 1;\n\t\tvar y = 2;\n\t\ttrace(x);\n\t\ttrace(y);\n\t\tif (x > y) '
			+ 'trace(x); else trace(y);\n\t\treturn x + y;\n\t}\n\tfunction g():Void {\n\t\tvar x = 3;\n\t\ttrace(x);\n\t\tif (x > 0) {\n'
			+ '\t\t\ttrace(x);\n\t\t\ttrace(x);\n\t\t}\n\t}\n\tfunction h():Void {\n\t\ttrace(1);\n\t\ttrace(2);\n\t\ttrace(3);\n\t}\n}\n';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: QueryNode = plugin.parseFile(src);
		final equiv: KindEquivalence = plugin.selectKindEquivalence();
		final nodes: Array<QueryNode> = [];
		collectAll(tree, nodes);
		return {
			src: src,
			tree: tree,
			equiv: equiv,
			index: Address.describerFor(tree, equiv),
			nodes: nodes
		};
	}

}
