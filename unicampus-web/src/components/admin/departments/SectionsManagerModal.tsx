"use client";

import React, { useMemo, useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  Check,
  Plus,
  Trash2,
  Pencil,
  Users,
  Building2,
  Sun,
  Moon,
  Globe,
  X,
} from "lucide-react";
import {
  Badge,
  Button,
  Collapse,
  EmptyState,
  Modal,
  Select,
} from "@/components/ui";
import {
  bdEducationService,
  BD_ERP_UPDATED_EVENT,
} from "@/lib/services/bdEducationService";
import type { DepartmentData } from "./departmentsData";
import type { AcademicSection, ShiftName, VersionMedium } from "@/types/admin";

interface SectionsManagerModalProps {
  dept: DepartmentData | null;
  onClose: () => void;
  allFaculty: {
    id: string;
    name: string;
    departmentId: string;
    code?: string | null;
  }[];
  onShowToast: (msg: string) => void;
}

const SHIFT_OPTIONS = [
  { value: "Morning", label: "Morning Shift" },
  { value: "Day", label: "Day Shift" },
  { value: "Evening", label: "Evening Shift" },
];

const VERSION_OPTIONS = [
  { value: "Bangla Version", label: "Bangla Version" },
  { value: "English Version", label: "English Version" },
];

const INPUT_CLASS =
  "w-full h-11 px-3.5 rounded-xl bg-surface border border-line text-sm text-fg placeholder:text-fg-muted focus:border-brand focus:ring-2 focus:ring-brand/15 focus:outline-none transition-colors";

export function SectionsManagerModal({
  dept,
  onClose,
  allFaculty,
  onShowToast,
}: SectionsManagerModalProps) {
  const prefersReducedMotion = useReducedMotion();
  const [tick, setTick] = useState(0);
  const terms = useMemo(
    () =>
      dept?.termLabels && dept.termLabels.length > 0
        ? dept.termLabels
        : ["Class 1", "Class 2", "Class 3"],
    [dept]
  );

  const [selectedTerm, setSelectedTerm] = useState<string>(terms[0] || "Class 1");
  const [isFormOpen, setIsFormOpen] = useState(false);
  const [editingSectionId, setEditingSectionId] = useState<string | null>(null);
  const [shiftName, setShiftName] = useState<ShiftName>("Morning");
  const [sectionName, setSectionName] = useState("");
  const [versionMedium, setVersionMedium] =
    useState<VersionMedium>("Bangla Version");
  const [classTeacherId, setClassTeacherId] = useState<string>("");
  const [roomNumber, setRoomNumber] = useState("Room 101");
  const [capacity, setCapacity] = useState("45");

  const activeTerm = terms.includes(selectedTerm) ? selectedTerm : terms[0];

  const sections = useMemo<AcademicSection[]>(() => {
    void tick;
    if (!dept) return [];
    return bdEducationService.getSections(dept.id);
  }, [dept, tick]);

  const termSections = useMemo(
    () => sections.filter((s) => s.term_name === activeTerm),
    [sections, activeTerm]
  );

  const teacherOptions = useMemo(
    () => [
      { value: "", label: "Unassigned" },
      ...allFaculty.map((f) => ({
        value: f.id,
        label: f.code ? `${f.name} (${f.code})` : f.name,
      })),
    ],
    [allFaculty]
  );

  const openCreateForm = () => {
    setEditingSectionId(null);
    setShiftName("Morning");
    setSectionName("");
    setVersionMedium("Bangla Version");
    setClassTeacherId("");
    setRoomNumber("Room 101");
    setCapacity("45");
    setIsFormOpen(true);
  };

  const openEditForm = (sec: AcademicSection) => {
    setEditingSectionId(sec.id);
    setShiftName(sec.shift_name);
    setSectionName(sec.section_name);
    setVersionMedium(sec.version_medium);
    setClassTeacherId(sec.class_teacher_id || "");
    setRoomNumber(sec.room_number || "Room 101");
    setCapacity(String(sec.capacity || 45));
    setIsFormOpen(true);
  };

  const closeForm = () => {
    setIsFormOpen(false);
    setEditingSectionId(null);
  };

  const handleSubmitSection = (e: React.FormEvent) => {
    e.preventDefault();
    if (!dept) return;
    const cleanName = sectionName.trim();
    if (!cleanName) return;
    const teacher = allFaculty.find((f) => f.id === classTeacherId);
    bdEducationService.upsertSection({
      id: editingSectionId || undefined,
      department_id: dept.id,
      term_name: activeTerm,
      shift_name: shiftName,
      section_name: cleanName,
      version_medium: versionMedium,
      class_teacher_id: teacher?.id ?? null,
      class_teacher_name: teacher?.name ?? null,
      room_number: roomNumber.trim() || "Room 101",
      capacity: parseInt(capacity, 10) || 45,
    });
    setTick((t) => t + 1);
    window.dispatchEvent(new Event(BD_ERP_UPDATED_EVENT));
    onShowToast(
      editingSectionId
        ? `Updated ${cleanName} (${shiftName} Shift) for ${activeTerm}.`
        : `Added ${cleanName} (${shiftName} Shift) to ${activeTerm}.`
    );
    closeForm();
  };

  const handleDelete = (sec: AcademicSection) => {
    bdEducationService.deleteSection(sec.id);
    if (editingSectionId === sec.id) {
      closeForm();
    }
    setTick((t) => t + 1);
    onShowToast(`Removed ${sec.section_name} from ${sec.term_name}.`);
  };

  return (
    <Modal
      open={Boolean(dept)}
      onClose={onClose}
      size="lg"
      title={`Shifts, Sections & Class Teachers${dept ? ` — ${dept.name}` : ""}`}
      description="Create unlimited sections per class or term across Morning, Day, or Evening shifts with dedicated Class Teachers."
    >
      <div className="space-y-5">
        {/* Top Row: Class/Term Tabs + Add New Section CTA */}
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-1.5 overflow-x-auto pb-0.5 [scrollbar-width:none] min-w-0 flex-1">
            {terms.map((t) => {
              const count = sections.filter((s) => s.term_name === t).length;
              const active = t === activeTerm;
              return (
                <button
                  key={t}
                  type="button"
                  onClick={() => {
                    setSelectedTerm(t);
                    closeForm();
                  }}
                  className={`min-h-[40px] px-3.5 py-1.5 rounded-xl text-xs font-semibold border transition-colors shrink-0 cursor-pointer inline-flex items-center gap-1.5 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand ${
                    active
                      ? "bg-brand text-on-brand border-brand"
                      : "bg-surface-2 text-fg-muted border-line hover:text-fg hover:border-brand/40"
                  }`}
                >
                  <span>{t}</span>
                  {count > 0 && (
                    <span
                      className={`px-1.5 py-0.5 rounded text-[11px] tabular-nums ${
                        active
                          ? "bg-on-brand/20 text-on-brand"
                          : "bg-surface text-fg-muted"
                      }`}
                    >
                      {count}
                    </span>
                  )}
                </button>
              );
            })}
          </div>

          <Button
            type="button"
            variant={isFormOpen && !editingSectionId ? "secondary" : "primary"}
            size="sm"
            onClick={() =>
              isFormOpen && !editingSectionId ? closeForm() : openCreateForm()
            }
            className="h-10 px-4 shrink-0 whitespace-nowrap"
          >
            {isFormOpen && !editingSectionId ? (
              <>
                <X className="w-4 h-4" />
                <span>Cancel</span>
              </>
            ) : (
              <>
                <Plus className="w-4 h-4" />
                <span>Add New Section</span>
              </>
            )}
          </Button>
        </div>

        {/* Progressive Disclosure Create / Edit Section Form */}
        <Collapse open={isFormOpen}>
          <form
            onSubmit={handleSubmitSection}
            className="p-4 rounded-2xl bg-surface-2 border border-line space-y-4"
          >
            <div className="flex items-center justify-between gap-2">
              <div className="text-sm font-semibold text-fg">
                {editingSectionId
                  ? `Edit Section — ${activeTerm}`
                  : `New Section — ${activeTerm}`}
              </div>
              <button
                type="button"
                onClick={closeForm}
                aria-label="Close section form"
                className="w-8 h-8 rounded-lg text-fg-muted hover:text-fg hover:bg-surface flex items-center justify-center cursor-pointer transition-colors"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
              <div>
                <label className="block text-xs font-medium text-fg-muted mb-1.5">
                  Shift
                </label>
                <Select
                  value={shiftName}
                  onChange={(v) => setShiftName(v as ShiftName)}
                  options={SHIFT_OPTIONS}
                  variant="surface"
                  size="md"
                  className="h-11"
                />
              </div>
              <div>
                <label
                  htmlFor="section-name-input"
                  className="block text-xs font-medium text-fg-muted mb-1.5"
                >
                  Section Name
                </label>
                <input
                  id="section-name-input"
                  type="text"
                  value={sectionName}
                  onChange={(e) => setSectionName(e.target.value)}
                  placeholder="e.g. Section C, Padma"
                  className={INPUT_CLASS}
                  required
                />
              </div>
              <div>
                <label className="block text-xs font-medium text-fg-muted mb-1.5">
                  Version / Medium
                </label>
                <Select
                  value={versionMedium}
                  onChange={(v) => setVersionMedium(v as VersionMedium)}
                  options={VERSION_OPTIONS}
                  variant="surface"
                  size="md"
                  className="h-11"
                />
              </div>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
              <div>
                <label className="block text-xs font-medium text-fg-muted mb-1.5">
                  Class Teacher
                </label>
                <Select
                  value={classTeacherId}
                  onChange={setClassTeacherId}
                  options={teacherOptions}
                  variant="surface"
                  size="md"
                  className="h-11"
                />
              </div>
              <div>
                <label
                  htmlFor="section-room-input"
                  className="block text-xs font-medium text-fg-muted mb-1.5"
                >
                  Room No.
                </label>
                <input
                  id="section-room-input"
                  type="text"
                  value={roomNumber}
                  onChange={(e) => setRoomNumber(e.target.value)}
                  placeholder="e.g. Room 204"
                  className={INPUT_CLASS}
                />
              </div>
              <div>
                <label
                  htmlFor="section-capacity-input"
                  className="block text-xs font-medium text-fg-muted mb-1.5"
                >
                  Seat Capacity
                </label>
                <input
                  id="section-capacity-input"
                  type="number"
                  min={5}
                  max={300}
                  value={capacity}
                  onChange={(e) => setCapacity(e.target.value)}
                  className={`${INPUT_CLASS} tabular-nums [appearance:textfield] [&::-webkit-outer-spin-button]:appearance-none [&::-webkit-inner-spin-button]:appearance-none`}
                />
              </div>
            </div>

            <div className="flex items-center justify-end gap-2 pt-1">
              <Button
                type="button"
                variant="secondary"
                size="sm"
                onClick={closeForm}
                className="h-11 px-4"
              >
                Cancel
              </Button>
              <Button
                type="submit"
                variant="primary"
                size="sm"
                className="h-11 px-5"
              >
                {editingSectionId ? (
                  <Check className="w-4 h-4" />
                ) : (
                  <Plus className="w-4 h-4" />
                )}
                <span>{editingSectionId ? "Update Section" : "Add Section"}</span>
              </Button>
            </div>
          </form>
        </Collapse>

        {/* Configured Sections List (stable min-height + smooth tab crossfade) */}
        <div className="min-h-[220px] relative">
          <AnimatePresence mode="wait" initial={false}>
            <motion.div
              key={activeTerm}
              initial={prefersReducedMotion ? false : { opacity: 0, y: 6 }}
              animate={{ opacity: 1, y: 0 }}
              exit={prefersReducedMotion ? { opacity: 0 } : { opacity: 0, y: -4 }}
              transition={
                prefersReducedMotion
                  ? { duration: 0 }
                  : { duration: 0.16, ease: [0.16, 1, 0.3, 1] }
              }
            >
              {termSections.length === 0 ? (
                <div className="min-h-[220px] flex items-center justify-center rounded-2xl border border-dashed border-line bg-surface-2/40">
                  <EmptyState
                    icon={<Building2 className="w-6 h-6" />}
                    title={`No sections configured for ${activeTerm}`}
                    description="Click 'Add New Section' above to create Morning, Day, or Evening shift sections."
                    className="py-6"
                  />
                </div>
              ) : (
                <div className="space-y-2.5 max-h-[300px] overflow-y-auto pr-1">
                  {termSections.map((sec) => (
                    <div
                      key={sec.id}
                      className="p-3.5 rounded-xl bg-surface border border-line flex flex-wrap items-center justify-between gap-3"
                    >
                      <div className="min-w-0 space-y-1">
                        <div className="flex items-center gap-2 flex-wrap">
                          <span className="text-sm font-semibold text-fg">
                            {sec.section_name}
                          </span>
                          <Badge
                            variant={sec.shift_name === "Morning" ? "warning" : "brand"}
                          >
                            {sec.shift_name === "Morning" ? (
                              <Sun className="w-3 h-3 mr-1 inline" />
                            ) : (
                              <Moon className="w-3 h-3 mr-1 inline" />
                            )}
                            {sec.shift_name}
                          </Badge>
                          <Badge variant="neutral">
                            <Globe className="w-3 h-3 mr-1 inline" />
                            {sec.version_medium}
                          </Badge>
                        </div>
                        <div className="text-xs text-fg-muted flex flex-wrap items-center gap-3">
                          <span className="inline-flex items-center gap-1">
                            <Users className="w-3.5 h-3.5" />
                            Class Teacher:{" "}
                            <strong className="text-fg font-medium">
                              {sec.class_teacher_name || "Unassigned"}
                            </strong>
                          </span>
                          <span>Room: {sec.room_number}</span>
                          <span className="tabular-nums">Cap: {sec.capacity}</span>
                        </div>
                      </div>
                      <div className="flex items-center gap-1.5 shrink-0">
                        <button
                          type="button"
                          onClick={() => openEditForm(sec)}
                          aria-label={`Edit ${sec.section_name}`}
                          className="min-h-[40px] min-w-[40px] rounded-xl border border-line bg-surface-2 text-fg-muted hover:text-brand hover:border-brand/40 hover:bg-brand-soft flex items-center justify-center transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                        >
                          <Pencil className="w-4 h-4" />
                        </button>
                        <button
                          type="button"
                          onClick={() => handleDelete(sec)}
                          aria-label={`Remove ${sec.section_name}`}
                          className="min-h-[40px] min-w-[40px] rounded-xl border border-line bg-surface-2 text-fg-muted hover:text-danger hover:border-danger/40 hover:bg-danger-light flex items-center justify-center transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand"
                        >
                          <Trash2 className="w-4 h-4" />
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </motion.div>
          </AnimatePresence>
        </div>
      </div>
    </Modal>
  );
}
