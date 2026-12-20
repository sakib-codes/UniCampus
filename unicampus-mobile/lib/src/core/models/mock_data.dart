import 'dart:math' as math;

import '../services/supabase_service.dart';
import 'advising_engine.dart';
import 'bd_calendar.dart';
import 'presence_status.dart';
import 'schema_normalizer.dart';
import 'user_role.dart';

export '../i18n.dart';
export 'academic_programs.dart';
export 'advising_engine.dart';
export 'bd_calendar.dart';
export 'grading_engine.dart';
export 'schema_normalizer.dart';
export 'system_config.dart';

String _formatSupabaseDate(dynamic raw) {
  if (raw == null) return 'Recent';
  final dt = DateTime.tryParse(raw.toString())?.toLocal();
  if (dt == null) return raw.toString();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final date = DateTime(dt.year, dt.month, dt.day);
  final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final minute = dt.minute.toString().padLeft(2, '0');
  final amPm = dt.hour >= 12 ? 'PM' : 'AM';
  if (date == today) {
    return 'Today, $hour12:$minute $amPm';
  }
  if (date == today.subtract(const Duration(days: 1))) {
    return 'Yesterday, $hour12:$minute $amPm';
  }
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${months[dt.month - 1]} ${dt.day.toString().padLeft(2, '0')}, ${dt.year}';
}

String _formatSupabaseTime(dynamic raw) {
  if (raw == null) return 'Now';
  final dt = DateTime.tryParse(raw.toString())?.toLocal();
  if (dt == null) return raw.toString();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final date = DateTime(dt.year, dt.month, dt.day);
  final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final minute = dt.minute.toString().padLeft(2, '0');
  final amPm = dt.hour >= 12 ? 'PM' : 'AM';
  if (date == today) return '$hour12:$minute $amPm';
  if (date == today.subtract(const Duration(days: 1))) return 'Yesterday';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${months[dt.month - 1]} ${dt.day}';
}

class NoticeItem {
  final String id;
  final String title;
  final String category;
  final String date;
  final String author;
  final String authorRole;
  final String content;
  final bool isPinned;
  final bool isUrgent;
  final String? attachmentName;
  final String? attachmentSize;
  final String? attachmentUrl;
  final String departmentName;
  final String? departmentId;
  final String? authorId;

  const NoticeItem({
    required this.id,
    required this.title,
    required this.category,
    required this.date,
    required this.author,
    required this.authorRole,
    required this.content,
    this.isPinned = false,
    this.isUrgent = false,
    this.attachmentName,
    this.attachmentSize,
    this.attachmentUrl,
    this.departmentName = 'Campus Wide',
    this.departmentId,
    this.authorId,
  });

  factory NoticeItem.fromSupabase(Map<String, dynamic> row) {
    final category = (row['category'] ?? 'Academic').toString();
    final deptName = (row['department_name'] ?? 'Campus Wide').toString();

    String? attName;
    String? attSize;
    String? attUrl;
    final rawAttachments = row['attachments'];
    if (rawAttachments is List && rawAttachments.isNotEmpty) {
      final first = rawAttachments.first;
      if (first is Map) {
        attName = first['name']?.toString();
        attSize = first['size']?.toString();
        attUrl = first['url']?.toString();
        if ((attName == null || attName.isEmpty) &&
            attUrl != null &&
            attUrl.isNotEmpty) {
          attName = Uri.tryParse(attUrl)?.pathSegments.lastOrNull ?? 'Attachment';
        }
      } else if (first is String && first.trim().isNotEmpty) {
        final rawStr = first.trim();
        attUrl = rawStr;
        attName = Uri.tryParse(rawStr)?.pathSegments.lastOrNull ?? rawStr;
      }
    }

    return NoticeItem(
      id: (row['id'] ?? '').toString(),
      title: (row['title'] ?? 'Campus Notice').toString(),
      category: category,
      date: _formatSupabaseDate(row['created_at']),
      author: (row['author_name'] ?? row['author'] ?? 'Campus Administration')
          .toString(),
      authorRole:
          (row['department_name'] ?? row['target_role'] ?? 'Department Office')
              .toString(),
      content: (row['body'] ?? row['content'] ?? '').toString(),
      isPinned: row['pinned'] == true || row['is_pinned'] == true,
      isUrgent: category.toLowerCase() == 'urgent' || row['is_urgent'] == true,
      attachmentName: attName,
      attachmentSize: attSize,
      attachmentUrl: attUrl,
      departmentName: deptName,
      departmentId: row['department_id']?.toString(),
      authorId: row['author_id']?.toString(),
    );
  }
}

class RoutineSlot {
  final String id;
  final String day;
  final String startTime;
  final String endTime;
  final String courseCode;
  final String courseTitle;
  final String room;
  final String teacher;
  final String? teacherId;
  final bool isLab;
  final String batch;
  final String? meetingUrl;
  final String section;
  final int dayOfWeek;

  const RoutineSlot({
    required this.id,
    required this.day,
    required this.startTime,
    required this.endTime,
    required this.courseCode,
    required this.courseTitle,
    required this.room,
    required this.teacher,
    this.teacherId,
    this.isLab = false,
    this.batch = 'General',
    this.meetingUrl,
    this.section = 'Section A',
    this.dayOfWeek = 4,
  });

  factory RoutineSlot.fromSupabase(Map<String, dynamic> row) {
    final dayIdx = BdCalendar.normalizeDayIndex(
      row['day_of_week'] ?? row['day'],
      fallback: 0,
    );
    final code = SchemaNormalizer.subjectCode(
      row,
      normalize: false,
      fallback: 'COURSE',
    );
    final title = SchemaNormalizer.subjectTitle(
      row,
      fallback: 'Scheduled Course',
    );
    final sec = (row['section'] ?? 'Section A').toString();
    final rawMeeting = row['meeting_url']?.toString().trim();
    final rawTeacherId = row['teacher_id']?.toString().trim();

    return RoutineSlot(
      id: (row['id'] ?? '').toString(),
      day: BdCalendar.fullDayName(dayIdx),
      dayOfWeek: dayIdx,
      teacherId: rawTeacherId != null && rawTeacherId.isNotEmpty ? rawTeacherId : null,
      startTime: (row['start_time'] ?? '09:00 AM').toString(),
      endTime: (row['end_time'] ?? '10:30 AM').toString(),
      courseCode: code,
      courseTitle: title,
      room: (row['room'] ?? 'TBA').toString(),
      teacher: (row['teacher_name'] ?? row['teacher'] ?? 'Faculty').toString(),
      isLab: row['is_lab'] == true || title.toLowerCase().contains('lab'),
      batch: (row['semester_name'] ?? sec).toString(),
      section: sec,
      meetingUrl: (rawMeeting != null && rawMeeting.isNotEmpty) ? rawMeeting : null,
    );
  }
}

class CourseProgress {
  final String code;
  final String title;
  final double credits;
  final String grade;
  final double point;

  const CourseProgress({
    required this.code,
    required this.title,
    required this.credits,
    required this.grade,
    required this.point,
  });
}

class SemesterRecord {
  final String semester;
  final double gpa;
  final double credits;
  final List<CourseProgress> courses;

  const SemesterRecord({
    required this.semester,
    required this.gpa,
    required this.credits,
    required this.courses,
  });
}

class CourseMaterial {
  final String id;
  final String title;
  final String courseCode;
  final String courseTitle;
  final String fileType;
  final String fileSize;
  final String uploadedBy;
  final String uploadDate;
  final int downloadCount;
  final String? fileUrl;
  final String type;

  const CourseMaterial({
    required this.id,
    required this.title,
    required this.courseCode,
    required this.courseTitle,
    required this.fileType,
    required this.fileSize,
    required this.uploadedBy,
    required this.uploadDate,
    this.downloadCount = 142,
    this.fileUrl,
    this.type = 'Slides',
  });

  CourseMaterial copyWith({int? downloadCount, String? fileUrl}) {
    return CourseMaterial(
      id: id,
      title: title,
      courseCode: courseCode,
      courseTitle: courseTitle,
      fileType: fileType,
      fileSize: fileSize,
      uploadedBy: uploadedBy,
      uploadDate: uploadDate,
      downloadCount: downloadCount ?? this.downloadCount,
      fileUrl: fileUrl ?? this.fileUrl,
      type: type,
    );
  }

  factory CourseMaterial.fromSupabase(Map<String, dynamic> row) {
    final code = (row['course_code'] ?? 'GEN').toString();
    final rawUrl = row['file_url']?.toString().trim();
    final downloadsRaw = row['downloads'];
    return CourseMaterial(
      id: (row['id'] ?? '').toString(),
      title: (row['title'] ?? 'Course Resource').toString(),
      courseCode: code,
      courseTitle:
          (row['course_title'] ?? row['module_tag'] ?? code).toString(),
      fileType: (row['format'] ?? row['file_type'] ?? 'PDF')
          .toString()
          .toUpperCase(),
      fileSize: (row['file_size'] ?? 'PDF').toString(),
      uploadedBy:
          (row['instructor_name'] ?? row['uploaded_by'] ?? 'Faculty').toString(),
      uploadDate: _formatSupabaseDate(row['created_at']),
      downloadCount: downloadsRaw is int
          ? downloadsRaw
          : int.tryParse(downloadsRaw?.toString() ?? '') ?? 0,
      fileUrl: (rawUrl != null && rawUrl.isNotEmpty) ? rawUrl : null,
      type: (row['type'] ?? 'Slides').toString(),
    );
  }
}

class CourseLesson {
  final String id;
  final String? departmentId;
  final String? semesterName;
  final String courseCode;
  final String courseTitle;
  final String section;
  final String? teacherId;
  final String teacherName;
  final String? routineId;
  final int lessonNumber;
  final int? dayOfWeek;
  final String? scheduledDate;
  final String moduleTitle;
  final String topics;
  final String? homeworkOrNotes;
  final String status; // planned | in_progress | completed

  const CourseLesson({
    required this.id,
    this.departmentId,
    this.semesterName,
    required this.courseCode,
    required this.courseTitle,
    this.section = 'Section A',
    this.teacherId,
    this.teacherName = 'Department Faculty',
    this.routineId,
    this.lessonNumber = 1,
    this.dayOfWeek,
    this.scheduledDate,
    required this.moduleTitle,
    this.topics = '',
    this.homeworkOrNotes,
    this.status = 'planned',
  });

  CourseLesson copyWith({
    String? id,
    String? section,
    int? lessonNumber,
    int? dayOfWeek,
    String? scheduledDate,
    String? moduleTitle,
    String? topics,
    String? homeworkOrNotes,
    String? status,
  }) {
    return CourseLesson(
      id: id ?? this.id,
      departmentId: departmentId,
      semesterName: semesterName,
      courseCode: courseCode,
      courseTitle: courseTitle,
      section: section ?? this.section,
      teacherId: teacherId,
      teacherName: teacherName,
      routineId: routineId,
      lessonNumber: lessonNumber ?? this.lessonNumber,
      dayOfWeek: dayOfWeek ?? this.dayOfWeek,
      scheduledDate: scheduledDate ?? this.scheduledDate,
      moduleTitle: moduleTitle ?? this.moduleTitle,
      topics: topics ?? this.topics,
      homeworkOrNotes: homeworkOrNotes ?? this.homeworkOrNotes,
      status: status ?? this.status,
    );
  }

  factory CourseLesson.fromSupabase(Map<String, dynamic> row) {
    final rawNum = row['lesson_number'];
    final rawDow = row['day_of_week'];
    final rawStatus = (row['status'] ?? 'planned').toString().trim();
    final safeStatus =
        (rawStatus == 'completed' || rawStatus == 'in_progress')
            ? rawStatus
            : 'planned';
    final code = (row['course_code'] ?? '').toString().trim().toUpperCase();
    return CourseLesson(
      id: (row['id'] ?? '').toString(),
      departmentId: row['department_id']?.toString(),
      semesterName: row['semester_name']?.toString(),
      courseCode: code,
      courseTitle: (row['course_title'] ?? code).toString(),
      section: (row['section'] ?? 'Section A').toString().trim(),
      teacherId: row['teacher_id']?.toString(),
      teacherName: (row['teacher_name'] ?? 'Department Faculty').toString(),
      routineId: row['routine_id']?.toString(),
      lessonNumber: rawNum is int
          ? rawNum
          : int.tryParse(rawNum?.toString() ?? '') ?? 1,
      dayOfWeek: rawDow is int
          ? rawDow
          : int.tryParse(rawDow?.toString() ?? ''),
      scheduledDate: row['scheduled_date']?.toString(),
      moduleTitle: (row['module_title'] ?? '').toString(),
      topics: (row['topics'] ?? '').toString(),
      homeworkOrNotes: row['homework_or_notes']?.toString(),
      status: safeStatus,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id.isNotEmpty) 'id': id,
      if (departmentId != null && departmentId!.isNotEmpty)
        'department_id': departmentId,
      if (semesterName != null && semesterName!.isNotEmpty)
        'semester_name': semesterName,
      'course_code': courseCode,
      'course_title': courseTitle,
      'section': section,
      if (teacherId != null && teacherId!.isNotEmpty) 'teacher_id': teacherId,
      'teacher_name': teacherName,
      if (routineId != null && routineId!.isNotEmpty) 'routine_id': routineId,
      'lesson_number': lessonNumber,
      if (dayOfWeek != null) 'day_of_week': dayOfWeek,
      if (scheduledDate != null && scheduledDate!.isNotEmpty)
        'scheduled_date': scheduledDate,
      'module_title': moduleTitle,
      'topics': topics,
      if (homeworkOrNotes != null && homeworkOrNotes!.isNotEmpty)
        'homework_or_notes': homeworkOrNotes,
      'status': status,
      'updated_at': DateTime.now().toIso8601String(),
    };
  }
}

class PeerStudent {
  final String id;
  final String name;
  final String roll;
  final String department;
  final String batch;
  final String avatar;
  final bool isOnline;
  final String note;
  final String? email;

  const PeerStudent({
    required this.id,
    required this.name,
    required this.roll,
    required this.department,
    required this.batch,
    required this.avatar,
    this.isOnline = false,
    this.note = '',
    this.email,
  });

  factory PeerStudent.fromSupabase(
    UserProfile profile, {
    bool isRealtimeOnline = false,
  }) {
    final effective = PresenceStatus.resolveEffective(
      rawStatus: profile.availabilityStatus,
      role: profile.role,
      isRealtimeOnline: isRealtimeOnline,
    );
    return PeerStudent(
      id: profile.id,
      name: profile.name,
      roll: profile.studentId ?? profile.campusId,
      department: profile.departmentCode ?? profile.department,
      batch: profile.semesterName ?? profile.batch ?? 'Enrolled',
      avatar: profile.avatarUrl,
      isOnline: effective.isOnline,
      note: profile.bio ?? '',
      email: profile.email.isNotEmpty ? profile.email : null,
    );
  }
}

class FacultyMember {
  final String id;
  final String name;
  final String designation;
  final String department;
  final String email;
  final String phone;
  final String room;
  final String status;
  final String avatar;
  final List<String> courses;
  final String officeHours;

  const FacultyMember({
    required this.id,
    required this.name,
    required this.designation,
    required this.department,
    required this.email,
    required this.phone,
    required this.room,
    required this.status,
    required this.avatar,
    required this.courses,
    required this.officeHours,
  });
}

class ChatMessage {
  final String id;
  final String senderId;
  final String text;
  final String timestamp;
  final bool isMe;
  final String status;
  final String? reaction;
  final String? attachmentUrl;
  final bool isPinned;
  final Map<String, List<String>> reactionsMap;
  final DateTime? createdAt;
  final DateTime? editedAt;

  const ChatMessage({
    required this.id,
    required this.senderId,
    required this.text,
    required this.timestamp,
    required this.isMe,
    this.status = 'seen',
    this.reaction,
    this.attachmentUrl,
    this.isPinned = false,
    this.reactionsMap = const {},
    this.createdAt,
    this.editedAt,
  });

  ChatMessage copyWith({
    String? id,
    String? senderId,
    String? text,
    String? timestamp,
    bool? isMe,
    String? status,
    String? reaction,
    bool clearReaction = false,
    String? attachmentUrl,
    bool? isPinned,
    Map<String, List<String>>? reactionsMap,
    DateTime? createdAt,
    DateTime? editedAt,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      senderId: senderId ?? this.senderId,
      text: text ?? this.text,
      timestamp: timestamp ?? this.timestamp,
      isMe: isMe ?? this.isMe,
      status: status ?? this.status,
      reaction: clearReaction ? null : (reaction ?? this.reaction),
      attachmentUrl: attachmentUrl ?? this.attachmentUrl,
      isPinned: isPinned ?? this.isPinned,
      reactionsMap: reactionsMap ?? this.reactionsMap,
      createdAt: createdAt ?? this.createdAt,
      editedAt: editedAt ?? this.editedAt,
    );
  }

  factory ChatMessage.fromSupabase(
    Map<String, dynamic> row, {
    required String currentUserId,
  }) {
    final senderId = (row['sender_id'] ?? '').toString();
    final normalizedReactions =
        SupabaseService.normalizeReactionsMap(row['reactions']);
    final rawAttachment = row['attachment_url']?.toString().trim();

    return ChatMessage(
      id: (row['id'] ?? '').toString(),
      senderId: senderId,
      text: (row['body'] ?? row['content'] ?? '').toString(),
      timestamp: _formatSupabaseTime(row['created_at']),
      isMe: senderId == currentUserId,
      status: row['is_read'] == true ? 'seen' : 'delivered',
      reaction: normalizedReactions.isNotEmpty
          ? normalizedReactions.keys.first
          : null,
      attachmentUrl:
          (rawAttachment != null && rawAttachment.isNotEmpty) ? rawAttachment : null,
      isPinned: row['is_pinned'] == true,
      reactionsMap: normalizedReactions,
      createdAt: DateTime.tryParse((row['created_at'] ?? '').toString()),
      editedAt: DateTime.tryParse((row['edited_at'] ?? '').toString()),
    );
  }
}

class Conversation {
  final String id;
  final String peerName;
  final String peerRole;
  final String avatar;
  final String lastMessage;
  final String timestamp;
  final int unreadCount;
  final bool isOnline;
  final String? peerPresenceStatus;
  final bool isGroup;
  final String? peerId;
  final String? threadId;
  final bool isMuted;

  const Conversation({
    required this.id,
    required this.peerName,
    required this.peerRole,
    required this.avatar,
    required this.lastMessage,
    required this.timestamp,
    this.unreadCount = 0,
    this.isOnline = false,
    this.peerPresenceStatus,
    this.isGroup = false,
    this.peerId,
    this.threadId,
    this.isMuted = false,
  });
}

class MockData {
  static const List<NoticeItem> notices = [];
  static const List<RoutineSlot> todayRoutine = [];
  static const List<SemesterRecord> academicHistory = [];
  static const List<CourseMaterial> materials = [];
  static const List<PeerStudent> peers = [];
  static const List<FacultyMember> faculty = [];
  static const List<Conversation> conversations = [];
  static const List<ChatMessage> chatMessages = [];
  static const List<StudentInvoiceItem> studentInvoices = [];
  static const List<StudentPaymentRecord> studentPayments = [];
  static const List<AdvisingCourse> advisingOfferings = [];
  static const List<SelectedRegistrationItem> initialAdvisingSelection = [];
  static const AdvisingSubmission advisingSubmissionDemo = AdvisingSubmission(
    id: '',
    studentId: '',
    studentName: '',
    departmentCode: '',
    semesterName: '',
    cgpa: 0.0,
    maxCredits: 18.0,
    items: [],
    status: 'draft',
  );
  static const List<CourseAssignment> assignments = [];
  static const List<AssignmentSubmission> assignmentSubmissions = [];
  static const List<IdCardRequestItem> idCardRequests = [];
  static const List<GuardianChildInfo> guardianDemoChildren = [];
  static const Map<String, GuardianAttendanceInfo> guardianDemoAttendanceByChild = {};
  static const Map<String, List<GuardianPublishedGradeInfo>> guardianDemoGradesByChild = {};
  static const Map<String, GuardianFeeInfo> guardianDemoFeesByChild = {};
  static const List<GuardianAbsentAlertInfo> guardianDemoAlerts = [];
  static const List<AssignmentSubmission> facultyAssignmentSubmissions = [];
  static const List<AdvisingSubmission> advisingQueueDemo = [];
  static const List<TeacherWageItem> teacherWagesDemo = [];
  static const List<Map<String, dynamic>> facultyCoursesDemo = [];
  static const List<Map<String, String>> facultyEducationDemo = [];
  static const List<Map<String, String>> facultyOfficeSlotsDemo = [];
  static const List<Map<String, dynamic>> demoAdminDepartments = [];
  static const Map<String, List<Map<String, dynamic>>> demoSubjectsByDept = {};
  static const List<UserProfile> demoStudents = [];
  static const List<ExamTermItem> demoExamTerms = [];
  static const List<PromotionRecordItem> demoPromotionHistory = [];
  static const List<UserProfile> adminStudentsDemo = [];
  static const List<IssuedCertificateItem> issuedCertificatesDemo = [];
  static const List<IdCardRequestItem> adminIdCardQueueDemo = [];
  static const List<Map<String, dynamic>> adminAuditLogsDemo = [];
}

// -----------------------------------------------------------------------------
// M5.1 Typed Domain Models
// -----------------------------------------------------------------------------

class FeeLineItem {
  final String id;
  final String label;
  final String category;
  final double amount;

  const FeeLineItem({
    required this.id,
    required this.label,
    required this.category,
    required this.amount,
  });

  factory FeeLineItem.fromJson(Map<String, dynamic> json) {
    final rawAmt = json['amount'];
    return FeeLineItem(
      id: (json['id'] ?? '').toString(),
      label: (json['label'] ?? 'Fee Item').toString(),
      category: (json['category'] ?? 'general').toString(),
      amount: rawAmt is num
          ? rawAmt.toDouble()
          : double.tryParse(rawAmt?.toString() ?? '') ?? 0.0,
    );
  }
}

class StudentInvoiceItem {
  final String id;
  final String invoiceNo;
  final String studentProfileId;
  final String studentId;
  final String studentName;
  final String departmentName;
  final String semesterName;
  final String termLabel;
  final String invoiceType;
  final String billingModel;
  final String billingPeriod;
  final double enrolledCredits;
  final double perCreditRate;
  final double baseTermFee;
  final String dueDate;
  final List<FeeLineItem> lineItems;
  final double totalAmount;
  final double paidAmount;
  final double dueAmount;
  final String status; // Paid | Pending | Overdue
  final String? receiptNumber;
  final String? transactionId;
  final String? lastPaidAt;

  const StudentInvoiceItem({
    required this.id,
    required this.invoiceNo,
    this.studentProfileId = '',
    required this.studentId,
    required this.studentName,
    this.departmentName = 'General',
    required this.semesterName,
    required this.termLabel,
    this.invoiceType = 'tuition',
    this.billingModel = 'fixed_term',
    this.billingPeriod = '',
    this.enrolledCredits = 0,
    this.perCreditRate = 0,
    this.baseTermFee = 0,
    required this.dueDate,
    this.lineItems = const [],
    required this.totalAmount,
    required this.paidAmount,
    required this.dueAmount,
    required this.status,
    this.receiptNumber,
    this.transactionId,
    this.lastPaidAt,
  });

  bool get isPaid => status.toLowerCase() == 'paid' || dueAmount <= 0;

  StudentInvoiceItem copyWith({
    double? paidAmount,
    double? dueAmount,
    String? status,
    String? receiptNumber,
    String? transactionId,
    String? lastPaidAt,
  }) {
    return StudentInvoiceItem(
      id: id,
      invoiceNo: invoiceNo,
      studentProfileId: studentProfileId,
      studentId: studentId,
      studentName: studentName,
      departmentName: departmentName,
      semesterName: semesterName,
      termLabel: termLabel,
      invoiceType: invoiceType,
      billingModel: billingModel,
      billingPeriod: billingPeriod,
      enrolledCredits: enrolledCredits,
      perCreditRate: perCreditRate,
      baseTermFee: baseTermFee,
      dueDate: dueDate,
      lineItems: lineItems,
      totalAmount: totalAmount,
      paidAmount: paidAmount ?? this.paidAmount,
      dueAmount: dueAmount ?? this.dueAmount,
      status: status ?? this.status,
      receiptNumber: receiptNumber ?? this.receiptNumber,
      transactionId: transactionId ?? this.transactionId,
      lastPaidAt: lastPaidAt ?? this.lastPaidAt,
    );
  }

  static double _parseNum(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0.0;
  }

  factory StudentInvoiceItem.fromSupabase(Map<String, dynamic> row) {
    final rawItems = row['line_items'];
    final items = <FeeLineItem>[];
    if (rawItems is List) {
      for (final raw in rawItems) {
        if (raw is Map) {
          items.add(FeeLineItem.fromJson(Map<String, dynamic>.from(raw)));
        }
      }
    }
    final total = _parseNum(row['total_amount'] ?? row['amount']);
    final paid = _parseNum(row['paid_amount']);
    final due = row['due_amount'] != null
        ? _parseNum(row['due_amount'])
        : (total - paid).clamp(0.0, double.infinity);

    return StudentInvoiceItem(
      id: (row['id'] ?? '').toString(),
      invoiceNo:
          (row['invoice_no'] ?? row['invoice_number'] ?? 'INV-000').toString(),
      studentProfileId: (row['student_profile_id'] ?? '').toString(),
      studentId: (row['student_id'] ?? '').toString(),
      studentName: (row['student_name'] ?? 'Student').toString(),
      departmentName: (row['department_name'] ?? 'General').toString(),
      semesterName: (row['semester_name'] ?? 'Current Semester').toString(),
      termLabel:
          (row['term_label'] ?? row['semester_name'] ?? 'Semester Tuition')
              .toString(),
      invoiceType: (row['invoice_type'] ?? 'tuition').toString(),
      billingModel: (row['billing_model'] ?? 'fixed_term').toString(),
      billingPeriod: (row['billing_period'] ?? '').toString(),
      enrolledCredits: _parseNum(row['enrolled_credits']),
      perCreditRate: _parseNum(row['per_credit_rate']),
      baseTermFee: _parseNum(row['base_term_fee']),
      dueDate: (row['due_date'] ?? 'TBA').toString(),
      lineItems: items,
      totalAmount: total,
      paidAmount: paid,
      dueAmount: due,
      status: (row['status'] ?? (due <= 0 ? 'Paid' : 'Pending')).toString(),
      receiptNumber: row['receipt_number']?.toString(),
      transactionId: row['transaction_id']?.toString(),
      lastPaidAt: row['last_paid_at']?.toString(),
    );
  }
}

class StudentPaymentRecord {
  final String id;
  final String transactionId;
  final String? receiptNumber;
  final String? invoiceId;
  final String studentId;
  final String userName;
  final String departmentName;
  final String semesterName;
  final String type; // student_fee | late_fine
  final double amount;
  final String paymentMethod;
  final String status; // Paid | Pending | Overdue
  final String createdAt;

  const StudentPaymentRecord({
    required this.id,
    required this.transactionId,
    this.receiptNumber,
    this.invoiceId,
    required this.studentId,
    required this.userName,
    required this.departmentName,
    required this.semesterName,
    this.type = 'student_fee',
    required this.amount,
    required this.paymentMethod,
    required this.status,
    required this.createdAt,
  });

  factory StudentPaymentRecord.fromSupabase(Map<String, dynamic> row) {
    final rawAmt = row['amount'];
    return StudentPaymentRecord(
      id: (row['id'] ?? '').toString(),
      transactionId:
          (row['transaction_id'] ?? row['id'] ?? 'TXN').toString(),
      receiptNumber: row['receipt_number']?.toString(),
      invoiceId: row['invoice_id']?.toString(),
      studentId: (row['student_id'] ?? row['user_id'] ?? '').toString(),
      userName: (row['user_name'] ?? 'Student').toString(),
      departmentName: (row['department_name'] ?? 'General').toString(),
      semesterName: (row['semester_name'] ?? 'Current Semester').toString(),
      type: (row['type'] ?? 'student_fee').toString(),
      amount: rawAmt is num
          ? rawAmt.toDouble()
          : double.tryParse(rawAmt?.toString() ?? '') ?? 0.0,
      paymentMethod: (row['payment_method'] ?? 'Online').toString(),
      status: (row['status'] ?? 'Pending').toString(),
      createdAt: (row['created_at'] ?? '').toString(),
    );
  }

  /// Reconciles `student_invoices` with `payments` (`student_fee` / `late_fine`).
  /// Mirrors `studentPaymentService.ts:reconcileInvoices` by updating linked
  /// invoice paid/due balances, synthesizing entries for unlinked unpaid
  /// payment rows, and sorting unpaid invoices before paid ones.
  static List<StudentInvoiceItem> reconcileInvoices(
    List<StudentInvoiceItem> invoices,
    List<StudentPaymentRecord> payments, {
    String fallbackSemester = 'Current Semester',
  }) {
    final reconciled = <StudentInvoiceItem>[];
    final linkedInvoiceIds = <String>{};

    for (final inv in invoices) {
      final matchingPaid = payments.where(
        (p) =>
            p.invoiceId == inv.id && p.status.toLowerCase() == 'paid',
      );
      if (matchingPaid.isNotEmpty) {
        final extraPaid = matchingPaid.fold<double>(
          0.0,
          (sum, p) => sum + p.amount,
        );
        final paid = extraPaid > inv.paidAmount ? extraPaid : inv.paidAmount;
        final due = (inv.totalAmount - paid).clamp(0.0, double.infinity);
        final latest = matchingPaid.first;
        reconciled.add(
          inv.copyWith(
            paidAmount: paid,
            dueAmount: due,
            status: due <= 0 ? 'Paid' : inv.status,
            receiptNumber: inv.receiptNumber ?? latest.receiptNumber,
            transactionId: inv.transactionId ?? latest.transactionId,
            lastPaidAt: inv.lastPaidAt ?? latest.createdAt,
          ),
        );
      } else {
        reconciled.add(inv);
      }
      linkedInvoiceIds.add(inv.id);
    }

    for (final p in payments) {
      final isStudentFee =
          p.type == 'student_fee' || p.type == 'late_fine';
      final isUnpaid = p.status.toLowerCase() == 'pending' ||
          p.status.toLowerCase() == 'overdue';
      final isUnlinked =
          p.invoiceId == null || !linkedInvoiceIds.contains(p.invoiceId);
      if (isStudentFee && isUnpaid && isUnlinked) {
        reconciled.add(
          StudentInvoiceItem(
            id: p.invoiceId ?? p.id,
            invoiceNo: p.transactionId,
            studentId: p.studentId,
            studentName: p.userName,
            departmentName: p.departmentName,
            semesterName:
                p.semesterName.isNotEmpty ? p.semesterName : fallbackSemester,
            termLabel: p.type == 'late_fine'
                ? 'Late Payment Fine'
                : 'Campus Fee Assessment',
            invoiceType: p.type == 'late_fine' ? 'late_fine' : 'custom',
            dueDate: 'Immediate',
            lineItems: [
              FeeLineItem(
                id: 'syn-${p.id}',
                label: p.type == 'late_fine'
                    ? 'Late Payment Surcharge'
                    : 'Tuition / Campus Fee',
                category: p.type,
                amount: p.amount,
              ),
            ],
            totalAmount: p.amount,
            paidAmount: 0,
            dueAmount: p.amount,
            status: p.status,
            transactionId: p.transactionId,
          ),
        );
      }
    }

    reconciled.sort((a, b) {
      final aUnpaid = !a.isPaid;
      final bUnpaid = !b.isPaid;
      if (aUnpaid != bUnpaid) return aUnpaid ? -1 : 1;
      return b.dueDate.compareTo(a.dueDate);
    });
    return reconciled;
  }
}

class CourseAssignment {
  final String id;
  final String courseCode;
  final String courseTitle;
  final String title;
  final String description;
  final String type; // Assignment | Lab Report | Project Milestone
  final String dueDate;
  final double maxMarks;
  final String instructorName;
  final String? attachmentName;
  final String? attachmentUrl;
  final String createdAt;

  const CourseAssignment({
    required this.id,
    required this.courseCode,
    required this.courseTitle,
    required this.title,
    required this.description,
    required this.type,
    required this.dueDate,
    required this.maxMarks,
    required this.instructorName,
    this.attachmentName,
    this.attachmentUrl,
    required this.createdAt,
  });

  factory CourseAssignment.fromSupabase(Map<String, dynamic> row) {
    final rawMarks = row['max_marks'] ?? row['maxMarks'];
    final rawAtt = row['attachment_url']?.toString().trim();
    return CourseAssignment(
      id: (row['id'] ?? '').toString(),
      courseCode:
          (row['course_code'] ?? row['courseCode'] ?? 'COURSE').toString(),
      courseTitle:
          (row['course_title'] ?? row['courseTitle'] ?? 'Course Assignment')
              .toString(),
      title: (row['title'] ?? 'Assignment').toString(),
      description: (row['description'] ?? '').toString(),
      type: (row['type'] ?? 'Assignment').toString(),
      dueDate: (row['due_date'] ?? row['dueDate'] ?? 'TBA').toString(),
      maxMarks: rawMarks is num
          ? rawMarks.toDouble()
          : double.tryParse(rawMarks?.toString() ?? '') ?? 20.0,
      instructorName:
          (row['instructor_name'] ?? row['instructorName'] ?? 'Faculty')
              .toString(),
      attachmentName: row['attachment_name']?.toString() ??
          (rawAtt != null && rawAtt.isNotEmpty
              ? Uri.tryParse(rawAtt)?.pathSegments.lastOrNull
              : null),
      attachmentUrl:
          (rawAtt != null && rawAtt.isNotEmpty) ? rawAtt : null,
      createdAt: (row['created_at'] ?? '').toString(),
    );
  }
}

class AssignmentSubmission {
  final String id;
  final String assignmentId;
  final String studentProfileId;
  final String studentId;
  final String studentName;
  final String fileName;
  final String? fileUrl;
  final String? submissionLink;
  final String? notes;
  final String submittedAt;
  final String status; // Submitted | Graded
  final double? marks;
  final String? feedback;
  final String? gradedAt;

  const AssignmentSubmission({
    required this.id,
    required this.assignmentId,
    this.studentProfileId = '',
    required this.studentId,
    required this.studentName,
    required this.fileName,
    this.fileUrl,
    this.submissionLink,
    this.notes,
    required this.submittedAt,
    required this.status,
    this.marks,
    this.feedback,
    this.gradedAt,
  });

  factory AssignmentSubmission.fromSupabase(Map<String, dynamic> row) {
    final rawMarks = row['marks'];
    return AssignmentSubmission(
      id: (row['id'] ?? '').toString(),
      assignmentId:
          (row['assignment_id'] ?? row['assignmentId'] ?? '').toString(),
      studentProfileId: (row['student_profile_id'] ?? '').toString(),
      studentId: (row['student_id'] ?? row['studentId'] ?? '').toString(),
      studentName:
          (row['student_name'] ?? row['studentName'] ?? 'Student').toString(),
      fileName:
          (row['file_name'] ?? row['fileName'] ?? 'submission.pdf').toString(),
      fileUrl: row['file_url']?.toString(),
      submissionLink:
          (row['submission_link'] ?? row['submissionLink'])?.toString(),
      notes: row['notes']?.toString(),
      submittedAt:
          (row['submitted_at'] ?? row['submittedAt'] ?? '').toString(),
      status: (row['status'] ?? 'Submitted').toString(),
      marks: rawMarks is num
          ? rawMarks.toDouble()
          : double.tryParse(rawMarks?.toString() ?? ''),
      feedback: row['feedback']?.toString(),
      gradedAt: (row['graded_at'] ?? row['gradedAt'])?.toString(),
    );
  }
}

class IdCardRequestItem {
  static const List<String> allowedStatuses = [
    'payment_pending',
    'queued_for_print',
    'printing',
    'ready_for_pickup',
    'collected',
  ];

  final String id;
  final String userId;
  final String academicId;
  final String fullName;
  final String role;
  final String departmentCode;
  final String departmentName;
  final String? section;
  final String? semesterName;
  final String? designation;
  final String? phone;
  final String? emergencyPhone;
  final String? bloodGroup;
  final String? photoUrl;
  final String? validThrough;
  final String requestType; // initial | reissue
  final String reason;
  final String? reasonNote;
  final int feeAmount;
  final String paymentStatus; // free | pending | paid
  final String? paymentMethod;
  final String? paymentTrxId;
  final String status;
  final String? handledBy;
  final String createdAt;
  final String updatedAt;

  const IdCardRequestItem({
    required this.id,
    required this.userId,
    required this.academicId,
    required this.fullName,
    required this.role,
    required this.departmentCode,
    required this.departmentName,
    this.section,
    this.semesterName,
    this.designation,
    this.phone,
    this.emergencyPhone,
    this.bloodGroup,
    this.photoUrl,
    this.validThrough,
    required this.requestType,
    required this.reason,
    this.reasonNote,
    required this.feeAmount,
    required this.paymentStatus,
    this.paymentMethod,
    this.paymentTrxId,
    required this.status,
    this.handledBy,
    required this.createdAt,
    required this.updatedAt,
  });

  String get statusLabel {
    switch (status) {
      case 'payment_pending':
        return 'Payment Pending';
      case 'queued_for_print':
        return 'Queued for Print';
      case 'printing':
        return 'Printing';
      case 'ready_for_pickup':
        return 'Ready for Pickup';
      case 'collected':
        return 'Collected';
      default:
        return status;
    }
  }

  factory IdCardRequestItem.fromSupabase(Map<String, dynamic> row) {
    final rawFee = row['fee_amount'];
    return IdCardRequestItem(
      id: (row['id'] ?? '').toString(),
      userId: (row['user_id'] ?? '').toString(),
      academicId: (row['academic_id'] ?? '').toString(),
      fullName: (row['full_name'] ?? 'Cardholder').toString(),
      role: (row['role'] ?? 'student').toString(),
      departmentCode: (row['department_code'] ?? 'GEN').toString(),
      departmentName: (row['department_name'] ?? 'General').toString(),
      section: row['section']?.toString(),
      semesterName: row['semester_name']?.toString(),
      designation: row['designation']?.toString(),
      phone: row['phone']?.toString(),
      emergencyPhone: row['emergency_phone']?.toString(),
      bloodGroup: row['blood_group']?.toString(),
      photoUrl: row['photo_url']?.toString(),
      validThrough: row['valid_through']?.toString(),
      requestType: (row['request_type'] ?? 'initial').toString(),
      reason: (row['reason'] ?? 'First-Time Issuance').toString(),
      reasonNote: row['reason_note']?.toString(),
      feeAmount: rawFee is int
          ? rawFee
          : int.tryParse(rawFee?.toString() ?? '') ?? 0,
      paymentStatus: (row['payment_status'] ?? 'free').toString(),
      paymentMethod: row['payment_method']?.toString(),
      paymentTrxId: row['payment_trx_id']?.toString(),
      status: (row['status'] ?? 'queued_for_print').toString(),
      handledBy: row['handled_by']?.toString(),
      createdAt: (row['created_at'] ?? '').toString(),
      updatedAt: (row['updated_at'] ?? '').toString(),
    );
  }
}

class GuardianChildInfo {
  final String id;
  final String fullName;
  final String studentId;
  final String departmentName;
  final String departmentCode;
  final String semesterName;
  final String sectionName;
  final String? avatarUrl;
  final double? cgpa;
  final bool academicHold;
  final bool financialHold;

  const GuardianChildInfo({
    required this.id,
    required this.fullName,
    required this.studentId,
    required this.departmentName,
    required this.departmentCode,
    required this.semesterName,
    required this.sectionName,
    this.avatarUrl,
    this.cgpa,
    this.academicHold = false,
    this.financialHold = false,
  });

  static String _deriveDeptCode(String name, String? explicitCode) {
    final clean = (explicitCode ?? '').trim().toUpperCase();
    if (clean.isNotEmpty && clean != 'GEN') return clean;
    final cleanName = name.trim();
    if (cleanName.isEmpty || cleanName.toLowerCase() == 'general') return '';
    const stopWords = {'of', 'and', 'in', 'the', 'for', '&'};
    final words = cleanName
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && !stopWords.contains(w.toLowerCase()))
        .toList();
    if (words.isEmpty) return '';
    if (words.length == 1) {
      return words.first.substring(0, words.first.length.clamp(0, 4)).toUpperCase();
    }
    return words.map((w) => w[0]).join().toUpperCase().substring(
          0,
          words.length.clamp(0, 6),
        );
  }

  factory GuardianChildInfo.fromJson(Map<String, dynamic> json) {
    final dept = json['departments'] is Map
        ? Map<String, dynamic>.from(json['departments'] as Map)
        : null;
    final sem = json['semesters'] is Map
        ? Map<String, dynamic>.from(json['semesters'] as Map)
        : null;
    final rawCgpa = json['cgpa'];
    final deptName = (dept?['name'] ??
            json['department_name'] ??
            json['department'] ??
            'General')
        .toString();
    final rawDeptCode = (dept?['code'] ?? json['department_code'] ?? '').toString();
    final rawAvatar = (json['avatar_url'] ?? '').toString().trim();
    return GuardianChildInfo(
      id: (json['id'] ?? '').toString(),
      fullName: (json['full_name'] ?? json['name'] ?? 'Student').toString(),
      studentId: (json['student_id'] ?? '').toString(),
      departmentName: deptName,
      departmentCode: _deriveDeptCode(deptName, rawDeptCode),
      semesterName:
          (sem?['name'] ?? json['semester_name'] ?? 'Enrolled').toString(),
      sectionName: (json['section_name'] ?? 'Section A').toString(),
      avatarUrl: rawAvatar.isNotEmpty ? rawAvatar : null,
      cgpa: rawCgpa is num
          ? rawCgpa.toDouble()
          : double.tryParse(rawCgpa?.toString() ?? ''),
      academicHold: json['academic_hold'] == true,
      financialHold: json['financial_hold'] == true,
    );
  }
}

class GuardianAttendanceInfo {
  final int total;
  final int present;
  final int late;
  final int absent;
  final int excused;
  final int rate;
  final List<Map<String, dynamic>> recentRecords;

  const GuardianAttendanceInfo({
    required this.total,
    required this.present,
    required this.late,
    required this.absent,
    this.excused = 0,
    required this.rate,
    this.recentRecords = const [],
  });

  factory GuardianAttendanceInfo.fromJson(Map<String, dynamic> json) {
    int toInt(dynamic v) => v is int
        ? v
        : (v is num ? v.round() : int.tryParse(v?.toString() ?? '') ?? 0);
    final rawRate = json['attendancePct'] ?? json['rate'];
    final rawRecent = json['recentRecords'];
    final recent = rawRecent is List
        ? rawRecent
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const <Map<String, dynamic>>[];
    return GuardianAttendanceInfo(
      total: toInt(json['totalClasses'] ?? json['total']),
      present: toInt(json['presentCount'] ?? json['present']),
      late: toInt(json['lateCount'] ?? json['late']),
      absent: toInt(json['absentCount'] ?? json['absent']),
      excused: toInt(json['excusedCount'] ?? json['excused']),
      rate: rawRate != null ? toInt(rawRate) : 0,
      recentRecords: recent,
    );
  }
}

class GuardianPublishedGradeInfo {
  final String id;
  final String courseCode;
  final String courseTitle;
  final double totalMarks;
  final String letterGrade;
  final double gpa;
  final String semesterName;
  final String termName;

  const GuardianPublishedGradeInfo({
    required this.id,
    required this.courseCode,
    required this.courseTitle,
    required this.totalMarks,
    required this.letterGrade,
    required this.gpa,
    required this.semesterName,
    required this.termName,
  });

  factory GuardianPublishedGradeInfo.fromJson(Map<String, dynamic> json) {
    final rawTotal = json['total'] ?? json['total_marks'] ?? json['marks'];
    final rawGpa = json['gpa'] ?? json['grade_point'];
    final term = json['exam_terms'] is Map
        ? Map<String, dynamic>.from(json['exam_terms'] as Map)
        : null;
    final rawTermName =
        json['exam_term_name'] ?? term?['name'] ?? json['term_name'];
    final resolvedTermName =
        (rawTermName != null && rawTermName.toString().trim().isNotEmpty)
            ? rawTermName.toString().trim()
            : 'Published Term';
    return GuardianPublishedGradeInfo(
      id: (json['id'] ?? '').toString(),
      courseCode: (json['course_code'] ?? 'COURSE').toString(),
      courseTitle: (json['course_title'] ?? 'Course').toString(),
      totalMarks: rawTotal is num
          ? rawTotal.toDouble()
          : double.tryParse(rawTotal?.toString() ?? '') ?? 0.0,
      letterGrade: (json['letter_grade'] ?? 'N/A').toString(),
      gpa: rawGpa is num
          ? rawGpa.toDouble()
          : double.tryParse(rawGpa?.toString() ?? '') ?? 0.0,
      semesterName: (json['semester_name'] ?? '').toString(),
      termName: resolvedTermName,
    );
  }
}

class GuardianFeeInfo {
  final double totalDue;
  final int pendingCount;
  final int overdueCount;
  final List<StudentInvoiceItem> invoices;

  const GuardianFeeInfo({
    required this.totalDue,
    required this.pendingCount,
    required this.overdueCount,
    required this.invoices,
  });

  factory GuardianFeeInfo.fromJson(Map<String, dynamic> json) {
    final rawDue =
        json['totalPendingDues'] ?? json['totalDue'] ?? json['total_due'];
    final rawInvoices = json['invoices'];
    final list = <StudentInvoiceItem>[];
    if (rawInvoices is List) {
      for (final item in rawInvoices) {
        if (item is Map) {
          list.add(
            StudentInvoiceItem.fromSupabase(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    int? parseOptionalInt(dynamic v) => v is int
        ? v
        : (v is num ? v.toInt() : int.tryParse(v?.toString() ?? ''));

    var derivedPending = list
        .where((inv) =>
            inv.status.toLowerCase() == 'pending' ||
            (!inv.isPaid && inv.status.toLowerCase() != 'overdue'))
        .length;
    var derivedOverdue =
        list.where((inv) => inv.status.toLowerCase() == 'overdue').length;

    if (list.isEmpty && json['payments'] is List) {
      for (final p in (json['payments'] as List)) {
        if (p is Map) {
          final st = (p['status'] ?? '').toString().toLowerCase();
          if (st == 'pending') derivedPending++;
          if (st == 'overdue') derivedOverdue++;
        }
      }
    }

    return GuardianFeeInfo(
      totalDue: rawDue is num
          ? rawDue.toDouble()
          : double.tryParse(rawDue?.toString() ?? '') ?? 0.0,
      pendingCount: parseOptionalInt(json['pendingCount']) ?? derivedPending,
      overdueCount: parseOptionalInt(json['overdueCount']) ?? derivedOverdue,
      invoices: list,
    );
  }
}

class GuardianAbsentAlertInfo {
  final String id;
  final String studentProfileId;
  final String studentName;
  final String studentId;
  final String courseCode;
  final String courseTitle;
  final String dateStr;
  final String? guardianPhone; // Strictly masked (null) in API & UI
  final bool acknowledged;
  final String createdAt;

  const GuardianAbsentAlertInfo({
    required this.id,
    required this.studentProfileId,
    required this.studentName,
    required this.studentId,
    required this.courseCode,
    required this.courseTitle,
    required this.dateStr,
    this.guardianPhone,
    required this.acknowledged,
    required this.createdAt,
  });

  GuardianAbsentAlertInfo copyWith({bool? acknowledged}) {
    return GuardianAbsentAlertInfo(
      id: id,
      studentProfileId: studentProfileId,
      studentName: studentName,
      studentId: studentId,
      courseCode: courseCode,
      courseTitle: courseTitle,
      dateStr: dateStr,
      guardianPhone: null,
      acknowledged: acknowledged ?? this.acknowledged,
      createdAt: createdAt,
    );
  }

  factory GuardianAbsentAlertInfo.fromJson(Map<String, dynamic> json) {
    return GuardianAbsentAlertInfo(
      id: (json['id'] ?? '').toString(),
      studentProfileId: (json['student_profile_id'] ?? '').toString(),
      studentName: (json['student_name'] ?? 'Student').toString(),
      studentId: (json['student_id'] ?? '').toString(),
      courseCode: (json['course_code'] ?? '').toString(),
      courseTitle: (json['course_title'] ?? '').toString(),
      dateStr: (json['date_str'] ?? '').toString(),
      guardianPhone: null, // Mask raw phone unconditionally
      acknowledged: (json['is_acknowledged'] ?? json['acknowledged']) == true,
      createdAt: (json['created_at'] ?? '').toString(),
    );
  }
}

class GuardianLookupResult {
  final List<GuardianChildInfo> children;
  final List<GuardianAbsentAlertInfo> absentAlerts;
  final Map<String, List<GuardianPublishedGradeInfo>> gradesByChild;
  final Map<String, GuardianAttendanceInfo> attendanceByChild;
  final Map<String, GuardianFeeInfo> feesByChild;
  final List<NoticeItem> notices;

  const GuardianLookupResult({
    required this.children,
    required this.absentAlerts,
    required this.gradesByChild,
    required this.attendanceByChild,
    required this.feesByChild,
    required this.notices,
  });

  factory GuardianLookupResult.fromJson(Map<String, dynamic> json) {
    final children = <GuardianChildInfo>[];
    if (json['children'] is List) {
      for (final raw in (json['children'] as List)) {
        if (raw is Map) {
          children.add(
            GuardianChildInfo.fromJson(Map<String, dynamic>.from(raw)),
          );
        }
      }
    }

    final alerts = <GuardianAbsentAlertInfo>[];
    if (json['absentAlerts'] is List) {
      for (final raw in (json['absentAlerts'] as List)) {
        if (raw is Map) {
          alerts.add(
            GuardianAbsentAlertInfo.fromJson(Map<String, dynamic>.from(raw)),
          );
        }
      }
    }

    final gradesByChild = <String, List<GuardianPublishedGradeInfo>>{};
    if (json['gradesByChild'] is Map) {
      (json['gradesByChild'] as Map).forEach((k, v) {
        final list = <GuardianPublishedGradeInfo>[];
        if (v is List) {
          for (final row in v) {
            if (row is Map) {
              final map = Map<String, dynamic>.from(row);
              if (map['is_submitted'] == false) continue;
              final term = map['exam_terms'];
              if (term is Map && term['is_published'] == false) continue;
              list.add(GuardianPublishedGradeInfo.fromJson(map));
            }
          }
        }
        gradesByChild[k.toString()] = list;
      });
    }

    final attendanceByChild = <String, GuardianAttendanceInfo>{};
    if (json['attendanceByChild'] is Map) {
      (json['attendanceByChild'] as Map).forEach((k, v) {
        if (v is Map) {
          attendanceByChild[k.toString()] =
              GuardianAttendanceInfo.fromJson(Map<String, dynamic>.from(v));
        }
      });
    }

    final feesByChild = <String, GuardianFeeInfo>{};
    if (json['feesByChild'] is Map) {
      (json['feesByChild'] as Map).forEach((k, v) {
        if (v is Map) {
          feesByChild[k.toString()] =
              GuardianFeeInfo.fromJson(Map<String, dynamic>.from(v));
        }
      });
    }

    final notices = <NoticeItem>[];
    if (json['notices'] is List) {
      for (final raw in (json['notices'] as List)) {
        if (raw is Map) {
          notices.add(NoticeItem.fromSupabase(Map<String, dynamic>.from(raw)));
        }
      }
    }

    return GuardianLookupResult(
      children: children,
      absentAlerts: alerts,
      gradesByChild: gradesByChild,
      attendanceByChild: attendanceByChild,
      feesByChild: feesByChild,
      notices: notices,
    );
  }
}

// -----------------------------------------------------------------------------
// M5.2 Typed Faculty Payroll & Payout Domain Models
// -----------------------------------------------------------------------------

class PayslipBreakdown {
  static const String estimatedDisclaimer =
      'Estimated breakdown (50/30/20 allowances, 60/30/10 deductions) derived from aggregate payroll totals.';

  final double baseSalary;
  final double houseRent;
  final double medical;
  final double transport;
  final double grossEarnings;
  final double providentFund;
  final double withholdingTax;
  final double welfareFund;
  final double totalDeductions;
  final double netDisbursed;
  final bool isEstimatedBreakdown;

  const PayslipBreakdown({
    required this.baseSalary,
    required this.houseRent,
    required this.medical,
    required this.transport,
    required this.grossEarnings,
    required this.providentFund,
    required this.withholdingTax,
    required this.welfareFund,
    required this.totalDeductions,
    required this.netDisbursed,
    this.isEstimatedBreakdown = true,
  });

  static double _sanitizeNonNegative(double v) =>
      v.isFinite ? math.max(0.0, v) : 0.0;

  factory PayslipBreakdown.fromWage(TeacherWageItem wage) {
    final safeBase = _sanitizeNonNegative(wage.baseAmount);
    final safeAllowances = _sanitizeNonNegative(wage.allowances);
    final safeDeductions = _sanitizeNonNegative(wage.deductions);
    final safeNet = wage.netAmount.isFinite
        ? math.max(0.0, wage.netAmount)
        : math.max(0.0, safeBase + safeAllowances - safeDeductions);

    final houseRent = math.min(
      safeAllowances,
      (safeAllowances * 0.5).roundToDouble(),
    );
    final medical = math.min(
      math.max(0.0, safeAllowances - houseRent),
      (safeAllowances * 0.3).roundToDouble(),
    );
    final transport = math.max(0.0, safeAllowances - houseRent - medical);
    final grossEarnings = safeBase + safeAllowances;

    final providentFund = math.min(
      safeDeductions,
      (safeDeductions * 0.6).roundToDouble(),
    );
    final withholdingTax = math.min(
      math.max(0.0, safeDeductions - providentFund),
      (safeDeductions * 0.3).roundToDouble(),
    );
    final welfareFund =
        math.max(0.0, safeDeductions - providentFund - withholdingTax);

    return PayslipBreakdown(
      baseSalary: safeBase,
      houseRent: houseRent,
      medical: medical,
      transport: transport,
      grossEarnings: grossEarnings,
      providentFund: providentFund,
      withholdingTax: withholdingTax,
      welfareFund: welfareFund,
      totalDeductions: safeDeductions,
      netDisbursed: safeNet,
      isEstimatedBreakdown: true,
    );
  }
}

class TeacherWageItem {
  final String id;
  final String teacherName;
  final String teacherCode;
  final String teacherId;
  final String departmentName;
  final String month;
  final double baseAmount;
  final double allowances;
  final double deductions;
  final double netAmount;
  final String status; // Disbursed | Pending
  final String paymentMethod;
  final String? disbursedAt;
  final String? transactionId;

  const TeacherWageItem({
    required this.id,
    required this.teacherName,
    required this.teacherCode,
    this.teacherId = '',
    required this.departmentName,
    required this.month,
    required this.baseAmount,
    required this.allowances,
    required this.deductions,
    required this.netAmount,
    required this.status,
    required this.paymentMethod,
    this.disbursedAt,
    this.transactionId,
  });

  bool get isDisbursed => status.toLowerCase() == 'disbursed';

  PayslipBreakdown get breakdown => PayslipBreakdown.fromWage(this);

  static double _parseNum(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0.0;
  }

  factory TeacherWageItem.fromSupabase(Map<String, dynamic> row) {
    final base = _parseNum(row['base_amount'] ?? row['baseAmount']);
    final allowances = _parseNum(row['allowances']);
    final deductions = _parseNum(row['deductions']);
    final rawNet = row['net_amount'] ?? row['netAmount'];
    final net = rawNet != null
        ? _parseNum(rawNet)
        : (base + allowances - deductions).clamp(0.0, double.infinity);

    return TeacherWageItem(
      id: (row['id'] ?? '').toString(),
      teacherName:
          (row['teacher_name'] ?? row['teacherName'] ?? 'Faculty Member')
              .toString(),
      teacherCode:
          (row['teacher_code'] ?? row['teacherCode'] ?? 'FAC').toString(),
      teacherId: (row['teacher_id'] ?? row['teacherId'] ?? '').toString(),
      departmentName:
          (row['department_name'] ?? row['departmentName'] ?? 'General')
              .toString(),
      month: (row['month'] ?? '').toString(),
      baseAmount: base,
      allowances: allowances,
      deductions: deductions,
      netAmount: net,
      status: (row['status'] ?? 'Pending').toString(),
      paymentMethod:
          (row['payment_method'] ?? row['paymentMethod'] ?? 'Bank Transfer')
              .toString(),
      disbursedAt: (row['disbursed_at'] ?? row['disbursedAt'])?.toString(),
      transactionId:
          (row['transaction_id'] ?? row['transactionId'])?.toString(),
    );
  }

  static double computeYtdDisbursed(
    List<TeacherWageItem> wages, {
    String? year,
  }) {
    final targetYear = year?.trim();
    return wages
        .where((w) =>
            w.isDisbursed &&
            (targetYear == null ||
                targetYear.isEmpty ||
                w.month.contains(targetYear)))
        .fold<double>(0.0, (sum, w) => sum + w.netAmount);
  }
}

class PayoutPreferencesData {
  final String channel; // bank | bkash | sslcommerz
  final String bankName;
  final String accountHolder;
  final String accountNumber;
  final String branchName;
  final String routingNumber;
  final String bkashNumber;
  final String bkashWalletType;
  final String sslPayoutId;
  final String sslLinkedCard;

  const PayoutPreferencesData({
    this.channel = 'bank',
    this.bankName = '',
    this.accountHolder = '',
    this.accountNumber = '',
    this.branchName = '',
    this.routingNumber = '',
    this.bkashNumber = '',
    this.bkashWalletType = 'Faculty Payroll Direct',
    this.sslPayoutId = '',
    this.sslLinkedCard = '',
  });

  factory PayoutPreferencesData.fromJson(
    Map<String, dynamic> json, {
    String? fallbackHolder,
  }) {
    final rawChannel = (json['channel'] ?? 'bank').toString().trim();
    final safeChannel =
        (rawChannel == 'bkash' || rawChannel == 'sslcommerz')
            ? rawChannel
            : 'bank';
    final holder = (json['accountHolder'] ?? fallbackHolder ?? '').toString();
    return PayoutPreferencesData(
      channel: safeChannel,
      bankName: (json['bankName'] ?? '').toString(),
      accountHolder: holder,
      accountNumber: (json['accountNumber'] ?? '').toString(),
      branchName: (json['branchName'] ?? '').toString(),
      routingNumber: (json['routingNumber'] ?? '').toString(),
      bkashNumber: (json['bkashNumber'] ?? '').toString(),
      bkashWalletType:
          (json['bkashWalletType'] ?? 'Faculty Payroll Direct').toString(),
      sslPayoutId: (json['sslPayoutId'] ?? '').toString(),
      sslLinkedCard: (json['sslLinkedCard'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'channel': channel,
        'bankName': bankName.trim(),
        'accountHolder': accountHolder.trim(),
        'accountNumber': accountNumber.trim(),
        'branchName': branchName.trim(),
        'routingNumber': routingNumber.trim(),
        'bkashNumber': bkashNumber.trim(),
        'bkashWalletType': bkashWalletType.trim(),
        'sslPayoutId': sslPayoutId.trim(),
        'sslLinkedCard': sslLinkedCard.trim(),
      };

  bool get isConfigured {
    switch (channel) {
      case 'bkash':
        return bkashNumber.trim().isNotEmpty;
      case 'sslcommerz':
        return sslPayoutId.trim().isNotEmpty;
      case 'bank':
      default:
        return bankName.trim().isNotEmpty && accountNumber.trim().isNotEmpty;
    }
  }

  String get summaryChannelLabel {
    if (!isConfigured) return 'Not Configured';
    switch (channel) {
      case 'bkash':
        return 'bKash Payroll';
      case 'sslcommerz':
        return 'SSLCommerz Direct';
      case 'bank':
      default:
        return 'Bank Transfer';
    }
  }

  String get summaryDetails {
    if (!isConfigured) return 'Configure payout account';
    switch (channel) {
      case 'bkash':
        return bkashNumber.trim();
      case 'sslcommerz':
        return sslLinkedCard.trim().isNotEmpty
            ? '${sslPayoutId.trim()} • ${sslLinkedCard.trim()}'
            : sslPayoutId.trim();
      case 'bank':
      default:
        return '${bankName.trim()} (${accountNumber.trim()})';
    }
  }

  PayoutPreferencesData copyWith({
    String? channel,
    String? bankName,
    String? accountHolder,
    String? accountNumber,
    String? branchName,
    String? routingNumber,
    String? bkashNumber,
    String? bkashWalletType,
    String? sslPayoutId,
    String? sslLinkedCard,
  }) {
    return PayoutPreferencesData(
      channel: channel ?? this.channel,
      bankName: bankName ?? this.bankName,
      accountHolder: accountHolder ?? this.accountHolder,
      accountNumber: accountNumber ?? this.accountNumber,
      branchName: branchName ?? this.branchName,
      routingNumber: routingNumber ?? this.routingNumber,
      bkashNumber: bkashNumber ?? this.bkashNumber,
      bkashWalletType: bkashWalletType ?? this.bkashWalletType,
      sslPayoutId: sslPayoutId ?? this.sslPayoutId,
      sslLinkedCard: sslLinkedCard ?? this.sslLinkedCard,
    );
  }
}

// -----------------------------------------------------------------------------
// M5.3 Admin Domain Models (Exam Terms, Promotion, Certificates, Settings)
// -----------------------------------------------------------------------------

class ExamTermItem {
  static const List<String> allowedExamTypes = [
    'half_yearly',
    'annual',
    'pre_test',
    'test',
    'midterm',
    'semester_final',
  ];

  final String id;
  final String? programId;
  final String programSlug;
  final String academicYear;
  final String name;
  final String examType;
  final double weightPercent;
  final bool isPublished;
  final bool isLocked;

  const ExamTermItem({
    required this.id,
    this.programId,
    required this.programSlug,
    required this.academicYear,
    required this.name,
    required this.examType,
    this.weightPercent = 100.0,
    this.isPublished = false,
    this.isLocked = false,
  });

  String get examTypeLabel {
    switch (examType) {
      case 'half_yearly':
        return 'Half-Yearly';
      case 'annual':
        return 'Annual';
      case 'pre_test':
        return 'Pre-Test';
      case 'test':
        return 'Test Exam';
      case 'midterm':
        return 'Midterm';
      case 'semester_final':
        return 'Semester Final';
      default:
        return examType;
    }
  }

  factory ExamTermItem.fromSupabase(Map<String, dynamic> row) {
    final rawWeight = row['weight_percent'];
    final parsedWeight = rawWeight is num
        ? rawWeight.toDouble()
        : double.tryParse(rawWeight?.toString() ?? '') ?? 100.0;
    final rawType = (row['exam_type'] ?? 'semester_final').toString();
    return ExamTermItem(
      id: (row['id'] ?? '').toString(),
      programId: row['program_id']?.toString(),
      programSlug: (row['program_slug'] ?? 'undergraduate').toString(),
      academicYear:
          (row['academic_year'] ?? DateTime.now().year.toString()).toString(),
      name: (row['name'] ?? 'Exam Term').toString(),
      examType: allowedExamTypes.contains(rawType) ? rawType : 'semester_final',
      weightPercent: parsedWeight.isFinite ? parsedWeight : 100.0,
      isPublished: row['is_published'] == true,
      isLocked: row['is_locked'] == true,
    );
  }

  ExamTermItem copyWith({
    String? id,
    String? programId,
    String? programSlug,
    String? academicYear,
    String? name,
    String? examType,
    double? weightPercent,
    bool? isPublished,
    bool? isLocked,
  }) {
    return ExamTermItem(
      id: id ?? this.id,
      programId: programId ?? this.programId,
      programSlug: programSlug ?? this.programSlug,
      academicYear: academicYear ?? this.academicYear,
      name: name ?? this.name,
      examType: examType ?? this.examType,
      weightPercent: weightPercent ?? this.weightPercent,
      isPublished: isPublished ?? this.isPublished,
      isLocked: isLocked ?? this.isLocked,
    );
  }
}

class PromotionRecordItem {
  static const Set<String> allowedStatuses = {
    'promoted',
    'retained',
    'graduated',
    'transferred',
  };

  final String id;
  final String studentProfileId;
  final String studentId;
  final String studentName;
  final String? departmentId;
  final String academicYear;
  final String fromTerm;
  final String toTerm;
  final int? fromRoll;
  final int? toRoll;
  final int? meritPosition;
  final double gpa;
  final double totalMarks;
  final String status;
  final String promotedBy;
  final String createdAt;

  const PromotionRecordItem({
    required this.id,
    required this.studentProfileId,
    required this.studentId,
    required this.studentName,
    this.departmentId,
    required this.academicYear,
    required this.fromTerm,
    required this.toTerm,
    this.fromRoll,
    this.toRoll,
    this.meritPosition,
    required this.gpa,
    required this.totalMarks,
    required this.status,
    required this.promotedBy,
    required this.createdAt,
  });

  static int? _parseOptInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.isFinite ? v.round() : null;
    return int.tryParse(v.toString());
  }

  static double _parseSafeDouble(dynamic v) {
    if (v == null) return 0.0;
    final parsed = v is num ? v.toDouble() : double.tryParse(v.toString()) ?? 0.0;
    return parsed.isFinite ? parsed : 0.0;
  }

  factory PromotionRecordItem.fromSupabase(Map<String, dynamic> row) {
    final rawStatus = (row['status'] ?? 'promoted').toString().toLowerCase();
    return PromotionRecordItem(
      id: (row['id'] ?? '').toString(),
      studentProfileId: (row['student_profile_id'] ?? '').toString(),
      studentId: (row['student_id'] ?? '').toString(),
      studentName: (row['student_name'] ?? 'Student').toString(),
      departmentId: row['department_id']?.toString(),
      academicYear: (row['academic_year'] ?? '').toString(),
      fromTerm: (row['from_term'] ?? '').toString(),
      toTerm: (row['to_term'] ?? '').toString(),
      fromRoll: _parseOptInt(row['from_roll']),
      toRoll: _parseOptInt(row['to_roll']),
      meritPosition: _parseOptInt(row['merit_position']),
      gpa: _parseSafeDouble(row['gpa']),
      totalMarks: _parseSafeDouble(row['total_marks']),
      status: allowedStatuses.contains(rawStatus) ? rawStatus : 'promoted',
      promotedBy: (row['promoted_by'] ?? 'Administration').toString(),
      createdAt: (row['created_at'] ?? '').toString(),
    );
  }
}

class IssuedCertificateItem {
  static const List<String> allowedTypes = [
    'tc',
    'testimonial',
    'bonafide',
    'character',
  ];

  static const Map<String, String> prefixMap = {
    'tc': 'TC',
    'testimonial': 'TST',
    'bonafide': 'BNF',
    'character': 'CHR',
  };

  final String id;
  final String certificateNo;
  final String? studentProfileId;
  final String studentId;
  final String studentName;
  final String type;
  final String issueDate;
  final String? remarks;
  final String issuedBy;
  final Map<String, dynamic> metadata;
  final String createdAt;

  const IssuedCertificateItem({
    required this.id,
    required this.certificateNo,
    this.studentProfileId,
    required this.studentId,
    required this.studentName,
    required this.type,
    required this.issueDate,
    this.remarks,
    required this.issuedBy,
    this.metadata = const {},
    required this.createdAt,
  });

  String get typeLabel {
    switch (type) {
      case 'tc':
        return 'Transfer Certificate (TC)';
      case 'testimonial':
        return 'Testimonial';
      case 'bonafide':
        return 'Bonafide Certificate';
      case 'character':
        return 'Character Certificate';
      default:
        return type.toUpperCase();
    }
  }

  String get typeLabelBn {
    switch (type) {
      case 'tc':
        return 'ছাড়পত্র (Transfer Certificate)';
      case 'testimonial':
        return 'প্রশংসাপত্র (Testimonial)';
      case 'bonafide':
        return 'অধ্যয়ন সনদ (Bonafide Certificate)';
      case 'character':
        return 'চারিত্রিক সনদ (Character Certificate)';
      default:
        return type.toUpperCase();
    }
  }

  factory IssuedCertificateItem.fromSupabase(Map<String, dynamic> row) {
    final rawType = (row['type'] ?? 'bonafide').toString().toLowerCase();
    final safeType = allowedTypes.contains(rawType) ? rawType : 'bonafide';
    final rawMeta = row['metadata'];
    return IssuedCertificateItem(
      id: (row['id'] ?? '').toString(),
      certificateNo: (row['certificate_no'] ?? '').toString(),
      studentProfileId: row['student_profile_id']?.toString(),
      studentId: (row['student_id'] ?? '').toString(),
      studentName: (row['student_name'] ?? 'Student').toString(),
      type: safeType,
      issueDate: (row['issue_date'] ?? '').toString(),
      remarks: row['remarks']?.toString(),
      issuedBy: (row['issued_by'] ?? 'Institution Administration').toString(),
      metadata: rawMeta is Map
          ? Map<String, dynamic>.from(rawMeta)
          : const <String, dynamic>{},
      createdAt: (row['created_at'] ?? '').toString(),
    );
  }
}

class GatewayStatusInfo {
  final bool bkashConfigured;
  final String bkashMode;
  final String? bkashMaskedKey;
  final bool sslConfigured;
  final String sslMode;
  final String? sslMaskedStoreId;
  final bool sandboxAllowed;
  final bool isLiveMode;

  const GatewayStatusInfo({
    required this.bkashConfigured,
    required this.bkashMode,
    this.bkashMaskedKey,
    required this.sslConfigured,
    required this.sslMode,
    this.sslMaskedStoreId,
    required this.sandboxAllowed,
    required this.isLiveMode,
  });

  factory GatewayStatusInfo.fromJson(Map<String, dynamic> json) {
    final bkash = json['bkash'] is Map
        ? Map<String, dynamic>.from(json['bkash'] as Map)
        : const <String, dynamic>{};
    final ssl = json['sslcommerz'] is Map
        ? Map<String, dynamic>.from(json['sslcommerz'] as Map)
        : const <String, dynamic>{};
    return GatewayStatusInfo(
      bkashConfigured: bkash['configured'] == true,
      bkashMode: (bkash['mode'] ?? 'unconfigured').toString(),
      bkashMaskedKey: bkash['maskedKey']?.toString(),
      sslConfigured: ssl['configured'] == true,
      sslMode: (ssl['mode'] ?? 'unconfigured').toString(),
      sslMaskedStoreId: ssl['maskedStoreId']?.toString(),
      sandboxAllowed: json['sandboxAllowed'] == true,
      isLiveMode: json['isLiveMode'] == true,
    );
  }
}
