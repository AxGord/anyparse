package anyparse.grammar.haxe.query;

import anyparse.grammar.haxe.decl.HxAbstractClause;
import anyparse.grammar.haxe.decl.HxAnonField;
import anyparse.grammar.haxe.decl.HxAnonFieldBody;
import anyparse.grammar.haxe.decl.HxAnonMember;
import anyparse.grammar.haxe.decl.HxAnonVarBody;
import anyparse.grammar.haxe.decl.HxDecl;
import anyparse.grammar.haxe.decl.HxHeritageClause;
import anyparse.grammar.haxe.decl.HxMemberDecl;
import anyparse.grammar.haxe.meta.HxMetadata;
import anyparse.grammar.haxe.trivia.Pairs.Converters;
import anyparse.grammar.haxe.trivia.Pairs.HxAbstractClauseT;
import anyparse.grammar.haxe.trivia.Pairs.HxAnonFieldBodyT;
import anyparse.grammar.haxe.trivia.Pairs.HxAnonFieldT;
import anyparse.grammar.haxe.trivia.Pairs.HxAnonMemberT;
import anyparse.grammar.haxe.trivia.Pairs.HxAnonVarBodyT;
import anyparse.grammar.haxe.trivia.Pairs.HxClassMemberT;
import anyparse.grammar.haxe.trivia.Pairs.HxDeclT;
import anyparse.grammar.haxe.trivia.Pairs.HxExprT;
import anyparse.grammar.haxe.trivia.Pairs.HxHeritageClauseT;
import anyparse.grammar.haxe.trivia.Pairs.HxModuleT;
import anyparse.grammar.haxe.trivia.Pairs.HxTypeArgT;
import anyparse.grammar.haxe.trivia.Pairs.HxTypeRefT;
import anyparse.grammar.haxe.trivia.Pairs.HxTypeT;
import anyparse.grammar.haxe.types.HxType;
import anyparse.query.Constructs.TypeKind;
import anyparse.runtime.Trivial;

using StringTools;
using Lambda;

/**
 * Typed trivia-mode Haxe type declarations made from their parts: the one answer to "how is a Haxe type declaration's
 * header built as a typed node rather than spelled as text". A declaration that holds members is built around one
 * placeholder named `PROBE_NAME`, which a caller replaces by the members' own text; an alias is built whole, its fields
 * being nodes read from the text that states them.
 */
@:nullSafety(Strict)
final class HaxeDeclarationNodes {

	/** The name of the placeholder member or case a declaration is built holding. */
	public static final PROBE_NAME: String = '_v';

	/** The annotation that lets a structure value lack a field stated as a declaration. */
	private static final OPTIONAL_META: String = '@:optional';

	/** The text around one structure field that makes it a whole file. */
	private static final STRUCTURE_OPEN: String = 'typedef _T = {\n';

	private static final STRUCTURE_CLOSE: String = '\n}';

	/** The type that admits null beside the values of the type it wraps. */
	private static final NULLABLE: String = 'Null';

	/**
	 * The class or interface `name` of `kind` relating to the types of `heritage`, sealed when `sealed`, holding one variable
	 * named `PROBE_NAME`. Null for any other kind, or a sealed interface.
	 */
	public static function typeDecl(kind: TypeKind, name: String, heritage: Array<HxHeritageClauseT>, sealed: Bool): Null<HxDeclT> {
		final clauses: Array<HxHeritageClause> = [ for (_ in heritage) HxHeritageClause.ExtendsClause(HxType.DollarType(PROBE_NAME)) ];
		final members: Array<HxMemberDecl> = [{ meta: [], modifiers: [], member: null }];
		final raw: Null<HxDecl> = switch kind {
			case ClassType if (sealed): FinalDecl(ClassForm({
				name: name,
				typeParams: null,
				heritage: clauses,
				members: members
			}));
			case ClassType: ClassDecl({
				name: name,
				typeParams: null,
				heritage: clauses,
				members: members
			});
			case InterfaceType if (!sealed): InterfaceDecl({
				name: name,
				typeParams: null,
				heritage: clauses,
				members: members
			});
			case _: null;
		};
		if (raw == null) return null;
		final decl: HxDeclT = Converters.rawToPaired_HxDecl(raw);
		switch decl {
			case ClassDecl(type), FinalDecl(ClassForm(type), _):
				for (i => clause in heritage) type.heritage[i].node = clause;
				type.members[0].node.member = HaxeNodes.variable(PROBE_NAME, null, null);
			case InterfaceDecl(type):
				for (i => clause in heritage) type.heritage[i].node = clause;
				type.members[0].node.member = HaxeNodes.variable(PROBE_NAME, null, null);
			case _:
		}
		return decl;
	}

	/** The enumeration `name` holding one case named `PROBE_NAME`. */
	public static function enumDecl(name: String): HxDeclT {
		return Converters.rawToPaired_HxDecl(
			EnumDecl({ name: name, typeParams: null, ctors: [{ meta: [], ctor: SimpleCtor({ name: PROBE_NAME, returnType: null }) }] })
		);
	}

	/**
	 * The wrapper `name` over `underlying`, converting implicitly from each of `from` and to each of `to`, holding one
	 * variable named `PROBE_NAME`.
	 */
	public static function wrapperDecl(name: String, underlying: HxTypeT, from: Array<HxTypeT>, to: Array<HxTypeT>): HxDeclT {
		final placeholder: HxType = HxType.DollarType(PROBE_NAME);
		final decl: HxDeclT = Converters.rawToPaired_HxDecl(AbstractDecl({
			name: name,
			typeParams: null,
			underlyingType: placeholder,
			clauses: [ for (_ in from.concat(to)) HxAbstractClause.FromClause(placeholder) ],
			members: [{ meta: [], modifiers: [], member: null }]
		}));
		switch decl {
			case AbstractDecl(type):
				type.underlyingType = underlying;
				for (i => source in from) type.clauses[i].node = HxAbstractClauseT.FromClause(source);
				for (i => target in to) type.clauses[from.length + i].node = HxAbstractClauseT.ToClause(target);
				type.members[0].node.member = HaxeNodes.variable(PROBE_NAME, null, null);
			case _:
		}
		return decl;
	}

	/**
	 * The alias `name` of a structure extending each of `extensions` and holding `fields` in order. Once one field is stated
	 * as a declaration every field is, an optional one annotated so, since a structure states all its fields one way. Null
	 * when an extension is no named type. `spaced` opens the body with a blank line, as a declared class or enumeration opens
	 * its own, which keeps the structure one member per line.
	 */
	public static function aliasDecl(
		name: String, extensions: Array<HxTypeT>, fields: Array<Trivial<HxAnonMemberT>>, spaced: Bool
	): Null<HxDeclT> {
		final named: Array<HxTypeRefT> = [];
		for (extension in extensions) switch extension {
			case Named(ref):
				named.push(ref);
			case _:
				return null;
		}
		final declared: Bool = fields.exists(field -> !isShort(field.node));
		final decl: HxDeclT = Converters.rawToPaired_HxDecl(TypedefDecl(
			{ name: name, typeParams: null, type: HxType.Anon([ for (_ in 0...named.length + fields.length) placeholderField() ]) }
		));
		switch decl {
			case TypedefDecl(alias, _):
				switch alias.type {
					case Anon(members, _):
						for (i => ref in named) members[i].node.field = HxAnonFieldT.ExtendsField(ref);
						for (i => field in fields) {
							final member: Trivial<HxAnonMemberT> = members[named.length + i];
							member.node = declared ? asDeclaration(field.node) : field.node;
							member.leadingComments = field.leadingComments;
							member.blankAfterLeadingComments = field.blankAfterLeadingComments;
							member.leadingCommentsGlued = field.leadingCommentsGlued;
							// A field stated as a declaration ends on its own terminator, so no list separator follows it.
							member.sepAfter = !declared;
						}
						if (spaced && members.length > 0) {
							members[0].blankBefore = true;
							members[0].newlineBefore = true;
						}
					case _:
				}
			case _:
		}
		return decl;
	}

	/** The structure field `name` of `type`, which a value may lack when `optional`, in the short form. */
	public static function structureMember(name: String, type: HxTypeT, optional: Bool): HxAnonMemberT {
		final body: HxAnonFieldBody = { name: name, type: HxType.DollarType(PROBE_NAME) };
		final member: HxAnonMemberT = Converters.rawToPaired_HxAnonMember(
			{ meta: [], modifiers: [], field: optional ? HxAnonField.Optional(body) : HxAnonField.Required(body) }
		);
		switch member.field {
			case Required(field), Optional(field):
				field.type = type;
			case _:
		}
		return member;
	}

	/**
	 * The one structure field `text` states, with the comments that open it, the annotations it carries and the list separator
	 * that closes it; null when it states none, or a field a structure refuses (an annotated short field, an initializer, a modifier).
	 */
	public static function structureFieldOf(text: String): Null<Trivial<HxAnonMemberT>> {
		final module: Null<HxModuleT> = HaxeNodes.moduleOf(STRUCTURE_OPEN + text + STRUCTURE_CLOSE);
		final decl: Null<HxDeclT> = module == null || module.decls.length != 1 ? null : module.decls[0].node.decl;
		if (decl == null) return null;
		final field: Null<Trivial<HxAnonMemberT>> = switch decl {
			case TypedefDecl(alias, _):
				switch alias.type {
					case Anon(members, _):
						final stated: Array<Trivial<HxAnonMemberT>> = members.filter(member ->
							member.node.field != null || member.node.meta.length != 0
						);
						stated.length == 1 ? stated[0] : null;
					case _: null;
				}
			case _: null;
		};
		return field != null && field.trailingComment == null && text.trim() == text && accepted(field.node) ? field : null;
	}

	/** `member` as a structure field that carries no comment, for a field built from its parts rather than copied from a source. */
	public static function bare(member: HxAnonMemberT): Trivial<HxAnonMemberT> {
		return {
			blankBefore: false,
			blankAfterLeadingComments: false,
			newlineBefore: false,
			leadingComments: [],
			trailingComment: null,
			trailingBeforeSep: false,
			sepAfter: true,
			node: member
		};
	}

	/** The type holding every value of `type` and null. */
	public static function nullableOf(type: HxTypeT): HxTypeT {
		final wrapped: HxTypeT = Converters.rawToPaired_HxType(HxType.Named({ name: NULLABLE, params: [{ type: HxType.Anon([]) }] }));
		switch wrapped {
			case Named(ref):
				final args: Null<Array<HxTypeArgT>> = ref.params;
				if (args != null) for (arg in args) arg.type = type;
			case _:
		}
		return wrapped;
	}

	/** `method` with its first parameter given the default value `value`; a member that is no method with a parameter stays as it is. */
	public static function defaulted(method: HxClassMemberT, value: HxExprT): HxClassMemberT {
		switch method {
			case FnMember(decl) if (decl.params.length > 0):
				switch decl.params[0].node {
					case Required(slot): slot.defaultValue = value;
					case _:
				}
			case _:
		}
		return method;
	}

	/** Whether `field` is stated in the short form, a name with its type. */
	private static function isShort(field: HxAnonMemberT): Bool {
		return switch field.field {
			case Required(_), Optional(_): true;
			case _: false;
		};
	}

	/**
	 * `field` stated as a variable declaration with the annotations and modifiers it carries, annotated as one a value may
	 * lack when it was optional.
	 */
	private static function asDeclaration(field: HxAnonMemberT): HxAnonMemberT {
		final optional: Bool = field.field?.match(Optional(_)) == true;
		final body: Null<HxAnonFieldBodyT> = switch field.field {
			case Required(found), Optional(found): found;
			case _: null;
		};
		if (body == null) {
			switch field.field {
				case VarField(declaration, _):
					field.field = HxAnonFieldT.VarField(declaration, true);
				case FinalField(declaration, _):
					field.field = HxAnonFieldT.FinalField(declaration, true);
				case _:
			}
			return field;
		}
		final member: HxAnonMemberT = Converters.rawToPaired_HxAnonMember({
			meta: optional ? [HxMetadata.Meta(OPTIONAL_META)] : [],
			modifiers: [],
			field: HxAnonField.VarField(HxAnonVarBody.Plain({
				meta: [],
				name: (body.name: String),
				access: null,
				type: null,
				condInit: null,
				init: null,
				more: []
			}))
		});
		switch member.field {
			case VarField(Plain(decl), _):
				decl.type = body.type;
				member.field = HxAnonFieldT.VarField(HxAnonVarBodyT.Plain(decl), true);
			case _:
		}
		return member;
	}

	private static function placeholderField(): HxAnonMember {
		return { meta: [], modifiers: [], field: HxAnonField.Required({ name: PROBE_NAME, type: HxType.DollarType(PROBE_NAME) }) };
	}

	/**
	 * Whether a structure takes `member` as written: a short field carries
	 * no annotation, a declaration no initializer, a field no modifier.
	 */
	private static function accepted(member: HxAnonMemberT): Bool {
		return member.modifiers.length == 0 && switch member.field {
			case Required(_), Optional(_): member.meta.length == 0;
			case VarField(Plain(decl) | Optional(decl), _), FinalField(Plain(decl) | Optional(decl), _):
				decl.init == null && decl.condInit == null;
			case FnField(_): true;
			case _: false;
		};
	}

}
