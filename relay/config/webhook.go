package config

// Webhook names the secrets of a webhook: a service an operator picks, which passes on what's posted to it, as an
// email, a chat message or a page. A webhook's URL often holds the service's credential itself, so a profile or an
// instance file names the secret whose file holds the URL, and the one whose file holds the Authorization header the
// service asks for, and never either value. Package webhook opens one.
type Webhook struct {
	// URL names the secret whose file holds the webhook's URL: https, or http to a loopback address.
	URL Secret `json:"url"`
	// Authorization names the secret whose file holds the value of the Authorization header the service asks for, one
	// line; zero when it asks for none.
	Authorization Secret `json:"authorization"`
}
