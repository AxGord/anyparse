package anyparse.check.common.design;

import anyparse.check.common.design.CallbackScan.Accumulation;
import anyparse.check.common.design.CallbackScan.CallbackSeams;

using anyparse.util.Groups;

/** A lambda's one parameter and its body with every wrapper peeled off. */
private typedef LambdaParts = { final param: String; final body: QueryNode; };

/**
 * The one answer to "what does a callback lambda do with its parameter": store it into a local of the function around
 * the call, or hand it (each element of it, under a loop over it) to a method of such a local.
 */
@:nullSafety(Strict) final class CallbackLambda {

	/** Whether `node` is a lambda that only stores its parameter into a local, or only hands it to a method of one. */
	public static function isSetter(node: QueryNode, seams: CallbackSeams): Bool {
		return seams.lambdas.contains(node.kind) && (storedLocal(node, seams) != null || accumulationOf(node, seams) != null);
	}

	/** The local `lambda` stores its one parameter into, when its whole body is that assignment; else null. */
	public static function storedLocal(lambda: QueryNode, seams: CallbackSeams): Null<String> {
		final parts: Null<LambdaParts> = partsOf(lambda, seams);
		final sides: Array<QueryNode> = parts == null || parts.body.kind != seams.assign ? [] : parts.body.children;
		if (parts == null || sides.length != 2) return null;
		final target: QueryNode = sides[0];
		final value: QueryNode = sides[1];
		return target.kind == seams.ident && value.kind == seams.ident && value.name == parts.param && target.name != parts.param
			? target.name : null;
	}

	/**
	 * What a lambda whose whole body hands its one parameter to a method of a local runs (`acc.push(x)`), or hands each
	 * element of it under a loop over it (`for (e in x) acc.push(e)`); a method reference of a local (`acc.push`) is that
	 * lambda abbreviated. Else null.
	 */
	public static function accumulationOf(lambda: QueryNode, seams: CallbackSeams): Null<Accumulation> {
		final referenced: Null<String> = referencedLocal(lambda, seams);
		if (referenced != null) return {
			local: referenced,
			body: lambda,
			use: null,
			each: null
		};
		final parts: Null<LambdaParts> = partsOf(lambda, seams);
		if (parts == null) return null;
		final body: QueryNode = parts.body;
		final param: String = parts.param;
		// a loop over the parameter hands each element on under the loop's binder
		final loop: Bool = seams.loops.contains(body.kind) && body.children.length == 2;
		final use: Null<QueryNode> = loop ? body.children[0] : body.children[1];
		final handed: Null<String> = loop ? body.name : param;
		final call: Null<QueryNode> = loop ? innermost(body.children[1], seams) : body;
		final local: Null<String> = call == null || handed == null ? null : receiverOf(call, handed, seams);
		return use == null || local == null || local == param || use.kind != seams.ident || use.name != param ? null : {
			local: local,
			body: body,
			use: use,
			each: loop ? call : null
		};
	}

	/** The local whose method `node` names as a function value (`acc.push`), or null when `node` is no such reference. */
	public static function referencedLocal(node: QueryNode, seams: CallbackSeams): Null<String> {
		final owner: Null<QueryNode> = node.children[0];
		return node.kind == seams.access && node.children.length == 1 && owner != null && owner.kind == seams.ident ? owner.name : null;
	}

	/**
	 * Whether `node` in `tree` may be a setter: a lambda only storing its parameter or handing it to a method of a local, or a
	 * method reference of a local the function around it declares, the same hand-on abbreviated.
	 */
	public static function isSetterIn(node: QueryNode, tree: QueryNode, seams: CallbackSeams): Bool {
		if (isSetter(node, seams)) return true;
		final local: Null<String> = referencedLocal(node, seams);
		final fn: Null<QueryNode> = local == null ? null : CallbackScan.enclosing(node, tree, seams.nested.concat(seams.functions));
		var declared: Bool = false;
		if (fn != null) CallbackScan.walk(fn, n -> if (n.name == local && seams.locals.contains(n.kind)) declared = true);
		return declared;
	}

	/** Whether `node` is a lambda whose body holds nothing to run: calling it does nothing. */
	public static function isIdle(node: QueryNode, seams: CallbackSeams): Bool {
		return seams.lambdas.contains(node.kind) && node.children[node.children.length - 1].children.length == 0;
	}

	/** Whether `node` only wraps its one child: an expression body, a block or a statement of one. */
	private static function wraps(node: QueryNode, seams: CallbackSeams): Bool {
		return node.children.length == 1
			&& (seams.expressionBodies.contains(node.kind) || seams.blocks.contains(node.kind) || node.kind == seams.statement);
	}

	/** `node` with every wrapper holding it alone peeled off. */
	private static function innermost(node: Null<QueryNode>, seams: CallbackSeams): Null<QueryNode> {
		var at: Null<QueryNode> = node;
		while (true) {
			final held: Null<QueryNode> = at;
			if (held == null || !wraps(held, seams)) return held;
			at = held.children[0];
		}
	}

	/** The local whose method `call` hands the one value named `handed` to, or null. */
	private static function receiverOf(call: QueryNode, handed: String, seams: CallbackSeams): Null<String> {
		final head: Null<QueryNode> = call.children[0];
		final owner: Null<QueryNode> = head?.children[0];
		final arg: Null<QueryNode> = call.children[1];
		return call.kind == seams.call && call.children.length == 2 && head != null && head.kind == seams.access
			&& head.children.length == 1 && owner != null && owner.kind == seams.ident && owner.name != handed && arg != null
			&& arg.kind == seams.ident && arg.name == handed
			? owner.name : null;
	}

	/** The name of `lambda`'s one parameter and its body with every wrapper peeled off, or null when it binds other than one. */
	private static function partsOf(lambda: QueryNode, seams: CallbackSeams): Null<LambdaParts> {
		final params: Array<QueryNode> = CallbackScan.paramsOf(lambda, seams);
		final param: Null<String> = params.length == 1 ? params[0].name : null;
		final body: Null<QueryNode> = innermost(lambda.children[lambda.children.length - 1], seams);
		return param == null || body == null ? null : { param: param, body: body };
	}

}
