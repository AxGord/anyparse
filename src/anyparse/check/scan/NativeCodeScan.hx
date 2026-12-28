package anyparse.check.scan;

import anyparse.query.MemberKinds;
import anyparse.query.StringFold.StringFoldSupport;
import anyparse.query.UnseenCode;

/**
 * Whether a node hands its text to the TARGET rather than to the Haxe typer: a call that pastes target code
 * (`UnseenCode.isSplice`) or calls a target intrinsic (`__cpp__`, `__js__`, … —
 * `StringFoldSupport.readsArgumentsAsSyntax`), or one of the `NATIVE_CODE_METAS`. Such text can name a
 * Haxe binding directly (`this->count`, `console.log(i)`), and neither the tree nor a masked text
 * scan sees it: the string argument is an inert literal to both. A check that deletes or renames a
 * binding must therefore read a carrier's RAW text for the name.
 */
@:nullSafety(Strict) final class NativeCodeScan {

	/**
	 * The metadata whose argument is TARGET code pasted into the generated output — text the Haxe
	 * typer never reads, so a name it spells is invisible to a `--no-output` oracle.
	 */
	private static final NATIVE_CODE_METAS: Array<String> = [
		'@:functionCode',
		'@:functionTailCode',
		'@:cppFileCode',
		'@:headerClassCode',
		'@:headerCode',
		'@:cppNamespaceCode'
	];

	/** Whether `node` is a native-code carrier (see the type doc); `fold` names the target intrinsics, null when the grammar has none. */
	public static function isCarrier(node: QueryNode, shape: RefShape, fold: Null<StringFoldSupport>): Bool {
		final name: Null<String> = node.name;
		if (MemberKinds.META_KINDS.contains(node.kind)) return name != null && NATIVE_CODE_METAS.contains(name);
		if (node.kind != shape.callKind || node.children.length == 0) return false;
		final callee: QueryNode = node.children[0];
		final intrinsic: Null<String> = callee.kind == shape.identKind ? callee.name : null;
		return UnseenCode.isSplice(node, shape) || (intrinsic != null && fold?.readsArgumentsAsSyntax(intrinsic) == true);
	}

}
