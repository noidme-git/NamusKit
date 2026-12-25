package render

import (
	"cmp"
	"encoding/json"
	"slices"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/instance"
)

// routesPath is where the tunnel's routes go under the folder a render is written to: data for whoever sets up the
// instance's tunnel, which the host doesn't hold.
const routesPath = "tunnel/routes.json"

// routesVersion is the version of the routes file's format.
const routesVersion = 1

// routesFile is the routes the instance's tunnel takes, which a tunnel's own configuration is made from: each module
// the tunnel reaches, by hostname and path, and where it reaches it on the host. It names no account, tunnel or token:
// those are the tunnel's own, and its operator's.
type routesFile struct {
	// V is the format's version, 1.
	V int `json:"v"`
	// Instance is the instance's name.
	Instance string `json:"instance"`
	// Routes are the routes, by hostname, and each hostname's longest path first, so that taking the first that
	// matches a request takes its module's.
	Routes []tunnelRoute `json:"routes"`
}

// tunnelRoute is one route: the requests to a hostname whose path is the route's or under it go to the module.
type tunnelRoute struct {
	// Hostname is one of the instance's hostnames.
	Hostname string `json:"hostname"`
	// Path is the path the module's requests start with: "/" for every request to the hostname another route doesn't
	// take.
	Path string `json:"path"`
	// Module names the module.
	Module string `json:"module"`
	// Origin is where the tunnel reaches the module: over HTTP, on its port on the host's IPv6 loopback.
	Origin string `json:"origin"`
}

// tunnelRoutes renders the routes of the modules the instance's tunnel reaches, each module's own, the blob server's
// on its hostname among them; and false when the tunnel reaches none.
func tunnelRoutes(in instance.Instance) (File, bool) {
	file := routesFile{V: routesVersion, Instance: in.Name}
	for _, module := range in.Modules {
		if module.Route == nil {
			continue
		}
		file.Routes = append(file.Routes, tunnelRoute{Hostname: module.Route.Hostname, Path: module.Route.Path,
			Module: string(module.Module), Origin: "http://[" + loopback + "]:" + strconv.Itoa(module.Port)})
	}
	if len(file.Routes) == 0 {
		return File{}, false
	}
	slices.SortFunc(file.Routes, func(a, b tunnelRoute) int {
		return cmp.Or(cmp.Compare(a.Hostname, b.Hostname), cmp.Compare(len(b.Path), len(a.Path)),
			cmp.Compare(a.Path, b.Path))
	})
	data, err := json.MarshalIndent(file, "", "  ")
	if err != nil {
		panic("render: the routes fail to encode: " + err.Error()) // strings and numbers always encode
	}
	return File{Path: routesPath, Mode: readable, Data: append(data, '\n')}, true
}
