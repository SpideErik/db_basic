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
