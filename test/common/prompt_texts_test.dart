import 'package:fl_clash/common/prompt_defaults.g.dart';
import 'package:fl_clash/common/prompt_texts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => PromptTexts.apply(const {}));

  test('购买不同订阅的提示走 OSS prompts 覆盖', () {
    PromptTexts.apply(const {
      'zh_CN.shop.existingPlan.title': '站点自定义标题',
      'zh_CN.shop.existingPlan.offset': '站点自定义折抵说明',
    });

    expect(
      PromptTexts.text('shop.existingPlan.title', '兜底', locale: 'zh_CN'),
      '站点自定义标题',
    );
    expect(
      PromptTexts.text('shop.existingPlan.offset', '兜底', locale: 'zh_CN'),
      '站点自定义折抵说明',
    );
  });

  test('没下发时用内置默认文案，再回退调用方兜底', () {
    expect(
      PromptTexts.text('shop.existingPlan.override', '兜底', locale: 'zh_CN'),
      kPromptDefaults['zh_CN.shop.existingPlan.override'],
    );
    expect(
      PromptTexts.text('shop.existingPlan.override', '兜底', locale: 'fr'),
      kPromptDefaults['fr.shop.existingPlan.override'],
    );
    expect(
      PromptTexts.text('shop.existingPlan.nonexistent', '兜底', locale: 'zh_CN'),
      '兜底',
    );
  });
}
