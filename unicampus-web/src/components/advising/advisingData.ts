/**
 * UniCampus Course Advising & Pre-Registration Engine Data Layer
 */

import type {
  ClassRoutine,
  CreditMode,
  Department,
  Semester,
  Subject,
  SubjectCreditMode,
} from "@/types/admin";

export interface CourseSection {
  id: string;
  sectionName: string; // "Section A", "Section B", etc.
  instructor: string;
  instructorAvatar?: string;
  days: string[]; // ["Monday", "Wednesday"]
  timeSlot: string; // "08:30 AM - 10:00 AM"
  startMinutes: number; // minutes from midnight: e.g. 8*60 + 30 = 510
  endMinutes: number; // 10*60 = 600
  room: string;
  totalSeats: number;
  enrolledSeats: number;
}

export interface AdvisingCourse {
  code: string;
  title: string;
  credits: number;
  type: "Theory" | "Lab";
  category: "Core Requirement" | "Major Elective" | "Open Elective";
  department: string;
  creditMode: SubjectCreditMode;
  isLocked: boolean;
  isOptionalSubject?: boolean;
  prerequisites: string[]; // ["CSE-3101"]
  prereqMet: boolean;
  prereqGrade?: string; // "A"
  description: string;
  sections: CourseSection[];
}

export interface SelectedRegistrationItem {
  courseCode: string;
  sectionId: string;
  addedAt: string;
}

export interface AdvisingClash {
  courseA: string;
  sectionA: string;
  courseB: string;
  sectionB: string;
  day: string;
  timeSlot: string;
}

const DAY_FULL_NAMES = [
  "Sunday",
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
];

function parseTimeMinutes(hhmm: string): number {
  const clean = hhmm.trim();
  const match = clean.match(/(\d{1,2}):(\d{2})\s*(AM|PM)?/i);
  if (!match) return 600;
  let h = parseInt(match[1], 10);
  const m = parseInt(match[2], 10);
  const mer = match[3]?.toUpperCase();
  if (mer === "PM" && h < 12) h += 12;
  if (mer === "AM" && h === 12) h = 0;
  return h * 60 + m;
}

/**
 * Builds dynamic Course Advising Offerings from live Supabase subjects & routines
 */
export function buildLiveAdvisingOfferings(options: {
  subjects: Subject[];
  routines: ClassRoutine[];
  departments: Department[];
  semesters?: Semester[];
  departmentId?: string;
  departmentCode?: string;
  semesterName?: string;
  effectiveMode?: CreditMode;
  lockedCourseCodes?: readonly string[];
  approvedSubmissions?: ReadonlyArray<{
    items: SelectedRegistrationItem[];
    status: string;
  }>;
}): AdvisingCourse[] {
  const {
    subjects,
    routines,
    departments,
    semesters = [],
    departmentId,
    departmentCode,
    semesterName,
    effectiveMode,
    lockedCourseCodes,
    approvedSubmissions = [],
  } = options;

  if (subjects.length === 0) return [];

  const seatCounts = new Map<string, number>();
  for (const sub of approvedSubmissions) {
    if (sub.status !== "approved") continue;
    for (const item of sub.items || []) {
      const key = `${item.courseCode.toUpperCase()}::${item.sectionId}`;
      seatCounts.set(key, (seatCounts.get(key) ?? 0) + 1);
    }
  }

  const deptMap = new Map(departments.map((d) => [d.id, d]));
  const semMap = new Map(semesters.map((s) => [s.id, s.name]));
  const lockedSet = lockedCourseCodes ? new Set(lockedCourseCodes) : null;

  // Filter subjects by student's department when available
  const deptSubjects = subjects.filter((s) => {
    if (!departmentId && !departmentCode) return true;
    if (departmentId && s.department_id === departmentId) return true;
    const dept = deptMap.get(s.department_id);
    if (
      departmentCode &&
      dept &&
      dept.code.toLowerCase() === departmentCode.toLowerCase()
    ) {
      return true;
    }
    return false;
  });

  const pool = deptSubjects.length > 0 ? deptSubjects : subjects;
  const semFiltered = semesterName
    ? pool.filter((s) => {
        const sName = semMap.get(s.semester_id);
        return sName === semesterName;
      })
    : [];

  const finalSubjects = semFiltered.length > 0 ? semFiltered : pool;

  return finalSubjects.map((sub, idx) => {
    const dept = deptMap.get(sub.department_id);
    const matchingRoutines = routines.filter(
      (r) => r.subject_code.toUpperCase() === sub.code.toUpperCase()
    );

    let sections: CourseSection[] = [];
    if (matchingRoutines.length > 0) {
      const groupedBySec = new Map<string, ClassRoutine[]>();
      for (const r of matchingRoutines) {
        const secKey = r.section || "Section A";
        const arr = groupedBySec.get(secKey) || [];
        arr.push(r);
        groupedBySec.set(secKey, arr);
      }

      sections = Array.from(groupedBySec.entries()).map(([secName, rows], sIdx) => {
        const first = rows[0];
        const days = Array.from(
          new Set(rows.map((r) => DAY_FULL_NAMES[r.day_of_week] || "Monday"))
        );
        const secId = `${sub.code.toLowerCase()}-sec-${sIdx + 1}`;
        return {
          id: secId,
          sectionName: secName.startsWith("Sec") ? secName : `Section ${secName}`,
          instructor:
            first.teacher_name ||
            sub.assigned_teacher_name ||
            "Department Faculty",
          days,
          timeSlot: `${first.start_time} - ${first.end_time}`,
          startMinutes: parseTimeMinutes(first.start_time),
          endMinutes: parseTimeMinutes(first.end_time),
          room: first.room || "Room 301",
          totalSeats: 45,
          enrolledSeats:
            seatCounts.get(`${sub.code.toUpperCase()}::${secId}`) ?? 0,
        };
      });
    } else {
      const defaultStart = 510 + (idx % 4) * 90;
      const defaultEnd = defaultStart + (sub.type === "Lab" ? 180 : 90);
      const fmt = (mins: number) => {
        const h24 = Math.floor(mins / 60);
        const m = mins % 60;
        const mer = h24 >= 12 ? "PM" : "AM";
        const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
        return `${String(h12).padStart(2, "0")}:${String(m).padStart(2, "0")} ${mer}`;
      };
      const secId = `${sub.code.toLowerCase()}-sec-a`;
      sections = [
        {
          id: secId,
          sectionName: "Section A",
          instructor: sub.assigned_teacher_name || "Department Faculty",
          days:
            sub.type === "Lab"
              ? [DAY_FULL_NAMES[(idx + 1) % 5]]
              : [DAY_FULL_NAMES[idx % 3], DAY_FULL_NAMES[(idx + 2) % 5]],
          timeSlot: `${fmt(defaultStart)} - ${fmt(defaultEnd)}`,
          startMinutes: defaultStart,
          endMinutes: defaultEnd,
          room: sub.type === "Lab" ? `Lab ${(idx % 4) + 1}` : `Room ${301 + idx}`,
          totalSeats: 45,
          enrolledSeats:
            seatCounts.get(`${sub.code.toUpperCase()}::${secId}`) ?? 0,
        },
      ];
    }

    const category: AdvisingCourse["category"] =
      sub.type === "Lab" || idx < 4
        ? "Core Requirement"
        : idx % 3 === 0
        ? "Open Elective"
        : "Major Elective";

    const resolvedCreditMode: SubjectCreditMode =
      effectiveMode === "open" ? "open" : sub.credit_mode ?? "closed";
    const isLocked =
      effectiveMode === "open"
        ? false
        : lockedSet
        ? lockedSet.has(sub.code)
        : resolvedCreditMode === "closed";

    return {
      code: sub.code,
      title: sub.title,
      credits: sub.credit,
      type: sub.type || "Theory",
      category,
      department: dept?.name || "Academic Department",
      creditMode: resolvedCreditMode,
      isLocked,
      isOptionalSubject: Boolean(sub.is_optional_subject),
      prerequisites: [],
      prereqMet: true,
      description: `${sub.title} (${sub.credit} Credits • ${
        sub.type || "Theory"
      }) offered by the ${dept?.name || "Department"}.`,
      sections,
    };
  });
}

export const ADVISING_OFFERINGS: AdvisingCourse[] = [
  {
    code: "CSE-4101",
    title: "Artificial Intelligence & Machine Learning",
    credits: 3.0,
    type: "Theory",
    category: "Core Requirement",
    department: "Computer Science & Engineering",
    creditMode: "closed",
    isLocked: true,
    prerequisites: ["CSE-3101"],
    prereqMet: true,
    prereqGrade: "A",
    description: "Search algorithms, reinforcement learning, probabilistic reasoning, and deep neural network architectures.",
    sections: [
      {
        id: "cse-4101-sec-a",
        sectionName: "Section A",
        instructor: "Dr. Asif Rahman",
        days: ["Monday", "Wednesday"],
        timeSlot: "10:00 AM - 11:30 AM",
        startMinutes: 600,
        endMinutes: 690,
        room: "Room 402-A",
        totalSeats: 45,
        enrolledSeats: 38,
      },
      {
        id: "cse-4101-sec-b",
        sectionName: "Section B",
        instructor: "Prof. Mahmudul Hasan",
        days: ["Tuesday", "Thursday"],
        timeSlot: "01:00 PM - 02:30 PM",
        startMinutes: 780,
        endMinutes: 870,
        room: "Room 501",
        totalSeats: 45,
        enrolledSeats: 29,
      },
    ],
  },
  {
    code: "CSE-4102",
    title: "Machine Learning Sessional Lab",
    credits: 1.5,
    type: "Lab",
    category: "Core Requirement",
    department: "Computer Science & Engineering",
    creditMode: "closed",
    isLocked: true,
    prerequisites: ["CSE-3102"],
    prereqMet: true,
    prereqGrade: "A+",
    description: "Hands-on PyTorch modeling, dataset pipelines, hyperparameter tuning, and model deployment on GPU clusters.",
    sections: [
      {
        id: "cse-4102-sec-a",
        sectionName: "Section A",
        instructor: "Dr. Asif Rahman",
        days: ["Sunday"],
        timeSlot: "02:30 PM - 05:30 PM",
        startMinutes: 870,
        endMinutes: 1050,
        room: "Software Lab 3",
        totalSeats: 35,
        enrolledSeats: 32,
      },
      {
        id: "cse-4102-sec-b",
        sectionName: "Section B",
        instructor: "Farhan Tanvir",
        days: ["Tuesday"],
        timeSlot: "08:30 AM - 11:30 AM",
        startMinutes: 510,
        endMinutes: 690,
        room: "Software Lab 2",
        totalSeats: 35,
        enrolledSeats: 20,
      },
    ],
  },
  {
    code: "CSE-4109",
    title: "Distributed Systems & Cloud Computing",
    credits: 3.0,
    type: "Theory",
    category: "Core Requirement",
    department: "Computer Science & Engineering",
    creditMode: "closed",
    isLocked: true,
    prerequisites: ["CSE-3103"],
    prereqMet: true,
    prereqGrade: "A-",
    description: "Consensus protocols (Raft, Paxos), CAP theorem, distributed file systems, map-reduce architectures, and microservices.",
    sections: [
      {
        id: "cse-4109-sec-a",
        sectionName: "Section A",
        instructor: "Dr. Tariqul Islam",
        days: ["Monday", "Wednesday"],
        timeSlot: "01:00 PM - 02:30 PM",
        startMinutes: 780,
        endMinutes: 870,
        room: "Room 304",
        totalSeats: 50,
        enrolledSeats: 44,
      },
      {
        id: "cse-4109-sec-b",
        sectionName: "Section B",
        instructor: "Dr. Tariqul Islam",
        days: ["Tuesday", "Thursday"],
        timeSlot: "11:30 AM - 01:00 PM",
        startMinutes: 690,
        endMinutes: 780,
        room: "Room 304",
        totalSeats: 50,
        enrolledSeats: 31,
      },
    ],
  },
  {
    code: "CSE-4111",
    title: "Computer & Network Security",
    credits: 3.0,
    type: "Theory",
    category: "Major Elective",
    department: "Computer Science & Engineering",
    creditMode: "open",
    isLocked: false,
    prerequisites: ["CSE-3205"],
    prereqMet: true,
    prereqGrade: "B+",
    description: "Symmetric and asymmetric cryptography, public key infrastructure (PKI), TLS/SSL protocols, network vulnerability audits, and penetration testing.",
    sections: [
      {
        id: "cse-4111-sec-a",
        sectionName: "Section A",
        instructor: "Engr. Tanvir Ahmed",
        days: ["Monday", "Wednesday"],
        timeSlot: "11:30 AM - 01:00 PM",
        startMinutes: 690,
        endMinutes: 780,
        room: "Room 408",
        totalSeats: 40,
        enrolledSeats: 35,
      },
      {
        id: "cse-4111-sec-b",
        sectionName: "Section B",
        instructor: "Engr. Tanvir Ahmed",
        days: ["Tuesday", "Thursday"],
        timeSlot: "02:30 PM - 04:00 PM",
        startMinutes: 870,
        endMinutes: 960,
        room: "Room 408",
        totalSeats: 40,
        enrolledSeats: 18,
      },
    ],
  },
  {
    code: "CSE-4215",
    title: "Cloud Native DevOps & Container Orchestration",
    credits: 3.0,
    type: "Theory",
    category: "Major Elective",
    department: "Computer Science & Engineering",
    creditMode: "open",
    isLocked: false,
    prerequisites: ["CSE-3205"],
    prereqMet: true,
    prereqGrade: "A",
    description: "CI/CD pipeline automation, Docker containerization, Kubernetes cluster management, infrastructure-as-code (Terraform), and site reliability engineering.",
    sections: [
      {
        id: "cse-4215-sec-a",
        sectionName: "Section A",
        instructor: "Farhan Tanvir",
        days: ["Tuesday", "Thursday"],
        timeSlot: "10:00 AM - 11:30 AM",
        startMinutes: 600,
        endMinutes: 690,
        room: "Room 502",
        totalSeats: 45,
        enrolledSeats: 41,
      },
    ],
  },
  {
    code: "CSE-4221",
    title: "Natural Language Processing",
    credits: 3.0,
    type: "Theory",
    category: "Major Elective",
    department: "Computer Science & Engineering",
    creditMode: "open",
    isLocked: false,
    prerequisites: ["CSE-4101"],
    prereqMet: false, // Requires CSE-4101 concurrent/completed
    description: "Tokenization, language models, transformer architectures, attention mechanisms, fine-tuning LLMs, and semantic search.",
    sections: [
      {
        id: "cse-4221-sec-a",
        sectionName: "Section A",
        instructor: "Dr. Asif Rahman",
        days: ["Wednesday"],
        timeSlot: "02:30 PM - 05:30 PM",
        startMinutes: 870,
        endMinutes: 1050,
        room: "Room 405",
        totalSeats: 35,
        enrolledSeats: 12,
      },
    ],
  },
  {
    code: "ACT-2101",
    title: "Engineering Economics & Financial Accounting",
    credits: 3.0,
    type: "Theory",
    category: "Open Elective",
    department: "Business Administration",
    creditMode: "open",
    isLocked: false,
    prerequisites: [],
    prereqMet: true,
    description: "Cost-benefit analysis, depreciation methods, capital investment evaluation, cash flow accounting, and project financing.",
    sections: [
      {
        id: "act-2101-sec-a",
        sectionName: "Section A",
        instructor: "Nazia Rahman, MBA",
        days: ["Sunday", "Tuesday"],
        timeSlot: "11:30 AM - 01:00 PM",
        startMinutes: 690,
        endMinutes: 780,
        room: "BBA Hall 201",
        totalSeats: 60,
        enrolledSeats: 52,
      },
    ],
  },
];

/**
 * Detects schedule collisions between all selected sections.
 */
export function detectScheduleClashes(
  selectedItems: SelectedRegistrationItem[],
  offerings: AdvisingCourse[] = ADVISING_OFFERINGS
): AdvisingClash[] {
  const clashes: AdvisingClash[] = [];
  const sectionsList: {
    courseCode: string;
    courseTitle: string;
    section: CourseSection;
  }[] = [];

  for (const item of selectedItems) {
    const course = offerings.find((c) => c.code === item.courseCode);
    if (!course) continue;
    const section = course.sections.find((s) => s.id === item.sectionId);
    if (!section) continue;
    sectionsList.push({
      courseCode: course.code,
      courseTitle: course.title,
      section,
    });
  }

  for (let i = 0; i < sectionsList.length; i++) {
    for (let j = i + 1; j < sectionsList.length; j++) {
      const a = sectionsList[i];
      const b = sectionsList[j];

      // Check common days
      const commonDays = a.section.days.filter((d) => b.section.days.includes(d));
      if (commonDays.length === 0) continue;

      // Check time overlap: (startA < endB) && (endA > startB)
      const overlaps =
        a.section.startMinutes < b.section.endMinutes &&
        a.section.endMinutes > b.section.startMinutes;

      if (overlaps) {
        clashes.push({
          courseA: `${a.courseCode} (${a.section.sectionName})`,
          sectionA: a.section.timeSlot,
          courseB: `${b.courseCode} (${b.section.sectionName})`,
          sectionB: b.section.timeSlot,
          day: commonDays.join(" & "),
          timeSlot: `${a.section.timeSlot} vs ${b.section.timeSlot}`,
        });
      }
    }
  }

  return clashes;
}
