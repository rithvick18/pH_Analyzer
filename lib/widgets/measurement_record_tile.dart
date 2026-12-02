import 'dart:io';
import 'package:flutter/material.dart';
import '../models/prediction_record.dart';
import '../theme/lab_theme.dart';

class MeasurementRecordTile extends StatelessWidget {
  const MeasurementRecordTile({
    super.key,
    required this.record,
    required this.dateLabel,
    required this.onTap,
  });

  final PredictionRecord record;
  final String dateLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = record.note?.trim();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Image.file(
          File(record.imagePath),
          fit: BoxFit.cover,
          width: 44,
          height: 44,
          errorBuilder: (_, _, _) => const SizedBox.square(
            dimension: 44,
            child: Icon(Icons.image_not_supported_outlined),
          ),
        ),
      ),
      title: Text(
        'Estimated pH ${record.phValue.toStringAsFixed(1)} · ${LabTheme.getPhCategory(record.phValue)}',
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(record.statusLabel),
          if (note != null && note.isNotEmpty)
            Text(note, maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(
            dateLabel,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
