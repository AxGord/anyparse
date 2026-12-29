package anyparse.grammar.haxe.query;

import anyparse.grammar.haxe.expr.HxExpr;
import anyparse.grammar.haxe.stmt.HxCasePattern;
import anyparse.grammar.haxe.stmt.HxCasePatternBody;
import anyparse.grammar.haxe.stmt.HxStatement;
import anyparse.grammar.haxe.stmt.HxSwitchCase;
import anyparse.grammar.haxe.trivia.Pairs.Converters;
import anyparse.grammar.haxe.trivia.Pairs.HxCasePatternBodyT;
import anyparse.grammar.haxe.trivia.Pairs.HxConditionalStmtT;
import anyparse.grammar.haxe.trivia.Pairs.HxExprT;
import anyparse.grammar.haxe.trivia.Pairs.HxFnBodyT;
import anyparse.grammar.haxe.trivia.Pairs.HxStatementT;
import anyparse.grammar.haxe.trivia.Pairs.HxSwitchCaseT;
import anyparse.runtime.Trivial;

using Lambda;

/** One case of a switch: its patterns, the wildcard after them where it is the `closing` one, and the statements it runs. */
typedef CaseArm = { final patterns: Array<HxExprT>; final body: Array<Trivial<HxStatementT>>; final closing: Bool; }

/** Where the statement a case body copied from source ends in has its terminator. */
enum CaseBodyEnd {

	/** At the end of the body: nothing is left to close. */
	Terminated;

	/** Nowhere, or in the branches of a region the grammar reads as statements: what is open is closed. */
	Open;

	/** In every branch of a region the grammar holds as raw text: a terminator after the region would be one too many. */
	InBranches;

}

/**
 * Typed trivia-mode Haxe `switch` nodes, statement and expression alike, made from their parts as `HaxeNodes` makes the
 * others: the one answer to "how is a Haxe switch and the body of its case built as typed nodes".
 */
@:nullSafety(Strict) final class HaxeSwitchNodes {

	/** `switch subject { case [binders]: matched; case _: otherwise; }`: a list matched against one exact length. */
	public static function listMatchExpr(subject: HxExprT, binders: Array<String>, matched: HxExprT, otherwise: HxExprT): HxExprT {
		final shape: HxExprT = Converters.rawToPaired_HxExpr(HxExpr.ArrayExpr(binders.map(binder -> HxExpr.IdentExpr(binder))));
		final arms: Array<CaseArm> = [
			{ patterns: [shape], body: [HaxeDeclarationNodes.bare(HaxeNodes.exprStmt(matched))], closing: false },
			{ patterns: [], body: [HaxeDeclarationNodes.bare(HaxeNodes.exprStmt(otherwise))], closing: true }
		];
		return filledExpr(HxExpr.SwitchExprBare({ expr: HxExpr.BoolLit(true), cases: rawCases(arms) }), subject, arms);
	}

	/**
	 * The statement running the body of the first of `arms` that matches `subject`: an array literal stands bare, any other
	 * value in parentheses.
	 */
	public static function switchStmt(subject: HxExprT, arms: Array<CaseArm>): HxStatementT {
		final placeholder: HxExpr = HxExpr.BoolLit(true);
		final cases: Array<HxSwitchCase> = rawCases(arms);
		final raw: HxStatement = switch subject {
			case ArrayExpr(_, _, _, _, _, _): HxStatement.SwitchStmtBare({ expr: placeholder, cases: cases });
			case _: HxStatement.SwitchStmt({ expr: placeholder, cases: cases });
		};
		final made: HxStatementT = Converters.rawToPaired_HxStatement(raw);
		switch made {
			case SwitchStmt(stmt):
				stmt.expr = subject;
				fillCases(stmt.cases, arms);
			case SwitchStmtBare(stmt):
				stmt.expr = subject;
				fillCases(stmt.cases, arms);
			case _:
		}
		return made;
	}

	/**
	 * The statements `text` spells, one or a run, as the body of a case: the last one closed where `end` leaves it open, as a
	 * branch copied from before an `else` is. Null when it holds none, closes on a comment no statement carries, or needs a
	 * terminator where the branches of a raw region already have theirs.
	 */
	public static function caseBodyOf(text: String, end: CaseBodyEnd): Null<Array<Trivial<HxStatementT>>> {
		return switch HaxeNodes.runOf(text) {
			case BlockStmt(stmts, null, _, _, [], _) if (stmts.length > 0):
				switch end {
					case Terminated: stmts;
					case Open: closed(stmts);
					case InBranches: endsOpen(stmts) ? null : stmts;
				}
			case _: null;
		};
	}

	/** `switchStmt` as a value: the one the body of the matching arm ends in. */
	public static function switchExpr(subject: HxExprT, arms: Array<CaseArm>): HxExprT {
		final placeholder: HxExpr = HxExpr.BoolLit(true);
		final cases: Array<HxSwitchCase> = rawCases(arms);
		return filledExpr(
			switch subject {
				case ArrayExpr(_, _, _, _, _, _): HxExpr.SwitchExprBare({ expr: placeholder, cases: cases });
				case _: HxExpr.SwitchExpr({ expr: placeholder, cases: cases });
			},
			subject, arms
		);
	}

	/** `statement` with the terminator its tail may lack written: its own, or the one of the branch or the body it ends in. */
	private static function terminated(statement: HxStatementT): HxStatementT {
		switch statement {
			case ExprStmt(expr, _):
				return ExprStmt(expr, true);
			case ReturnStmt(value, _, afterKw, kwLeading):
				return ReturnStmt(value, true, afterKw, kwLeading);
			case VarStmt(decl, _):
				return VarStmt(decl, true);
			case FinalStmt(decl, _):
				return FinalStmt(decl, true);
			case StaticVarStmt(decl, _):
				return StaticVarStmt(decl, true);
			case StaticFinalStmt(decl, _):
				return StaticFinalStmt(decl, true);
			case Conditional(inner) if (hasClosedBranch(inner)):
				for (branch in branchesOf(inner)) closeLast(branch);
			case CondSpliceStmt(inner):
				inner.tail = terminated(inner.tail);
			case OrphanElseStmt(stmt):
				return OrphanElseStmt(terminated(stmt));
			case MetaStmt(inner):
				inner.stmt = terminated(inner.stmt);
			case IfStmt(stmt):
				final otherwise: Null<HxStatementT> = stmt.elseBody;
				if (otherwise == null) {
					stmt.thenBody = terminated(stmt.thenBody);
					if (isRegion(stmt.thenBody)) stmt.thenBodyTrailPresent = true;
				} else {
					stmt.elseBody = terminated(otherwise);
					if (isRegion(otherwise)) stmt.elseBodyTrailPresent = true;
				}
			case ForStmt(stmt):
				stmt.body = terminated(stmt.body);
				if (isRegion(stmt.body)) stmt.bodyTrailPresent = true;
			case WhileStmt(stmt):
				stmt.body = terminated(stmt.body);
				if (isRegion(stmt.body)) stmt.bodyTrailPresent = true;
			case TryCatchStmt(stmt):
				for (clause in stmt.catches.slice(-1)) {
					final body: Null<HxStatementT> = clause.node.body;
					if (body == null) continue;
					clause.node.body = terminated(body);
					if (isRegion(body)) clause.node.bodyTrailPresent = true;
				}
			case LocalFnStmt(decl), LocalInlineFnStmt(decl):
				switch decl.body {
					case ExprBody(expr, _): decl.body = HxFnBodyT.ExprBody(expr, true);
					case _:
				}
			case _:
		}
		return statement;
	}

	/**
	 * Whether `statement` is or ends in a region of statements a terminator
	 * after it closes: one whose every branch ends in its own needs none.
	 */
	private static function isRegion(statement: HxStatementT): Bool {
		return switch statement {
			case Conditional(_), CondSemiAssignStmt(_): isOpen(statement);
			case CondSpliceStmt(inner): isRegion(inner.tail);
			case OrphanElseStmt(stmt): isRegion(stmt);
			case MetaStmt(inner): isRegion(inner.stmt);
			case _: false;
		};
	}

	/** One plain case per arm, its patterns placeholders and its body empty, for `fillCases` to fill once lifted. */
	private static function rawCases(arms: Array<CaseArm>): Array<HxSwitchCase> {
		final wildcard: HxCasePattern = { expr: HxCasePatternBody.Wildcard, guard: null };
		return [
			for (arm in arms)
				HxSwitchCase.CaseBranch({
					patterns: [ for (_ in arm.patterns) { expr: HxCasePatternBody.Plain(HxExpr.BoolLit(true)), guard: null } ].concat(
						arm.closing ? [wildcard] : []
					),
					body: []
				})
		];
	}

	/** Puts the patterns and the body of each of `arms` into the case `rawCases` made for it. */
	private static function fillCases(cases: Array<Trivial<HxSwitchCaseT>>, arms: Array<CaseArm>): Void {
		for (i => arm in arms) switch cases[i].node {
			case CaseBranch(branch):
				for (j => pattern in arm.patterns) branch.patterns[j].node.expr = HxCasePatternBodyT.Plain(pattern);
				branch.body = arm.body;
			case _:
		}
	}

	/**
	 * The statements of a case body with the terminator the last one lacks written. A case body has no separator of its own, so
	 * a region of bare branches is followed by an empty statement.
	 */
	private static function closed(stmts: Array<Trivial<HxStatementT>>): Array<Trivial<HxStatementT>> {
		closeLast(stmts);
		return isRegion(stmts[stmts.length - 1].node) ? stmts.concat([HaxeDeclarationNodes.bare(HxStatementT.EmptyStmt)]) : stmts;
	}

	/** Whether the tail of `statement` stands without its terminator; a region does when the last statement of any branch does. */
	private static function isOpen(statement: HxStatementT): Bool {
		return switch statement {
			case ExprStmt(_, present), ReturnStmt(_, present, _, _), VarStmt(_, present), FinalStmt(_, present), StaticVarStmt(_, present),
				StaticFinalStmt(_, present):
				!present;
			case LocalFnStmt(decl), LocalInlineFnStmt(decl): decl.body.match(ExprBody(_, false));
			case IfStmt(stmt):
				final otherwise: Null<HxStatementT> = stmt.elseBody;
				otherwise == null
					? stmt.thenBodyTrailPresent != true && isOpen(stmt.thenBody)
					: stmt.elseBodyTrailPresent != true && isOpen(otherwise);
			case ForStmt(stmt):
				stmt.bodyTrailPresent != true && isOpen(stmt.body);
			case WhileStmt(stmt):
				stmt.bodyTrailPresent != true && isOpen(stmt.body);
			case TryCatchStmt(stmt): stmt.catches.slice(-1).exists(clause -> {
				final body: Null<HxStatementT> = clause.node.body;
				return body != null && clause.node.bodyTrailPresent != true && isOpen(body);
			});
			case CondSpliceStmt(inner): isOpen(inner.tail);
			case OrphanElseStmt(stmt): isOpen(stmt);
			case MetaStmt(inner): isOpen(inner.stmt);
			case Conditional(inner): branchesOf(inner).exists(endsOpen);
			case CondSemiAssignStmt({ value: CondSemiRegion(region) }):
				[region.body, region.elseBody].concat(region.elseifs.map(clause -> clause.node.body)).exists(endsOpen);
			case _: false;
		};
	}

	/**
	 * Whether the last of `stmts` stands without its terminator; an empty run has none to lack.
	 */
	private static function endsOpen(stmts: Array<Trivial<HxStatementT>>): Bool {
		return stmts.slice(-1).exists(last -> !last.sepAfter && isOpen(last.node));
	}

	/** The switch expression `raw`, its cases made by `rawCases`, over `subject` and with `arms` in them. */
	private static function filledExpr(raw: HxExpr, subject: HxExprT, arms: Array<CaseArm>): HxExprT {
		final made: HxExprT = Converters.rawToPaired_HxExpr(raw);
		switch made {
			case SwitchExpr(stmt):
				stmt.expr = subject;
				fillCases(stmt.cases, arms);
			case SwitchExprBare(stmt):
				stmt.expr = subject;
				fillCases(stmt.cases, arms);
			case _:
		}
		return made;
	}

	/** The statements of each branch `region` spells. */
	private static function branchesOf(region: HxConditionalStmtT): Array<Array<Trivial<HxStatementT>>> {
		return [region.body, region.elseBody ?? []].concat(region.elseifs.map(clause -> clause.node.body));
	}

	/** Whether a branch of `region` ends its own statement: a terminator after the region would then be a second one for it. */
	private static function hasClosedBranch(region: HxConditionalStmtT): Bool {
		return branchesOf(region).exists(branch -> branch.length > 0 && !endsOpen(branch));
	}

	/** Closes the last of `stmts` when it lacks its terminator; a region of bare branches takes the separator after it. */
	private static function closeLast(stmts: Array<Trivial<HxStatementT>>): Void {
		if (!endsOpen(stmts)) return;
		final last: Trivial<HxStatementT> = stmts[stmts.length - 1];
		last.node = terminated(last.node);
		if (isRegion(last.node)) last.sepAfter = true;
	}

}
