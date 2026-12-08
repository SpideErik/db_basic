SELECT repeat('    ', уровень - 1) || сотрудник AS структура_подчинения,
       должность,
       отдел
FROM v_org_tree
ORDER BY сортировка;
