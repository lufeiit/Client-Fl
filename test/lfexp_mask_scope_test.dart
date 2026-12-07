import 'package:fl_clash/common/sensitive_domain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    SensitiveDomains.setMaskEnabled(true);
    SensitiveDomains.update(
      {'npc-a.cloud'},
      servers: {'156.238.242.78'},
      targets: {'npc-a.cloud', 'npc-a.cloud:51666', '156.238.242.78'},
    );
    SensitiveDomains.updateApiBases(['http://156.238.242.78:18181/mitu']);
    SensitiveDomains.addPath('/mitu/client/subscribe-hosts');
  });

  test('配置里的 server/type 打码，用户访问目标保留', () {
    const line =
        "- { name: 'HK 香港 01', type: lfexp, server: npc-a.cloud, port: 51666 }";
    final out = SensitiveDomains.maskAll(line);
    expect(out.contains('type: ***'), isTrue, reason: out);
    expect(out.contains('npc-a.cloud'), isFalse, reason: out);
    // 2026-11-19 起按实际段数打码：npc-a.cloud 只有两段 → ***.cloud，
    // 不再补中间 *** 凑三段（旧断言从 54811a12 起就是红的）。
    expect(out.contains('***.cloud'), isTrue, reason: out);
    expect(out.contains('HK 香港 01'), isTrue, reason: out);
  });

  test('IP-CIDR 规则打码，普通访问 IP 保留', () {
    const rule = 'IP-CIDR,156.238.242.78/32,DIRECT,no-resolve';
    final out = SensitiveDomains.maskAll(rule);
    expect(out.contains('156.238.***.***/32'), isTrue, reason: out);

    const normal = '[TCP] 1.2.3.4:5678 --> 104.16.132.229:443 match GeoIP';
    final keep = SensitiveDomains.maskAll(normal);
    expect(keep.contains('104.16.132.229:443'), isTrue, reason: keep);
    expect(keep.contains('www.baidu.com'), isFalse);
  });

  test('普通域名与 IP 不打码', () {
    const text = 'visit https://www.baidu.com from 104.16.132.229:443';
    final out = SensitiveDomains.maskAll(text);
    expect(out.contains('www.baidu.com'), isTrue, reason: out);
    expect(out.contains('104.16.132.229:443'), isTrue, reason: out);
  });

  test('API 地址与路径打码', () {
    const text =
        'fetchUrl=http://156.238.242.78:18181/mitu/client/subscribe-hosts?token=abc';
    final out = SensitiveDomains.maskAll(text);
    expect(out.contains('156.238.242.78:18181'), isFalse, reason: out);
    expect(out.contains('token=abc'), isFalse, reason: out);
  });

  test('proxy-server-nameserver 打码', () {
    const text = 'dns: { proxy-server-nameserver: [https://dns.private-doh.net/q] }';
    final out = SensitiveDomains.maskAll(text);
    expect(out.contains('private-doh.net'), isFalse, reason: out);
  });

  test('选地址日志先入池再打（[APIHOST] 曾泄漏面板 IP）', () {
    const base = 'http://103.212.186.230:18181/mitu';
    SensitiveDomains.addApiBase(base);
    final out = SensitiveDomains.maskAll(
      '[APIHOST] 测活 8 个 API 地址：不通 1 个（垫到最后、不删），先打 $base（543ms）',
    );
    expect(out.contains('103.212.186.230:18181'), isFalse, reason: out);
    expect(out.contains('103.212.***.***'), isTrue, reason: out);
  });

  test('节点入口的解析 IP 随主机一起打码', () {
    expect(
      SensitiveDomains.maskResolvedValue('npc-a.cloud', '35.78.26.28'),
      '35.78.***.***',
    );
    expect(
      SensitiveDomains.maskResolvedValue('www.baidu.com', '104.16.132.229'),
      '104.16.132.229',
    );
  });
}
