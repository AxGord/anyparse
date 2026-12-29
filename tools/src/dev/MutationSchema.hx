package dev;

import anyparse.query.Address;
import anyparse.query.GrammarPlugin;
import anyparse.query.MemberKinds;
import anyparse.query.QueryNode;
import anyparse.query.TokenSpans;
import anyparse.runtime.Span;
import anyparse.util.Compare;
import haxe.Exception;

using StringTools;
using anyparse.util.Arrays;
using Lambda;

/** One declared arm handed to `MutationSchema.compose`: its run id, its address and the whole file with its cut applied. */
typedef SchemaArm = { id: Int, select: String, mutated: String };

/**
 * Where `compose` put one arm in the composed text, or why it left the arm out (`skip` non-null, the line fields 0, `owner` empty).
 * Lines are 1-based: `dispatch` is the line the arm's switch landed on, `copyFrom`..`copyTo` the lines of its copy.
 */
typedef SchemaPlacement = {

	id: Int,
	skip: Null<String>,
	dispatch: Int,
	copyFrom: Int,
	copyTo: Int,

	/** The type that holds the copy and the switch; empty when the arm is left out. */
	owner: String

};

/** One composed file: its text, and one placement per arm. */
typedef SchemaFile = { text: String, placements: Array<SchemaPlacement> };

/** One text insertion into the original source, owned by one arm or by none. */
private typedef SchemaInsert = {
	at: Int,
	text: String,
	id: Int,
	role: SchemaRole
};

/**
 * What one insertion is: an arm's switch line, its copy, or, owned by
 * no arm, a type's switch fields or a brace round an expression body.
 */
private enum SchemaRole {
	Dispatch;
	Copy;
	Switch;
	Block;
}

/** A method a copy can stand for, as `MutationSchema.method` read it off the tree. */
private typedef SchemaMethod = {

	name: String,
	span: Span,

	/** Where the switch lines go: inside the block the body is, or before the expression it is. */
	entry: Int,

	/** The body when it is an expression, which only a block round it lets hold a switch line. */
	expression: Null<Span>,

	/** Where the `function` keyword opens: past every modifier, the ones a final method's own node holds included. */
	keyword: Int,

	/** Where the method's name is written: the copy's name goes there, the bytes around it kept. */
	nameAt: Int,

	/** What the copy writes before its `function` keyword: the modifiers it keeps, in source order, and a space. */
	head: String,

	params: Array<String>,

	/** Where the copy goes: before the type's closing brace, or right after the method inside a `#if`. */
	copyAt: Int,

	/** The type's closing brace: where its switch fields go. */
	closing: Int,

	owner: String

};

/** A method's body: where it opens, where its first statement goes, and its span when it is an expression and no block. */
private typedef SchemaBody = { from: Int, entry: Int, expression: Null<Span> };

/** A method a copy can stand for, or why not. */
private enum SchemaShape {
	Refused(reason: String);
	Method(method: SchemaMethod);
}

/**
 * Mutant schemata for `tools/mutation-arm.sh`: every arm of one file compiled into ONE build behind a run-time
 * switch, so a sweep compiles once instead of once per arm.
 *
 * An arm's cut stays the `hxq patch` it always was; what this adds is where its result goes. The arm's whole mutated
 * method is copied in beside the original as `__mut<id>_<name>`, and the original's body opens with
 * `if (__mutOn(<id>)) return __mut<id>_<name>(<args>);`. With `APQ_MUTANT=<id>` in the environment the
 * method IS the mutated one — recursion and method values go through the switch as well — and with any other value
 * the switch is a comparison that fails. `__mutOn` is a private static method of the type itself, so a module
 * whose text the build embeds and a child compiler re-compiles (the facts macro) carries its switch along.
 *
 * Only the dispatch is spliced into a line the original already has (right after the body's `{`), and a copy and the switch
 * go in just before the closing brace of their type, so every original line keeps its number — a position the compiler
 * hands back for the original code is the one the per-arm build reports. A method inside a `#if` region is copied
 * right after itself instead, in the same region, which does move the lines below it.
 *
 * An expression body is put into a block round itself and its switch lines, on the lines it had.
 *
 * A method is left out, with the reason, where a copy cannot stand for it: a constructor, a `macro` / `extern` /
 * `overload` method, a method with no body, a cut of the signature (the switch forwards the arguments the
 * original received, its defaults already applied), and a cut that reached outside the method's own text. Whatever is
 * left out is built per arm, as before. That the composed build still means the per-arm build in every other way —
 * nothing executes a switch at compile time, nothing reads the composed text — is the caller's to check: both are
 * answered by the build itself (`tools/mutation-arm.sh`).
 */
@:nullSafety(Strict) final class MutationSchema {

	/** The switch every type holding a copy carries, as a private static method. */
	public static inline final SWITCH: String = '__mutOn';

	/** The environment variable naming the active arm id. */
	public static inline final ACTIVE_VAR: String = 'APQ_MUTANT';

	/** The environment variable naming the file a switch reached at COMPILE time records its id in. */
	public static inline final MACRO_LOG_VAR: String = 'APQ_MUTANT_MACRO_LOG';

	/**
	 * The environment variable naming the directory a recording run of the composed build writes its reach to, one file per
	 * suite process (`dev mutation-arm --reach`).
	 */
	public static inline final REACH_VAR: String = 'APQ_MUTANT_REACH';

	/**
	 * The global function a switch hands its id to at run time when the suite installed one: the recorder of a recording
	 * run, which credits the id to the test running at that moment. Absent, the switch only compares.
	 */
	public static inline final REACH_HOOK: String = '__apqReach';

	/** The prefix of a copy's name: `__mut<id>_<name>`. */
	private static final COPY_PREFIX: String = '__mut';

	/**
	 * The switch fields, inserted before the closing brace of every type that holds a copy. The switch reads
	 * `APQ_MUTANT` once, on first use, so a static initializer that calls a switched method before the type's own
	 * statics ran still sees the active arm. Compiled into a macro, it records each id it is asked about in
	 * `APQ_MUTANT_MACRO_LOG`: a switch reached at compile time is a method whose cut could have changed what the build
	 * generated, which only a per-arm build answers. The switch is public so a `--macro` call can type
	 * its type (and every copy in it) in the macro context, which is how `tools/mutation-arm.sh` checks
	 * a module the build embeds as text. Fields of the type and not a class of their own: a module whose
	 * types are all behind `#if macro` must still contribute no type to a build that is not one. At run time on js it
	 * hands every id it is asked about to `REACH_HOOK` when the suite installed one, whatever arm is active.
	 */
	private static final SWITCH_FIELDS: String = '\n\tprivate static var __mutActive: Null<Int>;\n\t#if macro\n'
		+ '\tprivate static var __mutReached: Null<Array<Int>>;\n\t#end\n\n\tpublic static function '
		+ '$SWITCH(id: Int): Bool {\n\t\tvar active: Null<Int> = __mutActive;\n'
		+ '\t\tif (active == null) {\n\t\t\tfinal raw: Null<String> = Sys.getEnv(\'$ACTIVE_VAR\');\n'
		+ '\t\t\tactive = raw == null ? 0 : Std.parseInt(raw) ?? 0;\n\t\t\t__mutActive = active;\n'
		+ '\t\t}\n\t\t#if macro\n\t\tfinal log: Null<String> = Sys.getEnv(\'$MACRO_LOG_VAR\');\n'
		+ '\t\tfinal reached: Array<Int> = __mutReached ?? [];\n\t\t__mutReached = reached;\n'
		+ '\t\tif (log != null && !reached.contains(id)) {\n\t\t\treached.push(id);\n\t\t\tfinal out: '
		+ 'sys.io.FileOutput = sys.io.File.append(log);\n\t\t\tout.writeString(\'$$id\\n\');\n'
		+ '\t\t\tout.close();\n\t\t}\n\t\t#end\n\t\t#if (js && !macro)\n'
		+ '\t\tjs.Syntax.code("globalThis.$REACH_HOOK?.({0})", id);\n\t\t#end\n\t\treturn active == id;\n\t}\n';

	/** The modifiers a copy keeps. */
	private static final KEPT_MODIFIERS: Array<String> = ['Public', 'Private', 'Static', 'Dynamic', 'Final'];

	/** The modifiers that leave the arm out: a copy cannot stand for a macro, an extern or an overload. */
	private static final REFUSED_MODIFIERS: Array<String> = ['Macro', 'Extern', 'Overload'];

	/** The metadata a copy drops: each would declare the copy a second operator, cast, accessor or native name. */
	private static final DROPPED_METAS: Array<String> = [
		'@:op',
		'@:from',
		'@:to',
		'@:arrayAccess',
		'@:resolve',
		'@:native',
		'@:expose',
		'@:overload'
	];

	/** The kinds of a method's parameters, in the order the call forwards them; a `Rest` is spread. */
	private static final PARAM_KINDS: Array<String> = ['Required', 'Optional', 'Rest'];

	/**
	 * The modifiers a copy drops. It overrides nothing, and it is never inlined: the compiler reports an error of an inlined
	 * body at every place that calls it too, at lines no copy owns.
	 */
	private static final DROPPED_MODIFIERS: Array<String> = ['Override', 'Inline'];

	/**
	 * `source` with every arm of `arms` that a copy can stand for composed in, and one placement per arm in `arms`
	 * order. `tree` is `source` parsed by `plugin`.
	 */
	public static function compose(source: String, tree: QueryNode, plugin: GrammarPlugin, arms: Array<SchemaArm>): SchemaFile {
		final inserts: Array<SchemaInsert> = [];
		final skips: Map<Int, String> = [];
		final switchAt: Map<Int, Int> = [];
		final owners: Map<Int, String> = [];
		for (arm in arms) {
			final reason: Null<String> = try
				plan(source, tree, plugin, arm, inserts, switchAt, owners)
			catch (exception: Exception)
				exception.message;
			if (reason != null) skips[arm.id] = reason;
		}
		final ordered: Array<SchemaInsert> = inserts.filter(insert -> !skips.exists(insert.id));
		// one set of switch fields per type, after every copy that type receives at the same offset
		final typed: Array<Int> = [];
		for (arm in arms) {
			final offset: Int = switchAt[arm.id] ?? -1;
			if (offset < 0 || skips.exists(arm.id) || typed.contains(offset)) continue;
			typed.push(offset);
			ordered.push({
				at: offset,
				text: SWITCH_FIELDS,
				id: 0,
				role: Switch
			});
		}
		// stable: two inserts at one offset keep the order they were pushed in
		haxe.ds.ArraySort.sort(ordered, (a, b) -> a.at - b.at);
		final out: StringBuf = new StringBuf();
		final spans: Map<Int, { dispatch: Int, copyFrom: Int, copyTo: Int }> = [];
		var done: Int = 0;
		var line: Int = 1;
		for (insert in ordered) {
			final kept: String = source.substring(done, insert.at);
			out.add(kept);
			line += lines(kept);
			final at: { dispatch: Int, copyFrom: Int, copyTo: Int } = spans[insert.id] ?? { dispatch: 0, copyFrom: 0, copyTo: 0 };
			switch insert.role {
				case Dispatch:
					at.dispatch = line;
				case Copy:
					at.copyFrom = line + 1;
					// the copy sits between the insert's leading and trailing line breaks
					at.copyTo = line + lines(insert.text) - 1;
				case Switch, Block:
			}
			spans[insert.id] = at;
			out.add(insert.text);
			line += lines(insert.text);
			done = insert.at;
		}
		out.add(source.substring(done));
		return {
			text: out.toString(),
			placements: [ for (arm in arms) {
				final at: { dispatch: Int, copyFrom: Int, copyTo: Int } = spans[arm.id] ?? { dispatch: 0, copyFrom: 0, copyTo: 0 };
				{
					id: arm.id,
					skip: skips[arm.id],
					dispatch: at.dispatch,
					copyFrom: at.copyFrom,
					copyTo: at.copyTo,
					owner: skips.exists(arm.id) ? '' : owners[arm.id] ?? ''
				};
			} ]
		};
	}

	/**
	 * The two inserts of `arm` pushed onto `inserts`, and its type's switch-field offset and name into `switchAt` /
	 * `owners`, or why the arm is left out.
	 */
	private static function plan(
		source: String, tree: QueryNode, plugin: GrammarPlugin, arm: SchemaArm, inserts: Array<SchemaInsert>, switchAt: Map<Int, Int>,
		owners: Map<Int, String>
	): Null<String> {
		final m: SchemaMethod = switch method(source, tree, plugin, arm.select) {
			case Refused(reason): return reason;
			case Method(found): found;
		};
		// The cut is an `hxq patch` of this member, so outside the member the mutated file is the original.
		final tail: Int = source.length - m.span.to;
		if (
			!arm.mutated.startsWith(source.substring(0, m.span.from))
			|| !arm.mutated.endsWith(source.substring(m.span.to))
			|| arm.mutated.length < m.span.from + tail
		)
			return 'the cut reached outside the method';
		final mutated: String = arm.mutated.substring(m.span.from, arm.mutated.length - tail);
		// The switch forwards the arguments as the ORIGINAL signature received them: a default the cut changes would be
		// applied by the original and never reach the copy, so the copy stands for the arm only below an unchanged head.
		if (!mutated.startsWith(source.substring(m.span.from, m.entry)))
			return 'the cut changes the signature, which the switch forwards the arguments through';
		final copyName: String = '$COPY_PREFIX${arm.id}_${m.name}';
		// Below an unchanged head the original's offsets hold in the mutated text: the copy is it from the keyword on, renamed.
		final copy: String = m.head
			+ mutated.substring(m.keyword - m.span.from, m.nameAt - m.span.from)
			+ copyName
			+ mutated.substring(m.nameAt + m.name.length - m.span.from);
		final expression: Null<Span> = m.expression;
		// one block per method, whichever arms it gets
		if (expression != null && !inserts.exists(insert -> insert.role == Block && insert.at == expression.from)) {
			inserts.push({
				at: expression.from,
				text: '{',
				id: 0,
				role: Block
			});
			inserts.push({
				at: expression.to,
				text: ' }',
				id: 0,
				role: Block
			});
		}
		inserts.push({
			at: m.entry,
			text: ' if ($SWITCH(${arm.id})) return $copyName(${m.params.join(', ')});',
			id: arm.id,
			role: Dispatch
		});
		inserts.push({
			at: m.copyAt,
			text: '\n\t$copy\n',
			id: arm.id,
			role: Copy
		});
		switchAt[arm.id] = m.closing;
		owners[arm.id] = m.owner;
		return null;
	}

	/** The method `select` names in `tree`, when a copy can stand for it. */
	private static function method(source: String, tree: QueryNode, plugin: GrammarPlugin, select: String): SchemaShape {
		final member: QueryNode = switch Address.resolve(tree, source, plugin, { select: select }) {
			case Ok(_, node) if (node != null): node;
			case Ok(_, _): return Refused('the address resolved no node');
			case Err(message): return Refused(message);
		};
		final memberName: Null<String> = member.name;
		final memberSpan: Null<Span> = member.span;
		if (!MemberKinds.isMethodKind(member.kind) || memberName == null || memberSpan == null)
			return Refused('a ${member.kind}, not a method');
		final name: String = memberName;
		final span: Span = memberSpan;
		if (name == 'new') return Refused('a constructor');
		final body: Null<SchemaBody> = bodyOf(source, member);
		if (body == null) return Refused('no body');
		final parent: Null<QueryNode> = parentOf(tree, member);
		if (parent == null) return Refused('no enclosing type');
		final keyword: Null<Span> = member.tokenSpelled('function', source);
		final nameAt: Null<Int> = nameAtOf(source, keyword, body.from, name, plugin);
		if (keyword == null || nameAt == null) return Refused('its `function ${name}` head is not read');
		final modifiers: Array<QueryNode> = modifiersOf(parent, member, keyword.from);
		final refused: Null<QueryNode> = modifiers.find(modifier -> REFUSED_MODIFIERS.contains(modifier.kind));
		if (refused != null) return Refused('a ${refused.kind.toLowerCase()} method');
		// the type the switch fields go into: the parent, or the type around the `#if` the method sits in
		var owner: Null<QueryNode> = parent;
		while (owner != null && !MemberKinds.isMethodHostKind(owner.kind)) owner = parentOf(tree, owner);
		final closing: Int = closingBrace(source, owner);
		return closing < span.to
			? Refused('no type body to hold the switch')
			: Method({
				name: name,
				span: span,
				entry: body.entry,
				expression: body.expression,
				keyword: keyword.from,
				nameAt: (nameAt: Int),
				head: headOf(source, member, modifiers, keyword.from),
				params: [
					for (child in member.children)
						if (PARAM_KINDS.contains(child.kind)) (child.kind == 'Rest' ? '...' : '') + (child.name ?? '')
				],
				copyAt: parent == owner ? closing : span.to,
				closing: closing,
				owner: owner?.name ?? ''
			});
	}

	/** Whether a copy keeps `modifier`. */
	private static function keeps(modifier: QueryNode): Bool {
		return modifier.kind == 'Meta' || modifier.kind == 'MetaCall'
			? !DROPPED_METAS.contains(modifier.name ?? '')
			: KEPT_MODIFIERS.contains(modifier.kind);
	}

	/**
	 * Every modifier `member` is written with, in source order: the run of siblings before it, then those its own
	 * node holds before its `function` keyword at `keyword` (a final method nests the ones after its `final`).
	 */
	private static function modifiersOf(parent: QueryNode, member: QueryNode, keyword: Int): Array<QueryNode> {
		final out: Array<QueryNode> = [];
		var i: Int = parent.children.indexOf(member) - 1;
		while (i >= 0 && isModifier(parent.children[i])) out.unshift(parent.children[i--]);
		for (child in member.children) if ((child.span?.from ?? keyword) < keyword && isModifier(child)) out.push(child);
		return out;
	}

	/** The node whose children hold `node`, or null. */
	private static function parentOf(tree: QueryNode, node: QueryNode): Null<QueryNode> {
		return tree.children.contains(node) ? tree : tree.children.findMap(child -> parentOf(child, node));
	}

	/**
	 * The offset of `type`'s closing brace, or -1 when it has none: the `}` its own grammar matched when its tree holds a
	 * token log, else the byte its span ends on.
	 */
	private static function closingBrace(source: String, type: Null<QueryNode>): Int {
		if (type != null && type.tokenLog != null) return type.tokenSpelled('}', source)?.from ?? -1;
		final span: Null<Span> = type?.span;
		return span != null && span.to > 0 && source.charAt(span.to - 1) == '}' ? span.to - 1 : -1;
	}

	/** How many line breaks `text` holds. */
	private static function lines(text: String): Int {
		return text.split('\n').length - 1;
	}

	/**
	 * Whether `body` opens with `{`: the brace its own grammar matched
	 * at its start when its tree holds a token log, else its first byte.
	 */
	private static function opensWithBrace(source: String, body: QueryNode, span: Span): Bool {
		return body.tokenLog != null ? body.tokenSpelled('{', source)?.from == span.from : source.charAt(span.from) == '{';
	}

	/**
	 * Whether `node` is a modifier or metadata a method is written with, whether a copy keeps it or the method is refused for it.
	 */
	private static function isModifier(node: QueryNode): Bool {
		return node.span != null && (
			node.kind == 'Meta' || node.kind == 'MetaCall'
			|| KEPT_MODIFIERS.contains(node.kind)
			|| DROPPED_MODIFIERS.contains(node.kind)
			|| REFUSED_MODIFIERS.contains(node.kind)
		);
	}

	/**
	 * What a copy of `member` writes before its `function` keyword at `keyword`: every modifier of `modifiers` it keeps and every
	 * keyword the member's own node holds there (a final method's `final`), in source order, with a space after; empty for none.
	 */
	private static function headOf(source: String, member: QueryNode, modifiers: Array<QueryNode>, keyword: Int): String {
		final spans: Array<Span> = member.tokenSpans().filter(token -> token.from < keyword);
		for (modifier in modifiers) {
			final span: Null<Span> = modifier.span;
			if (span != null && keeps(modifier)) spans.push(span);
		}
		spans.sort((a, b) -> Compare.compareInt(a.from, b.from));
		return spans.map(span -> '${source.substring(span.from, span.to)} ').join('');
	}

	/**
	 * The body of `member`: a block its own brace opens, or an expression (`function f() return x;`); null when it has none.
	 */
	private static function bodyOf(source: String, member: QueryNode): Null<SchemaBody> {
		final block: Null<QueryNode> = member.children.find(child -> child.kind == 'BlockBody');
		final open: Null<Span> = block?.span;
		if (block != null && open != null && opensWithBrace(source, block, open))
			return { from: open.from, entry: open.from + 1, expression: null };
		final expression: Null<Span> = member.children.find(child -> child.kind == 'ExprBody')?.span;
		return expression == null ? null : { from: expression.from, entry: expression.from, expression: expression };
	}

	/**
	 * Where `name` is written as code between the `function` keyword
	 * `keyword` and `bodyOpen`, comments skipped; null without a keyword.
	 */
	private static function nameAtOf(source: String, keyword: Null<Span>, bodyOpen: Int, name: String, plugin: GrammarPlugin): Null<Int> {
		return keyword == null ? null : TokenSpans.codeWordOffsets(source, keyword.to, bodyOpen, name, plugin)[0];
	}

}
