package instance

import (
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// BadResource is a module's resource limit that isn't above zero: a limit of none would stop the module.
const BadResource strict.Problem = "not a resource limit: a whole number above zero"

// Resources are the most of its host a module's service may take, each one the operator gives; one it leaves out
// is the host's alone to bound. The write policy runs in the relay's service, within the relay's, so it takes none.
type Resources struct {
	// Memory is the most memory the service may hold, in bytes.
	Memory *config.Size `json:"memory"`
	// CPU is the most processor time the service may take, in percent of one processor: 50 for half of one, 200 for
	// two.
	CPU *int `json:"cpu"`
	// Tasks is the most processes and threads the service may run at once.
	Tasks *int `json:"tasks"`
	// OpenFiles is the most files and sockets each of the service's processes may hold open at once.
	OpenFiles *int `json:"openFiles"`
}

// checkResources checks a module's resources: none on the write policy, which has no service of its own, and each
// limit above zero.
func (m Module) checkResources(c *checker, at string) {
	if m.Resources == nil {
		return
	}
	at += ".resources"
	if m.Module == Policy {
		c.refuse(at, NotTaken)
		return
	}
	if m.Resources.Memory != nil && *m.Resources.Memory <= 0 {
		c.refuse(at+".memory", BadResource)
	}
	for _, limit := range []struct {
		name  string
		given *int
	}{{"cpu", m.Resources.CPU}, {"tasks", m.Resources.Tasks}, {"openFiles", m.Resources.OpenFiles}} {
		if limit.given != nil && *limit.given <= 0 {
			c.refuse(at+"."+limit.name, BadResource)
		}
	}
}
