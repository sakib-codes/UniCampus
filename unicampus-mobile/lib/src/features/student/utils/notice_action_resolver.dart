import 'package:material_ui/material_ui.dart';

import '../../../core/models/mock_data.dart';
import '../../../core/models/user_role.dart';
import '../../admin/screens/admin_departments_screen.dart';
import '../../admin/screens/admin_finance_screen.dart';
import '../../admin/screens/admin_id_cards_screen.dart';
import '../../admin/screens/admin_results_screen.dart';
import '../../admin/screens/admin_routine_screen.dart';
import '../../teacher/screens/gradebook_screen.dart';
import '../../teacher/screens/teacher_advising_screen.dart';
import '../../teacher/screens/teacher_assignments_screen.dart';
import '../../teacher/screens/teacher_materials_screen.dart';
import '../../teacher/screens/teacher_payroll_screen.dart';
import '../../teacher/screens/teacher_routine_screen.dart';
import '../screens/exam_admit_card_screen.dart';
import '../screens/id_card_request_screen.dart';
import '../screens/materials_screen.dart';
import '../screens/progress_screen.dart';
import '../screens/routine_screen.dart';
import '../screens/student_advising_screen.dart';
import '../screens/student_assignments_screen.dart';
import '../screens/student_payments_screen.dart';

class NoticeActionTarget {
  final String label;
  final String subtitle;
  final IconData icon;
  final WidgetBuilder screenBuilder;

  const NoticeActionTarget({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.screenBuilder,
  });
}

bool _matchesAny(String haystack, List<String> keywords) {
  for (final k in keywords) {
    if (haystack.contains(k)) return true;
  }
  return false;
}

/// Resolves the most relevant destination screen for a notice based on its
/// category, title, body content, and the signed-in user's [role].
///
/// Returns `null` for general/informational notices so the reader stays calm.
NoticeActionTarget? resolveNoticeAction(NoticeItem notice, UserRole role) {
  final category = notice.category.trim().toLowerCase();
  final combined = '${notice.category} ${notice.title} ${notice.content}'
      .toLowerCase();

  // 1. Finance / Tuition / Dues / Payment / Invoice
  if (category == 'finance' ||
      _matchesAny(combined, const [
        'tuition',
        'dues',
        'semester fee',
        'pending fee',
        'payment',
        'invoice',
        'bkash',
        'moneybag',
        'sslcommerz',
        'late fine',
        'waiver',
        'payroll',
      ])) {
    return switch (role) {
      UserRole.student => NoticeActionTarget(
          label: 'View Invoices & Pay Dues',
          subtitle: 'Check pending balances and settle securely',
          icon: Icons.payments_outlined,
          screenBuilder: (_) => const StudentPaymentsScreen(),
        ),
      UserRole.teacher => NoticeActionTarget(
          label: 'View Faculty Payroll',
          subtitle: 'Review salary slips and payout details',
          icon: Icons.account_balance_wallet_outlined,
          screenBuilder: (_) => const TeacherPayrollScreen(),
        ),
      UserRole.admin => NoticeActionTarget(
          label: 'Open Finance Ledger',
          subtitle: 'Manage dues, invoices, and settlements',
          icon: Icons.account_balance_outlined,
          screenBuilder: (_) => const AdminFinanceScreen(),
        ),
    };
  }

  // 2. Exam / Admit Card
  if (category == 'exam' ||
      category == 'exams' ||
      _matchesAny(combined, const [
        'admit card',
        'midterm',
        'final exam',
        'exam clearance',
        'examination',
        'exam schedule',
      ])) {
    return switch (role) {
      UserRole.student => NoticeActionTarget(
          label: 'Open Exam Admit Card',
          subtitle: 'Check eligibility and download your admit card',
          icon: Icons.badge_outlined,
          screenBuilder: (_) => const ExamAdmitCardScreen(),
        ),
      UserRole.teacher => NoticeActionTarget(
          label: 'Open Gradebook',
          subtitle: 'Update assessment marks and exam grades',
          icon: Icons.grading_rounded,
          screenBuilder: (_) => const GradebookScreen(),
        ),
      UserRole.admin => NoticeActionTarget(
          label: 'View Exam Results',
          subtitle: 'Review tabulation and publication status',
          icon: Icons.assessment_outlined,
          screenBuilder: (_) => const AdminResultsScreen(),
        ),
    };
  }

  // 3. Result / Grade / GPA / Transcript
  if (category == 'result' ||
      category == 'results' ||
      _matchesAny(combined, const [
        'result',
        'gradebook',
        'cgpa',
        'gpa',
        'transcript',
        'tabulation',
        'marks published',
      ])) {
    return switch (role) {
      UserRole.student => NoticeActionTarget(
          label: 'View Academic Results',
          subtitle: 'Inspect published grades and GPA summary',
          icon: Icons.insights_rounded,
          screenBuilder: (_) => const ProgressScreen(),
        ),
      UserRole.teacher => NoticeActionTarget(
          label: 'Open Gradebook',
          subtitle: 'Review and publish course grades',
          icon: Icons.grading_rounded,
          screenBuilder: (_) => const GradebookScreen(),
        ),
      UserRole.admin => NoticeActionTarget(
          label: 'Open Results Tabulation',
          subtitle: 'Inspect department-wide results and export CSV',
          icon: Icons.assessment_outlined,
          screenBuilder: (_) => const AdminResultsScreen(),
        ),
    };
  }

  // 4. Advising / Course Registration / Enrollment
  if (category == 'advising' ||
      category == 'registration' ||
      _matchesAny(combined, const [
        'advising',
        'course registration',
        'enrollment',
        'add/drop',
        'drop course',
        'section swap',
      ])) {
    return switch (role) {
      UserRole.student => NoticeActionTarget(
          label: 'Open Course Advising',
          subtitle: 'Select courses, sections, and submit advising',
          icon: Icons.menu_book_outlined,
          screenBuilder: (_) => const StudentAdvisingScreen(),
        ),
      UserRole.teacher => NoticeActionTarget(
          label: 'Review Advising Queue',
          subtitle: 'Approve or review pending student requests',
          icon: Icons.fact_check_outlined,
          screenBuilder: (_) => const TeacherAdvisingScreen(),
        ),
      UserRole.admin => NoticeActionTarget(
          label: 'Manage Departments',
          subtitle: 'Review department curriculum and courses',
          icon: Icons.apartment_rounded,
          screenBuilder: (_) => const AdminDepartmentsScreen(),
        ),
    };
  }

  // 5. ID Card
  if (combined.contains('id card')) {
    return switch (role) {
      UserRole.student => NoticeActionTarget(
          label: 'Open ID Card Request',
          subtitle: 'Request or track your student ID card',
          icon: Icons.credit_card_outlined,
          screenBuilder: (_) => const IdCardRequestScreen(),
        ),
      UserRole.admin => NoticeActionTarget(
          label: 'Manage ID Cards',
          subtitle: 'Review pending approvals and print queue',
          icon: Icons.badge_outlined,
          screenBuilder: (_) => const AdminIdCardsScreen(),
        ),
      UserRole.teacher => null,
    };
  }

  // 6. Assignment / Submission
  if (category == 'assignment' ||
      category == 'assignments' ||
      _matchesAny(combined, const [
        'assignment',
        'submission',
        'homework',
        'lab report',
      ])) {
    return switch (role) {
      UserRole.student => NoticeActionTarget(
          label: 'Open Assignments',
          subtitle: 'View deadlines and upload submissions',
          icon: Icons.assignment_outlined,
          screenBuilder: (_) => const StudentAssignmentsScreen(),
        ),
      UserRole.teacher => NoticeActionTarget(
          label: 'Manage Assignments',
          subtitle: 'Publish tasks and grade submissions',
          icon: Icons.assignment_turned_in_outlined,
          screenBuilder: (_) => const TeacherAssignmentsScreen(),
        ),
      UserRole.admin => null,
    };
  }

  // 7. Course Materials / Slides / Syllabus
  if (category == 'material' ||
      category == 'materials' ||
      _matchesAny(combined, const [
        'course material',
        'lecture note',
        'lecture slide',
        'syllabus',
      ])) {
    return switch (role) {
      UserRole.student => NoticeActionTarget(
          label: 'Open Course Materials',
          subtitle: 'Browse lecture notes, slides, and PDFs',
          icon: Icons.folder_outlined,
          screenBuilder: (_) => const MaterialsScreen(),
        ),
      UserRole.teacher => NoticeActionTarget(
          label: 'Manage Course Materials',
          subtitle: 'Upload or update course resources',
          icon: Icons.upload_file_outlined,
          screenBuilder: (_) => const TeacherMaterialsScreen(),
        ),
      UserRole.admin => null,
    };
  }

  // 8. Routine / Timetable / Schedule
  if (category == 'routine' ||
      category == 'schedule' ||
      _matchesAny(combined, const [
        'routine',
        'timetable',
        'class schedule',
        'room change',
        'rescheduled',
      ])) {
    return switch (role) {
      UserRole.student => NoticeActionTarget(
          label: 'View Class Routine',
          subtitle: 'Check updated times, rooms, and classes',
          icon: Icons.calendar_today_outlined,
          screenBuilder: (_) => const RoutineScreen(),
        ),
      UserRole.teacher => NoticeActionTarget(
          label: 'View Teaching Routine',
          subtitle: 'Check your weekly classes and rooms',
          icon: Icons.calendar_today_outlined,
          screenBuilder: (_) => const TeacherRoutineScreen(),
        ),
      UserRole.admin => NoticeActionTarget(
          label: 'Open Master Routine',
          subtitle: 'Manage campus schedules and allocations',
          icon: Icons.event_note_outlined,
          screenBuilder: (_) => const AdminRoutineScreen(),
        ),
    };
  }

  return null;
}
