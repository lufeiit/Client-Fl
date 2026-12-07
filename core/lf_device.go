// LFEXP: 给 lfexp 节点补上 device-id / device-name。
//
// 订阅里没有这两个字段时，节点只能把会话记成「无设备」——设备数、设备名、
// 按设备的在线统计全部失效（面板日志是 `no-device session`）。
// 身份由 Dart 侧（硬件指纹派生 + 系统级副本）算好后通过 device.setIdentity
// 下发，这里只负责在配置装载时写进每个 lfexp 节点。独立文件，官方逻辑不动。
package core

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"

	"github.com/metacubex/mihomo/constant"
	"go.yaml.in/yaml/v3"
)

const deviceSetIdentityMethod CoreMethod = "device.setIdentity"

type deviceIdentityParams struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

var (
	lfDeviceID   atomic.Value // string
	lfDeviceName atomic.Value // string
)

func setDeviceIdentity(params deviceIdentityParams) int {
	lfDeviceID.Store(params.ID)
	lfDeviceName.Store(params.Name)
	return 1
}

// rewriteLfexpDeviceIdentity 在 YAML 原文里给每个 type: lfexp 的节点补设备字段。
// 已有值不覆盖（订阅/面板下发的优先）。
// lfDeviceIdentityFromFiles 从家目录读设备身份（device-id.json / device-name）。
//
// 为什么要有这条兜底：Dart 的 device.setIdentity 是 IPC 调用，核心启动那一刻
// 还没连上，首次配置装载拿不到身份；而配置 md5 没变时又不会重新装载，
// 结果节点一直把会话记成「无设备」。文件是客户端本来就维护的，直接读最稳。
func lfDeviceIdentityFromFiles() (string, string) {
	home := constant.Path.HomeDir()
	if home == "" {
		return "", ""
	}
	var id string
	if raw, err := os.ReadFile(filepath.Join(home, "device-id.json")); err == nil {
		var doc struct {
			ID string `json:"id"`
		}
		if json.Unmarshal(raw, &doc) == nil {
			id = doc.ID
		}
	}
	var name string
	if raw, err := os.ReadFile(filepath.Join(home, "device-name")); err == nil {
		name = strings.TrimSpace(string(raw))
	}
	return id, name
}

func rewriteLfexpDeviceIdentity(buf []byte) []byte {
	id, _ := lfDeviceID.Load().(string)
	name, _ := lfDeviceName.Load().(string)
	if id == "" {
		// LFEXP: IPC 身份还没到（冷启动首次装载）时直接读家目录文件兜底。
		id, name = lfDeviceIdentityFromFiles()
	}
	if id == "" {
		return buf
	}
	var root yaml.Node
	if err := yaml.Unmarshal(buf, &root); err != nil {
		return buf
	}
	changed := false
	var walk func(node *yaml.Node)
	walk = func(node *yaml.Node) {
		if node == nil {
			return
		}
		if node.Kind == yaml.MappingNode {
			if isLfexpProxy(node) {
				if setMapKeyIfEmpty(node, "device-id", id) {
					changed = true
				}
				if name != "" && setMapKeyIfEmpty(node, "device-name", name) {
					changed = true
				}
			}
			for _, child := range node.Content {
				walk(child)
			}
			return
		}
		for _, child := range node.Content {
			walk(child)
		}
	}
	walk(&root)
	if !changed {
		return buf
	}
	out, err := yaml.Marshal(&root)
	if err != nil {
		return buf
	}
	return out
}

func isLfexpProxy(node *yaml.Node) bool {
	for i := 0; i+1 < len(node.Content); i += 2 {
		if node.Content[i].Value == "type" && node.Content[i+1].Value == "lfexp" {
			return true
		}
	}
	return false
}

func setMapKeyIfEmpty(node *yaml.Node, key, value string) bool {
	for i := 0; i+1 < len(node.Content); i += 2 {
		if node.Content[i].Value == key {
			if node.Content[i+1].Value != "" {
				return false
			}
			node.Content[i+1].Value = value
			node.Content[i+1].Kind = yaml.ScalarNode
			node.Content[i+1].Tag = "!!str"
			return true
		}
	}
	node.Content = append(
		node.Content,
		&yaml.Node{Kind: yaml.ScalarNode, Tag: "!!str", Value: key},
		&yaml.Node{Kind: yaml.ScalarNode, Tag: "!!str", Value: value},
	)
	return true
}
