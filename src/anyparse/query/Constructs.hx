package anyparse.query;

import anyparse.check.Check.FixEdit;
import anyparse.runtime.Span;

/**
 * A construct a grammar's `Constructs` built: its text and what it is. Only a grammar package makes one, so a String a
 * rule spelled itself never stands where an edit asks for a built construct.
 */
@:nullSafety(Strict) final class Built {

	public final text: String;
	public final kind: ConstructKind;

	@:allow(anyparse.grammar)
	private function new(text: String, kind: ConstructKind) {
		this.text = text;
		this.kind = kind;
	}

}

/** What a built construct is, by its role in a file. */
enum ConstructKind {

	Expression;
	TypeExpr;
	Statement;

	/**
	 * A run of statements as it stands inside a block, with the comments among them: a copied run keeps the layout that opens
	 * it (a blank line, a comment on the line it opened on), so a fix that puts it after a statement keeps both where they
	 * stood; what closes it belongs to the place it is put.
	 */
	Statements;

	Member;

	/**
	 * A run of type members as it stands inside a type body, with the comments, metadata and modifiers among them: a copied
	 * run keeps its own layout, so the type it is put into carries it as the source wrote it.
	 */
	Members;

	Import;
	ModifierSet;

	/** A clause of a type's header naming a type it extends or implements. */
	HeritageClause;

	/** A whole type declaration. */
	TypeDeclaration;

	/** One parameter of a function: its name with its type, as the parameter list states it. */
	ParameterDeclaration;

	/** A value spliced into the text of a string, as the string holds it. */
	Interpolation;

	/** What follows the keyword of a catch clause: the name it binds and the type it catches, inside the clause's own delimiters. */
	CatchHead;

	/** An annotation a declaration carries ahead of it. */
	Annotation;

	/** One field of a structure type, with the annotations it carries, as the structure's body states it. */
	StructureField;

	/**
	 * One case of an enumeration, with the annotations and the comments it carries, as the enumeration's body states it.
	 */
	Case;

	/**
	 * A run of cases of an enumeration as it stands inside its body, with the comments and annotations among them: a copied
	 * run keeps its own layout, as a run of `Members` does.
	 */
	Cases;

	/** A whole file: its package, the declarations bringing names into its scope, and the types it declares. */
	Module;

}

/** A declaration modifier, by meaning; the grammar owns its spelling. */
enum Modifier {
	Public;
	Private;
	Static;
	Inline;
	Override;
}

/** An arithmetic operation an assignment can combine its target with, by meaning; the grammar owns its spelling. */
enum Arithmetic {
	Add;
	Subtract;
	Multiply;
	Divide;
	Remainder;
}

/** The short-circuit operator a `logical` joins two conditions with. */
enum Logical {

	/** Both conditions hold. */
	Conjunction;

	/** Either condition holds. */
	Disjunction;

}

/** What a type member holds. */
enum MemberKind {

	/** A value bound once. */
	Constant;

	/** A value that may be reassigned. */
	Variable;

	/** Code taking `params`. */
	Method(params: Array<Parameter>);

}

/** How a type's header relates it to a type it names. */
enum Heritage {

	/** The named type is the one it inherits from. */
	Extends;

	/** The named type is a contract it fulfils. */
	Implements;

}

/** What a declared type is. */
enum TypeKind {

	/** A type that carries its members whole. */
	ClassType;

	/** A contract that states its members' declarations alone. */
	InterfaceType;

	/** A closed set of named cases. */
	EnumType;

	/** A name for a structure type: its fields, after the fields of each structure it extends. */
	AliasType;

	/**
	 * A distinct type over the representation `underlying`, both type references, which values of each of `from` convert
	 * to and which converts to each of `to` implicitly.
	 */
	WrapperType(underlying: Built, from: Array<Built>, to: Array<Built>);

}

/** A method parameter: its name and its type. */
typedef Parameter = { final name: String; final type: Built; }

/** A field of a structure value: its name and the expression it holds. */
typedef FieldValue = { final name: String; final value: Built; }

/**
 * One arm of a choice among patterns: `body` runs, a statement or a run of them, or is the value, an expression, where one of
 * `patterns`, each an expression, matches.
 */
typedef MatchArm = { final patterns: Array<Built>; final body: Built; }

/** A call's text around its arguments: what opens it up to the first argument, and what stands between two. */
typedef CallFrame = { final opening: String; final separator: String; }

/** The modifier nodes a declaration carries, in source order, and the offset where the declaration itself starts. */
typedef DeclarationHead = { final modifiers: Array<QueryNode>; final start: Int; }

/** A type a declaration's header relates its type to, and how. */
typedef Inherited = { final relation: Heritage; final type: Built; }

/**
 * The header of a type declaration: what the type is and its name, the annotations ahead of it (each an `Annotation`), whether
 * no type may extend it, and the types it relates to (each a type reference). An alias extends the structures it relates to.
 */
typedef TypeHeader = {
	final kind: TypeKind;
	final name: String;
	final annotations: Array<Built>;
	final sealed: Bool;
	final heritage: Array<Inherited>;
}

/**
 * A grammar's construct builder: the one answer to "how does a fix get new code of the target language built by meaning".
 * A fix or a refactoring op never spells target syntax itself; it names WHAT it wants (a member, a call, an import, a
 * statement) and the grammar package answers the text, so a rule compiles against this interface alone (invariant 4,
 * `docs/design-principles.md`). Every method answers null when the result does not parse back to the construct it was
 * asked for, or when the grammar has no such construct; a grammar with none at all answers null from
 * `GrammarPlugin.constructs`.
 */
@:nullSafety(Strict) interface Constructs {

	/** The fragment `span` of `source`, copied verbatim, as a construct of `kind`. */
	public function copied(source: String, span: Span, kind: ConstructKind): Null<Built>;

	/** The fragment `span` of `source` with its sub-span `part` replaced by `by`, as a construct of `kind`. */
	public function substituted(source: String, span: Span, part: Span, by: Built, kind: ConstructKind): Null<Built>;

	/** A type reference that a type printer spelled for the file it goes into. */
	public function typeRef(spelled: String): Null<Built>;

	/** The type of a function taking `params` and answering `result`. */
	public function functionType(params: Array<Built>, result: Built): Null<Built>;

	/** The type holding every value of `type` and the absent value. */
	public function nullable(type: Built): Null<Built>;

	/**
	 * The type `type`, a bare named type reference, applied to `args`, each a type reference, in order; whether the named type
	 * takes that many arguments is not checked. Null when `args` is empty, when `type` is no bare named type reference (a
	 * function or structure type, or one already carrying type arguments), or when an argument is no type reference.
	 */
	public function appliedType(type: Built, args: Array<Built>): Null<Built>;

	/**
	 * The anonymous structure type holding `fields` in order, each required and typed as its `type` (a type reference) says. Null
	 * when a type is no type reference or a name is no identifier.
	 */
	public function anonymousStructure(fields: Array<Parameter>): Null<Built>;

	/** The member `name` of `owner`, a type or a value. */
	public function qualified(owner: Built, name: String): Null<Built>;

	/** The member `name` of the instance the code runs in, reached through the grammar's reference to it; null where it has none. */
	public function selfMember(name: String): Null<Built>;

	/** The value named `name`, read as an expression. Null when `name` is no identifier. */
	public function reference(name: String): Null<Built>;

	/** A call of `callee` with `args`. */
	public function call(callee: Built, args: Array<Built>): Null<Built>;

	/** An anonymous function binding `params` and answering `body`, an expression. */
	public function lambda(params: Array<String>, body: Built): Null<Built>;

	/** The statement that leaves the enclosing function with `value`. */
	public function returning(value: Built): Null<Built>;

	/** The statement that leaves the enclosing function with no value. */
	public function returningNothing(): Null<Built>;

	/** The statement that evaluates `value`, an expression, for what it does. */
	public function evaluating(value: Built): Null<Built>;

	/** The statement that goes on to the next iteration of the enclosing loop. */
	public function continuing(): Null<Built>;

	/**
	 * The statement that runs `exit`, a statement leaving the code around
	 * it (a return, a continue, a break, a throw), when `condition` holds.
	 */
	public function guard(condition: Built, exit: Built): Null<Built>;

	/** The statement that runs `body`, a statement, when `condition` holds and nothing otherwise. */
	public function conditional(condition: Built, body: Built): Null<Built>;

	/**
	 * What a conditional on `condition`, an expression, opens with, up to its body: the text put ahead of a body left where it
	 * stands, a statement or an expression, so that it runs, or gives its values, only when `condition` holds.
	 */
	public function conditionalOpening(condition: Built): Null<String>;

	/**
	 * The statement that runs `body`, a statement, when `condition` holds and `otherwise`, a statement, when it does not;
	 * an `otherwise` that is itself a conditional makes an else-if chain. Null when the else would bind to a conditional with no
	 * other branch at the tail of `body` (a loop body, a nested branch) instead of to this one.
	 */
	public function alternative(condition: Built, body: Built, otherwise: Built): Null<Built>;

	/**
	 * The statement running the body of the first of `arms` a pattern of which `subject`, an expression evaluated once,
	 * matches, and `otherwise`, a statement or a run of them, when none does: nothing when it is null. Where the bodies are
	 * expressions it is the expression whose value is the matching one, or `otherwise`, then an expression that is never null. A
	 * tuple of subjects is matched as an `arrayOf` them, its patterns alike. `beside` holds the patterns, each an expression, the
	 * wildcard arm names ahead of its wildcard, for a value the wildcard alone does not take. A body whose last statement was
	 * copied without its terminator (as the branch before an else is written) is given one. Null when there is no arm, an arm has
	 * no pattern, a part is of another kind, or statements and values are mixed.
	 */
	public function matching(subject: Built, arms: Array<MatchArm>, otherwise: Null<Built>, ?beside: Array<Built>): Null<Built>;

	/** The statement giving `target` the value `value`. */
	public function assignment(target: Built, value: Built): Null<Built>;

	/** The statement giving `target` its own value combined with `value` by `op`. */
	public function compoundAssignment(target: Built, op: Arithmetic, value: Built): Null<Built>;

	/** The local declaration of `name`, `kind` a constant or a variable, of `type` and initialised to `value` when given. */
	public function local(kind: MemberKind, name: String, type: Null<Built>, value: Null<Built>): Null<Built>;

	/** The loop running `body` once per element of `iterable`, the element bound to `binder`. */
	public function forEach(binder: String, iterable: Built, body: Built): Null<Built>;

	/** The loop running `body` once per entry of the map `iterable`, its key bound to `key` and its value to `value`. */
	public function forEachPair(key: String, value: String, iterable: Built, body: Built): Null<Built>;

	/** The block holding the statements of `parts`, each a statement or a run of them, in order. */
	public function block(parts: Array<Built>): Null<Built>;

	/**
	 * The run of the statements of `parts`, each a statement or a run of them, in order: each part starts a line of its own,
	 * except a copied run that opens on its own layout, which keeps it right after the part before.
	 */
	public function sequence(parts: Array<Built>): Null<Built>;

	/** The values from `from` up to, not including, `to`. */
	public function range(from: Built, to: Built): Null<Built>;

	/** The array holding `items` in order. */
	public function arrayOf(items: Array<Built>): Null<Built>;

	/**
	 * The array holding `items` in order, written as `array`, an array literal node of `source`, is written: its opening, the
	 * narrowest separator it keeps between two elements and its closing are copied from it. Null when `array` holds no element,
	 * carries anything but layout and separators among its elements (`ListLayout`), or the result does not read back as an
	 * array literal.
	 */
	public function arrayLike(source: String, array: QueryNode, items: Array<Built>): Null<Built>;

	/** The boolean `value`. */
	public function boolean(value: Bool): Null<Built>;

	/** The literal of the absent value, read as an expression. */
	public function absent(): Null<Built>;

	/** The declaration that brings the type at `path` into a file's scope. */
	public function importOf(path: String): Null<Built>;

	/** The declaration that brings the static extension methods of the type at `path` into a file's scope. */
	public function usingOf(path: String): Null<Built>;

	/**
	 * The file of package `path` (none when it is empty) bringing `imports` into its scope, each an `Import`, and declaring
	 * `declarations` in order, each a `TypeDeclaration`, the first documented by `doc` when it is not null. Null when it
	 * declares no type, or a part is of another kind.
	 */
	public function module(path: String, imports: Array<Built>, doc: Null<String>, declarations: Array<Built>): Null<Built>;

	/**
	 * The annotation `name`, spelled as the grammar names an annotation, given `args` in order, each an expression; with none
	 * it carries no argument list. Null when a part is no expression or the text is no one annotation.
	 */
	public function annotation(name: String, args: Array<Built>): Null<Built>;

	/** The modifier set `set`, in the order given. */
	public function modifiers(set: Array<Modifier>): Null<Built>;

	/**
	 * The edit that gives the declaration `head` the modifier `modifier`, in the grammar's canonical modifier order among the
	 * modifiers it already carries; a visibility the declaration carries instead is replaced. Null when it already carries
	 * `modifier`, or the grammar does not rank it.
	 */
	public function withModifier(head: DeclarationHead, modifier: Modifier): Null<FixEdit>;

	/**
	 * The edit that turns the variable declaration starting at `start` in `source` into a constant one: its keyword replaced.
	 * Null when no variable declaration starts there.
	 */
	public function asConstant(source: String, start: Int): Null<FixEdit>;

	/**
	 * A type member `name` carrying `set`. `type` is the value's type, or a method's return type; `value` is the initial value
	 * (an expression), or a method's body (a statement, null for a member with no body).
	 */
	public function member(set: Array<Modifier>, kind: MemberKind, name: String, type: Null<Built>, value: Null<Built>): Null<Built>;

	/** The header clause relating a type to `type` (a type reference) as `relation` says. */
	public function heritage(relation: Heritage, type: Built): Null<Built>;

	/** The method `member` declared without its body, the way an interface states it. Null when `member` is not one method. */
	public function signatureOf(member: Built): Null<Built>;

	/**
	 * A type `name` of `kind` holding `members` in order, each a member or a run of them as its source wrote it: a class's
	 * are set apart by a blank line, an interface's stand one per line. Null when there is none, or one is no member.
	 */
	public function typeDeclaration(kind: TypeKind, name: String, members: Array<Built>): Null<Built>;

	/**
	 * The type declared by `header` holding `members` in order, laid as `typeDeclaration` lays them: an alias's are each a
	 * `StructureField`, an enumeration's each a `Case` or a run of them, any other's each a member or a run of them. Null when a part is of
	 * another kind, or the grammar has no such declaration (a sealed type that is no class, an enumeration or wrapper with
	 * heritage, an alias related otherwise than by extension).
	 */
	public function declaredType(header: TypeHeader, members: Array<Built>): Null<Built>;

	/** The parameter `name` of type `type` (a type reference), as a function's parameter list states it. */
	public function parameter(name: String, type: Built): Null<Built>;

	/**
	 * The declaration of a type `name` that is an anonymous structure holding `fields` in order, each typed as its `type` says.
	 * Null when a type is no type reference or a name is no identifier.
	 */
	public function structureType(name: String, fields: Array<Parameter>): Null<Built>;

	/**
	 * The field `name` of type `type` (a type reference) a structure declares, which a value of it may lack when `optional`.
	 * Null when `type` is no type reference or `name` no identifier.
	 */
	public function structureField(name: String, type: Built, optional: Bool): Null<Built>;

	/** The structure value holding `fields` in order, each an expression. Null when a value is no expression or a name is no identifier. */
	public function structureLiteral(fields: Array<FieldValue>): Null<Built>;

	/**
	 * The edit declaring `fields` last in `structure`, a structure type of `source` holding a field: each stated the way that
	 * structure states its fields, laid and separated as they are, typed as its `type` (a type reference) says. Null when
	 * `structure` is no such structure type, a type is no type reference or a name is no identifier.
	 */
	public function withStructureFields(source: String, structure: QueryNode, fields: Array<Parameter>): Null<FixEdit>;

	/**
	 * The edit stating each field of `structure`, a structure type of `source` whose fields are all in the short form, as a
	 * declaration ending on its own terminator: of a constant when `constants` holds its name, else of a variable. It is ONE
	 * edit, since a structure stating some of its fields each way does not parse; what stands between the fields stays. Null
	 * when `structure` is no such structure type.
	 */
	public function withDeclaredFields(source: String, structure: QueryNode, constants: Array<String>): Null<FixEdit>;

	/**
	 * The edit putting `fields` last in `literal`, a structure value of `source` holding a field, each an expression, laid and
	 * separated as its fields are. Null when `literal` is no such structure value, a value is no expression or a name is no
	 * identifier.
	 */
	public function withFieldValues(source: String, literal: QueryNode, fields: Array<FieldValue>): Null<FixEdit>;

	/**
	 * The variable member `member` as a property that keeps its own storage and is read and written through accessor methods,
	 * followed by those methods: a run of members. Null when `member` is no one variable with a declared type, or it already
	 * states how it is read and written.
	 */
	public function property(member: Built): Null<Built>;

	/**
	 * A new instance of `type`, a type reference, made with `args`, each an expression; the type arguments `type` is written
	 * with are the instance's own. Null when `type` names no type an instance is made of.
	 */
	public function instantiation(type: Built, args: Array<Built>): Null<Built>;

	/** The value `value`, or `fallback` when `value` is null, both expressions. */
	public function coalesced(value: Built, fallback: Built): Null<Built>;

	/** The edit making the bare reference `name` that starts at `at` the member `name` of `owner`: a qualifier put ahead of it. */
	public function qualifying(owner: Built, name: String, at: Int): Null<FixEdit>;

	/**
	 * `value`, an expression, spliced into the text of a string in place of one splice: a bare name as it stands, anything
	 * else held whole. The bare form reads the same only where the text after it does not go on with the name, as after the
	 * bare splice it replaces.
	 */
	public function interpolated(value: Built): Null<Built>;

	/** The annotation that lets the declaration carrying it reach the private members of `type`, a type reference. */
	public function privateAccess(type: Built): Null<Built>;

	/**
	 * The edit declaring `name` of `type` as the first parameter of a method: ahead of the parameter starting at `before`, or
	 * the only one at `open` inside its empty parameter list when `before` is null.
	 */
	public function withParameter(before: Null<Int>, open: Int, name: String, type: Built): Null<FixEdit>;

	/**
	 * A call of `callee`, an expression, as the text before its first argument and the text between two: the frame a call is
	 * built in around arguments left where they stand.
	 */
	public function callFrame(callee: Built): Null<CallFrame>;

	/** The test that `left` and `right`, both expressions, are equal (`equal`) or are not, `left` evaluated first. */
	public function equality(left: Built, right: Built, equal: Bool): Null<Built>;

	/** The test that `value`, an expression, is null (`isNull`) or is not. */
	public function nullTest(value: Built, isNull: Bool): Null<Built>;

	/** The conditions `left` and `right`, both expressions, joined by `junction`, `left` evaluated first. */
	public function logical(junction: Logical, left: Built, right: Built): Null<Built>;

	/** The value of `chosen` where `condition` holds and of `otherwise` where it does not, all three expressions. */
	public function choice(condition: Built, chosen: Built, otherwise: Built): Null<Built>;

	/**
	 * The value of `matched` where `subject`, a list, holds exactly `binders.length` elements, each bound in order to the
	 * name at its position in `binders`, and of `otherwise` where it does not; `subject` is evaluated once, all three are
	 * expressions. Null where the grammar matches no list against a fixed-length shape.
	 */
	public function listMatch(subject: Built, binders: Array<String>, matched: Built, otherwise: Built): Null<Built>;

	/** The integer literal of `value`. */
	public function integer(value: Int): Null<Built>;

	/**
	 * The case pattern matching what `pattern`, a pattern written as an expression, matches and binding the
	 * matched value to `binder`.
	 */
	public function capture(binder: String, pattern: Built): Null<Built>;

	/** The token a list of expressions or parameters separates two items with, without the spacing around it. */
	public function listSeparator(): Null<String>;

	/** `inner`, an expression, held in the grammar's grouping parentheses; `inner` stays as written. */
	public function parenthesized(inner: Built): Null<Built>;

	/** `operand`, an expression, cast to whatever its use needs without a check; `operand` stays as written. */
	public function uncheckedCast(operand: Built): Null<Built>;

	/** The head of a catch clause binding `name` to what `type`, a type reference, catches. Null when `name` is no identifier. */
	public function catchHead(name: String, type: Built): Null<Built>;


	/**
	 * The edit turning the null-safe member access `access` into a plain one: its own operator becomes the one a plain access
	 * is written with, the receiver and the member staying as written. Null when `access` is no null-safe access.
	 */
	public function plainAccess(access: QueryNode): Null<FixEdit>;

	/** The edit at `at`, just past a variable's name, declaring the variable of `type`; `type` stays as written. */
	public function withVariableType(at: Int, type: Built): Null<FixEdit>;

	/** The edit at `at`, just past a parameter's name, declaring the parameter of `type`; `type` stays as written. */
	public function withParameterType(at: Int, type: Built): Null<FixEdit>;

	/**
	 * The edit at `at`, just past a function's parameter list, declaring the function to return `type`; `type` stays as
	 * written. The role is the function's result, not a variable's type: a grammar may lead the two in with different tokens.
	 */
	public function withReturnType(at: Int, type: Built): Null<FixEdit>;

	/**
	 * The edit putting `type` first in the type-argument list whose opening token stands at `open`: that token becomes itself
	 * followed by `type` and the list's separator, so the arguments already written follow; `type` stays as written.
	 */
	public function withTypeArgument(open: Int, type: Built): Null<FixEdit>;

	/**
	 * The edit at `at`, just past a variable's name or its type, giving the
	 * variable the initial value `value`, an expression; `value` stays as written.
	 */
	public function withInitialValue(at: Int, value: Built): Null<FixEdit>;

	/**
	 * The edit at `at`, just past a parameter's name or its type, giving the parameter the default value `value`, an
	 * expression; `value` stays as written. The role is a parameter's, not a variable's: a grammar may lead the two in differently.
	 */
	public function withDefaultValue(at: Int, value: Built): Null<FixEdit>;

	/**
	 * The edit at `at`, where an assignment to a property starts, making it write the property's storage directly, past the
	 * property's set-accessor. Null where the grammar marks no such write.
	 */
	public function bypassingAccessor(at: Int): Null<FixEdit>;

	/**
	 * The edit turning `head`, the head of a variable declaration that ends where its initial value starts, into what makes
	 * that value assigned to `target`, an expression; the value stays as written.
	 */
	public function assigningTo(target: Built, head: Span): Null<FixEdit>;

}
