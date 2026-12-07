package core

import (
	"path/filepath"
	"testing"

	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/constant"
)

func TestRewriteRelativeCAPathsInRaw(t *testing.T) {
	home := constant.Path.HomeDir()
	if home == "" {
		t.Skip("home dir is not set")
	}
	raw := &config.RawConfig{Proxy: []map[string]any{
		{"name": "a", "ca": "LF.PEM"},
		{"name": "b", "ca": "/abs/LF.PEM"},
		{"name": "c", "ca": "https://example.com/LF.PEM"},
	}}
	rewriteRelativeCAPathsInRaw(raw)
	if got := raw.Proxy[0]["ca"]; got != filepath.Join(home, "LF.PEM") {
		t.Fatalf("relative ca = %v", got)
	}
	if got := raw.Proxy[1]["ca"]; got != "/abs/LF.PEM" {
		t.Fatalf("absolute ca = %v", got)
	}
	if got := raw.Proxy[2]["ca"]; got != "https://example.com/LF.PEM" {
		t.Fatalf("url ca = %v", got)
	}
}
