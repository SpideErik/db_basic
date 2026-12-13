# Этап 5. Реализация (PostgreSQL)

Вход: физическая схема этапа 4 — 19 таблиц (9 основных и 10 справочников), 26 внешних ключей, 14 индексов сверх PK. Выход: работающая БД — скрипт создания (DDL), скрипт начальных данных, каталог запросов под задачи из ТЗ (структура подчинения, отпуска по отделам, воронка подбора), набор проверок ограничений и таблица соответствия требованиям.

## 1. SQL-скрипт создания БД (DDL)

исходный текст: [01_schema.sql](../sql/01_schema.sql)

результат выполнения: ![](assets/screens/01-init_db.png)


Скрипт создаёт 19 таблиц, реализует декларативные правила (PK, FK, UNIQUE, CHECK, EXCLUDE, частичные индексы), и три представления под отчёты HR-менеджера.

### 1.1. Справочники значений

```sql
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
```

### 1.2. Основные таблицы

```sql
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
```

### 1.3. Индексы и параметры хранения

Каждый индекс из этапа 4 создаётся ровно под свой запрос; индексов «на всякий случай» нет.

```sql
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
```


### 1.4. Представления для отчётов HR-менеджера

```sql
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
```

## 2. SQL-скрипт начальных данных (INSERT)

исходный текст: [02_seed.sql](../sql/02_seed.sql)

результат выполнения: ![](assets/screens/02_insert.png)


Данные покрывают все значения справочников, NULL-значения (корень иерархии, открытый больничный, заявка без решения, вакансия без требований), граничные случаи (отпуск ровно на 28 дней, вакансия на несколько мест).

```sql
-- Справочники
INSERT INTO role VALUES ('сотрудник'), ('HR-менеджер'), ('администратор');
INSERT INTO employee_status VALUES ('работает'), ('в отпуске'), ('на больничном'), ('уволен');
INSERT INTO vacation_type VALUES ('основной'), ('дополнительный'), ('учебный'), ('без сохранения');
INSERT INTO vacation_status VALUES ('заявлен'), ('согласован'), ('отклонён'), ('отменён'), ('использован');
INSERT INTO sick_leave_status VALUES ('открыт'), ('закрыт');
INSERT INTO vacancy_status VALUES ('открыта'), ('закрыта');
INSERT INTO funnel_stage (название, порядок) VALUES
    ('отклик', 1), ('скрининг', 2), ('собеседование', 3), ('оффер', 4), ('найм', 5);
INSERT INTO resume_status VALUES ('в работе'), ('принят'), ('отклонён');
INSERT INTO interview_type VALUES ('скрининг'), ('техническое'), ('финальное');
INSERT INTO interview_status VALUES ('назначено'), ('проведено'), ('отменено');

-- Отделы (иерархия) и должности
INSERT INTO department (название, родительский_отдел) VALUES ('Дирекция', NULL);
INSERT INTO department (название, родительский_отдел) VALUES
    ('HR-отдел', 'Дирекция'), ('ИТ-отдел', 'Дирекция'), ('Бухгалтерия', 'Дирекция');
INSERT INTO department (название, родительский_отдел) VALUES
    ('Разработка', 'ИТ-отдел'), ('Тестирование', 'ИТ-отдел');

INSERT INTO job_position (название, описание) VALUES
    ('Генеральный директор', 'Руководитель предприятия'),
    ('Руководитель отдела', 'Руководит подразделением'),
    ('HR-менеджер', 'Подбор и кадровое администрирование'),
    ('Разработчик', NULL),
    ('Тестировщик', NULL),
    ('Бухгалтер', 'Бухгалтерский и налоговый учёт'),
    ('Системный администратор', NULL);

-- Сотрудники (руководители вставляются раньше подчинённых; E011 будет уволен ниже)
INSERT INTO employee (табельный_номер, фамилия, имя, отчество, дата_рождения, телефон, email,
                      отдел, должность, руководитель, роль_в_системе, дата_приёма, статус) VALUES
 ('E001','Громов','Виктор','Андреевич','1975-04-12','+7-701-000-00-01','gromov@corp.example',
  'Дирекция','Генеральный директор',NULL,'администратор','2015-03-01','работает'),
 ('E002','Соколова','Анна','Павловна','1985-09-23','+7-701-000-00-02','sokolova@corp.example',
  'HR-отдел','Руководитель отдела','E001','HR-менеджер','2018-02-12','работает'),
 ('E003','Белов','Игорь','Сергеевич','1982-01-17','+7-701-000-00-03','belov@corp.example',
  'ИТ-отдел','Руководитель отдела','E001','сотрудник','2017-06-05','работает'),
 ('E004','Крылова','Марина','Олеговна','1979-11-30','+7-701-000-00-04','krylova@corp.example',
  'Бухгалтерия','Руководитель отдела','E001','сотрудник','2016-09-19','работает'),
 ('E005','Орлов','Денис','Викторович','1990-05-08','+7-701-000-00-05','orlov@corp.example',
  'Разработка','Разработчик','E003','сотрудник','2020-08-24','работает'),
 ('E006','Захарова','Елена','Игоревна','1992-03-14','+7-701-000-00-06','zakharova@corp.example',
  'Разработка','Разработчик','E003','сотрудник','2022-04-04','работает'),
 ('E007','Мельников','Артём','Николаевич','1994-07-21','+7-701-000-00-07','melnikov@corp.example',
  'Тестирование','Тестировщик','E003','сотрудник','2023-10-02','работает'),
 ('E008','Никитина','Ольга','Андреевна','1991-12-02','+7-701-000-00-08','nikitina@corp.example',
  'HR-отдел','HR-менеджер','E002','HR-менеджер','2021-01-11','работает'),
 ('E009','Ким','Алексей',NULL,'1988-02-27',NULL,'kim@corp.example',
  'Бухгалтерия','Бухгалтер','E004','сотрудник','2019-05-13','работает'),
 ('E010','Тихонов','Павел','Юрьевич','1987-08-19','+7-701-000-00-10','tikhonov@corp.example',
  'ИТ-отдел','Системный администратор','E003','сотрудник','2019-11-04','на больничном'),
 ('E011','Лебедев','Сергей','Петрович','1993-10-05',NULL,'lebedev@corp.example',
  'Разработка','Разработчик','E003','сотрудник','2023-02-01','работает'),
 ('E012','Жумабаева','Айгерим','Маратовна','1996-06-09','+7-701-000-00-12','zhumabaeva@corp.example',
  'Тестирование','Тестировщик','E003','сотрудник','2024-03-18','в отпуске');
-- Первые записи истории назначений создаёт триггер trg_employee_init_history

-- Отпуска (колонки: сотрудник, начало, тип, окончание, статус, дата заявки, согласовал, дата решения, комментарий)
INSERT INTO vacation VALUES
 ('E003','2026-07-20','основной','2026-08-02','использован','2026-06-15','E001','2026-06-16',NULL),
 ('E004','2026-10-05','основной','2026-10-18','отклонён','2026-09-15','E001','2026-09-20','Совпадает с отчётным периодом'),
 ('E005','2026-07-06','основной','2026-07-19','использован','2026-05-20','E003','2026-05-22',NULL),
 ('E005','2026-12-21','основной','2026-12-31','согласован','2026-11-10','E003','2026-11-12',NULL),
 ('E006','2026-08-03','основной','2026-08-30','использован','2026-06-25','E003','2026-06-27','Граничный случай: 28 дней, ровно годовая норма'),
 ('E007','2026-08-10','основной','2026-08-23','использован','2026-06-30','E003','2026-07-02',NULL),
 ('E007','2026-11-23','дополнительный','2026-11-27','использован','2026-11-02','E003','2026-11-03',NULL),
 ('E008','2026-05-18','учебный','2026-05-29','использован','2026-04-20','E002','2026-04-22','Сессия'),
 ('E008','2026-09-01','основной','2026-09-14','использован','2026-07-15','E002','2026-07-16',NULL),
 ('E009','2026-06-01','основной','2026-06-14','использован','2026-04-10','E004','2026-04-12',NULL),
 ('E009','2026-12-28','основной','2026-12-31','заявлен','2026-12-01',NULL,NULL,NULL),
 ('E010','2026-04-06','без сохранения','2026-04-08','использован','2026-03-25','E003','2026-03-26',NULL),
 ('E012','2026-12-01','основной','2026-12-14','согласован','2026-11-05','E003','2026-11-06',NULL),
 ('E002','2026-08-17','основной','2026-08-23','отменён','2026-07-20',NULL,NULL,'Отменён по инициативе сотрудника'),
 ('E011','2026-03-02','основной','2026-03-15','использован','2026-01-20','E003','2026-01-22',NULL),
 ('E011','2026-07-13','основной','2026-07-26','согласован','2026-05-25','E003','2026-05-27',NULL);

-- Больничные
INSERT INTO sick_leave (номер_листа, сотрудник, дата_начала, дата_окончания, статус) VALUES
 ('БЛ-100001','E005','2026-02-09','2026-02-18','закрыт'),
 ('БЛ-100002','E007','2026-03-16','2026-03-20','закрыт'),
 ('БЛ-100004','E009','2026-11-02','2026-11-10','закрыт'),
 ('БЛ-100005','E006','2026-10-12','2026-10-16','закрыт'),
 ('БЛ-100003','E010','2026-12-03',NULL,'открыт');

-- Вакансии
INSERT INTO vacancy (отдел, должность, число_мест, требования, дата_открытия, статус) VALUES
 ('Разработка',   'Разработчик', 2, 'Python, PostgreSQL, опыт от 2 лет', '2026-09-01', 'открыта'),
 ('Тестирование', 'Тестировщик', 1, NULL,                                '2026-08-15', 'открыта'),
 ('HR-отдел',     'HR-менеджер', 1, 'Опыт подбора ИТ-специалистов',      '2026-11-01', 'открыта');

-- Резюме: все создаются на этапе «отклик» (триггер этого требует)
INSERT INTO resume (код_вакансии, номер_резюме, дата_подачи, текущий_этап, статус, дата_последнего_перехода) VALUES
 (1,'R-1001','2026-09-03','отклик','в работе','2026-09-03'),
 (1,'R-1002','2026-09-04','отклик','в работе','2026-09-04'),
 (1,'R-1003','2026-09-05','отклик','в работе','2026-09-05'),
 (1,'R-1004','2026-09-08','отклик','в работе','2026-09-08'),
 (1,'R-1005','2026-09-09','отклик','в работе','2026-09-09'),
 (1,'R-1006','2026-09-10','отклик','в работе','2026-09-10'),
 (1,'R-1007','2026-09-14','отклик','в работе','2026-09-14'),
 (1,'R-1008','2026-09-22','отклик','в работе','2026-09-22'),
 (2,'R-2001','2026-08-17','отклик','в работе','2026-08-17'),
 (2,'R-2002','2026-08-18','отклик','в работе','2026-08-18'),
 (2,'R-2003','2026-08-19','отклик','в работе','2026-08-19'),
 (2,'R-2004','2026-08-20','отклик','в работе','2026-08-20'),
 (3,'R-3001','2026-11-05','отклик','в работе','2026-11-05'),
 (3,'R-3002','2026-11-06','отклик','в работе','2026-11-06'),
 (3,'R-3003','2026-11-09','отклик','в работе','2026-11-09');

-- Продвижение по воронке: целевой этап и итоговый статус каждого резюме
CREATE TEMP TABLE resume_goal (код_вакансии INT, номер_резюме VARCHAR(20), этап VARCHAR(30), статус VARCHAR(30));
INSERT INTO resume_goal VALUES
 (1,'R-1001','найм','принят'),         (1,'R-1002','оффер','в работе'),
 (1,'R-1003','собеседование','отклонён'), (1,'R-1004','собеседование','в работе'),
 (1,'R-1005','скрининг','отклонён'),   (1,'R-1006','скрининг','в работе'),
 (1,'R-1007','отклик','отклонён'),     (1,'R-1008','отклик','в работе'),
 (2,'R-2001','найм','принят'),         (2,'R-2002','оффер','отклонён'),
 (2,'R-2003','собеседование','отклонён'), (2,'R-2004','скрининг','отклонён'),
 (3,'R-3001','скрининг','в работе'),   (3,'R-3002','скрининг','отклонён'),
 (3,'R-3003','отклик','в работе');

DO $$
DECLARE
    s RECORD;
BEGIN
    -- этап за этапом, чтобы выполнялось правило Б8 (без пропусков)
    FOR s IN SELECT название, порядок FROM funnel_stage WHERE порядок > 1 ORDER BY порядок LOOP
        UPDATE resume r
           SET текущий_этап = s.название,
               дата_последнего_перехода = r.дата_подачи + 7 * (s.порядок - 1)
          FROM resume_goal g
          JOIN funnel_stage gs ON gs.название = g.этап
         WHERE r.код_вакансии = g.код_вакансии AND r.номер_резюме = g.номер_резюме
           AND gs.порядок >= s.порядок;
    END LOOP;
    -- итоговые статусы (принят / отклонён); У13 проверяет число мест
    UPDATE resume r SET статус = g.статус
      FROM resume_goal g
     WHERE r.код_вакансии = g.код_вакансии AND r.номер_резюме = g.номер_резюме
       AND g.статус <> 'в работе';
END $$;
DROP TABLE resume_goal;

-- Собеседования
INSERT INTO interview (код_вакансии, номер_резюме, интервьюер, дата_время_начала, тип, статус, оценка, комментарий) VALUES
 (1,'R-1001','E002','2026-09-10 10:00+05','скрининг','проведено',4,'Мотивирован, уверенный Python'),
 (1,'R-1001','E003','2026-09-17 14:00+05','техническое','проведено',5,NULL),
 (1,'R-1001','E001','2026-09-24 11:00+05','финальное','проведено',5,'Оффер одобрен'),
 (1,'R-1002','E002','2026-09-11 11:00+05','скрининг','проведено',4,NULL),
 (1,'R-1002','E003','2026-09-18 15:00+05','техническое','проведено',4,NULL),
 (1,'R-1003','E002','2026-09-12 12:00+05','скрининг','проведено',3,NULL),
 (1,'R-1003','E003','2026-09-19 16:00+05','техническое','проведено',2,'Слабое знание SQL'),
 (1,'R-1004','E002','2026-09-14 10:00+05','скрининг','проведено',4,NULL),
 (1,'R-1004','E003','2026-12-10 15:00+05','техническое','назначено',NULL,NULL),
 (1,'R-1005','E002','2026-09-15 10:00+05','скрининг','проведено',2,NULL),
 (1,'R-1006','E002','2026-09-16 10:00+05','скрининг','проведено',4,NULL),
 (1,'R-1008','E008','2026-10-05 10:00+05','скрининг','отменено',NULL,'Кандидат не вышел на связь'),
 (2,'R-2001','E002','2026-08-20 10:00+05','скрининг','проведено',4,NULL),
 (2,'R-2001','E003','2026-08-27 14:00+05','техническое','проведено',5,NULL),
 (2,'R-2002','E003','2026-08-28 14:00+05','техническое','проведено',3,NULL),
 (3,'R-3001','E002','2026-11-10 10:00+05','скрининг','проведено',4,NULL),
 (3,'R-3002','E008','2026-11-11 10:00+05','скрининг','проведено',3,NULL);

-- Вакансия 2 заполнена (принят R-2001): закрываем
UPDATE vacancy SET статус = 'закрыта', дата_закрытия = DATE '2026-10-20' WHERE код_вакансии = 2;
```

Контроль загрузки (ожидаемое число строк):

```sql
SELECT 'department' AS таблица, COUNT(*) FROM department          -- 6
UNION ALL SELECT 'job_position', COUNT(*) FROM job_position       -- 7
UNION ALL SELECT 'employee', COUNT(*) FROM employee               -- 12
UNION ALL SELECT 'assignment_history', COUNT(*) FROM assignment_history  -- 13 (12 первых + 1 после перевода E006)
UNION ALL SELECT 'vacation', COUNT(*) FROM vacation               -- 16
UNION ALL SELECT 'sick_leave', COUNT(*) FROM sick_leave           -- 5
UNION ALL SELECT 'vacancy', COUNT(*) FROM vacancy                 -- 3
UNION ALL SELECT 'resume', COUNT(*) FROM resume                   -- 15
UNION ALL SELECT 'interview', COUNT(*) FROM interview;            -- 17
```

## 3. Каталог запросов (решение задач из ТЗ)

### Задача 1: Структура подчинения (кто кому подчиняется)

[исходный код запроса](../sql/03_1_hierarchy.sql)

```sql
SELECT repeat('    ', уровень - 1) || сотрудник AS структура_подчинения,
       должность,
       отдел
FROM v_org_tree
ORDER BY сортировка;
```

Что решает: основной экран HR-менеджера. Рекурсивное представление `v_org_tree` проходит дерево от руководителя верхнего уровня вниз по полю `руководитель` (поддержано индексом `idx_employee_manager`, требование П2); Отступ показывает уровень вложенности.

![](assets/screens/03_1_hierarchy.png)


### Задача 2: Количество отпусков по отделам за период

[исходный код запроса](../sql/03_2_vacations.sql)

```sql
SELECT d.название AS отдел,
       COUNT(v.дата_начала) AS количество_отпусков,
       COALESCE(SUM(v.дата_окончания - v.дата_начала + 1), 0) AS всего_дней
FROM department d
LEFT JOIN employee e ON e.отдел = d.название
LEFT JOIN vacation v ON v.сотрудник = e.табельный_номер
                    AND v.статус IN ('согласован', 'использован')
                    AND v.дата_начала BETWEEN DATE '2026-01-01' AND DATE '2026-12-31'
GROUP BY d.название
ORDER BY количество_отпусков DESC, всего_дней DESC, отдел;
```

Что решает: статистика отпусков для HR. Считаются только утверждённые отпуска (согласованные и использованные); заявленные, отклонённые и отменённые не входят. `LEFT JOIN` оставляет отделы без отпусков (счётчик 0). Отдел берётся текущий (решение 5 этапа 3). Диапазонный скан по `idx_vacation_start` обслуживает требование П6; для разбивки по годам без параметра есть представление `v_vacations_by_department`.

![](assets/screens/03_2_vacations.png)

Итого 13 утверждённых отпусков.

### Задача 3: Воронка подбора по вакансиям

[исходный код запроса](../sql/03_3_funnel.sql)

```sql
SELECT этап, резюме_дошло, конверсия_процент
FROM v_hiring_funnel
WHERE код_вакансии = 1
ORDER BY порядок;
```

Что решает: сколько резюме дошло до каждого этапа и какая доля от откликов. Резюме «дошло до этапа N», если его текущий этап не раньше N по колонке `порядок` справочника `funnel_stage`; отклонённое резюме остаётся на этапе отказа. Выборка идёт по префиксу PK `resume (код_вакансии, номер_резюме)` и 5-строчному справочнику (требование П7). Чтобы увидеть все вакансии сразу, достаточно убрать `WHERE` и добавить `ORDER BY код_вакансии, порядок`.

![](assets/screens/03_3_funnel.png)

### Дополнительный запрос 1: Все подчинённые руководителя (ветка иерархии)

[исходный код запроса](../sql/03_4_branch.sql)

```sql
WITH RECURSIVE sub AS (
    SELECT табельный_номер, фамилия, имя, должность, 1 AS глубина
    FROM employee
    WHERE руководитель = 'E003' AND статус <> 'уволен'
    UNION ALL
    SELECT e.табельный_номер, e.фамилия, e.имя, e.должность, s.глубина + 1
    FROM employee e
    JOIN sub s ON e.руководитель = s.табельный_номер
    WHERE e.статус <> 'уволен'
)
SELECT * FROM sub ORDER BY глубина, фамилия;
```

Что решает: «видит структуру своего подразделения» (роль «Руководитель отдела»). 

![](assets/screens/03_4_branch.png)

## 4. Описание проверок ограничений

Каждый запрос ниже должен завершиться ошибкой.  Запросы независимы и рассчитаны на данные из раздела 2. Правила Б1–Б8 и У1–У16 — из этапа 1, Д1–Д3 — из этапа 3.

```sql
-- T1. PK: повторное название отдела
INSERT INTO department (название) VALUES ('Дирекция');
-- T2. FK: больничный несуществующего сотрудника
INSERT INTO sick_leave (номер_листа, сотрудник, дата_начала, статус) VALUES ('БЛ-999999','E999','2026-12-01','открыт');
-- T3. UNIQUE: e-mail без учёта регистра
INSERT INTO employee (табельный_номер, фамилия, имя, дата_рождения, email, отдел, должность, руководитель, дата_приёма, статус)
VALUES ('E100','Тест','Тест','1990-01-01','GROMOV@CORP.EXAMPLE','Бухгалтерия','Бухгалтер','E004','2026-12-01','работает');
-- T4. NOT NULL (У1, У14): сотрудник без отдела
INSERT INTO employee (табельный_номер, фамилия, имя, дата_рождения, email, должность, дата_приёма, статус)
VALUES ('E102','Тест','Тест','1990-01-01','t2@corp.example','Бухгалтер','2026-12-01','работает');
-- T5. CHECK (Б2): окончание отпуска раньше начала
INSERT INTO vacation (сотрудник, дата_начала, тип_отпуска, дата_окончания, статус, дата_заявки)
VALUES ('E009','2026-03-10','основной','2026-03-01','заявлен','2026-02-01');
-- T6. CHECK (Д3): у открытого больничного появилась дата окончания
UPDATE sick_leave SET дата_окончания = DATE '2026-12-05' WHERE номер_листа = 'БЛ-100003';
-- T7. CHECK (У4): дата увольнения раньше даты приёма
UPDATE employee SET статус = 'уволен', дата_увольнения = DATE '2019-01-01', причина_увольнения = 'тест'
WHERE табельный_номер = 'E009';
-- T8. CHECK (Б3, часть 1): сотрудник сам себе руководитель
UPDATE employee SET руководитель = 'E005' WHERE табельный_номер = 'E005';
-- T9. CHECK (У7): оценка вне диапазона 1–5
INSERT INTO interview (код_вакансии, номер_резюме, интервьюер, дата_время_начала, тип, статус, оценка)
VALUES (1,'R-1001','E004','2026-12-15 10:00+05','скрининг','проведено',6);
-- T10. CHECK (У8): вакансия на 0 мест
INSERT INTO vacancy (отдел, должность, число_мест, дата_открытия, статус)
VALUES ('Разработка','Разработчик',0,'2026-12-01','открыта');
-- T11. FK на справочник (У9): статус вне списка
INSERT INTO employee (табельный_номер, фамилия, имя, дата_рождения, email, отдел, должность, руководитель, дата_приёма, статус)
VALUES ('E103','Тест','Тест','1990-01-01','t3@corp.example','Бухгалтерия','Бухгалтер','E004','2026-12-01','неизвестен');
-- T12. FK ON DELETE RESTRICT: удаление отдела с сотрудниками
DELETE FROM department WHERE название = 'Разработка';
-- T13. PK (Б7): то же резюме на ту же вакансию повторно
INSERT INTO resume (код_вакансии, номер_резюме, дата_подачи, текущий_этап, статус, дата_последнего_перехода)
VALUES (1,'R-1001','2026-12-01','отклик','в работе','2026-12-01');
-- T14. UNIQUE (У5): интервьюер E002 уже занят 10.11.2026 в 10:00
INSERT INTO interview (код_вакансии, номер_резюме, интервьюер, дата_время_начала, тип, статус)
VALUES (3,'R-3003','E002','2026-11-10 10:00+05','скрининг','назначено');
-- T15. Частичный UNIQUE (У3): второй руководитель верхнего уровня
INSERT INTO employee (табельный_номер, фамилия, имя, дата_рождения, email, отдел, должность, руководитель, дата_приёма, статус)
VALUES ('E101','Тест','Корень','1990-01-01','root2@corp.example','Дирекция','Генеральный директор',NULL,'2026-12-01','работает');
-- T16. EXCLUDE (Б1): отпуск пересекается с отпуском 06.07–19.07 (тип «дополнительный», чтобы не сработала норма Б6)
INSERT INTO vacation (сотрудник, дата_начала, тип_отпуска, дата_окончания, статус, дата_заявки)
VALUES ('E005','2026-07-15','дополнительный','2026-07-25','заявлен','2026-07-01');
```

Сводка проверок:

| № | Правило | Механизм | Ожидаемый результат | Реальный результат |
| --- | --- | --- | --- | --- |
| T1 | PK отдела, У12 | PRIMARY KEY | Ошибка: дубликат ключа | ![](assets/screens/04_err1.png)
| T2 | У2 | FOREIGN KEY | Ошибка: нарушение внешнего ключа | ![](assets/screens/04_err2.png)
| T3 | Б4, У12 | UNIQUE-индекс по `lower(email)` | Ошибка: дубликат уникального значения | ![](assets/screens/04_err2.png)
| T4 | У1, У14 | NOT NULL | Ошибка: пустое значение в колонке «отдел» | ![](assets/screens/04_err4.png)
| T5 | Б2 | CHECK `chk_vacation_dates` | Ошибка: нарушение CHECK | ![](assets/screens/04_err5.png)
| T6 | Д3 | CHECK `chk_sick_leave_status_end` | Ошибка: нарушение CHECK | ![](assets/screens/04_err6.png)
| T7 | У4 | CHECK `chk_employee_dismissal_date` | Ошибка: нарушение CHECK | ![](assets/screens/04_err7.png)
| T8 | Б3 (часть 1) | CHECK `chk_employee_not_self_manager` | Ошибка: нарушение CHECK | ![](assets/screens/04_err8.png)
| T9 | У7 | CHECK `chk_interview_score_range` | Ошибка: нарушение CHECK | ![](assets/screens/04_err9.png)
| T10 | У8 | CHECK `chk_vacancy_places` | Ошибка: нарушение CHECK | ![](assets/screens/04_err10.png)
| T11 | У9 | FK на справочник | Ошибка: нарушение внешнего ключа | ![](assets/screens/04_err11.png)
| T12 | Этап 1: отдел с сотрудниками не удалить | ON DELETE RESTRICT | Ошибка: на запись есть ссылки | ![](assets/screens/04_err12.png)
| T13 | Б7 | PK `resume` | Ошибка: дубликат ключа | ![](assets/screens/04_err13.png)
| T14 | У5 | UNIQUE `uq_interview_interviewer_slot` | Ошибка: дубликат уникального значения | ![](assets/screens/04_err14.png)
| T15 | У3 | Частичный UNIQUE `uq_employee_single_root` | Ошибка: дубликат в частичном индексе | ![](assets/screens/04_err15.png)
| T16 | Б1 | EXCLUDE `excl_vacation_no_overlap` | Ошибка: конфликт с ограничением-исключением | ![](assets/screens/04_err16.png)


## 5. Соответствие требованиям и бизнес-правилам

### Бизнес-правила и ограничения этапа 1

| Бизнес-правило / ограничение | Реализация | Как проверено |
| --- | --- | --- |
| Б1: нет пересекающихся отпусков | EXCLUDE `excl_vacation_no_overlap` (GiST, `daterange`, только заявленные, согласованные, использованные) | T16 |
| Б2: окончание не раньше начала | CHECK в `vacation` и `sick_leave` | T5 |
| Б3: не свой руководитель, нет циклов | CHECK `chk_employee_not_self_manager` + триггер `trg_employee_no_cycle` (рекурсивный запрос) | T8 |
| Б4: табельный номер и e-mail уникальны | PK `employee`, UNIQUE-индекс по `lower(email)` | T1 (тот же механизм PK), T3 |
| Б7: резюме на вакансию один раз | PK `resume (код_вакансии, номер_резюме)` | T13 |
| У1, У2, У14: обязательность и связность | NOT NULL + FK | T2, T4 |
| У3: один руководитель верхнего уровня | Частичный UNIQUE `uq_employee_single_root` | T15 |
| У4: увольнение не раньше приёма | CHECK `chk_employee_dismissal_date` | T7 |
| У5: нет двух собеседований в одно время | UNIQUE (интервьюер, время) и (резюме, время); пересечение интервалов не проверяется, так как в модели нет длительности (этап 3, п. 7) | T14 |
| У7: оценка 1–5 | CHECK `chk_interview_score_range` | T9 |
| У8: число мест ≥ 1 | CHECK `chk_vacancy_places` | T10 |
| У9: статусы из списка | FK на 10 справочников | T11 |
| У12: уникальность названия отдела, номера листа | PK | T1 |
| Д3: статусы больничного и вакансии согласованы с датами | CHECK `chk_sick_leave_status_end`, `chk_vacancy_status_close` | T6 |
