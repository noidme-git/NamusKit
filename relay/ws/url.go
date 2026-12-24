package ws

// CheckURL refuses a URL Dial refuses, as Dial refuses it, without dialing: ErrBadURL for one of another scheme than
// ws or wss, or with user info or a fragment, or no host; and ErrCleartext for a ws:// URL to anything but a
// loopback address written as one. A caller that takes a URL to dial later checks it with this when it's given.
func CheckURL(rawURL string) error {
	_, err := parseTarget(rawURL)
	return err
}
