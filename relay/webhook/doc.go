// Package webhook posts JSON to a webhook an operator names: a service the operator picks, which passes on what it's
// sent, as an email, a chat message or a page.
//
//	hook, err := webhook.New(address, webhook.Options{Header: http.Header{"Authorization": {credential}}})
//	err = hook.Post(ctx, body) // nil once the service answers 2xx
//
// A Webhook posts to one URL: an https one, or http to a loopback address written as one, so cleartext goes no
// further than the machine. It sends the headers the service asks for, such as its credential, follows no redirect,
// which would send what it posts to a URL the operator didn't name, and gives each post a time to finish in, so a
// service that hangs holds up no caller past it.
//
// A webhook's URL often holds the service's credential, and its headers may, so no error a Webhook returns holds
// either, nor the address it reached: each says in fixed words what failed, and the status the service answered
// with, over a cause that errors.Is and errors.As reach but its words never show. Nothing here logs.
//
// Level: organism.
package webhook
