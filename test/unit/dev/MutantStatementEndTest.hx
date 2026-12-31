package unit.dev;

import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.query.ParseGate;
import anyparse.query.QueryNode;
import dev.MutantOperators;
import dev.MutationSchemaBuild;
import devkit.Cmd.cmd;
import devkit.Result;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/**
 * A mutant is a program the compiler takes: a value whose own brace closed its statement is replaced by one that needs the
 * terminator, and a cut that leaves a statement open is found before the compiler is asked.
 */
@:nullSafety(Strict) final class MutantStatementEndTest extends Test {

	/** Methods whose last statement, or a branch of it, a braced value closes with no terminator, by the type they return. */
	private static final BRACED: Array<{ type: String, body: String }> = [
		{ type: 'Bool', body: '{ return switch x { case 1: true; case _: false; } }' },
		{ type: 'Bool', body: 'return switch x { case 1: true; case _: false; }' },
		{ type: 'Null<Int>', body: '{ return try x catch (e: haxe.Exception) { null; } }' },
		{ type: 'Int', body: '{ return if (a) { 1; } else { 2; } }' },
		{ type: 'Array<Int>', body: '{ return { trace(x); [x]; } }' },
		{ type: 'Bool', body: '{ if (a) return switch x { case 1: true; case _: false; } else return a && { trace(x); a; } }' },
		{ type: 'Bool', body: '{ switch x { case 1: return switch x { case _: a; } case _: } return a; }' },
		{ type: 'Bool', body: '{ final f = () -> { a || switch x { case 1: true; case _: false; } } return f(); }' },
		{ type: 'Bool', body: '{ #if js return switch x { case 1: true; case _: false; } #else return a; #end }' },
		{ type: 'Bool', body: '{ #if js return switch x { case 1: true; case _: false; } #else return a #end; }' }
	];

	/** Every value put in the place of a braced one compiles as a statement of its own, all of them in one build. */
	@:pin('control')
	@:killer('M-MUTANT-STATEMENT-LEFT-OPEN', 'M-MUTANT-DROPPED-OPERAND-LEFT-OPEN', 'M-CUT-CLOSER-STATEMENTS-UNREAD',
		'M-MUTANT-OPERATORS-CLOSER-BLIND')
	public function testAMutantOfABracedValueIsAClosedStatement(): Void {
		TempDir.with(dir -> {
			final tree: String = dir.file('tree');
			FileSystem.createDirectory(tree);
			final plan: Array<String> = [];
			final modules: Array<String> = [];
			for (i => braced in BRACED) {
				final module: String = 'Cuts$i';
				final source: String = 'class $module {\n\tpublic static function f(a: Bool, x: Int): ${braced.type} ${braced.body}\n}\n';
				File.saveContent(Path.join([tree, '$module.hx']), source);
				modules.push(module);
				// a deleted statement may be the method's last return, which is an error of another kind
				for (mutant in made(module, source)) if (mutant.mutator != MutantOperators.DELETE_STATEMENT) {
					final id: Int = plan.length + 1;
					File.saveContent(dir.file('$id.new'), source.replace(mutant.find, mutant.replace));
					plan.push('$id\t$module.hx\tFnMember:f\t${dir.file('$id.new')}\n');
				}
			}
			final placed: String = MutationSchemaBuild.composePlan(tree, plan.join(''));
			Assert.isFalse(placed.contains('\tskip\t'), placed);
			final compiled: Result = cmd('haxe -cp . -lib hxnodejs $modules --no-output -js cuts.js').at(tree).run();
			Assert.isTrue(compiled.ok, compiled.err);
		});
	}

	/** The terminator is written where the value ended the statement, and never beside the one it has or where it goes on. */
	@:pin('control')
	@:killer('M-MUTANT-CLOSED-TWICE')
	public function testACutWritesATerminatorOnlyWhereTheStatementLacksOne(): Void {
		Assert.same(['switch x { case _: 1; } -> 0;'], returns('{ return switch x { case _: 1; } }'));
		Assert.same(['switch x { case _: 1; } -> 0'], returns('{ return switch x { case _: 1; }; }'));
		Assert.same(['return x; -> return 0;'], returns('{ return x; }'));
		Assert.same(['switch x { case _: 1; } -> 0'], returns('return switch x { case _: 1; };'), 'an expression body with its own');
		Assert.same(['switch x { case _: 1; } -> 0;'], returns('return switch x { case _: 1; }'), 'an expression body without one');
		Assert.same(
			['switch x { case _: 1; } -> 0', '{ 2; } -> 0;'],
			returns('{ if (a) return switch x { case _: 1; } else return { 2; } }'), 'the else goes on past the first'
		);
	}

	/** Cuts that leave their statements open, more of them than the build has rounds, are each lost for their own error. */
	@:pin('control')
	@:killer('M-SCHEMA-BUILD-OPEN-COPY-COMPILED', 'M-SCHEMA-BUILD-OPEN-COPY-BLAMES-FILE')
	public function testMoreOpenStatementsThanRoundsStillLeaveABuild(): Void {
		final names: Array<String> = [ for (i in 0...8) 'f$i' ];
		final methods: Array<String> = [ for (i => name in names) '\tpublic static function $name(): Int {\n\t\treturn $i;\n\t}' ];
		final source: String = ['class Cuts {', '\tpublic static function main() {}'].concat(methods).concat(['}', '']).join('\n');
		final cuts: Array<{ select: String, find: String, by: String }> = [
			for (i => name in names) { select: name, find: 'return $i;', by: 'return -$i' }
		];
		cuts.push({ select: 'f0', find: 'return 0;', by: 'return 9;' });
		TempDir.with(dir -> {
			final tree: String = LiveGitTree.plannedTree(dir, source, cuts);
			final built: ComposedBuild = MutationSchemaBuild.buildIn(dir.path, tree);
			Assert.isTrue(built.ready, 'no composed build stands');
			for (i in 1...9) Assert.same(NotCompiled('Missing ;'), built.losses[i], 'cut $i');
			Assert.same([9], [ for (id in MutationSchemaBuild.copiesOf(File.getContent(dir.file('map')))) id ]);
		});
	}

	/** A file whose own code, which the compiler takes, reads as open names no arm: the reading is not to be trusted there. */
	@:pin('control')
	@:killer('M-SCHEMA-BUILD-OPEN-OWN-CODE-JUDGED')
	public function testAFileWhoseOwnCodeReadsAsOpenNamesNoArm(): Void {
		final source: String = 'class Cuts {\n\tpublic static function f(): Int {\n\t\t#if js g #else h #end(1);\n\t\treturn 1;\n\t}\n}\n';
		TempDir.with(dir -> {
			final tree: String = dir.file('tree');
			FileSystem.createDirectory(tree);
			File.saveContent(Path.join([tree, 'Cuts.hx']), source);
			File.saveContent(dir.file('f.new'), source.replace('return 1;', 'return 0;'));
			final placed: String = MutationSchemaBuild.composePlan(tree, '1\tCuts.hx\tFnMember:f\t${dir.file('f.new')}\n');
			Assert.isTrue(placed.startsWith('1\tok\t'), placed);
			Assert.same([], MutationSchemaBuild.openCopies(tree, placed));
		});
	}

	/** What each return mutant of an `Int` method of the body `body` replaces, and by what. */
	private static function returns(body: String): Array<String> {
		final source: String = 'class Cuts {\n\tpublic static function f(a: Bool, x: Int): Int $body\n}\n';
		return [
			for (mutant in made('Cuts', source)) if (mutant.mutator == MutantOperators.RETURN_DEFAULT) '${mutant.find} -> ${mutant.replace}'
		];
	}

	/** The mutants of `f`, the one method of the module `type` holding `source`. */
	private static function made(type: String, source: String): Array<Mutant> {
		final tree: QueryNode = ParseGate.parseOrNull(new HaxeQueryPlugin(), source) ?? throw 'the fixture does not parse';
		return switch MutantOperators.ofMethod(type, 'f', source, tree, [{ from: 1, to: 100 }]) {
			case Left(why): throw why;
			case Right(found): found;
		}
	}

}
