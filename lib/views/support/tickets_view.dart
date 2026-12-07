import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/prompt_texts.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/shop/shop_notice.dart';
import 'package:fl_clash/widgets/widgets.dart';

import 'auto_toast.dart';
import 'inline_notice.dart';
import 'panel_card.dart';
import 'sheet_page.dart';
import 'sheet_ui.dart';
import 'package:flutter/material.dart' show CircularProgressIndicator;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 客服工单：列表 / 新建 / 详情回复，全部走面板的 ticket 接口。
Future<void> showTicketsPage(BuildContext context) {
  return openSheetPage<void>(context, const _TicketsPage());
}

enum _TicketsMode { list, compose, detail }

class _TicketsPage extends StatefulWidget {
  const _TicketsPage();

  @override
  State<_TicketsPage> createState() => _TicketsPageState();
}

class _TicketsPageState extends State<_TicketsPage>
    with InlineNoticeMixin<_TicketsPage> {
  _TicketsMode _mode = _TicketsMode.list;
  List<Map<String, dynamic>> _tickets = const [];
  int? _detailId;
  String? _detailSubject;
  final _detailKey = GlobalKey<_TicketDetailState>();
  bool _loading = true;
  String? _error;

  @override
  static bool _noticeShown = false;

  void initState() {
    super.initState();
    // 进入工单先看一次工单须知（文案走站点 prompts，可后台改）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_noticeShown || !mounted) {
        return;
      }
      _noticeShown = true;
      unawaited(showTicketNotice(context));
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tickets = await SiteApi.tickets();
      if (!mounted) return;
      // 面板语义：status 0 为打开，1 为用户已关闭（close 接口置 1）。
      setState(() {
        _tickets = tickets
            .where((item) => (item['status'] as num?)?.toInt() == 0)
            .toList(growable: false);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = userFacingErrorMessage(e, context.appLocalizations);
      });
    }
  }

  void _backToList([String? message]) {
    setState(() {
      _mode = _TicketsMode.list;
      _detailId = null;
    });
    if (message != null) {
      showTipDialog(context, message);
    }
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    return SheetPageScaffold(
      title: _mode == _TicketsMode.detail
          ? (_detailSubject ?? l10n.ticketTitle)
          : l10n.myTickets,
      trailing: _mode == _TicketsMode.detail
          ? _TicketCloseAction(onTap: () => _detailKey.currentState?.close())
          : null,
      onBack: _mode == _TicketsMode.detail ? () => _backToList() : null,
      child: switch (_mode) {
        _TicketsMode.list => _buildList(context),
        _TicketsMode.compose => const SizedBox.shrink(),
        _TicketsMode.detail => _TicketDetail(
          key: _detailKey,
          id: _detailId!,
          onClosed: () => _backToList(),
          onSubject: (subject) {
            if (mounted && subject != _detailSubject) {
              setState(() => _detailSubject = subject);
            }
          },
        ),
      },
    );
  }

  Future<void> _openCompose(BuildContext context) async {
    // 二开口径：同一时间只允许一个未关闭工单，已有就弹提示不进入表单。
    if (_tickets.isNotEmpty) {
      showTipDialog(
        context,
        PromptTexts.text(
          'ticket.exists',
          context.appLocalizations.ticketExistsTip,
        ),
      );
      return;
    }
    final notice = await openSidePage<String?>(context, const _TicketCompose());
    if (!mounted) return;
    if (notice != null) {
      _backToList(notice);
    }
  }

  String _priorityLabel(int level) {
    final l10n = context.appLocalizations;
    return switch (level) {
      3 => l10n.priorityHigh,
      2 => l10n.priorityMedium,
      _ => l10n.priorityLow,
    };
  }

  Widget _buildList(BuildContext context) {
    final l10n = context.appLocalizations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildNotice(context),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: AppTextStyle.callout.of(context),
                  ),
                )
              : _tickets.isEmpty
              // 空态也要留着「新建工单」：之前按钮只在有工单的 Stack 里，
              // 一条工单都没有时整个入口就消失了。
              ? Stack(
                  children: [
                    Center(
                      child: Text(
                        l10n.noTickets,
                        style: AppTextStyle.callout.of(context),
                      ),
                    ),
                    Positioned(
                      right: 4,
                      bottom: 12,
                      child: SheetActionButton(
                        label: l10n.newTicket,
                        onPressed: () => unawaited(_openCompose(context)),
                      ),
                    ),
                  ],
                )
              : Stack(
                  children: [
                    ListView.separated(
                      padding: const EdgeInsets.only(bottom: 80),
                      itemCount: _tickets.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, index) {
                        final ticket = _tickets[index];
                        final id = (ticket['id'] as num?)?.toInt();
                        final level = (ticket['level'] as num?)?.toInt() ?? 0;
                        return PanelCard(
                          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                          onTap: id == null
                              ? null
                              : () => setState(() {
                                  _detailId = id;
                                  _mode = _TicketsMode.detail;
                                }),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      ticket['subject']?.toString() ?? '-',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyle.callout
                                          .of(context)
                                          .copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${_formatTime(ticket['created_at'])} · '
                                      '${l10n.waitingReply} · '
                                      '${_priorityLabel(level)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyle.footnote
                                          .of(context)
                                          .copyWith(
                                            color: context
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              GlyphIcon(
                                AppGlyphs.chevronForward,
                                size: 14,
                                color: context.colorScheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    Positioned(
                      right: 4,
                      bottom: 12,
                      child: SheetActionButton(
                        label: l10n.newTicket,
                        onPressed: () => unawaited(_openCompose(context)),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _TicketCompose extends StatefulWidget {
  const _TicketCompose();

  @override
  State<_TicketCompose> createState() => _TicketComposeState();
}

class _TicketComposeState extends State<_TicketCompose>
    with InlineNoticeMixin<_TicketCompose> {
  final _subject = TextEditingController();
  final _message = TextEditingController();
  int _level = 2;
  bool _submitting = false;
  bool _uploading = false;

  @override
  void dispose() {
    _subject.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = context.appLocalizations;
    if (_subject.text.trim().isEmpty) {
      showTipDialog(context, l10n.ticketSubjectHint);
      return;
    }
    if (_message.text.trim().length < 30) {
      await dialogs.showAlert(
        title: l10n.newTicket,
        message: TextSpan(text: l10n.errTicketMessageTooShort),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      await SiteApi.createTicket(
        subject: _subject.text.trim(),
        level: _level,
        message: _message.text.trim(),
      );
      if (!mounted) return;
      setState(() => _submitting = false);
      // 建单成功必须是弹窗，不用顶部/内联提示。
      await dialogs.showAlert(
        title: l10n.newTicket,
        message: TextSpan(text: l10n.ticketCreated),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showTipDialog(context, userFacingErrorMessage(e, l10n));
    }
  }

  /// 选图 → 上传 → 把图片地址追加到正文（面板按 markdown 渲染）。
  Future<void> _pickImage() async {
    final l10n = context.appLocalizations;
    setState(() => _uploading = true);
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: l10n.uploadImage,
        type: FileType.image,
      ).timeout(const Duration(minutes: 2), onTimeout: () => null);
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || !mounted) return;
      final name = file.name.isNotEmpty ? file.name : 'image.png';
      final url = await SiteApi.uploadImage(bytes: bytes, filename: name);
      if (!mounted) return;
      final text = _message.text;
      _message.text = text.isEmpty ? '![]($url)' : '$text\n\n![]($url)';
      _message.selection = TextSelection.collapsed(
        offset: _message.text.length,
      );
    } catch (e) {
      if (!mounted) return;
      final message = userFacingErrorMessage(e, l10n);
      // Linux 精简桌面没有 xdg-desktop-portal 时，选图会抛 DBus ServiceUnknown。
      final portalMissing =
          message.contains('org.freedesktop.portal') ||
          message.contains('DBus.Error.ServiceUnknown');
      showTipDialog(
        context,
        portalMissing ? l10n.uploadImagePortalMissing : message,
      );
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return SidePageScaffold(
      title: l10n.newTicket,
      child: ListView(
        padding: EdgeInsets.only(bottom: 12 + keyboard),
        children: [
          buildNotice(context),
          TextField(
            controller: _subject,
            decoration: InputDecoration(hintText: l10n.ticketSubjectHint),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in [
                (1, l10n.priorityLow),
                (2, l10n.priorityMedium),
                (3, l10n.priorityHigh),
              ])
                SheetChoiceChip(
                  label: entry.$2,
                  selected: _level == entry.$1,
                  onTap: () => setState(() => _level = entry.$1),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _message,
            minLines: 8,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            decoration: InputDecoration(hintText: l10n.ticketMessageHint),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: EdgeInsets.only(bottom: keyboard > 0 ? 8 : 0),
            child: Row(
              children: [
                // 上传图片：描边胶囊 + 图片图标
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _uploading || _submitting
                      ? null
                      : () => unawaited(_pickImage()),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: context.colorScheme.outlineVariant,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GlyphIcon(
                          AppGlyphs.photos,
                          size: 18,
                          color: context.colorScheme.onSurface,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          l10n.uploadImage,
                          style: AppTextStyle.callout
                              .of(context)
                              .copyWith(color: context.colorScheme.onSurface),
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                // 取消：纯文字
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    child: Text(
                      l10n.cancel,
                      style: AppTextStyle.callout
                          .of(context)
                          .copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // 提交：实心胶囊
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _submitting || _uploading
                      ? null
                      : () => unawaited(_submit()),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: context.colorScheme.primary,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Text(
                      l10n.submit,
                      style: AppTextStyle.callout
                          .of(context)
                          .copyWith(
                            color: context.colorScheme.onPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TicketDetail extends StatefulWidget {
  const _TicketDetail({
    super.key,
    required this.id,
    required this.onSubject,
    required this.onClosed,
  });

  final int id;
  final ValueChanged<String> onSubject;
  final VoidCallback onClosed;

  @override
  State<_TicketDetail> createState() => _TicketDetailState();
}

class _TicketDetailState extends State<_TicketDetail>
    with InlineNoticeMixin<_TicketDetail> {
  final _reply = TextEditingController();
  Map<String, dynamic>? _detail;
  bool _loading = true;
  bool _sending = false;
  bool _uploadingReply = false;

  Timer? _poll;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    // 管理员回复后自动出现：每 5 秒拉一次详情。
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && !_sending) {
        unawaited(_load(silent: true));
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _reply.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    final detail = await SiteApi.ticketDetail(widget.id);
    if (!mounted) return;
    final subject = detail?['subject']?.toString() ?? '';
    if (subject.isNotEmpty) {
      widget.onSubject(subject);
    }
    setState(() {
      _detail = detail;
      _loading = false;
    });
  }

  List<Map<String, dynamic>> get _messages {
    final raw = _detail?['message'];
    if (raw is List) {
      return raw.whereType<Map<String, dynamic>>().toList(growable: false);
    }
    return const [];
  }

  bool get _waitingReply {
    final messages = _messages;
    if (messages.isEmpty) {
      return false;
    }
    final last = messages.last['is_me'];
    return last == true || last == 1;
  }

  Future<void> _pickReplyImage() async {
    final l10n = context.appLocalizations;
    setState(() => _uploadingReply = true);
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: l10n.uploadImage,
        type: FileType.image,
      ).timeout(const Duration(minutes: 2), onTimeout: () => null);
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || !mounted) return;
      final url = await SiteApi.uploadImage(
        bytes: bytes,
        filename: file.name.isNotEmpty ? file.name : 'image.png',
      );
      if (!mounted) return;
      final text = _reply.text;
      _reply.text = text.isEmpty ? '![]($url)' : '$text\n\n![]($url)';
      _reply.selection = TextSelection.collapsed(offset: _reply.text.length);
    } catch (e) {
      if (mounted) {
        final message = userFacingErrorMessage(e, l10n);
        showTipDialog(
          context,
          message.contains('org.freedesktop.portal') || message.contains('DBus')
              ? l10n.uploadImagePortalMissing
              : message,
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingReply = false);
    }
  }

  Future<void> _send() async {
    final l10n = context.appLocalizations;
    final text = _reply.text.trim();
    if (text.isEmpty) {
      showTipDialog(context, l10n.replyContentRequired);
      return;
    }
    setState(() => _sending = true);
    try {
      await SiteApi.replyTicket(id: widget.id, message: text);
      _reply.clear();
      await _load();
      if (!mounted) return;
      setState(() => _sending = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showTipDialog(context, userFacingErrorMessage(e, l10n));
    }
  }

  Future<void> close() => _close();

  Future<void> _close() async {
    final l10n = context.appLocalizations;
    final confirmed = await dialogs.showMessage(
      message: TextSpan(text: l10n.confirmCloseTicketBody),
      title: l10n.confirmCloseTicket,
      confirmText: l10n.confirm,
    );
    if (confirmed != true) return;
    try {
      await SiteApi.closeTicket(widget.id);
      if (!mounted) return;
      widget.onClosed();
    } catch (e) {
      if (!mounted) return;
      showTipDialog(context, userFacingErrorMessage(e, l10n));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildNotice(context),
        const SizedBox(height: 4),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView.separated(
                  itemCount: _messages.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, index) {
                    final item = _messages[index];
                    final isMe = item['is_me'] == true || item['is_me'] == 1;
                    return Align(
                      alignment: isMe
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 420),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isMe
                              ? context.colorScheme.primaryContainer
                              : context.colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: isMe
                              ? CrossAxisAlignment.end
                              : CrossAxisAlignment.start,
                          children: [
                            Text(
                              item['message']?.toString() ?? '',
                              style: AppTextStyle.callout.of(context),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _formatTime(item['created_at']),
                              style: AppTextStyle.footnote
                                  .of(context)
                                  .copyWith(
                                    color: context.colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        const SizedBox(height: 8),
        if (_waitingReply)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              l10n.waitingReply,
              textAlign: TextAlign.center,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurfaceVariant),
            ),
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _uploadingReply
                    ? null
                    : () => unawaited(_pickReplyImage()),
                child: Padding(
                  padding: const EdgeInsets.only(right: 8, bottom: 8),
                  child: GlyphIcon(
                    AppGlyphs.photos,
                    size: 22,
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _reply,
                  minLines: 1,
                  maxLines: 4,
                  decoration: InputDecoration(
                    hintText: l10n.replyPlaceholder,
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SheetActionButton(
                label: l10n.submit,
                onPressed: _sending ? null : () => unawaited(_send()),
              ),
            ],
          ),
      ],
    );
  }
}

String _formatTime(Object? value) {
  if (value == null) return '';
  if (value is num) {
    final millis = value > 100000000000 ? value.toInt() : value.toInt() * 1000;
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    return '${time.year}-${_two(time.month)}-${_two(time.day)} '
        '${_two(time.hour)}:${_two(time.minute)}';
  }
  final text = value.toString();
  return text.length > 16 ? text.substring(0, 16) : text;
}

String _two(int value) => value.toString().padLeft(2, '0');

/// 标题行右侧的「关闭工单」小按钮。
class _TicketCloseAction extends StatelessWidget {
  const _TicketCloseAction({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        child: Text(
          context.appLocalizations.closeTicket,
          style: AppTextStyle.footnote
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
