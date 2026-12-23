package run;

/** Marker class for the macro-generated parser of `NpmAnswer`; `parse` throws on a text that is not such a document. */
@:build(anyparse.macro.Build.buildParser(run.NpmAnswer))
@:nullSafety(Strict) class NpmAnswerParser {}
