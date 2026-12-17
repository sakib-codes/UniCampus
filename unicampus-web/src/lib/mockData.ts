import {
  Profile,
  Department,
  Semester,
  Subject,
  ClassRoutine,
  Notice,
  PaymentTransaction,
  TeacherWage,
  OrdinalSemesterName,
} from '@/types/admin';

export const ORDINAL_SEMESTERS: OrdinalSemesterName[] = [
  '1st Semester',
  '2nd Semester',
  '3rd Semester',
  '4th Semester',
  '5th Semester',
  '6th Semester',
  '7th Semester',
  '8th Semester',
];

export const INITIAL_DEPARTMENTS: Department[] = [];

export const INITIAL_SEMESTERS: Semester[] = [];

export const INITIAL_SUBJECTS: Subject[] = [];

export const INITIAL_PROFILES: Profile[] = [];

export const INITIAL_ROUTINES: ClassRoutine[] = [];

export const INITIAL_NOTICES: Notice[] = [];

export const INITIAL_TRANSACTIONS: PaymentTransaction[] = [];

export const INITIAL_TEACHER_WAGES: TeacherWage[] = [];
