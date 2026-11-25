-- ============================================================================
-- UniCampus Bangladesh School & College Complete Demo Dataset (2026-11-26)
-- File: 20261126_seed_bd_school_college_demo_data.sql
-- Prerequisite: Run 20261125_modular_programs_and_credit_modes.sql
--               and 20261126_bd_education_erp_extensions.sql first.
--
-- 100% Idempotent & FK-Safe (zero auth.users conflicts):
--   1. Enables Primary, Secondary (SSC), and HSC programs
--   2. Seeds all 8 Bangladeshi School/College Groups & Wings (PRI, JSC,
--      SSC-SCI, SSC-BUS, SSC-HUM, HSC-SCI, HSC-BUS, HSC-HUM)
--   3. Seeds every Class/Term (Play..Class 10, HSC 1st/2nd Year)
--   4. Seeds authentic per-class Bangladesh NCTB subjects + 4th Subjects
--   5. Seeds Morning/Day Shifts, Bangla/English Version Sections & Rooms
--   6. Seeds Exam Terms (Half-Yearly, Annual, Pre-Test, SSC Test, HSC Test)
--   7. Seeds sample Class Routines, Notices, Grades (with 4th-subject bonus),
--      Monthly Tuition Bills, and Morning Absent Alerts
-- ============================================================================

-- 0. Ensure governance columns exist on public.departments (safe if 20261124 wasn't run)
ALTER TABLE public.departments
  ADD COLUMN IF NOT EXISTS head_teacher_name TEXT,
  ADD COLUMN IF NOT EXISTS dept_admin_email TEXT,
  ADD COLUMN IF NOT EXISTS office TEXT DEFAULT 'Academic Wing',
  ADD COLUMN IF NOT EXISTS status TEXT DEFAULT 'Accredited • Active',
  ADD COLUMN IF NOT EXISTS total_semesters INTEGER NOT NULL DEFAULT 8;

-- 1. Enable Primary, Secondary (SSC), and HSC programs
UPDATE public.academic_programs
SET is_enabled = TRUE, updated_at = NOW()
WHERE slug IN ('primary', 'secondary_ssc', 'hsc');

-- 2. Upsert all 8 Bangladeshi School & College Academic Units / Groups
WITH prog AS (
  SELECT
    (SELECT id FROM public.academic_programs WHERE slug = 'primary' LIMIT 1) AS pri_id,
    (SELECT id FROM public.academic_programs WHERE slug = 'secondary_ssc' LIMIT 1) AS ssc_id,
    (SELECT id FROM public.academic_programs WHERE slug = 'hsc' LIMIT 1) AS hsc_id
)
INSERT INTO public.departments (
  code, name, faculty, office, status, total_semesters,
  program_id, credit_mode, billing_model, monthly_tuition_fee, head_teacher_name
)
SELECT * FROM (
  SELECT 'PRI',     'Primary Wing (Play – Class 5)',   'Primary Education Division', 'Primary Building, Ground Floor', 'Accredited • Active', 8, (SELECT pri_id FROM prog), 'closed', 'monthly', 3500.00, 'Ms. Nasrin Akter'
  UNION ALL
  SELECT 'JSC',     'Junior Secondary (Class 6 – 8)',  'Secondary School Division',  'Academic Block A, Floor 2',      'Accredited • Active', 3, (SELECT ssc_id FROM prog), 'closed', 'monthly', 4200.00, 'Md. Kamrul Hasan'
  UNION ALL
  SELECT 'SSC-SCI', 'Science Group (SSC)',             'Secondary School Division',  'Science Wing, Floor 3',          'Accredited • Active', 2, (SELECT ssc_id FROM prog), 'closed', 'monthly', 4800.00, 'Dr. Shafiqul Islam'
  UNION ALL
  SELECT 'SSC-BUS', 'Business Studies Group (SSC)',    'Secondary School Division',  'Commerce Wing, Floor 2',         'Accredited • Active', 2, (SELECT ssc_id FROM prog), 'closed', 'monthly', 4500.00, 'Mr. Mahbubur Rahman'
  UNION ALL
  SELECT 'SSC-HUM', 'Humanities Group (SSC)',          'Secondary School Division',  'Arts Wing, Floor 2',             'Accredited • Active', 2, (SELECT ssc_id FROM prog), 'closed', 'monthly', 4400.00, 'Mrs. Farhana Yasmin'
  UNION ALL
  SELECT 'HSC-SCI', 'HSC Science',                     'Higher Secondary College',   'College Science Block, Floor 2', 'Accredited • Active', 2, (SELECT hsc_id FROM prog), 'closed', 'monthly', 5800.00, 'Prof. Rafiqul Alam'
  UNION ALL
  SELECT 'HSC-BUS', 'HSC Business Studies',            'Higher Secondary College',   'College Commerce Block, Floor 2','Accredited • Active', 2, (SELECT hsc_id FROM prog), 'closed', 'monthly', 5500.00, 'Prof. Shirin Sultana'
  UNION ALL
  SELECT 'HSC-HUM', 'HSC Humanities',                  'Higher Secondary College',   'College Arts Block, Floor 2',    'Accredited • Active', 2, (SELECT hsc_id FROM prog), 'closed', 'monthly', 5200.00, 'Prof. Abdur Razzaque'
) AS seed(code, name, faculty, office, status, total_semesters, program_id, credit_mode, billing_model, monthly_tuition_fee, head_teacher_name)
ON CONFLICT (code) DO UPDATE SET
  program_id = EXCLUDED.program_id,
  credit_mode = EXCLUDED.credit_mode,
  billing_model = EXCLUDED.billing_model,
  monthly_tuition_fee = EXCLUDED.monthly_tuition_fee,
  total_semesters = EXCLUDED.total_semesters,
  head_teacher_name = COALESCE(NULLIF(public.departments.head_teacher_name, 'Unassigned'), EXCLUDED.head_teacher_name);

-- 3. Seed All Classes / Terms per Unit
DO $$
DECLARE
  v_dept_id UUID;
  v_idx INT;
  v_term TEXT;
  v_pri_terms TEXT[] := ARRAY['Play','Nursery','KG','Class 1','Class 2','Class 3','Class 4','Class 5'];
  v_jsc_terms TEXT[] := ARRAY['Class 6','Class 7','Class 8'];
  v_ssc_terms TEXT[] := ARRAY['Class 9','Class 10'];
  v_hsc_terms TEXT[] := ARRAY['HSC 1st Year','HSC 2nd Year'];
  v_code TEXT;
BEGIN
  -- Primary (Play..Class 5)
  SELECT id INTO v_dept_id FROM public.departments WHERE code = 'PRI' LIMIT 1;
  IF v_dept_id IS NOT NULL THEN
    FOR v_idx IN 1..array_length(v_pri_terms, 1) LOOP
      v_term := v_pri_terms[v_idx];
      INSERT INTO public.semesters (department_id, name, order_index)
      VALUES (v_dept_id, v_term, v_idx)
      ON CONFLICT (department_id, order_index) DO UPDATE SET name = EXCLUDED.name;
    END LOOP;
  END IF;

  -- Junior Secondary (Class 6..8)
  SELECT id INTO v_dept_id FROM public.departments WHERE code = 'JSC' LIMIT 1;
  IF v_dept_id IS NOT NULL THEN
    FOR v_idx IN 1..array_length(v_jsc_terms, 1) LOOP
      v_term := v_jsc_terms[v_idx];
      INSERT INTO public.semesters (department_id, name, order_index)
      VALUES (v_dept_id, v_term, v_idx)
      ON CONFLICT (department_id, order_index) DO UPDATE SET name = EXCLUDED.name;
    END LOOP;
  END IF;

  -- SSC Groups (Class 9..10)
  FOREACH v_code IN ARRAY ARRAY['SSC-SCI','SSC-BUS','SSC-HUM'] LOOP
    SELECT id INTO v_dept_id FROM public.departments WHERE code = v_code LIMIT 1;
    IF v_dept_id IS NOT NULL THEN
      FOR v_idx IN 1..array_length(v_ssc_terms, 1) LOOP
        v_term := v_ssc_terms[v_idx];
        INSERT INTO public.semesters (department_id, name, order_index)
        VALUES (v_dept_id, v_term, v_idx)
        ON CONFLICT (department_id, order_index) DO UPDATE SET name = EXCLUDED.name;
      END LOOP;
    END IF;
  END LOOP;

  -- HSC Groups (HSC 1st Year..2nd Year)
  FOREACH v_code IN ARRAY ARRAY['HSC-SCI','HSC-BUS','HSC-HUM'] LOOP
    SELECT id INTO v_dept_id FROM public.departments WHERE code = v_code LIMIT 1;
    IF v_dept_id IS NOT NULL THEN
      FOR v_idx IN 1..array_length(v_hsc_terms, 1) LOOP
        v_term := v_hsc_terms[v_idx];
        INSERT INTO public.semesters (department_id, name, order_index)
        VALUES (v_dept_id, v_term, v_idx)
        ON CONFLICT (department_id, order_index) DO UPDATE SET name = EXCLUDED.name;
      END LOOP;
    END IF;
  END LOOP;
END $$;

-- 4. Seed Authentic Per-Class Bangladesh NCTB Subjects (Play..Class 10 + HSC)
WITH raw_subjects(dept_code, term_name, code, title, subj_type, is_opt) AS (
  VALUES
    -- Play
    ('PRI','Play','PRI-P01','Bangla Rhymes & Alphabet','Theory',FALSE),
    ('PRI','Play','PRI-P02','English Rhymes & ABC','Theory',FALSE),
    ('PRI','Play','PRI-P03','Fun with Numbers & Counting','Theory',FALSE),
    ('PRI','Play','PRI-P04','Drawing & Creative Play','Lab',FALSE),
    -- Nursery
    ('PRI','Nursery','PRI-N01','Bangla Alphabet & Simple Words','Theory',FALSE),
    ('PRI','Nursery','PRI-N02','English Phonics & Writing','Theory',FALSE),
    ('PRI','Nursery','PRI-N03','Numbers, Shapes & Addition','Theory',FALSE),
    ('PRI','Nursery','PRI-N04','General Knowledge (Oral)','Theory',FALSE),
    ('PRI','Nursery','PRI-N05','Art & Drawing','Lab',FALSE),
    -- KG
    ('PRI','KG','PRI-K01','Bangla Reading & Handwriting','Theory',FALSE),
    ('PRI','KG','PRI-K02','English Reading & Vocabulary','Theory',FALSE),
    ('PRI','KG','PRI-K03','Basic Mathematics','Theory',FALSE),
    ('PRI','KG','PRI-K04','Environment & General Knowledge','Theory',FALSE),
    ('PRI','KG','PRI-K05','Moral & Religious Studies (Oral)','Theory',FALSE),
    ('PRI','KG','PRI-K06','Drawing & Craft','Lab',FALSE),
    -- Class 1 & 2 (3 NCTB Core + Activity)
    ('PRI','Class 1','PRI-101','Amar Bangla Boi (Class 1)','Theory',FALSE),
    ('PRI','Class 1','PRI-102','English for Today (Class 1)','Theory',FALSE),
    ('PRI','Class 1','PRI-103','Elementary Mathematics (Class 1)','Theory',FALSE),
    ('PRI','Class 1','PRI-104','General Knowledge & Drawing','Lab',TRUE),
    ('PRI','Class 2','PRI-201','Amar Bangla Boi (Class 2)','Theory',FALSE),
    ('PRI','Class 2','PRI-202','English for Today (Class 2)','Theory',FALSE),
    ('PRI','Class 2','PRI-203','Elementary Mathematics (Class 2)','Theory',FALSE),
    ('PRI','Class 2','PRI-204','General Knowledge & Moral Studies','Theory',TRUE),
    -- Class 3, 4, 5 (6 NCTB Core)
    ('PRI','Class 3','PRI-301','Amar Bangla Boi (Class 3)','Theory',FALSE),
    ('PRI','Class 3','PRI-302','English for Today (Class 3)','Theory',FALSE),
    ('PRI','Class 3','PRI-303','Elementary Mathematics (Class 3)','Theory',FALSE),
    ('PRI','Class 3','PRI-304','Elementary Science (Class 3)','Theory',FALSE),
    ('PRI','Class 3','PRI-305','Bangladesh & Global Studies (Class 3)','Theory',FALSE),
    ('PRI','Class 3','PRI-306','Religion & Moral Education (Class 3)','Theory',FALSE),
    ('PRI','Class 4','PRI-401','Amar Bangla Boi (Class 4)','Theory',FALSE),
    ('PRI','Class 4','PRI-402','English for Today (Class 4)','Theory',FALSE),
    ('PRI','Class 4','PRI-403','Elementary Mathematics (Class 4)','Theory',FALSE),
    ('PRI','Class 4','PRI-404','Elementary Science (Class 4)','Theory',FALSE),
    ('PRI','Class 4','PRI-405','Bangladesh & Global Studies (Class 4)','Theory',FALSE),
    ('PRI','Class 4','PRI-406','Religion & Moral Education (Class 4)','Theory',FALSE),
    ('PRI','Class 5','PRI-501','Amar Bangla Boi (Class 5)','Theory',FALSE),
    ('PRI','Class 5','PRI-502','English for Today (Class 5)','Theory',FALSE),
    ('PRI','Class 5','PRI-503','Elementary Mathematics (Class 5)','Theory',FALSE),
    ('PRI','Class 5','PRI-504','Elementary Science (Class 5)','Theory',FALSE),
    ('PRI','Class 5','PRI-505','Bangladesh & Global Studies (Class 5)','Theory',FALSE),
    ('PRI','Class 5','PRI-506','Religion & Moral Education (Class 5)','Theory',FALSE),
    -- Junior Secondary (Class 6, 7, 8)
    ('JSC','Class 6','JSC-601','Bangla 1st & 2nd Paper (Class 6)','Theory',FALSE),
    ('JSC','Class 6','JSC-602','English 1st & 2nd Paper (Class 6)','Theory',FALSE),
    ('JSC','Class 6','JSC-603','Mathematics (Class 6)','Theory',FALSE),
    ('JSC','Class 6','JSC-604','General Science (Class 6)','Theory',FALSE),
    ('JSC','Class 6','JSC-605','ICT (Class 6)','Lab',FALSE),
    ('JSC','Class 6','JSC-606','Bangladesh & Global Studies (Class 6)','Theory',FALSE),
    ('JSC','Class 6','JSC-607','Religion & Moral Education (Class 6)','Theory',FALSE),
    ('JSC','Class 7','JSC-701','Bangla 1st & 2nd Paper (Class 7)','Theory',FALSE),
    ('JSC','Class 7','JSC-702','English 1st & 2nd Paper (Class 7)','Theory',FALSE),
    ('JSC','Class 7','JSC-703','Mathematics (Class 7)','Theory',FALSE),
    ('JSC','Class 7','JSC-704','General Science (Class 7)','Theory',FALSE),
    ('JSC','Class 7','JSC-705','ICT (Class 7)','Lab',FALSE),
    ('JSC','Class 7','JSC-706','Bangladesh & Global Studies (Class 7)','Theory',FALSE),
    ('JSC','Class 7','JSC-707','Religion & Moral Education (Class 7)','Theory',FALSE),
    ('JSC','Class 8','JSC-801','Bangla 1st & 2nd Paper (Class 8)','Theory',FALSE),
    ('JSC','Class 8','JSC-802','English 1st & 2nd Paper (Class 8)','Theory',FALSE),
    ('JSC','Class 8','JSC-803','Mathematics (Class 8)','Theory',FALSE),
    ('JSC','Class 8','JSC-804','General Science (Class 8)','Theory',FALSE),
    ('JSC','Class 8','JSC-805','ICT (Class 8)','Lab',FALSE),
    ('JSC','Class 8','JSC-806','Bangladesh & Global Studies (Class 8)','Theory',FALSE),
    ('JSC','Class 8','JSC-807','Religion & Moral Education (Class 8)','Theory',FALSE),
    -- SSC Science (Class 9 & 10)
    ('SSC-SCI','Class 9','SSC-101','Bangla 1st & 2nd Paper','Theory',FALSE),
    ('SSC-SCI','Class 9','SSC-107','English 1st & 2nd Paper','Theory',FALSE),
    ('SSC-SCI','Class 9','SSC-109','General Mathematics','Theory',FALSE),
    ('SSC-SCI','Class 9','SSC-154','ICT','Lab',FALSE),
    ('SSC-SCI','Class 9','SSC-136','Physics','Theory',FALSE),
    ('SSC-SCI','Class 9','SSC-137','Chemistry','Theory',FALSE),
    ('SSC-SCI','Class 9','SSC-138','Biology','Theory',FALSE),
    ('SSC-SCI','Class 9','SSC-126','Higher Mathematics (4th Subject)','Theory',TRUE),
    ('SSC-SCI','Class 10','SSC-201','Bangla 1st & 2nd Paper (SSC)','Theory',FALSE),
    ('SSC-SCI','Class 10','SSC-207','English 1st & 2nd Paper (SSC)','Theory',FALSE),
    ('SSC-SCI','Class 10','SSC-209','General Mathematics (SSC)','Theory',FALSE),
    ('SSC-SCI','Class 10','SSC-236','Physics & Practical (SSC)','Lab',FALSE),
    ('SSC-SCI','Class 10','SSC-237','Chemistry & Practical (SSC)','Lab',FALSE),
    ('SSC-SCI','Class 10','SSC-238','Biology & Practical (SSC)','Lab',FALSE),
    ('SSC-SCI','Class 10','SSC-226','Higher Mathematics (4th Subject · SSC)','Theory',TRUE),
    -- SSC Business Studies (Class 9 & 10)
    ('SSC-BUS','Class 9','BUS-101','Bangla 1st & 2nd Paper','Theory',FALSE),
    ('SSC-BUS','Class 9','BUS-107','English 1st & 2nd Paper','Theory',FALSE),
    ('SSC-BUS','Class 9','BUS-146','Accounting','Theory',FALSE),
    ('SSC-BUS','Class 9','BUS-152','Finance & Banking','Theory',FALSE),
    ('SSC-BUS','Class 9','BUS-143','Business Entrepreneurship','Theory',FALSE),
    ('SSC-BUS','Class 9','BUS-134','Agriculture Studies (4th Subject)','Theory',TRUE),
    ('SSC-BUS','Class 10','BUS-246','Accounting (SSC)','Theory',FALSE),
    ('SSC-BUS','Class 10','BUS-252','Finance & Banking (SSC)','Theory',FALSE),
    ('SSC-BUS','Class 10','BUS-243','Business Entrepreneurship (SSC)','Theory',FALSE),
    -- SSC Humanities (Class 9 & 10)
    ('SSC-HUM','Class 9','HUM-101','Bangla 1st & 2nd Paper','Theory',FALSE),
    ('SSC-HUM','Class 9','HUM-107','English 1st & 2nd Paper','Theory',FALSE),
    ('SSC-HUM','Class 9','HUM-153','History of Bangladesh & World Civilization','Theory',FALSE),
    ('SSC-HUM','Class 9','HUM-140','Civics & Citizenship','Theory',FALSE),
    ('SSC-HUM','Class 9','HUM-110','Geography & Environment','Theory',FALSE),
    ('SSC-HUM','Class 9','HUM-134','Agriculture / Home Science (4th Subject)','Theory',TRUE),
    ('SSC-HUM','Class 10','HUM-253','History (SSC)','Theory',FALSE),
    ('SSC-HUM','Class 10','HUM-240','Civics & Citizenship (SSC)','Theory',FALSE),
    -- HSC Science (1st & 2nd Year)
    ('HSC-SCI','HSC 1st Year','HSC-101','Bangla 1st Paper','Theory',FALSE),
    ('HSC-SCI','HSC 1st Year','HSC-107','English 1st Paper','Theory',FALSE),
    ('HSC-SCI','HSC 1st Year','HSC-275','ICT','Lab',FALSE),
    ('HSC-SCI','HSC 1st Year','HSC-174','Physics 1st Paper','Theory',FALSE),
    ('HSC-SCI','HSC 1st Year','HSC-176','Chemistry 1st Paper','Theory',FALSE),
    ('HSC-SCI','HSC 1st Year','HSC-265','Higher Mathematics 1st Paper','Theory',FALSE),
    ('HSC-SCI','HSC 1st Year','HSC-178','Biology 1st Paper (4th Subject)','Theory',TRUE),
    ('HSC-SCI','HSC 2nd Year','HSC-102','Bangla 2nd Paper','Theory',FALSE),
    ('HSC-SCI','HSC 2nd Year','HSC-108','English 2nd Paper','Theory',FALSE),
    ('HSC-SCI','HSC 2nd Year','HSC-175','Physics 2nd Paper & Practical','Lab',FALSE),
    ('HSC-SCI','HSC 2nd Year','HSC-177','Chemistry 2nd Paper & Practical','Lab',FALSE),
    ('HSC-SCI','HSC 2nd Year','HSC-266','Higher Mathematics 2nd Paper','Theory',FALSE),
    ('HSC-SCI','HSC 2nd Year','HSC-179','Biology 2nd Paper (4th Subject)','Lab',TRUE),
    -- HSC Business Studies
    ('HSC-BUS','HSC 1st Year','HBU-101','Bangla 1st Paper','Theory',FALSE),
    ('HSC-BUS','HSC 1st Year','HBU-107','English 1st Paper','Theory',FALSE),
    ('HSC-BUS','HSC 1st Year','HBU-253','Accounting 1st Paper','Theory',FALSE),
    ('HSC-BUS','HSC 1st Year','HBU-277','Business Org & Management 1st','Theory',FALSE),
    ('HSC-BUS','HSC 1st Year','HBU-292','Finance, Banking & Insurance 1st','Theory',FALSE),
    ('HSC-BUS','HSC 2nd Year','HBU-254','Accounting 2nd Paper','Theory',FALSE),
    ('HSC-BUS','HSC 2nd Year','HBU-278','Business Org & Management 2nd','Theory',FALSE),
    -- HSC Humanities
    ('HSC-HUM','HSC 1st Year','HHU-101','Bangla 1st Paper','Theory',FALSE),
    ('HSC-HUM','HSC 1st Year','HHU-107','English 1st Paper','Theory',FALSE),
    ('HSC-HUM','HSC 1st Year','HHU-269','Civics & Good Governance 1st','Theory',FALSE),
    ('HSC-HUM','HSC 1st Year','HHU-109','Economics 1st Paper','Theory',FALSE),
    ('HSC-HUM','HSC 1st Year','HHU-121','Logic 1st Paper (4th Subject)','Theory',TRUE),
    ('HSC-HUM','HSC 2nd Year','HHU-270','Civics & Good Governance 2nd','Theory',FALSE)
)
INSERT INTO public.subjects (department_id, semester_id, code, title, credit, type, credit_mode, is_optional_subject)
SELECT d.id, s.id, r.code, r.title, 0, r.subj_type, 'closed', r.is_opt
FROM raw_subjects r
JOIN public.departments d ON d.code = r.dept_code
JOIN public.semesters s ON s.department_id = d.id AND s.name = r.term_name
ON CONFLICT (department_id, code) DO UPDATE SET
  title = EXCLUDED.title,
  semester_id = EXCLUDED.semester_id,
  is_optional_subject = EXCLUDED.is_optional_subject;

-- 5. Seed Shifts, Sections, Versions & Class Teachers (Morning / Day)
WITH raw_sections(dept_code, term_name, shift_name, section_name, version_medium, teacher_name, room_number, capacity) AS (
  VALUES
    ('PRI','Play','Morning','Padma (Sec A)','Bangla Version','Ms. Nasrin Akter','Room P-101',30),
    ('PRI','Play','Day','Meghna (Sec B)','English Version','Ms. Tahmina Rahman','Room P-102',30),
    ('PRI','Class 1','Morning','Padma (Sec A)','Bangla Version','Ms. Shirin Akter','Room P-105',40),
    ('PRI','Class 5','Morning','Padma (Sec A)','Bangla Version','Mr. Rafiqul Islam','Room P-201',45),
    ('PRI','Class 5','Day','Jamuna (Sec B)','English Version','Ms. Farzana Haque','Room P-202',45),
    ('JSC','Class 6','Morning','Section A','Bangla Version','Md. Kamrul Hasan','Room A-201',45),
    ('JSC','Class 8','Morning','Section A','Bangla Version','Mr. Tareq Aziz','Room A-205',45),
    ('JSC','Class 8','Day','Section B','English Version','Ms. Nusrat Jahan','Room A-206',45),
    ('SSC-SCI','Class 9','Morning','Science A','Bangla Version','Dr. Shafiqul Islam','Science Lab 301',50),
    ('SSC-SCI','Class 10','Morning','Science A','Bangla Version','Dr. Shafiqul Islam','Science Lab 302',50),
    ('SSC-SCI','Class 10','Day','Science B','English Version','Mr. Tanvir Hossain','Science Lab 303',50),
    ('SSC-BUS','Class 10','Morning','Commerce A','Bangla Version','Mr. Mahbubur Rahman','Room C-201',45),
    ('SSC-HUM','Class 10','Morning','Humanities A','Bangla Version','Mrs. Farhana Yasmin','Room H-201',45),
    ('HSC-SCI','HSC 1st Year','Morning','HSC-Sci A','Bangla Version','Prof. Rafiqul Alam','College 401',60),
    ('HSC-SCI','HSC 2nd Year','Morning','HSC-Sci A','Bangla Version','Prof. Rafiqul Alam','College 402',60),
    ('HSC-BUS','HSC 1st Year','Day','HSC-Bus A','Bangla Version','Prof. Shirin Sultana','College 301',55),
    ('HSC-HUM','HSC 1st Year','Day','HSC-Hum A','Bangla Version','Prof. Abdur Razzaque','College 305',55)
)
INSERT INTO public.academic_sections (
  department_id, term_name, shift_name, section_name, version_medium, class_teacher_name, room_number, capacity
)
SELECT d.id, r.term_name, r.shift_name, r.section_name, r.version_medium, r.teacher_name, r.room_number, r.capacity
FROM raw_sections r
JOIN public.departments d ON d.code = r.dept_code
ON CONFLICT (department_id, term_name, shift_name, section_name) DO UPDATE SET
  version_medium = EXCLUDED.version_medium,
  class_teacher_name = EXCLUDED.class_teacher_name,
  room_number = EXCLUDED.room_number;

-- 6. Seed Exam Terms
INSERT INTO public.exam_terms (program_id, program_slug, academic_year, name, exam_type, weight_percent, is_published)
SELECT id, slug, '2026',
  CASE slug
    WHEN 'primary' THEN 'Annual Exam 2026 (Primary)'
    WHEN 'secondary_ssc' THEN 'SSC Test Exam 2026'
    WHEN 'hsc' THEN 'HSC Test Exam 2026'
  END,
  CASE slug
    WHEN 'primary' THEN 'annual'
    ELSE 'test'
  END,
  100, TRUE
FROM public.academic_programs
WHERE slug IN ('primary', 'secondary_ssc', 'hsc')
  AND NOT EXISTS (
    SELECT 1 FROM public.exam_terms et
    WHERE et.program_slug = public.academic_programs.slug AND et.academic_year = '2026'
  );

-- 7. Seed Sample Class Routines (Primary, Class 8, SSC Science, HSC Science)
INSERT INTO public.class_routines (
  subject_code, subject_title, day_of_week, start_time, end_time, room, section, teacher_name, department_name, semester_name
)
SELECT * FROM (
  VALUES
    ('PRI-501','Amar Bangla Boi (Class 5)',0,'08:30','09:15','Room P-201','Padma (Sec A)','Ms. Nasrin Akter','Primary Wing (Play – Class 5)','Class 5'),
    ('PRI-503','Elementary Mathematics (Class 5)',0,'09:15','10:00','Room P-201','Padma (Sec A)','Mr. Rafiqul Islam','Primary Wing (Play – Class 5)','Class 5'),
    ('JSC-803','Mathematics (Class 8)',1,'09:00','09:45','Room A-205','Section A','Md. Kamrul Hasan','Junior Secondary (Class 6 – 8)','Class 8'),
    ('SSC-236','Physics & Practical (SSC)',1,'10:00','10:50','Science Lab 302','Science A','Dr. Shafiqul Islam','Science Group (SSC)','Class 10'),
    ('SSC-237','Chemistry & Practical (SSC)',2,'10:00','10:50','Science Lab 302','Science A','Mr. Tanvir Hossain','Science Group (SSC)','Class 10'),
    ('HSC-174','Physics 1st Paper',3,'11:00','11:50','College 401','HSC-Sci A','Prof. Rafiqul Alam','HSC Science','HSC 1st Year')
) AS rt(subject_code, subject_title, day_of_week, start_time, end_time, room, section, teacher_name, department_name, semester_name)
WHERE NOT EXISTS (
  SELECT 1 FROM public.class_routines cr
  WHERE cr.subject_code = rt.subject_code AND cr.day_of_week = rt.day_of_week AND cr.start_time = rt.start_time
);

-- 8. Seed Sample School & Board Notices
INSERT INTO public.notices (title, body, category, target_role, department_name, pinned, author_name)
SELECT * FROM (
  VALUES
    ('Annual Exam 2026 Routine Published (Play – Class 9)', 'The Annual Examination 2026 for Morning and Day shifts (Play through Class 9) will begin on December 5, 2026. Guardians are requested to clear November tuition dues before collecting Admit Cards.', 'Exams', 'all', 'Campus Wide', TRUE, 'Headmaster Office'),
    ('SSC 2026 Test Exam & Board Form Fill-Up Notice', 'All Class 10 (Science, Business Studies & Humanities) students who cleared the SSC Test Exam must complete Education Board Form Fill-Up by December 12, 2026.', 'Academics', 'student', 'Science Group (SSC)', TRUE, 'Examination Controller')
) AS nt(title, body, category, target_role, department_name, pinned, author_name)
WHERE NOT EXISTS (
  SELECT 1 FROM public.notices n WHERE n.title = nt.title
);

-- 9. Seed Sample Morning Absent Alert (testable in /guardian with phone +8801711000001)
INSERT INTO public.absent_alerts (
  student_id, student_name, guardian_phone, department_id, course_code, course_title, date_str, teacher_name
)
SELECT
  '26-SSC-0101',
  'Arafat Rahman',
  '+8801711000001',
  (SELECT id FROM public.departments WHERE code = 'SSC-SCI' LIMIT 1),
  'SSC-236',
  'Physics & Practical (SSC)',
  '2026-11-25',
  'Dr. Shafiqul Islam'
WHERE NOT EXISTS (
  SELECT 1 FROM public.absent_alerts WHERE student_id = '26-SSC-0101' AND date_str = '2026-11-25'
);
