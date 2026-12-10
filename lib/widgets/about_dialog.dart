import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/remote_session_controller.dart';
import 'prontofix_logo.dart';

void showAboutProntoFixDialog(
  BuildContext context,
  RemoteSessionController controller,
) {
  final t = controller.t;
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: AppColors.border),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ProntoFixMark(size: 56),
          const SizedBox(height: 12),
          const Text(
            'ProntoFix Android',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'v1.0.0',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              color: AppColors.amberLight,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            t['aboutDesc'] ?? '',
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceDark,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                _InfoRow(label: t['authorLabel'] ?? '', value: 'Mako Luciano'),
                const SizedBox(height: 6),
                InkWell(
                  onTap: () => launchUrl(
                    Uri.parse('https://makotech.ch'),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: _InfoRow(
                    label: t['websiteLabel'] ?? '',
                    value: 'makotech.ch',
                    valueColor: AppColors.amberLight,
                  ),
                ),
                const SizedBox(height: 6),
                _InfoRow(
                  label: t['securityLabel'] ?? '',
                  value: t['securityWebRTC'] ?? '',
                  valueColor: AppColors.emerald,
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.border,
              foregroundColor: AppColors.textPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(t['closeBtn'] ?? ''),
          ),
        ),
      ],
    ),
  );
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor = AppColors.textPrimary,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ),
      ],
    );
  }
}
