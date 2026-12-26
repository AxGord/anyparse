package unit.query;

import anyparse.query.CanonicalEdit;
import anyparse.runtime.Span;

/** The ending of the text an edit splices into a file whose layout is not the writer's, which no writer pass settles after it. */
@:nullSafety(Strict) class CanonicalEditLineEndingTest extends Test {

	/** LF text lands in a CRLF file as CRLF, and every byte the edit did not name stays. */
	@:pin('control')
	@:killer('M-GUARDED-SPLICE-ENDING-NOT-CARRIED')
	public function testARawSpliceTakesTheEndingOfTheFile(): Void {
		final source: String = 'class A{}\r\n';
		final edits: Array<{ span: Span, text: String }> = [{ span: new Span(source.length, source.length), text: '\nclass B {}\n' }];
		switch CanonicalEdit.editKeepingCanonical(source, edits, new HaxeQueryPlugin()) {
			case Ok(text):
				Assert.equals('class A{}\r\n\r\nclass B {}\r\n', text);
			case Err(message):
				Assert.fail(message);
		}
	}

}
