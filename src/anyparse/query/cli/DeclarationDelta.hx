package anyparse.query.cli;

import anyparse.ds.InOrder;
import anyparse.ds.Set;
import anyparse.query.Address.AddressIndex;
import anyparse.query.DeclarationLines;
import anyparse.query.LineDiff;
import anyparse.runtime.Span;

using anyparse.util.Strings;
using Lambda;

/** How one declaration differs between the base and the working version of a file. */
enum abstract DeclarationStatus(String) to String {
	final Added = '+';
	final Removed = '-';
	final Changed = '~';
}

/** What a file's change amounts to, the cheapest reading first: each class excludes every one above it. */
enum abstract ChangeClass(String) to String {

	final Unchanged = 'unchanged';

	/**
	 * The writer emits the same text for both versions, blank lines aside unless a comment, a literal or another leaf node
	 * holds them: a blank between two shell commands lies in the separator leaf and is no layout.
	 */
	final Layout = 'layout';

	/** Every declaration owns the same lines in both versions; only the module header (package, imports) differs. */
	final Imports = 'imports';

	/** The declarations differ by one consistent identifier substitution and nothing else. */
	final Renamed = 'renamed';

	final Declarations = 'declarations';

	/** A data document whose key paths differ: each added, removed or changed value is named by its path (`DataDelta`). */
	final Values = 'values';

	/** A version the grammar does not parse: only a line count is known. */
	final Text = 'text';

}

/** One declaration whose own lines differ, matched across the two versions by its name path, never by its position. */
typedef DeclarationChange = {

	final status: DeclarationStatus;

	/** The dotted name path (`Type.member`); several declarations may share one. */
	final key: String;

	final name: String;

	/** The `--select` address in the version that holds it — the base one for a removed declaration. */
	final selector: String;

	final added: Int;
	final removed: Int;

	/** Whether a declaration matched across the versions now stands in another place among its siblings. */
	final moved: Bool;

	/** How many named declarations enclose it: 0 for a module-level one. */
	final depth: Int;

	/** The lines its node spans in the version that holds it. */
	final spanLines: Int;

	/** The lines it owns in each version as the writer emits them — empty on the side that lacks it. */
	final before: Array<String>;

	final after: Array<String>;

}

/** One identifier spelled differently at every one of its places. */
typedef Renaming = { final from: String; final to: String; }

/** One key path of a data document whose value differs between the two versions. */
typedef ValueChange = {

	final status: DeclarationStatus;

	/** The dotted key path (`DataPath.format`); a digit segment indexes an array. */
	final path: String;

	/** The value as compact JSON, shortened — empty on the side that lacks it. */
	final before: String;

	final after: String;

}

/** What `DeclarationDelta.compare` reads off two versions of one file. */
typedef FileDelta = {

	final change: ChangeClass;

	/** Header lines (package, import) only the working version has, and only the base has. */
	final headerAdded: Array<String>;

	final headerRemoved: Array<String>;

	/** The header holds the same lines in another order — which, among imports of one simple name, decides the binding. */
	final headerReordered: Bool;

	final renames: Array<Renaming>;
	final declarations: Array<DeclarationChange>;

	/** The key paths of a data document whose value differs; empty for a file read by declaration. */
	final values: Array<ValueChange>;

	/** Changed lines of the whole file, counted on the writer's output where the grammar parses it. */
	final added: Int;

	final removed: Int;

}

/** Lines an edit inserted and deleted. */
private typedef LineCounts = { final added: Int; final removed: Int; }

/** An identifier run or a single non-blank character, at its offset in the text it was read from. */
private typedef BodyToken = { final text: String; final at: Int; }

/**
 * Which declarations of a file changed between two versions of it, matched by NAME — a declaration inserted in the
 * middle shifts no other one, which a positional tree walk (`Diff`) reports as every following sibling differing.
 *
 * Both versions are compared as the writer emits them, so a change of layout alone changes no declaration. A
 * declaration is a named node with at most one named ancestor (a module-level one and its members, the two levels
 * `source`'s selector menu offers), except below a module-level VALUE declaration, whose named descendants are its
 * locals. Every line of the file belongs to one: the innermost declaration spanning it, else the next declaration
 * below it in the same parent when nothing but blank, comment or annotation lines lie between. Lines are compared
 * as the writer emits them, never trimmed; the one line left out is a blank that is layout (`FileVersion.layoutBlank`),
 * which the writer keeps from the source where its configuration sets no count. Grammar-agnostic but for the module
 * header, whose kinds are `ModuleScan`'s.
 */
@:nullSafety(Strict) final class DeclarationDelta {

	/** The pseudo-declaration owning the lines no declaration owns. */
	public static final MODULE_REST: String = '(module)';

	/** The row of `hunk` standing for a run of unchanged lines. */
	public static final ELIDED: String = '...';

	/** The edit distance past which a line count falls back to the multiset of lines. */
	private static inline final MAX_LINE_EDITS: Int = 2000;

	/** The mark of a line of `hunk` that no edit touched. */
	private static final UNCHANGED_MARK: String = '  ';

	/**
	 * The change from `base` to `now`, both read with `plugin`. A version that does not parse makes the whole answer
	 * `Text`, a line count of the raw sources. `optsJson` is the writer configuration both versions are emitted under.
	 */
	public static function compare(plugin: GrammarPlugin, base: String, now: String, ?optsJson: String): FileDelta {
		if (base == now) return textDelta(Unchanged, [], []);
		final canonBase: Null<String> = canonical(plugin, base, optsJson);
		final canonNow: Null<String> = canonical(plugin, now, optsJson);
		if (canonBase == null || canonNow == null) return textDelta(Text, DeclarationLines.lines(base), DeclarationLines.lines(now));
		if (canonBase == canonNow) return textDelta(Layout, [], []);
		final before: Null<FileVersion> = DeclarationLines.versionOf(plugin, canonBase);
		final after: Null<FileVersion> = DeclarationLines.versionOf(plugin, canonNow);
		if (before == null || after == null) return textDelta(Text, DeclarationLines.lines(base), DeclarationLines.lines(now));
		if (sameLines(contentLines(before, line -> true), contentLines(after, line -> true))) return textDelta(Layout, [], []);
		final counts: LineCounts = lineCounts(before.lines, after.lines);
		final headerBefore: Array<String> = headerLines(before);
		final headerAfter: Array<String> = headerLines(after);
		final headerAdded: Array<String> = multisetMinus(headerAfter, headerBefore).map(line -> line.trim());
		final headerRemoved: Array<String> = multisetMinus(headerBefore, headerAfter).map(line -> line.trim());
		final headerMoved: Bool = !sameLines(headerBefore, headerAfter);
		inline function delta(change: ChangeClass, renames: Array<Renaming>, declarations: Array<DeclarationChange>): FileDelta {
			return {
				change: change,
				headerAdded: headerAdded,
				headerRemoved: headerRemoved,
				headerReordered: headerMoved && headerAdded.length + headerRemoved.length == 0,
				renames: renames,
				declarations: declarations,
				values: [],
				added: counts.added,
				removed: counts.removed
			};
		}
		final bodyBefore: Array<BodyToken> = bodyTokens(before);
		final bodyAfter: Array<BodyToken> = bodyTokens(after);
		// the lines that are no layout differ, so an unchanged body and header still leave a change of placement to name
		if (headerMoved && sameLines(bodyLines(before), bodyLines(after))) return delta(Imports, [], []);
		final renames: Null<Array<Renaming>> = renamingsOf(bodyBefore, bodyAfter);
		if (renames == null || renames.length == 0) return delta(Declarations, [], declarationChanges(plugin, before, after));
		for (renaming in renames)
			if (!boundEverywhere(plugin, before, bodyBefore, renaming.from) || !boundEverywhere(plugin, after, bodyAfter, renaming.to))
				return delta(Declarations, [], declarationChanges(plugin, before, after));
		return delta(Renamed, renames, []);
	}

	/** The change from `base` to `now` as lines alone, for a file no grammar reads. */
	public static function compareText(base: String, now: String): FileDelta {
		return textDelta(base == now ? Unchanged : Text, DeclarationLines.lines(base), DeclarationLines.lines(now));
	}

	/**
	 * One declaration's change as rows a reader follows in place of a raw diff: `+ ` an inserted line, `- ` a deleted one,
	 * two spaces an unchanged one, and `...` for a run of unchanged lines further than `context` from an edit. A null
	 * `context` keeps every unchanged line.
	 */
	public static function hunk(before: Array<String>, after: Array<String>, ?context: Int): Array<String> {
		final rows: Array<String> = editRows(before, after);
		final near: Array<Bool> = [ for (_ in rows) context == null ];
		if (context != null)
			for (i => row in rows)
				if (!row.startsWith(UNCHANGED_MARK))
					for (k in (i < context ? 0 : i - context) ... (i + context + 1 > rows.length ? rows.length : i + context + 1))
						near[k] = true;
		final out: Array<String> = [];
		for (i => row in rows)
			if (near[i])
				out.push(row)
			else if (i == 0 || near[i - 1])
				out.push(ELIDED);
		return out;
	}

	/**
	 * The simple names of `delta`'s declarations — what a reader asks `mentions` about; with `topOnly`, of the
	 * module-level ones alone, for a file added or deleted whole, whose members nothing outside it can have reached.
	 */
	public static function namesOf(delta: FileDelta, topOnly: Bool = false): Array<String> {
		final out: Array<String> = [];
		for (change in delta.declarations) if (change.key != MODULE_REST && !(topOnly && change.depth > 0) && !out.contains(change.name))
			out.push(change.name);
		return out;
	}

	/**
	 * The identifier substitution turning `before` into `after`, or null when they differ by anything else: equal
	 * token runs where every differing token is an identifier, each old spelling always becomes the same new one and no
	 * two old spellings become one. An identifier kept at one place and renamed at another is no rename.
	 */
	public static function renamings(before: String, after: String): Null<Array<Renaming>> {
		return renamingsOf(tokens(before, 0, []), tokens(after, 0, []));
	}

	/** Every line of `before` and `after` once, marked `- `, `+ ` or two spaces, deletions ahead of the line they sat before. */
	private static function editRows(before: Array<String>, after: Array<String>): Array<String> {
		final edits: Null<LineEdits> = LineDiff.edits(before, after, MAX_LINE_EDITS);
		if (edits == null) return before.map(line -> '- $line').concat(after.map(line -> '+ $line'));
		final inserted: Map<Int, Bool> = [ for (index in edits.inserted) index => true ];
		final rows: Array<String> = [];
		var next: Int = 0;
		for (index in 0...after.length + 1) {
			while (next < edits.deleted.length && edits.deleted[next].before <= index) rows.push('- ${before[edits.deleted[next++].line]}');
			if (index < after.length) rows.push((inserted.exists(index) ? '+ ' : UNCHANGED_MARK) + after[index]);
		}
		return rows;
	}

	private static function renamingsOf(a: Array<BodyToken>, b: Array<BodyToken>): Null<Array<Renaming>> {
		if (a.length != b.length) return null;
		final forward: Map<String, String> = [];
		final backward: Map<String, String> = [];
		final out: Array<Renaming> = [];
		for (i => token in a) {
			final from: String = token.text;
			final to: String = b[i].text;
			if (from == to && !from.isIdentifier()) continue;
			if (!from.isIdentifier() || !to.isIdentifier()) return null;
			final mapped: Null<String> = forward[from];
			final source: Null<String> = backward[to];
			if ((mapped != null && mapped != to) || (source != null && source != from)) return null;
			if (mapped == null && from != to) out.push({ from: from, to: to });
			forward[from] = to;
			backward[to] = from;
		}
		return out;
	}

	/**
	 * Whether every place `name` is spelled in `version`'s body is a binding of it to a declaration in the same file —
	 * a reference `Refs` resolves, or the name of a declaration itself. A spelling anywhere else (a member access, a
	 * comment, a string) may name something the rename did not touch, so the substitution is no rename.
	 */
	private static function boundEverywhere(plugin: GrammarPlugin, version: FileVersion, body: Array<BodyToken>, name: String): Bool {
		final bound: Set<Int> = new Set<Int>();
		for (hit in Refs.find(name, version.tree, plugin.refShape())) if (hit.bindingSpan != null)
			bound.add(SourceText.identTokenOffset(version.source, hit.span, name));
		for (unit in version.units) {
			final span: Null<Span> = unit.node.span;
			if (unit.node.name == name && span != null) bound.add(SourceText.identTokenOffset(version.source, span, name));
		}
		return body.foreach(token -> token.text != name || bound.has(token.at));
	}

	private static function canonical(plugin: GrammarPlugin, source: String, optsJson: Null<String>): Null<String> {
		return try plugin.writeRoundTrip(source, optsJson) ?? source catch (exception: Exception) null;
	}

	private static function declarationChanges(plugin: GrammarPlugin, before: FileVersion, after: FileVersion): Array<DeclarationChange> {
		final out: Array<DeclarationChange> = [];
		var edits: Int = 0;
		final contentBefore: Array<Array<String>> = ownedContent(before);
		final contentAfter: Array<Array<String>> = ownedContent(after);
		final partner: Array<Int> = matchUnits(before, after, contentBefore, contentAfter);
		final matched: Array<Bool> = [ for (_ in before.units) false ];
		final moved: Array<Bool> = movedUnits(after, partner);
		final nowAddress: AddressIndex = Address.describerFor(after.tree, plugin.selectKindEquivalence());
		final baseAddress: AddressIndex = Address.describerFor(before.tree, plugin.selectKindEquivalence());
		for (i => unit in after.units) {
			final known: Int = partner[i];
			if (known >= 0) matched[known] = true;
			final mine: Array<String> = after.owned[i];
			if (unit.header) continue;
			final selector: String = nowAddress.describe(after.source, unit.node);
			if (known >= 0 && sameLines(contentBefore[known], contentAfter[i])) {
				if (moved[i]) out.push(changeOf(Changed, unit, selector, { added: 0, removed: 0 }, mine, mine, true));
				continue;
			}
			edits++;
			final counts: LineCounts = known < 0 ? { added: mine.length, removed: 0 } : lineCounts(before.owned[known], mine);
			out.push(changeOf(known < 0 ? Added : Changed, unit, selector, counts, known < 0 ? [] : before.owned[known], mine, moved[i]));
		}
		for (i => unit in before.units) if (!unit.header && !matched[i]) {
			edits++;
			out.push(changeOf(
				Removed, unit, baseAddress.describe(before.source, unit.node), { added: 0, removed: before.owned[i].length },
				before.owned[i], [], false
			));
		}
		// a reorder alone is the `(module)` row's; beside another change no other row would show it
		if (edits == 0) out.resize(0);
		final sameRest: Bool = sameLines(
			contentLines(before, line -> before.owner[line] < 0), contentLines(after, line -> after.owner[line] < 0)
		);
		if (!sameRest || out.length == 0) out.push(restChange(before, after, out.length == 0));
		return out;
	}

	/** The pseudo-declaration of the lines no declaration owns, counted over the whole file when no declaration changed. */
	private static function restChange(before: FileVersion, after: FileVersion, whole: Bool): DeclarationChange {
		final rest: LineCounts = whole ? lineCounts(before.lines, after.lines) : lineCounts(before.rest, after.rest);
		return {
			status: Changed,
			key: MODULE_REST,
			name: MODULE_REST,
			selector: MODULE_REST,
			added: rest.added,
			removed: rest.removed,
			moved: false,
			depth: 0,
			spanLines: 0,
			before: before.rest,
			after: after.rest
		};
	}

	/**
	 * Per unit of `after`, whether it stands in another place than its counterpart among its siblings: the matched siblings
	 * outside a longest run whose counterparts keep their order in `before` — the fewest that explain the reorder.
	 */
	private static function movedUnits(after: FileVersion, partner: Array<Int>): Array<Bool> {
		final moved: Array<Bool> = [ for (_ in after.units) false ];
		final siblings: Map<Int, Array<Int>> = [];
		for (i => unit in after.units) if (!unit.header && partner[i] >= 0) {
			final group: Null<Array<Int>> = siblings[unit.parent];
			if (group == null)
				siblings[unit.parent] = [i]
			else
				group.push(i);
		}
		for (group in siblings) for (k => inRun in InOrder.kept(group.map(at -> partner[at]))) moved[group[k]] = !inRun;
		return moved;
	}

	/**
	 * For each declaration of `after`, the index of its counterpart in `before`, or -1. Counterparts share a name path;
	 * among several of one path — the records of a list, the branches of a conditional — one owning the same lines is taken
	 * first, then one equal but for its layout blanks, and the rest pair up in order, so one inserted record leaves every other
	 * matched to itself. The first pass is no part of the second: a unit owning only a layout blank equals every other such one.
	 */
	private static function matchUnits(
		before: FileVersion, after: FileVersion, contentBefore: Array<Array<String>>, contentAfter: Array<Array<String>>
	): Array<Int> {
		final partner: Array<Int> = [ for (_ in after.units) -1 ];
		final taken: Array<Bool> = [ for (_ in before.units) false ];
		final byKey: Map<String, Array<Int>> = [];
		for (i => unit in before.units) {
			final bucket: Null<Array<Int>> = byKey[unit.key];
			if (bucket == null)
				byKey[unit.key] = [i]
			else
				bucket.push(i);
		}
		final passes: Array<(Int, Int) -> Bool> = [
			(j, i) -> sameLines(before.owned[j], after.owned[i]),
			(j, i) -> sameLines(contentBefore[j], contentAfter[i]),
			(j, i) -> true
		];
		for (pairs in passes) for (i => unit in after.units) if (partner[i] < 0) for (j in byKey[unit.key] ?? []) if (
			!taken[j] && pairs(j, i)
		) {
			partner[i] = j;
			taken[j] = true;
			break;
		}
		return partner;
	}

	private static function changeOf(
		status: DeclarationStatus, unit: OwnerUnit, selector: String, counts: LineCounts, before: Array<String>, after: Array<String>,
		moved: Bool
	): DeclarationChange {
		return {
			status: status,
			key: unit.key,
			name: unit.node.name ?? unit.key,
			selector: selector,
			added: counts.added,
			removed: counts.removed,
			moved: moved,
			depth: unit.depth,
			spanLines: unit.last - unit.first + 1,
			before: before,
			after: after
		};
	}

	/** Identifier runs and single non-blank characters of `text`, each with its offset past `base`. */
	private static function tokens(text: String, base: Int, out: Array<BodyToken>): Array<BodyToken> {
		var i: Int = 0;
		while (i < text.length) {
			final code: Int = text.fastCodeAt(i);
			if (code.isIdentStart()) {
				final from: Int = i;
				while (i < text.length && text.fastCodeAt(i).isIdentChar()) i++;
				out.push({ text: text.substring(from, i), at: base + from });
				continue;
			}
			if (!SourceText.isSpace(code)) out.push({ text: String.fromCharCode(code), at: base + i });
			i++;
		}
		return out;
	}

	/** The header's lines in order, as the writer emits them, without the blanks that are layout. */
	private static function headerLines(version: FileVersion): Array<String> {
		return contentLines(version, line -> !inBody(version, line));
	}

	/** Every line outside the header, as the writer emits it, without the blanks that are layout. */
	private static function bodyLines(version: FileVersion): Array<String> {
		return contentLines(version, line -> inBody(version, line));
	}

	/** The tokens of every line outside the header, at their offsets in the version's text — what a rename must explain. */
	private static function bodyTokens(version: FileVersion): Array<BodyToken> {
		final out: Array<BodyToken> = [];
		for (line in 0...version.lines.length) if (inBody(version, line)) tokens(version.lines[line], version.starts[line], out);
		return out;
	}

	/** Whether `line` lies outside the header — every such line counts, a brace alone or a blank as much as code. */
	private static function inBody(version: FileVersion, line: Int): Bool {
		final holder: Int = version.owner[line];
		return holder < 0 || !version.units[holder].header;
	}

	private static function textDelta(change: ChangeClass, before: Array<String>, after: Array<String>): FileDelta {
		final counts: LineCounts = lineCounts(before, after);
		return {
			change: change,
			headerAdded: [],
			headerRemoved: [],
			headerReordered: false,
			renames: [],
			declarations: [],
			values: [],
			added: counts.added,
			removed: counts.removed
		};
	}

	/** Lines inserted and deleted, by the shortest edit script, or by multiset difference past `MAX_LINE_EDITS`. */
	private static function lineCounts(before: Array<String>, after: Array<String>): LineCounts {
		final edits: Null<LineEdits> = LineDiff.edits(before, after, MAX_LINE_EDITS);
		return edits != null
			? { added: edits.inserted.length, removed: edits.deleted.length }
			: { added: multisetMinus(after, before).length, removed: multisetMinus(before, after).length };
	}

	private static function multisetMinus(from: Array<String>, minus: Array<String>): Array<String> {
		final left: Map<String, Int> = [];
		for (line in minus) left[line] = (left[line] ?? 0) + 1;
		final out: Array<String> = [];
		for (line in from) {
			final count: Int = left[line] ?? 0;
			if (count > 0)
				left[line] = count - 1
			else
				out.push(line);
		}
		return out;
	}

	private static function sameLines(a: Array<String>, b: Array<String>): Bool {
		if (a.length != b.length) return false;
		for (i => line in a) if (line != b[i]) return false;
		return true;
	}

	/** The lines of `version` that `among` holds for, in order, without the blanks that are layout. */
	private static function contentLines(version: FileVersion, among: Int -> Bool): Array<String> {
		return [ for (line => text in version.lines) if (!version.layoutBlank[line] && among(line)) text ];
	}

	/** Per unit, the lines it owns without the blanks that are layout: what two versions of a declaration are compared by. */
	private static function ownedContent(version: FileVersion): Array<Array<String>> {
		final out: Array<Array<String>> = [ for (_ in version.units) [] ];
		for (line => holder in version.owner) if (holder >= 0 && !version.layoutBlank[line]) out[holder].push(version.lines[line]);
		return out;
	}

}
