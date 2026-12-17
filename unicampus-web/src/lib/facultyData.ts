/**
 * UniCampus Institutional Faculty & Leadership Directory Data
 * Contains comprehensive profiles for Board Chairman, Principal, Vice Principal,
 * and Department-wise Academic Faculty across CSE, EEE, BBA, Pharmacy, Mathematics, and English.
 */

import type { Department, Profile, Subject } from '@/types/admin';

export type FacultyCategory = 'leadership' | 'academic';

export type FacultyStatus = 
  | 'In Office' 
  | 'In Class' 
  | 'In Meeting' 
  | 'Online Consultation' 
  | 'On Leave';

export interface FacultyCourse {
  code: string;
  title: string;
  credit: number;
  enrollment: number;
}

export interface FacultyConsultation {
  day: string;
  time: string;
  room: string;
}

export interface FacultyMember {
  id: string;
  name: string;
  honorificTitle?: string;
  facultyCode: string;
  role: string;
  designationCategory: 'Chairman' | 'Principal' | 'Vice Principal' | 'Dean' | 'Head of Department' | 'Professor' | 'Associate Professor' | 'Assistant Professor' | 'Senior Lecturer' | 'Lecturer' | 'Visiting Professor';
  category: FacultyCategory;
  isLeadership?: boolean;
  department: string;
  departmentCode: string;
  office: string;
  email: string;
  phone: string;
  status: FacultyStatus;
  avatar: string;
  bio: string;
  qualifications: string[];
  executivePortfolios?: string[];
  courses: FacultyCourse[];
  consultations: FacultyConsultation[];
}

export const FACULTY_MEMBERS: FacultyMember[] = [];

/**
 * Converts live approved teacher profiles from Supabase into rich FacultyMember cards
 */
export function buildLiveFacultyDirectory(
  profiles: Profile[],
  departments: Department[],
  subjects: Subject[]
): FacultyMember[] {
  const deptMap = new Map(departments.map((d) => [d.id, d]));

  return profiles
    .filter(
      (p) =>
        p.role === 'teacher' &&
        p.is_approved &&
        p.account_status !== 'rejected' &&
        p.account_status !== 'suspended'
    )
    .map((p, idx) => {
      const dept = deptMap.get(p.department_id);
      const deptCode = (
        dept?.code ||
        p.department_id?.replace(/^dept-/i, '') ||
        'GEN'
      ).toUpperCase();
      const deptName = p.department_name || dept?.name || 'Academic Department';

      const isHod = departments.some(
        (d) =>
          d.head_teacher_id === p.id ||
          (d.head_teacher_name &&
            d.head_teacher_name.trim().toLowerCase() === p.full_name.trim().toLowerCase())
      );

      const qual = p.teacher_qualifications;
      const rawDesignation = qual?.designation || (isHod ? 'Head of Department' : 'Assistant Professor');
      const designationCategory: FacultyMember['designationCategory'] = isHod
        ? 'Head of Department'
        : rawDesignation.includes('Associate')
        ? 'Associate Professor'
        : rawDesignation.includes('Assistant')
        ? 'Assistant Professor'
        : rawDesignation.includes('Professor')
        ? 'Professor'
        : 'Lecturer';

      const matchedSubjects = subjects.filter(
        (s) =>
          s.assigned_teacher_id === p.id ||
          (s.assigned_teacher_name &&
            s.assigned_teacher_name.trim().toLowerCase() === p.full_name.trim().toLowerCase())
      );

      const courses: FacultyCourse[] = matchedSubjects.map((s) => ({
        code: s.code,
        title: s.title,
        credit: s.credit,
        enrollment: 40,
      }));

      const qualificationsList: string[] = [];
      if (qual?.postgrad_degree) {
        qualificationsList.push(
          `${qual.postgrad_degree}${qual.postgrad_university ? ` — ${qual.postgrad_university}` : ''}${qual.postgrad_year ? ` (${qual.postgrad_year})` : ''}`
        );
      }
      if (qual?.undergrad_degree) {
        qualificationsList.push(
          `${qual.undergrad_degree}${qual.undergrad_university ? ` — ${qual.undergrad_university}` : ''}${qual.undergrad_year ? ` (${qual.undergrad_year})` : ''}`
        );
      }
      if (qualificationsList.length === 0) {
        qualificationsList.push(`${qual?.highest_degree || 'M.Sc. / Ph.D.'} in ${deptName}`);
      }

      const officeRoom =
        p.office_room ||
        (dept?.office ? `${dept.office}` : `${deptCode} Academic Wing, Room ${301 + idx}`);

      const validStatuses: FacultyStatus[] = [
        'In Office',
        'In Class',
        'In Meeting',
        'Online Consultation',
        'On Leave',
      ];
      const liveStatus: FacultyStatus = validStatuses.includes(
        p.availability_status as FacultyStatus
      )
        ? (p.availability_status as FacultyStatus)
        : 'In Office';

      return {
        id: p.id,
        name: p.full_name,
        honorificTitle: isHod ? `${rawDesignation} & HOD (${deptCode})` : rawDesignation,
        facultyCode: p.teacher_code || `FAC-${deptCode}-${String(idx + 1).padStart(3, '0')}`,
        role: isHod
          ? `${rawDesignation} & Head of Department (${deptCode})`
          : `${rawDesignation}, ${deptName}`,
        designationCategory,
        category: 'academic',
        isLeadership: isHod,
        department: deptName,
        departmentCode: deptCode,
        office: officeRoom,
        email: p.email,
        phone: p.phone || 'Not provided',
        status: liveStatus,
        avatar: p.avatar_url || '',
        bio:
          p.bio ||
          `${p.full_name} serves as ${rawDesignation} in the ${deptName}${
            qual?.specialization ? `, specializing in ${qual.specialization}` : ''
          }.`,
        qualifications: qualificationsList,
        executivePortfolios: isHod
          ? [`Head of Department (${deptCode})`, `${deptName} Curriculum Committee`]
          : undefined,
        courses,
        consultations: [
          {
            day: p.office_hours ? 'Office Hours' : 'Sunday & Tuesday',
            time: p.office_hours || '02:00 PM - 04:00 PM',
            room: officeRoom,
          },
        ],
      };
    });
}

/**
 * Quick helper to find a faculty member by ID, teacher_code, or alias
 */
export function getFacultyById(
  id: string,
  options?: {
    isDemoMode?: boolean;
    profiles?: Profile[];
    departments?: Department[];
    subjects?: Subject[];
  }
): FacultyMember | undefined {
  if (!id) return undefined;

  if (options && !options.isDemoMode && options.profiles) {
    const liveList = buildLiveFacultyDirectory(
      options.profiles,
      options.departments || [],
      options.subjects || []
    );
    const liveMatch = liveList.find(
      (m) =>
        m.id === id ||
        m.facultyCode.toLowerCase() === id.toLowerCase()
    );
    if (liveMatch) return liveMatch;
  }

  // Direct match in canonical demo dataset
  const found = FACULTY_MEMBERS.find(
    (m) => m.id === id || m.facultyCode.toLowerCase() === id.toLowerCase()
  );
  if (found) return found;

  // Numerical aliases for leadership
  if (id === '101') return FACULTY_MEMBERS.find((m) => m.id === 'lead-chairman');
  if (id === '102') return FACULTY_MEMBERS.find((m) => m.id === 'lead-principal');
  if (id === '103') return FACULTY_MEMBERS.find((m) => m.id === 'lead-vp');

  return undefined;
}

