CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE role              (название VARCHAR(30) PRIMARY KEY);
CREATE TABLE employee_status   (название VARCHAR(30) PRIMARY KEY);
CREATE TABLE vacation_type     (название VARCHAR(30) PRIMARY KEY);
CREATE TABLE vacation_status   (название VARCHAR(30) PRIMARY KEY);
CREATE TABLE sick_leave_status (название VARCHAR(30) PRIMARY KEY);
CREATE TABLE vacancy_status    (название VARCHAR(30) PRIMARY KEY);
CREATE TABLE resume_status     (название VARCHAR(30) PRIMARY KEY);
CREATE TABLE interview_type    (название VARCHAR(30) PRIMARY KEY);
CREATE TABLE interview_status  (название VARCHAR(30) PRIMARY KEY);

CREATE TABLE funnel_stage (
    название VARCHAR(30) PRIMARY KEY,
    порядок  SMALLINT    NOT NULL UNIQUE CHECK (порядок >= 1)
);

CREATE TABLE department (
    название           VARCHAR(100) PRIMARY KEY,
    родительский_отдел VARCHAR(100)
        REFERENCES department(название) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_department_not_self CHECK (родительский_отдел <> название)
);

CREATE TABLE job_position (
    название VARCHAR(100) PRIMARY KEY,
    описание VARCHAR(500)
);

CREATE TABLE employee (
    табельный_номер    VARCHAR(10)  PRIMARY KEY,
    фамилия            VARCHAR(50)  NOT NULL,
    имя                VARCHAR(50)  NOT NULL,
    отчество           VARCHAR(50),
    дата_рождения      DATE         NOT NULL,
    телефон            VARCHAR(20),
    email              VARCHAR(254) NOT NULL,
    отдел              VARCHAR(100) NOT NULL
        REFERENCES department(название)   ON UPDATE CASCADE ON DELETE RESTRICT,
    должность          VARCHAR(100) NOT NULL
        REFERENCES job_position(название) ON UPDATE CASCADE ON DELETE RESTRICT,
    руководитель       VARCHAR(10)
        REFERENCES employee(табельный_номер) ON UPDATE CASCADE ON DELETE RESTRICT,
    роль_в_системе     VARCHAR(30)  NOT NULL DEFAULT 'сотрудник'
        REFERENCES role(название) ON UPDATE CASCADE ON DELETE RESTRICT,
    дата_приёма        DATE         NOT NULL,
    дата_увольнения    DATE,
    причина_увольнения VARCHAR(200),
    статус             VARCHAR(30)  NOT NULL
        REFERENCES employee_status(название) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_employee_birth CHECK
        (дата_рождения >= DATE '1930-01-01' AND дата_рождения < дата_приёма),
    CONSTRAINT chk_employee_email CHECK (email ~ '^[^@\s]+@[^@\s]+$'),
    CONSTRAINT chk_employee_not_self_manager CHECK (руководитель <> табельный_номер),   -- Б3 (часть 1)
    CONSTRAINT chk_employee_dismissal_date CHECK
        (дата_увольнения IS NULL OR дата_увольнения >= дата_приёма),
    CONSTRAINT chk_employee_dismissal_reason CHECK
        (причина_увольнения IS NULL OR дата_увольнения IS NOT NULL),
    CONSTRAINT chk_employee_status_dismissed CHECK
        ((статус = 'уволен') = (дата_увольнения IS NOT NULL))
);

CREATE TABLE assignment_history (
    сотрудник      VARCHAR(10)  NOT NULL
        REFERENCES employee(табельный_номер) ON UPDATE CASCADE ON DELETE RESTRICT,
    дата_начала    DATE         NOT NULL,
    отдел          VARCHAR(100) NOT NULL
        REFERENCES department(название)   ON UPDATE CASCADE ON DELETE RESTRICT,
    должность      VARCHAR(100) NOT NULL
        REFERENCES job_position(название) ON UPDATE CASCADE ON DELETE RESTRICT,
    руководитель   VARCHAR(10)
        REFERENCES employee(табельный_номер) ON UPDATE CASCADE ON DELETE RESTRICT,
    дата_окончания DATE,
    PRIMARY KEY (сотрудник, дата_начала),
    CONSTRAINT chk_assignment_not_self_manager CHECK (руководитель <> сотрудник),
    CONSTRAINT chk_assignment_dates CHECK (дата_окончания IS NULL OR дата_окончания >= дата_начала),
    -- У16: назначения одного сотрудника не пересекаются
    CONSTRAINT excl_assignment_no_overlap EXCLUDE USING gist
        (сотрудник WITH =, daterange(дата_начала, дата_окончания, '[]') WITH &&)
);

CREATE TABLE vacation (
    сотрудник      VARCHAR(10)  NOT NULL
        REFERENCES employee(табельный_номер) ON UPDATE CASCADE ON DELETE RESTRICT,
    дата_начала    DATE         NOT NULL,
    тип_отпуска    VARCHAR(30)  NOT NULL
        REFERENCES vacation_type(название)   ON UPDATE CASCADE ON DELETE RESTRICT,
    дата_окончания DATE         NOT NULL,
    статус         VARCHAR(30)  NOT NULL
        REFERENCES vacation_status(название) ON UPDATE CASCADE ON DELETE RESTRICT,
    дата_заявки    DATE         NOT NULL,
    согласовал     VARCHAR(10)
        REFERENCES employee(табельный_номер) ON UPDATE CASCADE ON DELETE RESTRICT,
    дата_решения   DATE,
    комментарий    VARCHAR(500),
    PRIMARY KEY (сотрудник, дата_начала),
    CONSTRAINT chk_vacation_dates    CHECK (дата_окончания >= дата_начала),                       -- Б2
    CONSTRAINT chk_vacation_decision CHECK (дата_решения IS NULL OR дата_решения >= дата_заявки),
    CONSTRAINT chk_vacation_pair     CHECK ((согласовал IS NULL) = (дата_решения IS NULL)),
    CONSTRAINT chk_vacation_requested CHECK (статус <> 'заявлен' OR согласовал IS NULL),
    CONSTRAINT chk_vacation_decided  CHECK
        (статус NOT IN ('согласован', 'отклонён', 'использован') OR согласовал IS NOT NULL),
    -- Б1: у сотрудника нет двух пересекающихся отпусков (отклонённые и отменённые не считаются)
    CONSTRAINT excl_vacation_no_overlap EXCLUDE USING gist
        (сотрудник WITH =, daterange(дата_начала, дата_окончания, '[]') WITH &&)
        WHERE (статус IN ('заявлен', 'согласован', 'использован'))
);

CREATE TABLE sick_leave (
    номер_листа    VARCHAR(20)  PRIMARY KEY,
    сотрудник      VARCHAR(10)  NOT NULL
        REFERENCES employee(табельный_номер) ON UPDATE CASCADE ON DELETE RESTRICT,
    дата_начала    DATE         NOT NULL,
    дата_окончания DATE,
    статус         VARCHAR(30)  NOT NULL
        REFERENCES sick_leave_status(название) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_sick_leave_dates CHECK (дата_окончания IS NULL OR дата_окончания >= дата_начала), -- Б2
    CONSTRAINT chk_sick_leave_status_end CHECK ((статус = 'закрыт') = (дата_окончания IS NOT NULL))   -- Д3
);

CREATE TABLE vacancy (
    код_вакансии  INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    отдел         VARCHAR(100) NOT NULL
        REFERENCES department(название)   ON UPDATE CASCADE ON DELETE RESTRICT,
    должность     VARCHAR(100) NOT NULL
        REFERENCES job_position(название) ON UPDATE CASCADE ON DELETE RESTRICT,
    число_мест    SMALLINT     NOT NULL,
    требования    TEXT,
    дата_открытия DATE         NOT NULL,
    дата_закрытия DATE,
    статус        VARCHAR(30)  NOT NULL
        REFERENCES vacancy_status(название) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_vacancy_places CHECK (число_мест >= 1),                                           -- У8
    CONSTRAINT chk_vacancy_dates  CHECK (дата_закрытия IS NULL OR дата_закрытия >= дата_открытия),
    CONSTRAINT chk_vacancy_status_close CHECK ((статус = 'закрыта') = (дата_закрытия IS NOT NULL))   -- Д3
);

CREATE TABLE resume (
    код_вакансии             INTEGER     NOT NULL
        REFERENCES vacancy(код_вакансии) ON UPDATE CASCADE ON DELETE RESTRICT,
    номер_резюме             VARCHAR(20) NOT NULL,
    дата_подачи              DATE        NOT NULL,
    текущий_этап             VARCHAR(30) NOT NULL
        REFERENCES funnel_stage(название) ON UPDATE CASCADE ON DELETE RESTRICT,
    статус                   VARCHAR(30) NOT NULL
        REFERENCES resume_status(название) ON UPDATE CASCADE ON DELETE RESTRICT,
    дата_последнего_перехода DATE        NOT NULL,
    PRIMARY KEY (код_вакансии, номер_резюме),                                                        -- Б7
    CONSTRAINT chk_resume_transition CHECK (дата_последнего_перехода >= дата_подачи)
);

CREATE TABLE interview (
    id_собеседования  INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    код_вакансии      INTEGER      NOT NULL,
    номер_резюме      VARCHAR(20)  NOT NULL,
    интервьюер        VARCHAR(10)  NOT NULL
        REFERENCES employee(табельный_номер) ON UPDATE CASCADE ON DELETE RESTRICT,
    дата_время_начала TIMESTAMPTZ  NOT NULL,
    тип               VARCHAR(30)  NOT NULL
        REFERENCES interview_type(название)   ON UPDATE CASCADE ON DELETE RESTRICT,
    статус            VARCHAR(30)  NOT NULL
        REFERENCES interview_status(название) ON UPDATE CASCADE ON DELETE RESTRICT,
    оценка            SMALLINT,
    комментарий       VARCHAR(1000),
    CONSTRAINT fk_interview_resume FOREIGN KEY (код_вакансии, номер_резюме)
        REFERENCES resume(код_вакансии, номер_резюме) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_interview_score_range CHECK (оценка IS NULL OR оценка BETWEEN 1 AND 5),           -- У7
    CONSTRAINT chk_interview_score_status CHECK (оценка IS NULL OR статус = 'проведено'),
    CONSTRAINT uq_interview_interviewer_slot UNIQUE (интервьюер, дата_время_начала),                 -- У5
    CONSTRAINT uq_interview_resume_slot UNIQUE (код_вакансии, номер_резюме, дата_время_начала)       -- У5
);

-- Сотрудник
CREATE UNIQUE INDEX idx_employee_email_lower ON employee (lower(email));                 -- Б4, вход в систему
CREATE UNIQUE INDEX uq_employee_single_root  ON employee ((1))
    WHERE руководитель IS NULL AND статус <> 'уволен';                                   -- У3: один верхний руководитель
CREATE INDEX idx_employee_manager    ON employee (руководитель);                         -- П2: дерево подчинения
CREATE INDEX idx_employee_department ON employee (отдел);                                -- сотрудники отдела, отчёт по отделам
CREATE INDEX idx_employee_fio ON employee
    (lower(фамилия) text_pattern_ops, lower(имя) text_pattern_ops);                      -- П1: поиск по ФИО

-- История назначений
CREATE UNIQUE INDEX uq_assignment_single_current ON assignment_history (сотрудник)
    WHERE дата_окончания IS NULL;                                                        -- У16: одно текущее назначение

-- Отпуск, больничный, резюме
CREATE INDEX idx_vacation_start      ON vacation (дата_начала);                          -- П6: отпуска по отделам за период
CREATE INDEX idx_sick_leave_employee ON sick_leave (сотрудник, дата_начала);             -- П3: проверка Б5
CREATE INDEX idx_resume_number       ON resume (номер_резюме);                           -- П1: поиск резюме по номеру

-- Fillfactor: статусы и этапы обновляются часто и не входят в индексы (HOT-обновления)
ALTER TABLE employee  SET (fillfactor = 85);
ALTER TABLE resume    SET (fillfactor = 85);
ALTER TABLE interview SET (fillfactor = 85);

-- Структура подчинения: дерево от руководителя верхнего уровня
CREATE VIEW v_org_tree AS
WITH RECURSIVE tree AS (
    SELECT e.табельный_номер, e.руководитель,
           e.фамилия || ' ' || e.имя AS сотрудник,
           e.должность, e.отдел,
           1 AS уровень,
           e.фамилия::TEXT AS сортировка
    FROM employee e
    WHERE e.руководитель IS NULL AND e.статус <> 'уволен'
    UNION ALL
    SELECT c.табельный_номер, c.руководитель,
           c.фамилия || ' ' || c.имя,
           c.должность, c.отдел,
           t.уровень + 1,
           t.сортировка || '/' || c.фамилия
    FROM employee c
    JOIN tree t ON c.руководитель = t.табельный_номер
    WHERE c.статус <> 'уволен'
)
SELECT табельный_номер, сотрудник, должность, отдел, руководитель, уровень, сортировка FROM tree;

-- Количество отпусков по отделам и годам (учитываются утверждённые: согласован и использован)
CREATE VIEW v_vacations_by_department AS
SELECT e.отдел,
       EXTRACT(YEAR FROM v.дата_начала)::INTEGER AS год,
       COUNT(*)                                  AS количество_отпусков,
       SUM(v.дата_окончания - v.дата_начала + 1) AS всего_дней
FROM vacation v
JOIN employee e ON e.табельный_номер = v.сотрудник
WHERE v.статус IN ('согласован', 'использован')
GROUP BY e.отдел, EXTRACT(YEAR FROM v.дата_начала);

-- Воронка подбора: сколько резюме дошло до каждого этапа по каждой вакансии
-- («дошло до этапа N» = текущий этап N или более поздний, решение этапов 1 и 3)
CREATE VIEW v_hiring_funnel AS
SELECT v.код_вакансии, v.отдел, v.должность,
       s.порядок, s.название AS этап,
       COUNT(r.номер_резюме) AS резюме_дошло,
       ROUND(100.0 * COUNT(r.номер_резюме)
             / NULLIF(MAX(COUNT(r.номер_резюме)) OVER (PARTITION BY v.код_вакансии), 0), 1) AS конверсия_процент
FROM vacancy v
CROSS JOIN funnel_stage s
LEFT JOIN (resume r JOIN funnel_stage rs ON rs.название = r.текущий_этап)
       ON r.код_вакансии = v.код_вакансии AND rs.порядок >= s.порядок
GROUP BY v.код_вакансии, v.отдел, v.должность, s.порядок, s.название;
