-- Backfill notices.department_id when department_name matches a known department
-- so department-scoped admin/faculty views never leak cross-department notices.
UPDATE public.notices n
SET department_id = d.id
FROM public.departments d
WHERE n.department_id IS NULL
  AND n.department_name IS NOT NULL
  AND LOWER(n.department_name) = LOWER(d.name);
