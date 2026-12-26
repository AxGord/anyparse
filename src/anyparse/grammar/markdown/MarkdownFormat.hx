package anyparse.grammar.markdown;

import anyparse.format.Encoding;
import anyparse.format.text.FieldLookup;
import anyparse.format.text.KeySyntax;
import anyparse.format.text.MissingPolicy;
import anyparse.format.text.UnknownPolicy;

/** Every line break and blank is matched by a grammar rule: in Markdown both carry meaning, so nothing is skipped. */
@:nullSafety(Strict) final class MarkdownFormat implements anyparse.format.Format {

	/** Rendering preserves the layout already captured by the grammar, including the end of the source. */
	public static final WRITE_OPTIONS: anyparse.format.WriteOptions = {
		indentChar: Space,
		indentSize: 2,
		tabWidth: 2,
		lineWidth: 100,
		lineEnd: '\n',
		finalNewline: false,
		keyValueSpace: false,
		entrySpace: false,
		trailingWhitespace: false,
		maxConsecutiveBlanks: -1,
		commentStyle: Verbatim,
		arrayMatrixWrap: NoMatrixWrap,
		trailingComma: Keep,
		conditionalPolicy: Aligned,
		alignInlineSwitchCaseBody: false,
		comprehensionCuddledOpen: false,
		soleItemCuddledBrackets: false,
		soleObjectCuddledBrackets: false,
		methodChainCuddledLinks: false,
		ternaryCuddledBraces: false,
		addLineCommentSpace: false,
		normalizeLineCommentIndent: false,
		compressSuccessiveParenthesis: false
	};

	public var name(default, null): String = 'Markdown';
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
