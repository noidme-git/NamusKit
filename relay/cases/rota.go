package cases

import (
	"cmp"
	"maps"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// Rota says who an alert goes to: the shifts of an operator's on-call, on the clocks of its time zone, and a route
// for each level of alert, to the on-call, to recipients it names, or both. A recipient is a name the operator's
// notifiers know, such as a desk's or a role's, never an address. ParseRota reads one from a page, which an operator
// sets; the zero Rota routes nothing.
type Rota struct {
	zone   *time.Location
	shifts []shift
	routes map[Level]route
}

// shift is a span of the zone's clock time that starts on each of its days, and who is on call in it.
type shift struct {
	days   [7]bool // by time.Weekday, from Sunday
	starts int     // minutes after midnight
	ends   int     // minutes after midnight, on the next day when at or before starts
	onCall []string
}

// route is where the alerts of one level go.
type route struct {
	to       []string
	toOnCall bool
}

// The minutes in a day and in a week, as a rota's clock time counts them.
const (
	minutesPerDay  = 24 * 60
	minutesPerWeek = 7 * minutesPerDay
)

// ParseRota reads raw, one JSON object, as a rota, strictly, and finds its time zone with zone, such as
// time.LoadLocation, which it asks only for a name a zone may have. Its keys are:
//
//   - zone, a name from the zone database, such as Europe/Lisbon, and never Local: the machine's zone is no
//     operator's;
//   - shifts, a list of {days, starts, ends, onCall}: the days a shift starts on, from mon, tue, wed, thu, fri, sat
//     and sun, or every day when left out; when it starts and ends, as hh:mm on the zone's clocks, an end at or
//     before its start being on the next day, so 00:00 to 00:00 is a whole day; and the recipients on call in it;
//   - routes, an object of {to, toOnCall} by level (warn, page or missed), for one level at least: the recipients
//     the level's alerts go to, and whether they go to the on-call too, each route to someone.
//
// shifts may be left out when no route goes to the on-call. When one does, they must cover every time of the week,
// overlapping as they like, so an alert routed to the on-call always reaches someone; they aren't judged on that
// while one of them is refused. A recipient is 1 to 128 ASCII letters, digits, and - _ . or :. A refusal is a
// strict.Errors: strict's own, for a document it refuses, or else this package's problems, each at its path.
func ParseRota(raw []byte, zone func(name string) (*time.Location, error)) (Rota, error) {
	var wire wireRota
	if err := strict.Decode(raw, &wire); err != nil {
		return Rota{}, err
	}
	var refusals strict.Collector
	var rota Rota
	switch {
	case wire.Zone == nil:
		refusals.Refuse("$.zone", NoValue)
	case !isZoneName(*wire.Zone):
		refusals.Refuse("$.zone", BadZone)
	default:
		location, err := zone(*wire.Zone)
		if err != nil || location == nil {
			refusals.Refuse("$.zone", BadZone)
		}
		rota.zone = location
	}
	if wire.Shifts != nil && len(wire.Shifts) == 0 {
		refusals.Refuse("$.shifts", NoValue)
	}
	shiftsRead := true
	for index, given := range wire.Shifts {
		if refusals.IsFull() {
			break
		}
		s, isRead := given.read(&refusals, "$.shifts["+strconv.Itoa(index)+"]")
		shiftsRead = shiftsRead && isRead
		rota.shifts = append(rota.shifts, s)
	}
	rota.routes = wire.readRoutes(&refusals)
	if shiftsRead && rota.goesToOnCall() && !coversTheWeek(rota.shifts) {
		refusals.Refuse("$.shifts", UncoveredTime)
	}
	if err := refusals.Err(); err != nil {
		return Rota{}, err
	}
	return rota, nil
}

// Route is who an alert goes to at now, by the rota's route for its level: those on call at now, in the order of
// the shifts they're on, when the route goes to the on-call, and then the recipients it names, each recipient once.
// It's nil for a level the rota has no route for.
//
// A shift is on while the zone's clocks show a time in it, whatever zone now is given in. So on a day the clocks go
// forward, a shift that starts in the time they skip starts as they pass it; and on a day they go back, a shift that
// ends in the time they repeat is on again while it repeats. Shifts that cover every time of the week leave no
// instant uncovered, whatever the zone's clocks do.
func (r Rota) Route(a Alert, now time.Time) []string {
	chosen, found := r.routes[a.Level]
	if !found {
		return nil
	}
	var recipients []string
	if chosen.toOnCall {
		clock := now.In(r.zone)
		minute := int(clock.Weekday())*minutesPerDay + clock.Hour()*60 + clock.Minute()
		for _, s := range r.shifts {
			if s.isOn(minute) {
				recipients = appendNew(recipients, s.onCall)
			}
		}
	}
	return appendNew(recipients, chosen.to)
}

// goesToOnCall reports whether a route of the rota goes to the on-call.
func (r Rota) goesToOnCall() bool {
	for _, each := range r.routes {
		if each.toOnCall {
			return true
		}
	}
	return false
}

// isOn reports whether the shift is on at minute, counted on the zone's clocks from Sunday's midnight.
func (s shift) isOn(minute int) bool {
	for day, startsThen := range s.days {
		if startsThen && (minute-day*minutesPerDay-s.starts+minutesPerWeek)%minutesPerWeek < s.length() {
			return true
		}
	}
	return false
}

// length is how many minutes of clock time the shift spans: to its end that day, or the next day when its end is at
// or before its start.
func (s shift) length() int {
	if s.ends > s.starts {
		return s.ends - s.starts
	}
	return s.ends - s.starts + minutesPerDay
}

// coversTheWeek reports whether the shifts leave no minute of the week, on the zone's clocks, with no one on call.
func coversTheWeek(shifts []shift) bool {
	type span struct{ start, end int } // minutes from Sunday's midnight; one past the week's end is split in two
	var spans []span
	for _, s := range shifts {
		for day, startsThen := range s.days {
			if !startsThen {
				continue
			}
			start := day*minutesPerDay + s.starts
			end := start + s.length()
			spans = append(spans, span{start, min(end, minutesPerWeek)})
			if end > minutesPerWeek {
				spans = append(spans, span{0, end - minutesPerWeek})
			}
		}
	}
	slices.SortFunc(spans, func(a, b span) int { return cmp.Compare(a.start, b.start) })
	reached := 0
	for _, s := range spans {
		if s.start > reached {
			return false
		}
		reached = max(reached, s.end)
	}
	return reached >= minutesPerWeek
}

// appendNew is names appended to recipients, leaving out each name recipients already holds.
func appendNew(recipients, names []string) []string {
	for _, name := range names {
		if !slices.Contains(recipients, name) {
			recipients = append(recipients, name)
		}
	}
	return recipients
}

// wireRota is a rota as its JSON holds it: a key left out, or given as null, stays nil.
type wireRota struct {
	Zone   *string             `json:"zone"`
	Shifts []wireShift         `json:"shifts"`
	Routes map[Level]wireRoute `json:"routes"`
}

// wireShift is a shift as a rota's JSON holds it.
type wireShift struct {
	Days   []string `json:"days"`
	Starts *string  `json:"starts"`
	Ends   *string  `json:"ends"`
	OnCall []string `json:"onCall"`
}

// wireRoute is a route as a rota's JSON holds it.
type wireRoute struct {
	To       []string `json:"to"`
	ToOnCall bool     `json:"toOnCall"`
}

// read is the shift w gives, and whether it gives one: it refuses, under path, days given as none, a day that isn't
// one, a start or an end left out or that isn't a time of day, and recipients that aren't some.
func (w wireShift) read(refusals *strict.Collector, path string) (shift, bool) {
	s := shift{onCall: w.OnCall}
	isRead := true
	refuse := func(at string, problem strict.Problem) {
		refusals.Refuse(at, problem)
		isRead = false
	}
	switch {
	case w.Days == nil:
		s.days = [7]bool{true, true, true, true, true, true, true}
	case len(w.Days) == 0:
		refuse(path+".days", NoValue)
	}
	for index, name := range w.Days {
		if day, isDay := dayNamed(name); isDay {
			s.days[day] = true
		} else {
			refuse(path+".days["+strconv.Itoa(index)+"]", BadDay)
		}
	}
	for _, given := range []struct {
		key    string
		text   *string
		minute *int
	}{{"starts", w.Starts, &s.starts}, {"ends", w.Ends, &s.ends}} {
		switch minute, isTimeOfDay := minuteOfDay(given.text); {
		case given.text == nil:
			refuse(path+"."+given.key, NoValue)
		case !isTimeOfDay:
			refuse(path+"."+given.key, BadTimeOfDay)
		default:
			*given.minute = minute
		}
	}
	if !readRecipients(refusals, path+".onCall", w.OnCall, true) {
		isRead = false
	}
	return s, isRead
}

// readRoutes is the routes w gives by level: it refuses routes left out or given as none, a level that isn't one, a
// route to no one, and recipients that aren't some.
func (w wireRota) readRoutes(refusals *strict.Collector) map[Level]route {
	if len(w.Routes) == 0 {
		refusals.Refuse("$.routes", NoValue)
		return nil
	}
	routes := map[Level]route{}
	for _, level := range slices.Sorted(maps.Keys(w.Routes)) {
		if refusals.IsFull() {
			break
		}
		if level.rank() == 0 {
			refusals.Refuse("$.routes", BadLevel)
			continue
		}
		given, path := w.Routes[level], "$.routes."+string(level)
		if given.To == nil && !given.ToOnCall {
			refusals.Refuse(path, NoRecipient)
		}
		readRecipients(refusals, path+".to", given.To, false)
		routes[level] = route{to: given.To, toOnCall: given.ToOnCall}
	}
	return routes
}

// readRecipients reports whether names are recipients: it refuses, at path, a list given with none in it, or left
// out when it's required, and, at its place, each name that isn't a recipient's.
func readRecipients(refusals *strict.Collector, path string, names []string, required bool) bool {
	isRead := true
	if names != nil && len(names) == 0 || names == nil && required {
		refusals.Refuse(path, NoValue)
		isRead = false
	}
	for index, name := range names {
		if refusals.IsFull() {
			return false
		}
		if !isPlainName(name) {
			refusals.Refuse(path+"["+strconv.Itoa(index)+"]", BadRecipient)
			isRead = false
		}
	}
	return isRead
}

// dayNamed is the day of the week a rota names as name; false for a name that isn't one.
func dayNamed(name string) (time.Weekday, bool) {
	switch name {
	case "sun":
		return time.Sunday, true
	case "mon":
		return time.Monday, true
	case "tue":
		return time.Tuesday, true
	case "wed":
		return time.Wednesday, true
	case "thu":
		return time.Thursday, true
	case "fri":
		return time.Friday, true
	case "sat":
		return time.Saturday, true
	}
	return 0, false
}

// minuteOfDay is the minutes after midnight text gives as hh:mm, two digits each, from 00:00 to 23:59; false for any
// other text, or none.
func minuteOfDay(text *string) (int, bool) {
	if text == nil || len(*text) != 5 || (*text)[2] != ':' {
		return 0, false
	}
	var digits [4]int
	for index, at := range []int{0, 1, 3, 4} {
		c := (*text)[at]
		if c < '0' || c > '9' {
			return 0, false
		}
		digits[index] = int(c - '0')
	}
	hours, minutes := digits[0]*10+digits[1], digits[2]*10+digits[3]
	return hours*60 + minutes, hours < 24 && minutes < 60
}

// isZoneName reports whether text may name a zone in the zone database: 1 to 64 ASCII letters, digits, and _ - or
// +, in parts joined by /, and not Local, which names the machine's own zone.
func isZoneName(text string) bool {
	if len(text) == 0 || len(text) > 64 || text == "Local" {
		return false
	}
	for part := range strings.SplitSeq(text, "/") {
		if part == "" {
			return false
		}
		for _, c := range []byte(part) {
			isLetter := c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
			if !isLetter && (c < '0' || c > '9') && c != '_' && c != '-' && c != '+' {
				return false
			}
		}
	}
	return true
}
