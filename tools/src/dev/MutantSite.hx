package dev;

import anyparse.core.ContentHash;
import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.query.ArmTypePath;
import anyparse.query.Engine;
import anyparse.query.QueryNode;
import anyparse.query.Selector;
import haxe.ds.Either;
import sys.io.File;

/** The member and the node inside it that one mutant changed: `<Type>#<member>@<Kind>:<index>`. */
typedef MutantAddress = {

	/** The type path an arm's `type` spells. */
	final type: String;

	/** A method of that type. */
	final member: String;

	/** `<Kind>:<index>` — the `index`-th node of grammar kind `Kind` under the member, in document order, from 0. */
	final site: String;

};

/**
 * The one answer to "which node of a member does an accepted mutant stand for, and what is it": an address
 * (`<Type>#<member>@<Kind>:<index>`) the survivor listing and `dev mutant-accept` share, the node it names in the tree
 * today, and a hash of that node's STRUCTURE (kinds, names, declared types, children; no spans), so a whitespace or comment edit
 * leaves the hash alone and an edit of the node's meaning changes it.
 */
@:nullSafety(Strict)
final class MutantSite {

	/** Separates the type from the member in an address. */
	private static final MEMBER_MARK: String = '#';

	/** Separates the member from the site in an address. */
	private static final SITE_MARK: String = '@';

	/** Separates the kind from the index in a site. */
	private static final INDEX_MARK: String = ':';

	/** The address as `parse` reads it. */
	public static inline function spell(address: MutantAddress): String {
		return address.type + MEMBER_MARK + address.member + SITE_MARK + address.site;
	}

	/** The address `text` spells; Left names what is wrong with it. */
	public static function parse(text: String): Either<String, MutantAddress> {
		final atMember: Int = text.indexOf(MEMBER_MARK);
		final atSite: Int = text.indexOf(SITE_MARK);
		if (atMember <= 0 || atSite <= atMember + 1 || atSite == text.length - 1) return Left(shapeComplaint(text));
		final site: String = text.substr(atSite + 1);
		return switch siteIndex(site) {
			case null: Left(shapeComplaint(text));
			case _: Right({ type: text.substring(0, atMember), member: text.substring(atMember + 1, atSite), site: site });
		}
	}

	/**
	 * The node `address` names in the tree rooted at `tree` (a checkout), parsed from the type's own file; `parsed` keeps one parse
	 * per file across calls. Left names the missing file, a member that is gone or declared twice, or a site that is no longer there.
	 */
	public static function node(tree: String, address: MutantAddress, parsed: Map<String, QueryNode>): Either<String, QueryNode> {
		final file: Null<String> = MutationArm.fileOf(tree, address.type);
		if (file == null) return Left('${address.type} is a module of no source root');
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final cached: Null<QueryNode> = parsed[file];
		final root: QueryNode = cached ?? plugin.parseFile(File.getContent('$tree/$file'));
		parsed[file] = root;
		final memberSelector: String = ArmTypePath.select(address.type, 'FnMember:${address.member}');
		final members: Array<QueryNode> = Engine.select(root, Selector.parse(memberSelector), plugin.selectKindEquivalence());
		if (members.length != 1)
			return Left('$file holds ${members.length} "$memberSelector" nodes — the record needs the member to be declared once');
		final index: Null<Int> = siteIndex(address.site);
		if (index == null) return Left('the site "${address.site}" is not <Kind>:<index>');
		final kind: String = address.site.substring(0, address.site.lastIndexOf(INDEX_MARK));
		final sites: Array<QueryNode> = Engine.select(root, Selector.parse('$memberSelector >> $kind'), plugin.selectKindEquivalence());
		final site: Null<QueryNode> = sites[index];
		return site == null ? Left('${address.member} holds ${sites.length} $kind nodes, none at index $index') : Right(site);
	}

	/** The md5 of `node`'s structure, hex. */
	public static function hash(node: QueryNode): String {
		final out: StringBuf = new StringBuf();
		dump(node, out);
		return ContentHash.md5(out.toString());
	}

	/** The index a site `<Kind>:<index>` spells, null when it spells none. */
	private static function siteIndex(site: String): Null<Int> {
		final at: Int = site.lastIndexOf(INDEX_MARK);
		if (at <= 0) return null;
		final index: Null<Int> = Std.parseInt(site.substr(at + 1));
		return index == null || index < 0 || Std.string(index) != site.substr(at + 1) ? null : index;
	}

	private static function shapeComplaint(text: String): String {
		return '"$text" is not <Type>${MEMBER_MARK}<member>${SITE_MARK}<Kind>${INDEX_MARK}<index>';
	}

	/** One node as a parenthesised form: its kind, name, declared type and children, each in order. */
	private static function dump(node: QueryNode, out: StringBuf): Void {
		out.add('(${node.kind}');
		final name: Null<String> = node.name;
		if (name != null) out.add(' "${name.split('"').join('\\"')}"');
		final type: Null<QueryNode> = node.type;
		if (type != null) {
			out.add(' :');
			dump(type, out);
		}
		for (child in node.children) dump(child, out);
		out.add(')');
	}

}
