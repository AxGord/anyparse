package anyparse.macro;

#if macro
import anyparse.core.ShapeTree.ShapeNode;
import anyparse.macro.strategy.Deferred;
import haxe.macro.Context;
import haxe.macro.Expr;
import haxe.macro.ExprTools;

/** Emits deferred operations and couples cursor checkpoints to the deferred state on opted-in parsers. */
final class DeferredLowering {

	/** Deferred bodies use text entry points and need both declaration and drain rules. */
	public static function enabled(shape: ShapeBuilder.ShapeResult, binary: Bool): Bool {
		final declaration: Bool = Lambda.exists(shape.rules, node -> node.annotations[Deferred.DECLARATION] != null);
		final drain: Bool = Lambda.exists(shape.rules, node -> node.annotations[Deferred.DRAIN] != null);
		if (declaration != drain || (drain && binary))
			throw new Error('Deferred bodies require both declaration and drain rules in a text grammar', Context.currentPos());
		return drain;
	}

	/** One terminal consumes the trigger and reads grammar-delimited records until each queued delimiter. */
	public static function drainRule(node: ShapeNode, fnName: String, result: ComplexType, tolerant: Bool): Null<GeneratedRule> {
		final patterns: Null<Array<String>> = node.annotations[Deferred.DRAIN];
		if (patterns == null) return null;
		final trigger: String = '_trigger_${fnName}';
		final record: String = '_record_${fnName}';
		final acceptUnterminated: Bool = tolerant || patterns.length == 3;
		final body: Expr = macro return (anyparse.runtime.DeferredBodies.drain(
			ctx, $i{trigger}, $i{record}, $v{acceptUnterminated}
		): $result);
		return new GeneratedRule(fnName, result, body, [
			{ varName: trigger, pattern: patterns[0] },
			{ varName: record, pattern: patterns[1] }
		]);
	}

	/** Apply the user projection only as the rule returns, after alternatives and span construction. */
	public static function enqueueReturns(body: Expr, projection: String, result: ComplexType): Expr {
		return switch body.expr {
			case EReturn(value) if (value != null): macro return $e{enqueueValue(value, projection, result)};
			case EFunction(_, _): body;
			case _: ExprTools.map(body, child -> enqueueReturns(child, projection, result));
		};
	}

	/** Every rewind to a saved cursor restores the immutable state observed at that checkpoint. */
	public static function checkpoints(body: Expr, visible: Array<String>): Expr {
		return switch body.expr {
			case EBlock(steps):
				final scope: Array<String> = visible.copy();
				final mapped: Array<Expr> = [];
				for (step in steps) {
					mapped.push(checkpoints(step, scope));
					switch step.expr {
						case EVars(vars):
							for (v in vars) if (isCursor(v.expr)) {
								final local: String = '_deferredAt${v.name}';
								mapped.push(macro final $local = ctx.deferred);
								scope.push(v.name);
							}
						case _:
					}
				}
				{ expr: EBlock(mapped), pos: body.pos };
			case EBinop(OpAssign, target, { expr: EConst(CIdent(name)) }) if (isCursor(target) && visible.contains(name)):
				final local: String = '_deferredAt${name}';
				macro {
					$body;
					ctx.deferred = $i{local};
				};
			case _: ExprTools.map(body, child -> checkpoints(child, visible));
		};
	}

	/** Emit the declaration effect for a parsed value at the grammar reference boundary. */
	public static function enqueueValue(value: Expr, projection: String, result: ComplexType): Expr {
		final path: Array<String> = projection.split('.');
		return macro {
			final _deferredValue: $result = $value;
			anyparse.runtime.DeferredBodies.enqueue(ctx, $p{path}(_deferredValue));
			_deferredValue;
		};
	}

	private static function isCursor(expr: Null<Expr>): Bool {
		return expr != null && switch expr.expr {
			case EField({ expr: EConst(CIdent('ctx')) }, 'pos'): true;
			case _: false;
		};
	}

}
#end
