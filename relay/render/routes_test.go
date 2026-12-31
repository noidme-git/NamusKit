package render_test

import (
	"encoding/json"
	"slices"
	"strings"
	"testing"
	"testing/fstest"
)

// routes is where the render puts the sample's tunnel routes.
const routes = "tunnel/routes.json"

func TestRoutesOfTheSample(t *testing.T) {
	files := renderSample(t)
	checkGolden(t, files, routes)
	if mode := files[routes].Mode; mode != 0o644 {
		t.Errorf("mode %v, want 0644", mode)
	}
}

// route is one route as the routes file gives it.
type route struct {
	Hostname string `json:"hostname"`
	Path     string `json:"path"`
	Module   string `json:"module"`
	Origin   string `json:"origin"`
}

func TestRoutesByHostnameThenTheLongestPath(t *testing.T) {
	folder := fstest.MapFS{
		"mini.json": {Data: miniInstanceOn(`"relay.example.org","blobs.example.org"`,
			`{"module":"relay","data":"/var/lib/mini/relay","port":7777,`+
				`"route":{"hostname":"relay.example.org","path":"/"}},`+
				`{"module":"search","data":"/var/lib/mini/search","port":7779,"profile":"search.json",`+
				`"route":{"hostname":"relay.example.org","path":"/search"},`+
				`"clientAddressHeader":"x-client-address"},`+
				`{"module":"push","data":"/var/lib/mini/push","port":7781,`+
				`"apps":[{"name":"chat","profile":"push.json"}],`+
				`"route":{"hostname":"relay.example.org","path":"/push/v1"}},`+
				`{"module":"blob","data":"/var/lib/mini/blob","port":7780,`+
				`"apps":[{"name":"chat","profile":"blob.json"}],`+
				`"route":{"hostname":"blobs.example.org","path":"/"}},`+
				`{"module":"gate","data":"/var/lib/mini/gate","port":7778,"profile":"gate.json"}`)},
		"gate.json": {Data: readFile(t, "testdata/sample/gate.json")},
	}
	files := rendered(t, parsed(t, folder, "mini.json"), folder)
	var file struct {
		V        int     `json:"v"`
		Instance string  `json:"instance"`
		Routes   []route `json:"routes"`
	}
	if err := json.Unmarshal(files["tunnel/routes.json"].Data, &file); err != nil {
		t.Fatalf("routes.json: %v", err)
	}
	// The gate has no route, so the tunnel never reaches it; the blob server's hostname comes first.
	want := []route{
		{"blobs.example.org", "/", "blob", "http://[::1]:7780"},
		{"relay.example.org", "/push/v1", "push", "http://[::1]:7781"},
		{"relay.example.org", "/search", "search", "http://[::1]:7779"},
		{"relay.example.org", "/", "relay", "http://[::1]:7777"},
	}
	if file.V != 1 || file.Instance != "mini" || !slices.Equal(file.Routes, want) {
		t.Errorf("routes %+v, want v 1, instance mini and %+v", file, want)
	}
}

func TestRoutesHoldNoAccountTokenOrSecret(t *testing.T) {
	files := renderSample(t)
	data := string(files[routes].Data)
	in := parsed(t, sampleFolder(t), "sample.json")
	for name, path := range in.Secrets {
		if strings.Contains(data, name) || strings.Contains(data, string(path)) {
			t.Errorf("routes.json names the secret %s", name)
		}
	}
	var file map[string]json.RawMessage
	if err := json.Unmarshal(files[routes].Data, &file); err != nil {
		t.Fatal(err)
	}
	for key := range file {
		if !slices.Contains([]string{"v", "instance", "routes"}, key) {
			t.Errorf("routes.json has the key %q", key)
		}
	}
}

func TestNoRoutesNoFile(t *testing.T) {
	folder := miniFolder(relayOnly, nil)
	files := rendered(t, parsed(t, folder, "mini.json"), folder)
	if _, isGiven := files["tunnel/routes.json"]; isGiven {
		t.Errorf("routes for an instance the tunnel doesn't reach; gave %v", paths(files))
	}
}
