// LFEXP: 把设备时钟偏移下发给内核的 LFExp Hello 时间戳校验。
//
// LFExp 在 TLS/Reality 握手后还会校验 Hello 里的时间戳（服务端 30 秒窗口，
// 防重放）。设备时间不准时所有节点都会表现成“连不上”，而系统时间不能由
// 客户端改写，所以由 Dart 侧探测可靠时间源后把偏移下发到这里。
// 这是独立新增文件，官方逻辑不变，只为减少以后合并上游的冲突。
package core

import "github.com/metacubex/mihomo/transport/lfexp/protocol"

const clockOffsetMethod CoreMethod = "clock.setOffset"

func setClockOffset(milliseconds int64) int64 {
	return protocol.SetClockOffsetMs(milliseconds)
}
