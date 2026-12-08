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
