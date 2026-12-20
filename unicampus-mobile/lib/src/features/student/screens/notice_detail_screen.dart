import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/mock_data.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/theme.dart';
import '../../../widgets/common/uc_avatar.dart';
import '../../../widgets/common/uc_button.dart';
import '../../../widgets/common/uc_card.dart';
import '../../../widgets/common/uc_sub_app_bar.dart';
import '../../auth/controllers/auth_controller.dart';
import '../utils/external_link_helper.dart';
import '../utils/notice_action_resolver.dart';

class NoticeDetailScreen extends StatelessWidget {
  final NoticeItem notice;
  final bool showRoleAction;

  const NoticeDetailScreen({
    super.key,
    required this.notice,
    this.showRoleAction = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final action = showRoleAction
        ? resolveNoticeAction(
            notice,
            AuthController.instance.currentRole,
          )
        : null;

    return ValueListenableBuilder<String>(
      valueListenable: AppLocale.localeNotifier,
      builder: (context, _, _) => Scaffold(
        backgroundColor: colors.canvas,
        appBar: UcSubAppBar(
          title: AppLocale.pick('Notice Details', 'নোটিশের বিবরণ'),
          actions: [
            UcAppBarAction(
              icon: Icons.share_outlined,
              tooltip: 'Share Notice',
              onTap: () {
                Clipboard.setData(
                  ClipboardData(
                    text:
                        '${notice.title}\n${notice.attachmentUrl ?? notice.content}',
                  ),
                );
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Notice link copied to clipboard'),
                  ),
                );
              },
            ),
          ],
        ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xxl + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            UcCard(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                notice.category.trim().isEmpty
                                    ? 'Notice'
                                    : '${notice.category.trim()[0].toUpperCase()}${notice.category.trim().substring(1).toLowerCase()}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: notice.isUrgent
                                      ? colors.danger
                                      : colors.brand,
                                ),
                              ),
                            ),
                            if (notice.isPinned) ...[
                              const SizedBox(width: 6),
                              Icon(
                                Icons.push_pin_rounded,
                                size: 13,
                                color: colors.fgSubtle,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        notice.date,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.fgSubtle,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    notice.title,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w600,
                      color: colors.fg,
                      height: 1.3,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      UcAvatar(name: notice.author, size: 36),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              notice.author,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: colors.fg,
                              ),
                            ),
                            Text(
                              notice.authorRole,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.fgMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Divider(
                    height: AppSpacing.xl * 1.2,
                    thickness: 1,
                    color: colors.line,
                  ),
                  SelectableText(
                    notice.content,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w400,
                      height: 1.65,
                      color: colors.fg,
                    ),
                  ),
                ],
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: AppSpacing.lg),
              UcButton(
                label: action.label,
                width: double.infinity,
                height: 48,
                icon: Icon(action.icon, size: 18),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: action.screenBuilder),
                  );
                },
              ),
            ],
            if (notice.attachmentName != null) ...[
              const SizedBox(height: AppSpacing.xl),
              Text(
                'Official Attachment',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.fg,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              UcCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: colors.dangerSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.picture_as_pdf_rounded,
                          color: colors.danger, size: 22),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            notice.attachmentName!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.fg,
                            ),
                          ),
                          Text(
                            notice.attachmentSize ?? 'PDF File',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              color: colors.fgMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    UcButton(
                      label: 'Download',
                      icon: const Icon(Icons.download_rounded, size: 16),
                      variant: UcButtonVariant.secondary,
                      height: 44,
                      onPressed: () async {
                        if (SupabaseService.instance.isLiveMode &&
                            notice.attachmentUrl != null &&
                            notice.attachmentUrl!.trim().isNotEmpty) {
                          await openExternalUrlOrCopy(
                            context,
                            rawUrl: notice.attachmentUrl!,
                            label: notice.attachmentName ?? 'Attachment',
                          );
                          return;
                        }
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text(
                                  'Downloading ${notice.attachmentName}...')),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ),
    );
  }
}
