import { 
  AcademicProgram,
  Profile, 
  Department, 
  DepartmentBillingModel,
  DepartmentCreditMode,
  InstitutionPresetKey,
  Subject, 
  SubjectCreditMode,
  ClassRoutine, 
  Notice, 
  PaymentTransaction, 
  TeacherWage, 
  PaymentMethod,
  Semester,
  OrdinalSemesterName,
  AuditLogItem,
  GradebookPolicy
} from '@/types/admin';
import {
  BANGLADESH_PROGRAM_SEED_TEMPLATES,
  BUILT_IN_ACADEMIC_PROGRAMS,
  INSTITUTION_PRESETS,
} from '@/lib/academicPrograms';
import { 
  INITIAL_PROFILES, 
  INITIAL_DEPARTMENTS, 
  INITIAL_SEMESTERS, 
  INITIAL_SUBJECTS, 
  INITIAL_ROUTINES, 
  INITIAL_NOTICES, 
  INITIAL_TRANSACTIONS, 
  INITIAL_TEACHER_WAGES,
} from '@/lib/mockData';
import {
  clampProgramSemesters,
  DEFAULT_PROGRAM_SEMESTERS,
  getOrdinalSemesterName,
  getSemestersForCount,
} from '@/lib/canonicalCampus';
import {
  ADMIN_SETTINGS_STORAGE_KEY,
  ADMIN_SETTINGS_UPDATED_EVENT,
  readAdminSettings,
  saveAdminSettings,
} from '@/lib/adminSettings';
import { getSupabaseClient } from '@/lib/supabase/client';
import { generateClientUuid, isUuid, supabaseSyncBridge } from '@/lib/supabase/syncBridge';
import {
  generateStudentAcademicId,
  generateTeacherAcademicId,
  renderAcademicIdFromPattern,
} from '@/lib/academicIdGenerator';

const ADMIN_SCHEMA_VERSION = 'v4-blank';
const SCHEMA_VERSION_KEY = 'unicampus_admin_schema_version';

export const PROGRAMS_UPDATED_EVENT = 'unicampus:programs-updated';

const STORAGE_KEYS = {
  PROGRAMS: 'unicampus_admin_programs',
  PROFILES: 'unicampus_admin_profiles',
  DEPARTMENTS: 'unicampus_admin_departments',
  SEMESTERS: 'unicampus_admin_semesters',
  SUBJECTS: 'unicampus_admin_subjects',
  ROUTINES: 'unicampus_admin_routines',
  NOTICES: 'unicampus_admin_notices',
  TRANSACTIONS: 'unicampus_admin_transactions',
  WAGES: 'unicampus_admin_wages',
  AUDIT_LOGS: 'unicampus_admin_audit_logs',
  GRADEBOOK_POLICIES: 'unicampus_admin_gradebook_policies',
};

const INITIAL_AUDIT_LOGS: AuditLogItem[] = [];

const INITIAL_GRADEBOOK_POLICIES: Record<string, GradebookPolicy> = {};

let schemaChecked = false;

function ensureSchemaVersion(): void {
  if (typeof window === 'undefined' || schemaChecked) return;
  try {
    if (localStorage.getItem(SCHEMA_VERSION_KEY) !== ADMIN_SCHEMA_VERSION) {
      Object.values(STORAGE_KEYS).forEach((k) => localStorage.removeItem(k));
      localStorage.setItem(SCHEMA_VERSION_KEY, ADMIN_SCHEMA_VERSION);
    }
    schemaChecked = true;
  } catch (e) {
    console.error('Error verifying admin schema version:', e);
  }
}

function getStoredItem<T>(key: string, fallback: T): T {
  const effectiveFallback = supabaseSyncBridge.isLive()
    ? ((Array.isArray(fallback) ? [] : {}) as T)
    : fallback;
  if (typeof window === 'undefined') return effectiveFallback;
  ensureSchemaVersion();
  try {
    const raw = localStorage.getItem(key);
    if (!raw) return effectiveFallback;
    return JSON.parse(raw);
  } catch (e) {
    console.error(`Error loading ${key} from storage:`, e);
    return effectiveFallback;
  }
}

function setStoredItem<T>(key: string, data: T): void {
  if (typeof window === 'undefined') return;
  ensureSchemaVersion();
  try {
    localStorage.setItem(key, JSON.stringify(data));
  } catch (e) {
    console.error(`Error saving ${key} to storage:`, e);
  }
}

class AdminService {
  private hydratePromise: Promise<boolean> | null = null;
  private lastHydratedAt = 0;
  private readonly hydrateCooldownMs = 60_000;
  private realtimeSubscribed = false;
  private realtimeChannel: ReturnType<
    NonNullable<ReturnType<typeof getSupabaseClient>>['channel']
  > | null = null;
  private realtimeThrottleTimer: ReturnType<typeof setTimeout> | null = null;

  /**
   * Hydrates local reactive cache with live Supabase Postgres rows across all
   * institutional tables while preserving demo metadata & offline fallback.
   */
  async hydrateFromSupabase(force: boolean = false): Promise<boolean> {
    if (typeof window === 'undefined' || !supabaseSyncBridge.isLive()) return false;
    if (force) {
      this.lastHydratedAt = 0;
    } else if (
      this.lastHydratedAt > 0 &&
      Date.now() - this.lastHydratedAt < this.hydrateCooldownMs
    ) {
      return true;
    }
    if (this.hydratePromise && !force) return this.hydratePromise;

    this.hydratePromise = (async () => {
      try {
        if (force) {
          supabaseSyncBridge.invalidate();
        }
        const ownProfile = await supabaseSyncBridge.getCurrentSessionProfile();
        const isVerifiedStaff = Boolean(
          ownProfile &&
            (ownProfile.role === 'admin' || ownProfile.role === 'teacher') &&
            ownProfile.is_approved &&
            ownProfile.account_status !== 'suspended' &&
            ownProfile.account_status !== 'rejected'
        );

        const profilesPromise: Promise<Profile[]> = !ownProfile
          ? Promise.resolve([])
          : isVerifiedStaff
            ? supabaseSyncBridge.fetchAllProfiles()
            : supabaseSyncBridge.fetchCampusDirectory().then((dir) => {
                const merged = new Map<string, Profile>();
                merged.set(ownProfile.id, ownProfile);
                for (const row of dir) {
                  if (row.id === ownProfile.id) {
                    merged.set(row.id, { ...row, ...ownProfile });
                  } else {
                    merged.set(row.id, row);
                  }
                }
                return Array.from(merged.values());
              });

        const [
          livePrograms,
          liveDepts,
          liveSemesters,
          liveSubjects,
          liveProfiles,
          liveNotices,
          liveRoutines,
          livePayments,
          liveWages,
          liveGradebookPolicies,
          liveAuditLogs,
          liveSystemSettings,
        ] = await Promise.all([
          supabaseSyncBridge.fetchAcademicPrograms(() => BUILT_IN_ACADEMIC_PROGRAMS),
          supabaseSyncBridge.fetchDepartments(() => []),
          supabaseSyncBridge.fetchSemesters(() => []),
          supabaseSyncBridge.fetchSubjects(undefined, () => []),
          profilesPromise,
          supabaseSyncBridge.fetchNotices<Notice>(() => []),
          supabaseSyncBridge.fetchRoutineSlots<ClassRoutine>(() => []),
          supabaseSyncBridge.fetchFinanceTransactions<PaymentTransaction>(() => []),
          supabaseSyncBridge.fetchTeacherWages(() => []),
          supabaseSyncBridge.fetchGradebookPolicies(() => ({})),
          supabaseSyncBridge.fetchAuditLogs(() => []),
          supabaseSyncBridge.fetchSystemSettings(() => null),
        ]);

        setStoredItem(
          STORAGE_KEYS.PROGRAMS,
          livePrograms.length > 0 ? livePrograms : BUILT_IN_ACADEMIC_PROGRAMS
        );
        setStoredItem(STORAGE_KEYS.DEPARTMENTS, liveDepts);
        setStoredItem(STORAGE_KEYS.SEMESTERS, liveSemesters);
        setStoredItem(STORAGE_KEYS.SUBJECTS, liveSubjects);
        setStoredItem(STORAGE_KEYS.PROFILES, liveProfiles);
        setStoredItem(STORAGE_KEYS.NOTICES, liveNotices);
        setStoredItem(STORAGE_KEYS.ROUTINES, liveRoutines);
        setStoredItem(STORAGE_KEYS.TRANSACTIONS, livePayments);
        setStoredItem(STORAGE_KEYS.WAGES, liveWages);
        setStoredItem(STORAGE_KEYS.GRADEBOOK_POLICIES, liveGradebookPolicies);
        setStoredItem(STORAGE_KEYS.AUDIT_LOGS, liveAuditLogs);

        if (liveSystemSettings) {
          const currentLocal = readAdminSettings();
          setStoredItem(ADMIN_SETTINGS_STORAGE_KEY, {
            ...currentLocal,
            ...liveSystemSettings,
          });
          window.dispatchEvent(new Event(ADMIN_SETTINGS_UPDATED_EVENT));
        }

        window.dispatchEvent(new Event(PROGRAMS_UPDATED_EVENT));
        window.dispatchEvent(new Event('unicampus:departments-updated'));
        window.dispatchEvent(new Event('unicampus:profiles-updated'));
        window.dispatchEvent(new Event('unicampus:notices-updated'));
        window.dispatchEvent(new Event('unicampus:routines-updated'));
        window.dispatchEvent(new Event('unicampus:finance-updated'));
        window.dispatchEvent(new Event('unicampus:gradebook-policy-updated'));
        window.dispatchEvent(new Event('unicampus:audit-updated'));
        this.lastHydratedAt = Date.now();
        return true;
      } catch {
        return false;
      } finally {
        this.hydratePromise = null;
      }
    })();

    return this.hydratePromise;
  }

  /**
   * Subscribes once to Supabase Realtime Postgres changes so updates made by
   * Admins/Faculty immediately propagate across open Student & Teacher tabs.
   */
  subscribeRealtime(): void {
    if (typeof window === 'undefined' || !supabaseSyncBridge.isLive() || this.realtimeSubscribed) {
      return;
    }
    const client = getSupabaseClient();
    if (!client) return;

    this.realtimeSubscribed = true;
    const scheduleRefresh = () => {
      if (this.realtimeThrottleTimer) return;
      this.realtimeThrottleTimer = setTimeout(() => {
        this.realtimeThrottleTimer = null;
        void this.hydrateFromSupabase(true);
      }, 600);
    };

    this.realtimeChannel = client
      .channel('unicampus-live-sync')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'academic_programs' }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'departments' }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'semesters' }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'subjects' }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'profiles' }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'notices' }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'class_routines' }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'payments' }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'student_invoices' }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'teacher_wages' }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'gradebook_policies' }, scheduleRefresh)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'system_settings' }, scheduleRefresh)
      .subscribe();
  }

  disconnectRealtime(): void {
    if (this.realtimeThrottleTimer) {
      clearTimeout(this.realtimeThrottleTimer);
      this.realtimeThrottleTimer = null;
    }
    const ch = this.realtimeChannel;
    this.realtimeChannel = null;
    this.realtimeSubscribed = false;
    this.lastHydratedAt = 0;
    this.hydratePromise = null;
    if (ch) {
      const client = getSupabaseClient();
      if (client) {
        try {
          void client.removeChannel(ch);
        } catch {
          // ignore
        }
      }
    }
  }

  clearSessionCache(): void {
    this.disconnectRealtime();
    supabaseSyncBridge.invalidate();
    if (typeof window === 'undefined') return;
    try {
      const sensitiveKeys = [
        STORAGE_KEYS.PROFILES,
        STORAGE_KEYS.TRANSACTIONS,
        STORAGE_KEYS.WAGES,
        STORAGE_KEYS.AUDIT_LOGS,
        STORAGE_KEYS.GRADEBOOK_POLICIES,
        STORAGE_KEYS.NOTICES,
        STORAGE_KEYS.ROUTINES,
      ];
      for (const key of sensitiveKeys) {
        localStorage.removeItem(key);
      }

      const toRemove: string[] = [];
      for (let i = 0; i < localStorage.length; i++) {
        const key = localStorage.key(i);
        if (!key || key === ADMIN_SETTINGS_STORAGE_KEY) continue;
        if (
          key.startsWith('unicampus:messenger-v2:') ||
          key === 'unicampus:all-student-grades' ||
          key === 'unicampus:course-advising' ||
          key === 'unicampus:course-lessons-v1' ||
          key.startsWith('unicampus:saved-materials:')
        ) {
          toRemove.push(key);
        }
      }
      for (const key of toRemove) {
        localStorage.removeItem(key);
      }
    } catch {
      // ignore storage errors
    }
  }

  // ===================== ACADEMIC PROGRAMS & PRESETS =====================
  getPrograms(): AcademicProgram[] {
    if (typeof window === 'undefined') return BUILT_IN_ACADEMIC_PROGRAMS;
    ensureSchemaVersion();
    try {
      const raw = localStorage.getItem(STORAGE_KEYS.PROGRAMS);
      if (!raw) return BUILT_IN_ACADEMIC_PROGRAMS;
      const parsed = JSON.parse(raw) as AcademicProgram[];
      if (!Array.isArray(parsed) || parsed.length === 0) {
        return BUILT_IN_ACADEMIC_PROGRAMS;
      }
      return [...parsed].sort((a, b) => (a.sort_order ?? 10) - (b.sort_order ?? 10));
    } catch {
      return BUILT_IN_ACADEMIC_PROGRAMS;
    }
  }

  getEnabledPrograms(): AcademicProgram[] {
    return this.getPrograms().filter((p) => p.is_enabled);
  }

  getProgramByIdOrSlug(idOrSlug?: string | null): AcademicProgram | undefined {
    if (!idOrSlug) return undefined;
    const normalized = idOrSlug.trim().toLowerCase();
    return this.getPrograms().find(
      (p) => p.id.toLowerCase() === normalized || p.slug.toLowerCase() === normalized
    );
  }

  toggleProgram(
    idOrSlug: string,
    isEnabled: boolean,
    actorName: string = 'Super Admin'
  ): AcademicProgram[] {
    const programs = this.getPrograms();
    const target = programs.find((p) => p.id === idOrSlug || p.slug === idOrSlug);
    if (!target) return programs;

    const updated = programs.map((p) =>
      p.id === target.id
        ? { ...p, is_enabled: isEnabled, updated_at: new Date().toISOString() }
        : p
    );
    setStoredItem(STORAGE_KEYS.PROGRAMS, updated);
    this.logAction({
      category: 'Curriculum',
      title: `Program ${isEnabled ? 'Enabled' : 'Disabled'}`,
      description: `${isEnabled ? 'Activated' : 'Deactivated'} ${target.name} (${target.slug}).`,
      actor_name: actorName,
      iconBg: isEnabled ? 'bg-success-light' : 'bg-surface-2',
      iconColor: isEnabled ? 'text-success' : 'text-fg-muted',
    });
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event(PROGRAMS_UPDATED_EVENT));
    }
    void supabaseSyncBridge.updateAcademicProgram(
      isUuid(target.id) ? target.id : target.slug,
      { is_enabled: isEnabled }
    );
    return updated;
  }

  updateProgram(
    idOrSlug: string,
    updates: Partial<AcademicProgram>,
    actorName: string = 'Super Admin'
  ): AcademicProgram[] {
    const programs = this.getPrograms();
    const target = programs.find((p) => p.id === idOrSlug || p.slug === idOrSlug);
    if (!target) return programs;

    const updated = programs.map((p) =>
      p.id === target.id
        ? {
            ...p,
            ...updates,
            id: p.id,
            slug: p.slug,
            updated_at: new Date().toISOString(),
          }
        : p
    );
    setStoredItem(STORAGE_KEYS.PROGRAMS, updated);
    this.logAction({
      category: 'Curriculum',
      title: 'Program Rules Updated',
      description: `Updated academic & credit configuration for ${target.name}.`,
      actor_name: actorName,
    });
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event(PROGRAMS_UPDATED_EVENT));
    }
    void supabaseSyncBridge.updateAcademicProgram(
      isUuid(target.id) ? target.id : target.slug,
      updates
    );
    return updated;
  }

  createCustomProgram(
    data: Omit<AcademicProgram, 'id' | 'is_built_in' | 'created_at' | 'updated_at'>,
    actorName: string = 'Super Admin'
  ): AcademicProgram {
    const programs = this.getPrograms();
    const isLive = supabaseSyncBridge.isLive();
    const safeSlug = data.slug
      .trim()
      .toLowerCase()
      .replace(/[^a-z0-9_]+/g, '_')
      .replace(/^_+|_+$/g, '') || `custom_${Date.now()}`;

    const now = new Date().toISOString();
    const created: AcademicProgram = {
      ...data,
      id: isLive ? generateClientUuid() : `prog-${safeSlug}-${Date.now().toString().slice(-4)}`,
      slug: programs.some((p) => p.slug === safeSlug)
        ? `${safeSlug}_${Date.now().toString().slice(-3)}`
        : safeSlug,
      is_built_in: false,
      created_at: now,
      updated_at: now,
    };

    const updated = [...programs, created];
    setStoredItem(STORAGE_KEYS.PROGRAMS, updated);
    this.logAction({
      category: 'Curriculum',
      title: 'Custom Program Created',
      description: `Created custom program "${created.name}" (${created.term_labels.length} terms, ${created.default_credit_mode} credit).`,
      actor_name: actorName,
    });
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event(PROGRAMS_UPDATED_EVENT));
    }
    void supabaseSyncBridge.upsertAcademicProgram(created).then((inserted) => {
      if (inserted && inserted.id !== created.id) {
        const latest = this.getPrograms().map((p) =>
          p.slug === created.slug ? { ...p, id: inserted.id } : p
        );
        setStoredItem(STORAGE_KEYS.PROGRAMS, latest);
        window.dispatchEvent(new Event(PROGRAMS_UPDATED_EVENT));
      }
    });
    return created;
  }

  applyInstitutionPreset(
    presetKey: InstitutionPresetKey,
    actorName: string = 'Super Admin'
  ): AcademicProgram[] {
    const preset = INSTITUTION_PRESETS[presetKey];
    if (!preset) return this.getPrograms();

    const enabledSet = new Set(preset.enabledProgramSlugs);
    const now = new Date().toISOString();
    const programs = this.getPrograms();
    const updated = programs.map((p) => {
      const shouldEnable = enabledSet.has(p.slug);
      if (p.is_enabled === shouldEnable) return p;
      return { ...p, is_enabled: shouldEnable, updated_at: now };
    });

    setStoredItem(STORAGE_KEYS.PROGRAMS, updated);
    const currentSettings = readAdminSettings();
    saveAdminSettings(
      {
        ...currentSettings,
        institutionPreset: presetKey,
      },
      actorName
    );

    this.logAction({
      category: 'Curriculum',
      title: 'Institution Preset Applied',
      description: `Switched campus structure to "${preset.label}" (${preset.enabledProgramSlugs.join(', ')}).`,
      actor_name: actorName,
    });
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event(PROGRAMS_UPDATED_EVENT));
    }

    for (const p of updated) {
      void supabaseSyncBridge.updateAcademicProgram(
        isUuid(p.id) ? p.id : p.slug,
        { is_enabled: p.is_enabled }
      );
    }
    return updated;
  }

  seedBangladeshProgramTemplate(
    programSlug: string,
    options?: { includeSubjects?: boolean; actorName?: string }
  ): { createdDepartments: Department[]; createdSubjects: Subject[] } {
    const template = BANGLADESH_PROGRAM_SEED_TEMPLATES[programSlug];
    if (!template) return { createdDepartments: [], createdSubjects: [] };

    const includeSubjects = options?.includeSubjects ?? true;
    const actorName = options?.actorName || 'Super Admin';
    const program = this.getProgramByIdOrSlug(programSlug);
    const existingDepts = this.getDepartments();
    const existingCodes = new Set(existingDepts.map((d) => d.code.toUpperCase()));

    const createdDepartments: Department[] = [];
    const createdSubjects: Subject[] = [];

    for (const unit of template.units) {
      let targetDept = existingDepts.find(
        (d) => d.code.toUpperCase() === unit.code.toUpperCase()
      );
      if (!targetDept && !existingCodes.has(unit.code.toUpperCase())) {
        targetDept = this.createDepartment({
          program_id: program?.id ?? null,
          name: unit.name,
          code: unit.code,
          head_teacher_id: null,
          head_teacher_name: 'Unassigned',
          office: unit.office,
          status: 'Accredited • Active',
          faculty: unit.faculty,
          color: unit.color,
          total_semesters: unit.termLabels.length,
          credit_mode: unit.credit_mode ?? 'inherit',
          billing_model: unit.billing_model ?? 'inherit',
          monthly_tuition_fee: unit.monthly_tuition_fee ?? null,
          termLabels: unit.termLabels,
        });
        existingCodes.add(unit.code.toUpperCase());
        createdDepartments.push(targetDept);
      }

      if (targetDept && includeSubjects) {
        const existingSubCodes = new Set(
          this.getSubjects(targetDept.id).map((s) => s.code.toUpperCase())
        );
        const deptSemesters = this.getSemesters(targetDept.id);
        for (const sub of unit.subjects) {
          if (existingSubCodes.has(sub.code.toUpperCase())) continue;
          const semMatch = deptSemesters.find(
            (s) => s.name.toLowerCase() === sub.termName.toLowerCase()
          );
          const createdSub = this.createSubject({
            department_id: targetDept.id,
            semester_id: semMatch?.id || sub.termName,
            semester_name: sub.termName,
            code: sub.code,
            title: sub.title,
            credit: sub.credit,
            type: sub.type,
            credit_mode: sub.credit_mode ?? 'closed',
            is_optional_subject: Boolean(sub.is_optional_subject ?? false),
          });
          existingSubCodes.add(sub.code.toUpperCase());
          createdSubjects.push(createdSub);
        }
      }
    }

    if (createdDepartments.length > 0 || createdSubjects.length > 0) {
      this.logAction({
        category: 'Curriculum',
        title: 'Starter Curriculum Provisioned',
        description: `Provisioned ${createdDepartments.length} academic units and ${createdSubjects.length} NCTB starter subjects for ${program?.short_label || programSlug}.`,
        actor_name: actorName,
      });
    }

    return { createdDepartments, createdSubjects };
  }

  // ===================== PROFILES =====================
  getProfiles(): Profile[] {
    return getStoredItem<Profile[]>(
      STORAGE_KEYS.PROFILES,
      supabaseSyncBridge.isLive() ? [] : INITIAL_PROFILES
    );
  }

  approveProfile(id: string, actorName: string = 'Academic Administration'): Profile[] {
    const profiles = this.getProfiles();
    const target = profiles.find((p) => p.id === id);
    const updated = profiles.map((p) =>
      p.id === id
        ? {
            ...p,
            is_approved: true,
            account_status: 'active' as const,
            rejection_reason: null,
            reviewed_at: new Date().toISOString(),
            reviewed_by: actorName,
          }
        : p
    );
    setStoredItem(STORAGE_KEYS.PROFILES, updated);
    if (target) {
      this.logAction({
        category: 'Access',
        title: 'Registration Approved',
        description: `Approved ${target.role} registration for ${target.full_name} (${target.student_id || target.teacher_code || target.email}).`,
        actor_name: actorName,
        department_id: target.department_id,
        department_name: target.department_name,
      });
    }
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:profiles-updated'));
    }
    void supabaseSyncBridge.updateProfileStatus(id, {
      is_approved: true,
      account_status: 'active',
      rejection_reason: null,
      reviewed_at: new Date().toISOString(),
      reviewed_by: actorName,
    });
    return updated;
  }

  suspendProfile(id: string): Profile[] {
    const profiles = this.getProfiles();
    const updated = profiles.map((p) => (p.id === id ? { ...p, is_approved: false, account_status: 'suspended' as const } : p));
    setStoredItem(STORAGE_KEYS.PROFILES, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:profiles-updated'));
    }
    void supabaseSyncBridge.updateProfileStatus(id, {
      is_approved: false,
      account_status: 'suspended',
    });
    return updated;
  }

  reactivateProfile(id: string): Profile[] {
    const profiles = this.getProfiles();
    const updated = profiles.map((p) => (p.id === id ? { ...p, is_approved: true, account_status: 'active' as const } : p));
    setStoredItem(STORAGE_KEYS.PROFILES, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:profiles-updated'));
    }
    void supabaseSyncBridge.updateProfileStatus(id, {
      is_approved: true,
      account_status: 'active',
    });
    return updated;
  }

  assignCourseToTeacher(teacherId: string, courseCode: string): Profile[] {
    const profiles = this.getProfiles();
    let nextAssigned: string[] | null = null;
    const updated = profiles.map((p) => {
      if (p.id !== teacherId) return p;
      const assigned = ((p as unknown as Record<string, unknown>).assigned_courses as string[]) || [];
      if (assigned.includes(courseCode)) {
        nextAssigned = assigned;
        return p;
      }
      nextAssigned = [...assigned, courseCode];
      return { ...p, assigned_courses: nextAssigned };
    });
    setStoredItem(STORAGE_KEYS.PROFILES, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:profiles-updated'));
    }
    if (nextAssigned) {
      void supabaseSyncBridge.updateProfileDetails(teacherId, {
        assigned_courses: nextAssigned,
      });
    }
    return updated;
  }

  rejectProfile(
    id: string,
    reason: string = 'Application requires correction before verification.',
    actorName: string = 'Academic Administration'
  ): Profile[] {
    const profiles = this.getProfiles();
    const target = profiles.find((p) => p.id === id);
    const trimmedReason = reason.trim() || 'Application requires correction before verification.';
    const updated = profiles.map((p) =>
      p.id === id
        ? {
            ...p,
            is_approved: false,
            account_status: 'rejected' as const,
            rejection_reason: trimmedReason,
            reviewed_at: new Date().toISOString(),
            reviewed_by: actorName,
          }
        : p
    );
    setStoredItem(STORAGE_KEYS.PROFILES, updated);
    if (target) {
      this.logAction({
        category: 'Access',
        title: 'Registration Rejected',
        description: `Rejected ${target.full_name} (${target.email}): "${trimmedReason}"`,
        actor_name: actorName,
        department_id: target.department_id,
        department_name: target.department_name,
      });
    }
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:profiles-updated'));
    }
    void supabaseSyncBridge.updateProfileStatus(id, {
      is_approved: false,
      account_status: 'rejected',
      rejection_reason: trimmedReason,
      reviewed_at: new Date().toISOString(),
      reviewed_by: actorName,
    });
    return updated;
  }

  getProfileByEmail(email: string): Profile | undefined {
    const normalized = email.trim().toLowerCase();
    if (!normalized) return undefined;
    return this.getProfiles().find((p) => p.email.trim().toLowerCase() === normalized);
  }

  resubmitProfile(id: string, updates: Partial<Profile>): Profile | null {
    const profiles = this.getProfiles();
    let resubmitted: Profile | null = null;
    const updated = profiles.map((p) => {
      if (p.id !== id) return p;
      resubmitted = {
        ...p,
        ...updates,
        is_approved: false,
        account_status: 'pending' as const,
        rejection_reason: null,
        reviewed_at: null,
        reviewed_by: null,
      };
      return resubmitted;
    });
    if (!resubmitted) return null;
    setStoredItem(STORAGE_KEYS.PROFILES, updated);
    const finalProfile = resubmitted as Profile;
    this.logAction({
      category: 'Access',
      title: 'Application Resubmitted',
      description: `${finalProfile.full_name} (${finalProfile.email}) updated their dossier and re-applied for verification.`,
      actor_name: finalProfile.full_name,
      department_id: finalProfile.department_id,
      department_name: finalProfile.department_name,
    });
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:profiles-updated'));
    }
    return finalProfile;
  }

  deleteProfile(id: string, actorName: string = 'Admin'): Profile[] {
    const profiles = this.getProfiles();
    const target = profiles.find((p) => p.id === id);
    const updated = profiles.filter((p) => p.id !== id);
    setStoredItem(STORAGE_KEYS.PROFILES, updated);
    if (target) {
      this.logAction({
        category: 'Access',
        title: 'Account Permanently Deleted',
        description: `Removed ${target.role} account ${target.full_name} (${target.email}).`,
        actor_name: actorName,
        department_id: target.department_id,
        department_name: target.department_name,
      });
    }
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:profiles-updated'));
    }
    void supabaseSyncBridge.deleteProfile(id);
    return updated;
  }

  updateProfile(id: string, updates: Partial<Profile>, actorName: string = 'Admin'): Profile[] {
    const profiles = this.getProfiles();
    const depts = this.getDepartments();
    const target = profiles.find((p) => p.id === id);

    // Resolve authoritative live department & semester metadata
    const resolvedUpdates: Partial<Profile> = { ...updates };
    if (updates.department_id) {
      const deptMatch = depts.find(
        (d) =>
          d.id === updates.department_id ||
          d.code.toLowerCase() === updates.department_id!.replace(/^dept-/i, '').toLowerCase()
      );
      if (deptMatch) {
        resolvedUpdates.department_id = deptMatch.id;
        resolvedUpdates.department_name = deptMatch.name;
      }
    }

    const effectiveDeptId = resolvedUpdates.department_id || target?.department_id;
    const effectiveRole = resolvedUpdates.role || target?.role;
    if (effectiveRole && effectiveRole !== 'student') {
      resolvedUpdates.semester_id = null;
      resolvedUpdates.semester_name = null;
    } else if (resolvedUpdates.semester_name && effectiveDeptId) {
      const semMatch = this.getSemesters(effectiveDeptId).find(
        (s) => s.name === resolvedUpdates.semester_name
      );
      if (semMatch) {
        resolvedUpdates.semester_id = semMatch.id;
      }
    }

    const updated = profiles.map((p) => (p.id === id ? { ...p, ...resolvedUpdates } : p));
    setStoredItem(STORAGE_KEYS.PROFILES, updated);
    if (target) {
      this.logAction({
        category: 'Access',
        title: 'User Role / Assignment Updated',
        description: `Updated ${target.full_name} (${target.email}) to ${resolvedUpdates.role || target.role} in ${resolvedUpdates.department_name || target.department_name || 'Central Administration'}.`,
        actor_name: actorName,
        department_id: resolvedUpdates.department_id ?? target.department_id,
        department_name: resolvedUpdates.department_name ?? target.department_name,
      });
    }
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:profiles-updated'));
    }
    supabaseSyncBridge.invalidate('profiles:');
    void supabaseSyncBridge.updateProfileDetails(id, resolvedUpdates);
    return updated;
  }

  async reformatExistingAcademicIds(
    role: 'student' | 'teacher',
    format: { name: string; pattern: string; startSeq: number },
    actorName: string = 'Admin'
  ): Promise<{ updatedCount: number; syncedCount: number; failedCount: number; sampleId: string | null }> {
    if (this.getProfiles().length === 0) {
      await this.hydrateFromSupabase(true);
    }

    const profiles = this.getProfiles();
    const depts = this.getDepartments();
    const usedIds = new Set<string>();

    // Preserve IDs belonging to other roles so there are never cross-role collisions
    profiles.forEach((p) => {
      if (p.role !== role) {
        if (p.student_id) usedIds.add(p.student_id.trim().toUpperCase());
        if (p.teacher_code) usedIds.add(p.teacher_code.trim().toUpperCase());
      }
    });

    let seq = Math.max(1, Number(format.startSeq) || 1001);
    let updatedCount = 0;
    let firstSample: string | null = null;
    const syncTasks: Array<{ id: string; updates: Partial<Profile> }> = [];

    const nextProfiles = profiles.map((p) => {
      if (p.role !== role) return p;

      const deptMatch = depts.find(
        (d) =>
          d.id === p.department_id ||
          (p.department_name && d.name.toLowerCase() === p.department_name.toLowerCase())
      );
      const deptCode =
        deptMatch?.code ||
        (p.department_id ? p.department_id.replace(/^dept-/i, '').toUpperCase() : 'GEN') ||
        'GEN';

      const currentYear = new Date().getFullYear();
      let candidate = renderAcademicIdFromPattern(format.pattern, deptCode, seq, currentYear);
      while (usedIds.has(candidate.toUpperCase())) {
        seq += 1;
        candidate = renderAcademicIdFromPattern(format.pattern, deptCode, seq, currentYear);
      }
      usedIds.add(candidate.toUpperCase());
      seq += 1;

      if (!firstSample) firstSample = candidate;
      updatedCount += 1;

      const patch: Partial<Profile> =
        role === 'student' ? { student_id: candidate } : { teacher_code: candidate };
      syncTasks.push({ id: p.id, updates: patch });
      return { ...p, ...patch };
    });

    let syncedCount = 0;
    let failedCount = 0;

    if (updatedCount > 0) {
      setStoredItem(STORAGE_KEYS.PROFILES, nextProfiles);
      supabaseSyncBridge.invalidate('profiles:');

      if (supabaseSyncBridge.isLive()) {
        const results = await Promise.all(
          syncTasks.map(async ({ id, updates }) => {
            const ok = await supabaseSyncBridge.updateProfileDetails(id, updates);
            if (ok && role === 'student' && updates.student_id) {
              const client = getSupabaseClient();
              if (client) {
                const cascadeTables = [
                  'student_grades',
                  'attendance_records',
                  'promotion_history',
                  'advising_submissions',
                  'student_invoices',
                  'absent_alerts',
                ];
                for (const table of cascadeTables) {
                  try {
                    await client
                      .from(table)
                      .update({ student_id: updates.student_id })
                      .eq('student_profile_id', id);
                  } catch {
                    // Best-effort cascade per table
                  }
                }
              }
            }
            return ok;
          })
        );
        results.forEach((ok) => {
          if (ok) syncedCount += 1;
          else failedCount += 1;
        });
        supabaseSyncBridge.invalidate('profiles:');
        if (role === 'student') {
          supabaseSyncBridge.invalidate('grades:');
        }
      } else {
        syncedCount = updatedCount;
      }

      this.logAction({
        category: 'Access',
        title: `Bulk ${role === 'student' ? 'Student' : 'Faculty'} ID Reformat`,
        description: `Applied "${format.name}" (${format.pattern}) to ${updatedCount} existing ${role} ${updatedCount === 1 ? 'account' : 'accounts'}.`,
        actor_name: actorName,
      });
      if (typeof window !== 'undefined') {
        window.dispatchEvent(new Event('unicampus:profiles-updated'));
      }
    }

    return { updatedCount, syncedCount, failedCount, sampleId: firstSample };
  }

  async sendPasswordResetEmail(email: string): Promise<{ ok: boolean; error?: string }> {
    return supabaseSyncBridge.sendPasswordReset(email);
  }

  async setTemporaryPassword(
    userId: string,
    email: string,
    tempPassword: string,
    actorName: string = 'Admin'
  ): Promise<{ ok: boolean; error?: string }> {
    const res = await supabaseSyncBridge.setTemporaryPasswordForUser({
      userId,
      email,
      tempPassword,
    });
    if (res.ok) {
      this.logAction({
        category: 'Access',
        title: 'Temporary Password Issued',
        description: `Issued a temporary sign-in password for ${email} (user must change password on next login).`,
        actor_name: actorName,
      });
    }
    return res;
  }

  createProfile(data: Omit<Profile, 'id' | 'created_at'>): Profile {
    const profiles = this.getProfiles();
    const depts = this.getDepartments();
    const dept = depts.find(
      (d) =>
        d.id === data.department_id ||
        d.code.toLowerCase() === data.department_id.replace(/^dept-/i, '').toLowerCase()
    );
    const deptCode = dept?.code || data.department_id.replace(/^dept-/, '').toUpperCase() || 'GEN';
    const effectiveDeptId = dept?.id || data.department_id;
    const effectiveDeptName = dept?.name || data.department_name;

    let effectiveSemId = data.semester_id;
    const effectiveSemName =
      data.role === 'student' ? data.semester_name || '1st Semester' : null;
    if (data.role === 'student' && effectiveDeptId) {
      const semMatch = this.getSemesters(effectiveDeptId).find(
        (s) => s.name === effectiveSemName
      );
      if (semMatch) effectiveSemId = semMatch.id;
    }

    const autoStudentId =
      data.role === 'student'
        ? data.student_id || generateStudentAcademicId(deptCode, profiles)
        : null;
    const autoTeacherCode =
      data.role !== 'student'
        ? data.teacher_code || generateTeacherAcademicId(deptCode, profiles)
        : null;

    const newProfile: Profile = {
      ...data,
      department_id: effectiveDeptId,
      department_name: effectiveDeptName,
      semester_id: data.role === 'student' ? effectiveSemId : null,
      semester_name: effectiveSemName,
      student_id: autoStudentId,
      teacher_code: autoTeacherCode,
      account_status: data.account_status || (data.is_approved ? 'active' : 'pending'),
      id: supabaseSyncBridge.isLive() ? generateClientUuid() : `user-${Date.now()}`,
      created_at: new Date().toISOString(),
    };
    const updated = [newProfile, ...profiles];
    setStoredItem(STORAGE_KEYS.PROFILES, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:profiles-updated'));
    }
    if (supabaseSyncBridge.isLive()) {
      void supabaseSyncBridge
        .provisionInvitedUser(newProfile, deptCode)
        .then((res) => {
          if (res.profile && res.profile.id !== newProfile.id) {
            const current = this.getProfiles().map((p) =>
              p.id === newProfile.id ? { ...newProfile, ...res.profile } : p
            );
            setStoredItem(STORAGE_KEYS.PROFILES, current);
            window.dispatchEvent(new Event('unicampus:profiles-updated'));
          }
        });
    }
    return newProfile;
  }

  async inviteUserAsync(
    data: Omit<Profile, 'id' | 'created_at'>,
    tempPassword?: string,
    actorName: string = 'Admin'
  ): Promise<{ profile: Profile; tempPassword: string; warning?: string }> {
    const resolvedTempPassword =
      tempPassword?.trim() ||
      `UC#${Math.random().toString(36).slice(2, 6).toUpperCase()}${Math.floor(10 + Math.random() * 89)}`;
    const profiles = this.getProfiles();
    const depts = this.getDepartments();
    const dept = depts.find(
      (d) =>
        d.id === data.department_id ||
        d.code.toLowerCase() === data.department_id.replace(/^dept-/i, '').toLowerCase()
    );
    const deptCode = dept?.code || data.department_id.replace(/^dept-/, '').toUpperCase() || 'GEN';
    const effectiveDeptId = dept?.id || data.department_id;
    const effectiveDeptName = dept?.name || data.department_name;
    const effectiveSemName =
      data.role === 'student' ? data.semester_name || '1st Semester' : null;
    const semMatch =
      data.role === 'student' && effectiveDeptId
        ? this.getSemesters(effectiveDeptId).find((s) => s.name === effectiveSemName)
        : undefined;

    const isLive = supabaseSyncBridge.isLive();
    const autoStudentId =
      data.role === 'student'
        ? data.student_id || (isLive ? undefined : generateStudentAcademicId(deptCode, profiles))
        : null;
    const autoTeacherCode =
      data.role !== 'student'
        ? data.teacher_code || (isLive ? undefined : generateTeacherAcademicId(deptCode, profiles))
        : null;

    const draftPayload: Omit<Profile, 'id' | 'created_at'> = {
      ...data,
      department_id: effectiveDeptId,
      department_name: effectiveDeptName,
      semester_id: semMatch?.id || data.semester_id || null,
      semester_name: effectiveSemName,
      student_id: autoStudentId ?? null,
      teacher_code: autoTeacherCode ?? null,
      is_approved: true,
      account_status: 'active',
    };

    if (supabaseSyncBridge.isLive()) {
      const liveRes = await supabaseSyncBridge.provisionInvitedUser(
        draftPayload,
        deptCode,
        resolvedTempPassword
      );
      if (liveRes.profile) {
        const finalProfile: Profile = {
          ...draftPayload,
          ...liveRes.profile,
          department_name: effectiveDeptName || liveRes.profile.department_name,
          semester_name: effectiveSemName || liveRes.profile.semester_name,
        };
        const deduped = profiles.filter(
          (p) => p.id !== finalProfile.id && p.email.toLowerCase() !== finalProfile.email.toLowerCase()
        );
        setStoredItem(STORAGE_KEYS.PROFILES, [finalProfile, ...deduped]);
        this.logAction({
          category: 'Access',
          title: 'User Invited & Provisioned',
          description: `Provisioned ${finalProfile.role} account for ${finalProfile.full_name} (${finalProfile.email}).`,
          actor_name: actorName,
          department_id: finalProfile.department_id,
          department_name: finalProfile.department_name,
        });
        if (typeof window !== 'undefined') {
          window.dispatchEvent(new Event('unicampus:profiles-updated'));
        }
        return {
          profile: finalProfile,
          tempPassword: liveRes.tempPassword,
          warning: liveRes.error || undefined,
        };
      }
      // Fallback to local cache with clear warning if Auth creation was rate-limited or duplicate
      const fallbackCreated = this.createProfile(draftPayload);
      return {
        profile: fallbackCreated,
        tempPassword: resolvedTempPassword,
        warning: liveRes.error || undefined,
      };
    }

    const created = this.createProfile(draftPayload);
    return { profile: created, tempPassword: resolvedTempPassword };
  }

  // ===================== DEPARTMENTS & CURRICULUM =====================
  getDepartments(): Department[] {
    return getStoredItem<Department[]>(
      STORAGE_KEYS.DEPARTMENTS,
      supabaseSyncBridge.isLive() ? [] : INITIAL_DEPARTMENTS
    );
  }

  getSemesters(deptId?: string): Semester[] {
    const all = getStoredItem<Semester[]>(
      STORAGE_KEYS.SEMESTERS,
      supabaseSyncBridge.isLive() ? [] : INITIAL_SEMESTERS
    );
    if (!deptId) return all;
    return all.filter((s) => s.department_id === deptId);
  }

  updateDepartmentHOD(deptId: string, headTeacherId: string | null, headTeacherName: string): Department[] {
    const depts = this.getDepartments();
    const target = depts.find((d) => d.id === deptId);
    const updated = depts.map((d) =>
      d.id === deptId
        ? { ...d, head_teacher_id: headTeacherId, head_teacher_name: headTeacherName }
        : d
    );
    setStoredItem(STORAGE_KEYS.DEPARTMENTS, updated);
    if (target) {
      this.logAction({
        category: 'Access',
        title: 'Department Head Updated',
        description: `Assigned ${headTeacherName} as Head of Department for ${target.name} (${target.code}).`,
        actor_name: 'Admin',
        department_id: target.id,
        department_name: target.name,
      });
    }
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:departments-updated'));
    }
    void supabaseSyncBridge.updateDepartmentHod(target?.code || deptId, headTeacherId, headTeacherName);
    return updated;
  }

  updateDepartmentAdmin(deptId: string, adminProfileId: string, adminName: string, adminEmail: string): Department[] {
    const depts = this.getDepartments();
    const target = depts.find((d) => d.id === deptId);
    const profiles = this.getProfiles();
    const matchedByEmail = profiles.find(
      (p) => p.email.trim().toLowerCase() === adminEmail.trim().toLowerCase()
    );
    const resolvedAdminId = matchedByEmail?.id || adminProfileId;

    const updated = depts.map((d) =>
      d.id === deptId
        ? {
            ...d,
            dept_admin_id: resolvedAdminId,
            dept_admin_name: adminName,
            dept_admin_email: adminEmail,
          }
        : d
    );
    setStoredItem(STORAGE_KEYS.DEPARTMENTS, updated);

    const updatedProfiles = profiles.map((p) =>
      p.id === resolvedAdminId
        ? {
            ...p,
            role: 'admin' as const,
            admin_role: 'dept_admin' as const,
            department_id: deptId,
            department_name: target?.name || p.department_name,
          }
        : p
    );
    setStoredItem(STORAGE_KEYS.PROFILES, updatedProfiles);

    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:departments-updated'));
      window.dispatchEvent(new Event('unicampus:profiles-updated'));
    }

    void supabaseSyncBridge.updateDepartmentDetails(target?.code || deptId, {
      dept_admin_name: adminName,
      dept_admin_email: adminEmail,
    });
    if (matchedByEmail && isUuid(matchedByEmail.id)) {
      void supabaseSyncBridge.updateProfileDetails(matchedByEmail.id, {
        role: 'admin',
        admin_role: 'dept_admin',
        department_id: deptId,
      });
    }
    return updated;
  }

  updateDepartmentSettings(
    deptId: string,
    updates: {
      programId?: string | null;
      creditMode?: DepartmentCreditMode;
      minCredits?: number | null;
      maxCredits?: number | null;
      billingModel?: DepartmentBillingModel;
      monthlyTuitionFee?: number | null;
      perCreditRate?: number | null;
      baseTermFee?: number | null;
      hodName?: string;
      headTeacherId?: string | null;
      office?: string;
      status?: 'Accredited • Active' | 'Pending Review';
      totalStudents?: number;
      totalSemesters?: number;
      deptAdminName?: string;
      deptAdminEmail?: string;
      isDeptAdminActor?: boolean;
    }
  ): Department[] {
    const depts = this.getDepartments();
    const target = depts.find((d) => d.id === deptId);
    if (!target) return depts;

    const updated = depts.map((d) => {
      if (d.id !== deptId) return d;
      return {
        ...d,
        ...(updates.programId !== undefined ? { program_id: updates.programId } : {}),
        ...(updates.creditMode !== undefined ? { credit_mode: updates.creditMode } : {}),
        ...(updates.minCredits !== undefined ? { min_credits: updates.minCredits } : {}),
        ...(updates.maxCredits !== undefined ? { max_credits: updates.maxCredits } : {}),
        ...(updates.billingModel !== undefined ? { billing_model: updates.billingModel } : {}),
        ...(updates.monthlyTuitionFee !== undefined
          ? { monthly_tuition_fee: updates.monthlyTuitionFee }
          : {}),
        ...(updates.perCreditRate !== undefined ? { per_credit_rate: updates.perCreditRate } : {}),
        ...(updates.baseTermFee !== undefined ? { base_term_fee: updates.baseTermFee } : {}),
        ...(!updates.isDeptAdminActor && updates.hodName
          ? {
              head_teacher_name: updates.hodName,
              head_teacher_id: updates.headTeacherId ?? d.head_teacher_id,
            }
          : {}),
        ...(!updates.isDeptAdminActor && updates.deptAdminName !== undefined
          ? { dept_admin_name: updates.deptAdminName || d.dept_admin_name }
          : {}),
        ...(!updates.isDeptAdminActor && updates.deptAdminEmail !== undefined
          ? { dept_admin_email: updates.deptAdminEmail || d.dept_admin_email }
          : {}),
        ...(updates.office !== undefined ? { office: updates.office } : {}),
        ...(updates.status !== undefined ? { status: updates.status } : {}),
        ...(typeof updates.totalStudents === 'number'
          ? {
              stats: {
                students: updates.totalStudents,
                teachers: d.stats?.teachers ?? 18,
                courses: d.stats?.courses ?? 0,
              },
            }
          : {}),
      };
    });
    setStoredItem(STORAGE_KEYS.DEPARTMENTS, updated);

    if (
      !updates.isDeptAdminActor &&
      updates.deptAdminName &&
      updates.deptAdminEmail
    ) {
      this.updateDepartmentAdmin(
        deptId,
        target.dept_admin_id || `admin-${target.code.toLowerCase()}`,
        updates.deptAdminName,
        updates.deptAdminEmail
      );
    }

    if (
      typeof updates.totalSemesters === 'number' &&
      updates.totalSemesters !== clampProgramSemesters(target.total_semesters)
    ) {
      this.updateDepartmentSemesterCount(deptId, updates.totalSemesters);
    }

    void supabaseSyncBridge.updateDepartmentDetails(deptId, {
      ...(updates.programId !== undefined ? { program_id: updates.programId } : {}),
      ...(updates.creditMode !== undefined ? { credit_mode: updates.creditMode } : {}),
      ...(updates.minCredits !== undefined ? { min_credits: updates.minCredits } : {}),
      ...(updates.maxCredits !== undefined ? { max_credits: updates.maxCredits } : {}),
      ...(updates.billingModel !== undefined ? { billing_model: updates.billingModel } : {}),
      ...(updates.monthlyTuitionFee !== undefined
        ? { monthly_tuition_fee: updates.monthlyTuitionFee }
        : {}),
      ...(updates.perCreditRate !== undefined ? { per_credit_rate: updates.perCreditRate } : {}),
      ...(updates.baseTermFee !== undefined ? { base_term_fee: updates.baseTermFee } : {}),
      ...(!updates.isDeptAdminActor && updates.hodName
        ? {
            head_teacher_id: updates.headTeacherId ?? target.head_teacher_id,
            head_teacher_name: updates.hodName,
          }
        : {}),
      ...(!updates.isDeptAdminActor && updates.deptAdminName
        ? { dept_admin_name: updates.deptAdminName }
        : {}),
      ...(!updates.isDeptAdminActor && updates.deptAdminEmail
        ? { dept_admin_email: updates.deptAdminEmail }
        : {}),
      ...(updates.office !== undefined ? { office: updates.office } : {}),
      ...(updates.status !== undefined ? { status: updates.status } : {}),
    });

    this.logAction({
      category: 'Access',
      title: 'Department Parameters Saved',
      description: `Updated governance configuration for ${target.name} (${target.code}).`,
      actor_name: updates.isDeptAdminActor ? 'Department Admin' : 'Admin',
      department_id: target.id,
      department_name: target.name,
    });

    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:departments-updated'));
    }
    return this.getDepartments();
  }

  getDeptAdmins(): Profile[] {
    const profiles = this.getProfiles();
    return profiles.filter((p) => p.role === 'admin' && p.admin_role === 'dept_admin');
  }

  getSuperAdmins(): Profile[] {
    const profiles = this.getProfiles();
    return profiles.filter((p) => p.role === 'admin' && p.admin_role === 'super_admin');
  }

  getDepartmentSemesterCount(departmentIdOrCode?: string | null): number {
    if (!departmentIdOrCode) return DEFAULT_PROGRAM_SEMESTERS;
    const depts = this.getDepartments();
    const target = departmentIdOrCode.toLowerCase();
    const match = depts.find(
      (d) =>
        d.id.toLowerCase() === target ||
        d.code.toLowerCase() === target ||
        d.name.toLowerCase() === target
    );
    if (match && typeof match.total_semesters === 'number' && match.total_semesters >= 2) {
      return clampProgramSemesters(match.total_semesters);
    }
    if (match) {
      const deptSems = this.getSemesters(match.id);
      if (deptSems.length >= 2) {
        return clampProgramSemesters(deptSems.length);
      }
    }
    return DEFAULT_PROGRAM_SEMESTERS;
  }

  getDepartmentSemesters(departmentIdOrCode?: string | null): OrdinalSemesterName[] {
    return getSemestersForCount(this.getDepartmentSemesterCount(departmentIdOrCode));
  }

  getDepartmentTermLabels(departmentIdOrCode?: string | null): string[] {
    if (!departmentIdOrCode) return getSemestersForCount(DEFAULT_PROGRAM_SEMESTERS);
    const depts = this.getDepartments();
    const target = departmentIdOrCode.toLowerCase();
    const match = depts.find(
      (d) =>
        d.id.toLowerCase() === target ||
        d.code.toLowerCase() === target ||
        d.name.toLowerCase() === target
    );
    if (match) {
      const storedSems = this.getSemesters(match.id)
        .slice()
        .sort((a, b) => a.order_index - b.order_index);
      if (storedSems.length > 0) {
        return storedSems.map((s) => String(s.name));
      }
      const parentProgram = this.getProgramByIdOrSlug(match.program_id);
      if (parentProgram && parentProgram.term_labels.length > 0) {
        return [...parentProgram.term_labels];
      }
    }
    return getSemestersForCount(this.getDepartmentSemesterCount(departmentIdOrCode));
  }

  getMaxSemesterCount(): number {
    const depts = this.getDepartments();
    if (depts.length === 0) return DEFAULT_PROGRAM_SEMESTERS;
    return depts.reduce<number>(
      (max, d) => Math.max(max, this.getDepartmentSemesterCount(d.id)),
      DEFAULT_PROGRAM_SEMESTERS
    );
  }

  updateDepartmentSemesterCount(deptId: string, totalSemesters: number): Department[] {
    const count = clampProgramSemesters(totalSemesters);
    const depts = this.getDepartments();
    const targetDept = depts.find((d) => d.id === deptId);
    const slug = (targetDept?.code || deptId.replace(/^dept-/, ''))
      .toLowerCase()
      .replace(/[^a-z0-9]/g, '');

    const updatedDepts = depts.map((d) =>
      d.id === deptId ? { ...d, total_semesters: count } : d
    );
    setStoredItem(STORAGE_KEYS.DEPARTMENTS, updatedDepts);

    // Synchronize stored semesters list for this department (1..count)
    const allSemesters = this.getSemesters();
    const otherSemesters = allSemesters.filter((s) => s.department_id !== deptId);
    const existingByIndex = new Map(
      allSemesters
        .filter((s) => s.department_id === deptId)
        .map((s) => [s.order_index, s])
    );

    const nextDeptSemesters: Semester[] = getSemestersForCount(count).map((name, idx) => {
      const orderIndex = idx + 1;
      const existing = existingByIndex.get(orderIndex);
      return (
        existing ?? {
          id: `sem-${slug}-${orderIndex}`,
          department_id: deptId,
          name,
          order_index: orderIndex,
        }
      );
    });

    setStoredItem(STORAGE_KEYS.SEMESTERS, [...otherSemesters, ...nextDeptSemesters]);

    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:departments-updated'));
    }
    void supabaseSyncBridge.updateDepartmentSemesterCount(deptId, count);
    return updatedDepts;
  }

  createDepartment(data: Omit<Department, 'id'> & { termLabels?: string[] }): Department {
    const depts = this.getDepartments();
    const isLive = supabaseSyncBridge.isLive();
    const slug = data.code.toLowerCase().replace(/[^a-z0-9]/g, '');
    let id = isLive ? generateClientUuid() : `dept-${slug}`;
    if (!isLive && depts.some((d) => d.id === id)) {
      id = `dept-${slug}-${Date.now().toString().slice(-4)}`;
    }

    const parentProgram = this.getProgramByIdOrSlug(data.program_id);
    const customTermLabels =
      data.termLabels && data.termLabels.length > 0
        ? data.termLabels
        : parentProgram && parentProgram.term_type !== 'semester' && parentProgram.term_labels.length > 0
        ? parentProgram.term_labels
        : null;

    const totalSemesters = customTermLabels
      ? customTermLabels.length
      : clampProgramSemesters(
          data.total_semesters ??
            (parentProgram?.term_labels.length || DEFAULT_PROGRAM_SEMESTERS)
        );

    const { termLabels: _ignoredTermLabels, ...deptFields } = data;
    void _ignoredTermLabels;

    const newDept: Department = {
      ...deptFields,
      id,
      program_id: parentProgram?.id ?? data.program_id ?? null,
      credit_mode: data.credit_mode ?? 'inherit',
      billing_model: data.billing_model ?? 'inherit',
      total_semesters: totalSemesters,
    };
    const updated = [...depts, newDept];
    setStoredItem(STORAGE_KEYS.DEPARTMENTS, updated);

    // Auto-generate configured term structure (Classes, Years, or 1st..Nth Semester)
    const semesters = this.getSemesters();
    const labelsToSeed: string[] =
      customTermLabels ?? getSemestersForCount(totalSemesters);
    const newSemesters: Semester[] = labelsToSeed.map((name, index) => ({
      id: isLive ? generateClientUuid() : `sem-${slug}-${index + 1}`,
      department_id: id,
      name,
      order_index: index + 1,
    }));
    setStoredItem(STORAGE_KEYS.SEMESTERS, [...semesters, ...newSemesters]);

    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:departments-updated'));
    }
    void supabaseSyncBridge.createDepartmentWithSemesters({
      ...newDept,
      semestersToSeed: newSemesters,
      termLabels: labelsToSeed,
    });
    return newDept;
  }

  getSubjects(departmentId?: string, semesterId?: string): Subject[] {
    let subjects = getStoredItem<Subject[]>(
      STORAGE_KEYS.SUBJECTS,
      supabaseSyncBridge.isLive() ? [] : INITIAL_SUBJECTS
    );
    if (departmentId) {
      subjects = subjects.filter((s) => s.department_id === departmentId);
    }
    if (semesterId) {
      subjects = subjects.filter((s) => s.semester_id === semesterId);
    }
    return subjects;
  }

  createSubject(data: Omit<Subject, 'id'> & { semester_name?: string }): Subject {
    const subjects = this.getSubjects();
    const isLive = supabaseSyncBridge.isLive();

    // Resolve real stored semester UUID when a term name or synthetic sem-*-N slug was passed
    let resolvedSemesterId = data.semester_id;
    let derivedSemName = data.semester_name;
    const deptTermLabels = this.getDepartmentTermLabels(data.department_id);
    if (!derivedSemName && data.semester_id) {
      const syntheticMatch = data.semester_id.match(/^sem-[a-z0-9-]+-(\d+)$/i);
      if (syntheticMatch) {
        const idx = parseInt(syntheticMatch[1], 10);
        derivedSemName = deptTermLabels[idx - 1] || getOrdinalSemesterName(idx);
      } else if (!isUuid(data.semester_id)) {
        derivedSemName = data.semester_id;
      }
    }
    const deptSemesters = this.getSemesters(data.department_id);
    if (!isUuid(resolvedSemesterId) && deptSemesters.length > 0) {
      const exactMatch = derivedSemName
        ? deptSemesters.find(
            (s) => String(s.name).toLowerCase() === derivedSemName!.toLowerCase()
          )
        : deptSemesters[0];
      if (exactMatch) {
        resolvedSemesterId = exactMatch.id;
      }
    }

    const newSubject: Subject = {
      department_id: data.department_id,
      semester_id: resolvedSemesterId,
      code: data.code.trim().toUpperCase(),
      title: data.title.trim(),
      credit: data.credit,
      type: data.type || 'Theory',
      credit_mode: data.credit_mode || 'closed',
      is_optional_subject: Boolean(data.is_optional_subject ?? false),
      prerequisites: Array.isArray(data.prerequisites)
        ? data.prerequisites.map((p) => String(p).trim().toUpperCase()).filter(Boolean)
        : [],
      assigned_teacher_id: data.assigned_teacher_id ?? null,
      assigned_teacher_name: data.assigned_teacher_name ?? null,
      id: isLive ? generateClientUuid() : `sub-${Date.now()}`,
    };
    const updated = [...subjects, newSubject];
    setStoredItem(STORAGE_KEYS.SUBJECTS, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:departments-updated'));
    }
    void supabaseSyncBridge
      .createSubject({
        ...newSubject,
        semester_name: derivedSemName,
        termLabels: deptTermLabels,
      })
      .then((inserted) => {
        if (inserted && (inserted.semester_id !== newSubject.semester_id || inserted.id !== newSubject.id)) {
          const latest = this.getSubjects().map((s) =>
            s.id === newSubject.id ? { ...s, id: inserted.id, semester_id: inserted.semester_id } : s
          );
          setStoredItem(STORAGE_KEYS.SUBJECTS, latest);
          window.dispatchEvent(new Event('unicampus:departments-updated'));
        }
      });
    return newSubject;
  }

  updateSubject(id: string, data: Partial<Subject>): Subject[] {
    const subjects = this.getSubjects();
    const updated = subjects.map((s) => (s.id === id ? { ...s, ...data } : s));
    setStoredItem(STORAGE_KEYS.SUBJECTS, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:departments-updated'));
    }
    void supabaseSyncBridge.updateSubject(id, data);
    return updated;
  }

  updateSubjectCreditMode(
    subjectId: string,
    creditMode: SubjectCreditMode,
    actorName: string = 'Admin'
  ): Subject[] {
    const subjects = this.getSubjects();
    const target = subjects.find((s) => s.id === subjectId);
    const updated = this.updateSubject(subjectId, { credit_mode: creditMode });
    if (target) {
      this.logAction({
        category: 'Curriculum',
        title: `Course Credit Mode: ${creditMode === 'open' ? 'Open' : 'Closed'}`,
        description: `Set ${target.code} (${target.title}) to ${creditMode === 'open' ? 'Open Credit (Advisable)' : 'Closed Credit (Fixed)'}.`,
        actor_name: actorName,
        department_id: target.department_id,
      });
    }
    return updated;
  }

  deleteSubject(id: string): Subject[] {
    const subjects = this.getSubjects();
    const updated = subjects.filter((s) => s.id !== id);
    setStoredItem(STORAGE_KEYS.SUBJECTS, updated);
    void supabaseSyncBridge.deleteSubject(id);
    return updated;
  }

  deleteDepartment(deptId: string, actorName: string = 'Super Admin'): Department[] {
    const depts = this.getDepartments();
    const target = depts.find((d) => d.id === deptId);
    const updatedDepts = depts.filter((d) => d.id !== deptId);
    setStoredItem(STORAGE_KEYS.DEPARTMENTS, updatedDepts);

    const remainingSemesters = this.getSemesters().filter((s) => s.department_id !== deptId);
    setStoredItem(STORAGE_KEYS.SEMESTERS, remainingSemesters);

    const remainingSubjects = this.getSubjects().filter((s) => s.department_id !== deptId);
    setStoredItem(STORAGE_KEYS.SUBJECTS, remainingSubjects);

    void supabaseSyncBridge.deleteDepartment(deptId);

    if (target) {
      this.logAction({
        category: 'Curriculum',
        title: 'Academic Unit Deleted',
        description: `Removed ${target.name} (${target.code}) and its associated class/semester curriculum.`,
        actor_name: actorName,
      });
    }

    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:departments-updated'));
    }
    return updatedDepts;
  }

  deleteClassOrTerm(
    deptId: string,
    termName: string,
    actorName: string = 'Super Admin'
  ): void {
    const allSemesters = this.getSemesters();
    const matchingSems = allSemesters.filter(
      (s) => s.department_id === deptId && s.name === termName
    );
    const removedSemIds = new Set(matchingSems.map((s) => s.id));

    const remainingSemesters = allSemesters.filter((s) => !removedSemIds.has(s.id));
    setStoredItem(STORAGE_KEYS.SEMESTERS, remainingSemesters);

    const remainingSubjects = this.getSubjects().filter(
      (s) => !(s.department_id === deptId && removedSemIds.has(s.semester_id))
    );
    setStoredItem(STORAGE_KEYS.SUBJECTS, remainingSubjects);

    for (const sem of matchingSems) {
      void supabaseSyncBridge.deleteSemester(sem.id);
    }

    // Also update parent program's term_labels if this is a class/year program
    const dept = this.getDepartments().find((d) => d.id === deptId);
    if (dept?.program_id) {
      const prog = this.getProgramByIdOrSlug(dept.program_id);
      if (prog && prog.term_type !== 'semester' && prog.term_labels.length > 1) {
        const nextLabels = prog.term_labels.filter((l) => l !== termName);
        if (nextLabels.length !== prog.term_labels.length) {
          this.updateProgram(prog.id, { term_labels: nextLabels }, actorName);
        }
      }
    }

    this.logAction({
      category: 'Curriculum',
      title: `Removed ${termName}`,
      description: `Removed ${termName} and its subjects from ${dept?.name || deptId}.`,
      actor_name: actorName,
      department_id: deptId,
    });

    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:departments-updated'));
    }
  }

  // ===================== CLASS ROUTINES & TIMETABLE =====================
  getRoutines(departmentName?: string, semesterName?: string): ClassRoutine[] {
    let routines = getStoredItem<ClassRoutine[]>(STORAGE_KEYS.ROUTINES, INITIAL_ROUTINES);
    if (departmentName) {
      routines = routines.filter((r) => r.department_name === departmentName);
    }
    if (semesterName) {
      routines = routines.filter((r) => r.semester_name === semesterName);
    }
    return routines;
  }

  getRoutineItems(departmentName?: string, semesterName?: string): ClassRoutine[] {
    return this.getRoutines(departmentName, semesterName);
  }

  checkRoutineConflicts(candidate: {
    id?: string;
    day_of_week: number;
    start_time: string;
    end_time: string;
    room: string;
    teacher_name: string;
    teacher_id?: string | null;
  }): { hasConflict: boolean; message: string; conflicts: string[] } {
    const allRoutines = getStoredItem<ClassRoutine[]>(STORAGE_KEYS.ROUTINES, INITIAL_ROUTINES);
    const conflicts: string[] = [];

    // Normalize 12h campus afternoon slots (01:00–06:59 -> 13:00–18:59) to minutes since midnight
    const parseTimeToMinutes = (raw: string): number | null => {
      const match = raw.trim().match(/^(\d{1,2}):(\d{2})(?:\s*(AM|PM))?$/i);
      if (!match) return null;
      let hours = Number(match[1]);
      const mins = Number(match[2]);
      const meridiem = match[3]?.toUpperCase();
      if (!Number.isFinite(hours) || !Number.isFinite(mins)) return null;
      if (meridiem === "PM" && hours < 12) {
        hours += 12;
      } else if (meridiem === "AM" && hours === 12) {
        hours = 0;
      } else if (!meridiem && hours >= 1 && hours <= 6) {
        hours += 12;
      }
      return hours * 60 + mins;
    };

    // Helper to test time overlap between two intervals [s1, e1) and [s2, e2)
    const timesOverlap = (s1: string, e1: string, s2: string, e2: string) => {
      const start1 = parseTimeToMinutes(s1);
      const end1 = parseTimeToMinutes(e1);
      const start2 = parseTimeToMinutes(s2);
      const end2 = parseTimeToMinutes(e2);
      if (start1 === null || end1 === null || start2 === null || end2 === null) {
        return s1 < e2 && s2 < e1;
      }
      return start1 < end2 && start2 < end1;
    };

    for (const r of allRoutines) {
      if (candidate.id && r.id === candidate.id) continue;
      if (r.day_of_week !== candidate.day_of_week) continue;

      if (timesOverlap(candidate.start_time, candidate.end_time, r.start_time, r.end_time)) {
        const sameRoom =
          Boolean(r.room.trim()) &&
          r.room.trim().toLowerCase() === candidate.room.trim().toLowerCase();
        if (sameRoom) {
          conflicts.push(`Room conflict: ${r.room} is already booked for ${r.subject_code} (${r.subject_title}) at ${r.start_time} - ${r.end_time}.`);
        }
        const sameTeacher =
          (Boolean(candidate.teacher_id) &&
            Boolean(r.teacher_id) &&
            r.teacher_id === candidate.teacher_id) ||
          (Boolean(r.teacher_name.trim()) &&
            Boolean(candidate.teacher_name.trim()) &&
            r.teacher_name.trim().toLowerCase() === candidate.teacher_name.trim().toLowerCase());
        if (sameTeacher) {
          conflicts.push(`Faculty conflict: ${r.teacher_name} is already teaching ${r.subject_code} in ${r.room} at ${r.start_time} - ${r.end_time}.`);
        }
      }
    }

    return {
      hasConflict: conflicts.length > 0,
      message: conflicts.join(' '),
      conflicts,
    };
  }

  createRoutine(data: Omit<ClassRoutine, 'id'>): ClassRoutine {
    const routines = getStoredItem<ClassRoutine[]>(STORAGE_KEYS.ROUTINES, INITIAL_ROUTINES);
    const newRoutine: ClassRoutine = {
      ...data,
      id: supabaseSyncBridge.isLive() ? generateClientUuid() : `rtn-${Date.now()}`,
    };
    const updated = [...routines, newRoutine];
    setStoredItem(STORAGE_KEYS.ROUTINES, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:routines-updated'));
    }
    void supabaseSyncBridge.createRoutine(newRoutine);
    return newRoutine;
  }

  updateRoutine(id: string, data: Partial<ClassRoutine>): ClassRoutine[] {
    const routines = getStoredItem<ClassRoutine[]>(STORAGE_KEYS.ROUTINES, INITIAL_ROUTINES);
    const updated = routines.map((r) => (r.id === id ? { ...r, ...data } : r));
    setStoredItem(STORAGE_KEYS.ROUTINES, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:routines-updated'));
    }
    void supabaseSyncBridge.updateRoutine(id, data);
    return updated;
  }

  deleteRoutine(id: string): ClassRoutine[] {
    const routines = getStoredItem<ClassRoutine[]>(STORAGE_KEYS.ROUTINES, INITIAL_ROUTINES);
    const updated = routines.filter((r) => r.id !== id);
    setStoredItem(STORAGE_KEYS.ROUTINES, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:routines-updated'));
    }
    void supabaseSyncBridge.deleteRoutine(id);
    return updated;
  }

  publishRoutines(routines?: ClassRoutine[]): void {
    const target = routines || getStoredItem<ClassRoutine[]>(STORAGE_KEYS.ROUTINES, INITIAL_ROUTINES);
    if (routines) {
      setStoredItem(STORAGE_KEYS.ROUTINES, routines);
    }
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:routines-updated'));
    }
    void supabaseSyncBridge.publishRoutines(target);
  }

  // ===================== NOTICES & BROADCAST =====================
  getNotices(): Notice[] {
    return getStoredItem<Notice[]>(STORAGE_KEYS.NOTICES, INITIAL_NOTICES);
  }

  createNotice(data: Omit<Notice, 'id' | 'created_at' | 'views'>): Notice {
    const notices = this.getNotices();
    const newNotice: Notice = {
      ...data,
      id: supabaseSyncBridge.isLive() ? generateClientUuid() : `notif-${Date.now()}`,
      created_at: new Date().toISOString(),
      views: 0,
      status: 'Published',
    };
    const updated = [newNotice, ...notices];
    setStoredItem(STORAGE_KEYS.NOTICES, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:notices-updated'));
    }
    void supabaseSyncBridge.createNotice(newNotice);
    return newNotice;
  }

  updateNotice(id: string, data: Partial<Notice>): Notice[] {
    const notices = this.getNotices();
    const updated = notices.map((n) => (n.id === id ? { ...n, ...data } : n));
    setStoredItem(STORAGE_KEYS.NOTICES, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:notices-updated'));
    }
    void supabaseSyncBridge.updateNotice(id, data);
    return updated;
  }

  deleteNotice(id: string): Notice[] {
    const notices = this.getNotices();
    const updated = notices.filter((n) => n.id !== id);
    setStoredItem(STORAGE_KEYS.NOTICES, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:notices-updated'));
    }
    void supabaseSyncBridge.deleteNotice(id);
    return updated;
  }

  bulkDeleteNotices(ids: string[]): Notice[] {
    const notices = this.getNotices();
    const set = new Set(ids);
    const updated = notices.filter((n) => !set.has(n.id));
    setStoredItem(STORAGE_KEYS.NOTICES, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:notices-updated'));
    }
    void supabaseSyncBridge.bulkDeleteNotices(ids);
    return updated;
  }

  togglePinNotice(id: string): Notice[] {
    const notices = this.getNotices();
    const target = notices.find((n) => n.id === id);
    const updated = notices.map((n) => (n.id === id ? { ...n, pinned: !n.pinned } : n));
    setStoredItem(STORAGE_KEYS.NOTICES, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:notices-updated'));
    }
    if (target) {
      void supabaseSyncBridge.updateNotice(id, { pinned: !target.pinned });
    }
    return updated;
  }

  async uploadNoticeAttachment(file: File): Promise<string> {
    if (!supabaseSyncBridge.isLive()) {
      return URL.createObjectURL(file);
    }

    const supabase = getSupabaseClient();
    if (!supabase) {
      throw new Error('Supabase client is unavailable for notice attachment upload.');
    }

    const { data: sessionData } = await supabase.auth.getSession();
    const authUserId = sessionData.session?.user?.id;
    const fileExt = (file.name.split('.').pop() || 'pdf').toLowerCase();
    const safeBase = file.name
      .replace(/\.[^/.]+$/, '')
      .replace(/[^a-zA-Z0-9_-]/g, '_')
      .slice(0, 40);
    const fileName = `${Date.now()}-${safeBase}.${fileExt}`;
    const filePath = authUserId ? `${authUserId}/${fileName}` : `staff/${fileName}`;

    const primary = await supabase.storage
      .from('notices')
      .upload(filePath, file, { upsert: true, cacheControl: '3600' });

    if (primary.error || !primary.data) {
      throw new Error(
        primary.error?.message || `Failed to upload ${file.name} to notices storage.`
      );
    }

    const { data: urlData } = supabase.storage
      .from('notices')
      .getPublicUrl(primary.data.path);
    return urlData.publicUrl;
  }

  // ===================== TRANSACTIONS & PAYMENTS =====================
  getTransactions(): PaymentTransaction[] {
    return getStoredItem<PaymentTransaction[]>(STORAGE_KEYS.TRANSACTIONS, INITIAL_TRANSACTIONS);
  }

  createTransaction(data: Omit<PaymentTransaction, 'id' | 'created_at'>): PaymentTransaction {
    const txns = this.getTransactions();
    const newTxn: PaymentTransaction = {
      ...data,
      id: supabaseSyncBridge.isLive() ? generateClientUuid() : `txn-${Date.now()}`,
      created_at: new Date().toISOString(),
    };
    const updated = [newTxn, ...txns];
    setStoredItem(STORAGE_KEYS.TRANSACTIONS, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:finance-updated'));
    }
    void supabaseSyncBridge.createPayment(newTxn);
    return newTxn;
  }

  updateTransaction(
    id: string,
    updates: Partial<Pick<PaymentTransaction, 'amount' | 'status' | 'payment_method'>>
  ): PaymentTransaction[] {
    const txns = this.getTransactions();
    const updated = txns.map((t) => (t.id === id ? { ...t, ...updates } : t));
    setStoredItem(STORAGE_KEYS.TRANSACTIONS, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:finance-updated'));
    }
    void supabaseSyncBridge.updatePayment(id, updates);
    return updated;
  }

  exportTransactionsCSV(transactions: PaymentTransaction[]): string {
    const headers = [
      'Transaction ID',
      'Receipt Number',
      'User Name',
      'Student ID',
      'Department',
      'Semester',
      'Type',
      'Amount (BDT)',
      'Payment Gateway',
      'Status',
      'Date & Time',
    ];

    const escapeCsv = (str: string | number | null | undefined) => {
      if (str === null || str === undefined) return '""';
      const s = String(str).replace(/"/g, '""');
      return `"${s}"`;
    };

    const rows = transactions.map((t) => [
      escapeCsv(t.transaction_id),
      escapeCsv(t.receipt_number),
      escapeCsv(t.user_name),
      escapeCsv(t.student_id || 'N/A'),
      escapeCsv(t.department_name),
      escapeCsv(t.semester_name),
      escapeCsv(t.type),
      escapeCsv(t.amount),
      escapeCsv(t.payment_method),
      escapeCsv(t.status),
      escapeCsv(new Date(t.created_at).toLocaleString()),
    ]);

    return [headers.join(','), ...rows.map((r) => r.join(','))].join('\r\n');
  }

  // ===================== TEACHER WAGES (PAYROLL) =====================
  getTeacherWages(month?: string): TeacherWage[] {
    const wages = getStoredItem<TeacherWage[]>(STORAGE_KEYS.WAGES, INITIAL_TEACHER_WAGES);
    if (!month) return wages;
    return wages.filter((w) => w.month.toLowerCase() === month.toLowerCase());
  }

  generateMonthlyPayroll(
    month: string,
    actorName: string = 'Admin'
  ): { updatedWages: TeacherWage[]; createdCount: number } {
    const existingWages = getStoredItem<TeacherWage[]>(STORAGE_KEYS.WAGES, INITIAL_TEACHER_WAGES);
    const profiles = this.getProfiles();
    const depts = this.getDepartments();
    const isLive = supabaseSyncBridge.isLive();

    const activeTeachers = profiles.filter(
      (p) => p.role === 'teacher' && p.account_status !== 'rejected' && p.account_status !== 'suspended'
    );

    const existingTeacherKeysForMonth = new Set(
      existingWages
        .filter((w) => w.month.toLowerCase() === month.toLowerCase())
        .flatMap((w) => [w.teacher_id, w.teacher_code, w.teacher_name.toLowerCase()])
        .filter(Boolean)
    );

    const createdRows: TeacherWage[] = [];
    for (const teacher of activeTeachers) {
      const code =
        teacher.teacher_code ||
        `FAC-${teacher.id.replace(/-/g, '').slice(0, 4).toUpperCase()}`;
      if (
        existingTeacherKeysForMonth.has(teacher.id) ||
        existingTeacherKeysForMonth.has(code) ||
        existingTeacherKeysForMonth.has(teacher.full_name.toLowerCase())
      ) {
        continue;
      }

      const dept = depts.find((d) => d.id === teacher.department_id);
      const designation = (teacher.teacher_qualifications?.designation || '').toLowerCase();
      const designationDefault =
        designation.includes('professor') && !designation.includes('associate') && !designation.includes('assistant')
          ? 95000
          : designation.includes('associate')
          ? 78000
          : designation.includes('assistant')
          ? 62000
          : 48000;
      const configuredBase =
        typeof teacher.base_salary === 'number' &&
        Number.isFinite(teacher.base_salary) &&
        teacher.base_salary > 0
          ? Math.round(teacher.base_salary * 100) / 100
          : null;
      const baseAmount = configuredBase ?? designationDefault;
      const allowances = Math.round(baseAmount * 0.18);
      const deductions = Math.round(baseAmount * 0.05);
      const netAmount = baseAmount + allowances - deductions;

      createdRows.push({
        id: isLive ? generateClientUuid() : `wage-${Date.now()}-${createdRows.length}`,
        teacher_name: teacher.full_name,
        teacher_code: code,
        teacher_id: teacher.id,
        department_name:
          teacher.department_name || dept?.name || 'Academic Department',
        month,
        base_amount: baseAmount,
        allowances,
        deductions,
        net_amount: netAmount,
        status: 'Pending',
        payment_method: 'Bank Transfer',
        disbursed_at: null,
        transaction_id: null,
      });
    }

    if (createdRows.length === 0) {
      return { updatedWages: existingWages, createdCount: 0 };
    }

    const updatedWages = [...createdRows, ...existingWages];
    setStoredItem(STORAGE_KEYS.WAGES, updatedWages);
    this.logAction({
      category: 'Finance',
      title: 'Monthly Payroll Generated',
      description: `Generated ${createdRows.length} faculty payroll ${createdRows.length === 1 ? 'voucher' : 'vouchers'} for ${month}.`,
      actor_name: actorName,
      iconBg: 'bg-brand-soft',
      iconColor: 'text-brand',
    });

    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:finance-updated'));
    }
    void supabaseSyncBridge.createTeacherWagesBatch(createdRows);
    return { updatedWages, createdCount: createdRows.length };
  }

  disburseWage(id: string, paymentMethod: string = 'Bank Transfer'): { updatedWages: TeacherWage[]; newTransaction: PaymentTransaction | null } {
    const wages = getStoredItem<TeacherWage[]>(STORAGE_KEYS.WAGES, INITIAL_TEACHER_WAGES);
    const target = wages.find((w) => w.id === id);
    if (!target) return { updatedWages: wages, newTransaction: null };

    const txnId = `TXN-${new Date().toISOString().slice(0, 10).replace(/-/g, '')}-${Math.floor(1000 + Math.random() * 9000)}`;
    const receiptNum = `REC-${Math.floor(100000 + Math.random() * 900000)}`;
    const now = new Date().toISOString();

    const updated = wages.map((w) =>
      w.id === id
        ? {
            ...w,
            status: 'Disbursed' as const,
            payment_method: paymentMethod,
            disbursed_at: now,
            transaction_id: txnId,
          }
        : w
    );
    setStoredItem(STORAGE_KEYS.WAGES, updated);

    // Record matching finance outflow transaction
    const newTxn = this.createTransaction({
      transaction_id: txnId,
      receipt_number: receiptNum,
      user_name: target.teacher_name,
      student_id: null,
      user_id: target.teacher_id,
      department_name: target.department_name,
      semester_name: null,
      billing_period: target.month,
      type: 'teacher_wage',
      amount: target.net_amount,
      payment_method: (paymentMethod as PaymentMethod) || 'Bank Transfer',
      status: 'Paid',
    });

    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:finance-updated'));
    }

    void supabaseSyncBridge.updateTeacherWage(id, {
      status: 'Disbursed',
      payment_method: paymentMethod,
      disbursed_at: now,
      transaction_id: txnId,
    });

    return { updatedWages: updated, newTransaction: newTxn };
  }

  disburseAllPendingWages(month: string, paymentMethod: string = 'Bank Transfer'): { updatedWages: TeacherWage[]; count: number } {
    const wages = getStoredItem<TeacherWage[]>(STORAGE_KEYS.WAGES, INITIAL_TEACHER_WAGES);
    let count = 0;
    const now = new Date().toISOString();

    const updated = wages.map((w) => {
      if (w.month.toLowerCase() === month.toLowerCase() && w.status === 'Pending') {
        count++;
        const txnId = `TXN-${new Date().toISOString().slice(0, 10).replace(/-/g, '')}-${Math.floor(1000 + Math.random() * 9000)}`;
        const receiptNum = `REC-${Math.floor(100000 + Math.random() * 900000)}`;

        this.createTransaction({
          transaction_id: txnId,
          receipt_number: receiptNum,
          user_name: w.teacher_name,
          student_id: null,
          user_id: w.teacher_id,
          department_name: w.department_name,
          semester_name: null,
          billing_period: w.month,
          type: 'teacher_wage',
          amount: w.net_amount,
          payment_method: (paymentMethod as PaymentMethod) || 'Bank Transfer',
          status: 'Paid',
        });

        void supabaseSyncBridge.updateTeacherWage(w.id, {
          status: 'Disbursed',
          payment_method: paymentMethod,
          disbursed_at: now,
          transaction_id: txnId,
        });

        return {
          ...w,
          status: 'Disbursed' as const,
          payment_method: paymentMethod,
          disbursed_at: now,
          transaction_id: txnId,
        };
      }
      return w;
    });

    setStoredItem(STORAGE_KEYS.WAGES, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:finance-updated'));
    }
    return { updatedWages: updated, count };
  }

  exportWagesCSV(wages: TeacherWage[]): string {
    const headers = [
      'Faculty Name',
      'Teacher Code',
      'Department',
      'Payroll Month',
      'Base Salary (BDT)',
      'Allowances (BDT)',
      'Deductions (BDT)',
      'Net Amount (BDT)',
      'Payment Status',
      'Disbursed Timestamp',
      'Disbursement TXN ID',
    ];

    const escapeCsv = (str: string | number | null | undefined) => {
      if (str === null || str === undefined) return '""';
      const s = String(str).replace(/"/g, '""');
      return `"${s}"`;
    };

    const rows = wages.map((w) => [
      escapeCsv(w.teacher_name),
      escapeCsv(w.teacher_code),
      escapeCsv(w.department_name),
      escapeCsv(w.month),
      escapeCsv(w.base_amount),
      escapeCsv(w.allowances),
      escapeCsv(w.deductions),
      escapeCsv(w.net_amount),
      escapeCsv(w.status),
      escapeCsv(w.disbursed_at ? new Date(w.disbursed_at).toLocaleString() : 'N/A'),
      escapeCsv(w.transaction_id || 'N/A'),
    ]);

    return [headers.join(','), ...rows.map((r) => r.join(','))].join('\r\n');
  }

  // ===================== AUDIT LOGS & ACTIONS =====================
  getAuditLogs(departmentId?: string): AuditLogItem[] {
    const logs = getStoredItem<AuditLogItem[]>(STORAGE_KEYS.AUDIT_LOGS, INITIAL_AUDIT_LOGS);
    if (!departmentId || departmentId === 'all') return logs;
    return logs.filter((l) => !l.department_id || l.department_id === departmentId);
  }

  logAction(log: Omit<AuditLogItem, 'id' | 'timestamp' | 'time'>): AuditLogItem {
    const logs = getStoredItem<AuditLogItem[]>(STORAGE_KEYS.AUDIT_LOGS, INITIAL_AUDIT_LOGS);
    const newLog: AuditLogItem = {
      ...log,
      id: supabaseSyncBridge.isLive() ? generateClientUuid() : `log-${Date.now()}`,
      time: 'Just now',
      timestamp: new Date().toISOString(),
      iconBg: log.iconBg || 'bg-brand-soft',
      iconColor: log.iconColor || 'text-brand',
    };
    const updated = [newLog, ...logs].slice(0, 50);
    setStoredItem(STORAGE_KEYS.AUDIT_LOGS, updated);
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:audit-updated'));
    }
    void supabaseSyncBridge.insertAuditLog(newLog);
    return newLog;
  }

  // ===================== GRADEBOOK GOVERNANCE =====================
  getGradebookPolicies(): Record<string, GradebookPolicy> {
    return getStoredItem<Record<string, GradebookPolicy>>(
      STORAGE_KEYS.GRADEBOOK_POLICIES,
      INITIAL_GRADEBOOK_POLICIES
    );
  }

  getGradebookPolicy(courseCode: string): GradebookPolicy {
    const policies = this.getGradebookPolicies();
    if (policies[courseCode]) return policies[courseCode];
    return {
      course_code: courseCode,
      is_locked: false,
      status: 'Open',
    };
  }

  setGradebookLock(
    courseCode: string,
    isLocked: boolean,
    lockedBy: string = 'Central Registry',
    departmentId?: string
  ): GradebookPolicy {
    const policies = this.getGradebookPolicies();
    const existing = policies[courseCode] || {
      course_code: courseCode,
      is_locked: false,
      status: 'Open',
    };
    const updatedPolicy: GradebookPolicy = {
      ...existing,
      department_id: departmentId || existing.department_id,
      is_locked: isLocked,
      locked_at: isLocked ? new Date().toISOString() : null,
      locked_by: isLocked ? lockedBy : null,
      status: isLocked ? 'Locked' : 'Open',
    };
    const updated = {
      ...policies,
      [courseCode]: updatedPolicy,
    };
    setStoredItem(STORAGE_KEYS.GRADEBOOK_POLICIES, updated);
    this.logAction({
      category: 'Gradebook',
      title: isLocked ? 'Gradebook Locked' : 'Gradebook Unlocked',
      description: `${courseCode} score sheet ${isLocked ? 'locked from faculty edits' : 'reopened for grade revision'} by ${lockedBy}.`,
      actor_name: lockedBy,
      department_id: departmentId || existing.department_id,
      iconBg: isLocked ? 'bg-warning-light' : 'bg-success-light',
      iconColor: isLocked ? 'text-warning' : 'text-success',
    });
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('unicampus:gradebook-policy-updated'));
    }
    void supabaseSyncBridge.upsertGradebookPolicy(updatedPolicy);
    return updatedPolicy;
  }

  // ===================== STUDENT HOLDS =====================
  toggleStudentHold(
    id: string,
    holdType: 'academic' | 'financial',
    enable: boolean,
    reason: string = 'Administrative review'
  ): Profile | null {
    const profiles = this.getProfiles();
    let targetProfile: Profile | null = null;
    const updated = profiles.map((p) => {
      if (p.id === id || p.student_id === id) {
        targetProfile = {
          ...p,
          academic_hold: holdType === 'academic' ? enable : p.academic_hold,
          financial_hold: holdType === 'financial' ? enable : p.financial_hold,
          hold_reason: enable ? reason : null,
        };
        return targetProfile;
      }
      return p;
    });

    if (targetProfile) {
      setStoredItem(STORAGE_KEYS.PROFILES, updated);
      const finalTarget = targetProfile as Profile;
      void supabaseSyncBridge.updateProfileHolds(finalTarget.id, {
        academic_hold: finalTarget.academic_hold,
        financial_hold: finalTarget.financial_hold,
        hold_reason: finalTarget.hold_reason,
      });
      this.logAction({
        category: 'Hold',
        title: `${holdType === 'academic' ? 'Academic' : 'Financial'} Hold ${enable ? 'Applied' : 'Cleared'}`,
        description: `${enable ? 'Placed' : 'Removed'} ${holdType} hold on ${(targetProfile as Profile).full_name} (${(targetProfile as Profile).student_id || id}): ${reason}.`,
        actor_name: 'Academic Affairs',
        department_id: (targetProfile as Profile).department_id,
        department_name: (targetProfile as Profile).department_name,
        iconBg: enable ? 'bg-danger-light' : 'bg-success-light',
        iconColor: enable ? 'text-danger' : 'text-success',
      });
      if (typeof window !== 'undefined') {
        window.dispatchEvent(new Event('unicampus:profiles-updated'));
      }
    }
    return targetProfile;
  }

  // ===================== RESET STORE =====================
  resetStore(): void {
    if (typeof window === 'undefined') return;
    Object.values(STORAGE_KEYS).forEach((k) => localStorage.removeItem(k));
    localStorage.setItem(SCHEMA_VERSION_KEY, ADMIN_SCHEMA_VERSION);
    schemaChecked = true;
  }
}

export const adminService = new AdminService();

