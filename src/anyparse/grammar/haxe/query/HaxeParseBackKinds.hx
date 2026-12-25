package anyparse.grammar.haxe.query;

/**
 * The node kinds each Haxe construct projects as, by the name `HaxeParseBack` and `HaxeConstructs` give the construct: the one
 * answer to "which node kinds does this construct parse back as".
 */
@:nullSafety(Strict) final class HaxeParseBackKinds {

	public static final CALL: Array<String> = ['Call'];
	public static final FIELD_ACCESS: Array<String> = ['FieldAccess'];
	public static final LAMBDA: Array<String> = ['ThinArrow', 'ThinParenLambdaExpr'];
	public static final RETURN: Array<String> = ['ReturnStmt'];
	public static final IMPORT: Array<String> = ['ImportDecl', 'ImportWildDecl', 'ImportAliasDecl', 'ImportAliasInDecl'];
	public static final USING: Array<String> = ['UsingDecl'];
	public static final CONSTANT: Array<String> = ['FinalMember'];
	public static final VARIABLE: Array<String> = ['VarMember'];
	public static final METHOD: Array<String> = ['FnMember'];
	public static final VOID_RETURN: Array<String> = ['VoidReturnStmt'];
	public static final CONTINUE: Array<String> = ['ContinueStmt'];
	public static final IF: Array<String> = ['IfStmt'];
	public static final FOR: Array<String> = ['ForStmt'];
	public static final SWITCH: Array<String> = ['SwitchStmt', 'SwitchStmtBare'];
	public static final VALUE_SWITCH: Array<String> = ['SwitchExpr', 'SwitchExprBare'];
	public static final BLOCK: Array<String> = ['BlockStmt'];
	public static final EXPRESSION_STATEMENT: Array<String> = ['ExprStmt'];
	public static final ASSIGN: Array<String> = ['Assign'];
	public static final COMPOUND_ASSIGN: Array<String> = ['AddAssign', 'SubAssign', 'MulAssign', 'DivAssign', 'ModAssign'];
	public static final LOCAL_CONSTANT: Array<String> = ['FinalStmt'];
	public static final LOCAL_VARIABLE: Array<String> = ['VarStmt'];
	public static final NAME: Array<String> = ['IdentExpr'];
	public static final INTERVAL: Array<String> = ['Interval'];
	public static final ARRAY: Array<String> = ['ArrayExpr'];
	public static final BOOLEAN: Array<String> = ['BoolLit'];
	public static final EXTENDS: Array<String> = ['ExtendsClause'];
	public static final IMPLEMENTS: Array<String> = ['ImplementsClause'];
	public static final CLASS: Array<String> = ['ClassDecl'];
	public static final INTERFACE: Array<String> = ['InterfaceDecl'];
	public static final PARAMETER: Array<String> = ['Required'];
	public static final TYPEDEF: Array<String> = ['TypedefDecl'];
	public static final STRUCTURE_LITERAL: Array<String> = ['ObjectLit'];
	public static final INSTANTIATION: Array<String> = ['NewExpr'];
	public static final NULL_COALESCE: Array<String> = ['NullCoal'];

	/** The node an annotation with arguments projects as. */
	public static final ANNOTATED: Array<String> = ['MetaCall'];

	/** The nodes a value spliced into a string projects as: held whole, or a bare name. */
	public static final SPLICES: Array<String> = ['Block', 'Ident'];

	/** The node kinds a null test, a short-circuit join, a choice and an integer literal parse back as. */
	public static final EQUAL_KINDS: Array<String> = ['Eq'];

	public static final UNEQUAL_KINDS: Array<String> = ['NotEq'];
	public static final AND_KINDS: Array<String> = ['And'];
	public static final OR_KINDS: Array<String> = ['Or'];
	public static final CHOICE_KINDS: Array<String> = ['Ternary'];
	public static final INTEGER_KINDS: Array<String> = ['IntLit', 'Neg'];

	/** The node kinds an annotation, its arguments given or not, parses back as. */
	public static final ANNOTATION_KINDS: Array<String> = ['MetaCall', 'Meta'];

	/** The node kinds the declarations beside a class and an interface parse back as, and the placeholder case of an enumeration. */
	public static final SEALED_CLASS: Array<String> = ['FinalDecl'];

	public static final ENUMERATION: Array<String> = ['EnumDecl'];
	public static final WRAPPER: Array<String> = ['AbstractDecl'];
	public static final PROBE_CASE: Array<String> = ['SimpleCtor'];

	/** The node kind of a structure type, whose children are its fields. */
	public static final STRUCTURE: Array<String> = ['Anon'];

}
