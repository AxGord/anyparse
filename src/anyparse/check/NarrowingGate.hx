package anyparse.check;

import anyparse.query.SymbolIndexHost;
import anyparse.query.UnreadSources.UnreadMention;

/**
 * The one answer to "may a fix act on this finding, or could code the run did not read break on it". A finding the run itself
 * withheld (`Violation.withheld`: a library's users are outside every scope) is held back with that reason. A finding whose edit
 * narrows what other code may do with a declaration lists the names that code would spell (`Violation.narrows`); one an unread
 * project source spells is withheld with the file named in its `declineReason`.
 *
 * The safe pass, its cross-file edits and the oracle-verified pass ask here before they ask a check for edits, so a rule that
 * sets `narrows` carries no gate of its own. The compiler oracle cannot stand in: a file no configured build compiles rejects
 * nothing.
 */
@:nullSafety(Strict) final class NarrowingGate {

	/** The findings of `own` a fix may act on; each one held back says why in its `declineReason`. */
	public static function fixable(own: Array<Violation>, plugin: GrammarPlugin): Array<Violation> {
		final host: Null<SymbolIndexHost> = plugin is SymbolIndexHost ? cast plugin : null;
		return [ for (v in own) if (!withheld(v, host)) v ];
	}

	private static function withheld(v: Violation, host: Null<SymbolIndexHost>): Bool {
		final reason: Null<String> = v.withheld;
		if (reason != null) {
			v.declineReason = reason;
			return true;
		}
		final names: Null<Array<String>> = v.narrows;
		final mention: Null<UnreadMention> = names == null ? null : host?.unreadNaming(names);
		if (mention == null) return false;
		v.declineReason = 'the project file ${mention.file} names `${mention.name}` and this run did not read it — add its folder to '
			+ '"resolutionRoots" in apq.json';
		return true;
	}

}
