-- Expand ordinal semester CHECK constraints from 1st-8th to 1st-12th Semester
-- and add SSLCommerz to payments.payment_method, plus Realtime publication support.

ALTER TABLE public.semesters
  DROP CONSTRAINT IF EXISTS semesters_name_check,
  DROP CONSTRAINT IF EXISTS semesters_order_index_check;

ALTER TABLE public.semesters
  ADD CONSTRAINT semesters_name_check CHECK (
    name IN (
      '1st Semester', '2nd Semester', '3rd Semester', '4th Semester',
      '5th Semester', '6th Semester', '7th Semester', '8th Semester',
      '9th Semester', '10th Semester', '11th Semester', '12th Semester'
    )
  ),
  ADD CONSTRAINT semesters_order_index_check CHECK (order_index BETWEEN 1 AND 12);

ALTER TABLE public.class_routines
  DROP CONSTRAINT IF EXISTS class_routines_semester_name_check;

ALTER TABLE public.class_routines
  ADD CONSTRAINT class_routines_semester_name_check CHECK (
    semester_name IN (
      '1st Semester', '2nd Semester', '3rd Semester', '4th Semester',
      '5th Semester', '6th Semester', '7th Semester', '8th Semester',
      '9th Semester', '10th Semester', '11th Semester', '12th Semester'
    )
  );

ALTER TABLE public.payments
  DROP CONSTRAINT IF EXISTS payments_semester_name_check,
  DROP CONSTRAINT IF EXISTS payments_payment_method_check;

ALTER TABLE public.payments
  ADD CONSTRAINT payments_semester_name_check CHECK (
    semester_name IN (
      '1st Semester', '2nd Semester', '3rd Semester', '4th Semester',
      '5th Semester', '6th Semester', '7th Semester', '8th Semester',
      '9th Semester', '10th Semester', '11th Semester', '12th Semester'
    )
  ),
  ADD CONSTRAINT payments_payment_method_check CHECK (
    payment_method IN ('bKash', 'SSLCommerz', 'Nagad', 'Bank Transfer', 'Card')
  );

ALTER TABLE public.advising_submissions
  DROP CONSTRAINT IF EXISTS advising_submissions_semester_name_check;

ALTER TABLE public.advising_submissions
  ADD CONSTRAINT advising_submissions_semester_name_check CHECK (
    semester_name IN (
      '1st Semester', '2nd Semester', '3rd Semester', '4th Semester',
      '5th Semester', '6th Semester', '7th Semester', '8th Semester',
      '9th Semester', '10th Semester', '11th Semester', '12th Semester'
    )
  );

-- Enable Supabase Realtime safely for core institutional tables
DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOREACH tbl IN ARRAY ARRAY[
    'departments',
    'subjects',
    'notices',
    'class_routines',
    'payments',
    'teacher_wages',
    'advising_submissions',
    'assignments',
    'assignment_submissions',
    'gradebook_policies'
  ]
  LOOP
    BEGIN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', tbl);
    EXCEPTION WHEN duplicate_object THEN
      NULL;
    WHEN undefined_table THEN
      NULL;
    END;
  END LOOP;
END $$;
