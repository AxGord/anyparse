package anyparse.query.selector;

/**
 * An unquoted segment whose kind and name are separated by whitespace.
 */
@:peg @:raw typedef SelectorNamedPart = { final kind: SelectorPlainKind; final name: SelectorName; };
