package notices

// Error is a refusal of the package's. It names the rule, never the value: no key, ticket, reason or words.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// What the package refuses.
const (
	// ErrOptions is options New can't make notices with: no mailbox, or no template files.
	ErrOptions Error = "notices: options with no mailbox or no template files"
	// ErrTemplates is template files New can't write every notice with: none in any language; a file beside the
	// languages' folders, a folder not named by a language tag, or two that name one language in different cases; a
	// language without a notice's template, or with a file that isn't one; or a template that isn't UTF-8, doesn't
	// parse, or fails to write a notice with every field a notice gives, or with none, when it must still write words.
	ErrTemplates Error = "notices: template files a notice can't be written with"
	// ErrFallback is fallback languages that aren't one or more of the template files' languages, each once.
	ErrFallback Error = "notices: fallback languages that aren't the template files' own, each once"
	// ErrAppeal is an appeal offered without its deadline or its route: a time to appeal in with no route, or a
	// route with none; a time that isn't after the decision; or a route that isn't an https link with a host and no
	// user, written as it reads.
	ErrAppeal Error = "notices: an appeal without its deadline or its route"
	// ErrOutcome is an outcome a notice doesn't tell: one that isn't removed, held or approved, or none on an
	// author's notice, which always tells one.
	ErrOutcome Error = "notices: an outcome the notice doesn't tell"
	// ErrDigest is a report's digest that isn't 64 lowercase hex digits, or one on an author's notice, which would
	// tell the author about the report.
	ErrDigest Error = "notices: a digest that isn't one, or one on an author's notice"
	// ErrRecipient is a recipient that isn't a public key, 64 lowercase hex digits.
	ErrRecipient Error = "notices: a recipient that isn't a key"
	// ErrCase is a case package cases refuses to write, such as one with no ID or no trail.
	ErrCase Error = "notices: a case that isn't one"
	// ErrMove is a case that can't stand where its notice says it does, as the case's states allow: a decision on a
	// case not yet acknowledged, say, or an acknowledgement of one already held.
	ErrMove Error = "notices: a case that can't stand where the notice says"
	// ErrReason is a removal whose reason isn't given, or has no title in a language its notice is written in.
	ErrReason Error = "notices: a removal with no reason, or no title for it in the notice's language"
	// ErrTime is a time an event can't give, a notice's, a label's or a bulletin's: none, or one before 1970 or after
	// 2^53 − 1 seconds; or an appeal's deadline after that.
	ErrTime Error = "notices: a time an event can't give"
	// ErrSigner is no signer to sign a label or a bulletin with.
	ErrSigner Error = "notices: no signer"
	// ErrLabel is a step Label doesn't publish: one that isn't a label step, or one package plans refuses to write,
	// such as one whose label isn't removed, held or warning, or with no namespace or nothing labelled.
	ErrLabel Error = "notices: not a label step"
	// ErrUnlabel is a step Unlabel doesn't withdraw by: one that isn't an unlabel step, or one package plans refuses
	// to write, such as one whose label isn't removed, held or warning, or with no namespace or nothing named.
	ErrUnlabel Error = "notices: not an unlabel step"
	// ErrBulletin is a bulletin Sign refuses: one whose ID isn't 1 to 128 ASCII letters, digits, and - _ . or :, with
	// no text, or with a title or text that isn't UTF-8.
	ErrBulletin Error = "notices: a bulletin with no ID, no text, or words that aren't UTF-8"
	// ErrPush is a decision push that can't be asked for: one the page names no template for, or a template that
	// isn't a name, 1 to 128 ASCII letters, digits, and - _ . or :; or one with no pass to push through.
	ErrPush Error = "notices: a decision push with no template or no pass"
)
