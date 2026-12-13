package anyparse.grammar.shell;

import anyparse.format.Encoding;
import anyparse.format.text.FieldLookup;
import anyparse.format.text.KeySyntax;
import anyparse.format.text.MissingPolicy;
import anyparse.format.text.UnknownPolicy;

/** Every byte of a word is matched by a grammar rule, including whitespace inside a quote or substitution. */
@:nullSafety(Strict) final class ShellWordFormat implements anyparse.format.Format {

	public var name(default, null): String = 'Shell word';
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
