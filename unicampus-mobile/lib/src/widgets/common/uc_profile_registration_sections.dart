import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/user_role.dart';
import '../../core/theme.dart';
import 'uc_card.dart';

/// Shared consumer-grade profile sections displaying registration dossier data.
/// Follows calm flat-surface principles (hairline dividers, tabular figures,
/// monospace strictly for IDs/codes, zero decorative icons or gradients).

String _clean(dynamic value) => value == null ? '' : value.toString().trim();

void _copyToClipboard(BuildContext context, String label, String value) {
  Clipboard.setData(ClipboardData(text: value));
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('$label copied')));
}

class _SectionCard extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _SectionCard({
    required this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: UcCard(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.1,
                color: colors.fg,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (int i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(height: 1, color: colors.line),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool copyable;
  final bool monospace;
  final bool tabularNums;
  final Color? valueColor;

  const _InfoRow({
    required this.label,
    required this.value,
    this.copyable = false,
    this.monospace = false,
    this.tabularNums = false,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final style = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: valueColor ?? colors.fg,
      fontFamily: monospace ? 'monospace' : null,
      fontFeatures: tabularNums ? const [FontFeature.tabularFigures()] : null,
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: copyable ? 2 : 11),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  color: colors.fgMuted,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.right,
                overflow: TextOverflow.ellipsis,
                maxLines: 2,
                style: style,
              ),
            ),
            if (copyable)
              IconButton(
                onPressed: () => _copyToClipboard(context, label, value),
                tooltip: 'Copy $label',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.copy_outlined,
                  size: 16,
                  color: colors.fgMuted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StackedInfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _StackedInfoRow({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: colors.fgMuted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              height: 1.4,
              color: colors.fg,
            ),
          ),
        ],
      ),
    );
  }
}

/// Personal & Identity section populated from registration dossier.
class UcPersonalIdentitySection extends StatelessWidget {
  final UserProfile user;

  const UcPersonalIdentitySection({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    final dob = _clean(user.dateOfBirth);
    final gender = _clean(user.gender);
    final blood = _clean(user.bloodGroup);
    final religion = _clean(user.religion);
    final nationality = _clean(user.nationality);
    final docType = _clean(user.idDocumentType);
    final nid = _clean(user.nidOrBirthCert);

    if (dob.isNotEmpty) {
      rows.add(_InfoRow(label: 'Date of Birth', value: dob, tabularNums: true));
    }
    if (gender.isNotEmpty) {
      rows.add(_InfoRow(label: 'Gender', value: gender));
    }
    if (blood.isNotEmpty) {
      rows.add(_InfoRow(label: 'Blood Group', value: blood));
    }
    if (religion.isNotEmpty) {
      rows.add(_InfoRow(label: 'Religion', value: religion));
    }
    if (nationality.isNotEmpty) {
      rows.add(_InfoRow(label: 'Nationality', value: nationality));
    }
    if (nid.isNotEmpty) {
      final label = docType.isNotEmpty ? '$docType Number' : 'NID / Birth Cert.';
      rows.add(
        _InfoRow(
          label: label,
          value: nid,
          copyable: true,
          monospace: true,
        ),
      );
    }

    if (rows.isEmpty) return const SizedBox.shrink();
    return _SectionCard(title: 'Personal & Identity', children: rows);
  }
}

/// Parents & Local Guardian details populated from registration dossier.
class UcParentsGuardianSection extends StatelessWidget {
  final UserProfile user;

  const UcParentsGuardianSection({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final docs = user.verificationDocuments ?? const <String, dynamic>{};
    final fatherName = _clean(user.fatherName);
    final fatherPhone = _clean(user.fatherPhone);
    final fatherNid = _clean(docs['father_nid_no']);
    final motherName = _clean(user.motherName);
    final motherPhone = _clean(user.motherPhone);
    final motherNid = _clean(docs['mother_nid_no']);
    final rawLocal = docs['local_guardian'];
    final localGuardian = rawLocal is Map
        ? Map<String, dynamic>.from(rawLocal)
        : const <String, dynamic>{};
    final lgName = _clean(localGuardian['name']);
    final lgRelation = _clean(localGuardian['relation']);
    final lgPhone = _clean(localGuardian['phone']);
    final lgNid = _clean(localGuardian['nid_no']);

    final rows = <Widget>[];
    if (fatherName.isNotEmpty) {
      rows.add(_InfoRow(label: "Father's Name", value: fatherName));
    }
    if (fatherPhone.isNotEmpty) {
      rows.add(
        _InfoRow(
          label: "Father's Phone",
          value: fatherPhone,
          copyable: true,
          tabularNums: true,
        ),
      );
    }
    if (fatherNid.isNotEmpty) {
      rows.add(
        _InfoRow(
          label: "Father's NID",
          value: fatherNid,
          copyable: true,
          monospace: true,
        ),
      );
    }
    if (motherName.isNotEmpty) {
      rows.add(_InfoRow(label: "Mother's Name", value: motherName));
    }
    if (motherPhone.isNotEmpty) {
      rows.add(
        _InfoRow(
          label: "Mother's Phone",
          value: motherPhone,
          copyable: true,
          tabularNums: true,
        ),
      );
    }
    if (motherNid.isNotEmpty) {
      rows.add(
        _InfoRow(
          label: "Mother's NID",
          value: motherNid,
          copyable: true,
          monospace: true,
        ),
      );
    }
    if (lgName.isNotEmpty) {
      final value = lgRelation.isNotEmpty ? '$lgName ($lgRelation)' : lgName;
      rows.add(_InfoRow(label: 'Local Guardian', value: value));
    }
    if (lgPhone.isNotEmpty) {
      rows.add(
        _InfoRow(
          label: 'Guardian Phone',
          value: lgPhone,
          copyable: true,
          tabularNums: true,
        ),
      );
    }
    if (lgNid.isNotEmpty) {
      rows.add(
        _InfoRow(
          label: 'Guardian NID',
          value: lgNid,
          copyable: true,
          monospace: true,
        ),
      );
    }

    if (rows.isEmpty) return const SizedBox.shrink();
    return _SectionCard(title: 'Parents & Guardian', children: rows);
  }
}

/// Prior board exams, previous school, and undergraduate record (for postgrad).
class UcPriorAcademicCredentialsSection extends StatelessWidget {
  final UserProfile user;

  const UcPriorAcademicCredentialsSection({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final docs = user.verificationDocuments ?? const <String, dynamic>{};
    final prevSchool = _clean(docs['previous_school']);
    final prevClass = _clean(docs['previous_class']);
    final ug = user.undergradDossier;
    final ugDegree = _clean(ug['degree']);
    final ugUniversity = _clean(ug['university']);
    final ugDept = _clean(ug['department']);
    final ugYear = _clean(ug['passing_year']);
    final ugCgpa = _clean(ug['cgpa']);
    final ugTranscript = _clean(ug['transcript_filename']);

    final items = <Widget>[];

    if (prevSchool.isNotEmpty || prevClass.isNotEmpty) {
      items.add(
        _StackedInfoRow(
          label: prevClass.isNotEmpty
              ? 'Previous School ($prevClass)'
              : 'Previous School',
          value: prevSchool.isNotEmpty ? prevSchool : prevClass,
        ),
      );
    }

    for (final rec in user.boardExams) {
      final exam = _clean(rec['exam']);
      final year = _clean(rec['passing_year']);
      final board = _clean(rec['board']);
      final group = _clean(rec['group']);
      final institution = _clean(rec['institution']);
      final roll = _clean(rec['roll_number'] ?? rec['roll']);
      final reg = _clean(rec['registration_number']);
      final gpa = _clean(rec['gpa']);

      final subtitleParts = [
        if (board.isNotEmpty) board,
        if (group.isNotEmpty) group,
        if (institution.isNotEmpty) institution,
      ];
      final idParts = [
        if (roll.isNotEmpty) 'Roll $roll',
        if (reg.isNotEmpty) 'Reg $reg',
      ];

      items.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      year.isNotEmpty ? '$exam · $year' : exam,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (gpa.isNotEmpty) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      'GPA $gpa',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.brand,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
              if (subtitleParts.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  subtitleParts.join(' · '),
                  style: TextStyle(
                    fontSize: 13,
                    color: colors.fgMuted,
                    height: 1.35,
                  ),
                ),
              ],
              if (idParts.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  idParts.join(' · '),
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: colors.fgMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (ugDegree.isNotEmpty || ugUniversity.isNotEmpty) {
      final ugSubParts = [
        if (ugUniversity.isNotEmpty) ugUniversity,
        if (ugDept.isNotEmpty) ugDept,
      ];
      items.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        ugDegree.isNotEmpty ? ugDegree : 'Undergraduate Record',
                        if (ugYear.isNotEmpty) ugYear,
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.fg,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (ugCgpa.isNotEmpty) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      'CGPA $ugCgpa',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.brand,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
              if (ugSubParts.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  ugSubParts.join(' · '),
                  style: TextStyle(
                    fontSize: 13,
                    color: colors.fgMuted,
                    height: 1.35,
                  ),
                ),
              ],
              if (ugTranscript.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  ugTranscript,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.fgMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (items.isEmpty) return const SizedBox.shrink();
    return _SectionCard(title: 'Prior Academic Credentials', children: items);
  }
}

/// Admission fee payment details recorded during student registration.
class UcAdmissionPaymentSection extends StatelessWidget {
  final UserProfile user;

  const UcAdmissionPaymentSection({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final pay = user.admissionPayment;
    if (pay == null) return const SizedBox.shrink();

    final method = _clean(pay['method']);
    final trxId = _clean(pay['trx_id']);
    if (method.isEmpty && trxId.isEmpty) return const SizedBox.shrink();

    final amount = _clean(pay['amount']);
    final paidDate = _clean(pay['paid_date']);
    final slipFilename = _clean(pay['slip_filename']);

    final rows = <Widget>[
      if (method.isNotEmpty) _InfoRow(label: 'Payment Method', value: method),
      if (amount.isNotEmpty)
        _InfoRow(
          label: 'Amount',
          value: amount,
          tabularNums: true,
          valueColor: colors.success,
        ),
      if (trxId.isNotEmpty)
        _InfoRow(
          label: 'Transaction ID',
          value: trxId,
          copyable: true,
          monospace: true,
        ),
      if (paidDate.isNotEmpty)
        _InfoRow(label: 'Payment Date', value: paidDate, tabularNums: true),
      if (slipFilename.isNotEmpty)
        _InfoRow(label: 'Receipt / Slip', value: slipFilename),
    ];

    if (rows.isEmpty) return const SizedBox.shrink();
    return _SectionCard(title: 'Admission Payment', children: rows);
  }
}

/// Emergency contact and residential addresses for teacher profiles.
class UcTeacherAddressEmergencySection extends StatelessWidget {
  final UserProfile user;

  const UcTeacherAddressEmergencySection({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final emergency = _clean(user.emergencyPhone);
    final present = _clean(user.presentAddress);
    final permanent = _clean(user.permanentAddress);

    final rows = <Widget>[
      if (emergency.isNotEmpty)
        _InfoRow(
          label: 'Emergency Contact',
          value: emergency,
          copyable: true,
          tabularNums: true,
        ),
      if (present.isNotEmpty)
        _StackedInfoRow(label: 'Present Address', value: present),
      if (permanent.isNotEmpty)
        _StackedInfoRow(label: 'Permanent Address', value: permanent),
    ];

    if (rows.isEmpty) return const SizedBox.shrink();
    return _SectionCard(title: 'Emergency & Address', children: rows);
  }
}
