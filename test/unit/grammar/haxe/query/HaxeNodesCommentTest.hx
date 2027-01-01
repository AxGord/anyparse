package unit.grammar.haxe.query;

import anyparse.format.comment.CommentInventory;
import anyparse.grammar.haxe.trivia.Pairs.HxStatementT;
import anyparse.query.CanonicalEdit.EditResult;
import anyparse.query.Constructs;
import anyparse.query.EncapsulateField;

/**
 * A typed node `HaxeNodes` reads from a copied part holds every comment of that part's text, or the part is refused: a
 * comment in a seam the grammar has no slot for would otherwise leave the source with the edit built of the node.
 */
@:nullSafety(Strict) class HaxeNodesCommentTest extends Test {

	private static final COMMENT: String = '/* c */';

	/** The guard's escape hatch is process-wide, so it is neutralised for each test and put back after. */
	private var _savedDecline: Null<String> = null;

	public inline function teardown(): Void Sys.putEnv(CommentInventory.DECLINE_ENV, _savedDecline);

	public function setup(): Void {
		_savedDecline = Sys.getEnv(CommentInventory.DECLINE_ENV);
		Sys.putEnv(CommentInventory.DECLINE_ENV, '');
	}

	/** A comment inside a type argument list has no slot, so the type is refused, as either comment form. */
	@:pin('control')
	@:killer('M-NODES-READ-COMMENT-DROPPED')
	public function testATypeLosingItsCommentIsRefused(): Void {
		Assert.isNull(HaxeNodes.typeOf('Map<String, // c\n Int>'));
		Assert.isNull(HaxeNodes.typeOf('Map<String, /* c */ Int>'));
		Assert.notNull(HaxeNodes.typeOf('Map<String, Int>'));
	}

	/** Each kind of part is held to the same, and the same part without its comment is read. */
	@:pin('control')
	@:killer('M-NODES-READ-COMMENT-DROPPED')
	public function testAPartOfAnyKindLosingItsCommentIsRefused(): Void {
		readOnlyBare('(x : Map<String, /* c */ Int>)', HaxeNodes.valueOf);
		readOnlyBare('var x:Map<String, /* c */ Int> = [];', HaxeNodes.runOf);
		readOnlyBare('var x:Map<String, /* c */ Int> = [];', HaxeNodes.statementOf);
		readOnlyBare('{ var x:Map<String, /* c */ Int> = []; }', HaxeNodes.bodyOf);
		readOnlyBare('var x:Map<String, /* c */ Int>;', HaxeNodes.memberOf);
		readOnlyBare('typedef T = Map<String, /* c */ Int>;', HaxeNodes.moduleOf);
		readOnlyBare('x:Map<String, /* c */ Int>', text -> HaxeNodes.lambdaExpr([text], HaxeNodes.boolExpr(true)));
		readOnlyBare('a.b.C /* c */ as D', HaxeNodes.importOf);
		readOnlyBare('a.b.C /* c */ in D', HaxeNodes.importOf);
	}

	/** A process that declined the comment guard reads a part whatever its node lost, as it writes a file. */
	@:pin('control')
	@:killer('M-NODES-READ-DECLINE-IGNORED')
	public function testADeclinedGuardReadsThePart(): Void {
		Sys.putEnv(CommentInventory.DECLINE_ENV, '1');
		Assert.notNull(HaxeNodes.typeOf('Map<String, /* c */ Int>'));
	}

	/** A comment the grammar has a slot for stays in the node, so its part is read. */
	@:pin('control')
	@:killer('M-NODES-READ-ANY-COMMENT-REFUSED')
	public function testAPartWhoseCommentHasASlotIsRead(): Void {
		Assert.equals('f(a, /* c */ b)', HaxeModuleTriviaWriter.writeHxExprNode(sure(HaxeNodes.valueOf('f(a, /* c */ b)'))));
		final run: HxStatementT = sure(HaxeNodes.runOf('// first\na();\nb(); // second\n// last\n'));
		Assert.equals('{\n\t// first\n\ta();\n\tb(); // second\n\t// last\n}', HaxeModuleTriviaWriter.writeHxStatementNode(run));
		Assert.notNull(HaxeNodes.bodyOf('{\n\ta(); // c\n}'));
		Assert.notNull(HaxeNodes.memberOf('function f(a:Int /* n */):Int return a;'));
	}

	/** A run glued as text and a signature, which drops the body on purpose, need no node that holds the comments. */
	@:pin('control')
	@:killer('M-NODES-COUNT-COMMENT-REFUSED')
	@:killer('M-NODES-SIGNATURE-COMMENT-REFUSED')
	public function testARunThatIsCountedAndASignatureIgnoreTheirComments(): Void {
		final source: String = 'var x:Map<String, /* c */ Int> = [];';
		Assert.equals(1, HaxeNodes.countOf(source));
		final build: Constructs = sure(new HaxeQueryPlugin().constructs());
		final run: Built = sure(build.copied(source, new Span(0, source.length), Statements));
		Assert.equals('$source\n$source', build.sequence([run, run])?.text);
		final method: String = 'function f():Void { $source }';
		final signature: Null<Built> = build.signatureOf(sure(build.copied(method, new Span(0, method.length), Member)));
		Assert.equals('function f():Void;', signature?.text);
	}

	/** A field whose declared type would lose a comment is not turned into a property, inside a region whose layout is frozen too. */
	@:pin('control')
	@:killer('M-NODES-READ-COMMENT-DROPPED')
	public function testAPropertyLosingACommentOfItsFieldIsRefused(): Void {
		final source: String = 'class A {\n\n\t// @formatter:off\n\tpublic var m:Map<String, /* c */ Int>;\n\t// @formatter:on\n\n'
			+ '\tpublic function new() {}\n\n}\n';
		switch EncapsulateField.encapsulate(source, 'A', 'm', true, new HaxeQueryPlugin()) {
			case Ok(text):
				Assert.fail('the comment left the source: $text');
			case Err(message):
				Assert.isTrue(message.contains('builds no property'), message);
		}
	}

	/** `read` refuses `text`, whose one comment is `COMMENT`, and reads it without that comment. */
	private static function readOnlyBare<T>(text: String, read: String -> Null<T>): Void {
		Assert.isNull(read(text), text);
		Assert.notNull(read(text.replace(COMMENT, '')), text);
	}

	private static function sure<T>(value: Null<T>): T {
		if (value == null) throw 'the part was refused';
		return value;
	}

}
