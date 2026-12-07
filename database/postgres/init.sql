-- ============================================================================
-- ASMS Database Schema
-- ============================================================================

-- Enable UUID generation
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ── Users ───────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS users (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    email           VARCHAR(255) UNIQUE NOT NULL,
    password_hash   VARCHAR(255) NOT NULL,
    first_name      VARCHAR(100) NOT NULL,
    last_name       VARCHAR(100) NOT NULL,
    role            VARCHAR(20)  NOT NULL DEFAULT 'student'
                        CHECK (role IN ('student','faculty','admin')),
    phone           VARCHAR(20),
    avatar_url      TEXT,
    is_active       BOOLEAN      NOT NULL DEFAULT TRUE,
    failed_login_attempts INTEGER DEFAULT 0 CHECK (failed_login_attempts >= 0),
    locked_until    TIMESTAMPTZ,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- ── Departments ─────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS departments (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name            VARCHAR(200) UNIQUE NOT NULL,
    code            VARCHAR(10)  UNIQUE NOT NULL,
    head_id         UUID REFERENCES users(id) ON DELETE SET NULL,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- ── Courses ─────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS courses (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code            VARCHAR(20)  UNIQUE NOT NULL, -- Serves as the unique hashtag e.g. CS253
    title           VARCHAR(255) NOT NULL,
    description     TEXT,
    credits         INTEGER      NOT NULL DEFAULT 0 CHECK (credits >= 0),
    department_id   UUID REFERENCES departments(id) ON DELETE RESTRICT,
    instructor_id   UUID REFERENCES users(id) ON DELETE SET NULL,
    max_enrollment  INTEGER      NOT NULL DEFAULT 0 CHECK (max_enrollment >= 0),
    is_active       BOOLEAN      NOT NULL DEFAULT TRUE,
    enrollment_key  VARCHAR(6)  NOT NULL CHECK (enrollment_key ~ '^[a-zA-Z0-9]{6}$'), -- Mock default for bypass
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- ── Current Courses ──────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS current_courses (
    course_id       UUID PRIMARY KEY REFERENCES courses(id) ON DELETE CASCADE,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- ── Course Schedules ────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS course_schedules (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    course_id       UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
    day_of_week     VARCHAR(15) NOT NULL,
    start_time      TIME NOT NULL,
    end_time        TIME NOT NULL,
    location        VARCHAR(100),
    class_type      VARCHAR(20) NOT NULL DEFAULT 'Lec'
);

-- ── Enrollments ─────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS enrollments (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    student_id      UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    course_id       UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
    semester        VARCHAR(20)  NOT NULL,
    status          VARCHAR(20)  DEFAULT NULL
                        CHECK (status IN ( 'repeat', 'substitute')),
    grade           VARCHAR(2)   DEFAULT NULL
                        CHECK (grade IN ('A*','A','B+','B','C+','C','D+','D','E','F')),
    enrolled_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    UNIQUE(student_id, course_id, semester)
);

-- ── Assignments ─────────────────────────────────────────────────────────────
-- Assignments stay forever (submissions FK is RESTRICT not CASCADE).
CREATE TABLE IF NOT EXISTS assignments (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    semester        VARCHAR(20)  NOT NULL,
    course_id       UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
    title           VARCHAR(255) NOT NULL,
    description     TEXT,
    deadline        TIMESTAMPTZ,
    max_marks       NUMERIC(5,2)      NOT NULL DEFAULT 100 CHECK (max_marks > 0),
    weightage       NUMERIC(5,2)      NOT NULL DEFAULT 0  CHECK (weightage >= 0 AND weightage <= 100), -- Marks overall weight out of 100%
    file_url        TEXT,                            -- Optional instructor attachment (stored in /media/)
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    graded_at       TIMESTAMPTZ,
    updated_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- ── Resources ───────────────────────────────────────────────────────────────
-- Supports any document/image format uploaded by faculty (PDFs, slides, etc.).
CREATE TABLE IF NOT EXISTS resources (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    semester        VARCHAR(20)  NOT NULL,
    course_id       UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
    uploader_id     UUID REFERENCES users(id) ON DELETE SET NULL,
    title           VARCHAR(255) NOT NULL CHECK (btrim(title) <> ''),
    resource_type   VARCHAR(50)  NOT NULL DEFAULT 'lecture',
    file_url        TEXT NOT NULL,                            -- Path in /media/ or remote server
    file_size       BIGINT CHECK (file_size >= 0),                          -- Size in bytes
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- ── Submissions ─────────────────────────────────────────────────────────────
-- ON DELETE RESTRICT on assignment_id ensures assignments cannot be deleted
-- while student submissions exist — preserving academic records permanently.
CREATE TABLE IF NOT EXISTS submissions (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    assignment_id   UUID NOT NULL REFERENCES assignments(id) ON DELETE RESTRICT,
    student_id      UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    content         TEXT,   
    file_url        TEXT NOT NULL,      -- Legacy single file (kept for backwards compat)
    obtained_marks  NUMERIC(5,2),
    is_graded       BOOLEAN DEFAULT FALSE,
    gained_weightage NUMERIC(5,2) DEFAULT 0 CHECK (gained_weightage >= 0 AND gained_weightage <= 100),
    is_late         BOOLEAN DEFAULT FALSE,
    late_penalty         NUMERIC(5,2) DEFAULT 0 CHECK (late_penalty >= 0),
    feedback        TEXT,
    submitted_at    TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    UNIQUE(assignment_id, student_id)
);

-- ── Attendance ──────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS attendance (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    course_id       UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
    student_id      UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    date            DATE NOT NULL,
    start_time      TIME NOT NULL,
    end_time        TIME NOT NULL,
    status          VARCHAR(10) NOT NULL DEFAULT 'absent'
                        CHECK (status IN ('present','absent')),
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    CONSTRAINT valid_attendance_time CHECK (start_time < end_time),
    UNIQUE(course_id, student_id, date, start_time)
);

-- ── Notices / Announcements ─────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS notices (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    title           VARCHAR(255) NOT NULL,
    body            TEXT NOT NULL,
    author_id       UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    target_role     VARCHAR(20) NOT NULL DEFAULT 'all'
                        CHECK (target_role IN ('student','faculty','all')),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ── Course Announcements ────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS course_announcements (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    semester        VARCHAR(20) NOT NULL,
    course_id       UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
    title           VARCHAR(255) NOT NULL,
    body            TEXT NOT NULL,
    author_id       UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS discussions (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    course_id       UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
    semester        VARCHAR(20) NOT NULL,
    author_id       UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title           VARCHAR(255) NOT NULL CHECK (btrim(title) <> ''),
    body            TEXT,                                  -- Optional opening question/context
    is_pinned       BOOLEAN NOT NULL DEFAULT FALSE,
    is_locked       BOOLEAN NOT NULL DEFAULT FALSE,        -- Professor can lock resolved threads
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS discussion_posts (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    discussion_id   UUID NOT NULL REFERENCES discussions(id) ON DELETE CASCADE,
    author_id       UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    parent_id       UUID REFERENCES discussion_posts(id) ON DELETE CASCADE, -- Optional: NULL = top-level reply, non-NULL = nested reply
    body            TEXT NOT NULL CHECK (btrim(body) <> ''),
    is_answer       BOOLEAN NOT NULL DEFAULT FALSE,        -- Professor can mark a reply as the accepted answer
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ── Exams ─────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS exams (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    semester        VARCHAR(20) NOT NULL,
    course_id       UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
    title          VARCHAR(255) NOT NULL,
    exam_type       VARCHAR(20) NOT NULL, -- 'quiz', 'mid_sem', 'end_sem'
    exam_date       DATE NOT NULL,
    start_time      TIME NOT NULL,
    duration_minutes INTEGER DEFAULT 60 CHECK (duration_minutes > 0),
    venue           VARCHAR(255),
    max_marks       NUMERIC(5,2) DEFAULT 100 CHECK (max_marks > 0),
    weightage       NUMERIC(5,2) DEFAULT 0 CHECK (weightage >= 0 AND weightage <= 100),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ── Tasks (Checklist) ───────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS tasks (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title           VARCHAR(255) NOT NULL CHECK (btrim(title) <> ''),
    description     TEXT,
    due_date        DATE,
    due_time        TIME,
    course_id       UUID REFERENCES courses(id) ON DELETE SET NULL,
    course_tag      VARCHAR(15) CHECK (btrim(course_tag) <> ''),
    custom_tag      VARCHAR(50),
    priority        VARCHAR(20) DEFAULT 'Medium' 
                        CHECK (priority IN ('Low','Medium','High')),
    is_completed    BOOLEAN DEFAULT FALSE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ── Indexes ─────────────────────────────────────────────────────────────────
CREATE INDEX IF NOT EXISTS idx_users_email         ON users(email);
CREATE INDEX IF NOT EXISTS idx_users_role          ON users(role);
CREATE INDEX IF NOT EXISTS idx_enrollments_student ON enrollments(student_id);
CREATE INDEX IF NOT EXISTS idx_enrollments_course  ON enrollments(course_id);
CREATE INDEX IF NOT EXISTS idx_attendance_course   ON attendance(course_id);
CREATE INDEX IF NOT EXISTS idx_submissions_assign  ON submissions(assignment_id);
CREATE INDEX IF NOT EXISTS idx_submissions_student ON submissions(student_id);
CREATE INDEX IF NOT EXISTS idx_resources_course    ON resources(course_id);
CREATE INDEX IF NOT EXISTS idx_assignments_course  ON assignments(course_id);

CREATE OR REPLACE VIEW student_cpi_view AS
SELECT
    e.student_id,
    ROUND(
        SUM(c.credits * CASE e.grade
            WHEN 'A*' THEN 10.0
            WHEN 'A'  THEN 10.0
            WHEN 'B+' THEN 9.0
            WHEN 'B'  THEN 8.0
            WHEN 'C+' THEN 7.0
            WHEN 'C'  THEN 6.0
            WHEN 'D+' THEN 5.0
            WHEN 'D'  THEN 4.0
            WHEN 'E'  THEN 0.0
            WHEN 'F'  THEN 0.0
            ELSE 0.0
        END) / NULLIF(SUM(c.credits), 0),
    2) AS cpi
FROM enrollments e
JOIN courses c ON e.course_id = c.id
WHERE e.grade IS NOT NULL
GROUP BY e.student_id;