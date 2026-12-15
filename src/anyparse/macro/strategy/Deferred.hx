package anyparse.macro.strategy;

#if macro
import anyparse.core.CoreIR;
import anyparse.core.LoweringCtx;
import anyparse.core.RuntimeContrib;
import anyparse.core.ShapeTree;
import anyparse.core.Strategy;
import anyparse.macro.AnnotationKeys;
import haxe.macro.Context;

using anyparse.macro.MetaInspect;

/** Owns the annotations for queuing a parsed delimiter and draining its body at a later rule. */
class Deferred implements Strategy {

	public static inline final DECLARATION: String = 'deferred.project';
	public static inline final DRAIN: String = 'deferred.patterns';

	private static inline final DEFER_META: String = ':defer';
	private static inline final DRAIN_META: String = ':drainDeferred';

	public var name(default, null): String = 'Deferred';
	public var runsAfter(default, null): Array<String> = ['Re'];
	public var runsBefore(default, null): Array<String> = [];
	public var ownedMeta(default, null): Array<String> = [DEFER_META, DRAIN_META];
	public var runtimeContribution(default, null): RuntimeContrib = { ctxFields: [], helpers: [], cacheKeyContributors: [] };

	public function new() {}

	public function appliesTo(node: ShapeNode): Bool {
		return node.hasMeta(DEFER_META) || node.hasMeta(DRAIN_META);
	}

	public function annotate(node: ShapeNode, ctx: LoweringCtx): Void {
		if (
			node.annotations[AnnotationKeys.BASE_TYPE_PATH] == null
			|| node.annotations[AnnotationKeys.BASE_CTOR] != null
			|| node.annotations[AnnotationKeys.BASE_FIELD_NAME] != null
		)
			throw new haxe.macro.Expr.Error('Deferred body annotations belong on named grammar rules', Context.currentPos());
		if (node.hasMeta(DEFER_META)) {
			final args: Null<Array<String>> = node.readMetaStringArgs(DEFER_META);
			if (args == null || args.length != 1 || args[0].indexOf('.') < 0 || node.hasMeta(DRAIN_META))
				throw new haxe.macro.Expr.Error(
					'@:defer expects one qualified static projection on a declaration rule', Context.currentPos()
				);
			node.annotations[DECLARATION] = args[0];
		} else {
			final args: Null<Array<String>> = node.readMetaStringArgs(DRAIN_META);
			if (
				args == null
				|| (args.length != 2 && !(args.length == 3 && args[2] == 'recoverEof'))
				|| node.kind != Terminal
				|| node.hasMeta(':re')
				|| node.hasMeta(':scan')
			)
				throw new haxe.macro.Expr.Error(
					'@:drainDeferred expects a terminal and two patterns for the trigger and body records', Context.currentPos()
				);
			node.annotations[DRAIN] = args;
		}
	}

	public function lower(node: ShapeNode, ctx: LoweringCtx): Null<CoreIR> {
		return null;
	}

}
#end
