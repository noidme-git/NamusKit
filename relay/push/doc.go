// Package push holds the data a push relay serves an app's pushes by: the app's profile (AppProfile), the templates
// its pushes are made from (Template, gathered in a TemplateSet), and the limits that pace each class of push
// (ClassLimits), which the relay runs on ratelimit's token buckets. A push only says that something is waiting: no
// template carries a message's words or any other content, and the app fetches and opens what waits itself.
//
// Each file is read strictly: strict refuses an unknown key, such as a body written into a template, and config
// refuses a key written where only a secret's name may go. Every refusal comes at its JSON path, with a problem that
// says what the value must be and never repeats it.
//
// Level: atom.
package push
