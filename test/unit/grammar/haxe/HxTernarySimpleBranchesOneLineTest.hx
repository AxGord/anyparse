package unit.grammar.haxe;

import anyparse.grammar.haxe.HaxeFormat;
import utest.Assert;
import utest.Test;

using StringTools;

/**
 * `wrapping.ternarySimpleBranches: "oneLine"` keeps `? a : b` on one continuation line of a broken ternary whose two
 * branches are plain operands (`exprIsAtom`), when that line fits; `wrapping.ternarySimpleHead:
 * "oneLine"` keeps a plain `cond ? a` on the line a multi-line else branch opens (`HxTernaryBranchBlocks.isPlainHead`,
 * `TernarySimpleLayout.head`). `break`, the default of both, keeps the ladder. `wrapping.ternarySimpleBranchesMaxWeight`
 * above zero replaces the plain-operand test with a cap on the two branches' summed layout weights.
 */
@:nullSafety(Strict) final class HxTernarySimpleBranchesOneLineTest extends Test {

	/** Both keys at `oneLine`. */
	private static final ON: String = config('oneLine', 'oneLine');

	/** Both keys at `break`. */
	private static final BREAK: String = config('break', 'break');

	/** The statement the key was asked for: 149 columns at a 140 limit, so it breaks at `?`. */
	private static final SRC_USER: String = 'class T {\n\tfunction f() {\n\t\tfinal value:Null<QueryNode> = lone != null && '
		+ 's.valueReturnKinds.contains(lone.kind) && lone.children.length == 1 ? lone.children[0] : null;\n\t}\n}';

	/** `oneLine`: the condition line, then `? a : b` on one continuation line. */
	private static final USER_ONE_LINE: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal value:Null<QueryNode> = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1\n\t\t\t? lone.children[0] : null;\n\t}\n}';

	/** `break`, the default: `?` and `:` each open a line. */
	private static final USER_BREAK: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal value:Null<QueryNode> = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1\n\t\t\t? lone.children[0]\n\t\t\t: null;\n\t}\n}';

	/** A call in each branch. */
	private static final SRC_CALL: String = 'class T {\n\tfunction f() {\n\t\tfinal call:Null<QueryNode> = lone != null && '
		+ 's.valueReturnKinds.contains(lone.kind) && lone.children.length == 1 ? first(lone) : none();\n\t}\n}';

	/** A call branch keeps the ladder under every value of the key. */
	private static final CALL_ANY: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal call:Null<QueryNode> = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1\n\t\t\t? first(lone)\n\t\t\t: none();\n\t}\n}';

	/** A parenthesised nested ternary as the then branch. */
	private static final SRC_NESTED: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal nested:Null<QueryNode> = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1 && more ? (a ? b : c) : null;\n\t}\n}';

	/** A nested ternary branch keeps the ladder. */
	private static final NESTED_ANY: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal nested:Null<QueryNode> = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1 && more\n\t\t\t? (a ? b : c)\n\t\t\t: null;\n\t}\n}';

	/** A negated name and a negated field-and-index chain. */
	private static final SRC_MIXED: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal mixed = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1 && moreConditions ? !flag : -s.items[0].x;\n\t}\n}';

	/** Negations and index chains are plain operands. */
	private static final MIXED_ONE_LINE: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal mixed = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1 && moreConditions\n\t\t\t? !flag : -s.items[0].x;\n\t}\n}';

	/** A `? a : b` line that ends exactly at the limit, its `;` included. */
	private static final SRC_AT_LIMIT: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal atLimit:Null<QueryNode> = lone != null && s.valueReturnKinds.contains(lone.kind) ? '
		+ 'lone.children[0].f0.f1.f2.f3.f4.f5.f6.f7.f8.f9.f10.f11.f12.f13.f14.f15.f16.f17.f18.f19.f20.f21.f22.f23.f24.f25.f26.f2z '
		+ ': null;\n\t}\n}';

	/** It fits, so the branches join. */
	private static final AT_LIMIT_ONE_LINE: String = 'class T {\n\tfunction f() {\n\t\tfinal atLimit:Null<QueryNode> = lone != null && '
		+ 's.valueReturnKinds.contains(lone.kind)\n\t\t\t? '
		+ 'lone.children[0].f0.f1.f2.f3.f4.f5.f6.f7.f8.f9.f10.f11.f12.f13.f14.f15.f16.f17.f18.f19.f20.f21.f22.f23.f24.f25.f26.f2z '
		+ ': null;\n\t}\n}';

	/** The same line one column wider. */
	private static final SRC_PAST_LIMIT: String = 'class T {\n\tfunction f() {\n\t\tfinal pastLimit:Null<QueryNode> = lone != null && '
		+ 's.valueReturnKinds.contains(lone.kind) ? '
		+ 'lone.children[0].f0.f1.f2.f3.f4.f5.f6.f7.f8.f9.f10.f11.f12.f13.f14.f15.f16.f17.f18.f19.f20.f21.f22.f23.f24.f25.f26.f27z '
		+ ': null;\n\t}\n}';

	/** Too wide to join: the ladder stays. */
	private static final PAST_LIMIT_ANY: String = 'class T {\n\tfunction f() {\n\t\tfinal pastLimit:Null<QueryNode> = lone != null && '
		+ 's.valueReturnKinds.contains(lone.kind)\n\t\t\t? '
		+ 'lone.children[0].f0.f1.f2.f3.f4.f5.f6.f7.f8.f9.f10.f11.f12.f13.f14.f15.f16.f17.f18.f19.f20.f21.f22.f23.f24.f25.f26.f27z\n'
		+ '\t\t\t: null;\n\t}\n}';

	/** The `wrapping.ternarySimpleHead` case: a plain comparison, an empty array, an else call ending in a block. */
	private static final SRC_HEAD: String = 'class T {\n\tfunction f() {\n'
		+ '\t\treturn build == null ? [] : RunScan.editsWith(plugin, source, readSeams(plugin), ('
		+ 'tree, seams) -> {\n\t\t\ttrace(tree);\n\t\t\treturn seams;\n\t\t});\n\t}\n}';

	/** `break`, the default: the ladder. */
	private static final HEAD_BREAK: String = 'class T {\n\tfunction f() {\n\t\treturn build == null\n\t\t\t? []\n'
		+ '\t\t\t: RunScan.editsWith(plugin, source, readSeams(plugin), (tree, seams) -> {\n'
		+ '\t\t\t\ttrace(tree);\n\t\t\t\treturn seams;\n\t\t\t});\n\t}\n}';

	/** The head is too wide to reach the else branch's opener on one line. */
	private static final SRC_HEAD_WIDE: String = 'class T {\n\tfunction f() {\n\t\tfinal edits = build == null ? [] '
		+ ': RunScan.editsWith(plugin, source, readSeams(plugin), anotherArgumentThatIsLong, more, ('
		+ 'tree, seams) -> {\n\t\t\ttrace(tree);\n\t\t\treturn seams;\n\t\t});\n\t}\n}';

	/** `oneLine`: `cond ? a` keeps the head line and `: else` opens the continuation. */
	private static final HEAD_WIDE_SPLIT: String = 'class T {\n\tfunction f() {\n\t\tfinal edits = build == null ? []\n\t\t\t: '
		+ 'RunScan.editsWith(plugin, source, readSeams(plugin), anotherArgumentThatIsLong, more, ('
		+ 'tree, seams) -> {\n\t\t\t\ttrace(tree);\n\t\t\t\treturn seams;\n\t\t\t});\n\t}\n}';

	/** `break`: the ladder. */
	private static final HEAD_WIDE_BREAK: String = 'class T {\n\tfunction f() {\n\t\tfinal edits = build == null\n\t\t\t? []\n'
		+ '\t\t\t: RunScan.editsWith(plugin, source, readSeams(plugin), anotherArgumentThatIsLong, more, (tree, seams) -> {\n'
		+ '\t\t\t\ttrace(tree);\n\t\t\t\treturn seams;\n\t\t\t});\n\t}\n}';

	/** A condition joined by `&&`. */
	private static final SRC_HEAD_AND: String = 'class T {\n\tfunction f() {\n'
		+ '\t\treturn build == null && other ? [] : RunScan.editsWith(plugin, source, readSeams(plugin), '
		+ '(tree, seams) -> {\n\t\t\ttrace(tree);\n\t\t\treturn seams;\n\t\t});\n\t}\n}';

	/** An `&&` condition is not simple: the ladder stays. */
	private static final HEAD_AND_ANY: String = 'class T {\n\tfunction f() {\n\t\treturn build == null && other\n\t\t\t? []\n'
		+ '\t\t\t: RunScan.editsWith(plugin, source, readSeams(plugin), (tree, seams) -> {\n'
		+ '\t\t\t\ttrace(tree);\n\t\t\t\treturn seams;\n\t\t\t});\n\t}\n}';

	/** A condition that is a call. */
	private static final SRC_HEAD_CALL_COND: String = 'class T {\n\tfunction f() {\n'
		+ '\t\treturn ready() ? [] : RunScan.editsWith(plugin, source, readSeams(plugin), ('
		+ 'tree, seams) -> {\n\t\t\ttrace(tree);\n\t\t\treturn seams;\n\t\t});\n\t}\n}';

	/** A call condition keeps the ladder. */
	private static final HEAD_CALL_COND_ANY: String = 'class T {\n\tfunction f() {\n\t\treturn ready()\n\t\t\t? []\n'
		+ '\t\t\t: RunScan.editsWith(plugin, source, readSeams(plugin), (tree, seams) -> {\n'
		+ '\t\t\t\ttrace(tree);\n\t\t\t\treturn seams;\n\t\t\t});\n\t}\n}';

	/** A then branch that is a call. */
	private static final SRC_HEAD_CALL_THEN: String = 'class T {\n\tfunction f() {\n'
		+ '\t\treturn build == null ? make() : RunScan.editsWith(plugin, source, readSeams(plugin), ('
		+ 'tree, seams) -> {\n\t\t\ttrace(tree);\n\t\t\treturn seams;\n\t\t});\n\t}\n}';

	/** A call then branch keeps the ladder. */
	private static final HEAD_CALL_THEN_ANY: String = 'class T {\n\tfunction f() {\n\t\treturn build == null\n\t\t\t? make()\n'
		+ '\t\t\t: RunScan.editsWith(plugin, source, readSeams(plugin), (tree, seams) -> {\n'
		+ '\t\t\t\ttrace(tree);\n\t\t\t\treturn seams;\n\t\t\t});\n\t}\n}';

	/** A then branch interpolating a call. */
	private static final SRC_INTERP_CALL: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal label:String = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1 && more ? \'$${describe(lone)}\' : \'\';\n\t}\n}';

	/** A string interpolating a call is not plain: the ladder stays. */
	private static final INTERP_CALL_ANY: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal label:String = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1 && more\n\t\t\t? \'$${describe(lone)}\'\n\t\t\t: \'\';\n\t}\n}';

	/** A then branch interpolating a field chain. */
	private static final SRC_INTERP_NAME: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal label:String = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1 && moreConditions ? \'$$name.x\' : \'\';\n\t}\n}';

	/** A string interpolating only names and field chains is plain. */
	private static final INTERP_NAME_ONE_LINE: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal label:String = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1 && moreConditions\n\t\t\t? \'$$name.x\' : \'\';\n\t}\n}';

	/** `wrapping.ternaryExpression` at `afterLast`: a broken ternary ends its lines with `?` and `:`. */
	private static final AFTER_LAST: String = '"ternaryExpression": {"defaultWrap": "onePerLine", "defaultLocation": "afterLast", '
		+ '"rules": [{"conditions": [{"cond": "exceedsMaxLineLength", "value": 0}], "type": "noWrap"}]}, ';

	/** Two plain branches and a plain head before a flat else call, each too wide for its line. */
	private static final SRC_AFTER_LAST: String = 'class T {\n\tfunction f() {\n\t\tfinal value:Null<QueryNode> = lone != null && '
		+ 's.valueReturnKinds.contains(lone.kind) && lone.children.length == 1 ? lone.children[0] : null;\n'
		+ '\t\treturn build == null ? [] : RunScan.editsWith(plugin, source, readSeams(plugin), anotherArgumentXXXXXXXXXXXXXXXXXXXX'
		+ 'XXXXXXXXXXXXXXXXXXXXXXXXXXXX);\n\t}\n}';

	/** `afterLast`'s own layout, which neither key touches. */
	private static final AFTER_LAST_LAID: String = 'class T {\n\tfunction f() {\n\t\tfinal value:Null<QueryNode> =\n'
		+ '\t\t\tlone != null && s.valueReturnKinds.contains(lone.kind) && lone.children.length == 1 ?\n\t\t\tlone.children[0] :\n'
		+ '\t\t\tnull;\n\t\treturn\n\t\t\tbuild == null ?\n\t\t\t[] :\n\t\t\tRunScan.editsWith(plugin, source, readSeams(plugin), '
		+ 'anotherArgumentXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX);\n\t}\n}';

	/** A plain head before an else call that is too wide for its line but has no forced break. */
	private static final SRC_WIDTH_ELSE: String = 'class T {\n\tfunction f() {\n\t\treturn build == null ? [] : RunScan.editsWith(plugin, '
		+ 'source, readSeams(plugin), anotherArgumentXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX);\n\t}\n}';

	/** The ladder: the else breaks only by width, so the head stays off its line. */
	private static final WIDTH_ELSE_LADDER: String = 'class T {\n\tfunction f() {\n\t\treturn build == null\n\t\t\t? []\n'
		+ '\t\t\t: RunScan.editsWith(plugin, source, readSeams(plugin), anotherArgumentXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX);'
		+ '\n\t}\n}';

	/** Plain heads glued to a multi-line else that is no call: a nested ternary broken by a comment, a `switch`. */
	private static final SRC_ELSE_OTHER: String = 'class T {\n\tfunction f() {\n\t\tfinal r = ready ? \'empty\' : cond // why\n'
		+ '\t\t\t? \'one\'\n\t\t\t: \'two\';\n\t\tfinal r2 = a != null ? 1 : switch v {\n'
		+ '\t\t\tcase 1: 2;\n\t\t\tcase _: 3;\n\t\t};\n\t}\n}';

	/** The ladder: the nested ternary's branches sit deeper than the outer's. */
	private static final ELSE_OTHER_LADDER: String = 'class T {\n\tfunction f() {\n\t\tfinal r = ready\n\t\t\t? \'empty\'\n'
		+ '\t\t\t: cond // why\n\t\t\t\t? \'one\'\n\t\t\t\t: \'two\';\n\t\tfinal r2 = a != null\n\t\t\t? 1\n\t\t\t: switch v {\n'
		+ '\t\t\t\tcase 1: 2;\n\t\t\t\tcase _: 3;\n\t\t\t};\n\t}\n}';

	/** The field that ends `\t\tfinal e = build.<it> == null ? []` at column 140, a tab being four columns. */
	private static final FIELD_AT_LIMIT: String = ''.lpad('f', 103);

	/** An else call ending in a lambda after a head whose `cond ? []` ends at the limit. */
	private static final SRC_SPLIT_AT_LIMIT: String = 'class T {\n\tfunction f() {\n\t\tfinal e = build.$FIELD_AT_LIMIT'
		+ ' == null ? [] : RunScan.editsWith(plugin, source, readSeams(plugin), (tree, seams) -> {\n'
		+ '\t\t\ttrace(tree);\n\t\t\treturn seams;\n\t\t});\n\t}\n}';

	/** Form B: `cond ? []` keeps the head line, `: else` opens the continuation. */
	private static final SPLIT_AT_LIMIT: String = 'class T {\n\tfunction f() {\n\t\tfinal e = build.$FIELD_AT_LIMIT == null ? []\n'
		+ '\t\t\t: RunScan.editsWith(plugin, source, readSeams(plugin), (tree, seams) -> {\n\t\t\t\ttrace(tree);\n'
		+ '\t\t\t\treturn seams;\n\t\t\t});\n\t}\n}';

	/** The same head one column wider. */
	private static final SRC_SPLIT_PAST_LIMIT: String = 'class T {\n\tfunction f() {\n\t\tfinal e = build.$FIELD_AT_LIMIT'
		+ 'f == null ? [] : RunScan.editsWith(plugin, source, readSeams(plugin), (tree, seams) -> {\n'
		+ '\t\t\ttrace(tree);\n\t\t\treturn seams;\n\t\t});\n\t}\n}';

	/** The ladder. */
	private static final SPLIT_PAST_LIMIT_LADDER: String = 'class T {\n\tfunction f() {\n\t\tfinal e = build.${FIELD_AT_LIMIT}f == null\n'
		+ '\t\t\t? []\n\t\t\t: RunScan.editsWith(plugin, source, readSeams(plugin), (tree, seams) -> {\n\t\t\t\ttrace(tree);\n'
		+ '\t\t\t\treturn seams;\n\t\t\t});\n\t}\n}';

	/** `wrapping.ternaryCuddledBraces` with an object literal whose break is committed. */
	private static final CUDDLE: String = '"ternaryCuddledBraces": true, "objectLiteral": {"defaultWrap": "onePerLine", "rules": '
		+ '[{"conditions": [{"cond": "totalItemLength <= n", "value": 60}], "type": "noWrap"}]}, ';

	/** A then branch that breaks into an object literal before a plain `{}` else. */
	private static final SRC_CUDDLE: String = 'class T {\n\tfunction f() {\n\t\tfinal value:Null<QueryNode> = lone != null && '
		+ 's.valueReturnKinds.contains(lone.kind) && lone.children.length == 1 && lone.parent != null ? {first: lone.children[0], '
		+ 'second: lone.children[1], third: lone.kind} : {};\n\t}\n}';

	/** The cuddle: `:` and the else ride the then branch's closing line. */
	private static final CUDDLED: String = 'class T {\n\tfunction f() {\n\t\tfinal value:Null<QueryNode> = lone != null\n'
		+ '\t\t\t&& s.valueReturnKinds.contains(lone.kind)\n\t\t\t&& lone.children.length == 1\n\t\t\t&& lone.parent != null\n'
		+ '\t\t\t? {\n\t\t\t\tfirst: lone.children[0],\n\t\t\t\tsecond: lone.children[1],\n\t\t\t\tthird: lone.kind\n\t\t\t} : {};\n\t}\n}';

	/** The anchor of `ternarySimpleBranchesMaxWeight`: a plain then branch over a call else branch, weights 1 and 3. */
	private static final SRC_PROPERTY: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal stored = node == null || prefixes.length != ACCESSORS.length || '
		+ 'somethingElseLonger.isNotThere ? null : HaxeNodes.asProperty(node, prefixes, x);\n\t}\n}';

	/** A cap of at least 4: `? a : b` joins on one continuation line. */
	private static final PROPERTY_JOINED: String = 'class T {\n\tfunction f() {\n\t\tfinal stored = node == null || prefixes.length != '
		+ 'ACCESSORS.length || somethingElseLonger.isNotThere\n'
		+ '\t\t\t? null : HaxeNodes.asProperty(node, prefixes, x);\n\t}\n}';

	/** No cap, or one under 4: the ladder. */
	private static final PROPERTY_LADDER: String = 'class T {\n\tfunction f() {\n\t\tfinal stored = node == null || prefixes.length != '
		+ 'ACCESSORS.length || somethingElseLonger.isNotThere\n\t\t\t? null\n'
		+ '\t\t\t: HaxeNodes.asProperty(node, prefixes, x);\n\t}\n}';

	/** Two call branches, weights 3 and 3, joined under a cap of 6. */
	private static final CALL_JOINED: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal call:Null<QueryNode> = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1\n\t\t\t? first(lone) : none();\n\t}\n}';

	/** An unparenthesised nested ternary as the else branch. */
	private static final SRC_NESTED_ELSE: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal nested:Null<QueryNode> = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1 && more ? null : a ? b : c;\n\t}\n}';

	/** A nested ternary else branch keeps the ladder under any useful cap. */
	private static final NESTED_ELSE_ANY: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal nested:Null<QueryNode> = lone != null && s.valueReturnKinds.contains(lone.kind) '
		+ '&& lone.children.length == 1 && more\n\t\t\t? null\n\t\t\t: a ? b : c;\n\t}\n}';

	/** Two reifications, one of them assigned: weights 3 and 1 under the cap. */
	private static final SRC_REIF: String = 'class T {\n\tfunction f() {\n\t\tfinal stored = node == null || prefixes.length != '
		+ 'ACCESSORS.length || somethingElseLonger.isNotThere || another.isAlsoNotThere ? $$i{f.name} '
		+ '= v : $$i{f.name};\n\t}\n}';

	/** A cap of at least 4: `? $i{f.name} = v : $i{f.name}` joins on one continuation line. */
	private static final REIF_JOINED: String = 'class T {\n\tfunction f() {\n\t\tfinal stored = node == null || prefixes.length != '
		+ 'ACCESSORS.length || somethingElseLonger.isNotThere || another.isAlsoNotThere\n'
		+ '\t\t\t? $$i{f.name} = v : $$i{f.name};\n\t}\n}';

	/** A cap under 4: the ladder. */
	private static final REIF_LADDER: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal stored = node == null || prefixes.length != ACCESSORS.length || somethingElseLonger.isNotThere || '
		+ 'another.isAlsoNotThere\n\t\t\t? $$i{f.name} = v\n\t\t\t: $$i{f.name};\n\t}\n}';

	/** An assignment of a call over a plain name: weights 5 and 1. */
	private static final SRC_ASSIGN_CALL: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal stored = node == null || prefixes.length != ACCESSORS.length || '
		+ 'somethingElseLonger.isNotThere || another.isAlsoNotThere ? x = f() : y;\n\t}\n}';

	private static final ASSIGN_CALL_JOINED: String = 'class T {\n\tfunction f() {\n'
		+ '\t\tfinal stored = node == null || prefixes.length != ACCESSORS.length || '
		+ 'somethingElseLonger.isNotThere || another.isAlsoNotThere\n\t\t\t? x = f() : y;\n\t}\n}';

	private static final ASSIGN_CALL_LADDER: String = 'class T {\n\tfunction f() {\n\t\tfinal stored = node == null || prefixes.length != '
		+ 'ACCESSORS.length || somethingElseLonger.isNotThere || another.isAlsoNotThere\n'
		+ '\t\t\t? x = f()\n\t\t\t: y;\n\t}\n}';

	public function new(): Void {
		super();
	}

	/** `break` is the default of both keys: absent writes what `break` writes, the pre-key layout. */
	@:pin('control')
	@:killer('M-TERNARY-SIMPLE-POLICY-ANY')
	public function testBreakIsTheDefault(): Void {
		Assert.isFalse(HaxeFormat.instance.defaultWriteOptions.ternarySimpleBranchesOneLine);
		Assert.isFalse(HaxeFormat.instance.defaultWriteOptions.ternarySimpleHeadOneLine);
		Assert.equals(USER_BREAK, triviaWrite(SRC_USER, BREAK));
		Assert.equals(USER_BREAK, triviaWrite(SRC_USER, config(null, null)));
		Assert.equals(HEAD_BREAK, triviaWrite(SRC_HEAD, BREAK));
		Assert.equals(HEAD_BREAK, triviaWrite(SRC_HEAD, config(null, null)));
	}

	/** `oneLine`: the user's statement keeps the condition line and joins its two plain branches below it. */
	@:pin('control')
	@:killer('M-TERNARY-SIMPLE-BRANCHES-NO-JOIN')
	public function testPlainBranchesJoinOnOneLine(): Void {
		Assert.equals(USER_ONE_LINE, triviaWrite(SRC_USER, ON));
		Assert.equals(MIXED_ONE_LINE, triviaWrite(SRC_MIXED, ON));
		Assert.equals(INTERP_NAME_ONE_LINE, triviaWrite(SRC_INTERP_NAME, ON));
	}

	/** A joined line ending exactly at the limit fits; one column wider keeps the ladder. */
	@:pin('control')
	@:killer('M-TERNARY-SIMPLE-BRANCHES-UNPROBED')
	@:killer('M-TERNARY-SIMPLE-BRANCHES-LIMIT-EXCLUSIVE')
	public function testTheJoinedLineMustFit(): Void {
		Assert.equals(AT_LIMIT_ONE_LINE, triviaWrite(SRC_AT_LIMIT, ON));
		Assert.equals(PAST_LIMIT_ANY, triviaWrite(SRC_PAST_LIMIT, ON));
	}

	/** A call branch, or a string interpolating one, is not plain: the AST predicate declines it. */
	@:pin('control')
	@:killer('M-TERNARY-PLAIN-OPERAND-CALL')
	public function testACallBranchKeepsTheLadder(): Void {
		Assert.equals(CALL_ANY, triviaWrite(SRC_CALL, ON));
		Assert.equals(HEAD_CALL_THEN_ANY, triviaWrite(SRC_HEAD_CALL_THEN, ON));
		Assert.equals(INTERP_CALL_ANY, triviaWrite(SRC_INTERP_CALL, ON));
	}

	/** A nested ternary branch is not plain, even in parens. */
	@:pin('control')
	@:killer('M-TERNARY-PLAIN-OPERAND-TERNARY')
	public function testANestedTernaryBranchKeepsTheLadder(): Void {
		Assert.equals(NESTED_ANY, triviaWrite(SRC_NESTED, ON));
	}

	/**
	 * `ternarySimpleHead: oneLine`: the head and the else branch up to its opener
	 * ride one line, the block breaks; the one-line source is its own output.
	 */
	@:pin('control')
	@:killer('M-TERNARY-SIMPLE-HEAD-NO-GLUE')
	public function testASimpleHeadRidesTheElseOpenerLine(): Void {
		Assert.equals(SRC_HEAD, triviaWrite(SRC_HEAD, ON));
		Assert.equals(SRC_HEAD, triviaWrite(HEAD_BREAK, ON));
	}

	/** A head too wide for the else branch's opener keeps `cond ? a` and opens `: else` below it. */
	@:pin('control')
	@:killer('M-TERNARY-SIMPLE-HEAD-NO-SPLIT')
	public function testAWideHeadSplitsBeforeTheElse(): Void {
		Assert.equals(HEAD_WIDE_SPLIT, triviaWrite(SRC_HEAD_WIDE, ON));
		Assert.equals(HEAD_WIDE_BREAK, triviaWrite(SRC_HEAD_WIDE, BREAK));
	}

	/** A condition joined by `&&` or one that calls is not very simple: the ladder stays. */
	@:pin('control')
	@:killer('M-TERNARY-PLAIN-HEAD-ANY-CONDITION')
	public function testAComplexConditionKeepsTheLadder(): Void {
		Assert.equals(HEAD_AND_ANY, triviaWrite(SRC_HEAD_AND, ON));
		Assert.equals(HEAD_CALL_COND_ANY, triviaWrite(SRC_HEAD_CALL_COND, ON));
	}

	/** Each key acts alone: `ternarySimpleBranches` does not glue a head, `ternarySimpleHead` does not join branches. */
	@:pin('control')
	@:killer('M-TERNARY-SIMPLE-HEAD-IGNORES-KEY')
	public function testEachKeyActsAlone(): Void {
		Assert.equals(HEAD_BREAK, triviaWrite(SRC_HEAD, config('oneLine', null)));
		Assert.equals(USER_BREAK, triviaWrite(SRC_USER, config(null, 'oneLine')));
	}

	/** Every joined layout is a fixed point: fmt twice writes what fmt once wrote. */
	@:pin('guard')
	public function testJoinedLayoutsAreIdempotent(): Void {
		Assert.equals(USER_ONE_LINE, triviaWrite(USER_ONE_LINE, ON));
		Assert.equals(MIXED_ONE_LINE, triviaWrite(MIXED_ONE_LINE, ON));
		Assert.equals(AT_LIMIT_ONE_LINE, triviaWrite(AT_LIMIT_ONE_LINE, ON));
		Assert.equals(INTERP_NAME_ONE_LINE, triviaWrite(INTERP_NAME_ONE_LINE, ON));
		Assert.equals(HEAD_WIDE_SPLIT, triviaWrite(HEAD_WIDE_SPLIT, ON));
	}

	/** An else that is no call or `new`, a nested ternary or a `switch`, keeps the ladder however it renders. */
	@:pin('control')
	@:killer('M-TERNARY-PLAIN-HEAD-ANY-ELSE')
	public function testAnElseThatIsNoCallKeepsTheLadder(): Void {
		Assert.equals(ELSE_OTHER_LADDER, triviaWrite(SRC_ELSE_OTHER, ON));
		Assert.equals(ELSE_OTHER_LADDER, triviaWrite(ELSE_OTHER_LADDER, ON));
	}

	/**
	 * An else call too wide for its line but with no forced break keeps the ladder: the head layout is offered only to a
	 * ternary with a forced break, so no cut inside it reaches this one.
	 */
	@:pin('guard')
	public function testAnElseBrokenOnlyByWidthKeepsTheLadder(): Void {
		Assert.equals(WIDTH_ELSE_LADDER, triviaWrite(SRC_WIDTH_ELSE, ON));
	}

	/** Form B's `cond ? a` line ending exactly at the limit splits before `:`; one column wider falls to the ladder. */
	@:pin('control')
	@:killer('M-TERNARY-SIMPLE-HEAD-LIMIT-EXCLUSIVE')
	public function testASplitHeadMayEndAtTheLimit(): Void {
		Assert.equals(SPLIT_AT_LIMIT, triviaWrite(SRC_SPLIT_AT_LIMIT, ON));
		Assert.equals(SPLIT_PAST_LIMIT_LADDER, triviaWrite(SRC_SPLIT_PAST_LIMIT, ON));
	}

	/**
	 * `afterLast` ends its lines with `?` and `:`, a shape that glues no gap: both keys at `oneLine` leave it as it is. The
	 * shapers themselves ignore the glue there, so no cut in the keys' layout reaches it.
	 */
	@:pin('guard')
	public function testAfterLastIsUntouched(): Void {
		Assert.equals(AFTER_LAST_LAID, triviaWrite(SRC_AFTER_LAST, config('oneLine', 'oneLine', AFTER_LAST)));
		Assert.equals(AFTER_LAST_LAID, triviaWrite(SRC_AFTER_LAST, config(null, null, AFTER_LAST)));
	}

	/** A cuddled then branch is multi-line, so never plain: with both keys on, the cuddle's `} : {}` stands. */
	@:pin('guard')
	public function testTheCuddleStandsWithBothKeys(): Void {
		Assert.equals(CUDDLED, triviaWrite(SRC_CUDDLE, config('oneLine', 'oneLine', CUDDLE)));
		Assert.equals(CUDDLED, triviaWrite(SRC_CUDDLE, config(null, null, CUDDLE)));
	}

	/**
	 * `ternarySimpleBranchesMaxWeight` joins two branches whose weights sum to no more than the cap, in place of the
	 * plain-operand test: a plain then branch over a call else branch from 4, two call branches from 6.
	 */
	@:pin('control')
	@:killer('M-TERNARY-BRANCH-WEIGHT-PLAIN', 'M-TERNARY-BRANCH-WEIGHT-EXCLUSIVE', 'M-TERNARY-BRANCH-WEIGHT-UNREAD')
	public function testAWeightCapJoinsBranchesUpToTheirSum(): Void {
		Assert.equals(PROPERTY_JOINED, triviaWrite(SRC_PROPERTY, capped(4)));
		Assert.equals(PROPERTY_JOINED, triviaWrite(SRC_PROPERTY, capped(5)));
		Assert.equals(PROPERTY_LADDER, triviaWrite(SRC_PROPERTY, capped(3)));
		Assert.equals(CALL_JOINED, triviaWrite(SRC_CALL, capped(6)));
		Assert.equals(CALL_ANY, triviaWrite(SRC_CALL, capped(5)));
	}

	/**
	 * A macro reification weighs what its inner expression weighs and an assignment 1 plus its operands, so
	 * `? $i{f.name} = v : $i{f.name}` sums to 4 and joins from a cap of 4; an assignment of a call sums to 6.
	 */
	@:pin('control')
	@:killer('M-REIF-WEIGHT-UNTAGGED')
	public function testAReificationAssignmentJoinsUnderTheCap(): Void {
		Assert.equals(REIF_JOINED, triviaWrite(SRC_REIF, capped(4)));
		Assert.equals(REIF_LADDER, triviaWrite(SRC_REIF, capped(3)));
		Assert.equals(REIF_LADDER, triviaWrite(SRC_REIF, capped(0)));
		Assert.equals(ASSIGN_CALL_JOINED, triviaWrite(SRC_ASSIGN_CALL, capped(6)));
		Assert.equals(ASSIGN_CALL_LADDER, triviaWrite(SRC_ASSIGN_CALL, capped(5)));
	}

	/** `0`, the default, keeps the plain-operand test: a call branch keeps the ladder, two plain branches join. */
	@:pin('control')
	@:killer('M-TERNARY-BRANCH-WEIGHT-ZERO-ON')
	public function testAZeroCapKeepsThePlainTest(): Void {
		Assert.equals(0, HaxeFormat.instance.defaultWriteOptions.ternarySimpleBranchesMaxWeight);
		Assert.equals(PROPERTY_LADDER, triviaWrite(SRC_PROPERTY, ON));
		Assert.equals(PROPERTY_LADDER, triviaWrite(SRC_PROPERTY, capped(0)));
		Assert.equals(USER_ONE_LINE, triviaWrite(SRC_USER, capped(0)));
	}

	/** The cap refines `ternarySimpleBranches: oneLine` and acts under no other value of it. */
	@:pin('control')
	@:killer('M-TERNARY-BRANCH-WEIGHT-UNGATED')
	public function testTheCapActsOnlyUnderTheOneLineKey(): Void {
		Assert.equals(PROPERTY_LADDER, triviaWrite(SRC_PROPERTY, config('break', null, '"ternarySimpleBranchesMaxWeight": 5, ')));
		Assert.equals(PROPERTY_LADDER, triviaWrite(SRC_PROPERTY, config(null, null, '"ternarySimpleBranchesMaxWeight": 5, ')));
	}

	/** A nested ternary branch, parenthesised or not, is too heavy for any useful cap. */
	@:pin('control')
	@:killer('M-TERNARY-AT-ROOT-UNTAGGED', 'M-WEIGHT-THROUGH-IGNORED')
	public function testANestedTernaryIsTooHeavyForTheCap(): Void {
		Assert.equals(NESTED_ANY, triviaWrite(SRC_NESTED, capped(8)));
		Assert.equals(NESTED_ELSE_ANY, triviaWrite(SRC_NESTED_ELSE, capped(8)));
	}

	/**
	 * A plain then branch over a call else branch passes both the cap and the head test: once the else branch is
	 * multi-line the joined line is lost and the head layout stands, glued or split.
	 */
	@:pin('control')
	@:killer('M-TERNARY-SIMPLE-SHAPE-ONE-LINE-WINS')
	public function testACappedJoinFallsBackToTheHead(): Void {
		final both: String = capped(5);
		Assert.equals(SRC_HEAD, triviaWrite(SRC_HEAD, both));
		Assert.equals(SRC_HEAD, triviaWrite(HEAD_BREAK, both));
		Assert.equals(HEAD_WIDE_SPLIT, triviaWrite(SRC_HEAD_WIDE, both));
	}

	private inline function triviaWrite(src: String, config: String): String {
		return HxWriteFixture.triviaWrite(src, config);
	}

	/**
	 * The test config with `wrapping.ternarySimpleBranches` and `wrapping.ternarySimpleHead` set (absent for null) and
	 * `extra` `wrapping` members before the line width.
	 */
	private static function config(simpleBranches: Null<String>, simpleHead: Null<String>, extra: String = ''): String {
		final branches: String = simpleBranches == null ? '' : '"ternarySimpleBranches": "$simpleBranches", ';
		final head: String = simpleHead == null ? '' : '"ternarySimpleHead": "$simpleHead", ';
		return '{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {$branches$head$extra"maxLineLength": 140}}';
	}

	/** Both keys at `oneLine` and `wrapping.ternarySimpleBranchesMaxWeight` at `cap`. */
	private static function capped(cap: Int): String {
		return config('oneLine', 'oneLine', '"ternarySimpleBranchesMaxWeight": $cap, ');
	}

}
