package render_test

import (
	"bytes"
	"io/fs"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/render"
)

func TestRenderGivesTheSameFilesEachTime(t *testing.T) {
	// A render depends on the instance and its profiles alone: no clock, no map's order. Go walks each map in an
	// order of its own each time, so renders again and again would part if one did.
	folder := sampleFolder(t)
	in := parsed(t, folder, "sample.json")
	first := renderFiles(t, in, folder)
	for range 10 {
		checkSameFiles(t, renderFiles(t, in, folder), first)
	}
}

func TestRenderTakesNoOrderFromTheInstancesLists(t *testing.T) {
	// An instance's modules, hostnames and prunes, and each prune's kinds, are sets: an instance file that lists them
	// in another order renders the same files, so a dry run of an instance only reordered shows no diff.
	folder := sampleFolder(t)
	in := parsed(t, folder, "sample.json")
	relay := slices.IndexFunc(in.Modules, func(m instance.Module) bool { return m.Module == instance.Relay })
	in.Modules[relay].Retention.Events = []instance.EventRetention{
		{Kinds: []int{1059, 1501}, After: config.Duration(7 * 24 * time.Hour)},
		{Kinds: []int{5}, After: config.Duration(36 * time.Hour)},
	}
	checkSameFiles(t, renderFiles(t, reordered(in), folder), renderFiles(t, in, folder))
}

// reordered is in with each list whose order means nothing the other way round: its modules, its hostnames, and
// each module's prunes and each prune's kinds. It leaves in as it was.
func reordered(in instance.Instance) instance.Instance {
	in.Hostnames = slices.Clone(in.Hostnames)
	slices.Reverse(in.Hostnames)
	in.Modules = slices.Clone(in.Modules)
	slices.Reverse(in.Modules)
	for index := range in.Modules {
		prunes := slices.Clone(in.Modules[index].Retention.Events)
		slices.Reverse(prunes)
		for each := range prunes {
			prunes[each].Kinds = slices.Clone(prunes[each].Kinds)
			slices.Reverse(prunes[each].Kinds)
		}
		in.Modules[index].Retention.Events = prunes
	}
	return in
}

// renderFiles renders in from folder, and fails the test when the render refuses it.
func renderFiles(t *testing.T, in instance.Instance, folder fs.FS) []render.File {
	t.Helper()
	files, err := render.Render(in, folder)
	if err != nil {
		t.Fatalf("Render: %v", err)
	}
	return files
}

// checkSameFiles fails the test unless got and want are the same files, in the same order: each path, mode and byte.
func checkSameFiles(t *testing.T, got, want []render.File) {
	t.Helper()
	gotPaths, wantPaths := pathsOf(got), pathsOf(want)
	if !slices.Equal(gotPaths, wantPaths) {
		t.Fatalf("files %v, want %v", gotPaths, wantPaths)
	}
	for index, file := range got {
		switch other := want[index]; {
		case file.Mode != other.Mode:
			t.Errorf("%s: mode %v, want %v", file.Path, file.Mode, other.Mode)
		case !bytes.Equal(file.Data, other.Data):
			line, gotLine, wantLine := firstDifference(file.Data, other.Data)
			t.Errorf("%s differs at line %d:\n got: %q\nwant: %q", file.Path, line, gotLine, wantLine)
		}
	}
}

// pathsOf lists the files' paths, in their order.
func pathsOf(files []render.File) []string {
	list := make([]string, 0, len(files))
	for _, file := range files {
		list = append(list, file.Path)
	}
	return list
}
