package anyparse.query;

import anyparse.query.selector.SelectorPart;
import anyparse.query.selector.SelectorStep;

/** The one answer to "what syntax does a --select path accept?" Raw rules keep selector whitespace explicit. */
@:peg @:raw @:schema(anyparse.format.comment.CFamilyCommentFormat)
typedef SelectorSyntax = { var first: SelectorPart; var rest: Array<SelectorStep>; };
