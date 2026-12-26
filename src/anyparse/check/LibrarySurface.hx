package anyparse.check;

import anyparse.query.ConfigFinder;
import haxe.io.Path;

/**
 * The one answer to "may code outside the project spell the public declaration this fix narrows": in a project that publishes a
 * library, yes — its users are in no scope a run can read, so nothing the run reads proves the narrowing. Such a finding is
 * reported with the reason (`Violation.withheld`) and `NarrowingGate` holds its fix back, until the rule's option `closedWorld`
 * says that every user of the library is in the project.
 */
@:nullSafety(Strict) final class LibrarySurface {

	/** The option by which a project declares, per rule, that no code outside it uses its public declarations. */
	public static inline final CLOSED_WORLD_KEY: String = 'closedWorld';

	/** Set `withheld` on every finding of `found` that narrows a public declaration of a library whose config closes no world. */
	public static function withhold(found: Array<Violation>, resolveConfig: (String) -> LintConfig): Void {
		final published: Map<String, Bool> = [];
		for (v in found) if (v.exposed == true && resolveConfig(v.file).boolOption(v.rule, CLOSED_WORLD_KEY) != true) {
			final dir: String = Path.directory(v.file);
			final open: Bool = published[dir] ?? ConfigFinder.publishesLibrary(dir);
			published[dir] = open;
			if (open)
				v.withheld = 'the project publishes a library, whose users may rely on this public declaration — if it has none '
					+ 'outside the project, set "$CLOSED_WORLD_KEY": true for ${v.rule} in apq.json';
		}
	}

}
