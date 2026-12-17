export type AppLocale = "en" | "bn";

export interface TranslationDictionary {
  common: {
    save: string;
    cancel: string;
    search: string;
    searchEllipsis: string;
    clearFilters: string;
    print: string;
    download: string;
    exportCsv: string;
    active: string;
    pending: string;
    approved: string;
    rejected: string;
    demoMode: string;
    demoShort: string;
    maintenanceLockdown: string;
    all: string;
    loading: string;
    back: string;
    close: string;
    viewAll: string;
    status: string;
    language: string;
    english: string;
    bangla: string;
  };
  nav: {
    sections: Record<string, string>;
    titles: Record<string, string>;
  };
  settings: {
    pageTitle: string;
    teacherSubtitle: string;
    defaultSubtitle: string;
    allChangesSaved: string;
    discard: string;
    savePreferences: string;
    tabGeneral: string;
    tabTeaching: string;
    tabNotifications: string;
    tabSecurity: string;
    languageTitle: string;
    languageSubtitle: string;
    languageLabel: string;
    languageSavedToast: string;
    savedLocallyToast: string;
    savedSyncedToast: string;
    discardedToast: string;
  };
  student: {
    welcomeBack: string;
    dashboardOverview: string;
    academicStanding: string;
    attendance: string;
    activeCourses: string;
    upcomingSchedule: string;
    recentNotices: string;
    financialOverview: string;
    progressTitle: string;
    advisingTitle: string;
    routineTitle: string;
    directoryTitle: string;
    profileTitle: string;
    admitCardTitle: string;
    transcriptTitle: string;
    gpaSimulator: string;
    noGradesYet: string;
  };
  teacher: {
    dashboardTitle: string;
    attendanceTitle: string;
    gradebookTitle: string;
    advisingQueueTitle: string;
    assignmentsTitle: string;
    routineTitle: string;
    materialsTitle: string;
    noticesTitle: string;
    payrollTitle: string;
    profileTitle: string;
    submitGrades: string;
    exportSheet: string;
    importCsv: string;
    assessmentSplit: string;
  };
  guardian: {
    portalTitle: string;
    portalSubtitle: string;
    backToLogin: string;
    lookupTitle: string;
    lookupSubtitle: string;
    phoneLabel: string;
    studentIdLabel: string;
    lookupCta: string;
    demoPreviewCta: string;
    siblingSwitcher: string;
    attendanceSummary: string;
    absentAlerts: string;
    publishedResults: string;
    feeInvoices: string;
    recentCirculars: string;
    acknowledgeAlert: string;
    acknowledged: string;
    noAlerts: string;
    noPublishedResults: string;
    noInvoices: string;
    noCirculars: string;
    accountStatusNotice: string;
    pendingApproval: string;
    suspendedAccount: string;
    rejectedAccount: string;
  };
  notices: {
    title: string;
    subtitle: string;
    verifiedOfficial: string;
    bookmark: string;
    bookmarked: string;
    printNotice: string;
    share: string;
    downloadCircular: string;
    allNotices: string;
    academic: string;
    examSchedule: string;
    events: string;
    administration: string;
    urgent: string;
    saved: string;
    noNoticesFound: string;
  };
}

export const EN_DICT: TranslationDictionary = {
  common: {
    save: "Save",
    cancel: "Cancel",
    search: "Search",
    searchEllipsis: "Search…",
    clearFilters: "Clear filters",
    print: "Print",
    download: "Download",
    exportCsv: "Export CSV",
    active: "Active",
    pending: "Pending",
    approved: "Approved",
    rejected: "Rejected",
    demoMode: "Demo Mode",
    demoShort: "Demo",
    maintenanceLockdown: "Maintenance Lockdown",
    all: "All",
    loading: "Loading…",
    back: "Back",
    close: "Close",
    viewAll: "View All",
    status: "Status",
    language: "Language",
    english: "English",
    bangla: "বাংলা",
  },
  nav: {
    sections: {
      Student: "Student",
      Faculty: "Faculty",
      Admin: "Admin",
      Account: "Account",
      Notices: "Notices",
    },
    titles: {
      Home: "Home",
      Overview: "Overview",
      Programs: "Programs",
      Users: "Users",
      Departments: "Departments",
      "Course Advising": "Course Advising",
      "My Subjects": "My Subjects",
      "My Courses": "My Courses",
      "Advising Approvals": "Advising Approvals",
      Assignments: "Assignments",
      Routine: "Routine",
      Progress: "Progress",
      "Payments & Fees": "Payments & Fees",
      Notices: "Notices",
      "Notice Detail": "Notice Detail",
      Classmates: "Classmates",
      "Student Directory": "Student Directory",
      Faculty: "Faculty",
      Teachers: "Teachers",
      "Teachers & Faculty": "Teachers & Faculty",
      "Faculty Directory": "Faculty Directory",
      "Faculty Profile": "Faculty Profile",
      Materials: "Materials",
      Messages: "Messages",
      Attendance: "Attendance",
      Gradebook: "Gradebook",
      "Payroll & Slips": "Payroll & Slips",
      Profile: "Profile",
      Settings: "Settings",
      "Account Settings": "Account Settings",
      "Results & Tabulation": "Results & Tabulation",
      "Class Promotion": "Class Promotion",
      "Certificates & Board Form": "Certificates & Board Form",
      Finance: "Finance",
      Analytics: "Analytics",
    },
  },
  settings: {
    pageTitle: "Portal Settings",
    teacherSubtitle:
      "Manage your faculty profile, teaching defaults, notifications, and account security.",
    defaultSubtitle:
      "Manage your account security, notification rules, and preferences.",
    allChangesSaved: "All changes saved",
    discard: "Discard",
    savePreferences: "Save Preferences",
    tabGeneral: "General",
    tabTeaching: "Teaching & Office",
    tabNotifications: "Notifications",
    tabSecurity: "Security",
    languageTitle: "Portal Language",
    languageSubtitle:
      "Choose English or বাংলা across navigation, settings, Guardian, Student, and Teacher portals.",
    languageLabel: "Interface Language",
    languageSavedToast: "Portal language updated.",
    savedLocallyToast:
      "Saved locally, but could not sync profile preferences to Supabase.",
    savedSyncedToast: "Preferences saved and synced to your profile.",
    discardedToast: "Unsaved changes discarded",
  },
  student: {
    welcomeBack: "Welcome back",
    dashboardOverview: "Academic Overview",
    academicStanding: "Academic Standing",
    attendance: "Attendance",
    activeCourses: "Active Courses",
    upcomingSchedule: "Today's Schedule",
    recentNotices: "Recent Circulars",
    financialOverview: "Fee & Payment Summary",
    progressTitle: "Academic Progress",
    advisingTitle: "Course Advising",
    routineTitle: "Class Routine",
    directoryTitle: "Batch Directory",
    profileTitle: "Student Profile",
    admitCardTitle: "Exam Admit Card",
    transcriptTitle: "Academic Transcript",
    gpaSimulator: "GPA Simulator",
    noGradesYet: "No published grades yet",
  },
  teacher: {
    dashboardTitle: "Faculty Overview",
    attendanceTitle: "Live Attendance",
    gradebookTitle: "Marks & Gradebook",
    advisingQueueTitle: "Advising Approvals",
    assignmentsTitle: "Assignments",
    routineTitle: "Teaching Routine",
    materialsTitle: "Course Materials",
    noticesTitle: "Faculty Noticeboard",
    payrollTitle: "Payroll & Salary Slips",
    profileTitle: "Faculty Profile",
    submitGrades: "Submit Grades",
    exportSheet: "Export Sheet",
    importCsv: "Import CSV",
    assessmentSplit: "Assessment Weightage",
  },
  guardian: {
    portalTitle: "Parent & Guardian Portal",
    portalSubtitle:
      "Monitor attendance, published exam results, fee invoices, and official campus notices.",
    backToLogin: "Back to Sign In",
    lookupTitle: "Verify Guardian Access",
    lookupSubtitle:
      "Enter your registered guardian phone number and student ID / roll number.",
    phoneLabel: "Registered Guardian Phone",
    studentIdLabel: "Student ID / Roll No.",
    lookupCta: "View Student Report",
    demoPreviewCta: "Load Demo Guardian View",
    siblingSwitcher: "Linked Students",
    attendanceSummary: "Attendance Overview",
    absentAlerts: "Absent Alerts",
    publishedResults: "Published Exam Results",
    feeInvoices: "Fee & Invoice Summary",
    recentCirculars: "Recent Official Circulars",
    acknowledgeAlert: "Acknowledge Alert",
    acknowledged: "Acknowledged",
    noAlerts: "No unacknowledged absent alerts",
    noPublishedResults: "No published exam results available yet",
    noInvoices: "No fee invoices recorded",
    noCirculars: "No published circulars for this unit",
    accountStatusNotice: "Account Status Notice",
    pendingApproval: "Pending Admin Approval",
    suspendedAccount: "Account Suspended",
    rejectedAccount: "Registration Rejected",
  },
  notices: {
    title: "Noticeboard & Circulars",
    subtitle: "Official announcements, exam schedules, and campus circulars.",
    verifiedOfficial: "Verified Official",
    bookmark: "Save Notice",
    bookmarked: "Saved",
    printNotice: "Print",
    share: "Share",
    downloadCircular: "Download Circular",
    allNotices: "All",
    academic: "Academic",
    examSchedule: "Exam Schedule",
    events: "Events",
    administration: "Administration",
    urgent: "Urgent",
    saved: "Saved",
    noNoticesFound: "No published notices match your current filter.",
  },
};

export const BN_DICT: TranslationDictionary = {
  common: {
    save: "সংরক্ষণ করুন",
    cancel: "বাতিল",
    search: "অনুসন্ধান",
    searchEllipsis: "খুঁজুন…",
    clearFilters: "ফিল্টার মুছুন",
    print: "প্রিন্ট",
    download: "ডাউনলোড",
    exportCsv: "CSV এক্সপোর্ট",
    active: "সক্রিয়",
    pending: "অপেক্ষমাণ",
    approved: "অনুমোদিত",
    rejected: "প্রত্যাখ্যাত",
    demoMode: "ডেমো মোড",
    demoShort: "ডেমো",
    maintenanceLockdown: "রক্ষণাবেক্ষণ লকডাউন",
    all: "সবগুলো",
    loading: "লোড হচ্ছে…",
    back: "ফিরে যান",
    close: "বন্ধ করুন",
    viewAll: "সব দেখুন",
    status: "অবস্থা",
    language: "ভাষা",
    english: "English",
    bangla: "বাংলা",
  },
  nav: {
    sections: {
      Student: "শিক্ষার্থী",
      Faculty: "শিক্ষক",
      Admin: "প্রশাসন",
      Account: "অ্যাকাউন্ট",
      Notices: "নোটিশ",
    },
    titles: {
      Home: "হোম",
      Overview: "সারসংক্ষেপ",
      Programs: "প্রোগ্রামসমূহ",
      Users: "ব্যবহারকারী",
      Departments: "বিভাগসমূহ",
      "Course Advising": "কোর্স অ্যাডভাইজিং",
      "My Subjects": "আমার বিষয়সমূহ",
      "My Courses": "আমার কোর্সসমূহ",
      "Advising Approvals": "অ্যাডভাইজিং অনুমোদন",
      Assignments: "অ্যাসাইনমেন্ট",
      Routine: "রুটিন",
      Progress: "অগ্রগতি",
      "Payments & Fees": "বেতন ও ফি",
      Notices: "নোটিশ বোর্ড",
      "Notice Detail": "নোটিশ বিস্তারিত",
      Classmates: "সহপাঠী",
      "Student Directory": "শিক্ষার্থী তালিকা",
      Faculty: "শিক্ষকমণ্ডলী",
      Teachers: "শিক্ষকবৃন্দ",
      "Teachers & Faculty": "শিক্ষক ও অনুষদ",
      "Faculty Directory": "শিক্ষক তালিকা",
      "Faculty Profile": "শিক্ষক প্রোফাইল",
      Materials: "শিক্ষা উপকরণ",
      Messages: "বার্তা",
      Attendance: "উপস্থিতি",
      Gradebook: "নম্বরপত্র ও গ্রেডবুক",
      "Payroll & Slips": "বেতন ও পে-স্লিপ",
      Profile: "প্রোফাইল",
      Settings: "সেটিংস",
      "Account Settings": "অ্যাকাউন্ট সেটিংস",
      "Results & Tabulation": "ফলাফল ও ট্যাবুলেশন",
      "Class Promotion": "শ্রেণি উত্তীর্ণ",
      "Certificates & Board Form": "সনদ ও বোর্ড ফর্ম",
      Finance: "অর্থ ও হিসাব",
      Analytics: "বিশ্লেষণ",
    },
  },
  settings: {
    pageTitle: "পোর্টাল সেটিংস",
    teacherSubtitle:
      "আপনার শিক্ষক প্রোফাইল, পাঠদানের মানদণ্ড, বিজ্ঞপ্তি এবং অ্যাকাউন্ট নিরাপত্তা পরিচালনা করুন।",
    defaultSubtitle:
      "আপনার অ্যাকাউন্ট নিরাপত্তা, বিজ্ঞপ্তি নিয়ম এবং পছন্দসমূহ পরিচালনা করুন।",
    allChangesSaved: "সব পরিবর্তন সংরক্ষিত হয়েছে",
    discard: "বাতিল করুন",
    savePreferences: "পছন্দ সংরক্ষণ করুন",
    tabGeneral: "সাধারণ",
    tabTeaching: "পাঠদান ও অফিস",
    tabNotifications: "বিজ্ঞপ্তি",
    tabSecurity: "নিরাপত্তা",
    languageTitle: "পোর্টালের ভাষা",
    languageSubtitle:
      "নেভিগেশন, সেটিংস, অভিভাবক, শিক্ষার্থী ও শিক্ষক পোর্টালে English অথবা বাংলা নির্বাচন করুন।",
    languageLabel: "ইন্টারফেসের ভাষা",
    languageSavedToast: "পোর্টালের ভাষা হালনাগাদ হয়েছে।",
    savedLocallyToast:
      "লোকালভাবে সংরক্ষিত হয়েছে, তবে Supabase-এ প্রোফাইল সিঙ্ক করা যায়নি।",
    savedSyncedToast: "পছন্দসমূহ সংরক্ষিত ও প্রোফাইলে সিঙ্ক করা হয়েছে।",
    discardedToast: "অসংরক্ষিত পরিবর্তন বাতিল করা হয়েছে",
  },
  student: {
    welcomeBack: "স্বাগতম",
    dashboardOverview: "একাডেমিক সারসংক্ষেপ",
    academicStanding: "একাডেমিক অবস্থান",
    attendance: "উপস্থিতি",
    activeCourses: "চলমান বিষয়সমূহ",
    upcomingSchedule: "আজকের সময়সূচি",
    recentNotices: "সাম্প্রতিক বিজ্ঞপ্তি",
    financialOverview: "ফি ও পেমেন্ট সারসংক্ষেপ",
    progressTitle: "একাডেমিক অগ্রগতি",
    advisingTitle: "কোর্স অ্যাডভাইজিং",
    routineTitle: "ক্লাস রুটিন",
    directoryTitle: "ব্যাচ তালিকা",
    profileTitle: "শিক্ষার্থী প্রোফাইল",
    admitCardTitle: "পরীক্ষার প্রবেশপত্র",
    transcriptTitle: "একাডেমিক ট্রান্সক্রিপ্ট",
    gpaSimulator: "জিপিএ সিমুলেটর",
    noGradesYet: "এখনও কোনো প্রকাশিত ফলাফল নেই",
  },
  teacher: {
    dashboardTitle: "শিক্ষক সারসংক্ষেপ",
    attendanceTitle: "লাইভ উপস্থিতি",
    gradebookTitle: "নম্বর ও গ্রেডবুক",
    advisingQueueTitle: "অ্যাডভাইজিং অনুমোদন",
    assignmentsTitle: "অ্যাসাইনমেন্ট",
    routineTitle: "পাঠদানের রুটিন",
    materialsTitle: "পাঠ্য উপকরণ",
    noticesTitle: "শিক্ষক নোটিশ বোর্ড",
    payrollTitle: "বেতন ও পে-স্লিপ",
    profileTitle: "শিক্ষক প্রোফাইল",
    submitGrades: "নম্বর জমা দিন",
    exportSheet: "শিট এক্সপোর্ট",
    importCsv: "CSV আমদানি",
    assessmentSplit: "মূল্যায়ন নম্বর বিভাজন",
  },
  guardian: {
    portalTitle: "অভিভাবক পোর্টাল",
    portalSubtitle:
      "শিক্ষার্থীর উপস্থিতি, প্রকাশিত পরীক্ষার ফলাফল, বেতন-ফি এবং প্রাতিষ্ঠানিক নোটিশ পর্যবেক্ষণ করুন।",
    backToLogin: "লগইন পাতায় ফিরুন",
    lookupTitle: "অভিভাবক তথ্য যাচাই",
    lookupSubtitle:
      "নিবন্ধিত অভিভাবকের মোবাইল নম্বর এবং শিক্ষার্থীর আইডি / রোল নম্বর লিখুন।",
    phoneLabel: "নিবন্ধিত অভিভাবকের মোবাইল নম্বর",
    studentIdLabel: "শিক্ষার্থী আইডি / রোল নং",
    lookupCta: "শিক্ষার্থীর রিপোর্ট দেখুন",
    demoPreviewCta: "ডেমো অভিভাবক ভিউ দেখুন",
    siblingSwitcher: "যুক্ত শিক্ষার্থীবৃন্দ",
    attendanceSummary: "উপস্থিতির সারসংক্ষেপ",
    absentAlerts: "অনুপস্থিতি সতর্কতা",
    publishedResults: "প্রকাশিত পরীক্ষার ফলাফল",
    feeInvoices: "বেতন ও ফি রসিদ",
    recentCirculars: "সাম্প্রতিক প্রাতিষ্ঠানিক নোটিশ",
    acknowledgeAlert: "সতর্কতা নিশ্চিত করুন",
    acknowledged: "নিশ্চিত করা হয়েছে",
    noAlerts: "কোনো অনিশ্চিত অনুপস্থিতি সতর্কতা নেই",
    noPublishedResults: "এখনও কোনো প্রকাশিত পরীক্ষার ফলাফল নেই",
    noInvoices: "কোনো ফি ইনভয়েস পাওয়া যায়নি",
    noCirculars: "এই বিভাগের জন্য কোনো প্রকাশিত নোটিশ নেই",
    accountStatusNotice: "অ্যাকাউন্ট অবস্থা",
    pendingApproval: "প্রশাসনিক অনুমোদনের অপেক্ষায়",
    suspendedAccount: "অ্যাকাউন্ট স্থগিত",
    rejectedAccount: "নিবন্ধন প্রত্যাখ্যাত",
  },
  notices: {
    title: "নোটিশ বোর্ড ও বিজ্ঞপ্তি",
    subtitle: "প্রাতিষ্ঠানিক ঘোষণা, পরীক্ষার সময়সূচি ও জরুরি বিজ্ঞপ্তি।",
    verifiedOfficial: "যাচাইকৃত প্রাতিষ্ঠানিক",
    bookmark: "সংরক্ষণ করুন",
    bookmarked: "সংরক্ষিত",
    printNotice: "প্রিন্ট",
    share: "শেয়ার",
    downloadCircular: "বিজ্ঞপ্তি ডাউনলোড",
    allNotices: "সবগুলো",
    academic: "একাডেমিক",
    examSchedule: "পরীক্ষার সময়সূচি",
    events: "অনুষ্ঠান",
    administration: "প্রশাসন",
    urgent: "জরুরি",
    saved: "সংরক্ষিত",
    noNoticesFound: "বর্তমান ফিল্টারে কোনো প্রকাশিত নোটিশ পাওয়া যায়নি।",
  },
};

export const DICTIONARIES: Record<AppLocale, TranslationDictionary> = {
  en: EN_DICT,
  bn: BN_DICT,
};
