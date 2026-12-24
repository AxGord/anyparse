package anyparse.check.haxe.oracle;

import anyparse.proc.ProcessRun;

/** The file `OracleBaselineCache` keeps: the key of the input one green `-v` typecheck read, and what the compile printed. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef OracleBaselineRecord = { var key: String; var verbose: ProcessRun; }
