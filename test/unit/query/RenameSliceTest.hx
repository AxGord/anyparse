package unit.query;

import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.Rename;

/**
 * `Rename.rename` — scope-correct, format-preserving symbol rename.
 *
 * Each test renames one binding in the shared fixture and asserts the
 * EXACT rewritten text: only the occurrences that resolve to the
 * targeted binding change; every shadowing same-named binding (field /
 * param / loop var) is left verbatim. The output is also re-parsed by
 * the rename itself (a rewrite that fails to parse is rejected and
 * surfaces as `Err`), so an `Ok` result is guaranteed valid Haxe.
 *
 * The fixture deliberately overloads the name `count` across three
 * distinct bindings — the class field, the function parameter, and the
 * loop iterator — plus the single-binding local `total`. Renaming one
 * must touch exactly that binding's occurrences. Coordinates are the
 * positions `apq refs --decls` prints (the rename interprets the column
 * in the same 1-based convention).
 */
class RenameSliceTest extends Test {

	private static final FIXTURE: String = 'class C {\n\tvar count:Int = 0;\n\tfunction f(count:Int):Int {\n\t\tvar total = count;\n'
		+ '\t\tfor (count in 0...10) total += count;\n\t\treturn total + this.count;\n\t}\n}';

	/** A local `v` shadowed by the VALUE binder of a key-value loop — the two are separate bindings. */
	private static final KV_FIXTURE: String =
		'class C {\n\tfunction f(m:Map<String, Int>):Void {\n\t\tvar v:Int = 0;\n\t\tg(v);\n\t\tfor (k => v in m) g(k + v);\n\t}\n}';

	/**
	 * Param `count` (decl `3:13`) → `n`: only the param decl and its sole
	 * read (`var total = count`) change. The field (`var count` /
	 * `this.count`) and the loop var (`for (count …) … += count`) keep
	 * `count` — they are separate bindings that shadow / are shadowed.
	 */
	public function testRenameParamTouchesOnlyParamBinding(): Void {
		final expected: String = 'class C {\n\tvar count:Int = 0;\n\tfunction f(n:Int):Int {\n\t\tvar total = n;\n'
			+ '\t\tfor (count in 0...10) total += count;\n\t\treturn total + this.count;\n\t}\n}';
		assertRename(FIXTURE, 3, 13, 'n', expected);
	}

	/**
	 * Loop var `count` (decl `5:3`) → `j`: only the loop iterator decl and
	 * its body read (`total += count`) change. The field and the param
	 * keep `count`.
	 */
	public function testRenameLoopVarTouchesOnlyLoopBinding(): Void {
		final expected: String = 'class C {\n\tvar count:Int = 0;\n\tfunction f(count:Int):Int {\n\t\tvar total = count;\n'
			+ '\t\tfor (j in 0...10) total += j;\n\t\treturn total + this.count;\n\t}\n}';
		assertRename(FIXTURE, 5, 3, 'j', expected);
	}

	/**
	 * Local `total` (decl `4:3`) → `sum`: all three occurrences change —
	 * the decl, the compound-assign write (`total += count`), and the
	 * read (`return total + …`).
	 */
	public function testRenameSingleBindingTouchesAllOccurrences(): Void {
		final expected: String = 'class C {\n\tvar count:Int = 0;\n\tfunction f(count:Int):Int {\n\t\tvar sum = count;\n'
			+ '\t\tfor (count in 0...10) sum += count;\n\t\treturn sum + this.count;\n\t}\n}';
		assertRename(FIXTURE, 4, 3, 'sum', expected);
	}

	public function testInterpolationReadRenamesAlongToLongerName(): Void {
		// `Refs` indexes a braceless `$name` read, so the rename rewrites it in place — the
		// identifier token inside the `$name` span, never the `$`. `$$path` beside it is an
		// ESCAPED dollar (literal text `$path`), and stays verbatim.
		final src: String = 'class C {\n\tfunction f():String {\n\t\tvar path = \"a\";\n\t\tpath = \"b\" + path;\n'
			+ "\t\treturn 'x/$path and $$path';\n\t}\n}";
		final expected: String = 'class C {\n\tfunction f():String {\n\t\tvar relPath = \"a\";\n\t\trelPath = \"b\" + relPath;\n'
			+ "\t\treturn 'x/$relPath and $$path';\n\t}\n}";
		assertRename(src, 3, 7, 'relPath', expected);
	}

	public function testInterpolationReadRenamesAlongToShorterName(): Void {
		// The same splice with a SHORTER new name: the interpolation occurrence is one more
		// span in the edit list, so the running offset shift must stay right across it.
		final src: String = 'class C {\n\tfunction f():String {\n\t\tvar path = \"a\";\n\t\tpath = \"b\" + path;\n'
			+ "\t\treturn 'x/$path and $$path';\n\t}\n}";
		final expected: String =
			"class C {\n\tfunction f():String {\n\t\tvar p = \"a\";\n\t\tp = \"b\" + p;\n\t\treturn 'x/$p and $$path';\n\t}\n}";
		assertRename(src, 3, 7, 'p', expected);
	}

	public function testDoubleQuotedDollarNameNotRenamed(): Void {
		// A double-quoted literal never interpolates, so `"$path"` is plain text with no read
		// in it — the rename must leave the literal alone.
		final src: String = "class C {\n\tfunction f():String {\n\t\tvar path = \"a\";\n\t\ttrace(path);\n\t\treturn \"x/$path\";\n\t}\n}";
		final expected: String = "class C {\n\tfunction f():String {\n\t\tvar p = \"a\";\n\t\ttrace(p);\n\t\treturn \"x/$path\";\n\t}\n}";
		assertRename(src, 3, 7, 'p', expected);
	}

	public function testEscapeSpelledInterpolationReadRefused(): Void {
		// `\x24nm` decodes to `$nm`, so the projection reports a read — but the raw bytes do
		// not spell `nm` as a token, so no occurrence covers it and the splice would leave the
		// read behind. The one interpolation shape that still refuses.
		final src: String = "class C {\n\tfunction f():String {\n\t\tvar nm = \"a\";\n\t\ttrace(nm);\n\t\treturn 'v \\x24nm';\n\t}\n}";
		assertRenameErr(src, 3, 7, 'q', 'no locatable identifier token');
	}

	public function testEscapeSpelledInterpolationBlockRefused(): Void {
		// An escape-spelled `${ … }` hole is re-projected WITHOUT a parsed expression, so the
		// read of `nm` inside it is invisible to every scan — renaming would part-apply.
		final src: String = "class C {\n\tfunction f():String {\n\t\tvar nm = \"a\";\n\t\ttrace(nm);\n\t\treturn 'v \\x24{nm}';\n\t}\n}";
		assertRenameErr(src, 3, 7, 'q', 'no parsed expression');
	}

	public function testSameBlockRedeclarationRenamesTheSecondBinding(): Void {
		// Haxe allows re-declaring a name in the same block, and the second declaration takes
		// over from its own position on. `ScopeFrame` resolves that by position, so the splice
		// carries exactly the second binding's own occurrences - the FIRST declaration and the
		// read between the two keep the old name. One assertion over the whole program, so
		// neither half can be satisfied alone.
		final src: String = 'class C {\n\tfunction f(v:String):String {\n\t\tfinal path = v + "!";\n\t\ttrace(path);\n'
			+ '\t\t@:nullSafety(Off) var path = v;\n\t\treturn path;\n\t}\n}';
		final expected: String = 'class C {\n\tfunction f(v:String):String {\n\t\tfinal path = v + "!";\n\t\ttrace(path);\n'
			+ '\t\t@:nullSafety(Off) var relPath = v;\n\t\treturn relPath;\n\t}\n}';
		assertRename(src, 5, 21, 'relPath', expected);
	}

	/**
	 * A local `function g()` declared twice in one block binds each call to the body in effect
	 * at that call - the FIRST declaration owns the call between the two, the second owns the
	 * one after it. Renaming the first therefore carries exactly one call with it.
	 */
	public function testSameBlockLocalFunctionRedeclarationRenamesFirstBody(): Void {
		final src: String = 'class C {\n\tfunction f():Void {\n\t\tfunction g()\n\t\t\ttrace(1);\n\t\tg();\n'
			+ '\t\tfunction g()\n\t\t\ttrace(2);\n\t\tg();\n\t}\n}';
		final expected: String = 'class C {\n\tfunction f():Void {\n\t\tfunction h()\n\t\t\ttrace(1);\n\t\th();\n'
			+ '\t\tfunction g()\n\t\t\ttrace(2);\n\t\tg();\n\t}\n}';
		assertRename(src, 3, 3, 'h', expected);
	}

	/** The `inline function` local form of that redeclaration splits the same way. */
	public function testSameBlockInlineFunctionRedeclarationRenamesFirstBody(): Void {
		final src: String = 'class C {\n\tfunction f():Void {\n\t\tinline function g()\n\t\t\ttrace(1);\n\t\tg();\n'
			+ '\t\tinline function g()\n\t\t\ttrace(2);\n\t\tg();\n\t}\n}';
		final expected: String = 'class C {\n\tfunction f():Void {\n\t\tinline function h()\n\t\t\ttrace(1);\n\t\th();\n'
			+ '\t\tinline function g()\n\t\t\ttrace(2);\n\t\tg();\n\t}\n}';
		assertRename(src, 3, 3, 'h', expected);
	}

	/**
	 * A local function redeclared in a NESTED block is ordinary shadowing — the compiler makes
	 * it a distinct binding and the index resolves it — so the rename proceeds. Asserted on the
	 * whole program, which carries both halves: the outer declaration and BOTH its calls become
	 * `h`, while the nested `function g` and its call stay put.
	 */
	public function testNestedBlockLocalFunctionShadowStillRenames(): Void {
		final src: String = 'class C {\n\tfunction f():Void {\n\t\tfunction g()\n\t\t\ttrace(1);\n\t\tg();\n\t\t{\n'
			+ '\t\t\tfunction g()\n\t\t\t\ttrace(2);\n\t\t\tg();\n\t\t}\n\t\tg();\n\t}\n}';
		final expected: String = 'class C {\n\tfunction f():Void {\n\t\tfunction h()\n\t\t\ttrace(1);\n\t\th();\n\t\t{\n'
			+ '\t\t\tfunction g()\n\t\t\t\ttrace(2);\n\t\t\tg();\n\t\t}\n\t\th();\n\t}\n}';
		assertRename(src, 3, 3, 'h', expected);
	}

	/**
	 * Two sibling `for` loops binding the same iterator declare `i` twice under ONE parent, but
	 * each binds into the loop it opens — a self-scoped binder the net must not count, or every
	 * such rename would refuse. The first loop's binder and its use become `j`; the second
	 * loop's `i` is untouched.
	 */
	public function testSiblingLoopBindersStillRename(): Void {
		final src: String = 'class C {\n\tfunction f():Void {\n\t\tvar s = 0;\n\t\tfor (i in 0...3)\n\t\t\ts += i;\n'
			+ '\t\tfor (i in 0...2)\n\t\t\ts += i;\n\t\ttrace(s);\n\t}\n}';
		final expected: String = 'class C {\n\tfunction f():Void {\n\t\tvar s = 0;\n\t\tfor (j in 0...3)\n\t\t\ts += j;\n'
			+ '\t\tfor (i in 0...2)\n\t\t\ts += i;\n\t\ttrace(s);\n\t}\n}';
		assertRename(src, 4, 8, 'j', expected);
	}

	public function testSiblingFunctionInterpReadDoesNotRefuse(): Void {
		// A `$name` read in ANOTHER function is a different binding — the net is
		// scoped to the enclosing function and must not refuse this rename.
		final src: String = "class C {\n\tfunction g():String {\n\t\tvar y = 'a';\n\t\treturn 'y/$y';\n\t}\n\tfunction h():Int {\n"
			+ '\t\tvar y = 2;\n\t\treturn y;\n\t}\n}';
		final expected: String = "class C {\n\tfunction g():String {\n\t\tvar y = 'a';\n\t\treturn 'y/$y';\n\t}\n\tfunction h():Int {\n"
			+ '\t\tvar z = 2;\n\t\treturn z;\n\t}\n}';
		assertRename(src, 7, 7, 'z', expected);
	}

	public function testSiblingFunctionSameNameDeclDoesNotRefuse(): Void {
		// One declaration per block, in two different functions — no redeclaration.
		final src: String = 'class C {\n\tfunction g():Int {\n\t\tvar y = 1;\n\t\treturn y;\n\t}\n\tfunction h():Int {\n\t\tvar y = 2;\n'
			+ '\t\treturn y;\n\t}\n}';
		final expected: String = 'class C {\n\tfunction g():Int {\n\t\tvar y = 1;\n\t\treturn y;\n\t}\n\tfunction h():Int {\n'
			+ '\t\tvar z = 2;\n\t\treturn z;\n\t}\n}';
		assertRename(src, 7, 7, 'z', expected);
	}

	/**
	 * Field `count` (decl `2:2`) → `n`: the field decl and the explicit
	 * `this.count` read change. The shadowing param `count` and loop var
	 * `count` stay — they are separate bindings, and the bare `count`
	 * reads inside `f` resolve to those locals, not the field.
	 */
	public function testRenameFieldTouchesDeclAndThisAccess(): Void {
		final expected: String = 'class C {\n\tvar n:Int = 0;\n\tfunction f(count:Int):Int {\n\t\tvar total = count;\n'
			+ '\t\tfor (count in 0...10) total += count;\n\t\treturn total + this.n;\n\t}\n}';
		assertRename(FIXTURE, 2, 2, 'n', expected);
	}

	/**
	 * A position on whitespace (the indent before `var count`) is not on a
	 * renameable identifier: the rename returns `Err` and the source is
	 * never produced as output.
	 */
	public function testPositionOnWhitespaceIsError(): Void {
		// Line 2 column 1 maps to the leading tab.
		final result: RenameResult = renameOf(FIXTURE, 2, 1, 'n');
		switch result {
			case Ok(text):
				Assert.fail('expected Err on whitespace position, got Ok:\n$text');
			case Err(message):
				Assert.isTrue(message.indexOf('not on a renameable identifier') >= 0, message);
		}
	}

	/**
	 * A position on a delimiter (the opening brace of the class body) is
	 * likewise not renameable.
	 */
	public function testPositionOnDelimiterIsError(): Void {
		// Line 1: `class C {` — the `{` sits past the class name.
		final result: RenameResult = renameOf(FIXTURE, 1, 9, 'n');
		switch result {
			case Ok(text):
				Assert.fail('expected Err on delimiter position, got Ok:\n$text');
			case Err(message):
				Assert.isTrue(message.indexOf('not on a renameable identifier') >= 0, message);
		}
	}

	/** An invalid new name is rejected without touching the source. */
	public function testInvalidNewNameIsError(): Void {
		final result: RenameResult = renameOf(FIXTURE, 3, 13, '1bad');
		switch result {
			case Ok(text):
				Assert.fail('expected Err on invalid new name, got Ok:\n$text');
			case Err(message):
				Assert.isTrue(message.indexOf('is not a valid identifier') >= 0, message);
		}
	}

	/**
	 * Rename a `final` METHOD (`FinalModifiedMember`) → `ren`: the decl, the
	 * bare `d(...)` call, and the `this.d(...)` access all change. The query
	 * projection surfaces the method name off the inner
	 * `HxFinalModifierMember.fn`, and `FinalModifiedMember` is a
	 * `FIELD_MEMBER_KINDS` member, so the `this.<name>` augmentation fires
	 * exactly like a plain `FnMember`.
	 */
	public function testRenameFinalMethod(): Void {
		final source: String =
			'class C {\n\tfinal function d(a:Int):Void {}\n\tfunction caller():Void {\n\t\td(1);\n\t\tthis.d(2);\n\t}\n}';
		final expected: String =
			'class C {\n\tfinal function ren(a:Int):Void {}\n\tfunction caller():Void {\n\t\tren(1);\n\t\tthis.ren(2);\n\t}\n}';
		// Line 2 col 2 — the `final` method decl, as `apq refs --decls` prints.
		assertRename(source, 2, 2, 'ren', expected);
	}

	/**
	 * Field in a FINAL class, referenced BARE (no `this.`): renaming the field
	 * must touch the decl AND every bare write/read. Regression for `final class`
	 * projecting as `ClassForm`, which was absent from `scopeKinds` so bare field
	 * references stayed unbound and the rename silently dropped them (the real
	 * `KindEquivalence.canonOf` build break the field-rename autofix surfaced).
	 */
	public function testRenameFieldInFinalClassTouchesBareRefs(): Void {
		final source: String = 'final class C {\n\tfinal v:Int;\n\tpublic function new() {\n\t\tv = 1;\n\t}\n\tpublic function g():Int {\n'
			+ '\t\treturn v;\n\t}\n}';
		final expected: String = 'final class C {\n\tfinal _v:Int;\n\tpublic function new() {\n\t\t_v = 1;\n\t}\n'
			+ '\tpublic function g():Int {\n\t\treturn _v;\n\t}\n}';
		// Line 2 col 2 — the `final v` field decl, as `apq refs --decls` prints.
		assertRename(source, 2, 2, '_v', expected);
	}

	/**
	 * Field -> the name of a ctor PARAM in a scope that reads the field: the
	 * rewrite would produce `x = x;` — legal Haxe (a param self-assignment), so
	 * neither the re-parse nor a typecheck catches it and the field silently stays
	 * unassigned. Must be refused.
	 */
	public function testRenameRefusedWhenParamCapturesFieldOccurrence(): Void {
		final source: String = 'class C {\n\tvar m_x:Int;\n\tfunction new(x:Int) {\n\t\tm_x = x;\n\t}\n}';
		assertRenameErr(source, 2, 2, 'x', 'capture');
	}

	/**
	 * The inverse direction — PARAM -> the name of a field it was disambiguating
	 * (the trailing-underscore idiom): `v = v_` becomes `v = v`, and the field
	 * write silently becomes a param self-assignment. Must be refused.
	 */
	public function testRenameRefusedWhenFieldWriteIsCapturedByParam(): Void {
		final source: String = 'class C {\n\tvar v:Int;\n\tfunction new(v_:Int) {\n\t\tv = v_;\n\t}\n}';
		assertRenameErr(source, 3, 15, 'v', 'capture');
	}

	/**
	 * Field -> the name of a LOCAL declared in a method that reads the field: the
	 * field read is captured by the local, so the rewrite compiles and reads the
	 * wrong value. Must be refused.
	 */
	public function testRenameRefusedWhenLocalCapturesFieldRead(): Void {
		final source: String = 'class C {\n\tvar f:Int;\n\tfunction g():Int {\n\t\tvar t:Int = 1;\n\t\treturn f + t;\n\t}\n}';
		assertRenameErr(source, 2, 2, 't', 'capture');
	}

	/**
	 * The guard must not over-refuse: a same-named binding in a scope that never
	 * touches the renamed one cannot capture anything. `h`'s local `a` is
	 * unrelated to the field, so the rename proceeds — this is what a whole-file
	 * textual scan for the new name would wrongly block.
	 */
	public function testRenameAllowedWhenSameNamedLocalLivesInAnotherScope(): Void {
		final source: String = 'class C {\n\tvar m_a:Int;\n\tfunction g():Int {\n\t\treturn m_a;\n\t}\n'
			+ '\tfunction h():Int {\n\t\tvar a:Int = 1;\n\t\treturn a;\n\t}\n}';
		final expected: String = 'class C {\n\tvar a:Int;\n\tfunction g():Int {\n\t\treturn a;\n\t}\n'
			+ '\tfunction h():Int {\n\t\tvar a:Int = 1;\n\t\treturn a;\n\t}\n}';
		assertRename(source, 2, 2, 'a', expected);
	}

	/**
	 * `--qualify-shadowed` on the param idiom: the field takes its ctor param's
	 * name and the assignment becomes `this.x = x` - the form a human writes when
	 * the param and the member are the same concept.
	 */
	public function testQualifyShadowedRepairsParamCapture(): Void {
		final source: String = 'class C {\n\tvar m_x:Int;\n\tfunction new(x:Int) {\n\t\tm_x = x;\n\t}\n}';
		final expected: String = 'class C {\n\tvar x:Int;\n\tfunction new(x:Int) {\n\t\tthis.x = x;\n\t}\n}';
		assertQualified(source, 2, 2, 'x', expected);
	}

	/**
	 * The flag does NOT rescue a capture by a LOCAL: `return this.t + t` would be
	 * correct but confusing, so a local capture stays a refusal even with the flag.
	 */
	public function testQualifyShadowedStillRefusesLocalCapture(): Void {
		final source: String = 'class C {\n\tvar f:Int;\n\tfunction g():Int {\n\t\tvar t:Int = 1;\n\t\treturn f + t;\n\t}\n}';
		switch renameQualified(source, 2, 2, 't') {
			case Ok(text):
				Assert.fail('expected Err, got Ok:\n$text');
			case Err(message):
				Assert.isTrue(message.indexOf('capture') >= 0, 'message lacks "capture": $message');
		}
	}

	/**
	 * A STATIC function cannot say `this.`, so the flag must refuse there rather
	 * than emit code that parses and fails to typecheck.
	 */
	public function testQualifyShadowedRefusesInStaticFunction(): Void {
		final source: String = 'class C {\n\n\tstatic var m_x:Int;\n\n\tstatic function set(x:Int):Void {\n\t\tm_x = x;\n\t}\n\n}';
		switch renameQualified(source, 3, 9, 'x') {
			case Ok(text):
				Assert.fail('expected Err, got Ok:\n$text');
			case Err(message):
				Assert.isTrue(message.indexOf('capture') >= 0, 'message lacks "capture": $message');
		}
	}

	/**
	 * The regression this slice closes, on the rename side. In `for (k => v in m)` the loop
	 * node named only the KEY, so the body's `v` resolved OUTWARD to the enclosing local —
	 * and renaming that local rewrote the loop body's read while leaving the binder alone,
	 * producing `for (k => v in m) g(k + w)`: valid-looking, unparseable-by-meaning, silent.
	 */
	public function testRenameOuterLocalLeavesKeyValueBinderVerbatim(): Void {
		final expected: String =
			'class C {\n\tfunction f(m:Map<String, Int>):Void {\n\t\tvar w:Int = 0;\n\t\tg(w);\n\t\tfor (k => v in m) g(k + v);\n\t}\n}';
		assertRename(KV_FIXTURE, 3, 3, 'w', expected);
	}

	/** The value binder is addressable in its own right: renaming it rewrites the binder and its body reads only. */
	public function testRenameKeyValueBinderTouchesOnlyItsBinding(): Void {
		final expected: String =
			'class C {\n\tfunction f(m:Map<String, Int>):Void {\n\t\tvar v:Int = 0;\n\t\tg(v);\n\t\tfor (k => w in m) g(k + w);\n\t}\n}';
		assertRename(KV_FIXTURE, 5, 13, 'w', expected);
	}

	/**
	 * In a Haxe `abstract`, `this` IS the underlying value, so `this.<member>` looks the name up
	 * on THAT type and never reaches the abstract's own members. The qualification repair must
	 * refuse there even though the shape is otherwise the param idiom - the emitted
	 * `this.run()` fails to compile with `Int has no field run` (verified).
	 */
	public function testQualifyShadowedRefusesInAbstract(): Void {
		final source: String =
			'abstract A(Int) {\n\tfunction m_run():Int return this + 1;\n\tpublic function f(run:Int):Int return m_run() + run;\n}';
		switch renameQualified(source, 2, 11, 'run') {
			case Ok(text):
				Assert.fail('expected Err, got Ok:\n$text');
			case Err(message):
				Assert.isTrue(message.indexOf('capture') >= 0, 'message lacks "capture": $message');
		}
	}

	/**
	 * A STATIC binding is not a field of `this`, whatever the capture site is. The static gate
	 * asked only whether the function CONTAINING the capture is static, so a static member
	 * captured by a param of a NON-static method was qualified to `this.run()` - which fails to
	 * compile with `Cannot access static field run from a class instance` (verified).
	 */
	public function testQualifyShadowedRefusesStaticBindingInInstanceFunction(): Void {
		final source: String =
			'class C {\n\tstatic function m_run():Int return 1;\n\tpublic function f(run:Int):Int {\n\t\treturn m_run() + run;\n\t}\n}';
		switch renameQualified(source, 2, 18, 'run') {
			case Ok(text):
				Assert.fail('expected Err, got Ok:\n$text');
			case Err(message):
				Assert.isTrue(message.indexOf('capture') >= 0, 'message lacks "capture": $message');
		}
	}

	/**
	 * The MIRROR of the param idiom: renaming a LOCAL onto a name the enclosing type's own
	 * INSTANCE member holds captures that member's bare reads. Qualifying them through `this.`
	 * keeps them bound to the member, so the rename proceeds instead of being refused.
	 */
	public function testQualifyShadowedRepairsOwnMemberCapture(): Void {
		final source: String =
			'class C {\n\tvar width:Int = 0;\n\tfunction f():Void {\n\t\tfinal wIDTH:Int = 1;\n\t\ttrace(width + wIDTH);\n\t}\n}';
		final expected: String =
			'class C {\n\tvar width:Int = 0;\n\tfunction f():Void {\n\t\tfinal width:Int = 1;\n\t\ttrace(this.width + width);\n\t}\n}';
		assertQualified(source, 4, 9, 'width', expected);
	}

	/**
	 * A captured STATIC member cannot be named through `this.`, so the local rename stays refused.
	 * The enclosing type's OWN declaration decides the staticness question, ahead of any inherited
	 * member of the same name.
	 */
	public function testQualifyShadowedRefusesCapturedStaticMember(): Void {
		final source: String =
			'class C {\n\tstatic var width:Int = 0;\n\tfunction f():Void {\n\t\tfinal wIDTH:Int = 1;\n\t\ttrace(width + wIDTH);\n\t}\n}';
		assertQualifyRefused(source, 4, 9, 'width');
	}

	/**
	 * Inside a Haxe `abstract` `this` IS the underlying value, so `this.width` would look the name
	 * up on `Int`. The captured-member arm must refuse there exactly as the member-rename arm does.
	 */
	public function testQualifyShadowedRefusesCapturedAbstractMember(): Void {
		final source: String = 'abstract A(Int) {\n\tfunction width():Int return this + 1;\n'
			+ '\tpublic function f():Int {\n\t\tfinal wIDTH:Int = 1;\n\t\treturn width() + wIDTH;\n\t}\n}';
		assertQualifyRefused(source, 4, 9, 'width');
	}

	/**
	 * The captured name resolves to nothing this file declares: an INHERITED member needs the
	 * project resolution index, which the in-file op does not carry, so the rename is refused
	 * rather than qualified on a guess.
	 */
	public function testQualifyShadowedRefusesUnprovableInheritedMember(): Void {
		final source: String = 'class C extends B {\n\tfunction f():Void {\n\t\tfinal wIDTH:Int = 1;\n\t\ttrace(width + wIDTH);\n\t}\n}';
		assertQualifyRefused(source, 3, 9, 'width');
	}

	/**
	 * A member of the target name that a PARAMETER already shadows was never what the captured
	 * occurrence read - qualifying it would rebind a param read to the field, which compiles and
	 * means something else. Existence of the member is not the proof; the absence of a shadowing
	 * binding is.
	 */
	public function testQualifyShadowedRefusesMemberShadowedByParam(): Void {
		final source: String =
			'class C {\n\tvar width:Int = 7;\n\tfunction f(width:Int):Void {\n\t\tfinal wIDTH:Int = 1;\n\t\ttrace(width + wIDTH);\n\t}\n}';
		assertQualifyRefused(source, 4, 9, 'width');
	}

	/**
	 * The captured-member repair under a NON-ZERO rename delta: the qualified rewrite's offsets are
	 * the rename's own length change accumulated per preceding occurrence PLUS one prefix per
	 * insertion, and a fixture whose old and new names happen to be the same length proves neither.
	 */
	public function testQualifyShadowedRepairsCaptureUnderNonZeroDelta(): Void {
		final source: String =
			'class C {\n\tvar width:Int = 0;\n\tfunction f():Void {\n\t\tfinal w:Int = 1;\n\t\ttrace(width + w);\n\t}\n}';
		final expected: String =
			'class C {\n\tvar width:Int = 0;\n\tfunction f():Void {\n\t\tfinal width:Int = 1;\n\t\ttrace(this.width + width);\n\t}\n}';
		assertQualified(source, 4, 9, 'width', expected);
	}

	/**
	 * An escape can also extend a `$name` run the PARSER already cut short: `'$n\x6d'` is a
	 * read of `nm`, not of `n`. Renaming `n` must therefore leave the literal alone — the
	 * projection re-reads the decoded text, so the tree names the read `nm`.
	 */
	public function testEscapeExtendedInterpolationNameBindsToTheLongerName(): Void {
		final src: String =
			'class C {\n\tfunction f():String {\n\t\tvar n = "N";\n\t\tvar nm = "NM";\n\t\treturn \'v $$n\\x6d\' + nm;\n\t}\n}';
		final expected: String =
			'class C {\n\tfunction f():String {\n\t\tvar q = "N";\n\t\tvar nm = "NM";\n\t\treturn \'v $$n\\x6d\' + nm;\n\t}\n}';
		assertRename(src, 3, 7, 'q', expected);
	}

	/** The same literal blocks a rename of the name it REALLY reads: its token is not in the raw bytes. */
	public function testEscapeExtendedInterpolationRefusesTheNameItReads(): Void {
		final src: String =
			'class C {\n\tfunction f():String {\n\t\tvar n = "N";\n\t\tvar nm = "NM";\n\t\treturn \'v $$n\\x6d\' + nm;\n\t}\n}';
		assertRenameErr(src, 4, 7, 'q', 'no locatable identifier token');
	}

	/**
	 * A `$count` read bound to a SHADOWING inner binding is none of the outer rename's
	 * business. Matching interpolation reads by NAME refused this; matching them by their
	 * resolved binding does not.
	 */
	public function testInterpolationReadOfShadowingBindingDoesNotRefuse(): Void {
		final src: String = 'class C {\n\tfunction f():String {\n\t\tvar count = 1;\n\t\tvar g = function():String {\n'
			+ '\t\t\tvar count = 2;\n\t\t\treturn \'v $$count\';\n\t\t};\n\t\treturn g() + count;\n\t}\n}';
		final expected: String = 'class C {\n\tfunction f():String {\n\t\tvar total = 1;\n\t\tvar g = function():String {\n'
			+ '\t\t\tvar count = 2;\n\t\t\treturn \'v $$count\';\n\t\t};\n\t\treturn g() + total;\n\t}\n}';
		assertRename(src, 3, 7, 'total', expected);
	}

	/**
	 * A read of `v` inside a nested local `function k` binds to the OUTER `v`, which `f`
	 * declares twice - and the read sits BEFORE the second declaration, so it belongs to the
	 * first. The splice carries the first declaration, the read between the two and the nested
	 * read; the trailing `trace(v)` belongs to `var v = 9` and stays. That trailing read is the
	 * discriminator: an engine that resolved it to the first declaration would rewrite it here.
	 */
	public function testNestedLocalFunctionReadOfRedeclaredOuterLocalRenamesFirstBinding(): Void {
		final src: String = 'class C {\n\tfunction f():Void {\n\t\tvar v = 1;\n\t\ttrace(v);\n\t\tfunction k()\n\t\t\ttrace(v);\n'
			+ '\t\tk();\n\t\tvar v = 9;\n\t\ttrace(v);\n\t}\n}';
		final expected: String = 'class C {\n\tfunction f():Void {\n\t\tvar w = 1;\n\t\ttrace(w);\n\t\tfunction k()\n\t\t\ttrace(w);\n'
			+ '\t\tk();\n\t\tvar v = 9;\n\t\ttrace(v);\n\t}\n}';
		assertRename(src, 6, 10, 'w', expected);
	}

	/**
	 * The same nesting with NO redeclaration renames from the nested cursor. Asserted on the
	 * whole program, which carries both halves: the outer `var w = 1` the cursor never sat on,
	 * and the nested `trace(w)` it did.
	 */
	public function testNestedLocalFunctionReadStillRenamesWithoutRedeclaration(): Void {
		final src: String = 'class C {\n\tfunction f():Void {\n\t\tvar v = 1;\n\t\ttrace(v);\n\t\tfunction k()\n\t\t\ttrace(v);\n'
			+ '\t\tk();\n\t\ttrace(v);\n\t}\n}';
		final expected: String = 'class C {\n\tfunction f():Void {\n\t\tvar w = 1;\n\t\ttrace(w);\n\t\tfunction k()\n\t\t\ttrace(w);\n'
			+ '\t\tk();\n\t\ttrace(w);\n\t}\n}';
		assertRename(src, 6, 10, 'w', expected);
	}

	/**
	 * The nested function's OWN local shadows the duplicated outer name. That binding is owned by
	 * `k`, which declares it once, so the rename proceeds and touches only `k`'s two occurrences.
	 * Asserted on the whole program: `var w = 5` inside `k` next to both surviving outer `var v`.
	 */
	public function testNestedFunctionOwnLocalRenamesDespiteOuterRedeclaration(): Void {
		final src: String = 'class C {\n\tfunction f():Void {\n\t\tvar v = 1;\n\t\ttrace(v);\n\t\tfunction k() {\n\t\t\tvar v = 5;\n'
			+ '\t\t\ttrace(v);\n\t\t}\n\t\tk();\n\t\tvar v = 9;\n\t\ttrace(v);\n\t}\n}';
		final expected: String = 'class C {\n\tfunction f():Void {\n\t\tvar v = 1;\n\t\ttrace(v);\n\t\tfunction k() {\n\t\t\tvar w = 5;\n'
			+ '\t\t\ttrace(w);\n\t\t}\n\t\tk();\n\t\tvar v = 9;\n\t\ttrace(v);\n\t}\n}';
		assertRename(src, 6, 4, 'w', expected);
	}

	/**
	 * The re-declaration shape that stays REFUSED: the name is declared on two mutually exclusive
	 * conditional-compilation arms. Only one arm exists in any one build, and the `return v` past
	 * the `#end` resolves to exactly one of them - so renaming either arm rewrites the reference
	 * for that configuration and leaves the other reading the old name. Renaming EITHER
	 * arm of this shape makes the file stop compiling under one of `--interp` / `-js`.
	 */
	public function testExclusiveCondArmRedeclarationRefused(): Void {
		final src: String = 'class C {\n\tfunction f():Int {\n\t\t#if js\n\t\tvar v = 1;\n\t\ttrace(v);\n\t\t#else\n'
			+ '\t\tvar v = 2;\n\t\ttrace(v);\n\t\t#end\n\t\treturn v;\n\t}\n}';
		assertRenameErr(src, 4, 3, 'w', 'the declaration at 7:3 sits on a conditional-compilation arm');
		assertRenameErr(src, 7, 3, 'w', 'the declaration at 7:3 sits on a conditional-compilation arm');
	}

	/**
	 * The SECOND refusing shape, and the one a two-arm-only guard silently lets through: the name
	 * on ONE arm plus a sibling declaration BEFORE the region. In the configuration the arm is
	 * compiled out of, `return v` falls through to the sibling; in the other it belongs to the arm.
	 * Against a guard that only compared arms with each other, renaming either declaration
	 * wrote a file that `--interp` rejected with `Unknown identifier : v` while `-js` still
	 * compiled, so a single-configuration check could not see it.
	 */
	public function testCondArmPlusPrecedingSiblingRefused(): Void {
		final src: String = 'class C {\n\tfunction f():Int {\n\t\tvar v = 1;\n\t\t#if js\n\t\tvar v = 2;\n\t\t#end\n\t\treturn v;\n\t}\n}';
		assertRenameErr(src, 3, 3, 'w', 'the declaration at 5:3 sits on a conditional-compilation arm');
		assertRenameErr(src, 5, 3, 'w', 'the declaration at 5:3 sits on a conditional-compilation arm');
	}

	/**
	 * A declaration nested one region deeper is the same ambiguity, and the arm scan has to recurse
	 * to see it: the inner arm holds TWO statements, so the single-child descent that reaches a
	 * lone-statement region does not apply. Without the recursion both this and the
	 * pre-change engine wrote a file neither `--interp` nor `-js` compiled.
	 */
	public function testNestedCondArmDeclarationRefused(): Void {
		final src: String = 'class C {\n\tfunction f():Int {\n\t\tvar v = 0;\n\t\t#if js\n\t\t#if cpp\n\t\tvar v = 2;\n'
			+ '\t\ttrace(v);\n\t\t#end\n\t\t#end\n\t\treturn v;\n\t}\n}';
		assertRenameErr(src, 3, 3, 'w', 'the declaration at 6:3 sits on a conditional-compilation arm');
		assertRenameErr(src, 6, 3, 'w', 'the declaration at 6:3 sits on a conditional-compilation arm');
	}

	/**
	 * A sibling declaration AFTER the region is NOT this shape and renames: it is in effect in every
	 * configuration from its own position on, so every reference past it means the same declaration
	 * and the arm's own reads stay inside the arm. Asserted on the whole program - the arm keeps the
	 * old name while the declaration below it and its read take the new one.
	 */
	public function testCondArmPlusFollowingSiblingRenames(): Void {
		final src: String = 'class C {\n\tfunction f():Int {\n\t\t#if js\n\t\tvar v = 1;\n\t\t#end\n\t\tvar v = 2;\n\t\treturn v;\n\t}\n}';
		final expected: String =
			'class C {\n\tfunction f():Int {\n\t\t#if js\n\t\tvar v = 1;\n\t\t#end\n\t\tvar w = 2;\n\t\treturn w;\n\t}\n}';
		assertRename(src, 6, 3, 'w', expected);
		// The ARM'S OWN declaration renames too, and this is the direction that pins the guard's
		// polarity: the region SETS "in effect" and must not then fire on itself. Inverting the
		// `if (inEffect)` test leaves the assertion above passing and fails this one.
		final armRenamed: String =
			'class C {\n\tfunction f():Int {\n\t\t#if js\n\t\tvar w = 1;\n\t\t#end\n\t\tvar v = 2;\n\t\treturn v;\n\t}\n}';
		assertRename(src, 4, 3, 'w', armRenamed);
	}

	/**
	 * The corruption a missing scope frame produced, in the op that shows it: with `NamedFnExpr`
	 * opening no frame, the literal's parameter and an outer local of the same name were ONE
	 * binding, so renaming the outer local left its own read behind and renaming the parameter
	 * rewrote the outer read — each silently, each an `Ok`. Both directions are asserted on the
	 * whole program, and the anonymous spelling beside them is the control that was always right.
	 */
	public function testNamedFunctionLiteralParameterRenamesApartFromAnOuterLocal(): Void {
		final src: String = 'class C {\n\tfunction f():Int {\n\t\tvar q:Int = 1;\n\t\tvar g = function nn(q:Int):Int { return q + 1; };\n'
			+ '\t\treturn q + g(2);\n\t}\n}';
		assertRename(
			src, 3, 3, 'qq',
			'class C {\n\tfunction f():Int {\n\t\tvar qq:Int = 1;\n\t\tvar g = function nn(q:Int):Int { return q + 1; };\n'
			+ '\t\treturn qq + g(2);\n\t}\n}'
		);
		assertRename(
			src, 4, 23, 'pp',
			'class C {\n\tfunction f():Int {\n\t\tvar q:Int = 1;\n\t\tvar g = function nn(pp:Int):Int { return pp + 1; };\n'
			+ '\t\treturn q + g(2);\n\t}\n}'
		);
	}

	/**
	 * The literal's NAME is its own binding too, so renaming an outer local of that name must leave
	 * the literal's self-recursive call alone. Before the decl-host entry the call bound to the outer
	 * local and was rewritten with it — the resulting program called a non-function.
	 */
	public function testRenamingAnOuterLocalLeavesTheLiteralsRecursiveCallAlone(): Void {
		final src: String = 'class C {\n\tfunction f():Int {\n\t\tvar nn:Int = 1;\n'
			+ '\t\tvar g = function nn(x:Int):Int { return x <= 0 ? 0 : nn(x - 1); };\n\t\treturn nn + g(2);\n\t}\n}';
		assertRename(
			src, 3, 3, 'mm',
			'class C {\n\tfunction f():Int {\n\t\tvar mm:Int = 1;\n'
			+ '\t\tvar g = function nn(x:Int):Int { return x <= 0 ? 0 : nn(x - 1); };\n\t\treturn nn + g(2);\n\t}\n}'
		);
	}

	/**
	 * The capture guard must answer the SAME for both function-literal spellings, in both
	 * directions — renaming an outer local to a name the literal's parameter holds, and the
	 * converse. It already did before the frame existed, by accident; pinning the four cells
	 * together is what stops the two spellings from diverging the next time this seam moves.
	 */
	public function testCaptureRefusalDoesNotDependOnTheLiteralSpelling(): Void {
		final named: String = 'class C {\n\tfunction f():Int {\n\t\tvar q:Int = 1;\n\t\tvar g = function nn(p:Int):Int { return p + q; };\n'
			+ '\t\treturn q + g(3);\n\t}\n}';
		final anon: String = 'class C {\n\tfunction f():Int {\n\t\tvar q:Int = 1;\n\t\tvar g = function(p:Int):Int { return p + q; };\n'
			+ '\t\treturn q + g(3);\n\t}\n}';
		assertRenameErr(named, 3, 3, 'p', 'is captured by a binding that shadows it');
		assertRenameErr(anon, 3, 3, 'p', 'is captured by a binding that shadows it');
		assertRenameErr(named, 4, 23, 'q', 'is also captured by the rename');
		assertRenameErr(anon, 4, 20, 'q', 'is also captured by the rename');
	}

	/** An `#elseif` ladder is three arms, and the name on any two of them refuses the same way. */
	public function testCondElseIfArmRedeclarationRefused(): Void {
		final src: String = 'class C {\n\tfunction f():Int {\n\t\t#if js\n\t\tvar v = 1;\n\t\t#elseif cpp\n\t\tvar v = 2;\n'
			+ '\t\t#else\n\t\tvar v = 3;\n\t\t#end\n\t\treturn v;\n\t}\n}';
		assertRenameErr(src, 4, 3, 'w', 'the declaration at 6:3 sits on a conditional-compilation arm');
	}

	/**
	 * The SAME arm declaring the name twice is a sequential re-declaration, not an exclusive
	 * one, and renames like any other: the branch splitter puts both declarations in one run,
	 * so only a name spread across two runs refuses. Asserted on the whole program - the
	 * second declaration and its read keep the old name.
	 */
	public function testSameCondArmRedeclarationRenames(): Void {
		final src: String =
			'class C {\n\tfunction f():Void {\n\t\t#if js\n\t\tvar v = 1;\n\t\ttrace(v);\n\t\tvar v = 2;\n\t\ttrace(v);\n\t\t#end\n\t}\n}';
		final expected: String =
			'class C {\n\tfunction f():Void {\n\t\t#if js\n\t\tvar w = 1;\n\t\ttrace(w);\n\t\tvar v = 2;\n\t\ttrace(v);\n\t\t#end\n\t}\n}';
		assertRename(src, 4, 3, 'w', expected);
	}

	/** A LAMBDA body reads the outer binding the same way a named local function does. */
	public function testLambdaReadOfRedeclaredOuterLocalRenamesFirstBinding(): Void {
		final src: String = 'class C {\n\tfunction f():Void {\n\t\tvar v = 1;\n\t\ttrace(v);\n\t\tvar g = () -> trace(v);\n'
			+ '\t\tg();\n\t\tvar v = 9;\n\t\ttrace(v);\n\t}\n}';
		final expected: String = 'class C {\n\tfunction f():Void {\n\t\tvar w = 1;\n\t\ttrace(w);\n\t\tvar g = () -> trace(w);\n'
			+ '\t\tg();\n\t\tvar v = 9;\n\t\ttrace(v);\n\t}\n}';
		assertRename(src, 5, 23, 'w', expected);
	}

	/**
	 * A binding no function owns - a FIELD - keeps the cursor's own function as the sweep scope.
	 * A local `b` declared twice in ANOTHER method shadows the field and binds only to itself, so
	 * it says nothing about the field's occurrences; sweeping the whole module for it would refuse
	 * this rename for nothing. Asserted on the whole program: the field and its read become `q`
	 * while both `var b` in `g` stay.
	 */
	public function testFieldReadRenameIgnoresLocalRedeclarationElsewhere(): Void {
		final src: String = 'class C {\n\tvar b:Int = 3;\n\tfunction f():Void {\n\t\ttrace(b);\n\t\tg();\n\t}\n'
			+ '\tfunction g():Void {\n\t\tvar b = 1;\n\t\ttrace(b);\n\t\tvar b = 2;\n\t\ttrace(b);\n\t}\n}';
		final expected: String = 'class C {\n\tvar q:Int = 3;\n\tfunction f():Void {\n\t\ttrace(q);\n\t\tg();\n\t}\n'
			+ '\tfunction g():Void {\n\t\tvar b = 1;\n\t\ttrace(b);\n\t\tvar b = 2;\n\t\ttrace(b);\n\t}\n}';
		assertRename(src, 4, 9, 'q', expected);
	}

	/**
	 * A `#if … #end` region in EXPRESSION position whose fragment ends on a DANGLING infix
	 * operator - the eight-site census shape. It used to be swallowed as a RAW byte span
	 * (`CondSpliceExpr`) whose interior projected no nodes at all, so `Refs` never saw the
	 * `tag` read inside it and the rename REFUSED, naming the region, rather than rewriting
	 * two of three occurrences and miscompiling the build that defines the condition.
	 *
	 * The fragment is a run of `(atom, operator)` terms, so it is modelled now
	 * (`CondSpliceOpExpr`) and all three occurrences move - including the one inside the guard.
	 */
	public function testExpressionSpliceOccurrenceRenames(): Void {
		final src: String = 'class B {\n\tstatic function f():String {\n\t\tvar tag:String = "a";\n'
			+ "\t\treturn 'x' + #if flash tag + #end 'y' + tag;\n\t}\n}";
		final expected: String = 'class B {\n\tstatic function f():String {\n\t\tvar label:String = "a";\n'
			+ "\t\treturn 'x' + #if flash label + #end 'y' + label;\n\t}\n}";
		assertRename(src, 3, 7, 'label', expected);
	}

	/**
	 * A binding whose name the region's own CONDITION spells renames, and the condition is left
	 * standing - the refutation of the refusal this fixture used to assert.
	 *
	 * It read: "the operands are children now; the `#if <cond>` head is not, so a binding whose
	 * name is spelled by the CONDITION is still refused". True of the code and false about the
	 * world. A condition names BUILD FLAGS; no grammar with conditional compilation resolves one
	 * against a binding, so no rename of a binding can ever owe it an edit. The refusal was
	 * fail-CLOSED, and so invisible: it declined correct work and reported a real-looking reason.
	 * The directive keywords were already exempt - `SourceText.mentionsIdent` skips an identifier
	 * directly preceded by `#`, which is what `testDirectiveKeywordIsNotAMention` below pins - and
	 * that exemption is exactly why the CONDITION was the surviving half of the same mistake.
	 *
	 * Compile-proved before it moved, on a compilable analogue of this fixture (`#if myflag`, a
	 * local `myflag`, both arms reachable): `xya` without the define and `xbya` with it,
	 * byte-identical before and after the rename. Over the Pony fork, nearly every file holding an
	 * opaque region loses a name from its refusal set, and every one of the names is a compile-time
	 * define - `haxe_ver` most often, then `starling`, `mobile`, `js`, `ios`, `hxbitmini`,
	 * `display` - none of them so much as a name the file's own tree carries.
	 *
	 * Asserted on the whole program so the two halves cannot be satisfied apart: the binding moves
	 * to `label` in both its positions AND `#if flash` keeps its bytes. A run that rewrote the
	 * condition would pass a bare "did not refuse" test.
	 *
	 * KILLED by arm `M-COND-GAP-KEEPS-DIRECTIVES`, which reads the directive runs again and brings
	 * the refusal back.
	 */
	@:pin('control')
	@:killer('M-COND-GAP-KEEPS-DIRECTIVES')
	public function testModelledSpliceConditionOccurrenceRenames(): Void {
		final src: String = 'class B {\n\tstatic function f():String {\n\t\tvar flash:String = "a";\n'
			+ "\t\treturn 'x' + #if flash tag + #end 'y' + flash;\n\t}\n}";
		final expected: String = 'class B {\n\tstatic function f():String {\n\t\tvar label:String = "a";\n'
			+ "\t\treturn 'x' + #if flash tag + #end 'y' + label;\n\t}\n}";
		assertRename(src, 3, 7, 'label', expected);
	}

	/**
	 * A fragment the operand-run production cannot represent - here one carrying its own
	 * `#else` - still lands in the RAW `CondSpliceExpr`, and still refuses. The ordered choice
	 * degrades where the new production does not apply, so the fallback is narrowed rather
	 * than removed.
	 */
	public function testNonOperandRunExpressionSpliceStillRefused(): Void {
		final src: String = 'class B {\n\tstatic function f():String {\n\t\tvar tag:String = "a";\n'
			+ "\t\treturn 'x' + #if flash tag + #else 'z' + #end 'y' + tag;\n\t}\n}";
		assertRenameErr(src, 3, 7, 'label', 'unparsed conditional-compilation region at 4:16');
	}

	/**
	 * The POSTFIX splice form (`CondSpliceTail` - a fragment spliced onto a complete operand)
	 * used to hide its occurrence the same way the operand-position one did. It no longer does:
	 * a leading infix operator reads as `HxCondSpliceOpTail`, the operand after it is a real
	 * node, and the rename reaches it. Mirror of `testModelledSpliceConditionOccurrenceRenames`
	 * for the tail side.
	 */
	public function testPostfixOperatorSpliceOccurrenceRenames(): Void {
		final src: String = 'class B {\n\tstatic function f():Int {\n\t\tvar tag:Int = 1;\n\t\treturn 2 + 3 #if flash + tag #end;\n\t}\n}';
		final expected: String =
			'class B {\n\tstatic function f():Int {\n\t\tvar label:Int = 1;\n\t\treturn 2 + 3 #if flash + label #end;\n\t}\n}';
		assertRename(src, 3, 7, 'label', expected);
	}

	/**
	 * The tail fragment neither structured branch can represent - here one carrying its own
	 * `#else` - still lands in `HxCondSpliceTailBody.RawTail`, and still refuses. The Alt's
	 * per-branch rewind is what keeps the fallback reachable, so the refusal narrows to exactly
	 * the fragments that stayed unmodelled.
	 */
	public function testNonStructuredPostfixSpliceStillRefused(): Void {
		final src: String =
			'class B {\n\tstatic function f():Int {\n\t\tvar tag:Int = 1;\n\t\treturn 2 + 3 #if flash + tag #else - tag #end;\n\t}\n}';
		assertRenameErr(src, 3, 7, 'label', 'unparsed conditional-compilation region');
	}

	/**
	 * The same STATEMENT-position splice (`CondSpliceStmt` - an if-head whose else branch lives
	 * outside the region) is the same raw swallow, and refuses too. Distinct from the modelled
	 * statement conditional below, which keeps its interior as real nodes.
	 */
	public function testStatementSpliceOccurrenceRefused(): Void {
		final src: String = 'class B {\n\tstatic function f(c:Bool):Void {\n\t\tvar tag:Int = 1;\n'
			+ '\t\t#if flash if (c) trace(tag); else #end trace(tag);\n\t}\n}';
		assertRenameErr(src, 3, 7, 'label', 'unparsed conditional-compilation region');
	}

	/**
	 * An expression-position splice whose raw text CANNOT hold the renamed name proceeds - the
	 * gate is name-scoped, not a blanket refusal of every file carrying a splice. Asserted on
	 * the whole program: both `tag` occurrences move to `label` while the region keeps `other`
	 * byte for byte.
	 */
	public function testUnrelatedExpressionSpliceStillRenames(): Void {
		final src: String = 'class B {\n\tstatic function f(other:String):String {\n\t\tvar tag:String = "a";\n'
			+ "\t\treturn 'x' + #if flash other + #end 'y' + tag;\n\t}\n}";
		final expected: String = 'class B {\n\tstatic function f(other:String):String {\n\t\tvar label:String = "a";\n'
			+ "\t\treturn 'x' + #if flash other + #end 'y' + label;\n\t}\n}";
		assertRename(src, 3, 7, 'label', expected);
	}

	/**
	 * A STATEMENT-position `#if` region the grammar models structurally (`Conditional`, with the
	 * guarded statements as real children) is not a blind spot at all: `Refs` resolves the read
	 * inside it and the rename rewrites it. Must keep renaming - the guard's vocabulary names the
	 * raw-swallow kinds only.
	 */
	public function testModelledStatementConditionalStillRenames(): Void {
		final src: String = 'class C {\n\tstatic function f():Void {\n\t\tvar value:Int = 1;\n\t\t#if flash\n'
			+ '\t\ttrace(value);\n\t\t#end\n\t\ttrace(value);\n\t}\n}';
		final expected: String = 'class C {\n\tstatic function f():Void {\n\t\tvar val:Int = 1;\n\t\t#if flash\n'
			+ '\t\ttrace(val);\n\t\t#end\n\t\ttrace(val);\n\t}\n}';
		assertRename(src, 3, 7, 'val', expected);
	}

	/**
	 * The EXPRESSION-scope twin of the case above, and the boundary this slice moved. A member
	 * initializer guarded by `#if <cond> <expr>; #else <expr>; #end` used to fall through to
	 * `HxExpr.CondSpliceExpr` whenever the field also carried a property-accessor clause
	 * (`openfl/ui/Mouse.hx:61`), so a name spelled in the region was refused exactly like the
	 * dangling-operator splices above. `HxVarSemiCondInitDecl` now binds the accessor clause, the
	 * region is `Conditional` with both branch values as real children, and the rename reaches
	 * the occurrence INSIDE the guard.
	 *
	 * The guard did not need widening or narrowing for this: it walks the gaps an opaque node's
	 * own children do not cover, so it stops firing precisely where nodes appeared. The
	 * dangling-operator refusals two tests up are unchanged.
	 */
	public function testModelledAccessorClauseConditionalInitRenames(): Void {
		final src: String = 'class C {\n\tpublic static var supportsCursor(default, null):Bool = #if !mobile native; #else false; #end\n'
			+ '\n\tpublic static var native:Bool = true;\n\n\tstatic function f():Bool {\n\t\treturn native;\n\t}\n}';
		final expected: String = 'class C {\n\tpublic static var supportsCursor(default, null):Bool = #if !mobile hw; #else false; #end\n'
			+ '\n\tpublic static var hw:Bool = true;\n\n\tstatic function f():Bool {\n\t\treturn hw;\n\t}\n}';
		assertRename(src, 4, 20, 'hw', expected);
	}

	/**
	 * Every splice region ENDS in `#end`, so a byte scan that counts a `#`-prefixed directive
	 * keyword as a mention would refuse every rename of a binding called `end` in any file
	 * carrying one - a blanket refusal wearing a name-scoped disguise. It renames.
	 */
	public function testDirectiveKeywordIsNotAMention(): Void {
		final src: String = 'class B {\n\tstatic function f(other:String):String {\n\t\tvar end:String = "a";\n'
			+ "\t\treturn 'x' + #if flash other + #end 'y' + end;\n\t}\n}";
		final expected: String = 'class B {\n\tstatic function f(other:String):String {\n\t\tvar last:String = "a";\n'
			+ "\t\treturn 'x' + #if flash other + #end 'y' + last;\n\t}\n}";
		assertRename(src, 3, 7, 'last', expected);
	}

	/**
	 * A named function expression is a binding scope of its own (`BinderScan.bindingScopeKinds`): a local it declares
	 * cannot be read from the enclosing method, so an escape-spelled hole there refuses nothing.
	 */
	public function testLocalOfANamedFunctionExpressionRenamesPastAnOuterBlindSpot(): Void {
		final head: String = 'class C {\n\tfunction f():String {\n\t\tfinal g = function named():Int {\n';
		final tail: String = '\t\t};\n\t\treturn \'v \\x24{g}\';\n\t}\n}';
		assertRename('$head\t\t\tvar v = 1;\n\t\t\treturn v;\n$tail', 4, 8, 'w', '$head\t\t\tvar w = 1;\n\t\t\treturn w;\n$tail');
	}

	/**
	 * The NAME a named function expression declares binds in the ENCLOSING method (Haxe reads a later `v` of the method
	 * as that function, verified on `--interp` 4.3.7), so a rename from its declaration sweeps the method, not only the
	 * function's body: the escape-spelled hole there may read it.
	 */
	@:pin('control')
	@:killer('M-BINDER-NAMED-FN-NO-STEP-OUT')
	public function testNameOfANamedFunctionExpressionSweepsTheEnclosingMethod(): Void {
		final src: String =
			'class C {\n\tfunction f():String {\n\t\tfinal g = function v():Int return 1;\n\t\treturn \'v \\x24{v}\';\n\t}\n}';
		assertRenameErr(src, 3, 22, 'w', 'no parsed expression');
	}

	/**
	 * A NAMED function expression declares its name in the enclosing scope (`haxe --interp` 4.3.7 reads `v()` after
	 * `final h = function v() …`), so it is a declaration already in effect before a region whose arm declares the name
	 * too, and one an arm may carry. Renaming the function's name used to pass: the arm scan read only `h`, and the
	 * rename wrote `function w()` while `trace(v())` past the `#end` kept reading `v` — `Unknown identifier : v` in
	 * every build but js.
	 */
	@:pin('control')
	@:killer('M-COND-NAMED-FN-NOT-IN-EFFECT')
	public function testNamedFnExprNameInEffectAroundACondArmRefused(): Void {
		final before: String = 'class C {\n\tfunction f():Void {\n\t\tfinal h = function v():Int {\n\t\t\treturn 1;\n\t\t};\n'
			+ '\t\t#if js\n\t\tvar v = () -> 2;\n\t\t#end\n\t\ttrace(v());\n\t}\n}';
		assertRenameErr(before, 3, 22, 'w', 'the declaration at 7:3 sits on a conditional-compilation arm');
		final onArm: String = 'class C {\n\tfunction f():Void {\n\t\tvar v = () -> 1;\n\t\t#if js\n'
			+ '\t\tfinal h = function v():Int {\n\t\t\treturn 2;\n\t\t};\n\t\t#end\n\t\ttrace(v());\n\t}\n}';
		assertRenameErr(onArm, 3, 3, 'w', 'the declaration at 5:3 sits on a conditional-compilation arm');
	}

	/**
	 * A CONTINUATION declarator is in effect from its statement on exactly as the head is: renaming `v` of
	 * `var a = 1, v = 2;` past which an arm declares `v` too used to pass, because the arm scan read only the head
	 * `a` — and the rewritten `return a + w` left the non-js build reading the arm's `v`, which it compiles out.
	 */
	@:pin('control')
	@:killer('M-COND-CONTINUATION-NOT-IN-EFFECT')
	public function testContinuationDeclaratorInEffectBeforeACondArmRefused(): Void {
		final src: String =
			'class C {\n\tfunction f():Int {\n\t\tvar a = 1, v = 2;\n\t\t#if js\n\t\tvar v = 3;\n\t\t#end\n\t\treturn a + v;\n\t}\n}';
		assertRenameErr(src, 3, 14, 'w', 'the declaration at 5:3 sits on a conditional-compilation arm');
	}

	/** A `case` label spelled once per `#if` branch is raw text, so a rename of a name it spells refuses. */
	@:pin('guard')
	public function testARawCaseLabelOccurrenceRefused(): Void {
		final src: String = 'class B {\n\tstatic function f(c:Int):Void {\n\t\tvar tag:Int = 1;\n'
			+ '\t\tswitch c {\n\t\t\t#if flash case 1 if (tag > 1): #else case 1: #end\n\t\t\t\ttrace(tag);\n\t\t}\n\t}\n}';
		assertRenameErr(src, 3, 7, 'label', 'unparsed conditional-compilation region');
	}

	private function assertRename(source: String, line: Int, col: Int, newName: String, expected: String): Void {
		final result: RenameResult = renameOf(source, line, col, newName);
		switch result {
			case Ok(text):
				Assert.equals(expected, text);
			case Err(message):
				Assert.fail('expected Ok, got Err: $message');
		}
	}

	private function assertRenameErr(source: String, line: Int, col: Int, newName: String, fragment: String): Void {
		switch renameOf(source, line, col, newName) {
			case Ok(text):
				Assert.fail('expected Err, got Ok:\n$text');
			case Err(message):
				Assert.isTrue(message.indexOf(fragment) >= 0, 'message lacks "$fragment": $message');
		}
	}

	private function assertQualified(source: String, line: Int, col: Int, newName: String, expected: String): Void {
		switch renameQualified(source, line, col, newName) {
			case Ok(text):
				Assert.equals(expected, text);
			case Err(message):
				Assert.fail('expected Ok, got Err: $message');
		}
	}

	/** Assert that the qualifying rename at `line:col` is REFUSED with a capture diagnostic. */
	private function assertQualifyRefused(source: String, line: Int, col: Int, newName: String): Void {
		switch renameQualified(source, line, col, newName) {
			case Ok(text):
				Assert.fail('expected Err, got Ok:\n$text');
			case Err(message):
				Assert.isTrue(message.indexOf('capture') >= 0, 'message lacks "capture": $message');
		}
	}

	private static function renameOf(source: String, line: Int, col: Int, newName: String): RenameResult {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final shape: RefShape = plugin.refShape();
		return Rename.rename(source, line, col, newName, plugin, shape);
	}

	private static function renameQualified(source: String, line: Int, col: Int, newName: String): RenameResult {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		return Rename.rename(source, line, col, newName, plugin, plugin.refShape(), true);
	}

}
