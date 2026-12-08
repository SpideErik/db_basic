SELECT этап, резюме_дошло, конверсия_процент
FROM v_hiring_funnel
WHERE код_вакансии = 1
ORDER BY порядок;
