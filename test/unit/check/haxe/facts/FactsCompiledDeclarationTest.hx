package unit.check.haxe.facts;

import anyparse.check.FactsOracle.CompiledDeclaration;
import anyparse.check.haxe.facts.FactsTypeOracle;

/**
 * `FactsTypeOracle.compiledDeclaration` over hand-written facts of one and of two builds: an enum answers its constructors and
 * a typedef its target only when every build declares the type as one shape with no type parameter.
 */
@:nullSafety(Strict) class FactsCompiledDeclarationTest extends Test {

	private static final PLUGIN: HaxeQueryPlugin = new HaxeQueryPlugin();
	private static final SRC: String = 'enum E {}\n';

	/** A constructor the builds declare with different arguments declines: a slot would read one build's arity against another's code. */
	@:pin('control')
	@:killer('M-FACTS-COMPILED-CTOR-APART')
	public function testAConstructorTheBuildsDeclareApartDeclines(): Void {
		final one: String = enumOf('[]', '(Int,?Null<String>)->E');
		final answer: CompiledDeclaration = Enumeration([{
			name: 'A',
			args: [{ optional: false, type: 'Int' }, { optional: true, type: 'Null<String>' }]
		}]);
		Assert.same(answer, declarationOf([one]));
		Assert.same(answer, declarationOf([one, one]));
		Assert.isNull(declarationOf([one, enumOf('[]', '(String)->E')]));
	}

	/** A type one build declares an enum and another a typedef declines. */
	@:pin('control')
	@:killer('M-FACTS-COMPILED-ALIKE')
	public function testATypeTheBuildsDeclareAsDifferentKindsDeclines(): Void {
		Assert.notNull(declarationOf([enumOf('[]', '(Int)->E')]));
		Assert.isNull(declarationOf([enumOf('[]', '(Int)->E'), typeLine('typedef', '[]', ',"target":"Int"')]));
	}

	/** A type with type parameters declines: its arguments would be spelled with no parameter bound. */
	@:pin('control')
	@:killer('M-FACTS-COMPILED-GENERIC')
	public function testATypeWithTypeParametersDeclines(): Void {
		Assert.notNull(declarationOf([enumOf('[]', '(Int)->E')]));
		Assert.isNull(declarationOf([enumOf('["T"]', '(Int)->E<$$E.T>')]));
		Assert.isNull(declarationOf([typeLine('typedef', '["T"]', ',"target":"Int"')]));
	}

	/** A typedef the builds alias to different types declines. */
	@:pin('control')
	@:killer('M-FACTS-COMPILED-TARGETS')
	public function testATypedefTheBuildsAliasApartDeclines(): Void {
		final one: String = typeLine('typedef', '[]', ',"target":"Int"');
		Assert.same(Alias('Int'), declarationOf([one]));
		Assert.isNull(declarationOf([one, typeLine('typedef', '[]', ',"target":"String"')]));
	}

	/** What the oracle answers of the type `E` over one build per facts line in `lines`. */
	private static function declarationOf(lines: Array<String>): Null<CompiledDeclaration> {
		final facts: CompilerFacts = CompilerFacts.build([
			for (i in 0...lines.length) {
				name: 'c$i',
				text: '{"k":"facts","v":1,"inline":true}\n${lines[i]}\n{"k":"end","nodes":0,"types":1}\n',
				file: path -> path
			}
		], file -> SRC, file -> file);
		return new FactsTypeOracle(facts, file -> SRC, null, PLUGIN).compiledDeclaration('E');
	}

	/** The facts line of an enum `E` with the type parameters `params` (JSON) and one constructor `A` of the type `ctor`. */
	private static function enumOf(params: String, ctor: String): String {
		return typeLine('enum', params, ',"ctors":[{"n":"A","t":"$ctor"}]');
	}

	/** The facts line of the type `E` of the kind `kind`, with the type parameters `params` and its kind's keys `extra`, both JSON. */
	private static function typeLine(kind: String, params: String, extra: String): String {
		return '{"k":"type","id":"E","f":"E.hx","p":[0,${SRC.length}],"kind":"$kind","pack":"","params":$params,"fields":[]$extra}';
	}

}
