package anyparse.check.common.design;

import anyparse.check.common.design.CallbackScan.CallSite;
import anyparse.check.common.design.CallbackScan.CallbackPassing;
import anyparse.check.common.design.CallbackScan.CallbackSeams;
import anyparse.check.common.design.CallbackScan.CallbackSlot;
import anyparse.check.common.design.CallbackScan.Callee;
import anyparse.check.common.design.CallbackScan.DeclaredCallback;
import anyparse.check.common.design.CallbackScan.ParsedUnit;
import anyparse.ds.Set;
import anyparse.query.CallGraph;
import anyparse.query.ShapeVocab;
import haxe.ds.Either;

using anyparse.util.Arrays;

/** A function of the project whose every return is a structure value, and those values. */
typedef OptionsFactory = { final fn: Callee; final values: Array<QueryNode>; };

/** The field each value of `factory` fills with its parameter `param`, the one at `index`, and uses it for nothing else. */
typedef FactoryRoute = {
	final factory: OptionsFactory;
	final param: QueryNode;
	final index: Int;
	final elements: Array<QueryNode>;
};

/** A call of a factory that builds options for no caller, and the argument it hands the parameter of the callback, if any. */
typedef FactoryUser = { final site: CallSite; final handed: Null<QueryNode>; };

/** What a fold takes out of a factory for one callback: its route, and its calls that build options for no caller. */
typedef FactoryPlan = { final route: FactoryRoute; final users: Array<FactoryUser>; };

/**
 * The one answer to "which callback does a call pass when a function builds its options": a factory, a function of the
 * project whose every return is a structure value, hands the parameter it fills a field with on to that field, so the
 * argument the factory's own call carries for the parameter is the callback.
 */
@:nullSafety(Strict) final class CallbackFactory {

	/** What `site`'s call passes for `slot`, read through the factory building its options when its call is that argument. */
	public static function passingOf(
		site: CallSite, slot: CallbackSlot, graph: CallGraph, bindings: CallbackArguments, seams: CallbackSeams
	): CallbackPassing {
		final arg: Null<QueryNode> = site.call.children[slot.index + 1];
		if (arg == null) return Omitted;
		if (!slot.field) return givenAs(arg, site.call, arg);
		final options: QueryNode = arg;
		if (options.kind != seams.objectLiteral) return switch routeOf(site, slot, graph, seams) {
			case Left(passing): passing;
			case Right(route): handedTo(route, { unit: site.unit, call: options, callee: route.factory.fn }, bindings);
		};
		final field: Null<QueryNode> = fieldNamed(arg, slot.slot);
		return field == null ? Omitted : givenAs(field, arg, field.children[0]);
	}

	/**
	 * The route of `slot` through the factory whose call is the options of `site`'s call; else what the call passes: no
	 * callback, one the factory binds itself, or options the fold cannot read through a factory.
	 */
	public static function routeOf(
		site: CallSite, slot: CallbackSlot, graph: CallGraph, seams: CallbackSeams
	): Either<CallbackPassing, FactoryRoute> {
		final arg: Null<QueryNode> = site.call.children[slot.index + 1];
		if (arg == null) return Left(Omitted);
		final found: Null<OptionsFactory> = factoryOf(site.unit, arg, graph, seams);
		if (found == null) return Left(Opaque(shapeOf(arg, seams)));
		final factory: OptionsFactory = found;
		final label: String = labelOf(factory);
		if (!buildsOptions(factory, site, slot, graph, seams)) return Left(Opaque('a call of \'$label\', which declares another type'));
		final elements: Array<QueryNode> = [ for (value in factory.values) {
			final field: Null<QueryNode> = fieldNamed(value, slot.slot);
			if (field != null) field;
		} ];
		if (elements.length == 0) return Left(Omitted);
		final params: Array<QueryNode> = CallbackScan.paramsOf(factory.fn.fn, seams);
		final filled: Array<Int> = elements.map(e -> paramFilling(e, params, seams)).distinct();
		if (filled.foreach(i -> i < 0)) return Left(Bound);
		if (filled.length != 1 || elements.length != factory.values.length)
			return Left(Opaque('a call of \'$label\', whose returns fill \'${slot.slot}\' differently'));
		final param: QueryNode = params[filled[0]];
		if (!isCallback(param, factory.fn.unit.source, seams))
			return Left(Opaque('a call of \'$label\', whose parameter \'${param.name}\' is not written as a function of one parameter'));
		if (usedElsewhere(factory.fn.fn, param, elements, seams))
			return Left(Opaque('a call of \'$label\', which uses its parameter \'${param.name}\' for more than \'${slot.slot}\''));
		return Right({
			factory: factory,
			param: param,
			index: filled[0],
			elements: elements
		});
	}

	/** The names of the fields the options `arg` in `unit` holds: the structure it is, or each one the factory it calls returns. */
	public static function fieldsOf(unit: ParsedUnit, arg: QueryNode, graph: CallGraph, seams: CallbackSeams): Array<String> {
		final values: Array<QueryNode> = arg.kind == seams.objectLiteral ? [arg] : factoryOf(unit, arg, graph, seams)?.values ?? [];
		return values.flatMap(v -> v.children.map(f -> f.name ?? '')).distinct();
	}

	/** `Type.function` of `factory`. */
	public static function labelOf(factory: OptionsFactory): String {
		return '${factory.fn.ownerName}.${factory.fn.name}';
	}

	/**
	 * The names the factories among `names` tie to them in `units`: each factory's own, the fields it fills with a callback
	 * parameter, and the functions called with its value.
	 */
	public static function tiedTo(units: Array<ParsedUnit>, names: Set<String>, seams: CallbackSeams): Array<String> {
		final factories: Map<String, Array<String>> = heldIn(units, names, seams);
		final out: Array<String> = [ for (name => fields in factories) for (tied in fields.concat([name])) tied ];
		for (unit in units)
			CallbackScan.walk(unit.tree, node -> if (takesValue(node, factories, seams)) out.push(node.children[0]?.name ?? ''));
		return out;
	}

	/**
	 * The functions declared in `units` that build an options structure around a callback parameter of their own, each with the
	 * fields it fills so, when its name or one of those fields is in `names`.
	 */
	private static function heldIn(units: Array<ParsedUnit>, names: Set<String>, seams: CallbackSeams): Map<String, Array<String>> {
		final out: Map<String, Array<String>> = [];
		for (unit in units) CallbackScan.walk(unit.tree, node -> {
			final name: Null<String> = node.name;
			if (name == null) return;
			final callbacks: Array<QueryNode> = CallbackScan.paramsOf(node, seams).filter(p -> isCallback(p, unit.source, seams));
			final fields: Array<String> = [
				for (param in callbacks)
					for (value in structuresOf(node, seams))
						for (field in value.children)
							if (paramFilling(field, [param], seams) == 0) field.name ?? ''
			];
			if (fields.length > 0 && (names.has(name) || fields.exists(f -> names.has(f)))) out[name] = (out[name] ?? []).concat(fields);
		});
		return out;
	}

	/** Whether `node` is a call handing the value of one of `factories` on: the function it names may take the options built there. */
	private static function takesValue(node: QueryNode, factories: Map<String, Array<String>>, seams: CallbackSeams): Bool {
		return node.kind == seams.call && node.children.slice(1).exists(a -> factories.exists(a.children[0]?.name ?? ''));
	}

	/** The factory `arg` in `unit` calls, or null when it is no call of one. */
	private static function factoryOf(unit: ParsedUnit, arg: QueryNode, graph: CallGraph, seams: CallbackSeams): Null<OptionsFactory> {
		final callee: Null<Callee> = CallbackScan.calleeOf(graph, unit, arg, seams);
		if (callee == null) return null;
		final fn: Callee = callee;
		final values: Array<QueryNode> = structuresOf(fn.fn, seams);
		return values.length == 0 ? null : { fn: fn, values: values };
	}

	/**
	 * The structure value each return of `fn` hands back; none when one hands back anything else, or a structure holding more
	 * than plain fields, such as a conditional region.
	 */
	private static function structuresOf(fn: QueryNode, seams: CallbackSeams): Array<QueryNode> {
		final exits: Array<QueryNode> = CallbackFold.returnsOf(fn, seams, ShapeVocab.returnKinds(seams.shape));
		final values: Array<QueryNode> = exits.flatMap(e -> e.children)
			.filter(v -> v.kind == seams.objectLiteral && v.children.foreach(f -> f.kind == seams.objectField));
		return values.length == exits.length ? values : [];
	}

	/** Whether `factory` declares the very options type the function of `site` takes: the one declaring the field of `slot`. */
	private static function buildsOptions(
		factory: OptionsFactory, site: CallSite, slot: CallbackSlot, graph: CallGraph, seams: CallbackSeams
	): Bool {
		final taken: Null<QueryNode> = CallbackScan.paramsOf(site.callee.fn, seams)[slot.index]?.type;
		final built: Null<QueryNode> = factory.fn.fn.children.find(c -> seams.types.contains(c.kind));
		final wanted: Null<DeclaredCallback> = CallbackScan.fieldOf(taken, slot.slot, site.callee.unit, graph, seams);
		final given: Null<DeclaredCallback> = CallbackScan.fieldOf(built, slot.slot, factory.fn.unit, graph, seams);
		return wanted != null && given != null && wanted.field == given.field;
	}

	private static function fieldNamed(value: QueryNode, name: String): Null<QueryNode> {
		return value.children.find(c -> c.name == name);
	}

	/** Which of `params` the structure field `field` holds as its whole value, or -1. */
	private static function paramFilling(field: QueryNode, params: Array<QueryNode>, seams: CallbackSeams): Int {
		final value: Null<QueryNode> = field.children[0];
		return value?.kind == seams.ident ? params.findIndex(p -> p.name == value?.name) : -1;
	}

	/** Whether the parameter `param`, declared in `source`, is written as a function of one parameter. */
	private static function isCallback(param: QueryNode, source: String, seams: CallbackSeams): Bool {
		return CallbackScan.handedTypeOf(source, param.type, seams) != null;
	}

	/** Whether `fn` names its parameter `param`, or binds that name again, anywhere but as the value of `elements`. */
	private static function usedElsewhere(fn: QueryNode, param: QueryNode, elements: Array<QueryNode>, seams: CallbackSeams): Bool {
		final own: Array<QueryNode> = elements.map(e -> e.children[0]).concat([param]);
		var used: Bool = false;
		CallbackScan.walk(fn, node -> {
			// a structure's key and a member read name no local
			if (node.name == param.name && node.kind != seams.objectField && node.kind != seams.access && !own.contains(node)) used = true;
		});
		return used;
	}

	/** What `arg`, options no factory builds, is, for a reason. */
	private static function shapeOf(arg: QueryNode, seams: CallbackSeams): String {
		return if (arg.kind == seams.call)
			'a call of \'${arg.children[0]?.name}\', which is no project function returning only structure values'
		else if (arg.kind == seams.ident)
			'the value \'${arg.name}\', whose fields are not known there'
		else
			'a value that is no structure';
	}

	private static function givenAs(element: QueryNode, holder: QueryNode, value: QueryNode): CallbackPassing {
		return Given({ element: element, holder: holder, value: value });
	}

	/** What `building`, the call of the factory of `route`, hands the parameter filling the field. */
	private static function handedTo(route: FactoryRoute, building: CallSite, bindings: CallbackArguments): CallbackPassing {
		return switch bindings.at(building, route.index) {
			case Filled(argument): givenAs(argument, building.call, argument);
			case Unfilled: Omitted;
			case Unproved:
				Opaque('a call of \'${labelOf(route.factory)}\', and which argument fills \'${route.param.name}\' there is not known');
		};
	}

}
