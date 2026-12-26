// Package extensionv0 provides the shell extension contract.
package extensionv0

import (
	"errors"
	"io/fs"
	"strings"

	"google.golang.org/protobuf/encoding/protojson"
)

var errManifest = errors.New("invalid or incompatible extension manifest")

// ParseManifest validates the declared surface, not the package signature,
// installation path, OS caller or actual privileges. Check those separately.
func ParseManifest(data []byte, core, ui string) (*AppManifest, error) {
	m := new(AppManifest)
	if err := protojson.Unmarshal(data, m); err != nil {
		return nil, errManifest
	}
	if m.AppId == "" || m.Version == "" || !fs.ValidPath(m.Entry) || m.Entry == "." ||
		strings.ContainsAny(m.Entry, ":\\\x00") || core == "" || ui == "" ||
		m.Contracts.GetCore() != core || m.Contracts.GetUi() != ui {
		return nil, errManifest
	}
	permissions := map[string]bool{}
	for _, p := range m.Permissions {
		if permissions[p] {
			return nil, errManifest
		}
		switch p {
		case "stream.open", "surface.present", "widget.publish":
			permissions[p] = true
		default:
			return nil, errManifest
		}
	}
	ids := map[string]bool{}
	claim := func(id string) bool {
		if id == "" || ids[id] {
			return false
		}
		ids[id] = true
		return true
	}
	for _, a := range m.Actions {
		if !claim(a.Id) || a.Slot != "device" || a.Kind == "" || a.LabelKey == "" || !permissions["stream.open"] ||
			!permissions["surface.present"] || len(a.Presentations) == 0 {
			return nil, errManifest
		}
		for _, mode := range a.Presentations {
			if mode != "window" && mode != "tab" {
				return nil, errManifest
			}
		}
	}
	for _, w := range m.Widgets {
		if !ids[w.Action] || w.Template != "list" || !permissions["widget.publish"] {
			return nil, errManifest
		}
	}
	for _, w := range m.Widgets {
		if !claim(w.Id) {
			return nil, errManifest
		}
	}
	for _, group := range [][]*Page{m.Pages, m.Settings} {
		for _, p := range group {
			if !claim(p.Id) || p.LabelKey == "" || !permissions["surface.present"] {
				return nil, errManifest
			}
		}
	}
	if len(ids) == 0 {
		return nil, errManifest
	}
	return m, nil
}
