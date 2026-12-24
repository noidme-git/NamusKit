package notices

import (
	"io"
	"io/fs"
	"path"
	"slices"
	"strings"
	"text/template"
	"time"
	"unicode/utf8"
)

// Fields are what a notice's template writes, as text/template gives them: {{.Ticket}}, {{.Reason}} and so on. Its
// times are in the page's zone.
type Fields struct {
	// Ticket is the case's ticket number, such as R-7K2M-9QXD-4HTA.
	Ticket string
	// Reason is the title of the decision's reason, in the template's language, as the operator's catalogue words it;
	// empty for a notice that gives no reason.
	Reason string
	// Due is when the operator promises to decide the case by; the zero time for none.
	Due time.Time
	// AppealUntil is when the person told may appeal the decision until; the zero time for a notice that offers no
	// appeal.
	AppealUntil time.Time
	// AppealRoute is the link to the body outside the operator they may appeal to next; empty for a notice that
	// offers no appeal.
	AppealRoute string
}

// templateExtension ends the name of each template's file.
const templateExtension = ".tmpl"

// languageBreak goes between a notice's words in one language and its words in the next: a blank line.
const languageBreak = "\n\n"

// language is one of a page's languages: the tag its folder is named by, as the page writes it, which names its
// reasons' titles too, and each notice's template, by the notice's name.
type language struct {
	tag     string
	notices map[string]*template.Template
}

// templates are a page's notice templates, read: each language's, by its tag in lowercase, and the languages, in
// order, a notice is written in when its subject's language isn't one of them.
type templates struct {
	languages map[string]language
	fallback  []language
}

// parseTemplates reads files, a folder for each language, named by its tag, and nothing else but hidden files; and
// takes fallback, which names one or more of the folders, each once, in any case.
func parseTemplates(files fs.FS, fallback []string) (templates, error) {
	entries, err := fs.ReadDir(files, ".")
	if err != nil {
		return templates{}, ErrTemplates
	}
	read := templates{languages: map[string]language{}}
	for _, entry := range entries {
		if isHidden(entry.Name()) {
			continue
		}
		key := strings.ToLower(entry.Name())
		if _, twice := read.languages[key]; twice || !entry.IsDir() || !isLanguageTag(entry.Name()) {
			return templates{}, ErrTemplates
		}
		parsed, err := parseLanguage(files, entry.Name())
		if err != nil {
			return templates{}, err
		}
		read.languages[key] = parsed
	}
	if len(read.languages) == 0 {
		return templates{}, ErrTemplates
	}
	for _, tag := range fallback {
		found, ok := read.languages[strings.ToLower(tag)]
		if !ok || slices.ContainsFunc(read.fallback, func(l language) bool { return l.tag == found.tag }) {
			return templates{}, ErrFallback
		}
		read.fallback = append(read.fallback, found)
	}
	if len(read.fallback) == 0 {
		return templates{}, ErrFallback
	}
	return read, nil
}

// parseLanguage reads the folder of a page's language: a template for each notice, and nothing else but hidden
// files. Each template is read on its own, so none can change another.
func parseLanguage(files fs.FS, folder string) (language, error) {
	entries, err := fs.ReadDir(files, folder)
	if err != nil {
		return language{}, ErrTemplates
	}
	read := language{tag: folder, notices: map[string]*template.Template{}}
	for _, entry := range entries {
		if isHidden(entry.Name()) {
			continue
		}
		name, isTemplate := strings.CutSuffix(entry.Name(), templateExtension)
		if !isTemplate || entry.IsDir() || !slices.Contains(noticeNames(), name) {
			return language{}, ErrTemplates
		}
		text, err := fs.ReadFile(files, path.Join(folder, entry.Name()))
		if err != nil || !utf8.Valid(text) {
			return language{}, ErrTemplates
		}
		parsed, err := template.New(name).Parse(string(text))
		if err != nil || !writesANotice(parsed) {
			return language{}, ErrTemplates
		}
		read.notices[name] = parsed
	}
	if len(read.notices) != len(noticeNames()) {
		return language{}, ErrTemplates
	}
	return read, nil
}

// writesANotice reports whether t writes a notice with every field a notice gives, and with none, when it must still
// write words, not only spaces. text/template finds a field that isn't given only when it writes it, so the two runs
// find one in every branch that turns on whether a field is given.
func writesANotice(t *template.Template) bool {
	every := Fields{Ticket: "ticket", Reason: "reason", Due: time.Unix(0, 0).UTC(), AppealUntil: time.Unix(0, 0).UTC(),
		AppealRoute: "route"}
	if t.Execute(io.Discard, every) != nil {
		return false
	}
	var words strings.Builder
	return t.Execute(&words, Fields{}) == nil && strings.TrimSpace(words.String()) != ""
}

// languagesFor is the languages a notice about a subject in the language tag says is written in: the page's language
// RFC 4647's lookup finds for it, reading the tag in any case and _ as -; or else the fallback languages, in order.
func (t templates) languagesFor(tag string) []language {
	tag = strings.ReplaceAll(tag, "_", "-")
	if !isLanguageTag(tag) {
		return t.fallback
	}
	for key := strings.ToLower(tag); ; {
		if found, ok := t.languages[key]; ok {
			return []language{found}
		}
		cut := strings.LastIndexByte(key, '-')
		if cut < 0 {
			return t.fallback
		}
		key = key[:cut]
		if key[len(key)-2] == '-' { // a singleton left last, such as the x of zh-hans-x-private, goes with it
			key = key[:len(key)-2]
		}
	}
}

// write writes the notice name in the language to w, with fields.
func (l language) write(w io.Writer, name string, fields Fields) error {
	notice := l.notices[name]
	if notice == nil || notice.Execute(w, fields) != nil {
		return ErrTemplates
	}
	return nil
}

// isHidden reports whether a file's name hides it, as a dot starts it: such a file is passed over.
func isHidden(name string) bool {
	return strings.HasPrefix(name, ".")
}

// isLanguageTag reports whether text is written as a language tag (BCP 47): a language of 2 to 8 ASCII letters, then
// subtags of 1 to 8 ASCII letters and digits, each after a hyphen, such as en, hi or zh-Hans-CN.
func isLanguageTag(text string) bool {
	for i, subtag := range strings.Split(text, "-") {
		if len(subtag) > 8 || len(subtag) < 1 || i == 0 && len(subtag) < 2 {
			return false
		}
		for _, c := range []byte(subtag) {
			isLetter := c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
			if !isLetter && (i == 0 || c < '0' || c > '9') {
				return false
			}
		}
	}
	return true
}
