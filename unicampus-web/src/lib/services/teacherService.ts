/**
 * UniCampus Teacher Service
 * Manages courses, live attendance sessions, gradebooks, and teaching timetables.
 * Persists changes in localStorage for interactive state retention.
 */

import { calculateGrade } from '@/lib/canonicalCampus';
import { adminService } from '@/lib/services/adminService';
import { supabaseSyncBridge } from '@/lib/supabase/syncBridge';

export interface TeacherCourse {
  id: string;
  code: string;
  title: string;
  credit: number;
  department: string;
  semester: string;
  section: string;
  room: string;
  enrolledCount: number;
  avgAttendance: number;
  syllabusProgress: number;
  nextSession: string;
}

export type AttendanceStatus = 'present' | 'absent' | 'late' | 'excused';

export interface StudentAttendanceRecord {
  studentId: string;
  name: string;
  avatar: string;
  status: AttendanceStatus;
  note?: string;
}

export interface AttendanceSession {
  id: string;
  courseCode: string;
  section: string;
  date: string;
  period: string;
  topic: string;
  records: StudentAttendanceRecord[];
}

export interface StudentGradeRecord {
  studentId: string;
  name: string;
  attendance: number; // Max 10
  quiz: number;       // Max 10
  midterm: number;    // Max 25
  final: number;      // Max 40
  lab: number;        // Max 15
  total: number;      // Max 100
  letterGrade: string;
  gpa: number;
  isSubmitted: boolean;
}

export interface TeacherTimetableSlot {
  id: string;
  day: string;
  startTime: string;
  endTime: string;
  courseCode: string;
  courseTitle: string;
  room: string;
  section: string;
  type: 'Theory' | 'Lab' | 'Consultation';
}

const INITIAL_TEACHER_COURSES: TeacherCourse[] = [];

const INITIAL_STUDENT_ROSTER: StudentAttendanceRecord[] = [];

const INITIAL_GRADES: StudentGradeRecord[] = [];

const INITIAL_TEACHER_ROUTINE: TeacherTimetableSlot[] = [];

export const teacherService = {
  getCourses(teacher?: { id?: string; departmentId?: string; name?: string }): TeacherCourse[] {
    if (supabaseSyncBridge.isLive()) {
      const subjects = adminService.getSubjects(teacher?.departmentId);
      const depts = adminService.getDepartments();
      const sems = adminService.getSemesters();
      const assigned = subjects.filter(
        (s) =>
          (teacher?.id && s.assigned_teacher_id === teacher.id) ||
          (teacher?.name &&
            s.assigned_teacher_name?.toLowerCase() === teacher.name.toLowerCase())
      );
      return assigned.map((s) => {
        const dept = depts.find((d) => d.id === s.department_id);
        const sem = sems.find((sm) => sm.id === s.semester_id);
        return {
          id: s.id,
          code: s.code,
          title: s.title,
          credit: s.credit,
          department: dept?.code || 'GEN',
          semester: sem?.name || '1st Semester',
          section: 'Sec A',
          room: 'TBA',
          enrolledCount: 0,
          avgAttendance: 100,
          syllabusProgress: 0,
          nextSession: 'Schedule pending',
        };
      });
    }
    if (typeof window === 'undefined') return INITIAL_TEACHER_COURSES;
    const stored = localStorage.getItem('unicampus_teacher_courses_v2');
    return stored ? JSON.parse(stored) : INITIAL_TEACHER_COURSES;
  },

  getAttendanceRoster(courseCode: string, date: string): StudentAttendanceRecord[] {
    if (typeof window === 'undefined') return INITIAL_STUDENT_ROSTER;
    const key = `unicampus_attendance_v2_${courseCode}_${date}`;
    const stored = localStorage.getItem(key);
    return stored ? JSON.parse(stored) : INITIAL_STUDENT_ROSTER;
  },

  saveAttendance(courseCode: string, date: string, records: StudentAttendanceRecord[]): void {
    if (typeof window === 'undefined') return;
    const key = `unicampus_attendance_v2_${courseCode}_${date}`;
    localStorage.setItem(key, JSON.stringify(records));
  },

  getGrades(courseCode: string): StudentGradeRecord[] {
    if (typeof window === 'undefined') return INITIAL_GRADES;
    const key = `unicampus_grades_v2_${courseCode}`;
    const stored = localStorage.getItem(key);
    return stored ? JSON.parse(stored) : INITIAL_GRADES;
  },

  saveGrades(courseCode: string, grades: StudentGradeRecord[]): void {
    if (typeof window === 'undefined') return;
    const key = `unicampus_grades_v2_${courseCode}`;
    localStorage.setItem(key, JSON.stringify(grades));
  },

  getRoutine(teacher?: {
    id?: string;
    name?: string;
    courseCodes?: string[];
  }): TeacherTimetableSlot[] {
    const isLive = supabaseSyncBridge.isLive();
    const daysOfWeek = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
    const mapRoutineSlot = (r: ReturnType<typeof adminService.getRoutines>[number]): TeacherTimetableSlot => {
      const day = daysOfWeek[r.day_of_week] || 'Monday';
      const isLab =
        r.room.toLowerCase().includes('lab') ||
        r.subject_code.toLowerCase().includes('lab');
      return {
        id: r.id,
        day,
        startTime: r.start_time,
        endTime: r.end_time,
        courseCode: r.subject_code,
        courseTitle: r.subject_title,
        room: r.room,
        section: r.section,
        type: (isLab ? 'Lab' : 'Theory') as 'Theory' | 'Lab' | 'Consultation',
      };
    };

    if (typeof window !== 'undefined') {
      try {
        const adminRoutines = adminService.getRoutines();
        if (isLive) {
          const matched = adminRoutines.filter((r) => {
            if (teacher?.id && r.teacher_id === teacher.id) return true;
            if (
              teacher?.name &&
              r.teacher_name?.toLowerCase() === teacher.name.toLowerCase()
            ) {
              return true;
            }
            if (teacher?.courseCodes && teacher.courseCodes.includes(r.subject_code)) {
              return true;
            }
            return false;
          });
          return matched.map(mapRoutineSlot);
        }

        if (adminRoutines && adminRoutines.length > 0) {
          const matched = adminRoutines.filter((r) => {
            if (teacher?.id && r.teacher_id === teacher.id) return true;
            if (
              teacher?.name &&
              r.teacher_name?.toLowerCase() === teacher.name.toLowerCase()
            ) {
              return true;
            }
            if (teacher?.courseCodes && teacher.courseCodes.includes(r.subject_code)) {
              return true;
            }
            return false;
          });
          if (matched.length > 0) {
            return matched.map(mapRoutineSlot);
          }
        }
      } catch {
        // fallback
      }
    }
    return isLive ? [] : INITIAL_TEACHER_ROUTINE;
  },

  computeGradeLetter(total: number): { letter: string; gpa: number } {
    const { letterGrade, gpa } = calculateGrade(total);
    return { letter: letterGrade, gpa };
  }
};

