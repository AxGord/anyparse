package anyparse.grammar.shell;

/**
 * A descriptor keeps its exact spelling, including a braced name. Empty spelling records an omitted descriptor.
 */
@:re('(?:(?:[0-9](?:[0-9]|\\\\\\r?\\n)*|\\{(?:\\\\\\r?\\n)*[A-Za-z_](?:[A-Za-z0-9_]|\\\\\\r?\\n)*\\}(?:\\\\\\r?\\n)*)(?=[<>](?![(])))?')
@:rawString abstract ShellRedirectDescriptor(String) from String to String {}
