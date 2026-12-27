package dev;

import anyparse.grammar.json.JEntry;
import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueParser;
import anyparse.grammar.json.JValueTools;
import dev.ReleaseWorld.HttpAnswer;
import haxe.Exception;

using Lambda;

/** What npm holds of the package. */
typedef NpmPackage = {

	/** The versions one can install now. */
	final published: Array<String>;

	/** Every version npm ever had, unpublished ones included: none of them can be published again. */
	final used: Array<String>;

	/** Whether a version was published by the release workflow, which only a registered trusted publisher can do. */
	final byWorkflow: Bool;

}

/**
 * The one answer to "does a registry already have this version of anyparse". An answer that is neither yes nor no (a server
 * error, no network) throws: it is never read as "no".
 */
@:nullSafety(Strict) final class ReleaseRegistries {

	/** The package on npm, `name` of `package.json`. */
	public static final NPM_PACKAGE: String = 'anyparse-cli';

	private static inline final FOUND: Int = 200;
	private static inline final MISSING: Int = 404;
	private static final NPM: String = 'https://registry.npmjs.org/$NPM_PACKAGE';
	private static final HAXELIB: String = 'https://lib.haxe.org/p/anyparse';

	public static function npm(world: ReleaseWorld): NpmPackage {
		final answer: HttpAnswer = world.get(NPM);
		if (answer.status != FOUND) throw new Exception('$NPM answers ${answer.status}: try again when npm answers');
		final document: JValue = JValueParser.parse(answer.body);
		final versions: Array<JEntry> = entries(JValueTools.field(document, 'versions'));
		return {
			published: versions.map(entry -> entry.key),
			used: entries(JValueTools.field(document, 'time')).map(entry -> entry.key),
			byWorkflow: versions.exists(entry -> JValueTools.at(entry.value, 'dist.attestations.provenance') != null)
		};
	}

	public static function haxelibHas(world: ReleaseWorld, version: String): Bool {
		final page: String = '$HAXELIB/$version/';
		final status: Int = world.get(page).status;
		return switch status {
			case FOUND: true;
			case MISSING: false;
			case _: throw new Exception('$page answers $status: try again when haxelib answers');
		};
	}

	private static function entries(value: Null<JValue>): Array<JEntry> {
		return switch value {
			case JObject(held): held;
			case _: [];
		};
	}

}
