package dev.utest;

import anyparse.format.Encoding;
import anyparse.format.Format;
import anyparse.format.text.FieldLookup;
import anyparse.format.text.KeySyntax;
import anyparse.format.text.MissingPolicy;
import anyparse.format.text.UnknownPolicy;

/** Indentation is part of the plain fixture grammar. */
@:nullSafety(Strict) final class PlainFixtureFormat implements Format {

	public var name(default, null): String = 'utest fixture line';
	public var version(default, null): String = '1';
	public var encoding(default, null): Encoding = Encoding.UTF8;
	public var whitespace(default, null): String = '';
	public var mappingOpen(default, null): String = '';
	public var mappingClose(default, null): String = '';
	public var keyValueSep(default, null): String = '';
	public var entrySep(default, null): String = '';
	public var fieldLookup(default, null): FieldLookup = FieldLookup.ByPosition;
	public var keySyntax(default, null): KeySyntax = KeySyntax.Unquoted;
	public var onUnknown(default, null): UnknownPolicy = UnknownPolicy.Error;
	public var onMissing(default, null): MissingPolicy = MissingPolicy.Error;

	public function new() {}

}
