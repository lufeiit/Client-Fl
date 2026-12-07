import 'package:fl_clash/views/support/html_doc_view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('故障排查教程不显示注释', (tester) async {
    const html = '''<div class="tutorial-section"><h1>如果您不能使用，请阅读故障排查建议</h1>
<p aria-status="warning"><a href="https://www.yuque.com/jefflewis/dxmwfu/zrugrwa5gz4l3gsa" target="_blank">国内地址（查看密码 haze）https://www.yuque.com/jefflewis/dxmwfu/zrugrwa5gz4l3gsa</a></p>
<p aria-status="error"><a href="https://sway.cloud.microsoft/qUJINTbEfjmHcfMU?ref=Link" target="_blank">国外地址 https://sway.cloud.microsoft/qUJINTbEfjmHcfMU?ref=Link</p>
</div>

<!--<div class="tutorial-section"><h1>如果您使用中出现问题，请查看文章并逐一排除</h1>
<p aria-status="success">请关闭【代理开关】后，用浏览器访问 <a href="https://uptime.112999.xyz" target="_blank">uptime.112999.xyz</a> <span
        aria-style="red">(连通性监控) </span>并仔细阅读网页文字。<span aria-style="primary">如监控检测正常，而您在使用中出现故障，请按照下面步骤排查</span></p>
<p aria-number="1">大部分错误的解决方法在<span aria-style="bold">【使用教程、使用文档、群组公告】</span>中有说明。强烈建议您先仔细阅读三遍！</p>
<p aria-number="2"><span aria-style="red">非常重要</span>：<span aria-style="bold">首先请重启您的使用设备、宽带光猫、路由器、切换网络(WIFI或5G)、设置公共DNS、手机开关飞行模式等等操作，作用是切换 网络宽带 或者 手机 5G 的公网 IP</span>，<span aria-style="primary">国内运营商网络极易 DNS 污染 和 NAT 失效，“重启大法”是最高效的解决方式</span></p>
<p aria-number="3">客户端软件大部分都是绿色软件，PC/Mac 客户端 (代理) 软件只会开启操作系统中的【代理开关】，<span aria-style="bold">所有设备只能同时运行一个客户端软件(含代理插件) </span>。<span aria-style="primary">请关闭浏览器的任何代理插件，并使用各种不同的浏览器测试访问 google.com.hk (或其他国家后缀名)</span>。<span aria-style="bold">但是本机是 PPPOE 拨号的除外</span>、如校园网，本机拨号的需配和浏览器插件使用</p>
<p aria-number="4"><span aria-style="primary">请先确认【您的订阅未过期、流量未使用完，同时在线设备未超过订阅规定】</span>。<span aria-style="bold">强烈建议您保护好订阅链接，不要分享给他人，截图时请打码</span><br><span aria-style="red">如果【同时在线设备】超过订阅规定的设备数量，会导致随机某个设备无法链接，请关闭所有设备的【代理开关】 2 分钟之后在重试链接</span><br><span aria-style="bold">如当月流量使用完，请购买【重置流量包】，<span aria-style="primary">在订阅有效期内续费不会重置当月流量，购买【重置流量包】也不会延长订阅周期</span>，建议到期日(重置日)还剩几天的不要购买【重置流量包】</span></p>
<p aria-number="5"><span aria-style="bold">在【新购买订阅】、购买【重置流量包】、重置订阅链接等操作后</span>，<span aria-style="red">必需等待服务器同步 (5分钟后) 才可链接</span></p>
<p aria-number="6"><span aria-style="bold">如果您在访问官网、支付时跳转错误。请重启您的使用设备、宽带光猫、路由器、切换网络(WIFI或5G)、设置公共DNS、手机开关飞行模式等等操作</span>。为保证可用性，官网地址会随时更新迭代，<span aria-style="primary">在群组公告或者发送任何内容到我们的邮箱都可以查询到</span></p>
<p aria-number="7"><span aria-style="bold">为保证可用性，节点、客户端、订阅链接网址会随时更新迭代。如果下载/更新订阅出现错误 (如503、Network Error等等)</span><br><span aria-style="red">在不能登录账户的客户端中(Clash、V2rayN等)</span>，请确认您使用的是教程中指定的中文客户端，先关闭软件【代理开关】并删除原来的所有订阅，<span aria-style="bold">刷新网页(每次刷新后订阅地址都不同)</span>，重新【一键订阅】或【复制订阅链接】下载；<span aria-style="primary">如多次失败，请重启您的使用设备、宽带光猫、路由器、切换网络(WIFI或5G)、设置公共DNS、手机开关飞行模式等等操作</span>，并建议在【网页-个人中心】重置您的订阅链接和密码，等待 5 分钟后重新【一键订阅】或【复制订阅链接】下载<br><span aria-style="red">在能登录账户的专用客户端中</span>，<span aria-style="bold">请登出账户并关闭软件后在重新登录</span>，如还是出错，请完全卸载软件后<span aria-style="primary">重新下载原来的版本或者备用文件夹的版本</span>进行安装重试</p>
<p aria-number="8"><span aria-style="bold">所有的网络服务，基本上没有100%SLA，问题可能出现在用户的软件、硬件、本地宽带、计费；运营商网络、遭受攻击等其中一项，所以网络波动基本不可避免</span><br>
<span aria-style="red">为保持高可用率，在本站订阅中，会有多种线路、多个节点 (排序靠前是主线节点、带有灾备的是备线节点、带有 V6 的是 IPV6 节点)</span><br>
<span aria-style="primary">如您正在使用的节点不可使用时，请动动小手，滑动鼠标，手动切换至可用节点(主线、备线及V6)</span>。所有线路都宕机的情况非常非常少</p>
<p aria-number="9">访问特定内容时 <span aria-style="bold">(如ChatGPT、Netflix等)，请先了解访问内容所支持的地区</span><br><span aria-style="red">在支持分流的 PC/Mac 客户端中</span>，必须开启切换节点时打断链接，访问特定内容时需在对应的分流组切换节点，如 ChatGPT 需在 ChatGPT 分组切换节点，以此类推<br><span aria-style="red">在不支持分流的客户端中</span> <span aria-style="primary">(包含全部手机客户端)</span>，每次切换节点后必须重启浏览器或者 APP</p>
<p aria-number="10">如果您在 专用客户端 或 官网 登录时输入的密码错误次数太多 (≥5)、会触发惩罚机制，请修改密码后等到 20分钟 再重试登录</p>
<p aria-number="11">以上步骤解决不了的，请在群组或在线聊天中联系管理员。<span aria-style="bold">为节约沟通成本，请先收集错误信息、详细描述问题、提供具体故障截图(请打码)</span>。<span aria-style="primary">他人无法猜到您大脑内的想法，请把您的想法转换为详细、具体、清晰的文字描述和截图，能尽快定位问题，从而帮助到您自己</span>。如有必要，可下载 Todesk 安装进行远程</p>
<p aria-number="12">在国外使用的用户请到群组联系管理员更换链接地址<span aria-style="primary">（节点不支持回国访问）</span></p>
</div>

<div class="tutorial-section"><h1>建议</h1>
<p aria-number="1"><span aria-style="primary">如无网站分流和游戏的需求</span>，可以选择 “自动选择” 节点，可以最大程度避免网络波动带来的使用影响。<span aria-style="red">但 IP 地址会随时更改，有固定地区 IP 需求的不要使用</span></p>
<p aria-number="2">Clash 系的软件 ( IPhone 里叫 Stash ) 请在规则界面每个分组选择 “自动选择”，Shadowrocket 请打开 “全局路由--启用回退”，专用客户端选择“自动选择”，路由里请设置故障转移</p>
</div>

<div class="tutorial-section"><h1>友情提示</h1>
<p aria-status="warning">建议使用 Google Voice、国外不实名电话卡 (Sim、Esim) 来注册国外一切可用手机号验证的服务<br>
    <span aria-style="red">其一是保护您的个人隐私，国外活动用国外号码，避免被社工库关联</span><br>
    <span aria-style="primary">其二是国内号码注册的国外账户，会出现不能注册、极易风控、功能限制等等问题</span>
</p>
<div aria-alert>
    <span>购买 Google Voice 或 国外不实名电话卡 (Sim、Esim)</span>
    <a href="https://shop.105179707.xyz" target="_blank">老衲杂货</a>
</div>-->
''';
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        child: Builder(
          builder: (context) => wrapViewScopes(
            context,
            SingleChildScrollView(child: HtmlDocView(html: html, baseUrl: 'https://example.com')),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('<!--'), findsNothing);
    expect(find.text('如果您使用中出现问题，请查看文章并逐一排除'), findsNothing);
  });
}
