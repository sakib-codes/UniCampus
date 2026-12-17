"use client";

import { useState, useMemo, useRef, useEffect, useCallback } from "react";
import { useAdminAuth } from "@/context/AdminAuthContext";
import {
  Search,
  GraduationCap,
  UserPlus,
  Download,
  X,
  ChevronLeft,
  ChevronRight,
  Mail,
  Copy,
  Check,
  MessageSquare,
} from "lucide-react";
import { Modal } from "@/components/ui/Modal";
import { Button } from "@/components/ui/Button";
import { resolveFacultyIdentity, resolveStudentIdentity } from "@/lib/activeIdentity";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import { resolveProgramTerminology } from "@/lib/programTerminology";
import type { AcademicProgram, Department, Profile, Subject } from "@/types/admin";
import {
  Student,
  StudentAvatarTone,
} from "@/components/students/studentsData";
import { StudentsStatsStrip } from "@/components/students/StudentsStatsStrip";
import { StudentPeerCard } from "@/components/students/StudentPeerCard";
import { InvitePeerModal } from "@/components/students/InvitePeerModal";

const AVATAR_TONES: StudentAvatarTone[] = [
  "brand",
  "info",
  "success",
  "warning",
  "brand",
];

export default function StudentsPage() {
  const [activeFilter, setActiveFilter] = useState("all");
  const [searchQuery, setSearchQuery] = useState("");
  const [currentPage, setCurrentPage] = useState(1);
  const [isInviteModalOpen, setIsInviteModalOpen] = useState(false);
  const [selectedPeer, setSelectedPeer] = useState<Student | null>(null);
  const [copiedPeerEmail, setCopiedPeerEmail] = useState(false);
  const [liveProfiles, setLiveProfiles] = useState<Profile[]>([]);
  const [liveDepartments, setLiveDepartments] = useState<Department[]>([]);
  const [livePrograms, setLivePrograms] = useState<AcademicProgram[]>([]);
  const [liveSubjects, setLiveSubjects] = useState<Subject[]>([]);

  const searchInputRef = useRef<HTMLInputElement>(null);
  const { currentUser, isDemoMode } = useAdminAuth();
  const isTeacher = currentUser?.role === "teacher";
  const isAdmin = currentUser?.role === "admin";
  const isStaffView = isTeacher || isAdmin;

  useEffect(() => {
    const sync = () => {
      setLiveProfiles(adminService.getProfiles());
      setLiveDepartments(adminService.getDepartments());
      setLivePrograms(adminService.getPrograms());
      setLiveSubjects(adminService.getSubjects());
    };
    queueMicrotask(sync);
    void adminService.hydrateFromSupabase().then((hydrated) => {
      if (hydrated) sync();
    });
    window.addEventListener("unicampus:profiles-updated", sync);
    window.addEventListener("unicampus:departments-updated", sync);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, sync);
    return () => {
      window.removeEventListener("unicampus:profiles-updated", sync);
      window.removeEventListener("unicampus:departments-updated", sync);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, sync);
    };
  }, []);

  const activeStudent = useMemo(
    () =>
      resolveStudentIdentity(
        currentUser,
        isDemoMode,
        liveDepartments,
        livePrograms,
        liveSubjects
      ),
    [currentUser, isDemoMode, liveDepartments, livePrograms, liveSubjects]
  );
  const activeFaculty = useMemo(
    () =>
      resolveFacultyIdentity(
        currentUser,
        isDemoMode,
        liveDepartments,
        liveSubjects,
        livePrograms
      ),
    [currentUser, isDemoMode, liveDepartments, livePrograms, liveSubjects]
  );
  const activeTerminology = useMemo(() => {
    const targetProgramId = isTeacher
      ? activeFaculty.programId || activeFaculty.programSlug
      : activeStudent.programId || activeStudent.programSlug;
    const prog = livePrograms.find(
      (p) => p.id === targetProgramId || p.slug === targetProgramId
    );
    return resolveProgramTerminology(prog);
  }, [
    activeFaculty.programId,
    activeFaculty.programSlug,
    activeStudent.programId,
    activeStudent.programSlug,
    isTeacher,
    livePrograms,
  ]);

  const selfUserId = currentUser?.id ?? "";
  const selfName = currentUser?.full_name?.trim() ?? "";
  const selfStudentId = currentUser?.student_id?.trim() ?? "";

  // Keyboard shortcut listener: press "/" to focus search
  useEffect(() => {
    const handleKeyDown = (e: KeyboardEvent) => {
      if (
        e.key === "/" &&
        !(e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement)
      ) {
        e.preventDefault();
        searchInputRef.current?.focus();
      }
    };
    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, []);

  const allStudentsSource = useMemo<Student[]>(() => {
    const deptMap = new Map(liveDepartments.map((d) => [d.id, d]));
    return liveProfiles
      .filter(
        (p) =>
          p.role === "student" &&
          p.is_approved &&
          p.account_status !== "rejected" &&
          p.account_status !== "suspended"
      )
      .map((p, idx) => {
        const dept = deptMap.get(p.department_id);
        const deptCode =
          dept?.code ||
          p.department_id?.replace(/^dept-/i, "").toUpperCase() ||
          "GEN";
        const semShort = p.semester_name
          ? p.semester_name.replace(" Semester", " Sem")
          : "Unassigned";
        const sectionLabel = p.section_name?.trim() || "";
        const hasHold = Boolean(p.academic_hold || p.financial_hold);
        const tags = [
          ...(sectionLabel ? [sectionLabel] : []),
          p.program_name || dept?.name || "Student",
          p.blood_group ? `Blood ${p.blood_group}` : "Verified Student",
        ];
        return {
          id: p.id,
          name: p.full_name,
          studentId: p.student_id || `STU-${String(idx + 1).padStart(4, "0")}`,
          semester: semShort,
          section: sectionLabel || "—",
          department: deptCode,
          departmentName: p.department_name || dept?.name || deptCode,
          email: p.email,
          phone: p.phone,
          programName: p.program_name,
          skills: tags,
          isActive: !hasHold,
          activeStatusText: hasHold ? "On Hold" : "Active Standing",
          avatarTone: AVATAR_TONES[idx % AVATAR_TONES.length],
        };
      });
  }, [liveDepartments, liveProfiles]);

  const peerRoster = useMemo(
    () =>
      allStudentsSource.filter((student) => {
        const matchesName =
          !!selfName && student.name.toLowerCase() === selfName.toLowerCase();
        const matchesId =
          !!selfStudentId && student.studentId === selfStudentId;
        const matchesUserId =
          !!selfUserId && student.id === selfUserId;
        return !matchesName && !matchesId && !matchesUserId;
      }),
    [allStudentsSource, selfUserId, selfName, selfStudentId]
  );

  const targetSemShort = useMemo(
    () =>
      (activeStudent.semester || activeTerminology.termLabel).replace(
        " Semester",
        " Sem"
      ),
    [activeStudent.semester, activeTerminology.termLabel]
  );

  const targetDeptCode = useMemo(
    () =>
      isTeacher
        ? activeFaculty.departmentCode || "all"
        : activeStudent.departmentCode || "all",
    [activeFaculty.departmentCode, activeStudent.departmentCode, isTeacher]
  );

  const filterTabs = useMemo(() => {
    if (isStaffView) {
      const tabs = [{ id: "all", label: "All Students" }];
      if (targetDeptCode && targetDeptCode !== "all" && targetDeptCode !== "GEN") {
        tabs.push({ id: "cse", label: `${targetDeptCode} Students` });
      }
      tabs.push(
        { id: "active", label: "Active Standing" },
        { id: "hold", label: "On Hold" }
      );
      return tabs;
    }
    return [
      { id: "all", label: "All Peers" },
      { id: "cse", label: `${targetDeptCode} Peers` },
      { id: "sem6", label: activeStudent.semester || activeTerminology.termLabel },
      { id: "active", label: "Active Only" },
    ];
  }, [
    activeStudent.semester,
    activeTerminology.termLabel,
    isStaffView,
    targetDeptCode,
  ]);

  const stats = useMemo(() => {
    const activeCount = peerRoster.filter((s) => s.isActive).length;
    const holdCount = peerRoster.length - activeCount;
    return {
      total: peerRoster.length,
      active: activeCount,
      sixthSem: isStaffView
        ? holdCount
        : peerRoster.filter(
            (s) =>
              s.semester === targetSemShort &&
              s.department.toUpperCase() === targetDeptCode.toUpperCase()
          ).length,
      depts:
        new Set(peerRoster.map((s) => s.department)).size ||
        (liveDepartments.length > 0 ? liveDepartments.length : 0),
    };
  }, [isStaffView, liveDepartments.length, peerRoster, targetDeptCode, targetSemShort]);

  const deptSummary = useMemo(() => {
    const codes = Array.from(
      new Set(
        peerRoster.length > 0
          ? peerRoster.map((s) => s.department).filter(Boolean)
          : liveDepartments.map((d) => d.code).filter(Boolean)
      )
    );
    if (codes.length === 0) return "Campus Units";
    return codes.slice(0, 3).join(", ");
  }, [liveDepartments, peerRoster]);

  const sectionSummary = useMemo(() => {
    if (isStaffView) return `${stats.total - stats.active} hold`;
    const secs = Array.from(
      new Set(
        peerRoster
          .filter(
            (s) =>
              s.semester === targetSemShort &&
              s.section &&
              s.section !== "—"
          )
          .map((s) => s.section)
      )
    );
    return secs.length > 0 ? secs.slice(0, 2).join(" & ") : activeStudent.sectionName;
  }, [
    activeStudent.sectionName,
    isStaffView,
    peerRoster,
    stats.active,
    stats.total,
    targetSemShort,
  ]);

  const filteredStudents = useMemo(() => {
    return peerRoster.filter((student) => {
      const q = searchQuery.toLowerCase().trim();
      const matchesSearch =
        q === "" ||
        student.name.toLowerCase().includes(q) ||
        student.studentId.toLowerCase().includes(q) ||
        student.department.toLowerCase().includes(q) ||
        student.section.toLowerCase().includes(q) ||
        student.skills.some((skill) => skill.toLowerCase().includes(q));

      if (!matchesSearch) return false;

      if (activeFilter === "cse") {
        return student.department.toUpperCase() === targetDeptCode.toUpperCase();
      }
      if (activeFilter === "sem6") return student.semester === targetSemShort;
      if (activeFilter === "active") return student.isActive;
      if (activeFilter === "hold") return !student.isActive;

      return true;
    });
  }, [peerRoster, searchQuery, activeFilter, targetDeptCode, targetSemShort]);

  const pageSize = 6;
  const totalPages = Math.ceil(filteredStudents.length / pageSize) || 1;
  const paginatedStudents = useMemo(() => {
    const startIndex = (currentPage - 1) * pageSize;
    return filteredStudents.slice(startIndex, startIndex + pageSize);
  }, [filteredStudents, currentPage]);

  const handleMessagePeer = useCallback((name: string) => {
    window.dispatchEvent(
      new CustomEvent("open-messaging", { detail: { peerName: name } })
    );
  }, []);

  const handleShowDetails = useCallback((student: Student) => {
    setCopiedPeerEmail(false);
    setSelectedPeer(student);
  }, []);

  const handleExportCSV = useCallback(() => {
    const headers = ["Name", "Student ID", "Department", "Semester", "Section", "Status", "Skills"];
    const rows = filteredStudents.map((s) => [
      `"${s.name}"`,
      `"${s.studentId}"`,
      `"${s.department}"`,
      `"${s.semester}"`,
      `"${s.section}"`,
      `"${s.isActive ? "Online" : "Offline"}"`,
      `"${s.skills.join(", ")}"`,
    ]);
    const csvContent = "data:text/csv;charset=utf-8," + [headers.join(","), ...rows.map((r) => r.join(","))].join("\n");
    const link = document.createElement("a");
    link.setAttribute("href", encodeURI(csvContent));
    link.setAttribute("download", `unicampus_peers_${new Date().toISOString().slice(0, 10)}.csv`);
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
  }, [filteredStudents]);

  return (
    <div className="w-full space-y-6 pb-12">
      {/* 1. PAGE HEADER ROW */}
      <div className="w-full">
        <div className="flex flex-col md:flex-row md:items-end justify-between gap-4 pb-3 border-b border-line">
          <div className="flex flex-col gap-1.5 min-w-0">
            <div className="flex flex-wrap items-center gap-2">
              <span className="px-2.5 py-0.5 rounded-md bg-brand-soft text-brand border border-brand/25 text-xs font-sans font-semibold">
                {isStaffView
                  ? `${new Date().getFullYear()} Directory`
                  : activeStudent.batch.toUpperCase()}
              </span>
              <span className="text-xs text-fg-muted">
                •{" "}
                {isAdmin
                  ? "All Campus Units"
                  : isTeacher
                  ? activeFaculty.departmentName
                  : activeStudent.departmentName}
              </span>
            </div>
            <h1 className="text-2xl md:text-3xl font-semibold tracking-tight text-fg leading-tight">
              {isStaffView ? "Student Directory" : "Student Peers & Directory"}
            </h1>
            <p className="text-xs sm:text-sm text-fg-muted font-normal">
              {isStaffView
                ? "Browse approved student profiles, track academic standing, and coordinate directly across units."
                : "Connect, exchange project insights, and collaborate with enrolled peers across departments."}
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-3 shrink-0">
            {!isStaffView && (
              <button
                type="button"
                onClick={() => setIsInviteModalOpen(true)}
                className="min-h-[44px] px-4 rounded-xl bg-surface hover:bg-surface-2 border border-line text-xs font-semibold text-fg flex items-center gap-2 transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
              >
                <UserPlus className="w-4 h-4 text-fg-muted" aria-hidden="true" />
                <span>Invite Peer</span>
              </button>
            )}
            <button
              type="button"
              onClick={handleExportCSV}
              className="min-h-[44px] px-4 rounded-xl bg-surface hover:bg-surface-2 border border-line text-xs font-semibold text-fg flex items-center gap-2 transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
            >
              <Download className="w-4 h-4 text-fg-muted" aria-hidden="true" />
              <span>Export CSV</span>
            </button>
          </div>
        </div>
      </div>

      {/* 2. STATS STRIP */}
      <StudentsStatsStrip
        stats={stats}
        isStaffView={isStaffView}
        termCardLabel={isStaffView ? "Academic Hold" : activeStudent.semester}
        termCardSublabel={isStaffView ? "Requires review" : "Your batch peers"}
        sectionSummary={sectionSummary}
        deptSummary={deptSummary}
      />

      {/* 3. FILTER & SEARCH TOOLBAR */}
      <div className="w-full">
        <section className="p-4 rounded-2xl bg-surface border border-line flex flex-col md:flex-row items-stretch md:items-center justify-between gap-4">
          <div className="relative w-full md:max-w-[420px] min-w-0">
            <Search
              className="w-4 h-4 text-fg-muted absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none"
              aria-hidden="true"
            />
            <input
              ref={searchInputRef}
              type="text"
              aria-label="Search students by name, ID, or department"
              value={searchQuery}
              onChange={(e) => {
                setSearchQuery(e.target.value);
                setCurrentPage(1);
              }}
              placeholder="Search by name, ID, or department..."
              className="w-full min-h-[44px] pl-10 pr-10 rounded-xl bg-surface-2 border border-line text-xs sm:text-sm text-fg placeholder:text-fg-muted focus:outline-none focus:border-brand focus:ring-2 focus:ring-brand/15 transition-colors duration-150"
            />
            {searchQuery ? (
              <button
                type="button"
                aria-label="Clear search"
                onClick={() => setSearchQuery("")}
                className="absolute right-2.5 top-1/2 -translate-y-1/2 p-1 text-fg-muted hover:text-fg rounded-md cursor-pointer"
              >
                <X className="w-3.5 h-3.5" aria-hidden="true" />
              </button>
            ) : (
              <kbd className="absolute right-3 top-1/2 -translate-y-1/2 px-1.5 py-0.5 rounded bg-surface border border-line text-xs font-mono text-fg-muted pointer-events-none">
                /
              </kbd>
            )}
          </div>

          <div className="w-full md:w-auto flex items-center overflow-x-auto p-1 rounded-xl bg-surface-2 border border-line gap-1">
            {filterTabs.map((tab) => {
              const isActive = activeFilter === tab.id;
              return (
                <button
                  key={tab.id}
                  type="button"
                  onClick={() => {
                    setActiveFilter(tab.id);
                    setCurrentPage(1);
                  }}
                  className={`min-h-[44px] px-3.5 py-1.5 rounded-lg text-xs font-medium tracking-tight transition-colors shrink-0 cursor-pointer flex items-center gap-1.5 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                    isActive
                      ? "bg-surface text-fg font-semibold border border-line/80 shadow-2xs"
                      : "text-fg-muted hover:text-fg"
                  }`}
                >
                  {tab.id === "active" && (
                    <span
                      className="w-1.5 h-1.5 rounded-full bg-success"
                      aria-hidden="true"
                    />
                  )}
                  <span>{tab.label}</span>
                </button>
              );
            })}
          </div>
        </section>
      </div>

      {/* 4. RESPONSIVE 3-COLUMN PEER CARD GRID */}
      {paginatedStudents.length === 0 ? (
        <div className="w-full">
          <div className="p-12 rounded-2xl bg-surface border border-line text-center space-y-3">
            <GraduationCap className="w-12 h-12 text-fg-subtle mx-auto" aria-hidden="true" />
            <h3 className="text-base font-semibold text-fg">
              No peers match your search criteria
            </h3>
            <p className="text-xs text-fg-muted max-w-sm mx-auto">
              Try searching for a different student name, ID, or switching your filter tabs.
            </p>
            <button
              type="button"
              onClick={() => {
                setSearchQuery("");
                setActiveFilter("all");
              }}
              className="min-h-[44px] px-4 py-2 rounded-xl bg-brand text-on-brand text-xs font-semibold hover:bg-brand-hover transition-colors cursor-pointer"
            >
              Reset Filters
            </button>
          </div>
        </div>
      ) : (
        <div className="w-full">
          <section className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-5">
            {paginatedStudents.map((student) => (
              <StudentPeerCard
                key={student.id}
                student={student}
                onMessagePeer={handleMessagePeer}
                onShowDetails={handleShowDetails}
              />
            ))}
          </section>
        </div>
      )}

      {/* 5. PAGINATION FOOTER ROW */}
      <div className="w-full">
        <div className="p-4 rounded-2xl bg-surface border border-line flex flex-col sm:flex-row items-center justify-between gap-3 text-xs text-fg-muted font-sans tabular-nums">
          <div>
            Showing{" "}
            <span className="font-semibold text-fg">
              {filteredStudents.length === 0 ? 0 : (currentPage - 1) * pageSize + 1}–
              {Math.min(currentPage * pageSize, filteredStudents.length)}
            </span>{" "}
            of{" "}
            <span className="font-semibold text-fg">
              {filteredStudents.length}
            </span>{" "}
            enrolled {isStaffView ? "students" : "peers"} •{" "}
            {isStaffView
              ? `${isAdmin ? "Campus Wide" : activeFaculty.departmentName} Directory`
              : `${activeStudent.semester} • ${activeStudent.departmentName} Directory`}
          </div>

          <div className="flex items-center gap-1.5">
            <button
              type="button"
              disabled={currentPage === 1}
              onClick={() => setCurrentPage((p) => Math.max(1, p - 1))}
              className="min-h-[44px] px-3 rounded-lg bg-surface-2 border border-line text-fg hover:bg-canvas disabled:opacity-40 disabled:cursor-not-allowed transition-colors flex items-center gap-1 cursor-pointer"
            >
              <ChevronLeft className="w-3.5 h-3.5" aria-hidden="true" />
              <span>Previous</span>
            </button>

            {Array.from({ length: totalPages }, (_, i) => i + 1).map((page) => (
              <button
                key={page}
                type="button"
                onClick={() => setCurrentPage(page)}
                className={`min-w-[44px] min-h-[44px] rounded-lg font-sans tabular-nums font-semibold transition-colors cursor-pointer ${
                  currentPage === page
                    ? "bg-brand text-on-brand"
                    : "bg-surface-2 border border-line text-fg-muted hover:text-fg"
                }`}
              >
                {page}
              </button>
            ))}

            <button
              type="button"
              disabled={currentPage === totalPages}
              onClick={() => setCurrentPage((p) => Math.min(totalPages, p + 1))}
              className="min-h-[44px] px-3 rounded-lg bg-surface-2 border border-line text-fg hover:bg-canvas disabled:opacity-40 disabled:cursor-not-allowed transition-colors flex items-center gap-1 cursor-pointer"
            >
              <span>Next</span>
              <ChevronRight className="w-3.5 h-3.5" aria-hidden="true" />
            </button>
          </div>
        </div>
      </div>

      {/* 6. MODAL: INVITE PEER */}
      <InvitePeerModal
        open={isInviteModalOpen}
        onClose={() => setIsInviteModalOpen(false)}
      />

      {/* 7. MODAL: PEER PROFILE DOSSIER */}
      <Modal
        open={Boolean(selectedPeer)}
        onClose={() => setSelectedPeer(null)}
        size="sm"
        title={selectedPeer ? selectedPeer.name : "Peer Profile"}
        description={
          selectedPeer
            ? `${selectedPeer.departmentName || selectedPeer.department} • ${selectedPeer.semester}`
            : ""
        }
      >
        {selectedPeer && (
          <div className="space-y-4 pt-1 text-xs">
            <div className="p-3.5 rounded-xl bg-surface-2 border border-line space-y-2">
              <div className="flex items-center justify-between">
                <span className="text-fg-muted">Student ID</span>
                <span className="font-mono font-semibold text-brand">
                  {selectedPeer.studentId}
                </span>
              </div>
              <div className="flex items-center justify-between">
                <span className="text-fg-muted">Department</span>
                <span className="font-semibold text-fg">
                  {selectedPeer.department}
                </span>
              </div>
              <div className="flex items-center justify-between">
                <span className="text-fg-muted">
                  {activeTerminology.termLabel} &amp; Section
                </span>
                <span className="font-semibold text-fg">
                  {selectedPeer.semester} • {selectedPeer.section}
                </span>
              </div>
              {selectedPeer.email && (
                <div className="flex items-center justify-between gap-2 pt-1 border-t border-line">
                  <span className="text-fg-muted flex items-center gap-1">
                    <Mail className="w-3.5 h-3.5" /> Email
                  </span>
                  <button
                    type="button"
                    onClick={() => {
                      navigator.clipboard?.writeText(selectedPeer.email!);
                      setCopiedPeerEmail(true);
                    }}
                    className="inline-flex items-center gap-1 font-medium text-fg hover:text-brand cursor-pointer"
                  >
                    <span className="truncate max-w-[180px]">{selectedPeer.email}</span>
                    {copiedPeerEmail ? (
                      <Check className="w-3.5 h-3.5 text-success" />
                    ) : (
                      <Copy className="w-3.5 h-3.5 text-fg-muted" />
                    )}
                  </button>
                </div>
              )}
            </div>

            {selectedPeer.skills.length > 0 && (
              <div>
                <span className="text-fg-muted font-semibold block mb-1.5">
                  Academic &amp; Co-Curricular Tags
                </span>
                <div className="flex flex-wrap gap-1.5">
                  {selectedPeer.skills.map((tag, idx) => (
                    <span
                      key={idx}
                      className="px-2.5 py-1 rounded-lg bg-surface-2 border border-line text-fg font-medium"
                    >
                      {tag}
                    </span>
                  ))}
                </div>
              </div>
            )}

            <div className="flex items-center justify-end gap-2 pt-2 border-t border-line">
              <Button
                variant="secondary"
                size="sm"
                onClick={() => setSelectedPeer(null)}
              >
                Close
              </Button>
              <Button
                variant="primary"
                size="sm"
                leftIcon={<MessageSquare className="w-3.5 h-3.5" />}
                onClick={() => {
                  const targetName = selectedPeer.name;
                  setSelectedPeer(null);
                  handleMessagePeer(targetName);
                }}
              >
                Message Peer
              </Button>
            </div>
          </div>
        )}
      </Modal>
    </div>
  );
}
