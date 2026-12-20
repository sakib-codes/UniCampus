"use client";

import React, { createContext, useCallback, useContext, useState, useEffect } from 'react';
import { Profile, UserRoleType, AdminRoleLevel } from '@/types/admin';
import { INITIAL_PROFILES } from '@/lib/mockData';
import { adminService } from '@/lib/services/adminService';
import { callSignalingService } from '@/lib/services/callSignalingService';
import { messagesService } from '@/lib/services/messagesService';
import { notifySystem } from '@/lib/systemNotifications';
import { getSupabaseClient } from '@/lib/supabase/client';
import { supabaseSyncBridge } from '@/lib/supabase/syncBridge';
import { ROLE_PREVIEW_COOKIE_NAME } from '@/lib/routeAccess';
import {
  PRESENCE_UPDATED_EVENT,
  normalizePresenceStatus,
  writeCachedPresenceStatus,
  type PresenceStatus,
} from '@/lib/presenceStatus';

interface AdminAuthContextType {
  currentUser: Profile | null;
  isAdmin: boolean;
  isSuperAdmin: boolean;
  isDeptAdmin: boolean;
  adminDepartmentId: string | null;
  adminDepartmentName: string | null;
  activeScopeDeptId: string; // 'all' or a specific dept id e.g. 'dept-cse'
  setActiveScopeDeptId: (deptId: string) => void;
  effectiveDeptId: string; // 'all' or department id currently in focus
  isApproved: boolean;
  isSuspended: boolean;
  accountStatus: 'active' | 'pending' | 'suspended' | 'rejected';
  hasExplicitSession: boolean;
  isDemoMode: boolean;
  canManageUser: (target: Profile) => boolean;
  isLoaded: boolean;
  switchUserRole: (
    role: UserRoleType, 
    approved?: boolean, 
    adminRole?: AdminRoleLevel, 
    deptId?: string
  ) => void;
  loginAsStudent: () => void;
  loginAsFaculty: () => void;
  loginAsAdmin: () => void;
  loginAsDeptAdmin: (deptId: string) => void;
  loginWithSupabaseProfile: (profile: Profile) => void;
  isPreviewing: boolean;
  previewProfile: Profile | null;
  startPreviewAs: (profile: Profile) => void;
  exitPreview: () => void;
  logout: () => Promise<void>;
}

const AdminAuthContext = createContext<AdminAuthContextType | undefined>(undefined);

const AUTH_STORAGE_KEY = 'unicampus_auth_current_user';
const PREVIEW_STORAGE_KEY = 'unicampus_role_preview_profile';
const SCOPE_STORAGE_KEY = 'unicampus_admin_scope_dept';
const AUTH_SCHEMA_VERSION_KEY = 'unicampus_auth_schema_version';
const AUTH_SCHEMA_VERSION = 'v4-sandbox';
const SANDBOX_CREATED_AT = '2026-01-01T00:00:00.000Z';

function isValidStoredProfile(value: unknown): value is Profile {
  if (!value || typeof value !== 'object') return false;
  const candidate = value as Partial<Profile>;
  return (
    typeof candidate.id === 'string' &&
    candidate.id.trim().length > 0 &&
    typeof candidate.full_name === 'string' &&
    typeof candidate.email === 'string' &&
    (candidate.role === 'student' ||
      candidate.role === 'teacher' ||
      candidate.role === 'admin') &&
    typeof candidate.is_approved === 'boolean'
  );
}

function syncRolePreviewCookie(role: UserRoleType | null) {
  if (typeof document === 'undefined') return;
  if (role) {
    document.cookie = `${ROLE_PREVIEW_COOKIE_NAME}=${encodeURIComponent(role)}; path=/; SameSite=Lax`;
  } else {
    document.cookie = `${ROLE_PREVIEW_COOKIE_NAME}=; path=/; max-age=0; SameSite=Lax`;
  }
}

function clearStoredPreviewStorage() {
  if (typeof window === 'undefined') return;
  try {
    sessionStorage.removeItem(PREVIEW_STORAGE_KEY);
  } catch {
    // ignore
  }
  syncRolePreviewCookie(null);
}

function readStoredPreviewProfile(): Profile | null {
  if (typeof window === 'undefined') return null;
  try {
    const storedPreview = sessionStorage.getItem(PREVIEW_STORAGE_KEY);
    if (!storedPreview) return null;
    const parsedPreview = JSON.parse(storedPreview);
    if (isValidStoredProfile(parsedPreview)) {
      return parsedPreview;
    }
    clearStoredPreviewStorage();
    return null;
  } catch {
    clearStoredPreviewStorage();
    return null;
  }
}

export function buildSandboxProfile(
  role: UserRoleType,
  options?: {
    approved?: boolean;
    adminRole?: AdminRoleLevel;
    deptId?: string;
    deptName?: string;
  }
): Profile {
  const approved = options?.approved ?? true;
  const accountStatus: 'active' | 'pending' = approved ? 'active' : 'pending';

  if (role === 'admin') {
    if (options?.adminRole === 'dept_admin' && options.deptId) {
      const existingDeptAdmin = INITIAL_PROFILES.find(
        (p) =>
          p.role === 'admin' &&
          p.admin_role === 'dept_admin' &&
          p.department_id === options.deptId
      );
      if (existingDeptAdmin) {
        return {
          ...existingDeptAdmin,
          is_approved: approved,
          account_status: accountStatus,
        };
      }
      const cleanDeptCode = options.deptId
        .replace(/^dept-/i, '')
        .trim()
        .toUpperCase();
      const cleanSlug =
        options.deptId
          .replace(/^dept-/i, '')
          .trim()
          .toLowerCase() || 'dept';
      const deptLabel = options.deptName || cleanDeptCode || 'Department';
      return {
        id: `sandbox-admin-${options.deptId}`,
        full_name: `${deptLabel} Admin`,
        email: `${cleanSlug}.admin@institution.edu`,
        role: 'admin',
        admin_role: 'dept_admin',
        department_id: options.deptId,
        department_name: deptLabel,
        semester_id: null,
        semester_name: null,
        teacher_code: null,
        student_id: null,
        avatar_url: '',
        is_approved: approved,
        account_status: accountStatus,
        created_at: SANDBOX_CREATED_AT,
      };
    }

    const existingSuperAdmin =
      INITIAL_PROFILES.find((p) => p.id === 'user-admin-1') ||
      INITIAL_PROFILES.find(
        (p) => p.role === 'admin' && p.admin_role === 'super_admin'
      );
    if (existingSuperAdmin) {
      return {
        ...existingSuperAdmin,
        is_approved: approved,
        account_status: accountStatus,
      };
    }

    return {
      id: 'sandbox-admin',
      full_name: 'Demo Administrator',
      email: 'admin@institution.edu',
      role: 'admin',
      admin_role: 'super_admin',
      department_id: '',
      department_name: 'Administration',
      semester_id: null,
      semester_name: null,
      teacher_code: null,
      student_id: null,
      avatar_url: '',
      is_approved: approved,
      account_status: accountStatus,
      created_at: SANDBOX_CREATED_AT,
    };
  }

  if (role === 'teacher') {
    const existingTeacher =
      INITIAL_PROFILES.find((p) => p.id === 'user-teach-1') ||
      INITIAL_PROFILES.find((p) => p.role === 'teacher');
    if (existingTeacher) {
      return {
        ...existingTeacher,
        is_approved: approved,
        account_status: accountStatus,
      };
    }

    return {
      id: 'sandbox-faculty',
      full_name: 'Demo Faculty',
      email: 'faculty@institution.edu',
      role: 'teacher',
      department_id: options?.deptId ?? '',
      department_name: options?.deptName ?? 'Academic Department',
      semester_id: null,
      semester_name: null,
      teacher_code: null,
      student_id: null,
      avatar_url: '',
      is_approved: approved,
      account_status: accountStatus,
      created_at: SANDBOX_CREATED_AT,
    };
  }

  const existingStudent =
    INITIAL_PROFILES.find((p) => p.id === 'user-stud-1') ||
    INITIAL_PROFILES.find((p) => p.role === 'student');
  if (existingStudent) {
    return {
      ...existingStudent,
      is_approved: approved,
      account_status: accountStatus,
    };
  }

  return {
    id: 'sandbox-student',
    full_name: 'Demo Student',
    email: 'student@institution.edu',
    role: 'student',
    department_id: options?.deptId ?? '',
    department_name: options?.deptName ?? 'Academic Department',
    semester_id: null,
    semester_name: '1st Semester',
    teacher_code: null,
    student_id: null,
    avatar_url: '',
    is_approved: approved,
    account_status: accountStatus,
    created_at: SANDBOX_CREATED_AT,
  };
}

function findStudentProfile(): Profile {
  return buildSandboxProfile('student');
}

function findFacultyProfile(): Profile {
  return buildSandboxProfile('teacher');
}

function findSuperAdminProfile(): Profile {
  return buildSandboxProfile('admin', { adminRole: 'super_admin' });
}

export function AdminAuthProvider({ children }: { children: React.ReactNode }) {
  const [isLoaded, setIsLoaded] = useState(false);
  const [hasExplicitSession, setHasExplicitSession] = useState(false);
  const [activeScopeDeptId, setActiveScopeDeptIdState] = useState<string>('all');
  
  // Start clean with no fake dummy user when live Supabase is connected
  const [baseUser, setCurrentUser] = useState<Profile | null>(() =>
    supabaseSyncBridge.isLive() ? null : findStudentProfile()
  );
  const [previewProfile, setPreviewProfile] = useState<Profile | null>(null);
  const currentUser = previewProfile ?? baseUser;

  const isDemoMode = !supabaseSyncBridge.isLive();

  useEffect(() => {
    let cancelled = false;
    queueMicrotask(() => {
      if (typeof window === 'undefined') {
        if (!cancelled) setIsLoaded(true);
        return;
      }

      const storedScope = localStorage.getItem(SCOPE_STORAGE_KEY);
      if (storedScope) {
        setActiveScopeDeptIdState(storedScope);
      }

      // Live Supabase mode: NEVER trust raw localStorage role JSON or preview storage before verifying session
      if (supabaseSyncBridge.isLive()) {
        void supabaseSyncBridge
          .getCurrentSessionProfile()
          .then((liveProfile) => {
            if (cancelled) return;
            if (liveProfile) {
              setCurrentUser(liveProfile);
              setHasExplicitSession(true);
              localStorage.setItem(AUTH_STORAGE_KEY, JSON.stringify(liveProfile));
              if (liveProfile.role === 'admin') {
                const validPreview = readStoredPreviewProfile();
                if (validPreview) {
                  setPreviewProfile(validPreview);
                  syncRolePreviewCookie(validPreview.role);
                } else {
                  setPreviewProfile(null);
                  clearStoredPreviewStorage();
                }
              } else {
                setPreviewProfile(null);
                clearStoredPreviewStorage();
              }
              void adminService.hydrateFromSupabase();
              adminService.subscribeRealtime();
            } else {
              localStorage.removeItem(AUTH_STORAGE_KEY);
              setCurrentUser(null);
              setHasExplicitSession(false);
              setPreviewProfile(null);
              clearStoredPreviewStorage();
            }
          })
          .catch(() => {
            if (cancelled) return;
            localStorage.removeItem(AUTH_STORAGE_KEY);
            setCurrentUser(null);
            setHasExplicitSession(false);
            setPreviewProfile(null);
            clearStoredPreviewStorage();
          })
          .finally(() => {
            if (!cancelled) setIsLoaded(true);
          });
        return;
      }

      // Demo / Mock mode
      const storedVersion = localStorage.getItem(AUTH_SCHEMA_VERSION_KEY);
      if (storedVersion !== AUTH_SCHEMA_VERSION) {
        localStorage.removeItem(AUTH_STORAGE_KEY);
        localStorage.removeItem(SCOPE_STORAGE_KEY);
        localStorage.setItem(AUTH_SCHEMA_VERSION_KEY, AUTH_SCHEMA_VERSION);
        setPreviewProfile(null);
        clearStoredPreviewStorage();
        setCurrentUser(findStudentProfile());
        setActiveScopeDeptIdState('all');
        setHasExplicitSession(false);
        setIsLoaded(true);
      } else {
        const stored = localStorage.getItem(AUTH_STORAGE_KEY);
        let resolvedUser: Profile = findStudentProfile();
        if (stored) {
          try {
            const parsed: unknown = JSON.parse(stored);
            if (isValidStoredProfile(parsed)) {
              resolvedUser = parsed;
              setCurrentUser(parsed);
              setHasExplicitSession(true);
            } else {
              localStorage.removeItem(AUTH_STORAGE_KEY);
              setCurrentUser(resolvedUser);
              setHasExplicitSession(false);
            }
          } catch (e) {
            console.error('Failed to parse stored auth user', e);
            localStorage.removeItem(AUTH_STORAGE_KEY);
            setCurrentUser(resolvedUser);
            setHasExplicitSession(false);
          }
        } else {
          setCurrentUser(resolvedUser);
          setHasExplicitSession(false);
        }
        if (resolvedUser.role === 'admin') {
          const validPreview = readStoredPreviewProfile();
          if (validPreview) {
            setPreviewProfile(validPreview);
            syncRolePreviewCookie(validPreview.role);
          } else {
            setPreviewProfile(null);
            clearStoredPreviewStorage();
          }
        } else {
          setPreviewProfile(null);
          clearStoredPreviewStorage();
        }
        setIsLoaded(true);
      }
    });

    let authUnsubscribe: (() => void) | null = null;
    if (supabaseSyncBridge.isLive()) {
      const client = getSupabaseClient();
      if (client) {
        const { data: authListener } = client.auth.onAuthStateChange((event) => {
          if (cancelled || event !== 'SIGNED_OUT') return;
          void callSignalingService.endCall().catch(() => {});
          callSignalingService.stopListeningForIncomingCalls();
          void messagesService.disconnect().catch(() => {});
          adminService.clearSessionCache();
          if (typeof window !== 'undefined') {
            localStorage.removeItem(AUTH_STORAGE_KEY);
            localStorage.removeItem(SCOPE_STORAGE_KEY);
          }
          setActiveScopeDeptIdState('all');
          setCurrentUser(null);
          setHasExplicitSession(false);
          setPreviewProfile(null);
          clearStoredPreviewStorage();
        });
        authUnsubscribe = () => authListener.subscription.unsubscribe();
      }
    }

    return () => {
      cancelled = true;
      if (authUnsubscribe) authUnsubscribe();
    };
  }, []);

  // Listen for profiles-updated events and sync currentUser
  useEffect(() => {
    const handleProfilesUpdated = () => {
      try {
        const profiles = adminService.getProfiles();
        setCurrentUser((prev) => {
          if (!prev) return prev;
          const fresh = profiles.find((p) => p.id === prev.id || p.email === prev.email);
          if (fresh) {
            if (typeof window !== 'undefined') {
              localStorage.setItem(AUTH_STORAGE_KEY, JSON.stringify(fresh));
            }
            return fresh;
          }
          return prev;
        });
      } catch (e) {
        console.error('Failed to sync user with updated profiles', e);
      }
    };

    window.addEventListener('unicampus:profiles-updated', handleProfilesUpdated);
    const handlePresenceUpdated = (event: Event) => {
      const nextStatus = (event as CustomEvent<PresenceStatus>).detail;
      if (!nextStatus) return;
      setCurrentUser((prev) => {
        if (!prev) return prev;
        const updated = { ...prev, availability_status: nextStatus };
        if (typeof window !== 'undefined') {
          try {
            localStorage.setItem(AUTH_STORAGE_KEY, JSON.stringify(updated));
          } catch {
            // ignore
          }
        }
        return updated;
      });
    };
    window.addEventListener(PRESENCE_UPDATED_EVENT, handlePresenceUpdated);
    return () => {
      window.removeEventListener('unicampus:profiles-updated', handleProfilesUpdated);
      window.removeEventListener(PRESENCE_UPDATED_EVENT, handlePresenceUpdated);
    };
  }, []);

  useEffect(() => {
    if (baseUser?.availability_status) {
      writeCachedPresenceStatus(
        normalizePresenceStatus(baseUser.availability_status, baseUser.role)
      );
    }
  }, [baseUser?.availability_status, baseUser?.role]);

  const saveUser = useCallback((user: Profile | null) => {
    setCurrentUser(user);
    if (typeof window !== 'undefined') {
      if (user) {
        localStorage.setItem(AUTH_STORAGE_KEY, JSON.stringify(user));
        setHasExplicitSession(true);
      } else {
        localStorage.removeItem(AUTH_STORAGE_KEY);
        setHasExplicitSession(false);
      }
    } else {
      setHasExplicitSession(Boolean(user));
    }
  }, []);

  const setActiveScopeDeptId = useCallback((deptId: string) => {
    setActiveScopeDeptIdState(deptId);
    if (typeof window !== 'undefined') {
      localStorage.setItem(SCOPE_STORAGE_KEY, deptId);
    }
  }, []);

  const clearPreviewState = useCallback(() => {
    setPreviewProfile(null);
    clearStoredPreviewStorage();
  }, []);

  const switchUserRole = (
    role: UserRoleType,
    approved: boolean = true,
    adminRole?: AdminRoleLevel,
    deptId?: string
  ) => {
    if (!isDemoMode) return;
    clearPreviewState();
    if (role === 'admin') {
      const normalizedDeptId = deptId?.trim();
      if (adminRole === 'dept_admin' && normalizedDeptId) {
        const deptAdmin = buildSandboxProfile('admin', {
          approved,
          adminRole: 'dept_admin',
          deptId: normalizedDeptId,
        });
        saveUser(deptAdmin);
        setActiveScopeDeptId(normalizedDeptId);
      } else {
        const superAdmin = buildSandboxProfile('admin', {
          approved,
          adminRole: 'super_admin',
        });
        saveUser(superAdmin);
        setActiveScopeDeptId('all');
      }
    } else if (role === 'teacher') {
      const teacher = buildSandboxProfile('teacher', { approved });
      saveUser(teacher);
    } else {
      const student = buildSandboxProfile('student', { approved });
      saveUser(student);
    }
  };

  const loginAsStudent = () => {
    if (!isDemoMode) return;
    clearPreviewState();
    saveUser(findStudentProfile());
  };

  const loginAsFaculty = () => {
    if (!isDemoMode) return;
    clearPreviewState();
    saveUser(findFacultyProfile());
  };

  const loginAsAdmin = () => {
    if (!isDemoMode) return;
    clearPreviewState();
    saveUser(findSuperAdminProfile());
    setActiveScopeDeptId('all');
  };

  const loginAsDeptAdmin = (deptId: string) => {
    if (!isDemoMode) return;
    clearPreviewState();
    const normalizedDeptId = deptId.trim();
    const deptAdmin = buildSandboxProfile('admin', {
      approved: true,
      adminRole: 'dept_admin',
      deptId: normalizedDeptId,
    });
    saveUser(deptAdmin);
    setActiveScopeDeptId(normalizedDeptId || 'all');
  };

  const loginWithSupabaseProfile = useCallback((profile: Profile) => {
    clearPreviewState();
    saveUser(profile);
    if (profile.role === 'admin' && profile.admin_role === 'dept_admin' && profile.department_id) {
      setActiveScopeDeptId(profile.department_id);
    } else if (profile.role === 'admin') {
      setActiveScopeDeptId('all');
    }
    void adminService.hydrateFromSupabase(true);
    adminService.subscribeRealtime();
  }, [clearPreviewState, saveUser, setActiveScopeDeptId]);

  const startPreviewAs = (profile: Profile) => {
    if (!isDemoMode && baseUser?.role !== 'admin') return;
    setPreviewProfile(profile);
    if (typeof window !== 'undefined') {
      try {
        sessionStorage.setItem(PREVIEW_STORAGE_KEY, JSON.stringify(profile));
      } catch {
        // ignore
      }
      syncRolePreviewCookie(profile.role);
    }
    notifySystem({
      title: 'Role Preview Active',
      message: `Viewing portal as ${profile.full_name} (${profile.role}). Click Exit Preview anytime to return to Admin.`,
      tone: 'neutral',
      durationMs: 4200,
    });
  };

  const exitPreview = () => {
    clearPreviewState();
    notifySystem({
      title: 'Returned to Admin Console',
      message: 'Role preview ended. Your administrator session is active.',
      tone: 'success',
      durationMs: 3200,
    });
  };

  const logout = async (): Promise<void> => {
    try {
      await callSignalingService.endCall();
    } catch {
      // ignore active call teardown errors
    }
    callSignalingService.stopListeningForIncomingCalls();
    try {
      await messagesService.disconnect();
    } catch {
      // ignore realtime disconnect errors
    }
    clearPreviewState();
    if (typeof window !== 'undefined') {
      try {
        localStorage.removeItem(SCOPE_STORAGE_KEY);
      } catch {
        // ignore
      }
    }
    setActiveScopeDeptIdState('all');
    saveUser(null);
    adminService.clearSessionCache();
    await supabaseSyncBridge.signOut();
    notifySystem({
      title: 'Signed out',
      message: 'Your portal session has been closed securely.',
      tone: 'neutral',
      durationMs: 3200,
    });
  };

  const isAdmin = currentUser?.role === 'admin';
  const isSuperAdmin = isAdmin && (currentUser?.admin_role === 'super_admin' || !currentUser?.admin_role);
  const isDeptAdmin = isAdmin && currentUser?.admin_role === 'dept_admin';
  const adminDepartmentId = isDeptAdmin ? (currentUser?.department_id || null) : null;
  const adminDepartmentName = isDeptAdmin ? (currentUser?.department_name || null) : null;
  
  // Effective department scope:
  // For Dept Admin, ALWAYS their assigned department
  // For Super Admin, whatever activeScopeDeptId is selected ('all' or specific)
  const effectiveDeptId = isDeptAdmin ? (currentUser?.department_id || 'all') : activeScopeDeptId;

  const accountStatus: 'active' | 'pending' | 'suspended' | 'rejected' =
    currentUser?.account_status || (currentUser?.is_approved ? 'active' : 'pending');
  const isSuspended = accountStatus === 'suspended';
  const isApproved = Boolean(
    currentUser?.is_approved && !isSuspended && accountStatus !== 'pending' && accountStatus !== 'rejected'
  );

  const canManageUser = (target: Profile): boolean => {
    if (!currentUser || currentUser.role !== 'admin' || !isApproved || isSuspended) {
      return false;
    }
    if (isSuperAdmin) {
      return true;
    }
    if (isDeptAdmin) {
      if (target.role === 'admin') return false;
      return (
        Boolean(currentUser.department_id && target.department_id) &&
        target.department_id === currentUser.department_id
      );
    }
    return false;
  };

  return (
    <AdminAuthContext.Provider
      value={{
        currentUser,
        isAdmin,
        isSuperAdmin,
        isDeptAdmin,
        adminDepartmentId,
        adminDepartmentName,
        activeScopeDeptId,
        setActiveScopeDeptId,
        effectiveDeptId,
        isApproved,
        isSuspended,
        accountStatus,
        hasExplicitSession,
        isDemoMode,
        canManageUser,
        isLoaded,
        switchUserRole,
        loginAsStudent,
        loginAsFaculty,
        loginAsAdmin,
        loginAsDeptAdmin,
        loginWithSupabaseProfile,
        isPreviewing: Boolean(previewProfile),
        previewProfile,
        startPreviewAs,
        exitPreview,
        logout,
      }}
    >
      {children}
    </AdminAuthContext.Provider>
  );
}

export function useAdminAuth() {
  const context = useContext(AdminAuthContext);
  if (!context) {
    throw new Error('useAdminAuth must be used within an AdminAuthProvider');
  }
  return context;
}
