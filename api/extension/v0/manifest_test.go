package extensionv0

import (
	"strings"
	"testing"
)

const sample = `{"appId":"endlessnet.rdp","version":"0.1.0","entry":"bin/rdp.exe",
"contracts":{"core":"core.stream.v0","ui":"ui.extension.v0"},
"permissions":["stream.open","surface.present","widget.publish"],
"actions":[{"id":"connect","slot":"device","kind":"endlessnet.rdp","labelKey":"connect","presentations":["tab","window"]}],
"widgets":[{"id":"recent","template":"list","action":"connect"}]}`

func TestExtensionIsolation(t *testing.T) {
	for _, kind := range []string{"rdp", "ssh", "unknown-tool"} {
		m, err := ParseManifest([]byte(strings.ReplaceAll(sample, "rdp", kind)), "core.stream.v0", "ui.extension.v0")
		if err != nil || m.Actions[0].Kind != "endlessnet."+kind {
			t.Fatal(kind, err)
		}
	}
	for old, bad := range map[string]string{
		"stream.open": "stream.admin", "ui.extension.v0": "other", "recent": "connect",
		"bin/rdp.exe": "../other", "tab": "iframe", `"action":"connect"`: `"action":"missing"`,
		`"appId"`: `"unexpected":true,"appId"`,
	} {
		if _, err := ParseManifest([]byte(strings.ReplaceAll(sample, old, bad)), "core.stream.v0", "ui.extension.v0"); err == nil {
			t.Errorf("accepted %s", bad)
		}
	}
	method := File_clientui_extension_v0_extension_proto.Services().Get(0).Methods().Get(0)
	if !method.IsStreamingClient() || !method.IsStreamingServer() {
		t.Fatal("session must be duplex")
	}
}
