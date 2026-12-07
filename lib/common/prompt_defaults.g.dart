// GENERATED from v2board site-config prompts — DO NOT EDIT MANUALLY.
//
// 内置默认文案（7 种界面语言）：没下发 prompts 时用它，保证弹窗与 EZ 一致；
// 站点的 prompts 节点可以按语言覆盖。
const kPromptDefaults = <String, String>{
  'zh_CN.notices.shop.title': '购买须知',
  'zh_CN.notices.shop.item1': '已有未过期订阅时，购买同等级订阅<strong>会被视为续费并追加订阅时长</strong>。',
  'zh_CN.notices.shop.item2': '<strong>续费不会重置当月已使用流量</strong>，流量用完后需另行购买重置流量包。',
  'zh_CN.notices.shop.item3': '购买不同等级订阅会<strong>覆盖当前订阅</strong>，请谨慎选择。',
  'zh_CN.notices.shop.item4':
      '重置流量包会清零当期已使用流量，但<strong>不会延长订阅到期日</strong>，到期日临近时不建议购买。',
  'zh_CN.notices.shop.item5':
      '常规套餐每月在订单日<strong>自动重置流量</strong>，未用完的流量不会累积到下个月。',
  'zh_CN.notices.shop.item6':
      '续费、新开通或重置流量后请等待约<strong>5 分钟</strong>再连接节点，并建议重启设备。',
  'zh_CN.notices.payment.title': '支付须知',
  'zh_CN.notices.payment.item1': '<strong>本站使用国际收费渠道，实际付款金额可能随实时汇率浮动。</strong>',
  'zh_CN.notices.payment.item2':
      '购买前请务必确保您熟悉 PC/Mac、移动设备等基础操作，并有阅读理解文字和图片的基础能力，能看懂本站的图文教程。',
  'zh_CN.notices.payment.item3':
      '如您无法阅读理解教程！请以您的具体设备型号及具体故障信息在搜索引擎(如百度)获取相关案列及解决信息。',
  'zh_CN.notices.payment.item4':
      '<strong style="color:red">在确保本站节点正常的前提下，本站不会因教程的理解问题提供技术支持，不因个人不会使用、或超出价格预期的要求而退款；请您务必知晓！您所购买的是线路节点服务，而非专业技术服务。</strong>',
  'zh_CN.notices.payment.confirm': '我已了解，继续支付',
  'zh_CN.notices.ticket.title': '工单须知',
  'zh_CN.notices.ticket.item1': '<strong>为节约沟通时间，请按以下要求提交工单。</strong>',
  'zh_CN.notices.ticket.item2': '请先收集错误信息，并详细说明操作系统、客户端、截图和联网方式。',
  'zh_CN.notices.ticket.item3': '请将问题转换为具体、清晰的文字描述和截图，以便尽快定位问题。',
  'zh_CN.notices.ticket.item4': '<strong>对于因描述不清而无法定位的问题，本站有权拒绝处理。</strong>',
  'zh_CN.notices.ticket.confirm': '我已了解',
  'zh_CN.shop.existingPlan.title': '您已有一个有效订阅',
  'zh_CN.shop.existingPlan.override': '购买不同的订阅将会覆盖当前订阅。不可恢复，请谨慎选择！',
  'zh_CN.shop.existingPlan.offset':
      '折抵计算逻辑按当前套餐剩余价值折算：本月周期没有用完的，按剩余天数 × 剩余流量比例计算（流量用得越多折抵越少）。非本月多出来的周期全额计算折抵。抵完后如有多出的金额则会退回余额！',
  'zh_CN.traffic.resetTitle': '购买流量重置',
  'zh_CN.traffic.resetIntro':
      '「重置流量」是一项付费服务：确认后将创建一笔「流量重置」订单，需另行支付费用（具体金额以下单后的支付页为准）。',
  'zh_CN.traffic.resetNotice': '重置流量并不会延长您的订阅有效期！不建议到期日(流量重置日)临近时进行流量重置！',
  'zh_CN.traffic.resetWillDo': '支付成功后，您将获得：',
  'zh_CN.traffic.resetItem1': '本周期已使用的流量清零，流量额度恢复到套餐全额。',
  'zh_CN.traffic.resetNotChange': '但不会延长订阅有效期，也不会改变到期时间、套餐内容和订阅链接。',
  'zh_CN.traffic.resetNoRefund': '订单支付后立即生效，无法撤销，费用不予退还。',
  'zh_CN.traffic.resetAdvice':
      '当前流量周期还剩 {days} 天，到期后流量会自动清零。如果您的流量够用、能等到自动重置，建议不要花钱购买。',
  'zh_CN.traffic.resetBlocked': '不允许重置',
  'zh_CN.traffic.resetBlockedExpiry':
      '您的订阅将在 {days} 天后到期（不足 {minDays} 天）。此时购买重置包，流量很快会随订阅一起失效，等于白花钱，系统已禁止购买。请先续费订阅。',
  'zh_CN.traffic.resetBlockedPeriod':
      '距下次流量自动重置仅剩 {days} 天（不足 {minDays} 天）。几天后流量会自动清零，现在购买等于白花钱，系统已禁止购买。',
  'zh_CN.traffic.resetConfirm': '我已了解，去支付',
  'zh_CN.traffic.extendTitle': '提前开启流量周期',
  'zh_CN.traffic.extendIntro': '「提前开启流量周期」的意思是：立即结束当前流量周期，开始下一个流量周期，不必等到自动重置日。',
  'zh_CN.traffic.extendNotice': '提前开启后，到期日先减 1 个自然月，再把日期调整到操作当天，流量重置日也会随之更新。',
  'zh_CN.traffic.extendWillDo': '确认后，系统会同时执行以下操作：',
  'zh_CN.traffic.extendItem1': '到期日先减 1 个自然月，再把日期改成今天（例如今天 12 月 7 日、2 月 9 日到期，操作后 1 月 7 日到期）；同时清零本周期已使用的流量，不会额外收费，已扣除时长不予退还。',
  'zh_CN.traffic.extendItem2': '2. 清零本周期已使用的流量，并按新周期重新计算可用流量。',
  'zh_CN.traffic.extendFree': '本次操作不额外收费，消耗的是您已购买的订阅时长。',
  'zh_CN.traffic.extendNoUndo': '操作一经确认立即生效，无法撤销，已扣除的订阅时长不予退还，请确认后再执行。',
  'zh_CN.traffic.extendHint': '您当前的订阅有效期还剩约 {months} 个月。',
  'zh_CN.traffic.extendAction': '确认无误请点击「我知道了」立即执行。',
  'zh_CN.traffic.extendBlocked':
      '您的订阅有效期不足 {minMonths} 个月。为避免扣除时长后订阅立即到期，系统已禁用此功能，请先续费订阅。',
  'zh_CN.traffic.extendBlockedPeriod':
      '距下次流量自动重置仅剩 {days} 天（不足 {minDays} 天），几天后流量会自动清零。此时提前开启会白扣订阅时长，系统已禁用此功能，请等待自动重置。',
  'zh_CN.traffic.extendNotAllowed': '',
  'zh_CN.traffic.extendDone': '',
  'zh_CN.traffic.extendConfirm': '我知道了',
  'zh_CN.checkin.success': '签到成功，恢复 {traffic} 流量',
  'zh_CN.checkin.alreadyDone': '您今天已经签到过，请勿重复签到',
  'zh_CN.checkin.noPlan': '您没有有效套餐，无法进行签到',
  'zh_CN.checkin.expired': '您的套餐已过期，无法进行签到',
  'zh_CN.checkin.failed': '签到失败，请稍后重试',
  'en.notices.shop.title': 'Purchase Notice',
  'en.notices.shop.item1':
      'If you already have an active subscription, purchasing the same plan level <strong>is treated as a renewal and adds subscription time</strong>.',
  'en.notices.shop.item2':
      '<strong>Renewal does not reset traffic already used in the current month.</strong> Purchase a traffic reset package if the current allowance is exhausted.',
  'en.notices.shop.item3':
      'Purchasing a different plan level will <strong>replace your current subscription</strong>. Choose carefully.',
  'en.notices.shop.item4':
      'A traffic reset package clears current-period usage but <strong>does not extend the subscription expiry date</strong>. It is not recommended near the expiry date.',
  'en.notices.shop.item5':
      'Regular plans <strong>reset traffic automatically</strong> each month on the order date. Unused traffic does not roll over.',
  'en.notices.shop.item6':
      'After renewal, activation, or a traffic reset, wait about <strong>5 minutes</strong> before connecting and restart the device if necessary.',
  'en.notices.payment.title': 'Payment Notice',
  'en.notices.payment.item1':
      '<strong>This site uses international payment channels, so the final amount may vary with real-time exchange rates.</strong>',
  'en.notices.payment.item2':
      'Before purchasing, make sure you are familiar with basic operations on PC/Mac and mobile devices, and have the basic ability to read and understand the text and images in the illustrated tutorial.',
  'en.notices.payment.item3':
      'If you cannot read and understand the tutorial! Please use your specific device model and error details to search the search engine (e.g., Baidu) for related cases and solutions.',
  'en.notices.payment.item4':
      '<strong style="color:red">Provided that our nodes are functioning normally, we do not provide technical support for difficulty understanding the tutorial, nor do we offer refunds for personal unfamiliarity or requests beyond the price expectation. Please be fully aware! You are purchasing network node service, not professional technical service.</strong>',
  'en.notices.payment.confirm': 'I understand, continue',
  'en.notices.ticket.title': 'Ticket Notice',
  'en.notices.ticket.item1':
      '<strong>To reduce communication time, please follow these requirements when submitting a ticket.</strong>',
  'en.notices.ticket.item2':
      'Collect the error details first and include the operating system, client name, relevant screenshots, and connection method.',
  'en.notices.ticket.item3':
      'Describe the issue in specific, clear text with screenshots so it can be identified as quickly as possible.',
  'en.notices.ticket.item4':
      '<strong>The site may decline tickets that cannot be diagnosed because the description is incomplete or unclear.</strong>',
  'en.notices.ticket.confirm': 'Got it',
  'en.shop.existingPlan.title': 'You already have an active subscription',
  'en.shop.existingPlan.override':
      'Purchasing a different subscription will overwrite the current subscription. This cannot be undone, please choose carefully!',
  'en.shop.existingPlan.offset':
      'Proration is based on the remaining value of your current plan: the unused part of this month\'s cycle is calculated as remaining days × remaining traffic ratio (the more traffic used, the less credit). Full cycles beyond this month are credited in full. If the credit exceeds the new order, the difference is refunded to your balance.',
  'en.traffic.resetTitle': 'Buy Traffic Reset',
  'en.traffic.resetIntro':
      'Traffic Reset is a paid service: confirming will create a "Traffic Reset" order and an additional payment is required (the exact amount is shown on the payment page after ordering).',
  'en.traffic.resetNotice':
      'Traffic reset does not extend your subscription! Do not purchase it when the expiration date (traffic reset day) is near!',
  'en.traffic.resetWillDo': 'After successful payment, you will get:',
  'en.traffic.resetItem1':
      'The traffic used in this cycle is reset to zero, and your traffic allowance is restored to the full plan amount.',
  'en.traffic.resetNotChange':
      'It does not extend your subscription or change the expiry date, plan contents or subscription link.',
  'en.traffic.resetNoRefund':
      'The order takes effect immediately after payment and cannot be cancelled; the fee is non-refundable.',
  'en.traffic.resetAdvice':
      'The current data cycle has {days} day(s) left, after which traffic resets automatically. If your current traffic is enough and you can wait for the automatic reset, we recommend not purchasing.',
  'en.traffic.resetBlocked': 'Not allowed',
  'en.traffic.resetBlockedExpiry':
      'Your subscription will expire in {days} day(s) (less than {minDays}). A reset package bought now would expire with your subscription shortly, wasting your money, so the system has disabled the purchase. Please renew your subscription first.',
  'en.traffic.resetBlockedPeriod':
      'Only {days} day(s) left until the next automatic traffic reset (less than {minDays}). Traffic will reset automatically in a few days, so buying now would waste your money. The system has disabled the purchase.',
  'en.traffic.resetConfirm': 'I understand, pay now',
  'en.traffic.extendTitle': 'Start Data Cycle Early',
  'en.traffic.extendIntro':
      'Starting the data cycle early means: end the current data cycle immediately and begin the next one, without waiting for the automatic reset day.',
  'en.traffic.extendNotice': 'After starting early, the expiry date is first moved back 1 natural month, then set to today; the traffic reset day follows the new date.',
  'en.traffic.extendWillDo':
      'Once confirmed, the system will do all of the following:',
  'en.traffic.extendItem1': 'The expiry date is moved back 1 natural month, then the day is set to today (e.g. today is Dec 7 and the expiry is Feb 9, it becomes Jan 7); used traffic this cycle is cleared. No extra charge, and the deducted time is not refundable.',
  'en.traffic.extendItem2':
      '2. Reset the traffic already used in this cycle and recalculate your available traffic for the new cycle.',
  'en.traffic.extendFree':
      'There is no extra charge for this action; it only uses subscription time you have already purchased.',
  'en.traffic.extendNoUndo':
      'This takes effect immediately once confirmed and cannot be undone. Deducted subscription time will not be refunded. Please confirm before proceeding.',
  'en.traffic.extendHint':
      'Your subscription currently has about {months} month(s) remaining. ',
  'en.traffic.extendAction':
      'If everything is correct, click "Got it" to proceed immediately.',
  'en.traffic.extendBlocked':
      'Your subscription has less than {minMonths} month(s) remaining. To avoid immediate expiry after deduction, this feature is disabled. Please renew your subscription first.',
  'en.traffic.extendBlockedPeriod':
      'Only {days} day(s) left until the next automatic traffic reset (less than {minDays}). Traffic will reset automatically in a few days, so starting the cycle early would waste subscription time. This feature is disabled; please wait for the automatic reset.',
  'en.traffic.extendNotAllowed': '',
  'en.traffic.extendDone': '',
  'en.traffic.extendConfirm': 'Got it',
  'en.checkin.success': 'Check-in successful. {traffic} of traffic restored',
  'en.checkin.alreadyDone': 'You have already checked in today',
  'en.checkin.noPlan': 'You need an active plan to check in',
  'en.checkin.expired': 'Your plan has expired, so check-in is unavailable',
  'en.checkin.failed': 'Check-in failed. Please try again later',
  'ja.notices.shop.title': '購入時の注意',
  'ja.notices.shop.item1':
      '有効なプランがある場合、同じレベルのプラン購入は<strong>更新として期間が追加</strong>されます。',
  'ja.notices.shop.item2':
      '<strong>更新で当月の使用済み通信量はリセットされません。</strong>必要な場合は通信量リセットパッケージを購入してください。',
  'ja.notices.shop.item3': '異なるレベルのプランは<strong>現在のプランを置き換えます</strong>。',
  'ja.notices.shop.item4': '通信量リセットは使用量を消去しますが、<strong>有効期限は延長しません</strong>。',
  'ja.notices.shop.item5': '通常プランの通信量は注文日に毎月自動リセットされ、未使用分は繰り越されません。',
  'ja.notices.shop.item6':
      '更新、開通、リセット後は<strong>5 分程度</strong>待ってから接続し、必要に応じて端末を再起動してください。',
  'ja.notices.payment.title': 'お支払いについて',
  'ja.notices.payment.item1':
      '<strong>国際決済チャネルを使用するため、実際の支払額は為替レートにより変動する場合があります。</strong>',
  'ja.notices.payment.item2':
      '購入前に、PC/Mac やモバイル端末の基本操作に慣れ、図解ガイドの文字と画像を読み取る基礎能力があることを必ずご確認ください。',
  'ja.notices.payment.item3':
      'ガイドを読み取れない場合は！具体的な端末型番とエラー内容で検索エンジン（例：百度）で関連事例や解決情報を検索してください。',
  'ja.notices.payment.item4':
      '<strong style="color:red">当サイトのノードが正常であることを前提に、ガイドの理解不足に対する技術サポートは提供せず、個人的な使い方の理解不足や価格期待を超える要求による返金にも応じません。ご了承ください！購入対象はネットワークノードサービスであり、専門的な技術サービスではありません。</strong>',
  'ja.notices.payment.confirm': '理解しました。支払いへ進む',
  'ja.notices.ticket.title': 'チケット作成時の注意',
  'ja.notices.ticket.item1': '<strong>迅速な対応のため、以下の内容を含めてください。</strong>',
  'ja.notices.ticket.item2': 'OS、クライアント名、関連するスクリーンショット、接続方法を記載してください。',
  'ja.notices.ticket.item3': '問題を具体的かつ明確に説明し、スクリーンショットを添付してください。',
  'ja.notices.ticket.item4':
      '<strong>説明不足で診断できないチケットは対応をお断りする場合があります。</strong>',
  'ja.notices.ticket.confirm': '了解しました',
  'ja.shop.existingPlan.title': '有効なプランがすでにあります',
  'ja.shop.existingPlan.override':
      '別のプランを購入すると現在のプランが上書きされます。復元できないため、慎重に選択してください。',
  'ja.shop.existingPlan.offset':
      '折抵は現在のプランの残存価値で計算します：今月のサイクルの未使用分は「残り日数 × 残り流量比率」で計算します（流量を使うほど折抵は少なくなります）。今月以降の余ったサイクルは全額で計算します。折抵後に余剰金額が発生した場合は残高に返金されます。',
  'ja.traffic.resetTitle': 'トラフィックリセットを購入',
  'ja.traffic.resetIntro':
      '「流量リセット」は有料サービスです。確認すると「流量リセット」注文が作成され、別途お支払いが必要です（実際の金額は注文後の支払いページに表示されます）。',
  'ja.traffic.resetNotice':
      '流量リセットはサブスクリプション期間を延長しません！有効期限日（流量リセット日）が近い場合は流量リセットを行わないでください！',
  'ja.traffic.resetWillDo': 'お支払い完了後、次の内容が適用されます：',
  'ja.traffic.resetItem1': '現在のサイクルで使用済みの流量がゼロになり、流量枠がプラン全額まで回復します。',
  'ja.traffic.resetNotChange':
      'ただし、サブスクリプション期間は延長されず、有効期限日・プラン内容・サブスクリプションリンクも変更されません。',
  'ja.traffic.resetNoRefund': '注文は支払い後に直ちに有効となり、取り消しできません。料金は返金されません。',
  'ja.traffic.resetAdvice':
      '現在の流量サイクルは残り {days} 日で、期限が来ると流量は自動的にリセットされます。流量が足りていて自動リセットを待てる場合は、購入しないことをおすすめします。',
  'ja.traffic.resetBlocked': 'リセット不可',
  'ja.traffic.resetBlockedExpiry':
      'サブスクリプションは {days} 日後に期限切れになります（{minDays} 日未満）。この状態でリセットパッケージを購入すると、流量はまもなくサブスクリプションとともに失効し、無駄になります。そのため購入は禁止されています。先にサブスクリプションを更新してください。',
  'ja.traffic.resetBlockedPeriod':
      '次回の自動流量リセットまで残り {days} 日（{minDays} 日未満）です。数日後に流量は自動的にリセットされるため、今購入しても無駄になります。そのため購入は禁止されています。',
  'ja.traffic.resetConfirm': '理解しました。支払いへ',
  'ja.traffic.extendTitle': '流量サイクルを前倒しで開始',
  'ja.traffic.extendIntro':
      '「流量サイクルを前倒しで開始」とは、自動リセット日を待たずに、現在の流量サイクルを直ちに終了して次の流量サイクルを開始することを意味します。',
  'ja.traffic.extendNotice': 'After starting early, the expiry date is first moved back 1 natural month, then set to today; the traffic reset day follows the new date.',
  'ja.traffic.extendWillDo': '確認すると、システムは次の処理を同時に実行します：',
  'ja.traffic.extendItem1': 'The expiry date is moved back 1 natural month, then the day is set to today (e.g. today is Dec 7 and the expiry is Feb 9, it becomes Jan 7); used traffic this cycle is cleared. No extra charge, and the deducted time is not refundable.',
  'ja.traffic.extendItem2':
      '2. 現在のサイクルで使用済みの流量をリセットし、新しいサイクルとして利用可能な流量を再計算します。',
  'ja.traffic.extendFree': 'この操作に追加料金はかかりません。すでに購入済みのサブスクリプション期間を消費するだけです。',
  'ja.traffic.extendNoUndo':
      '確認すると直ちに有効となり、取り消すことはできません。差し引かれた期間は返金されません。よく確認してから実行してください。',
  'ja.traffic.extendHint': '現在のサブスクリプション残り期間は約 {months} か月です。',
  'ja.traffic.extendAction': '問題がなければ「了解しました」をクリックして直ちに実行してください。',
  'ja.traffic.extendBlocked':
      'サブスクリプションの残り期間が {minMonths} か月未満です。差し引き後にすぐ期限切れになるのを避けるため、この機能は無効化されています。先にサブスクリプションを更新してください。',
  'ja.traffic.extendBlockedPeriod':
      '次回の自動流量リセットまで残り {days} 日（{minDays} 日未満）です。数日後に流量は自動的にリセットされるため、前倒しするとサブスクリプション期間が無駄になります。この機能は無効化されています。自動リセットをお待ちください。',
  'ja.traffic.extendNotAllowed': '',
  'ja.traffic.extendDone': '',
  'ja.traffic.extendConfirm': '了解しました',
  'ja.checkin.success': 'チェックイン完了。{traffic} の通信量を回復しました',
  'ja.checkin.alreadyDone': '今日はすでにチェックイン済みです',
  'ja.checkin.noPlan': '有効なプランがないためチェックインできません',
  'ja.checkin.expired': 'プランの有効期限が切れているためチェックインできません',
  'ja.checkin.failed': 'チェックインに失敗しました',
  'ko.notices.shop.title': '구매 안내',
  'ko.notices.shop.item1':
      '유효한 구독이 있는 경우 같은 등급의 플랜을 구매하면 <strong>갱신으로 처리되어 구독 기간이 추가</strong>됩니다.',
  'ko.notices.shop.item2':
      '<strong>갱신은 이번 달의 사용 트래픽을 초기화하지 않습니다.</strong> 필요하면 트래픽 재설정 패키지를 구매하세요.',
  'ko.notices.shop.item3': '다른 등급의 플랜은 <strong>현재 구독을 대체</strong>합니다.',
  'ko.notices.shop.item4':
      '트래픽 재설정은 사용량을 초기화하지만 <strong>구독 만료일을 연장하지 않습니다.</strong>',
  'ko.notices.shop.item5': '일반 플랜은 매월 주문일에 트래픽이 자동 초기화되며 미사용량은 이월되지 않습니다.',
  'ko.notices.shop.item6':
      '갱신, 개통 또는 재설정 후 <strong>약 5분</strong> 뒤에 연결하고 필요하면 기기를 재시작하세요.',
  'ko.notices.payment.title': '결제 안내',
  'ko.notices.payment.item1':
      '<strong>국제 결제 채널을 사용하므로 최종 결제액은 실시간 환율에 따라 변동할 수 있습니다.</strong>',
  'ko.notices.payment.item2':
      '구매 전에 PC/Mac 및 모바일 기기의 기본 조작에 익숙하고, 그림과 글이 포함된 가이드를 이해할 수 있는 기본 능력이 있는지 반드시 확인하세요.',
  'ko.notices.payment.item3':
      '가이드를 이해하지 못하는 경우! 구체적인 기기 모델과 오류 내용으로 검색 엔진(예: 바이두)에서 관련 사례 및 해결 정보를 검색하세요.',
  'ko.notices.payment.item4':
      '<strong style="color:red">당사 노드가 정상임을 전제로, 가이드 이해 문제에 대한 기술 지원을 제공하지 않으며, 개인적인 사용 미숙이나 가격 기대를 초과하는 요구에 대한 환불도 하지 않습니다. 반드시 인지하시기 바랍니다! 구매 대상은 네트워크 노드 서비스이며, 전문 기술 서비스가 아닙니다.</strong>',
  'ko.notices.payment.confirm': '확인했습니다. 결제 진행',
  'ko.notices.ticket.title': '티켓 안내',
  'ko.notices.ticket.item1': '<strong>원활한 지원을 위해 다음 정보를 포함하세요.</strong>',
  'ko.notices.ticket.item2': '운영체제, 클라이언트 이름, 관련 스크린샷, 연결 방식을 기재하세요.',
  'ko.notices.ticket.item3': '문제를 구체적이고 명확하게 설명하고 스크린샷을 첨부하세요.',
  'ko.notices.ticket.item4':
      '<strong>설명이 불분명하여 진단할 수 없는 티켓은 처리가 거부될 수 있습니다.</strong>',
  'ko.notices.ticket.confirm': '확인',
  'ko.shop.existingPlan.title': '이미 유효한 플랜이 있습니다',
  'ko.shop.existingPlan.override':
      '다른 플랜을 구매하면 현재 플랜이 덮어쓰기됩니다. 복구할 수 없으니 신중하게 선택하세요!',
  'ko.shop.existingPlan.offset':
      '차액 정산은 현재 플랜의 잔여 가치를 기준으로 합니다: 이번 달 주기의 남은 부분은 남은 일수 × 남은 트래픽 비율로 계산하며(트래픽을 많이 쓸수록 차액은 줄어듭니다), 이번 달 이후의 남은 주기는 전액으로 계산합니다. 정산 후 남는 금액은 잔액으로 환불됩니다.',
  'ko.traffic.resetTitle': '트래픽 초기화 구매',
  'ko.traffic.resetIntro':
      '「트래픽 초기화」는 유료 서비스입니다. 확인하면 「트래픽 초기화」 주문이 생성되며 별도로 결제해야 합니다(정확한 금액은 주문 후 결제 페이지에 표시됩니다).',
  'ko.traffic.resetNotice':
      '트래픽 초기화는 구독 기간을 연장하지 않습니다! 만료일(트래픽 초기화일)이 임박한 경우 트래픽 초기화를 하지 마세요!',
  'ko.traffic.resetWillDo': '결제가 완료되면 다음이 적용됩니다:',
  'ko.traffic.resetItem1': '현재 주기에서 사용한 트래픽이 0으로 초기화되고 트래픽 한도가 플랜 전액으로 복구됩니다.',
  'ko.traffic.resetNotChange':
      '단, 구독 기간은 연장되지 않으며 만료일, 플랜 내용, 구독 링크도 변경되지 않습니다.',
  'ko.traffic.resetNoRefund': '주문은 결제 후 즉시 적용되며 취소할 수 없습니다. 요금은 환불되지 않습니다.',
  'ko.traffic.resetAdvice':
      '현재 트래픽 주기는 {days}일 남았으며, 기간이 끝나면 트래픽이 자동으로 초기화됩니다. 트래픽이 충분하고 자동 초기화를 기다릴 수 있다면 구매하지 않는 것을 권장합니다.',
  'ko.traffic.resetBlocked': '리셋 불가',
  'ko.traffic.resetBlockedExpiry':
      '구독이 {days}일 후 만료됩니다({minDays}일 미만). 이때 초기화 패키지를 구매하면 트래픽이 곧 구독과 함께 만료되어 돈만 낭비되므로 구매가 금지되었습니다. 먼저 구독을 갱신하세요.',
  'ko.traffic.resetBlockedPeriod':
      '다음 자동 트래픽 초기화까지 {days}일 남았습니다({minDays}일 미만). 며칠 후 트래픽이 자동 초기화되므로 지금 구매하면 돈만 낭비됩니다. 구매가 금지되었습니다.',
  'ko.traffic.resetConfirm': '확인했습니다. 결제하기',
  'ko.traffic.extendTitle': '트래픽 주기 조기 시작',
  'ko.traffic.extendIntro':
      '「트래픽 주기 조기 시작」은 자동 초기화일을 기다리지 않고 현재 트래픽 주기를 즉시 종료하고 다음 트래픽 주기를 시작하는 것을 의미합니다.',
  'ko.traffic.extendNotice': 'After starting early, the expiry date is first moved back 1 natural month, then set to today; the traffic reset day follows the new date.',
  'ko.traffic.extendWillDo': '확인하면 시스템이 다음 작업을 동시에 수행합니다:',
  'ko.traffic.extendItem1': 'The expiry date is moved back 1 natural month, then the day is set to today (e.g. today is Dec 7 and the expiry is Feb 9, it becomes Jan 7); used traffic this cycle is cleared. No extra charge, and the deducted time is not refundable.',
  'ko.traffic.extendItem2':
      '2. 현재 주기에서 사용한 트래픽을 0으로 초기화하고 새 주기 기준으로 사용 가능한 트래픽을 다시 계산합니다.',
  'ko.traffic.extendFree': '이 작업에는 추가 요금이 없으며, 이미 구매한 구독 기간만 사용합니다.',
  'ko.traffic.extendNoUndo':
      '확인 즉시 적용되며 취소할 수 없습니다. 차감된 구독 기간은 환불되지 않으니 확인 후 진행하세요.',
  'ko.traffic.extendHint': '현재 구독 유효기간은 약 {months}개월 남았습니다. ',
  'ko.traffic.extendAction': '이상이 없으면 「확인했습니다」를 클릭하여 즉시 진행하세요.',
  'ko.traffic.extendBlocked':
      '구독 유효기간이 {minMonths}개월 미만입니다. 차감 후 구독이 바로 만료되는 것을 막기 위해 이 기능이 비활성화되었습니다. 먼저 구독을 갱신하세요.',
  'ko.traffic.extendBlockedPeriod':
      '다음 자동 트래픽 초기화까지 {days}일 남았습니다({minDays}일 미만). 며칠 후 트래픽이 자동 초기화되므로 조기 시작하면 구독 기간만 낭비됩니다. 이 기능이 비활성화되었습니다. 자동 초기화를 기다려 주세요.',
  'ko.traffic.extendNotAllowed': '',
  'ko.traffic.extendDone': '',
  'ko.traffic.extendConfirm': '확인',
  'ko.checkin.success': '체크인 완료. {traffic} 트래픽을 복구했습니다',
  'ko.checkin.alreadyDone': '오늘은 이미 체크인했습니다',
  'ko.checkin.noPlan': '유효한 플랜이 없어 체크인할 수 없습니다',
  'ko.checkin.expired': '플랜이 만료되어 체크인할 수 없습니다',
  'ko.checkin.failed': '체크인에 실패했습니다. 잠시 후 다시 시도하세요',
  'ru.notices.shop.title': 'Информация о покупке',
  'ru.notices.shop.item1':
      'Покупка тарифа того же уровня при активной подписке <strong>считается продлением</strong>.',
  'ru.notices.shop.item2':
      '<strong>Продление не сбрасывает уже использованный трафик.</strong>',
  'ru.notices.shop.item3':
      'Тариф другого уровня <strong>заменит текущую подписку</strong>.',
  'ru.notices.shop.item4':
      'Сброс трафика обнуляет использование, но <strong>не продлевает подписку</strong>.',
  'ru.notices.shop.item5':
      'Трафик обычных тарифов сбрасывается ежемесячно в дату заказа и не переносится.',
  'ru.notices.shop.item6':
      'После продления, активации или сброса подождите <strong>около 5 минут</strong>.',
  'ru.notices.payment.title': 'Уведомление об оплате',
  'ru.notices.payment.item1':
      '<strong>Из-за международного платежного канала итоговая сумма может меняться вместе с курсом валют.</strong>',
  'ru.notices.payment.item2':
      'Перед покупкой обязательно убедитесь, что вы владеете базовыми операциями на PC/Mac и мобильных устройствах и способны читать и понимать текст и изображения в иллюстрированной инструкции.',
  'ru.notices.payment.item3':
      'Если вы не можете понять инструкцию! Используйте конкретную модель устройства и данные об ошибке для поиска в поисковой системе (например, Baidu) соответствующих примеров и решений.',
  'ru.notices.payment.item4':
      '<strong style="color:red">При условии, что наши узлы работают нормально, мы не предоставляем техническую поддержку по вопросам понимания инструкции и не возвращаем деньги за личное неумение или требования, выходящие за рамки цены. Пожалуйста, примите это к сведению! Вы покупаете услугу сетевых узлов, а не профессиональный технический сервис.</strong>',
  'ru.notices.payment.confirm': 'Понятно, перейти к оплате',
  'ru.notices.ticket.title': 'Правила тикета',
  'ru.notices.ticket.item1':
      '<strong>Для быстрого ответа укажите следующие данные.</strong>',
  'ru.notices.ticket.item2':
      'Укажите ОС, клиент, приложите скриншоты и опишите способ подключения.',
  'ru.notices.ticket.item3': 'Опишите проблему конкретно и понятно.',
  'ru.notices.ticket.item4':
      '<strong>Тикеты, которые нельзя диагностировать из-за неясного описания, могут быть отклонены.</strong>',
  'ru.notices.ticket.confirm': 'Понятно',
  'ru.shop.existingPlan.title': 'У вас есть активный план',
  'ru.shop.existingPlan.override':
      'Покупка другого плана перезапишет текущий план. Восстановление невозможно, выбирайте внимательно!',
  'ru.shop.existingPlan.offset':
      'Перерасчёт считается по остаточной стоимости текущего плана: неиспользованная часть текущего месяца рассчитывается как оставшиеся дни × доля оставшегося трафика (чем больше трафика израсходовано, тем меньше зачёт). Полные циклы после текущего месяца учитываются полностью. Если после зачёта остаётся лишняя сумма, она возвращается на баланс.',
  'ru.traffic.resetTitle': 'Купить сброс трафика',
  'ru.traffic.resetIntro':
      '«Сброс трафика» — платная услуга: после подтверждения будет создан заказ «Сброс трафика», и потребуется отдельная оплата (точная сумма указывается на странице оплаты после оформления заказа).',
  'ru.traffic.resetNotice':
      'Сброс трафика не продлевает срок подписки! Не выполняйте сброс, если близко дата окончания (день сброса трафика)!',
  'ru.traffic.resetWillDo': 'После успешной оплаты вы получите:',
  'ru.traffic.resetItem1':
      'Трафик, использованный в текущем цикле, обнуляется, а лимит трафика восстанавливается до полного объёма плана.',
  'ru.traffic.resetNotChange':
      'При этом срок подписки не продлевается, дата окончания, состав плана и ссылка на подписку не меняются.',
  'ru.traffic.resetNoRefund':
      'Заказ вступает в силу сразу после оплаты, отменить его нельзя, стоимость не возвращается.',
  'ru.traffic.resetAdvice':
      'До конца текущего цикла трафика осталось {days} дн., после чего трафик сбросится автоматически. Если вам хватает трафика и вы можете дождаться автоматического сброса, покупать не рекомендуется.',
  'ru.traffic.resetBlocked': 'Недоступно',
  'ru.traffic.resetBlockedExpiry':
      'Подписка истекает через {days} дн. (менее {minDays}). Если купить пакет сброса сейчас, трафик скоро исчезнет вместе с подпиской — это пустая трата денег, поэтому покупка запрещена. Сначала продлите подписку.',
  'ru.traffic.resetBlockedPeriod':
      'До следующего автоматического сброса трафика осталось {days} дн. (менее {minDays}). Через несколько дней трафик сбросится автоматически, поэтому покупка сейчас — пустая трата денег. Покупка запрещена.',
  'ru.traffic.resetConfirm': 'Понятно, оплатить',
  'ru.traffic.extendTitle': 'Досрочно начать цикл трафика',
  'ru.traffic.extendIntro':
      '«Досрочно начать цикл трафика» означает: немедленно завершить текущий цикл трафика и начать следующий, не дожидаясь дня автоматического сброса.',
  'ru.traffic.extendNotice': 'After starting early, the expiry date is first moved back 1 natural month, then set to today; the traffic reset day follows the new date.',
  'ru.traffic.extendWillDo':
      'После подтверждения система одновременно выполнит следующее:',
  'ru.traffic.extendItem1': 'The expiry date is moved back 1 natural month, then the day is set to today (e.g. today is Dec 7 and the expiry is Feb 9, it becomes Jan 7); used traffic this cycle is cleared. No extra charge, and the deducted time is not refundable.',
  'ru.traffic.extendItem2':
      '2. Обнулит трафик, использованный в текущем цикле, и пересчитает доступный трафик для нового цикла.',
  'ru.traffic.extendFree':
      'За это действие дополнительная плата не взимается — расходуется уже оплаченный срок подписки.',
  'ru.traffic.extendNoUndo':
      'Действие вступает в силу сразу после подтверждения и не может быть отменено. Вычтенный срок подписки не возвращается. Пожалуйста, подтвердите перед выполнением.',
  'ru.traffic.extendHint':
      'Сейчас у вашей подписки осталось около {months} мес. ',
  'ru.traffic.extendAction':
      'Если всё верно, нажмите «Понятно», чтобы выполнить сразу.',
  'ru.traffic.extendBlocked':
      'Остаток подписки менее {minMonths} мес. Чтобы подписка не закончилась сразу после вычета, эта функция отключена. Сначала продлите подписку.',
  'ru.traffic.extendBlockedPeriod':
      'До следующего автоматического сброса трафика осталось {days} дн. (менее {minDays}). Через несколько дней трафик сбросится автоматически, поэтому досрочный запуск только зря потратит срок подписки. Функция отключена; дождитесь автоматического сброса.',
  'ru.traffic.extendNotAllowed': '',
  'ru.traffic.extendDone': '',
  'ru.traffic.extendConfirm': 'Понятно',
  'ru.checkin.success': 'Отметка выполнена, восстановлено {traffic} трафика',
  'ru.checkin.alreadyDone': 'Сегодня вы уже отметились',
  'ru.checkin.noPlan': 'Нет активного тарифа, отметка недоступна',
  'ru.checkin.expired': 'Срок тарифа истёк, отметка недоступна',
  'ru.checkin.failed': 'Не удалось выполнить отметку',
  'fr.notices.shop.title': 'Purchase Notice',
  'fr.notices.shop.item1':
      'If you already have an active subscription, purchasing the same plan level <strong>is treated as a renewal and adds subscription time</strong>.',
  'fr.notices.shop.item2':
      '<strong>Renewal does not reset traffic already used in the current month.</strong> Purchase a traffic reset package if the current allowance is exhausted.',
  'fr.notices.shop.item3':
      'Purchasing a different plan level will <strong>replace your current subscription</strong>. Choose carefully.',
  'fr.notices.shop.item4':
      'A traffic reset package clears current-period usage but <strong>does not extend the subscription expiry date</strong>. It is not recommended near the expiry date.',
  'fr.notices.shop.item5':
      'Regular plans <strong>reset traffic automatically</strong> each month on the order date. Unused traffic does not roll over.',
  'fr.notices.shop.item6':
      'After renewal, activation, or a traffic reset, wait about <strong>5 minutes</strong> before connecting and restart the device if necessary.',
  'fr.notices.payment.title': 'Payment Notice',
  'fr.notices.payment.item1':
      '<strong>This site uses international payment channels, so the final amount may vary with real-time exchange rates.</strong>',
  'fr.notices.payment.item2':
      'Before purchasing, make sure you are familiar with basic operations on PC/Mac and mobile devices, and have the basic ability to read and understand the text and images in the illustrated tutorial.',
  'fr.notices.payment.item3':
      'If you cannot read and understand the tutorial! Please use your specific device model and error details to search the search engine (e.g., Baidu) for related cases and solutions.',
  'fr.notices.payment.item4':
      '<strong style="color:red">Provided that our nodes are functioning normally, we do not provide technical support for difficulty understanding the tutorial, nor do we offer refunds for personal unfamiliarity or requests beyond the price expectation. Please be fully aware! You are purchasing network node service, not professional technical service.</strong>',
  'fr.notices.payment.confirm': 'I understand, continue',
  'fr.notices.ticket.title': 'Ticket Notice',
  'fr.notices.ticket.item1':
      '<strong>To reduce communication time, please follow these requirements when submitting a ticket.</strong>',
  'fr.notices.ticket.item2':
      'Collect the error details first and include the operating system, client name, relevant screenshots, and connection method.',
  'fr.notices.ticket.item3':
      'Describe the issue in specific, clear text with screenshots so it can be identified as quickly as possible.',
  'fr.notices.ticket.item4':
      '<strong>The site may decline tickets that cannot be diagnosed because the description is incomplete or unclear.</strong>',
  'fr.notices.ticket.confirm': 'Got it',
  'fr.shop.existingPlan.title': 'Vous avez déjà un abonnement actif',
  'fr.shop.existingPlan.override':
      'L\'achat d\'un autre abonnement remplacera l\'abonnement actuel. Cette action est irréversible, choisissez avec prudence !',
  'fr.shop.existingPlan.offset':
      'La déduction est calculée sur la valeur restante de votre forfait actuel : la partie non utilisée du cycle en cours est calculée au prorata des jours restants × de la part de trafic restante (plus vous avez consommé de trafic, moins la déduction est élevée). Les cycles complets au-delà du mois en cours sont déduits en totalité. Si la déduction dépasse le montant de la nouvelle commande, le surplus est remboursé sur votre solde.',
  'fr.traffic.resetTitle': 'Acheter une réinitialisation',
  'fr.traffic.resetIntro':
      'Traffic Reset is a paid service: confirming will create a "Traffic Reset" order and an additional payment is required (the exact amount is shown on the payment page after ordering).',
  'fr.traffic.resetNotice':
      'Traffic reset does not extend your subscription! Do not purchase it when the expiration date (traffic reset day) is near!',
  'fr.traffic.resetWillDo': 'After successful payment, you will get:',
  'fr.traffic.resetItem1':
      'The traffic used in this cycle is reset to zero, and your traffic allowance is restored to the full plan amount.',
  'fr.traffic.resetNotChange':
      'It does not extend your subscription or change the expiry date, plan contents or subscription link.',
  'fr.traffic.resetNoRefund':
      'The order takes effect immediately after payment and cannot be cancelled; the fee is non-refundable.',
  'fr.traffic.resetAdvice':
      'The current data cycle has {days} day(s) left, after which traffic resets automatically. If your current traffic is enough and you can wait for the automatic reset, we recommend not purchasing.',
  'fr.traffic.resetBlocked': 'Not allowed',
  'fr.traffic.resetBlockedExpiry':
      'Your subscription will expire in {days} day(s) (less than {minDays}). A reset package bought now would expire with your subscription shortly, wasting your money, so the system has disabled the purchase. Please renew your subscription first.',
  'fr.traffic.resetBlockedPeriod':
      'Only {days} day(s) left until the next automatic traffic reset (less than {minDays}). Traffic will reset automatically in a few days, so buying now would waste your money. The system has disabled the purchase.',
  'fr.traffic.resetConfirm': 'I understand, pay now',
  'fr.traffic.extendTitle': 'Start Data Cycle Early',
  'fr.traffic.extendIntro':
      'Starting the data cycle early means: end the current data cycle immediately and begin the next one, without waiting for the automatic reset day.',
  'fr.traffic.extendNotice': 'After starting early, the expiry date is first moved back 1 natural month, then set to today; the traffic reset day follows the new date.',
  'fr.traffic.extendWillDo':
      'Once confirmed, the system will do all of the following:',
  'fr.traffic.extendItem1': 'The expiry date is moved back 1 natural month, then the day is set to today (e.g. today is Dec 7 and the expiry is Feb 9, it becomes Jan 7); used traffic this cycle is cleared. No extra charge, and the deducted time is not refundable.',
  'fr.traffic.extendItem2':
      '2. Reset the traffic already used in this cycle and recalculate your available traffic for the new cycle.',
  'fr.traffic.extendFree':
      'There is no extra charge for this action; it only uses subscription time you have already purchased.',
  'fr.traffic.extendNoUndo':
      'This takes effect immediately once confirmed and cannot be undone. Deducted subscription time will not be refunded. Please confirm before proceeding.',
  'fr.traffic.extendHint':
      'Your subscription currently has about {months} month(s) remaining. ',
  'fr.traffic.extendAction':
      'If everything is correct, click "Got it" to proceed immediately.',
  'fr.traffic.extendBlocked':
      'Your subscription has less than {minMonths} month(s) remaining. To avoid immediate expiry after deduction, this feature is disabled. Please renew your subscription first.',
  'fr.traffic.extendBlockedPeriod':
      'Only {days} day(s) left until the next automatic traffic reset (less than {minDays}). Traffic will reset automatically in a few days, so starting the cycle early would waste subscription time. This feature is disabled; please wait for the automatic reset.',
  'fr.traffic.extendNotAllowed': '',
  'fr.traffic.extendDone': '',
  'fr.traffic.extendConfirm': 'Got it',
  'fr.checkin.success': 'Check-in successful. {traffic} of traffic restored',
  'fr.checkin.alreadyDone': 'You have already checked in today',
  'fr.checkin.noPlan': 'You need an active plan to check in',
  'fr.checkin.expired': 'Your plan has expired, so check-in is unavailable',
  'fr.checkin.failed': 'Check-in failed. Please try again later',
  'es.notices.shop.title': 'Purchase Notice',
  'es.notices.shop.item1':
      'If you already have an active subscription, purchasing the same plan level <strong>is treated as a renewal and adds subscription time</strong>.',
  'es.notices.shop.item2':
      '<strong>Renewal does not reset traffic already used in the current month.</strong> Purchase a traffic reset package if the current allowance is exhausted.',
  'es.notices.shop.item3':
      'Purchasing a different plan level will <strong>replace your current subscription</strong>. Choose carefully.',
  'es.notices.shop.item4':
      'A traffic reset package clears current-period usage but <strong>does not extend the subscription expiry date</strong>. It is not recommended near the expiry date.',
  'es.notices.shop.item5':
      'Regular plans <strong>reset traffic automatically</strong> each month on the order date. Unused traffic does not roll over.',
  'es.notices.shop.item6':
      'After renewal, activation, or a traffic reset, wait about <strong>5 minutes</strong> before connecting and restart the device if necessary.',
  'es.notices.payment.title': 'Payment Notice',
  'es.notices.payment.item1':
      '<strong>This site uses international payment channels, so the final amount may vary with real-time exchange rates.</strong>',
  'es.notices.payment.item2':
      'Before purchasing, make sure you are familiar with basic operations on PC/Mac and mobile devices, and have the basic ability to read and understand the text and images in the illustrated tutorial.',
  'es.notices.payment.item3':
      'If you cannot read and understand the tutorial! Please use your specific device model and error details to search the search engine (e.g., Baidu) for related cases and solutions.',
  'es.notices.payment.item4':
      '<strong style="color:red">Provided that our nodes are functioning normally, we do not provide technical support for difficulty understanding the tutorial, nor do we offer refunds for personal unfamiliarity or requests beyond the price expectation. Please be fully aware! You are purchasing network node service, not professional technical service.</strong>',
  'es.notices.payment.confirm': 'I understand, continue',
  'es.notices.ticket.title': 'Ticket Notice',
  'es.notices.ticket.item1':
      '<strong>To reduce communication time, please follow these requirements when submitting a ticket.</strong>',
  'es.notices.ticket.item2':
      'Collect the error details first and include the operating system, client name, relevant screenshots, and connection method.',
  'es.notices.ticket.item3':
      'Describe the issue in specific, clear text with screenshots so it can be identified as quickly as possible.',
  'es.notices.ticket.item4':
      '<strong>The site may decline tickets that cannot be diagnosed because the description is incomplete or unclear.</strong>',
  'es.notices.ticket.confirm': 'Got it',
  'es.shop.existingPlan.title': 'Ya tienes una suscripción activa',
  'es.shop.existingPlan.override':
      'Comprar otra suscripción sobrescribirá la suscripción actual. Esta acción no se puede deshacer, ¡elige con cuidado!',
  'es.shop.existingPlan.offset':
      'El descuento se calcula según el valor restante de tu plan actual: la parte no utilizada del ciclo de este mes se calcula como días restantes × proporción de tráfico restante (cuanto más tráfico hayas usado, menor será el descuento). Los ciclos completos posteriores a este mes se descuentan en su totalidad. Si el descuento supera el importe del nuevo pedido, el excedente se devuelve a tu saldo.',
  'es.traffic.resetTitle': 'Comprar restablecimiento',
  'es.traffic.resetIntro':
      'Traffic Reset is a paid service: confirming will create a "Traffic Reset" order and an additional payment is required (the exact amount is shown on the payment page after ordering).',
  'es.traffic.resetNotice':
      'Traffic reset does not extend your subscription! Do not purchase it when the expiration date (traffic reset day) is near!',
  'es.traffic.resetWillDo': 'After successful payment, you will get:',
  'es.traffic.resetItem1':
      'The traffic used in this cycle is reset to zero, and your traffic allowance is restored to the full plan amount.',
  'es.traffic.resetNotChange':
      'It does not extend your subscription or change the expiry date, plan contents or subscription link.',
  'es.traffic.resetNoRefund':
      'The order takes effect immediately after payment and cannot be cancelled; the fee is non-refundable.',
  'es.traffic.resetAdvice':
      'The current data cycle has {days} day(s) left, after which traffic resets automatically. If your current traffic is enough and you can wait for the automatic reset, we recommend not purchasing.',
  'es.traffic.resetBlocked': 'Not allowed',
  'es.traffic.resetBlockedExpiry':
      'Your subscription will expire in {days} day(s) (less than {minDays}). A reset package bought now would expire with your subscription shortly, wasting your money, so the system has disabled the purchase. Please renew your subscription first.',
  'es.traffic.resetBlockedPeriod':
      'Only {days} day(s) left until the next automatic traffic reset (less than {minDays}). Traffic will reset automatically in a few days, so buying now would waste your money. The system has disabled the purchase.',
  'es.traffic.resetConfirm': 'I understand, pay now',
  'es.traffic.extendTitle': 'Start Data Cycle Early',
  'es.traffic.extendIntro':
      'Starting the data cycle early means: end the current data cycle immediately and begin the next one, without waiting for the automatic reset day.',
  'es.traffic.extendNotice': 'After starting early, the expiry date is first moved back 1 natural month, then set to today; the traffic reset day follows the new date.',
  'es.traffic.extendWillDo':
      'Once confirmed, the system will do all of the following:',
  'es.traffic.extendItem1': 'The expiry date is moved back 1 natural month, then the day is set to today (e.g. today is Dec 7 and the expiry is Feb 9, it becomes Jan 7); used traffic this cycle is cleared. No extra charge, and the deducted time is not refundable.',
  'es.traffic.extendItem2':
      '2. Reset the traffic already used in this cycle and recalculate your available traffic for the new cycle.',
  'es.traffic.extendFree':
      'There is no extra charge for this action; it only uses subscription time you have already purchased.',
  'es.traffic.extendNoUndo':
      'This takes effect immediately once confirmed and cannot be undone. Deducted subscription time will not be refunded. Please confirm before proceeding.',
  'es.traffic.extendHint':
      'Your subscription currently has about {months} month(s) remaining. ',
  'es.traffic.extendAction':
      'If everything is correct, click "Got it" to proceed immediately.',
  'es.traffic.extendBlocked':
      'Your subscription has less than {minMonths} month(s) remaining. To avoid immediate expiry after deduction, this feature is disabled. Please renew your subscription first.',
  'es.traffic.extendBlockedPeriod':
      'Only {days} day(s) left until the next automatic traffic reset (less than {minDays}). Traffic will reset automatically in a few days, so starting the cycle early would waste subscription time. This feature is disabled; please wait for the automatic reset.',
  'es.traffic.extendNotAllowed': '',
  'es.traffic.extendDone': '',
  'es.traffic.extendConfirm': 'Got it',
  'es.checkin.success': 'Check-in successful. {traffic} of traffic restored',
  'es.checkin.alreadyDone': 'You have already checked in today',
  'es.checkin.noPlan': 'You need an active plan to check in',
  'es.checkin.expired': 'Your plan has expired, so check-in is unavailable',
  'es.checkin.failed': 'Check-in failed. Please try again later',
};
