/**
 * UniCampus Canonical Notice Data, Resolvers & Export Utilities
 */

export interface NoticeItem {
  id: string;
  refNo: string;
  category: "EXAM SCHEDULE" | "ACADEMIC" | "EVENTS" | "ADMINISTRATION";
  categoryKey: "exam" | "academic" | "events" | "admin";
  categoryColor: {
    bg: string;
    text: string;
    border: string;
  };
  title: string;
  summary: string;
  body: string[];
  author: string;
  authorDesignation: string;
  authorCouncil: string;
  department: string;
  dateStr: string;
  timeStr: string;
  academicSession: string;
  targetAudience: string;
  attachmentName?: string;
  attachmentSize?: string;
  attachments?: { name: string; url: string }[];
  pinnedUrgent?: boolean;
  sha256: string;
  protocols?: {
    title: string;
    items: string[];
  };
  scheduleTable?: {
    title: string;
    headers: string[];
    rows: {
      code: string;
      title: string;
      col1: string;
      col2: string;
      col3: string;
    }[];
  };
}

export const OFFICIAL_NOTICES: NoticeItem[] = [];

export function resolveNoticeById(id?: string): NoticeItem | null {
  if (!id) return OFFICIAL_NOTICES[0] ?? null;
  const byId = OFFICIAL_NOTICES.find((n) => n.id === id);
  if (byId) return byId;

  const num = Number(id);
  if (!isNaN(num) && Number.isInteger(num) && num >= 1 && num <= OFFICIAL_NOTICES.length) {
    return OFFICIAL_NOTICES[num - 1] ?? null;
  }

  return OFFICIAL_NOTICES[0] ?? null;
}

export function buildCircularTextExport(notice: NoticeItem): string {
  return `=======================================================
${notice.department.toUpperCase()} • UNICAMPUS
Official Institutional Circular
=======================================================
Reference Number: ${notice.refNo}
Date of Release : ${notice.dateStr}
Academic Term   : ${notice.academicSession}
Issued By       : ${notice.author} (${notice.authorDesignation})
Department      : ${notice.department}
Verification    : Verified Official Institutional Circular
Reference No    : ${notice.refNo}
=======================================================

TITLE: ${notice.title}

STATEMENT OF CIRCULAR:
${notice.body.join("\n\n")}

${notice.protocols ? `${notice.protocols.title}:\n` + notice.protocols.items.map((i, idx) => `  ${idx + 1}. ${i}`).join("\n") + "\n" : ""}${notice.scheduleTable ? `\n${notice.scheduleTable.title.toUpperCase()}:\n` + notice.scheduleTable.rows.map(r => `  - [${r.code}] ${r.title} | Date: ${r.col1} | Slot: ${r.col2} | Venue: ${r.col3}`).join("\n") + "\n" : ""}
=======================================================
Digitally Signed by:
${notice.author}
${notice.authorDesignation}
${notice.authorCouncil}
=======================================================`;
}
