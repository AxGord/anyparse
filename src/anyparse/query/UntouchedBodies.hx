package anyparse.query;

import anyparse.format.comment.FormatterOff;
import anyparse.query.FormatFixedPoint.FormatFixedPointResult;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.runtime.Span;
import haxe.Exception;

/** A function declaration with a block body: its own range, and its body's. */
private typedef BodyHost = {
	final from: Int;
	final to: Int;
	final bodyFrom: Int;
	final bodyTo: Int;
}

/**
 * The one answer to "what does the writer make of an edited source without laying out again the function bodies no edit
 * reached": the source was the writer's fixed point, so a body whose declaration is untouched prints as it already stands.
 *
 * The writer is run on the edited text with each such body replaced by the shortest body of the same file that opens and
 * closes the same way, and the originals are put back into its answer. The stand-in is a fragment of the source, so no
 * syntax is spelled here, and it keeps the declaration a multi-line one, which is what the layout around it reads.
 *
 * A shortcut and never a verdict: `settle` answers null whenever the saved work is not provably the same — a grammar that
 * makes no such promise (`RefShape.selfLaidBodyHostKinds`), a region the author fenced off from the writer, an untouched
 * declaration that came back changed, a text the writer refuses or cannot settle — and the caller lays out the whole file.
 */
@:nullSafety(Strict) final class UntouchedBodies {

	/**
	 * The fixed point `FormatFixedPoint.run` reaches from `spliced`, or null when only the whole text can answer.
	 *
	 * `source` must be a fixed point of `roundTrip`, and `spliced` its raw splice of `edits`, which do not overlap.
	 */
	public static function settle(
		source: String, edits: Array<{ span: Span, text: String }>, spliced: String, roundTrip: (source: String) -> Null<String>,
		plugin: GrammarPlugin
	): Null<FormatFixedPointResult> {
		final shape: RefShape = plugin.refShape();
		final hostKinds: Null<Array<String>> = shape.selfLaidBodyHostKinds;
		final bodyKind: Null<String> = shape.blockBodyKind;
		if (hostKinds == null || bodyKind == null || fenced(source, plugin) || fenced(spliced, plugin)) return null;
		return try {
			final before: Array<BodyHost> = hostsOf(plugin.parseFile(source), hostKinds, bodyKind);
			final after: Array<BodyHost> = hostsOf(plugin.parseFile(spliced), hostKinds, bodyKind);
			final standIns: Map<Int, String> = standInsFor(source, before, edits, after);
			final reduced: String = withBodies(spliced, after, standIns);
			if (reduced == spliced) return null;
			final settled: FormatFixedPointResult = FormatFixedPoint.run(roundTrip, reduced);
			final printed: Null<String> = settled.text;
			if (printed == null || !settled.converged) return null;
			final text: Null<String> = printed == reduced
				? spliced : restored(printed, hostsOf(plugin.parseFile(printed), hostKinds, bodyKind), spliced, after, standIns);
			text == null ? null : {
				text: text,
				rewrites: settled.rewrites,
				converged: true,
				failure: null
			};
		} catch (_: Exception) {
			null;
		};
	}

	/** Whether `text` holds a region the writer copies instead of laying out: its bounds are comments a body may carry. */
	private static function fenced(text: String, plugin: GrammarPlugin): Bool {
		final comments: Array<Span> = SourceComments.collectCommentRegions(plugin.lexicalRegions(text));
		return FormatterOff.regionsOf(text, (_, onComment) -> for (comment in comments) onComment(comment.from, comment.to)).length > 0;
	}

	/** Every outermost block-bodied declaration of `hostKinds` under `node`, in document order. */
	private static function hostsOf(node: QueryNode, hostKinds: Array<String>, bodyKind: String): Array<BodyHost> {
		final out: Array<BodyHost> = [];
		collectHosts(node, hostKinds, bodyKind, out);
		return out;
	}

	private static function collectHosts(node: QueryNode, hostKinds: Array<String>, bodyKind: String, out: Array<BodyHost>): Void {
		if (!hostKinds.contains(node.kind)) {
			for (child in node.children) collectHosts(child, hostKinds, bodyKind, out);
			return;
		}
		final span: Null<Span> = node.span;
		for (child in node.children) if (child.kind == bodyKind) {
			final body: Null<Span> = child.span;
			if (span != null && body != null) out.push({
				from: span.from,
				to: span.to,
				bodyFrom: body.from,
				bodyTo: body.to
			});
		}
	}

	/**
	 * The body to print in place of the one of each declaration of `after` that no edit reached, by its index there.
	 *
	 * An edit reaches a declaration when it touches anything after the declaration before it: the metadata, the modifiers
	 * and the comments ahead of a declaration are laid out with it.
	 */
	private static function standInsFor(
		source: String, before: Array<BodyHost>, edits: Array<{ span: Span, text: String }>, after: Array<BodyHost>
	): Map<Int, String> {
		final shortest: Map<String, String> = shortestBodies(source, before);
		final indexByStart: Map<Int, Int> = [ for (i => host in after) host.from => i ];
		final ordered: Array<{ span: Span, text: String }> = edits.copy();
		ordered.sort((a, b) -> Span.byFrom(a.span, b.span));
		final out: Map<Int, String> = [];
		var next: Int = 0;
		var shift: Int = 0;
		var editedTo: Int = -1;
		var previousTo: Int = 0;
		for (host in before) {
			while (next < ordered.length && ordered[next].span.from <= host.to) {
				final span: Span = ordered[next].span;
				shift += ordered[next++].text.length - (span.to - span.from);
				editedTo = span.to;
			}
			final reached: Bool = editedTo >= previousTo;
			previousTo = host.to;
			final index: Null<Int> = reached ? null : indexByStart[host.from + shift];
			if (index == null) continue;
			out[index] = shortest[frameOf(source.substring(host.bodyFrom, host.bodyTo))] ?? continue;
		}
		return out;
	}

	/** The shortest body of each frame. */
	private static function shortestBodies(source: String, hosts: Array<BodyHost>): Map<String, String> {
		final out: Map<String, String> = [];
		for (host in hosts) {
			final body: String = source.substring(host.bodyFrom, host.bodyTo);
			final frame: String = frameOf(body);
			final known: Null<String> = out[frame];
			if (known == null || body.length < known.length) out[frame] = body;
		}
		return out;
	}

	/**
	 * A body's first and last line, the parts its surroundings share a line with. A body on one line is its own frame, so
	 * nothing but the same text stands in for it.
	 */
	private static function frameOf(body: String): String {
		return body.substring(0, body.indexOf('\n')) + body.substring(body.lastIndexOf('\n'));
	}

	/** `text` with the body of `hosts[i]` replaced by `bodies[i]`, wherever that names one. */
	private static function withBodies(text: String, hosts: Array<BodyHost>, bodies: Map<Int, String>): String {
		final out: StringBuf = new StringBuf();
		var cursor: Int = 0;
		for (i => host in hosts) {
			final body: Null<String> = bodies[i];
			if (body == null) continue;
			out.add(text.substring(cursor, host.bodyFrom));
			out.add(body);
			cursor = host.bodyTo;
		}
		out.add(text.substring(cursor));
		return out.toString();
	}

	/**
	 * `printed` with the bodies its stand-ins replaced put back, or null when a declaration no edit reached did not come
	 * back as it was: something outside it moved it, so its real body may move too.
	 */
	private static function restored(
		printed: String, hosts: Array<BodyHost>, spliced: String, after: Array<BodyHost>, standIns: Map<Int, String>
	): Null<String> {
		if (hosts.length != after.length) return null;
		final bodies: Map<Int, String> = [];
		for (i => standIn in standIns) {
			final was: BodyHost = after[i];
			final expected: String = spliced.substring(was.from, was.bodyFrom) + standIn + spliced.substring(was.bodyTo, was.to);
			if (printed.substring(hosts[i].from, hosts[i].to) != expected) return null;
			bodies[i] = spliced.substring(was.bodyFrom, was.bodyTo);
		}
		return withBodies(printed, hosts, bodies);
	}

}
