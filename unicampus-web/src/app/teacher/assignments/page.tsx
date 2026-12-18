"use client";

import { Select } from "@/components/ui/Select";

import React, { useEffect, useState } from "react";
import {
  Plus,
  Trash2,
  CheckCircle2,
  ClipboardList,
  FileText,
  Award,
  ExternalLink,
} from "lucide-react";
import { Badge, Button, EmptyState, Modal, PageHeader, Toast } from "@/components/ui";
import {
  assignmentService,
  type AssignmentSubmission,
  type CourseAssignment,
} from "@/lib/services/assignmentService";
import { CANONICAL_COURSES_LIST } from "@/lib/canonicalCampus";
import { resolveFacultyIdentity } from "@/lib/activeIdentity";
import { useMaintenanceLockdown } from "@/lib/adminSettings";
import { adminService, PROGRAMS_UPDATED_EVENT } from "@/lib/services/adminService";
import {
  extractPrivateStorageRef,
  resolveStorageAccessUrl,
} from "@/lib/supabase/client";
import { useAdminAuth } from "@/context/AdminAuthContext";

export default function TeacherAssignmentsPage() {
  const { currentUser, isDemoMode } = useAdminAuth();
  const { isLocked: isMaintenanceLocked, reason: maintenanceReason } =
    useMaintenanceLockdown(currentUser?.role);
  const [metaTick, setMetaTick] = useState(0);
  const faculty = React.useMemo(() => {
    void metaTick;
    return resolveFacultyIdentity(
      currentUser,
      isDemoMode,
      adminService.getDepartments(),
      adminService.getSubjects(),
      adminService.getPrograms()
    );
  }, [currentUser, isDemoMode, metaTick]);
  const [assignments, setAssignments] = useState<CourseAssignment[]>([]);
  const [submissions, setSubmissions] = useState<AssignmentSubmission[]>([]);
  const [createOpen, setCreateOpen] = useState(false);
  const [gradingSubmission, setGradingSubmission] = useState<AssignmentSubmission | null>(null);
  const [gradeMarks, setGradeMarks] = useState("");
  const [gradeFeedback, setGradeFeedback] = useState("");

  const liveCourseOptions = React.useMemo(() => {
    void metaTick;
    const subjects = adminService.getSubjects(faculty.departmentId || undefined);
    const source = subjects.length > 0 ? subjects : adminService.getSubjects();
    if (!isDemoMode && source.length > 0) {
      return source.map((s) => ({
        value: s.code,
        label: `${s.code} — ${s.title}`,
      }));
    }
    return CANONICAL_COURSES_LIST.map((c) => ({
      value: c.code,
      label: `${c.code} — ${c.title}`,
    }));
  }, [faculty.departmentId, isDemoMode, metaTick]);

  // Create form state
  const [courseCode, setCourseCode] = useState(
    faculty.courses[0] || liveCourseOptions[0]?.value || ""
  );
  React.useEffect(() => {
    if (!courseCode) {
      const next = faculty.courses[0] || liveCourseOptions[0]?.value || "";
      if (next) {
        queueMicrotask(() => setCourseCode(next));
      }
    }
  }, [courseCode, faculty.courses, liveCourseOptions]);
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [type, setType] = useState<"Assignment" | "Lab Report" | "Project Milestone">("Assignment");
  const [dueDate, setDueDate] = useState(() =>
    new Date(Date.now() + 7 * 86400000).toISOString().slice(0, 10)
  );
  const [maxMarks, setMaxMarks] = useState("20");
  const [toast, setToast] = useState<{
    open: boolean;
    message: string;
    tone?: "success" | "danger";
  }>({
    open: false,
    message: "",
    tone: "success",
  });

  const handleOpenSubmissionLink = async (
    e: React.MouseEvent<HTMLAnchorElement>,
    link: string
  ) => {
    if (!extractPrivateStorageRef(link)) return;
    e.preventDefault();
    const freshUrl = await resolveStorageAccessUrl(link);
    if (!freshUrl) {
      setToast({
        open: true,
        tone: "danger",
        message: "Could not resolve signed access URL for this submission.",
      });
      return;
    }
    window.open(freshUrl, "_blank", "noopener,noreferrer");
  };

  useEffect(() => {
    void adminService.hydrateFromSupabase();
    void assignmentService.hydrateFromSupabase();
    const sync = () => {
      queueMicrotask(() => {
        setMetaTick((v) => v + 1);
        setAssignments(assignmentService.getAssignments());
        setSubmissions(assignmentService.getSubmissions());
      });
    };
    sync();
    window.addEventListener("unicampus:assignments-updated", sync);
    window.addEventListener("unicampus:departments-updated", sync);
    window.addEventListener(PROGRAMS_UPDATED_EVENT, sync);
    window.addEventListener("storage", sync);
    return () => {
      window.removeEventListener("unicampus:assignments-updated", sync);
      window.removeEventListener("unicampus:departments-updated", sync);
      window.removeEventListener(PROGRAMS_UPDATED_EVENT, sync);
      window.removeEventListener("storage", sync);
    };
  }, []);

  const visibleAssignments = React.useMemo(() => {
    void metaTick;
    if (isDemoMode || currentUser?.role === "admin") return assignments;
    const myCourses = new Set(
      faculty.courses.map((c) => c.trim().toUpperCase())
    );
    const deptSubjects = faculty.departmentId
      ? new Set(
          adminService
            .getSubjects(faculty.departmentId)
            .map((s) => s.code.trim().toUpperCase())
        )
      : null;
    return assignments.filter((a) => {
      if (
        faculty.name &&
        a.instructorName.trim().toLowerCase() === faculty.name.trim().toLowerCase()
      ) {
        return true;
      }
      const code = a.courseCode.trim().toUpperCase();
      if (myCourses.size > 0 && myCourses.has(code)) return true;
      if (deptSubjects && deptSubjects.size > 0) {
        return deptSubjects.has(code);
      }
      return !faculty.departmentId && myCourses.size === 0;
    });
  }, [
    assignments,
    currentUser?.role,
    faculty.courses,
    faculty.departmentId,
    faculty.name,
    isDemoMode,
    metaTick,
  ]);

  const handleCreate = (e: React.FormEvent) => {
    e.preventDefault();
    if (isMaintenanceLocked) {
      setToast({ open: true, tone: "danger", message: maintenanceReason });
      return;
    }
    if (!courseCode.trim()) {
      setToast({ open: true, tone: "danger", message: "Please select a course before publishing." });
      return;
    }
    if (!title.trim()) return;
    const liveSubject = adminService
      .getSubjects()
      .find((s) => s.code.toUpperCase() === courseCode.toUpperCase());
    const course = CANONICAL_COURSES_LIST.find((c) => c.code === courseCode);
    assignmentService.createAssignment(
      {
        courseCode,
        courseTitle: liveSubject?.title || course?.title || courseCode,
        title: title.trim(),
        description:
          description.trim() || "Complete and upload your solution before the deadline.",
        type,
        dueDate,
        maxMarks: parseInt(maxMarks, 10) || 20,
        instructorName: faculty.name,
      },
      {
        instructorId: currentUser?.id,
        departmentId: faculty.departmentId,
      }
    );
    setAssignments(assignmentService.getAssignments());
    setCreateOpen(false);
    setTitle("");
    setDescription("");
    setToast({ open: true, message: `Published "${title.trim()}" to ${courseCode}.` });
  };

  const handleDelete = (id: string, taskTitle: string) => {
    if (isMaintenanceLocked) {
      setToast({ open: true, tone: "danger", message: maintenanceReason });
      return;
    }
    setAssignments(assignmentService.deleteAssignment(id));
    setToast({ open: true, tone: "success", message: `Deleted assignment "${taskTitle}".` });
  };

  const openGradeModal = (sub: AssignmentSubmission) => {
    if (isMaintenanceLocked) {
      setToast({ open: true, tone: "danger", message: maintenanceReason });
      return;
    }
    setGradingSubmission(sub);
    setGradeMarks(sub.marks != null ? String(sub.marks) : "");
    setGradeFeedback(sub.feedback || "");
  };

  const handleSaveGrade = (e: React.FormEvent) => {
    e.preventDefault();
    if (isMaintenanceLocked) {
      setToast({ open: true, tone: "danger", message: maintenanceReason });
      return;
    }
    if (!gradingSubmission || !gradeMarks.trim()) return;
    const targetAsg = assignments.find(
      (a) => a.id === gradingSubmission.assignmentId
    );
    const maxAllowed = targetAsg?.maxMarks ?? 100;
    const parsedMarks = parseFloat(gradeMarks);
    if (!Number.isFinite(parsedMarks) || parsedMarks < 0 || parsedMarks > maxAllowed) {
      setToast({
        open: true,
        tone: "danger",
        message: `Marks must be between 0 and ${maxAllowed}.`,
      });
      return;
    }
    const updated = assignmentService.gradeSubmission(
      gradingSubmission.id,
      parsedMarks,
      gradeFeedback
    );
    setSubmissions(updated);
    setToast({
      open: true,
      tone: "success",
      message: `Published grade (${parsedMarks}) for ${gradingSubmission.studentName}.`,
    });
    setGradingSubmission(null);
  };

  return (
    <div className="w-full space-y-6 pb-14">
      <PageHeader
        title="Assignments & Lab Evaluations"
        description="Publish assignments or lab reports, review student submissions, and release marks & feedback."
        actions={
          <Button
            type="button"
            variant="primary"
            size="sm"
            disabled={isMaintenanceLocked}
            onClick={() => {
              if (isMaintenanceLocked) {
                setToast({ open: true, tone: "danger", message: maintenanceReason });
                return;
              }
              setCreateOpen(true);
            }}
            leftIcon={<Plus className="w-4 h-4" />}
          >
            New Assignment
          </Button>
        }
      />

      {visibleAssignments.length === 0 ? (
        <div className="rounded-2xl bg-surface border border-line p-10">
          <EmptyState
            icon={<ClipboardList className="w-6 h-6" />}
            title="No assignments published yet"
            description="Create your first assignment or lab report for students to submit online."
          />
        </div>
      ) : (
        <div className="space-y-5">
          {visibleAssignments.map((asg) => {
            const asgSubs = submissions.filter((s) => s.assignmentId === asg.id);

            return (
              <div
                key={asg.id}
                className="rounded-2xl bg-surface border border-line p-5 space-y-4"
              >
                <div className="flex flex-col sm:flex-row sm:items-start justify-between gap-3 pb-3 border-b border-line">
                  <div className="space-y-1">
                    <div className="flex items-center gap-2 flex-wrap">
                      <span className="font-mono text-xs font-bold text-brand bg-brand-soft px-2.5 py-0.5 rounded-md">
                        {asg.courseCode}
                      </span>
                      <Badge variant="neutral">{asg.type}</Badge>
                      <span className="text-xs text-fg-muted font-mono">
                        Due {asg.dueDate} • Max {asg.maxMarks} marks
                      </span>
                    </div>
                    <h3 className="text-base font-semibold text-fg">{asg.title}</h3>
                    <p className="text-xs text-fg-muted">{asg.description}</p>
                  </div>

                  <button
                    type="button"
                    disabled={isMaintenanceLocked}
                    onClick={() => handleDelete(asg.id, asg.title)}
                    aria-label={`Delete ${asg.title}`}
                    className="min-w-[44px] min-h-[44px] flex items-center justify-center rounded-xl bg-danger-light/70 hover:bg-danger-light text-danger border border-danger/20 disabled:opacity-40 disabled:cursor-not-allowed transition-colors cursor-pointer shrink-0 self-start"
                  >
                    <Trash2 className="w-4 h-4" />
                  </button>
                </div>

                {/* Student Submissions List */}
                <div className="space-y-2">
                  <div className="text-xs font-semibold text-fg-muted">
                    Student Submissions ({asgSubs.length})
                  </div>
                  {asgSubs.length === 0 ? (
                    <div className="p-4 rounded-xl bg-surface-2 border border-line text-xs text-fg-muted text-center">
                      No student submissions received yet.
                    </div>
                  ) : (
                    <div className="divide-y divide-line border border-line rounded-xl overflow-hidden">
                      {asgSubs.map((sub) => (
                        <div
                          key={sub.id}
                          className="p-3.5 bg-surface-2/60 flex flex-col sm:flex-row sm:items-center justify-between gap-3 text-xs"
                        >
                          <div className="min-w-0 space-y-0.5">
                            <div className="flex items-center gap-2 flex-wrap">
                              <strong className="text-fg">{sub.studentName}</strong>
                              <span className="font-mono text-[11px] text-fg-muted">
                                {sub.studentId}
                              </span>
                              {sub.status === "Graded" ? (
                                <Badge variant="success">
                                  {sub.marks}/{asg.maxMarks}
                                </Badge>
                              ) : (
                                <Badge variant="warning">Needs Grading</Badge>
                              )}
                            </div>
                            <div className="flex items-center gap-2 flex-wrap text-fg-muted">
                              <span className="inline-flex items-center gap-1.5 min-w-0">
                                <FileText className="w-3.5 h-3.5 text-brand shrink-0" />
                                <span className="truncate">{sub.fileName}</span>
                              </span>
                              {sub.submissionLink && (
                                <a
                                  href={sub.submissionLink}
                                  target="_blank"
                                  rel="noopener noreferrer"
                                  onClick={(e) => handleOpenSubmissionLink(e, sub.submissionLink!)}
                                  className="inline-flex items-center gap-1 text-brand hover:underline font-medium shrink-0"
                                >
                                  <ExternalLink className="w-3 h-3" />
                                  <span>Open Submission</span>
                                </a>
                              )}
                            </div>
                          </div>

                          <Button
                            type="button"
                            variant={sub.status === "Graded" ? "secondary" : "primary"}
                            size="sm"
                            disabled={isMaintenanceLocked}
                            onClick={() => openGradeModal(sub)}
                            leftIcon={
                              sub.status === "Graded" ? (
                                <CheckCircle2 className="w-3.5 h-3.5 text-success" />
                              ) : (
                                <Award className="w-3.5 h-3.5" />
                              )
                            }
                          >
                            {sub.status === "Graded" ? "Edit Grade" : "Grade"}
                          </Button>
                        </div>
                      ))}
                    </div>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      )}

      {/* Create Assignment Modal */}
      <Modal
        open={createOpen}
        onClose={() => setCreateOpen(false)}
        title="Publish New Assignment / Lab Report"
        description="Students enrolled in the selected course will see this immediately on their Assignments page."
        size="md"
      >
        <form onSubmit={handleCreate} className="space-y-4 pt-1">
          <div className="grid grid-cols-2 gap-3">
            <div>
              <label htmlFor="asg-course" className="text-xs font-semibold text-fg block mb-1">
                Course
              </label>
              <Select
                id="asg-course"
                ariaLabel="Course"
                value={courseCode}
                onChange={setCourseCode}
                options={liveCourseOptions}
                size="md"
                variant="surface2"
              />
            </div>
            <div>
              <label htmlFor="asg-type" className="text-xs font-semibold text-fg block mb-1">
                Task Type
              </label>
              <Select
                id="asg-type"
                ariaLabel="Task Type"
                value={type}
                onChange={(val) =>
                  setType(val as "Assignment" | "Lab Report" | "Project Milestone")
                }
                options={[
                  { value: "Assignment", label: "Assignment" },
                  { value: "Lab Report", label: "Lab Report" },
                  { value: "Project Milestone", label: "Project Milestone" },
                ]}
                size="md"
                variant="surface2"
              />
            </div>
          </div>

          <div>
            <label htmlFor="asg-title" className="text-xs font-semibold text-fg block mb-1">
              Title *
            </label>
            <input
              id="asg-title"
              type="text"
              required
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              placeholder="e.g. Lab Report 06: Graph Traversal Analysis"
              className="w-full min-h-[42px] px-3 py-2 rounded-xl bg-surface-2 border border-line text-xs text-fg focus:outline-none focus:border-brand"
            />
          </div>

          <div>
            <label htmlFor="asg-desc" className="text-xs font-semibold text-fg block mb-1">
              Instructions
            </label>
            <textarea
              id="asg-desc"
              rows={3}
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              placeholder="Outline deliverables, formatting requirements, and evaluation rubric..."
              className="w-full rounded-xl bg-surface-2 border border-line p-3 text-xs text-fg focus:outline-none focus:border-brand resize-none"
            />
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div>
              <label htmlFor="asg-due" className="text-xs font-semibold text-fg block mb-1">
                Due Date
              </label>
              <input
                id="asg-due"
                type="date"
                value={dueDate}
                onChange={(e) => setDueDate(e.target.value)}
                className="w-full min-h-[42px] px-3 py-2 rounded-xl bg-surface-2 border border-line text-xs text-fg"
              />
            </div>
            <div>
              <label htmlFor="asg-marks" className="text-xs font-semibold text-fg block mb-1">
                Max Marks
              </label>
              <input
                id="asg-marks"
                type="number"
                min="1"
                max="100"
                value={maxMarks}
                onChange={(e) => setMaxMarks(e.target.value)}
                className="w-full min-h-[42px] px-3 py-2 rounded-xl bg-surface-2 border border-line text-xs font-mono text-fg"
              />
            </div>
          </div>

          <div className="flex justify-end gap-2 pt-2 border-t border-line">
            <Button type="button" variant="secondary" size="md" onClick={() => setCreateOpen(false)}>
              Cancel
            </Button>
            <Button type="submit" variant="primary" size="md" disabled={isMaintenanceLocked}>
              Publish Assignment
            </Button>
          </div>
        </form>
      </Modal>

      {/* Grade Submission Modal */}
      <Modal
        open={Boolean(gradingSubmission)}
        onClose={() => setGradingSubmission(null)}
        title={gradingSubmission ? `Evaluate: ${gradingSubmission.studentName}` : "Evaluate Submission"}
        description={gradingSubmission ? `File: ${gradingSubmission.fileName}` : undefined}
        size="sm"
      >
        <form onSubmit={handleSaveGrade} className="space-y-4 pt-1">
          <div>
            <label htmlFor="grade-marks" className="text-xs font-semibold text-fg block mb-1">
              Awarded Marks *
            </label>
            <input
              id="grade-marks"
              type="number"
              step="0.5"
              required
              value={gradeMarks}
              onChange={(e) => setGradeMarks(e.target.value)}
              placeholder="e.g. 18"
              className="w-full min-h-[42px] px-3 py-2 rounded-xl bg-surface-2 border border-line text-sm font-mono text-fg focus:outline-none focus:border-brand"
            />
          </div>
          <div>
            <label htmlFor="grade-fb" className="text-xs font-semibold text-fg block mb-1">
              Instructor Feedback
            </label>
            <textarea
              id="grade-fb"
              rows={3}
              value={gradeFeedback}
              onChange={(e) => setGradeFeedback(e.target.value)}
              placeholder="Write constructive feedback for the student..."
              className="w-full rounded-xl bg-surface-2 border border-line p-3 text-xs text-fg focus:outline-none focus:border-brand resize-none"
            />
          </div>
          <div className="flex justify-end gap-2 pt-2 border-t border-line">
            <Button type="button" variant="secondary" size="md" onClick={() => setGradingSubmission(null)}>
              Cancel
            </Button>
            <Button type="submit" variant="primary" size="md" disabled={isMaintenanceLocked}>
              Save &amp; Publish Grade
            </Button>
          </div>
        </form>
      </Modal>

      <Toast
        open={toast.open}
        tone={toast.tone || "success"}
        message={toast.message}
        onClose={() => setToast((prev) => ({ ...prev, open: false }))}
      />
    </div>
  );
}
