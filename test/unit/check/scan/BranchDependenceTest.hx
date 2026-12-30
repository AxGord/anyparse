package unit.check.scan;

import anyparse.check.scan.BranchDependence;
import anyparse.query.IndexScope;
import anyparse.query.ParseGate;
import anyparse.query.QueryNode;
import anyparse.query.SymbolIndex;

using StringTools;
using anyparse.util.Arrays;

/**
 * Which inferred types depend on the build (`BranchDependence`), asked over in-memory modules: one member per branch shape
 * in `AM`, and a user `U` whose locals reach it.
 */
@:nullSafety(Strict) class BranchDependenceTest extends Test {

	private static inline final IMPORTS: String =
		'#if pixijs\nimport a.Kit;\n#else\nimport b.Kit;\n#end\n#if pixijs\nimport a.Lone;\n#end\n';

	/** One member per way to depend, or not to depend, on `#if pixijs`. */
	private static final OWNER: String = 'class AM {

	#if pixijs
	public static function texture(a:String):Tex return new Tex();
	#else
	public static function texture(a:String):String return a;
	#end

	#if pixijs
	public static function same(a:String):Map<Int, String> return [];
	#else
	public static function same(a:String):Map<Int,String> return [];
	#end

	#if pixijs
	public static inline function bare(a:String) return new Tex();
	#else
	public static inline function bare(a:String) return a;
	#end

	#if heaps
	public static function three():Int return 1;
	#elseif pixijs
	public static function three():Tex return new Tex();
	#else
	public static function three():String return "";
	#end

	#if pixijs
	public static function take(a:Tex):Void {}
	#else
	public static function take(a:String):Void {}
	#end

	#if pixijs
	public static function feed(f:Tex -> Void):Void {}
	#else
	public static function feed(f:String -> Void):Void {}
	#end

	#if pixijs
	public static final list:Array<Tex> = [];
	#else
	public static final list:Array<String> = [];
	#end

	#if pixijs
	public static final plain:Int = 1;
	#else
	public static final plain:Int = 2;
	#end

	#if pixijs
	public static function vary(a:String):Int return 1;
	#else
	public static function vary(a:String, b:Int):Int return 1;
	#end

	#if pixijs
	public static function mixed(a:Int, b:Tex):Void {}
	#else
	public static function mixed(a:Int, b:String):Void {}
	#end

	public static function with<T>(a:T, f:T -> Void):Void {}

	public static function open(a) return texture("a");

	public static function follow(a:String) return texture(a);

	public static function alias(a:String):Al return null;

	public static function either():#if pixijs Tex #else String #end return null;

	public static function size(a:Dynamic):Int return 1;

	public static function wrap<T>(a:T):Array<T> return [a];

	public static final als:Array<Al> = [];

	public static function first<T>(a:Array<T>):T return a[0];

	overload extern public static inline function over(a:Int):Int return a;

	overload extern public static inline function over(a:String):String return a;

}';

	/** The other modules: types, an alias and a class per branch, one name in two packages, an enum with a value per branch. */
	private static final MODULES: Array<{ file: String, source: String }> = [
		{ file: 'AM.hx', source: OWNER },
		{ file: 'Tex.hx', source: 'class Tex { public function new() {} public static function make():Int return 1; }' },
		{ file: 'Str.hx', source: 'class Str { public function new() {} public static function make():String return ""; }' },
		{ file: 'Al.hx', source: 'typedef Al = #if pixijs Tex #else Str #end;' },
		{ file: 'Fixed.hx', source: 'typedef Fixed = Tex;' },
		{ file: 'Two.hx', source: '#if pixijs\ntypedef Two = Tex;\n#else\ntypedef Two = Str;\n#end' },
		{ file: 'Rec.hx', source: 'typedef Rec = { #if pixijs var a:Tex; #else var a:String; #end var b:Int; }' },
		{
			file: 'Abs.hx',
			source: '#if pixijs\nabstract Abs(Tex) { public static function make():Int return 1; }\n#else\n'
				+ 'abstract Abs(String) { public static function make():Int return 1; }\n#end'
		},
		{ file: 'Box.hx', source: 'class Box<T> { public function new(a:T) {} public function get():T return null; }' },
		{ file: 'Holder.hx', source: 'class Holder {\n#if pixijs\npublic var f = new Tex();\n#else\npublic var f = "";\n#end\n}' },
		{
			file: 'Flag.hx',
			source: 'enum abstract Flag(Int) {\n#if pixijs\nfinal A = 1;\npublic static final S = new Tex();\npublic function tell() '
				+ 'return new Tex();\n#else\nfinal A = 2;\npublic static final S = "";\npublic function tell() return "";\n#end\n}'
		},
		{ file: 'Ex.hx', source: 'extern class Ex { static function nothing(); }' },
		{ file: 'Closed.hx', source: 'class Closed { public function new(a:Dynamic) {} }' },
		{
			file: 'Ext.hx',
			source: 'class Ext {\n#if pixijs\npublic static function extra(self:Tex, a:Tex):Void {}\n#else\n'
				+ 'public static function extra(self:Tex, a:String):Void {}\n#end\n}'
		},
		{ file: 'Deep.hx', source: 'class Deep { public static function make():String return ""; }' },
		{ file: 'a/Deep.hx', source: 'package a;\nclass Deep { public static function make():Int return 1; }' },
		{ file: 'a/Star.hx', source: 'package a;\nclass Star { public static function make():Int return 1; }' },
		{ file: 'b/Star.hx', source: 'package b;\nclass Star { public static function make():String return ""; }' },
		{
			file: 'Own.hx',
			source: '#if pixijs\nclass Own { public static function get():Tex return null; }\n#else\n'
				+ 'class Own { public static function get():String return null; }\n#end'
		},
		{ file: 'Kind.hx', source: 'enum Kind {\n#if pixijs\nA(t:Tex);\n#else\nA(t:Tex);\n#end\n}' },
		{ file: 'BaseA.hx', source: 'class BaseA { public var inh:Int; public var same:Int; public var loose = 1; }' },
		{ file: 'BaseB.hx', source: 'class BaseB { public var inh:String; public var same:Int; }' },
		{ file: 'Mark.hx', source: 'interface Mark {}' },
		{ file: 'Loose.hx', source: 'interface Loose { var loose:Int; }' },
		{ file: 'FaceA.hx', source: 'interface FaceA { var inh:Int; }' },
		{ file: 'FaceB.hx', source: 'interface FaceB { var inh:String; }' },
		{ file: 'Face.hx', source: '#if pixijs\ninterface Face extends FaceA {}\n#else\ninterface Face extends FaceB {}\n#end' },
		{ file: 'Both.hx', source: 'interface Both extends Mark extends Face {}' },
		{
			file: 'Near.hx',
			source: '#if pixijs\nclass NearA extends BaseA {}\n#else\nclass NearA extends BaseB {}\n#end\n'
				+ 'class Near extends BaseA implements Loose {}\nclass NearB #if pixijs extends BaseA #else extends BaseB #end {}'
		},
		{ file: 'Mid.hx', source: '#if pixijs\nclass Mid extends BaseA {}\n#else\nclass Mid extends BaseB {}\n#end' },
		{ file: 'MidName.hx', source: 'class MidName extends #if pixijs BaseA #else BaseB #end {}' },
		{ file: 'MidClause.hx', source: 'class MidClause #if pixijs extends BaseA #else extends BaseB #end {}' },
		{ file: 'MidMark.hx', source: 'class MidMark extends BaseA #if pixijs implements Mark #end {}' },
		{ file: 'Child.hx', source: 'class Child extends Mid {}' },
		{ file: 'Open.hx', source: 'typedef Open = Mid;' },
		{ file: 'Loop.hx', source: 'class Loop extends Loop {}' },
		{
			file: 'Short.hx',
			source: 'typedef Short = { #if pixijs a:Tex #else a:String #end, #if pixijs ?c:Int #else ?c:Int #end, b:Int }'
		},
		{
			file: 'Beside.hx',
			source: 'typedef BesideA = { #if pixijs a:Tex #else a:String #end };\ntypedef Beside = { a:Int, b:Int };\n'
				+ 'typedef BesideB = { #if pixijs a:Tex #else a:String #end };'
		},
		{ file: 'Inner.hx', source: 'class Inner { public var f:Int; public var g:{ #if pixijs f:Tex #else f:String #end }; }' },
		{ file: 'Al2.hx', source: 'typedef Al2 = Al;' },
		{ file: 'Ring.hx', source: 'typedef Ring = Gnir;' },
		{ file: 'Gnir.hx', source: 'typedef Gnir = Ring;' },
		{ file: 'Hold.hx', source: 'class Hold<T> { public var val:T; public var num:Int; public function new() {} }' },
		{
			file: 'TellA.hx',
			source: 'class TellA { public static function told(s:Tex):Bool return true; public static function tell(s:Tex):Int return 1; }'
		},
		{ file: 'TellB.hx', source: 'class TellB { public static function tell(s:Tex):String return ""; }' },
		{ file: 'TellC.hx', source: 'class TellC { public static function tell(s:Tex):Int return 2; }' },
		{ file: 'TellD.hx', source: 'class TellD { public static function tell(s:Str):String return ""; }' },
		{ file: 'TellE.hx', source: 'class TellE { public function tell(s:Tex):String return ""; }' },
		{
			file: 'TellV.hx',
			source: 'class TellV {\n#if heaps\npublic static function tell(s:Tex):Int return 1;\n#else\n'
				+ 'public static function tell(s:Tex):String return "";\n#end\n}'
		},
		{ file: 'WideA.hx', source: 'class WideA { public static function wide(s:Dynamic):Int return 1; }' },
		{ file: 'WideB.hx', source: 'class WideB { public static function wide(s:Dynamic):String return ""; }' },
		{ file: 'a/Lone.hx', source: 'package a;\nclass Lone { public static function make():Int return 1; }' },
		{ file: 'a/Kit.hx', source: 'package a;\nclass Kit { public static function make():Int return 1; }' },
		{ file: 'b/Kit.hx', source: 'package b;\nclass Kit { public static function make():String return ""; }' }
	];

	@:pin('control')
	@:killer('M-BRANCHDEP-AGREE-ALWAYS', 'M-BRANCHSITES-NEW-INDEX')
	public function testAMemberOfAnotherTypePerBranchDepends(): Void {
		depends('final x = AM.texture("a");', '`AM.texture` is declared per `#if` branch');
		depends('final x = xs.map(e -> AM.texture(e));', 'AM.texture');
		depends('final x = [for (e in xs) AM.texture(e)];', 'AM.texture');
		depends('final x = xs.length > 1 ? [for (e in xs) AM.texture(e)] : [];', 'AM.texture');
		depends('final x = AM.texture;', 'AM.texture');
		depends('final x = AM.list[0];', 'AM.list');
	}

	@:pin('control')
	@:killer('M-BRANCHDEP-AGREE-NEVER')
	public function testOneTypeInEveryBranchDoesNotDepend(): Void {
		holds('final x = AM.same("a");');
		holds('final x = xs.map(e -> AM.same(e));');
	}

	@:pin('control')
	@:killer('M-BRANCHDEP-UNWRITTEN-AGREES')
	public function testBranchesThatWriteNoTypeDepend(): Void {
		depends('final x = AM.bare("a");', 'AM.bare');
	}

	@:pin('control')
	@:killer('M-BRANCHDEP-GUARDED-TYPE')
	public function testATypeDeclaredPerBranchDepends(): Void {
		depends('final x = Own.get();', 'Own.get');
	}

	@:pin('control')
	@:killer('M-BRANCHDEP-OVERLOADS')
	public function testOverloadsOfOneBuildDoNotDepend(): Void {
		holds('final x = AM.over(1);');
	}

	@:pin('control')
	@:killer('M-BRANCHDEP-ENUM-VALUES')
	public function testAnEnumConstructorPerBranchHasTheEnumsType(): Void {
		holds('final x = Kind.A(null);');
	}

	@:pin('control')
	@:killer('M-BRANCHDEP-DECLARED-OFF', 'M-BRANCHDEP-NEW-LOCALS')
	public function testADeclarationWrittenWithNoTypeIsFollowed(): Void {
		depends('final a = AM.texture("a"); final b = a; final x = b;', 'AM.texture');
		depends('function f(s:String) { return AM.texture(s); } final x = f("a");', 'AM.texture');
		holds('final a:String = AM.texture("a"); final x = a;');
		holds('var a = null; var b = a; a = b; final x = b;');
	}

	@:pin('control')
	@:killer('M-BRANCHDEP-INFERRED-OFF')
	public function testAMemberWrittenWithNoTypeIsFollowed(): Void {
		depends('final x = AM.follow("a");', 'AM.texture');
		depends('final x = ret("a");', 'AM.texture');
		depends('final x = texture("a");', 'AM.texture', 'import AM.texture;\n');
		depends('final x = xs.map(e -> { if (e == null) return AM.texture(e); return null; });', 'AM.texture');
	}

	@:pin('control')
	@:killer('M-BRANCHDEP-USES-OFF')
	public function testADeclarationLeftOpenIsTypedByItsUses(): Void {
		depends('final x = []; for (e in xs) x.push(AM.texture(e));', 'AM.texture');
		depends('var x = null; x = AM.texture("a");', 'AM.texture');
		depends('final x = new Map(); x["k"] = AM.texture("a");', 'AM.texture');
		depends('final x = null; AM.take(x);', 'AM.take');
		holds('final x = [1]; AM.take(x);');
		holds('final x = new Map<Int, Int>(); AM.take(x);');
	}

	@:pin('control')
	@:killer('M-BRANCHDEP-BINDERS-OFF')
	public function testALoopAndACaseBinderAreTypedByWhatTheyWalk(): Void {
		depends('for (t in AM.list) { final x = t; }', 'AM.list');
		depends('switch AM.wrap(AM.texture("a")) { case [v]: final x = v; case _: }', 'AM.texture');
	}

	@:pin('control')
	@:killer('M-BRANCHDEP-LAMBDA-PARAM-OFF')
	public function testALambdaParameterIsTypedByTheCallTakingIt(): Void {
		depends('AM.feed(v -> { final x = v; });', 'AM.feed');
		depends('AM.list.map(v -> { final x = v; });', 'AM.list');
	}

	@:pin('control')
	@:killer('M-BRANCHDEP-RESULT-NEVER-WRITTEN')
	public function testAWrittenResultDoesNotDependOnItsArguments(): Void {
		holds('final x = AM.size(AM.texture("a"));');
		holds('final x = xs.map(e -> AM.size(AM.texture(e)));');
		holds('final x = AM.texture("a") == null;');
		holds('final x = AM.texture("a") == null ? 1 : 2;');
		depends('final x = AM.wrap(AM.texture("a"));', 'AM.texture');
	}

	@:pin('control')
	@:killer('M-BRANCHDEP-VALUES-OFF')
	public function testAValueWrittenPerBranchDepends(): Void {
		depends('final x = #if pixijs new Tex() #else "s" #end;', 'a value its type is taken from');
		depends('final x = xs.map(e -> { #if pixijs return new Tex(); #else return e; #end });', 'a value its type is taken from');
		depends('final x = #if pixijs "a" #else 1 #end;', 'a value its type is taken from');
		holds('final x = #if pixijs "a" #else "b" #end;');
		holds('final x = switch xs { case null: 1; #if pixijs case _: 2; #else case _: 3; #end };');
		holds('final x = { trace(1); #if pixijs "a"; #else "b"; #end };');
		depends('final x = { trace(1); #if pixijs new Tex(); #else "a"; #end };', 'a value its type is taken from');
		depends('final x = switch xs { case _: #if pixijs 1 #else "a" #end; };', 'a value its type is taken from');
		holds('final x = ["a", #if pixijs "b", #end "c"];');
	}

	@:pin('control')
	@:killer('M-BRANCHNAMES-WRITTEN-REGION')
	public function testAWrittenTypeUnderARegionDepends(): Void {
		depends('final x = AM.either();', 'AM.either');
	}

	@:pin('control')
	@:killer('M-BRANCHNAMES-ALIAS-OFF')
	public function testWhatAnAliasPerBranchNamesDepends(): Void {
		depends('final x = Al.make();', '`Al`');
		depends('final x = new Al();', '`Al`');
		holds('final x = new Fixed();');
	}

	@:pin('control')
	@:killer('M-BRANCHNAMES-ALIAS-RESOLVED')
	public function testAnAliasPerBranchIsOneNameWhereItIsWritten(): Void {
		holds('final x = AM.alias("a");');
		holds('final x = xs.map(e -> AM.alias(e));');
	}

	@:pin('control')
	@:killer('M-IMPORT-BRANCHES-OFF')
	public function testANameImportedPerBranchDepends(): Void {
		depends('final x = Kit.make();', '`Kit`');
		holds('final x = Lone.make();');
	}

	/** Inside a region only the branches its condition leaves are read; two that stay possible still depend. */
	@:pin('control')
	@:killer('M-PROVEN-AT-OFF', 'M-BRANCHMEMBERS-NEW-NAMES')
	public function testARegionAdmittingOneBranchDoesNotDepend(): Void {
		holds('#if pixijs final x = AM.texture("a"); #end');
		holds('#if !pixijs final x = AM.texture("a"); #end');
		holds('#if pixijs trace(1); #else final x = AM.texture("a"); #end');
		holds('#if (pixijs && debug) final x = AM.texture("a"); #end');
		holds('#if pixijs final x = Kit.make(); #end');
		depends('#if debug final x = AM.texture("a"); #end', 'AM.texture');
		depends('#if pixijs final x = AM.three(); #end', 'AM.three');
	}

	/** A member read as a value carries its whole signature, or a field's type. */
	@:pin('control')
	@:killer('M-BRANCHDEP-AGREE-ALWAYS', 'M-BRANCHDEP-AGREE-NEVER')
	public function testAMemberReadAsAValueCarriesItsSignature(): Void {
		holds('final x = AM.same;');
		holds('final x = AM.plain;');
		depends('final x = AM.vary;', 'AM.vary');
	}

	/** The arguments of a construction decide the built type only where it leaves a type parameter open. */
	@:pin('control')
	@:killer('M-BRANCHDEP-CONSTRUCTED-ALL')
	public function testAConstructionOpensOnlyItsTypeParameters(): Void {
		depends('final x = new Box(AM.texture("a"));', 'AM.texture');
		holds('final x = new Closed(AM.texture("a"));');
		depends('final x = new Unknown(AM.texture("a"));', 'AM.texture');
	}

	/** What a use writes into an open declaration types it; what merely stands beside a use does not. */
	@:pin('control')
	@:killer('M-BRANCHDEP-USES-OFF')
	public function testOnlyWhatAUseWritesTypesAnOpenDeclaration(): Void {
		depends('var x = null; x.tex = AM.texture("a");', 'AM.texture');
		depends('final x = null; AM.mixed(1, x);', 'AM.mixed');
		depends('final x = null; final t:Tex = new Tex(); t.extra(x);', 'Ext.extra', 'using Ext;\n');
		holds('final x = null; AM.mixed(x, null);');
		holds('final x = null; trace(AM.take == x);');
		holds('final x = null; trace(x.length == AM.texture("a"));');
		holds('final x = null; trace(x.length, AM.texture("a"));');
		holds('final x = null; final m = new Map<Int, Tex>(); m[x] = AM.texture("a");');
	}

	/** Only the declaration's own reads are its uses: not another name, a shadowing local, or a field of the same name. */
	@:pin('control')
	@:killer('M-BRANCHDEP-USES-OFF')
	public function testAnotherBindingsUseIsNotAUse(): Void {
		depends('var x = null; x = AM.texture("a");', 'AM.texture');
		holds('var x = null; var y = null; y = AM.texture("a");');
		holds('var x = null; function g() { var x = null; x = AM.texture("a"); }');
		holds('var x = null; final o:Rec = null; o.x = AM.texture("a");');
	}

	/** A lambda takes its parameter's type from the call it is handed to, and from nothing else around it. */
	@:pin('control')
	@:killer('M-BRANCHDEP-LAMBDA-PARAM-OFF')
	public function testALambdaParameterTakesNothingBesideItsCall(): Void {
		depends('AM.with(AM.texture("a"), v -> { final x = v; });', 'AM.texture');
		depends('AM.feed(function(v) { final x = v; });', 'AM.feed');
		depends('hand(AM.texture("a"), v -> { final x = v; });', 'AM.texture');
		holds('xs.map(v -> { final x = v; return AM.texture(v); });');
		holds('final t = [null, v -> { final x = v; }, AM.texture("a")];');
	}

	/** A name bound in a case's pattern is a part of the subject; one declared in its body is not. */
	@:pin('control')
	@:killer('M-BRANCHDEP-BINDERS-OFF')
	public function testOnlyAPatternsNameIsTakenFromTheSubject(): Void {
		depends('switch AM.texture("a") { case v: final x = v; }', 'AM.texture');
		holds('switch AM.texture("a") { case _: final a = 1; final x = a; }');
		depends('switch xs { case _: switch AM.texture("a") { case v: final x = v; } }', 'AM.texture');
		holds('final a = 1; final x = a;');
	}

	/** An alias stands for another type only when its branches name two; an abstract and an anonymous structure are no alias. */
	@:pin('control')
	@:killer('M-BRANCHNAMES-ALIAS-OFF', 'M-BRANCHNAMES-NEW-FACTS')
	public function testOnlyAnAliasOfTwoTargetsDepends(): Void {
		depends('final x = new Two();', '`Two`');
		holds('#if pixijs final x = new Two(); #end');
		holds('final x = Abs.make();');
		holds('final r:Rec = null; final x = r.b;');
	}

	/** An alias import, a wildcard and an import hiding a type the file sees without it each bind another type per branch. */
	@:pin('control')
	@:killer('M-IMPORT-BRANCHES-OFF')
	public function testEveryFormOfAnImportPerBranchIsRead(): Void {
		depends('final x = Ak.make();', '`Ak`', '#if pixijs\nimport a.Kit as Ak;\n#else\nimport b.Kit as Ak;\n#end\n');
		final wild: String = '#if pixijs\nimport a.*;\n#else\nimport b.*;\n#end\n';
		depends('final x = Star.make();', '`Star`', wild);
		holds('final x = AM.size("a");', wild);
		final hiding: String = '#if pixijs\nimport a.Deep;\n#end\n';
		depends('final x = Deep.make();', '`Deep`', hiding);
		holds('#if pixijs final x = Deep.make(); #end', hiding);
		final other: String = '#if heaps\nimport a.Kit;\n#end\n#if !pixijs\nimport b.Kit;\n#end\n';
		depends('final x = Kit.make();', '`Kit`', other);
		holds('#if pixijs final x = Kit.make(); #end', other);
	}

	/** A function has the type it writes or that of the values it returns itself, never of what its body merely evaluates. */
	@:pin('control')
	@:killer('M-BRANCHDEP-RETURNED-ALL', 'M-BRANCHDEP-NEW-FUNCTIONS')
	public function testAFunctionIsTypedByWhatItReturns(): Void {
		holds('final x = function(e:Int):Int { return AM.bare("a"); };');
		holds('function f() { AM.texture("a"); return 1; } final x = f();');
		holds('function f() { AM.texture("a"); } final x = f();');
		holds('function f() { xs.map(e -> { return AM.texture(e); }); return 1; } final x = f();');
		holds('xs.map(e -> { final x = 1; return AM.texture(e); });');
		holds('final x = xs.map(e -> { if (e == null) return e; return e; });');
		holds('final x = Ex.nothing();');
		depends('function f():Kit return null; final x = f();', '`Kit`');
		depends('function f(e) { #if pixijs return new Tex(); #else return e; #end } final x = f("a");', 'a value its type is taken from');
		depends(
			'function f(e) { #if pixijs if (e == null) { return new Tex(); } return new Tex(); #else return e; #end } final x = f("a");',
			'a value its type is taken from'
		);
	}

	/** A value under `#if` in a position one branch compiles has the type of the branch left. */
	@:pin('control')
	@:killer('M-PROVEN-AT-OFF')
	public function testOneBranchLeftOfAValueIsReadAlone(): Void {
		holds('#if pixijs final x = #if pixijs AM.size("a") #else "s" #end; #end');
		depends('#if pixijs final x = #if pixijs AM.three() #else "s" #end; #end', 'AM.three');
	}

	/** A member is found through its own type, a null-safe access, the type it leaves open, and a receiver's type argument. */
	@:pin('control')
	@:killer('M-BRANCHDEP-REACHED-OFF')
	public function testAMemberIsFoundThroughEveryReceiver(): Void {
		depends('final x = own;', 'U.own');
		depends('final x = AM.texture("a").id;', 'AM.texture');
		depends('final h:Holder = null; final x = h.f;', 'Holder.f');
		depends('final h:Holder = null; final x = h?.f;', 'Holder.f');
		depends('final x = new Box(AM.texture("a")).get();', 'AM.texture');
		depends('final a:Kit = null; final x = a;', '`Kit`');
		holds('final x = 1; AM.take(x);');
		holds('final x = null; AM.open(x);');
	}

	/** A value of an enum abstract has the abstract's type in every branch; its statics and methods have their own. */
	@:pin('control')
	@:killer('M-BRANCHDEP-ENUM-VALUES')
	public function testAValueOfAnEnumAbstractHasTheAbstractsType(): Void {
		holds('final x = Flag.A;');
		depends('final x = Flag.S;', 'Flag.S');
		depends('final g:Flag = Flag.A; final x = g.tell();', 'Flag.tell');
	}

	/** A call of the file's own method compares results, not parameters, and reads no import the method hides. */
	@:pin('control')
	@:killer('M-BRANCHDEP-IMPORTED-BARE')
	public function testABareCallReadsTheFilesOwnMethod(): Void {
		holds('final x = cost(null);');
		holds('final x = cost(null);', '#if pixijs\nimport a.Kit.cost;\n#else\nimport b.Kit.cost;\n#end\n');
	}

	/** An operator, a cast, a string and a condition have a type of their own; the operands of a sum give it theirs. */
	@:pin('control')
	@:killer('M-BRANCHDEP-WRITES-ITS-TYPE-OFF', 'M-BRANCHDEP-OPERANDS-ALL')
	public function testAnOperandCountsOnlyWhereItGivesTheType(): Void {
		holds('final x = cast(AM.bare("a"), Tex);');
		holds('final x = !AM.bare("a");');
		holds("final x = '${AM.bare(1)}';");
		holds('final x = AM.bare("a") ? 1 : 2;');
		holds('final x = [for (e in AM.list) 1];');
		holds('final x = [1, 2][AM.bare("a")];');
		holds('final x = ["a", #if pixijs AM.bare("b"), #end "c"];');
		depends('final x = 1 + AM.bare("a");', 'AM.bare');
		depends('final x = 1 + #if pixijs new Tex() #else 2 #end;', 'a value its type is taken from');
		depends('final x = [#if pixijs new Tex() #else "s" #end];', 'a value its type is taken from');
	}

	/** A block, an arm, a `try`, an `is` test and a text concatenation take no type from what they only evaluate or test. */
	@:pin('control')
	@:killer('M-BRANCHDEP-NEW-LAST-VALUES', 'M-BRANCHDEP-OPERANDS-ALL')
	public function testOnlyTheLastValueGivesABlockItsType(): Void {
		holds('final x = switch AM.texture("a") { case null: 1; case _: 2; };');
		holds('final x = switch xs { case _: trace(AM.texture("a")); 5; };');
		holds('final x = switch xs { case _ if (AM.texture("a") == null): 1; case _: 2; };');
		holds('final x = switch xs { case _: 1; default: trace(AM.texture("a")); 5; };');
		holds('final x = { trace(AM.texture("a")); 5; };');
		holds('final x = if (xs == null) { trace(AM.texture("a")); 5; } else 6;');
		holds('final x = try { trace(AM.texture("a")); 5; } catch (e:Dynamic) 6;');
		holds('final x = try 1 catch (e:Dynamic) { trace(AM.texture("a")); 5; };');
		holds('final x = [do 1 while (AM.bare("a"))];');
		depends('final x = { trace(1); AM.texture("a"); };', 'AM.texture');
		depends('final x = if (xs == null) { trace(1); AM.texture("a"); } else null;', 'AM.texture');
		depends('final x = switch xs { case _: trace(1); AM.texture("a"); };', 'AM.texture');
		depends('final x = switch xs { case null: null; default: trace(1); AM.texture("a"); };', 'AM.texture');
		depends('final x = try { trace(1); AM.texture("a"); } catch (e:Dynamic) null;', 'AM.texture');
		depends('final x = try null catch (e:Dynamic) AM.texture("a");', 'AM.texture');
		depends('final x = [do AM.texture("a") while (xs == null)];', 'AM.texture');
	}

	/** An `is` test is a `Bool`, and a sum a string literal takes part in is a `String`, whatever their operands are. */
	@:pin('control')
	@:killer('M-BRANCHDEP-TEXT-OFF', 'M-BRANCHDEP-WRITES-ITS-TYPE-OFF')
	public function testATypeTestAndATextSumHaveATypeOfTheirOwn(): Void {
		holds('final x = "x" + AM.texture("a");');
		holds('final x = AM.texture("a") + "x" + 1;');
		holds('final x = "a" + #if pixijs new Tex() #else "s" #end;');
		holds('final x = AM.texture("a") is String;');
		depends('final x = 1 + AM.texture("a");', 'AM.texture');
	}

	/** A local, a parameter and a local function declared per branch write one type, or the read of the name depends. */
	@:pin('control')
	@:killer('M-BRANCHLOCALS-ONE')
	public function testALocalDeclaredPerBranchDepends(): Void {
		depends('#if pixijs final r:Tex = null; #else final r:String = null; #end final x = r;', '`r`');
		depends('#if pixijs final r = new Tex(); #else final r = "a"; #end final x = r;', '`r`');
		depends('final r = 1; #if pixijs final r = "a"; #end final x = r;', '`r`');
		depends('#if pixijs function g():Int return 1; #else function g():String return ""; #end final x = g();', '`g`');
		depends('function g(#if pixijs a:Int #else a:String #end) { final x = a; }', '`a`');
		holds('#if pixijs final r:Tex = null; #else final r:Tex = null; #end final x = r;');
		holds('#if pixijs final r = 1; #else final r = 2; #end final x = r;');
		holds('#if pixijs final r = "a"; #end final r = 1; final x = r;');
		holds('#if pixijs final r = new Tex(); #else final r = "a"; #end { final r = 1; final x = r; }');
		holds('#if pixijs final r = new Tex(); #else final r = "a"; #end #if pixijs final x = r; #end');
		holds('#if pixijs function g():Int return 1; #else function g():Int return 2; #end final x = g();');
		holds('function g(#if pixijs a:Int #else a:Int #end) { final x = a; }');
		depends('#if pixijs function g(a:Int):Int return 1; #else function g(a:String):Int return 1; #end final x = g;', '`g`');
		holds('#if pixijs final own = 1; #end #if !pixijs final x = own; #end');
		holds('function own():Int return 1; final x = own();');
		holds('for (own in xs) { final x = own(); }');
		holds('final x = 1; #if pixijs final x = "a"; #end');
		holds('final r = 1; final x = r; #if pixijs final r = "a"; #end');
		holds('final r = "a"; final r = 1; #if pixijs final r = 2; #end final x = r;');
		holds('#if pixijs function g(a:Int) {} #else function g(b:Int) {} #end final x = 1;');
		depends('final r = AM.texture("a"); for (r in xs) {} final x = r;', 'AM.texture');
	}

	/** A member inherited from a supertype per branch is compared across the supertypes, in every way a header spells them. */
	@:pin('control')
	@:killer('M-BRANCHMEMBERS-HEADER-ONE')
	public function testAMemberInheritedPerBranchDepends(): Void {
		for (type in ['Mid', 'MidName', 'MidClause', 'Child', 'Open']) {
			depends('final m:$type = null; final x = m.inh;', '`BaseA.inh` or `BaseB.inh`');
			holds('final m:$type = null; final x = m.same;');
		}
		holds('final m:MidMark = null; final x = m.inh;');
		holds('final m:Loop = null; final x = m.inh;');
		holds('final m:Near = null; final x = m.loose;');
		depends('final inh:Mid = null; final x = inh.inh;', '`BaseA.inh` or `BaseB.inh`');
		depends('final m:Both = null; final x = m.inh;', '`FaceA.inh` or `FaceB.inh`');
		depends('} } class V extends Mid { function g():Void { final x = inh;', '`BaseA.inh` or `BaseB.inh`');
		holds('#if pixijs final m:Mid = null; final x = m.inh; #end');
		holds('#if pixijs final m:MidClause = null; final x = m.inh; #end');
	}

	/** A field of a structure declared per branch, as a `var` of the structure. */
	@:pin('control')
	@:killer('M-BRANCHMEMBERS-STRUCT-FIELD-OFF')
	public function testAStructureFieldPerBranchDepends(): Void {
		depends('final r:Rec = null; final x = r.a;', 'Rec.a');
		holds('final r:Rec = null; final x = r.b;');
		holds('#if pixijs final r:Rec = null; final x = r.a; #end');
	}

	/** The short form of a structure field per branch, which the index does not list. */
	@:pin('control')
	@:killer('M-BRANCHMEMBERS-SHORT-FIELD-OFF')
	public function testAShortStructureFieldPerBranchDepends(): Void {
		depends('final r:Short = null; final x = r.a;', 'Short.a');
		holds('final r:Short = null; final x = r.b;');
		holds('final r:Short = null; final x = r.c;');
		holds('final r:Beside = null; final x = r.a;');
		holds('final i:Inner = null; final x = i.f;');
		holds('#if pixijs final r:Short = null; final x = r.a; #end');
	}

	/** An ambient source binds a name per branch as an own import does; the nearest import every build has hides it. */
	@:pin('control')
	@:killer('M-IMPORT-BRANCHES-OWN-ONLY')
	public function testANameImportedPerBranchByAnAmbientSourceDepends(): Void {
		depends('final x = Kit.make();', '`Kit`', '', IMPORTS);
		depends('final x = Kit.make();', '`Kit`', '#if pixijs\nimport a.Kit;\n#end\n', 'import b.Kit;\n');
		holds('final x = Kit.make();', 'import a.Kit;\n', IMPORTS);
		holds('final x = Kit.make();', '', 'import a.Kit;\n');
		holds('final x = Deep.make();', '', 'import a.Deep;\n');
		depends('final x = Kit.make();', '`Kit`', 'import b.*;\n', '#if pixijs\nimport a.Kit;\n#end\n');
		holds('#if pixijs final x = Kit.make(); #end', '', IMPORTS);
	}

	/** A `using` per branch brings in another extension of one name; one every build has hides those written before it. */
	@:pin('control')
	@:killer('M-BRANCHMEMBERS-USING-OFF', 'M-BRANCHMEMBERS-USING-EVERY')
	public function testAnExtensionBroughtInPerBranchDepends(): Void {
		final call: String = 'final t:Tex = null; final x = t.tell();';
		final other: String = '#if pixijs\nusing TellA;\n#else\nusing TellB;\n#end\n';
		depends(call, '`TellB.tell` or `TellA.tell`', other);
		depends(call, 'TellA.tell', '', other);
		depends(call, 'TellA.tell', 'using TellB;\n#if pixijs\nusing TellA;\n#end\n');
		depends(call, 'TellA.tell', '${other}using TellD;\n');
		holds(call, 'using TellA;\n#if pixijs\nusing TellE;\n#end\n');
		final wide: String = '#if pixijs\nusing WideA;\n#else\nusing WideB;\n#end\n';
		depends('final t:Tex = null; final x = t.wide();', 'WideA.wide', wide);
		holds('final x = wide();', wide);
		holds(call, '#if pixijs\nusing TellA;\n#else\nusing TellC;\n#end\n');
		holds(call, 'using TellA;\n#if pixijs\nusing TellD;\n#end\n');
		holds(call, 'using TellB;\nusing TellA;\n#if pixijs\nusing TellC;\n#end\n');
		depends('final x = nameless().tell();', 'TellA.tell', other);
		holds(call, '${other}using TellC;\n');
		holds('#if pixijs $call #end', other);
		holds('#if pixijs $call #end', '#if heaps\nusing TellC;\n#elseif pixijs\nusing TellA;\n#else\nusing TellB;\n#end\n');
		holds('#if pixijs $call #end', '#if heaps\nusing TellB;\n#end\n#if pixijs\nusing TellA;\n#end\n');
		depends('#if pixijs $call #end', 'TellV.tell', '#if pixijs\nusing TellV;\n#end\n');
		holds('final x = nameless().tell();', 'using TellA;\n#if pixijs\nusing TellE;\n#end\n');
	}

	/** An alias per branch behind another alias, or taken out of a type that names it, is no longer read by its own name. */
	@:pin('control')
	@:killer('M-BRANCHNAMES-ALIAS-FIRST', 'M-BRANCHDEP-TAKEN-OUT-OFF')
	public function testAnAliasPerBranchBehindAnotherTypeDepends(): Void {
		depends('final a:Al2 = null; final x = a.id;', '`Al`');
		depends('final x = AM.als[0].id;', '`Al`');
		depends('final a:Array<Al2> = null; final x = a[0].id;', '`Al`');
		depends('final e = AM.als[0]; final x = e.id;', '`Al`');
		depends('final e = AM.als; final x = e[0].id;', '`Al`');
		depends('for (e in AM.als) { final x = e.id; }', '`Al`');
		depends('AM.als.map(e -> { final x = e.id; });', '`Al`');
		depends('final x = AM.first(AM.als).id;', '`Al`');
		depends('final m = new Map<String, Al>(); final x = m["a"].id;', '`Al`');
		depends('final h:Hold<Al> = null; final x = h.val.id;', '`Al`');
		depends('final x = (null : Array<Al>)[0].id;', '`Al`');
		depends('final x = (AM.als)[0].id;', '`Al`');
		depends('final x = (AM.als[0]).id;', '`Al`');
		depends('final a:Al = null; final x = [a][0].id;', '`Al`');
		depends('final a:Al = null; final x = new Box(a).get().id;', '`Al`');
		depends('final x = xs.map(e -> AM.als[0])[0].id;', '`Al`');
		holds('final x = xs.map(e -> { trace(AM.als); 1; })[0].id;');
		holds('final a:Al = null; final x = new Hold<Tex>(a).val.id;');
		holds('final a:Al2 = null; final x = a;');
		holds('final x = AM.als;');
		holds('final x = AM.als.length;');
		holds('final x = AM.als[0];');
		holds('for (e in AM.als) { final x = e; }');
		holds('final m = new Map<String, Fixed>(); final x = m["a"].id;');
		holds('final h:Hold<Al> = null; final x = h.num.id;');
		holds('final x = AM.als.length.id;');
		holds('final t:Tex = AM.als[0]; final x = t.id;');
		holds('final e = e[0]; final x = e.id;');
		holds('final e = e; final x = e.id;');
		holds('final a:Ring = null; final x = a.id;');
		holds('final x = AM.size(AM.als).id;');
		holds('final x = AM.size(AM.als)[0].id;');
		holds('final h:Hold<Al> = null; final x = h.num[0].id;');
		holds('final num:Hold<Al> = null; final x = num.num[0].id;');
		holds('final x = new Box(Al).get().id;');
		holds('xs.map(e -> { final x = e.id; return e; });');
		holds('AM.with(AM.als, { final e = 1; final x = e.id; });');
		depends('final x = xs.map(e -> { if (e == null) return AM.als[0]; return null; })[0].id;', '`Al`');
	}

	private function depends(body: String, on: String, imports: String = IMPORTS, ambient: String = ''): Void {
		final reason: Null<String> = reasonFor(body, imports, ambient);
		Assert.isTrue(reason != null && reason.contains(on), '`$body` depends on $on, got $reason');
	}

	private function holds(body: String, imports: String = IMPORTS, ambient: String = ''): Void {
		final reason: Null<String> = reasonFor(body, imports, ambient);
		Assert.isNull(reason, '`$body` has one type in every build, got $reason');
	}

	/** Why the local `x` of `body`, a method's body in `U` under `imports` and an ambient `import.hx`, has a type the build decides. */
	private function reasonFor(body: String, imports: String, ambient: String): Null<String> {
		final source: String = '${imports}class U {\n\tstatic function ret(s:String) return AM.texture(s);\n\n'
			+ '\tstatic function hand<T>(a:T, f:T -> Void):Void {}\n\n'
			+ '\t#if pixijs\n\tstatic var own:Tex;\n\tstatic function cost(a:Tex):Int return 1;\n\t#else\n\tstatic var own:String;\n'
			+ '\tstatic function cost(a:String):Int return 1;\n\t#end\n\n\tstatic function run(xs:Array<String>):Void {\n\t\t$body\n\t}\n}';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, source);
		final at: Null<Span> = tree == null ? null : localX(tree)?.span;
		if (at == null) {
			Assert.fail('`$body` declares no local `x`');
			return null;
		}
		final files: Array<{ file: String, source: String }> =
			MODULES.concat([{ file: 'U.hx', source: source }, { file: 'import.hx', source: ambient }]);
		final index: SymbolIndex = IndexScope.report(files, plugin);
		final user: Null<FileInfo> = index.fileInfo('U.hx');
		// an ambient source with no region is one the index holds no text of
		final ambientFile: String = ambient.contains('#if') ? 'import.hx' : 'gone/import.hx';
		if (user != null) user.ambientImports = [{ file: ambientFile, imports: index.fileInfo('import.hx')?.imports ?? [] }];
		return new BranchDependence(plugin, index).ofDeclaration('U.hx', at);
	}

	private function localX(node: QueryNode): Null<QueryNode> {
		return ['VarStmt', 'FinalStmt'].contains(node.kind) && node.name == 'x' ? node : node.children.findMap(localX);
	}

}
