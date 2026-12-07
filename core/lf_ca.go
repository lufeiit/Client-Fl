// LFEXP: 让订阅里的相对 `ca:`（LF.PEM）落到家目录。
//
// 面板下发的 LFExp 节点带 `ca: LF.PEM`（自签根 bundle）。内核按进程工作目录
// 展开相对路径，而客户端家目录不是 CWD，证书校验会找不到文件。这里在装载
// 配置前把相对 ca 补成绝对路径；官方逻辑不动，独立文件便于以后合并上游。
package core

import (
	"path/filepath"
	"strings"

	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/constant"
	"go.yaml.in/yaml/v3"
)

func rewriteRelativeCAPaths(buf []byte) []byte {
	home := constant.Path.HomeDir()
	if home == "" {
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
			for i := 0; i+1 < len(node.Content); i += 2 {
				key := node.Content[i]
				value := node.Content[i+1]
				if key.Value == "ca" && value.Kind == yaml.ScalarNode {
					ca := value.Value
					if ca != "" && !filepath.IsAbs(ca) && !strings.Contains(ca, "://") {
						value.Value = filepath.Join(home, ca)
						changed = true
					}
				}
				walk(value)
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

// rewriteRelativeCAPathsInRaw 处理 0.9.5 的 SetupBase 路径：订阅内容以 content
// 传进来、走 mergeProfileBase -> Decode 进 RawConfig，不再经过 loadConfig 的
// 字节改写。这里只在内存里把相对 ca 补成绝对路径，不写回 config.yaml。
func rewriteRelativeCAPathsInRaw(raw *config.RawConfig) {
	home := constant.Path.HomeDir()
	if home == "" || raw == nil {
		return
	}
	for _, proxy := range raw.Proxy {
		ca, ok := proxy["ca"].(string)
		if !ok || ca == "" || filepath.IsAbs(ca) || strings.Contains(ca, "://") {
			continue
		}
		proxy["ca"] = filepath.Join(home, ca)
	}
}
