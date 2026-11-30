USE sen307_11900;

-- =====================================================
-- Part 1: View
-- =====================================================
CREATE OR REPLACE VIEW student_course_summary AS
SELECT s.student_id, s.matric_no, s.full_name,
       COUNT(e.course_id) AS total_courses
FROM Student s
LEFT JOIN Enrolment e ON s.student_id = e.student_id
GROUP BY s.student_id, s.matric_no, s.full_name;

-- Use it like a table:
SELECT * FROM student_course_summary ORDER BY total_courses DESC;

-- Students with 3 or more courses:
SELECT *
FROM student_course_summary
WHERE total_courses >= 3
ORDER BY total_courses DESC;

-- A view is better than copying the same JOIN into every query because:
-- 1. The JOIN and GROUP BY logic is written once and reused, so queries are shorter.
-- 2. If the logic changes, I fix it in one place (the view) and every query that uses it updates.
-- 3. It reduces copy-paste mistakes, such as a wrong join condition in one query.
-- 4. It hides the complexity: users query it like a simple table.

-- =====================================================
-- Added column: the capacity rule is per academic session.
-- Run ONCE only (a second run gives "duplicate column"):
-- =====================================================
-- ALTER TABLE Enrolment
-- ADD COLUMN academic_session VARCHAR(9) NOT NULL DEFAULT '2026/2027';

-- =====================================================
-- Part 2: Stored procedure
-- =====================================================
DROP PROCEDURE IF EXISTS enroll_student;
DELIMITER //
CREATE PROCEDURE enroll_student(IN p_student_id INT, IN p_course_id INT)
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM Enrolment
        WHERE student_id = p_student_id AND course_id = p_course_id
    ) THEN
        INSERT INTO Enrolment (student_id, course_id) VALUES (p_student_id, p_course_id);
        SELECT 'Enrolment successful' AS message;
    ELSE
        SELECT 'Student is already registered for this course' AS message;
    END IF;
END //
DELIMITER ;

-- Tests: first call = Enrolment successful, second = already registered.
-- (Re-running on the same pair shows "already registered" both times.)
CALL enroll_student(12, 1);
CALL enroll_student(12, 1);

-- =====================================================
-- Part 3: Trigger (maximum 40 students per course per session)
-- =====================================================
DROP TRIGGER IF EXISTS trg_enrolment_capacity;
DELIMITER //
CREATE TRIGGER trg_enrolment_capacity
BEFORE INSERT ON Enrolment
FOR EACH ROW
BEGIN
    DECLARE current_count INT;
    SELECT COUNT(*) INTO current_count
    FROM Enrolment
    WHERE course_id = NEW.course_id
      AND academic_session = NEW.academic_session;
    IF current_count >= 40 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Enrolment rejected: course has reached its maximum capacity of 40 students';
    END IF;
END //
DELIMITER ;

-- =====================================================
-- Part 4: Test the trigger, then clean up
-- Run these steps one at a time. Step 1 adds data, so run it ONCE.
-- =====================================================

-- 1. Create 40 temporary test students
SET SESSION cte_max_recursion_depth = 1000;
INSERT INTO Student (matric_no, full_name)
WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM seq WHERE n < 40)
SELECT CONCAT('CAP', LPAD(n, 4, '0')), CONCAT('Capacity Test ', n) FROM seq;

-- 2. Fill course 3 up to exactly 40 students (run all lines together)
SET @needed = 40 - (SELECT COUNT(*) FROM Enrolment WHERE course_id = 3);
PREPARE fill FROM
'INSERT INTO Enrolment (student_id, course_id)
 SELECT student_id, 3 FROM Student
 WHERE matric_no LIKE ''CAP%'' ORDER BY student_id LIMIT ?';
EXECUTE fill USING @needed;
DEALLOCATE PREPARE fill;

SELECT COUNT(*) AS students_in_course_3 FROM Enrolment WHERE course_id = 3;  -- expect 40

-- 3. The 41st enrolment must be rejected by the trigger
-- Expected: Error 1644 (this stops a full-file run, so run it on its own)
CALL enroll_student((SELECT student_id FROM Student WHERE matric_no = 'CAP0040'), 3);

-- 4. Remove the temporary test data
DELETE FROM Enrolment
WHERE student_id IN (SELECT student_id FROM Student WHERE matric_no LIKE 'CAP%');

SET SQL_SAFE_UPDATES = 0;
DELETE FROM Student WHERE matric_no LIKE 'CAP%';
SET SQL_SAFE_UPDATES = 1;

-- Cleanup checks
SELECT COUNT(*) AS cap_students_left FROM Student WHERE matric_no LIKE 'CAP%';  -- expect 0
SELECT COUNT(*) AS students_in_course_3 FROM Enrolment WHERE course_id = 3;      -- expect 5