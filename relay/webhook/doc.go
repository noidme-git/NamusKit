// Package webhook posts JSON to a webhook an operator names: a service the operator picks, which passes on what it's
// sent, as an email, a chat message or a page.
//
//	hook, err := webhook.New(address, webhook.Options{Header: http.Header{"Authorization": {credential}}})
//	err = hook.Post(ctx, body) // nil once the service answers 2xx
//
// A Webhook posts to one URL: an https one, or http to a loopback address written as one, so cleartext goes no
// further than the machine (config.IsServiceURL). It sends the headers the service asks for, such as its
// credential, follows no redirect, which would send what it posts to a URL the operator didn't name, and gives each
// post a time to finish in, so a service that hangs holds up no caller past it.
//
// A webhook's URL often holds the service's credential, and its headers may, so no error a Webhook returns holds
// either, nor the address it reached: each says in fixed words what failed, and the status the service answered
// with, over a cause that errors.Is and errors.As reach but its words never show, and which holds no URL either.
// Nothing here logs.
//
// A profile or an instance file names a webhook by its secrets (config.Webhook), and Open reads them: the URL from
// one, and the Authorization header the service asks for from the other, each one line of text, so a refusal never
// shows either value.
//
//	hook, err := webhook.Open(named, read, webhook.Options{}) // read gives a secret's value, as keyfile.Load does
//
// Level: organism.
package webhook
