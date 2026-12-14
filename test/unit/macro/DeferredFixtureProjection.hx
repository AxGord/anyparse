package unit.macro;

import anyparse.runtime.DeferredBodies.DeferredDelimiter;

using StringTools;

@:nullSafety(Strict) final class DeferredFixtureProjection {

	public static function normal(open: { var name(default, never): DeferredFixtureName; }): DeferredDelimiter {
		final name: String = open.name;
		return name.startsWith('+') ? { text: name.substr(1), indentPattern: '\\t*' } : { text: name };
	}

	public static function other(open: { var name(default, never): DeferredFixtureName; }): DeferredDelimiter {
		return { text: 'X${open.name}' };
	}

	public static function atom(value: EnumValue): DeferredDelimiter {
		return switch Type.enumConstructor(value) {
			case 'Bracketed': { text: 'ATOM' };
			case 'Tail': { text: 'POSTFIX' };
			case 'Combined': { text: 'WHOLE' };
			case _: { text: 'OTHER' };
		};
	}

}
