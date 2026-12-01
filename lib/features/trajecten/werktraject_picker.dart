// The werktraject picker (#356): in the top bar, in the middle where Session
// has its mode switcher, on the teacher's pages that show the werktraject's
// root goals (`Section.followsWerktraject`). See `werktraject.dart`.

import 'package:ai_tutor_python/l10n/generated/app_localizations.dart';
import 'package:ai_tutor_python/services/traject/traject.dart';
import 'package:ai_tutor_python/services/traject/trajecten_service.dart';
import 'package:ai_tutor_python/services/traject/werktraject.dart';
import 'package:ai_tutor_python/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The dropdown's value for "Alle doelen". A traject id is a uuid, or
/// [kDefaultTrajectId]: never this.
const String _kAll = '__all__';

class WerktrajectPicker extends ConsumerWidget {
  const WerktrajectPicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final werktraject = ref.watch(werktrajectProvider);
    // A school without the doc has its default traject: offered too.
    final trajecten =
        ref.watch(trajectenServiceProvider)?.orDefault(const []).trajecten ??
        const <Traject>[];
    final text = TextStyle(
      color: AppColors.fg,
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
    );
    return Tooltip(
      message: l.werktraject_tooltip,
      waitDuration: const Duration(milliseconds: 400),
      child: Container(
        padding: const EdgeInsets.only(left: AppSpacing.m, right: AppSpacing.s),
        decoration: BoxDecoration(
          color: AppColors.ink1,
          border: Border.all(color: AppColors.ink2),
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.route_outlined, size: 16, color: AppColors.fgMute),
            const SizedBox(width: AppSpacing.xs),
            DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: const Key('werktraject-picker'),
                value: werktraject.traject?.id ?? _kAll,
                isDense: true,
                style: text,
                dropdownColor: AppColors.ink1,
                borderRadius: BorderRadius.circular(AppRadius.cardLarge),
                onChanged: (id) {
                  if (id == null) return;
                  ref
                      .read(werktrajectChoiceProvider.notifier)
                      .choose(id == _kAll ? null : id);
                },
                items: [
                  DropdownMenuItem(
                    value: _kAll,
                    child: Text(l.werktraject_all, style: text),
                  ),
                  for (final t in trajecten)
                    DropdownMenuItem(
                      value: t.id,
                      child: Text(t.name, style: text),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
