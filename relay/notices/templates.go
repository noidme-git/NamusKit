package notices

import (
	"io"
	"io/fs"
	"path"
	"slices"
	"strings"
	"text/template"
	"time"
)

// Fields are what a notice's template writes, as text/template gives them: {{.Ticket}}, {{.Reason}} and so on.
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

// templates are a page's notice templates, read: a set for each language, holding each notice's template by its
// name, and the languages a notice is written in.
type templates struct {
	sets     map[string]*template.Template
	fallback []string
}

// parseTemplates reads files, a folder for each language holding a template's file for each notice, and takes
// fallback, which must name one or more of its folders, each once.
func parseTemplates(files fs.FS, fallback []string) (templates, error) {
	folders, err := fs.ReadDir(files, ".")
	if err != nil {
		return templates{}, ErrTemplates
	}
	read := templates{sets: map[string]*template.Template{}}
	for _, folder := range folders {
		if !folder.IsDir() {
			continue
		}
		language := folder.Name()
		set := template.New(language)
		entries, err := fs.ReadDir(files, language)
		if err != nil {
			return templates{}, ErrTemplates
		}
		for _, entry := range entries {
			name, isTemplate := strings.CutSuffix(entry.Name(), templateExtension)
			if !isTemplate {
				continue
			}
			text, err := fs.ReadFile(files, path.Join(language, entry.Name()))
			if err != nil {
				return templates{}, ErrTemplates
			}
			if _, err := set.New(name).Parse(string(text)); err != nil {
				return templates{}, ErrTemplates
			}
		}
		read.sets[language] = set
	}
	if len(fallback) == 0 {
		return templates{}, ErrFallback
	}
	for i, language := range fallback {
		if read.sets[language] == nil || slices.Contains(fallback[:i], language) {
			return templates{}, ErrFallback
		}
	}
	read.fallback = slices.Clone(fallback)
	return read, nil
}

// execute writes the notice name in language to w, with fields.
func (t templates) execute(w io.Writer, language, name string, fields Fields) error {
	set := t.sets[language]
	if set == nil || set.Lookup(name) == nil {
		return ErrTemplates
	}
	if err := set.ExecuteTemplate(w, name, fields); err != nil {
		return ErrTemplates
	}
	return nil
}
