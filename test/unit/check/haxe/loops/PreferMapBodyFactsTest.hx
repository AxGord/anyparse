package unit.check.haxe.loops;

import anyparse.check.haxe.loops.PreferMap;
import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import anyparse.grammar.json.JValueWriter;
import anyparse.grammar.json.JsonFormat;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.CompilerFacts;
import anyparse.query.EditJournal;
import anyparse.runtime.Span;

using StringTools;

/**
 * A call the text of a body does not write, which the compiler placed at `at` or, an `inlined` one, put in its stead; a
 * `foreign` one lies at those offsets of another file, with a value handed there.
 */
private typedef StrayCall = { final at: String; final inlined: Bool; final foreign: Bool; }

/** One comprehension of the module: the element type written for its array, its body, and what the compiler records there. */
private typedef FactsRow = {

	final element: String;
	final body: String;

	/** The type the compiler gave each value the body appends. */
	final values: Map<String, String>;

	/** More calls the compiler records there. */
	@:optional
	final calls: Array<StrayCall>;

}

/**
 * A body no declaration types is rewritten only where the compiler's facts give it the element type of the array: the build
 * that compiles the rewrite accepts an `Array<Int>` for an `Array<Dynamic>`, whose elements a target stores otherwise.
 */
class PreferMapBodyFactsTest extends Test {

	private static final FILE: String = 'C.hx';

	@:pin('control')
	@:killer('M-PM-UNPROVEN-ALL')
	@:killer('M-FACTTEXT-ENCLOSING-RECEIVER')
	@:killer('M-FA-NO-ARRAY')
	public function testABodyOfTheElementTypeIsRewritten(): Void {
		Assert.same([null], reasons([row('Int', 'g(x)', 'Int')], 1));
		Assert.same([null], reasons([{ element: 'Int', body: '(g(x))', values: ['g(x)' => 'Int'] }], 1));
		Assert.same([null], reasons([{ element: 'Dynamic', body: 'g(x)', values: ['g(x)' => 'Dynamic'] }], 1));
	}

	/** Every type an array of a loose element takes compiles there: `Dynamic`, `Any`, a typedef of either. */
	@:pin('control')
	@:killer('M-PM-UNPROVEN-NONE')
	@:killer('M-FTO-APPENDED-ANY')
	public function testABodyOfAnotherTypeIsDeclinedNamingBoth(): Void {
		for (element in ['Dynamic', 'Any', 'Loose', 'Null<Int>', 'Float']) {
			final reason: String = reasons([row(element, 'g(x)', 'Int')], 0)[0] ?? '';
			Assert.isTrue(reason.indexOf('the body is Int and the array takes $element') >= 0, reason);
		}
		Assert.isTrue((reasons([row('Int', 'g(x)', 'Dynamic')], 0)[0] ?? '').indexOf('the body is Dynamic') >= 0);
	}

	/** A plain typedef is the type it names, on either side and through another typedef. */
	@:pin('control')
	@:killer('M-FTO-APPENDED-TYPEDEF')
	public function testATypedefIsTheTypeItNames(): Void {
		Assert.same([null, null, null], reasons([row('Num', 'g(x)', 'Int'), row('Int', 'g(x)', 'Num'), row('Count', 'g(x)', 'Int')], 3));
	}

	/** The lambda types each branch alone, so one of another type declines the conditional. */
	@:pin('control')
	@:killer('M-PM-UNPROVEN-NONE')
	public function testEveryBranchOfAConditionalIsProven(): Void {
		final body: String = 'x > 0 ? g(x) : g(1)';
		Assert.same([null], reasons([{ element: 'Int', body: body, values: ['g(x)' => 'Int', 'g(1)' => 'Int'] }], 1));
		Assert.notNull(reasons([{ element: 'Int', body: body, values: ['g(x)' => 'Dynamic', 'g(1)' => 'Int'] }], 0)[0]);
		Assert.notNull(reasons([{ element: 'Int', body: body, values: ['g(x)' => 'Int', 'g(1)' => 'Dynamic'] }], 0)[0]);
	}

	/** An indexed read is typed by the append it is handed to, not by one of a part of it. */
	@:pin('control')
	@:killer('M-FA-NO-HANDS')
	public function testAnIndexedReadIsTypedByTheAppend(): Void {
		Assert.same([null], reasons([row('Int', 'h(x)[0]', 'Int')], 1));
		Assert.notNull(reasons([row('Int', 'h(x)[0]', 'Dynamic')], 0)[0]);
		Assert.same([null], reasons([{
			element: 'Int',
			body: 'h(x)[0]',
			values: ['h(x)[0]' => 'Int', 'h(x)' => 'Array<Int>', '[0]' => 'Float']
		}], 1));
	}

	/** An append is handed the value after its conversion: a call placed at the value, or inlined over it, may be one. */
	@:pin('control')
	@:killer('M-FA-CONVERTED')
	public function testAnIndexedReadSomeCallConvertsIsNotProven(): Void {
		function strayed(stray: StrayCall): FactsRow {
			return {
				element: 'Conv',
				body: 'h(x)[0]',
				values: ['h(x)[0]' => 'Conv'],
				calls: [stray]
			};
		}
		assertUnproven(strayed({ at: 'h(x)[0]', inlined: false, foreign: false }));
		assertUnproven(strayed({ at: 'h(x)[0]', inlined: true, foreign: false }));
		assertUnproven(strayed({ at: '(x in xs) h(x)[0]]', inlined: true, foreign: false }));
		// one inlined for a part of the value converts that part alone, one at its offsets of another file none of it
		Assert.same([null], reasons([strayed({ at: 'h(x)', inlined: true, foreign: false })], 1));
		Assert.same([null], reasons([strayed({ at: '[0]', inlined: true, foreign: false })], 1));
		Assert.same([null], reasons([strayed({ at: 'h(x)[0]', inlined: false, foreign: true })], 1));
		Assert.same([null], reasons([strayed({ at: 'h(x)[0]', inlined: true, foreign: true })], 1));
	}

	@:pin('control')
	@:killer('M-PM-UNPROVEN-NONE')
	public function testABodyTheCompilerRecordsNothingOfIsNotProven(): Void {
		assertUnproven({ element: 'Int', body: 'g(x)', values: [] });
	}

	@:pin('control')
	@:killer('M-PM-UNPROVEN-NONE')
	public function testARunWithoutFactsRewritesNoSuchBody(): Void {
		final found: Array<Violation> = fixed([row('Int', 'g(x)', 'Int')], '', _ -> null, 0);
		Assert.equals('no compiler fact proves the type of the body: the run has none of this file', found[0]?.declineReason);
	}

	/** A refused site takes no proven one down with it: it is declined before any build judges the file. */
	@:pin('control')
	@:killer('M-PM-UNPROVEN-ALL')
	public function testProvenBodiesAreRewrittenBesideRefusedOnes(): Void {
		final found: Array<Null<String>> = reasons([
			row('Int', 'g(x)', 'Int'),
			row('Dynamic', 'g(x)', 'Int'),
			row('Int', 'g(x)', 'Int'),
			row('Float', 'g(x)', 'Int')
		], 2);
		Assert.same([true, false, true, false], found.map(reason -> reason == null));
	}

	/** A body of a written type is proven without the compiler, whose facts cost a build. */
	@:pin('control')
	@:killer('M-PM-FACTS-UNASKED')
	public function testABodyOfAWrittenTypeAsksForNoFacts(): Void {
		var asked: Int = 0;
		final found: Array<Violation> = fixed([row('Int', 'g(x)', 'Int')], ': Int', _ -> {
			asked++;
			null;
		}, 1);
		Assert.equals(1, found.length);
		Assert.equals(0, asked);
	}

	/** The facts name places of the text the compiler read: an edit before the member moves them, one inside it voids them. */
	@:pin('control')
	@:killer('M-FTO-APPENDED-UNMOVED')
	public function testAnEditBeforeTheMemberMovesItsFacts(): Void {
		final rows: Array<FactsRow> = [row('Int', 'g(x)', 'Int')];
		Assert.isNull(fixed(rows, '', factsOf.bind(rows, _), 1, 'class C')[0]?.declineReason);
		Assert.equals(
			'no compiler fact proves the type of the body: ${EditJournal.UNMAPPED_REWRITTEN}',
			fixed(rows, '', factsOf.bind(rows, _), 0, 'final y0')[0]?.declineReason
		);
	}

	private function assertUnproven(row: FactsRow): Void {
		final reason: String = reasons([row], 0)[0] ?? '';
		Assert.isTrue(reason.indexOf('no compiler fact proves the type of the body') >= 0, reason);
	}

	/** Why each comprehension of `rows` is not rewritten, null for one of the `edits` that are. */
	private function reasons(rows: Array<FactsRow>, edits: Int): Array<Null<String>> {
		final found: Array<Violation> = fixed(rows, '', factsOf.bind(rows, _), edits);
		Assert.equals(rows.length, found.length);
		return found.map(v -> v.declineReason);
	}

	/**
	 * The findings of the module of `rows`, fixed in a run whose compiler records `facts` of it, which makes `edits` edits.
	 * The run has put a comment before `edited` since the compiler read the module.
	 */
	private static function fixed(
		rows: Array<FactsRow>, result: String, facts: String -> Null<CompilerFacts>, edits: Int, ?edited: String
	): Array<Violation> {
		final compiled: String = module(rows, result);
		final at: Int = edited == null ? 0 : compiled.indexOf(edited);
		final comment: String = edited == null ? '' : '/* put here */ ';
		final src: String = compiled.substring(0, at) + comment + compiled.substring(at);
		final journal: EditJournal = new EditJournal();
		journal.record(compiled, [{ span: new Span(at, at), text: comment }], src);
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		plugin.editJournal = journal;
		plugin.setResolutionScope({
			declared: true,
			sources: () -> {
				report: [{ file: FILE, source: src }],
				projectRoots: [],
				library: new LibrarySources([]),
				rootsMatched: true,
				rootsAllMatched: true
			},
			facts: facts.bind(compiled)
		});
		final check: PreferMap = new PreferMap();
		final found: Array<Violation> = check.run([{ file: FILE, source: src }], plugin);
		Assert.equals(edits, check.fix(src, found, plugin).length);
		return found;
	}

	/** A comprehension whose body is the one value `value`, typed `type` by the compiler, for an array of `element`. */
	private static function row(element: String, value: String, type: String): FactsRow {
		return { element: element, body: value, values: [value => type] };
	}

	/** A module whose `f` builds the array of each of `rows`, and whose `g` writes the return type `result`. */
	private static function module(rows: Array<FactsRow>, result: String): String {
		final built: Array<String> = [ for (i => row in rows) '\t\tfinal y$i: Array<${row.element}> = ${comprehension(row)};\n' ];
		return 'typedef Loose = Dynamic;\ntypedef Num = Int;\ntypedef Count = Num;\nabstract Conv(Int) from Int {}\n\nclass C {\n\t'
			+ 'static function g(a: Int)$result {\n\t\treturn a;\n\t}\n\n\tstatic function h(a: Int) {\n\t\treturn [a];\n\t}\n\n'
			+ '\tstatic function f(xs: Array<Int>): Void {\n${built.join('')}\t}\n}\n';
	}

	private static function comprehension(row: FactsRow): String {
		return '[for (x in xs) ${row.body}]';
	}

	/**
	 * What the compiler records of `f` in `src`, the module of `rows`: its own append of each body to the array, the call each
	 * value is, and the value handed to the append.
	 */
	private static function factsOf(rows: Array<FactsRow>, src: String): CompilerFacts {
		final calls: Array<JValue> = [];
		final hands: Array<JValue> = [];
		for (i => row in rows) {
			final whole: Int = src.indexOf('[for', src.indexOf('final y$i:'));
			final bare: String = row.body.startsWith('(') ? row.body.substring(1, row.body.length - 1) : row.body;
			final body: JValue = range(src, bare, whole);
			for (value => type in row.values) {
				final at: JValue = range(src, value, whole);
				hands.push(record([
					't' => JString('Array.push'),
					's' => JString(type),
					'd' => JString("$Array.T"),
					'p' => at
				]));
				final callee: String = value.substr(0, 1);
				if (!value.endsWith(']')) calls.push(record([
					't' => JString('C.$callee'),
					'a' => JString('FStatic'),
					'r' => JString('Class<C>'),
					'rp' => range(src, '$callee(', whole, 1),
					'rt' => JString(type),
					'p' => at
				]));
			}
			final strays: Null<Array<StrayCall>> = row.calls;
			if (strays != null) for (stray in strays) {
				final from: Int = src.indexOf(stray.at, whole);
				final place: Array<JValue> = [JNumber(from), JNumber(from + stray.at.length)];
				// the facts write the file of a range elsewhere first, by its number in the dump; that file holds the same text
				final at: JValue = JArray(stray.foreign ? [JNumber(0)].concat(place) : place);
				if (stray.foreign) hands.push(record([
					't' => JString('Array.push'),
					's' => JString('Float'),
					'd' => JString("$Array.T"),
					'p' => at
				]));
				final inner: JValue = range(src, 'return [a]', 0);
				calls.push(
					record(
						stray.inlined
							? [
								't' => JString('Conv_Impl_.of'),
								'a' => JString('inlined'),
								'rt' => JString('Conv'),
								'p' => inner,
								's' => at,
								'd' => inner
							]
							: [
								't' => JString('Conv_Impl_.of'),
								'a' => JString('FStatic'),
								'rt' => JString('Conv'),
								'p' => at
							]
					)
				);
			}
			calls.push(record([
				't' => JString('Array.push'),
				'a' => JString('FInstance'),
				'r' => JString('Array<${row.element}>'),
				'rp' => range(src, comprehension(row), whole),
				'rt' => JString('Int'),
				'p' => body
			]));
		}
		final fn: Int = src.indexOf('(xs');
		final lines: Array<JValue> = [
			record(['k' => JString('facts'), 'v' => JNumber(1), 'inline' => JBool(true)]),
			record(['k' => JString('file'), 'i' => JNumber(0), 'path' => JString('D.hx')]),
			typedefOf(src, 'Loose', 'Dynamic'),
			typedefOf(src, 'Num', 'Int'),
			typedefOf(src, 'Count', 'Num'),
			record([
				'k' => JString('type'),
				'id' => JString('C'),
				'f' => JString(FILE),
				'p' => JArray([JNumber(src.indexOf('class C')), JNumber(src.length)]),
				'kind' => JString('class'),
				'pack' => JString(''),
				'params' => JArray([]),
				'fields' => JArray([])
			]),
			record([
				'k' => JString('node'),
				'id' => JString('C.f'),
				'f' => JString(FILE),
				'p' => JArray([JNumber(fn), JNumber(src.length - 2)]),
				'kind' => JString('method'),
				'owner' => JString('C'),
				't' => JString('(Array<Int>)->Void'),
				'params' => JArray([record(['n' => JString('xs'), 't' => JString('Array<Int>')])]),
				'calls' => JArray(calls),
				'hands' => JArray(hands)
			]),
			record(['k' => JString('end'), 'nodes' => JNumber(1), 'types' => JNumber(4)])
		];
		final dump: String = lines.map(line -> JValueWriter.write(line, JsonFormat.instance.compactWriteOptions)).join('\n') + '\n';
		return CompilerFacts.build([{ name: 'one', text: dump, file: path -> path }], _ -> src, file -> file);
	}

	private static function typedefOf(src: String, name: String, target: String): JValue {
		return record([
			'k' => JString('type'),
			'id' => JString(name),
			'f' => JString(FILE),
			'p' => range(src, 'typedef $name = $target;', 0),
			'kind' => JString('typedef'),
			'pack' => JString(''),
			'target' => JString(target)
		]);
	}

	/** A record of the facts holding `entries`, in their order. */
	private static function record(entries: Map<String, JValue>): JValue {
		return JObject([ for (key => value in entries) JValueTools.entry(key, value) ]);
	}

	/** The range of the first `text` of `src` from `from` on, less its last `cut` characters, as the facts write it. */
	private static function range(src: String, text: String, from: Int, cut: Int = 0): JValue {
		final at: Int = src.indexOf(text, from);
		return JArray([JNumber(at), JNumber(at + text.length - cut)]);
	}

}
