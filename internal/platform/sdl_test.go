package platform

import (
	"os"
	"path/filepath"
	"testing"
)

func TestBundledSDL(t *testing.T) {
	root, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	contents := filepath.Join(root, "Reel.app", "Contents")
	exe := filepath.Join(contents, "MacOS", "reel")
	lib := filepath.Join(contents, "Frameworks", "libSDL3.dylib")
	touch := func(p string) {
		t.Helper()
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, nil, 0o755); err != nil {
			t.Fatal(err)
		}
	}

	touch(exe)
	if got := bundledSDL(exe); got != "" {
		t.Errorf("a bundle without SDL: %q, want none", got)
	}
	touch(lib)
	if got := bundledSDL(exe); got != lib {
		t.Errorf("in the bundle: %q, want %q", got, lib)
	}
	link := filepath.Join(root, "reel")
	if err := os.Symlink(exe, link); err != nil {
		t.Fatal(err)
	}
	if got := bundledSDL(link); got != lib {
		t.Errorf("through a link to it: %q, want %q", got, lib)
	}
	bare := filepath.Join(root, "build", "reel")
	touch(bare)
	if got := bundledSDL(bare); got != "" {
		t.Errorf("the bare binary: %q, want none", got)
	}
}
