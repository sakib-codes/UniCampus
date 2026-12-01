import '../services/supabase_service.dart';
import 'academic_programs.dart';
import 'advising_engine.dart';
import 'user_role.dart';

export 'academic_programs.dart';
export 'advising_engine.dart';
export 'grading_engine.dart';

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

String _dayNameFromIndex(int dayOfWeek) {
  switch (dayOfWeek) {
    case 0:
      return 'Sunday';
    case 1:
      return 'Monday';
    case 2:
      return 'Tuesday';
    case 3:
      return 'Wednesday';
    case 4:
      return 'Thursday';
    case 5:
      return 'Friday';
    case 6:
      return 'Saturday';
    default:
      return 'Thursday';
  }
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
    this.isLab = false,
    this.batch = 'CSE-42',
    this.meetingUrl,
    this.section = 'Section A',
    this.dayOfWeek = 4,
  });

  factory RoutineSlot.fromSupabase(Map<String, dynamic> row) {
    final dayIdx = row['day_of_week'] is int
        ? row['day_of_week'] as int
        : int.tryParse(row['day_of_week']?.toString() ?? '') ?? 0;
    final title =
        (row['subject_title'] ?? row['course_title'] ?? 'Scheduled Course')
            .toString();
    final sec = (row['section'] ?? 'Section A').toString();
    final rawMeeting = row['meeting_url']?.toString().trim();

    return RoutineSlot(
      id: (row['id'] ?? '').toString(),
      day: _dayNameFromIndex(dayIdx),
      dayOfWeek: dayIdx,
      startTime: (row['start_time'] ?? '09:00 AM').toString(),
      endTime: (row['end_time'] ?? '10:30 AM').toString(),
      courseCode:
          (row['subject_code'] ?? row['course_code'] ?? 'COURSE').toString(),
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

  factory PeerStudent.fromSupabase(UserProfile profile) {
    final status = (profile.availabilityStatus ?? '').toLowerCase();
    return PeerStudent(
      id: profile.id,
      name: profile.name,
      roll: profile.studentId ?? profile.campusId,
      department: profile.departmentCode ?? profile.department,
      batch: profile.semesterName ?? profile.batch ?? 'Enrolled',
      avatar: profile.avatarUrl,
      isOnline: status == 'online' || status == 'available',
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
    this.isGroup = false,
    this.peerId,
    this.threadId,
    this.isMuted = false,
  });
}

class MockData {
  static const List<NoticeItem> notices = [
    NoticeItem(
      id: 'not_01',
      title: 'Fall 2026 Semester Final Examination Schedule Published',
      category: 'Exam',
      date: 'Today, 10:30 AM',
      author: 'Office of the Controller of Examinations',
      authorRole: 'Registrar',
      isPinned: true,
      isUrgent: true,
      content:
          'All students of BSc in CSE, BBA, and English are hereby notified that the Semester Final Examinations for Fall 2026 will commence on December 10, 2026. Admit cards must be collected from the department office by December 05 after clearing all dues.',
      attachmentName: 'Final_Exam_Routine_Fall2026.pdf',
      attachmentSize: '2.4 MB',
    ),
    NoticeItem(
      id: 'not_02',
      title: 'CSE-3101 Distributed Systems Lab 04 Assignment Due Date Extended',
      category: 'Academic',
      date: 'Yesterday, 4:15 PM',
      author: 'Dr. Rafiqul Islam',
      authorRole: 'Head of CSE',
      isPinned: true,
      isUrgent: false,
      content:
          'In response to student requests regarding network latency in the cloud testing sandbox, the submission deadline for Lab 04 (Raft Consensus Protocol implementation) has been extended to Friday, 11:59 PM.',
      attachmentName: 'Lab04_Submission_Guidelines.pdf',
      attachmentSize: '480 KB',
    ),
    NoticeItem(
      id: 'not_03',
      title: 'Annual Inter-University Tech Fest 2026 Registration Open',
      category: 'Events',
      date: 'Nov 18, 2026',
      author: 'DCC Computer Club (DCCC)',
      authorRole: 'Club Moderator',
      isPinned: false,
      isUrgent: false,
      content:
          'Registration is now open for HackDHAKA 2026, algorithmic programming contest, and robotic soccer showcase. Exciting prizes totaling 500,000 BDT await winning teams.',
    ),
    NoticeItem(
      id: 'not_04',
      title: 'Tuition Fee Payment Deadline for Semester 6',
      category: 'Finance',
      date: 'Nov 15, 2026',
      author: 'Accounts & Finance Division',
      authorRole: 'Accounts Officer',
      isPinned: false,
      isUrgent: false,
      content:
          'Please ensure tuition fee clearance through Nagad/bKash digital gateway or bank transfer to avoid late surcharges.',
    ),
  ];

  static const List<RoutineSlot> todayRoutine = [
    RoutineSlot(
      id: 'slot_01',
      day: 'Thursday',
      startTime: '09:00 AM',
      endTime: '10:30 AM',
      courseCode: 'CSE-3101',
      courseTitle: 'Distributed Systems',
      room: 'Room 502 (Academic Bldg 1)',
      teacher: 'Dr. Rafiqul Islam',
      isLab: false,
    ),
    RoutineSlot(
      id: 'slot_02',
      day: 'Thursday',
      startTime: '10:45 AM',
      endTime: '12:15 PM',
      courseCode: 'CSE-3103',
      courseTitle: 'Compiler Design & Automata',
      room: 'Room 604 (Main Annex)',
      teacher: 'Prof. Nusrat Jahan',
      isLab: false,
    ),
    RoutineSlot(
      id: 'slot_03',
      day: 'Thursday',
      startTime: '01:30 PM',
      endTime: '04:30 PM',
      courseCode: 'CSE-3102',
      courseTitle: 'Distributed Systems Lab',
      room: 'Software Lab 3 (4th Floor)',
      teacher: 'Engr. Tanvir Ahmed & Lab Team',
      isLab: true,
    ),
  ];

  static const List<SemesterRecord> academicHistory = [
    SemesterRecord(
      semester: 'Semester 5 (Current)',
      gpa: 3.88,
      credits: 19.5,
      courses: [
        CourseProgress(code: 'CSE-3101', title: 'Distributed Systems', credits: 3.0, grade: 'A+', point: 4.0),
        CourseProgress(code: 'CSE-3102', title: 'Distributed Systems Lab', credits: 1.5, grade: 'A+', point: 4.0),
        CourseProgress(code: 'CSE-3103', title: 'Compiler Design', credits: 3.0, grade: 'A', point: 3.75),
        CourseProgress(code: 'CSE-3104', title: 'Compiler Design Lab', credits: 1.5, grade: 'A+', point: 4.0),
        CourseProgress(code: 'CSE-3105', title: 'Computer Networks', credits: 3.0, grade: 'A', point: 3.75),
        CourseProgress(code: 'MATH-301', title: 'Numerical Methods', credits: 3.0, grade: 'A+', point: 4.0),
      ],
    ),
    SemesterRecord(
      semester: 'Semester 4',
      gpa: 3.82,
      credits: 21.0,
      courses: [
        CourseProgress(code: 'CSE-2201', title: 'Database Management Systems', credits: 3.0, grade: 'A+', point: 4.0),
        CourseProgress(code: 'CSE-2202', title: 'DBMS Lab', credits: 1.5, grade: 'A+', point: 4.0),
        CourseProgress(code: 'CSE-2203', title: 'Operating Systems', credits: 3.0, grade: 'A', point: 3.75),
        CourseProgress(code: 'CSE-2204', title: 'Operating Systems Lab', credits: 1.5, grade: 'A+', point: 4.0),
      ],
    ),
  ];

  static const List<CourseMaterial> materials = [
    CourseMaterial(
      id: 'mat_01',
      title: 'Lecture 08: Raft Consensus & Byzantine Fault Tolerance',
      courseCode: 'CSE-3101',
      courseTitle: 'Distributed Systems',
      fileType: 'PDF',
      fileSize: '4.2 MB',
      uploadedBy: 'Dr. Rafiqul Islam',
      uploadDate: 'Nov 19, 2026',
    ),
    CourseMaterial(
      id: 'mat_02',
      title: 'LR(1) Parser Tables and Shift-Reduce Conflicts Guide',
      courseCode: 'CSE-3103',
      courseTitle: 'Compiler Design',
      fileType: 'SLIDES',
      fileSize: '7.8 MB',
      uploadedBy: 'Prof. Nusrat Jahan',
      uploadDate: 'Nov 17, 2026',
    ),
    CourseMaterial(
      id: 'mat_03',
      title: 'TCP Congestion Control & Sliding Window Animations',
      courseCode: 'CSE-3105',
      courseTitle: 'Computer Networks',
      fileType: 'ZIP',
      fileSize: '15.4 MB',
      uploadedBy: 'Asst. Prof. Kamrul Hasan',
      uploadDate: 'Nov 14, 2026',
    ),
  ];

  static const List<PeerStudent> peers = [
    PeerStudent(
      id: 'std_01',
      name: 'Sadia Afrin',
      roll: '2023-1-60-015',
      department: 'CSE',
      batch: 'Batch 2023',
      avatar: 'https://images.unsplash.com/photo-1494790108377-be9c29b29330?w=150',
      isOnline: true,
      note: 'Studying for Compiler Midterm 📚',
    ),
    PeerStudent(
      id: 'std_02',
      name: 'Naimur Rahman',
      roll: '2023-1-60-022',
      department: 'CSE',
      batch: 'Batch 2023',
      avatar: 'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?w=150',
      isOnline: true,
      note: 'Lab 4 Raft tests passing! 🚀',
    ),
    PeerStudent(
      id: 'std_03',
      name: 'Anika Tabassum',
      roll: '2023-1-60-038',
      department: 'CSE',
      batch: 'Batch 2023',
      avatar: 'https://images.unsplash.com/photo-1438761681033-6461ffad8d80?w=150',
      isOnline: false,
      note: 'In Library',
    ),
  ];

  static const List<FacultyMember> faculty = [
    FacultyMember(
      id: 'fac_01',
      name: 'Dr. Rafiqul Islam',
      designation: 'Associate Professor & Head',
      department: 'Computer Science & Engineering',
      email: 'rafiqul.cse@citycollege.edu.bd',
      phone: '+880 1711-234567',
      room: 'Room 501, Academic Bldg 1',
      status: 'In Office',
      avatar: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=150',
      courses: ['CSE-3101 Distributed Systems', 'CSE-4200 Thesis Supervision'],
      officeHours: 'Sun, Tue, Thu: 2:00 PM - 4:00 PM',
    ),
    FacultyMember(
      id: 'fac_02',
      name: 'Prof. Nusrat Jahan',
      designation: 'Professor',
      department: 'Computer Science & Engineering',
      email: 'nusrat.jahan@citycollege.edu.bd',
      phone: '+880 1819-876543',
      room: 'Room 504, Academic Bldg 1',
      status: 'In Class',
      avatar: 'https://images.unsplash.com/photo-1573496359142-b8d87734a5a2?w=150',
      courses: ['CSE-3103 Compiler Design', 'CSE-2101 Formal Languages'],
      officeHours: 'Mon, Wed: 11:30 AM - 1:30 PM',
    ),
    FacultyMember(
      id: 'fac_03',
      name: 'Kamrul Hasan',
      designation: 'Assistant Professor',
      department: 'Computer Science & Engineering',
      email: 'kamrul.hasan@citycollege.edu.bd',
      phone: '+880 1912-345678',
      room: 'Room 408, Academic Bldg 1',
      status: 'Available',
      avatar: 'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?w=150',
      courses: ['CSE-3105 Computer Networks', 'CSE-3106 Networks Lab'],
      officeHours: 'Everyday: 3:00 PM - 4:30 PM',
    ),
  ];

  static const List<Conversation> conversations = [
    Conversation(
      id: 'conv_01',
      peerName: 'CSE-42 Study Circle',
      peerRole: 'Group • 38 Members',
      avatar: 'https://images.unsplash.com/photo-1522071820081-009f0129c71c?w=150',
      lastMessage: 'Sadia: Shared the revised compiler notes from lecture 9!',
      timestamp: '11:42 AM',
      unreadCount: 3,
      isOnline: true,
      isGroup: true,
    ),
    Conversation(
      id: 'conv_02',
      peerName: 'Dr. Rafiqul Islam',
      peerRole: 'Head of CSE',
      avatar: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=150',
      lastMessage: 'Your thesis proposal looks solid. Let us review the draft tomorrow.',
      timestamp: 'Yesterday',
      unreadCount: 0,
      isOnline: true,
    ),
    Conversation(
      id: 'conv_03',
      peerName: 'Naimur Rahman',
      peerRole: 'Batchmate • CSE',
      avatar: 'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?w=150',
      lastMessage: 'Are we heading to Software Lab 3 early?',
      timestamp: 'Tuesday',
      unreadCount: 0,
      isOnline: false,
    ),
  ];

  static const List<ChatMessage> chatMessages = [
    ChatMessage(
      id: 'msg_01',
      senderId: 'fac_01',
      text: 'Good morning Tanvir. Have you reviewed the distributed consensus paper I sent?',
      timestamp: '10:15 AM',
      isMe: false,
      status: 'seen',
    ),
    ChatMessage(
      id: 'msg_02',
      senderId: 'me',
      text: 'Yes Sir! The Raft state machine replication section was very clear. I implemented the leader election logic in Lab 4.',
      timestamp: '10:18 AM',
      isMe: true,
      status: 'seen',
      reaction: '👍',
    ),
    ChatMessage(
      id: 'msg_03',
      senderId: 'fac_01',
      text: 'Excellent. Make sure you handle heartbeat timeout randomized intervals properly to avoid split votes.',
      timestamp: '10:22 AM',
      isMe: false,
      status: 'seen',
    ),
    ChatMessage(
      id: 'msg_04',
      senderId: 'me',
      text: 'Understood Sir, configured between 150ms and 300ms. Will demonstrate in lab today.',
      timestamp: '10:24 AM',
      isMe: true,
      status: 'delivered',
    ),
  ];

  // ---------------------------------------------------------------------------
  // M5.1 Demo Fixtures (Invoices, Advising, Assignments, ID Cards, Guardian)
  // ---------------------------------------------------------------------------

  static const List<StudentInvoiceItem> studentInvoices = [
    StudentInvoiceItem(
      id: 'inv-fall-2026-01',
      invoiceNo: 'INV-2026-6042',
      studentProfileId: 'usr_std_001',
      studentId: '2023-1-60-042',
      studentName: 'Tanvir Hossain',
      departmentName: 'Computer Science & Engineering',
      semesterName: '6th Semester',
      termLabel: 'Fall 2026 Tuition & Lab',
      invoiceType: 'tuition',
      billingModel: 'fixed_term',
      billingPeriod: 'Fall 2026',
      enrolledCredits: 15.0,
      perCreditRate: 4500,
      baseTermFee: 32000,
      dueDate: '2026-12-05',
      lineItems: [
        FeeLineItem(
          id: 'li-tuition',
          label: 'Semester Tuition Fee (15.0 Cr)',
          category: 'tuition',
          amount: 24500,
        ),
        FeeLineItem(
          id: 'li-lab',
          label: 'CSE Computing & Cloud Lab Fee',
          category: 'lab',
          amount: 4500,
        ),
        FeeLineItem(
          id: 'li-exam',
          label: 'Midterm & Final Examination Fee',
          category: 'exam',
          amount: 3000,
        ),
      ],
      totalAmount: 32000,
      paidAmount: 0,
      dueAmount: 32000,
      status: 'Pending',
    ),
    StudentInvoiceItem(
      id: 'inv-sum-2026-02',
      invoiceNo: 'INV-2026-5018',
      studentProfileId: 'usr_std_001',
      studentId: '2023-1-60-042',
      studentName: 'Tanvir Hossain',
      departmentName: 'Computer Science & Engineering',
      semesterName: '5th Semester',
      termLabel: 'Summer 2026 Tuition',
      invoiceType: 'tuition',
      billingModel: 'fixed_term',
      billingPeriod: 'Summer 2026',
      enrolledCredits: 19.5,
      perCreditRate: 4500,
      baseTermFee: 38500,
      dueDate: '2026-08-15',
      lineItems: [
        FeeLineItem(
          id: 'li-sum-tuition',
          label: 'Semester Tuition Fee',
          category: 'tuition',
          amount: 34000,
        ),
        FeeLineItem(
          id: 'li-sum-lib',
          label: 'Library & Student Activity Fee',
          category: 'general',
          amount: 4500,
        ),
      ],
      totalAmount: 38500,
      paidAmount: 38500,
      dueAmount: 0,
      status: 'Paid',
      receiptNumber: 'RCPT-2026-8841',
      transactionId: 'BKASH-TXN-99412',
      lastPaidAt: '2026-08-10T14:22:00Z',
    ),
  ];

  static const List<StudentPaymentRecord> studentPayments = [
    StudentPaymentRecord(
      id: 'pay-sum-2026-01',
      transactionId: 'BKASH-TXN-99412',
      receiptNumber: 'RCPT-2026-8841',
      invoiceId: 'inv-sum-2026-02',
      studentId: '2023-1-60-042',
      userName: 'Tanvir Hossain',
      departmentName: 'Computer Science & Engineering',
      semesterName: '5th Semester',
      type: 'student_fee',
      amount: 38500,
      paymentMethod: 'bKash',
      status: 'Paid',
      createdAt: '2026-08-10T14:22:00Z',
    ),
  ];

  static const List<AdvisingCourse> advisingOfferings = [
    AdvisingCourse(
      code: 'CSE-4101',
      title: 'Artificial Intelligence & Machine Learning',
      credits: 3.0,
      type: 'Theory',
      category: 'Core Requirement',
      department: 'Computer Science & Engineering',
      creditMode: 'closed',
      isLocked: true,
      prerequisites: ['CSE-3101'],
      prereqMet: true,
      prereqGrade: 'A+',
      description:
          'Search algorithms, reinforcement learning, probabilistic reasoning, and deep neural network architectures.',
      sections: [
        CourseSection(
          id: 'cse-4101-sec-a',
          sectionName: 'Section A',
          instructor: 'Dr. Asif Rahman',
          days: ['Monday', 'Wednesday'],
          timeSlot: '10:00 AM - 11:30 AM',
          startMinutes: 600,
          endMinutes: 690,
          room: 'Room 402-A',
          totalSeats: 45,
          enrolledSeats: 38,
        ),
        CourseSection(
          id: 'cse-4101-sec-b',
          sectionName: 'Section B',
          instructor: 'Prof. Mahmudul Hasan',
          days: ['Tuesday', 'Thursday'],
          timeSlot: '01:00 PM - 02:30 PM',
          startMinutes: 780,
          endMinutes: 870,
          room: 'Room 501',
          totalSeats: 45,
          enrolledSeats: 29,
        ),
      ],
    ),
    AdvisingCourse(
      code: 'CSE-4102',
      title: 'Machine Learning Sessional Lab',
      credits: 1.5,
      type: 'Lab',
      category: 'Core Requirement',
      department: 'Computer Science & Engineering',
      creditMode: 'closed',
      isLocked: true,
      prerequisites: ['CSE-3102'],
      prereqMet: true,
      prereqGrade: 'A+',
      description:
          'Hands-on PyTorch modeling, dataset pipelines, hyperparameter tuning, and model deployment on GPU clusters.',
      sections: [
        CourseSection(
          id: 'cse-4102-sec-a',
          sectionName: 'Section A',
          instructor: 'Dr. Asif Rahman',
          days: ['Sunday'],
          timeSlot: '02:30 PM - 05:30 PM',
          startMinutes: 870,
          endMinutes: 1050,
          room: 'Software Lab 3',
          totalSeats: 35,
          enrolledSeats: 32,
        ),
        CourseSection(
          id: 'cse-4102-sec-b',
          sectionName: 'Section B',
          instructor: 'Farhan Tanvir',
          days: ['Tuesday'],
          timeSlot: '08:30 AM - 11:30 AM',
          startMinutes: 510,
          endMinutes: 690,
          room: 'Software Lab 2',
          totalSeats: 35,
          enrolledSeats: 20,
        ),
      ],
    ),
    AdvisingCourse(
      code: 'CSE-4109',
      title: 'Distributed Systems & Cloud Computing',
      credits: 3.0,
      type: 'Theory',
      category: 'Core Requirement',
      department: 'Computer Science & Engineering',
      creditMode: 'closed',
      isLocked: true,
      prerequisites: ['CSE-3103'],
      prereqMet: true,
      prereqGrade: 'A',
      description:
          'Consensus protocols (Raft, Paxos), CAP theorem, distributed file systems, map-reduce architectures, and microservices.',
      sections: [
        CourseSection(
          id: 'cse-4109-sec-a',
          sectionName: 'Section A',
          instructor: 'Dr. Tariqul Islam',
          days: ['Monday', 'Wednesday'],
          timeSlot: '01:00 PM - 02:30 PM',
          startMinutes: 780,
          endMinutes: 870,
          room: 'Room 304',
          totalSeats: 50,
          enrolledSeats: 44,
        ),
        CourseSection(
          id: 'cse-4109-sec-b',
          sectionName: 'Section B',
          instructor: 'Dr. Tariqul Islam',
          days: ['Tuesday', 'Thursday'],
          timeSlot: '11:30 AM - 01:00 PM',
          startMinutes: 690,
          endMinutes: 780,
          room: 'Room 304',
          totalSeats: 50,
          enrolledSeats: 31,
        ),
      ],
    ),
    AdvisingCourse(
      code: 'CSE-4111',
      title: 'Computer & Network Security',
      credits: 3.0,
      type: 'Theory',
      category: 'Major Elective',
      department: 'Computer Science & Engineering',
      creditMode: 'open',
      isLocked: false,
      prerequisites: ['CSE-3105'],
      prereqMet: true,
      prereqGrade: 'A',
      description:
          'Symmetric and asymmetric cryptography, PKI, TLS/SSL protocols, network vulnerability audits, and penetration testing.',
      sections: [
        CourseSection(
          id: 'cse-4111-sec-a',
          sectionName: 'Section A',
          instructor: 'Engr. Tanvir Ahmed',
          days: ['Monday', 'Wednesday'],
          timeSlot: '11:30 AM - 01:00 PM',
          startMinutes: 690,
          endMinutes: 780,
          room: 'Room 408',
          totalSeats: 40,
          enrolledSeats: 35,
        ),
        CourseSection(
          id: 'cse-4111-sec-b',
          sectionName: 'Section B',
          instructor: 'Engr. Tanvir Ahmed',
          days: ['Tuesday', 'Thursday'],
          timeSlot: '02:30 PM - 04:00 PM',
          startMinutes: 870,
          endMinutes: 960,
          room: 'Room 408',
          totalSeats: 40,
          enrolledSeats: 18,
        ),
      ],
    ),
    AdvisingCourse(
      code: 'CSE-4215',
      title: 'Cloud Native DevOps & Container Orchestration',
      credits: 3.0,
      type: 'Theory',
      category: 'Major Elective',
      department: 'Computer Science & Engineering',
      creditMode: 'open',
      isLocked: false,
      prerequisites: ['CSE-3101'],
      prereqMet: true,
      prereqGrade: 'A+',
      description:
          'CI/CD pipeline automation, Docker containerization, Kubernetes cluster management, and site reliability engineering.',
      sections: [
        CourseSection(
          id: 'cse-4215-sec-a',
          sectionName: 'Section A',
          instructor: 'Farhan Tanvir',
          days: ['Tuesday', 'Thursday'],
          timeSlot: '10:00 AM - 11:30 AM',
          startMinutes: 600,
          endMinutes: 690,
          room: 'Room 502',
          totalSeats: 45,
          enrolledSeats: 41,
        ),
      ],
    ),
    AdvisingCourse(
      code: 'CSE-4221',
      title: 'Natural Language Processing',
      credits: 3.0,
      type: 'Theory',
      category: 'Major Elective',
      department: 'Computer Science & Engineering',
      creditMode: 'open',
      isLocked: false,
      prerequisites: ['CSE-4101'],
      prereqMet: false,
      missingPrerequisites: ['CSE-4101'],
      description:
          'Tokenization, language models, transformer architectures, attention mechanisms, fine-tuning LLMs, and semantic search.',
      sections: [
        CourseSection(
          id: 'cse-4221-sec-a',
          sectionName: 'Section A',
          instructor: 'Dr. Asif Rahman',
          days: ['Wednesday'],
          timeSlot: '02:30 PM - 05:30 PM',
          startMinutes: 870,
          endMinutes: 1050,
          room: 'Room 405',
          totalSeats: 35,
          enrolledSeats: 12,
        ),
      ],
    ),
    AdvisingCourse(
      code: 'ACT-2101',
      title: 'Engineering Economics & Financial Accounting',
      credits: 3.0,
      type: 'Theory',
      category: 'Open Elective',
      department: 'Business Administration',
      creditMode: 'open',
      isLocked: false,
      prerequisites: [],
      prereqMet: true,
      description:
          'Cost-benefit analysis, depreciation methods, capital investment evaluation, cash flow accounting, and project financing.',
      sections: [
        CourseSection(
          id: 'act-2101-sec-a',
          sectionName: 'Section A',
          instructor: 'Nazia Rahman, MBA',
          days: ['Sunday', 'Tuesday'],
          timeSlot: '11:30 AM - 01:00 PM',
          startMinutes: 690,
          endMinutes: 780,
          room: 'BBA Hall 201',
          totalSeats: 60,
          enrolledSeats: 52,
        ),
      ],
    ),
  ];

  static const List<SelectedRegistrationItem> initialAdvisingSelection = [
    SelectedRegistrationItem(
      courseCode: 'CSE-4101',
      sectionId: 'cse-4101-sec-a',
      addedAt: '2026-11-20T09:00:00Z',
    ),
    SelectedRegistrationItem(
      courseCode: 'CSE-4102',
      sectionId: 'cse-4102-sec-a',
      addedAt: '2026-11-20T09:05:00Z',
    ),
    SelectedRegistrationItem(
      courseCode: 'CSE-4109',
      sectionId: 'cse-4109-sec-a',
      addedAt: '2026-11-20T09:10:00Z',
    ),
    SelectedRegistrationItem(
      courseCode: 'CSE-4111',
      sectionId: 'cse-4111-sec-a',
      addedAt: '2026-11-20T09:15:00Z',
    ),
  ];

  static const AdvisingSubmission advisingSubmissionDemo = AdvisingSubmission(
    id: 'adv-demo-01',
    studentProfileId: 'usr_std_001',
    studentId: '2023-1-60-042',
    studentName: 'Tanvir Hossain',
    departmentCode: 'CSE',
    semesterName: '6th Semester',
    cgpa: 3.84,
    maxCredits: 24.0,
    items: initialAdvisingSelection,
    status: 'draft',
  );

  static const List<CourseAssignment> assignments = [
    CourseAssignment(
      id: 'asg-cse3101-1',
      courseCode: 'CSE-3101',
      courseTitle: 'Distributed Systems',
      title: 'Dynamic Programming & Raft State Machine Problem Set',
      description:
          'Solve the 5 algorithmic optimization and Raft leader election trace problems with Big-O complexity proofs.',
      type: 'Assignment',
      dueDate: '2026-11-28',
      maxMarks: 20,
      instructorName: 'Dr. Rafiqul Islam',
      attachmentName: 'CSE3101_ProblemSet_03.pdf',
      createdAt: '2026-11-15T09:00:00Z',
    ),
    CourseAssignment(
      id: 'asg-cse3102-1',
      courseCode: 'CSE-3102',
      courseTitle: 'Distributed Systems Lab',
      title: 'Lab Report 05: Dijkstra vs A* Pathfinding Benchmark',
      description:
          'Implement both Dijkstra and A* search on a 500x500 grid graph, benchmark execution time, and attach plots + source repository link.',
      type: 'Lab Report',
      dueDate: '2026-11-25',
      maxMarks: 15,
      instructorName: 'Dr. Rafiqul Islam',
      attachmentName: 'Lab05_Rubric.pdf',
      createdAt: '2026-11-12T14:00:00Z',
    ),
    CourseAssignment(
      id: 'asg-cse3205-1',
      courseCode: 'CSE-3205',
      courseTitle: 'Software Engineering',
      title: 'SRS Document & Domain Architecture Diagram',
      description:
          'Submit your IEEE-830 compliant Software Requirements Specification including use-case, sequence, and ER diagrams.',
      type: 'Project Milestone',
      dueDate: '2026-11-18',
      maxMarks: 25,
      instructorName: 'Farhan Tanvir',
      attachmentName: 'SRS_Template_v2.docx',
      createdAt: '2026-11-02T10:30:00Z',
    ),
  ];

  static const List<AssignmentSubmission> assignmentSubmissions = [
    AssignmentSubmission(
      id: 'sub-demo-1',
      assignmentId: 'asg-cse3205-1',
      studentId: '2023-1-60-042',
      studentName: 'Tanvir Hossain',
      fileName: 'Tanvir_Hossain_SRS_Final.pdf',
      submissionLink: 'https://github.com/unicampus-demo/srs-architecture',
      notes: 'Included full ERD and sequence diagrams in Section 4.',
      submittedAt: '2026-11-17T18:40:00Z',
      status: 'Graded',
      marks: 23,
      feedback: 'Excellent architecture diagrams and clear non-functional requirements.',
      gradedAt: '2026-11-19T11:20:00Z',
    ),
  ];

  static const List<IdCardRequestItem> idCardRequests = [
    IdCardRequestItem(
      id: 'IDC-2026-1042',
      userId: 'usr_std_001',
      academicId: '2023-1-60-042',
      fullName: 'Tanvir Hossain',
      role: 'student',
      departmentCode: 'CSE',
      departmentName: 'Computer Science & Engineering',
      section: 'Section A',
      semesterName: '6th Semester',
      phone: '+880 1711-004201',
      emergencyPhone: '+880 1711-223344',
      bloodGroup: 'O+',
      validThrough: 'Dec 2027',
      requestType: 'initial',
      reason: 'First-Time Issuance',
      feeAmount: 0,
      paymentStatus: 'free',
      status: 'ready_for_pickup',
      handledBy: 'Registrar Office',
      createdAt: '2026-11-10T10:00:00Z',
      updatedAt: '2026-11-16T15:30:00Z',
    ),
  ];

  static const List<GuardianChildInfo> guardianDemoChildren = [
    GuardianChildInfo(
      id: 'usr_std_001',
      fullName: 'Tanvir Hossain',
      studentId: '2023-1-60-042',
      departmentName: 'Computer Science & Engineering',
      departmentCode: 'CSE',
      semesterName: '6th Semester',
      sectionName: 'Section A',
      cgpa: 3.84,
      academicHold: false,
      financialHold: false,
    ),
    GuardianChildInfo(
      id: 'usr_std_002',
      fullName: 'Sadia Afrin Hossain',
      studentId: '2025-1-20-018',
      departmentName: 'Business Administration',
      departmentCode: 'BBA',
      semesterName: '2nd Semester',
      sectionName: 'Section B',
      cgpa: 3.62,
      academicHold: false,
      financialHold: false,
    ),
  ];

  static const Map<String, GuardianAttendanceInfo>
      guardianDemoAttendanceByChild = {
    'usr_std_001': GuardianAttendanceInfo(
      total: 42,
      present: 39,
      late: 1,
      absent: 2,
      rate: 95,
    ),
    'usr_std_002': GuardianAttendanceInfo(
      total: 36,
      present: 30,
      late: 2,
      absent: 4,
      rate: 89,
    ),
  };

  static const Map<String, List<GuardianPublishedGradeInfo>>
      guardianDemoGradesByChild = {
    'usr_std_001': [
      GuardianPublishedGradeInfo(
        id: 'grd-pub-1',
        courseCode: 'CSE-3101',
        courseTitle: 'Distributed Systems',
        totalMarks: 88,
        letterGrade: 'A+',
        gpa: 4.0,
        semesterName: '5th Semester',
        termName: 'Fall 2026 Final',
      ),
      GuardianPublishedGradeInfo(
        id: 'grd-pub-2',
        courseCode: 'CSE-3103',
        courseTitle: 'Compiler Design',
        totalMarks: 81,
        letterGrade: 'A',
        gpa: 3.75,
        semesterName: '5th Semester',
        termName: 'Fall 2026 Final',
      ),
    ],
    'usr_std_002': [
      GuardianPublishedGradeInfo(
        id: 'grd-pub-3',
        courseCode: 'BBA-1201',
        courseTitle: 'Principles of Accounting',
        totalMarks: 78,
        letterGrade: 'A',
        gpa: 3.75,
        semesterName: '1st Semester',
        termName: 'Summer 2026 Final',
      ),
    ],
  };

  static const Map<String, GuardianFeeInfo> guardianDemoFeesByChild = {
    'usr_std_001': GuardianFeeInfo(
      totalDue: 32000,
      pendingCount: 1,
      overdueCount: 0,
      invoices: [
        StudentInvoiceItem(
          id: 'inv-fall-2026-01',
          invoiceNo: 'INV-2026-6042',
          studentProfileId: 'usr_std_001',
          studentId: '2023-1-60-042',
          studentName: 'Tanvir Hossain',
          departmentName: 'Computer Science & Engineering',
          semesterName: '6th Semester',
          termLabel: 'Fall 2026 Tuition & Lab',
          invoiceType: 'tuition',
          billingModel: 'fixed_term',
          billingPeriod: 'Fall 2026',
          enrolledCredits: 15.0,
          perCreditRate: 4500,
          baseTermFee: 32000,
          dueDate: '2026-12-05',
          lineItems: [],
          totalAmount: 32000,
          paidAmount: 0,
          dueAmount: 32000,
          status: 'Pending',
        ),
      ],
    ),
    'usr_std_002': GuardianFeeInfo(
      totalDue: 0,
      pendingCount: 0,
      overdueCount: 0,
      invoices: [],
    ),
  };

  static const List<GuardianAbsentAlertInfo> guardianDemoAlerts = [
    GuardianAbsentAlertInfo(
      id: '11111111-1111-4111-8111-111111111901',
      studentProfileId: 'usr_std_001',
      studentName: 'Tanvir Hossain',
      studentId: '2023-1-60-042',
      courseCode: 'CSE-3105',
      courseTitle: 'Computer Networks',
      dateStr: '2026-11-24',
      guardianPhone: null, // Strictly masked
      acknowledged: false,
      createdAt: '2026-11-24T10:15:00Z',
    ),
  ];

  // ---------------------------------------------------------------------------
  // M5.2 Faculty Demo Fixtures (Isolated from M5.1 Student Fixtures)
  // ---------------------------------------------------------------------------

  static const List<AssignmentSubmission> facultyAssignmentSubmissions = [
    AssignmentSubmission(
      id: 'sub-demo-1',
      assignmentId: 'asg-cse3205-1',
      studentProfileId: 'usr_std_001',
      studentId: '2023-1-60-042',
      studentName: 'Tanvir Hossain',
      fileName: 'Tanvir_Hossain_SRS_Final.pdf',
      submissionLink: 'https://github.com/unicampus-demo/srs-architecture',
      notes: 'Included full ERD and sequence diagrams in Section 4.',
      submittedAt: '2026-11-17T18:40:00Z',
      status: 'Graded',
      marks: 23,
      feedback:
          'Excellent architecture diagrams and clear non-functional requirements.',
      gradedAt: '2026-11-19T11:20:00Z',
    ),
    AssignmentSubmission(
      id: 'sub-demo-2',
      assignmentId: 'asg-cse3102-1',
      studentProfileId: 'usr_std_002',
      studentId: '211-15-4425',
      studentName: 'Anika Tabassum',
      fileName: 'Anika_AStar_Benchmark.zip',
      submissionLink: 'https://github.com/anika/pathfinding-bench',
      notes: 'Benchmarked 500x500 grids with Manhattan & Euclidean heuristics.',
      submittedAt: '2026-11-23T16:15:00Z',
      status: 'Submitted',
    ),
    AssignmentSubmission(
      id: 'sub-demo-3',
      assignmentId: 'asg-cse3101-1',
      studentProfileId: 'usr_std_003',
      studentId: '211-15-4426',
      studentName: 'Tanvir Mahmud',
      fileName: 'Tanvir_DP_Solutions.pdf',
      fileUrl: 'storage://assignment-submissions/demo/Tanvir_DP_Solutions.pdf',
      notes: 'Includes Raft leader election trace and DP recurrence proofs.',
      submittedAt: '2026-11-24T09:30:00Z',
      status: 'Submitted',
    ),
  ];

  static const List<AdvisingSubmission> advisingQueueDemo = [
    AdvisingSubmission(
      id: 'adv-211-15-4425',
      studentProfileId: 'usr_std_002',
      studentId: '211-15-4425',
      studentName: 'Anika Tabassum',
      departmentCode: 'CSE',
      semesterName: '7th Semester',
      cgpa: 3.86,
      maxCredits: 24.0,
      items: [
        SelectedRegistrationItem(
          courseCode: 'CSE-4101',
          sectionId: 'cse-4101-sec-a',
          addedAt: '2026-11-22T10:00:00Z',
        ),
        SelectedRegistrationItem(
          courseCode: 'CSE-4102',
          sectionId: 'cse-4102-sec-a',
          addedAt: '2026-11-22T10:02:00Z',
        ),
        SelectedRegistrationItem(
          courseCode: 'CSE-4109',
          sectionId: 'cse-4109-sec-a',
          addedAt: '2026-11-22T10:05:00Z',
        ),
        SelectedRegistrationItem(
          courseCode: 'CSE-4111',
          sectionId: 'cse-4111-sec-a',
          addedAt: '2026-11-22T10:08:00Z',
        ),
        SelectedRegistrationItem(
          courseCode: 'CSE-4215',
          sectionId: 'cse-4215-sec-a',
          addedAt: '2026-11-22T10:12:00Z',
        ),
      ],
      status: 'submitted',
      submittedAt: '2026-11-22T10:15:00Z',
    ),
    AdvisingSubmission(
      id: 'adv-211-15-4426',
      studentProfileId: 'usr_std_003',
      studentId: '211-15-4426',
      studentName: 'Tanvir Mahmud',
      departmentCode: 'CSE',
      semesterName: '7th Semester',
      cgpa: 3.52,
      maxCredits: 21.0,
      items: [
        SelectedRegistrationItem(
          courseCode: 'CSE-4101',
          sectionId: 'cse-4101-sec-b',
          addedAt: '2026-11-22T11:00:00Z',
        ),
        SelectedRegistrationItem(
          courseCode: 'CSE-4102',
          sectionId: 'cse-4102-sec-a',
          addedAt: '2026-11-22T11:03:00Z',
        ),
        SelectedRegistrationItem(
          courseCode: 'CSE-4109',
          sectionId: 'cse-4109-sec-a',
          addedAt: '2026-11-22T11:06:00Z',
        ),
        SelectedRegistrationItem(
          courseCode: 'ACT-2101',
          sectionId: 'act-2101-sec-a',
          addedAt: '2026-11-22T11:09:00Z',
        ),
      ],
      status: 'submitted',
      submittedAt: '2026-11-22T11:12:00Z',
    ),
    AdvisingSubmission(
      id: 'adv-211-15-4427',
      studentProfileId: 'usr_std_004',
      studentId: '211-15-4427',
      studentName: 'Zara Rahman',
      departmentCode: 'CSE',
      semesterName: '7th Semester',
      cgpa: 3.91,
      maxCredits: 24.0,
      items: [
        SelectedRegistrationItem(
          courseCode: 'CSE-4101',
          sectionId: 'cse-4101-sec-a',
          addedAt: '2026-11-21T09:00:00Z',
        ),
        SelectedRegistrationItem(
          courseCode: 'CSE-4102',
          sectionId: 'cse-4102-sec-a',
          addedAt: '2026-11-21T09:02:00Z',
        ),
        SelectedRegistrationItem(
          courseCode: 'CSE-4109',
          sectionId: 'cse-4109-sec-a',
          addedAt: '2026-11-21T09:04:00Z',
        ),
        SelectedRegistrationItem(
          courseCode: 'CSE-4111',
          sectionId: 'cse-4111-sec-a',
          addedAt: '2026-11-21T09:06:00Z',
        ),
      ],
      status: 'approved',
      submittedAt: '2026-11-21T09:10:00Z',
      reviewedAt: '2026-11-21T15:00:00Z',
      reviewedBy: 'Dr. Rafiqul Islam',
      advisorNote: 'Balanced credit load and all prerequisites verified.',
    ),
  ];

  static const List<TeacherWageItem> teacherWagesDemo = [
    TeacherWageItem(
      id: 'wage-nov-2026',
      teacherName: 'Dr. Rafiqul Islam',
      teacherCode: 'T-CSE-104',
      teacherId: 'usr_fac_001',
      departmentName: 'Computer Science & Engineering',
      month: 'November 2026',
      baseAmount: 78000,
      allowances: 14040,
      deductions: 3900,
      netAmount: 88140,
      status: 'Pending',
      paymentMethod: 'Bank Transfer',
    ),
    TeacherWageItem(
      id: 'wage-oct-2026',
      teacherName: 'Dr. Rafiqul Islam',
      teacherCode: 'T-CSE-104',
      teacherId: 'usr_fac_001',
      departmentName: 'Computer Science & Engineering',
      month: 'October 2026',
      baseAmount: 78000,
      allowances: 14040,
      deductions: 3900,
      netAmount: 88140,
      status: 'Disbursed',
      paymentMethod: 'Bank Transfer',
      disbursedAt: '2026-10-28T14:45:00Z',
      transactionId: 'TXN-20261028-8831',
    ),
    TeacherWageItem(
      id: 'wage-sep-2026',
      teacherName: 'Dr. Rafiqul Islam',
      teacherCode: 'T-CSE-104',
      teacherId: 'usr_fac_001',
      departmentName: 'Computer Science & Engineering',
      month: 'September 2026',
      baseAmount: 78000,
      allowances: 14040,
      deductions: 3900,
      netAmount: 88140,
      status: 'Disbursed',
      paymentMethod: 'Bank Transfer',
      disbursedAt: '2026-09-28T14:00:00Z',
      transactionId: 'TXN-20260928-1001',
    ),
    TeacherWageItem(
      id: 'wage-aug-2026',
      teacherName: 'Dr. Rafiqul Islam',
      teacherCode: 'T-CSE-104',
      teacherId: 'usr_fac_001',
      departmentName: 'Computer Science & Engineering',
      month: 'August 2026',
      baseAmount: 78000,
      allowances: 14040,
      deductions: 3900,
      netAmount: 88140,
      status: 'Disbursed',
      paymentMethod: 'Bank Transfer',
      disbursedAt: '2026-08-30T10:00:00Z',
      transactionId: 'TXN-20260830-1001',
    ),
  ];

  static const List<Map<String, dynamic>> facultyCoursesDemo = [
    {
      'code': 'CSE-3101',
      'title': 'Distributed Systems & Consensus',
      'section': 'Section A',
      'credits': 3.0,
      'students': 52,
      'room': 'Room 502',
      'schedule': 'Sun, Tue • 09:00 AM - 10:30 AM',
    },
    {
      'code': 'CSE-3102',
      'title': 'Distributed Systems Lab',
      'section': 'Section A',
      'credits': 1.5,
      'students': 52,
      'room': 'Software Lab 3',
      'schedule': 'Mon • 02:00 PM - 05:00 PM',
    },
    {
      'code': 'CSE-4109',
      'title': 'Cloud & Microservices Architecture',
      'section': 'Section B',
      'credits': 3.0,
      'students': 44,
      'room': 'Room 304',
      'schedule': 'Tue, Thu • 11:30 AM - 01:00 PM',
    },
  ];

  static const List<Map<String, String>> facultyEducationDemo = [
    {
      'degree': 'Ph.D. in Computer Science & Engineering',
      'institution': 'Bangladesh University of Engineering & Technology (BUET)',
      'year': '2018',
    },
    {
      'degree': 'Postdoctoral Research Fellowship',
      'institution': 'National University of Singapore (NUS)',
      'year': '2020',
    },
    {
      'degree': 'M.Sc. in Computer Science',
      'institution': 'University of Dhaka',
      'year': '2013',
    },
  ];

  static const List<Map<String, String>> facultyOfficeSlotsDemo = [
    {
      'day': 'Sunday',
      'time': '02:00 PM – 04:00 PM',
      'type': 'Course Advising & Thesis',
      'room': 'Room 501',
    },
    {
      'day': 'Tuesday',
      'time': '02:00 PM – 04:00 PM',
      'type': 'General Student Consultation',
      'room': 'Room 501',
    },
    {
      'day': 'Thursday',
      'time': '02:00 PM – 03:30 PM',
      'type': 'Lab Project Review (Online / In Office)',
      'room': 'Room 501',
    },
  ];

  // ---------------------------------------------------------------------------
  // M5.3 Admin Demo Fixtures (ONLY read when !SupabaseService.instance.isLiveMode)
  // ---------------------------------------------------------------------------

  static const List<Map<String, dynamic>> demoAdminDepartments = [
    {
      'id': 'dept-cse',
      'code': 'CSE',
      'name': 'Computer Science & Engineering',
      'program_id': 'prog-undergraduate',
      'program_slug': 'undergraduate',
      'grading_scale': 'cgpa_4',
      'credit_mode': 'hybrid',
      'billing_model': 'per_credit',
      'term_labels': [
        '1st Semester',
        '2nd Semester',
        '3rd Semester',
        '4th Semester',
        '5th Semester',
        '6th Semester',
        '7th Semester',
        '8th Semester',
      ],
    },
    {
      'id': 'dept-ssc-sci',
      'code': 'SSC-SCI',
      'name': 'Science Group (SSC)',
      'program_id': 'prog-secondary-ssc',
      'program_slug': 'secondary_ssc',
      'grading_scale': 'gpa_5',
      'credit_mode': 'closed',
      'billing_model': 'monthly',
      'term_labels': ['Class 9', 'Class 10'],
    },
    {
      'id': 'dept-pri',
      'code': 'PRI',
      'name': 'Primary Wing (Play – Class 5)',
      'program_id': 'prog-primary',
      'program_slug': 'primary',
      'grading_scale': 'gpa_5',
      'credit_mode': 'closed',
      'billing_model': 'monthly',
      'term_labels': [
        'Play',
        'Nursery',
        'KG',
        'Class 1',
        'Class 2',
        'Class 3',
        'Class 4',
        'Class 5',
      ],
    },
  ];

  static const Map<String, List<Map<String, dynamic>>> demoSubjectsByDept = {
    'dept-cse': [
      {
        'code': 'CSE-3101',
        'title': 'Distributed Systems',
        'credit': 3.0,
        'semester_name': '6th Semester',
        'is_optional_subject': false,
      },
      {
        'code': 'CSE-3102',
        'title': 'Distributed Systems Lab',
        'credit': 1.5,
        'semester_name': '6th Semester',
        'is_optional_subject': false,
      },
      {
        'code': 'CSE-3201',
        'title': 'Operating Systems',
        'credit': 3.0,
        'semester_name': '6th Semester',
        'is_optional_subject': false,
      },
      {
        'code': 'CSE-3205',
        'title': 'Computer Networks',
        'credit': 3.0,
        'semester_name': '6th Semester',
        'is_optional_subject': false,
      },
    ],
    'dept-ssc-sci': [
      {
        'code': 'SSC-101',
        'title': 'Bangla 1st & 2nd Paper',
        'credit': 0.0,
        'semester_name': 'Class 9',
        'is_optional_subject': false,
      },
      {
        'code': 'SSC-107',
        'title': 'English 1st & 2nd Paper',
        'credit': 0.0,
        'semester_name': 'Class 9',
        'is_optional_subject': false,
      },
      {
        'code': 'SSC-109',
        'title': 'General Mathematics',
        'credit': 0.0,
        'semester_name': 'Class 9',
        'is_optional_subject': false,
      },
      {
        'code': 'SSC-111',
        'title': 'Religion & Moral Education',
        'credit': 0.0,
        'semester_name': 'Class 9',
        'is_optional_subject': false,
      },
      {
        'code': 'SSC-136',
        'title': 'Physics',
        'credit': 0.0,
        'semester_name': 'Class 9',
        'is_optional_subject': false,
      },
      {
        'code': 'SSC-126',
        'title': 'Higher Mathematics (4th Subject)',
        'credit': 0.0,
        'semester_name': 'Class 9',
        'is_optional_subject': true,
      },
    ],
    'dept-pri': [
      {
        'code': 'PRI-501',
        'title': 'Amar Bangla Boi (Class 5)',
        'credit': 0.0,
        'semester_name': 'Class 5',
        'is_optional_subject': false,
      },
      {
        'code': 'PRI-502',
        'title': 'English for Today (Class 5)',
        'credit': 0.0,
        'semester_name': 'Class 5',
        'is_optional_subject': false,
      },
      {
        'code': 'PRI-503',
        'title': 'Elementary Mathematics (Class 5)',
        'credit': 0.0,
        'semester_name': 'Class 5',
        'is_optional_subject': false,
      },
      {
        'code': 'PRI-506',
        'title': 'Religion & Moral Education (Class 5)',
        'credit': 0.0,
        'semester_name': 'Class 5',
        'is_optional_subject': false,
      },
    ],
  };

  static const List<UserProfile> demoStudents = [
    UserProfile(
      id: 'demo-stu-1',
      name: 'Tanvir Hossain',
      email: 'tanvir.cse@citycollege.edu.bd',
      role: UserRole.student,
      department: 'Computer Science & Engineering',
      departmentId: 'dept-cse',
      departmentCode: 'CSE',
      semesterName: '6th Semester',
      sectionName: 'Section A',
      campusId: '2023-1-60-042',
      studentId: '2023-1-60-042',
      avatarUrl: '',
      classRoll: 1,
      religion: 'Islam',
      academicYear: '2026',
      boardRoll: '148201',
      boardRegistrationNo: '1910548201',
      testExamEligible: true,
    ),
    UserProfile(
      id: 'demo-stu-2',
      name: 'Sadia Afrin',
      email: 'sadia.cse@citycollege.edu.bd',
      role: UserRole.student,
      department: 'Computer Science & Engineering',
      departmentId: 'dept-cse',
      departmentCode: 'CSE',
      semesterName: '6th Semester',
      sectionName: 'Section A',
      campusId: '2023-1-60-015',
      studentId: '2023-1-60-015',
      avatarUrl: '',
      classRoll: 2,
      religion: 'Islam',
      academicYear: '2026',
      boardRoll: '148202',
      boardRegistrationNo: '1910548202',
      testExamEligible: true,
    ),
    UserProfile(
      id: 'demo-stu-3',
      name: 'Aniruddha Roy',
      email: 'aniruddha.ssc@citycollege.edu.bd',
      role: UserRole.student,
      department: 'Science Group (SSC)',
      departmentId: 'dept-ssc-sci',
      departmentCode: 'SSC-SCI',
      semesterName: 'Class 9',
      sectionName: 'Science A',
      campusId: '2026-SSC-001',
      studentId: '2026-SSC-001',
      avatarUrl: '',
      classRoll: 1,
      religion: 'Hinduism',
      academicYear: '2026',
      boardRoll: '402110',
      boardRegistrationNo: '2210884010',
      testExamEligible: true,
    ),
    UserProfile(
      id: 'demo-stu-4',
      name: 'Nusrat Jahan',
      email: 'nusrat.ssc@citycollege.edu.bd',
      role: UserRole.student,
      department: 'Science Group (SSC)',
      departmentId: 'dept-ssc-sci',
      departmentCode: 'SSC-SCI',
      semesterName: 'Class 9',
      sectionName: 'Science A',
      campusId: '2026-SSC-002',
      studentId: '2026-SSC-002',
      avatarUrl: '',
      classRoll: 2,
      religion: 'Islam',
      academicYear: '2026',
      boardRoll: '',
      boardRegistrationNo: '',
      testExamEligible: false,
    ),
    UserProfile(
      id: 'demo-stu-5',
      name: 'Arafat Karim',
      email: 'arafat.pri@citycollege.edu.bd',
      role: UserRole.student,
      department: 'Primary Wing (Play – Class 5)',
      departmentId: 'dept-pri',
      departmentCode: 'PRI',
      semesterName: 'Class 5',
      sectionName: 'Morning',
      campusId: '2026-PRI-005',
      studentId: '2026-PRI-005',
      avatarUrl: '',
      classRoll: 3,
      religion: 'Islam',
      academicYear: '2026',
    ),
  ];

  static const List<ExamTermItem> demoExamTerms = [
    ExamTermItem(
      id: 'term-1',
      programSlug: 'secondary_ssc',
      academicYear: '2026',
      name: 'Half-Yearly Examination 2026',
      examType: 'half_yearly',
      weightPercent: 50,
      isPublished: true,
      isLocked: false,
    ),
    ExamTermItem(
      id: 'term-2',
      programSlug: 'secondary_ssc',
      academicYear: '2026',
      name: 'Annual Examination 2026',
      examType: 'annual',
      weightPercent: 50,
      isPublished: false,
      isLocked: false,
    ),
    ExamTermItem(
      id: 'term-3',
      programSlug: 'secondary_ssc',
      academicYear: '2026',
      name: 'SSC Pre-Test 2026',
      examType: 'pre_test',
      weightPercent: 100,
      isPublished: true,
      isLocked: false,
    ),
    ExamTermItem(
      id: 'term-4',
      programSlug: 'secondary_ssc',
      academicYear: '2026',
      name: 'SSC Test Examination 2026',
      examType: 'test',
      weightPercent: 100,
      isPublished: false,
      isLocked: false,
    ),
    ExamTermItem(
      id: 'term-5',
      programSlug: 'undergraduate',
      academicYear: '2026',
      name: 'Fall 2026 Midterm',
      examType: 'midterm',
      weightPercent: 35,
      isPublished: true,
      isLocked: false,
    ),
    ExamTermItem(
      id: 'term-6',
      programSlug: 'undergraduate',
      academicYear: '2026',
      name: 'Fall 2026 Semester Final',
      examType: 'semester_final',
      weightPercent: 65,
      isPublished: true,
      isLocked: false,
    ),
  ];

  static const List<PromotionRecordItem> demoPromotionHistory = [
    PromotionRecordItem(
      id: 'prom-demo-1',
      studentProfileId: 'demo-stu-3',
      studentId: '2026-SSC-001',
      studentName: 'Aniruddha Roy',
      departmentId: 'dept-ssc-sci',
      academicYear: '2026',
      fromTerm: 'Class 8',
      toTerm: 'Class 9',
      fromRoll: 1,
      toRoll: 1,
      meritPosition: 1,
      gpa: 5.0,
      totalMarks: 742,
      status: 'promoted',
      promotedBy: 'Syed Muniruzzaman',
      createdAt: '2026-01-05T10:00:00Z',
    ),
    PromotionRecordItem(
      id: 'prom-demo-2',
      studentProfileId: 'demo-stu-4',
      studentId: '2026-SSC-002',
      studentName: 'Nusrat Jahan',
      departmentId: 'dept-ssc-sci',
      academicYear: '2026',
      fromTerm: 'Class 8',
      toTerm: 'Class 9',
      fromRoll: 3,
      toRoll: 2,
      meritPosition: 2,
      gpa: 4.83,
      totalMarks: 695,
      status: 'promoted',
      promotedBy: 'Syed Muniruzzaman',
      createdAt: '2026-01-05T10:00:00Z',
    ),
  ];

  static const List<UserProfile> adminStudentsDemo = demoStudents;

  static const List<IssuedCertificateItem> issuedCertificatesDemo = [
    IssuedCertificateItem(
      id: 'cert-demo-1',
      certificateNo: 'TC-2026-0001',
      studentProfileId: 'demo-stu-2',
      studentId: '2023-1-60-015',
      studentName: 'Sadia Afrin',
      type: 'tc',
      issueDate: '2026-10-18',
      remarks: 'Good academic standing; transferring due to family relocation.',
      issuedBy: 'Syed Muniruzzaman',
      metadata: {'markTransferred': true},
      createdAt: '2026-10-18T11:20:00Z',
    ),
    IssuedCertificateItem(
      id: 'cert-demo-2',
      certificateNo: 'BNF-2026-0002',
      studentProfileId: 'demo-stu-1',
      studentId: '2023-1-60-042',
      studentName: 'Tanvir Hossain',
      type: 'bonafide',
      issueDate: '2026-11-14',
      remarks: 'Issued for passport & education stipend verification.',
      issuedBy: 'Syed Muniruzzaman',
      metadata: {'markTransferred': false},
      createdAt: '2026-11-14T09:45:00Z',
    ),
  ];

  static const List<IdCardRequestItem> adminIdCardQueueDemo = [
    IdCardRequestItem(
      id: 'IDC-2026-1042',
      userId: 'usr_std_001',
      academicId: '2023-1-60-042',
      fullName: 'Tanvir Hossain',
      role: 'student',
      departmentCode: 'CSE',
      departmentName: 'Computer Science & Engineering',
      section: 'Section A',
      semesterName: '6th Semester',
      phone: '+880 1711-004201',
      emergencyPhone: '+880 1711-223344',
      bloodGroup: 'O+',
      validThrough: 'Dec 2027',
      requestType: 'initial',
      reason: 'First-Time Issuance',
      feeAmount: 0,
      paymentStatus: 'free',
      status: 'queued_for_print',
      handledBy: 'Registrar Office',
      createdAt: '2026-11-18T10:00:00Z',
      updatedAt: '2026-11-18T10:00:00Z',
    ),
    IdCardRequestItem(
      id: 'IDC-2026-1045',
      userId: 'demo-stu-2',
      academicId: '2023-1-60-015',
      fullName: 'Sadia Afrin',
      role: 'student',
      departmentCode: 'CSE',
      departmentName: 'Computer Science & Engineering',
      section: 'Section A',
      semesterName: '6th Semester',
      phone: '+880 1712-998877',
      emergencyPhone: '+880 1811-445566',
      bloodGroup: 'A+',
      validThrough: 'Dec 2027',
      requestType: 'reissue',
      reason: 'Lost / Damaged RFID Chip',
      feeAmount: 500,
      paymentStatus: 'paid',
      paymentMethod: 'bKash',
      paymentTrxId: 'BKASH-8834920',
      status: 'printing',
      handledBy: 'Card Print Desk',
      createdAt: '2026-11-17T08:30:00Z',
      updatedAt: '2026-11-19T12:15:00Z',
    ),
    IdCardRequestItem(
      id: 'IDC-2026-1039',
      userId: 'usr_fac_001',
      academicId: 'T-CSE-104',
      fullName: 'Dr. Rafiqul Islam',
      role: 'teacher',
      departmentCode: 'CSE',
      departmentName: 'Computer Science & Engineering',
      designation: 'Associate Professor',
      phone: '+880 1711-234567',
      emergencyPhone: '+880 1711-889900',
      bloodGroup: 'A+',
      validThrough: 'Dec 2028',
      requestType: 'initial',
      reason: 'Faculty Smart RFID Card',
      feeAmount: 0,
      paymentStatus: 'free',
      status: 'ready_for_pickup',
      handledBy: 'Registrar Office',
      createdAt: '2026-11-12T11:00:00Z',
      updatedAt: '2026-11-16T16:00:00Z',
    ),
    IdCardRequestItem(
      id: 'IDC-2026-1012',
      userId: 'demo-stu-3',
      academicId: '2026-SSC-001',
      fullName: 'Aniruddha Roy',
      role: 'student',
      departmentCode: 'SSC-SCI',
      departmentName: 'Science Group (SSC)',
      section: 'Science A',
      semesterName: 'Class 9',
      phone: '+880 1911-332211',
      emergencyPhone: '+880 1911-665544',
      bloodGroup: 'B+',
      validThrough: 'Dec 2027',
      requestType: 'initial',
      reason: 'First-Time Issuance',
      feeAmount: 0,
      paymentStatus: 'free',
      status: 'collected',
      handledBy: 'Registrar Office',
      createdAt: '2026-11-01T09:15:00Z',
      updatedAt: '2026-11-08T14:20:00Z',
    ),
  ];

  static const List<Map<String, dynamic>> adminAuditLogsDemo = [
    {
      'id': 'audit-1',
      'category': 'Access',
      'title': 'System Settings Updated',
      'description': 'Session timeout verified at 30 minutes; weekly holidays Fri–Sat.',
      'actor_name': 'Syed Muniruzzaman',
      'created_at': '2026-11-27T09:30:00Z',
    },
    {
      'id': 'audit-2',
      'category': 'Curriculum',
      'title': 'Academic Program Tier Synced',
      'description': 'Enabled Undergraduate & Postgraduate tiers with UGC CGPA 4.00 scale.',
      'actor_name': 'Syed Muniruzzaman',
      'created_at': '2026-11-26T16:15:00Z',
    },
    {
      'id': 'audit-3',
      'category': 'Finance',
      'title': 'Treasury Payroll Batch Audited',
      'description': 'Verified November 2026 faculty disbursements across 6 departments.',
      'actor_name': 'Syed Muniruzzaman',
      'created_at': '2026-11-25T14:00:00Z',
    },
    {
      'id': 'audit-4',
      'category': 'Snapshot',
      'title': 'Certificate Registry Snapshot',
      'description': 'Issued Bonafide certificate BNF-2026-0002 for Tanvir Hossain.',
      'actor_name': 'Syed Muniruzzaman',
      'created_at': '2026-11-24T11:10:00Z',
    },
  ];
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
    this.cgpa,
    this.academicHold = false,
    this.financialHold = false,
  });

  factory GuardianChildInfo.fromJson(Map<String, dynamic> json) {
    final dept = json['departments'] is Map
        ? Map<String, dynamic>.from(json['departments'] as Map)
        : null;
    final sem = json['semesters'] is Map
        ? Map<String, dynamic>.from(json['semesters'] as Map)
        : null;
    final rawCgpa = json['cgpa'];
    return GuardianChildInfo(
      id: (json['id'] ?? '').toString(),
      fullName: (json['full_name'] ?? json['name'] ?? 'Student').toString(),
      studentId: (json['student_id'] ?? '').toString(),
      departmentName: (dept?['name'] ??
              json['department_name'] ??
              json['department'] ??
              'General')
          .toString(),
      departmentCode:
          (dept?['code'] ?? json['department_code'] ?? 'GEN').toString(),
      semesterName:
          (sem?['name'] ?? json['semester_name'] ?? 'Enrolled').toString(),
      sectionName: (json['section_name'] ?? 'Section A').toString(),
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
  final int rate;

  const GuardianAttendanceInfo({
    required this.total,
    required this.present,
    required this.late,
    required this.absent,
    required this.rate,
  });

  factory GuardianAttendanceInfo.fromJson(Map<String, dynamic> json) {
    int toInt(dynamic v) => v is int
        ? v
        : (v is num ? v.round() : int.tryParse(v?.toString() ?? '') ?? 0);
    final rawRate = json['attendancePct'] ?? json['rate'];
    return GuardianAttendanceInfo(
      total: toInt(json['totalClasses'] ?? json['total']),
      present: toInt(json['presentCount'] ?? json['present']),
      late: toInt(json['lateCount'] ?? json['late']),
      absent: toInt(json['absentCount'] ?? json['absent']),
      rate: rawRate != null ? toInt(rawRate) : 0,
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
  });

  factory PayslipBreakdown.fromWage(TeacherWageItem wage) {
    final houseRent = (wage.allowances * 0.5).roundToDouble();
    final medical = (wage.allowances * 0.3).roundToDouble();
    final transport = wage.allowances - houseRent - medical;
    final grossEarnings = wage.baseAmount + wage.allowances;

    final providentFund = (wage.deductions * 0.6).roundToDouble();
    final withholdingTax = (wage.deductions * 0.3).roundToDouble();
    final welfareFund = wage.deductions - providentFund - withholdingTax;

    return PayslipBreakdown(
      baseSalary: wage.baseAmount,
      houseRent: houseRent,
      medical: medical,
      transport: transport,
      grossEarnings: grossEarnings,
      providentFund: providentFund,
      withholdingTax: withholdingTax,
      welfareFund: welfareFund,
      totalDeductions: wage.deductions,
      netDisbursed: wage.netAmount,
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
      academicYear: (row['academic_year'] ?? '2026').toString(),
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

class AcademicIdFormatItem {
  final String id;
  final String name;
  final String role; // student | teacher
  final String pattern;
  final int startSeq;
  final bool isBuiltIn;

  const AcademicIdFormatItem({
    required this.id,
    required this.name,
    required this.role,
    required this.pattern,
    this.startSeq = 1,
    this.isBuiltIn = false,
  });

  static String renderAcademicIdFromPattern(
    String pattern,
    String deptCode,
    int seq, {
    int? year,
  }) {
    final y = year ?? DateTime.now().year;
    final yyyy = y.toString();
    final yy = yyyy.length >= 2 ? yyyy.substring(yyyy.length - 2) : yyyy;
    final dept = deptCode.trim().isEmpty ? 'GEN' : deptCode.trim().toUpperCase();
    final safeSeq = seq < 1 ? 1 : seq;
    final seq3 = safeSeq.toString().padLeft(3, '0');
    final seq4 = safeSeq.toString().padLeft(4, '0');
    final seq5 = safeSeq.toString().padLeft(5, '0');

    var result = pattern.trim();
    final hasSeqToken = result.contains('{SEQ');
    result = result
        .replaceAll('{YYYY}', yyyy)
        .replaceAll('{YY}', yy)
        .replaceAll('{DEPT}', dept)
        .replaceAll('{SEQ5}', seq5)
        .replaceAll('{SEQ4}', seq4)
        .replaceAll('{SEQ3}', seq3)
        .replaceAll('{SEQ}', seq4);

    if (!hasSeqToken) {
      result = '$result-$seq4';
    }
    return result;
  }

  factory AcademicIdFormatItem.fromJson(Map<String, dynamic> json) {
    final rawStart = json['startSeq'] ?? json['start_seq'];
    final startSeq = rawStart is int
        ? rawStart
        : int.tryParse(rawStart?.toString() ?? '') ?? 1;
    final role = (json['role'] ?? 'student').toString().toLowerCase();
    return AcademicIdFormatItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Custom Format').toString(),
      role: role == 'teacher' ? 'teacher' : 'student',
      pattern: (json['pattern'] ?? '{YY}-{DEPT}-{SEQ4}').toString(),
      startSeq: startSeq < 1 ? 1 : startSeq,
      isBuiltIn: json['isBuiltIn'] == true || json['is_built_in'] == true,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'role': role,
        'pattern': pattern,
        'startSeq': startSeq,
        'isBuiltIn': isBuiltIn,
      };
}

class AdminSystemSettingsData {
  static const List<String> allWeekdays = [
    'Sun',
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
  ];

  static const List<AcademicIdFormatItem> defaultAcademicIdFormats = [
    AcademicIdFormatItem(
      id: 'stu-bd-dash',
      name: 'BD Standard Dash ({YY}-{DEPT}-{SEQ4})',
      role: 'student',
      pattern: '{YY}-{DEPT}-{SEQ4}',
      startSeq: 1,
      isBuiltIn: true,
    ),
    AcademicIdFormatItem(
      id: 'stu-full-year',
      name: 'Full Year Campus ({YYYY}-{DEPT}-{SEQ4})',
      role: 'student',
      pattern: '{YYYY}-{DEPT}-{SEQ4}',
      startSeq: 1,
      isBuiltIn: true,
    ),
    AcademicIdFormatItem(
      id: 'stu-compact',
      name: 'Compact Numeric ({YY}{DEPT}{SEQ3})',
      role: 'student',
      pattern: '{YY}{DEPT}{SEQ3}',
      startSeq: 101,
      isBuiltIn: true,
    ),
    AcademicIdFormatItem(
      id: 'stu-school-roll',
      name: 'BD School Roll ({YYYY}-CLS-{SEQ4})',
      role: 'student',
      pattern: '{YYYY}-{DEPT}-{SEQ4}',
      startSeq: 1,
      isBuiltIn: true,
    ),
    AcademicIdFormatItem(
      id: 'fac-std',
      name: 'Faculty Standard (FAC-{DEPT}-{SEQ3})',
      role: 'teacher',
      pattern: 'FAC-{DEPT}-{SEQ3}',
      startSeq: 101,
      isBuiltIn: true,
    ),
    AcademicIdFormatItem(
      id: 'fac-short',
      name: 'Teacher Code (T-{DEPT}-{SEQ3})',
      role: 'teacher',
      pattern: 'T-{DEPT}-{SEQ3}',
      startSeq: 101,
      isBuiltIn: true,
    ),
    AcademicIdFormatItem(
      id: 'fac-year',
      name: 'Annual Faculty ID ({YY}-FAC-{SEQ3})',
      role: 'teacher',
      pattern: '{YY}-FAC-{SEQ3}',
      startSeq: 1,
      isBuiltIn: true,
    ),
  ];

  final bool highDensityTable;
  final bool pushNotifications;
  final int sessionTimeoutMinutes;
  final bool maintenanceMode;
  final String maintenanceReason;
  final List<String> weeklyHolidays;
  final String institutionName;
  final String institutionShortName;
  final String institutionTagline;
  final String? institutionLogoUrl;
  final String institutionPreset;
  final List<AcademicIdFormatItem> academicIdFormats;
  final String activeStudentIdFormatId;
  final String activeTeacherIdFormatId;
  final String? updatedBy;
  final String? updatedAt;

  const AdminSystemSettingsData({
    this.highDensityTable = false,
    this.pushNotifications = true,
    this.sessionTimeoutMinutes = 30,
    this.maintenanceMode = false,
    this.maintenanceReason = '',
    this.weeklyHolidays = const ['Fri', 'Sat'],
    this.institutionName = 'Dhaka City College',
    this.institutionShortName = 'DCC',
    this.institutionTagline = 'University Academic ERP',
    this.institutionLogoUrl,
    this.institutionPreset = 'university',
    this.academicIdFormats = defaultAcademicIdFormats,
    this.activeStudentIdFormatId = 'stu-bd-dash',
    this.activeTeacherIdFormatId = 'fac-std',
    this.updatedBy,
    this.updatedAt,
  });

  factory AdminSystemSettingsData.defaults() => const AdminSystemSettingsData();

  factory AdminSystemSettingsData.fromSupabase(Map<String, dynamic> row) {
    final rawTimeout = row['session_timeout_minutes'];
    final parsedTimeout = rawTimeout is int
        ? rawTimeout
        : int.tryParse(rawTimeout?.toString() ?? '') ?? 30;
    final clampedTimeout = parsedTimeout.clamp(5, 1440);

    final rawHolidays = row['weekly_holidays'];
    final holidays = rawHolidays is List
        ? rawHolidays
            .map((e) => e.toString().trim())
            .where((e) => allWeekdays.contains(e))
            .toList()
        : const ['Fri', 'Sat'];

    final rawFormats = row['academic_id_formats'];
    final formats = <AcademicIdFormatItem>[];
    if (rawFormats is List && rawFormats.isNotEmpty) {
      for (final f in rawFormats) {
        if (f is Map) {
          formats.add(
            AcademicIdFormatItem.fromJson(Map<String, dynamic>.from(f)),
          );
        }
      }
    }

    final preset = (row['institution_preset'] ?? 'university').toString();
    final safePreset =
        institutionPresets.containsKey(preset) ? preset : 'university';

    return AdminSystemSettingsData(
      highDensityTable: row['high_density_table'] == true,
      pushNotifications: row['push_notifications'] != false,
      sessionTimeoutMinutes: clampedTimeout,
      maintenanceMode: row['maintenance_mode'] == true,
      maintenanceReason: (row['maintenance_reason'] ?? '').toString(),
      weeklyHolidays: holidays.length <= 6 ? holidays : holidays.take(6).toList(),
      institutionName:
          (row['institution_name'] ?? 'Dhaka City College').toString(),
      institutionShortName:
          (row['institution_short_name'] ?? 'DCC').toString(),
      institutionTagline:
          (row['institution_tagline'] ?? 'University Academic ERP').toString(),
      institutionLogoUrl: row['institution_logo_url']?.toString(),
      institutionPreset: safePreset,
      academicIdFormats:
          formats.isNotEmpty ? formats : defaultAcademicIdFormats,
      activeStudentIdFormatId:
          (row['active_student_id_format_id'] ?? 'stu-bd-dash').toString(),
      activeTeacherIdFormatId:
          (row['active_teacher_id_format_id'] ?? 'fac-std').toString(),
      updatedBy: row['updated_by']?.toString(),
      updatedAt: row['updated_at']?.toString(),
    );
  }

  Map<String, dynamic> toSupabasePayload({required String actorName}) =>
      <String, dynamic>{
        'id': 'global',
        'high_density_table': highDensityTable,
        'push_notifications': pushNotifications,
        'session_timeout_minutes': sessionTimeoutMinutes.clamp(5, 1440),
        'maintenance_mode': maintenanceMode,
        'maintenance_reason': maintenanceReason.trim(),
        'weekly_holidays': weeklyHolidays,
        'institution_name': institutionName.trim(),
        'institution_short_name': institutionShortName.trim().toUpperCase(),
        'institution_tagline': institutionTagline.trim(),
        if (institutionLogoUrl != null && institutionLogoUrl!.trim().isNotEmpty)
          'institution_logo_url': institutionLogoUrl!.trim(),
        'institution_preset': institutionPreset,
        'academic_id_formats':
            academicIdFormats.map((f) => f.toJson()).toList(),
        'active_student_id_format_id': activeStudentIdFormatId,
        'active_teacher_id_format_id': activeTeacherIdFormatId,
        'updated_by': actorName.trim(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  AdminSystemSettingsData copyWith({
    bool? highDensityTable,
    bool? pushNotifications,
    int? sessionTimeoutMinutes,
    bool? maintenanceMode,
    String? maintenanceReason,
    List<String>? weeklyHolidays,
    String? institutionName,
    String? institutionShortName,
    String? institutionTagline,
    String? institutionLogoUrl,
    String? institutionPreset,
    List<AcademicIdFormatItem>? academicIdFormats,
    String? activeStudentIdFormatId,
    String? activeTeacherIdFormatId,
    String? updatedBy,
    String? updatedAt,
  }) {
    return AdminSystemSettingsData(
      highDensityTable: highDensityTable ?? this.highDensityTable,
      pushNotifications: pushNotifications ?? this.pushNotifications,
      sessionTimeoutMinutes:
          sessionTimeoutMinutes ?? this.sessionTimeoutMinutes,
      maintenanceMode: maintenanceMode ?? this.maintenanceMode,
      maintenanceReason: maintenanceReason ?? this.maintenanceReason,
      weeklyHolidays: weeklyHolidays ?? this.weeklyHolidays,
      institutionName: institutionName ?? this.institutionName,
      institutionShortName: institutionShortName ?? this.institutionShortName,
      institutionTagline: institutionTagline ?? this.institutionTagline,
      institutionLogoUrl: institutionLogoUrl ?? this.institutionLogoUrl,
      institutionPreset: institutionPreset ?? this.institutionPreset,
      academicIdFormats: academicIdFormats ?? this.academicIdFormats,
      activeStudentIdFormatId:
          activeStudentIdFormatId ?? this.activeStudentIdFormatId,
      activeTeacherIdFormatId:
          activeTeacherIdFormatId ?? this.activeTeacherIdFormatId,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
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
